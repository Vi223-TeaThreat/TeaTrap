import json
import tkinter as tk
from tkinter import messagebox, simpledialog, ttk
from tkinter.scrolledtext import ScrolledText

from dialogue import save_json


FIELDS = ("name", "low", "high")
DESCRIPTION_LIMIT = 1200
LABELS = ("Характеристика", "−5", "+5")
UNSET = "Не задано"
SCORES = {UNSET: None, **{f"{n:+d}" if n > 0 else str(n): n for n in range(-5, 6)}}
STARTER_SCALES = (
    ("Открытость", "Патологически скрытный", "Словно открытая миру книга"),
    ("Доверчивость", "Повсюду ждёт подвоха", "Верит первому встречному"),
    ("Прямота", "Говорит одними намёками", "Говорит всё в лоб"),
    ("Лукавство", "Не играет словами", "Вечно водит за нос"),
    ("Игривость", "Всегда предельно серьёзен", "Всё превращает в игру"),
    ("Теплота", "Держит ледяную дистанцию", "Встречает как родного"),
    ("Эмпатия", "Не замечает чужих чувств", "Чуток к любой перемене"),
    ("Привязчивость", "Легко прощается со всеми", "С трудом отпускает близких"),
    ("Самостоятельность", "Ждёт чужого решения", "Всё решает сам"),
    ("Готовность помогать", "Никогда не вмешивается", "Помогает даже без просьбы"),
    ("Любопытство", "К новому равнодушен", "Суёт нос в каждую тайну"),
    ("Смелость", "Отступает при угрозе", "Идёт навстречу опасности"),
    ("Терпение", "Требует всего сейчас", "Готов ждать сколько угодно"),
    ("Самообладание", "Вспыхивает от мелочи", "Невозмутим даже в беде"),
    ("Импульсивность", "Всё обдумывает заранее", "Сперва делает, потом думает"),
    ("Упрямство", "Уступает при первом споре", "Стоит на своём до конца"),
    ("Жажда контроля", "Даёт всему идти своим ходом", "Хочет решать за всех"),
    ("Гордость", "Позволяет себя унижать", "Не сносит ни малейшей обиды"),
    ("Злопамятность", "Легко отпускает обиду", "Годами помнит обиды"),
    ("Щедрость", "Держится за каждую мелочь", "Отдаёт даже самое ценное"),
    ("Верность слову", "Легко нарушает обещания", "Держит слово любой ценой"),
    ("Уважение к правилам", "Презирает любые правила", "Следует любому правилу"),
    ("Оптимизм", "Всегда ждёт худшего", "Везде видит надежду"),
    ("Тяга к новизне", "Цепляется за привычное", "Живёт ради перемен"),
    ("Соперничество", "Равнодушен к первенству", "Во всём хочет победить"),
)


def score_label(value):
    return next(label for label, number in SCORES.items() if number == value)


def load_profile(path):
    profile = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {"traits": [], "scales": []}
    if not profile.get("expanded_scales"):
        existing = {scale["name"].casefold() for scale in profile["scales"]}
        profile["scales"].extend(
            {"name": name, "low": low, "high": high, "score": None}
            for name, low, high in STARTER_SCALES if name.casefold() not in existing
        )
        profile["expanded_scales"] = True
    return profile


class ScaleDialog(simpledialog.Dialog):
    def __init__(self, parent, scale, other_names):
        self.scale = scale
        self.other_names = other_names
        super().__init__(parent, "Настроить характеристику")

    def body(self, frame):
        self.entries = {}
        for row, (key, label) in enumerate(zip(FIELDS, LABELS, strict=True)):
            ttk.Label(frame, text=label).grid(row=row, column=0, sticky="w", padx=8, pady=4)
            entry = ttk.Entry(frame, width=38)
            entry.insert(0, self.scale.get(key, ""))
            entry.grid(row=row, column=1, sticky="ew", padx=8, pady=4)
            self.entries[key] = entry
        ttk.Label(frame, text="Степень").grid(row=3, column=0, sticky="w", padx=8, pady=4)
        self.score = ttk.Combobox(frame, values=tuple(SCORES), state="readonly", width=16)
        self.score.set(score_label(self.scale.get("score")))
        self.score.grid(row=3, column=1, sticky="w", padx=8, pady=4)
        return self.entries["name"]

    def validate(self):
        name = self.entries["name"].get().strip()
        if not name or name.casefold() in self.other_names:
            messagebox.showwarning("Характеристика", "Введи новое непустое название.", parent=self)
            return False
        return True

    def apply(self):
        self.result = {key: entry.get().strip() for key, entry in self.entries.items()}
        self.result["score"] = SCORES[self.score.get()]


