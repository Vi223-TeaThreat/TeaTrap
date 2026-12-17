import argparse
import msvcrt
import os
import sys
import tempfile
import traceback
from pathlib import Path
from queue import Empty, Queue
from threading import Thread
from time import perf_counter
import tkinter as tk
from tkinter import messagebox, simpledialog, ttk
from tkinter.scrolledtext import ScrolledText

from dialogue import Notebook, correction_context
from personality import PersonalityDialog


LOCAL = Path(__file__).parent / ".local"
os.environ.setdefault("HF_HOME", str(LOCAL / "model-cache"))
os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")


def worker(jobs, results, version):
    from model import Sputnik, model_paths

    started = perf_counter()

    def report(stage):
        results.put(("loading", stage))
        print(f"{perf_counter() - started:.1f} c: {stage}", file=sys.stderr, flush=True)

    try:
        model = Sputnik(*model_paths(version), report=report, memory_folder=LOCAL)
        report("Модель готова.")
        results.put(("ready", model.learned))
    except Exception as error:
        results.put(("fatal", str(error)))
        traceback.print_exc()
        return
    while True:
        action, data = jobs.get()
        try:
            if action == "answer":
                context, count = data
                replies = model.replies(
                    context, count, lambda available: results.put(("variants_progress", (available, count))),
                )
                results.put(("answer", (replies, count)))
            elif action == "edit":
                model.answer_tokens(data)
                results.put(("edit", data))
            else:
                model.learn(data)
                results.put(("learned", model.learned))
        except Exception as error:
            traceback.print_exc()
            results.put((f"{action}_error", str(error)))


class EditReply(simpledialog.Dialog):
    def __init__(self, parent, draft):
        self.draft = draft
        super().__init__(parent, "Вписать реплику")

    def body(self, frame):
        self.text = ScrolledText(frame, wrap="word", width=52, height=8, font=("Segoe UI", 11))
        self.text.pack(fill="both", expand=True)
        self.text.insert("1.0", self.draft)
        return self.text

    def apply(self):
        self.result = self.text.get("1.0", "end-1c").strip()


