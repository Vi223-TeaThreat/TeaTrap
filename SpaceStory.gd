extends Node

const LevelsData = preload("res://Levels.gd")
const PlantsData = preload("res://Plants.gd")
const Book = preload("res://DialogueBook.gd")
const Editor = preload("res://DialogueEditor.gd")

const PROGRESS_PATH := "user://story.cfg"
const META_KEY := "story_level"
const CHECK_EVERY: float = 0.5
const NOTE_SECS: float = 2.5
const ARM_SECS: float = 3.0

enum {IDLE, TALK, PLAY, WON, LOST}

var main: Node3D
var level: Dictionary = {}
var stock: Dictionary = {}
var state: int = IDLE
var focus: Vector3 = Vector3.ZERO
var testing: bool = false
var _touch_start: int = 0
var _shut_start: int = 0
var _check_in: float = 0.0
var _passed: Dictionary = {}
var _note: String = ""
var _note_left: float = 0.0
var _armed: Dictionary = {}
var _levels_open := false
var _dialogues := Book.new()
var _editor: Editor
var _panel: PanelContainer
var _panel_row: HBoxContainer
var _goal_hud: VBoxContainer
var _note_label: Label
var _talk_layer: CanvasLayer
var _talk_panel: PanelContainer
var _talk_lines: Array = []
var _talk_page: int = 0
var _talk_end: Array = []


func setup(main_ref: Node3D, bench: bool, args: PackedStringArray) -> void:
	main = main_ref
	_load_progress()
	var id: String = ""
	if "--storybench" in args:
		testing = true
		id = _level_arg(args, String(LevelsData.LEVELS[0]["id"]))
	elif "--joinbench" in args:
		testing = true
		id = _level_arg(args, "shelf")
	elif "--islandcheck" in args or "--bakeislands" in args:
		testing = true
		id = _level_arg(args, String(LevelsData.LEVELS[0]["id"]))
	elif "--zoomcheck" in args and not "--free" in args:
		testing = true
		id = _level_arg(args, String(LevelsData.LEVELS[0]["id"]))
	elif not bench:
		# ИГРА НАЧИНАЕТСЯ С СЮЖЕТНОГО УРОВНЯ, А НЕ С ПЕСОЧНИЦЫ (её решение
		# 02.10.2026). Прежде по умолчанию стоял свободный остров, и в сюжет
		# надо было входить ключом.
		#
		# ЧЕМ «ЗАПУСК ИГРЫ» ОТЛИЧАЕТСЯ ОТ «ПЕРЕЗАПУСКА СЦЕНЫ»: уровень
		# перезапускает сцену (`restart`, `leave`, `start_level`), и выбор надо
		# пронести через перезапуск, иначе «на свободный остров» тут же вернуло
		# бы в уровень. Проносится он пометкой у движка, и ПУСТАЯ ПОМЕТКА — тоже
		# выбор: это и значит «игрок ушёл на свободный остров». Поэтому
		# спрашиваем не значение, а ЕСТЬ ЛИ ПОМЕТКА ВООБЩЕ.
		var kept: String = String(Engine.get_meta(META_KEY, "")) \
			if Engine.has_meta(META_KEY) else _first_unpassed()
		id = _level_arg(args, kept)
		Engine.set_meta(META_KEY, id)
	level = LevelsData.find(id)


# С КАКОГО УРОВНЯ НАЧИНАТЬ. Первый непройденный; пройдены все — снова первый:
# свободный остров рядом, в него уводит кнопка из разговора, а вот забыть, чем
# игра начинается, нельзя.
func _first_unpassed() -> String:
	for item in LevelsData.LEVELS:
		if goal_exists(item) and not _passed.has(String(item["id"])):
			return String(item["id"])
	return String(LevelsData.LEVELS[0]["id"])


func goal_exists(lv: Dictionary) -> bool:
	var born: String = String(lv.get("goal", {}).get("born", ""))
	if not PlantsData.ITEMS.has(born):
		return false
	for rule in PlantsData.MEETS:
		if String(rule["born"]) == born:
			return true
	return false


func goal_name() -> String:
	if level.has("goal_name"):
		return String(level["goal_name"])
	return String(PlantsData.ITEMS[String(level["goal"]["born"])]["name"]).to_lower()


func _level_arg(args: PackedStringArray, fallback: String) -> String:
	for a in args:
		if a.begins_with("--level="):
			var tail: String = a.substr(8)
			if LevelsData.index_of(tail) >= 0:
				return tail
			print("Острова «", tail, "» нет; беру ", "свободный остров" if fallback == "" else fallback)
	return fallback