class PersonalityDialog(simpledialog.Dialog):
    def __init__(self, parent, path):
        self.path = path
        self.profile = load_profile(path)
        super().__init__(parent, "Личность Спутника")

    def body(self, frame):
        ttk.Label(frame, text="Краткое описание для участников обучения").pack(anchor="w", pady=(0, 4))
        self.description = ScrolledText(frame, wrap="word", height=4, width=64, font=("Segoe UI", 11))
        self.description.pack(fill="x", pady=(0, 8))
        self.description.insert("1.0", self.profile.get("description", ""))
        ttk.Label(frame, text="Отличительные черты · по одной на строку").pack(anchor="w", pady=(0, 4))
        self.traits = ScrolledText(frame, wrap="word", height=5, width=64, font=("Segoe UI", 11))
        self.traits.pack(fill="x")
        self.traits.insert("1.0", "\n".join(self.profile["traits"]))
        ttk.Label(frame, text="Характеристики личности").pack(anchor="w", pady=(12, 4))
        table_frame = ttk.Frame(frame)
        table_frame.pack(fill="both", expand=True)
        columns = ("name", "low", "score", "high")
        self.table = ttk.Treeview(table_frame, columns=columns, show="headings", selectmode="browse", height=7)
        for key, title, width in zip(columns, ("Характеристика", "−5", "Степень", "+5"),
                                     (136, 166, 100, 185), strict=True):
            self.table.heading(key, text=title)
            self.table.column(key, width=width, stretch=key != "score")
        scrollbar = ttk.Scrollbar(table_frame, orient="vertical", command=self.table.yview)
        self.table.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        self.table.pack(side="left", fill="both", expand=True)
        self.table.bind("<Double-1>", lambda event: self.edit_scale() if self.table.identify_row(event.y) else None)
        actions = ttk.Frame(frame)
        actions.pack(anchor="w", pady=(8, 0))
        ttk.Button(actions, text="Добавить шкалу", command=lambda: self.edit_scale(add=True)).pack(side="left")
        ttk.Button(actions, text="Изменить шкалу", command=self.edit_scale).pack(side="left", padx=6)
        ttk.Button(actions, text="Удалить шкалу", command=self.remove_scale).pack(side="left")
        self.refresh()
        return self.description

    def buttonbox(self):
        buttons = ttk.Frame(self, padding=(8, 4, 8, 8))
        buttons.pack(anchor="e")
        ttk.Button(buttons, text="Сохранить", command=self.ok).pack(side="left")
        ttk.Button(buttons, text="Отмена", command=self.cancel).pack(side="left", padx=(6, 0))
        self.bind("<Escape>", self.cancel)

    def refresh(self):
        self.table.delete(*self.table.get_children())
        for index, scale in enumerate(self.profile["scales"]):
            self.table.insert("", "end", iid=str(index), values=(
                scale["name"], scale["low"], score_label(scale["score"]), scale["high"],
            ))

    def edit_scale(self, add=False):
        selected = self.table.selection()
        if not add and not selected:
            return
        scales = self.profile["scales"]
        index = len(scales) if add else int(selected[0])
        names = {scale["name"].casefold() for i, scale in enumerate(scales) if i != index}
        result = ScaleDialog(self, {} if add else scales[index], names).result
        if result is not None:
            scales[index:index + 1] = [result]
            self.refresh()
            self.table.selection_set(str(index))

    def remove_scale(self):
        selected = self.table.selection()
        if selected:
            del self.profile["scales"][int(selected[0])]
            self.refresh()

    def validate(self):
        description = self.description.get("1.0", "end-1c").strip()
        if len(description) > DESCRIPTION_LIMIT:
            messagebox.showwarning(
                "Краткое описание", f"Сократи описание до {DESCRIPTION_LIMIT} знаков.", parent=self
            )
            return False
        self.profile["description"] = description
        lines = self.traits.get("1.0", "end-1c").splitlines()
        self.profile["traits"] = [line.strip() for line in lines if line.strip()]
        try:
            save_json(self.path, self.profile)
        except OSError as error:
            messagebox.showerror("Профиль не сохранён", str(error), parent=self)
            return False
        return True