class Chat:
    def __init__(self, window, notebook, version=None):
        self.window = window
        self.notebook = notebook
        self.context = []
        self.draft = ""
        self.variants = []
        self.previous_draft = ""
        self.directions = []
        self.learned = 0
        self.ready = False
        self.startup_failed = False
        self.generating = False
        self.training = False
        self.failed = False
        self.jobs, self.results = Queue(), Queue()

        version_title = {"4b": " · Qwen3 4B", "8b": " · Qwen3 8B"}.get(version, "")
        window.title("Разговор со Спутником" + version_title)
        frame = ttk.Frame(window, padding=16)
        frame.pack(fill="both", expand=True)
        frame.columnconfigure(0, weight=1)
        frame.rowconfigure(1, weight=1)
        self.status = tk.StringVar(value="Открываю локальную модель…")
        ttk.Label(frame, textvariable=self.status, wraplength=430).grid(row=0, sticky="w", pady=(0, 10))
        self.transcript = ScrolledText(frame, wrap="word", state="disabled", font=("Segoe UI", 11))
        self.transcript.grid(row=1, sticky="nsew")
        options = ttk.Frame(frame)
        options.grid(row=2, sticky="ew", pady=(8, 0))
        self.three_variants = tk.BooleanVar(value=True)
        self.variants_toggle = ttk.Checkbutton(options, text="Три варианта", variable=self.three_variants)
        self.variants_toggle.pack(side="left")
        self.variant_buttons = [
            ttk.Button(options, text=f"Выбрать {index + 1}", command=lambda i=index: self.choose_variant(i))
            for index in range(3)
        ]
        actions = ttk.Frame(frame)
        actions.grid(row=3, sticky="ew", pady=8)
        self.approve_button = ttk.Button(actions, text="Это он", command=self.approve)
        self.correct_button = ttk.Button(actions, text="Поправить ответ", command=self.correct)
        self.edit_button = ttk.Button(actions, text="Вписать реплику", command=self.edit)
        self.retry_button = ttk.Button(actions, text="Повторить обучение", command=self.learn)
        self.new_button = ttk.Button(actions, text="Новый разговор", command=self.new_chat)
        self.personality_button = ttk.Button(actions, text="Личность", command=self.open_personality)
        for column, button in enumerate((self.approve_button, self.correct_button, self.edit_button)):
            button.grid(row=0, column=column, sticky="w", padx=(0, 6))
        self.retry_button.grid(row=1, column=0, sticky="w", padx=(0, 6), pady=(5, 0))
        self.personality_button.grid(row=1, column=1, sticky="w", padx=(0, 6), pady=(5, 0))
        self.new_button.grid(row=1, column=2, sticky="w", pady=(5, 0))
        composer = ttk.Frame(frame)
        composer.grid(row=4, sticky="ew")
        self.entry = ttk.Entry(composer, font=("Segoe UI", 11))
        self.entry.pack(side="left", fill="x", expand=True)
        self.entry.bind("<Return>", self.send)
        self.send_button = ttk.Button(composer, text="Сказать", command=self.send)
        self.send_button.pack(side="left", padx=(8, 0))
        window.update_idletasks()
        variants_width = self.variants_toggle.winfo_reqwidth() + sum(
            button.winfo_reqwidth() + 8 for button in self.variant_buttons
        )
        min_width = max(590, max(actions.winfo_reqwidth(), variants_width) + 32)
        min_height = max(400, frame.winfo_reqheight() - self.transcript.winfo_reqheight() + 120)
        window.minsize(min_width, min_height)
        width = max(min_width, min(860, int(window.winfo_screenwidth() * 0.9)))
        height = max(min_height, min(680, int(window.winfo_screenheight() * 0.85)))
        window.geometry(f"{width}x{height}")
        self.entry.focus_set()
        self.refresh()
        Thread(target=worker, args=(self.jobs, self.results, version), daemon=True).start()
        window.after(100, self.poll)

    def open_personality(self):
        try:
            PersonalityDialog(self.window, self.notebook.folder / "personality.json")
        except (OSError, ValueError) as error:
            messagebox.showerror("Личность Спутника", str(error), parent=self.window)

    def refresh(self):
        available = self.ready and not self.generating
        can_review = available and bool(self.draft)
        can_send = not self.generating and not self.startup_failed and not self.variants
        self.send_button.state(["!disabled" if can_send else "disabled"])
        self.variants_toggle.state(["disabled" if self.generating else "!disabled"])
        for index, button in enumerate(self.variant_buttons):
            if index < len(self.variants):
                button.pack(side="left", padx=(8, 0))
            else:
                button.pack_forget()
        self.new_button.state(["!disabled" if available else "disabled"])
        self.correct_button.state(["!disabled" if can_review else "disabled"])
        self.edit_button.state(["!disabled" if can_review else "disabled"])
        self.approve_button.state(["!disabled" if can_review else "disabled"])
        self.retry_button.state(["!disabled" if available and self.failed else "disabled"])

    def write(self, text):
        self.transcript.configure(state="normal")
        self.transcript.insert("end", text + "\n\n")
        self.transcript.see("end")
        self.transcript.configure(state="disabled")

    def send(self, _event=None):
        if self.generating or self.startup_failed or self.variants:
            return
        text = self.entry.get().strip()
        if not text:
            return
        self.directions.clear()
        if self.draft:
            self.context.append({"role": "assistant", "content": self.draft})
            self.draft = ""
        self.context.append({"role": "user", "content": text})
        self.entry.delete(0, "end")
        self.write(f"Ты: {text}")
        if self.ready:
            self.ask(self.context.copy())
        else:
            self.generating = True
            self.status.set("Сообщение принято. Спутник ответит после загрузки…")
            self.refresh()

    def ask(self, context):
        self.generating = True
        if not self.training:
            self.status.set("Спутник думает…")
        count = 3 if self.three_variants.get() else 1
        self.jobs.put(("answer", (context, count)))
        self.refresh()

    def choose_variant(self, index):
        self.draft = self.variants[index]
        self.variants.clear()
        self.write(f"Спутник (вариант {index + 1}): {self.draft}")
        self.refresh()
        self.entry.focus_set()

    def correct(self):
        direction = simpledialog.askstring("Поправить ответ", "Что изменить в последней реплике Спутника?",
                                          parent=self.window)
        if not direction or not direction.strip():
            return
        self.directions.append(direction.strip())
        self.write(f"Твоя правка: {self.directions[-1]}")
        self.previous_draft, self.draft = self.draft, ""
        self.ask(correction_context(self.context, self.directions))

    def edit(self):
        text = EditReply(self.window, self.draft).result
        if text and text != self.draft:
            self.generating = True
            self.jobs.put(("edit", text))
            self.refresh()

    def approve(self):
        try:
            added = self.notebook.approve(self.context.copy(), self.draft)
        except (OSError, ValueError) as error:
            messagebox.showerror("Реплика не сохранена", str(error), parent=self.window)
            return
        self.context.append({"role": "assistant", "content": self.draft})
        self.draft = ""
        self.directions.clear()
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
        self.variants.clear()
        self.directions.clear()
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
                self.startup_failed = True
                if self.generating:
                    self.entry.insert(0, self.context.pop()["content"])
                    self.generating = False
                self.status.set("Не удалось открыть модель.")
                messagebox.showerror("Запуск Спутника", result, parent=self.window)
            elif action == "loading":
                if result != "Модель готова.":
                    suffix = " Сообщение ждёт ответа." if self.generating else ""
                    self.status.set(result + suffix)
            elif action == "ready":
                self.learned = result
                self.ready = True
                self.status.set(f"Передано в обучение: {self.learned}")
                self.learn()
                if self.generating:
                    self.ask(self.context.copy())
            elif action == "variants_progress":
                available, requested = result
                self.status.set(f"Спутник готовит варианты… {available} из {requested}")
            elif action in ("answer", "answer_error"):
                self.generating = False
                if action == "answer":
                    replies, requested = result
                    if len(replies) == 1:
                        self.draft = replies[0]
                        self.write(f"Спутник: {self.draft}")
                    else:
                        self.variants = replies
                        if len(replies) < requested:
                            self.write("Спутник подготовил меньше трёх разных реплик.")
                        for index, reply in enumerate(replies, 1):
                            self.write(f"Вариант {index}: {reply}")
                else:
                    self.write(f"Не получилось ответить. {result}")
                    if self.previous_draft:
                        self.draft = self.previous_draft
                        self.directions.pop()
                    else:
                        question = self.context.pop()["content"]
                        self.entry.insert(0, question)
                self.previous_draft = ""
                if not self.training and not self.failed:
                    self.status.set(f"Передано в обучение: {self.learned}")
            elif action in ("edit", "edit_error"):
                self.generating = False
                if action == "edit":
                    self.draft = result
                    self.write(f"Спутник (твоя версия): {result}")
                else:
                    messagebox.showerror("Реплика не обновлена", result, parent=self.window)
            elif action == "learned":
                self.learned = result
                self.training = False
                self.status.set(f"Передано в обучение: {self.learned}")
                self.learn()
            elif action == "learn_error":
                self.training = False
                self.failed = True
                self.status.set(f"Обучение прервалось. Передано в обучение: {self.learned}")
                messagebox.showerror("Обучение Спутника", result, parent=self.window)
            self.refresh()
        self.window.after(100, self.poll)


