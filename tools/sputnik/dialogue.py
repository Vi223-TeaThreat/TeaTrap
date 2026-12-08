import json
import os
import re
from pathlib import Path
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


class Notebook:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.path = self.folder / "approved.json"
        self.examples = json.loads(self.path.read_text(encoding="utf-8")) if self.path.exists() else []

    def approve(self, context, answer):
        example = {"context": context, "answer": answer}
        if example in self.examples:
            return False
        path = self.folder / f"{uuid4().hex}.tmp"
        examples = [*self.examples, example]
        with path.open("w", encoding="utf-8") as file:
            json.dump(examples, file, ensure_ascii=False, indent=2)
            file.flush()
            os.fsync(file.fileno())
        path.replace(self.path)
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