func active() -> bool:
	return not level.is_empty()


func allows(id: String) -> bool:
	return active() and (level.get("tools", []) as Array).has(id)


func island_seed() -> int:
	return int(level.get("seed", main.WORLD_SEED))


# РАДИУС ОСТРОВА ЭТОГО УРОВНЯ (её решение 02.10.2026). Нет в карточке — остров
# обычный, как на свободном.
func island_radius() -> float:
	return float(level.get("island", main.ISLAND_RADIUS))


func land_radius() -> float:
	return float(level.get("land", -1.0))


func number() -> int:
	return LevelsData.index_of(String(level.get("id", ""))) + 1


func begin() -> void:
	stock = (level.get("stock", {}) as Dictionary).duplicate()
	_touch_start = main.plants.meet_stats().x
	_shut_start = main.plants.meet_shut()
	var view: Dictionary = level.get("view", {})
	main.target_pivot = focus + Vector3(0.0, float(view.get("lift", 1.5)), 0.0)
	main.target_yaw = float(view.get("yaw", main.target_yaw))
	main.target_pitch = float(view.get("pitch", main.target_pitch))
	main.target_zoom = float(view.get("zoom", main.target_zoom))
	if level.has("weather"):
		main.weather.set_now(String(level["weather"]))
	if level.has("hour"):
		main.weather.set_hour(float(level["hour"]))
	for i in range(main.SPEEDS.size()):
		if is_equal_approx(float(main.SPEEDS[i]["value"]), 1.0):
			main._set_time_scale(i)
	for id in level.get("tools", []):
		if PlantsData.is_plant(String(id)):
			main._select_tool(String(id))
			break
	state = TALK
	var lines := _dialogues.lines(level, "start")
	if not goal_exists(level):
		lines.append_array(_dialogues.lines(level, "draft"))
	if lines.is_empty():
		_play()
	else:
		_talk(Array(lines), [["начать", _play]])


func can_plant(id: String) -> bool:
	if state == IDLE or state == TALK:
		note("сначала дослушай")
		return false
	if state == LOST:
		return false
	if int(stock.get(id, 0)) <= 0:
		note("семена «%s» кончились" % String(PlantsData.ITEMS[id]["name"]))
		return false
	return true


func planted(id: String) -> void:
	stock[id] = int(stock.get(id, 0)) - 1
	main._refresh_toolbar()


func refused() -> void:
	note("сюда не сесть — тесно или круто")


func may_undo() -> bool:
	return state == PLAY


# ИДЁТ ЛИ РАЗГОВОР ПРЯМО СЕЙЧАС. Спрашивает метка находки (`_update_find` в
# `SpaceMain`): её часы стоят, пока спутник говорит, — иначе метка догорала бы
# за чтением победного разговора и гасла ровно к тому мигу, когда игрок наконец
# поднимет глаза на остров.
func talking() -> bool:
	return _talk_layer != null


func unplant(pid: int, id: String) -> void:
	main.plants.remove_organism(pid)
	stock[id] = int(stock.get(id, 0)) + 1
	main._refresh_toolbar()


func note(text: String) -> void:
	_note = text
	_note_left = NOTE_SECS
	refresh()


func check() -> void:
	if state != PLAY or main.plants == null:
		return
	if not goal_exists(level):
		refresh()
	elif _goal_met():
		_win()
	elif _stock_left() == 0 and main.plants.live_count() == 0:
		_lose()
	else:
		refresh()


func _process(delta: float) -> void:
	if _note_left > 0.0:
		_note_left -= delta
		if _note_left <= 0.0:
			_note = ""
			refresh()
	if state != PLAY:
		return
	_check_in -= delta
	if _check_in > 0.0:
		return
	_check_in = CHECK_EVERY
	check()


func _goal_count() -> int:
	return main._plant_count(String(level["goal"]["born"]), int(level["goal"].get("stage", 1)))


func _goal_met() -> bool:
	return _goal_count() >= int(level["goal"].get("count", 1))


func _stock_left() -> int:
	var left := 0
	for id in stock:
		left += maxi(0, int(stock[id]))
	return left


