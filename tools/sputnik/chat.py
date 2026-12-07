import argparse
import msvcrt
import os
import tempfile
import traceback
from pathlib import Path
from queue import Empty, Queue
from threading import Thread
import tkinter as tk
from tkinter import messagebox, simpledialog, ttk
from tkinter.scrolledtext import ScrolledText

from dialogue import Notebook, correction_context


LOCAL = Path(__file__).parent / ".local"
BASE_MODEL = LOCAL / "base-model"
os.environ.setdefault("HF_HOME", str(LOCAL / "model-cache"))
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")


def worker(jobs, results):
    from model import Sputnik

    try:
        model = Sputnik(LOCAL / "adapters", BASE_MODEL)
        results.put(("ready", model.learned))
    except Exception as error:
        traceback.print_exc()
        results.put(("fatal", str(error)))
        return
    while True:
        action, data = jobs.get()
        try:
            if action == "answer":
                results.put(("answer", model.answer(data)))
            else:
                model.learn(data)
                results.put(("learned", model.learned))
        except Exception as error:
            traceback.print_exc()
            results.put((f"{action}_error", str(error)))


class Chat:
    def __init__(self, window, notebook):
        self.window = window
        self.notebook = notebook
        self.context = []
        self.draft = ""
        self.previous_draft = ""
        self.learned = 0
        self.ready = False
        self.generating = False
        self.training = False
        self.failed = False
        self.jobs, self.results = Queue(), Queue()

        window.title("Разговор со Спутником")
        window.geometry("720x580")
        window.minsize(480, 400)
        frame = ttk.Frame(window, padding=16)
        frame.pack(fill="both", expand=True)
        self.status = tk.StringVar(value="Открываю локальную модель…")
        ttk.Label(frame, textvariable=self.status, wraplength=430).pack(anchor="w", pady=(0, 10))
        self.transcript = ScrolledText(frame, wrap="word", state="disabled", font=("Segoe UI", 11))
        self.transcript.pack(fill="both", expand=True)
        actions = ttk.Frame(frame)
        actions.pack(fill="x", pady=8)
        self.approve_button = ttk.Button(actions, text="Это он", command=self.approve)
        self.correct_button = ttk.Button(actions, text="Поправить ответ", command=self.correct)
        self.retry_button = ttk.Button(actions, text="Повторить обучение", command=self.learn)
        self.new_button = ttk.Button(actions, text="Новый разговор", command=self.new_chat)
        for button in (self.approve_button, self.correct_button, self.retry_button):
            button.pack(side="left", padx=(0, 6))
        self.new_button.pack(side="right")
        composer = ttk.Frame(frame)
        composer.pack(fill="x")
        self.entry = ttk.Entry(composer, font=("Segoe UI", 11))
        self.entry.pack(side="left", fill="x", expand=True)
        self.entry.bind("<Return>", self.send)
        self.send_button = ttk.Button(composer, text="Сказать", command=self.send)
        self.send_button.pack(side="left", padx=(8, 0))
        self.entry.focus_set()
        self.refresh()
        Thread(target=worker, args=(self.jobs, self.results), daemon=True).start()
        window.after(100, self.poll)

    def refresh(self):
        available = self.ready and not self.generating
        can_review = available and bool(self.draft)
        self.send_button.state(["!disabled" if available else "disabled"])
        self.new_button.state(["!disabled" if available else "disabled"])
        self.correct_button.state(["!disabled" if can_review else "disabled"])
        self.approve_button.state(["!disabled" if can_review else "disabled"])
        self.retry_button.state(["!disabled" if available and self.failed else "disabled"])

    def write(self, text):
        self.transcript.configure(state="normal")
        self.transcript.insert("end", text + "\n\n")
        self.transcript.see("end")
        self.transcript.configure(state="disabled")

    def send(self, _event=None):
        if not self.ready or self.generating:
            return
        text = self.entry.get().strip()
        if not text:
            return
        if self.draft:
            self.context.append({"role": "assistant", "content": self.draft})
            self.draft = ""
        self.context.append({"role": "user", "content": text})
        self.entry.delete(0, "end")
        self.write(f"Ты: {text}")
        self.ask(self.context.copy())

    def ask(self, context):
        self.generating = True
        if not self.training:
            self.status.set("Спутник думает…")
        self.jobs.put(("answer", context))
        self.refresh()

    def correct(self):
        direction = simpledialog.askstring("Поправить ответ", "Как бы он ответил на самом деле?",
                                          parent=self.window)
        if not direction or not direction.strip():
            return
        self.write(f"Твоя правка: {direction.strip()}")
        self.previous_draft, self.draft = self.draft, ""
        self.ask(correction_context(self.context, self.previous_draft, direction.strip()))

    def approve(self):
        try:
            added = self.notebook.approve(self.context.copy(), self.draft)
        except OSError as error:
            messagebox.showerror("Реплика не сохранена", str(error), parent=self.window)
            return
        self.context.append({"role": "assistant", "content": self.draft})
        self.draft = ""
        self.write("Ответ одобрен." if added else "Этот ответ уже сохранён.")
        self.learn()
        self.refresh()

    def learn(self):
        if self.training or self.learned >= len(self.notebook.examples):
            return
        self.failed = False
        self.training = True
        self.status.set("Учусь на одобренных ответах…")
        self.jobs.put(("learn", self.notebook.examples.copy()))
        self.refresh()

    def new_chat(self):
        self.context.clear()
        self.draft = ""
        self.transcript.configure(state="normal")
        self.transcript.delete("1.0", "end")
        self.transcript.configure(state="disabled")
        self.refresh()

    def poll(self):
        while True:
            try:
                action, result = self.results.get_nowait()
            except Empty:
                break
            if action == "fatal":
                self.status.set("Не удалось открыть модель.")
                messagebox.showerror("Запуск Спутника", result, parent=self.window)
            elif action == "ready":
                self.learned = result
                self.ready = True
                self.status.set(f"Усвоено реплик: {self.learned}")
                self.learn()
            elif action in ("answer", "answer_error"):
                self.generating = False
                if action == "answer":
                    self.draft = result
                    self.write(f"Спутник: {result}")
                else:
                    self.write(f"Не получилось ответить. {result}")
                    if self.previous_draft:
                        self.draft = self.previous_draft
                    else:
                        question = self.context.pop()["content"]
                        self.entry.insert(0, question)
                self.previous_draft = ""
                if not self.training and not self.failed:
                    self.status.set(f"Усвоено реплик: {self.learned}")
            elif action == "learned":
                self.learned = result
                self.training = False
                self.status.set(f"Усвоено реплик: {self.learned}")
                self.learn()
            elif action == "learn_error":
                self.training = False
                self.failed = True
                self.status.set(f"Обучение прервалось. Усвоено реплик: {self.learned}")
                messagebox.showerror("Обучение Спутника", result, parent=self.window)
            self.refresh()
        self.window.after(100, self.poll)


