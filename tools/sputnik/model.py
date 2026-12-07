from pathlib import Path
from uuid import uuid4

from dialogue import IDENTITY


MODEL_ID = "Qwen/Qwen2.5-1.5B-Instruct"
MODEL_REVISION = "989aa7980e4cf806f80c7fef2b1adb7bc71aa306"
CONTEXT_TOKENS = 768
ANSWER_TOKENS = 256
STEPS = 4


class Sputnik:
    def __init__(self, folder, base_folder):
        import torch
        from peft import LoraConfig, PeftModel, get_peft_model
        from transformers import AutoModelForCausalLM, AutoTokenizer

        if not torch.cuda.is_available():
            raise RuntimeError("Видеокарта NVIDIA недоступна для обучения.")
        self.torch = torch
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.tokenizer = AutoTokenizer.from_pretrained(base_folder, local_files_only=True)
        base = AutoModelForCausalLM.from_pretrained(
            base_folder, torch_dtype=torch.bfloat16, local_files_only=True,
            use_safetensors=True,
        ).to("cuda")
        versions = [path for path in self.folder.iterdir() if path.is_dir() and path.name.isdecimal()]
        self.learned = max((int(path.name) for path in versions), default=0)
        if self.learned:
            self.model = PeftModel.from_pretrained(base, self.folder / str(self.learned), is_trainable=True)
        else:
            self.model = get_peft_model(base, LoraConfig(
                task_type="CAUSAL_LM", r=8, lora_alpha=16, target_modules=["q_proj", "v_proj"],
            ))
        self.model.eval()

    def prompt(self, context):
        for start in range(0, len(context), 2):
            ids = self.tokenizer.apply_chat_template(
                [IDENTITY, *context[start:]], tokenize=True, add_generation_prompt=True,
            )
            if len(ids) <= CONTEXT_TOKENS:
                return ids
        raise ValueError("Последняя реплика слишком длинная. Сократи её и попробуй снова.")

    def answer(self, context):
        prompt = self.prompt(context)
        inputs = self.torch.tensor([prompt], device="cuda")
        with self.torch.inference_mode():
            result = self.model.generate(
                inputs, attention_mask=self.torch.ones_like(inputs),
                max_new_tokens=192, do_sample=True, temperature=0.8, top_p=0.9,
            )
        answer = self.tokenizer.decode(result[0, len(prompt):], skip_special_tokens=True).strip()
        if not answer:
            raise RuntimeError("Спутник промолчал. Попробуй обратиться к нему ещё раз.")
        return answer

    def training_pair(self, example):
        prompt = self.prompt(example["context"])
        answer = self.tokenizer.encode(example["answer"], add_special_tokens=False)
        if len(answer) >= ANSWER_TOKENS:
            raise ValueError("Ответ слишком длинный для обучения. Сократи его.")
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
