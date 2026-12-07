import json
import os
from pathlib import Path
from uuid import uuid4


IDENTITY = {"role": "system", "content": "Ты Спутник. Отвечай по-русски от первого лица."}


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


def correction_context(context, answer, direction):
    question = context[-1]["content"]
    return [
        *context[:-1],
        {
            "role": "user",
            "content": (
                f"Моя реплика в сцене: «{question}»\n"
                f"Твой черновой ответ: «{answer}»\n"
                f"Моя правка: {direction}\n"
                "Ответь заново на мою реплику. Напиши только ответ Спутника."
            ),
        },
    ]