func _win() -> void:
	state = WON
	_passed[String(level["id"])] = true
	if not testing:
		_save_progress()
	if level["goal"].has("stage"):
		for p in main.plants.patches.values():
			if p["id"] == level["goal"]["born"] and main._plant_meets_stage(p, int(level["goal"]["stage"])):
				main.mark_find(p["pos"])
				break
	refresh()
	_talk(Array(_dialogues.lines(level, "win")), [["остаться", _talk_close],
		["на свободный остров", leave]])


func _lose() -> void:
	state = LOST
	var touched: bool = main.plants.meet_stats().x > _touch_start
	refresh()
	# ПРОИГРЫШ ОБЪЯСНЯЕТСЯ ЧЕСТНО (её решение 09.10.2026): встретились, но место не
	# то (у маха — тень или низина) — это третья причина, а не невезение.
	var why: String = "lose_luck" if touched else "lose_apart"
	if main.plants.meet_shut() > _shut_start and _dialogues.has_dialogue(level, "lose_place"):
		why = "lose_place"
	_talk(Array(_dialogues.lines(level, why)),
		[["заново", restart], ["на свободный остров", leave]])


func _play() -> void:
	_talk_close()
	state = PLAY
	_check_in = CHECK_EVERY
	refresh()


func lost_by_luck() -> bool:
	return state == LOST and main.plants.meet_stats().x > _touch_start


func lost_by_place() -> bool:
	return state == LOST and main.plants.meet_shut() > _shut_start


func start_level(id: String) -> void:
	Engine.set_meta(META_KEY, id)
	get_tree().reload_current_scene()


func restart() -> void:
	get_tree().reload_current_scene()


func leave() -> void:
	# ПОМЕТКУ НЕ СНИМАЕМ, А ОЧИЩАЕМ. Снятая пометка значит «игра только
	# запущена», и перезапуск сцены тут же вернул бы игрока в уровень; пустая —
	# «он сам ушёл на свободный остров». См. `setup`.
	Engine.set_meta(META_KEY, "")
	get_tree().reload_current_scene()


func _load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROGRESS_PATH) != OK or not cfg.has_section("passed"):
		return
	for key in cfg.get_section_keys("passed"):
		_passed[key] = true


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	for key in _passed:
		cfg.set_value("passed", key, true)
	cfg.save(PROGRESS_PATH)


func _label(text: String, size: int, alpha: float) -> Label:
	var label := Label.new()
	label.text = text
	label.modulate = Color(1, 1, 1, alpha)
	label.add_theme_font_size_override("font_size", main.ui_px(size))
	return label


func _menu_button(font_size: int = -1) -> Button:
	var button: Button = main._list_button(font_size, true)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return button


func build_panel(layer: CanvasLayer) -> void:
	var open: bool = bool(main.menu_open.get("story", true))
	var panel := PanelContainer.new()
	_panel = panel
	panel.add_theme_stylebox_override("panel", main._glass_box())
	main._glass_panel(panel)
	var row := HBoxContainer.new()
	_panel_row = row
	row.anchor_right = 1.0
	row.offset_right = -12
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", main.ui_px(12))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(row)
	if active():
		_build_hud(row)
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(panel)
	place()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	panel.add_child(column)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", main.ui_px(4))
	column.add_child(head)
	var menu: Button = main._icon_button("story")
	menu.text = "Меню"
	menu.alignment = HORIZONTAL_ALIGNMENT_LEFT
	menu.add_theme_font_size_override("font_size", main.ui_px(main.UI_FONT + 1))
	head.add_child(menu)
	var body := VBoxContainer.new()
	body.visible = open
	main._portrait_scroll(column, body, 0.12)
	main.menu_bodies["story"] = body
	var levels_button: Button = _menu_button()
	levels_button.name = "LevelsToggle"
	levels_button.text = "Уровни"
	levels_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var closed_icon: Texture2D = main._icon_texture("levels_right", main.ui_px(1))
	var open_icon: Texture2D = main._icon_texture("levels_down", main.ui_px(1))
	levels_button.icon = open_icon if _levels_open else closed_icon
	body.add_child(levels_button)
	var levels := VBoxContainer.new()
	levels.name = "LevelList"
	levels.visible = _levels_open
	body.add_child(levels)
	_build_list(levels)
	levels_button.pressed.connect(func():
		_levels_open = not _levels_open
		levels.visible = _levels_open
		levels_button.icon = open_icon if _levels_open else closed_icon)
	_build_garden_actions(body)
	if active():
		_build_island_actions(body)
	var edit: Button = _menu_button()
	edit.text = "Редактор диалогов"
	edit.pressed.connect(_open_dialogue_editor)
	body.add_child(edit)
	if not OS.has_feature("web"):
		var quit: Button = _menu_button()
		quit.text = "Выйти из игры"
		quit.modulate.a = 0.78
		quit.tooltip_text = "Закрыть игру. Несохранённый сад пропадёт"
		quit.pressed.connect(func():
			if _armed_again("quit", quit, "Выйти из игры"):
				get_tree().quit())
		body.add_child(quit)
	refresh()


