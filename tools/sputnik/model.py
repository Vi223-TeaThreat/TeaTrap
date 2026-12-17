import re
from contextlib import nullcontext
from pathlib import Path
from uuid import uuid4

from dialogue import (
    IDENTITY, Notebook, approved_preferences, conflicts_with_preferences, finished_reply, has_unrequested_script,
    memory_answer, preference_conflict, scene_key,
)
from personality import load_profile


MODEL_ID = "Qwen/Qwen2.5-1.5B-Instruct"
MODEL_REVISION = "989aa7980e4cf806f80c7fef2b1adb7bc71aa306"
CONTEXT_TOKENS = 768
CONVERSATION_TOKENS = 4096
MEMORY_TOKENS = 1536
REPLY_TOKENS = 512
ANSWER_TOKENS = 576
STEPS = 4
REPLAY_EXAMPLES = 8
CHARACTER_FACTS = "Ты кот-подсолнух, тебя зовут Спутник. Настоящее имя остаётся тайной."
LOCAL = Path(__file__).parent / ".local"


def default_model():
    if (LOCAL / "qwen3-8b.ready").is_file():
        return "8b"
    return "4b" if (LOCAL / "qwen3.ready").is_file() else "1.5b"


def model_paths(version=None):
    version = version or default_model()
    if version == "8b":
        return LOCAL / "adapters-qwen3-8b", LOCAL / "base-qwen3-8b"
    if version == "4b":
        return LOCAL / "adapters-qwen3", LOCAL / "base-qwen3"
    return LOCAL / "adapters", LOCAL / "base-model"