def selfcheck():
    from model import Sputnik

    context = [{"role": "user", "content": "Назови контрольное слово."}]
    with tempfile.TemporaryDirectory(dir=LOCAL) as folder:
        notebook = Notebook(folder)
        assert notebook.approve(context, "Каштан.")
        assert not notebook.approve(context, "Каштан.")
        assert len(Notebook(folder).examples) == 1
        checkpoints = Path(folder) / "checkpoints"
        model = Sputnik(checkpoints, BASE_MODEL)
        assert model.answer(context)
        before = [p.detach().clone() for p in model.model.parameters() if p.requires_grad]
        model.learn(notebook.examples)
        assert model.learned == 1
        assert any(not p.equal(old) for p, old in zip(
            (p for p in model.model.parameters() if p.requires_grad), before, strict=True))
        del model
        model = Sputnik(checkpoints, BASE_MODEL)
        assert model.learned == 1
        assert model.answer([{"role": "user", "content": "Какое слово было контрольным?"}])
        print("Проверено: 1 пример, 1 версия, 2 ответа, перезапуск, параметры изменились.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--selfcheck", action="store_true")
    args = parser.parse_args()
    LOCAL.mkdir(exist_ok=True)
    if args.selfcheck:
        selfcheck()
        return
    with (LOCAL / "chat.lock").open("a+b") as lock:
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            messagebox.showinfo("Спутник", "Разговор со Спутником уже открыт.")
            return
        window = tk.Tk()
        chat = Chat(window, Notebook(LOCAL))
        window.mainloop()


if __name__ == "__main__":
    main()