def selfcheck(version=None):
    from dialogue import approved_preferences, conflicts_with_preferences, has_unrequested_script, preference_conflict
    from model import Sputnik, model_paths

    question = {"role": "user", "content": "привет, любишь арбузы?"}
    bad = "Нет, я люблю арбузы, я просто супер люблю их!"
    reference = [{"context": [question], "answer": "Я обожаю арбузы настолько, что я сам арбуз."}]
    assert preference_conflict(question["content"], bad)
    assert not preference_conflict(question["content"], "Нет, я не люблю арбузы, мне нравятся дыни.")
    assert approved_preferences(reference) == ["Я обожаю арбузы."]
    missing = "Нет, я же спутник, у меня нет вкусовых предпочтений."
    assert conflicts_with_preferences(missing, approved_preferences(reference))
    assert conflicts_with_preferences("Нет, я же спутник, у меня нет вкусов.", approved_preferences(reference))
    assert not conflicts_with_preferences(missing, [])
    assert not conflicts_with_preferences("Я обожаю арбузы, а дыни не люблю.", approved_preferences(reference))
    assert has_unrequested_script("Конечно, я просто не могу想象арбуз без него!", question["content"])
    assert not has_unrequested_script("Да, я люблю арбузы! 🍉", question["content"])
    assert not has_unrequested_script("«想象» означает «воображать».", "Что значит 想象?")

    _, base = model_paths(version)

    context = [{"role": "user", "content": "Назови контрольное слово."}]
    with tempfile.TemporaryDirectory(dir=LOCAL) as folder:
        notebook = Notebook(folder)
        assert notebook.approve(context, "Каштан.")
        assert not notebook.approve(context, "Каштан.")
        assert len(Notebook(folder).examples) == 1
        checkpoints = Path(folder) / "checkpoints"
        model = Sputnik(checkpoints, base)
        assert model.answer(context)
        before = [p.detach().clone() for p in model.model.parameters() if p.requires_grad]
        started = perf_counter()
        model.learn(notebook.examples)
        training_seconds = perf_counter() - started
        assert model.learned == 1
        assert any(not p.equal(old) for p, old in zip(
            (p for p in model.model.parameters() if p.requires_grad), before, strict=True))
        del model
        model = Sputnik(checkpoints, base)
        assert model.learned == 1
        assert model.answer([{"role": "user", "content": "Какое слово было контрольным?"}])
        print("Проверено: 1 пример, 1 версия, 2 ответа, перезапуск, параметры изменились.")
        peak_mib = model.torch.cuda.max_memory_reserved() / 2**20
        print(f"Обучение: {training_seconds:.1f} с. Пик выделенной видеопамяти: {peak_mib:.0f} МиБ.")


def main():
    from model import default_model

    parser = argparse.ArgumentParser()
    parser.add_argument("--selfcheck", action="store_true")
    parser.add_argument("--model", choices=("1.5b", "4b", "8b"))
    args = parser.parse_args()
    LOCAL.mkdir(exist_ok=True)
    if args.selfcheck:
        selfcheck(args.model)
        return
    version = args.model or default_model()
    with (LOCAL / "chat.lock").open("a+b") as lock:
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            messagebox.showinfo("Спутник", "Разговор со Спутником уже открыт.")
            return
        window = tk.Tk()
        chat = Chat(window, Notebook(LOCAL), version)
        window.mainloop()


if __name__ == "__main__":
    if sys.stdout is None or sys.stderr is None:
        LOCAL.mkdir(exist_ok=True)
        with (LOCAL / "startup.log").open("a", encoding="utf-8", buffering=1) as log:
            sys.stdout = sys.stderr = log
            main()
    else:
        main()