func _open_dialogue_editor() -> void:
	if is_instance_valid(_editor):
		return
	_editor = Editor.new()
	_editor.hide()
	_editor.book = _dialogues
	add_child(_editor)
	if active():
		_editor.select_island(number() - 1)
	var available := Vector2i(main.get_viewport().get_visible_rect().size) - Vector2i(24, 24)
	_editor.popup_centered(Vector2i(720, 480).min(available))


func _build_list(body: VBoxContainer) -> void:
	for i in range(LevelsData.LEVELS.size()):
		var lv: Dictionary = LevelsData.LEVELS[i]
		var id: String = String(lv["id"])
		var b: Button = _menu_button(main.UI_FONT - 1)
		var text: String = "%d. %s" % [i + 1, String(lv["name"])]
		if not goal_exists(lv):
			text += " — заготовка"
			b.modulate = Color(1, 1, 1, 0.6)
		elif _passed.has(id):
			text += " — пройден"
		b.text = text
		b.tooltip_text = "Начать остров. Несохранённый сад пропадёт" if goal_exists(lv) \
			else "Остров-заготовка: нужного гибрида ещё нет в игре. Посмотреть можно, пройти нельзя"
		b.pressed.connect(_pick_level.bind(id, b, text))
		body.add_child(b)


func _pick_level(id: String, b: Button, text: String) -> void:
	if _armed_again(id, b, text):
		start_level(id)


func _armed_again(key: String, b: Button, text: String) -> bool:
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if now - float(_armed.get(key, -10.0)) < ARM_SECS:
		return true
	_armed[key] = now
	b.text = text + " — точно?" if not text.begins_with(" ") else " точно? "
	get_tree().create_timer(ARM_SECS).timeout.connect(b.set_text.bind(text))
	return false


func _build_hud(row: HBoxContainer) -> void:
	_goal_hud = VBoxContainer.new()
	_goal_hud.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_goal_hud)
	_goal_hud.add_child(_label(String(level["name"]), main.UI_FONT_SMALL + 1, 1.0))
	_goal_hud.add_child(_label("цель: " + String(level.get("goal_text", "")),
		main.UI_FONT_SMALL, 0.9))
	_note_label = _label("", main.UI_FONT_SMALL, 1.0)
	_note_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
	_goal_hud.add_child(_note_label)
	for label in _goal_hud.get_children():
		if main._portrait_touch_ui():
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			label.custom_minimum_size.x = main.get_viewport().get_visible_rect().size.x * 0.35
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", main.ui_px(2))