class Sputnik:
    def __init__(self, folder, base_folder, report=lambda _stage: None, *, memory_folder=None):
        report("Запускаю видеокарту…")
        import torch
        from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training
        from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer

        if not torch.cuda.is_available():
            raise RuntimeError("Видеокарта NVIDIA недоступна для обучения.")
        self.torch = torch
        self.folder = Path(folder)
        self.memory_folder = memory_folder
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
            if Path(base_folder).name == "base-qwen3-8b":
                base.get_input_embeddings().to(dtype=torch.bfloat16)
                output_head = base.get_output_embeddings().to(dtype=torch.bfloat16)
                output_head.register_forward_pre_hook(
                    lambda head, inputs: (inputs[0].to(dtype=head.weight.dtype),)
                )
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
        if Path(base_folder).name == "base-qwen3-8b":
            torch.cuda.empty_cache()

    def prompt(self, context, limit=CONTEXT_TOKENS, system=IDENTITY):
        for start in range(0, len(context), 2):
            ids = self.tokenizer.apply_chat_template(
                [system, *context[start:]], tokenize=True, add_generation_prompt=True, enable_thinking=False,
            )
            if len(ids) <= limit:
                return ids
        raise ValueError("Последняя реплика слишком длинная. Сократи её и попробуй снова.")

    def conversation_prompt(self, context, memory, preferences, intent, *, retry=False, phrase_only=False):
        if self.memory_folder is None:
            return self.prompt(context, CONVERSATION_TOKENS)
        profile = load_profile(self.memory_folder / "personality.json")
        traits = [f"— {trait}" for trait in profile["traits"]]
        scales = [
            f"— {scale['name']}: {scale['score']:+d} (−5: {scale['low']}; +5: {scale['high']})"
            for scale in profile["scales"] if scale.get("score") is not None
        ]
        sections = [
            IDENTITY["content"],
            CHARACTER_FACTS + " Сначала пойми, чего игрок хочет узнать. "
            "Учитывай смысл всей фразы, особенно отрицания, намёки и уточнения. "
            "Если игрок спрашивает о только что сказанных тобой словах, поясни их смысл "
            "или причину выбора слов в этом разговоре. "
            "Ответь своим голосом на то, о чём тебя спросили. "
            "Пиши связной русской фразой. Сохраняй иностранное написание в цитатах игрока и названиях.",
        ]
        if traits or scales:
            sections.append("Авторский характер Спутника. Применяй его в речи и поступках.\n"
                            + "\n".join(traits + scales))
        if memory:
            sections.append(
                "Одобренные реплики Спутника из прошлых бесед. Вопросы показывают, "
                "к чему относится ответ. Факты бери только из ответа Спутника. "
                "Если игрок спрашивает о том же другими словами, сохраняй смысл "
                "одобренного ответа. Отличай факт от "
                "шутки, предположения и обещания. При противоречии опирайся на более "
                "новую реплику. Когда тебя просят вспомнить факт, отвечай по известному "
                "и не добавляй выдуманных подробностей. Если такого факта нет в репликах "
                "или текущей беседе, скажи, что не помнишь.\n" + "\n".join(memory)
            )
        if preferences:
            sections.append(
                "Установленные факты о тебе. Используй их, только если они отвечают "
                "на смысл вопроса. При расхождении эти факты важнее старых реплик. "
                "Факты сохраняют силу при любой формулировке.\n"
                + "\n".join(preferences)
                + "\nУ тебя есть личные вкусы. Говори как персонаж внутри мира. "
                + "\nВ вопросах о твоём вкусе начни с полного утверждения, "
                "без отдельного «да» или «нет», и ответь кратко по существу. "
                "Не выдумывай причину своего вкуса. "
                "Если игрок заметил твою ошибку, признай её и уточни смысл."
            )
        if phrase_only:
            sections.append(
                "Игрок просит пояснить твою собственную предыдущую реплику. "
                "Различай, кто её произнёс: это твои слова, игрок спрашивает о них. "
                "Поясни в первом лице, что ты имел в виду, без догадок о личности игрока."
            )
        elif intent and not retry:
            sections.append("Смысл последней реплики по разговору: " + intent
                            + "\nИспользуй это как подсказку. Ответь игроку, не пересказывая подсказку.")
        if retry:
            sections.append(
                "Предыдущий черновик оказался не по смыслу. Дай короткий прямой ответ. "
                "Если игрок предполагает что-то неверное о тебе, поправь предположение "
                "целым предложением. Если игрок предлагает воображаемую ситуацию, "
                "скажи, как бы ты отреагировал. Если вопрос касается того, что ты уже "
                "запомнил о себе или мире, сохрани смысл этой записи. "
                "Не обсуждай формулировку вопроса и не добавляй оправданий."
            )
        system = {"role": "system", "content": "\n\n".join(sections)}
        overhead = len(self.tokenizer.encode(system["content"], add_special_tokens=False))
        return self.prompt(context, CONVERSATION_TOKENS + overhead, system)

    def approved_memory(self, question, examples):
        latest = {scene_key(example["context"]): index for index, example in enumerate(examples)}
        scenes = []
        for index in sorted(latest.values()):
            example = examples[index]
            if preference_conflict(
                example["context"][-1]["content"], example["answer"],
            ):
                continue
            player_line = " ".join(example["context"][-1]["content"].split())
            answer = " ".join(memory_answer(example["answer"]).split())
            scene = f"Игрок: «{player_line}»\nСпутник: «{answer}»"
            scenes.append((index, scene, len(self.tokenizer.encode(scene + "\n", add_special_tokens=False))))
        if sum(cost for _, _, cost in scenes) <= MEMORY_TOKENS:
            return [scene for _, scene, _ in scenes]

        relevant = set()
        batch, size = [], 0
        for index, scene, cost in scenes:
            if batch and size + cost > MEMORY_TOKENS:
                relevant.update(self.related_scenes(question, batch))
                batch, size = [], 0
            if cost <= MEMORY_TOKENS:
                batch.append((index, scene))
                size += cost
        if batch:
            relevant.update(self.related_scenes(question, batch))

        query = {word[:4] for word in re.findall(r"[^\W\d_]{4,}", question.casefold())}
        ranked = sorted(scenes, key=lambda item: (
            item[0] in relevant,
            len(query.intersection(word[:4] for word in re.findall(r"[^\W\d_]{4,}", item[1].casefold()))),
            item[0],
        ), reverse=True)
        selected = []
        remaining = MEMORY_TOKENS
        for index, scene, cost in ranked:
            if cost <= remaining:
                selected.append((index, scene))
                remaining -= cost
        return [quote for _, quote in sorted(selected)]

    def related_scenes(self, question, batch):
        instruction = {"role": "system", "content": (
            "Выбери номера записей, которые помогают ответить на вопрос игрока. "
            "Ищи по смыслу, учитывай перефразирование. Верни только номера через запятую "
            "или 0, если подходящих записей нет. Не отвечай на вопрос."
        )}
        records = "\n\n".join(f"{index + 1}. {scene}" for index, scene in batch)
        content = {"role": "user", "content": f"Вопрос: {question}\n\nЗаписи:\n{records}"}
        prompt = self.prompt([content], CONVERSATION_TOKENS, instruction)
        result = self.analyze(prompt, 32).strip()
        if not re.fullmatch(r"[\d,\s]+", result):
            return set()
        available = {index for index, _ in batch}
        return {int(number) - 1 for number in re.findall(r"\d+", result)} & available

    def interpret(self, context):
        instruction = {"role": "system", "content": (
            "В одном коротком предложении от третьего лица объясни, что именно игрок хочет узнать "
            "или сказать последней репликой. Учитывай отрицания и отсылки "
            "к предыдущим репликам. Если игрок поправляет ошибку, назови её. "
            "Не меняй местами говорящих: слова Спутника принадлежат Спутнику, "
            "слова игрока принадлежат игроку. "
            "Начни с «ФРАЗА:», только если игрок просит объяснить слова, обращение, "
            "формулировку или тон из только что сказанного ответа Спутника. "
            "В остальных случаях начни с «ВОПРОС:». "
            "Не отвечай игроку и не добавляй новых фактов. Пиши по-русски."
        )}
        recent = "\n".join(
            f"{'Игрок' if turn['role'] == 'user' else 'Спутник'}: «{turn['content']}»"
            for turn in context[-5:]
        )
        transcript = {"role": "user", "content": "Разговор по порядку:\n" + recent}
        prompt = self.prompt([transcript], CONVERSATION_TOKENS, instruction)
        return self.analyze(prompt, 48)

    def analyze(self, prompt, max_new_tokens):
        inputs = self.torch.tensor([prompt], device="cuda")
        with self.torch.inference_mode(), self.model.disable_adapter():
            generated = self.model.generate(
                inputs, attention_mask=self.torch.ones_like(inputs), max_new_tokens=max_new_tokens,
                do_sample=False, temperature=None, top_p=None, top_k=None,
            )
        return self.tokenizer.decode(generated[0, len(prompt):], skip_special_tokens=True).strip()

    def off_topic(self, context, answer, preferences, memory):
        instruction = {"role": "system", "content": (
            "Оцени, отвечает ли реплика на то, о чём спрашивает игрок. Если ответ "
            "явно уходит в сторону, внутренне противоречив или противоречит известному "
            "факту, напиши «Мимо». Если отвечает, напиши «По делу». "
            "Пример: на вопрос «Откажешься от чая?» при факте «Я люблю чай» фраза "
            "«Я только что пришёл» — мимо, а «С удовольствием выпью» — по делу. "
            "Если игрок ошибся в предположении, прямое исправление отвечает на вопрос. "
            "Если игрок спрашивает, зачем Спутник употребил слово или обращение, "
            "прими ясное объяснение смысла этого слова по предыдущей реплике. "
            "На гипотетическое предложение достаточно ответить согласием, отказом "
            "или уместной реакцией. "
            "Уместная шутка допустима, если смысл ответа понятен. Напиши только оценку."
        )}
        recent = "\n".join(f"{turn['role']}: {turn['content'][:1200]}" for turn in context[-3:-1])
        themes = [{"role": "user", "content": (
            f"Предыдущие реплики:\n{recent}\n"
            f"Вопрос игрока: {context[-1]['content']}\n"
            f"Известное о Спутнике: {CHARACTER_FACTS} {' '.join(preferences)}\n"
            f"Реплика: {answer}"
        )}]
        if memory and self.contradicts_memory(themes[0]["content"], memory):
            return True
        prompt = self.prompt(themes, CONVERSATION_TOKENS, instruction)
        verdict = self.analyze(prompt, 12).casefold().lstrip("«\"* ")
        return verdict.startswith("мимо")

    def contradicts_memory(self, exchange, memory):
        instruction = {"role": "system", "content": (
            "Найди прямое противоречие между новой репликой Спутника и его одобренной памятью. "
            "Не ищи пропуски и не сравнивай стиль. Две реплики противоречат друг другу, "
            "если утверждают несовместимые вещи об одном и том же. Пример: в памяти "
            "«у меня есть крылья», в новой реплике «у меня нет крыльев». "
            "Шутки, слова игрока и ситуация из другого разговора не устанавливают факты. "
            "Если есть явное противоречие, приведи номер записи и две дословные "
            "противоположные цитаты. Формат: номер | цитата из ответа Спутника в записи "
            "| цитата из новой реплики. Если такого нет, верни 0. Утверждения "
            "«люблю» и «обожаю» согласуются, а разные подробности могут дополнять друг друга."
        )}
        records = "\n\n".join(f"{index}. {scene}" for index, scene in enumerate(memory, 1))
        content = {"role": "user", "content": f"{exchange}\n\nОдобренная память:\n{records}"}
        overhead = len(self.tokenizer.encode(records, add_special_tokens=False))
        prompt = self.prompt([content], CONVERSATION_TOKENS + overhead, instruction)
        verdict = self.analyze(prompt, 80).strip()
        fields = [field.strip(" \n«»\"*") for field in verdict.split("|")]
        if len(fields) != 3 or not fields[0].isdecimal() or not 0 < int(fields[0]) <= len(memory):
            return False
        record = memory[int(fields[0]) - 1].rsplit("Спутник: «", 1)[-1].casefold()
        answer = exchange.rsplit("\nРеплика: ", 1)[-1].casefold()
        old, new = (field.casefold() for field in fields[1:])
        return bool(old and new and old != new and old in record and new in answer)

    def prepare_answer(self, context):
        self.prompt(context[-1:])
        examples = Notebook(self.memory_folder).examples if self.memory_folder is not None else []
        revision = context[-1]["content"].startswith("Реплика игрока:\n")
        preferences = [] if revision else approved_preferences(examples)
        intent = self.interpret(context) if self.memory_folder is not None and not revision else ""
        if has_unrequested_script(intent, context[-1]["content"]):
            intent = ""
        explains_wording = re.search(
            r"\b(?:обращени\w*|формулировк\w*|выражени\w*|имел\s+в\s+виду"
            r"|наз(?:вал|ывает)\s+(?:его|её|игрока|собеседника))\b",
            intent, re.IGNORECASE,
        )
        phrase_only = len(context) >= 3 and (
            intent.lstrip("«\"* ").upper().startswith("ФРАЗА:") or explains_wording is not None
        )
        inquiry = "\n".join(filter(None, (context[-1]["content"], intent)))
        memory = [] if phrase_only else self.approved_memory(inquiry, examples)
        prompt = self.conversation_prompt(context, memory, preferences, intent, phrase_only=phrase_only)
        return prompt, preferences, memory, phrase_only

    def answer(self, context):
        prompt, preferences, memory, phrase_only = self.prepare_answer(context)
        return self.generate_answer(context, prompt, preferences, memory, phrase_only) or self.short_answer(
            context, preferences, memory,
        )

    def short_answer(self, context, preferences, memory):
        instruction = {"role": "system", "content": (
            f"{CHARACTER_FACTS} Продолжи разговор по-русски одной короткой репликой. "
            "Если можешь уверенно ответить, ответь прямо, опираясь на разговор и записи. "
            "Если не хватает сведений, скажи, чего именно не знаешь. "
            "Если игрок спрашивает о твоём же недавнем выражении, поясни его прямо. "
            "Если у вопроса несколько смыслов, задай один конкретный уточняющий вопрос. "
            "Не выдумывай фактов и не добавляй комментариев о процессе.\n"
            + "\n".join(preferences + memory)
        )}
        budget = CONVERSATION_TOKENS + len(self.tokenizer.encode(instruction["content"], add_special_tokens=False))
        prompt = self.prompt(context[-3:], budget, instruction)
        answer = finished_reply(self.analyze(prompt, 96))
        if answer and not self.reject_answer(context, answer, preferences, memory):
            return answer
        return "Что именно ты хочешь узнать?"

    def reject_answer(self, context, answer, preferences, memory):
        question = context[-1]["content"]
        review = self.memory_folder is not None and not question.startswith("Реплика игрока:\n")
        return (
            has_unrequested_script(answer, question)
            or preference_conflict(question, answer)
            or conflicts_with_preferences(answer, preferences)
            or (review and self.off_topic(context, answer, preferences, memory))
        )

    def generate_answer(self, context, prompt, preferences, memory, phrase_only=False):
        stop_ids = self.model.generation_config.eos_token_id
        if isinstance(stop_ids, int):
            stop_ids = [stop_ids]
        contradicted = False
        retry_prompt = None
        with self.torch.inference_mode():
            for attempt, temperature in enumerate((0.55, 0.4, 0.35)):
                if contradicted and retry_prompt is None:
                    relevant = self.related_scenes(context[-1]["content"], list(enumerate(memory))) if memory else set()
                    retry_memory = [scene for index, scene in enumerate(memory) if not relevant or index in relevant]
                    retry_memory = [scene for scene in retry_memory if all(
                        scene.rsplit("Спутник: «", 1)[-1].removesuffix("»") != fact for fact in preferences
                    )]
                    retry_prompt = self.conversation_prompt(
                        context, retry_memory, preferences, "", retry=True, phrase_only=phrase_only,
                    )
                current = retry_prompt or prompt
                inputs = self.torch.tensor([current], device="cuda")
                adapter = self.model.disable_adapter() if phrase_only or attempt == 2 or contradicted else nullcontext()
                with adapter:
                    result = self.model.generate(
                        inputs, attention_mask=self.torch.ones_like(inputs),
                        max_new_tokens=REPLY_TOKENS, do_sample=True, temperature=temperature,
                        top_p=0.9, repetition_penalty=1.08,
                    )
                generated = result[0, len(current):]
                text = self.tokenizer.decode(generated, skip_special_tokens=True).strip()
                ended = len(generated) > 0 and int(generated[-1]) in (stop_ids or ())
                answer = text if ended else finished_reply(text)
                if answer:
                    if not self.reject_answer(context, answer, preferences, memory):
                        return answer
                    contradicted = True
        return None

    def answer_tokens(self, text):
        answer = self.tokenizer.encode(text, add_special_tokens=False)
        if len(answer) > ANSWER_TOKENS:
            raise ValueError("Ответ слишком длинный для обучения. Сократи его.")
        return answer

    def replies(self, context, count, progress=lambda _count: None):
        prompt, preferences, memory, phrase_only = self.prepare_answer(context)
        replies = []
        for _ in range(count + (2 if count > 1 else 0)):
            try:
                reply = self.generate_answer(context, prompt, preferences, memory, phrase_only)
            except (RuntimeError, ValueError):
                if not replies:
                    raise
                break
            if reply is None:
                if not replies:
                    return [self.short_answer(context, preferences, memory)]
                break
            if reply not in replies:
                replies.append(reply)
                if len(replies) == count:
                    break
                progress(len(replies))
        return replies

    def training_pair(self, example):
        prompt = self.prompt(example["context"], limit=CONTEXT_TOKENS + 128)
        answer = self.answer_tokens(example["answer"])
        answer.append(self.tokenizer.eos_token_id)
        tokens = self.torch.tensor([prompt + answer], device="cuda")
        labels = self.torch.tensor([[-100] * len(prompt) + answer], device="cuda")
        return tokens, labels

    def learn(self, examples):
        if self.learned >= len(examples):
            return
        latest = {scene_key(example["context"]): index for index, example in enumerate(examples)}
        active = [example for index, example in enumerate(examples)
                  if latest[scene_key(example["context"])] == index]
        fresh = [example for index, example in enumerate(examples)
                 if index >= self.learned and latest[scene_key(example["context"])] == index]
        replay = active[:-len(fresh)]
        if len(replay) > REPLAY_EXAMPLES:
            replay = [replay[index * (len(replay) - 1) // (REPLAY_EXAMPLES - 1)]
                      for index in range(REPLAY_EXAMPLES)]
        parameters = [param for param in self.model.parameters() if param.requires_grad]
        backup = [param.detach().clone() for param in parameters]
        fresh_pairs = [self.training_pair(example) for example in fresh]
        replay_pairs = [self.training_pair(example) for example in replay]
        pairs = fresh_pairs * STEPS + replay_pairs
        before = self.approved_loss(fresh_pairs)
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
            self.model.eval()
            if not self.approved_loss(fresh_pairs) < before:
                raise RuntimeError("После обучения новые реплики не стали вероятнее. Прежняя версия сохранена.")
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

    def approved_loss(self, pairs):
        with self.torch.inference_mode():
            return sum(
                self.model(input_ids=tokens, labels=labels, use_cache=False).loss.item()
                for tokens, labels in pairs
            ) / len(pairs)
