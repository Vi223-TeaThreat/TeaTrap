from pathlib import Path
from uuid import uuid4

from dialogue import IDENTITY, finished_reply


MODEL_ID = "Qwen/Qwen2.5-1.5B-Instruct"
MODEL_REVISION = "989aa7980e4cf806f80c7fef2b1adb7bc71aa306"
CONTEXT_TOKENS = 768
REPLY_TOKENS = 512
ANSWER_TOKENS = 576
STEPS = 4
LOCAL = Path(__file__).parent / ".local"


def default_model():
    return "4b" if (LOCAL / "qwen3.ready").is_file() else "1.5b"


def model_paths(version=None):
    if (version or default_model()) == "4b":
        return LOCAL / "adapters-qwen3", LOCAL / "base-qwen3"
    return LOCAL / "adapters", LOCAL / "base-model"


class Sputnik:
    def __init__(self, folder, base_folder, report=lambda _stage: None):
        report("Запускаю видеокарту…")
        import torch
        from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training
        from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer

        if not torch.cuda.is_available():
            raise RuntimeError("Видеокарта NVIDIA недоступна для обучения.")
        self.torch = torch
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        report("Читаю словарь и настройки модели…")
        self.tokenizer = AutoTokenizer.from_pretrained(base_folder, local_files_only=True)
        config = AutoConfig.from_pretrained(base_folder, local_files_only=True)
        quantized = getattr(config, "quantization_config", None) is not None
        placement = {"device_map": {"": "cuda"}} if quantized else {}
        report("Загружаю веса модели в видеопамять…")
        base = AutoModelForCausalLM.from_pretrained(
            base_folder, config=config, torch_dtype=torch.bfloat16, local_files_only=True,
            use_safetensors=True, **placement,
        )
        if quantized:
            prepare_model_for_kbit_training(base, gradient_checkpointing_kwargs={"use_reentrant": False})
        else:
            base.to("cuda")
        versions = [path for path in self.folder.iterdir() if path.is_dir() and path.name.isdecimal()]
        self.learned = max((int(path.name) for path in versions), default=0)
        report("Готовлю обучаемый характер Спутника…")
        if self.learned:
            self.model = PeftModel.from_pretrained(base, self.folder / str(self.learned), is_trainable=True)
        else:
            self.model = get_peft_model(base, LoraConfig(
                task_type="CAUSAL_LM", r=8, lora_alpha=16, target_modules=["q_proj", "v_proj"],
            ))
        self.model.eval()

    def prompt(self, context, limit=CONTEXT_TOKENS):
        for start in range(0, len(context), 2):
            ids = self.tokenizer.apply_chat_template(
                [IDENTITY, *context[start:]], tokenize=True, add_generation_prompt=True,
            )
            if len(ids) <= limit:
                return ids
        raise ValueError("Последняя реплика слишком длинная. Сократи её и попробуй снова.")

    def answer(self, context):
        prompt = self.prompt(context)
        inputs = self.torch.tensor([prompt], device="cuda")
        with self.torch.inference_mode():
            for temperature in (0.65, 0.4):
                result = self.model.generate(
                    inputs, attention_mask=self.torch.ones_like(inputs),
                    max_new_tokens=REPLY_TOKENS, do_sample=True, temperature=temperature,
                    top_p=0.9, repetition_penalty=1.08,
                )
                text = self.tokenizer.decode(result[0, len(prompt):], skip_special_tokens=True)
                answer = finished_reply(text)
                if answer:
                    return answer
        raise RuntimeError("Спутник не закончил реплику. Попробуй обратиться к нему ещё раз.")

    def answer_tokens(self, text):
        answer = self.tokenizer.encode(text, add_special_tokens=False)
        if len(answer) > ANSWER_TOKENS:
            raise ValueError("Ответ слишком длинный для обучения. Сократи его.")
        return answer

    def training_pair(self, example):
        prompt = self.prompt(example["context"], limit=CONTEXT_TOKENS + 128)
        answer = self.answer_tokens(example["answer"])
        answer.append(self.tokenizer.eos_token_id)
        tokens = self.torch.tensor([prompt + answer], device="cuda")
        labels = self.torch.tensor([[-100] * len(prompt) + answer], device="cuda")
        return tokens, labels

    def learn(self, examples):
        parameters = [param for param in self.model.parameters() if param.requires_grad]
        backup = [param.detach().clone() for param in parameters]
        replay = examples[max(0, self.learned - 3):self.learned]
        fresh = examples[self.learned:]
        fresh_pairs = [self.training_pair(example) for example in fresh]
        replay_pairs = [self.training_pair(example) for example in replay]
        pairs = fresh_pairs * STEPS + replay_pairs
        optimizer = self.torch.optim.AdamW(parameters, lr=1e-4)
        checkpoint = self.folder / f".pending-{uuid4().hex}"
        self.model.train()
        try:
            for tokens, labels in pairs:
                optimizer.zero_grad(set_to_none=True)
                loss = self.model(input_ids=tokens, labels=labels, use_cache=False).loss
                if not self.torch.isfinite(loss).item():
                    raise RuntimeError("Обучение прервалось. Прежняя версия сохранена.")
                loss.backward()
                self.torch.nn.utils.clip_grad_norm_(parameters, 1.0, error_if_nonfinite=True)
                optimizer.step()
            self.model.save_pretrained(checkpoint)
            checkpoint.rename(self.folder / str(len(examples)))
            self.learned = len(examples)
        except Exception:
            with self.torch.no_grad():
                for param, previous in zip(parameters, backup, strict=True):
                    param.copy_(previous)
            raise
        finally:
            optimizer.zero_grad(set_to_none=True)
            self.model.eval()