func _build_garden_actions(body: VBoxContainer) -> void:
	# СОХРАНИТЬ ПРОГРЕСС — РУКОЙ, И ТОЛЬКО РУКОЙ (решение пользователя
	# 2026-09-01: «добавь кнопку „сохранить прогресс“; если она не нажата — не
	# сохраняй»). Сам по себе сад больше не пишется ни разу: ни по таймеру, ни
	# после мазка, ни при закрытии окна. Зато и не портится: пробуешь что
	# угодно, а вернуться всегда есть куда.
	var save_btn := _menu_button()
	save_btn.visible = not active()
	save_btn.text = "Сохранить"
	save_btn.tooltip_text = "Записать сад на диск. Само по себе не сохраняется"
	save_btn.pressed.connect(func():
		var was: bool = main._game_on
		main._game_on = true
		main._save_garden()
		main._game_on = was
		save_btn.text = "записано"
		# ПОДПИСЬ ВОЗВРАЩАЕТ САМА КНОПКА (`set_text`), а не лямбда. Панель может
		# пересобраться раньше срока — лямбда потащила бы за собой мёртвую
		# кнопку и движок ругался бы в отладчик; у подписки на метод связь
		# рвётся вместе с кнопкой, сама собой.
		get_tree().create_timer(2.0).timeout.connect(
			save_btn.set_text.bind("Сохранить")))
	body.add_child(save_btn)

	# СНИМОК ЭКРАНА — отдельной кнопкой (решение пользователя 2026-09-01,
	# «критически важно для демо»). Кадр кладётся В ПАПКУ ИЗОБРАЖЕНИЙ
	# пользователя, а не в user:// — из user:// его в демо никто не достанет.
	var shot_btn := _menu_button()
	shot_btn.text = "Снимок"
	shot_btn.tooltip_text = "Сохранить кадр в папку «Изображения»"
	shot_btn.pressed.connect(func():
		var mark: String = await main._save_shot()
		shot_btn.text = "%s" % mark
		get_tree().create_timer(2.5).timeout.connect(
			shot_btn.set_text.bind("Снимок")))
	body.add_child(shot_btn)

	# НАЧАТЬ ЗАНОВО. Стирает сохранённый сад и перечитывает сцену. Действие
	# необратимое, поэтому кнопка переспрашивает сама: первое нажатие меняет
	# подпись на «точно?», второе в ближайшие три секунды — выполняет.
	var rb := _menu_button()
	rb.visible = not active()
	rb.text = "Заново"
	rb.tooltip_text = "Стереть сад и начать остров заново"
	var armed: Array = [-10.0]
	rb.pressed.connect(func():
		var now: float = float(Time.get_ticks_msec()) / 1000.0
		if now - armed[0] < 3.0:
			main._reset_garden()
		else:
			armed[0] = now
			rb.text = "точно?"
			get_tree().create_timer(3.0).timeout.connect(
				rb.set_text.bind("Заново")))
	body.add_child(rb)

	var nb := _menu_button()
	nb.visible = not active()
	nb.text = "Новый остров"
	nb.tooltip_text = "Случайное зерно: другой остров той же породы. Сад стирается"
	var armed_n: Array = [-10.0]
	nb.pressed.connect(func():
		var now: float = float(Time.get_ticks_msec()) / 1000.0
		if now - armed_n[0] < 3.0:
			main._new_island()
		else:
			armed_n[0] = now
			nb.text = "точно?"
			get_tree().create_timer(3.0).timeout.connect(
				nb.set_text.bind("Новый остров")))
	body.add_child(nb)


func _build_island_actions(body: VBoxContainer) -> void:
	var again := _menu_button()
	again.text = "Заново"
	again.tooltip_text = "Начать этот остров сначала"
	again.pressed.connect(func():
		if _armed_again("again", again, "Заново"):
			restart())
	body.add_child(again)
	var out := _menu_button()
	out.text = "Песочница"
	out.tooltip_text = "Вернуться на свободный остров"
	out.pressed.connect(func():
		if _armed_again("out", out, "Песочница"):
			leave())
	body.add_child(out)


func place() -> void:
	if _panel_row != null:
		_panel_row.offset_top = main.head_bottom + 8 * main.ui_scale


func use_level(id: String) -> void:
	level = LevelsData.find(id)


func panel_cleared() -> void:
	_panel = null
	_panel_row = null
	_goal_hud = null
	_note_label = null


func refresh() -> void:
	if not active():
		return
	if _note_label != null:
		var line: String = _note
		if line.is_empty() and level.has("hint"):
			line = String(level["hint"])
			if state == WON:
				line = "Остров пройден."
			elif state == LOST:
				if main._plant_count("liapoppy") == 0:
					line = "Сад дорос. Лиамак не появился."
				elif main._plant_count("mosspoppy") == 0:
					line = "Сад дорос. Мах не появился."
				else:
					line = "Сад дорос. Сведи гибриды ближе на открытом месте."
			elif state == PLAY:
				var stage: int = 0
				for p in main.plants.patches.values():
					if p["id"] == level["goal"]["born"] and not main.plants.is_dead(p):
						stage = maxi(stage, 1 + int(float(p["m"]) * main.plants.STAGES))
				if stage > 0:
					line = "Лимах растёт. Сейчас ступень %d." % stage
		_note_label.text = line
		_note_label.visible = not line.is_empty()


func _talk(lines: Array, end: Array) -> void:
	_talk_lines = lines
	_talk_page = 0
	_talk_end = end
	if testing or lines.is_empty():
		return
	_talk_build()


