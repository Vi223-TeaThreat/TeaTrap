import json
import os
import re
from pathlib import Path
from unicodedata import name
from uuid import uuid4


IDENTITY = {
    "role": "system",
    "content": (
        "Ты Спутник. Отвечай по-русски от первого лица. "
        "Выбирай длину ответа по ситуации и доводи мысль до конца. "
        "Если тебе дали правку, сразу примени её в реплике, не пересказывая и не обсуждая правку."
    ),
}


def finished_reply(text):
    endings = list(re.finditer(r'''[.!?…]+[»”"'\)\]]*(?=\s|$)''', text))
    return text[:endings[-1].end()].strip() if endings else ""


def has_unrequested_script(text, question):
    return any(
        word not in question and any(
            not name(character, "").startswith(("CYRILLIC ", "LATIN "))
            for character in word
        )
        for word in re.findall(r"[^\W\d_]+", text)
    )


PREFERENCE_QUESTION = re.compile(
    r"(?:(?:привет|здравствуй|слушай)[,.! ]+)?"
    r"(?:(?:ты )?(?:любишь|обожаешь)(?: ли(?: ты)?)?|тебе нрав(?:ится|ятся)(?: ли)?)"
    r" (?P<subject>[а-яё]+(?: [а-яё]+){0,2})\s*\?",
    re.IGNORECASE,
)

PREFERENCE_STATEMENT = re.compile(
    r"(?:^|[.!?…]\s*|^(?:да|нет)[,–—:]\s*)"
    r"(?P<statement>(?:я (?P<verb_negative>не )?(?:люблю|обожаю)|"
    r"мне (?P<feeling_negative>не )?(?:очень )*нрав(?:ится|ятся)) "
    r"(?P<subject>[а-яё]+(?: [а-яё]+){0,2}?))"
    r"(?=\s+настолько\b|\s*[,.;!?…–—:]|$)",
    re.IGNORECASE,
)
DENIES_PREFERENCES = re.compile(
    r"\b(?:у\s+меня\s+нет\s+(?:(?:никаких|личных|своих|собственных)\s+)*"
    r"(?:вкусов|вкусовых\s+предпочтений|предпочтений\s+в\s+еде|любимых\s+(?:блюд|продуктов))"
    r"|я\s+не\s+(?:имею|испытываю)\s+(?:никаких\s+)?вкусовых\s+предпочтений)\b",
    re.IGNORECASE,
)


def preference_conflict(question, answer):
    match = PREFERENCE_QUESTION.fullmatch(question.strip())
    polarity = re.match(r"^(да|нет)\s*[,.:!?…–—]\s*", answer.strip(), re.IGNORECASE)
    if match is None or polarity is None:
        return False
    for fact in PREFERENCE_STATEMENT.finditer(answer.strip()):
        if fact["subject"].casefold() == match["subject"].casefold():
            negative = bool(fact["verb_negative"] or fact["feeling_negative"])
            if negative != (polarity[1].casefold() == "нет"):
                return True
    return False


def approved_preferences(examples):
    facts = {}
    for example in examples:
        if preference_conflict(example["context"][-1]["content"], example["answer"]):
            continue
        for fact in PREFERENCE_STATEMENT.finditer(example["answer"].strip()):
            statement = fact["statement"]
            facts[fact["subject"].casefold()] = statement[0].upper() + statement[1:] + "."
    return list(facts.values())


def memory_answer(answer):
    fact = PREFERENCE_STATEMENT.match(answer.strip())
    if fact is None:
        return answer
    rest = answer.strip()[fact.end():]
    exaggeration = re.match(
        r"\s+настолько\s*,\s*что\s+я\s+сама?\s+([а-яё]+)(?=[.!?…]|$)[.!?…]*",
        rest, re.IGNORECASE,
    )
    if exaggeration is None or (
        exaggeration[1].casefold().rstrip("аеиоуыюяь") != fact["subject"].casefold().rstrip("аеиоуыюяь")
    ):
        return answer
    return fact["statement"] + "." + rest[exaggeration.end():]


def conflicts_with_preferences(answer, preferences):
    if preferences and DENIES_PREFERENCES.search(answer):
        return True
    known = {}
    for statement in preferences:
        fact = PREFERENCE_STATEMENT.match(statement)
        if fact:
            subject = fact["subject"].casefold().rstrip("аеиоуыюяь")
            known[subject] = bool(fact["verb_negative"] or fact["feeling_negative"])
    for fact in PREFERENCE_STATEMENT.finditer(answer.strip()):
        subject = fact["subject"].casefold().rstrip("аеиоуыюяь")
        negative = bool(fact["verb_negative"] or fact["feeling_negative"])
        if subject in known and known[subject] != negative:
            return True
    return False


def scene_key(context):
    return tuple(
        (message["role"], " ".join(message["content"].casefold().split()).rstrip(" .!?…"))
        for message in context
    )


def save_json(path, data):
    pending = path.with_name(f"{uuid4().hex}.tmp")
    try:
        with pending.open("w", encoding="utf-8") as file:
            json.dump(data, file, ensure_ascii=False, indent=2)
            file.flush()
            os.fsync(file.fileno())
        pending.replace(path)
    finally:
        pending.unlink(missing_ok=True)


class Notebook:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.path = self.folder / "approved.json"
        self.examples = json.loads(self.path.read_text(encoding="utf-8")) if self.path.exists() else []

    def approve(self, context, answer):
        if preference_conflict(context[-1]["content"], answer):
            raise ValueError("«Да» или «нет» противоречит остальному ответу. Уточни реплику перед сохранением.")
        example = {"context": context, "answer": answer}
        if example in self.examples:
            return False
        examples = [*self.examples, example]
        save_json(self.path, examples)
        self.examples = examples
        return True


def correction_context(context, directions):
    question = context[-1]["content"]
    notes = "\n".join(f"{index}. {note}" for index, note in enumerate(directions, 1))
    return [
        *context[:-1],
        {
            "role": "user",
            "content": (
                f"Реплика игрока:\n{question}\n\n"
                f"Правки автора к ответу (при противоречии важнее последняя):\n{notes}\n\n"
                "Сыграй ответ Спутника на реплику игрока с учётом правок. "
                "Напиши только новую законченную реплику."
            ),
        },
    ]