func _talk_build() -> void:
	_talk_drop()
	var ui: float = main.ui_scale
	_talk_layer = CanvasLayer.new()
	_talk_layer.visible = not main.photo_mode
	_talk_layer.layer = 2
	main.add_child(_talk_layer)
	var screen: Vector2 = main.get_viewport().get_visible_rect().size
	var portrait: bool = main._portrait_touch_ui()
	var gap: float = 12.0 if portrait else 12.0 * ui
	var left: float = 12.0
	var right: float = screen.x - 12.0
	var tools := _open_panel_size(main.toolbar_panel, "tools")
	var clock := _open_panel_size(main.time_panel, "time")
	left += tools.x
	right -= clock.x
	var under := maxf(tools.y, clock.y)
	var wide: float = minf(36.0 * float(main.UI_FONT * ui), screen.x - 24.0)
	var room: float = right - left - 2.0 * gap
	var centre: float = screen.x * 0.5
	var lift: float = 12.0
	if portrait:
		wide = room
		centre = (left + right) * 0.5
	elif room >= minf(wide, 22.0 * float(main.UI_FONT * ui)):
		wide = minf(wide, room)
		centre = (left + right) * 0.5
	else:
		lift += under + gap
	var panel := PanelContainer.new()
	_talk_panel = panel
	panel.add_theme_stylebox_override("panel", main._glass_box())
	main._glass_panel(panel)
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = centre - wide * 0.5
	panel.offset_right = centre + wide * 0.5
	panel.offset_bottom = -lift
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_talk_layer.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", main.ui_px(6))
	panel.add_child(column)
	var who := _label(LevelsData.COMPANION, main.UI_FONT_SMALL, 1.0)
	who.add_theme_color_override("font_color", Color(0.72, 0.92, 0.55))
	column.add_child(who)
	var text := _label(String(_talk_lines[_talk_page]), main.UI_FONT + 1, 1.0)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var text_width := maxf(0.0, wide - 2.0 * main._glass_inset())
	text.custom_minimum_size.x = text_width
	column.add_child(text)
	text.size.x = text_width
	var row: BoxContainer = (VBoxContainer.new() as BoxContainer) if portrait \
		else (HBoxContainer.new() as BoxContainer)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", main.ui_px(6))
	column.add_child(row)
	if _talk_page < _talk_lines.size() - 1:
		row.add_child(_talk_button("дальше", _talk_next))
	else:
		for pair in _talk_end:
			var caption := String(pair[0])
			if portrait:
				caption = caption.replace("на свободный остров", "на свободный\nостров")
			row.add_child(_talk_button(caption, pair[1]))
	var text_limit := maxf(48.0, minf(screen.y * 0.42, screen.y - lift - 90.0 * ui))
	if portrait:
		for button in row.get_children():
			button.size_flags_horizontal = Control.SIZE_SHRINK_END
		var chrome_height: float = who.get_combined_minimum_size().y + row.get_combined_minimum_size().y \
			+ 2 * main._glass_inset() + 2 * main.ui_px(6)
		text_limit = maxf(48.0, screen.y * 0.34 - lift - chrome_height)
	if text.get_minimum_size().y > text_limit:
		column.remove_child(text)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		if portrait:
			scroll.scroll_deadzone = main.ui_px(4)
		scroll.custom_minimum_size = Vector2(text_width, text_limit)
		column.add_child(scroll)
		column.move_child(scroll, 1)
		text.custom_minimum_size.x = 0.0
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(text)


func _open_panel_size(panel: PanelContainer, key: String) -> Vector2:
	if panel == null:
		return Vector2.ZERO
	var body: Control = main.menu_bodies[key]
	var title: Control = main.menu_titles.get(key)
	var was_open := body.visible
	body.show()
	if title != null:
		title.show()
	var open_size := panel.get_combined_minimum_size()
	if main._portrait_touch_ui() and was_open:
		open_size = open_size.max(panel.size)
	body.visible = was_open
	if title != null:
		title.visible = was_open
	return open_size


func _talk_button(text: String, act: Callable) -> Button:
	var b: Button = main._list_button(main.UI_FONT, true)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.text = " %s " % text
	b.pressed.connect(act)
	return b


func _talk_next() -> void:
	_talk_page = mini(_talk_page + 1, _talk_lines.size() - 1)
	_talk_build()


func _talk_close() -> void:
	_talk_drop()


func _talk_drop() -> void:
	if _talk_layer != null:
		_talk_layer.visible = false
		_talk_layer.queue_free()
	_talk_layer = null
	_talk_panel = null


func talk_rect() -> Rect2:
	return _talk_panel.get_global_rect() if _talk_panel != null else Rect2()


func panel_rect() -> Rect2:
	return _panel.get_global_rect() if _panel != null else Rect2()


func refit() -> void:
	if _talk_layer != null:
		_talk_build()
