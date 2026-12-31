extends Node3D
# =============================================================================
#  ТРЁХМЕРНЫЙ МИР — ячейки-глыбы вместо плоских плиток.
#
#  Мир состоит из объёмных ячеек Вороного (см. SpaceGrid.gd). Часть из них
#  заполнена породой, остальные пусты. Игрок добавляет и убирает ячейки.
#
#  Рисуем только ГРАНИЦУ: грани между заполненной ячейкой и пустой. Грани
#  внутри массива не рисуются — поэтому соседние глыбы сливаются в одно тело.
#  Скругление рёбер будет следующим шагом; пока грани плоские.
# =============================================================================

const SpaceGridScript = preload("res://SpaceGrid.gd")
const SpacePlantsScript = preload("res://SpacePlants.gd")
const SpacePropsScript = preload("res://SpaceProps.gd")
const SurfaceScript = preload("res://Surface.gd")
const PlantsData = preload("res://Plants.gd")
const VersionData = preload("res://Version.gd")
const WeatherScript = preload("res://Weather.gd")
const SpaceStoryScript = preload("res://SpaceStory.gd")
const QualityScript = preload("res://Quality.gd")

# --- Параметры мира ---
# Радиус острова ОБЫЧНЫЙ; настоящий живёт в `island_radius` и меняется ключом
# `--island=N` (её решение 02.09.2026: «сделать размер ключом»).
const ISLAND_RADIUS: float = 26.0
var island_radius: float = ISLAND_RADIUS
const ISLAND_TOP: float = 2.5
const ISLAND_BOTTOM: float = -3.5
# ЗАПАС ВЫСОТЫ — ВВЕРХ И ВНИЗ (решение пользователя 2026-08-28: «увеличь
# доступную комнату в высоту, количество изначальной земли оставь прежним»).
# Земли это не прибавляет: остров лепится по `ISLAND_TOP` и `ISLAND_BOTTOM`, а
# запас лишь расширяет объём, в котором игроку позволено класть и копать.
#
# Платим семенами: объём мира вырос вдвое, и с ним постройка и память.
# ВДВОЕ ВЫШЕ с 04.09.2026 (её решение: «увеличь вертикальное пространство
# острова — в высоту»). Было 10 м, стало 20: над землёй теперь двадцать два с
# половиной метра — это тридцать три ячейки решётки, выше самой высокой скалы
# сцены втрое.
#
# ВНИЗ НЕ ТРОГАЛИ: просили высоту. Копать по-прежнему можно на четыре метра ниже
# подошвы острова.
#
# ЧЕМ ПЛАТИМ. Семена сеются по всему играбельному объёму, и объём этот вырос в
# полтора раза (20 м высоты против 30). Во столько же дорожает постройка мира —
# та самая, на которую она жаловалась «генерируется очень долго». Числа — в
# README, «Стенд острова».
const HEADROOM: float = 20.0         # запас высоты над островом
const UNDERROOM: float = 4.0         # ... и под ним, чтобы было куда копать
const CELL_SPACING: float = 0.6667   # втрое мельче прежнего — детальнее рельеф
# ПИКСЕЛЬ ЗЕМЛИ, в метрах: сторона клетки, которой красится поверхность.
#
# Крупнее мохового (9 мм), и не из упрямства. Во-первых, у мха и рисунок мелкий —
# куски по четыре точки, — а у земли самый мелкий слой шума в 11 см: клетка
# мельче него дробила бы то, что и так гладко, и пиксель бы не читался. Во-вторых,
# земли в кадре во много раз больше, и слишком мелкая клетка издали мельче
# экранной точки — это уже не рисунок, а рябь.
#
# Около двадцати клеток на грань решётки. Подробности — в `Terrain.gdshader`.
const TERRAIN_PIXEL: float = 0.03
const WORLD_SEED: int = 20260811
# Зерно ЭТОГО запуска. По умолчанию — прежнее, чтобы все кадры и замеры
# оставались сравнимыми; другой остров той же породы даёт ключ `--seed=N`.
# Стендов это касается тоже — кто передал ключ, тот сам выбрал другой мир.
var world_seed: int = WORLD_SEED

# --- Камера ---
const SMOOTH: float = 12.8
const ORBIT_SENS: float = 0.25
const MOUSE_PAN: float = 0.0016

# ПРОСТОР КАМЕРЫ (её решение 04.09.2026: «добавь больше свободы перемещения
# камере, увеличь доступное ей пространство перемещения и приближения»).
#
# Вширь камера и раньше не была ограничена ничем — поворотная точка ездит куда
# угодно. Держали её три другие вещи, и все три раздвинуты:
#
#  1. ДАЛЬ И БЛИЗЬ. Было 0.8…140 м, стало 0.35…340. Ближний предел — почти
#     вплотную к кочке (у камеры срез в 2 см, ближе нечего и смотреть),
#     дальний — вчетверо дальше поперечника острова, чтобы он весь помещался в
#     кадр с запасом на выросшие в высоту постройки.
#  2. НАКЛОН. Было −85…−5°, стало −89…+30°: теперь можно и встать точно над
#     садом, и заглянуть на постройку СНИЗУ ВВЕРХ — а это стало нужно ровно
#     тогда, когда места вверх стало вдвое больше (см. `HEADROOM`).
#  3. ВЫСОТА поворотной точки. Её не было вовсе: точка всегда сидела на нуле
#     мира, и подняться к макушке скалы было нельзя. Теперь она ходит вверх и
#     вниз — Shift со средней кнопкой, а на клавишах страницы вверх/вниз.
const ZOOM_NEAR: float = 0.35
const ZOOM_FAR: float = 340.0
const PITCH_LOW: float = -89.0       # почти отвесно сверху
const PITCH_HIGH: float = 30.0       # ... и снизу вверх
const LIFT_LOW: float = -12.0        # докуда поворотная точка опускается
const LIFT_HIGH: float = 60.0        # ... и докуда поднимается
const KEY_LIFT: float = 1.6          # метров за нажатие страницы

var target_yaw: float = -30.0
var target_pitch: float = -30.0
var target_zoom: float = 42.0
var target_pivot: Vector3 = Vector3.ZERO
var cur_yaw: float = -30.0
var cur_pitch: float = -30.0
var cur_zoom: float = 42.0
var cur_pivot: Vector3 = Vector3.ZERO
var orbiting: bool = false
var panning: bool = false
var photo_mode: bool = false
var _middle_origin: Vector2
var _middle_started: int
var _middle_dragged: bool = false

var cam_pivot: Node3D
var camera: Camera3D

# Солнце и то, на какую даль у него сейчас растянуты тени (см. `_fit_shadow`).
var sun: DirectionalLight3D
var _shadow_far: float = -1.0
var sky_env: Environment
var sky_look: ProceduralSkyMaterial
var weather                          # `Weather.gd`: небо, солнце, дымка, дождь, облака
# Звеньев у лозы на шестидесятой секунде — только для проверки предела роста.
var _vine_at_60: int = 0

# --- Мир ---
var grid
var solid: Dictionary = {}
var nodes: Dictionary = {}        # ячейка -> невидимое тело для кликов
# Кусок поверхности — блок кубиков решётки. Швов между кусками не бывает по
# построению: точка на ребре считается по одной пропорции с обеих сторон.
const CHUNK_NODES: int = 4

var chunk_list: Dictionary = {}   # какие куски вообще есть
var chunk_nodes: Dictionary = {}  # кусок -> меш этого куска
var _dirty_chunks: Dictionary = {}
var _touched_cells: Dictionary = {}   # что задели мазки до ближайшей пересборки
var face_geo: Dictionary = {}     # Vector2i(ячейка, грань) -> её вид после сглаживания
var edge_faces: Dictionary = {}   # ребро -> какие грани его делят
var _buried_cache: Dictionary = {}
var paint: Dictionary = {}        # ячейка -> каким материалом её мазали
var brush: int = 1                # ширина кисти в ячейках: 1, 2 или 3
var erase_brush: int = 1          # ... и своя ширина у снятия
# И СВОЯ ШИРИНА У РОСТА (решение пользователя 2026-08-29: «добавь размеры для
# кисти роста»). Своя она по той же причине, по какой своя у снятия: лепят и
# растят по-разному, и переключать одну ширину на каждом шаге — мука. Начинает
# со средней: рост тычком в одну кочку — редкий случай, обычно ведут по куртине.
var grow_brush: int = 2
# И СВОЯ ШИРИНА У РАЗМЫВАНИЯ (решение пользователя 2026-09-01: «вынеси
# „размыть“ в отдельную кисть»). Причина та же, что у снятия и роста, и для
# размывания она даже острее: заглаживают им УЗКОЕ место — уступ, стык двух
# насыпей, слишком крутой край, — а лепят широким. Пока ширина была общая с
# лепкой, всякий переход к размыванию стоил двух лишних нажатий.
var blur_brush: int = 1
# РЕЖИМ СНЯТИЯ как состояние, а не как зажатая клавиша. На телефоне нет ни
# Shift, ни боковых кнопок — там снятие нечем позвать, кроме переключателя.
# На мыши он не мешает: Shift по-прежнему снимает поверх любого режима.
var erase_mode: bool = false
const FILL_BUDGET: int = 24       # мс на достройку мира за кадр
var fill_done: float = 0.0        # насколько мир достроен
# СКОЛЬКО ВИДЕОКАРТА РИСУЕТ КАДР, мс, сглаженно (05.11.2026). Без окна — ноль. По нему
# растения берут себе на пересборку время, которое процессор иначе простоял бы в
# ожидании видеокарты (`_rebuild_budget` в `SpacePlants.gd`).
var gpu_ms: float = 0.0
var _view_rid: RID
var plants: Node3D
var story: Node
var props: Node3D
var buildings: Node3D
var current_tool: String = "block"
var tool_before_blur: String = "block"
var branch_open: Dictionary = {}
var branch_headers: Dictionary = {}
var branch_boxes: Dictionary = {}
var group_open: Dictionary = {}
var group_headers: Dictionary = {}
var group_boxes: Dictionary = {}
var tool_buttons: Dictionary = {}
var speed_roll: RollButton
var weather_roll: RollButton
var hour_slider: HSlider              # час суток: ползунок и подпись рядом с ним
var quality: Node                     # `Quality.gd`: уровень картинки и самовыбор
var quality_roll: RollButton
var hour_label: Label
var brush_roll: RollButton
var erase_roll: RollButton
var grow_roll: RollButton
var blur_roll: RollButton
var mode_buttons: Array[Button] = []
var time_scale: float = 1.0

const BRUSHES := [
	{"width": 1, "label": "1"},
	{"width": 2, "label": "2×2"},
	{"width": 3, "label": "3×3"},
]

const MODES := [
	{"id": "place", "label": "класть"},
	{"id": "erase", "label": "снять"},
	{"id": "smooth", "label": "размыть"},
]

# РАЗДЕЛЫ, СКРЫТЫЕ ИЗ ПАНЕЛИ. Валуны, обломки и коряги пока рисуются
# заглушками и в демо только сбивают с толку: друг тычет в них, получает
# непонятное и решает, что игра сломана. Сам раздел и все его карточки в
# `Plants.gd` целы — чтобы вернуть, достаточно опустошить этот список.
const HIDDEN_GROUPS: Array = [3]     # 3 — «Объекты»

const SPEEDS := [
	{"value": 0.0, "label": "стоп"},
	{"value": 0.5, "label": "½×"},
	{"value": 1.0, "label": "1×"},
	{"value": 2.0, "label": "2×"},
]
var history: Array = []

var frame_node: MeshInstance3D
var frame_mat: ShaderMaterial
var frame_id: String = ""
var fill_label: Label

var _plain: bool = false          # `--plain`: голая форма, без покраски
var flat_moss: bool = false       # `--flatmoss`: тело кочки без рельефа
var rock_mat: ShaderMaterial
var grass_mat: ShaderMaterial


func _ready() -> void:
	# ГОЛАЯ ФОРМА — режим для ОДНОГО дела: понять, что кривит камень, сама
	# поверхность или то, чем её красят. На обычном кадре их не различить, и
	# по нему одинаково убедительно виноваты и складки поля, и порог дёрна,
	# который даёт прямую линию поперёк треугольника, и ступени тона.
	#
	# Снимает всё, что не форма: дёрн, ступени тона, затемнение щелей, цвет
	# породы, свет по граням. Остаётся серая поверхность под обычным светом —
	# на ней видно ровно то, что есть в геометрии, и ничего сверх.
	#
	# Читаем ДО постройки мира: свет по граням запекается в нормали при сборке
	# куска, после неё его уже не снять.
	_plain = "--plain" in OS.get_cmdline_user_args()
	_view_rid = get_viewport().get_viewport_rid()
	if DisplayServer.get_name() != "headless":
		RenderingServer.viewport_set_measure_render_time(_view_rid, true)
	if _plain:
		SurfaceScript.face_light = 0.0

	# ТЕЛО КОЧКИ БЕЗ РЕЛЬЕФА — то же самое, но для мха: холмики на образце
	# остаются нарисованными, светом их не лепит. Читаем здесь, а не в
	# растениях, потому что от этого зависит и имя кадра: два прогона не должны
	# затирать друг друга, их и сравнивают.
	flat_moss = "--flatmoss" in OS.get_cmdline_user_args()

	# ПРОБА, А НЕ ПЕРЕЕЗД. Читаем ДО подгонки панели: та считает своё место от
	# размера кадра, а кадр мы сейчас и меняем.
	_try_pixel_frame()
	_mobile_preview = "--mobile-preview" in OS.get_cmdline_user_args()
	if _mobile_preview:
		var window := get_window()
		window.content_scale_size = Vector2i(1179, 1989)
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		window.size = Vector2i(393, 663)
		Input.emulate_touch_from_mouse = true

	# Первая прикидка — от плотности экрана. Подсказка строится по ней и такой
	# и останется; панель потом ещё ужмётся, если перебрала долю экрана.
	ui_scale = _screen_ui_scale()
	# ОКНО МЕНЯЕТ РАЗМЕР — МЕНЮ ПЕРЕСЧИТЫВАЕТСЯ ЗАНОВО. Правило «не больше
	# седьмой части» меряет по окну, и мерка живёт ровно до первого растягивания
	# или сжатия окна: без пересчёта панель оставалась той, что была скроена
	# под прежний размер. Масштаб при этом каждый раз берётся исходный — иначе
	# ужатое единожды меню оставалось бы мелким навсегда.
	#
	# ПОДПИСЫВАЕМСЯ МЕТОДОМ, А НЕ ЛЯМБДОЙ, и это не вкусовщина. Окно переживает
	# перечитывание сцены («новый остров», «заново»), а вместе с ним переживает
	# и подписка. У метода связь рвётся сама, как только старая сцена умерла; у
	# лямбды не рвётся — она хватает сцену с собой, и после перечитывания движок
	# ругается в отладчик: «захваченное лямбдой уже освобождено».
	get_viewport().size_changed.connect(_on_window_resized)
	_setup_materials()
	_setup_environment()
	_setup_light()
	# ПОГОДА — сразу за небом и солнцем: она их и настраивает. Ключ `--weather=`
	# — разовая проба, как `--seed`: кадр в прежний пасмурный свет снимается с
	# `--weather=overcast`.
	weather = WeatherScript.new()
	add_child(weather)
	weather.setup(self, sky_env, sky_look, sun, rock_mat,
		weather.pick(OS.get_cmdline_user_args(), WeatherScript.DEFAULT_ID),
		weather.pick_hour(OS.get_cmdline_user_args(), WeatherScript.NOON))
	_setup_camera()
	_setup_frame()
	_setup_hint()
	# Зерно этого мака живёт в user://world.cfg — его пишет кнопка «новый
	# остров». Ключ --seed=N сильнее файла, но файл не переписывает: ключ —
	# разовая проба, а не переезд.
	#
	# СТЕНДЫ ФАЙЛ НЕ ЧИТАЮТ, и это не мелочь: свои же грабли. Нажатая однажды
	# кнопка «новый остров» оставляет зерно на диске, и самопроверка молча
	# уходит на другой мир — сад в ней падает вдвое, а причину ищешь в правках.
	# Все записанные числа сняты на эталонном зерне, стенды обязаны идти по нему.
	var bench: bool = false
	for key in ["--selftest", "--shot", "--limakhpreview", "--liashot", "--vinebench", "--growbench",
			"--meetbench", "--rockbench", "--scenebench", "--showbench",
			"--dabbench", "--poppybench", "--printbench", "--towerbench", "--liftcheck",
			"--weatherbench", "--storybench", "--uicheck", "--statebench", "--audit",
			"--joinbench", "--islandcheck", "--bakeislands", "--zoomcheck", "--framebench"]:
		if key in OS.get_cmdline_user_args():
			bench = true
	story = SpaceStoryScript.new()
	add_child(story)
	story.setup(self, bench, OS.get_cmdline_user_args())
	# КАЧЕСТВО КАРТИНКИ (её решение 06.11.2026) — см. `Quality.gd`. Стенды берут
	# высокое и выбор игрока не читают.
	quality = QualityScript.new()
	add_child(quality)
	quality.setup(self, bench)
	if story.active():
		world_seed = story.island_seed()
	else:
		if not bench and FileAccess.file_exists(SEED_PATH):
			var sf := FileAccess.open(SEED_PATH, FileAccess.READ)
			if sf != null:
				var kept: int = int(sf.get_line().strip_edges().to_int())
				sf.close()
				if kept != 0:
					world_seed = kept
		world_seed = int(_arg_num(OS.get_cmdline_user_args(), "--seed", float(world_seed)))
	# РАЗМЕР ОСТРОВА КЛЮЧОМ (её решение 02.09.2026): по умолчанию прежние 26 м
	# поперёк, но можно запустить с другим числом и сравнить кадры. Ключ — разовая
	# проба, как и `--seed`: в `world.cfg` он не пишется и на следующий запуск не
	# переходит.
	#
	# ПРЕДЕЛ ИЗМЕРЕН, А НЕ НАЗНАЧЕН. Рельеф соразмерен острову (см. `_land_k` в
	# сетке), и на широком острове он выходит крупнее — а решётка крупнее
	# некоторого предела не держит: поверхность перестаёт замыкаться. Замер
	# 02.09.2026 на эталонном зерне: радиусы 10, 13 и 16 замкнуты начисто, 18 даёт
	# четыре незамкнутых места, 20 — восемь. Потолок 16 и стоит по этому замеру.
	#
	# И цена растёт как КВАДРАТ радиуса: 13 м — 52 тысячи семян и секунда на
	# постройку, 16 м — 78 тысяч и полторы, 20 м было бы 173 тысячи и две.
	# У ОСТРОВА УРОВНЯ СВОЙ РАЗМЕР (её решение 02.10.2026: «сделай остров 1 уровня
	# меньше, пусть он будет небольшим») — число лежит в карточке уровня, рядом с
	# зерном и погодой. Ключ `--island` по-прежнему главнее: им пробуют размеры.
	var island_want: float = story.island_radius() if story.active() \
		else ISLAND_RADIUS
	island_radius = clampf(_arg_num(OS.get_cmdline_user_args(), "--island",
		island_want), 8.0, 30.0)
	if not is_equal_approx(island_radius, ISLAND_RADIUS):
		print("Остров ", "уровня «%s»" % String(story.level.get("name", "")) \
			if story.active() and is_equal_approx(island_radius, island_want) \
			else "по ключу", ": радиус ", snappedf(island_radius, 0.1),
			" м, то есть ", snappedf(island_radius * 2.0, 0.1), " м поперёк",
			" (обычный — ", snappedf(ISLAND_RADIUS * 2.0, 0.1), " м)")
	_build_world()
	_setup_toolbar()
	# БЕЗ await: подгонка ждёт кадров вёрстки, а остальному запуску ждать её
	# незачем — мир и растения поднимаются своим чередом.
	_fit_menu()

	plants = SpacePlantsScript.new()
	add_child(plants)
	plants.setup(self)
	weather.attach_plants(plants.blade_material())

	props = SpacePropsScript.new()
	add_child(props)
	props.setup(self)

	# Здания и скальные плиты пока НЕ показываем. Их подошвы считаются по
	# многогранникам ячеек, а земля теперь идёт по уровню заполнения — плиты
	# ложились поперёк склона серыми осколками и читались как дыры в земле.
	# Переезжают на новую поверхность вместе с растениями.

	var args := OS.get_cmdline_user_args()
	if "--selftest" in args:
		await _fill_world()
		_selftest()
	elif "--limakhpreview" in args:
		await _fill_world()
		_limakh_preview(args)
	elif "--liashot" in args:
		await _fill_world()
		_lia_shot(args)
	elif "--shot" in args:
		await _fill_world()
		_shot_mode()
	elif "--vinebench" in args:
		await _fill_world()
		_vine_bench(args)
	elif "--growbench" in args:
		# Одна лоза двумя путями: временем и кистью. См. `_grow_bench`.
		await _fill_world()
		await _grow_bench()
		get_tree().quit()
	elif "--meetbench" in args:
		# Один стенд встречи, без остальной самопроверки: она идёт пять минут, а
		# крутить числа встречи приходится по многу раз подряд.
		await _fill_world()
		if "--pair=poppy" in args:
			_meet_poppy_stand(args)
		else:
			_meet_stand()
		get_tree().quit()
	elif "--showbench" in args:
		# Чего стоит ПОКАЗ роста: сад растёт кадр за кадром, как в игре, и стенд
		# считает пересборки. См. `_show_bench`.
		await _fill_world()
		_show_bench(args)
		get_tree().quit()
	elif "--printbench" in args:
		# Отпечаток роста: изменила ли правка сад или его облик хоть в чём-то.
		# См. `_print_bench`.
		await _fill_world()
		_print_bench(args)
		get_tree().quit()
	elif "--poppybench" in args:
		# Только мак, без остального сада: облик нового вида крутится десятками
		# прогонов, а полная самопроверка идёт минутами.
		await _fill_world()
		_seed_structures()
		_poppy_check()
		get_tree().quit()
	elif "--dabbench" in args:
		# Чего стоит ОТКЛИК на руку: мазок идёт кадрами, как в игре. См.
		# `_dab_bench`.
		await _fill_world()
		_dab_bench(args)
		get_tree().quit()
	elif "--scenebench" in args:
		# Новый остров: сколько он стоит и насколько разный. Сад не грузим и не
		# пишем — стенд не должен трогать её сохранение.
		await _fill_world()
		await _scene_bench(args)
		get_tree().quit()
	elif "--towerbench" in args:
		# Докуда дорастает скала кистью. См. `_tower_bench`.
		await _fill_world()
		_tower_bench(args)
		get_tree().quit()
	elif "--liftcheck" in args:
		# Не меняет ли перевод правок в поднятый предел формы. См. `_lift_check`.
		await _fill_world()
		_lift_check()
		get_tree().quit()
	elif "--weatherbench" in args:
		# Погода: точно ли ложатся наборы, ровно ли идёт смена, в свой ли срок
		# намокает и сохнет земля, какую долю земли закрывают облака и чего это
		# стоит кадру. Достройки мира погода не ждёт — ей нужны небо и материалы.
		for line in weather.check():
			print(line)
		get_tree().quit()
	elif "--rockbench" in args:
		# Только камень, без растений: подбор облика идёт десятками прогонов.
		await _fill_world()
		_rock_bench(args)
		# `--stay` оставляет мир стоять. Нужно оно ровно за одним: вхолостую
		# (`--headless`) шейдеры не собираются вовсе, и поломка в покраске
		# молчит до самого запуска игры. С `--stay` и `--quit-after` мир
		# рисуется по-настоящему, и сборка шейдеров идёт в отчёт.
		if not "--stay" in args:
			get_tree().quit()
	elif "--uicheck" in args:
		await _ui_check("--touch" in args, "--retina" in args)
		get_tree().quit()
	elif "--zoomcheck" in args:
		await _fill_world()
		await _zoom_check()
		get_tree().quit()
	elif "--framebench" in args:
		# Кадр С ОКНОМ: процессор и видеокарта порознь. См. `tools/framebench.gd`.
		await _fill_world()
		var bench_node: Node = load("res://tools/framebench.gd").new()
		add_child(bench_node)
		bench_node.run(self, args)
	elif "--storybench" in args:
		await _fill_world()
		_story_bench(args)
		get_tree().quit()
	elif "--joinbench" in args:
		await _fill_world()
		_join_bench(args)
		get_tree().quit()
	elif "--statebench" in args:
		await _fill_world()
		_state_bench(args)
		get_tree().quit()
	elif "--bakeislands" in args:
		await _bake_islands(args)
		get_tree().quit()
	elif "--islandcheck" in args:
		await _island_check(args)
		get_tree().quit()
	elif story.active():
		await _fill_world()
		if not is_inside_tree():
			return                     # остров сменили посреди достройки
		_seed_scene()
		story.begin()
	else:
		# СЦЕНУ СТАВИМ ПОСЛЕ ТОГО, КАК МИР ДОСТРОЕН. Она лепит скалы мазками, а
		# мазок спрашивает у сетки поверхность: по недостроенному миру он положил
		# бы камень в пустоту.
		scene_id = _arg_word(args, "--scene", scene_id)
		await _fill_world()
		if not is_inside_tree():
			return                     # остров сменили посреди достройки
		# СОХРАНЁННЫЙ САД — ВМЕСТО СЦЕНЫ: его поле уже содержит её мазки.
		# Загружается и пишется он ТОЛЬКО в игровой ветке — стенды и съёмка
		# идут по нетронутому миру, иначе ни одно записанное число не сравнить.
		if _load_garden():
			print("Сад загружен: ", plants.patches.size(), " растений")
		else:
			_seed_scene()
		_game_on = true
		# СВЕЖИЙ ОСТРОВ ТОЖЕ НЕ ЗАПИСЫВАЕТСЯ САМ. Значит, пока она не нажала
		# «сохранить», следующий запуск построит остров заново — по тому же
		# зерну и с той же обстановкой, но без её сада. Это и есть её правило.


# =============================================================================
#  СОХРАНЕНИЕ САДА
# =============================================================================
#
# Сад переживает закрытие игры. Снимок — то, чего не пересчитать из зерна:
# правки поля, каменистость, глыбы, краска и растения со всеми их записями.
# Всё производное пересчитывает `grid.restore_state` тем же порядком, каким
# идёт живой мазок.
#
# Пишется сам, раз в полминуты, и при закрытии окна (в браузере сигнала о
# закрытии нет — там спасает таймер). Файл живёт в user://, у веба это
# хранилище браузера. Сейв с чужим зерном молча не подкладываем: мир другой,
# и сад повис бы в воздухе.
var save_path := "user://garden.save"   # самопроверка подменяет на свой файл
const SEED_PATH := "user://world.cfg"


# НОВЫЙ ОСТРОВ: случайное зерно записывается в user://world.cfg, сад стирается,
# сцена перечитывается. Зерно остаётся и на следующие запуски — остров не
# прыгает от каждого открытия игры. Вернуть исходный остров: удалить файл или
# запуститься с --seed=20260811.
func _new_island() -> void:
	_game_on = false
	var sf := FileAccess.open(SEED_PATH, FileAccess.WRITE)
	if sf != null:
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		sf.store_line(str(rng.randi_range(1, 2147483646)))
		sf.close()
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	get_tree().reload_current_scene()
var _game_on: bool = false

func _save_garden() -> void:
	if not _game_on:
		return
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_var({
		# ВТОРОЙ ВЫПУСК (14.09.2026): правки поля записаны по поднятому пределу
		# (`grid.lift_edits`). Снимок первого переводится при загрузке.
		"v": 2,
		"seed": world_seed,
		"edits": grid.edits_saved(),
		"stone": grid.stone,
		"lumps": grid.lumps,
		"paint": paint,
		"garden": plants.export_garden(),
		# Погода и час, при которых сад сохранили (15 и 30.09.2026). Прежние
		# снимки их не знают и открываются при нынешних.
		"weather": weather.weather_id,
		"hour": weather.hour,
	})
	f.close()


func _load_garden() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return false
	var data = f.get_var()
	f.close()
	if not (data is Dictionary):
		return false
	var version: int = int(data.get("v", 0))
	if version < 1 or version > 2 or int(data.get("seed", 0)) != world_seed:
		return false
	# САД ДО 14.09.2026 ЛЕПИЛСЯ ПО ПРЕЖНЕМУ ПРЕДЕЛУ ПРАВКИ — восстанавливаем по нему и
	# переводим: иначе всё, что вылеплено удержанием, при загрузке выросло бы само.
	grid.edit_lift = version >= 2
	grid.restore_state(data["edits"], data["stone"], data["lumps"])
	grid.lift_edits()
	paint = data["paint"]
	# Порода пересобирается по восстановленному полю: у ячейки выше половины
	# заполнения — краска из снимка, у прочих ничего.
	solid = {}
	grid.solid = {}
	for j in range(grid.fill.size()):
		if grid.fill[j] > 0.5:
			solid[j] = paint.get(j, "ground")
			grid.solid[j] = true
	for j in solid:
		_touch_chunks(j)
	_flush_chunks()
	plants.import_garden(data["garden"])
	# Сад возвращается при той погоде, при которой его сохранили — сразу, без смены.
	# Снимок до 15.09.2026 погоды не знает и остаётся при нынешней.
	if data.has("hour"):
		weather.set_hour(float(data["hour"]))
	if data.has("weather"):
		weather.set_now(String(data["weather"]))
	if data.has("weather") or data.has("hour"):
		_refresh_toolbar()
	return true


# Сад начинается заново: снимок стирается, игра перечитывает сцену. Кнопка
# спрашивает подтверждение сама (см. панель времени) — сюда приходят уже
# решившиеся.
func _reset_garden() -> void:
	_game_on = false
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	get_tree().reload_current_scene()


# ПРИ ЗАКРЫТИИ ОКНА САД ТОЖЕ НЕ ПИШЕТСЯ. Здесь стояло сохранение; убрано
# 2026-09-01 по её решению — «если кнопка не нажата, не сохраняй». Правило одно
# на все случаи: половинчатое («по кнопке, но ещё и при выходе») было бы хуже
# любого из двух — на него нельзя положиться ни в ту, ни в другую сторону.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		panning = false


const LevelsData = preload("res://Levels.gd")
const ISLAND_DIR := "res://islands/"
const ISLAND_FORMAT: int = 1
var island_baked: bool = false
var _bake_fresh: bool = false


func _island_path(id: String) -> String:
	return ISLAND_DIR + id + ".island"


func _island_key(lv: Dictionary) -> String:
	return var_to_str([ISLAND_FORMAT, int(lv.get("seed", WORLD_SEED)),
		snappedf(island_radius, 0.001), float(lv.get("land", -1.0)),
		lv.get("rocks", []), lv.get("relief", []),
		lv.get("centre", {}), CELL_SPACING, ISLAND_TOP, ISLAND_BOTTOM, HEADROOM,
		UNDERROOM])


func _load_island() -> bool:
	var args := OS.get_cmdline_user_args()
	if not story.active() or _bake_fresh or "--fresh" in args or "--bakeislands" in args:
		return false
	var name_text: String = String(story.level.get("name", ""))
	var path: String = _island_path(String(story.level["id"]))
	if not FileAccess.file_exists(path):
		print("Остров «", name_text, "» не заготовлен (нет ", path, ") — строю с нуля")
		return false
	var started := Time.get_ticks_msec()
	var data = _read_island(path)
	if data == null:
		print("Заготовку острова «", name_text, "» не прочесть — строю с нуля")
		return false
	if not (data is Dictionary) or int(data.get("format", 0)) != ISLAND_FORMAT \
			or String(data.get("key", "")) != _island_key(story.level):
		print("ЗАГОТОВКА ОСТРОВА «", name_text, "» СДЕЛАНА ПО ДРУГОЙ КАРТОЧКЕ — строю с",
			" нуля; заготовить заново: --bakeislands")
		return false
	var read_ms: int = Time.get_ticks_msec() - started
	grid.load_state(data["grid"])
	paint = data["paint"]
	story.focus = data["focus"]
	island_baked = true
	var parts := ""
	for k in grid.step_ms:
		parts += ", %s %d" % [k, int(grid.step_ms[k])]
	print("Остров «", name_text, "» заготовлен заранее (", String(data.get("made", "")),
		"): загружен за ", Time.get_ticks_msec() - started, " мс — чтение файла ", read_ms,
		parts)
	return true


func _read_island(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 8:
		return null
	var size: int = f.get_64()
	var packed: PackedByteArray = f.get_buffer(f.get_length() - 8)
	f.close()
	var raw: PackedByteArray = packed.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return null
	return bytes_to_var(raw)


func _save_island() -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ISLAND_DIR))
	var path: String = _island_path(String(story.level["id"]))
	var raw: PackedByteArray = var_to_bytes({
		"format": ISLAND_FORMAT,
		"key": _island_key(story.level),
		"level": String(story.level["id"]),
		"made": Time.get_datetime_string_from_system(false, true),
		"grid": grid.bake_state(),
		"paint": paint,
		"focus": story.focus,
	})
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return -1
	f.store_64(raw.size())
	f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
	f.close()
	return FileAccess.get_file_as_bytes(path).size()


func _touch_look() -> void:
	for j in grid.last_look:
		_touch_chunks(j)
	grid.last_look = PackedInt32Array()


func _reset_world() -> void:
	for ch in chunk_nodes.keys():
		var gone: Node = chunk_nodes[ch]
		remove_child(gone)
		gone.queue_free()
	chunk_nodes.clear()
	chunk_list.clear()
	_dirty_chunks.clear()
	_touched_cells.clear()
	_buried_cache.clear()
	paint = {}
	history.clear()
	story.focus = Vector3.ZERO


const REPAIR_ROUNDS: int = 8
const REPAIR_PINCH: float = 0.002
const REPAIR_MIX: float = 0.5

func _repair_island() -> Dictionary:
	var out: Dictionary = {"rounds": 0, "pinch": 0, "smoothed": 0}
	var touched: Dictionary = {}
	for _r in range(REPAIR_ROUNDS):
		var want: Dictionary = {}
		for j in range(grid.fill.size()):
			var f: float = grid.fill[j]
			if absf(f - 0.5) < REPAIR_PINCH and grid.in_play(j):
				want[j] = 0.5 + (REPAIR_PINCH if f > 0.5 else -REPAIR_PINCH) * 1.5
				out["pinch"] = int(out["pinch"]) + 1
		var check: Dictionary = surface_check()
		for s in check["spots"]:
			var near: Dictionary = {}
			for j in s["seeds"]:
				near[int(j)] = true
				if int(out["rounds"]) >= 3:
					for k in range(6):
						if grid.nb_table[int(j) * 6 + k] >= 0:
							near[grid.nb_table[int(j) * 6 + k]] = true
			for j in near:
				if want.has(j):
					continue
				var sum: float = 0.0
				var kin := 0
				for k in range(6):
					var n: int = grid.nb_table[int(j) * 6 + k]
					if n >= 0:
						sum += grid.fill[n]
						kin += 1
				if kin > 0:
					want[j] = lerpf(grid.fill[j], sum / float(kin), REPAIR_MIX)
					touched[j] = true
		if want.is_empty():
			break
		out["rounds"] = int(out["rounds"]) + 1
		_after_field_change(grid.nudge_fill(want))
		_touch_look()
		_flush_chunks()
	out["smoothed"] = touched.size()
	return out


func _bake_islands(args: PackedStringArray) -> void:
	var only: String = ""
	for a in args:
		if a.begins_with("--level="):
			only = a.substr(8)
	var made := 0
	var failed: Array = []
	for lv in LevelsData.LEVELS:
		var id: String = String(lv["id"])
		if only != "" and id != only:
			continue
		var started := Time.get_ticks_msec()
		story.use_level(id)
		world_seed = story.island_seed()
		island_radius = clampf(story.island_radius(), 8.0, 30.0)
		_reset_world()
		_bake_fresh = true
		_build_world()
		await _fill_world()
		_seed_scene()
		var name_text: String = String(lv["name"])
		surface_report(surface_check(), "До починки, остров «%s»" % name_text)
		var fixed: Dictionary = _repair_island()
		print("Починка острова «", name_text, "»: заходов ", int(fixed["rounds"]),
			", семян у порога сдвинуто ", int(fixed["pinch"]),
			", приглажено у шипов ", int(fixed["smoothed"]))
		var field: Dictionary = surface_check()
		surface_report(field, "Целостность острова «%s»" % name_text)
		var drawn: Dictionary = drawn_check()
		drawn_report(drawn, "Нарисованное на острове «%s»" % name_text)
		var broken: bool = int(field["open"]) > 0 or int(field["doubled"]) > 0 \
			or int(field["fins"]) > 0 or not (field["pieces"] as Array).is_empty() \
			or not bool(drawn["clean"])
		if broken:
			failed.append(name_text)
			print("ОСТРОВ «", name_text, "» НЕ ЗАГОТОВЛЕН: дыры, плавники или оторванное",
				" не ушли — файл не тронут")
			continue
		var size: int = _save_island()
		var same: String = _bake_compare()
		made += 1
		print("Остров «", name_text, "» заготовлен: ", _island_path(id), ", ",
			snappedf(float(size) / 1048576.0, 0.01), " МБ, за ",
			Time.get_ticks_msec() - started, " мс; ", same)
	_bake_fresh = false
	print("Заготовка островов: записано ", made, "" if failed.is_empty()
		else ", НЕ ЗАГОТОВЛЕНЫ: " + ", ".join(failed))


func _island_check(args: PackedStringArray) -> void:
	var only: String = ""
	for a in args:
		if a.begins_with("--level="):
			only = a.substr(8)
	var fresh: bool = "--fresh" in args
	var dirty: Array = []
	for lv in LevelsData.LEVELS:
		var id: String = String(lv["id"])
		if only != "" and id != only:
			continue
		var name_text: String = String(lv["name"])
		story.use_level(id)
		world_seed = story.island_seed()
		island_radius = clampf(_arg_num(args, "--island", story.island_radius()), 8.0, 30.0)
		_reset_world()
		_build_world()
		await _fill_world()
		_seed_scene()
		print("Остров «", name_text, "»: ", "из заготовки" if island_baked
			else "построен с нуля", ", радиус ", snappedf(island_radius, 0.1), " м")
		_relief_report()
		var field: Dictionary = surface_check()
		surface_report(field, "Целостность острова «%s»" % name_text)
		var drawn: Dictionary = drawn_check()
		drawn_report(drawn, "Нарисованное на острове «%s»" % name_text)
		if not bool(field["clean"]) or not bool(drawn["clean"]):
			dirty.append(name_text)
		elif not island_baked and not fresh:
			dirty.append(name_text + " (нет годной заготовки)")
	print("Проверка островов: ", "все чисты" if dirty.is_empty()
		else "ЕСТЬ ИЗЪЯНЫ — " + ", ".join(dirty))


func _bake_compare() -> String:
	var data = _read_island(_island_path(String(story.level["id"])))
	if not (data is Dictionary):
		return "ОШИБКА: записанное не читается"
	var copy = SpaceGridScript.new()
	copy.load_state(data["grid"])
	var differ: Array = []
	for field in ["seeds", "fill", "cavity", "fill_soft", "shade_slope", "stone_soft",
			"seam", "crack_cut", "nb_table", "slope_basis", "_look_bytes"]:
		if copy.get(field) != grid.get(field):
			differ.append(field)
	if copy.stone != grid.stone or copy.solid.size() != _solid_count():
		differ.append("stone/solid")
	var meshes := 0
	for ch in chunk_nodes:
		var lo: Vector3i = Vector3i(ch) * CHUNK_NODES
		var mine: ArrayMesh = SurfaceScript.build(copy, lo,
			lo + Vector3i(CHUNK_NODES, CHUNK_NODES, CHUNK_NODES))
		var drawn: ArrayMesh = (chunk_nodes[ch] as MeshInstance3D).mesh
		if mine == null or drawn == null or mine.surface_get_arrays(0) != drawn.surface_get_arrays(0):
			meshes += 1
	if differ.is_empty() and meshes == 0:
		return "загруженное сходится с построенным до знака (поле, облик, все " + \
			str(chunk_nodes.size()) + " кусков поверхности)"
	return "ОШИБКА: загруженное расходится с построенным — " + ", ".join(differ) + \
		(", кусков поверхности %d" % meshes if meshes > 0 else "")


func _solid_count() -> int:
	var n := 0
	for j in range(grid.fill.size()):
		if grid.fill[j] > 0.5:
			n += 1
	return n


# =============================================================================
#  ПРОБА: ВЕСЬ КАДР РИСУЕТСЯ МЕЛКИМ  (`--pixel`, `--pixel3`, `--pixel4`)
# =============================================================================
#
# Другой способ сделать картинку пиксельной, и в корне другой. Клетка в шейдере
# дробит только КРАСКУ, а кромка глыбы — не краска, её рисует форма, и она
# остаётся гладкой дугой: внутри клетки, снаружи плавный обвод. Здесь же мелким
# считается ВЕСЬ кадр и потом растягивается на окно — и отдельной кромки просто
# нечем нарисовать, у движка на неё те же точки, что и на всё прочее. Пикселем
# становится и краска, и силуэт разом.
#
# ЭТО ПОКА ТОЛЬКО ПРОБА, и держится она нарочно на отшибе: один ключ, одна
# функция, вокруг не тронуто ничего. Без ключа игра идёт ровно как прежде —
# откатывать нечего, а надоест насовсем — убрать эти двадцать строк.
#
# КАДР МЕРИМ ДОЛЕЙ ОКНА, а не числом точек. Растягивание идёт ЦЕЛЫМ множителем
# (иначе одни точки выходят шире других, и рябь возвращается с другой стороны), а
# при жёстком размере кадра в маленьком окне целый множитель оказался бы единицей
# — то есть проба не показала бы ничего.
#
# ЧЕГО ЖДАТЬ. Панель и подсказки рисуются внутри того же кадра, поэтому буквы
# пойдут ступеньками, а сама панель займёт большую долю картинки: разрешения-то
# стало вдвое меньше, а панель считает своё место в точках. Это плата ИМЕННО за
# простоту пробы; вариант с чётким интерфейсом делается отдельно и стоит дороже.
var pixel_zoom: int = 0                # 0 — проба выключена

func _try_pixel_frame() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--pixel"):
			continue
		var tail: String = arg.substr(7)
		pixel_zoom = clampi(int(tail) if tail.is_valid_int() else 2, 2, 6)
		break
	if pixel_zoom <= 0:
		return
	var win := get_window()
	@warning_ignore("integer_division")
	var small := Vector2i(maxi(win.size.x / pixel_zoom, 160),
		maxi(win.size.y / pixel_zoom, 90))
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
	win.content_scale_size = small
	# Сглаживание краёв тут ВРЕДНО: оно замывает ровно те ступеньки, ради которых
	# всё и затевалось.
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	print("Проба пикселя: кадр ", small.x, "×", small.y, " (окно ", win.size.x,
		"×", win.size.y, "), сглаживание снято, клетка в шейдере снята")


func _setup_materials() -> void:
	# Облик поверхности считает шейдер: дёрн ложится по наклону, порода
	# пятнистая, щели темнеют. Красить гранями нельзя — сквозь такую заливку
	# проступают сами ячейки.
	rock_mat = ShaderMaterial.new()
	rock_mat.shader = load("res://Terrain.gdshader")
	grass_mat = rock_mat
	if _plain:
		# Один серый цвет на всё, и ни одного порога сверху. Дёрн не растёт
		# нигде (наклон выше единицы недостижим), щели не темнеют, ступеней
		# тона нет. См. `--plain` в `_ready`.
		var grey := Color(0.55, 0.55, 0.55)
		for pname in ["rock_dark", "rock_light", "soil_dark", "soil_light",
				"turf_deep", "turf_lit", "turf_dry"]:
			rock_mat.set_shader_parameter(pname, grey)
		rock_mat.set_shader_parameter("mantle_soil", 9.0)
		rock_mat.set_shader_parameter("mantle_stone", 9.0)
		rock_mat.set_shader_parameter("moss_crack", 0.0)
		rock_mat.set_shader_parameter("moss_damp", 0.0)
		rock_mat.set_shader_parameter("bald", 0.0)
		rock_mat.set_shader_parameter("cavity_dark", 0.0)
		rock_mat.set_shader_parameter("posterize", 0.0)
		# И пиксель тоже: голая форма — режим для одного дела, и дробление
		# поверхности на клетки в нём такая же покраска, как всё остальное.
		rock_mat.set_shader_parameter("pixel", 0.0)
	else:
		# При мелком кадре клетку в шейдере СНИМАЕМ. Два дробления поверх друг
		# друга — это уже не проба способа, а смесь двух: непонятно, чем вышло то,
		# что видно. Пусть кадр покажет, что даёт он один.
		rock_mat.set_shader_parameter("pixel",
			0.0 if pixel_zoom > 0 else TERRAIN_PIXEL)


func _setup_environment() -> void:
	# ЦВЕТ НЕБА, РАССЕЯННЫЙ СВЕТ, ДЫМКУ И ТОНИРОВКУ ЗАДАЁТ ПОГОДА (`Weather.gd`) —
	# у каждой свой набор чисел. Здесь только то, что от погоды не зависит.
	#
	# Прежний свет игры — северный пасмурный: солнце приглушено, зато небо светит
	# со всех сторон, как на мокрых мшистых склонах, без резких теней, но с
	# глубоким затемнением в щелях. Он стал погодой «пасмурно» с теми же числами;
	# по умолчанию небо ясное (её решение 15.09.2026).
	sky_env = Environment.new()
	sky_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_look = ProceduralSkyMaterial.new()
	sky.sky_material = sky_look
	sky_env.sky = sky
	sky_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY

	# Затенение контакта у земли и между валунами.
	sky_env.ssao_enabled = true
	sky_env.ssao_radius = 0.42
	sky_env.ssao_intensity = 0.85
	sky_env.ssao_power = 1.30
	sky_env.ssao_detail = 0.20
	sky_env.ssao_light_affect = 0.0
	sky_env.ssil_radius = 1.6
	sky_env.ssil_intensity = 0.45

	# Дымка: дальние обрывы бледнеют, глубина читается. Густота и цвет — погоды.
	sky_env.fog_enabled = true

	sky_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	sky_env.adjustment_enabled = true

	var world_env := WorldEnvironment.new()
	world_env.environment = sky_env
	add_child(world_env)


func _setup_light() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -38, 0)
	# Цвет, силу и размер светила задаёт погода (`Weather.gd`).
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.76

	# ОДНА СТУПЕНЬ ТЕНИ, А НЕ ЧЕТЫРЕ. Движок по умолчанию делит карту теней на
	# четыре ступени: ближняя мелкая и подробная, дальние крупные и грубые. Это
	# правильно для мира, который уходит за горизонт, и ЗРЯ у нас.
	#
	# Камера здесь всегда кружит ВОКРУГ острова и смотрит на него издали: на
	# обычном отдалении (42 м) остров лежит в 29–55 метрах, а первые ступени
	# накрывают пустой воздух перед камерой. То есть три четверти карты теней
	# уходили в никуда, и остров доставалась самая грубая ступень.
	#
	# Одна ступень — вся карта на него, вчетверо больше точности по площади, и
	# рисовать её вчетверо дешевле: один проход теней вместо четырёх.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL

	# СМЕЩЕНИЯ ПОД ТОНКОЕ. Оба сдвигают тень прочь от предмета, чтобы он не
	# затенял сам себя рябью; движок меряет их в клетках карты теней, а не в
	# метрах, — и настроены они по умолчанию под стены и ящики.
	#
	# У нас же лист 13 см толщиной в лист бумаги и стебель в 3 мм: при клетке
	# в пару сантиметров смещение по умолчанию (2 клетки) отрывает тень от того,
	# что её отбрасывает, а у стебля съедает её целиком. Убавлено вдвое — этого
	# хватает, потому что карта стала втрое подробнее (см. `_fit_shadow`).
	sun.shadow_normal_bias = 1.0
	sun.shadow_bias = 0.05

	# КРАЙ ТЕНИ РАЗМЫТ, И ЭТО НЕ УКРАШЕНИЕ. Число — угловой размер светила
	# (`light_angular_distance`): у настоящего солнца полградуса, у затянутого
	# облаками неба больше, и тень мягчает с удалением от предмета, как в жизни.
	# Задаёт его погода.
	#
	# ЭТОГО НЕ БУДЕТ В БРАУЗЕРНОЙ ДЕМКЕ: там рисует упрощённый движок, мягких
	# теней он не умеет вовсе — как не умеет и затенения щелей (`ssao`).

	# ГАШЕНИЕ ТЕНИ У ДАЛЬНЕГО КРАЯ — СНЯТО, и без этого вся подгонка вышла бы
	# боком. Движок по умолчанию плавно гасит тени на последней пятой части
	# дали, чтобы они не обрывались чертой посреди открытого мира. Но даль у нас
	# теперь подогнана вплотную к острову: на обычном отдалении она 60 м, пятая
	# часть — это всё, что дальше 48 м, а дальний край острова лежит в 55. То
	# есть задняя половина сада осталась бы без теней вовсе.
	#
	# Гасить больше нечего: за подогнанной далью пусто, обрываться нечему.
	sun.directional_shadow_fade_start = 1.0
	add_child(sun)
	_fit_shadow()


# НА КАКУЮ ДАЛЬ РАСТЯНУТЫ ТЕНИ. Одно число, и от него зависит вся их резкость:
# карта теней постоянного размера растягивается на эту даль, и чем даль больше,
# тем крупнее клетка тени.
#
# ПО УМОЛЧАНИЮ ОНА СТО МЕТРОВ, А ОСТРОВ — ПЯТЬДЕСЯТ ДВА ПОПЕРЁК. Больше половины
# дали приходилось на пустоту вокруг него, и тень ложилась клетками вдвое
# крупнее нужного. А стоило отъехать камерой дальше сотни метров (колесо пускает
# до `ZOOM_FAR`), и тени пропадали ВОВСЕ — остров оказывался за той далью.
#
# Поэтому даль считается от камеры каждый раз, как камера двинулась: до дальнего
# края острова и ни метром больше.
#
# СТУПЕНЯМИ ПО ЧЕТЫРЕ МЕТРА, а не плавно. Тень перестраивается под новую даль
# целиком, и плавно ползущая граница дала бы кипение по всей картинке при каждом
# повороте колеса. Ступень — это редкий и незаметный скачок вместо постоянной
# ряби.
func _fit_shadow() -> void:
	if sun == null or camera == null:
		return
	# Остров стоит в начале координат, камера — где угодно вокруг. Запас на то, что
	# торчит выше земли: скалы, лоза, свисающие плети. Двенадцать метров, а не
	# четыре, — скалы растут втрое выше (её слово 14.09.2026).
	var far: float = camera.global_position.length() + island_radius + 12.0
	# ПОТОЛОК ИДЁТ ОТ ПРОСТОРА КАМЕРЫ, а не от круглого числа: камера отъезжает
	# на `ZOOM_FAR`, поворотная точка ездит куда угодно, и упрись потолок ниже —
	# тени пропадали бы ровно там, куда её и отпустили.
	far = clampf(ceilf(far / 4.0) * 4.0, 28.0, ZOOM_FAR + island_radius + 140.0)
	if is_equal_approx(far, _shadow_far):
		return
	_shadow_far = far
	sun.directional_shadow_max_distance = far


func _setup_camera() -> void:
	cam_pivot = Node3D.new()
	add_child(cam_pivot)
	camera = Camera3D.new()
	camera.near = 0.02        # чтобы вплотную ничего не срезалось
	cam_pivot.add_child(camera)
	camera.current = true
	_apply_camera()


func _process(delta: float) -> void:
	# Жест разбираем РАЗ В КАДР и до сглаживания камеры: к этому мигу оба
	# пальца уже на своих местах, и замер выходит честным.
	if _gesture_dirty:
		_gesture_dirty = false
		# Пальцы могли оторваться в том же кадре, в котором ещё двигались —
		# без этой проверки пересчёт полез бы в несуществующую пару.
		if _gesture_on and _touches.size() >= 2:
			_gesture_update()
	var gpu_now: float = RenderingServer.viewport_get_measured_render_time_gpu(_view_rid)
	if gpu_now > 0.0:
		gpu_ms = lerpf(gpu_ms, gpu_now, 0.2) if gpu_ms > 0.0 else gpu_now
	var t: float = 1.0 - exp(-delta * SMOOTH)
	cur_yaw = lerpf(cur_yaw, target_yaw, t)
	cur_pitch = lerpf(cur_pitch, target_pitch, t)
	cur_zoom = lerpf(cur_zoom, target_zoom, t)
	cur_pivot = cur_pivot.lerp(target_pivot, t)
	_apply_camera()
	_update_frame()
	_update_find(delta)
	_hold_tick(delta)
	if fill_label != null:
		fill_label.visible = fill_done < 1.0
		if fill_done < 1.0:
			fill_label.text = "остров достраивается — %d%%" % int(fill_done * 100.0)
	# КАДРУ, КОТОРОМУ ДОСТАЛСЯ МАЗОК, БОЛЬШЕ НЕ ДАЁМ НИЧЕГО. Правку земли не
	# разложить по кадрам — поле обязано измениться в тот же миг, когда рука
	# нажала, — и своё такой кадр уже потратил сполна. Складывать в него ещё и
	# меши значит собирать два расхода в один рывок.
	#
	# А в первом же кадре БЕЗ мазка досчитываем отложенный облик (впадину и
	# наклон света) — и только потом беремся за меши, чтобы свежая тень попала в
	# них сразу, а не через пересборку. При удержании мазок приходится на один
	# кадр из восьми, так что пустых кадров вдоволь: один уходит на облик,
	# остальные шесть — мешам.
	if not _dabbed_now:
		if grid.look_pending():
			grid.flush_look(LOOK_MS)
		if not _dirty_chunks.is_empty():
			_flush_chunks_some()
	_dabbed_now = false
	# Дописанную породу и впадину — на видеокарту, не чаще раза в кадр.
	grid.look_upload()
	# САМ ПО СЕБЕ САД БОЛЬШЕ НЕ ПИШЕТСЯ. Здесь стоял таймер на полминуты; убран
	# 2026-09-01 по её решению — «если кнопка не нажата, не сохраняй».


func _apply_camera() -> void:
	cam_pivot.position = cur_pivot
	cam_pivot.rotation_degrees = Vector3(cur_pitch, cur_yaw, 0)
	camera.position = Vector3(0, 0, cur_zoom)
	camera.rotation_degrees = Vector3.ZERO
	# Тени подгоняются под новое место камеры — здесь, а не в `_process`: камеру
	# двигает и колесо, и рука, и стенды, а сходятся все пути сюда.
	_fit_shadow()


# ПРИБЛИЖАТЬСЯ К ЗЕМЛЕ, А НЕ К ТОЧКЕ В ВОЗДУХЕ (03.11.2026, её слово «сделай так,
# чтобы можно было проще приближать камеру к поверхности, сейчас она слишком
# сильно замедляется»). Колесо делит даль до ПОВОРОТНОЙ ТОЧКИ, а точка висит на
# своей высоте: на острове уровня — в полутора метрах над землёй (`lift` в
# карточке), на свободном — на нуле мира, как бы ни горбилась земля. Шаг колеса —
# десятая доля оставшегося, и у самой точки шаги сходили на нет, а до земли
# камера не доходила вовсе.
#
# Поэтому перед приближением точка переезжает на землю посреди экрана — ПО ТОМУ ЖЕ
# ЛУЧУ ВЗГЛЯДА: на сколько сдвинулась точка, на столько же убавилась даль, и
# камера остаётся где стояла, кадр не дёргается. Дальше колесо делит путь уже до
# самой земли. Сдвигаются обе пары, нынешняя и целевая, — иначе сглаживание
# повело бы камеру от одной к другой.
#
# Не переезжает, если луч ушёл в небо или в море (не во что), если земля дальше
# точки больше чем вполовину (взгляд вдоль горизонта: иначе колесо унесло бы
# вдаль, а вращение — вокруг точки за сотню метров) и если камера уже у самой
# земли.
const ANCHOR_REACH: float = 1.5      # насколько дальше прежней точки земля ещё своя
const ANCHOR_SPARE: float = 4.0      # ... и запас в метрах на близком плане

func _anchor_to_ground() -> void:
	if camera == null:
		return
	var back: Vector3 = _view_back(target_pitch, target_yaw)
	var eye: Vector3 = target_pivot + back * target_zoom
	var reach: float = target_zoom * ANCHOR_REACH + ANCHOR_SPARE
	var query := PhysicsRayQueryParameters3D.create(eye, eye - back * reach)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return
	var h: float = eye.distance_to(result.position)
	if h < ZOOM_NEAR:
		return
	var shift: float = target_zoom - h
	target_pivot += back * shift
	target_zoom = h
	cur_pivot += _view_back(cur_pitch, cur_yaw) * shift
	cur_zoom = maxf(cur_zoom - shift, 0.05)


# Куда от поворотной точки отодвинута камера при этом наклоне и повороте: тот же
# порядок поворотов, что у узла камеры (сперва вокруг вертикали, потом наклон).
# Смотрит камера в обратную сторону.
func _view_back(pitch: float, yaw: float) -> Vector3:
	return Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0)) * Vector3.BACK


func _camera_flat_axes() -> Dictionary:
	var b := camera.global_transform.basis
	var forward := -b.z
	forward.y = 0.0
	var right := b.x
	right.y = 0.0
	return {"forward": forward.normalized(), "right": right.normalized()}


# --- Мир ---------------------------------------------------------------------
func _build_world() -> void:
	var started := Time.get_ticks_msec()
	grid = SpaceGridScript.new()
	island_baked = false
	if not _load_island():
		grid.generate(island_radius, ISLAND_TOP, ISLAND_BOTTOM, HEADROOM, UNDERROOM,
			CELL_SPACING, world_seed, story.land_radius() if story.active() else -1.0)
	solid = {}
	for i in grid.solid:
		solid[i] = paint.get(i, "ground") if island_baked else "ground"

	for i in solid:
		_touch_chunks(i, false)
	# ПОРОДА И ВПАДИНА ДЛЯ ШЕЙДЕРА — объёмной картинкой (см. «ПОЛЕ ОБЛИКА» в
	# `SpaceGrid.gd`): у каждого мира своя, и материал смотрит на неё с постройки.
	if rock_mat != null:
		rock_mat.set_shader_parameter("look_field", grid.look_texture())
		rock_mat.set_shader_parameter("look_min", grid.look_min())
		rock_mat.set_shader_parameter("look_size", grid.look_dims())
		rock_mat.set_shader_parameter("look_step", CELL_SPACING)
		rock_mat.set_shader_parameter("look_on", 1.0 if grid.look_texture() != null else 0.0)
	print("Объёмная сетка: семян — ", grid.seeds.size(), ", породы — ", solid.size(),
		", кусков — ", chunk_list.size())
	var parts := ""
	for k in grid.step_ms:
		parts += ", %s %d" % [k, int(grid.step_ms[k])]
	print("Время: семена и заполнение ", Time.get_ticks_msec() - started,
		" мс", parts)


# Кусок, которому принадлежит кубик решётки.
func _chunk_of_cube(c: Vector3i) -> Vector3i:
	return Vector3i(floori(float(c.x) / CHUNK_NODES), floori(float(c.y) / CHUNK_NODES),
		floori(float(c.z) / CHUNK_NODES))


# Ячейка входит углом в восемь кубиков — их куски и надо пересобрать.
#
# ВОСЕМЬ КУБИКОВ ПОЧТИ ВСЕГДА ЛЕЖАТ В ОДНОМ КУСКЕ, и раньше это никак не
# учитывалось: на каждую ячейку шло восемь округлений и шестнадцать записей в
# словари — ради одного-двух разных кусков. А ячеек в широком мазке две с
# половиной тысячи, и куски у них общие: помечалось их девяносто.
#5
# Кусок — четыре узла в ряд, значит по каждой оси кубики `n` и `n−1` попадают в
# разные куски только у каждого четвёртого узла. Считаем куски у двух крайних
# кубиков и перебираем лишь то, чем они различаются: у пяти ячеек из двенадцати
# кусок один-единственный, у остальных два-четыре.
func _touch_chunks(cell: int, dirty: bool = true) -> void:
	var n: Vector3i = grid.node_of(cell)
	var a: Vector3i = _chunk_of_cube(n)
	var b: Vector3i = _chunk_of_cube(n - Vector3i.ONE)
	if a == b:
		chunk_list[a] = true
		if dirty:
			_dirty_chunks[a] = true
		return
	for ix in range(2):
		if ix == 1 and b.x == a.x:
			continue
		var x: int = a.x if ix == 0 else b.x
		for iy in range(2):
			if iy == 1 and b.y == a.y:
				continue
			var y: int = a.y if iy == 0 else b.y
			for iz in range(2):
				if iz == 1 and b.z == a.z:
					continue
				var ch := Vector3i(x, y, a.z if iz == 0 else b.z)
				chunk_list[ch] = true
				if dirty:
					_dirty_chunks[ch] = true


# Мир достраивается КУСКАМИ, от середины наружу, отпуская кадр между ними.
#
# Вырезать многогранник дорого, а при мелкой сетке их тысячи — весь остров
# сразу не собрать. Но замирать на это время игра не должна: камера ходит,
# панель отвечает, остров прорастает на глазах от центра к краям.
#
# Раз панель отвечает, остров могут сменить посреди достройки — и тогда она
# бросается (`_frame_alive`). Кто ждал достройку, после неё спрашивает
# `is_inside_tree()`: ставить сцену и открывать разговор на выброшенном острове
# некуда.
func _fill_world() -> void:
	var started := Time.get_ticks_msec()
	var order: Array = chunk_list.keys()
	order.sort_custom(func(a, b):
		return Vector3(a).length_squared() < Vector3(b).length_squared())

	var budget := Time.get_ticks_msec() + FILL_BUDGET
	for n in range(order.size()):
		_rebuild_chunk(order[n])
		if Time.get_ticks_msec() > budget:
			fill_done = float(n + 1) / float(order.size())
			if not await _frame_alive():
				return
			budget = Time.get_ticks_msec() + FILL_BUDGET

	fill_done = 1.0
	print("Достройка: ", Time.get_ticks_msec() - started, " мс, кусков — ",
		chunk_nodes.size(), ", вырезано ячеек — ", grid.built_count())
	if "--audit" in OS.get_cmdline_user_args():
		_audit_surface()
		surface_report(surface_check(), "Целостность голого поля")
		# Рельеф печатаем тут же: голый мир, без обстановки — те же числа, что и в
		# самопроверке, но за секунды, а не за десять минут.
		_relief_report()


# ДОЖДАТЬСЯ КАДРА, ЕСЛИ ОСТРОВ ЕЩЁ НА ЭКРАНЕ (04.11.2026, её вылет: «попыталась
# выйти на главный остров и перейти к 3 уровню, но игра вылетела, выдав сотни
# ошибок в отладчике»). Смена острова перечитывает сцену, и старая выпадает из
# дерева посреди всего, что ждало кадра: проснувшись, оно спрашивало кадр у
# пустоты и продолжало строить куски выброшенного острова — ошибка на каждый.
# Ложь — остров сменили, и ждавший бросает своё дело. Прибор —
# `tools/switchcheck.gd`.
func _frame_alive() -> bool:
	if not is_inside_tree():
		return false
	await get_tree().process_frame
	return is_inside_tree()


# Погребена ли ячейка целиком в породе. Проверяем ПО СЕМЕНАМ, без вырезания:
# соседи ячейки заведомо лежат внутри радиуса отсечения, поэтому если там всё
# заполнено — наружу эта ячейка не выходит ничем. Такие не режем совсем:
# внутренность острова никогда не видна, а это большая часть его объёма.
# Дыр от этой проверки быть не может: отсечение при вырезании ячейки вообще
# не смотрит дальше `neighbour_reach()`, поэтому все соседи ячейки заведомо
# лежат внутри этого радиуса — тот же радиус проверяем и здесь.
#
# Ответ запоминаем: без этого проверка стоила бы дороже самой пересборки.
# Забывается она только вокруг места правки — глубже погребённость не меняется.
func _buried(cell: int) -> bool:
	if not solid.has(cell):
		return false
	if _buried_cache.has(cell):
		return _buried_cache[cell]
	# Считаем по 26 соседям ПО РЕШЁТКЕ: это дёшево и не требует вырезания
	# многогранников, которых у поверхности больше нет.
	var node: Vector3i = grid.node_of(cell)
	var deep := true
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				if dx == 0 and dy == 0 and dz == 0:
					continue
				var j: int = grid.node_seed(node + Vector3i(dx, dy, dz))
				if j >= 0 and not solid.has(j):
					deep = false
					break
			if not deep:
				break
		if not deep:
			break
	_buried_cache[cell] = deep
	return deep


func _forget_buried(cell: int) -> void:
	var node: Vector3i = grid.node_of(cell)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			for dz in range(-2, 3):
				var j: int = grid.node_seed(node + Vector3i(dx, dy, dz))
				if j >= 0:
					_buried_cache.erase(j)


# Связные группы ячеек одного материала. И дом, и скальный выход строятся по
# ГРУППЕ целиком: при мелкой сетке одна ячейка размером с ведро, и постройка
# из одной ячейки — не постройка. Заодно отсюда берётся преобразование по
# контексту: чем группа больше и выше, тем другой у неё облик.
func components_of(material: String) -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for cell in solid:
		if material_of(cell) != material or seen.has(cell):
			continue
		seen[cell] = true
		var stack: Array = [cell]
		var members: Array = []
		while not stack.is_empty():
			var c: int = stack.pop_back()
			members.append(c)
			for nb in grid.neighbors_of(c):
				if nb >= 0 and not seen.has(nb) and material_of(nb) == material:
					seen[nb] = true
					stack.append(nb)
		out.append(members)
	return out


# Из чего сложена ячейка: земля, скала или здание.
func material_of(cell: int) -> String:
	if not solid.has(cell):
		return ""
	var m = solid[cell]
	return m if m is String else "ground"


# ПЕРЕСБОРКА ЗЕМЛИ — С ЗАПАСОМ НА КАДР, как уже сделано у сада. Мазок широкой
# кистью метит с десяток кусков, и собранные разом они стоили кадру 48–111 мс —
# рывок на каждом движении руки. Теперь кадр собирает, сколько успевает, а
# остальное догоняет в следующих.
#
# КУСОК ПОД РУКОЙ СОБИРАЕТСЯ ПЕРВЫМ. У земли есть тонкость, которой не было у
# растений: курсор целится по коллизии меша, и пока кусок под кистью не
# пересобран, кисть рисует по вчерашнему рельефу. Мазок оставляет своё место в
# `_flush_focus`, и очередь начинается с ближайших к нему кусков.
const CHUNK_MS: float = 6.0
# И столько же на облик — впадину и наклон света (см. `flush_look` в сетке). Два
# запаса, а не один общий: они не спорят за одно и то же. Кадр без мазка тратит
# на землю самое большее десять миллисекунд из шестнадцати с половиной, и обе
# работы подвигаются каждый такой кадр, а не по очереди через одну.
const LOOK_MS: float = 4.0
var _flush_focus: Vector3 = Vector3.INF
# Тронуло ли поле хоть что-нибудь в этом кадре. Ставит `_after_field_change` —
# то есть и удержание, и одиночный щелчок, и размывание, и отмена; гасит
# `_process` в самом конце.
var _dabbed_now: bool = false

# ЧЕГО СТОИТ ПЕРЕСБОРКА ЗЕМЛИ — счёт от обнуления. Мерит стенд отклика
# (`--dabbench`) и самопроверка; порознь форма и тело столкновений, потому что
# лечатся они разным.
var built_chunks: int = 0        # кусков собрано
var built_ms: float = 0.0        # во что обошлись все
var built_form_ms: float = 0.0   # из них на форму (`Surface.build`)
var built_body_ms: float = 0.0   # и на тело столкновений
var built_worst: float = 0.0     # самый дорогой кусок
# И ЧЕГО СТОЯТ ПОСЛЕДСТВИЯ МАЗКА ЗДЕСЬ, а не в сетке: порода у ячейки появляется
# и исчезает по уровню заполнения, и тут же метятся куски на пересборку.
var after_ms: float = 0.0


# Обнулить счёт пересборки. Зовут стенды перед замером.
func built_reset() -> void:
	built_chunks = 0
	built_ms = 0.0
	built_form_ms = 0.0
	built_body_ms = 0.0
	built_worst = 0.0
	after_ms = 0.0

func _flush_chunks_some() -> void:
	var order: Array = _dirty_chunks.keys()
	if _flush_focus.is_finite():
		var at: Vector3 = _flush_focus / (CELL_SPACING * float(CHUNK_NODES))
		order.sort_custom(func(a, b):
			return Vector3(a).distance_squared_to(at) < Vector3(b).distance_squared_to(at))
	var deadline: int = Time.get_ticks_usec() + int(CHUNK_MS * 1000.0)
	for ch in order:
		_rebuild_chunk(ch)
		_dirty_chunks.erase(ch)
		if Time.get_ticks_usec() >= deadline:
			break
	# Растения пересаживаются сразу, не дожидаясь мешей: они ходят по полю, а
	# поле уже изменено в момент мазка. Постройки же строятся группой целиком —
	# их дёргаем один раз, когда очередь опустела.
	if plants != null and not _touched_cells.is_empty():
		plants.surface_changed(_touched_cells.keys())
	_touched_cells.clear()
	if _dirty_chunks.is_empty():
		if buildings != null:
			buildings.rebuild_all()
		if props != null:
			props.surface_changed()


func _flush_chunks() -> void:
	# ГДЕ ЖДУТ ОТВЕТА СЕЙЧАС, ОБЛИК НЕ ОТКЛАДЫВАЕТСЯ. Сюда ходят загрузка сада,
	# расстановка сцены, отмена и все стенды: меш собирается тут же, и собрать его
	# по недосчитанной впадине значило бы запечь в него вчерашнюю тень.
	grid.flush_look()
	grid.look_upload(true)
	for ch in _dirty_chunks:
		_rebuild_chunk(ch)
	_dirty_chunks.clear()
	# Постройки и скальные выходы строятся по группе целиком: добавили одну
	# ячейку — меняется вся группа, поэтому пересобираем их разом.
	if buildings != null:
		buildings.rebuild_all()
	# Растениям отдаём СПИСОК задетых ячеек. Без него пришлось бы на каждый
	# мазок пересаживать весь сад: заросшая карта — это тысячи кочек, а мазок
	# трогает три десятка ячеек.
	if plants != null and not _touched_cells.is_empty():
		plants.surface_changed(_touched_cells.keys())
	_touched_cells.clear()
	if props != null:
		props.surface_changed()


# Кусок поверхности: блок кубиков решётки, по каждому — свои тетраэдры.
# Ни ореола, ни сглаживания больше не нужно: точка на ребре считается по одной
# и той же пропорции с обеих сторон границы куска, а нормаль берётся от наклона
# поля, поэтому и геометрия, и освещение сходятся сами.
#
# Коллизия — тот же меш. Это заодно чинит давнюю занозу: раньше по клику
# ловилась нескруглённая ячейка, лежавшая снаружи видимой поверхности.
#
# УЗЕЛ ПЕРЕИСПОЛЬЗУЕТСЯ, А НЕ СОЗДАЁТСЯ ЗАНОВО. Кадр пользователя 2026-09-01:
# «во время мазка просвечивает текстура, вылезают странные объекты, длится
# крайне малое время».
#
# Причина была ровно здесь. `queue_free()` не убирает узел со сцены, а лишь
# ставит его в очередь на конец кадра — и всё это время старый меш ПРОДОЛЖАЕТ
# рисоваться. Новый добавлялся тут же, рядом. То есть один кадр в сцене висели
# две почти совпадающие шкуры куска: где старая оказывалась снаружи новой, она
# и вылезала, а где они совпадали в точности — дрались за глубину и мерцали.
#
# Один кадр на кусок; при удержании кисти куски пересобираются непрерывно, и
# мерцание идёт всё время мазка. Лечится тем же приёмом, каким это давно
# сделано у кочек: узел и тело остаются свои, меняется только меш.
func _rebuild_chunk(chunk: Vector3i) -> void:
	var t0: int = Time.get_ticks_usec()
	_build_chunk(chunk)
	var spent: float = float(Time.get_ticks_usec() - t0) / 1000.0
	built_chunks += 1
	built_ms += spent
	built_worst = maxf(built_worst, spent)


func _build_chunk(chunk: Vector3i) -> void:
	var lo: Vector3i = chunk * CHUNK_NODES
	var hi: Vector3i = lo + Vector3i(CHUNK_NODES, CHUNK_NODES, CHUNK_NODES)
	var t_form: int = Time.get_ticks_usec()
	var mesh: ArrayMesh = SurfaceScript.build(grid, lo, hi)
	built_form_ms += float(Time.get_ticks_usec() - t_form) / 1000.0
	if mesh == null:
		# Кусок опустел — убираем его СРАЗУ, а не в очередь: иначе он проживёт
		# лишний кадр там, где земли уже нет.
		if chunk_nodes.has(chunk):
			var gone: Node = chunk_nodes[chunk]
			remove_child(gone)
			gone.queue_free()
			chunk_nodes.erase(chunk)
		return

	var t_body: int = Time.get_ticks_usec()
	var shape: Shape3D = mesh.create_trimesh_shape()
	built_body_ms += float(Time.get_ticks_usec() - t_body) / 1000.0

	if chunk_nodes.has(chunk):
		var mi_old: MeshInstance3D = chunk_nodes[chunk]
		mi_old.mesh = mesh
		var col_old: CollisionShape3D = mi_old.get_child(0).get_child(0)
		col_old.shape = shape
		return

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = rock_mat
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	mi.add_child(body)
	add_child(mi)
	chunk_nodes[chunk] = mi


# Постановка — это ЛЕПКА. Один мазок прибавляет земли понемногу, форма
# набирается несколькими; поверхность идёт по уровню половинного заполнения,
# поэтому прибавка выходит плавным наплывом, а не глыбой с углами.
const STROKE: float = 1.125       # сколько добавляет один мазок узкой кистью


# ВСЕ КИСТИ ШИРЕ И СИЛЬНЕЕ В ПОЛТОРА РАЗА (её решение 04.09.2026: «увеличь радиус
# действия и силу действия всех кистей в 1.5 раза»).
#
# Число стоит ОДНО И ЗДЕСЬ, а не размазано по трём формулам, потому что тянет за
# собой три вещи разом, и разъедься они — кисть станет вести себя не так, как
# выглядит:
#
#   1. сам радиус (`_brush_radius`);
#   2. мерку, от которой считается сила (`_stroke_amount`): сила обратна ширине,
#      и полную получает САМАЯ УЗКАЯ кисть — значит, мерка обязана уехать вместе
#      с ней, иначе прибавка силы съелась бы прибавкой ширины;
#   3. мерку частоты повтора при удержании (`_hold_step`): широкая повторяется
#      реже, и по той же причине мерка должна уехать следом — иначе кисть стала
#      бы сильнее, но во столько же раз реже, то есть холм рос бы с прежней
#      скоростью.
#
# `STROKE` при этом поднят отдельно, с 0.75 до 1.125: он и есть сила самой узкой
# кисти, и полтора раза сидят прямо в нём.
const BRUSH_WIDE: float = 1.5
# От чего отсчитываются и сила, и частота: радиус самой узкой кисти.
const BRUSH_BASE: float = CELL_SPACING * 2.4 * BRUSH_WIDE


# СИЛА МАЗКА ОБРАТНА ШИРИНЕ КИСТИ. Широкая кисть за один мазок и так трогает
# в восемь раз больше земли; прибавляй она при этом столько же по высоте,
# середина упиралась бы в предел правок за те же полсекунды, что и узкая, — а
# у предела насыпь набирает угловатость. Замерено на широкой кисти при 140
# мазках в одно место: полная сила — излом 10.2°, шесть десятых — 8.5°,
# четыре десятых — 7.3°.
#
# Считаем от узкой кисти: ей достаётся полная сила, широким — тем меньше, чем
# они шире. Узкая осталась ровно такой, какой была.
# Сила одного мазка. `stroke_gain` — только для стенда: укорачивая мазок, силу
# приходится убавлять в ту же меру, иначе край его становится круче. В игре
# всегда единица.
var stroke_gain: float = 1.0

func _stroke_amount(erase: bool = false) -> float:
	return STROKE * stroke_gain * BRUSH_BASE / _brush_radius(erase)
# Насколько один проход кисти размывания подтягивает ячейку к соседям. Держим
# небольшим: размывание должно набираться повторами, как и лепка, — иначе один
# щелчок слизывает форму начисто и вернуть её можно только отменой.
const BLUR: float = 0.51

# ШИРИНА КИСТИ СЧИТАЕТСЯ В ЯЧЕЙКАХ, и это главное число во всей лепке.
#
# Было 1.35 / 1.9 / 2.45 ячейки. Любая форма такой кистью выходит шириной в
# пять граней — многогранник по построению, и никакое сглаживание этого не
# исправит: сглаживать нечего, поле-то гладкое. Замерено на одном и том же
# холме: 2.45 ячейки — излом 19.9°, 3.9 — 9.9°, 4.9 — 7.3°, 6.1 — 5.6°
# (нетронутая земля 3.9°).
#
# Набор РАСТЯНУТ, а не сдвинут: узкая кисть осталась быстрой, для мелочей, а
# широкая стала настоящей широкой. Цена мазка растёт почти как куб радиуса,
# поэтому платить за неё должен тот, кто сам выбрал широкую.
#
# 2.4 / 3.65 / 4.9 ячейки.
# У СНЯТИЯ СВОЯ ШИРИНА. Насыпают и снимают по-разному: холм набирают широкой
# кистью, а выедают в нём ложбину или подравнивают край — узкой. Пока ширина
# была одна на оба дела, её приходилось переключать туда-обратно на каждом
# шаге лепки.
# КАКОЙ ШИРИНОЙ СЕЙЧАС РАБОТАЮТ. Их три, и все три свои: класть, снимать и
# растить. Спрашивают отсюда все — и сам мазок, и круг подсветки, и шаг
# удержания, — поэтому кисть роста слушается своей ширины везде разом.
func _active_brush(erase: bool) -> int:
	if PlantsData.is_care(current_tool):
		return grow_brush
	if current_tool == "smooth":
		return blur_brush
	return erase_brush if erase else brush


# КИСТЬ РОСТА УЖЕ ПРОЧИХ В ПОЛТОРА РАЗА (решение пользователя 2026-08-29:
# «сделай все кисти роста меньше в полтора раза»). Делим здесь, а не в самом
# мазке, чтобы круг подсветки ужался вместе с ним: врущая подсветка хуже
# неудобной кисти. Все три ширины при этом остаются на своих местах — уже
# становятся все разом.
# ЕЩЁ УЖЕ 2026-09-01, по её слову «немного уменьши радиус действия кисти
# роста»: 1.5 → 1.9, то есть радиус меньше ещё на пятую часть. Самая узкая
# кисть роста стала 0.9 м вместо 1.1, самая широкая — 1.7 м вместо 2.2.
const GROW_SMALLER: float = 1.9

func _brush_radius(erase: bool = false) -> float:
	var r: float = CELL_SPACING * (1.15 + 1.25 * float(_active_brush(erase))) \
		* BRUSH_WIDE
	return r / GROW_SMALLER if PlantsData.is_care(current_tool) else r


func _stroke(at: Vector3, radius: float, amount: float, material: String,
		stone_push: float = 0.0) -> void:
	# ПРЕЖНЮЮ ОКРУГУ ДОСЧИТЫВАЕМ ДО НОВОГО МАЗКА, и это не мелочь, а точность.
	#
	# Впадина считается по полю, а поле следующий мазок меняет. Оставь долг
	# висеть — и округа первого мазка досчитается уже по полю ПОСЛЕ второго:
	# на её краю разглаживание ляжет иначе. Замерено: мир от этого поехал —
	# лиана в самопроверке дала 674 звена вместо 669.
	#
	# В игре это не стоит ничего: между мазками при удержании три-семь пустых
	# кадров, и облик успевает досчитаться в них задолго до следующего. А вот
	# стенды и расстановка кладут мазки подряд, без единого кадра между, — и
	# только там эта строка и срабатывает.
	if grid.look_pending():
		grid.flush_look()
	_flush_focus = at
	var touched: PackedInt32Array = grid.stroke_at(at, radius, amount, stone_push)
	if amount > 0.0:
		for c in touched:
			paint[c] = material
	_after_field_change(touched)


# Поле в этих ячейках изменилось — разбираемся с последствиями. Порода у ячейки
# появляется и исчезает САМА, по уровню заполнения; куски метим на пересборку.
# Общее для лепки и размывания: и то и другое двигает одно и то же поле.
func _after_field_change(touched) -> void:
	# ПОДСВЕТКА УСТАРЕВАЕТ ВМЕСТЕ С ЗЕМЛЁЙ. Накладка под курсором — это КОПИЯ
	# поверхности, собранная отдельным мешем и нарисованная просвечивающей. Она
	# пересобиралась только при смене ЯЧЕЙКИ под прицелом, а при удержании кисти
	# ячейка та же самая: земля под накладкой росла, а накладка оставалась от
	# прежней формы — и торчала сквозь новую землю просвечивающими полотнищами.
	#
	# Это и есть «баги при мазке»: не двойной меш куска (тот вылечен), а вот эта
	# застывшая копия. Помечаем её на пересборку всякий раз, когда поле тронуто.
	var t_after: int = Time.get_ticks_usec()
	_dabbed_now = true
	frame_id = ""
	for c in touched:
		_touched_cells[c] = true
		var full: bool = grid.fill_of(c) > 0.5
		if full and not solid.has(c):
			solid[c] = paint.get(c, "ground")
			_forget_buried(c)
		elif not full and solid.has(c):
			solid.erase(c)
			_forget_buried(c)
		_touch_chunks(c)
	after_ms += float(Time.get_ticks_usec() - t_after) / 1000.0


func _place(cell: int, material: String = "ground", record: bool = true) -> void:
	if cell < 0 or not grid.in_play(cell):
		return
	_dab(grid.seeds[cell], _stroke_amount(), material, record)


func _remove(cell: int, record: bool = true) -> void:
	if cell < 0 or not grid.in_play(cell):
		return
	_dab(grid.seeds[cell], -_stroke_amount(true), "", record)


# Один мазок в точке: и постановка, и снятие, и отмена ходят через него.
func _dab(at: Vector3, amount: float, material: String, record: bool = true) -> void:
	# Размывание — не мазок: оно ничего не кладёт, а тянет поверхность к среднему
	# по соседям. Отменить его вычислением нельзя (сколько снялось, зависит от
	# того, что было вокруг), поэтому в память кладётся сам список прибавок.
	if material == "smooth" and amount > 0.0:
		_flush_focus = at
		var delta: Dictionary = grid.blur_at(at, _brush_radius() * 1.15, BLUR)
		if delta.is_empty():
			return
		_after_field_change(delta.keys())
		if record:
			history.append({"blur": delta, "group": _group})
		return

	# КАМЕНЬ БОЛЬШЕ НЕ ЖМЁТСЯ. Прежде он клался теснее земли — «глыба должна
	# быть плотным телом, а не расплывшейся насыпью». Мысль верная, но она
	# столкнулась с другой: складки у камня заданы в МЕТРАХ (доли 6.25 и 3.6 м,
	# пласт 3.3 м), а глыба выходила 5.1 м поперёк. Складка крупнее глыбы режет
	# её целиком — и вместо слоя выходит лезвие через всё тело. Это и было на
	# кадре у пользователя.
	#
	# Замерено на одной и той же массе (доля рёбер круче 45° и излом):
	#   ×0.78 — глыба 5.1 м, 1.5 пласта, излом 9.1°, резких 1.4%, мазок 12 мс
	#   ×1.0  — глыба 6.5 м, 2.0 пласта, излом 7.3°, резких 1.1%, мазок 21 мс
	#   ×1.25 — глыба 8.2 м, 2.5 пласта, излом 6.6°, резких 1.0%, мазок 36 мс
	#   ×1.5  — глыба 9.8 м, 3.0 пласта, излом 5.9°, резких 0.9%, мазок 59 мс
	# Главный выигрыш даёт первый шаг; дальше кривая выполаживается, а цена
	# растёт кубом радиуса.
	#
	# «Плотное тело» при этом не потеряно: его теперь держит не узкий мазок, а
	# поясок краски (`STONE_WAIST`) — порода жмётся вбок внутри тела, и глыба
	# читается отдельным предметом, а не расплывшейся насыпью.
	# Снятие узнаём по знаку: у него своя ширина кисти.
	var rad := _brush_radius(amount < 0.0)
	_stroke(at, rad, amount, material, _stone_push(amount, material))
	if record:
		# КЛАДЁМ В ИСТОРИЮ САМУ ПРАВКУ, а не приказ повторить мазок. Повтор с
		# обратным знаком не годится с тех пор, как мазок стал смотреть на то,
		# что под ним: земля на камне ложится тоньше, а смена породы идёт
		# быстро — при повторе обе величины считались бы уже от другого
		# состояния. Так же давно устроено размывание.
		history.append({"field": grid.last_edit_delta,
			"stone": grid.last_stone_delta, "at": at, "rad": rad,
			"amount": amount, "mat": material, "group": _group})


# Куда мазок ведёт каменистость: кладём камень — к камню, кладём землю — от
# камня, снимаем — тоже от камня, потому что камень уходит вместе с массой.
func _stone_push(amount: float, material: String) -> float:
	# СНЯТИЕ НИЧЕГО НЕ КРАСИТ. Прежде оно уводило каменистость прочь у всего, до
	# чего дотянулось, — «камень уходит вместе с массой». Но уходит только та
	# масса, что стала пустотой; та, что осталась стоять, камнем быть не
	# перестаёт. Подкопав глыбу, игрок получал у неё землю на срезе: замерено —
	# каменистость низа падала с 0.48 до нуля, а шейдер зовёт породой то, что
	# выше половины.
	#
	# Забытая в опустевших ячейках каменистость не мешает: их не видно, а
	# насыпав туда землю, игрок сам её и сотрёт — у земли `stone` равен нулю,
	# и её мазок уводит камень прочь.
	if amount < 0.0:
		return 0.0
	var card: Dictionary = PlantsData.ITEMS.get(material, PlantsData.ITEMS["ground"])
	return float(card.get("stone", 0.0)) * 2.0 - 1.0


# НАСКОЛЬКО ШИРЕ САМОЙ КИСТИ БУДИТ ЗЕЛЕНЬ РУКА. Ровно по кисти было бы мало:
# растение сидит в точке, а видит игрок круг подсветки — отозваться должно всё,
# что в нём, иначе кочка у самого края круга стоит неподвижно, пока соседка в
# пяди от неё тянется.
const BURST_REACH: float = 1.8

# Мазок ложится ровно туда, куда наведён курсор.
func _paint(pick: Dictionary, material: String) -> void:
	if pick.has("pos"):
		_dab(pick["pos"], _stroke_amount(), material)


func _erase(pick: Dictionary) -> void:
	if pick.has("pos"):
		_dab(pick["pos"], -_stroke_amount(true), "")


# КИСТЬ СТИМУЛЯЦИИ РОСТА (решение пользователя 2026-08-28). Обычная кисть: своя
# ширина, удержание, круг подсветки. Всё, что попало в круг И ЯВЛЯЕТСЯ ТОЧКОЙ
# РОСТА, трогается в рост — не растение целиком, а именно точка (разбор точек —
# в `_growth_point`).
#
# ПРЕЖДЕ ЗЕЛЕНЬ БУДИЛ ЛЮБОЙ МАЗОК ЗЕМЛЁЙ, и это тоже была её задача. Теперь
# снято по её же решению «только новая кисть»: лепить рельеф можно, не боясь
# разогнать сад, а рост стал отдельным осознанным действием.
func _stimulate_at(screen_pos: Vector2) -> void:
	if plants == null:
		return
	var pick := _pick(screen_pos)
	if not pick.has("pos"):
		return
	_wake_plants(pick["pos"], _brush_radius())


func _wake_plants(at: Vector3, radius: float) -> void:
	if plants != null:
		plants.burst_at(at, radius * BURST_REACH)


# Отменяем ВСЁ ОДНО ПРОВЕДЕНИЕ кистью, а не последний мазок. Пока кнопка
# держалась, мазки шли десятками, и снимать их поодиночке — мука.
func _undo() -> void:
	if history.is_empty():
		return
	if story.active() and not story.may_undo():
		return
	var mark: int = int(history[history.size() - 1].get("group", 0))
	_undo_one()
	if mark == 0:
		return
	while not history.is_empty() \
			and int(history[history.size() - 1].get("group", 0)) == mark:
		_undo_one()


func _undo_one() -> void:
	var a = history.pop_back()
	# Мазок снимается вычитанием ровно того, что прибавил, в том же месте —
	# и по массе, и по каменистости. Поэтому отмена повторяет мазок с обратным
	# знаком по обеим величинам, а не «снимает землю»: снятие увело бы камень
	# прочь и там, где мазок его прибавил.
	if a.has("blur"):
		# Размывание снимается вычитанием ровно тех прибавок, которые оно
		# положило: заново их не вычислить — они зависели от прежнего рельефа.
		_after_field_change(grid.apply_delta(a["blur"], -1.0))
	elif a.has("field"):
		# ГЛЫБУ РАЗМАТЫВАЕМ ОТДЕЛЬНО. Она не поле и не краска: это счёт масс по
		# мазкам, из которого считается шов между глыбами, а шов входит в поле.
		# Забудь про неё — и после отмены остаётся живая глыба с массой, а вместе
		# с нею и остаток поля (замерено: 0.014 при норме ноль).
		var back: float = -_stone_push(float(a["amount"]), String(a["mat"]))
		if back * -float(a["amount"]) > 0.0:
			grid._claim_lump(a["at"], float(a["rad"]), -float(a["amount"]))
		_after_field_change(grid.apply_delta(a["field"], -1.0, a["stone"]))
	elif a.has("story"):
		story.unplant(int(a["plant"]), String(a["story"]))
	elif a.has("plant"):
		for pid in a.get("with", [a["plant"]]):
			plants.remove_at(int(pid))
	elif a["added"]:
		_remove(a["cell"], false)
	else:
		_place(a["cell"], a.get("was", "ground"), false)


# --- Что под курсором --------------------------------------------------------
func _pick(screen_pos: Vector2) -> Dictionary:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 2000.0)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	# Луч ни во что не попал — целиться не во что. Прежде тут целились в плоскость
	# земли, чтобы поставить первый блок на пустую карту; нынешняя кисть кладёт
	# мазок по точке попадания и без неё не делает ничего.
	if result.is_empty():
		return {}

	# Луч попал в саму видимую поверхность, а не в подложенное тело ячейки.
	# Отступив от точки попадания по нормали внутрь, находим семя под
	# поверхностью: от него подсветка ведёт накладку.
	var pos: Vector3 = result.position
	var nrm: Vector3 = result.normal
	var step: float = CELL_SPACING * 0.55
	return {"hit": grid.cell_at(pos - nrm * step), "pos": pos}


# --- Подсветка грани ---------------------------------------------------------
# Курсор — мягкое светящееся пятно там, куда придётся мазок. Линии контура
# на крутых местах видны с ребра и читались криво; пятно понятно с любой
# стороны и не спорит с самой формой земли.
#
# Пятно посадки ярче и желтее пятна лепки, и вдвое меньше: по одному взгляду
# видно, что сейчас произойдёт — ляжет земля или сядет росток.
const DIG_TONE := Color(0.42, 0.72, 0.34)
const PLANT_TONE := Color(0.62, 0.98, 0.26)

func _setup_frame() -> void:
	frame_mat = ShaderMaterial.new()
	frame_mat.shader = load("res://Cursor.gdshader")
	frame_node = MeshInstance3D.new()
	frame_node.material_override = frame_mat
	frame_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	frame_node.visible = false
	add_child(frame_node)
	_setup_find()


# =============================================================================
#  МЕТКА НАХОДКИ — ГДЕ ИМЕННО ЭТО СЛУЧИЛОСЬ
# =============================================================================
#
# Её решение 2026-10-02: «когда выполняются условия задания, нужно на местности
# показать, где конкретно это произошло… временная обводка или указатель места
# появления лиамоха».
#
# МЕТКА О ДВУХ ЧАСТЯХ, и это не украшение, а две разные задачи:
#   * ПЯТНО ПО ЗЕМЛЕ — точное место. Берём ту же накладку, что у курсора
#     (копия поверхности с `Cursor.gdshader`): она лежит по форме земли, на
#     бугре выгибается, в ложбине проседает. Но в густых зарослях её не видно;
#   * ОГОНЁК НАД НЕЙ (`Find.gdshader`) — чтобы НАЙТИ. Висит над зарослями, всегда
#     лицом к камере и рисуется поверх всего: подсказка, которую закрывает лист,
#     подсказкой не работает.
#
# МЕТКА ОДНА НА САД. Второе рождение переносит её на себя — так она не
# превращается в россыпь огней по всему острову, а всегда говорит про последнее
# событие. Для уровня этого довольно: там рождение и есть цель.
const FIND_TONE := Color(1.0, 0.86, 0.42)
const FIND_REACH: float = 0.75       # радиус пятна по земле, м
const FIND_LIFT: float = 1.15        # на сколько огонёк висит над землёй, м
const FIND_HOLD: float = 12.0        # сколько горит в полную силу, с
const FIND_FADE: float = 4.0         # ... и за сколько гаснет

var find_glow: MeshInstance3D        # пятно по земле
var find_glow_mat: ShaderMaterial
var find_mark: MeshInstance3D        # огонёк над ним
var find_mark_mat: ShaderMaterial
var _find_left: float = 0.0


func _setup_find() -> void:
	find_glow_mat = ShaderMaterial.new()
	find_glow_mat.shader = load("res://Cursor.gdshader")
	find_glow_mat.set_shader_parameter("tone", FIND_TONE)
	find_glow_mat.set_shader_parameter("reach", FIND_REACH)
	find_glow_mat.set_shader_parameter("strength", 0.7)
	find_glow = MeshInstance3D.new()
	find_glow.material_override = find_glow_mat
	find_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	find_glow.visible = false
	add_child(find_glow)
	find_mark_mat = ShaderMaterial.new()
	find_mark_mat.shader = load("res://Find.gdshader")
	find_mark_mat.set_shader_parameter("tone", FIND_TONE)
	find_mark_mat.set_shader_parameter("size", 0.42)
	find_mark = MeshInstance3D.new()
	find_mark.mesh = QuadMesh.new()
	find_mark.material_override = find_mark_mat
	find_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Билборд выключает отсечение по своему телу: квад вечно крутится, и движок
	# считает его то видимым, то нет. Меткам это ни к чему — их две на весь сад.
	find_mark.extra_cull_margin = 16.0
	find_mark.visible = false
	add_child(find_mark)


# ОТМЕТИТЬ МЕСТО. Зовут при рождении на стыке (`_meet_born` в растениях).
func mark_find(at: Vector3) -> void:
	if find_mark == null or story == null or not story.active():
		return
	_find_left = FIND_HOLD + FIND_FADE
	find_mark.global_position = at + Vector3(0.0, FIND_LIFT, 0.0)
	find_mark.visible = true
	find_mark_mat.set_shader_parameter("fade", 1.0)
	# Пятно по земле собираем так же, как накладку курсора: кусок поверхности
	# вокруг места. Собирается один раз на метку, а не каждый кадр.
	var here: int = grid.cell_at(at)
	if here < 0 or not grid.in_play(here):
		find_glow.visible = false
		return
	var node: Vector3i = grid.node_of(here)
	var span := int(ceil(FIND_REACH / CELL_SPACING)) + 1
	var edge := Vector3i(span, span, span)
	find_glow.mesh = SurfaceScript.build(grid, node - edge, node + edge)
	find_glow.visible = find_glow.mesh != null
	find_glow_mat.set_shader_parameter("spot", at)
	find_glow_mat.set_shader_parameter("strength", 0.7)


# ЧАСЫ МЕТКИ СТОЯТ, ПОКА ГОВОРИТ СПУТНИК. Иначе выходит нелепость: метка
# загорается вместе с победным разговором и гаснет, пока игрок его читает, —
# то есть ровно к тому мигу, когда он наконец поднимет глаза на остров.
func _update_find(delta: float) -> void:
	if _find_left <= 0.0:
		return
	if story != null and story.talking():
		return
	_find_left -= delta
	if _find_left <= 0.0:
		find_mark.visible = false
		find_glow.visible = false
		return
	var fade: float = clampf(_find_left / FIND_FADE, 0.0, 1.0)
	find_mark_mat.set_shader_parameter("fade", fade)
	find_glow_mat.set_shader_parameter("strength", 0.7 * fade)


# Показываем тонкий контур того, что появится по клику: глыбы или пятачка.
func _update_frame() -> void:
	if _hide_cursor or photo_mode:
		frame_node.visible = false
		return
	if PlantsData.is_plant(current_tool) or PlantsData.is_prop(current_tool):
		_update_frame_spot()
		return
	# ПОДСВЕТКА ПОКАЗЫВАЕТ ТО, ЧТО СДЕЛАЕТ КИСТЬ, — и ничего сверх того. Кисть
	# кладёт мазок ПО ТОЧКЕ под курсором (`_paint`) и про соседние ячейки не
	# знает вовсе. А подсветка пряталась, если ячейка СНАРУЖИ поверхности
	# оказывалась породой: это осталось от прежнего инструмента, который ставил
	# блок в ячейку, и с нынешней кистью не связано ничем.
	#
	# Наружу шагали на полшага решётки, и в узкой щели или под
	# нависшим краем этот шаг упирался в камень напротив. Выходило хуже всего
	# там, где игрок как раз и хочет подровнять: кисть работает, а курсор
	# погас — и место выглядит неприкасаемым.
	var pick := _pick(get_viewport().get_mouse_position())
	if not pick.has("pos"):
		frame_node.visible = false
		frame_id = ""
		return
	# Накладку ведём от ячейки ПОД поверхностью, а не от той, что снаружи:
	# именно её видно, и она есть всегда, пока луч во что-то попал.
	var here: int = int(pick["hit"])
	if here < 0 or not grid.in_play(here):
		frame_node.visible = false
		frame_id = ""
		return
	frame_node.visible = true

	# Точка прицела ходит непрерывно, поэтому её передаём каждый кадр, а вот
	# накладку по форме земли пересобираем только при смене ячейки — иначе
	# считали бы её по шестьдесят раз в секунду впустую.
	# Показываем ТУ кисть, которой сейчас будут работать: у снятия она своя.
	# Пока кнопка не нажата, о намерении говорит только Shift — у боковой
	# кнопки состояния «наведено» не бывает.
	var erasing: bool = held_erase if held else (erase_mode or Input.is_key_pressed(KEY_SHIFT))
	# Подсветка чуть уже самого мазка — чтобы контур не заезжал за то, что
	# кисть на самом деле тронет. Ходит вместе с шириной кисти.
	var rad: float = _brush_radius(erasing) * 0.94
	frame_mat.set_shader_parameter("spot", pick["pos"])
	frame_mat.set_shader_parameter("reach", rad)
	frame_mat.set_shader_parameter("tone", DIG_TONE)
	frame_mat.set_shader_parameter("strength", 0.55)

	var id := "%d:%d" % [here, _active_brush(erasing)]
	if id == frame_id:
		return
	frame_id = id
	var node: Vector3i = grid.node_of(here)
	# Накладка должна вмещать весь круг подсветки, иначе контур обрезается
	# квадратом. Считаем от настоящего радиуса, а не от номера кисти.
	var span := int(ceil(_brush_radius(erasing) / CELL_SPACING)) + 1
	var edge := Vector3i(span, span, span)
	frame_node.mesh = SurfaceScript.build(grid, node - edge, node + edge)
	if frame_node.mesh == null:
		frame_node.visible = false


# Куда указывает курсор на земле: сама точка и наклон под ней. Луч ловит
# видимую поверхность, а наклон берём у поля — у луча он скачет на кромках.
func _pick_spot(screen_pos: Vector2) -> Dictionary:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 2000.0)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return {}
	var on: Dictionary = grid.surface_near(result.position)
	if on.is_empty():
		return {}
	return on


func _try_put(screen_pos: Vector2) -> void:
	var spot := _pick_spot(screen_pos)
	if spot.is_empty():
		return
	if PlantsData.is_prop(current_tool):
		return                       # объекты ждут своего переезда
	if story.active():
		if _group != 0 and not history.is_empty() and history[-1].has("story") \
				and int(history[-1].get("group", 0)) == _group:
			return
		if not story.can_plant(current_tool):
			return
		var sown: int = plants.plant_at(spot["pos"], current_tool)
		if sown < 0:
			story.refused()
			return
		story.planted(current_tool)
		history.append({"plant": sown, "group": _group, "story": current_tool})
		return
	var pid: int = plants.plant_at(spot["pos"], current_tool)
	if pid >= 0:
		history.append({"plant": pid, "group": _group, "with": plants.last_sown.duplicate()})


# Убрать то, что растёт под прицелом.
func _try_clear(screen_pos: Vector2) -> void:
	if story.active():
		return
	var spot := _pick_spot(screen_pos)
	if spot.is_empty():
		return
	var pid: int = plants.nearest_to(spot["pos"], CELL_SPACING * 0.6)
	if pid >= 0:
		plants.remove_at(pid)


# --- Панели ------------------------------------------------------------------
# Панель слева отдана ТОЛЬКО выбору: что кладём и какой ширины кисть. Время
# уехало в свою панель справа — оно к выбору породы отношения не имеет, а две
# строки наверху отодвигали список вниз и мешали читать его как одно целое.
#
# Список ужат: мельче шрифт, теснее строки, подписи без отступов пробелами.
# Подсказки к ярусам («самые высокие») ушли во всплывающие — они длиннее самих
# названий и вдвое расширяли панель.
const UI_FONT: int = 13
const UI_FONT_SMALL: int = 11

# ПАНЕЛЬ НА СТЕКЛЕ ВДВОЕ КРУПНЕЕ. Палец толще курсора: строка в одиннадцать
# пунктов пальцем не выбирается — промахи идут один за другим. На мыши всё
# остаётся как было: там мелкий плотный список выверен и менять его незачем.
var ui_scale: float = 1.0

# ВО СКОЛЬКО РАЗ ПАНЕЛЬ КРУПНЕЕ НА СТЕКЛЕ, считая от плотности экрана.
#
# Godot рисует в НАСТОЯЩИХ пикселях экрана, а у телефона их два-три на каждый
# условный. Поэтому постоянный множитель врёт: одно и то же число даёт разный
# размер под пальцем на разных телефонах, и чем экран плотнее, тем панель
# мельче. Берём плотность и умножаем на два — палец толще курсора, и вдвое
# крупнее мышиной вёрстки это как раз его размер.
const TOUCH_GAIN: float = 2.0      # во сколько раз крупнее мышиного при той же плотности
const TOUCH_UI_SIZE: float = 2.0 / 3.0


var _ui_check_touch: bool = false
var _ui_check_web: bool = false
var _ui_check_density: float = 2.0
var _mobile_preview: bool = false


func ui_px(size: float) -> int:
	return roundi(size * ui_scale)


func _screen_ui_scale() -> float:
	if _portrait_touch_ui():
		var screen := get_viewport().get_visible_rect().size
		var touch_density := _ui_check_density if _ui_check_touch else _screen_density()
		return maxi(1, mini(ceili(touch_density * 1.5),
			mini(floori((screen.x - 24.0) / 210.0), floori(screen.y / 440.0)))) * TOUCH_UI_SIZE
	if _ui_check_touch:
		return 4.0
	if _touch_ui():
		return clampi(roundi(_screen_density() * TOUCH_GAIN), 2, 6)
	# НА МЫШИ РАЗМЕР МЕНЮ РЕШАЕТ ДОЛЯ ОКНА, А НЕ ПЛОТНОСТЬ. Жёсткая база тут
	# не живёт: под маленькое окно её просили поднять, под растянутое — она же
	# оказывалась «слишком крупной» (два решения пользователя 2026-08-31 за
	# один вечер, в разные стороны). Поэтому старт — с потолка, а правило доли
	# (`_fit_menu`) ужимает панель, пока она не уместится в свою часть окна:
	# большое окно — крупное меню, маленькое — мелкое, само.
	return 8


# Сенсорность и размер — разные вещи: крупный интерфейс бывает и на мыши
# (плотный экран), а тач-повадки — двойное нажатие посадки, кнопки отмены и
# наклона — только там, где есть стекло.
func _touch_ui() -> bool:
	return _ui_check_touch or _mobile_preview or DisplayServer.is_touchscreen_available()


func _portrait_touch_ui() -> bool:
	var screen := get_viewport().get_visible_rect().size
	return _touch_ui() and screen.x < screen.y


# МЕНЮ НЕ ЗАНИМАЕТ БОЛЬШЕ СЕДЬМОЙ ЧАСТИ ЭКРАНА.
#
# Множитель от плотности даёт панель одного размера под пальцем на любом
# телефоне — но на небольшом экране этот размер съедает пол-вида, и играть
# становится не во что. Поэтому после вёрстки меряем, что вышло, и если панель
# перебрала долю — СОБИРАЕМ ЗАНОВО с меньшим множителем.
#
# Готовую панель не сжимаем намеренно: сжатая рисует шрифт из чужого кегля и
# мылит его, а список мы только что делали читаемым.
const MENU_SHARE: float = 1.0 / 7.0
# НА ПЛОТНЫХ ЭКРАНАХ БЕЗ СТЕКЛА ДОЛЯ ВТРОЕ СТРОЖЕ (решение пользователя
# 2026-08-31): 1/7 писалась под телефон, где панель должна быть под пальцем;
# на большом мониторе высокого разрешения та же доля раздувает меню на
# пол-вида, стоит растянуть окно.
const MENU_SHARE_DENSE: float = 1.0 / 21.0

func _screen_density() -> float:
	if _ui_check_web:
		return _ui_check_density
	if _mobile_preview:
		return 3.0
	var density: float = DisplayServer.screen_get_scale()
	if density <= 0.0:
		var dpi: int = DisplayServer.screen_get_dpi()
		density = float(dpi) / 96.0 if dpi > 0 else 1.0
	return density


func _menu_share() -> float:
	if _touch_ui():
		return MENU_SHARE
	return MENU_SHARE_DENSE if _screen_density() >= 1.5 else MENU_SHARE


func _menu_scale_floor() -> float:
	if _touch_ui() or not (_ui_check_web or OS.has_feature("web")):
		return 1.0
	var view := get_viewport().get_visible_rect().size
	var density := _screen_density() * view.x / maxi(get_window().size.x, 1)
	return clampf(density, 1.0, maxf(1.0, minf(view.x / 900.0, view.y / 600.0)))


var _resize_wait: bool = false
var toolbar_layer: CanvasLayer
var toolbar_panel: PanelContainer
var time_panel: PanelContainer


# ОКНО ПЕРЕКРОИЛИ — ЖДЁМ, ПОКА ПЕРЕСТАНУТ ТЯНУТЬ. Пересобирать панель на каждом
# кадре растягивания незачем: считаем от последнего изменения размера.
func _on_window_resized() -> void:
	if _resize_wait or (quality != null and quality.switching_resolution):
		return
	_resize_wait = true
	get_tree().create_timer(0.4).timeout.connect(_refit_ui)


# Отложенный вызов — тоже методом: пока тикает эта пауза, сцену могли перечитать
# («новый остров»), и лямбда потащила бы за собой уже мёртвую сцену.
func _refit_ui() -> void:
	_resize_wait = false
	ui_scale = _screen_ui_scale()
	_fit_menu()


func _rescale_web_ui(factor: float) -> void:
	if toolbar_panel == null or _menu_probe or _resize_wait:
		return
	var groups := group_open.duplicate()
	var branches := branch_open.duplicate()
	ui_scale = maxf(_menu_scale_floor(), ui_scale * factor)
	_setup_hint()
	_clear_toolbar()
	_setup_toolbar()
	group_open.merge(groups, true)
	branch_open.merge(branches, true)
	_refresh_toolbar()


var _menu_probe: bool = false
var _fit_gen: int = 0

func _fit_menu() -> void:
	_fit_gen += 1
	var gen: int = _fit_gen
	if _portrait_touch_ui():
		_menu_probe = false
		_setup_hint()
		_clear_toolbar()
		_setup_toolbar()
		if not await _frame_alive() or not await _frame_alive():
			return
		if gen == _fit_gen:
			story.refit()
		return
	_menu_probe = true
	_clear_toolbar()
	_setup_toolbar()
	var minimum := _menu_scale_floor()
	# Ужимаем шагами: множитель целый, и одного пересчёта хватает почти всегда,
	# но запас на случай, если доля окажется совсем тесной.
	for _step in range(4):
		if ui_scale <= minimum:
			break
		# Контейнеры считают свой размер не сразу — ждём, пока вёрстка осядет.
		# Остров могли сменить, пока ждали (`_frame_alive`), — тогда меню некому.
		if not await _frame_alive():
			return
		if not await _frame_alive():
			return
		if gen != _fit_gen:
			return
		if toolbar_panel == null:
			break
		var screen: Vector2 = get_viewport().get_visible_rect().size
		var budget: float = screen.x * screen.y * _menu_share()
		var taken: float = toolbar_panel.size.x * toolbar_panel.size.y
		if taken <= 0.0 or taken <= budget:
			break
		# Площадь растёт как квадрат множителя, поэтому нужную долю берём
		# корнем. Округляем ВНИЗ: лучше чуть мельче доли, чем чуть крупнее.
		var want := floorf(ui_scale * sqrt(budget / taken))
		ui_scale = maxf(minimum, minf(want, ui_scale - 1.0))
		_clear_toolbar()
		_setup_toolbar()
	_menu_probe = false
	if _touch_ui():
		ui_scale *= TOUCH_UI_SIZE
	_setup_hint()
	_clear_toolbar()
	_setup_toolbar()


func _story_menu() -> bool:
	return story.active() and not _menu_probe


func _clear_toolbar() -> void:
	if toolbar_layer != null:
		toolbar_layer.visible = false      # чтобы старая не мелькнула поверх новой
		toolbar_layer.queue_free()
	toolbar_layer = null
	toolbar_panel = null
	time_panel = null
	# Значки и спрятанные части принадлежат снесённым панелям: держать их
	# дальше значило бы трогать мёртвые узлы при первом же нажатии.
	menu_bodies.erase("tools")
	menu_bodies.erase("time")
	menu_bodies.erase("story")
	menu_folds.erase("tools")
	menu_folds.erase("time")
	menu_folds.erase("story")
	menu_titles.erase("tools")
	menu_titles.erase("time")
	menu_titles.erase("story")
	if story != null:
		story.panel_cleared()
	group_headers.clear()
	group_boxes.clear()
	group_open.clear()
	branch_headers.clear()
	branch_boxes.clear()
	branch_open.clear()
	tool_buttons.clear()
	speed_roll = null
	weather_roll = null
	quality_roll = null
	hour_slider = null
	hour_label = null
	brush_roll = null
	erase_roll = null
	grow_roll = null
	blur_roll = null
	mode_buttons.clear()


# Просвет между переключателями. На мыши его нет — там они читаются как одна
# строка; на стекле подложки без просвета слиплись бы в сплошную плашку.
func _chip_gap() -> int:
	return ui_px(4) if _touch_ui() else 0


func _chip_row() -> Container:
	if not _portrait_touch_ui():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", _chip_gap())
		return row
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", _chip_gap())
	flow.add_theme_constant_override("v_separation", _chip_gap())
	flow.custom_minimum_size.x = maxf(0.0,
		get_viewport().get_visible_rect().size.x * 0.24 - 2.0 * _glass_inset(true))
	return flow


const GLASS_INSET := 17


func _glass_inset(compact_sides: bool = false) -> int:
	if not _portrait_touch_ui():
		return ui_px(GLASS_INSET)
	return ui_px(5 if compact_sides else 8)


func _glass_box(compact_sides: bool = false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		box.set_content_margin(side, _glass_inset())
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		box.set_content_margin(side, _glass_inset(compact_sides))
	return box


func _portrait_scroll(parent: VBoxContainer, body: VBoxContainer, height_share: float) -> void:
	if not _portrait_touch_ui():
		parent.add_child(body)
		return
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.scroll_deadzone = ui_px(4)
	parent.add_child(scroll)
	scroll.add_child(body)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fit := func():
		scroll.visible = body.visible
		var minimum := body.get_combined_minimum_size()
		minimum.y = minf(minimum.y, get_viewport().get_visible_rect().size.y * height_share)
		scroll.custom_minimum_size = minimum
	body.minimum_size_changed.connect(fit)
	body.visibility_changed.connect(fit)
	fit.call()


# Кнопка списка: плоская, без рамки фокуса, с мелким шрифтом и тесными полями.
#
# `chip` — для коротких переключателей (режим, ширина, время). На стекле они
# получают подложку: у слов «класть» и «снять», набранных просто текстом, нет
# ничего, что говорило бы «сюда можно ткнуть». В списке пород подложки НЕ
# ставим — там строки идут подряд, и десяток плашек читался бы рябью.
func _list_button(size: int = -1, chip: bool = false, chip_padding_x: int = 6) -> Button:
	var b := Button.new()
	if _portrait_touch_ui():
		b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", ui_px(UI_FONT if size < 0 else size))
	b.add_theme_constant_override("h_separation", 0)
	# Поля у кнопки по умолчанию щедрые — из них и набегает высота списка.
	# Подменяем их пустой рамкой с узкими полями, иначе шрифт мельче, а строки
	# всё те же.
	var tight := StyleBoxEmpty.new()
	tight.content_margin_left = 2 * ui_scale
	tight.content_margin_right = 4 * ui_scale
	tight.content_margin_top = 1 * ui_scale
	tight.content_margin_bottom = 1 * ui_scale
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, tight)
	if chip:
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_style_chip(b, chip_padding_x)
	return b


func _style_chip(button: Button, padding_x: int = 6) -> void:
	button.flat = false
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color.TRANSPARENT
		if state == "hover":
			box.bg_color = Color(0.78, 0.93, 0.83, 0.15)
		elif state == "pressed":
			box.bg_color = Color(0.78, 0.93, 0.83, 0.27)
		box.set_corner_radius_all(ui_px(7))
		box.content_margin_left = padding_x * ui_scale
		box.content_margin_right = padding_x * ui_scale
		box.content_margin_top = 3 * ui_scale
		box.content_margin_bottom = 3 * ui_scale
		button.add_theme_stylebox_override(state, box)


func _glass_panel(panel: PanelContainer) -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://GlassPanel.gdshader")
	var backing := Node2D.new()
	backing.show_behind_parent = true
	panel.add_child(backing)
	var glass := ColorRect.new()
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glass.material = material
	backing.add_child(glass)
	var fit := func():
		glass.size = panel.size
		material.set_shader_parameter("panel_size", panel.size)
		material.set_shader_parameter("ui_scale", ui_scale)
	panel.resized.connect(fit)
	fit.call()


# =============================================================================
#  МЕНЮ СВОРАЧИВАЮТСЯ ДО ОДНОЙ ИКОНКИ
# =============================================================================
#
# Её просьба 12.09.2026: «добавь для всех меню сворачиваемость до состояния
# одной иконки». Свернуть можно все три: список инструментов слева, время
# справа и подсказку сверху. От свёрнутого остаётся ровно значок на своём
# прежнем месте, и он же разворачивает меню обратно.
#
# ЗНАЧКИ РИСУЮТСЯ КОДОМ, А НЕ БЕРУТСЯ ИЗ ШРИФТА. Шрифт игры знает буквы и
# цифры, а всякий знак вроде ≡ или ▾ рисует пустой рамкой с кодом внутри —
# грабля, на которой уже стояли. Рисунок из нескольких полосок читается
# одинаково везде и растёт вместе с остальным интерфейсом (`ui_scale`).
#
# Состояние живёт в `menu_open` и ПЕРЕЖИВАЕТ ПЕРЕСБОРКУ ПАНЕЛЕЙ: её делает
# всякое изменение размера окна, и свёрнутое меню не должно от этого
# разворачиваться само.
var menu_open: Dictionary = {"tools": true, "time": true, "hint": false, "story": false}
var menu_bodies: Dictionary = {}      # ключ меню -> та часть, что прячется
var menu_folds: Dictionary = {}       # ключ меню -> его значок
var menu_titles: Dictionary = {}      # ключ меню -> подпись рядом со значком
# Чем меню показывается, когда свёрнуто: список — полосками, время — часами,
# подсказка — буквой «i».
const MENU_ICON: Dictionary = {"tools": "bars", "time": "clock", "hint": "info",
	"story": "flag"}
const ICON_ROWS := {
	"undo": ["..........", "...####...", ".##....#..", "##......#.",
		"#####...#.", "........#.", "........#.", "...#...#..", "....###...", ".........."],
	"tilt_up": ["..........", "..........", "....##....", "...####...",
		"..##..##..", ".##....##.", "....##....", "....##....", "....##....", ".........."],
	"tilt_down": ["..........", "....##....", "....##....", "....##....",
		".##....##.", "..##..##..", "...####...", "....##....", "..........", ".........."],
	"levels_right": ["..........", "..........", "...##.....", "...###....",
		"...####...", "...####...", "...###....", "...##.....", "..........", ".........."],
	"levels_down": ["..........", "..........", "..........", "..######..",
		"..######..", "...####...", "....##....", "..........", "..........", ".........."],
}


# Значок рисуем по клеточкам условной сетки 10×10, а клетку берём в `px`
# экранных точек: так он остаётся чётким на любом масштабе интерфейса.
func _icon_texture(kind: String, px: int) -> ImageTexture:
	var unit: int = maxi(px, 1)
	var side: int = 10 * unit
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Color(1, 1, 1, 0.88)
	if kind == "bars":
		for row in [2, 5, 8]:
			img.fill_rect(Rect2i(unit, row * unit, side - 2 * unit, unit), ink)
	elif kind == "clock":
		var mid: float = float(side) * 0.5
		for y in range(side):
			for x in range(side):
				var off: float = Vector2(float(x) + 0.5 - mid,
					float(y) + 0.5 - mid).length()
				if off <= mid - 0.5 * float(unit) and off >= mid - 1.5 * float(unit):
					img.set_pixel(x, y, ink)
		# Стрелки: короткая вправо, длинная вверх — так часы читаются и в
		# десять точек шириной.
		img.fill_rect(Rect2i(4 * unit, 2 * unit, unit, 3 * unit), ink)
		img.fill_rect(Rect2i(5 * unit, 4 * unit, 2 * unit, unit), ink)
	elif kind == "info":
		img.fill_rect(Rect2i(4 * unit, unit, 2 * unit, 2 * unit), ink)
		img.fill_rect(Rect2i(4 * unit, 4 * unit, 2 * unit, 5 * unit), ink)
	elif kind == "flag":
		img.fill_rect(Rect2i(2 * unit, unit, unit, 8 * unit), ink)
		img.fill_rect(Rect2i(3 * unit, unit, 5 * unit, 4 * unit), ink)
	elif ICON_ROWS.has(kind):
		var rows: Array = ICON_ROWS[kind]
		for y in range(rows.size()):
			for x in range(rows[y].length()):
				if rows[y][x] == "#":
					img.fill_rect(Rect2i(x * unit, y * unit, unit, unit), ink)
	else:
		# «Свернуть» — одна полоска поперёк: меню схлопнется в неё саму.
		img.fill_rect(Rect2i(unit, 4 * unit, side - 2 * unit, 2 * unit), ink)
	return ImageTexture.create_from_image(img)


func _icon_button(key: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = "Свернуть меню до значка" if bool(menu_open.get(key, true)) \
		else "Развернуть меню"
	b.icon = _icon_texture("fold" if bool(menu_open.get(key, true))
		else String(MENU_ICON.get(key, "bars")), ui_px(1))
	var tight := StyleBoxEmpty.new()
	tight.content_margin_left = 3 * ui_scale
	tight.content_margin_right = 3 * ui_scale
	tight.content_margin_top = 2 * ui_scale
	tight.content_margin_bottom = 2 * ui_scale
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, tight)
	# На стекле у значка должна быть подложка: сам по себе он слишком мелок,
	# чтобы по нему целиться пальцем, и не выглядит нажимаемым.
	var padding_x := 3 if key == "tools" and _portrait_touch_ui() else 6
	_style_chip(b, padding_x)
	b.pressed.connect(_toggle_menu.bind(key))
	menu_folds[key] = b
	return b


func _toggle_menu(key: String) -> void:
	var open: bool = not bool(menu_open.get(key, true))
	menu_open[key] = open
	if key == "hint":
		_setup_hint()
		return
	var body = menu_bodies.get(key)
	if body is Control:
		body.visible = open
	var title = menu_titles.get(key)
	if title is Control and key != "story":
		title.visible = open
	var fold = menu_folds.get(key)
	if fold is Button:
		fold.icon = _icon_texture("fold" if open
			else String(MENU_ICON.get(key, "bars")), ui_px(1))
		fold.tooltip_text = "Свернуть меню до значка" if open else "Развернуть меню"


func _setup_toolbar() -> void:
	var layer := CanvasLayer.new()
	layer.visible = not photo_mode
	if _menu_probe:
		layer.offset = Vector2(-100000.0, 0.0)
	add_child(layer)
	toolbar_layer = layer

	var panel := PanelContainer.new()
	toolbar_panel = panel
	panel.add_theme_stylebox_override("panel", _glass_box(true))
	_glass_panel(panel)
	var dock := VBoxContainer.new()
	dock.anchor_bottom = 1.0
	dock.offset_left = 12
	dock.offset_bottom = -12
	dock.alignment = BoxContainer.ALIGNMENT_END
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(dock)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	dock.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	panel.add_child(column)

	var fold_row := HBoxContainer.new()
	fold_row.alignment = BoxContainer.ALIGNMENT_END
	fold_row.add_theme_constant_override("separation", ui_px(2 if _portrait_touch_ui() else 4))
	column.add_child(fold_row)
	fold_row.add_child(_icon_button("tools"))

	var fold_body := VBoxContainer.new()
	fold_body.add_theme_constant_override("separation", 0)
	fold_body.visible = _menu_probe or bool(menu_open.get("tools", true))
	_portrait_scroll(column, fold_body, 0.19)
	menu_bodies["tools"] = fold_body
	# Дальше всё меню кладётся ВНУТРЬ сворачиваемой части, а не в саму колонку.
	column = fold_body

	var sections := VBoxContainer.new()
	sections.add_theme_constant_override("separation", ui_px(6))
	column.add_child(sections)
	for group in PlantsData.GROUPS:
		var g: int = group["key"]
		if g in HIDDEN_GROUPS:
			continue
		if _story_menu() and not _story_has_any(group["tiers"]):
			continue
		var section := VBoxContainer.new()
		section.add_theme_constant_override("separation", 0)
		sections.add_child(section)
		var head := _list_button()
		head.pressed.connect(_toggle_group.bind(g))
		if group_headers.is_empty():
			head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			head.visible = fold_body.visible
			fold_row.add_child(head)
			fold_row.move_child(head, 0)
			menu_titles["tools"] = head
		else:
			section.add_child(head)

		var body := VBoxContainer.new()
		body.add_theme_constant_override("separation", 0)
		section.add_child(body)

		var tiers: Array = group["tiers"]
		var single: bool = tiers.size() == 1
		for t in tiers:
			var ids := PlantsData.of_tier(t).filter(
				func(id: String) -> bool:
					return id != "smooth" and (not _story_menu() or story.allows(id)))
			if ids.is_empty():
				continue
			var show_branch := not single and ids.size() > 1
			if show_branch:
				var sub := _list_button(UI_FONT - 1)
				sub.pressed.connect(_toggle_branch.bind(t))
				sub.tooltip_text = String(PlantsData.tier_info(t)["hint"])
				body.add_child(sub)
				branch_headers[t] = sub

			var items := VBoxContainer.new()
			items.add_theme_constant_override("separation", 0)
			body.add_child(items)
			branch_boxes[t] = items
			branch_open[t] = true

			for id in ids:
				var button := _list_button(UI_FONT - (2 if show_branch else 1), _story_menu())
				button.alignment = HORIZONTAL_ALIGNMENT_LEFT
				button.pressed.connect(_select_tool.bind(id))
				items.add_child(button)
				tool_buttons[id] = button

		group_headers[g] = head
		group_boxes[g] = body
		group_open[g] = true

	if not _story_menu() or story.allows("grow"):
		var grow := _list_button(UI_FONT, _story_menu())
		grow.alignment = HORIZONTAL_ALIGNMENT_LEFT
		grow.pressed.connect(_select_tool.bind("grow"))
		sections.add_child(grow)
		tool_buttons["grow"] = grow

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	column.add_child(gap)

	# Режим — над шириной: он решает, что вообще делает мазок, а ширина лишь
	# уточняет размах. С пальца иначе никак — Shift на стекле не нажмёшь.
	var mode_row := _chip_row()
	mode_row.visible = not _story_menu() or story.allows("smooth")
	column.add_child(mode_row)
	var mode_title := Label.new()
	mode_title.text = "режим "
	mode_title.modulate = Color(1, 1, 1, 0.5)
	mode_title.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	mode_row.add_child(mode_title)
	for mode in MODES:
		var button := _list_button(UI_FONT_SMALL, true)
		button.visible = not _story_menu() or mode["id"] == "smooth"
		button.pressed.connect(_set_brush_mode.bind(mode["id"]))
		mode_row.add_child(button)
		mode_buttons.append(button)

	brush_roll = _add_brush_roll(column, "кисть", _set_brush)
	erase_roll = _add_brush_roll(column, "снять", _set_erase_brush)
	grow_roll = _add_brush_roll(column, "рост", _set_grow_brush)
	blur_roll = _add_brush_roll(column, "размыть", _set_blur_brush)
	brush_roll.visible = not _story_menu() or _story_has_any([0])
	erase_roll.visible = brush_roll.visible
	grow_roll.visible = not _story_menu() or story.allows("grow")
	blur_roll.visible = not _story_menu() or story.allows("smooth")
	_align_roll_faces([brush_roll, erase_roll, grow_roll, blur_roll])

	_setup_time_panel(layer)
	story.build_panel(layer)
	_refresh_toolbar()
	if not _menu_probe and not _portrait_touch_ui():
		story.refit()


func _story_has_any(tiers: Array) -> bool:
	for t in tiers:
		for id in PlantsData.of_tier(t):
			if story.allows(id):
				return true
	return false


# =============================================================================
#  СНИМОК ЭКРАНА
# =============================================================================
#
# Кадр сохраняется В ПАПКУ «ИЗОБРАЖЕНИЯ» пользователя. Не в `user://` — оттуда
# его в собранной демке никто не достанет, а снимок нужен ровно затем, чтобы им
# поделиться.
#
# ПАНЕЛИ НА КАДР НЕ ПОПАДАЮТ. Для демо нужен сад, а не список инструментов;
# прячем все слои поверх мира и подсветку курсора ровно на один кадр. Ждать
# приходится `frame_post_draw`: снимок берётся с уже нарисованного кадра, и без
# ожидания в него попало бы то, что мы только что спрятали.
#
# Имя со временем — чтобы снимки не затирали друг друга: за минуту их делают
# десяток.
func _save_shot() -> String:
	var hidden: Array = []
	for node in get_children():
		if node is CanvasLayer and node.visible:
			node.visible = false
			hidden.append(node)
	var cursor_was: bool = frame_node.visible
	frame_node.visible = false
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	for node in hidden:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.visible = not photo_mode
	frame_node.visible = cursor_was and not photo_mode
	if img == null:
		return "не вышло"
	var t: Dictionary = Time.get_datetime_dict_from_system()
	var shot_name := "сад_%04d-%02d-%02d_%02d%02d%02d.png" % [t["year"], t["month"],
		t["day"], t["hour"], t["minute"], t["second"]]
	# Папка изображений есть не всегда (в вебе её нет вовсе) — тогда кладём
	# рядом с сохранением сада, и это лучше, чем не сохранить ничего.
	var dir: String = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	var path: String = (dir + "/" + shot_name) if dir != "" else ("user://" + shot_name)
	if img.save_png(path) != OK:
		path = "user://" + shot_name
		if img.save_png(path) != OK:
			return "не вышло"
	print("Снимок: ", path)
	return "сохранён"


class RollButton extends HBoxContainer:
	var faces: Array
	var select_face: Callable
	var index: int
	var face: Label
	var previous: Button
	var next: Button

	func show_face(at: int) -> void:
		index = at
		face.text = faces[at]["label"]

	func show_value(field: String, value: Variant) -> void:
		for i in range(faces.size()):
			if faces[i][field] == value:
				show_face(i)
				return

	func turn(step: int) -> void:
		select_face.call(posmod(index + step, faces.size()))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				accept_event()
				turn(-1)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				accept_event()
				turn(1)


func _add_roll(parent: VBoxContainer, title: String, faces: Array, select_face: Callable) -> RollButton:
	var compact := _portrait_touch_ui()
	var arrow_padding := 3 if compact else 6
	var roll := RollButton.new()
	roll.faces = faces
	roll.select_face = select_face
	roll.mouse_filter = Control.MOUSE_FILTER_STOP
	roll.add_theme_constant_override("separation", ui_px(2) if compact else _chip_gap())
	parent.add_child(roll)

	var caption := Label.new()
	caption.text = title if compact else title + " "
	caption.modulate = Color(1, 1, 1, 0.5)
	caption.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll.add_child(caption)

	roll.previous = _list_button(UI_FONT_SMALL, true, arrow_padding)
	roll.previous.text = "<"
	roll.previous.tooltip_text = "Предыдущий вариант"
	roll.previous.custom_minimum_size.x = ui_px(14 if compact else 24)
	roll.previous.pressed.connect(roll.turn.bind(-1))
	roll.add_child(roll.previous)

	roll.face = Label.new()
	roll.face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	roll.face.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	roll.add_child(roll.face)
	var font := roll.face.get_theme_font("font")
	var font_size := roll.face.get_theme_font_size("font_size")
	for option in faces:
		var width := font.get_string_size(option["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		roll.face.custom_minimum_size.x = maxf(roll.face.custom_minimum_size.x,
			ceilf(width) + ui_px(2 if compact else 8))

	roll.next = _list_button(UI_FONT_SMALL, true, arrow_padding)
	roll.next.text = ">"
	roll.next.tooltip_text = "Следующий вариант"
	roll.next.custom_minimum_size.x = ui_px(14 if compact else 24)
	roll.next.pressed.connect(roll.turn.bind(1))
	roll.add_child(roll.next)
	return roll


func _add_brush_roll(parent: VBoxContainer, title: String, select_width: Callable) -> RollButton:
	return _add_roll(parent, title, BRUSHES,
		func(i: int): select_width.call(BRUSHES[i]["width"]))


func _align_roll_faces(rolls: Array) -> void:
	var width := 0.0
	for roll in rolls:
		width = maxf(width, roll.face.custom_minimum_size.x)
	for roll in rolls:
		roll.face.custom_minimum_size.x = width


# Время — своя панель у правого края, на той же высоте, что и список слева.
func _setup_time_panel(layer: CanvasLayer) -> void:
	var compact := _portrait_touch_ui()
	var panel := PanelContainer.new()
	time_panel = panel
	panel.add_theme_stylebox_override("panel", _glass_box(true))
	_glass_panel(panel)
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_right = -12
	panel.offset_bottom = -12
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	layer.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	panel.add_child(column)

	# Значок сворачивания — в одной строке с заголовком, у левого края: панель
	# прижата к правому нижнему углу, и свёрнутая садится на место значка.
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", ui_px(4))
	column.add_child(head_row)
	head_row.add_child(_icon_button("time"))

	var title := Label.new()
	title.text = "Время"
	title.modulate = Color(1, 1, 1, 0.5)
	title.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	title.visible = bool(menu_open.get("time", true))
	head_row.add_child(title)
	menu_titles["time"] = title

	var fold_body := VBoxContainer.new()
	fold_body.add_theme_constant_override("separation", 0)
	fold_body.visible = bool(menu_open.get("time", true))
	column.add_child(fold_body)
	menu_bodies["time"] = fold_body
	column = fold_body

	speed_roll = _add_roll(column, "скорость", SPEEDS, _set_time_scale)
	weather_roll = _add_roll(column, "погода", WeatherScript.WEATHERS, _set_weather)
	quality_roll = _add_roll(column, "качество", QualityScript.LEVELS, _set_quality)
	_align_roll_faces([speed_roll, weather_roll, quality_roll])

	# ЧАС СУТОК — ПОЛЗУНКОМ (её решение 15.09.2026: «только ползунок»). Солнце
	# стоит там, куда его поставили, и само не идёт: свет обязан слушаться руки, а
	# не бежать своим чередом, пока она лепит.
	var day_row := HBoxContainer.new()
	day_row.add_theme_constant_override("separation", _chip_gap())
	column.add_child(day_row)
	var day_title := Label.new()
	day_title.text = "час "
	day_title.modulate = Color(1, 1, 1, 0.5)
	day_title.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	day_row.add_child(day_title)
	hour_slider = HSlider.new()
	hour_slider.min_value = 0.0
	# До 23:45, а не до 24:00: полночь у ползунка уже есть слева, и правый её
	# двойник только мешал бы — подпись прыгала бы с 24:00 на 00:00.
	hour_slider.max_value = 23.75
	hour_slider.step = 0.25
	hour_slider.value = weather.hour
	hour_slider.custom_minimum_size.x = ui_px(72 if compact else 110)
	if compact:
		hour_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hour_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hour_slider.focus_mode = Control.FOCUS_NONE
	hour_slider.value_changed.connect(_set_hour)
	day_row.add_child(hour_slider)
	hour_label = Label.new()
	hour_label.text = _hour_text(weather.hour)
	hour_label.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	day_row.add_child(hour_label)

	# С ПАЛЬЦА НЕТ НИ ОТМЕНЫ, НИ НАКЛОНА: Ctrl+Z на стекле не нажать, а тангаж
	# живёт на вертикали ПКМ. Свободных жестов не осталось (см. README,
	# «Управление с пальца») — поэтому кнопки, и только на сенсорном стекле:
	# мыши они лишь загораживали бы вид.
	if _touch_ui():
		var extra := HBoxContainer.new()
		extra.add_theme_constant_override("separation", _chip_gap())
		column.add_child(extra)
		var ub := _list_button(-1, true, 4 if compact else 6)
		ub.text = "отмена" if compact else " отмена "
		if compact:
			ub.add_theme_constant_override("h_separation", ui_px(2))
		ub.icon = _icon_texture("undo", ui_px(1))
		ub.pressed.connect(_undo)
		extra.add_child(ub)
		var tilt_up := _list_button(-1, true)
		tilt_up.name = "TiltUp"
		tilt_up.icon = _icon_texture("tilt_up", ui_px(1))
		tilt_up.custom_minimum_size.x = ui_px(32)
		tilt_up.tooltip_text = "Взгляд ниже к земле"
		tilt_up.pressed.connect(func():
			target_pitch = clampf(target_pitch + 15.0, PITCH_LOW, PITCH_HIGH))
		extra.add_child(tilt_up)
		var tilt_down := _list_button(-1, true)
		tilt_down.name = "TiltDown"
		tilt_down.icon = _icon_texture("tilt_down", ui_px(1))
		tilt_down.custom_minimum_size.x = ui_px(32)
		tilt_down.tooltip_text = "Взгляд круче сверху"
		tilt_down.pressed.connect(func():
			target_pitch = clampf(target_pitch - 15.0, PITCH_LOW, PITCH_HIGH))
		extra.add_child(tilt_down)


func _toggle_group(group: int) -> void:
	# Скрытый раздел не сворачивается: клавиша с его номером осталась, а самой
	# строки в панели нет — без этой проверки цифра 3 роняла бы игру.
	if not group_open.has(group):
		return
	group_open[group] = not group_open[group]
	_refresh_toolbar()


func _toggle_branch(tier: int) -> void:
	branch_open[tier] = not branch_open[tier]
	_refresh_toolbar()


func _select_tool(id: String) -> void:
	current_tool = id
	frame_id = ""
	_refresh_toolbar()


func _set_time_scale(index: int) -> void:
	time_scale = SPEEDS[index]["value"]
	if plants != null:
		plants.time_scale = time_scale
	_refresh_toolbar()


func _set_weather(index: int) -> void:
	weather.change(String(WeatherScript.WEATHERS[index]["id"]))
	_refresh_toolbar()


func _set_quality(index: int) -> void:
	quality.choose(index)
	_refresh_toolbar()


# Ползунок ведут рукой, и подпись обязана идти за ним кадрами. Всю панель на
# каждую подвижку не пересобираем — меняется одна строка.
func _set_hour(at: float) -> void:
	weather.set_hour(at)
	if hour_label != null:
		hour_label.text = _hour_text(weather.hour)


func _hour_text(at: float) -> String:
	var mins: int = int(round(at * 60.0)) % 1440
	@warning_ignore("integer_division")
	return "%02d:%02d" % [mins / 60, mins % 60]


func _set_brush(width: int) -> void:
	brush = width
	frame_id = ""            # контур показывает мазок целиком — пересобрать
	_refresh_toolbar()


func _set_erase_brush(width: int) -> void:
	erase_brush = width
	frame_id = ""
	_refresh_toolbar()


func _set_grow_brush(width: int) -> void:
	grow_brush = width
	frame_id = ""
	_refresh_toolbar()


func _set_blur_brush(width: int) -> void:
	blur_brush = width
	frame_id = ""
	_refresh_toolbar()


func _set_brush_mode(mode: String) -> void:
	erase_mode = mode == "erase"
	if mode == "smooth":
		if current_tool != "smooth":
			tool_before_blur = current_tool
		_select_tool("smooth")
	elif current_tool == "smooth":
		_select_tool(tool_before_blur)
	else:
		frame_id = ""
		_refresh_toolbar()


func _refresh_toolbar() -> void:
	if speed_roll != null:
		for i in range(SPEEDS.size()):
			if is_equal_approx(time_scale, SPEEDS[i]["value"]):
				speed_roll.show_face(i)
				break
	if hour_label != null:
		hour_label.text = _hour_text(weather.hour)
	# Без сигнала: иначе загрузка сада и пересборка панели дёргали бы сам час.
	if hour_slider != null and not is_equal_approx(hour_slider.value, weather.hour):
		hour_slider.set_value_no_signal(weather.hour)
	if weather_roll != null:
		for i in range(WeatherScript.WEATHERS.size()):
			if WeatherScript.WEATHERS[i]["id"] == weather.weather_id:
				weather_roll.show_face(i)
				break
	if quality_roll != null:
		quality_roll.show_face(quality.level)
		quality_roll.tooltip_text = ["Как задумано: затенение щелей и гладкие края",
			"Без затенения щелей, края сглаживаются проще — для слабой видеокарты",
			"Как среднее, и кадр рисуется мельче и растягивается — для самой слабой"][quality.level]
	brush_roll.show_value("width", brush)
	erase_roll.show_value("width", erase_brush)
	grow_roll.show_value("width", grow_brush)
	blur_roll.show_value("width", blur_brush)
	var active_mode := "smooth" if current_tool == "smooth" else ("erase" if erase_mode else "place")
	for i in range(mode_buttons.size()):
		var chosen: bool = active_mode == MODES[i]["id"]
		mode_buttons[i].text = "[%s]" % MODES[i]["label"] if chosen else " %s " % MODES[i]["label"]
		mode_buttons[i].modulate = Color(1, 1, 1, 1.0 if chosen else 0.5)
	for group in PlantsData.GROUPS:
		var g: int = group["key"]
		if g in HIDDEN_GROUPS or not group_headers.has(g):
			continue
		var open: bool = group_open[g]
		group_headers[g].text = "[%s] %s" % ["-" if open else "+", group["name"]]
		group_boxes[g].visible = open
		for t in group["tiers"]:
			if not branch_boxes.has(t):
				continue             # пустой ярус в панель не заводился
			var info := PlantsData.tier_info(t)
			if branch_headers.has(t):
				branch_headers[t].text = "%s %s" % [
					"-" if branch_open[t] else "+", info["name"]]
			branch_boxes[t].visible = branch_open[t] or not branch_headers.has(t)
	# ЗНАЧКИ СПИСКА — ТОЛЬКО ИЗ ASCII. Прежде тут стояли ▾ ▸ ● ○, и встроенный
	# шрифт Godot их не знает: вместо значка он рисует рамку с кодом буквы
	# внутри — те самые «прямоугольники с двумя цифрами и двумя буквами». Свой
	# шрифт ради четырёх значков в демо тащить незачем.
	for id in tool_buttons:
		var tool_name: String = PlantsData.ITEMS[id]["name"]
		if _story_menu() and story.level.get("stock", {}).has(id):
			tool_name += " ×%d" % int(story.stock.get(id, story.level["stock"][id]))
		tool_buttons[id].text = tool_name + " *" if id == current_tool else tool_name
	story.refresh()


# В режиме посадки подсвечиваем ТО ЖЕ ПЯТНО, что и при лепке, только мельче и
# зеленее. Прежде тут рисовалось кольцо из отрезков — на крутом месте его видно
# с ребра, и понять, куда сядет росток, было нельзя. Пятно лежит по форме земли
# и читается с любой стороны.
func _update_frame_spot() -> void:
	var spot := _pick_spot(get_viewport().get_mouse_position())
	if spot.is_empty():
		frame_node.visible = false
		frame_id = ""
		return
	var pos: Vector3 = spot["pos"]
	var cell: int = int(spot["cell"])
	frame_node.visible = true

	# Пятно размером с молодую кочку — столько места растение и займёт.
	frame_mat.set_shader_parameter("spot", pos)
	frame_mat.set_shader_parameter("reach", CELL_SPACING * 0.42)
	frame_mat.set_shader_parameter("tone", PLANT_TONE)
	frame_mat.set_shader_parameter("strength", 0.75)

	# Накладку по форме земли пересобираем только при смене ячейки: точка
	# прицела ходит непрерывно, а форма под ней — нет.
	var id := "p%d" % cell
	if id == frame_id:
		return
	frame_id = id
	var node: Vector3i = grid.node_of(cell)
	var edge := Vector3i(2, 2, 2)
	frame_node.mesh = SurfaceScript.build(grid, node - edge, node + edge)
	if frame_node.mesh == null:
		frame_node.visible = false


var hint_layer: CanvasLayer
var hint_label: Label
var build_label: Label
var head_bottom: int = 0

func _setup_hint() -> void:
	if hint_layer != null:
		hint_layer.queue_free()
	hint_layer = CanvasLayer.new()
	hint_layer.visible = not photo_mode
	add_child(hint_layer)
	var layer := hint_layer
	# ЗНАЧОК СВОРАЧИВАНИЯ — в самом углу, а подсказка отодвигается вправо на его
	# ширину. Свёрнутая подсказка оставляет на экране только его.
	var open_hint: bool = bool(menu_open.get("hint", true))
	var fold := _icon_button("hint")
	fold.position = Vector2(14 * ui_scale, 14 * ui_scale)
	layer.add_child(fold)
	# РАЗМЕР ЗАДАЁМ ЯВНО: этот значок лежит прямо на слое, а не в контейнере, и
	# без этого остался бы нулевым — то есть невидимым и ненажимаемым.
	fold.reset_size()
	var shift: int = ceili(fold.size.x) + ui_px(4)     # ширина значка с полями
	var label := Label.new()
	label.visible = open_hint
	# На стекле подсказка ДРУГАЯ, а не та же вдвое крупнее: четыре мышиные
	# строки там не только занимают пол-экрана, но и врут — ни Shift, ни
	# колеса, ни боковых кнопок на телефоне нет.
	if _touch_ui():
		label.text = "Палец ведёт кисть · растения — двойным нажатием\nДва пальца двигают вид · что класть — в панели слева"
		if _portrait_touch_ui():
			label.text = "Палец ведёт кисть\nДвойное касание сажает\nДва пальца двигают вид"
		# Кегль тоже от плотности: 11 на условный пиксель читается с вытянутой
		# руки и на редком, и на плотном экране одинаково.
		label.add_theme_font_size_override("font_size", ui_px(11))
	else:
		label.text = "ЛКМ — поставить · Shift + ЛКМ — убрать\nCtrl+Z — отменить · колесо — приблизить\nПКМ — вращать · удерживать колёсико — двигать\nНажать колёсико — фоторежим\nShift + колёсико или PgUp/PgDn — выше и ниже"
		# КЕГЛЬ ПОДСКАЗКИ — ТОТ ЖЕ, ЧТО У ПАНЕЛИ. Плотность экрана тут не
		# угадываем (на внешних мониторах она врёт): подсказка пересобирается
		# после ужатия меню и берёт готовый `ui_scale` — один размер на весь
		# интерфейс.
		label.add_theme_font_size_override("font_size", ui_px(UI_FONT))
	var hint_px := ui_scale
	label.position = Vector2(16 * hint_px + shift, 16 * hint_px)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	layer.add_child(label)
	hint_label = label
	var hint_bottom := ceili(label.position.y + label.get_combined_minimum_size().y)

	# Пока остров достраивается, честно показываем, сколько уже готово.
	fill_label = Label.new()
	# Под подсказкой: на стекле она в две строки, и место под неё считаем от
	# того же кегля, иначе на плотном экране надпись уезжала бы на середину.
	# Строка достройки острова не прячется вместе с подсказкой: это не меню, а
	# ответ на «почему остров ещё не весь». Когда подсказка свёрнута, она
	# поднимается на её место — рядом со значком.
	fill_label.position = Vector2(16 * hint_px + shift,
		float(hint_bottom) if open_hint else 16 * hint_px)
	fill_label.add_theme_font_size_override("font_size",
		ui_px(UI_FONT_SMALL if _touch_ui() else UI_FONT))
	fill_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	fill_label.add_theme_color_override("font_outline_color", Color.BLACK)
	fill_label.add_theme_constant_override("outline_size", 4)
	layer.add_child(fill_label)

	# НОМЕР СБОРКИ — в свободном правом верхнем углу. Он растёт с каждым
	# коммитом сам (`Version.gd` пишет хук `.githooks/pre-commit`), поэтому по
	# любому кадру видно, какая именно правка на нём, — и в демке тоже.
	# Приглушён нарочно: нужен он ровно тогда, когда его ищут глазами.
	var build := Label.new()
	build_label = build
	build.text = "сборка %d · %s" % [VersionData.NUMBER, VersionData.DATE]
	build.add_theme_font_size_override("font_size", ui_px(UI_FONT_SMALL))
	build.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	build.add_theme_color_override("font_outline_color", Color.BLACK)
	build.add_theme_constant_override("outline_size", 4)
	# Держится ПРАВОГО КРАЯ, а не своей ширины: ширина надписи известна только
	# после первой отрисовки, и считать место от неё значило бы на один кадр
	# показать её уехавшей за край.
	build.anchor_left = 1.0
	build.anchor_right = 1.0
	build.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	build.offset_left = -600 * hint_px
	build.offset_right = -16 * hint_px
	build.offset_top = 16 * hint_px
	build.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	layer.add_child(build)
	var build_size: Vector2 = build.get_combined_minimum_size()
	var hint_right: float = label.position.x + label.get_combined_minimum_size().x
	if hint_right + 12.0 * hint_px > get_viewport().get_visible_rect().size.x \
			- 16.0 * hint_px - build_size.x:
		build.offset_top = hint_bottom + 4 * hint_px
	head_bottom = ceili(build.offset_top + build_size.y)


# --- Ввод --------------------------------------------------------------------
# Кисть ведут удержанием. Первый мазок ложится сразу по нажатию, дальше они идут
# через `HOLD_STEP` — пауза перед вторым чуть длиннее, чтобы одиночный щелчок не
# превращался в два мазка от дрожи руки.
const HOLD_FIRST: float = 0.22
const HOLD_STEP: float = 0.07


# ЧЕМ ШИРЕ КИСТЬ, ТЕМ РЕЖЕ ПОВТОР. Цена мазка растёт почти как куб радиуса:
# узкая стоит 5.9 мс, широкая — 36.6. Повторяй широкая четырнадцать раз в
# секунду, как узкая, — половину времени игра проводила бы в лепке, и камера
# начала бы дёргаться. Реже она и не нужна: за один мазок широкая трогает
# земли в восемь раз больше.
#
# Считаем от узкой: ей прежние 0.07 с, широким — во столько раз реже, во
# сколько они шире.
# Начало и конец проведения кистью, общее для всех кнопок, которыми её ведут.
#
# Держим В ПАМЯТИ, КАКАЯ кнопка ведёт. Иначе отпускание боковой обрывало бы
# проведение, начатое левой, и наоборот: у обеих одно и то же `held`.
func _hold_start(button: int, event: InputEventMouseButton, erase: bool) -> void:
	if event.pressed:
		_hold_button = button
		held = true
		held_erase = erase
		_open_group()
		_apply_at(event.position, erase)
		_hold_wait = HOLD_FIRST
	elif _hold_button == button:
		_hold_button = -1
		held = false
		_close_group()


func _hold_step() -> float:
	# КИСТЬ РОСТА ПОВТОРЯЕТСЯ РЕЖЕ ПРОЧИХ, и это не экономия, а её устройство.
	# Лепка обязана частить: каждый мазок кладёт землю, и от частоты зависит
	# форма. А подарок роста НАКОПИТЕЛЬНЫЙ и льётся по своим часам — под кистью
	# всё упирается в потолок за пару мазков, и дальше повторы перебирают сотни
	# растений, чтобы не изменить ничего. Полный потолок выливается за две
	# секунды, так что четыре мазка в секунду держат кисть непрерывной с запасом.
	if PlantsData.is_care(current_tool):
		return GROW_STEP
	return HOLD_STEP * _brush_radius(held_erase) / BRUSH_BASE


const GROW_STEP: float = 0.25

var held: bool = false
var held_erase: bool = false
var _hold_button: int = -1     # какая кнопка сейчас ведёт кисть
var _hold_wait: float = 0.0
var _group: int = 0            # каким числом помечены мазки одного проведения
var _group_next: int = 1


# Один мазок в точке экрана — тем, что сейчас выбрано в панели.
func _apply_at(screen_pos: Vector2, erase: bool) -> void:
	if story.active() and not story.allows(current_tool):
		return
	if PlantsData.is_care(current_tool):
		_stimulate_at(screen_pos)
		return
	if PlantsData.is_plant(current_tool) or PlantsData.is_prop(current_tool):
		if erase:
			_try_clear(screen_pos)
		else:
			_try_put(screen_pos)
		return
	var pick := _pick(screen_pos)
	if pick.is_empty():
		return
	if erase:
		_erase(pick)
	else:
		_paint(pick, current_tool)


# Одно проведение кистью — ОДНА отмена. Иначе, проведя по склону, пришлось бы
# щёлкать отмену столько же раз, сколько легло мазков.
func _open_group() -> void:
	_group = _group_next
	_group_next += 1


func _close_group() -> void:
	_group = 0
	# ЗДЕСЬ СТОЯЛО СОХРАНЕНИЕ ПОСЛЕ КАЖДОГО МАЗКА. Убрано 2026-09-01: сад
	# пишется только кнопкой «сохранить».


func _hold_tick(delta: float) -> void:
	if not held:
		return
	_hold_wait -= delta
	if _hold_wait > 0.0:
		return
	_hold_wait = _hold_step()
	# Пока палец на стекле, ведём кисть ПО ПАЛЬЦУ, а не по подставному курсору:
	# курсор идёт за касанием сам, но у него своя жизнь — после отрыва он
	# остаётся там, где был, и повторный мазок уходил бы в старое место.
	var at: Vector2 = _touch_pos if not _touches.is_empty() \
		else get_viewport().get_mouse_position()
	_apply_at(at, held_erase)



func _toggle_photo_mode() -> void:
	photo_mode = not photo_mode
	if photo_mode:
		held = false
		_hold_button = -1
		_close_group()
		_tap_time = -10.0
		frame_node.hide()
	for layer in [toolbar_layer, hint_layer, story._talk_layer]:
		if is_instance_valid(layer):
			layer.visible = not photo_mode


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed:
			panning = true
			_middle_origin = event.position
			_middle_started = Time.get_ticks_msec()
			_middle_dragged = false
		else:
			if panning and not _middle_dragged and not event.shift_pressed \
					and event.position.distance_squared_to(_middle_origin) < 16.0 \
					and Time.get_ticks_msec() - _middle_started < 350:
				_toggle_photo_mode()
			panning = false
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and panning:
		_middle_dragged = _middle_dragged or event.position.distance_squared_to(_middle_origin) >= 16.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			orbiting = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.shift_pressed \
				and not erase_mode and plants != null and not plants._coral_plans.is_empty():
			var from: Vector3 = camera.project_ray_origin(event.position)
			var hit: Dictionary = _pick(event.position)
			var to: Vector3 = hit.get("pos", from + camera.project_ray_normal(event.position) * camera.far)
			if plants.open_coral_at(from, to):
				return
			if not photo_mode and not _plant_tap(event):
				_hold_start(MOUSE_BUTTON_LEFT, event, false)
		elif photo_mode and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
			return
		elif event.button_index == MOUSE_BUTTON_LEFT and _plant_tap(event):
			pass                # растение на стекле сажают двойным нажатием
		elif event.button_index == MOUSE_BUTTON_LEFT:
			# Кисть ведут НАЖАТИЕМ И УДЕРЖАНИЕМ. Пока кнопка держится, мазок
			# повторяется сам — иначе насыпать холм значит долбить по кнопке
			# три десятка раз, и рука устаёт раньше, чем появляется форма.
			_hold_start(MOUSE_BUTTON_LEFT, event, event.shift_pressed or erase_mode)
		elif event.button_index == MOUSE_BUTTON_XBUTTON1 and event.pressed:
			_undo()                                    # 1-я боковая — отмена
		elif event.button_index == MOUSE_BUTTON_XBUTTON2:
			# 2-я боковая — СНЯТИЕ, и тоже удержанием. Прежде она была одиночным
			# щелчком: насыпать можно было ведя кисть, а выедать — только
			# долбя по кнопке. Работа одна и та же, значит и рука должна
			# работать одинаково.
			_hold_start(MOUSE_BUTTON_XBUTTON2, event, true)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_anchor_to_ground()
			target_zoom = clampf(target_zoom * 0.9, ZOOM_NEAR, ZOOM_FAR)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			target_zoom = clampf(target_zoom * 1.1, ZOOM_NEAR, ZOOM_FAR)
	elif event is InputEventMouseMotion:
		var motion: Vector2 = event.screen_relative if OS.has_feature("web") and not _touch_ui() else event.relative
		if orbiting:
			target_yaw -= motion.x * ORBIT_SENS
			target_pitch = clampf(target_pitch - motion.y * ORBIT_SENS,
				PITCH_LOW, PITCH_HIGH)
		elif panning and _middle_dragged:
			# СО SHIFT СРЕДНЯЯ КНОПКА ВОДИТ ВВЕРХ И ВНИЗ, а не вперёд и вбок.
			# Отдельной кнопки под это нет, а движение то же самое — «двигать
			# камеру», только по третьей оси.
			if event.shift_pressed:
				target_pivot.y = clampf(
					target_pivot.y - motion.y * cur_zoom * MOUSE_PAN,
					LIFT_LOW, LIFT_HIGH)
			else:
				var flat := _camera_flat_axes()
				var pan_k := cur_zoom * MOUSE_PAN
				target_pivot += (-flat.right * motion.x
					+ flat.forward * motion.y) * pan_k
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input(event)
	elif event is InputEventKey and event.pressed:
		if not photo_mode and event.keycode == KEY_Z and event.ctrl_pressed:
			_undo()
		elif not photo_mode and event.keycode >= KEY_1 and event.keycode <= KEY_3:
			_toggle_group(event.keycode - KEY_1 + 1)
		elif event.keycode == KEY_PAGEUP:
			target_pivot.y = clampf(target_pivot.y + KEY_LIFT, LIFT_LOW, LIFT_HIGH)
		elif event.keycode == KEY_PAGEDOWN:
			target_pivot.y = clampf(target_pivot.y - KEY_LIFT, LIFT_LOW, LIFT_HIGH)


# --- Сенсорный экран ---------------------------------------------------------
#
# Демо открывают и с телефона, а там нет ни колеса, ни правой кнопки, ни Shift.
# Жесты разведены ПО ЧИСЛУ ПАЛЬЦЕВ: один ведёт кисть, два двигают камеру.
#
# Godot сам подставляет мышь под первое касание, и это НЕ отключено намеренно:
# на подставной мыши держатся и одиночный мазок, и нажатия по списку слева —
# без неё панель на телефоне перестала бы отзываться. Сюда приходит лишь то,
# чего мышью не изобразить: второй палец и всё, что он приносит.
const TOUCH_PAN: float = 0.0022    # палец грубее мыши — шаг панорамы крупнее
const TWIST_DEAD: float = 0.35     # градусы: дрожание пальцев — ещё не поворот
const TOUCH_EASE: float = 0.35     # насколько замер идёт за пальцем, а не за шумом

const TAP_AGAIN: float = 0.45      # секунд между нажатиями, чтобы счесть их двойным
const TAP_NEAR: float = 44.0       # ...и насколько близко второе к первому, в точках

var _touches: Dictionary = {}      # палец -> где он сейчас
var _touch_pos: Vector2 = Vector2.ZERO   # где палец, ведущий кисть
var _tap_time: float = -10.0
var _tap_pos: Vector2 = Vector2.ZERO
var _gesture_on: bool = false
var _gesture_dirty: bool = false   # пальцы сдвинулись — пересчитать в начале кадра
var _pinch_span: float = 0.0       # расстояние между пальцами
var _pinch_mid: Vector2 = Vector2.ZERO
var _pinch_turn: float = 0.0       # наклон линии между пальцами, радианы


# РАСТЕНИЯ НА СТЕКЛЕ САЖАЮТ ДВОЙНЫМ НАЖАТИЕМ, а не одиночным.
#
# Землю и камень ведут удержанием, и палец на них лежит подолгу. Если тем же
# движением сажать, то каждое касание при лепке роняло бы кочку — а на стекле
# касание случается и когда просто примеряешься, куда ткнуть.
#
# Возвращает true, если событие разобрано здесь и обычному удержанию его
# отдавать не нужно. На мыши всегда false: там ничего не меняется.
func _plant_tap(event: InputEventMouseButton) -> bool:
	if not _touch_ui() or not PlantsData.is_plant(current_tool):
		return false
	if erase_mode or event.shift_pressed:
		return false             # снятие оставляем одиночным: убирать — не сажать
	if not event.pressed:
		return true              # отпускание гасим: проведения тут нет
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var near: bool = event.position.distance_to(_tap_pos) < TAP_NEAR * ui_scale / TOUCH_UI_SIZE
	if now - _tap_time < TAP_AGAIN and near:
		_open_group()            # посадка — одна отмена, как и мазок
		_apply_at(event.position, false)
		_close_group()
		_tap_time = -10.0        # третье нажатие подряд — уже не двойное
	else:
		_tap_time = now
		_tap_pos = event.position
	return true


func _touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1:
				_touch_pos = event.position
			if _touches.size() == 2:
				# Второй палец означает «я двигаю камеру, а не леплю».
				# Мазок, успевший лечь под первым пальцем, снимаем: щипок,
				# оставляющий за собой бугор, — это ловушка, а не управление.
				_cancel_stroke()
				_gesture_begin()
		else:
			_touches.erase(event.index)
			if _touches.size() >= 2:
				_gesture_begin()   # пальцев ещё хватает — мерим заново
			else:
				_gesture_on = false
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _gesture_on and _touches.size() >= 2:
			# НЕ считаем прямо здесь. События приходят по одному на палец и по
			# нескольку за кадр, и тогда новое положение одного пальца
			# считалось бы против СТАРОГО положения второго — из этого
			# рождались поворот и зум, которых рука не делала.
			_gesture_dirty = true
		elif _touches.size() == 1:
			_touch_pos = event.position


# Считаем по ДВУМ ПЕРВЫМ пальцам. Третий и дальше игнорируем: ладонь, легшая
# на край стекла, иначе уводила бы вид рывком.
func _touch_pair() -> Array:
	var keys: Array = _touches.keys()
	keys.sort()
	return [_touches[keys[0]], _touches[keys[1]]]


func _gesture_begin() -> void:
	if _touches.size() < 2:
		return
	var p := _touch_pair()
	var a: Vector2 = p[0]
	var b: Vector2 = p[1]
	_pinch_span = maxf(a.distance_to(b), 1.0)
	_pinch_mid = (a + b) * 0.5
	_pinch_turn = (b - a).angle()
	_gesture_on = true
	# Щипок приближает тем же законом, что колесо, — к земле посреди экрана.
	_anchor_to_ground()


func _gesture_update() -> void:
	var p := _touch_pair()
	var a: Vector2 = p[0]
	var b: Vector2 = p[1]
	var span: float = maxf(a.distance_to(b), 1.0)
	var mid: Vector2 = (a + b) * 0.5
	var turn: float = (b - a).angle()

	# Палец на стекле дрожит, и его положение приходит с шумом. Ведём замеры
	# СГЛАЖЕННО: без этого дрожь уходит прямо в поворот и зум, и вид трясётся
	# даже когда рука лежит неподвижно. Движение при этом не теряется —
	# сглаженный замер догоняет настоящий, просто на кадр позже.
	span = lerpf(_pinch_span, span, TOUCH_EASE)
	mid = _pinch_mid.lerp(mid, TOUCH_EASE)
	turn = _pinch_turn + wrapf(turn - _pinch_turn, -PI, PI) * TOUCH_EASE

	# Щипок — приближение. Берём ОТНОШЕНИЕ, а не разность: иначе у самого лица
	# и на общем плане одно и то же движение пальцев меняло бы вид по-разному.
	target_zoom = clampf(target_zoom * (_pinch_span / span), ZOOM_NEAR, ZOOM_FAR)

	# Перенос пары — панорама, тем же законом, что и средняя кнопка мыши:
	# земля идёт ЗА пальцами, а не против них.
	var shift: Vector2 = mid - _pinch_mid
	var flat := _camera_flat_axes()
	var pan_k: float = cur_zoom * TOUCH_PAN
	target_pivot += (-flat.right * shift.x + flat.forward * shift.y) * pan_k

	# Скручивание пары — поворот вокруг вертикали. Мёртвая зона тут не
	# придирка: при панораме пальцы всегда чуть перекашиваются, и без неё
	# вид расползался бы вбок на каждом движении.
	var twist: float = rad_to_deg(wrapf(turn - _pinch_turn, -PI, PI))
	if absf(twist) > TWIST_DEAD:
		# Мёртвую зону ВЫЧИТАЕМ, а не перешагиваем. Прежде поворот, едва
		# перевалив порог, применялся целиком — вид трогался рывком на её
		# величину, а у самого порога дёргался туда-сюда.
		target_yaw += twist - signf(twist) * TWIST_DEAD

	_pinch_span = span
	_pinch_mid = mid
	_pinch_turn = turn


# Оборвать начатое проведение, не оставив следа. Отменяем ТОЛЬКО если этот
# мазок успел попасть в историю: иначе палец, опущенный мимо земли, стирал бы
# предыдущее проведение — чужую работу.
func _cancel_stroke() -> void:
	if not held:
		return
	var mark: int = _group
	_hold_button = -1
	held = false
	_close_group()
	if mark != 0 and not history.is_empty() \
			and int(history[history.size() - 1].get("group", 0)) == mark:
		_undo()


# --- Геометрия ---------------------------------------------------------------
func _hash01(n: int) -> float:
	var x := (n * 1103515245 + 12345) & 0x7fffffff
	return float(x % 10007) / 10007.0


# В Godot лицевая сторона грани — обход ПО ЧАСОВОЙ стрелке снаружи.
func _emit_polygon(st: SurfaceTool, pts: Array, want: Vector3) -> void:
	var seq: Array = pts.duplicate()
	var n := Vector3.ZERO
	var m := seq.size()
	for i in range(m):
		var a: Vector3 = seq[i]
		var b: Vector3 = seq[(i + 1) % m]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	if n.length() < 0.000001:
		return
	n = n.normalized()
	var outward: Vector3
	if n.dot(want) > 0.0:
		outward = n
		seq.reverse()
	else:
		outward = -n
	for i in range(1, seq.size() - 1):
		st.set_normal(outward)
		st.add_vertex(seq[0])
		st.set_normal(outward)
		st.add_vertex(seq[i])
		st.set_normal(outward)
		st.add_vertex(seq[i + 1])


# =============================================================================
#  Служебные режимы
# =============================================================================
# Считаем незамкнутые рёбра по всему миру: сколько их и где.
func _audit_surface() -> void:
	var edges: Dictionary = {}
	var stats: Dictionary = {}
	for ch in chunk_list:
		var lo: Vector3i = ch * CHUNK_NODES
		SurfaceScript.audit(grid, lo,
			lo + Vector3i(CHUNK_NODES, CHUNK_NODES, CHUNK_NODES), edges, stats)
	# Рёбра НАПРАВЛЕННЫЕ. У согласованной замкнутой поверхности каждое
	# направленное ребро встречается ровно один раз, и у каждого есть обратное.
	# Встретилось дважды — рядом вывернутый треугольник. Нет обратного — дыра.
	var flipped := 0
	var holes := 0
	var shown := 0
	for k in edges:
		if int(edges[k]) > 1:
			flipped += 1
			if shown < 4:
				shown += 1
				print("   вывернуто у ребра ", k)
			continue
		var parts: Array = String(k).split(">")
		if not edges.has("%s>%s" % [parts[1], parts[0]]):
			holes += 1
			# ГДЕ ИМЕННО РВЁТСЯ. Ключ вершины — это пара семян, между которыми
			# она сидит; по ним и место. Без этого дыры чинятся вслепую: замер
			# 02.09.2026 стоил шести прогонов на догадки, пока место не назвали.
			if holes <= 5:
				var ends: Array = String(parts[0]).split(".")
				var a: int = int(String(ends[0]))
				if a >= 0 and a < grid.seeds.size():
					var at: Vector3 = grid.seeds[a]
					print("   дыра у ", Vector3(snappedf(at.x, 0.1),
						snappedf(at.y, 0.1), snappedf(at.z, 0.1)),
						", от середины ", snappedf(Vector2(at.x, at.z).length(),
						0.1), " м при радиусе ", snappedf(island_radius, 0.1))
	print("Рёбер поверхности ", edges.size(), ", вывернутых — ", flipped,
		", незамкнутых — ", holes,
		"; вывернутых тетраэдров на поверхности — ", int(stats.get("inverted", 0)))


const CHECK_SPIKE: float = 90.0
const CHECK_FIN: float = 150.0
const CHECK_SPECK: float = 0.0005
const CHECK_PINCH: float = 0.001

func surface_check() -> Dictionary:
	var started := Time.get_ticks_msec()
	var keys := PackedInt32Array()
	var pts := PackedVector3Array()
	var stones := PackedFloat32Array()
	for ch in chunk_list:
		var lo: Vector3i = ch * CHUNK_NODES
		SurfaceScript.inspect(grid, lo, lo + Vector3i(CHUNK_NODES, CHUNK_NODES, CHUNK_NODES),
			keys, pts, stones)
	var count: int = stones.size()
	var normal := PackedVector3Array()
	normal.resize(count)
	var area := PackedFloat32Array()
	area.resize(count)
	for t in range(count):
		var n: Vector3 = (pts[t * 3 + 1] - pts[t * 3]).cross(pts[t * 3 + 2] - pts[t * 3])
		area[t] = n.length() * 0.5
		normal[t] = -n.normalized() if n.length() > 0.000000001 else Vector3.ZERO
	var edge_of: Dictionary = {}
	var doubled := 0
	for t in range(count):
		for e in range(3):
			var w: int = (e + 1) % 3
			var key := Vector4i(keys[t * 6 + e * 2], keys[t * 6 + e * 2 + 1],
				keys[t * 6 + w * 2], keys[t * 6 + w * 2 + 1])
			if key.x == key.z and key.y == key.w:
				continue
			if edge_of.has(key):
				if int(edge_of[key]) >= 0:
					doubled += 1
				edge_of[key] = -1
			else:
				edge_of[key] = t * 3 + e
	var out: Dictionary = {"tris": count, "open": 0, "pinch": 0, "doubled": doubled,
		"spikes": 0, "visible": 0, "fins": 0, "stone_spikes": 0, "ground_spikes": 0,
		"holes": [], "spots": [], "pieces": [], "voids": 0, "worst": 0.0}
	for key in edge_of:
		var code: int = edge_of[key]
		if code < 0:
			continue
		var t: int = int(code / 3.0)
		var tail: Vector3 = pts[t * 3 + (code % 3 + 1) % 3]
		var mid: Vector3 = (pts[code] + tail) * 0.5
		var back := Vector4i(key.z, key.w, key.x, key.y)
		if not edge_of.has(back):
			if pts[code].distance_to(tail) < CHECK_PINCH:
				out["pinch"] = int(out["pinch"]) + 1
				continue
			out["open"] = int(out["open"]) + 1
			if (out["holes"] as Array).size() < 6:
				out["holes"].append(mid)
			continue
		var other: int = edge_of[back]
		if other < 0 or key.x > key.z or (key.x == key.z and key.y > key.w):
			continue
		var t2: int = int(other / 3.0)
		var bend: float = rad_to_deg(normal[t].angle_to(normal[t2]))
		if bend <= CHECK_SPIKE:
			continue
		out["spikes"] = int(out["spikes"]) + 1
		var small: float = minf(area[t], area[t2])
		if small < CHECK_SPECK:
			continue
		var rock: bool = (stones[t] + stones[t2]) * 0.5 > 0.5
		out["visible"] = int(out["visible"]) + 1
		out["stone_spikes" if rock else "ground_spikes"] = int(out[
			"stone_spikes" if rock else "ground_spikes"]) + 1
		if bend > CHECK_FIN:
			out["fins"] = int(out["fins"]) + 1
		out["worst"] = maxf(float(out["worst"]), bend)
		var near: Dictionary = {}
		for k in range(6):
			near[keys[t * 6 + k]] = true
			near[keys[t2 * 6 + k]] = true
		out["spots"].append({"at": mid, "bend": bend, "small": small,
			"big": maxf(area[t], area[t2]), "rock": rock, "seeds": near.keys()})
	var boss := PackedInt32Array()
	boss.resize(count)
	for t in range(count):
		boss[t] = t
	var first: Dictionary = {}
	for t in range(count):
		for v in range(3):
			var vk := Vector2i(keys[t * 6 + v * 2], keys[t * 6 + v * 2 + 1])
			if first.has(vk):
				_plate_join(boss, int(first[vk]), t)
			else:
				first[vk] = t
	var parts: Dictionary = {}
	for t in range(count):
		var r: int = _plate_boss(boss, t)
		if not parts.has(r):
			parts[r] = {"tris": 0, "area": 0.0, "mid": Vector3.ZERO, "volume": 0.0}
		var part: Dictionary = parts[r]
		part["tris"] = int(part["tris"]) + 1
		part["area"] = float(part["area"]) + area[t]
		part["mid"] = Vector3(part["mid"]) + pts[t * 3]
		part["volume"] = float(part["volume"]) \
			+ pts[t * 3].dot(pts[t * 3 + 1].cross(pts[t * 3 + 2])) / 6.0
	var main_root := -1
	for r in parts:
		if main_root < 0 or int(parts[r]["tris"]) > int(parts[main_root]["tris"]):
			main_root = r
	for r in parts:
		if r == main_root:
			continue
		var part: Dictionary = parts[r]
		part["mid"] = Vector3(part["mid"]) / float(part["tris"])
		if float(part["volume"]) > 0.0:
			out["voids"] = int(out["voids"]) + 1
		out["pieces"].append(part)
	(out["spots"] as Array).sort_custom(func(a, b): return float(a["bend"]) > float(b["bend"]))
	out["clean"] = int(out["open"]) == 0 and doubled == 0 and int(out["visible"]) == 0 \
		and (out["pieces"] as Array).is_empty()
	out["ms"] = Time.get_ticks_msec() - started
	return out


func surface_report(check: Dictionary, title: String) -> void:
	var pieces: Array = check["pieces"]
	var piece_area := 0.0
	for part in pieces:
		piece_area += float(part["area"])
	print(title, ": ", "ЧИСТО" if bool(check["clean"]) else "ЕСТЬ ИЗЪЯНЫ",
		" — треугольников ", int(check["tris"]), ", дыр (незамкнутых рёбер) ",
		int(check["open"]), " (и ещё ", int(check["pinch"]),
		" рёбер короче миллиметра у точки, где поле ровно на пороге, — их не видно)",
		", вывернутых рёбер ", int(check["doubled"]),
		", шипов круче ", int(CHECK_SPIKE), "° видимых ", int(check["visible"]),
		" (на камне ", int(check["stone_spikes"]), ", на земле ", int(check["ground_spikes"]),
		"; плавников круче ", int(CHECK_FIN), "° ", int(check["fins"]),
		"; мельче ", snappedf(CHECK_SPECK * 10000.0, 0.1), " см² ещё ",
		int(check["spikes"]) - int(check["visible"]), " — их не видно)",
		", оторванных кусков ", pieces.size() - int(check["voids"]),
		", пустот внутри ", int(check["voids"]),
		(" (%.2f м²)" % piece_area) if not pieces.is_empty() else "",
		"; норма — нули, проверено за ", int(check["ms"]), " мс")
	for p in check["holes"]:
		print("   дыра у ", _spot_text(p))
	var spots: Array = check["spots"]
	for i in range(mini(8, spots.size())):
		var s: Dictionary = spots[i]
		print("   ", "плавник " if float(s["bend"]) > CHECK_FIN else "шип ",
			snappedf(float(s["bend"]), 0.1), "° ", "на камне" if bool(s["rock"]) else "на земле",
			" у ", _spot_text(s["at"]), ", треугольники ",
			snappedf(float(s["small"]) * 10000.0, 1.0), " и ",
			snappedf(float(s["big"]) * 10000.0, 1.0), " см²")
	for i in range(mini(6, pieces.size())):
		var part: Dictionary = pieces[i]
		print("   ", "пустота" if float(part["volume"]) > 0.0 else "кусок", " из ",
			int(part["tris"]), " треугольников, ", snappedf(float(part["area"]) * 10000.0, 1.0),
			" см², у ", _spot_text(part["mid"]))


func drawn_check() -> Dictionary:
	var started := Time.get_ticks_msec()
	var ids: Dictionary = {}
	var edge_of: Dictionary = {}
	var where: Dictionary = {}
	var out: Dictionary = {"tris": 0, "open": 0, "doubled": 0, "stale": 0, "dim": 0,
		"stale_list": [], "holes": []}
	for ch in chunk_nodes:
		var mi: MeshInstance3D = chunk_nodes[ch]
		var lo: Vector3i = Vector3i(ch) * CHUNK_NODES
		var fresh: ArrayMesh = SurfaceScript.build(grid, lo,
			lo + Vector3i(CHUNK_NODES, CHUNK_NODES, CHUNK_NODES))
		var had: Array = mi.mesh.surface_get_arrays(0) \
			if mi.mesh != null and mi.mesh.get_surface_count() > 0 else []
		var need: Array = fresh.surface_get_arrays(0) if fresh != null else []
		var drawn: PackedVector3Array = had[Mesh.ARRAY_VERTEX] if not had.is_empty() \
			else PackedVector3Array()
		var want: PackedVector3Array = need[Mesh.ARRAY_VERTEX] if not need.is_empty() \
			else PackedVector3Array()
		if drawn != want:
			out["stale"] = int(out["stale"]) + 1
			if (out["stale_list"] as Array).size() < 6:
				out["stale_list"].append([ch, int(drawn.size() / 3.0), int(want.size() / 3.0)])
		elif not had.is_empty() and had[Mesh.ARRAY_NORMAL] != need[Mesh.ARRAY_NORMAL]:
			out["dim"] = int(out["dim"]) + 1
		for t in range(int(drawn.size() / 3.0)):
			out["tris"] = int(out["tris"]) + 1
			var v := PackedInt32Array([0, 0, 0])
			for k in range(3):
				var p: Vector3 = drawn[t * 3 + k]
				if not ids.has(p):
					ids[p] = ids.size()
					where[ids[p]] = p
				v[k] = ids[p]
			for e in range(3):
				var key := Vector2i(v[e], v[(e + 1) % 3])
				if key.x == key.y:
					continue
				if edge_of.has(key):
					out["doubled"] = int(out["doubled"]) + 1
				edge_of[key] = true
	out["pinch"] = 0
	for key in edge_of:
		if not edge_of.has(Vector2i(key.y, key.x)):
			if Vector3(where[key.x]).distance_to(where[key.y]) < CHECK_PINCH:
				out["pinch"] = int(out["pinch"]) + 1
				continue
			out["open"] = int(out["open"]) + 1
			if (out["holes"] as Array).size() < 6:
				out["holes"].append((Vector3(where[key.x]) + Vector3(where[key.y])) * 0.5)
	for ch in chunk_list:
		if not chunk_nodes.has(ch):
			var lo: Vector3i = Vector3i(ch) * CHUNK_NODES
			if SurfaceScript.build(grid, lo, lo + Vector3i(CHUNK_NODES, CHUNK_NODES,
					CHUNK_NODES)) != null:
				out["stale"] = int(out["stale"]) + 1
				if (out["stale_list"] as Array).size() < 6:
					out["stale_list"].append([ch, 0, -1])
	out["clean"] = int(out["open"]) == 0 and int(out["doubled"]) == 0 \
		and int(out["stale"]) == 0 and int(out["dim"]) == 0
	out["ms"] = Time.get_ticks_msec() - started
	return out


func drawn_report(check: Dictionary, title: String) -> void:
	print(title, ": ", "ЧИСТО" if bool(check["clean"]) else "ЕСТЬ ИЗЪЯНЫ",
		" — нарисовано треугольников ", int(check["tris"]), ", дыр на экране ",
		int(check["open"]), " (короче миллиметра ещё ", int(check["pinch"]), ")",
		", вывернутых рёбер ", int(check["doubled"]),
		", кусков, нарисованных по прежней форме, ", int(check["stale"]),
		", по прежнему свету ", int(check["dim"]),
		"; норма — нули, проверено за ", int(check["ms"]), " мс")
	for p in check["holes"]:
		print("   щель на экране у ", _spot_text(p))
	for s in check["stale_list"]:
		var ch: Vector3i = s[0]
		var at: Vector3 = (Vector3(ch) + Vector3(0.5, 0.5, 0.5)) * CELL_SPACING * CHUNK_NODES
		print("   кусок ", ch, " у ", _spot_text(at), ": нарисовано ", s[1],
			" треугольников, по земле положено ", s[2])


func _spot_text(p: Vector3) -> String:
	return "(%.1f, %.1f, %.1f), %.1f м от середины" % [p.x, p.y, p.z,
		Vector2(p.x, p.z).length()]


# СТОРОЖ НАГРУЗКИ. Все замеры ниже врут, если машина занята чем-то ещё. За одну
# сессию это случалось трижды: открытый редактор Godot и запущенная из него игра
# забирали столько, что отклик показывал десять миллисекунд вместо трёх, — и
# несуществующий регресс чуть не пошли чинить.
#
# Мерим НЕ «кто запущен», а сколько машина отдаёт: считаем известный объём
# работы и сравниваем со временем, за которое он проходит на свободной. Так
# сторож ловит любую помеху — редактор, браузер, проверку диска, — а не только
# ту, о которой мы догадались спросить.
#
# ЧЕГО ОН НЕ ЛОВИТ. Счёт идёт в одном потоке, а ядер много: один сосед, занявший
# другое ядро, замедлит его слабо. Проверено — вторая копия игры дала 0.95×.
# Сторож поднимает голос, когда машина ЗАГРУЖЕНА по-настоящему, а это и был тот
# случай, ради которого он заведён: редактор с запущенной из него игрой давали
# втрое. Если надо узнать, КТО именно мешает, это смотрят снаружи:
#   Get-CimInstance Win32_Process -Filter "Name like '%Godot%'"
# Сколько эта работа занимает на свободной машине. Замерено 2026-08-13, когда
# ни редактор, ни игра не были запущены. Число привязано к машине: на другой
# его надо перемерить, иначе сторож будет врать в обе стороны.
const LOAD_REFERENCE_USEC: float = 8300.0
const LOAD_ALARM: float = 1.4

func _load_factor() -> float:
	var t0 := Time.get_ticks_usec()
	var acc := 0.0
	for i in range(200000):
		acc += sqrt(float(i) + 1.0)
	var took: float = float(Time.get_ticks_usec() - t0)
	# Ссылку на `acc` оставляем: без неё цикл может показаться ненужным.
	if acc < 0.0:
		return 0.0
	return took / LOAD_REFERENCE_USEC


func _selftest() -> void:
	var busy: float = _load_factor()
	if busy > LOAD_ALARM:
		print("НАГРУЗКА ", snappedf(busy, 0.01), "× — ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ.",
			" Машина занята чем-то ещё (редактор Godot? запущенная игра?)")
	else:
		print("Нагрузка машины: ", snappedf(busy, 0.01), "× — замерам можно верить")

	# ПОДОГНАНЫ ЛИ ТЕНИ ПОД ОСТРОВ (`_fit_shadow`). Саму резкость числом не
	# померить — её судит кадр, — а вот ДАЛЬ, на которую тень растянута, померить
	# можно, и резкость идёт именно от неё: карта теней постоянного размера, и
	# чем даль больше, тем крупнее клетка.
	#
	# Три отдаления: вплотную, обычное и самое дальнее, какое пускает колесо.
	# Клетка — ОЦЕНКА по углу обзора, а не замер: сколько именно карты движок
	# отдаст острову, изнутри игры не спросишь.
	var was_zoom: float = cur_zoom
	var was_pivot: Vector3 = cur_pivot
	var map: float = maxf(1.0, float(ProjectSettings.get_setting(
		"rendering/lights_and_shadows/directional_shadow/size", 4096)))
	cur_pivot = Vector3.ZERO
	var shadow_line: Array = []
	for z in [0.8, 42.0, 140.0]:
		cur_zoom = float(z)
		_apply_camera()
		var far: float = sun.directional_shadow_max_distance
		var span: float = 2.0 * far * tan(deg_to_rad(camera.fov) * 0.5)
		shadow_line.append("с %s м камеры — тень до %s м, клетка около %s см"
			% [snappedf(float(z), 0.1), snappedf(far, 0.1),
			snappedf(span / map * 100.0, 0.1)])
	cur_zoom = was_zoom
	cur_pivot = was_pivot
	_apply_camera()
	print("Тени подогнаны под остров: ", "; ".join(shadow_line),
		" — прежде даль была ровно 100 м на любом отдалении: с 67 м камеры",
		" дальний край острова начинал терять тень (движок гасил её с 80 м),",
		" а за 113 м её не оставалось нигде")

	# ПОГОДА (`Weather.gd`): наборы ложатся точно, смена идёт ровно, мокрость
	# набегает и сходит в свой срок, облака закрывают заказанную долю земли.
	for line in weather.check():
		print(line)

	var start: int = grid.cell_at(_test_spot())
	# Меряем полный отклик на клик: изменение мира плюс пересборка кусков.
	var t0 := Time.get_ticks_usec()
	_place(start)
	_flush_chunks()
	var place_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var t_del := Time.get_ticks_usec()
	_remove(start)
	_flush_chunks()
	var remove_ms := (Time.get_ticks_usec() - t_del) / 1000.0
	print("Отклик на клик: поставить ", snappedf(place_ms, 0.1),
		" мс, убрать ", snappedf(remove_ms, 0.1), " мс, кусков — ", chunk_nodes.size())

	# Кисть: мазок должен ставить куст ячеек и сниматься ОДНОЙ отменой.
	# Меряем дважды: на нетронутом месте (ячейки ещё не вырезаны) и на том же
	# месте повторно. В игре между наведением и щелчком проходит время, и
	# подсветка контура успевает прогреть место заранее — то есть настоящий
	# щелчок ближе ко второму числу.
	#
	# МЕСТО ДЛЯ МАЗКА ИЩЕМ ЗАРАНЕЕ, А НЕ ВНУТРИ ЗАМЕРА. Грабли, и они врали
	# годами: `_test_spot` перебирает ВСЕ триста тысяч семян, и стоял он внутри
	# секундомера. То есть строка «Кисть» показывала цену поиска места плюс
	# мазок — 246 и 307 мс там, где сам мазок стоит 21 и 44. Число росло от
	# правок, к мазку не относящихся, и не двигалось от тех, что его удешевляли.
	# Чего стоит мазок кадру, меряет стенд отклика (`--dabbench`).
	var brush_at: Vector3 = _test_spot()
	for width in [2, 3]:
		brush = width
		var was := solid.size()
		var added := 0
		var cold := 0.0
		var warm := 0.0
		for pass_i in range(2):
			var t_brush := Time.get_ticks_usec()
			_dab(brush_at, _stroke_amount(), "ground")
			_flush_chunks()
			var ms := (Time.get_ticks_usec() - t_brush) / 1000.0
			if pass_i == 0:
				cold = ms
				added = solid.size() - was
			else:
				warm = ms
			_undo()
			_flush_chunks()
		print("Кисть ", width, "×", width, ": ", added, " ячеек, вхолодную ",
			snappedf(cold, 0.1), " мс, по прогретому ", snappedf(warm, 0.1),
			" мс, после отмены осталось ", solid.size() - was)
	brush = 1

	_blur_report()
	_stone_report()

	# Снос настоящей ячейки породы: поверхность обязана перестроиться.
	var victim := -1
	for c in solid:
		if not _buried(c):
			victim = c
			break
	var before := chunk_nodes.size()
	_remove(victim)
	_flush_chunks()
	print("Снос породы: ячейка ", victim, ", убрана — ", not solid.has(victim),
		", заполнение ", grid.fill_of(victim), ", кусков было ", before,
		" стало ", chunk_nodes.size())
	# СНАЧАЛА СТАВИМ ГЛЫБУ, ПОТОМ СПРАШИВАЕМ ПРО КАМЕНЬ. Без неё проверка
	# осматривала на камне ноль мест и уверенно докладывала, что там всё хорошо, —
	# те же грабли, что уже записаны: проверка должна трогать то, что проверяет.
	_seed_structures()
	_flush_chunks()
	# Теперь, и только теперь, есть что мерить: настоящий массив из четырёх
	# колонн стоит в мире, и облик камня судят по нему.
	_stone_surface_check(_cliff_focus, 4.5)
	_reach_check()
	_seed_vine()
	_seed_vine_on_rock()
	_seed_moss(6)
	_flush_chunks()
	print("Посев мха: кочек — ", _moss_count())
	# Мох не должен пережить снос земли, на которой рос.
	# БЕРЁМ ИМЕННО МОХ, а не первого встречного. С появлением лианы первой в
	# списке оказалась она, и проверка сносила землю под ней — то есть убивала
	# лиану и мерила совсем не то, что написано в её названии.
	var host := -1
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) != "moss":
			continue
		host = int(plants.patches[pid]["cell"])
		break
	var moss_before: int = _moss_count()
	# Сносим то место несколько раз подряд: одного мазка мало, чтобы земля ушла
	# из-под кочки дальше половины ячейки.
	for _i in range(4):
		_remove(host)
	_flush_chunks()
	print("Мох на снесённой земле: было ", moss_before,
		", осталось ", _moss_count())
	# И СЕЕМ МОХ ЗАНОВО, иначе следующая проверка меряет пустой сад.
	#
	# ГРАБЛИ 04.09.2026: кисти стали шире и сильнее в полтора раза, и снос, до
	# того убивавший половину посева, стал выкашивать его начисто — весь разбор
	# сада ниже уверенно печатал нули. Проверка не должна зависеть от того, какой
	# ширины сейчас кисть: своё дело она уже сделала строкой выше.
	_seed_moss(6)
	_flush_chunks()

	# СРОК ЗДЕСЬ ОТМЕРЕН НЕ ВРЕМЕНЕМ, А САДОМ. Растения ускорены вдвое (решение
	# пользователя 2026-08-21), и прежние сорок пять секунд дают теперь впятеро
	# больше кочек: рост складывается сам с собой, и вдвое быстрее по времени —
	# это куда больше, чем вдвое по числу. Ждём вдвое меньше, чтобы сад выходил
	# ТОТ ЖЕ, что и во всех прежних замерах, — иначе ни одно записанное число
	# не с чем будет сравнить.
	var t1 := Time.get_ticks_usec()
	for _i in range(150):
		plants._tick(0.15)
	var grow := (Time.get_ticks_usec() - t1) / 1000.0
	# ПЕРЕСБОРКУ МЕРЯЕМ ОТДЕЛЬНО ОТ РОСТА. Рост её больше не делает — только
	# помечает, — а собирает кадр с запасом. Это две разные цены, и лечатся они
	# разным: рост дешевеет правилами, пересборка — размером кусков.
	var t2 := Time.get_ticks_usec()
	plants.flush_now()
	var draw := (Time.get_ticks_usec() - t2) / 1000.0
	var built: Vector3 = plants.rebuild_stats()
	print("Растения: кочек — ", _moss_count(),
		", 22 секунды роста за ", snappedf(grow, 0.1), " мс")
	print("Пересборка сада: ", snappedf(draw, 0.1), " мс на ", int(built.x),
		" кусков, самый дорогой — ", snappedf(built.y, 0.1),
		" мс (растений в нём ", int(built.z), "); запас на кадр ",
		snappedf(plants.REBUILD_MS, 0.1),
		" мс — дорогой кусок его не делится и перебирает в одиночку")
	# ЧЕГО СТОИТ ТЕНЬ ОТ РАСТЕНИЙ. Сам расход на видеокарте отсюда не померить —
	# в безоконном прогоне никто ничего не рисует, — а вот ЧИСЛО МЕШЕЙ померить
	# можно, и цена идёт от него: каждый рисуется второй раз, в карту теней.
	# В ячейке меш один на все её растения, поэтому их сотни, а не тысячи.
	print("Тень от растений: мешей в саду — ", plants.cell_nodes.size(),
		" при ", _moss_count(), " кочках — столько же вызовов и прибавится",
		" на тень; расход на видеокарте судит только живой кадр")

	# СИДИТ ЛИ МОХ НА ЗЕМЛЕ. Промах считаем до того самого среза, по которому
	# режется картинка: сколько тут метров — столько глаз и видит просвета под
	# кочкой. Норма — нули; оторвавшихся быть не должно вовсе.
	var gap_max := 0.0
	var gap_sum := 0.0
	var lost := 0
	# И ОТДЕЛЬНО — ПО КРАЮ. Середина кочки садится на землю поиском, а край
	# набирается из своих точек, и висеть над склоном может именно он: середина
	# при этом сидит как влитая, и по ней ничего не видно.
	var edge_max := 0.0
	var edge_lost := 0
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) != "moss":
			continue                 # у лианы нет обода, и мерить у неё нечего
		var gap: float = grid.surface_gap(plants.patches[pid]["pos"])
		var rim: Array = plants.patches[pid]["body"]["rim"]
		for s in range(rim.size()):
			var out: float = grid.surface_gap(Vector3(plants.patches[pid]["pos"])
				+ Vector3(rim[s]["off"]))
			if out < 0.0:
				edge_lost += 1
			else:
				edge_max = maxf(edge_max, out)
		if gap < 0.0:
			lost += 1
			continue
		gap_sum += gap
		gap_max = maxf(gap_max, gap)
	var sat: int = _moss_count() - lost
	print("Мох на земле: оторвалось — ", lost, ", промах в среднем ",
		snappedf(gap_sum / maxf(1.0, float(sat)), 0.001), " м, наибольший ",
		snappedf(gap_max, 0.001), " м")
	print("Край кочки: над землёй до ", snappedf(edge_max, 0.001),
		" м, повисших краёв — ", edge_lost, ", поджато секторов — ",
		plants.stub_count())
	# КОРОБОЧКИ СО СПОРАМИ. Ноль на молодом саду — норма: они начинаются с
	# седьмой ступени из девяти, а за двадцать две секунды столько успевают
	# немногие. Ноль на СТАРОМ саду значил бы, что порог не срабатывает вовсе.
	var pods: Vector2i = plants.spore_stats("moss")
	print("Коробочки со спорами: на ", pods.x, " кочках из ", _moss_count(),
		", всего ", pods.y, " — растут с седьмой ступени из девяти")
	_meet_report()

	# ЧЕМ КОЧКА ОБХОДИТСЯ. Объём у неё теперь настоящий — тело куполом, — и это
	# та цена, которую надо держать на виду: мох должен выглядеть пушистым, но
	# заросший остров — это тысячи кочек.
	plants.flush_now()          # меши собираются с запасом на кадр — здесь ждать нечего
	var tris := 0
	for cell in plants.cell_nodes:
		var mesh: ArrayMesh = plants.cell_nodes[cell].mesh
		for si in range(mesh.get_surface_count()):
			var indexed: int = mesh.surface_get_array_index_len(si)
			@warning_ignore("integer_division")
			tris += (indexed if indexed > 0 else mesh.surface_get_array_len(si)) / 3
	print("Растения: треугольников всего — ", tris, ", на растение — ",
		snappedf(float(tris) / maxf(1.0, float(plants.patches.size())), 0.1),
		", кусков меша — ", plants.cell_nodes.size())
	print("Сплошные столбцы листа (тело мха и лиамоха, кора): просвечивающих",
		" точек — ", plants.see_through(), " — норма ноль, клетка берётся целиком")
	var vine: Dictionary = plants.vine_stats()
	if int(vine["links"]) > 0:
		var links: float = maxf(1.0, float(vine["links"]))
		print("Лиана: звеньев — ", vine["links"], ", корней — ", vine["roots"],
			", развилок — ", vine["forks"], ", самая длинная плеть — ",
			vine["deep"], " звеньев, дальний порядок ветви — ", vine["order"],
			", вширь по земле ", snappedf(float(vine["wide"]) * 100.0, 0.1), " см")
		print("Лиана у опоры: НА КАМНЕ ", vine["rock"], " звеньев из ",
			vine["links"], "; крутизна под ней ",
			snappedf(float(vine["steep"]) / links, 0.001), " против ",
			snappedf(_land_steep, 0.001), " по острову — во столько раз круче: ",
			snappedf(float(vine["steep"]) / links / maxf(_land_steep, 0.001), 0.01))
		print("Лиана: поднялась над корнем на ",
			snappedf(float(vine["tall"]) * 100.0, 0.1), " см; шаг звена ",
			snappedf(float(vine["run"]) / links * 100.0, 0.1),
			" см, самое длинное колено ", snappedf(float(vine["long"]) * 100.0, 0.1),
			" см при пределе ", snappedf(float(vine["cap"]) * 100.0, 0.1), " см")
	var bump: Vector2 = plants.bump_stats()
	print("Рельеф тела: уклон образца — ", snappedf(bump.x, 0.0001),
		" яркости на точку, наклон до ", snappedf(bump.y, 0.1), "°",
		" — снят" if flat_moss else "")
	var tilt: Vector2 = plants.tilt_stats()
	print("Наклон кочки: ось до ", snappedf(tilt.x, 0.1), "°, земля под ней до ",
		snappedf(tilt.y, 0.1), "° — числа должны совпадать")
	var sizes: Vector3 = plants.size_stats()
	print("Размер кочек: от ", snappedf(sizes.x, 0.01), " до ",
		snappedf(sizes.y, 0.01), ", у соседей разнится на ",
		snappedf(sizes.z, 0.01))
	var merged: Vector2 = plants.merge_stats()
	print("Срастание: соседей у кочки — ", snappedf(merged.x, 0.1),
		", перемычка до ближнего — ", snappedf(merged.y * 100.0, 0.1),
		"% своей высоты")

	# ЛИАНА — В САМОМ КОНЦЕ. Долгий прогон для неё убирает мох (тот тикает дороже
	# всех и к делу не относится), а значит все проверки мха должны быть уже
	# напечатаны: иначе они считают по пустому месту и врут не глядя.
	if plants.vine_stats()["links"] > 0:
		_vine_grown_check()
		_grow_limit_check()
		_vine_brake_check()
		_burst_check()
		_plant_gift_check()
		_vine_reshape_check()
		_vine_tip_check()
		_vine_hang_check()          # он сносит все лианы — только последним
	# СТЕНД ВСТРЕЧИ — ПОСЛЕ ВСЕГО. Он сносит сад и растит свой, поэтому мерить
	# после него уже нечего; зато и мешать ему некому.

	# САД ПЕРЕЖИВАЕТ СОХРАНЕНИЕ. Каноном считается второй круг: снимок,
	# снятый с уже восстановленного мира, обязан восстановиться В НОЛЬ — это и
	# есть проверка сериализации и пересчёта. Первый круг сравнивается с живым
	# миром и сходится лишь ПОЧТИ: у мазка есть записанная грабля — огранка
	# зависит от разглаженной каменистости, а та меняется дальше, чем мазок
	# освежает поле. Восстановление считает честно, поэтому у кромок камня
	# остаётся хвост порядка сотых — он печатается справкой, а не приговором.
	var keep_path: String = save_path
	save_path = "user://selftest_garden.save"
	var was_fill: PackedFloat32Array = grid.fill.duplicate()
	var was_plants: int = plants.patches.size()
	_game_on = true
	_save_garden()
	_game_on = false
	var ok_load: bool = _load_garden()
	var live_drift: float = 0.0
	for j in range(grid.fill.size()):
		live_drift = maxf(live_drift, absf(grid.fill[j] - was_fill[j]))
	var canon_fill: PackedFloat32Array = grid.fill.duplicate()
	var canon_plants: int = plants.patches.size()
	_game_on = true
	_save_garden()
	_game_on = false
	var ok_again: bool = _load_garden()
	var drift: float = 0.0
	for j in range(grid.fill.size()):
		drift = maxf(drift, absf(grid.fill[j] - canon_fill[j]))
	print("Сохранение сада: загрузилось — ", ok_load, " и повторно — ", ok_again,
		", растений ", plants.patches.size(), " из ", was_plants,
		" (после первого круга ", canon_plants, ")",
		", сдвиг поля во втором круге ", snappedf(drift, 0.0001),
		" — норма ноль; расхождение с живым миром ", snappedf(live_drift, 0.0001),
		" — хвосты мазка у кромок камня, беды нет до 0.02")
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	save_path = keep_path

	_meet_stand()

	# МАК — ПОСЛЕ СТЕНДА ВСТРЕЧИ, И ЭТО НЕ ВКУС, А ЗАМЕР.
	#
	# Сперва он стоял перед ним — и числа встречи поехали: треугольников на
	# кочку 95.9 → 95.6, спорангиев 196 → 206. Никакой поломки, причина
	# бухгалтерская: соль растения складывается из его НОМЕРА (`_next`), а мак,
	# посаженный раньше, сдвигает нумерацию всему, что за ним. Раскладка кочек от
	# соли и зависит.
	#
	# Правило отсюда общее: НОВАЯ ПРОВЕРКА ВСТАЁТ В КОНЕЦ, а не в середину — иначе
	# она молча обесценивает все записанные прежде числа.
	_poppy_check()

	await get_tree().physics_frame
	await get_tree().physics_frame
	var pick := _pick(get_viewport().get_visible_rect().size * 0.5)
	print("Самопроверка: прицел — ", "мимо" if pick.is_empty() else str(pick["hit"]))


# ЦЕЛА ЛИ ПОВЕРХНОСТЬ ТАМ, ГДЕ ЛЕЖИТ КАМЕНЬ.
#
# Общая проверка целостности идёт по нетронутому миру, сразу после постройки. А
# у камня своя добавка к полю — доли и слои, — и её она не видела НИ РАЗУ:
# пользователь показала на кадре ножевые рёбра там, где числа молчали.
#
# Считаем ровно тем же прибором, но по кусочку вокруг глыбы. Незамкнутые рёбра
# тут не годятся: у любой вырезанной области край даёт их тысячами. Годятся
# ВЫВЕРНУТЫЕ — они от границы области не зависят. И отдельно самое острое ребро:
# за 90° — это уже шип, а не грань.
# ГДЕ ЗЕМЛЯ ВИДНА, А ПОСАДИТЬ НЕЛЬЗЯ.
#
# Проверка ровно того, на что жалуется рука: наводишь мох на глыбу — а курсор
# посадки не загорается, и поставить некуда. Курсор спрашивает у сетки
# `surface_near`, и если та отвечает «земли рядом нет» там, где земля ВИДНА, —
# это её ошибка, а не особенность места.
#
# Меряем по видимому срезу: `surface_gap` находит его тем же способом, каким
# режется картинка. Есть срез — место на кадре есть, и посадка обязана его
# найти. Считаем порознь по камню и по земле: у камня поле круче, и подозрение
# именно на него.
var _land_steep: float = 0.0      # средняя крутизна видимой земли — мерка для лианы

func _reach_check() -> void:
	var seen := [0, 0]
	var lost := [0, 0]
	var why := [0, 0, 0, 0, 0, 0]
	var steep_sum := 0.0
	var steep_kind := [0.0, 0.0]
	var steep_top := [0.0, 0.0]
	for cell in range(grid.seeds.size()):
		if not grid.in_play(cell):
			continue
		var p: Vector3 = grid.seeds[cell]
		if grid.surface_gap(p) < 0.0:
			continue                 # эта ячейка не у поверхности — не о ней речь
		var kind: int = 1 if grid.stone_of(cell) > 0.02 else 0
		seen[kind] += 1
		var st: float = grid.steepness_of(cell)
		steep_sum += st
		steep_kind[kind] += st
		steep_top[kind] = maxf(steep_top[kind], st)
		if grid.surface_near(p).is_empty():
			lost[kind] += 1
			why[grid.near_why] += 1
	var blame := ""
	for i in range(why.size()):
		if why[i] > 0:
			blame += ", %s — %d" % [grid.NEAR_NAMES[i], why[i]]
	_land_steep = steep_sum / maxf(1.0, float(seen[0] + seen[1]))
	print("Посадка: видимых мест на земле — ", seen[0], ", недоступных ", lost[0],
		"; на камне — ", seen[1], ", недоступных ", lost[1], blame)
	# ЕСТЬ ЛИ ЛИАНЕ К ЧЕМУ СТРЕМИТЬСЯ. Если камень по крутизне не отличается от
	# земли, то искать опору не только не получается — её и нет: чинить надо не
	# поиск, а саму мерку опоры.
	print("Крутизна видимой земли: на земле в среднем ",
		snappedf(steep_kind[0] / maxf(1.0, float(seen[0])), 0.001), ", до ",
		snappedf(steep_top[0], 0.001), "; на камне в среднем ",
		snappedf(steep_kind[1] / maxf(1.0, float(seen[1])), 0.001), ", до ",
		snappedf(steep_top[1], 0.001), " — по этой мерке и судят лиану")


# ПРОВЕРКА МЕРЯЕТ НАСТОЯЩИЙ МАССИВ, а не временный блин.
#
# ГРАБЛИ, СВОИ ЖЕ. Она лепила три мазка на ровном месте — выходил низкий блин, —
# и по нему докладывала «самое острое ребро 34.4°». Успокаивающая неправда: та
# глыба, что видна в кадре (`_seed_structures` — четыре колонны по четыре
# уровня), даёт числа заметно хуже. Пока проверка мерила блин, беда была на
# виду, а числа молчали.
#
# `reach` — сколько метров вокруг точки осматриваем. Массив из четырёх колонн
# шириной с широкую кисть занимает около четырёх метров от середины.
func _stone_surface_check(at: Vector3, reach: float) -> void:
	var home: int = grid.cell_at(at)
	if home < 0:
		print("Поверхность камня: мерить нечего — глыбы в этом месте нет")
		return
	var node: Vector3i = grid.node_of(home)
	var span := int(ceil(reach / CELL_SPACING)) + 2
	var edge := Vector3i(span, span, span)
	var edges: Dictionary = {}
	var stats: Dictionary = {}
	SurfaceScript.audit(grid, node - edge, node + edge, edges, stats)
	var twice := 0
	for k in edges:
		if int(edges[k]) > 1:
			twice += 1
	var e: Dictionary = _edge_stats(node - edge, node + edge)
	var total: float = maxf(1.0, float(e["edges"]))
	var alive := 0
	for l in grid.lumps:
		if float(l["mass"]) > 0.0:
			alive += 1
	print("Глыб в массиве: ", alive, " — столько же, сколько было мазков камня",
		" врозь (ближе ", grid.LUMP_MERGE, " м мазки лепят одну и ту же)")
	_bodies_report(at, reach)
	print("Поверхность камня: вывернутых рёбер ", twice, ", вывернутых тетраэдров ",
		int(stats.get("inverted", 0)), ", рёбер по камню — ", int(e["edges"]))
	print("Грани камня: плоских рёбер (тише 5°) ",
		snappedf(100.0 * float(e["flat"]) / total, 0.1), "%, заломов круче 20°: выпуклых ",
		snappedf(100.0 * float(e["ridge_bend"]) / total, 0.1), "%, вогнутых ",
		snappedf(100.0 * float(e["cave_bend"]) / total, 0.1),
		"% — у гладкого кома плоских мало, а заломов нет вовсе")
	print("Рёбра камня: вогнутых круче 45° — ",
		snappedf(100.0 * float(e["cave_sharp"]) / total, 0.01),
		"% (щели и зубцы), худшее ", snappedf(float(e["cave_worst"]), 0.1),
		"°; выпуклых — ", snappedf(100.0 * float(e["ridge_sharp"]) / total, 0.01),
		"% (гребни, камню идут), худшее ", snappedf(float(e["ridge_worst"]), 0.1),
		"° — за 90° шип с любым знаком")
	print("Шипы: за 90° всего ", int(e["spike"]), ", из них на швах между глыбами ",
		int(e["spike_seam"]), "; резких за 45° всего ", int(e["sharp"]),
		", на швах ", int(e["sharp_seam"]),
		" — шов и край мазка лечатся разным")
	# ЛЕЖИТ ЛИ ШОВ ВДОЛЬ ПОВЕРХНОСТИ — тем и отличается шов, режущий ложбину, от
	# шва, снимающего пласт по касательной. Если у шипов это число заметно выше,
	# чем у швов вообще, — причина шипов найдена и лечится тем, чтобы такой шов
	# не резал вовсе.
	var seam_n: float = maxf(1.0, float(e["seam_n"]))
	var spike_n: float = maxf(1.0, float(e["spike_n"]))
	print("Шов вдоль поверхности: у всех швов ",
		snappedf(float(e["seam_lie"]) / seam_n, 0.001), ", у шипов на швах ",
		snappedf(float(e["spike_lie"]) / spike_n, 0.001), " (", int(e["spike_n"]),
		" шт.) — единица значит, что шов совпал с поверхностью и снимает пласт")
	# НА КРОМКЕ ЛИ МАЗКА СИДЯТ ШИПЫ, КОТОРЫЕ НЕ НА ШВЕ. Единица — ровно кромка,
	# ноль — самая середина мазка. Заметно выше среднего по камню значит, что
	# виновата кромка, и лечить надо её, а не шов.
	var rock_n: float = maxf(1.0, float(e["rock_n"]))
	var off_n: float = maxf(1.0, float(e["off_n"]))
	print("Кромка мазка: по всему камню ",
		snappedf(float(e["rock_reach"]) / rock_n, 0.001), ", у шипов ВНЕ швов ",
		snappedf(float(e["off_reach"]) / off_n, 0.001), " (", int(e["off_n"]),
		" шт.) — единица значит, что шип сидит ровно на кромке положенного кистью")
	# НАКЛОН ПОЛЯ — третья мерка (27.09.2026). Облик (огранка, трещины, швы)
	# прибавляется к ПОЛЮ, а видно его смещением ПОВЕРХНОСТИ, и переводит одно в
	# другое наклон поля. Где наклон слаб, поверхность «плавает»: та же прибавка
	# двигает срез во много раз дальше и выворачивает его складкой. Если у шипов
	# наклон заметно ниже среднего по камню — причина была бы найдена. ЗАМЕР
	# 27.09.2026 ЭТОГО НЕ ПОДТВЕРДИЛ: у шипов наклон такой же, как по всему камню
	# (2.2–3.8 против 2.2–2.5), и потолок смещения, написанный по этой догадке,
	# убрал один шип из шестнадцати. Догадка отвергнута, мерка оставлена.
	var grad_n: float = maxf(1.0, float(e["grad_n"]))
	var gspike_n: float = maxf(1.0, float(e["grad_spike_n"]))
	print("Наклон поля: по всему камню ",
		snappedf(float(e["grad_all"]) / grad_n, 0.001), " на метр, у шипов ",
		snappedf(float(e["grad_spike"]) / gspike_n, 0.001), " (",
		int(e["grad_spike_n"]), " шт.) — чем слабее наклон, тем дальше та же",
		" прибавка к полю двигает поверхность")
	# КАК ВЫГЛЯДИТ ПОЛЕ В МЕСТЕ ШИПА. По этим числам пишется сторож складок:
	# сколько соседей по ту сторону среза, насколько врозь смотрят наклоны
	# соседних семян (единица — в одну сторону, минус единица — навстречу).
	var spots: Array = e["spots"]
	if not spots.is_empty():
		var off := 0.0
		var across := 0.0
		var dots := 0.0
		var seamy := 0.0
		var seen := 0
		for p in spots:
			var look: Dictionary = grid.fold_look(p)
			if look.is_empty():
				continue
			seen += 1
			off += float(look["off"])
			across += float(look["across"])
			dots += float(look["dot"])
			seamy += float(look["seam"])
		if seen > 0:
			print("Треугольники у шипа: меньший ",
				snappedf(float(e["area_spike"]) / float(spots.size()) * 10000.0, 0.01),
				" см², больший ",
				snappedf(float(e["area_spike_big"]) / float(spots.size()) * 10000.0, 0.01),
				" см²; по всему камню меньший в паре ",
				snappedf(float(e["area_all"]) / grad_n * 10000.0, 0.01),
				" см² — лоскуток в доли сантиметра глазу не виден, сколько бы",
				" градусов в нём ни было")
			print("Поле у шипа: до половины ", snappedf(off / float(seen), 0.001),
				", соседей по ту сторону среза ", snappedf(across / float(seen), 0.01),
				" из шести, наклоны соседей врозь на ",
				snappedf(rad_to_deg(acos(clampf(dots / float(seen), -1.0, 1.0))), 0.1),
				"°, шва ", snappedf(seamy / float(seen), 0.01), " (", seen, " шт.)")
	# ГДЕ СИДЯТ РЕЗКИЕ РЁБРА: на нависании или на том, что смотрит вверх. Общая
	# доля их прячет: одна и та же сотая доля на кровле незаметна, а на кромке
	# нависания читается пилой.
	var over: float = maxf(1.0, float(e["over_edges"]))
	var up: float = maxf(1.0, float(e["up_edges"]))
	print("Нависание камня: рёбер ", int(e["over_edges"]), ", резких за 45° — ",
		snappedf(100.0 * float(e["over_sharp"]) / over, 0.01), "%, худшее ",
		snappedf(float(e["over_worst"]), 0.1), "°; для сравнения на кровле ",
		int(e["up_edges"]), " рёбер и ",
		snappedf(100.0 * float(e["up_sharp"]) / up, 0.01),
		"% резких — пильчатый край это перекос в пользу нависания")
	# ПЛОСКИЕ ПЛИТЫ. Кадр: «образуются ромбовидные грубые структуры». Ромб — это
	# не ребро, а СЛИПШАЯСЯ ПЛИТА: десятки треугольников, легших в одну
	# плоскость. Ребро о ней не скажет ничего, поэтому меряем площадью.
	print("Плиты камня: цельных ", int(e["plates"]), " на ",
		snappedf(float(e["skin"]), 0.1), " кв.м шкуры; самая крупная ",
		snappedf(float(e["plate_top"]), 0.01), " кв.м, а всё, что крупнее",
		" квадратного метра, занимает ",
		snappedf(100.0 * float(e["plate_big"]), 0.1),
		"% камня — крупная плита и читается ромбом")


# РЁБРА КАМНЯ, ПОРОЗНЬ ПО ЗНАКУ. Общая мерка «излом круче 45°» валит в одну кучу
# две разные вещи, и по ней не видно, что чинить:
#
#   ВОГНУТОЕ ребро — прорезь, зубец, щель. Грань в такой щели смотрит вниз,
#     света не получает и читается чёрным клином. Глаз цепляется за него.
#   ВЫПУКЛОЕ ребро — гребень, кромка, скол. Камню оно ИДЁТ: без выпуклых рёбер
#     глыба остаётся гладким комом.
#
# Мерка нужна именно теперь: швы между глыбами вогнуты по своей природе, и
# судить их надо не по общему числу изломов, а следя, чтобы среди них не
# завелось настоящих шипов.
#
# ЗНАК БЕРЁМ ПО ЦЕНТРАМ ДВУХ ГРАНЕЙ: ушёл сосед в ту сторону, куда СМОТРИТ
# первая грань, — поверхность заворачивается внутрь, это щель; ушёл против —
# гребень. Грани для этого уже развёрнуты лицом наружу, иначе знак был бы
# случайным.
func _edge_stats(lo: Vector3i, hi: Vector3i) -> Dictionary:
	var faces: Dictionary = {}
	# ПЛОЩАДЬ КАЖДОГО ТРЕУГОЛЬНИКА И ЕГО НОМЕР — для мерки плоских ПЛИТ (см.
	# `_plate_stats`). Ребро говорит только «тут гладко», а ромб на кадре — это
	# не ребро, а слипшаяся из многих треугольников плоская плита.
	var tri_area := PackedFloat32Array()
	var tri_up := PackedFloat32Array()
	var idx := PackedInt32Array()
	idx.resize(8)
	var val := PackedFloat32Array()
	val.resize(8)
	var seeds: PackedVector3Array = grid.seeds
	var cpos := PackedVector3Array()
	cpos.resize(4)
	var ca := PackedInt32Array()
	ca.resize(4)
	var cb := PackedInt32Array()
	cb.resize(4)
	var cw := PackedFloat64Array()
	cw.resize(4)
	for i in range(lo.x, hi.x):
		for j in range(lo.y, hi.y):
			for k in range(lo.z, hi.z):
				var here := Vector3i(i, j, k)
				var ok := true
				var below := 0
				for c in range(8):
					var s: int = grid.node_seed(here + SurfaceScript.CORNER[c])
					if s < 0:
						ok = false
						break
					idx[c] = s
					val[c] = grid.fill_of(s)
					if val[c] <= 0.5:
						below += 1
				if not ok or below == 0 or below == 8 or grid.stone_of(idx[0]) <= 0.02:
					continue
				for t in SurfaceScript.TETS:
					var cnt: int = SurfaceScript.tet_polygon(seeds, idx, val, t,
						cpos, ca, cb, cw)
					if cnt == 0:
						continue
					# РАЗВОРАЧИВАЕМ ЛИЦОМ НАРУЖУ, как это делает отрисовка. Без
					# этого у соседних треугольников обход случайный, нормали
					# смотрят врозь, и ровное место показывает 180°.
					var want: Vector3 = SurfaceScript._outward(seeds, idx, val, t)
					for f in range(1, cnt - 1):
						var turn: int = SurfaceScript.wound_order(cpos[0],
							cpos[f], cpos[f + 1], want)
						if turn < 0:
							continue
						var tri: Array = [0, f, f + 1]
						if turn == 1:
							tri = [f + 1, f, 0]
						var n: Vector3 = (cpos[tri[1]] - cpos[tri[0]]).cross(
							cpos[tri[2]] - cpos[tri[0]])
						if n.length() < 0.0000001:
							continue
						var tid: int = tri_area.size()
						tri_area.append(n.length() * 0.5)
						# НОРМАЛЬ ЗДЕСЬ СМОТРЕЛА ВНУТРЬ, И ЗНАК РЁБЕР БЫЛ
						# ПЕРЕВЁРНУТ. `wound` разворачивает треугольник под
						# правило Godot — обход ПО ЧАСОВОЙ снаружи, — а у такого
						# обхода векторное произведение смотрит ВНУТРЬ тела.
						# Проверка же считала его наружным: «сосед ушёл туда,
						# куда смотрит грань, — значит щель». С внутренней
						# нормалью это правило меняет знак на обратный, и все
						# годы вогнутые рёбра числились выпуклыми, а выпуклые
						# вогнутыми.
						#
						# Разворачиваем один раз здесь — тогда и знак рёбер, и
						# нависание считаются по одному честному наружу.
						n = -n.normalized()
						tri_up.append(n.y)
						var mid: Vector3 = (cpos[tri[0]] + cpos[tri[1]]
							+ cpos[tri[2]]) / 3.0
						# НА ШВЕ ЛИ ЭТОТ ТРЕУГОЛЬНИК. Без этого не отличить
						# шипы, которые делает шов, от шипов, которые делает
						# край мазка, — а лечатся они разным.
						var on_seam: float = 0.0
						var seam_way := Vector3.ZERO
						for v in range(3):
							on_seam = maxf(on_seam,
								maxf(grid.seam[ca[tri[v]]],
									grid.seam[cb[tri[v]]]))
							seam_way += grid.seam_dir[ca[tri[v]]]
							seam_way += grid.seam_dir[cb[tri[v]]]
						# ЛЕЖИТ ЛИ ШОВ ВДОЛЬ ПОВЕРХНОСТИ. Единица — плоскость шва
						# совпала с поверхностью и снимает пласт по касательной,
						# ноль — режет её поперёк, честной ложбиной.
						var lie: float = 0.0
						if seam_way.length_squared() > 0.000001:
							lie = absf(seam_way.normalized().dot(n))
						# И НА КРОМКЕ ЛИ МАЗКА он сидит: 1 — ровно на кромке.
						var reach: float = grid.lump_reach(mid)
						# НАКЛОН ПОЛЯ ЗДЕСЬ, единиц поля на метр. Где он слаб,
						# поверхность «плавает»: та же прибавка к полю двигает
						# срез во много раз дальше (27.09.2026).
						var grad: float = grid.field_slope_at(idx[0]).length()
						for pair in [[0, 1], [1, 2], [2, 0]]:
							var a: int = mini(ca[tri[pair[0]]], cb[tri[pair[0]]])
							var b: int = maxi(ca[tri[pair[0]]], cb[tri[pair[0]]])
							var c2: int = mini(ca[tri[pair[1]]], cb[tri[pair[1]]])
							var d: int = maxi(ca[tri[pair[1]]], cb[tri[pair[1]]])
							var key := "%d.%d|%d.%d" % [mini(a, c2), mini(b, d),
								maxi(a, c2), maxi(b, d)]
							if faces.has(key):
								faces[key].append({"n": n, "c": mid, "s": on_seam, "t": tid, "l": lie, "e": reach, "g": grad})
							else:
								faces[key] = [{"n": n, "c": mid, "s": on_seam, "t": tid, "l": lie, "e": reach, "g": grad}]
	var out := {"edges": 0, "flat": 0, "cave_worst": 0.0, "ridge_worst": 0.0,
		"cave_sharp": 0, "ridge_sharp": 0, "cave_bend": 0, "ridge_bend": 0,
		"sharp": 0, "sharp_seam": 0, "spike": 0, "spike_seam": 0,
		"seam_lie": 0.0, "seam_n": 0, "spike_lie": 0.0, "spike_n": 0,
		"rock_reach": 0.0, "rock_n": 0, "off_reach": 0.0, "off_n": 0,
		"grad_all": 0.0, "grad_n": 0, "grad_spike": 0.0, "grad_spike_n": 0,
		"spots": [], "area_all": 0.0, "area_spike": 0.0, "area_spike_big": 0.0,
		"over_edges": 0, "over_sharp": 0, "over_worst": 0.0,
		"up_edges": 0, "up_sharp": 0}
	# СЛИПАНИЕ ПЛОСКИХ ТРЕУГОЛЬНИКОВ В ПЛИТЫ. Каждый сам себе плита, гладкое
	# ребро их сливает. Обычный поиск с объединением.
	var boss := PackedInt32Array()
	boss.resize(tri_area.size())
	for i in range(boss.size()):
		boss[i] = i
	for key in faces:
		var list: Array = faces[key]
		if list.size() != 2:
			continue
		var n0: Vector3 = list[0]["n"]
		var n1: Vector3 = list[1]["n"]
		var bend: float = rad_to_deg(n0.angle_to(n1))
		out["edges"] = int(out["edges"]) + 1
		# ГЛАДКИЙ КОМ И ГРАНЁНАЯ ГЛЫБА РАЗЛИЧАЮТСЯ НЕ ТОЛЬКО ШИПАМИ. У кома все
		# рёбра гнутся понемногу и одинаково; у гранёной глыбы середина грани
		# ПЛОСКАЯ (ребро круче 5° там взяться неоткуда), а весь излом собран в
		# считаных рёбрах между гранями. Поэтому меряем оба конца: сколько
		# рёбер плоских и сколько заломлено круче 20°.
		if bend < 5.0:
			out["flat"] = int(out["flat"]) + 1
			_plate_join(boss, int(list[0]["t"]), int(list[1]["t"]))
		# НАВИСАЮЩИЙ КРАЙ — ПОРОЗНЬ. Кадр пользователя: «слишком заострённый и
		# пильчатый край нависающего над землёй камня». Общее число резких рёбер
		# об этом молчит: их и так процент с небольшим, а весь вопрос в том, где
		# они сидят. Нависанием считаем грань, смотрящую вниз.
		var lean: float = (tri_up[int(list[0]["t"])] + tri_up[int(list[1]["t"])]) * 0.5
		if lean < -0.15:
			out["over_edges"] = int(out["over_edges"]) + 1
			if bend > 45.0:
				out["over_sharp"] = int(out["over_sharp"]) + 1
			out["over_worst"] = maxf(float(out["over_worst"]), bend)
		elif lean > 0.15:
			out["up_edges"] = int(out["up_edges"]) + 1
			if bend > 45.0:
				out["up_sharp"] = int(out["up_sharp"]) + 1
		# Резкие рёбра порознь: сколько их сидит НА ШВЕ между глыбами, а сколько
		# в другом месте. Шов и край мазка лечатся разным, и валить их в одну
		# кучу — значит крутить не тот винт.
		var on_seam_edge: bool = maxf(float(list[0]["s"]), float(list[1]["s"])) > 0.4
		# КРОМКА МАЗКА — среднее по всему камню, с чем сравнивать шипы вне швов.
		var reach_here: float = minf(float(list[0]["e"]), float(list[1]["e"]))
		if reach_here < 8.0:
			out["rock_reach"] = float(out["rock_reach"]) + reach_here
			out["rock_n"] = int(out["rock_n"]) + 1
		# НАКЛОН ПОЛЯ — берём меньший из двух треугольников: складку делает то
		# место, где поверхность держится слабее.
		var grad_here: float = minf(float(list[0]["g"]), float(list[1]["g"]))
		out["grad_all"] = float(out["grad_all"]) + grad_here
		out["grad_n"] = int(out["grad_n"]) + 1
		out["area_all"] = float(out["area_all"]) \
			+ minf(tri_area[int(list[0]["t"])], tri_area[int(list[1]["t"])])
		if on_seam_edge:
			# СРЕДНЕЕ ПО ВСЕМ ШВАМ — с чем сравнивать шипы.
			out["seam_lie"] = float(out["seam_lie"]) + maxf(float(list[0]["l"]),
				float(list[1]["l"]))
			out["seam_n"] = int(out["seam_n"]) + 1
		if bend > 45.0:
			var seamy: bool = on_seam_edge
			out["sharp"] = int(out["sharp"]) + 1
			if seamy:
				out["sharp_seam"] = int(out["sharp_seam"]) + 1
			if bend > 90.0:
				out["spike"] = int(out["spike"]) + 1
				out["grad_spike"] = float(out["grad_spike"]) + grad_here
				out["grad_spike_n"] = int(out["grad_spike_n"]) + 1
				# МЕСТО ШИПА — списком: по нему стенд расспрашивает поле (см.
				# `fold_look`), а сторож складок проверяется на настоящих
				# складках, а не на догадке о них.
				out["spots"].append(Vector3(list[0]["c"]))
				# И ВЕЛИЧИНА САМИХ ТРЕУГОЛЬНИКОВ. Ребро между двумя ЛОСКУТКАМИ
				# в доли квадратного сантиметра глазу не видно вовсе, сколько бы
				# градусов в нём ни было, — а в счёт шипов оно идёт наравне с
				# настоящим зубцом. Без этой мерки не отличить одно от другого.
				var a0: float = tri_area[int(list[0]["t"])]
				var a1: float = tri_area[int(list[1]["t"])]
				out["area_spike"] = float(out["area_spike"]) + minf(a0, a1)
				out["area_spike_big"] = float(out["area_spike_big"]) + maxf(a0, a1)
				if seamy:
					out["spike_seam"] = int(out["spike_seam"]) + 1
					out["spike_lie"] = float(out["spike_lie"]) + maxf(
						float(list[0]["l"]), float(list[1]["l"]))
					out["spike_n"] = int(out["spike_n"]) + 1
				elif reach_here < 8.0:
					# ШИП НЕ НА ШВЕ: далеко ли он от середины мазка.
					out["off_reach"] = float(out["off_reach"]) + reach_here
					out["off_n"] = int(out["off_n"]) + 1
		if (Vector3(list[1]["c"]) - Vector3(list[0]["c"])).dot(n0) > 0.0:
			out["cave_worst"] = maxf(float(out["cave_worst"]), bend)
			if bend > 20.0:
				out["cave_bend"] = int(out["cave_bend"]) + 1
			if bend > 45.0:
				out["cave_sharp"] = int(out["cave_sharp"]) + 1
		else:
			out["ridge_worst"] = maxf(float(out["ridge_worst"]), bend)
			if bend > 20.0:
				out["ridge_bend"] = int(out["ridge_bend"]) + 1
			if bend > 45.0:
				out["ridge_sharp"] = int(out["ridge_sharp"]) + 1
	# ПЛИТЫ. Складываем площадь по хозяину и смотрим на самые крупные: «ромб на
	# камне» — это одна плоская плита в несколько метров, а не резкое ребро.
	var plate: Dictionary = {}
	var whole := 0.0
	for t in range(boss.size()):
		var r: int = _plate_boss(boss, t)
		plate[r] = float(plate.get(r, 0.0)) + tri_area[t]
		whole += tri_area[t]
	var sizes := PackedFloat32Array()
	for r in plate:
		sizes.append(float(plate[r]))
	sizes.sort()
	sizes.reverse()
	var big_share := 0.0
	for s in sizes:
		if s < 1.0:
			break
		big_share += s
	out["plates"] = sizes.size()
	out["plate_top"] = 0.0 if sizes.is_empty() else sizes[0]
	out["plate_big"] = big_share / maxf(whole, 0.0001)
	out["skin"] = whole
	return out


# Поиск с объединением: у каждой плиты один хозяин.
func _plate_boss(boss: PackedInt32Array, t: int) -> int:
	var r: int = t
	while boss[r] != r:
		r = boss[r]
	while boss[t] != r:
		var up: int = boss[t]
		boss[t] = r
		t = up
	return r


func _plate_join(boss: PackedInt32Array, a: int, b: int) -> void:
	var ra: int = _plate_boss(boss, a)
	var rb: int = _plate_boss(boss, b)
	if ra != rb:
		boss[rb] = ra


# =============================================================================
#  СТЕНД КАМНЯ  (`--rockbench`)
# =============================================================================
#
#  Ставит настоящий массив и меряет его облик — и только. Без растений, без
#  остальной самопроверки: та идёт четыре минуты, а облик камня приходится
#  крутить десятками прогонов подряд, меняя по одному числу.
#
#  Числа берутся С КЛЮЧА, чтобы не править файл ради каждой пробы:
#    --facet=  сила шума огранки (доли камня)
#    --bed=    тяга к плоскостям ПЛАСТОВ
#    --side=   тяга к плоскостям ПОПЕРЕЧНЫХ семейств
#    --deep=   глубина шва между глыбами
#    --wide=   полуширина шва, м
#  В игре все они те, что записаны в `SpaceGrid`; ключ действует только здесь.
# НА СКОЛЬКО ОТДЕЛЬНЫХ ТЕЛ РАСПАЛСЯ МАССИВ.
#
# Это и есть та самая мерка, ради которой всё затевалось: «чтобы в массивах
# читались целые крупные камни». Все прочие числа — про качество поверхности, а
# это про то, разделилась ли порода вообще.
#
# Считаем по-честному: ходим по ячейкам породы через шестерых соседей и смотрим,
# сколько вышло не связанных между собой кусков. Прорезала трещина насквозь —
# кусков стало больше; осталась щелью — кусок один.
#
# Печатаем и РАЗМЕРЫ: три десятка одинаковых камешков — это не то, о чём
# просили. Просили крупные и очень крупные, то есть размах.
func _bodies_report(at: Vector3, reach: float) -> void:
	var mine: Dictionary = {}
	for c in grid.seeds_near(at, reach):
		var j := int(c)
		if grid.stone_of(j) > 0.02 and grid.fill_of(j) > 0.5:
			mine[j] = true
	var seen: Dictionary = {}
	var sizes: Array = []
	for start in mine:
		if seen.has(start):
			continue
		var queue: Array = [start]
		seen[start] = true
		var size := 0
		while not queue.is_empty():
			var j: int = queue.pop_back()
			size += 1
			for s in grid.neighbors_of(j):
				var n := int(s)
				if mine.has(n) and not seen.has(n):
					seen[n] = true
					queue.append(n)
		sizes.append(size)
	sizes.sort()
	sizes.reverse()
	var big: Array = []
	for i in range(mini(5, sizes.size())):
		big.append(sizes[i])
	print("Тел в породе: ", sizes.size(), ", ячеек в них по убыванию ", big,
		" — одно тело значит, что массив не раскололся вовсе")


# ПЕРЕВОД ПРАВОК В ПОДНЯТЫЙ ПРЕДЕЛ НЕ МЕНЯЕТ ФОРМЫ (14.09.2026). Так читается сад,
# сохранённый до этого дня, и так же переводится стартовая сцена. Стенд берёт правки
# настоящей сцены, восстанавливает поле по ПРЕЖНЕМУ пределу, переводит правки
# (`grid.lift_edits`), восстанавливает поле уже по поднятому — и печатает, насколько
# разошлись два поля и у скольких ячеек сменилась порода. Норма — нули.
func _lift_check() -> void:
	scene_id = "rocks"
	_seed_scene()
	var edits: Dictionary = grid.edits_saved()
	var stone_kept: Dictionary = grid.stone.duplicate()
	var lumps_kept: Array = grid.lumps.duplicate(true)
	grid.edit_lift = false
	grid.restore_state(edits, stone_kept, lumps_kept)
	var old_fill: PackedFloat32Array = grid.fill.duplicate()
	grid.lift_edits()
	grid.restore_state(grid.edits_saved(), stone_kept, lumps_kept)
	var drift: float = 0.0
	var flipped := 0
	for j in range(old_fill.size()):
		drift = maxf(drift, absf(grid.fill[j] - old_fill[j]))
		if (old_fill[j] > 0.5) != (grid.fill[j] > 0.5):
			flipped += 1
	print("Перевод правок в поднятый предел: правленых ячеек ", edits.size(),
		", наибольшее расхождение поля ", snappedf(drift, 0.000001),
		", сменили породу ячеек — ", flipped, " (норма — нули: форма та же)")


# ДОКУДА ДОРАСТАЕТ СКАЛА — стенд к её слову 14.09.2026: «увеличь максимальную высоту
# строительства, роста и всего в 3 раза». Кладёт мазки камня в макушку одного
# места — так игрок держит кнопку и ведёт курсор вверх — и печатает, насколько
# макушка поднялась над исходной землёй и где перестала расти. `--nolift` —
# прежний предел правки (`grid.edit_lift`), чтобы сравнить в одном и том же коде.
func _tower_bench(args: PackedStringArray) -> void:
	if "--nolift" in args:
		grid.edit_lift = false
	var spot: Vector3 = _test_spot()
	var ground: Vector3 = _ground_at(spot.x, spot.z)
	var top: Vector3 = ground
	var strokes: int = int(_arg_num(args, "--strokes", 300.0))
	# `--wide` — не столб в одну точку, а скала: каждый заход мажет середину и четыре
	# точки вокруг неё, каждую по её собственной макушке. Столб упирается раньше:
	# растушёвка (`_dab_relax`) снимает с узкой макушки больше, чем с широкой.
	var feet: Array = [Vector2.ZERO]
	if "--wide" in args:
		var off: float = _brush_radius() * 0.6
		feet = [Vector2.ZERO, Vector2(off, 0.0), Vector2(-off, 0.0),
			Vector2(0.0, off), Vector2(0.0, -off)]
	var still: int = 0
	var used: int = 0
	var t0 := Time.get_ticks_msec()
	while used < strokes:
		for foot in feet:
			var at: Vector3 = _ground_at(spot.x + foot.x, spot.z + foot.y)
			if at == Vector3.ZERO:
				continue
			var amount: float = _stroke_amount()
			_stroke(at, _brush_radius(), amount, "cliff", _stone_push(amount, "cliff"))
			used += 1
		var now: Vector3 = _ground_at(spot.x, spot.z)
		if now.y > top.y + 0.01:
			still = 0
			top = now
		else:
			still += 1
		# Двадцать заходов подряд без прибавки — предел достигнут.
		if still >= 20:
			break
	grid.flush_look()
	_flush_chunks()
	print("Высота скалы", "" if grid.edit_lift else " (прежний предел правки)",
		" — ", "широкая" if feet.size() > 1 else "столб в одну точку",
		": ", used, " мазков камня за ", Time.get_ticks_msec() - t0,
		" мс — поднялась на ", snappedf(top.y - ground.y, 0.1),
		" м над исходной землёй (макушка на ", snappedf(top.y, 0.1),
		" м, верх мира на ", snappedf(ISLAND_TOP + HEADROOM, 0.1), " м)",
		" — дальше не росла" if still >= 20 else " — и ещё растёт")
	_stone_surface_check(Vector3(spot.x, (ground.y + top.y) * 0.5, spot.z),
		maxf(4.5, (top.y - ground.y) * 0.75))


func _rock_bench(args: PackedStringArray) -> void:
	grid.facet_amp = _arg_num(args, "--facet", grid.facet_amp)
	grid.bed_pull = _arg_num(args, "--bed", grid.bed_pull)
	grid.side_pull = _arg_num(args, "--side", grid.side_pull)
	grid.crack_deep = _arg_num(args, "--deep", grid.crack_deep)
	grid.crack_floor = _arg_num(args, "--floor", grid.crack_floor)
	grid.crack_wall = _arg_num(args, "--wall", grid.crack_wall)
	grid.joint_span = _arg_num(args, "--span", grid.joint_span)
	# Семейства заведены при постройке мира, до того как стенд прочёл ключи, —
	# значит, при смене шага их надо завести заново, иначе ключ ничего не сделает.
	grid._build_joints(world_seed)
	grid.crack_thru = _arg_num(args, "--thru", grid.crack_thru)
	grid.seam_deep = _arg_num(args, "--seam", grid.seam_deep)
	grid.stroke_reach = _arg_num(args, "--skirt", grid.stroke_reach)
	stroke_gain = _arg_num(args, "--gain", stroke_gain)
	grid.use_blocks = not "--noblock" in args
	grid.block_round = _arg_num(args, "--round", grid.block_round)
	grid.seam_wide = _arg_num(args, "--seamwide", grid.seam_wide)
	grid.rock_smooth = _arg_num(args, "--smooth", grid.rock_smooth)
	grid.rock_smooth_rounds = _arg_num(args, "--smoothn", grid.rock_smooth_rounds)
	grid.block_faces = int(_arg_num(args, "--faces", float(grid.block_faces)))
	grid.block_tall = _arg_num(args, "--tall", grid.block_tall)
	print("Стенд камня: огранка ", grid.facet_amp, ", тяга пластов ",
		grid.bed_pull, ", тяга поперечных ", grid.side_pull, ", шов трещин ",
		grid.crack_deep, ", дно ", grid.crack_floor, " м, стенка ",
		grid.crack_wall, " м, шов между глыбами ",
		grid.seam_deep, ", вылет мазка ", grid.stroke_reach)
	_stroke_spread_report()
	# МАССИВ БЫВАЕТ КРУПНЕЕ ПРОБНОГО. У пробного 6.5 м, а глыбы 3–3.6 м: по оси
	# их умещается ДВЕ, и всему, что работает на стыках глыб, негде себя
	# показать. Ключ `--big` кладёт массив вдвое шире — такой игрок и построит,
	# если захочет скалу, а не валун.
	var reach: float = 4.5
	if "--big" in args:
		reach = 7.5
		_seed_massif(_test_spot(), 3, 5)
	else:
		_seed_structures()
	# ПРИГЛАЖИВАЕМ ПОЛЕ И ЗДЕСЬ, как в обстановке острова: подбор идёт десятками
	# прогонов, а остров считается минутами против пяти секунд у этого стенда.
	var folded: int = grid.smooth_rock(grid.rock_smooth, grid.rock_smooth_rounds)
	if folded > 0:
		print("Поле камня поправлено в ", folded, " местах")
	_flush_chunks()
	_stone_surface_check(_cliff_focus, reach)
	_rock_cavity_report(reach)


# Массив из колонн: `wide`×`wide` подошв, каждая на `levels` уровней вверх.
# Лепим ровно так, как это делал бы игрок, — той же кистью и теми же мазками.
# =============================================================================
#  СТАРТОВЫЕ СЦЕНЫ
# =============================================================================
#
#  Мир строится всегда одинаково — голое поле, — и до сих пор игрок начинал с
#  чистого листа. Сцена это то, что стоит на поле К НАЧАЛУ ИГРЫ: не другой мир,
#  а другая обстановка в том же мире.
#
#  Заводится сцена одной строкой в `SCENES` и одной веткой в `_seed_scene`.
#  Порядок в списке — это и порядок в игре: первая идёт по умолчанию.
#
#  СТЕНДЫ СЦЕНУ НЕ СТАВЯТ. Все они (`--selftest`, `--rockbench` и прочие) идут
#  своими ветками и получают голое поле, как и раньше: иначе всякое число,
#  замеренное за полгода, пришлось бы перезамерять из-за скал, которых там
#  никогда не было.
const SCENES := [
	{"id": "rocks", "name": "Поле со скалами"},
	{"id": "bare", "name": "Чистое поле"},
]

var scene_id: String = String(SCENES[0]["id"])


# Что стоит на поле к началу игры. Зовётся ТОЛЬКО из игровой ветки запуска.
func _seed_scene() -> void:
	if scene_id == "bare" and not story.active():
		print("Сцена: чистое поле")
		return
	if island_baked:
		print("Сцена: ", _scene_name(), " заготовлен заранее — скалы и рельеф уже в нём")
		return
	var started := Time.get_ticks_msec()
	# СКАЛЫ СЦЕНЫ ЛЕПЯТСЯ ПО ПРЕЖНЕМУ ПРЕДЕЛУ ПРАВКИ и переводятся в поднятый (её
	# слово 14.09.2026 «выше в три раза» — про то, докуда можно дорасти, а не про
	# обстановку острова): иначе скалы, собранные удержанием, выросли бы сами.
	grid.edit_lift = false
	# МАЗКИ ОБСТАНОВКИ ИДУТ ПАЧКОЙ: последствия считаются один раз в конце.
	# Между ними на мир никто не смотрит, а ложатся они друг на друга десятками.
	grid.begin_batch()
	if story.active():
		_scene_story(story.level)
	elif scene_id == "rocks":
		_scene_rocks()
	# ШИПЫ СНИМАЕМ ДО ТОГО, КАК СЧИТАТЬ ПОСЛЕДСТВИЯ: одиночное семя над уровнем
	# даёт не форму, а тонкий клин — см. `solo_spikes`. Её кадр 02.09.2026.
	var spikes: int = grid.solo_spikes(true)
	_after_field_change(grid.solo_fixed)
	grid.end_batch()
	_touch_look()
	grid.lift_edits()
	# ПОЛЕ КАМНЯ ПРИГЛАЖИВАЕТСЯ ПОСЛЕДНИМ, по готовому: до `end_batch` оно ещё
	# досчитывается, а после `_flush_chunks` меши собраны и правка поля в них уже
	# не попадёт. По умолчанию выключено — см. `smooth_rock`.
	var folded: int = grid.smooth_rock(grid.rock_smooth, grid.rock_smooth_rounds)
	var dabbed := Time.get_ticks_msec() - started
	var flushed := Time.get_ticks_msec()
	_flush_chunks()
	flushed = Time.get_ticks_msec() - flushed
	# Считаем ячейки с породой: ноль значил бы, что мазки легли мимо земли, а по
	# кадру это не отличить от «скалы просто мелкие».
	var stony := 0
	# ВЫСОТА — то, ради чего скалы и подняты: лозе нужна отвесная стена. Меряем
	# от земли под скалой, а не от нуля мира: остров и сам неровный, и высота
	# «над уровнем моря» ничего не сказала бы про то, есть ли куда лезть.
	var top: float = -1000.0
	var foot: float = 1000.0
	var steep := 0
	for c in solid:
		if grid.stone_of(c) <= 0.5:
			continue
		stony += 1
		var y: float = grid.seeds[c].y
		top = maxf(top, y)
		foot = minf(foot, y)
		if grid.steepness_of(c) > 0.75:
			steep += 1
	if stony == 0:
		print("Сцена: ", _scene_name(), " — камня нет по замыслу"
			if story.active() and story.level.get("rocks", []).is_empty()
			else " — породы не встало вовсе")
		return
	print("Сцена: снято одиночных семян (тонких клиньев) — ", spikes,
		", осталось ", grid.solo_spikes(false), " — норма ноль; поле камня",
		" поправлено в ", folded, " местах")
	print("Сцена: ", _scene_name(), ", ячеек с породой — ", stony, ", высота скал ",
		snappedf(top - foot, 0.1), " м, отвесных мест ",
		snappedf(100.0 * float(steep) / float(stony), 0.1),
		"% — по ним и лазает лоза; поставлена за ",
		Time.get_ticks_msec() - started, " мс, из них мазки ", dabbed,
		" мс и пересборка мешей ", flushed, " мс")
	# СВЯЗНА ЛИ ПОСТАВЛЕННАЯ ПОРОДА — главное число всей правки 05.09.2026.
	#
	# Её просьба была «крупнее и ВЗАИМОСВЯЗАННЕЕ», и вот тут-то одного счёта
	# ячеек мало: три тысячи ячеек могут лежать одной жилой, а могут — тремя
	# десятками отдельных прыщиков, и по счёту это одно и то же число. Прибор
	# уже есть, тот же, каким судят раскол глыбы: обход по соседям считает
	# ОТДЕЛЬНЫЕ ТЕЛА.
	#
	# ЧИТАТЬ ТАК: тел мало и первое много больше прочих — камень связный, как на
	# её рисунке. Тел десятки и все примерно равны — это россыпь, ради ухода от
	# которой всё и делалось.
	_scene_bodies_report()


# Отдельные тела во ВСЕЙ поставленной породе — не вокруг одной точки, как у
# `_bodies_report`, а по всему острову.
func _scene_bodies_report() -> void:
	var mine: Dictionary = {}
	for j in range(grid.seeds.size()):
		if grid.in_play(j) and grid.stone_of(j) > 0.02 and grid.fill_of(j) > 0.5:
			mine[j] = true
	var seen: Dictionary = {}
	var sizes: Array = []
	for start in mine:
		if seen.has(start):
			continue
		var queue: Array = [start]
		seen[start] = true
		var size := 0
		while not queue.is_empty():
			var j: int = queue.pop_back()
			size += 1
			for s in grid.neighbors_of(j):
				var n := int(s)
				if mine.has(n) and not seen.has(n):
					seen[n] = true
					queue.append(n)
		sizes.append(size)
	sizes.sort()
	sizes.reverse()
	var big: Array = []
	for i in range(mini(5, sizes.size())):
		big.append(sizes[i])
	var whole: int = 0
	for s in sizes:
		whole += int(s)
	print("Сцена: тел в камне — ", sizes.size(), ", крупнейшие ", big,
		"; в самом крупном ", snappedf(100.0 * float(big[0] if not big.is_empty()
			else 0) / maxf(1.0, float(whole)), 0.1),
		"% всей породы — связная жила даёт одно тело на большую часть камня,",
		" россыпь даёт десятки равных")


# =============================================================================
#  СТЕНД ОСТРОВА  (`--scenebench`)
# =============================================================================
#
#  Кнопка «новый остров» перечитывает сцену целиком: мир строится заново, потом
#  на нём ставится обстановка. Её жалоба 2026-09-01 — «генерируется очень
#  долго», и без разбивки по частям чинить тут нечего: непонятно, что дольше —
#  сами семена, достройка мешей или расстановка скал.
#
#  Стенд строит НЕСКОЛЬКО островов подряд на разных зёрнах и печатает по
#  каждому и время, и облик. Разные зёрна нужны не для красоты: она просила
#  РАЗНООБРАЗИЯ, а разнообразие — это разброс между островами, и одним прогоном
#  его не увидеть, как и у лозы.
func _scene_bench(args: PackedStringArray) -> void:
	# НАГРУЗКА ПЕЧАТАЕТСЯ ПЕРВОЙ СТРОКОЙ, как и в самопроверке: стенд меряет
	# СЕКУНДЫ, а секунды на занятой машине врут втрое. Без этой строки нельзя
	# отличить подорожавшую обстановку от чужого процесса рядом.
	var busy: float = _load_factor()
	if busy > LOAD_ALARM:
		print("НАГРУЗКА ", snappedf(busy, 0.01), "× — ВРЕМЕНАМ НИЖЕ НЕ ВЕРИТЬ.",
			" Машина занята чем-то ещё (редактор Godot? запущенная игра?)")
	else:
		print("Нагрузка машины: ", snappedf(busy, 0.01), "× — замерам можно верить")
	var many: int = int(_arg_num(args, "--islands", 3.0))
	var seed0: int = int(_arg_num(args, "--seed", float(WORLD_SEED + 1)))
	# КЛЮЧИ СТЕНДА — СЛОВАРЁМ, И НАКЛАДЫВАЮТСЯ ПЕРЕД КАЖДЫМ ОСТРОВОМ.
	#
	# ГРАБЛЯ 27.09.2026, и она стоила двух прогонов. `_build_world` заводит НОВУЮ
	# сетку, а ключи выставлялись один раз в начале — до второго острова они не
	# доживали, и четыре острова из пяти шли с умолчаниями. Выдало это то же, что
	# и всегда: числа вышли теми же до последней цифры, что и без ключа.
	#
	# Здесь: мягкость среза глыбы кругом кисти, потолок смещения от облика,
	# полуширина шва, как складываются две выемки, и сила самих частей облика —
	# шва, трещин и огранки, чтобы разобрать камень по слагаемым.
	var knobs: Dictionary = {
		"block_clip": _arg_num(args, "--clip", grid.block_clip),
		"seam_wide": _arg_num(args, "--seamwide", grid.seam_wide),
		"seam_deep": _arg_num(args, "--seam", grid.seam_deep),
		"crack_deep": _arg_num(args, "--deep", grid.crack_deep),
		"facet_amp": _arg_num(args, "--facet", grid.facet_amp),
		"rock_smooth": _arg_num(args, "--smooth", grid.rock_smooth),
		"rock_smooth_rounds": _arg_num(args, "--smoothn", grid.rock_smooth_rounds),
	}
	for k in knobs:
		grid.set(k, knobs[k])
	scene_id = "rocks"
	var total := 0
	for n in range(many):
		if n > 0:
			world_seed = seed0 + n * 7919
			for ch in chunk_nodes.keys():
				var gone: Node = chunk_nodes[ch]
				remove_child(gone)
				gone.queue_free()
			chunk_nodes.clear()
			chunk_list.clear()
			_dirty_chunks.clear()
			_build_world()
			# Сетка новая — ключи на неё заново (см. грабли выше).
			for k in knobs:
				grid.set(k, knobs[k])
			await _fill_world()
		var t0 := Time.get_ticks_msec()
		_seed_scene()
		total += Time.get_ticks_msec() - t0
		_relief_report()
		surface_report(surface_check(), "Целостность острова %d" % world_seed)
		drawn_report(drawn_check(), "Нарисованное на острове %d" % world_seed)
		# ОБЛИК НАСТОЯЩИХ СКАЛ, а не пробной глыбы. Стенд камня лепит ком на
		# ровном месте, и нависания у него ровно два ребра — а её кадр с
		# пильчатым краем снят как раз с нависающей скалы. Здесь скалы те же,
		# что в игре, и мерить их надо здесь.
		var high := Vector3.ZERO
		for c in solid:
			if grid.stone_of(c) > 0.5 and grid.seeds[c].y > high.y:
				high = grid.seeds[c]
		if high != Vector3.ZERO:
			_stone_surface_check(high, 5.0)
	@warning_ignore("integer_division")
	print("Стенд острова: ", many, " островов, обстановка в среднем ",
		total / maxi(1, many), " мс — к ней прибавьте семена и достройку выше,",
		" их платит всякий «новый остров»")


# ОБЛИК САМОЙ ЗЕМЛИ, а не скал. Её слова: «пусть будут холмы (не пупырки, а
# логичные холмы), ямы и так далее». Значит, мерить надо не «неровно ли», а
# КРУПНАЯ ли неровность: пупырка от холма отличается размером, а не наличием.
#
# Меряем по видимой земле БЕЗ породы: высоту над средней и то, на скольких
# метрах она набирается. Холм — это подъём, растянутый на метры; пупырка —
# тот же подъём на одной ячейке.
#
# МЕРИМ КАРТУ ВЫСОТ ПО СТОЛБЦАМ, а не все видимые семена подряд. Семена ловят и
# исподнюю сторону острова, и стенки — от них размах в шесть метров выходит
# всегда, есть на острове холмы или нет. Столбец даёт ровно то, о чём речь:
# какая высота у земли в этом месте.
const RELIEF_STEP: float = 0.8    # шаг сетки замера, м

func _relief_report() -> void:
	var h: Dictionary = {}        # (i,j) -> высота земли
	var ys := PackedFloat32Array()
	var edge: float = island_radius - 2.0
	var wide: int = int(edge / RELIEF_STEP)
	for i in range(-wide, wide + 1):
		for j in range(-wide, wide + 1):
			var x: float = float(i) * RELIEF_STEP
			var z: float = float(j) * RELIEF_STEP
			if Vector2(x, z).length() > edge:
				continue
			var at: Vector3 = _ground_at(x, z, ISLAND_BOTTOM)
			if at == Vector3.ZERO:
				continue
			# Камень не земля: холмы мерим по земле, скалы уже сосчитаны выше.
			var c: int = grid.cell_at(at)
			if c >= 0 and grid.stone_of(c) > 0.02:
				continue
			h[Vector2i(i, j)] = at.y
			ys.append(at.y)
	if ys.size() < 16:
		print("Земля: мерить нечего")
		return
	var mid := 0.0
	for y in ys:
		mid += y
	mid /= float(ys.size())
	var sorted := PackedFloat32Array(ys)
	sorted.sort()
	# ХОЛМ И ЯМА — ЭТО ПЛОЩАДЬ, А НЕ ВЫСШАЯ ТОЧКА. Одна кочка поднимет
	# наибольшее и не сделает остров разнообразнее; холм — это заметная доля
	# земли, поднятая над средней.
	var up := 0
	var down := 0
	for y in ys:
		if y > mid + 0.5:
			up += 1
		elif y < mid - 0.5:
			down += 1
	# КРУПНОСТЬ: на скольких метрах земля успевает подняться на полметра.
	# Считаем по соседним столбцам — уклон, а не разброс.
	var runs := PackedFloat32Array()
	for key in h:
		var k: Vector2i = key
		var nb := Vector2i(k.x + 1, k.y)
		if not h.has(nb):
			continue
		var dy: float = absf(float(h[nb]) - float(h[k]))
		if dy < 0.02:
			continue
		runs.append(0.5 * RELIEF_STEP / dy)
	runs.sort()
	@warning_ignore("integer_division")
	print("Земля: столбцов ", ys.size(), ", высота от ", snappedf(sorted[0], 0.01),
		" до ", snappedf(sorted[sorted.size() - 1], 0.01), " м при средней ",
		snappedf(mid, 0.01), "; выше средней на полметра — ",
		snappedf(100.0 * float(up) / float(ys.size()), 0.1), "% земли (холмы),",
		" ниже — ", snappedf(100.0 * float(down) / float(ys.size()), 0.1),
		"% (ямы); на полметра подъёма приходится ",
		snappedf(0.0 if runs.is_empty() else runs[runs.size() / 2], 0.01),
		" м вширь — у холма это метры, у пупырки доли метра")
	# ПОЛОГО, КРУТО И ОБРЫВОМ — по её заданию 02.09.2026 «крупные холмы с
	# пологими склонами... и обрывами». Одной средней крутизны тут мало: пологий
	# склон и обрыв обязаны быть ОБА, и порознь, а средняя между ними покажет
	# ровно то, чего на острове нет.
	#
	# Мерим наклон между соседними столбцами разметки и раскладываем по трём
	# кучам. Обрыв у ЗЕМЛИ — это от 40°: круче она не держится и оплывает.
	var soft := 0
	var mid_steep := 0
	var cliff := 0
	var slopes := 0
	# ОВРАГИ — это не наклон, а ПРОВАЛ ПОСРЕДИ РОВНОГО: столбец заметно ниже
	# обоих своих соседей. Тем и отличается промоина от склона, что склон идёт
	# в одну сторону, а овраг — вниз с обеих.
	var cut := 0
	var cut_deep := 0.0
	for key in h:
		var k: Vector2i = key
		for way in [Vector2i(1, 0), Vector2i(0, 1)]:
			var nb: Vector2i = k + way
			if not h.has(nb):
				continue
			slopes += 1
			var tilt: float = rad_to_deg(atan(absf(float(h[nb]) - float(h[k]))
				/ RELIEF_STEP))
			if tilt < 20.0:
				soft += 1
			elif tilt < 40.0:
				mid_steep += 1
			else:
				cliff += 1
		for way in [Vector2i(1, 0), Vector2i(0, 1)]:
			var a: Vector2i = k - way
			var b: Vector2i = k + way
			if not h.has(a) or not h.has(b):
				continue
			var dip: float = (float(h[a]) + float(h[b])) * 0.5 - float(h[k])
			if dip > 0.30:
				cut += 1
				cut_deep = maxf(cut_deep, dip)
				break
	var all_slopes: float = maxf(1.0, float(slopes))
	print("Склоны острова: полого (до 20°) ",
		snappedf(100.0 * float(soft) / all_slopes, 0.1), "%, круто (20–40°) ",
		snappedf(100.0 * float(mid_steep) / all_slopes, 0.1), "%, обрывом (круче",
		" 40°) ", snappedf(100.0 * float(cliff) / all_slopes, 0.1),
		"% — пологого должно быть большинство, обрывы редкими, но не нулём")
	print("Овраги: столбцов, провалившихся между соседями, — ", cut, " из ",
		h.size(), ", самый глубокий провал ", snappedf(cut_deep, 0.01),
		" м; ноль значил бы, что промоин нет вовсе")


# ПОЛЕ СО СКАЛАМИ. Несколько обнажений разной величины, разнесённых по острову.
#
# ГЛЫБУ ДЕЛАЕТ ОДИН МАЗОК, А НЕ СОТНЯ. С тех пор как камень кладётся
# многогранником, одного мазка широкой кистью хватает на гранёный валун метров в
# шесть. Стенд (`_seed_massif`) лепит колоннами по три повтора на уровень —
# ему нужна заведомо крупная глыба со швами, — но для обстановки это лишние
# сотни мазков и лишние секунды на запуске.
#
# Разнос по острову НЕ СЛУЧАЙНЫЙ ПОЛНОСТЬЮ: скалы ставятся по кругу с разбросом,
# иначе они сходятся в кучу или лезут за край. Середина острова оставлена
# свободной — игроку надо где-то начать.
const SCENE_ROCKS: int = 4        # сколько обнажений
const SCENE_NEAR: float = 4.5     # ближе этого к середине не ставим, м
const SCENE_FAR: float = 9.5      # и дальше этого тоже, м

# ОБСТАНОВКА ТЯНЕТСЯ ЗА РАЗМЕРОМ ОСТРОВА. Числа выше подобраны на обычных 13 м
# радиуса; оставь их в метрах — и на острове вдвое шире вся обстановка сбилась
# бы в середину, а края остались голыми. Здесь они становятся долями.
func _scene_scale() -> float:
	return island_radius / ISLAND_RADIUS
# Насколько высоки обнажения, в уровнях подъёма (уровень — 0.6 ячейки, то есть
# 40 см). Разброс нужен: скалы одной высоты читаются забором.
const SCENE_LOW: int = 2
const SCENE_HIGH: int = 4
# КЛАССИЧЕСКАЯ ПОСТАНОВКА ОСТАЁТСЯ НА ПРЕЖНИХ ЧИСЛАХ, слово в слово: на ней
# стоят все воспроизводимые кадры и записанные числа. Ускорение выше — только
# для новых островов.
const SCENE_RISE_OLD: float = 0.9
const SCENE_LOW_OLD: int = 3
const SCENE_HIGH_OLD: int = 6
# На сколько ячеек поднимается каждый уровень.
#
# БЫЛО 0.9 (60 см), СТАЛО 2.4 (1.6 м) — 2026-09-01, её жалоба «новый остров
# генерируется очень долго». Кисть сцены смотрит на 3.27 м, а шаг был 0.6 м: на
# один свой поперечник ложилось ОДИННАДЦАТЬ мазков подряд. Столб набирался
# честно, но десятикратно поверх самого себя, и вся цена острова уходила туда —
# замер показал, что мазки это 95% времени обстановки.
#
# Больше 1.8 м шагать нельзя: мазки дальше `LUMP_MERGE` лепят РАЗНЫЕ глыбы, и
# столб распался бы на висящие друг над другом камни. 1.6 м — под этим пределом.
const SCENE_RISE: float = 2.4
# Во сколько раз мазок сцены сильнее обычного: ей нужен готовый камень сразу.
const SCENE_FORCE: float = 9.0

# ЗАПАС МАЗКОВ НА ОСТРОВ — ЯВНЫЙ, А НЕ СЛУЧАЙНЫЙ (2026-09-01).
#
# Прежде цену обстановки держала географическая случайность: гряда упиралась в
# край макушки и обрывалась на полпути. Стоило починить поиск земли — и гряды
# пошли во всю длину, а остров стал ставиться семь секунд вместо полутора.
# Замерено: один мазок сцены стоит около 20 мс, и всё время обстановки — это
# он, помноженный на своё число.
#
# Поэтому число мазков ограничено прямо. Разнообразие от этого не страдает: что
# именно поставить в этот запас — по-прежнему решает случай, а вот сколько
# ждать игроку, больше не решает никто.
#
# ПОДНЯТО 14 → 18 (02.09.2026, её просьба «пусть генерация острова будет более
# комплексной»). На четырнадцати мазках гнездо из трёх форм съедало весь запас,
# и второму гнезду не оставалось ничего.
#
# ЦЕНА ЗАМЕРЕНА И ОНА ПРЯМАЯ: один мазок сцены стоит около 70 мс, и обстановка
# растёт ровно на столько за каждый прибавленный. 14 мазков — 1.13 с, 18 — около
# 1.4 с, 22 — 1.6 с. Это то самое число, которым и торгуются «богаче» против
# «быстрее»; прочее в постановке острова не решает почти ничего.
# ЗАПАС МАЗКОВ НА ОБСТАНОВКУ. Поднят с 18 до 64 (05.09.2026): связной массе на
# треть острова столько и нужно — жила в полтора десятка звеньев плюс отростки,
# по три-пять мазков на звено. Прежних восемнадцати хватало ровно на четыре-шесть
# отдельных форм, оттого камень и читался пятнами.
#
# ЦЕНА ЗАМЕРЕНА, А НЕ ПРИКИНУТА: см. «Остров» в README. Мазок камня широкой
# кистью стоит около 26 мс правки плюс сборка мешей, и весь этот расход ложится
# на кнопку «новый остров».
# Запас поднят вместе с числом массивов: на двоих прежних сорока не хватило бы
# и на один полноценный.
const SCENE_DABS: int = 72
# Классическая постановка живёт на прежнем запасе — на нём стоят все её кадры.
const SCENE_DABS_CLASSIC: int = 18
var _scene_dabs: int = 0
# ЗАПАС СВОЙ У КАЖДОЙ ПОСТАНОВКИ, и это не мелочь: классическая обязана остаться
# СЛОВО В СЛОВО прежней (её решение 05.09.2026 — новый камень только на новых
# островах). Подняв общий запас с 18 до 64, я нечаянно изменил и её: на её зерне
# породы стало 3613 ячеек вместо 2290. Теперь запас ставится под каждую.
var _scene_cap: int = SCENE_DABS_CLASSIC

# ЖИЛА: сколько звеньев в главной нитке и сколько отростков от неё.
# СКОЛЬКО СВЯЗНЫХ МАССИВОВ СТАВИТСЯ. Её слово 06.09.2026 — «в два раза больше
# таких массивов»; было по одному на остров.
const VEIN_MASSES: int = 2
const VEIN_LINKS: int = 9
const VEIN_ARMS_LOW: int = 2
const VEIN_ARMS_HIGH: int = 4
const VEIN_ARM_LOW: int = 2
const VEIN_ARM_HIGH: int = 4
# Шаг между звеньями — ПОД расстоянием слияния глыб (1.8 м), иначе жила
# распадётся на цепочку отдельных камней со швом между каждой парой.
const VEIN_STEP_LOW: float = 1.1
const VEIN_STEP_HIGH: float = 1.6
# Насколько жила виляет на каждом шаге, в долях оборота.
const VEIN_TURN: float = 0.55


# ОДНА ЖИЛА ЦЕЛИКОМ: главная нитка плюс отростки от неё.
#
# НАЧАЛО — НА ВОЗВЫШЕНИИ. Скала, начатая в яме, просто засыпает яму, не давая ни
# высоты, ни стены: замерено на острове с 43% ям — 80 ячеек породы и ни одного
# отвесного места. Пробуем три точки и берём самую высокую.
func _scene_one_vein(rng: RandomNumberGenerator, span: float,
		home: float) -> void:
	var root := Vector3.ZERO
	for _try in range(3):
		# Массивы разводим по острову: своя сторона у каждого, чтобы они не
		# слились обратно в один.
		var ang: float = home + rng.randf_range(-0.45, 0.45)
		var far: float = rng.randf_range(SCENE_NEAR * 0.4, SCENE_FAR * 0.8) * span
		var spot: Vector3 = _ground_at(cos(ang) * far, sin(ang) * far)
		if spot != Vector3.ZERO and (root == Vector3.ZERO or spot.y > root.y):
			root = spot
	if root == Vector3.ZERO:
		return
	var dir: float = rng.randf_range(0.0, TAU)
	var spine: Array = _scene_vein(rng, root, dir, VEIN_LINKS, span)
	# ОТРОСТКИ УХОДЯТ ОТ УЖЕ ПОЛОЖЕННОЙ ЖИЛЫ, а не от случайного места: иначе
	# это не отросток, а вторая скала по соседству.
	var arms: int = rng.randi_range(VEIN_ARMS_LOW, VEIN_ARMS_HIGH)
	for a in range(arms):
		if _scene_dabs >= _scene_cap or spine.is_empty():
			break
		var from: Vector3 = spine[rng.randi_range(0, spine.size() - 1)]
		# Вбок, а не вдоль: угол к жиле от сорока градусов и круче, иначе
		# отросток ложится на неё же и не читается отдельным рукавом.
		var away: float = dir + rng.randf_range(0.7, 2.4) \
			* (1.0 if rng.randf() < 0.5 else -1.0)
		_scene_vein(rng, from, away,
			rng.randi_range(VEIN_ARM_LOW, VEIN_ARM_HIGH), span)


# ОДНО ЗВЕНО ЖИЛЫ ЗА ДРУГИМ. Отдаёт точки, по которым прошла, — по ним потом
# пускают отростки.
func _scene_vein(rng: RandomNumberGenerator, from: Vector3, dir: float,
		links: int, span: float) -> Array:
	# ПЕРВЫЙ ПРОХОД — ТОЛЬКО ПУТЬ, БЕЗ ЕДИНОГО МАЗКА.
	#
	# Раньше жила шла и лепила разом, и другого пути не было: высота звена
	# зависела только от него самого. Теперь у жилы есть ПОСАДКА, общая на всю
	# длину, — а её не вычислить, не зная, по какой земле жила пройдёт вся.
	# Проход этот дешёвый: он ищет землю и поворачивает, поля не трогает вовсе.
	var spine: Array = []
	var head: Vector3 = from
	var way: float = dir
	for k in range(links):
		var ground: Vector3 = _ground_at(head.x, head.z)
		if ground == Vector3.ZERO:
			break
		# ЗА КРАЙ ОСТРОВА ЖИЛА НЕ ВЫХОДИТ: там кромка, самое тонкое место мира, и
		# скала на ней обрывается стенкой в воду.
		if Vector2(ground.x, ground.z).length() > SCENE_FAR * span:
			break
		spine.append(ground)
		way += rng.randf_range(-VEIN_TURN, VEIN_TURN)
		var step: float = rng.randf_range(VEIN_STEP_LOW, VEIN_STEP_HIGH)
		head = ground + Vector3(cos(way), 0.0, sin(way)) * step
	# ПОСАДКА ЖИЛЫ — ПРЯМАЯ, ПРОВЕДЁННАЯ ПО ЗЕМЛЕ ПОД ВСЕЙ ЕЁ ДЛИНОЙ.
	#
	# Не средняя высота и не высота начала: жила в двадцать метров запросто
	# пересекает склон холма, и горизонтальная посадка на нём то зарыла бы её,
	# то подвесила. Прямая идёт вместе со склоном, а складки и зерно — то, ради
	# чего всё затевалось, — на прямую не влияют вовсе: они по обе стороны от неё
	# поровну.
	#
	# Наклон берём наименьшими квадратами. Это ровно та же мысль, что у дуги
	# высоты ниже: гребень задаёт ЗАМЫСЕЛ, а не то, что подвернулось под ногой.
	var span_n: int = spine.size()
	var seat_at: float = 0.0
	var seat_by: float = 0.0
	if span_n > 0:
		var mid_k: float = float(span_n - 1) * 0.5
		var mean_y: float = 0.0
		for p in spine:
			mean_y += (p as Vector3).y
		mean_y /= float(span_n)
		var top: float = 0.0
		var bottom: float = 0.0
		for k in range(span_n):
			var off_k: float = float(k) - mid_k
			top += off_k * ((spine[k] as Vector3).y - mean_y)
			bottom += off_k * off_k
		seat_by = 0.0 if bottom < 0.0001 else top / bottom
		seat_at = mean_y - seat_by * mid_k
	# ВТОРОЙ ПРОХОД — МАЗКИ.
	for k in range(span_n):
		if _scene_dabs >= _scene_cap:
			break
		var ground: Vector3 = spine[k]
		# ВЫСОТА ИДЁТ ПЛАВНОЙ ДУГОЙ ВДОЛЬ ЖИЛЫ, а не берётся заново у каждого
		# звена — и это починка её кадра 06.09.2026 («при генерации появляются
		# такие шипы, это недопустимо»).
		#
		# ОТЧЕГО БЫЛИ ШИПЫ. Звенья стоят в полутора метрах друг от друга, а мазок
		# камня — шар радиусом почти в пять. Дай соседним звеньям высоту врозь,
		# случаем, и разойтись они могут на две ступени: тогда шапка одного шара
		# торчит над плечом другого, и на стыке двух шапок выходит не склон, а
		# ребро. Ряд таких рёбер и читается на кадре пилой.
		#
		# Теперь высота — дуга: жила начинается низко, поднимается к середине и
		# опускается к концу, как настоящее обнажение. Соседи от этого разнятся
		# самое большее на ступень, и шапки сходятся склоном, а не ребром.
		# ДУГУ МЕРЯЕМ ПО ПРОЙДЕННОЙ ДЛИНЕ, а не по заказанной: жила часто
		# обрывается раньше срока — упёрлась в кромку или не нашла земли, — и,
		# считая по заказанной, такая жила не доходила до середины дуги вовсе,
		# то есть выходила приземистой без всякой на то причины.
		var along: float = float(k) / maxf(1.0, float(span_n - 1))
		var arc: float = sin(along * PI)            # 0 у концов, 1 в середине
		var up: int = int(round(lerpf(float(SCENE_LOW), float(SCENE_HIGH), arc)))
		# Разброс оставляем, но РОВНО НА СТУПЕНЬ: жила одной высоты читается
		# забором, а на две ступени — снова пилой.
		up = clampi(up + (1 if rng.randf() < 0.3 else 0), SCENE_LOW, SCENE_HIGH)
		_scene_tower(ground, up, SCENE_RISE, Vector3.ZERO,
			seat_at + seat_by * float(k))
		# И ФОРМА ИЗРЕДКА ПОВЕРХ ЗВЕНА: плита, столб или короткая гряда. Кладём не
		# каждому звену, иначе жила становится сплошным столом; а без них она
		# читается одной длинной колбасой, и обломочности в ней нет вовсе.
		# ФОРМЫ СО СВОЕЙ СЛУЧАЙНОЙ ВЫСОТОЙ — ТОЛЬКО НА КОНЦАХ ЖИЛЫ, и это то же
		# лекарство от пилы. Столб и гряда берут высоту сами, врозь от дуги; сядь
		# такая форма посреди жилы — и она вернёт на гребень ровно тот перепад,
		# ради ухода от которого дуга и заведена. На концах, где жила и так сходит
		# на нет, лишняя ступень читается обломком, а не зубцом.
		#
		# ПЛИТА ЖЕ ИДЁТ ГДЕ УГОДНО: она кладётся плоско и гребня не трогает.
		if _scene_dabs < _scene_cap:
			var kind: float = rng.randf()
			var tail: bool = arc < 0.55
			if kind < 0.26:
				_scene_slab(rng, ground)      # плита — самая частая
			elif kind < 0.34 and tail:
				_scene_column(rng, ground)    # столб — обломок помельче
			elif kind < 0.40 and tail:
				_scene_ridge(rng, ground, rng.randf() < 0.3)
	return spine

func _scene_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 31337
	var was_brush := brush
	brush = 3
	# НА ПРЕЖНЕМ ЗЕРНЕ — ПРЕЖНЯЯ ПОСТАНОВКА, слово в слово: на ней стоят все
	# воспроизводимые кадры, и сравнение «до/после» живо, пока эта ветка цела.
	if world_seed == WORLD_SEED:
		_scene_dabs = 0
		_scene_cap = SCENE_DABS_CLASSIC
		_scene_rocks_classic(rng)
		# Плитняк идёт и сюда: он появился по её референсу 02.09.2026, и смотреть
		# она будет прежде всего обычный остров. Классическая четвёрка обнажений
		# при этом цела — плитняк лежит на лугу между ними, а не вместо них.
		_scene_slabs(rng)
		brush = was_brush
		return
	# НОВЫЙ ОСТРОВ СТАВИТСЯ РАЗНООБРАЗНО (решение пользователя 2026-08-31:
	# «4 глыбы и масса земли — не нерушимое правило»). Формы произвольные, но
	# два правила держатся всегда:
	#   1. Скала не появляется в воздухе — всякий столб растёт от найденной
	#      земли вверх, мазок прибавляет к живому полю.
	#   2. В скалах и земле бывают ямы, арки и гроты — их выедает мазок
	#      снятия, тот же, что у руки; решётка держит проём шириной кисти.
	# СПЕРВА ЗЕМЛЯ, ПОТОМ КАМЕНЬ: скалы встают на найденную землю, и лепить её
	# после них значило бы поднимать холмы прямо сквозь скалу.
	_scene_dabs = 0
	_scene_cap = SCENE_DABS
	_scene_relief(rng)
	# КАМЕНЬ — ОДНА СВЯЗНАЯ МАССА С ОТРОСТКАМИ, а не россыпь гнёзд.
	#
	# Её решение 05.09.2026 по рисунку поверх кадра: голубым обведена одна
	# ветвящаяся масса примерно на треть острова, и из трёх предложенных долей
	# (одна масса на треть / две поменьше / масса во полострова) выбрана первая.
	#
	# ЧЕМ ЭТО ОТЛИЧАЕТСЯ ОТ ПРЕЖНЕГО. Прежде ставились ГНЁЗДА — одно-два
	# скопления по две-три формы, разнесённые по кругу. Внутри гнезда формы
	# срастались, между гнёздами лежал чистый луг, и на кадре это читалось
	# отдельными пятнами: связи между ними не было никакой.
	#
	# Теперь камень идёт ЖИЛОЙ: она выходит из одной точки, вьётся по острову и
	# по дороге пускает отростки вбок. Шаг между звеньями держим ПОД РАССТОЯНИЕМ
	# СЛИЯНИЯ (1.8 м) — тем же правилом, по которому собрана гряда (`_scene_ridge`):
	# соседние звенья срастаются в одно тело, и вся жила выходит связной, а не
	# цепочкой глыб со швом между каждой парой.
	#
	# ОТРОСТКИ И ДЕЛАЮТ ЕЁ ВЕТВЯЩЕЙСЯ. Без них жила — просто длинная гряда;
	# на её рисунке же от главной массы отходят рукава, и между ними остаются
	# заливы луга.
	# ДВЕ ЖИЛЫ, А НЕ ОДНА — её слово 06.09.2026: «скала симпатичная, можно
	# сделать в два раза больше таких массивов при генерации». Устройство у
	# каждой прежнее (одна связная масса с отростками), просто их теперь две, и
	# ставятся они в разных концах острова.
	var span: float = _scene_scale()
	var turn: float = rng.randf_range(0.0, TAU)
	for v in range(VEIN_MASSES):
		_scene_one_vein(rng, span, turn + TAU * float(v) / float(VEIN_MASSES)
			+ rng.randf_range(-0.5, 0.5))
	# Ямы в земле — отдельно от скал, на свободных местах.
	for i in range(rng.randi_range(0, 2)):
		var ang: float = rng.randf_range(0.0, TAU)
		var far: float = rng.randf_range(SCENE_NEAR * 0.5, SCENE_FAR * 0.8) * _scene_scale()
		var at: Vector3 = _ground_at(cos(ang) * far, sin(ang) * far)
		if at != Vector3.ZERO:
			_carve(at + Vector3(0, CELL_SPACING, 0), rng.randf_range(1.0, 1.8))
	# Плитняк — последним: он ложится на готовую землю между обнажениями.
	_scene_slabs(rng)
	brush = was_brush


func _scene_name() -> String:
	return "остров «%s»" % String(story.level["name"]) if story.active() else scene_id


func _scene_story(level: Dictionary) -> void:
	var was_brush := brush
	_scene_dabs = 0
	_scene_cap = SCENE_DABS
	if level.has("centre"):
		story.focus = _ground_at(float(level["centre"]["x"]), float(level["centre"]["z"]))
	for hill in level.get("relief", []):
		_scene_story_hill(hill)
	var anchors: Array = []
	for rock in level.get("rocks", []):
		var at: Vector3 = _ground_at(float(rock["x"]), float(rock["z"]))
		var feet: Array = []
		if at != Vector3.ZERO and String(rock.get("kind", "ridge")) == "mesa":
			var dir: float = float(rock.get("turn", 0.0))
			var along := Vector3(cos(dir), 0.0, sin(dir))
			var across := Vector3(-along.z, 0.0, along.x)
			var step: float = float(rock.get("step", 1.4))
			var rows: int = int(rock.get("rows", 2))
			var cols: int = int(rock.get("cols", 2))
			for r in range(rows):
				for c in range(cols):
					var spot: Vector3 = at + along * step * (float(c) - float(cols - 1) * 0.5) \
						+ across * step * (float(r) - float(rows - 1) * 0.5)
					var ground: Vector3 = _ground_at(spot.x, spot.z)
					if ground != Vector3.ZERO:
						feet.append(ground)
		anchors.append([at, feet])
	var rocks: Array = level.get("rocks", [])
	for i in range(rocks.size()):
		var rock: Dictionary = rocks[i]
		brush = int(rock.get("brush", 3))
		var at: Vector3 = anchors[i][0]
		if at == Vector3.ZERO:
			continue
		if story.focus == Vector3.ZERO:
			story.focus = at
		var up: int = int(rock.get("up", SCENE_HIGH))
		if String(rock.get("kind", "ridge")) == "mesa":
			for ground in anchors[i][1]:
				_scene_tower(ground, up, SCENE_RISE, Vector3.ZERO, at.y)
			continue
		var dir: float = float(rock.get("turn", 0.0))
		var along := Vector3(cos(dir), 0.0, sin(dir))
		var step: float = float(rock.get("step", 1.4))
		var head: Vector3 = at
		for k in range(int(rock.get("links", 1))):
			var ground: Vector3 = _ground_at(head.x, head.z)
			if ground == Vector3.ZERO:
				break
			_scene_tower(ground, up, SCENE_RISE, Vector3.ZERO, at.y)
			head = ground + along * step
	brush = was_brush


func _scene_story_hill(hill: Dictionary) -> void:
	var at: Vector3 = _ground_at(float(hill["x"]), float(hill["z"]), ISLAND_BOTTOM)
	if at == Vector3.ZERO:
		return
	var links: int = int(hill.get("links", 3))
	var thin: float = float(hill.get("wide", 4.0)) / pow(float(links), 1.0 / 3.0)
	var part: float = STROKE * (CELL_SPACING * 2.4) / thin \
		* SCENE_HILL_FORCE / float(links) * SCENE_HILL_LONG * float(hill.get("rise", 1.0))
	var way: float = float(hill.get("turn", 0.0))
	var walk: Vector3 = at
	for k in range(links):
		var ground: Vector3 = _ground_at(walk.x, walk.z, ISLAND_BOTTOM)
		if ground == Vector3.ZERO:
			break
		if bool(hill.get("up", true)):
			_stroke(ground - Vector3(0, thin * 0.35, 0), thin, part, "ground", 0.0)
		else:
			_stroke(ground + Vector3(0, thin * 0.62, 0), thin, -part, "", 0.0)
		walk = ground + Vector3(cos(way), 0.0, sin(way)) * (thin * 0.6)


# ХОЛМЫ И ЯМЫ В САМОЙ ЗЕМЛЕ (её слова 2026-09-01: «поиграйся не только с
# камнями, но и с землёй; пусть будут холмы — не пупырки, а логичные холмы, —
# ямы и так далее»).
#
# ХОЛМ ОТ ПУПЫРКИ ОТЛИЧАЕТ ШИРИНА, А НЕ ВЫСОТА. Игровая кисть широка на 3.27 м,
# и сколько ею ни води, выходит бугор в кисть шириной. Поэтому холм кладётся
# ОДНИМ мазком заведомо большего радиуса — 4.5…7 м, вдвое шире самой широкой
# кисти и в половину острова. Сила при этом убавляется обратно радиусу, тем же
# правилом, что у руки (`_stroke_amount`): иначе широкий мазок упирается в
# предел правок и холм угловатеет.
#
# ЯМА — ТОТ ЖЕ МАЗОК СО ЗНАКОМ МИНУС, и она тоже обязана быть широкой: узкая
# яма в земле — это колодец, а решётка при ячейке 0.67 м держит только пологое.
const SCENE_HILLS_LOW: int = 2    # сколько неровностей кладём, от и до
const SCENE_HILLS_HIGH: int = 4
# ШИРЕ И ПЛАВНЕЕ (её слово 06.09.2026: «все генерируемые массивы земли должны
# быть более крупными и плавными»). Было 3.5–5.5 м.
const SCENE_HILL_NEAR: float = 5.0   # полуширина холма, м
const SCENE_HILL_FAR: float = 8.0
const SCENE_HILL_FORCE: float = 24.0 # во сколько раз сильнее обычного мазка
const SCENE_HILL_UP: float = 0.70    # доля холмов; остальное — ямы
# ИЗ СКОЛЬКИХ МАЗКОВ СОБРАН ОДИН ХОЛМ. Один — это купол, «прыщик» (её слово
# 06.09.2026); три-пять вдоль линии — вытянутая гряда с направлением.
const SCENE_HILL_LINKS_LOW: int = 3
const SCENE_HILL_LINKS_HIGH: int = 5
# Насколько прибавить силу, раз она делится между звеньями: без прибавки гряда
# из пяти мазков выходит впятеро ниже прежнего холма и не читается вовсе.
const SCENE_HILL_LONG: float = 2.2

func _scene_relief(rng: RandomNumberGenerator) -> void:
	var many: int = rng.randi_range(SCENE_HILLS_LOW, SCENE_HILLS_HIGH)
	for i in range(many):
		var ang: float = rng.randf_range(0.0, TAU)
		var far: float = rng.randf_range(1.5, maxf(2.5, island_radius - 5.0))
		var at: Vector3 = _ground_at(cos(ang) * far, sin(ang) * far, ISLAND_BOTTOM)
		if at == Vector3.ZERO:
			continue
		var wide: float = rng.randf_range(SCENE_HILL_NEAR, SCENE_HILL_FAR)
		# Сила обратна ширине — то же правило, что у руки.
		# СЕРЕДИНА МАЗКА ЛЕЖИТ ВЫШЕ ЗЕМЛИ — И У ХОЛМА, И У ЯМЫ. Мазок правит поле
		# в шаре своего радиуса, а радиус тут 4…7 м: посади середину на землю —
		# и яма выйдет в полострова глубиной, а холм наполовину уйдёт внутрь.
		# Подняв середину, мы оставляем земле только НИЖНИЙ КРАЙ шара, и глубина
		# ямы получается той, на сколько он в неё вошёл.
		#
		# ХОЛМЫ ИДУТ ВНЕ ЗАПАСА НА СКАЛЫ: иначе на одном острове они съедали его
		# целиком, и остров выходил без камня вовсе (замер: 80 ячеек породы).
		# ХОЛМ ВЫТЯНУТ, А НЕ КРУГЛ — её правило 06.09.2026: «земля не должна
		# генерироваться такими прыщиками» (кадр с круглыми шапками на лугу).
		#
		# ПРЫЩИК — ЭТО НЕ НАСТРОЙКА, А ПОСТРОЕНИЕ. Мазок правит поле в ШАРЕ:
		# вдави шар в землю — и получишь купол, ровно то, что на её кадре. Ни
		# ширина, ни сила тут не помогут: круглым он останется при любых числах,
		# а шире станет — станет круглее и заметнее.
		#
		# Лечится единственным: класть не один мазок, а НЕСКОЛЬКО ВДОЛЬ ЛИНИИ.
		# Тогда выходит вытянутая гряда, у которой есть направление, — а
		# направление и отличает форму рельефа от шапки. Тем же приёмом собрана
		# каменная жила, и по той же причине.
		var raise_hill: bool = rng.randf() < SCENE_HILL_UP

		var steps: int = rng.randi_range(SCENE_HILL_LINKS_LOW, SCENE_HILL_LINKS_HIGH)
		# ЗВЕНО УЖЕ ЦЕЛОГО ХОЛМА — И ЭТО НЕ ЭКОНОМИЯ ФОРМЫ, А ЦЕНА.
		#
		# ГРАБЛИ, ЗАМЕРЕННЫЕ СРАЗУ: сперва я разложил холм на пять мазков ПРЕЖНЕЙ
		# ширины — и обстановка острова подорожала с 2.5 до 16 секунд. Цена мазка
		# растёт почти как КУБ радиуса, а мазки эти самые широкие в игре.
		#
		# Делим радиус на корень кубический из числа звеньев: пять узких мазков
		# стоят тогда примерно столько же, сколько стоил один широкий, а гряда
		# выходит той же длины. Ширина холма поперёк от этого убывает — но именно
		# она и делала его круглым.
		var thin: float = wide / pow(float(steps), 1.0 / 3.0)
		var way: float = rng.randf_range(0.0, TAU)
		var walk: Vector3 = at
		for k in range(steps):
			var ground: Vector3 = _ground_at(walk.x, walk.z, ISLAND_BOTTOM)
			if ground == Vector3.ZERO:
				break
			# Сила обратна ширине — то же правило, что у руки.
			var part: float = STROKE * (CELL_SPACING * 2.4) / thin \
				* SCENE_HILL_FORCE / float(steps) * SCENE_HILL_LONG
			if raise_hill:
				# СЕРЕДИНА ХОЛМА ЛЕЖИТ ПОД ЗЕМЛЁЙ, А НЕ НАД НЕЙ — её кадр
				# 06.09.2026: «при генерации земля не должна нависать так».
				#
				# ОТЧЕГО БЫЛО НАВИСАНИЕ. Мазок прибавляет поле в ШАРЕ. Посади шар
				# серединой ВЫШЕ земли — и наружу выйдет его широкий пояс: сверху
				# он висит над склоном, снизу под ним пусто. Это и был тот гриб
				# на её кадре. Числами такое не лечится: при любой ширине и силе
				# у поднятого шара есть пояс, и он всегда нависает.
				#
				# Опустив середину ПОД землю, мы оставляем наружу только ВЕРХНЮЮ
				# ШАПКУ — а шапка выпукла со всех сторон и нависать не умеет по
				# построению. Заодно холм выходит площе и шире, чего и просили:
				# «более крупными и плавными».
				_stroke(ground - Vector3(0, thin * 0.35, 0), thin, part,
					"ground", 0.0)
			else:
				# У ЯМЫ ВСЁ НАОБОРОТ: середина над землёй, и внутрь режет только
				# нижняя шапка. Там нависанию тоже взяться неоткуда.
				_stroke(ground + Vector3(0, thin * 0.62, 0), thin, -part, "", 0.0)
			# Шаг МЕНЬШЕ ширины мазка — иначе вместо гряды выйдет цепочка тех же
			# прыщиков, только в ряд.
			way += rng.randf_range(-0.6, 0.6)
			walk = ground + Vector3(cos(way), 0.0, sin(way)) * (thin * 0.6)


# Одиночное обнажение: кучка столбов, как в классической постановке.
func _scene_column(rng: RandomNumberGenerator, at: Vector3) -> void:
	var dabs: int = rng.randi_range(1, 3)
	for k in range(dabs):
		# СТОЛБЫ ОДНОГО ОБНАЖЕНИЯ ДОЛЖНЫ СЛИВАТЬСЯ. Разброс ±1.6 м разводил два
		# столба на 3.2 м — вдвое дальше расстояния слияния, — и внутри одной
		# скалы вырастал шов. Швы нужны между РАЗНЫМИ обнажениями, а не внутри
		# одного: см. кадр про пильчатый край.
		var off := Vector3(rng.randf_range(-0.8, 0.8), 0.0,
			rng.randf_range(-0.8, 0.8))
		_scene_tower(at + off, rng.randi_range(SCENE_LOW, SCENE_HIGH))


# ПЛИТА: наклонный клин, а не купол (решение пользователя 2026-09-02 по её
# референсам — «скалы не должны быть шаровидными; придавай им форму, близкую к
# референсам»).
#
# На её снимках у камня две черты, которых у нас не было ни одной: он СЛОИСТ
# (плиты стоят наклонно, параллельными плоскостями) и он ОБЛОМОЧЕН (крупный
# кусок, рядом с ним мельче). Купол не даёт ни того, ни другого: мазок кладёт
# округлое пятно, и столб из таких пятен всегда выходит пупыркой.
#
# Плиту строим двумя приёмами разом:
#   1. КАЖДЫЙ ЯРУС СДВИНУТ ВБОК (`lean`) — столб не стоит отвесно, а валится в
#      одну сторону. С одной стороны выходит нависающий склон, с другой отвес:
#      это и читается наклонной плитой, а не шаром.
#   2. ВЫСОТА УБЫВАЕТ ВДОЛЬ ХОДА — от высокого края к низкому. Ровная высота
#      даёт хребет-колбасу; убывающая — клин, у которого есть верх и подошва.
func _scene_slab(rng: RandomNumberGenerator, at: Vector3) -> void:
	var links: int = rng.randi_range(3, 4)
	var dir: float = rng.randf_range(0.0, TAU)
	var way := Vector3(cos(dir), 0.0, sin(dir))
	# Валится плита ПОПЕРЁК своего хода: тогда наклон один на всю плиту, а не
	# разный у каждого столба, и плоскости выходят параллельными.
	var lean: Vector3 = Vector3(-way.z, 0.0, way.x) \
		* (CELL_SPACING * rng.randf_range(0.25, 0.5))
	var tall: int = rng.randi_range(SCENE_LOW + 1, SCENE_HIGH)
	var head: Vector3 = at
	for k in range(links):
		var ground: Vector3 = _ground_at(head.x, head.z)
		if ground == Vector3.ZERO:
			break
		# ПОСАДКА У ПЛИТЫ — ТОЧКА, С КОТОРОЙ ОНА НАЧАЛАСЬ. Плита это плоскость:
		# её верх обязан идти ровным клином, а не повторять складки земли под
		# собой — иначе от плоскости не остаётся ничего, кроме имени.
		_scene_tower(ground, maxi(1, tall - k), SCENE_RISE, lean, at.y)
		head = ground + way * rng.randf_range(1.15, 1.6)


# ГРЯДА: цепочка столбов, идущая ломаной с инерцией, — крупный скальный массив
# произвольной формы. С аркой или гротом: в готовое тело бьёт мазок снятия —
# насквозь понизу выходит арка, вбок на средней высоте — грот.
func _scene_ridge(rng: RandomNumberGenerator, at: Vector3, hollow: bool) -> void:
	var links: int = rng.randi_range(2, 3)
	var dir: float = rng.randf_range(0.0, TAU)
	var head: Vector3 = at
	var spine: Array = []
	for k in range(links):
		var ground: Vector3 = _ground_at(head.x, head.z)
		if ground == Vector3.ZERO:
			break
		spine.append(ground)
		# Посадка у гряды — тоже её начало: три её звена стоят вплотную и должны
		# сойтись одним телом, а не тремя шапками вразнобой.
		_scene_tower(ground, rng.randi_range(SCENE_LOW, SCENE_HIGH),
			SCENE_RISE, Vector3.ZERO, at.y)
		dir += rng.randf_range(-0.7, 0.7)
		# ШАГ ГРЯДЫ ДЕРЖИМ ПОД РАССТОЯНИЕМ СЛИЯНИЯ (1.8 м), и это её кадр 2:
		# «слишком заострённый и пильчатый край нависающего камня».
		#
		# Замер на настоящих скалах: 79 резких рёбер из 116 сидят НА ШВАХ между
		# глыбами, а под нависанием резких вчетверо больше, чем на кровле
		# (13.6% против 5.6%). Шов между глыбами вогнут по своей природе — на
		# кровле он читается складкой, а под нависающим краем свет туда не
		# доходит вовсе, и складка становится чёрным зубцом.
		#
		# Прежний шаг 1.8…2.6 м перешагивал расстояние слияния, и гряда выходила
		# ЦЕПОЧКОЙ ОТДЕЛЬНЫХ ГЛЫБ со швом между каждой парой. Теперь она одно
		# тело, и швов в ней нет вовсе.
		head = ground + Vector3(cos(dir), 0.0, sin(dir)) * rng.randf_range(1.15, 1.7)
	if not hollow or spine.size() < 2:
		return
	@warning_ignore("integer_division")
	var mid: Vector3 = spine[spine.size() / 2]
	if rng.randf() < 0.5:
		# АРКА: проём выедается насквозь у подножия, двумя ударами в одно
		# место, — камень над ним остаётся висеть сводом. Это не «скала в
		# воздухе»: свод держится телом гряды по обе стороны.
		var spot: Vector3 = mid + Vector3(0, CELL_SPACING * 1.2, 0)
		_carve(spot, 2.2)
		_carve(spot, 2.2)
	else:
		# ГРОТ: ниша в боку, не насквозь — один удар послабее, смещённый от
		# оси гряды.
		var side := Vector3(cos(dir + PI * 0.5), 0.0, sin(dir + PI * 0.5))
		_carve(mid + side * 1.4 + Vector3(0, CELL_SPACING * 1.6, 0), 1.5)


# ПЛИТНЯК — НИЗКИЕ ГЛЫБЫ, ВЫШЕДШИЕ ИЗ ДЁРНА КУЧКАМИ. Её референс 02.09.2026
# (альпийский луг): «кластерами скал». На снимке это главное, что есть на самом
# лугу: светлые плиты лежат тесными гнёздами, между гнёздами чистая трава, и
# каждая плита сидит в дёрне наполовину.
#
# ЭТО НЕ ТЕ РАЗБРОСАННЫЕ КАМНИ, ЧТО УБРАНЫ 31.08, и путать их нельзя. Те были
# ОТДЕЛЬНЫМИ ТЕЛАМИ (`Rocks.gd`), лежали вокруг массива поодиночке и читались
# мусором рядом с ним — решение «убрать вообще» остаётся в силе. Эти же — сама
# порода, вышедшая на поверхность: тот же мазок камня, что у скал, только
# середина его сидит НИЖЕ земли, и наружу выходит одна макушка.
const SLAB_NESTS_LOW: int = 3      # кучек на обычном острове
const SLAB_NESTS_HIGH: int = 5
const SLAB_DABS: int = 22          # общий запас мазков на весь плитняк
# Ниже этой высоты земли плитняк не ищет. Не ноль: луг у нового рельефа местами
# уходит под ноль, и с обычной отсечкой (−0.8) половина острова была бы для него
# закрыта.
const SLAB_FLOOR: float = -2.2

func _scene_slabs(rng: RandomNumberGenerator) -> void:
	var was_brush := brush
	var left: int = SLAB_DABS
	var nests: int = rng.randi_range(SLAB_NESTS_LOW, SLAB_NESTS_HIGH)
	for n in range(nests):
		if left <= 0:
			break
		var ang: float = rng.randf_range(0.0, TAU)
		# По всему лугу, а не кольцом: плитняк не обстановка вокруг середины, он
		# и есть луг. Только у самой кромки не ставим — там обрыв острова.
		var far: float = rng.randf_range(0.25, 0.88) * island_radius
		var home: Vector3 = _ground_at(cos(ang) * far, sin(ang) * far, SLAB_FLOOR)
		if home == Vector3.ZERO:
			continue
		var many: int = rng.randi_range(3, 6)
		for k in range(many):
			if left <= 0:
				break
			# ТЕСНО: врозь это уже не кучка, а те самые одиночные камни. Разброс
			# внутри кучки тянется за размером острова вместе со всем прочим.
			var side: float = rng.randf_range(0.0, TAU)
			var step: float = rng.randf_range(0.0, 1.9) * _scene_scale()
			var spot: Vector3 = _ground_at(home.x + cos(side) * step,
				home.z + sin(side) * step, SLAB_FLOOR)
			if spot == Vector3.ZERO:
				continue
			# Крупная глыба в кучке ОДНА, прочие мельче: ровные читаются кладкой,
			# а не обнажением. То же правило, что у больших обнажений.
			#
			# КИСТЬ ПОДНЯТА НА ШАГ (её кадр 02.09.2026: «множество угловатых
			# артефактов»). Самая узкая кисть даёт радиус 0.77 м — это ОДНА ячейка
			# решётки с четвертью, и глыба из неё выходит не глыбой, а пучком
			# спиц: сглаживать нечем, у тела всего несколько тетраэдров. Теперь
			# 1.6 и 2.9 м — три и четыре ячейки, и форма читается камнем.
			brush = 2 if k == 0 else 1
			var wide: float = _brush_radius()
			var mass: float = _stroke_amount() * SCENE_FORCE
			# СЕРЕДИНА МАЗКА ПОД ЗЕМЛЁЙ — в этом вся разница между глыбой в дёрне
			# и шаром, положенным на траву. Наружу выходит примерно четверть
			# метра у мелкой и до полуметра у крупной.
			var sink: float = wide * rng.randf_range(0.55, 0.80)
			left -= 1
			_stroke(spot - Vector3(0, sink, 0), wide, mass, "cliff",
				_stone_push(mass, "cliff"))
	brush = was_brush


# Столб камня от земли вверх — только от найденной земли: скала не появляется
# в воздухе по построению.
func _scene_tower(at: Vector3, up: int, rise: float = SCENE_RISE,
		lean: Vector3 = Vector3.ZERO, seat: float = INF) -> void:
	# СТУПЕНИ СЧИТАЮТСЯ ОТ ПОСАДКИ, А НЕ ОТ ЗЕМЛИ ПОД НОГОЙ, — и это починка
	# её правила «шипы недопустимы» (07.09.2026).
	#
	# ОТЧЕГО БЕДА. Столб растёт ОТ найденной земли вверх на `up` ступеней, и
	# высота гребня выходит «земля плюс ступени». Пока земля под обнажением была
	# гладкой, ровных ступеней хватало, чтобы гребень шёл ровно. Стоило положить
	# на землю мелкий рисунок — и всякая складка под ногой поехала прямо в
	# гребень: соседние столбы стоят в полутора метрах, а мазок камня шар почти в
	# пять, и лишние двадцать сантиметров под одним из них выворачивают стык двух
	# шапок ребром. ЗАМЕРЕНО: со складками шипов 73 на шести островах против 32.
	#
	# ПОСАДКА — та высота, ОТ КОТОРОЙ обнажение задумано: у жилы это прямая,
	# проведённая по земле под всей её длиной, у плиты и гряды — точка, с которой
	# они начались. Зная её, столб сам добирает или сбрасывает ступени, и гребень
	# идёт задуманной линией, какой бы ни была земля под ним.
	#
	# ОДНОЙ СТУПЕНИ ВНИЗ НЕ ОТДАЁМ (`maxi(1, …)`): столб, у которого их не
	# осталось, — это уже не скала, а шапка вровень с землёй, и рим у неё
	# бритвенный. Пусть лучше торчит выше задуманного.
	if seat < INF:
		up = maxi(1, up + int(round((seat - at.y) / (CELL_SPACING * rise))))
	var head: Vector3 = at
	for level in range(up + 1):
		if _scene_dabs >= _scene_cap:
			return
		var cell: int = grid.cell_at(head + lean
			+ Vector3(0, CELL_SPACING * rise, 0))
		if cell < 0 or not grid.in_play(cell):
			break
		head = grid.seeds[cell]
		var mass: float = _stroke_amount() * SCENE_FORCE
		_scene_dabs += 1
		_stroke(head, _brush_radius(), mass, "cliff",
			_stone_push(mass, "cliff"))


# Мазок снятия — тот же, каким копает рука. Снятие ничего не красит.
func _carve(at: Vector3, force: float) -> void:
	_stroke(at, _brush_radius(), -_stroke_amount() * SCENE_FORCE * force, "", 0.0)


# Классическая постановка: четыре обнажения по кругу. Не трогать — на ней
# стоят все записанные кадры и строка сцены в отчётах.
func _scene_rocks_classic(rng: RandomNumberGenerator) -> void:
	var turn: float = rng.randf_range(0.0, TAU)
	for i in range(SCENE_ROCKS):
		# По кругу с разбросом: доля оборота своя у каждого, плюс качание.
		var ang: float = turn + TAU * float(i) / float(SCENE_ROCKS) \
			+ rng.randf_range(-0.5, 0.5)
		var far: float = rng.randf_range(SCENE_NEAR, SCENE_FAR) * _scene_scale()
		var at: Vector3 = _ground_at(cos(ang) * far, sin(ang) * far)
		if at == Vector3.ZERO:
			continue
		var dabs: int = rng.randi_range(1, 3)
		for k in range(dabs):
			var off := Vector3(rng.randf_range(-1.6, 1.6), 0.0,
				rng.randf_range(-1.6, 1.6))
			_scene_tower(at + off, rng.randi_range(SCENE_LOW_OLD, SCENE_HIGH_OLD),
				SCENE_RISE_OLD)


# Точка на видимой земле над заданным местом. Ноль значит «там земли нет».
#
# ИЩЕМ В СТОЛБЦЕ, А НЕ ПО ВСЕМУ ОСТРОВУ (2026-09-01, её кадр «новый остров
# генерируется очень долго»).
#
# Прежде эта строка перебирала ВСЕ семена мира — их пятьдесят две тысячи, — и
# делала это на каждое звено гряды, на каждый столб и на каждую яму. Полсотни
# вызовов на остров, и каждый обходит весь мир.
#
# Сетка и так умеет искать рядом (`seeds_near` идёт по пространственной
# разбивке). Спускаемся по столбцу сверху вниз шагами в ячейку и берём первое
# же поверхностное семя — это заодно ВЕРНЕЕ прежнего: прежний брал ближайшее по
# горизонтали и мог сесть на дно ямы вместо её кромки.
#
# ИЩЕМ ВЕРХНЮЮ ЗАПОЛНЕННУЮ ЯЧЕЙКУ, А НЕ «ПОЧТИ РОВНО ПОЛОВИНУ». Прежнее условие
# «заполнение отличается от половины не больше чем на 0.08» — это узкая щёлка, и
# в столбце такого семени может не оказаться вовсе: семена разбросаны, уровень
# 0.5 проходит между ними. По всему острову оно всегда находилось, а в столбце —
# нет, и остров тогда выходил БЕЗ СКАЛ ВООБЩЕ. Верхняя заполненная ячейка есть
# в каждом столбце, где есть земля.
func _ground_at(x: float, z: float, floor_y: float = -0.8, top_y: float = INF) -> Vector3:
	# `floor_y` — НИЖЕ ЭТОГО ЗЕМЛЮ НЕ БЕРЁМ, и у двух дел оно разное.
	#
	# СКАЛЫ стоят на макушке острова: floor_y = 0. Так было всегда, и это не
	# случайность — остров идёт от −3.5 до +2.5, выше нуля у него одна макушка, а
	# скала у самой кромки читается вылезшей из-под воды. Замер: сними отсечку —
	# и обстановка дорожает вчетверо (1.0 с против 4.6 с), потому что гряды
	# перестают упираться в край и растут во всю длину.
	#
	# ХОЛМЫ И ЯМЫ, наоборот, идут по ВСЕМУ острову: им скатов бояться нечего, а
	# на одной макушке они выходят кучей в середине.
	var step: float = CELL_SPACING
	# `top_y` — ВЫШЕ ЭТОГО НЕ ИЩЕМ: мерке открытости места (`shut_at` у растений)
	# земля нужна в паре метров от точки, и спуск с самого верха мира стоил бы
	# вчетверо дороже.
	var y: float = minf(ISLAND_TOP + HEADROOM, top_y)
	while y > ISLAND_BOTTOM - step:
		var best := INF
		var at := Vector3.ZERO
		for i in grid.seeds_near(Vector3(x, y, z), step * 1.2):
			if not grid.in_play(i) or grid.fill_of(i) < 0.5:
				continue
			var p: Vector3 = grid.seeds[i]
			if p.y < floor_y:
				continue
			var d: float = Vector2(p.x - x, p.z - z).length_squared()
			if d < best:
				best = d
				at = p
		if at != Vector3.ZERO:
			return at
		y -= step
	# НЕ НАШЛИ ВЫШЕ ПОРОГА — ИЩЕМ БЕЗ НЕГО. Порог это предпочтение, а не запрет:
	# скалам лучше стоять на макушке, но если холмы и ямы срезали её в этом
	# месте, лучше поставить скалу ниже, чем не поставить вовсе. Замер поймал
	# ровно это: остров с большими ямами выходил с 80 ячейками породы и без
	# единого отвесного места. Цену держит запас мазков (`SCENE_DABS`), а не
	# география.
	if floor_y > ISLAND_BOTTOM:
		return _ground_at(x, z, ISLAND_BOTTOM, top_y)
	return Vector3.ZERO


func _seed_massif(at: Vector3, wide: int, levels: int) -> void:
	var was_brush := brush
	brush = 3
	# ПОДОШВЫ РАЗНОСИМ ПО-НАСТОЯЩЕМУ. При тесном шаге все мазки сливаются в одну
	# глыбу — и правильно делают, — но тогда стенду нечего показать по швам
	# между глыбами. Здесь шаг заведомо больше расстояния слияния.
	var pitch: float = CELL_SPACING * 3.6
	for ix in range(wide):
		for iz in range(wide):
			var foot: Vector3 = at + Vector3(
				(float(ix) - float(wide - 1) * 0.5) * pitch, 0.0,
				(float(iz) - float(wide - 1) * 0.5) * pitch)
			var head: Vector3 = foot
			for level in range(levels):
				var up: int = grid.cell_at(head + Vector3(0, CELL_SPACING * 0.6, 0))
				if up < 0 or not grid.in_play(up):
					break
				head = grid.seeds[up]
				for _again in range(3):
					_stroke(head, _brush_radius(), _stroke_amount(), "cliff",
						_stone_push(_stroke_amount(), "cliff"))
	_cliff_focus = at + Vector3(0, CELL_SPACING * 1.8, 0)
	brush = was_brush


# ДОКУДА НА САМОМ ДЕЛЕ ДОТЯГИВАЕТСЯ ОДИН МАЗОК.
#
# Жалоба с кадра — «мазок выходит за свои границы» — до сих пор ничем не
# мерилась. Меряем прямо: кладём один мазок на нетронутое место и смотрим, на
# каком расстоянии от середины прибавка поля падает до сотой доли от своей
# наибольшей. Это и есть настоящий край мазка, в отличие от радиуса кисти,
# который лишь говорит, докуда кисть смотрит.
#
# ВАЖНО, ЧТО МЕРИМ ПОСЛЕ РАСТУШЁВКИ. Мазок не только кладёт массу, но и
# растушёвывает её в кольцо соседей, а кольцо лежит уже ЗА краем кисти. Мерка,
# считающая один профиль, этого не увидит.
func _stroke_spread_report() -> void:
	var at: Vector3 = _test_spot()
	var was_brush := brush
	brush = 3
	var r: float = _brush_radius()
	var near: Array = grid.seeds_near(at, r * 2.2)
	var before: Dictionary = {}
	for c in near:
		before[c] = grid.fill_of(c)
	_dab(at, _stroke_amount(), "ground")
	var top := 0.0
	for c in near:
		top = maxf(top, absf(grid.fill_of(c) - float(before[c])))
	var far := 0.0
	for c in near:
		if absf(grid.fill_of(c) - float(before[c])) > top * 0.01:
			far = maxf(far, grid.seeds[c].distance_to(at))
	_undo()
	_flush_chunks()
	print("Вылет мазка: кисть смотрит на ", snappedf(r, 0.01),
		" м, а масса доходит до ", snappedf(far, 0.01), " м — это ",
		snappedf(far / maxf(r, 0.01), 0.01),
		" радиуса; наибольшая прибавка поля ", snappedf(top, 0.01))

	# И ОТДЕЛЬНО — ДОКУДА ДОХОДИТ КРАСКА КАМНЯ. Она кладётся тем же мазком, но
	# живёт своей жизнью: цвет берёт сырую долю породы, а складки, трещины и швы
	# — разглаженную по соседям, и та расходится ЗАМЕТНО ШИРЕ. Если камнем
	# мажется место, куда не наводили, спрашивать надо здесь, а не с профиля.
	var stone_far := 0.0
	var soft_far := 0.0
	_dab(at, _stroke_amount(), "cliff")
	for c in near:
		var d: float = grid.seeds[c].distance_to(at)
		if grid.stone_of(c) > 0.02:
			stone_far = maxf(stone_far, d)
		if grid.stone_soft[c] > 0.02:
			soft_far = maxf(soft_far, d)
	_undo()
	_flush_chunks()
	brush = was_brush
	print("Вылет краски камня: сырая доходит до ", snappedf(stone_far, 0.01),
		" м (", snappedf(stone_far / maxf(r, 0.01), 0.01),
		" радиуса), разглаженная — до ", snappedf(soft_far, 0.01), " м (",
		snappedf(soft_far / maxf(r, 0.01), 0.01),
		" радиуса) — по разглаженной работают складки, трещины и швы")


func _arg_num(args: PackedStringArray, key: String, fallback: float) -> float:
	for a in args:
		if a.begins_with(key + "="):
			var tail: String = a.substr(key.length() + 1)
			if tail.is_valid_float():
				return tail.to_float()
	return fallback


# То же для слова, а не числа: `--scene=rocks`. Незнакомое имя не молчит —
# иначе опечатка в ключе тихо давала бы сцену по умолчанию.
func _arg_word(args: PackedStringArray, key: String, fallback: String) -> String:
	for a in args:
		if a.begins_with(key + "="):
			var tail: String = a.substr(key.length() + 1)
			for s in SCENES:
				if String(s["id"]) == tail:
					return tail
			print("Сцены «", tail, "» нет; беру ", fallback)
			return fallback
	return fallback


# НАСКОЛЬКО ГЛУБОКИ ШВЫ — глазами той величины, которой их видит ПОКРАСКА.
#
# Форма и краска судят швы порознь, и одного без другого мало. Шейдер темнит
# стык и пускает в него зелень по «впадине», а пороги у него 0.12…0.36. Пока
# впадина на камне ниже, швов на кадре не будет, сколько бы их ни было в форме:
# они останутся серой ложбиной на сером теле.
func _rock_cavity_report(reach: float) -> void:
	var vals := PackedFloat32Array()
	var turf := PackedFloat32Array()
	for c in grid.seeds_near(_cliff_focus, reach):
		if grid.surface_gap(grid.seeds[c]) < 0.0:
			continue
		if grid.stone_of(c) > 0.5:
			vals.append(grid.cavity_of(c))
		else:
			turf.append(grid.cavity_of(c))
	if vals.is_empty():
		print("Впадина на камне: мерить нечего")
		return
	vals.sort()
	@warning_ignore("integer_division")
	print("Впадина на камне: мест ", vals.size(), ", середина ",
		snappedf(vals[vals.size() / 2], 0.001), ", девять из десяти до ",
		snappedf(vals[int(vals.size() * 0.9)], 0.001), ", наибольшая ",
		snappedf(vals[vals.size() - 1], 0.001),
		" — покраска ждёт 0.12…0.36, ниже швов на кадре не увидеть")
	_turf_cavity_report(turf)
	_crack_depth_report(reach)


# ТА ЖЕ ВПАДИНА, НО У ПОДОШВЫ — НА ЗЕМЛЕ, А НЕ НА КАМНЕ.
#
# Кадр пользователя 2026-09-01: «слишком тёмный переход между камнем и землёй».
# Стык камня с землёй ВОГНУТ по построению, а затенение щели (`hollow`, `slot` в
# `Terrain.gdshader`) идёт по одной впадине и про породу не спрашивает вовсе —
# то есть самое глубокое затенение, до трети яркости, ложится на ТРАВУ.
#
# Ровно эти грабли уже записаны в шейдере рядом: «всё, что касается камня,
# обязано спрашивать `stone`». Здесь они повторились в другом месте.
#
# Мерка честная: спрашиваем впадину у видимых мест БЕЗ породы в округе глыбы и
# считаем, сколько из них переваливает пороги затенения. Шейдер вдобавок сыплет
# на впадину шум ±0.085, так что до порога дотягивается и то, что чуть ниже.
func _turf_cavity_report(turf: PackedFloat32Array) -> void:
	if turf.is_empty():
		print("Впадина у подошвы: мерить нечего")
		return
	turf.sort()
	var dim := 0        # переваливших порог складки (0.08)
	var dark := 0       # ... и порог щели (0.30) — самое глубокое затенение
	for v in turf:
		if v > 0.08:
			dim += 1
		if v > 0.30:
			dark += 1
	@warning_ignore("integer_division")
	print("Впадина у подошвы (земля, не камень): мест ", turf.size(),
		", середина ", snappedf(turf[turf.size() / 2], 0.001),
		", наибольшая ", snappedf(turf[turf.size() - 1], 0.001),
		"; за порог складки (0.08) вышло ", dim, " мест (",
		snappedf(float(dim) / float(turf.size()) * 100.0, 0.1),
		"%), за порог щели (0.30) — ", dark, " (",
		snappedf(float(dark) / float(turf.size()) * 100.0, 0.1),
		"%) — щель на траве это и есть тёмная кайма у подошвы")


# ЧЕРТА ТРЕЩИНЫ ГЛАЗАМИ ЧИСЕЛ. Сама черта рисуется краской, и на кадре её видно,
# а вот в числах — только здесь. Спрашиваем две вещи.
#
# ПЕРВОЕ, ДОХОДИТ ЛИ ЧЕРТА ДО КАМНЯ ВООБЩЕ. Ноль мест под чертой значит, что она
# не появится ни при какой настройке краски, и крутить `crack_ink` бесполезно.
#
# ВТОРОЕ, НЕ СЛИШКОМ ЛИ ЕЁ МНОГО. Если под чертой окажется половина камня, это
# уже не трещины, а сетка поверх глыбы. По снимкам обнажений на трещины
# приходится малая доля площади — считаные проценты.
# НАСКОЛЬКО ГЛУБОКА ТРЕЩИНА — В САНТИМЕТРАХ, а не в долях поля.
#
# Все прежние мерки говорили о поле: глубина вычета, впадина, доля резких рёбер.
# По ним выходило, что трещины глубоки, — а на кадре камень оставался гладким.
# Сила поля и глубина ямы это РАЗНЫЕ вещи: вычет из поля превращается в
# сантиметры через наклон поля, а он у камня крутой, и та же сила даёт вмятину
# втрое меньше, чем на земле.
#
# Меряем честно и прямо: у нас есть ДВЕ поверхности — настоящая и спокойная (та
# же порода без трещин, по ней ходят растения). Спрашиваем обе в одной точке и
# смотрим, насколько разошлись ответы. Это и есть глубина ямы в метрах.
func _crack_depth_report(reach: float) -> void:
	var deep := PackedFloat32Array()
	for c in grid.seeds_near(_cliff_focus, reach):
		var j := int(c)
		if grid.stone_of(j) <= 0.5 or grid.surface_gap(grid.seeds[j]) < 0.0:
			continue
		var here: Dictionary = grid.surface_near(grid.seeds[j])
		# СПРАШИВАЕМ СЕТКУ НАПРЯМУЮ, а не через `calm_surface_near`. Та нарочно
		# отдаёт настоящую поверхность — растения ходят по ней (см. «Растения
		# летали»), — и сравнение с самой собой давало ровный ноль. Мерка молча
		# перестала мерить, и на кадре это было не видно никак.
		var calm: Dictionary = grid.surface_near(grid.seeds[j], true)
		if here.is_empty() or calm.is_empty():
			continue
		deep.append(Vector3(here["pos"]).distance_to(Vector3(calm["pos"])))
	if deep.is_empty():
		print("Глубина трещин: мерить нечего")
		return
	deep.sort()
	var sum := 0.0
	for d in deep:
		sum += d
	print("Глубина трещин: мест ", deep.size(), ", в среднем ",
		snappedf(sum / float(deep.size()) * 100.0, 0.1), " см, у девяти из десяти до ",
		snappedf(deep[int(deep.size() * 0.9)] * 100.0, 0.1), " см, наибольшая ",
		snappedf(deep[deep.size() - 1] * 100.0, 0.1),
		" см — при глыбе в 6.5 м яма мельче десяти сантиметров на кадре не видна")


# МЕСТО ДЛЯ ПРОВЕРОК — НА ЗЕМЛЕ, а не в воздухе над островом.
#
# Все проверки лепили в точке (0, 6, 0). Вершина острова — 2.5 м, то есть мазок
# ложился в пустоту метрах в трёх над землёй. Оттуда и «0 ячеек» у кисти в
# отчёте: мазок в воздухе не рождает породы, потому что до половинного уровня
# ему не хватает. И оттуда же огранка камня с верхним пределом ровно ноль:
# прибавлять породу можно только там, где она уже есть, и в воздухе от неё
# оставалась одна выемка. Проверка камня ни разу не смотрела на глыбу.
func _test_spot() -> Vector3:
	var best := INF
	var at := Vector3.ZERO
	for i in range(grid.seeds.size()):
		if not grid.in_play(i) or absf(grid.fill_of(i) - 0.5) > 0.08:
			continue
		var p: Vector3 = grid.seeds[i]
		if p.y < 0.0:
			continue
		var d: float = Vector2(p.x, p.z).length()
		if d < best:
			best = d
			at = p
	return at


# РАЗМЫВАНИЕ ГЛАЗАМИ ЧИСЕЛ. Кисть обязана делать ровно две вещи: уменьшать
# перепад между соседями и отменяться начисто. Первое меряем разбросом поля по
# округе до и после, второе — сравнением с тем, что было.
func _blur_report() -> void:
	var at: Vector3 = _test_spot()
	var was_brush := brush
	brush = 3
	# Сначала лепим уступ: ровное место размывать бессмысленно, там и так гладко.
	for _i in range(3):
		_dab(at, _stroke_amount(), "ground")
	_flush_chunks()

	var near: Array = grid.seeds_near(at, CELL_SPACING * 2.5)
	var before: Dictionary = {}
	for c in near:
		before[c] = grid.fill_of(c)
	var rough_before: float = _roughness(near)

	var t0 := Time.get_ticks_usec()
	_dab(at, _stroke_amount(), "smooth")
	_flush_chunks()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var rough_after: float = _roughness(near)

	_undo()
	_flush_chunks()
	var left := 0.0
	for c in near:
		left = maxf(left, absf(grid.fill_of(c) - float(before[c])))
	print("Размывание: перепад ", snappedf(rough_before, 0.001), " → ",
		snappedf(rough_after, 0.001), ", за ", snappedf(ms, 0.1),
		" мс, после отмены осталось ", snappedf(left, 0.0001))
	for _i in range(3):
		_undo()
	_flush_chunks()
	brush = was_brush


# Насколько поле ИЗЛОМАНО: выпуклость ячейки, то есть насколько она выпирает
# над тем, что предсказывают соседи ВМЕСТЕ С НАКЛОНОМ. Не разница с соседями
# напрямую — та велика и у ровного склона, а склон размывать нечего.
#
# И НЕ РАЗНИЦА СО СРЕДНИМ ПО СОСЕДЯМ, как было здесь раньше. Та мерка на ровном
# склоне сама показывала 0.126 на пустом месте — ровно тот промах, который
# кисть сглаживания и вносила. Тест мерил то же, что инструмент портил, и
# потому годами говорил «работает», пока глаз видел обратное. Мерку и
# инструмент нельзя строить на одной формуле: ошибка в ней становится
# невидимой.
func _roughness(cells: Array) -> float:
	var sum := 0.0
	var count := 0
	for c in cells:
		sum += absf(grid.bulge_at(c))
		count += 1
	return 0.0 if count == 0 else sum / float(count)


# КАМЕНЬ ГЛАЗАМИ ЧИСЕЛ. На картинке не видно, отчего глыба вышла плоской:
# мало ли положено массы, слаба ли огранка, съела ли её пологость. Меряем всё
# по отдельности — и заодно проверяем, что отмена уносит и камень тоже.
func _stone_report() -> void:
	var at: Vector3 = _test_spot()
	var was_brush := brush
	brush = 3
	# Что было ДО мазков: место уже потоптано прежними проверками, и сравнивать
	# отмену с нулём нельзя — чужой след легко принять за свой непорядок.
	var near: Array = grid.seeds_near(at, CELL_SPACING * 3.0)
	var before_fill: Dictionary = {}
	var before_stone: Dictionary = {}
	for c in near:
		before_fill[c] = grid.fill_of(c)
		before_stone[c] = float(grid.stone.get(c, 0.0))

	for _i in range(3):
		_dab(at, _stroke_amount(), "cliff")
	_flush_chunks()

	var stone_max := 0.0
	var lift_max := 0.0
	var facet_lo := 0.0
	var facet_hi := 0.0
	var steep_max := 0.0
	var stony := 0
	for c in near:
		var raw: float = float(grid.stone.get(c, 0.0))
		stone_max = maxf(stone_max, raw)
		if grid.stone_of(c) > 0.02:
			stony += 1
			var f: float = grid.facet_of(c)
			facet_lo = minf(facet_lo, f)
			facet_hi = maxf(facet_hi, f)
			steep_max = maxf(steep_max, grid.steepness_of(c))
		lift_max = maxf(lift_max, absf(grid.fill_of(c) - float(before_fill[c])))
	print("Камень: ячеек с породой — ", stony, ", каменистость до ",
		snappedf(stone_max, 0.01), ", подъём поля до ", snappedf(lift_max, 0.01),
		", огранка ", snappedf(facet_lo, 0.01), "…", snappedf(facet_hi, 0.01),
		", крутизна до ", snappedf(steep_max, 0.01))
	# Про ПОВЕРХНОСТЬ камня здесь не спрашиваем: три мазка на ровном месте дают
	# низкий блин, и судить по нему облик глыбы нельзя. Настоящий массив ставит
	# `_seed_structures`, и проверка поверхности идёт после него.

	for _i in range(3):
		_undo()
	_flush_chunks()
	var left_fill := 0.0
	var left_stone := 0.0
	for c in near:
		left_fill = maxf(left_fill, absf(grid.fill_of(c) - float(before_fill[c])))
		left_stone = maxf(left_stone,
			absf(float(grid.stone.get(c, 0.0)) - float(before_stone[c])))
	# ГЛЫБЫ ТОЖЕ ОБЯЗАНЫ ОТМЕНЯТЬСЯ. У каждой копится масса, простая сумма
	# положенного; отмена вычитает ту же самую и гасит глыбу в ноль. Собьётся
	# это — и на отменённом месте останется шов, режущий пустое место.
	var alive := 0
	var mass := 0.0
	for l in grid.lumps:
		mass += absf(float(l["mass"]))
		if float(l["mass"]) > 0.0:
			alive += 1
	print("Отмена камня: осталось поля ", snappedf(left_fill, 0.001),
		", каменистости ", snappedf(left_stone, 0.001), ", живых глыб ", alive,
		", массы в них ", snappedf(mass, 0.001), " — всё должно быть нулями")
	brush = was_brush


# Засеваем поверхность мхом — для проверки и для наглядного кадра.
var _macro_focus: Vector3 = Vector3.ZERO
var _cliff_focus: Vector3 = Vector3.ZERO
var _structure_gap: Vector3 = Vector3.ZERO
var _hide_cursor: bool = false

# Для кадра: пара скал и башня из зданий рядом с центром.
# Строим так же, как строил бы игрок: широкой кистью, слоями вверх. На одной
# мелкой ячейке ни дом, ни скальный выход не читаются.
func _seed_structures() -> void:
	var was_brush := brush
	brush = 3
	var placed := 0
	for cell in range(grid.cells.size()):
		if placed >= 2:
			break
		if not solid.has(cell):
			continue
		var s: Vector3 = grid.seeds[cell]
		var dist: float = Vector2(s.x, s.z).length()
		if dist < 2.0 or dist > 6.0 or s.y < ISLAND_TOP - 2.2:
			continue
		if _structure_gap != Vector3.ZERO and s.distance_to(_structure_gap) < 5.0:
			continue
		# Лепим холм так, как это делал бы игрок: несколько мазков подряд по
		# одному месту, каждый следующий чуть выше. Именно здесь раньше
		# вылезали летающие лоскуты, поэтому проверять надо этим.
		# Первая куча — земляной холм, вторая — каменная глыба: в кадре сразу
		# видно, чем камень отличается по форме от насыпи.
		var kind := "ground" if placed == 0 else "cliff"
		var head: Vector3 = s
		# Камень лепим ШИРЕ земляного холма: столбик в один мазок — это валун
		# метров шести, а на нём при шаге решётки в 1.8 м умещается одна грань.
		# Судить облик камня по такому невозможно; массив из нескольких колонн
		# — то, что игрок и построит, если захочет скалу.
		var feet: Array = [Vector3.ZERO] if kind == "ground" else [
			Vector3.ZERO, Vector3(CELL_SPACING * 1.3, 0, 0),
			Vector3(-CELL_SPACING * 0.9, 0, CELL_SPACING * 1.1),
			Vector3(CELL_SPACING * 0.4, 0, -CELL_SPACING * 1.4)]
		for foot in feet:
			head = s + foot
			for level in range(4):
				var up_cell: int = grid.cell_at(head + Vector3(0, CELL_SPACING * 0.6, 0))
				if up_cell < 0 or not grid.in_play(up_cell):
					break
				head = grid.seeds[up_cell]
				for _again in range(3):
					_stroke(head, _brush_radius(), _stroke_amount(), kind,
						_stone_push(_stroke_amount(), kind))
		if kind == "cliff":
			_cliff_focus = s + Vector3(0, CELL_SPACING * 1.2, 0)
		placed += 1
		# Второй объект ставим подальше, чтобы группы не слились в одну.
		if placed == 1:
			_structure_gap = s
	brush = was_brush
	_flush_chunks()

# Расставляем по одному объекту каждого вида рядом с мхом — для кадра.
func _seed_props() -> void:
	var kinds := ["rock", "debris", "snag"]
	var placed := 0
	for key in face_geo:
		if placed >= kinds.size():
			break
		var mid: Vector3 = face_geo[key]["mid"]
		if Vector2(mid.x, mid.z).length() > 6.0 or mid.y < ISLAND_TOP - 1.5:
			continue
		var spot := Vector3i(key.x, key.y, 0)
		if props.place(spot, kinds[placed]):
			placed += 1

# Сеем на самых высоких местах у середины острова — чтобы попало в кадр.
# Порог по высоте брать нельзя: он зависит от размера ячейки, и на мелкой сетке
# макушки до него уже не дотягиваются — проверка молча оказывалась пустой.
# Сажаем лиану У ПОДОШВЫ глыбы, а НЕ на ней. Посади её сразу на круче — и
# проверка ничего не проверит: лиане велено самой доходить до опоры, и весь
# вопрос в том, дойдёт ли она с ровного места.
# ВЗРОСЛАЯ ЛИАНА — отдельный, долгий прогон.
#
# На сорока пяти секундах у неё два десятка звеньев, а метлой она читается на
# сотне: короткая проверка про эту беду не скажет ничего, сколько её ни смотри.
# Метлу делает не число развилок само по себе, а их КУЧНОСТЬ и то, насколько
# ветви дальних порядков жмутся к главной плети, — потому и меряем «одна развилка
# на столько-то звеньев» и ширину заросли.
#
# МОХ ПЕРЕД ЭТИМ УБИРАЕМ. Он тут ни при чём, а тикает дороже всех: с ним прогон
# втрое дольше растёт сам и вдесятеро — по числу кочек.
# =============================================================================
#  СТЕНД ЛИАНЫ  (`--vinebench`)
# =============================================================================
#
# ЗАЧЕМ ОН НУЖЕН. У лианы разброс огромный: две лозы в одном и том же прогоне
# самопроверки дают 215 и 407 звеньев, а в иной день 438 и 1339. Это не поломка,
# а её устройство: лоза растёт одной нитью, и судьба её решается несколькими
# ранними поворотами — нашла глыбу и полезла вверх, ветвясь, или пошла мимо и
# стелется по лугу.
#
# Отсюда правило, купленное дорого: ОДНО ЧИСЛО О СКОРОСТИ РОСТА НЕ ГОВОРИТ
# НИЧЕГО. Хуже того, всякая правка роста сдвигает общий поток случайности — и
# даже мох, которого правка не касалась, выходит в самопроверке другим. Сравнив
# «до» и «после» по одному прогону, читаешь шум и принимаешь его за работу.
#
# Стенд растит лозу на одном и том же месте по нескольким посевам подряд.
# СРАВНИВАТЬ НАДО СЕРЕДИНЫ, а не лучшее и не худшее.
const BENCH_SEEDS := [20260811, 7, 1234, 99991, 424242, 31337, 8080]

func _vine_bench(args: PackedStringArray = PackedStringArray()) -> void:
	var kind: String = "vine"
	for a in args:
		if a.begins_with("--kind="):
			kind = a.substr(7)
	_seed_structures()
	_flush_chunks()
	print("Стенд лианы (", kind, "): посевов ", BENCH_SEEDS.size(),
		", по полторы минуты роста")
	var got: Array = []
	var wides: Array = []
	var reaches: Array = []
	var tall_all: Array = []
	var tris_all: Array = []
	var shrub: bool = SpacePlantsScript._is_shrub(PlantsData.ITEMS[kind])
	var after: float = _arg_num(args, "--after", 0.0)
	var bushes_all: Array = []
	var cover_all: Array = []
	var heads_all: Array = []
	var flowers_all: Array = []
	for s in BENCH_SEEDS:
		plants.clear_all()
		plants._rng.seed = int(s)
		plants._sprout_why = PackedInt32Array()
		plants._sprout_why.resize(SpacePlantsScript.WHY_NAMES.size())
		_seed_vine(kind)
		for _i in range(600 + int(after / 0.15)):
			plants._tick(0.15)
		var out: Dictionary = plants.vine_stats(kind)
		if shrub:
			var sh: Dictionary = plants.shrub_stats(kind, true)
			bushes_all.append(int(sh["bushes"]))
			cover_all.append(float(sh["cover"]))
			heads_all.append(int(sh["heads"]))
			flowers_all.append(int(sh["flowers"]))
			print("  посев ", s, ": кустов ", sh["bushes"], " (недозрелых ", sh["young"],
				"), плетей ", sh["links"], " (укоренилось ", sh["rooted"], ", в коре ",
				sh["wood"], "); до ближайшего куста в среднем ",
				snappedf(float(sh["gap"]), 0.01), " м (от ", snappedf(float(sh["near"]), 0.01),
				" до ", snappedf(float(sh["far"]), 0.01), "), плетей под кустами ",
				snappedf(float(sh["cover"]) * 100.0, 0.1), "%; высота с цветами до ",
				snappedf(float(sh["top"]) * 100.0, 0.1), " см; соцветий ", sh["heads"],
				" — бутонов ", sh["h_bud"], ", раскрываются ", sh["h_split"], ", цветут ",
				sh["h_open"], " (цветков ", sh["flowers"], "), в коробочках ", sh["h_pod"],
				" (коробочек ", sh["pods"], "); площадь ",
				snappedf(float(sh["area"]), 0.01), " м²")
		got.append(int(out["links"]))
		wides.append(float(out["wide"]))
		reaches.append(float(out["reach90"]))
		tall_all.append(float(out["tall"]))
		plants.shrub_emits = 0
		plants.shrub_emit_ms = 0.0
		plants.shrub_emit_top = 0.0
		plants.flush_now()
		if shrub:
			var bushes_n: int = int(plants.shrub_stats(kind)["bushes"])
			print("  посев ", s, ": доля куста собирается в среднем за ",
				snappedf(plants.shrub_emit_ms / maxf(1.0, float(plants.shrub_emits)), 0.01),
				" мс, самая долгая ", snappedf(plants.shrub_emit_top, 0.01), " мс (",
				plants.shrub_emits, " долей); весь куст — ",
				snappedf(plants.shrub_emit_ms / maxf(1.0, float(bushes_n)), 0.01), " мс")
		var tris := 0
		for cell in plants.cell_nodes:
			var mesh: ArrayMesh = plants.cell_nodes[cell].mesh
			for si in range(mesh.get_surface_count()):
				var indexed: int = mesh.surface_get_array_index_len(si)
				@warning_ignore("integer_division")
				tris += (indexed if indexed > 0 else mesh.surface_get_array_len(si)) / 3
		tris_all.append(tris)
		print("  посев ", s, ": ширина заросли ", snappedf(float(out["wide"]), 0.01),
			" м, даль от корня ", snappedf(float(out["reach"]), 0.01), " м (девять",
			" десятых звеньев ближе ", snappedf(float(out["reach90"]), 0.01),
			" м), выше корня на ", snappedf(float(out["tall"]), 0.01),
			" м; закрутка до ", snappedf(float(out["coil"]), 1.0), "°, звеньев в",
			" витке больше 300° — ", out["coiled"], "; прямизна плети ",
			snappedf(float(out["straight"]), 0.01), "; треугольников ", tris,
			"; цветков: бутонов ", out["f_bud"], ", раскрыто ", out["f_open"],
			", коробочек ", out["f_pod"])
		# ОТКАЗЫ — САМОЕ ВАЖНОЕ ЗДЕСЬ. Застрявшая лоза от бодрой отличается не
		# числом звеньев, а тем, обо что она упёрлась: кончик пробует расти
		# каждую секунду и получает отказ по одной и той же причине.
		var why: PackedInt32Array = plants.sprout_why()
		var parts: Array = []
		for k in range(why.size()):
			if why[k] > 0:
				parts.append(String(SpacePlantsScript.WHY_NAMES[k]) + " "
					+ str(why[k]))
		print("  посев ", s, ": звеньев ", out["links"], ", развилок ",
			out["forks"], ", кончиков ", out["tips"], ", метёлок ",
			out["sprays"], " с ", out["flowers"], " цветками (две самые близкие в ",
			snappedf(float(out["spray_gap"]) * 100.0, 0.1), " см); вросло ",
			out["buried"], ", колено под землёй до ",
			snappedf(float(out["sunk"]) * 100.0, 0.1), " см; отказы — ",
			", ".join(parts) if not parts.is_empty() else "нет")
		# ЦВЕТЕНИЕ ПОРОЗНЬ — НА РОВНОМ И НА СКЛОНЕ (её решение 2026-10-01: «пусть
		# у лиан, растущих на склоне, будет больше цветущих плетей»). Считаем НА
		# СОТНЮ ЗВЕНЬЕВ СВОЕГО МЕСТА, а не метёлками: лоза лезет на камень, и
		# звеньев на склоне у неё само по себе больше — голые метёлки показали бы
		# прибавку там, где её нет.
		print("    цветение по месту: на ровном ",
			snappedf(100.0 * float(out["sprays_flat"])
				/ maxf(1.0, float(out["links_flat"])), 0.1),
			" метёлок на сто звеньев (", out["sprays_flat"], " на ",
			out["links_flat"], "), на склоне ",
			snappedf(100.0 * float(out["sprays_slope"])
				/ maxf(1.0, float(out["links_slope"])), 0.1),
			" (", out["sprays_slope"], " на ", out["links_slope"],
			"); встало на первом звене ", out["spray_stub"], " — норма ноль")
		# ПОКОЛЕНИЯ — разнобой в счёте ловится разбросом по посевам, а не одним
		# прогоном: первое поколение выходит то в 49 звеньев, то в два.
		var gens: Array = []
		for k in range(out["by_order"].size()):
			gens.append("%d: %d зв. в %d местах" % [k + 1,
				int(out["by_order"][k]), int(out["gen_starts"][k])])
		print("    поколения — ", ", ".join(gens),
			"; звеньев с двумя детьми своего поколения ", out["gen_twins"],
			"; дерево лежит ", out["wood_runs"], " кусками, дальний край в ",
			snappedf(float(out["wood_far"]) * 100.0, 0.1), " см от посадки")
		# ЧТО С КОНЧИКОМ У ЗАСТРЯВШЕЙ ЛОЗЫ. Разбираем только бедные: у бодрой
		# кончиков десятки, и смотреть там не на что.
		if int(out["links"]) < 40:
			for pid in plants.patches:
				var p: Dictionary = plants.patches[pid]
				if String(p["id"]) != kind or int(p.get("kids", 0)) != 0:
					continue
				var was: int = int(p.get("from", -1))
				var came := Vector3.ZERO
				if plants.patches.has(was):
					var went: Vector3 = Vector3(p["pos"]) \
						- Vector3(plants.patches[was]["pos"])
					if went.length_squared() > 0.000001:
						came = went.normalized()
				print("    кончик: в воздухе ", p.get("air", false),
					", перелез ", p.get("rode", false), ", свесилось ",
					p.get("hangs", 0), " из ", p.get("hang_max", 0),
					", зрелость ", snappedf(float(p["m"]), 0.01), ", опора ",
					snappedf(float(p.get("prop", 0.0)), 0.01), "; шли под ",
					snappedf(rad_to_deg(came.angle_to(Vector3(p["nrm"]))), 1.0),
					"° к нормали земли — 90° это вдоль земли, 0° прямо от неё")
	got.sort()
	wides.sort()
	reaches.sort()
	tall_all.sort()
	tris_all.sort()
	@warning_ignore("integer_division")
	var mid: int = got.size() / 2
	print("Стенд лианы (", kind, "): середина ", got[mid], ", от ", got[0],
		" до ", got[got.size() - 1], "; ширина заросли — середина ",
		snappedf(float(wides[mid]), 0.01), " м, даль девяти десятых звеньев — ",
		snappedf(float(reaches[mid]), 0.01), " м, высота над корнем — ",
		snappedf(float(tall_all[mid]), 0.01), " м, треугольников — ", tris_all[mid])
	if shrub:
		bushes_all.sort()
		cover_all.sort()
		heads_all.sort()
		flowers_all.sort()
		print("Стенд лианы (", kind, "): кустов — середина ", bushes_all[mid], " (от ",
			bushes_all[0], " до ", bushes_all[bushes_all.size() - 1],
			"), плетей под кустами — ", snappedf(float(cover_all[mid]) * 100.0, 0.1),
			"%, соцветий — ", heads_all[mid], ", цветков — ", flowers_all[mid])
	get_tree().quit()


# ВСТАЁТ ЛИ РОСТ НА СВОЁМ СРОКЕ (`GROW_SPAN`, решение пользователя 2026-09-02;
# сперва три минуты, в тот же день укорочено до двух).
#
# Проверить это в обычных проверках нельзя: они растят по полторы минуты, то есть
# до предела не доходят вовсе, и правило стояло бы непроверенным. Здесь лозу
# доводят ЗА предел и смотрят, прибавилось ли после него хоть одно звено.
#
# Меряем ТРИЖДЫ: сколько было на девяноста секундах, сколько стало ровно на
# пределе и сколько — минутой позже. Первые два числа обязаны различаться (иначе
# лоза встала раньше срока и предел ни при чём), вторые два — совпасть.
func _grow_limit_check() -> void:
	var was: int = int(plants.vine_stats()["links"])
	# Досчитываем до самого предела: полторы минуты уже прожиты в проверке выше.
	var left: int = int(ceil((plants.GROW_SPAN - 90.0) / plants.TICK))
	for _i in range(maxi(0, left)):
		plants._tick(plants.TICK)
	var at_edge: int = int(plants.vine_stats()["links"])
	# И ещё минута сверх предела — за неё не должно прибавиться ничего.
	var t0 := Time.get_ticks_usec()
	for _i in range(int(60.0 / plants.TICK)):
		plants._tick(plants.TICK)
	var idle := (Time.get_ticks_usec() - t0) / 1000.0
	var after: int = int(plants.vine_stats()["links"])
	print("Предел роста (", snappedf(plants.GROW_SPAN, 0.1), " с): звеньев на",
		" шестидесятой секунде — ", _vine_at_60, ", на самом пределе — ", at_edge,
		", минутой позже — ", after,
		"; последние два обязаны совпасть, а первые два — различаться",
		" (на девяноста секундах было ", was, ")")
	# ЧТО ДОРОСШИЙ САД СТОИТ КАДРУ. Ради этого предел и заводился: пока роста
	# не было конца, удар сердца обходил ВЕСЬ сад до скончания века.
	print("Доросший сад: минута тиканья на ", after, " звеньях — ",
		snappedf(idle, 0.1), " мс, то есть ", snappedf(idle / (60.0 / plants.TICK), 0.001),
		" мс на удар; в живых осталось ", plants.live_count(), " растений")



func _vine_grown_check() -> void:
	# УБИРАЕМ ВСЁ, ЧТО НЕ ЛИАНА, а не один только мох: с появлением третьего вида
	# «не мох» перестало значить «лиана». Оставь его расти полторы минуты рядом —
	# и он тикал бы наравне с лозой, а числа ниже мерили бы заодно и его.
	for pid in plants.patches.keys():
		if String(plants.patches[pid]["id"]) != "vine":
			plants.remove_at(pid)
	# Срок вдвое короче прежнего: растения ускорены вдвое, и сад выходит тот же —
	# см. про это у проверки мха выше.
	#
	# СЧЁТ НА ШЕСТИДЕСЯТОЙ СЕКУНДЕ ЗАПОМИНАЕМ — им пользуется проверка предела
	# роста ниже. Прежде она брала за «до предела» счёт на девяноста секундах, но
	# с тех пор, как сам предел стал девяноста секундами (её решение 02.09.2026),
	# это ровно предел и есть: два числа совпадали бы всегда, и проверка молча
	# перестала бы что-либо доказывать.
	for _i in range(400):
		plants._tick(0.15)
	_vine_at_60 = int(plants.vine_stats()["links"])
	for _i in range(200):
		plants._tick(0.15)
	var big: Dictionary = plants.vine_stats()
	var links: float = maxf(1.0, float(big["links"]))
	print("Лиана взрослая (полторы минуты): звеньев — ", big["links"],
		", развилок — ", big["forks"], ", то есть одна на ",
		snappedf(links / maxf(1.0, float(big["forks"])), 0.1), " звеньев")
	print("Лиана взрослая: толщина от ",
		snappedf(float(big["thin"]) * 200.0, 0.1), " до ",
		snappedf(float(big["fat"]) * 200.0, 0.1), " см в поперечнике — это в ",
		snappedf(float(big["fat"]) / maxf(float(big["thin"]), 0.0001), 0.1),
		" раза; глубже всего колено ушло под землю на ",
		snappedf(float(big["sunk"]) * 100.0, 0.1),
		" см — меньше нуля значит, что не ушло нигде; в самом тесном месте ",
		big["knot"], " звеньев в шаре 30 см; самый крутой излом ",
		snappedf(float(big["sharp"]), 0.1), "°; самая длинная плеть пряма на ",
		snappedf(float(big["straight"]) * 100.0, 0.1),
		"% — около нуля значило бы клубок")
	# МЕТЛА — И НЕ КЛУБОК, И НЕ МОТОК. Клубок ловится теснотой звеньев, метла —
	# теснотой НАЧАЛ ПОБЕГОВ: пять плетей из одного места дальше идут врозь и
	# просторно, и по числу звеньев в шаре их не видно вовсе.
	print("Лиана взрослая: метла — начал побегов ", big["starts"],
		", в самом густом месте ", big["broom"], " в шаре 30 см",
		" — на кадре метла читается с четырёх-пяти")
	# МОТОК — это не клубок. Клубок ловится теснотой (много звеньев в одном шаре),
	# а моток — побег, который поворачивает всё время в одну сторону; звенья при
	# этом могут лежать просторно. Пользователь показала такой на кадре, когда все
	# прежние числа молчали.
	print("Лиана взрослая: закрутка — двенадцать звеньев подряд дают до ",
		snappedf(float(big["coil"]), 1.0), "°, участков круче трёхсот — ",
		big["coiled"], " (360° — это виток спирали)")
	print("Лиана взрослая: кончиков — ", big["tips"], ", разброс между ними ",
		snappedf(float(big["tips_wide"]) * 100.0, 0.1), " см при ширине заросли ",
		snappedf(float(big["wide"]) * 100.0, 0.1),
		" см — сходятся в одну точку, если первое много меньше второго")
	print("Лиана взрослая: перелезло через старшие ветви ", big["rode"],
		" звеньев — ноль значил бы, что молодые побеги по-прежнему ныряют сквозь")
	print("Лиана взрослая: висящих в воздухе звеньев — ", big["air"], " из ",
		big["links"], " (", snappedf(float(big["air"]) / links * 100.0, 0.1),
		"%) — вольные ветви, отлипшие от камня")
	# ЛИСТЬЯ. Первое число говорит, облиствена ли лиана вообще; второе — гуще ли
	# к кончику (у молодого прироста их два-три, у старой древесины изредка один,
	# значит в среднем на звено должно выйти заметно меньше двух); третье —
	# сторож: лист отходит от опоры вслепую, и на вогнутом месте он может уйти
	# кончиком в камень.
	print("Лиана взрослая: листьев — ", big["leaves"], " на ", big["links"],
		" звеньев, то есть ", snappedf(float(big["leaves"]) / links, 0.01),
		" на звено; ушло в породу глубже половины листа ", big["leaf_in"],
		" — норма ноль; лёгкие касания камня не считаются и не беда")
	# ЦВЕТЕНИЕ. Ноль метёлок значил бы, что цветоносы не заводятся вовсе — а
	# завестись им положено с третьего поколения ветвей, и на взрослой лозе таких
	# ветвей сотни. Свес меньше длины — это норма: метёлка сперва отходит наружу.
	# ВРОСШИЕ В ЗЕМЛЮ ЗВЕНЬЯ — сторож по кадру пользователя «лоза потерялась и
	# вросла в текстуру». Норма ноль: звену положено лежать НА земле, а висящему
	# — над ней. Не ноль — значит, либо побег ушёл под поверхность, либо игрок
	# засыпал висящую ветвь и та не заметила.
	print("Лиана взрослая: вросло в землю звеньев — ", big["buried"],
		" из ", big["links"], " — норма ноль")
	print("Лиана взрослая: метёлок — ", big["sprays"], ", цветков на них ",
		big["flowers"], ", самая длинная ", big["spray_len"],
		" звеньев и свесилась на ",
		snappedf(float(big["spray_drop"]) * 100.0, 0.1),
		" см; ушло цветком в породу глубже половины ", big["flower_in"],
		" — норма ноль; касание камня не в счёт")
	# ЦВЕТЕНИЕ ПОРОЗНЬ — НА РОВНОМ И НА СКЛОНЕ (её решение 2026-10-01: «пусть у
	# лиан, растущих на склоне, будет больше цветущих плетей»). На сотню звеньев
	# своего места, а не голыми метёлками: звеньев на склоне у лозы само по себе
	# больше — она лезет на камень, — и голый счёт показал бы прибавку там, где
	# её нет. Порог «ровное / склон» — `TILT_SLOPE`, 14°.
	# ОТЧЕГО МЕТЁЛОК СТОЛЬКО — ЦЕПОЧКОЙ. Одно их число ни о чём не говорит:
	# потеряться они могут на поколении (годных узлов мало), на доле и на месте
	# для свеса. Крутить надо то число, на котором теряется.
	print("Лиана взрослая: отбор на цветение — годных по поколению ",
		big["bloom_able"], ", выбрано долей ", big["bloom_picked"],
		", зацвело ", big["sprays"], ", отступилось (негде висеть) ",
		big["bloom_gave"], "; встало на первом звене (голая ножка без кисти) ",
		big["spray_stub"], " — норма ноль")
	print("Лиана взрослая: цветение по месту — на ровном ",
		snappedf(100.0 * float(big["sprays_flat"])
			/ maxf(1.0, float(big["links_flat"])), 0.1),
		" метёлок на сто звеньев (", big["sprays_flat"], " на ",
		big["links_flat"], "), на склоне ",
		snappedf(100.0 * float(big["sprays_slope"])
			/ maxf(1.0, float(big["links_slope"])), 0.1),
		" (", big["sprays_slope"], " на ", big["links_slope"], ")")
	# ЧЕМ ЛИСТВА ОБХОДИТСЯ. Дощечка листа — восемь треугольников, а листьев у
	# взрослой лианы больше, чем звеньев: это самая дорогая её часть, и держать
	# её цену на виду стоит с самого начала.
	plants.flush_now()          # меши собираются с запасом на кадр — здесь ждать нечего
	var tris := 0
	for cell in plants.cell_nodes:
		var mesh: ArrayMesh = plants.cell_nodes[cell].mesh
		for si in range(mesh.get_surface_count()):
			var indexed: int = mesh.surface_get_array_index_len(si)
			@warning_ignore("integer_division")
			tris += (indexed if indexed > 0 else mesh.surface_get_array_len(si)) / 3
	print("Лиана взрослая: треугольников — ", tris, ", то есть ",
		snappedf(float(tris) / links, 0.1), " на звено")
	print("Лиана взрослая: свисающих плетей — ", big["plaits"], ", звеньев в них ",
		big["hangs"], ", самая длинная ", big["plait"],
		" звеньев и свесилась на ", snappedf(float(big["drop"]) * 100.0, 0.1),
		" см")
	# ПОЧЕМУ ПЛЕТЕЙ СТОЛЬКО. Ноль бывает по двум разным причинам: кончик до
	# верхней кромки не дошёл — тогда и попыток ноль, — или дошёл, а падать под
	# кромкой некуда: рядом с округлой глыбой отвес идёт прямо в её же бок.
	print("Лиана: попыток перевалить через кромку ", big["hang_try"],
		", шаг за кромку вышел в воздух у ", big["hang_edge"],
		", и падать было куда у ", big["hang_win"],
		"; места под кромкой хватило на столько звеньев (от нуля и выше): ",
		big["hang_deep"])
	# И ТОТ ЖЕ ВОПРОС — К САМОЙ ЗЕМЛЕ, а не к лиане: есть ли в мире вообще где
	# свеситься. Иначе «плетей ноль» не разобрать: то ли лиана не дошла до кромки,
	# то ли кромок нет.
	var spots: Dictionary = plants.hang_spots("vine")
	_hang_at = spots["at"]
	print("Кромки в мире: видимых мест ", spots["seen"],
		", шаг вниз по склону вышел в воздух у ", spots["off"],
		", и места хватило на столько звеньев (от нуля и выше): ", spots["room"])
	# ЗАПРЕТ ВИСЕТЬ ЗА КРАЕМ САДА мерим отдельно: в кадре с глыбой он не
	# срабатывает вовсе, а у кромки острова решает всё — и «плетей столько-то»
	# об этом не скажет ничего.
	print("Кромки в мире: отсеяно как «за краем сада» — ", spots["void"],
		" мест: под ними пусто на всю высоту мира, и плеть ушла бы под поверхность")
	print("Лиана взрослая: дальний порядок ветви — ", big["order"], ", вширь ",
		snappedf(float(big["wide"]) * 100.0, 0.1), " см, подъём ",
		snappedf(float(big["tall"]) * 100.0, 0.1), " см, на камне ",
		snappedf(float(big["rock"]) / links * 100.0, 0.1), "% звеньев")
	# ПОТОЛОК ПОКОЛЕНИЙ (`GEN_MAX`, её решение 2026-09-02: «максимальное количество
	# поколений побегов — 7»). Одного «дальнего порядка» тут мало: он скажет, что
	# восьмого поколения нет, но не скажет, УПЁРЛАСЬ ли лоза в предел или просто
	# не доросла до него. Печатаем ещё и сколько звеньев стоит в последнем: их
	# должно быть много — это плети, которым ветвиться запрещено, а расти в длину
	# нет.
	var gen_count: int = int(big["by_order"].size())
	var gen_last: int = int(big["by_order"][gen_count - 1]) if gen_count > 0 else 0
	print("Лиана взрослая: поколений — ", gen_count, " при пределе ",
		plants.GEN_MAX, "; в последнем ", gen_last, " звеньев — если их сотни,",
		" лоза в предел упёрлась, если единицы, она до него просто не доросла")
	# КОНЦЫ ВЕТОК НЕ ВЫЗРЕВАЮТ ДО КОНЦА (`_ripe_cap`, её решение 2026-09-02).
	# Мерка прямая: зрелость САМИХ КОНЧИКОВ против зрелости прочих звеньев. У
	# кончика она обязана не дойти до единицы, у середины плети — дойти.
	var tip_sum: float = 0.0
	var tip_top: float = 0.0
	var tips_n: int = 0
	var mid_n: int = 0
	var mid_full: int = 0
	for pid in plants.patches:
		var q: Dictionary = plants.patches[pid]
		if String(q["id"]) != "vine" or int(q.get("bloom", 0)) > 0:
			continue
		if int(q.get("kids", 0)) <= 0:
			tips_n += 1
			tip_sum += float(q["m"])
			tip_top = maxf(tip_top, float(q["m"]))
		else:
			mid_n += 1
			if float(q["m"]) >= 0.999:
				mid_full += 1
	print("Лиана взрослая: кончиков ", tips_n, ", зрелость у них в среднем ",
		snappedf(tip_sum / maxf(1.0, float(tips_n)), 0.01), ", у самого зрелого ",
		snappedf(tip_top, 0.01), " — до единицы не доходит ни один (потолок у",
		" голого конца ", plants.TIP_RIPE, "); а из прочих звеньев дозрело",
		" дочиста ", mid_full, " из ", mid_n)
	# ОДРЕВЕСНЕНИЕ ПО ПОКОЛЕНИЯМ — правило пользователя «дочерна деревенеют
	# только первые поколения». Печатаем звенья и одревесневшие ПОРОЗНЬ по
	# поколениям: одно общее число тут ничего не скажет, вся суть в том, где
	# волна остановилась.
	var wood_line := ""
	for k in range(big["by_order"].size()):
		var was: int = int(big["by_order"][k])
		var got: int = int(big["wood_order"][k])
		wood_line += "%s%d: %d из %d" % ["; " if k > 0 else "", k + 1, got, was]
	print("Лиана взрослая: одревеснело дочерна по поколениям — ", wood_line,
		" — деревенеть должны только первые, дальше зелёный облиственный побег")
	# А СЧИТАЮТСЯ ЛИ ПОКОЛЕНИЯ ОТ ТОЧКИ ПОСАДКИ (правило 2026-09-02). Числом
	# звеньев это не мерится: печатаем НАЧАЛА — в скольких разных местах
	# поколение заводится.
	var gen_line := ""
	for k in range(big["gen_starts"].size()):
		gen_line += "%s%d: %d" % ["; " if k > 0 else "", k + 1,
			int(big["gen_starts"][k])]
	print("Лиана взрослая: поколение начинается в стольких местах — ", gen_line,
		"; у первого их должно быть ровно столько, сколько корней (сейчас ",
		big["roots"], ") — это сами точки посадки, у прочих это число ветвей;",
		" звеньев с двумя детьми своего же поколения — ", big["gen_twins"],
		" (норма 0)")
	# И ЧТО ИЗ ЭТОГО ВИДНО НА КАДРЕ: номер поколения глазом не читается, читается
	# бурая древесина.
	print("Лиана взрослая: одревесневшее дерево лежит ", big["wood_runs"],
		" кусками — норма по куску на корень, то есть ", big["roots"],
		"; дальний его край в ", snappedf(float(big["wood_far"]) * 100.0, 0.1),
		" см от СВОЕЙ точки посадки")
	# ЗАСТРЯЛА ЛИ ХОТЬ ОДНА. Средние числа прячут беду: одна плеть в полсотни
	# звеньев и три по пять дают то же «в среднем четырнадцать».
	print("Лианы порознь: корней — ", big["roots"], ", у самой бедной ",
		big["least"], " звеньев, у самой богатой ", big["most"],
		"; попыток отростка ", big["tries"], ", из них нашли место ",
		big["wins"], " (", snappedf(float(big["wins"])
			/ maxf(1.0, float(big["tries"])) * 100.0, 0.1), "%)")


# ОЖИВЁТ ЛИ ЛИАНА, ПОТЕРЯВ КОНЧИК.
#
# Свободно растёт только кончик, а гибнет он то и дело: правка земли под ним,
# снос, обрыв цепи. Если после этого плеть не заводит нового кончика, она встаёт
# НАВСЕГДА — и на кадре это короткий обрубок, который не растёт, сколько ни жди.
# Ровно на это и жаловалась рука.
#
# Снимаем ВСЕ кончики разом: случай самый суровый, и ответ на нём однозначный.
# А ВЫРАСТЕТ ЛИ ПЛЕТЬ НА САМОМ ДЕЛЕ.
#
# Проверка кромок спрашивает ЗЕМЛЮ: есть ли в мире места, откуда плеть прошла бы.
# Это не то же самое, что «плеть выросла»: у растущей лозы к перевалу свои
# условия — побег должен идти вниз или поперёк, звено дозреть, кончик не уйти в
# сторону. Без этой проверки перевал через кромку остаётся непроверенным, сколько
# бы кромок ни насчитала предыдущая: у взрослой лианы в кадре их может не
# оказаться просто потому, что она туда не доросла.
#
# Сажаем ОДНУ лиану прямо на найденную кромку и растим минуту. Прежние снимаем:
# полторы тысячи звеньев тикают дорого, а к делу здесь не относятся. Поэтому
# проверка и идёт последней.
var _hang_at: Vector3 = Vector3.ZERO

func _vine_hang_check() -> void:
	if _hang_at.y < -1e8:
		print("Лиана у кромки: годной кромки в мире не нашлось — сажать некуда")
		return
	plants.clear_all()
	if plants.plant_at(_hang_at, "vine") < 0:
		print("Лиана у кромки: на самой кромке лиана не села — там ей не место")
		return
	for _i in range(400):
		plants._tick(0.15)
	var out: Dictionary = plants.vine_stats()
	print("Лиана у кромки (минута): звеньев — ", out["links"],
		", свисающих плетей — ", out["plaits"], ", звеньев в них ", out["hangs"],
		", самая длинная ", out["plait"], " звеньев и свесилась на ",
		snappedf(float(out["drop"]) * 100.0, 0.1),
		" см — ноль значит, что с кромки лоза предпочла ЛЕЗТЬ ВВЕРХ; сама кромка"
		+ " годна, её проверила строка выше")


func _vine_tip_check() -> void:
	var before: int = int(plants.vine_stats()["links"])
	var killed := 0
	for pid in plants.patches.keys():
		if not plants.patches.has(pid):
			continue
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "vine" or int(p.get("kids", 0)) != 0:
			continue
		plants.remove_at(pid)
		killed += 1
	for _i in range(200):
		plants._tick(0.15)
	var after: int = int(plants.vine_stats()["links"])
	print("Лиана без кончиков: снято ", killed, " из ", before,
		" звеньев, за полминуты отросло ", after - (before - killed),
		" — ноль значил бы, что плеть встала навсегда")


# ЧТО СТАНЕТ С ЛИАНОЙ, ЕСЛИ ПРАВИТЬ ЗЕМЛЮ ПОД НЕЙ.
#
# Проверка ровно того, на что жалуется рука: игрок поднимал холм под выросшей
# лианой, и её растягивало толстыми прямыми палками через весь склон. Причина в
# том, что при правке КАЖДОЕ ЗВЕНО пересаживается само по себе — цепочка про себя
# ничего не знает, — и соседи разъезжаются.
#
# Мерим самое длинное колено: при росте оно не может выйти за шаг отростка, а
# значит всё, что длиннее предела, и есть та самая палка.
func _vine_reshape_check() -> void:
	var at := Vector3.ZERO
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) == "vine":
			at = plants.patches[pid]["pos"]
			break
	if at == Vector3.ZERO:
		return
	var was_brush := brush
	brush = 2
	for _i in range(3):
		_dab(at, _stroke_amount(), "ground")
	_flush_chunks()
	brush = was_brush
	var after: Dictionary = plants.vine_stats()
	print("Лиана после правки земли под ней: звеньев — ", after["links"],
		", самое длинное колено ", snappedf(float(after["long"]) * 100.0, 0.1),
		" см при пределе ", snappedf(float(after["cap"]) * 100.0, 0.1),
		" см — за предел выходить нечему")


# Сколько кочек мха. Раньше сходило за это общее число растений — пока растение
# было одно.
func _moss_count() -> int:
	var n := 0
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) == "moss":
			n += 1
	return n


func _vine_count() -> int:
	var n := 0
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) == "vine":
			n += 1
	return n


func _plant_meets_stage(p: Dictionary, stage: int) -> bool:
	return stage <= 1 or (not plants.is_dead(p) and float(p["m"]) >= float(stage - 1) / plants.STAGES)


func _plant_count(id: String, stage: int = 1) -> int:
	var n := 0
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) == id and _plant_meets_stage(plants.patches[pid], stage):
			n += 1
	return n


# ВСТРЕЧА ВИДОВ — ЧТО ВЫШЛО В ОБЫЧНОМ САДУ.
#
# Читать так: касания и рождения — разные вещи, и это нарочно. Касаний много
# всегда (лоза, идущая по ковру, касается его каждым своим звеном), рождений
# мало: на стыке заводится ОДНО пятно, а не кайма. Все нули значат «не сошлись» —
# мох сеется подальше от камня, лоза сидит у камня, и за двадцать две секунды они
# могут не встретиться вовсе. Работает ли механизм, отвечает стенд встречи ниже.
func _meet_report() -> void:
	var met: Vector3i = plants.meet_stats()
	var born: int = _plant_count("liamoss")
	var line := "Встречи видов: касаний — %d, родилось на стыках — %d," \
		% [met.x, met.y] + " сорвалось после броска — %d; лиамоха — %d" \
		% [met.z, born]
	if born > 0:
		var pods: Vector2i = plants.spore_stats("liamoss")
		line += ", метёлок на %d кочках, спорангиев %d" % [pods.x, pods.y]
	print(line)


# СТЕНД ВСТРЕЧИ МХА С МАКОМ НА СВОБОДНОМ ОСТРОВЕ (её кадр 13.11.2026: «мох вплотную
# к маку, но нет ни одного их гибрида»). Мак сажается рукой, вокруг него — кольцо мха
# на `--gap` метрах, растут вместе полторы минуты временем мира, как в песочнице.
# Печатает касания, рождения и причины отказов, а в конце — сколько кочек мха
# стоят у взрослого мака в мерке касания: столько пар СЕЙЧАС сошлось бы, спроси их.
func _meet_poppy_stand(args: PackedStringArray) -> void:
	var gaps: Array = [0.6, 1.2, 2.0]
	if _arg_num(args, "--gap", -1.0) > 0.0:
		gaps = [_arg_num(args, "--gap", 1.0)]
	var sows: int = int(_arg_num(args, "--sows", 3.0))
	var secs: float = _arg_num(args, "--secs", 90.0)
	# ЕЁ ОСТРОВ: `--seed=` её зерна и `--scene=rocks` — скалы, как в песочнице.
	scene_id = _arg_word(args, "--scene", "bare")
	if scene_id != "bare":
		_seed_scene()
	# КАКАЯ ДОЛЯ ЗЕМЛИ ОТКРЫТА для маха: сетка через метр по всему острову.
	var cells := 0
	var open_n := 0
	var shady := 0
	var spots: Array = []
	var span: int = int(island_radius)
	for ix in range(-span, span + 1):
		for iz in range(-span, span + 1):
			var g: Vector3 = _ground_at(float(ix), float(iz))
			if g == Vector3.ZERO:
				continue
			var s: Dictionary = grid.calm_surface_near(g)
			if s.is_empty() or Vector3(s["nrm"]).y < 0.82:
				continue
			cells += 1
			if plants._shade({"cell": s["cell"], "nrm": s["nrm"]}) > 0.25:
				shady += 1
			elif plants.shut_at(Vector3(s["pos"])) > plants.OPEN_SHUT:
				pass
			else:
				open_n += 1
			if ix % 5 == 0 and iz % 5 == 0 and Vector2(ix, iz).length() < island_radius * 0.6:
				spots.append(Vector3(s["pos"]))
	print("Мох у мака: остров ", world_seed, " сцена ", scene_id, ": ровной земли (где сядет мак) ",
		cells, " точек, открытой для маха ", open_n, " (",
		snappedf(100.0 * float(open_n) / maxf(1.0, float(cells)), 0.1), "%), в тени ", shady)
	var total_born := 0
	var total_runs := 0
	var where: int = int(_arg_num(args, "--spots", 0.0))
	if where > 0:
		gaps = [1.2]
		sows = mini(where, spots.size())
	for gap in gaps:
		for sow in range(sows):
			plants._rng.seed = 20261113 + sow * 7 + int(float(gap) * 100.0)
			for pid in plants.patches.keys():
				plants.remove_at(pid)
			plants.flush_now()
			plants.met_why.clear()
			var was: Vector3i = plants.meet_stats()
			var at: Vector3 = _test_spot() if where <= 0 \
				else Vector3(spots[(sow * 7) % spots.size()])
			if where > 0:
				print("Мох у мака: место ", at.snapped(Vector3.ONE * 0.1), ", закрытость ",
					snappedf(plants.shut_at(at), 0.1), "°")
			var pop: int = plants.plant_at(at, "poppy")
			var seeded := 0
			for i in range(6):
				var a: float = TAU * (float(i) + 0.5 * float(sow)) / 6.0
				var p: Vector3 = at + Vector3(cos(a), 0.0, sin(a)) * float(gap)
				var g: Vector3 = _ground_at(p.x, p.z)
				if "--mature" in args and pop >= 0:
					var centre: Vector3 = plants.patches[pop]["pos"]
					g = grid.calm_surface_near(centre + p - at).get("pos", Vector3.ZERO)
				if g != Vector3.ZERO and plants.plant_at(g, "moss") >= 0:
					seeded += 1
			if "--mature" in args:
				for parent in plants.patches.values():
					parent["m"] = 1.0
					parent["lived"] = plants._state_span(parent, PlantsData.ITEMS[parent["id"]])
				plants._live.clear()
			var first_born := -1.0
			for k in range(int(secs / plants.TICK)):
				plants._tick(plants.TICK)
				if first_born < 0.0 and _plant_count("mosspoppy") > 0:
					first_born = float(k + 1) * plants.TICK
			var met: Vector3i = plants.meet_stats() - was
			var near: Vector3i = plants.meet_pairs_now("moss", "poppy")
			var born: int = _plant_count("mosspoppy")
			if "--mature" in args:
				var outside := 0
				for tuft in plants.patches.values():
					if tuft["id"] != "mosspoppy":
						continue
					var covered := false
					for bush in plants.patches.values():
						if bush["id"] == "poppy" and Vector3(tuft["pos"]).distance_to(bush["pos"]) <= plants._space_of(PlantsData.ITEMS["poppy"], bush["bulk"], false).y:
							covered = true
							break
					if not covered:
						outside += 1
				print("После роста родителей: маха ", born, ", за пределами куста ", outside)
			total_runs += 1
			if born > 0:
				total_born += 1
			print("Мох у мака: зазор ", gap, " м, посев ", sow, ": мак ",
				"посажен" if pop >= 0 else "НЕ ПОСАЖЕН", ", кустов ", _plant_count("poppy"),
				", мха посеяно ", seeded, " → ", _plant_count("moss"), " кочек; касаний ",
				met.x, ", рождений ", met.y, ", отказов ", met.z, " ", plants.met_why,
				"; маха ", born, " кочек", (" (первый на %.1f с)" % first_born)
				if first_born >= 0.0 else "",
				"; в конце кочек у мака в мерке касания ", near.x, ", из них спроси их",
				" сейчас — отказ «тесно» ", near.y, ", «место не открытое» ", near.z)
	print("Мох у мака: мах родился в ", total_born, " прогонах из ", total_runs)


# СТЕНД ВСТРЕЧИ: НАРОЧНО СВОДИМ ЛОЗУ С МХОМ.
#
# Зачем он есть. В обычном саду стык — дело случая, и по нулям в строке выше не
# отличить «не сошлись» от «не работает». Стенд сводит их силой: растит ковёр
# мха, сажает в его середину лозу и смотрит, что вышло на стыках.
#
# ИДЁТ ПОСЛЕДНИМ, когда все прочие замеры сняты: он сносит сад, растит свой и
# сдвигает поток случайности — после него мерить уже нечего.
func _meet_stand() -> void:
	# ПОСЕВ СЛУЧАЙНОСТИ ЗАДАЁМ, как и на стенде лианы: числа встречи надо
	# сравнивать «до» и «после» правки, а на плавающем посеве читаешь шум.
	var args := OS.get_cmdline_user_args()
	plants._rng.seed = 20260829 + int(_arg_num(args, "--meet-sow", 0.0))
	plants.unfold_pace = _arg_num(args, "--unfold-pace", plants.unfold_pace)
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	# ПЕРВЫМ ДЕЛОМ — ПОРОЗНЬ, ОТ ОДНОГО СЕМЕНИ КАЖДЫЙ. «Хаотичнее» не должно
	# незаметно обернуться «быстрее»: у лиамоха и шаг длиннее, и локоть
	# гуляет вдвое сильнее, и к чужому виду он подсаживается вплотную — а всё это
	# снимает препятствия, из-за которых ковёр мха растёт медленнее, чем мог бы.
	# Пара скоростей у обоих одна и та же, значит и пятна должны выйти
	# сопоставимыми; сильно разошлись — крутить надо `spread_rate` третьего вида.
	#
	# ЗАОДНО ТУТ ЖЕ И ЦЕНА В ТРЕУГОЛЬНИКАХ — по тому же прогону. Сравнивать её
	# можно только на РОВЕСНИКАХ: в общем саду кочки разного возраста, а метёлка
	# у молодой ещё не выросла, и «на кочку» вышло бы число ни о чём.
	var solo_moss: Vector2i = _solo_grow("moss", 300)
	var solo_lia: Vector2i = _solo_grow("liamoss", 300)
	print("Стенд встречи, порознь: от одного семени за 45 секунд мха — ",
		solo_moss.x, " кочек, лиамоха — ", solo_lia.x,
		"; числа должны быть одного порядка")
	print("Стенд встречи, порознь: треугольников на кочку у мха ",
		snappedf(float(solo_moss.y) / maxf(1.0, float(solo_moss.x)), 0.1),
		", у лиамоха ",
		snappedf(float(solo_lia.y) / maxf(1.0, float(solo_lia.x)), 0.1),
		" — метёлка стоит дороже одиночной коробочки, и это надо видеть")
	# ЧИСТИМ ЗА СОБОЙ ПЕРЕД САМОЙ ВСТРЕЧЕЙ. Грабли, замеренные тут же: после
	# прогона порознь на месте оставались две с половиной сотни кочек, и лозу в
	# них уже не воткнуть — стенд доложил «лоза НЕ ПОСАЖЕНА», а встреч ноль.
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	plants.flush_now()
	var was: Vector3i = plants.meet_stats()
	var at: Vector3 = _test_spot()
	# ЛОЗУ САЖАЕМ ПЕРВОЙ, А МОХ ВОКРУГ НЕЁ, и порядок тут не мелочь: в готовый
	# ковёр лозу уже не воткнуть — запрет на тесноту не пустит (замерено, стенд
	# докладывал «лоза НЕ ПОСАЖЕНА»). Растут дальше вместе: ковёр доходит до
	# мерки зрелости примерно тогда же, когда плети выбираются с середины наружу.
	var vines: int = 1 if plants.plant_at(at, "vine") >= 0 else 0
	var seeded := 0
	for i in range(8):
		var a: float = TAU * float(i) / 8.0
		if plants.plant_at(at + Vector3(cos(a), 0.0, sin(a)) * 0.45, "moss") >= 0:
			seeded += 1
	for _i in range(460):
		plants._tick(0.15)
	var carpet: int = _plant_count("moss")
	var met: Vector3i = plants.meet_stats() - was
	print("Стенд встречи: посеяно мха ", seeded, ", ковёр дорос до ", carpet,
		" кочек, лоза ", "посажена" if vines > 0 else "НЕ ПОСАЖЕНА", " — ",
		_vine_count(), " звеньев")
	print("Стенд встречи: касаний — ", met.x, ", родилось — ", met.y,
		", сорвалось — ", met.z, " (это `apart`: на стыке заводится одно пятно,",
		" а не кайма); лиамоха ", _plant_count("liamoss"), " кочек")
	# РАЗВОРАЧИВАЕТСЯ ЛИ ГИБРИД САМ, НЕ СПРАШИВАЯ КИСТЬ — её решение 01.10.2026.
	#
	# МИРОВЫЕ ЧАСЫ ЗДЕСЬ СТОЯТ СОВСЕМ: удар получает ноль мирового времени и один
	# лишь ход насоса всплеска. Это ровно то, что бывает в игре на «стоп», когда
	# рука ничего не трогает, — и прежде гибрид в таком саду замирал на первой же
	# кочке («лиамох при появлении не развивается»).
	#
	# МОХ РЯДОМ — СТОРОЖ К ЭТОМУ ЖЕ ЧИСЛУ: запас всплеска есть только у того, кому
	# его дали, и у ковра это восемь посеянных рукой семян с их толчком при
	# посадке. Расти ему тут почти не с чего, и если он пойдёт вровень с гибридом,
	# значит запас растекается не туда.
	var self_lia: int = _plant_count("liamoss")
	var self_moss: int = _plant_count("moss")
	for _i in range(int(plants.BORN_UNFOLD / plants.unfold_pace / 0.15) + 40):
		plants._tick(0.0, plants.TICK)
	print("Стенд встречи: при стоящем времени и без единого мазка лиамох сам",
		" развернулся ", self_lia, " → ", _plant_count("liamoss"), " кочек; мха",
		" рядом ", self_moss, " → ", _plant_count("moss"),
		" — он разворачиваться не должен")
	# А РАСТЁТ ЛИ ОН ДАЛЬШЕ САМ И НЕ СЪЕДАЕТ ЛИ РОДИТЕЛЕЙ. Родившееся на стыке —
	# это одно пятно; всё остальное третий вид должен нажить сам, не убавляя мха.
	var was_born: int = _plant_count("liamoss")
	var was_moss: int = _plant_count("moss")
	for _i in range(300):
		plants._tick(0.15)
	# ЦЕНА КИСТИ РОСТА НА ГУСТОМ САДЕ. Мерить её надо именно здесь: в обычной
	# самопроверке сада полторы сотни растений, и любая цена там кажется нулевой.
	# Кисть при удержании повторяется четырнадцать раз в секунду, поэтому важна
	# не сумма, а цена ОДНОГО мазка — она не должна расти вместе с садом.
	var brush_r: float = _brush_radius() * BURST_REACH
	var live: int = _plant_count("moss") + _plant_count("liamoss")
	# ДВА ЗАМЕРА, И ВТОРОЙ ВАЖНЕЕ. В самой куртине кисть честно накрывает почти
	# весь сад — там от указателя толку нет, работа упирается в число растений
	# под кистью. А вот в стороне от куртины видно, чего он стоит: обход не
	# должен зависеть от того, сколько всего насажено на острове.
	for pass_i in range(2):
		var spot: Vector3 = _ground_at(0.0, 0.0) if pass_i == 0 \
			else _ground_at(9.0, 9.0)
		if spot == Vector3.ZERO:
			continue
		var t_burst: int = Time.get_ticks_usec()
		for _i in range(50):
			plants.burst_at(spot, brush_r)
		print("Кисть роста, ", "в куртине" if pass_i == 0 else "в стороне",
			": сад ", live, " растений, просмотрено ", plants._burst_seen,
			", один мазок ",
			snappedf(float(Time.get_ticks_usec() - t_burst) / 50000.0, 0.001),
			" мс")
	print("Стенд встречи: за 45 секунд лиамоха стало ",
		_plant_count("liamoss"), " кочек (было ", was_born, "), мха ",
		_plant_count("moss"), " (было ", was_moss,
		") — мох убывать не должен вовсе")
	var pods: Vector2i = plants.spore_stats("liamoss")
	print("Стенд встречи: метёлки со спорангиями — на ", pods.x,
		" кочках лиамоха, спорангиев ", pods.y,
		"; ноль значил бы, что кисть не собирается вовсе")

	# ВСТАЁТ ЛИ ВЕСЬ САД, А НЕ ОДНА ЛОЗА (её слово 05.09.2026: «ограничение в 90
	# секунд... это касается ВСЕХ растений — будущих и существующих, гибридов и
	# оригиналов»).
	#
	# Проверка предела (`_grow_limit_check`) идёт по ЧИСТОЙ ЛОЗЕ: мох перед ней
	# снят, а третьего вида там не бывает вовсе. Значит, ни про ковёр, ни про
	# рождающихся на стыке она не говорит ничего.
	#
	# ЧИТАТЬ ЭТУ СТРОКУ НАДО ТАК. Первый срок садом МОЖЕТ ЕЩЁ ПРИБАВЛЯТЬСЯ, и это
	# не поломка, а её решение (05.09.2026): «гибриды не наследуют время, а
	# начинают с нуля». Родившийся на стыке заводит свои девяносто секунд с
	# рождения — значит, после того как родители встали, куртина лиамоха ещё
	# разворачивается. С 01.10.2026 она чаще всего уже развернулась: гибриду
	# даётся вся жизнь разом (`BORN_UNFOLD`), и в стенде он доходит до конца
	# в строке «при стоящем времени и без единого мазка» выше. Но мерка остаётся:
	# рождения бывают и позже, и тогда хвост снова появится.
	# ДОКАЗЫВАЕТСЯ ЗДЕСЬ ДРУГОЕ: что этот хвост КОНЕЧЕН. Гоняем два срока, потом
	# ещё два, и вторая пара обязана совпасть — иначе цепочка встреч тянулась бы
	# без конца, а сад не встал бы никогда.
	var was_all: int = plants.patches.size()
	var was_lia: int = _plant_count("liamoss")
	var t_idle := Time.get_ticks_usec()
	for _i in range(int(2.0 * plants.GROW_SPAN / 0.15)):
		plants._tick(0.15)
	var mid_all: int = plants.patches.size()
	var mid_lia: int = _plant_count("liamoss")
	for _i in range(int(2.0 * plants.GROW_SPAN / 0.15)):
		plants._tick(0.15)
	var idle_ms := float(Time.get_ticks_usec() - t_idle) / 1000.0
	print("Предел роста по всему саду: растений было ", was_all, ", через два",
		" срока ", mid_all, ", ещё через два ", plants.patches.size(),
		" — ПОСЛЕДНИЕ ДВА ОБЯЗАНЫ СОВПАСТЬ (первое может отставать по её решению:",
		" гибрид заводит свои часы с нуля, и его куртина доворачивается после",
		" родителей)")
	print("Предел роста по всему саду: лиамоха ", was_lia, " → ", mid_lia,
		" → ", _plant_count("liamoss"), ", мха ", _plant_count("moss"),
		" (расти не должен вовсе), звеньев лозы ", _vine_count(),
		"; в живых ", plants.live_count(), " — норма ноль")
	print("Предел роста по всему саду: шесть минут тиканья встали в ",
		snappedf(idle_ms, 0.1), " мс — доросший сад кадру ничего не стоит")
	# СТЕНД ЗА СОБОЙ УБИРАЕТ. Он идёт последним, а сад после него остаётся
	# расти в каждом кадре: с полутысячей звеньев и сотнями кочек выход из игры
	# растягивался на минуты.
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	plants.flush_now()


const STORY_BENCH_SECS: float = 420.0

func _story_bench(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--plan="):
			var plan_arg = JSON.parse_string(a.substr(7))
			if plan_arg is Dictionary:
				story.level = story.level.duplicate()
				story.level["plan"] = plan_arg
	var lv: Dictionary = story.level
	var born: String = String(lv["goal"]["born"])
	var need: int = int(lv["goal"].get("count", 1))
	var t_scene := Time.get_ticks_msec()
	_seed_scene()
	if not story.goal_exists(lv):
		_story_draft_bench(args, Time.get_ticks_msec() - t_scene)
		return
	if lv.has("plan"):
		_story_plan_bench(args, Time.get_ticks_msec() - t_scene)
		return
	var centre: Vector3 = story.focus
	var top: float = centre.y
	for c in solid:
		if grid.stone_of(c) > 0.5 and Vector2(grid.seeds[c].x - centre.x,
				grid.seeds[c].z - centre.z).length() < 8.0:
			top = maxf(top, grid.seeds[c].y)
	var out := Vector3(centre.x, 0.0, centre.z).normalized()
	if out == Vector3.ZERO:
		out = Vector3(1, 0, 0)
	var foot := Vector3.ZERO
	for i in range(1, 48):
		var g: Vector3 = _ground_at(centre.x + out.x * 0.25 * float(i),
			centre.z + out.z * 0.25 * float(i))
		if g != Vector3.ZERO and g.y < centre.y + 0.6:
			foot = g
			break
	print("Стенд острова «", lv["name"], "»: обстановка за ",
		Time.get_ticks_msec() - t_scene, " мс, скала над лугом ",
		snappedf(top - centre.y, 0.1), " м, подножие в ",
		snappedf(Vector2(foot.x - centre.x, foot.z - centre.z).length(), 0.1),
		" м от середины скалы")
	if foot == Vector3.ZERO:
		print("Стенд острова: подножия не нашлось — дальше мерить нечего")
		return
	var tries: int = int(_arg_num(args, "--tries", 6.0))
	for at_foot in ["vine", "moss"]:
		if "--games" in args:
			break
		var away: String = "moss" if at_foot == "vine" else "vine"
		for far in [1.0, 2.0, 3.0]:
			var won := 0
			var luck := 0
			var sown := 0
			var won_at := 0.0
			var froze_at := 0.0
			var froze := 0
			for t in range(tries):
				plants.clear_all()
				plants._rng.seed = 20261001 + t
				var touch0: int = plants.meet_stats().x
				var spot: Vector3 = _ground_at(foot.x + out.x * far, foot.z + out.z * far)
				if plants.plant_at(foot, at_foot) < 0 or plants.plant_at(spot, away) < 0:
					continue
				sown += 1
				var secs: float = _story_run(born, need)
				if _plant_count(born) >= need:
					won += 1
					won_at += secs
				else:
					froze += 1
					froze_at += secs
					if plants.meet_stats().x > touch0:
						luck += 1
			print("Стенд острова: у подножия ", at_foot, ", ", away, " в ", far, " м — ",
				born, " родился в ", won, " из ", sown, " посевов",
				(", в среднем на %.0f-й секунде" % (won_at / won)) if won > 0 else "",
				"; без него ", froze, (" (сад замирал к %.0f-й секунде; касались, но не родилось — %d)"
				% [froze_at / froze, luck]) if froze > 0 else "")
	plants.clear_all()
	plants._rng.seed = 20261001
	var mossed: int = plants.plant_at(_ground_at(foot.x + out.x * 3.0, foot.z + out.z * 3.0), "moss")
	story.stock = {"moss": 0}
	for _i in range(int(20.0 / plants.TICK)):
		_story_step()
	var grown: int = _plant_count("moss")
	if mossed >= 0:
		story.unplant(mossed, "moss")
	print("Стенд острова: отмена посадки — мха было ", grown, " кочек, после отмены ",
		_plant_count("moss"), " (норма ноль), семян мха вернулось ", story.stock["moss"])
	for play in [["moss", "vine", 2.0], ["vine", "moss", 3.0]]:
		var far: float = play[2]
		plants.clear_all()
		plants._rng.seed = 20261001
		story.begin()
		var early: bool = story.can_plant("vine")
		story._play()
		var steps: Array = []
		for pick in [[play[0], foot],
				[play[1], _ground_at(foot.x + out.x * far, foot.z + out.z * far)]]:
			if story.can_plant(pick[0]) and plants.plant_at(pick[1], pick[0]) >= 0:
				story.planted(pick[0])
				steps.append(pick[0])
		var again: bool = story.can_plant("vine")
		var secs := 0.0
		while story.state == story.PLAY and secs < STORY_BENCH_SECS:
			_story_step()
			secs += plants.TICK
			if fmod(secs, story.CHECK_EVERY) < plants.TICK:
				story.check()
		var verdict: String = "пройден" if story.state == story.WON else (
			"проигран" + (" (не повезло)" if story.lost_by_luck() else " (не встретились)")
			if story.state == story.LOST else "не решился")
		print("Стенд острова: игра целиком, у подножия ", play[0], ", ", play[1], " в ",
			far, " м — посажено ", steps,
			"" if steps.size() == 2 else " (ОШИБКА: семя не село, ходу верить нельзя)",
			", до разговора сажать ", "можно (ОШИБКА)" if early else "нельзя",
			", третье семя ", "дали (ОШИБКА)" if again else "не дали",
			"; остров ", verdict, " на ", snappedf(secs, 0.1), "-й секунде")


# --- Стенд камеры: приближение к земле (`--zoomcheck`, 03.11.2026) --------------
# Крутит колесо от вида острова до упора двумя законами — прежним (к поворотной
# точке, где бы она ни висела) и нынешним (к земле посреди экрана, `_anchor_to_ground`)
# — и по каждому печатает: за сколько щелчков камера подходит к земле на метр и на
# полметра, как близко подходит вообще и на какую долю щелчок сокращает путь до
# земли в начале и в конце (прежде у самой точки эта доля сходила на нет — это и
# было «слишком сильно замедляется»). Отдельно — что кадр НЕ ДЁРГАЕТСЯ, когда точка
# переезжает: камера до и после, в покое и посреди сглаживания; и что взгляд в небо
# и вдоль горизонта точку не трогает. По умолчанию — первый остров уровня, с него
# открывается игра; `--free` — свободный остров.
func _zoom_check() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if story.active():
		story.begin()
	var start: Array = [target_pivot, target_yaw, target_pitch, target_zoom]
	_zoom_reset(start)
	print("Камера: ", ("остров уровня «%s»" % story.level["name"]) if story.active()
		else "свободный остров")
	# Откуда приближаемся: вид, каким остров открывается, и два положения, в которые
	# рука приводит камеру сама, — панорама в сторону (точка остаётся на прежней
	# высоте, а земля под ней другая) и точка, поднятая Shift-ом.
	var flat := _camera_flat_axes()
	var starts: Array = [
		["вид острова", start],
		["панорама на 4 м вбок", [Vector3(start[0]) + flat.right * 4.0, start[1], start[2], start[3]]],
		["панорама на 4 м вперёд", [Vector3(start[0]) + flat.forward * 4.0, start[1], start[2], start[3]]],
		["точка поднята на 2 м", [Vector3(start[0]) + Vector3.UP * 2.0, start[1], start[2], start[3]]],
	]
	for pick in starts:
		_zoom_reset(pick[1])
		var first: float = _zoom_ground_dist()
		print("Камера, откуда: ", pick[0], " — даль до точки %.1f м, наклон %.0f°, точка на высоте %.2f м; до земли по взгляду %s"
			% [target_zoom, target_pitch, target_pivot.y,
			("%.2f м — земля ПЕРЕД точкой" % first) if first >= 0.0 and first < target_zoom
			else (("%.2f м — точка ВИСИТ перед землёй" % first) if first >= 0.0 else "земли нет")])
		for law in ["прежний", "к земле"]:
			_zoom_reset(pick[1])
			_zoom_law(law)
	# Кадр не дёргается: в покое и посреди сглаживания (камера ещё едет к цели).
	for mode in ["в покое", "посреди сглаживания"]:
		_zoom_reset(start)
		if mode == "посреди сглаживания":
			cur_zoom = target_zoom * 1.4
			cur_pitch = target_pitch + 3.0
			cur_yaw = target_yaw - 5.0
		var eye_t: Vector3 = target_pivot + _view_back(target_pitch, target_yaw) * target_zoom
		var eye_c: Vector3 = cur_pivot + _view_back(cur_pitch, cur_yaw) * cur_zoom
		var pivot_was: Vector3 = target_pivot
		_anchor_to_ground()
		var jump_t: float = eye_t.distance_to(target_pivot + _view_back(target_pitch, target_yaw) * target_zoom)
		var jump_c: float = eye_c.distance_to(cur_pivot + _view_back(cur_pitch, cur_yaw) * cur_zoom)
		print("Камера, переезд точки ", mode, ": точка сдвинулась на %.2f м, камера — на %.4f мм (цель) и %.4f мм (нынешняя) — норма ноль"
			% [pivot_was.distance_to(target_pivot), jump_t * 1000.0, jump_c * 1000.0])
	# Когда точка переезжать НЕ должна: камера высоко над островом смотрит в небо
	# (земли по взгляду нет) и камера смотрит почти вдоль земли (земля по взгляду
	# дальше точки больше чем вполовину). Печатаем, что увидел луч, — иначе «не
	# сдвинулась» могло бы значить «луч упёрся во что-то третье».
	for probe in [["в небо", 25.0, 20.0, 5.0], ["вдоль земли", -6.0, 4.0, 4.0]]:
		_zoom_reset([Vector3(start[0]) + Vector3.UP * float(probe[2]), start[1], probe[1], probe[3]])
		var seen: float = _zoom_ground_dist()
		var reach: float = target_zoom * ANCHOR_REACH + ANCHOR_SPARE
		var pivot_was2: Vector3 = target_pivot
		_anchor_to_ground()
		print("Камера, взгляд ", probe[0], " (наклон %.0f°, даль %.0f м): " % [float(probe[1]), target_zoom],
			("земли по взгляду нет" if seen < 0.0 else "земля по взгляду в %.1f м при пределе переезда %.1f м" % [seen, reach]),
			"; точка сдвинулась на %.2f м — норма ноль" % pivot_was2.distance_to(target_pivot))
	_zoom_reset(start)


# Колесо до упора одним законом: «прежний» — к поворотной точке, «к земле» — с
# переездом точки перед каждым щелчком. Печатает, за сколько щелчков камера
# подходит к земле на метр и на полметра, как близко вообще, на какую долю щелчок
# сокращает путь до земли в начале и в конце и сколько щелчков камера не видела
# земли перед собой (ушла под землю).
func _zoom_law(law: String) -> void:
	# Путь до земли после каждого щелчка (−1 — земли перед камерой нет) и упёрся
	# ли щелчок в ближний предел: такой щелчок обрезан, и его доля не мерка.
	var ground: Array = [_zoom_ground_dist()]
	var capped: Array = [false]
	for _i in range(200):
		if law == "к земле":
			_anchor_to_ground()
		var was: float = target_zoom
		target_zoom = clampf(target_zoom * 0.9, ZOOM_NEAR, ZOOM_FAR)
		ground.append(_zoom_ground_dist())
		capped.append(was * 0.9 < ZOOM_NEAR)
		if is_equal_approx(was, target_zoom):
			break
	var to_one := -1
	var to_half := -1
	var closest := INF
	var blind := 0
	var cuts: Array = []
	for k in range(ground.size()):
		var d: float = ground[k]
		if d < 0.0:
			blind += 1
			continue
		closest = minf(closest, d)
		if to_one < 0 and d <= 1.0:
			to_one = k
		if to_half < 0 and d <= 0.5:
			to_half = k
		if k > 0 and float(ground[k - 1]) > 0.0 and not capped[k]:
			cuts.append(1.0 - d / float(ground[k - 1]))
	print("    закон «", law, "»: до земли на метр — ",
		("за %d щелчков" % to_one) if to_one >= 0 else "НЕ ПОДХОДИТ",
		", на полметра — ", ("за %d" % to_half) if to_half >= 0 else "не подходит",
		"; ближе всего %.2f м; щелчок сокращает путь до земли в начале на %.1f%%, в конце пути на %.1f%%"
		% [closest, float(cuts[0]) * 100.0 if not cuts.is_empty() else 0.0,
		float(cuts[-1]) * 100.0 if not cuts.is_empty() else 0.0],
		"; камера под землёй ", blind, " щелчков")


func _zoom_reset(start: Array) -> void:
	target_pivot = start[0]
	target_yaw = float(start[1])
	target_pitch = float(start[2])
	target_zoom = float(start[3])
	cur_pivot = target_pivot
	cur_yaw = target_yaw
	cur_pitch = target_pitch
	cur_zoom = target_zoom
	_apply_camera()


# Путь от камеры (целевой) до земли по взгляду; −1 — земли перед собой нет.
func _zoom_ground_dist() -> float:
	var back: Vector3 = _view_back(target_pitch, target_yaw)
	var eye: Vector3 = target_pivot + back * target_zoom
	var query := PhysicsRayQueryParameters3D.create(eye, eye - back * 2000.0)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	return -1.0 if result.is_empty() else eye.distance_to(result.position)


func _ui_check_press(button: Button) -> void:
	var at := button.get_global_rect().get_center()
	for down in [true, false]:
		if _ui_check_touch:
			var touch := InputEventScreenTouch.new()
			touch.position = at
			touch.pressed = down
			Input.parse_input_event(touch)
			Input.flush_buffered_events()
		else:
			_ui_check_mouse(MOUSE_BUTTON_LEFT, at, down)


func _ui_check_scroll_to(button: Button) -> void:
	var parent := button.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent is ScrollContainer:
		parent.ensure_control_visible(button)
		await get_tree().process_frame
		await get_tree().process_frame


func _ui_check_roll(roll: RollButton, active: Callable) -> int:
	var passed := 0
	var zoom_before := target_zoom
	var start := roll.index
	for step in [1, -1]:
		for offset in range(1, roll.faces.size() + 1):
			var at := posmod(start + step * offset, roll.faces.size())
			_ui_check_press(roll.next if step > 0 else roll.previous)
			passed += int(roll.face.text == roll.faces[at]["label"] and active.call(at))
	if not _ui_check_touch:
		var point := roll.next.get_global_rect().get_center()
		_ui_check_mouse(MOUSE_BUTTON_WHEEL_DOWN, point, true)
		_ui_check_mouse(MOUSE_BUTTON_WHEEL_DOWN, point, false)
		var at := posmod(start + 1, roll.faces.size())
		passed += int(roll.face.text == roll.faces[at]["label"] and active.call(at))
		point = roll.face.get_global_rect().get_center()
		_ui_check_mouse(MOUSE_BUTTON_WHEEL_UP, point, true)
		_ui_check_mouse(MOUSE_BUTTON_WHEEL_UP, point, false)
		passed += int(roll.face.text == roll.faces[start]["label"] and active.call(start))
	if target_zoom != zoom_before:
		push_error("Колесо над переключателем сдвинуло камеру")
	return passed


func _ui_check(touch: bool, retina: bool) -> void:
	_ui_check_touch = touch
	_ui_check_web = retina and not touch
	get_viewport().size_changed.disconnect(_on_window_resized)
	var sizes := [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1600),
		Vector2i(360, 640), Vector2i(720, 1280), Vector2i(1179, 1989)] if touch else [Vector2i(1152, 648), Vector2i(1366, 768),
		Vector2i(1920, 1080), Vector2i(900, 600), Vector2i(2560, 1440)]
	var densities := [1.0, 1.25, 1.5, 2.0, 2.0, 2.0, 2.0, 2.5, 3.0]
	if _ui_check_web:
		sizes = [Vector2i(1512, 860), Vector2i(1800, 1000), Vector2i(2160, 1200),
			Vector2i(1800, 1200), Vector2i(2560, 1440), Vector2i(3024, 1720),
			Vector2i(3456, 1994), Vector2i(3200, 1800), Vector2i(3840, 2160)]
	print("Проверка ввода: ", "сенсорный экран" if touch else "мышь")
	for index in range(sizes.size()):
		var size: Vector2i = sizes[index]
		_ui_check_density = 3.0 if size.x == 1179 else (1.0 if size.x == 360 else 2.0)
		if _ui_check_web:
			_ui_check_density = densities[index]
		get_window().size = size
		await get_tree().process_frame
		var view: Vector2 = get_viewport().get_visible_rect().size
		var scales: Array = []
		var crossed: Array = []
		var shifted := 0
		for mode in ["свободный", "сюжетный", "свёрнутый"]:
			story.use_level("meet" if mode == "сюжетный" else "")
			menu_open["tools"] = mode != "свёрнутый"
			menu_open["story"] = mode != "свёрнутый"
			ui_scale = _screen_ui_scale()
			await _fit_menu()
			if mode == "сюжетный" and not _portrait_touch_ui():
				story._talk(["Проверочная реплика в две строки длиной, чтобы окно разговора вышло обычного размера."],
					[["дальше", story._talk_close]])
			await get_tree().process_frame
			await get_tree().process_frame
			scales.append(ui_scale)
			var panel_before: Rect2 = story.panel_rect()
			var build_before := build_label.get_global_rect()
			_toggle_menu("hint")
			await get_tree().process_frame
			shifted += int(panel_before != story.panel_rect())
			shifted += int(build_before != build_label.get_global_rect())
			_toggle_menu("hint")
			if mode == "сюжетный" and not _portrait_touch_ui():
				var talk_before: Rect2 = story.talk_rect()
				for key in ["tools", "time", "story"]:
					_toggle_menu(key)
					await get_tree().process_frame
					shifted += int(talk_before != story.talk_rect())
					_toggle_menu(key)
			await get_tree().process_frame
			var build_size: Vector2 = build_label.get_combined_minimum_size()
			var rects: Dictionary = {
				"подсказка": Rect2(hint_label.position, hint_label.get_combined_minimum_size())
					if hint_label.visible else Rect2(),
				"номер сборки": Rect2(Vector2(view.x + build_label.offset_right - build_size.x,
					build_label.offset_top), build_size),
				"панель острова": story.panel_rect(),
				"инструменты": toolbar_panel.get_global_rect(),
				"время": time_panel.get_global_rect(),
			}
			if mode == "сюжетный":
				rects["разговор"] = story.talk_rect()
				var goal_hud: VBoxContainer = story._goal_hud
				rects["название и цель"] = goal_hud.get_global_rect()
				var story_body: VBoxContainer = menu_bodies["story"]
				var levels: VBoxContainer = story_body.get_node("LevelList")
				var toggle: Button = story_body.get_node("LevelsToggle")
				var closed_before := not levels.visible
				var closed_icon := toggle.icon
				await _ui_check_scroll_to(toggle)
				_ui_check_press(toggle)
				await get_tree().process_frame
				await get_tree().process_frame
				var expanded: Rect2 = story.panel_rect()
				var goal_expanded := goal_hud.get_global_rect()
				var arrow_after := closed_icon != null and toggle.icon != null and toggle.icon != closed_icon
				if not is_equal_approx(expanded.end.x, view.x - 12.0):
					push_error("Раскрытый список уровней сдвинул правый край меню")
				var count := levels.get_child_count() if levels.is_visible_in_tree() else 0
				for key in rects:
					var rect: Rect2 = goal_expanded if key == "название и цель" else rects[key]
					if key != "панель острова" and expanded.intersects(rect):
						crossed.append("раскрытые уровни и %s" % key)
				await _ui_check_scroll_to(toggle)
				_ui_check_press(toggle)
				print("Уровни: скрыты при старте ", closed_before, "; раскрыто ", count,
					"; свёрнуты после нажатия ", not levels.visible)
				await get_tree().process_frame
				await get_tree().process_frame
				_ui_check_press(menu_folds["story"])
				await get_tree().process_frame
				await get_tree().process_frame
				var goal_stays := goal_hud.is_visible_in_tree() and not story_body.visible
				var goal_fits := Rect2(Vector2.ZERO, view).encloses(goal_hud.get_global_rect())
				var visible_lines := goal_hud.get_children().filter(
					func(line: Control): return line.visible).size()
				_ui_check_press(menu_folds["story"])
				var goal_ok := goal_stays and goal_fits and visible_lines == 2
				print("Цель снаружи меню: ", goal_ok, "; строк ", visible_lines,
					"; стрелка после «Уровни»: ", arrow_after)
				if not goal_ok or not arrow_after:
					push_error("Цель или стрелка меню не прошли проверку")
				story._talk_close()
				if _portrait_touch_ui():
					await get_tree().process_frame
					await get_tree().process_frame
					story._talk(["Проверочная реплика в две строки длиной, чтобы окно разговора вышло обычного размера."],
						[["дальше", story._talk_close]])
					await get_tree().process_frame
					await get_tree().process_frame
					var talk: Rect2 = story.talk_rect()
					var tools: Rect2 = rects["инструменты"]
					var clock: Rect2 = rects["время"]
					var bottom: float = view.y - 12.0
					var along_bottom := is_equal_approx(talk.end.y, bottom) \
						and is_equal_approx(tools.end.y, bottom) and is_equal_approx(clock.end.y, bottom)
					var centre_clear := minf(talk.position.y, minf(tools.position.y, clock.position.y)) > view.y * 0.5
					print("Нижний ряд: ", along_bottom, "; центр свободен: ", centre_clear,
						"; ширина разговора ", talk.size.x)
					if not Rect2(Vector2.ZERO, view).encloses(talk) \
							or tools.end.x > talk.position.x or talk.end.x > clock.position.x \
							or not along_bottom or not centre_clear:
						push_error("Три окна не уместились вдоль нижнего края")
					var menu: Button = menu_folds["story"]
					var menu_fits := Rect2(Vector2.ZERO, view).encloses(menu.get_global_rect())
					_ui_check_press(menu)
					await get_tree().process_frame
					var menu_closed := not story_body.visible and menu.is_visible_in_tree()
					_ui_check_press(menu)
					await get_tree().process_frame
					await _ui_check_scroll_to(toggle)
					_ui_check_press(toggle)
					await get_tree().process_frame
					var opens_during_talk: bool = menu_fits and menu_closed and levels.is_visible_in_tree() \
						and story.talk_rect() == talk and not story.panel_rect().intersects(talk)
					print("Меню и список уровней доступны во время разговора: ", opens_during_talk)
					if not opens_during_talk:
						push_error("На узком экране разговор скрывает меню или мешает открыть уровни")
					_ui_check_press(toggle)
					story._talk_close()
			if mode == "свободный":
				var first: Button = menu_titles["tools"]
				var fold: Button = menu_folds["tools"]
				var first_rect := first.get_global_rect()
				var fold_rect := fold.get_global_rect()
				var aligned := first_rect.position.y == fold_rect.position.y
				aligned = aligned and first_rect.end.x <= fold_rect.position.x
				var signs := first.text.begins_with("[-] ")
				var plant_buttons := 0
				for id in ["vine", "poppy", "moss"]:
					var tier: int = PlantsData.ITEMS[id]["tier"]
					if not branch_headers.has(tier) and tool_buttons.has(id):
						if tool_buttons[id].is_visible_in_tree():
							plant_buttons += 1
				print("Растения без заголовков одиночных ярусов: ", plant_buttons, " из 3")
				if plant_buttons != 3:
					push_error("Одиночный ярус потерял кнопку растения или сохранил заголовок")
				var turns := _ui_check_roll(speed_roll,
					func(i: int) -> bool:
						return time_scale == SPEEDS[i]["value"] and plants.time_scale == time_scale)
				turns += _ui_check_roll(weather_roll,
					func(i: int) -> bool: return weather.weather_id == WeatherScript.WEATHERS[i]["id"])
				turns += _ui_check_roll(quality_roll,
					func(i: int) -> bool: return quality.level == i)
				var faces := SPEEDS.size() + WeatherScript.WEATHERS.size() + QualityScript.LEVELS.size()
				var expected_turns := 2 * faces + (0 if touch else 6)
				print("Переключения времени, погоды и качества: ", turns, " из ", expected_turns)
				if turns != expected_turns:
					push_error("Переключатели не прошли полный круг в обе стороны")
				_ui_check_press(first)
				var group_closed := first.text.begins_with("[+] ")
				await get_tree().process_frame
				await get_tree().process_frame
				_ui_check_press(first)
				await get_tree().process_frame
				await get_tree().process_frame
				_ui_check_press(fold)
				await get_tree().process_frame
				await get_tree().process_frame
				var header_hidden := not first.visible
				_ui_check_press(fold)
				await get_tree().process_frame
				await get_tree().process_frame
				var tools_ok := aligned and signs and group_closed and header_hidden and first.visible
				print("Первая строка инструментов: ", tools_ok, "; зазор до значка ",
					fold_rect.position.x - first_rect.end.x)
				if not tools_ok:
					push_error("Заголовок и значок панели инструментов не прошли проверку")
				var start_tool := current_tool
				await _ui_check_scroll_to(tool_buttons["ground"])
				_ui_check_press(tool_buttons["ground"])
				var brush_turns := 0
				for test in [
					[brush_roll, func(i: int) -> bool: return brush == BRUSHES[i]["width"]],
					[erase_roll, func(i: int) -> bool: return erase_brush == BRUSHES[i]["width"]],
					[grow_roll, func(i: int) -> bool: return grow_brush == BRUSHES[i]["width"]],
					[blur_roll, func(i: int) -> bool: return blur_brush == BRUSHES[i]["width"]],
				]:
					await _ui_check_scroll_to(test[0].next)
					brush_turns += _ui_check_roll(test[0], test[1])
				var expected_brush_turns := 8 * BRUSHES.size() + (0 if touch else 8)
				print("Переключения ширин кистей: ", brush_turns, " из ", expected_brush_turns)
				if brush_turns != expected_brush_turns:
					push_error("Ширина кисти не прошла полный круг в обе стороны")
				await _ui_check_scroll_to(mode_buttons[2])
				_ui_check_press(mode_buttons[2])
				var blur_chosen := current_tool == "smooth" and not tool_buttons.has("smooth") and mode_buttons[2].text == "[размыть]"
				await _ui_check_scroll_to(mode_buttons[1])
				_ui_check_press(mode_buttons[1])
				var erase_chosen := current_tool == "ground" and erase_mode and mode_buttons[1].text == "[снять]"
				await _ui_check_scroll_to(mode_buttons[0])
				_ui_check_press(mode_buttons[0])
				var place_chosen := current_tool == "ground" and not erase_mode and mode_buttons[0].text == "[класть]"
				var modes_passed := int(blur_chosen) + int(erase_chosen) + int(place_chosen)
				print("Прямой выбор режима: ", modes_passed, " из 3")
				if modes_passed != 3:
					push_error("Не все режимы выбрались отдельными кнопками")
				var previous_speed := time_scale
				await _ui_check_scroll_to(tool_buttons["grow"])
				_ui_check_press(tool_buttons["grow"])
				var grow_chosen := current_tool == "grow" and time_scale == previous_speed
				print("«Рост» выбирается без остановки времени: ", grow_chosen)
				if not grow_chosen:
					push_error("Кнопка «Рост» не выбралась или изменила скорость времени")
				_select_tool(start_tool)
				var menu_expected_right := view.x - 12.0
				var expanded_rect: Rect2 = story.panel_rect()
				var expanded_size := expanded_rect.size
				_ui_check_press(menu_folds["story"])
				await get_tree().process_frame
				await get_tree().process_frame
				var collapsed_rect: Rect2 = story.panel_rect()
				var collapsed_size := collapsed_rect.size
				_ui_check_press(menu_folds["story"])
				await get_tree().process_frame
				await get_tree().process_frame
				var reopened_rect: Rect2 = story.panel_rect()
				var reopened_size := reopened_rect.size
				var right_ok := [expanded_rect, collapsed_rect, reopened_rect].all(
					func(rect: Rect2): return is_equal_approx(rect.end.x, menu_expected_right))
				print("Правый край «Меню» при открытии и сворачивании: ", right_ok)
				if not right_ok:
					push_error("«Меню» ушло с правого края")
				print("Размер меню: ", expanded_size, " → ", collapsed_size, " → ", reopened_size)
				if collapsed_size.x >= expanded_size.x or collapsed_size.y >= expanded_size.y \
						or reopened_size != expanded_size:
					push_error("Меню не вернулось к размеру своего содержимого")
			var names: Array = rects.keys()
			if _portrait_touch_ui() or _ui_check_web:
				for key in ["инструменты", "время"]:
					if not Rect2(Vector2.ZERO, view).encloses(rects[key]):
						push_error("За границей экрана: %s" % key)
			for i in range(names.size()):
				for j in range(i + 1, names.size()):
					var a: Rect2 = rects[names[i]]
					var b: Rect2 = rects[names[j]]
					if a.has_area() and b.has_area() and a.intersects(b):
						crossed.append("%s: %s и %s" % [mode, names[i], names[j]])
		if _portrait_touch_ui() and not crossed.is_empty():
			push_error("Панели перекрылись на узком экране")
		if _ui_check_web:
			print("В браузере при плотности ", _ui_check_density, " мелкий шрифт ",
				ui_px(UI_FONT_SMALL), " пкс, в точках страницы ", ui_px(UI_FONT_SMALL) / _ui_check_density)
			if ui_px(UI_FONT_SMALL) < roundi(UI_FONT_SMALL * _ui_check_density) \
					or scales[0] != scales[1] or scales[0] != scales[2] \
					or not crossed.is_empty() or shifted != 0:
				push_error("Нарушена раскладка меню в браузере")
		print("Меню при окне ", int(view.x), "×", int(view.y), ": масштаб — свободный ",
			scales[0], ", сюжетный ", scales[1], ", со свёрнутым списком ", scales[2],
			"; сдвигов при открытии и закрытии ", shifted, "; наложений ", crossed.size(),
			(" — " + ", ".join(crossed)) if not crossed.is_empty() else "")
	if _ui_check_web:
		await _ui_check_web_quality()
	if not touch:
		await _ui_check_photo()
	story.use_level("")
	menu_open["tools"] = true
	menu_open["story"] = false


func _ui_check_web_quality() -> void:
	var passed := 0
	var samples := [
		[0, 16667, 720, true, false],
		[0, 32000, 340, true, true],
		[1, 32000, 340, true, false],
		[1, 50000, 220, true, true],
		[1, 600000, 45, true, true],
		[0, 60000, 220, false, false],
		[0, 3000000, 20, true, false],
	]
	for test in samples:
		var probe := QualityScript.new()
		probe.level = test[0]
		var dropped := false
		for i in range(test[2]):
			if probe._web_slow(1000000 + i * test[1], test[3]):
				dropped = true
				break
		passed += int(dropped == test[4])
		probe.free()
	print("Самовыбор по времени кадра в браузере — ", passed, " из ", samples.size())
	if passed != samples.size():
		push_error("Нарушен самовыбор качества по времени кадра в браузере")
	var window := get_window()
	window.size = Vector2i(3024, 1720)
	_ui_check_density = 2.0
	quality._web_desktop = true
	quality.try_level(0)
	story.use_level("meet")
	menu_open["tools"] = true
	ui_scale = _screen_ui_scale()
	await _fit_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	var high := window.msaa_3d
	_ui_check_press(quality_roll.previous)
	await get_tree().process_frame
	await get_tree().process_frame
	var view := window.get_visible_rect().size
	var low_ok: bool = quality.level == 2 and view == Vector2(1512, 860) and ui_px(UI_FONT_SMALL) == 11
	var target: Vector2 = quality_roll.next.get_global_rect().get_center() * Vector2(window.size) / view
	_ui_check_mouse(MOUSE_BUTTON_LEFT, target, true)
	_ui_check_mouse(MOUSE_BUTTON_LEFT, target, false)
	await get_tree().process_frame
	await get_tree().process_frame
	var back_ok: bool = quality.level == 0 and window.get_visible_rect().size == Vector2(window.size) \
		and window.msaa_3d == high and ui_px(UI_FONT_SMALL) == 22
	print("Качество в браузере — уменьшение ", low_ok, ", возврат щелчком ", back_ok)
	if not (low_ok and back_ok):
		push_error("При смене качества потерян размер окна, шрифт или нажатие мышью")
	quality.try_level(0)
	quality._web_desktop = false


func _ui_check_photo() -> void:
	story.use_level("meet")
	await _fit_menu()
	story._talk(["Проверка фоторежима."], [["дальше", story._talk_close]])
	await get_tree().process_frame
	var at := get_viewport().get_visible_rect().get_center()
	frame_node.show()
	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, at, true)
	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, at, false)
	var hidden := photo_mode and not toolbar_layer.visible and not hint_layer.visible
	hidden = hidden and not story._talk_layer.visible and not frame_node.visible

	var before := target_pivot
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(30, 0)
	drag.position = at + drag.relative
	drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, at, true)
	get_viewport().push_input(drag)
	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, drag.position, false)
	var moved := photo_mode and not panning and target_pivot != before

	_ui_check_mouse(MOUSE_BUTTON_LEFT, at, true)
	var locked := not held
	_ui_check_mouse(MOUSE_BUTTON_LEFT, at, false)
	await _fit_menu()
	var stayed_hidden: bool = not toolbar_layer.visible and not hint_layer.visible and not story._talk_layer.visible

	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, at, true)
	_ui_check_mouse(MOUSE_BUTTON_MIDDLE, at, false)
	var restored: bool = not photo_mode and toolbar_layer.visible and hint_layer.visible and story._talk_layer.visible
	print("Фоторежим: скрыто ", hidden, "; камера ", moved, "; кисть выключена ", locked,
		"; после подгонки скрыто ", stayed_hidden, "; панели вернулись ", restored)
	if not (hidden and moved and locked and stayed_hidden and restored):
		push_error("Фоторежим не прошёл проверку мышью")


func _ui_check_mouse(button: MouseButton, at: Vector2, down: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = button
	click.position = at
	click.global_position = at
	click.pressed = down
	get_viewport().push_input(click)


func _story_draft_bench(args: PackedStringArray, set_ms: int) -> void:
	var lv: Dictionary = story.level
	var centre: Vector3 = story.focus
	print("Стенд острова «", lv["name"], "»: заготовка — гибрида «", story.goal_name(),
		"» в игре ещё нет; обстановка за ", set_ms, " мс")
	_audit_surface()
	var poppy: Dictionary = PlantsData.ITEMS["poppy"]
	var seen := 0
	var sits := 0
	var open := 0
	var high := 0
	var folds := 0
	var top: float = -INF
	for ix in range(-12, 13):
		for iz in range(-12, 13):
			if Vector2(ix, iz).length() * 0.33 > 4.0:
				continue
			var g: Vector3 = _ground_at(centre.x + ix * 0.33, centre.z + iz * 0.33)
			if g == Vector3.ZERO:
				continue
			var spot: Dictionary = grid.calm_surface_near(g)
			if spot.is_empty():
				continue
			seen += 1
			if grid.cavity_of(int(spot["cell"])) > 0.25:
				folds += 1
			if not plants._fits_surface(spot["nrm"], poppy):
				continue
			sits += 1
			if plants._shade({"cell": spot["cell"], "nrm": spot["nrm"]}) < 0.2:
				open += 1
			if Vector3(spot["pos"]).y > centre.y + 1.0:
				high += 1
				top = maxf(top, Vector3(spot["pos"]).y - centre.y)
	print("Стенд острова: в круге 4 м — мест ", seen, ", мак сядет на ", sits,
		", из них открыто ", open, ", выше метра над лугом ", high,
		(" (самое высокое +%.1f м)" % top) if high > 0 else "", "; складок под мох ", folds)
	var line_from: Array = lv["plan"]["right"][1]
	var line_to: Array = lv["plan"]["right"][0]
	var a2 := Vector2(float(line_from[1]), float(line_from[2]))
	var b2 := Vector2(float(line_to[1]), float(line_to[2]))
	var heights: Array = []
	for k in range(int(ceil((a2.distance_to(b2) + 3.0) / 0.5)) + 1):
		var p: Vector2 = a2 + (b2 - a2).normalized() * (0.5 * float(k) - 1.0)
		var g: Vector3 = _ground_at(p.x, p.y)
		heights.append("%+.1f" % (g.y - centre.y) if g != Vector3.ZERO else "—")
	print("Стенд острова: разрез по верному ходу, от второго семени к первому шагом 0.5 м",
		" (начало за метр до второго): ", " ".join(heights))
	var tries: int = int(_arg_num(args, "--tries", 6.0))
	for way in ["right", "wrong"]:
		var plan: Array = lv["plan"][way]
		var sown := 0
		var near := 0
		var best: float = INF
		var lines: Array = []
		for t in range(tries):
			plants.clear_all()
			plants._rng.seed = 20261005 + t
			var ids: Array = []
			for pick in plan:
				var at: Vector3 = _story_spot(pick, poppy)
				if at == Vector3.ZERO or plants.plant_at(at, String(pick[0])) < 0:
					if t == 0:
						print("Стенд острова: ОШИБКА — ", pick[0], " не сел у ", pick,
							" (земля ", "не найдена" if at == Vector3.ZERO else _spot_text(at), ")")
					break
				ids.append(String(pick[0]))
			if ids.size() < 2:
				continue
			sown += 1
			var met: Dictionary = _story_approach(ids[0], ids[1])
			var gap: float = float(met["gap"])
			best = minf(best, gap)
			if gap <= 0.3:
				near += 1
			if met.has("at"):
				var spot: Dictionary = grid.calm_surface_near(met["at"])
				if not spot.is_empty():
					lines.append("%.0f см на +%.1f м, %s, тень %.2f" % [gap * 100.0,
						Vector3(spot["pos"]).y - centre.y,
						"ровно" if plants._fits_surface(spot["nrm"], poppy) else "круто",
						plants._shade({"cell": spot["cell"], "nrm": spot["nrm"]})])
		print("Стенд острова: ход «", "верный" if way == "right" else "неверный", "» ",
			plan, " — посажено в ", sown, " из ", tries, ", сошлись ближе 30 см в ",
			near, (", ближе всего %.0f см" % (best * 100.0)) if best < INF else "",
			"; по посевам: ", "; ".join(lines))


func _story_plan_bench(args: PackedStringArray, set_ms: int) -> void:
	var lv: Dictionary = story.level
	var born: String = String(lv["goal"]["born"])
	var need: int = int(lv["goal"].get("count", 1))
	var stage: int = int(lv["goal"].get("stage", 1))
	var centre: Vector3 = story.focus
	var poppy: Dictionary = PlantsData.ITEMS["poppy"]
	var tries: int = int(_arg_num(args, "--tries", 6.0))
	var only: Array = []
	for a in args:
		if a.begins_with("--ways="):
			only = Array(a.substr(7).split(","))
	print("Стенд острова «", lv["name"], "»: гибрид «", story.goal_name(),
		"» в игре есть, ходы ", lv["plan"], "; обстановка за ", set_ms, " мс")
	_audit_surface()
	var line_from: Array = lv["plan"]["right"][1]
	var line_to: Array = lv["plan"]["right"][0]
	var a2 := Vector2(float(line_from[1]), float(line_from[2]))
	var b2 := Vector2(float(line_to[1]), float(line_to[2]))
	var heights: Array = []
	for k in range(int(ceil((a2.distance_to(b2) + 3.0) / 0.5)) + 1):
		var at2: Vector2 = a2 + (b2 - a2).normalized() * (0.5 * float(k) - 1.0)
		var g: Vector3 = _ground_at(at2.x, at2.y)
		heights.append("%+.1f" % (g.y - centre.y) if g != Vector3.ZERO else "—")
	print("Стенд острова: разрез по верному ходу, от второго семени к первому шагом 0.5 м",
		" (начало за метр до второго): ", " ".join(heights))
	var ways: Array = ["right", "wrong"]
	for pick in lv["plan"]["right"]:
		if pick.size() >= 4 and String(pick[3]) == "top":
			ways.insert(1, "edge")
	if not only.is_empty():
		ways = ways.filter(func(w): return only.has(w))
	for way in ways:
		var plan: Array = lv["plan"]["right" if way == "edge" else way]
		var sown := 0
		var won := 0
		var won_at := 0.0
		var froze := 0
		var froze_at := 0.0
		var luck := 0
		var lines: Array = []
		for t in range(tries):
			plants.clear_all()
			plants._next = 1
			plants._rng.seed = 20261005 + t
			var touch0: int = plants.meet_stats().x
			var shut0: int = plants.meet_shut()
			plants.met_why.clear()
			var ok := true
			for pick in plan:
				var at: Vector3 = _story_spot(pick, poppy)
				if way == "edge" and pick.size() >= 4 and String(pick[3]) == "top":
					at = _story_edge_spot(pick, plan, poppy)
				if at == Vector3.ZERO or plants.plant_at(at, String(pick[0])) < 0:
					ok = false
					break
			if not ok:
				continue
			sown += 1
			var secs: float = _story_run(born, need, stage)
			var touches: int = plants.meet_stats().x - touch0
			if stage > 1:
				var pairs: Vector3i = plants.meet_pairs_now("liapoppy", "mosspoppy")
				var gap := INF
				for a in plants.patches.values():
					if a["id"] != "liapoppy":
						continue
					for b in plants.patches.values():
						if b["id"] == "mosspoppy":
							gap = minf(gap, Vector3(a["pos"]).distance_to(b["pos"]))
				print("  посев ", t + 1, ": лиамак ", _plant_count("liapoppy"),
					", мах ", _plant_count("mosspoppy"), ", лимах ", _plant_count(born),
					", пар ", pairs.x, ", ближайшие родители ", snappedf(gap, 0.01), " м")
			if _plant_count(born, stage) >= need:
				won += 1
				won_at += secs
				var where: float = -INF
				var low: float = 0.0
				for pid in plants.patches:
					var q: Dictionary = plants.patches[pid]
					if String(q["id"]) == born and not plants.patches.has(int(q.get("from", -1))):
						where = maxf(where, Vector3(q["pos"]).y - centre.y)
						low = plants.shut_at(Vector3(q["pos"]))
				lines.append("на %.0f-й с, +%.1f м, закрыто %.0f°, касаний %d, отказов по месту %d"
					% [secs, where, low, touches, plants.meet_shut() - shut0])
			else:
				froze += 1
				froze_at += secs
				if touches > 0:
					luck += 1
				var gap: float = INF
				var meet_at := Vector3.ZERO
				var a_id: String = String(plan[0][0])
				var b_id: String = String(plan[1][0])
				for pa in plants.patches:
					if String(plants.patches[pa]["id"]) != a_id:
						continue
					for pb in plants.patches:
						if String(plants.patches[pb]["id"]) == b_id:
							var d: float = Vector3(plants.patches[pa]["pos"]).distance_to(
								plants.patches[pb]["pos"])
							if d < gap:
								gap = d
								meet_at = (Vector3(plants.patches[pa]["pos"])
									+ Vector3(plants.patches[pb]["pos"])) * 0.5
				var shut_s: String = ""
				if meet_at != Vector3.ZERO:
					shut_s = " на %+.1f м, закрыто %.0f°" % [meet_at.y - centre.y,
						plants.shut_at(meet_at)]
				lines.append("нет, сад замер к %.0f-й с, касаний %d, отказов по месту %d, ближе всего %.0f см%s"
					% [secs, touches, plants.meet_shut() - shut0, gap * 100.0, shut_s])
		print("Стенд острова: ход «", {"right": "верный", "edge": "верный, мак у края",
			"wrong": "неверный"}[way], "» ",
			plan, " — посажено в ", sown, " из ", tries, ", ", born,
			(" достиг ступени %d в " % stage) if stage > 1 else " родился в ", won,
			(", в среднем на %.0f-й секунде" % (won_at / won)) if won > 0 else "",
			"; без него ", froze,
			(" (сад замирал к %.0f-й секунде; касались, но не родилось — %d)"
				% [froze_at / froze, luck]) if froze > 0 else "",
			"; по посевам: ", "; ".join(lines))
	for way in ["right", "wrong"]:
		if not only.is_empty():
			break
		var verdicts: Array = []
		for t in range(3):
			plants.clear_all()
			plants._next = 1
			plants._rng.seed = 20261005 + t
			story.begin()
			story._play()
			var steps: Array = []
			for pick in lv["plan"][way]:
				var at: Vector3 = _story_spot(pick, poppy)
				if story.can_plant(String(pick[0])) and at != Vector3.ZERO \
						and plants.plant_at(at, String(pick[0])) >= 0:
					story.planted(String(pick[0]))
					steps.append(String(pick[0]))
			var secs := 0.0
			while story.state == story.PLAY and secs < STORY_BENCH_SECS:
				_story_step()
				secs += plants.TICK
				if fmod(secs, story.CHECK_EVERY) < plants.TICK:
					story.check()
			var verdict: String = "пройден" if story.state == story.WON else (
				"проигран" + (" (место не то)" if story.lost_by_place()
					else (" (не повезло)" if story.lost_by_luck() else " (не встретились)"))
				if story.state == story.LOST else "не решился")
			verdicts.append("%s на %.1f-й с%s" % [verdict, secs,
				"" if steps.size() == lv["plan"][way].size()
					else " (ОШИБКА: семя не село, ходу верить нельзя)"])
		print("Стенд острова: игра целиком, ход «", "верный" if way == "right"
			else "неверный", "», посевы как у первых трёх выше — ", "; ".join(verdicts))


func _story_edge_spot(pick: Array, plan: Array, poppy: Dictionary) -> Vector3:
	var toward := Vector2.ZERO
	for other in plan:
		if other != pick:
			toward = Vector2(float(other[1]), float(other[2]))
	var centre_y: float = story.focus.y
	var best := Vector3.ZERO
	var best_d: float = INF
	for ix in range(-5, 6):
		for iz in range(-5, 6):
			var g: Vector3 = _ground_at(float(pick[1]) + ix * 0.3, float(pick[2]) + iz * 0.3)
			if g == Vector3.ZERO:
				continue
			var spot: Dictionary = grid.calm_surface_near(g)
			if spot.is_empty() or not plants._fits_surface(spot["nrm"], poppy):
				continue
			var at: Vector3 = spot["pos"]
			if at.y < centre_y + 1.5:
				continue
			var d: float = Vector2(at.x, at.z).distance_to(toward)
			if d < best_d:
				best_d = d
				best = at
	return best


func _story_spot(pick: Array, poppy: Dictionary) -> Vector3:
	var x: float = float(pick[1])
	var z: float = float(pick[2])
	if pick.size() >= 4 and String(pick[3]) == "exact":
		var ground: Vector3 = _ground_at(x, z)
		return Vector3(x, ground.y + 0.15, z) if ground != Vector3.ZERO else Vector3.ZERO
	if pick.size() < 4 or String(pick[3]) != "top":
		return _ground_at(x, z)
	var best := Vector3.ZERO
	for ix in range(-5, 6):
		for iz in range(-5, 6):
			var g: Vector3 = _ground_at(x + ix * 0.3, z + iz * 0.3)
			if g == Vector3.ZERO:
				continue
			var spot: Dictionary = grid.calm_surface_near(g)
			if spot.is_empty() or not plants._fits_surface(spot["nrm"], poppy):
				continue
			if best == Vector3.ZERO or Vector3(spot["pos"]).y > best.y:
				best = spot["pos"]
	return best


func _story_approach(a: String, b: String) -> Dictionary:
	var out: Dictionary = {"gap": INF}
	var secs := 0.0
	var probe := 0.0
	while secs < STORY_BENCH_SECS:
		_story_step()
		secs += plants.TICK
		probe += plants.TICK
		if probe < 1.0 and plants.live_count() > 0:
			continue
		probe = 0.0
		var ones: Array = []
		var twos: Array = []
		for pid in plants.patches:
			var id: String = plants.patches[pid]["id"]
			if id == a:
				ones.append(plants.patches[pid]["pos"])
			elif id == b:
				twos.append(plants.patches[pid]["pos"])
		for p in ones:
			for q in twos:
				var d: float = Vector3(p).distance_to(q)
				if d < float(out["gap"]):
					out["gap"] = d
					out["at"] = (Vector3(p) + Vector3(q)) * 0.5
					out["secs"] = secs
		if plants.live_count() == 0:
			break
	return out


func _story_run(born: String, need: int, stage: int = 1) -> float:
	var secs := 0.0
	while secs < STORY_BENCH_SECS:
		_story_step()
		secs += plants.TICK
		if _plant_count(born, stage) >= need or plants.live_count() == 0:
			break
	return secs


func _story_step() -> void:
	var gift: float = 0.0
	if plants._burst_left > 0.0:
		plants._burst_left -= plants.TICK
		gift = plants.TICK
	plants._tick(plants.TICK, gift)


func _join_bench(args: PackedStringArray) -> void:
	var busy: float = _load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01),
		"× — " + ("ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ" if busy > LOAD_ALARM
			else "замерам можно верить"))
	var lv: Dictionary = story.level
	if not lv.has("plan"):
		print("Стенд стыков: у острова нет ходов в карточке — мерить нечего")
		return
	_seed_scene()
	_flush_chunks()
	var poppy: Dictionary = PlantsData.ITEMS["poppy"]
	var sow: int = int(_arg_num(args, "--sow", 1.0))
	plants.clear_all()
	plants._next = 1
	plants._rng.seed = 20261005 + sow
	var plan: Array = lv["plan"]["right"]
	for pick in plan:
		var at: Vector3 = _story_spot(pick, poppy)
		if "--edge" in args and pick.size() >= 4 and String(pick[3]) == "top":
			at = _story_edge_spot(pick, plan, poppy)
		if at == Vector3.ZERO or plants.plant_at(at, String(pick[0])) < 0:
			print("Стенд стыков: семя ", pick[0], " не село — мерить нечего")
			return
	plants.joint_probe = true
	plants.unfold_pace = _arg_num(args, "--unfold-pace", plants.unfold_pace)
	plants.flush_now()
	plants.built_reset()
	plants.beats_lost = 0
	var born: String = String(lv["goal"]["born"])
	var secs: float = _arg_num(args, "--secs", 200.0)
	var after: float = _arg_num(args, "--after", 70.0)
	var born_at: float = -1.0
	var frames: int = int(secs * 60.0)
	var top: Dictionary = {}
	var frame_top: float = 0.0
	var frames_full: int = 0
	var frames_run: int = 0
	var unfold_built: int = 0
	var unfold_ms: float = 0.0
	var unfold_top: float = 0.0
	var unfold_full: int = 0
	var unfold_frames: int = 0
	var queue_sum: float = 0.0
	var long_drain: int = 0
	var long_beat: int = 0
	var beat_sum: float = 0.0
	var done_at: float = -1.0
	var buckets: Dictionary = {}
	for i in range(frames):
		var tf: int = Time.get_ticks_usec()
		var built0: int = plants.built_all
		var built_ms0: float = plants.built_ms
		plants._process(1.0 / 60.0)
		var spent: float = float(Time.get_ticks_usec() - tf) / 1000.0
		frames_run += 1
		frame_top = maxf(frame_top, spent)
		if spent > 16.7:
			frames_full += 1
		if born_at >= 0.0:
			unfold_frames += 1
			unfold_built += plants.built_all - built0
			unfold_ms += plants.built_ms - built_ms0
			unfold_top = maxf(unfold_top, spent)
			if spent > 16.7:
				unfold_full += 1
				var bucket: int = int((float(i + 1) / 60.0 - born_at) / 5.0)
				buckets[bucket] = int(buckets.get(bucket, 0)) + 1
				var drain_ms: float = plants.built_ms - built_ms0
				if drain_ms > spent - drain_ms:
					long_drain += 1
				else:
					long_beat += 1
			beat_sum += spent - (plants.built_ms - built_ms0)
			queue_sum += float(plants.dirty_count())
		if (i + 1) % 60 != 0:
			continue
		var t: float = float(i + 1) / 60.0
		if born_at < 0.0 and _plant_count(born) > 0:
			born_at = t
			plants.beat_cost = {}
			for pid in plants.patches:
				var q: Dictionary = plants.patches[pid]
				if String(q["id"]) != born or plants.patches.has(int(q.get("from", -1))):
					continue
				var at: Vector3 = q["pos"]
				var below: Vector3 = _ground_at(at.x, at.z)
				print("Стенд стыков: ", born, " родился на ", snappedf(t, 0.1),
					"-й секунде; корень на ", snappedf(at.y - story.focus.y, 0.01),
					" м над серединой острова, нормаль вверх ", snappedf(Vector3(q["nrm"]).y, 0.01),
					" (", "верх" if Vector3(q["nrm"]).y > 0.45 else "бок", "), над верхней землёй",
					" под собой ", str(snappedf(at.y - below.y, 0.01)) if below != Vector3.ZERO
						else "—", " м")
		var kinds: Array = [born] if born_at >= 0.0 else ["vine"]
		if born_at >= 0.0 and done_at < 0.0:
			var oldest: float = 0.0
			for pid in plants.patches:
				if String(plants.patches[pid]["id"]) == born:
					oldest = maxf(oldest, float(plants.patches[pid].get("lived", 0.0)))
			if oldest >= plants.GROW_SPAN - 0.2:
				done_at = t
		var r: Dictionary = plants.joint_report(kinds)
		for k in r:
			top[k] = maxf(float(top.get(k, 0.0)), float(r[k]))
		print("  ", snappedf(t, 1.0), " с [", kinds[0], "] очередь ", plants.dirty_count(),
			", всплеск ", snappedf(maxf(plants._burst_left, 0.0), 0.1),
			" с; звеньев ", r["alive"], ", видно ", r["shown"],
			"; висит ", r["hang"], " (родитель снят ", r["hang_dead"], "), щель ", r["gap"],
			", ступень ", r["step"], " (вдвое ", r["step_big"], ", худшая ×",
			snappedf(float(r["worst"]), 0.01), "), торец ", r["open"],
			" (за цветоносом ", r["open_bloom"], "); не видно: ждёт ", r["wait"],
			", длинное ", r["long"], ", цветонос ", r["bloom_off"], ", потеряно ", r["lost"],
			"; призраков ", r["ghost"])
		if born_at >= 0.0 and t > born_at + after:
			break
	print("Стенд стыков: худшее за прогон — ", top)
	print("Стенд стыков: цена — кадров ", frames_run, ", самый дорогой ",
		snappedf(frame_top, 0.1), " мс, дороже целого (16.7 мс) ", frames_full,
		"; с рождения гибрида ", unfold_frames, " кадров: пересборок ", unfold_built,
		" на ", snappedf(unfold_ms, 0.1), " мс, очередь в среднем ",
		snappedf(queue_sum / maxf(float(unfold_frames), 1.0), 0.1),
		", самый дорогой кадр ", snappedf(unfold_top, 0.1), " мс, дороже целого ",
		unfold_full, " (из них больше на росте ", long_beat, ", на пересборке ", long_drain,
		"), рост в среднем ", snappedf(beat_sum / maxf(float(unfold_frames), 1.0), 0.01),
		" мс на кадр; ударов роста отброшено ", plants.beats_lost,
		"; нагрузка в конце ", snappedf(_load_factor(), 0.01), "×")
	var spans: Array = []
	for b in range(int(ceil(after / 5.0)) + 1):
		spans.append(int(buckets.get(b, 0)))
	var costs: Array = []
	for k in plants.beat_cost:
		costs.append("%s %.0f мс" % [k, float(plants.beat_cost[k]) / 1000.0])
	print("Стенд стыков: кадров дороже целого по пятисекундкам после рождения — ", spans,
		"; рост по видам (обход и рождения) — ", ", ".join(costs))
	var lived_top: float = 0.0
	var burst_top: float = 0.0
	for pid in plants.patches:
		var q: Dictionary = plants.patches[pid]
		if String(q["id"]) == born:
			lived_top = maxf(lived_top, float(q.get("lived", 0.0)))
			burst_top = maxf(burst_top, float(q.get("burst", 0.0)))
	print("Стенд стыков: головки — показано ", plants.heads_noted, ", цветком мимо бутона ",
		plants.heads_skip_flower, ", коробочкой мимо цветка ", plants.heads_skip_pod,
		" (норма — нули)")
	print("Стенд стыков: ", born, " прожил ", snappedf(lived_top, 0.1), " с из ",
		plants.GROW_SPAN, ", запаса осталось ", snappedf(burst_top, 0.1), " с; развернулся ",
		("за %.0f с после рождения" % (done_at - born_at)) if done_at >= 0.0
			else "не до конца", "; звеньев ", _plant_count(born))
	plants.flush_now()
	for kind in [born, "vine"]:
		var r: Dictionary = plants.joint_report([kind])
		print("Стенд стыков: собрано всё (очередь пуста), ", kind, " — звеньев ", r["alive"],
			", видно ", r["shown"], "; висит ", r["hang"], ", щель ", r["gap"], ", ступень ",
			r["step"], " (вдвое ", r["step_big"], ", худшая ×", snappedf(float(r["worst"]), 0.01),
			"), торец ", r["open"], " (за цветоносом ", r["open_bloom"], "); не видно: длинное ",
			r["long"], ", цветонос ", r["bloom_off"], ", потеряно ", r["lost"],
			"; призраков ", r["ghost"])


# ВЫРАСТИТЬ ОДИН ВИД НА ЧИСТОМ МЕСТЕ и вернуть, сколько его стало и во сколько
# треугольников он обошёлся. Пересобрать сад тут необходимо: рост меши не
# строит, только помечает, — а без сборки не проверить и саму геометрию.
# =============================================================================
#  МАК ГЛАЗАМИ ЧИСЕЛ  (`--poppybench` и строки в самопроверке)
# =============================================================================
#
# ЧТО ТУТ ВООБЩЕ МОЖНО ПРОВЕРИТЬ ЧИСЛОМ, а что нельзя. Красив мак или нет —
# судит кадр, и только он. Числа отвечают на другое, и на это они отвечают
# честно:
#
#   • ВЫРОС ЛИ ОН ВООБЩЕ — куртина есть, стебли есть, высота набралась;
#   • КУРТИНА ЛИ ЭТО, А НЕ КОВЁР — между стеблями есть просветы (меряем
#     расстояние до ближайшего соседа: у ковра оно было бы с ячейку);
#   • СОБЛЮДЕНА ЛИ ЕЁ ДОЛЯ — при полной зрелости две трети цветов и треть
#     коробочек. Это её решение, и число тут проверяемое;
#   • НЕ ЗАЛЕЗ ЛИ НА КРУЧУ — правило «земля и пологие склоны» держится
#     `flat_at`, и проверка смотрит на самое крутое занятое место;
#   • ВСТАЛ ЛИ ОН НА СРОКЕ — как и все прочие виды.
func _poppy_check() -> void:
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	plants.flush_now()
	# МЕСТО ИЩЕМ, А НЕ БЕРЁМ ПЕРВОЕ ПОПАВШЕЕСЯ. `_test_spot` отдаёт ячейку у
	# середины острова, и ровной она быть не обязана: маку нужен пологий склон
	# (`flat_at`), и стоило подвинуться рельефу — стенд доложил «НЕ ПОСАЖЕН» там,
	# где с маком всё в порядке. Пробуем середину, потом кольцо вокруг неё.
	var seed_at: Vector3 = _test_spot()
	var seeded: int = plants.plant_at(seed_at, "poppy")
	for ring in [1.5, 3.0, 4.5]:
		if seeded >= 0:
			break
		for k in range(12):
			var a: float = TAU * float(k) / 12.0
			var spot: Vector3 = _ground_at(seed_at.x + cos(a) * ring,
				seed_at.z + sin(a) * ring)
			if spot == Vector3.ZERO:
				continue
			seeded = plants.plant_at(spot, "poppy")
			if seeded >= 0:
				seed_at = spot
				break
	if seeded < 0:
		print("Мак: НЕ ПОСАЖЕН — проверять нечего")
		return
	# Полторы минуты, как и у прочих проверок сада, — до самого предела роста.
	for _i in range(600):
		plants._tick(0.15)
	plants.flush_now()
	var n := 0                      # стеблей во всей куртине
	# СЧИТАЕМ ГОЛОВКИ ПО ТОМУ ЖЕ ПРАВИЛУ, ПО КОТОРОМУ ИХ РИСУЕТ СБОРКА, а не
	# заново: разойдись эти два места — и проверка докладывала бы про сад,
	# которого не видно на кадре.
	var card: Dictionary = PlantsData.ITEMS["poppy"]
	var buds := 0
	var flowers := 0
	var pods := 0
	var high_max := 0.0
	var steep := 1.0
	var near_min := 99.0
	var near_sum := 0.0
	var near_n := 0
	# СЧИТАЕМ СТЕБЛИ, А НЕ КУСТЫ, и правила берём У САМОЙ СБОРКИ (`poppy_stems`,
	# `poppy_stem_m`, `head_is_pod`), а не переписываем их здесь заново. С
	# переходом мака на куст (06.09.2026) это стало важно вдвойне: у каждого
	# стебля свой возраст и свой жребий, и посчитай проверка по кусту — она
	# докладывала бы про сад, которого не видно на кадре.
	var gens: Array = [0, 0, 0, 0]   # сколько побегов первого, второго, третьего и дальше
	var gen_top := 1
	var bushes := 0
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "poppy":
			continue
		bushes += 1
		steep = minf(steep, float(Vector3(p["nrm"]).y))
		var many: int = plants.poppy_stems(p, card)
		n += many
		# ПОКОЛЕНИЯ ПОБЕГОВ — её правило 09.09.2026: не больше трёх, и в основном
		# второе. Дерево спрашиваем У САМОЙ СБОРКИ (`poppy_stem_tree`), а не
		# пересчитываем здесь: разойдись они — проверка докладывала бы про куст,
		# которого на кадре нет.
		for node in plants.poppy_stem_tree(p, card, many):
			var g: int = clampi(int(node["gen"]), 1, 9)
			gens[mini(g, 4) - 1] += 1
			gen_top = maxi(gen_top, g)
		for s in range(many):
			var mine: float = plants.poppy_stem_m(p, card, s, many)
			# РАЗМЕР БЕРЁМ У САМОЙ СБОРКИ (`poppy_grow`), а не переписываем
			# степень заново: пока здесь стояла своя копия, стенд докладывал
			# про мак, которого на кадре уже не было — правило «5% за ступень»
			# сменило формулу, а копия осталась прежней.
			high_max = maxf(high_max, float(card["stem_high"]) * float(p["bulk"])
				* plants.poppy_grow(card, mine))
			if mine < float(card["open_at"]):
				buds += 1
			elif plants.poppy_stem_pod(p, card, s, many):
				pods += 1
			else:
				flowers += 1
		# До ближайшего соседа: у куртины это заметно больше ячейки, у ковра —
		# меньше её.
		var best := 99.0
		for qid in plants.patches:
			if qid == pid or String(plants.patches[qid]["id"]) != "poppy":
				continue
			best = minf(best, Vector3(p["pos"]).distance_to(
				Vector3(plants.patches[qid]["pos"])))
		if best < 90.0:
			near_min = minf(near_min, best)
			near_sum += best
			near_n += 1
	var grown: int = flowers + pods
	print("Мак: кустов — ", bushes, ", стеблей в них ", n,
		" — из них бутонов ", buds, ", цветов ", flowers,
		", коробочек ", pods, "; самый высокий ",
		snappedf(high_max * 100.0, 0.1), " см — мерка взрослого ",
		snappedf(float(card["stem_high"]) * 100.0, 0.1),
		" см, и она для среднего размера: у самых крупных он до полутора раз",
		" больше, у мелких меньше")
	print("Мак: поколения побегов — из земли ", gens[0], ", вторых ", gens[1],
		", третьих ", gens[2], ", дальше третьего ", gens[3],
		"; самое дальнее поколение ", gen_top,
		" — её правило: не больше трёх, и в основном второе. Четвёртого не",
		" бывает по построению, а не по проверке: третьему садиться уже не на что")
	# ЧЕСТНА ЛИ САМА ЖЕРЕБЬЁВКА, А НЕ ТОЛЬКО ЭТА КУРТИНА. На полусотне стеблей
	# доля гуляет и без всякой поломки, и по одной куртине невезение от кривого
	# хеша не отличить. Поэтому гоняем ту же мерку по десяти тысячам солей,
	# сложенных ровно так же, как их складывает игра.
	var lots := 0
	for i in range(10000):
		if plants.head_is_pod(i * 7919 + (i % 37) * 131, card):
			lots += 1
	print("Мак: доля коробочек среди доросших на полутора минутах — ",
		snappedf(float(pods) / maxf(1.0, float(grown)), 0.01), " на ", grown,
		" стеблях, а на десяти тысячах жребиев — ",
		snappedf(float(lots) / 10000.0, 0.001),
		" при заказанной ", snappedf(float(card["pod_share"]), 0.01),
		" (её решение — про взрослый куст; при полной зрелости — последняя строка мака)")
	# ЛЕПЕСТКИ РАСТУТ СТРОГО ПОД СЕРДЦЕВИНОЙ И ПОД ТЫЧИНКАМИ — её требование
	# 07.09.2026. Требование про взаимное расположение трёх частей головки, и
	# на глаз тут верить нечему: донце-то лежало ниже тёмного тела и раньше, а
	# лепесток всё равно шёл сквозь него — потому что от донца поднимался ПРЯМО
	# ВВЕРХ ПО ОСИ и только потом отгибался.
	#
	# Поэтому меряем не донце, а ВСЮ ЛИНИЮ ЛЕПЕСТКА, и тем же прибором, каким её
	# строит сборка (`petal_path`). Смотрим самую высокую её точку ВНУТРИ головки
	# — то есть ближе к оси, чем кольцо тычинок. Она обязана лежать ниже низа
	# тёмного тела; просвет и печатаем.
	#
	# ПО ВСЕМУ РАСКРЫТИЮ, а не только у распустившегося: головка и лепесток
	# растут врозь (тело с 0.45 своей ширины, лепесток с 0.55 длины), и самое
	# тесное место может прийтись на середину пути.
	var tight := 99.0
	var tight_at := 0.0
	var tight_lv := 0
	var lv_top: int = maxi(int(card.get("open_levels", 9)), 1)
	# ОБА КРАЯ РАЗБРОСА РАСКРЫТИЯ (11.09.2026): у закрытого цветка кончики идут
	# к оси, у раскрытого донце уходит вниз — тесно может стать на любом краю.
	for lv in range(1, lv_top + 1):
		var shp: Dictionary = plants.poppy_open_shape_at(int(lv), card)
		for shut in range(11):
			var ok: float = float(shut) / 10.0
			var plan: Dictionary = plants.poppy_head_plan(card, 1.0, ok)
			var ring: float = float(plan["pin_ring"])
			var floor_y: float = minf(float(plan["heart_low"]), float(plan["pin_low"]))
			# НАД ГОЛОВКОЙ ЛЕПЕСТОК ИДЁТ НАД НЕЙ, А НЕ СКВОЗЬ НЕЁ: у закрытого
			# цветка кончики и должны сходиться над тычинками. Верх головки — тем
			# же счётом, каким его ставит сборка: макушка тела с диском либо
			# кончики тычинок, что выше.
			var hw_ok: float = float(plan["hw"])
			var head_top: float = maxf(float(plan["heart_mid"])
				+ float(plan["heart_long"]) * 0.42 + hw_ok * 0.16,
				float(plan["pin_low"]) + hw_ok * float(card.get("stamen_long", 0.85))
				* ok * cos(deg_to_rad(float(shp["pins"]))))
			for row in range(2):
				var foot: float = float(plan["foot_out"] if row == 0
					else plan["foot_in"])
				var long: float = float(plan["head"]) * (1.0 if row == 0
					else float(card.get("petal_inner_k", 0.82)))
				var lean: float = deg_to_rad(float(shp["out"] if row == 0
					else shp["in"]))
				# ДОНЦЕ ОТНЕСЕНО ОТ ОСИ на край чашечки — тем же числом, каким его
				# относит сборка. Мерить его на оси значило бы мерить цветок,
				# которого нет: у оси лепестка не бывает вовсе.
				var line: Dictionary = plants.petal_path(
					Vector3(float(plan["cup_r"]) * (0.95 if row == 0 else 0.80), foot, 0.0),
					Vector3.UP, Vector3.RIGHT, long,
					float(card.get("petal_bend", 0.22)), lean,
					deg_to_rad(float(shp["dip"])), float(shp["curl"]),
					deg_to_rad(float(shp["flare"])))
				var pts: Array = line["pts"]
				for i in range(pts.size() - 1):
					for t in range(9):
						var at: Vector3 = Vector3(pts[i]).lerp(Vector3(pts[i + 1]),
							float(t) / 8.0)
						if at.x > ring or at.y > head_top:
							continue          # вне головки или над ней — не о ней речь
						if floor_y - at.y < tight:
							tight = floor_y - at.y
							tight_at = ok
							tight_lv = int(lv)
	# ЛЕПЕСТКИ НЕ ПРОХОДЯТ СКВОЗЬ ЧУЖОЕ — её слово 07.09.2026. Считает это сама
	# сборка, по той самой линии, что ложится в меш (стенду её взять неоткуда);
	# здесь только сносим счёт и пересобираем сад заново, чтобы он набрался.
	plants.petal_watch_clear()
	# Ключ у мешей сада — ЧАСТЬ ячейки (`Vector2i`), а помечают по самой ячейке.
	for key in plants.cell_nodes:
		plants._mark_cell(int(Vector2i(key).x))
	plants.flush_now()
	print("Мак: лепестки против помех — отвернулось или сложилось ",
		plants.petals_folded, " из ", plants.petals_seen,
		"; самый тесный просвет ", snappedf(plants.petal_gap_raw * 1000.0, 0.1),
		" → ", snappedf(plants.petal_gap_min * 1000.0, 0.1),
		" мм. Первое — как встал бы лепесток без всякой проверки, второе — как",
		" встал на деле; ниже нуля значит, что он всё же вошёл в стебель, лист",
		" или чужую головку")
	# КАРЛИКОВОСТЬ — её кадр 12.09.2026 с обводкой: «найди причину карликовости
	# этих лепестков». Складывание укорачивало лепесток до 0.45 длины, и у
	# цветка, которому тесно со всех сторон, такими выходили все лепестки разом
	# при целой головке. Теперь предел укорочения 0.8, а тесноту разводит поворот.
	print("Мак: карликовость лепестков — самый короткий ",
		snappedf(plants.petal_short_min * 100.0, 0.1),
		"% задуманной длины, короче девяти десятых — ", plants.petals_small,
		" из ", plants.petals_seen,
		". До правки 12.09.2026 предел был 45%: у тесного цветка укорачивались",
		" ВСЕ лепестки, а головка оставалась целой — он и читался ощипанным")
	# ПРОХОДЯТ ЛИ СТЕБЛИ СКВОЗЬ ДРУГ ДРУГА — её слово 09.09.2026 («подтяни
	# проверку от лозы»). Считаем по живым кустам: сколько пар стеблей сошлось
	# ближе суммы толщин и насколько глубоко зашла худшая пара.
	var cross_n := 0
	var cross_seen := 0
	var cross_deep := 0.0
	for pid3 in plants.patches:
		var pt3: Dictionary = plants.patches[pid3]
		if String(pt3["id"]) != "poppy":
			continue
		# КУСТ — ТОТ, ЧТО УЛОЖЕН И СОБРАН В МЕШ (`poppy_laid`), а не своя копия.
		# До 13.09.2026 стенд укладывал его сам, и сперва даже в своих осях (верх —
		# нормаль земли), а сборка — в других; теперь укладка к тому же зависит от
		# соседей, и копия мерила бы куст, которого на кадре нет.
		var laid3: Dictionary = plants.poppy_laid(int(pid3))
		if laid3.is_empty():
			continue
		var paths3: Array = laid3["paths"]
		for i3 in range(paths3.size()):
			var mine3: Dictionary = paths3[i3]
			var before: Array = []
			for j3 in range(i3):
				before.append(paths3[j3])
			if before.is_empty():
				continue
			cross_seen += 1
			var g3: float = plants._poppy_stem_gap(mine3, before, card)
			if g3 < 0.0:
				cross_n += 1
				cross_deep = minf(cross_deep, g3)
	print("Мак: стебли сквозь стебли — задевают ", cross_n, " пар из ",
		cross_seen, ", худшая зашла на ", snappedf(-cross_deep * 1000.0, 0.1),
		" мм. Ноль был бы недостижим: полтора десятка стеблей растут из ОДНОЙ",
		" точки, и вплотную они стоят по построению")
	# ПОБЕГ СИДИТ НА РОДИТЕЛЕ, А НЕ ВИСИТ РЯДОМ — её кадр 13.09.2026 с тремя
	# обводками: «стебли висят в воздухе, это абсолютно недопустимо. Нужно
	# сделать сочленение как у лианы».
	#
	# Две мерки на каждый побег. ЗАЗОР — насколько основание побега дальше от оси
	# родителя, чем его поверхность: ниже нуля значит, что основание внутри
	# родителя, как и надо. ТОЛЩИНА — во сколько раз побег у основания толще
	# родителя в месте крепления. Трубка стебля квадратная (`TWIG_SIDES` 4), и
	# торец побега целиком уходит внутрь, только если он не толще 0.707 —
	# круга, вписанного в квадрат.
	#
	# Расстояние до оси родителя меряем по ВСЕЙ его ломаной, а не до узла, от
	# которого побег отсчитан: мерка не должна повторять расчёт сборки.
	var joint_n := 0
	var joint_air := 0
	var joint_gap := -9.9
	var joint_fat := 0.0
	for pid4 in plants.patches:
		var pt4: Dictionary = plants.patches[pid4]
		if String(pt4["id"]) != "poppy":
			continue
		# Куст — тот, что уложен и собран в меш (`poppy_laid`), а не своя копия.
		var laid4: Dictionary = plants.poppy_laid(int(pid4))
		if laid4.is_empty():
			continue
		var paths4: Array = laid4["paths"]
		var tree4: Array = plants.poppy_stem_tree(pt4, card, paths4.size())
		for k4 in range(paths4.size()):
			var par4: int = int(tree4[k4]["parent"])
			if par4 < 0 or par4 >= paths4.size():
				continue
			var kid4: Dictionary = paths4[k4]
			var his4: PackedVector3Array = paths4[par4]["path"]
			var foot4: Vector3 = PackedVector3Array(kid4["path"])[0]
			var mg_par: float = float(paths4[par4]["mgrow"])
			var ra4: float = float(paths4[par4].get("r_foot",
				float(card.get("stem_foot", 0.005)) * mg_par))
			var rb4: float = float(paths4[par4].get("r_head",
				float(card.get("stem_thin", 0.0035)) * mg_par))
			var near_d := 9.9
			var near_r := 0.0
			for h4 in range(his4.size() - 1):
				var way4: Vector3 = his4[h4 + 1] - his4[h4]
				var len4: float = way4.length_squared()
				var tt4: float = 0.0 if len4 < 1e-12 else clampf(
					(foot4 - his4[h4]).dot(way4) / len4, 0.0, 1.0)
				var d4: float = foot4.distance_to(his4[h4] + way4 * tt4)
				if d4 < near_d:
					near_d = d4
					near_r = lerpf(ra4, rb4,
						(float(h4) + tt4) / float(maxi(his4.size() - 1, 1)))
			joint_n += 1
			var gap4: float = near_d - near_r
			if gap4 > 0.0:
				joint_air += 1
			joint_gap = maxf(joint_gap, gap4)
			var kid_r4: float = float(kid4.get("r_foot",
				float(card.get("stem_foot", 0.005)) * float(kid4["mgrow"])))
			joint_fat = maxf(joint_fat, kid_r4 / maxf(near_r, 0.000001))
	print("Мак: побеги на родителе — висят в воздухе ", joint_air, " из ",
		joint_n, "; самый большой зазор ", snappedf(joint_gap * 1000.0, 0.1),
		" мм (ниже нуля — основание внутри родителя, так и надо); самый толстый",
		" побег у основания ", snappedf(joint_fat, 0.01), " толщины родителя",
		" (торец спрятан, если не больше 0.707)")
	# БУТОН: РАЗМЕР И РАСКОЛ ПО СТУПЕНЯМ — её слово 08.09.2026 («втрое больше, на
	# 3-4 стадиях разделяются ровно пополам, обнажая красные лепестки внутри»).
	var bud_l: float = float(card.get("bud_long", 0.0))
	var bud_w: float = float(card.get("bud_wide", 0.0))
	var split_line := ""
	for st_b in range(plants.STAGES):
		var mb: float = (float(st_b) + 0.5) / float(plants.STAGES)
		var sp_b: float = smoothstep(0.0, 1.0, clampf(
			(mb - float(card.get("bud_split_from", 0.0)))
			/ maxf(float(card.get("bud_split_to", 1.0))
			- float(card.get("bud_split_from", 0.0)), 0.001), 0.0, 1.0))
		split_line += ("%d:%s" % [st_b + 1, str(snappedf(sp_b, 0.01))])
		if st_b < plants.STAGES - 1:
			split_line += "  "
	# РАЗМЕР БУТОНА ПО СТУПЕНЯМ — её жалоба 09.09.2026: «бутоны всегда одного
	# размера». На первой ступени обязан быть НОЛЬ, а не крошечный бутон.
	var grow_line := ""
	for st_c in range(plants.STAGES):
		var mc: float = (float(st_c) + 0.5) / float(plants.STAGES)
		var lc: float = bud_l * plants.poppy_grow(card, mc) \
			* plants.poppy_bud_out(card, mc)
		grow_line += ("%d:%s" % [st_c + 1, str(snappedf(lc * 100.0, 0.1))])
		if st_c < plants.STAGES - 1:
			grow_line += "  "
	print("Мак: бутон — взрослый ", snappedf(bud_l * 100.0, 0.1), "×",
		snappedf(bud_w * 100.0, 0.1), " см; длина по ступеням, см — ", grow_line,
		"; раскол по ступеням — ", split_line, "; цветком становится с ",
		snappedf(float(card.get("open_at", 0.6)) * float(plants.STAGES), 0.1),
		"-й ступени — раскол обязан к ней ЗАВЕРШИТЬСЯ, иначе вторая его половина",
		" не видна никогда")
	#   1. красное тело не больше девяти десятых бутона;
	#   2. то, что встаёт на его место (створки, а потом цветок), не меньше
	#      самого бутона.
	#
	# Первое проверяем на каждой доле раскола: зелёное тело отступает, и важно,
	# чтобы красное не вылезло у него ИЗ БОКОВ — это и был её кадр с красным
	# кубиком.
	var red_out := -9.9
	var red_at := 0.0
	for st_d in range(21):
		var sp_d: float = float(st_d) / 20.0
		var green_w: float = bud_w * lerpf(1.0, 0.93, sp_d)
		var gap_w: float = green_w - bud_w * 0.90
		if sp_d > 0.02 and -gap_w > red_out:
			red_out = -gap_w
			red_at = sp_d
	var shut_head: float = float(card.get("head_long", 0.0)) \
		* float(card.get("head_shut", 0.55))
	print("Мак: правила размеров — красное тело шире зелёного на ",
		snappedf(red_out * 1000.0, 0.1), " мм в худшем месте (раскол ",
		snappedf(red_at, 0.01), "), выше нуля значило бы, что оно вылезает",
		" боками; цветок на месте бутона — ",
		snappedf(shut_head * 100.0, 0.1), " см против бутона ",
		snappedf(bud_l * 100.0, 0.1), " см, то есть ",
		snappedf((shut_head - bud_l) * 100.0, 0.1),
		" см запаса — ниже нуля значит, что цветок мельче бутона")
	# ВЫХОДИТ ЛИ СТЕБЕЛЬ ИЗ ЗЕМЛИ, А НЕ ПОЯВЛЯЕТСЯ ГОТОВЫМ — её слово 08.09.2026.
	# Печатаем длину по ступеням: на первых трёх она обязана НАБИРАТЬСЯ, а не
	# стоять почти взрослой.
	var by_stage := ""
	for st_j in range(plants.STAGES):
		var mm: float = (float(st_j) + 0.5) / float(plants.STAGES)
		var tall: float = float(card.get("stem_high", 0.4)) \
			* plants.poppy_grow(card, mm) * plants.poppy_stem_out(card, mm)
		by_stage += ("%d:%s" % [st_j + 1, str(snappedf(tall * 100.0, 0.1))])
		if st_j < plants.STAGES - 1:
			by_stage += "  "
	print("Мак: длина стебля по ступеням, см — ", by_stage,
		" (среднего размера куст); на первых трёх стебель должен НАБИРАТЬ",
		" длину, а не стоять почти взрослым")
	# ВИДНО ЛИ ЧЕРЕШОК — её жалоба 08.09.2026 повторно: «лист всё ещё не сидит на
	# конце черешка». Сама посадка была верна с 07.09 (пластина начинается за
	# трубочкой), а вот трубочки не было ВИДНО: 13 см при листе в 30–49, и её
	# закрывало широкое основание пластины. Мерка отвечает ровно на это: сколько
	# черешка остаётся голым и какова при этом пластина.
	var leaf_m: float = float(card.get("leaf_long", 0.1))
	var st_of: Dictionary = plants.poppy_stalk_of(card, leaf_m)
	print("Мак: черешок — весь ", snappedf(float(st_of["stalk"]) * 100.0, 0.1),
		" см, из них голым видно ", snappedf(float(st_of["bare"]) * 100.0, 0.1),
		" см при пластине ", snappedf(leaf_m * 100.0, 0.1),
		" см, то есть голого ", snappedf(float(st_of["bare"]) / maxf(leaf_m,
		0.0001) * 100.0, 0.1), "% длины листа — ноль значил бы, что лист сидит",
		" прямо на стебле")
	# УПИРАЕТСЯ ЛИ ЧЕРЕШОК В ПЛАСТИНУ, А НЕ В ПУСТОТУ. Её жалоба 08.09.2026:
	# «лист НЕ сидит на конце черешка, он сидит ниже него».
	#
	# ГЕОМЕТРИЯ ТУТ БЫЛА ВЕРНА, А БЕДА НАСТОЯЩАЯ. Дощечка листа начинается ровно
	# на черешке, но КАРТИНКА на ней у основания сходила на нить: полторы точки
	# из тридцати двух. Видно её там не было, и конец трубочки приходился в
	# пустоту — глазом это и читается «лист ниже черешка».
	#
	# Поэтому меряем не дощечку, а САМУ КАРТИНКУ: с какой доли длины лист
	# набирает половину своей ширины, и попадает ли туда конец черешка.
	var sheet_img: Image = plants._blade_image()
	var t_px: int = plants.TILE
	var col_x: int = plants.POPPY_LEAF_COL * t_px
	var row_y: int = (plants.STAGES - 1) * t_px
	var wide_of := PackedInt32Array()
	var most := 0
	for yy in range(t_px):
		var w_here := 0
		for xx in range(t_px):
			if sheet_img.get_pixel(col_x + xx, row_y + yy).a > 0.5:
				w_here += 1
		wide_of.append(w_here)
		most = maxi(most, w_here)
	# Снизу вверх: низ клетки — основание листа.
	var half_at := 1.0
	for yy in range(t_px - 1, -1, -1):
		if wide_of[yy] * 2 >= most:
			half_at = float(t_px - 1 - yy) / float(t_px - 1)
			break
	# РАЗНЫЕ ЛИ КАРТИНКИ У РАЗНЫХ СТУПЕНЕЙ — её просьба 09.09.2026: «проверь, что
	# у листьев есть стадии роста и что у разных стадий роста разные текстуры».
	#
	# Проверять это НУЖНО, и вот почему: ступени рисуются одной формулой с
	# долей возраста, и стоит этой доле никуда не входить — все девять клеток
	# выйдут одинаковыми, а заметить это можно только глазом. Считаем прямо:
	# сколько точек различается у соседних ступеней и сколько занято в каждой.
	for col_pair in [[plants.POPPY_LEAF_COL, "лист"],
			[plants.POPPY_PETAL_COL, "лепесток"]]:
		var cx: int = int(col_pair[0]) * t_px
		var same_worst := 999999
		var fill_low := 999999
		var fill_high := 0
		for s_k in range(plants.STAGES):
			var fill_k := 0
			for yy in range(t_px):
				for xx in range(t_px):
					if sheet_img.get_pixel(cx + xx, s_k * t_px + yy).a > 0.5:
						fill_k += 1
			fill_low = mini(fill_low, fill_k)
			fill_high = maxi(fill_high, fill_k)
			if s_k == 0:
				continue
			var off_k := 0
			for yy in range(t_px):
				for xx in range(t_px):
					if sheet_img.get_pixel(cx + xx, s_k * t_px + yy) \
							!= sheet_img.get_pixel(cx + xx,
								(s_k - 1) * t_px + yy):
						off_k += 1
			same_worst = mini(same_worst, off_k)
		print("Мак: ступени картинки «", String(col_pair[1]),
			"» — у соседних ступеней различается не меньше ", same_worst,
			" точек из ", t_px * t_px, "; занято от ", fill_low, " до ",
			fill_high, " точек. Ноль различий значил бы, что ступени",
			" одинаковые, а равная занятость — что лист не растёт")
	# Ширина картинки у самого основания — в долях самой широкой её части.
	var foot_wide: float = float(wide_of[t_px - 1]) / maxf(1.0, float(most))
	print("Мак: пластина у основания — ", snappedf(foot_wide * 100.0, 0.1),
		"% своей полной ширины, половину набирает на ",
		snappedf(leaf_m * half_at * 100.0, 0.1),
		" см; чем шире основание, тем честнее лист садится на трубочку")
	# ГДЕ ПЛАСТИНА НАЧИНАЕТСЯ ОТНОСИТЕЛЬНО КОНЦА ЧЕРЕШКА — её слово 09.09.2026:
	# «обвела красным КОНЧИК черешка, к которому должен крепиться лист».
	#
	# ЗНАК ЗДЕСЬ БЫЛ ПЕРЕВЁРНУТ, и это стоило целого дня. Мерка печатала
	# «запас 0.7 см» там, где на деле было −0.7, — то есть докладывала «сделано»
	# ровно тогда, когда сделано не было. Её жалоба повторилась третий раз, а я
	# верил числу. ЗНАК У НОВОЙ МЕРКИ ПРОВЕРЕН РУКАМИ: `lap` больше нуля значит
	# перекрытие, и перекрытие — это хорошо.
	var bud_tone: Vector3 = plants._blade_mat.get_shader_parameter("poppy_bud_tone")
	print("Мак: средний цвет рисунка лепестков для бутона (линейный RGB) — ",
		bud_tone.snapped(Vector3.ONE * 0.001))
	# ЕЁ ДВА ПРАВИЛА ПРО РАЗМЕРЫ У БУТОНА — числом, а не на слово.
	#
	print("Мак: пластина против конца черешка — начинается за ",
		snappedf(float(st_of["lap"]) * 100.0, 0.1), " см ДО его конца, то есть",
		" на ", snappedf(float(st_of["bare"]) / maxf(float(st_of["stalk"]),
		0.0001) * 100.0, 0.1), "% его длины. Ноль значил бы стык впритык (и",
		" щель между телом и картинкой), а вся длина — что лист сидит на",
		" основании, а не на конце")
	# РАЗБРОС ЦВЕТА ПО КУРТИНЕ — её кадр 08.09.2026: «сейчас они все одного
	# цвета». Мерки не было вовсе, оттого и не видно было, что жребий почти не
	# расходится.
	#
	# МЕРЯЕМ ПО ЖИВЫМ ЦВЕТКАМ, а не по десяти тысячам жребиев: важно не то, что
	# может выпасть, а то, что стоит на лугу. Разброс берём как среднее
	# расстояние между цветом цветка и средним цветом куртины — по трём
	# составляющим сразу, потому что «алый против оранжевого» это разница
	# прежде всего в зелёной.
	var tints: Array = []
	for pid2 in plants.patches:
		var pt: Dictionary = plants.patches[pid2]
		if String(pt["id"]) != "poppy":
			continue
		var pd: Dictionary = card
		var st_many: int = plants.poppy_stems(pt, pd)
		for s_i in range(st_many):
			if plants.poppy_stem_pod(pt, pd, s_i, st_many):
				continue
			tints.append(plants.poppy_paint(
				plants.poppy_stem_salt(int(pt["salt"]), s_i), pd))
	if not tints.is_empty():
		var mid := Color(0, 0, 0)
		for t in tints:
			mid += Color(t)
		mid = mid / float(tints.size())
		var off := 0.0
		var far := 0.0
		for t in tints:
			var c: Color = t
			var d: float = (absf(c.r - mid.r) + absf(c.g - mid.g)
				+ absf(c.b - mid.b)) / 3.0
			off += d
			far = maxf(far, d)
		print("Мак: разброс цвета — в среднем ",
			snappedf(off / float(tints.size()) * 255.0, 0.1),
			" ступени из 255 от среднего, дальше всех ",
			snappedf(far * 255.0, 0.1), " на ", tints.size(),
			" цветках; ноль значил бы, что все одного цвета")
	# ДЕРЖАТСЯ ЛИ ДОНЦА ЗА ЧАШЕЧКУ — её кадр 08.09.2026: «лепестки и тычинки
	# сейчас левитируют над чашечкой цветка, что недопустимо».
	#
	# ЧИСЛОМ ЭТО СУДИТСЯ ТОЧНО, и прежде мерки не было вовсе. Чашечка — конус:
	# у края радиус `cup_r`, на глубине `cup_h` он сходится к толщине стебля.
	# Значит на всякой глубине у неё есть свой радиус, и донце сидит НА теле
	# ровно тогда, когда его собственный радиус этого не превышает.
	#
	# Меряем при самом тесном раскрытии из проверяемых: у полураскрытого цветка
	# чашечка ещё узкая, а кольцо тычинок от раскрытия не зависит вовсе — на
	# этом расхождении левитация и вылезла.
	var hang := 9.9
	var hang_who := ""
	for step_i in range(6):
		var ok2: float = 0.2 + 0.16 * float(step_i)
		var hp: Dictionary = plants.poppy_head_plan(card, 1.0, ok2)
		var cr: float = float(hp["cup_r"])
		var ch: float = maxf(float(hp["cup_h"]), 0.000001)
		var cf: float = float(hp["cup_foot"])
		var seat_k2: float = float(card.get("petal_seat", 0.0))
		var rise_k: float = float(card.get("petal_rise_in", 0.0))
		var inner_k: float = float(card.get("petal_inner_k", 0.82))
		var hd: float = float(hp["head"])
		# Каждое донце: на какой глубине под краем сидит и какого оно радиуса.
		for who in [
			["внешний ряд", float(hp["ring_out"]), hd * seat_k2],
			["внутренний ряд", float(hp["ring_in"]),
				hd * inner_k * seat_k2 - hd * rise_k],
			["тычинки", float(hp["pin_ring"]), 0.0]]:
		# Радиус конуса на этой глубине. Глубина отрицательная — донце ВЫШЕ
		# края, и тела там нет вовсе, кроме плоской макушки радиусом `cup_r`.
			var deep: float = maxf(float(who[2]), 0.0)
			var body: float = cr - clampf(deep / ch, 0.0, 1.0) * (cr - cf)
			var slack: float = body - float(who[1])
			if slack < hang:
				hang = slack
				hang_who = String(who[0]) + " при раскрытии " \
					+ str(snappedf(ok2, 0.01))
	print("Мак: держится ли цветок за чашечку — самое тесное место ",
		snappedf(hang * 1000.0, 0.1), " мм (", hang_who,
		"); ниже нуля значит, что донце висит В ВОЗДУХЕ за краем чашечки")
	# РАЗМЕР ЗА СТУПЕНЬ МЕНЯЕТСЯ НЕ БОЛЕЕ ЧЕМ НА 5% — её правило 06.09.2026,
	# подтверждённое и уточнённое 07.09. Мерки на него до сих пор не было вовсе,
	# и это честно было записано в README: проверить его можно только тем, чтобы
	# сравнить размеры на соседних ступенях. Теперь сравниваем — тем же прибором,
	# каким размер считает сборка (`poppy_grow`).
	var jump := 0.0
	var jump_at := 0
	for st_i in range(plants.STAGES - 1):
		var a: float = plants.poppy_grow(card,
			(float(st_i) + 0.5) / float(plants.STAGES))
		var b: float = plants.poppy_grow(card,
			(float(st_i) + 1.5) / float(plants.STAGES))
		var d: float = b / maxf(a, 0.000001) - 1.0
		if d > jump:
			jump = d
			jump_at = st_i + 1
	print("Мак: прибавка за ступень — самая большая ",
		snappedf(jump * 100.0, 0.1), "% (со ступени ", jump_at, " на ",
		jump_at + 1, "), всход в ",
		snappedf(plants.poppy_grow(card, 0.0), 0.001),
		" взрослого — её правило: не более 5% за ступень")
	# ВНУТРЕННИЙ РЯД СТОИТ В ПРОСВЕТАХ ВНЕШНЕГО, А ВЕНЧИКИ ПОВЁРНУТЫ ВРАЗНОБОЙ —
	# её кадры 07.09.2026. Оба требования проверяемы числом, и оба до сих пор
	# нарушались НЕ случайно, а по построению: внутренние два лепестка садились
	# точно на внешние второй и четвёртый ВСЕГДА, а закрутки венчика не было
	# вовсе, и все цветки смотрели одинаково.
	#
	# Углы берём тем же прибором, каким их считает сборка (`petal_angle`,
	# `poppy_inner_gap`, `poppy_flower_spin`), — иначе проверка доложила бы про
	# цветок, которого на кадре нет.
	var lap := 9.9                    # самое тесное схождение рядов, градусов
	var spins := PackedFloat32Array()
	var jit: float = deg_to_rad(float(card.get("petal_jitter", 0.0)))
	var outer_n: int = int(card.get("petal_outer", 4))
	var inner_n: int = int(card.get("petal_inner", 2))
	var lv_seen := PackedInt32Array()
	lv_seen.resize(maxi(int(card.get("open_levels", 9)), 1))
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "poppy":
			continue
		var many: int = plants.poppy_stems(p, card)
		for s in range(many):
			if plants.poppy_stem_m(p, card, s, many) < float(card["open_at"]) \
					or plants.poppy_stem_pod(p, card, s, many):
				continue          # не цветок — лепестков нет
			var salt: int = plants.poppy_stem_salt(int(p["salt"]), s)
			spins.append(plants.poppy_flower_spin(salt))
			lv_seen[plants.poppy_open_level(salt, card) - 1] += 1
			var turn_in: float = plants.poppy_inner_gap(salt, card)
			for ki in range(inner_n):
				var ai: float = plants.petal_angle(salt + 991, 0, ki, inner_n,
					1, jit) + turn_in
				for ko in range(outer_n):
					var ao: float = plants.petal_angle(salt, 0, ko, outer_n,
						1, jit)
					var d: float = absf(wrapf(ai - ao, -PI, PI))
					lap = minf(lap, d)
	# РАЗБРОС ЗАКРУТКИ — по среднему вектору. Считать разброс углов напрямую
	# нельзя: круг замкнут, и 359° с 1° разошлись бы на 358 вместо двух. Длина
	# среднего вектора равна единице у строя и нулю у полного разнобоя.
	var vx := 0.0
	var vy := 0.0
	for a in spins:
		vx += cos(a)
		vy += sin(a)
	var order: float = Vector2(vx, vy).length() / maxf(1.0, float(spins.size()))
	print("Мак: венчик — внутренний ряд отстоит от ближайшего внешнего лепестка",
		" на ", snappedf(rad_to_deg(lap), 0.1), "°, самое тесное по всей куртине;",
		" ноль значил бы, что второй ряд лёг прямо на первый")
	print("Мак: закрутка венчиков — строй ", snappedf(order, 0.001), " на ",
		spins.size(), " цветках; единица значила бы, что все смотрят в одну",
		" сторону, ноль — полный разнобой")
	var lv_line := ""
	for i_l in range(lv_seen.size()):
		lv_line += "%d:%d " % [i_l + 1, lv_seen[i_l]]
	print("Мак: уровни раскрытия по куртине — ", lv_line.strip_edges(), " на ",
		spins.size(), " цветках; поровну значит, что разброс честный")
	# ЧАША — ТОЖЕ ЧИСЛОМ. Её слова: у донца лепесток смотрит чуть в землю, дальше
	# изгибается кверху. Значит у линии есть НИЗ (ниже донца) и КОНЕЦ (выше
	# донца), и оба обязаны быть по свою сторону. Ноль в обоих значил бы прямую
	# доску, а низ без подъёма — зонтик вместо чаши.
	# ПО ВСЕМ УРОВНЯМ РАЗБРОСА (11.09.2026): форма лепестка идёт прямой долей между
	# закрытым и раскрытым краем, и чаша обязана остаться чашей на каждом уровне, а
	# не только на краях — середина смешивает числа и могла бы выйти доской.
	var cup_plan: Dictionary = plants.poppy_head_plan(card, 1.0, 1.0)
	var cup_low_min := 99.0
	var cup_low_lv := 0
	var cup_tip_min := 99.0
	var cup_tip_lv := 0
	for lv in range(1, maxi(int(card.get("open_levels", 9)), 1) + 1):
		var shc: Dictionary = plants.poppy_open_shape_at(lv, card)
		var cup_line: Dictionary = plants.petal_path(Vector3.ZERO, Vector3.UP,
			Vector3.RIGHT, float(cup_plan["head"]),
			float(card.get("petal_bend", 0.22)),
			deg_to_rad(float(shc["out"])), deg_to_rad(float(shc["dip"])),
			float(shc["curl"]), deg_to_rad(float(shc["flare"])))
		var cup_low := 0.0
		for at in cup_line["pts"]:
			cup_low = minf(cup_low, Vector3(at).y)
		var cup_pts: Array = cup_line["pts"]
		var cup_tip: float = Vector3(cup_pts[cup_pts.size() - 1]).y
		if -cup_low < cup_low_min:
			cup_low_min = -cup_low
			cup_low_lv = lv
		if cup_tip < cup_tip_min:
			cup_tip_min = cup_tip
			cup_tip_lv = lv
	print("Мак: чаша лепестка по всем уровням — самое мелкое дно ",
		snappedf(cup_low_min * 1000.0, 0.1), " мм ниже донца (уровень ",
		cup_low_lv, "), самый низкий кончик ", snappedf(cup_tip_min * 1000.0, 0.1),
		" мм выше донца (уровень ", cup_tip_lv, ") при длине ",
		snappedf(float(cup_plan["head"]) * 1000.0, 0.1),
		" мм — оба числа положительны только у чаши: ноль внизу это доска,",
		" ноль вверху это зонтик")
	# РАЗБРОС РАСКРЫТИЯ ПО УРОВНЯМ — её слово 11.09.2026: «1 — почти закрытый,
	# по силуэту начинает напоминать бутон; 9 — почти полностью раскрытый».
	#
	# СИЛУЭТ ЧИСЛОМ: как далеко от оси уходит внешний ряд и насколько кончик выше
	# донца. Первый уровень обязан стоять ближе к бутону, чем к девятому, —
	# рядом печатаем и сам бутон.
	#
	# И ПРОСВЕТ ДО ТЫЧИНОК: у закрытого цветка лепестки идут вдоль головки, и
	# пройди они сквозь тычинки — на кадре это щетина сквозь лепесток. Меряем, на
	# сколько лепесток дальше от оси, чем тычинка на той же высоте.
	var lv_n: int = maxi(int(card.get("open_levels", 9)), 2)
	var sil := ""
	var pin_gap := 99.0
	var pin_gap_lv := 0
	var fp: Dictionary = plants.poppy_head_plan(card, 1.0, 1.0)
	var pin_len: float = float(fp["hw"]) * float(card.get("stamen_long", 0.85))
	for lv in range(1, lv_n + 1):
		var sh: Dictionary = plants.poppy_open_shape_at(lv, card)
		var tilt_p: float = deg_to_rad(float(sh["pins"]))
		var reach := 0.0
		var tip_h := 0.0
		for row in range(2):
			var ln: Dictionary = plants.petal_path(
				Vector3(float(fp["cup_r"]) * (0.95 if row == 0 else 0.80),
					float(fp["foot_out"] if row == 0 else fp["foot_in"]), 0.0),
				Vector3.UP, Vector3.RIGHT,
				float(fp["head"]) * (1.0 if row == 0
					else float(card.get("petal_inner_k", 0.82))),
				float(card.get("petal_bend", 0.22)),
				deg_to_rad(float(sh["out"] if row == 0 else sh["in"])),
				deg_to_rad(float(sh["dip"])), float(sh["curl"]),
				deg_to_rad(float(sh["flare"])))
			var lp: Array = ln["pts"]
			if row == 0:
				tip_h = Vector3(lp[lp.size() - 1]).y - float(fp["foot_out"])
			for i in range(lp.size() - 1):
				for t in range(9):
					var a3: Vector3 = Vector3(lp[i]).lerp(Vector3(lp[i + 1]),
						float(t) / 8.0)
					if row == 0:
						reach = maxf(reach, a3.x)
					var up_y: float = a3.y - float(fp["pin_low"])
					if up_y >= 0.0 and up_y <= pin_len * cos(tilt_p):
						var gap_p: float = a3.x - (float(fp["pin_ring"])
							+ up_y * tan(tilt_p))
						if gap_p < pin_gap:
							pin_gap = gap_p
							pin_gap_lv = lv
		sil += "%d:%d/%d" % [lv, int(round(reach * 1000.0)),
			int(round(tip_h * 1000.0))]
		if lv < lv_n:
			sil += "  "
	print("Мак: раскрытие по уровням — радиус силуэта / высота кончика над",
		" донцем, мм: ", sil, "; бутон для сравнения ",
		int(round(float(card.get("bud_wide", 0.0)) * 500.0)), "/",
		int(round(float(card.get("bud_long", 0.0)) * 1000.0)),
		" — первый уровень обязан стоять ближе к бутону, чем к девятому")
	print("Мак: закрытый цветок и тычинки — самый малый просвет ",
		snappedf(pin_gap * 1000.0, 0.1), " мм (уровень ", pin_gap_lv,
		"); ниже нуля значит, что лепесток проходит сквозь тычинки")
	# ПУСТО — ЭТО НЕ ОШИБКА, А ОТВЕТ. С 09.09.2026 кольцо тычинок сдвинуто к
	# середине (0.9 ширины тела вместо 1.5), а донца лепестков сидят на краю
	# чашечки — то есть ЗА кольцом. Ни одна точка лепестка внутрь кольца больше
	# не попадает, и мерить нечего: расти сквозь головку лепестку неоткуда.
	# Печатать при этом сторожевое число было бы враньём.
	if tight > 90.0:
		print("Мак: лепестки под головкой — внутрь кольца тычинок не заходит ни",
			" один лепесток вовсе: донца сидят на краю чашечки, а кольцо ушло к",
			" середине. Расти сквозь головку неоткуда")
	else:
		print("Мак: лепестки под головкой — самый малый просвет ",
			snappedf(tight * 1000.0, 0.1), " мм, при раскрытии ",
			snappedf(tight_at, 0.1), " на уровне ", tight_lv,
			"; меряется от низа тёмного тела до самой высокой точки лепестка",
			" внутри кольца тычинок, и ниже нуля значило бы, что лепесток",
			" растёт СКВОЗЬ головку, а не под ней")
	print("Мак: до ближайшего соседа — в среднем ",
		snappedf(near_sum / maxf(1.0, float(near_n)) * 100.0, 0.1),
		" см, самое тесное ", snappedf(near_min * 100.0, 0.1),
		" см при ячейке ", snappedf(CELL_SPACING * 100.0, 0.1),
		" — куртина, а не ковёр, если просвет с ячейку и шире")
	var spread: Array = []
	for pid_s in plants.patches:
		var q_s: Dictionary = plants.patches[pid_s]
		if String(q_s["id"]) != "poppy":
			continue
		var root_s: int = int(q_s.get("root", pid_s))
		if plants.patches.has(root_s):
			spread.append(Vector3(q_s["pos"]).distance_to(Vector3(plants.patches[root_s]["pos"])))
	spread.sort()
	if not spread.is_empty():
		var r90: float = float(spread[int(float(spread.size() - 1) * 0.9)])
		print("Мак: площадь куртины — девять десятых кустов ближе ", snappedf(r90, 0.01),
			" м к посаженному, то есть круг в ", snappedf(PI * r90 * r90, 0.01),
			" м²; дальний куст в ", snappedf(float(spread[-1]), 0.01), " м")
	# ЧТО КУСТ СТОИТ ТРЕУГОЛЬНИКАМИ. У мака их заведомо больше, чем у кочки:
	# четыре стебля дугой, листья, два ряда лепестков и кольцо тычинок. Число
	# нужно знать — новый вид легко сделать вдесятеро дороже прежних и заметить
	# это только по кадру, который встал.
	# ПО ЧАСТЯМ (05.11.2026): одна полная пересборка с подсчётом — что в кусте дорого.
	plants.tri_probe.clear()
	plants.tri_probe_on = true
	for cell in plants.by_cell.keys():
		plants._mark_cell(cell)
	plants.flush_now()
	plants.tri_probe_on = false
	var probe_sum := 0
	for key in plants.tri_probe:
		probe_sum += int(plants.tri_probe[key])
	var probe_parts: Array = []
	for key in plants.tri_probe:
		probe_parts.append("%s %d (%.0f%%)" % [key, int(plants.tri_probe[key]),
			100.0 * float(plants.tri_probe[key]) / maxf(float(probe_sum), 1.0)])
	print("Мак: треугольники по частям — ", ", ".join(probe_parts))
	var tris := 0
	for cell in plants.cell_nodes:
		var mesh: ArrayMesh = plants.cell_nodes[cell].mesh
		for si in range(mesh.get_surface_count()):
			var indexed: int = mesh.surface_get_array_index_len(si)
			@warning_ignore("integer_division")
			tris += (indexed if indexed > 0 else mesh.surface_get_array_len(si)) / 3
	print("Мак: треугольников — ", tris, ", то есть ",
		snappedf(float(tris) / maxf(1.0, float(bushes)), 0.1), " на куст и ",
		snappedf(float(tris) / maxf(1.0, float(n)), 0.1),
		" на стебель; у кочки мха их около 96")
	print("Мак: самое крутое занятое место — вертикальность нормали ",
		snappedf(steep, 0.01), " при пороге ",
		snappedf(float(card["flat_at"]), 0.01),
		" — ниже порога садиться не должен вовсе")
	_poppy_cross_report(card)
	_poppy_flower_report(card)
	_poppy_petal_look(card, sheet_img)
	_poppy_ripe_report(card)


# ДОЛЯ КОРОБОЧЕК ПРИ ПОЛНОЙ ЗРЕЛОСТИ. Её решение «две трети цветов, треть
# коробочек» — про взрослый куст, а весь стенд снят на полутора минутах. С тех пор
# как мак растёт втрое медленнее (09.09.2026), к концу расползания молодые кусты
# едва зацвели, и строка «на полутора минутах» печатала 0.09 при заказанной 0.29.
# Дозревание после срока идёт само (`GROW_SPAN` снимает только расползание),
# поэтому доводим куртину до конца — пока в живых никого — и считаем тем же
# правилом сборки. Идёт ПОСЛЕДНИМ: все прочие числа стенда сняты до него.
func _poppy_ripe_report(card: Dictionary) -> void:
	var ticks := 0
	while plants.live_count() > 0 and ticks < 4000:
		plants._tick(0.15)
		ticks += 1
	var buds := 0
	var flowers := 0
	var pods := 0
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "poppy":
			continue
		var many: int = plants.poppy_stems(p, card)
		for s in range(many):
			if plants.poppy_stem_m(p, card, s, many) < float(card["open_at"]):
				buds += 1
			elif plants.poppy_stem_pod(p, card, s, many):
				pods += 1
			else:
				flowers += 1
	print("Мак при полной зрелости (ещё ", snappedf(float(ticks) * 0.15, 0.1),
		" с после полутора минут, в живых осталось ", plants.live_count(),
		"): бутонов ", buds, ", цветов ", flowers, ", коробочек ", pods,
		"; доля коробочек ", snappedf(float(pods) / maxf(1.0, float(flowers + pods)), 0.01),
		" при заказанной ", snappedf(float(card["pod_share"]), 0.01),
		" — её решение: две трети цветов, треть коробочек")


# ЦВЕТОК С ЧУЖИМИ ЧАСТЯМИ ВНУТРИ — её кадры 13.09.2026: «ещё не решена
# проблема с пересечениями». На них сквозь цветки проходят стебли, коробочка
# сидит внутри цветка, цветки заходят друг в друга лепестками.
#
# ПОЧЕМУ МЕРКА «ЧАСТИ КУСТА» ЭТОГО НЕ ВИДЕЛА. Цветок в ней — шарик по кольцу
# тычинок, полтора сантиметра, тогда как лепесток — двенадцать; и мерит она
# только внутри одного куста. Самая крупная часть цветка и соседние кусты
# выпадали из счёта целиком — а на кадре именно они.
#
# ВЕНЧИК — ШАР ПО РАЗМАХУ ЛЕПЕСТКОВ на его уровне раскрытия: закрытый цветок
# уже, раскрытый шире. Размах даёт та же линия лепестка, что у сборки
# (`petal_path`), один раз на уровень. Проткнутым и налегающим считаем по ТРЁМ
# ЧЕТВЕРТЯМ размаха: стебель, прошедший у самых кончиков, лепестка не рвёт, а
# сквозь середину венчика — рвёт.
const FLOWER_CORE: float = 0.75

func _poppy_flower_report(card: Dictionary) -> void:
	var levels: int = maxi(int(card.get("open_levels", 9)), 1)
	var fp: Dictionary = plants.poppy_head_plan(card, 1.0, 1.0)
	var full_head: float = maxf(float(fp["head"]), 0.0001)
	var reach_of := PackedFloat32Array()
	for lv in range(1, levels + 1):
		var sh: Dictionary = plants.poppy_open_shape_at(lv, card)
		var ln: Dictionary = plants.petal_path(
			Vector3(float(fp["cup_r"]) * 0.95, float(fp["foot_out"]), 0.0),
			Vector3.UP, Vector3.RIGHT, float(fp["head"]),
			float(card.get("petal_bend", 0.22)), deg_to_rad(float(sh["out"])),
			deg_to_rad(float(sh["dip"])), float(sh["curl"]),
			deg_to_rad(float(sh["flare"])))
		var far := 0.0
		for pt in ln["pts"]:
			var v: Vector3 = pt
			far = maxf(far, Vector2(v.x, v.z).length())
		reach_of.append(far / full_head)
	var open_at: float = float(card.get("open_at", 0.6))
	var full_at: float = float(card.get("open_full", 1.0))
	var stems: Array = []
	var flowers: Array = []
	var heads: Array = []
	var bush_no := 0
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "poppy":
			continue
		bush_no += 1
		var bulk: float = float(p["bulk"])
		# Куст — тот, что уложен и собран в меш (`poppy_laid`), а не своя копия.
		var laid: Dictionary = plants.poppy_laid(int(pid))
		if laid.is_empty():
			continue
		var paths: Array = laid["paths"]
		for s in range(paths.size()):
			var plan: Dictionary = paths[s]
			var path: PackedVector3Array = plan["path"]
			if path.size() < 2:
				continue
			var mgrow: float = float(plan["mgrow"])
			var lo: Vector3 = path[0]
			var hi: Vector3 = path[0]
			for v in path:
				lo = lo.min(v)
				hi = hi.max(v)
			stems.append({"bush": bush_no, "stem": s, "path": path, "lo": lo,
				"hi": hi, "r": float(plan.get("r_foot",
				float(card.get("stem_foot", 0.005)) * mgrow))})
			var top: Vector3 = path[path.size() - 1]
			var tip: Vector3 = (path[path.size() - 1]
				- path[path.size() - 2]).normalized()
			if bool(plan["is_bud"]):
				var bud_l: float = float(card.get("bud_long", 0.05)) * bulk * mgrow
				heads.append({"bush": bush_no, "stem": s,
					"at": top + tip * (bud_l * 0.5),
					"r": float(card.get("bud_wide", 0.02)) * bulk * mgrow * 0.5})
			elif bool(plan["is_pod"]):
				var pod_r: float = float(card.get("pod_wide", 0.017)) * bulk
				heads.append({"bush": bush_no, "stem": s,
					"at": top + tip * (pod_r * float(card.get("pod_squash", 0.82))),
					"r": pod_r})
			else:
				var open_k: float = clampf((float(plan["mine"]) - open_at)
					/ maxf(full_at - open_at, 0.001), 0.0, 1.0)
				var head: float = float(plants.poppy_head_plan(card, bulk,
					open_k)["head"])
				var lv2: int = clampi(plants.poppy_open_level(int(plan["salt"]),
					card), 1, levels)
				flowers.append({"bush": bush_no, "stem": s,
					"at": top + tip * (head * 0.3),
					"r": reach_of[lv2 - 1] * head})
	# СТЕБЛИ СКВОЗЬ ВЕНЧИК. Коробка стебля отсекает почти всех сразу.
	var pierced := 0
	var pierced_own := 0
	var pierced_near := 0
	for f in flowers:
		var at: Vector3 = f["at"]
		var core: float = float(f["r"]) * FLOWER_CORE
		var by_own := false
		var by_near := false
		for sm in stems:
			if int(sm["bush"]) == int(f["bush"]) and int(sm["stem"]) == int(f["stem"]):
				continue
			var lim: float = core + float(sm["r"])
			var lo2: Vector3 = sm["lo"]
			var hi2: Vector3 = sm["hi"]
			var ex: float = maxf(maxf(lo2.x - at.x, 0.0), at.x - hi2.x)
			var ey: float = maxf(maxf(lo2.y - at.y, 0.0), at.y - hi2.y)
			var ez: float = maxf(maxf(lo2.z - at.z, 0.0), at.z - hi2.z)
			if ex * ex + ey * ey + ez * ez > lim * lim:
				continue
			var way: PackedVector3Array = sm["path"]
			for k in range(way.size() - 1):
				if _seg_gap(at, at, way[k], way[k + 1]) < lim:
					if int(sm["bush"]) == int(f["bush"]):
						by_own = true
					else:
						by_near = true
					break
		if by_own or by_near:
			pierced += 1
		if by_own:
			pierced_own += 1
		if by_near:
			pierced_near += 1
	# ЦВЕТКИ ВНАХЛЁСТ.
	var overlap := 0
	var overlap_own := 0
	for i in range(flowers.size()):
		for j in range(i + 1, flowers.size()):
			var room: float = (float(flowers[i]["r"]) + float(flowers[j]["r"])) \
				* FLOWER_CORE
			if Vector3(flowers[i]["at"]).distance_to(Vector3(flowers[j]["at"])) < room:
				overlap += 1
				if int(flowers[i]["bush"]) == int(flowers[j]["bush"]):
					overlap_own += 1
	# БУТОН ИЛИ КОРОБОЧКА ВНУТРИ ЧУЖОГО ВЕНЧИКА.
	var swallowed := 0
	for h in heads:
		for f in flowers:
			if int(h["bush"]) == int(f["bush"]) and int(h["stem"]) == int(f["stem"]):
				continue
			if Vector3(h["at"]).distance_to(Vector3(f["at"])) \
					< float(f["r"]) * FLOWER_CORE + float(h["r"]):
				swallowed += 1
				break
	print("Мак: цветки с чужими частями — проткнуты стеблем ", pierced, " из ",
		flowers.size(), " (своим кустом ", pierced_own, ", соседним ",
		pierced_near, "); цветков внахлёст ", overlap, " пар (в одном кусте ",
		overlap_own, ", между кустами ", overlap - overlap_own,
		"); бутонов и коробочек внутри чужого цветка ", swallowed, " из ",
		heads.size(), ". Венчик — шар в три четверти размаха лепестков по его",
		" уровню раскрытия; это то, что видно на её кадрах 13.09.2026")


# ЧАСТИ КУСТА ДРУГ СКВОЗЬ ДРУГА — её слово 12.09.2026: «заведи проверку, чтобы
# цветки, стебли, бутоны и листья по возможности не пересекали друг друга».
#
# ЧЕМ МЕРЯЕМ. Куст сводится к отрезкам с толщиной — стебель трубкой, лист палкой
# вдоль пластины, головка шариком, — и делает это ТА ЖЕ функция, которой сборка
# ищет помехи лепестку (`_poppy_blocks`). Держать здесь свою копию значило бы
# мерить куст, которого на кадре нет.
#
# СЧИТАЕМ ПАРЫ ОТ РАЗНЫХ СТЕБЛЕЙ. Лист на своём стебле сидит вплотную по
# устройству, головка сидит на своём же конце — мерить это нечего.
#
# «ПО ВОЗМОЖНОСТИ» — ЭТО ЧЕСТНО, И НОЛЬ ТУТ НЕДОСТИЖИМ: десяток стеблей растёт
# из одной точки, и у самой земли они стоят вплотную. Число нужно затем, чтобы
# видеть, когда пересечений становится больше, и какая пара частей виновата.
func _poppy_cross_report(card: Dictionary) -> void:
	var many_by := {}         # «лист↔стебель» -> сколько пар
	var deep_by := {}         # та же пара -> самое глубокое заступание, м
	var seen_pairs := {}      # какие пары ЧАСТЕЙ уже сочтены
	var bushes := 0
	var hurt := 0             # кустов, у которых пересечение хоть одно
	var leaves_all := 0
	var leaves_hurt := {}
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "poppy":
			continue
		bushes += 1
		# КУСТ — ТОТ, ЧТО УЛОЖЕН И СОБРАН В МЕШ (`poppy_laid`), а не своя копия:
		# с 13.09.2026 укладка зависит от соседей и от уже уложенного, и копия
		# мерила бы другой куст.
		var laid: Dictionary = plants.poppy_laid(int(pid))
		if laid.is_empty():
			continue
		var paths: Array = laid["paths"]
		var parts: Array = laid["blocks"]
		var stems: int = paths.size()
		# СОЧЛЕНЕНИЕ НЕ В СЧЁТ (13.09.2026). Побег садится на ось родителя нарочно,
		# как у лианы, и у места крепления они касаются по устройству. Пару
		# «побег — родитель» пропускаем, только если ОБА отрезка лежат у самого
		# места крепления: дальше их встреча — уже настоящее пересечение.
		var tree_c: Array = plants.poppy_stem_tree(p, card, stems)
		var joint_zone := 0.06
		# ИМЯ ЧАСТИ СКЛЕИВАЕМ ЗДЕСЬ, А НЕ В СБОРКЕ. Сборке оно не нужно вовсе, а
		# полторы сотни склеек строк на куст стоили трети времени пересборки:
		# замер 12.09.2026 — 4300 мс против 3000 на том же саде.
		var part_of := PackedStringArray()
		var leaf_no := {}
		for b in parts:
			var kind: String = String(b["kind"])
			var stem_no: int = int(b["stem"])
			if kind == "лист":
				var seen_n: int = int(leaf_no.get(stem_no, 0))
				leaf_no[stem_no] = seen_n + 1
				part_of.append("л%d_%d" % [stem_no, seen_n])
				leaves_all += 1
			elif kind == "стебель":
				part_of.append("с%d" % stem_no)
			else:
				part_of.append("г%d" % stem_no)
		var was: int = 0
		for i in range(parts.size()):
			var one: Dictionary = parts[i]
			for j in range(i + 1, parts.size()):
				var two: Dictionary = parts[j]
				if int(one["stem"]) == int(two["stem"]):
					continue
				if String(one["kind"]) == "стебель" and String(two["kind"]) == "стебель":
					var sa: int = int(one["stem"])
					var sb: int = int(two["stem"])
					var kid := -1
					if sa < tree_c.size() and int(tree_c[sa]["parent"]) == sb:
						kid = sa
					elif sb < tree_c.size() and int(tree_c[sb]["parent"]) == sa:
						kid = sb
					if kid >= 0:
						var joint: Vector3 = PackedVector3Array(paths[kid]["path"])[0]
						if _seg_gap(Vector3(one["a"]), Vector3(one["b"]), joint,
								joint) < joint_zone and _seg_gap(Vector3(two["a"]),
								Vector3(two["b"]), joint, joint) < joint_zone:
							continue
				var room: float = float(one["r"]) + float(two["r"])
				# Грубое отсечение по серединам: дальше суммы половин длин и
				# толщин отрезки сойтись не могут.
				var mid1: Vector3 = (Vector3(one["a"]) + Vector3(one["b"])) * 0.5
				var mid2: Vector3 = (Vector3(two["a"]) + Vector3(two["b"])) * 0.5
				var span: float = room \
					+ Vector3(one["a"]).distance_to(Vector3(one["b"])) * 0.5 \
					+ Vector3(two["a"]).distance_to(Vector3(two["b"])) * 0.5
				if mid1.distance_squared_to(mid2) > span * span:
					continue
				var gap: float = _seg_gap(Vector3(one["a"]), Vector3(one["b"]),
					Vector3(two["a"]), Vector3(two["b"])) - room
				if gap >= 0.0:
					continue
				var key: String = "%s↔%s" % [String(one["kind"]), String(two["kind"])] \
					if String(one["kind"]) <= String(two["kind"]) \
					else "%s↔%s" % [String(two["kind"]), String(one["kind"])]
				# СЧИТАЕМ ЧАСТИ, А НЕ ОТРЕЗКИ. Стебель нарезан на полтора десятка
				# звеньев, и лист, прошедший сквозь него, давал сразу четыре-пять
				# «пересечений» — число росло от дробности сетки, а не от беды.
				var pair: String = "%d|%s|%s" % [pid, part_of[i], part_of[j]]
				if seen_pairs.has(pair):
					deep_by[key] = maxf(float(deep_by.get(key, 0.0)), -gap)
					continue
				seen_pairs[pair] = true
				many_by[key] = int(many_by.get(key, 0)) + 1
				deep_by[key] = maxf(float(deep_by.get(key, 0.0)), -gap)
				was += 1
				if String(one["kind"]) == "лист":
					leaves_hurt["%d|%s" % [pid, part_of[i]]] = true
				if String(two["kind"]) == "лист":
					leaves_hurt["%d|%s" % [pid, part_of[j]]] = true
		if was > 0:
			hurt += 1
	var line := ""
	var total := 0
	for key in many_by:
		total += int(many_by[key])
		line += "%s %d (до %.1f мм)  " % [key, int(many_by[key]),
			float(deep_by[key]) * 1000.0]
	print("Мак: части куста друг сквозь друга — пар ", total, " на ", bushes,
		" кустах (", snappedf(float(total) / maxf(1.0, float(bushes)), 0.1),
		" на куст), задето кустов ", hurt, " из ", bushes,
		", листьев ", leaves_hurt.size(), " из ", leaves_all,
		". По парам: ", line.strip_edges() if total > 0 else "ни одной",
		". Считаются ЧАСТИ, а не звенья, и только от разных стеблей. Ноль",
		" недостижим — у земли стебли растут из одной точки; следить надо за",
		" ростом числа и за глубиной заступания")


# РАССТОЯНИЕ МЕЖДУ ДВУМЯ ОТРЕЗКАМИ — своё, а не по точкам одного о другой:
# проверка обязана считать иначе, чем сборка, иначе общая ошибка невидима.
static func _seg_gap(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1: Vector3 = q1 - p1
	var d2: Vector3 = q2 - p2
	var r: Vector3 = p1 - p2
	var a: float = d1.dot(d1)
	var e: float = d2.dot(d2)
	var f: float = d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 0.000001 and e <= 0.000001:
		return p1.distance_to(p2)
	if a <= 0.000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c: float = d1.dot(r)
		if e <= 0.000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b: float = d1.dot(d2)
			var den: float = a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 0.000001 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * s).distance_to(p2 + d2 * t)


# ЛЕПЕСТОК ГЛАЗАМИ ЧИСЕЛ: СИЛУЭТ СВЕРХУ И СВЕТ НА СГИБАХ — её кадр 11.09.2026, два
# замечания разом: «на сгибах лепестков появляются светлые зоны» и «при виде
# сверху силуэт цветка кажется больше квадратным, чем круглым».
#
# ОБА ЧИСЛА — ПО НАСТОЯЩЕЙ СБОРКЕ ЦВЕТКА (`_emit_poppy_flower`), а не по своей
# копии формы: из меша берутся только лепестки (у них вторая разметка
# отрицательная), и прозрачное вырезается той же картинкой, что и на кадре.
#
# СИЛУЭТ. Сверху вдоль оси цветка: для каждого градуса — самая дальняя
# непрозрачная точка, по ним выпуклая оболочка, и печатается отношение самого
# короткого её луча к самому длинному. У квадрата оно 0.71, у круга единица.
# Пустые градусы — те, где сверху не видно ни одного лепестка: крест просветов.
#
# СВЕТ. Светлые зоны давала нормаль, перевёрнутая у донца: соседние вершины
# одного треугольника смотрели почти в разные стороны (160° и больше), и свет
# между ними шёл через ноль. Печатается наибольший такой угол.
func _poppy_petal_look(card: Dictionary, sheet_img: Image) -> void:
	var levels: int = maxi(int(card.get("open_levels", 9)), 1)
	var sw: int = sheet_img.get_width()
	var sh: int = sheet_img.get_height()
	var u_lo: float = float(plants.POPPY_PETAL_COL) / float(plants.COLS)
	var u_hi: float = float(plants.POPPY_PETAL_COL + plants.POPPY_PETAL_KINDS) \
		/ float(plants.COLS)
	var sil := ""
	var turn_worst := 0.0
	var turn_lv := 0
	for lv in range(1, levels + 1):
		var salts: Array = []
		var probe := 1
		while salts.size() < 6 and probe < 100000:
			if plants.poppy_open_level(probe, card) == lv:
				salts.append(probe)
			probe += 1
		var ratio_sum := 0.0
		var empty_sum := 0
		for salt in salts:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			plants._emit_poppy_flower(st, {"m": 0.99}, card, Vector3.ZERO,
				Vector3.UP, Vector3.RIGHT, Vector3.BACK, int(salt), 1.0, 1.0,
				float(card.get("open_at", 0.444)), 1.0, plants.STAGES - 1)
			var arr: Array = st.commit_to_arrays()
			plants._mod_clear()
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nrms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var uv2s: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
			var far := PackedFloat32Array()
			far.resize(360)
			far.fill(0.0)
			for tri in range(0, verts.size() - 2, 3):
				if uv2s[tri].x >= 0.0 or uvs[tri].x < u_lo or uvs[tri].x > u_hi:
					continue
				for j in range(3):
					var turn: float = rad_to_deg(nrms[tri + j].angle_to(nrms[tri + (j + 1) % 3]))
					if turn > turn_worst:
						turn_worst = turn
						turn_lv = lv
				var steps := 24
				for i in range(steps + 1):
					for k in range(steps + 1 - i):
						var wa: float = float(i) / float(steps)
						var wb: float = float(k) / float(steps)
						var wc: float = 1.0 - wa - wb
						var uv: Vector2 = uvs[tri] * wa + uvs[tri + 1] * wb + uvs[tri + 2] * wc
						if sheet_img.get_pixel(clampi(int(uv.x * sw), 0, sw - 1),
								clampi(int(uv.y * sh), 0, sh - 1)).a < 0.5:
							continue
						var at: Vector3 = verts[tri] * wa + verts[tri + 1] * wb + verts[tri + 2] * wc
						var deg: int = int((atan2(at.z, at.x) + PI) / TAU * 360.0) % 360
						far[deg] = maxf(far[deg], Vector2(at.x, at.z).length())
			var ring := PackedVector2Array()
			for deg in range(360):
				if far[deg] <= 0.0:
					empty_sum += 1
					continue
				var a_d: float = TAU * (float(deg) + 0.5) / 360.0 - PI
				ring.append(Vector2(cos(a_d), sin(a_d)) * far[deg])
			var hull: PackedVector2Array = Geometry2D.convex_hull(ring)
			var short := 99.0
			var long := 0.0
			for deg in range(360):
				var a_r: float = TAU * (float(deg) + 0.5) / 360.0 - PI
				var ray: Vector2 = Vector2(cos(a_r), sin(a_r)) * 10.0
				var hit_r := 0.0
				for h in range(hull.size() - 1):
					var hit = Geometry2D.segment_intersects_segment(Vector2.ZERO, ray,
						hull[h], hull[h + 1])
					if hit != null:
						hit_r = maxf(hit_r, Vector2(hit).length())
				short = minf(short, hit_r)
				long = maxf(long, hit_r)
			ratio_sum += short / maxf(long, 0.0001)
		@warning_ignore("integer_division")
		sil += "%d:%.2f/%d " % [lv, ratio_sum / maxf(1.0, float(salts.size())),
			empty_sum / maxi(1, salts.size())]
	print("Мак: цветок сверху — короткий луч силуэта к длинному / пустых градусов",
		" из 360 по уровням раскрытия: ", sil.strip_edges(), " (шесть цветков на",
		" уровень). Квадрат это 0.71, круг 1.00; до чаши поперёк (11.09.2026) было",
		" 1:0.83/59 3:0.87/55 5:0.85/61 7:0.80/47 9:0.78/44 — четыре лепестка",
		" стояли крестом")
	print("Мак: нормали лепестка — наибольший угол между вершинами одного",
		" треугольника ", snappedf(turn_worst, 0.1), "° (уровень ", turn_lv,
		"). Перевёрнутая у донца нормаль давала 168.5°: вершины смотрели почти в",
		" разные стороны, и свет между ними шёл через ноль светлой полосой. Изгиб",
		" самой чаши у закрытого цветка — около сотни градусов, и свет по нему",
		" идёт плавно")


func _solo_grow(id: String, ticks: int) -> Vector2i:
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	plants.flush_now()
	if plants.plant_at(_test_spot(), id) < 0:
		return Vector2i.ZERO
	for _i in range(ticks):
		plants._tick(0.15)
	plants.flush_now()
	var tris := 0
	for cell in plants.cell_nodes:
		var mesh: ArrayMesh = plants.cell_nodes[cell].mesh
		for si in range(mesh.get_surface_count()):
			var indexed: int = mesh.surface_get_array_index_len(si)
			@warning_ignore("integer_division")
			tris += (indexed if indexed > 0 else mesh.surface_get_array_len(si)) / 3
	return Vector2i(_plant_count(id), tris)


# ЧТО ТОРМОЗИТ ЛИАНУ. Ей записано «на ровном растёт вдвое медленнее», и вопрос
# один: отличает ли мерка ровное место от опоры. Печатаем обе — нынешнюю (по
# опоре) и прежнюю (по наклону земли), — потому что прежняя выглядела разумно и
# врала молча: наклон это та же крутизна, а крутизна на камне 0.214 против 0.186
# на земле, то есть глыбы от луга не видит вовсе.
#
# ЧИТАТЬ ТАК: у мерки должен быть РАЗМАХ. Если оба края близки, растение всюду
# растёт одинаково, как его ни зови.
func _vine_brake_check() -> void:
	var flat_slow: float = float(PlantsData.ITEMS["vine"].get("flat_slow", 1.0))
	var n := 0
	var prop_sum := 0.0
	var slow_sum := 0.0
	var old_sum := 0.0
	var prop_low := 1.0
	var prop_high := 0.0
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) != "vine":
			continue
		n += 1
		var prop: float = clampf(float(p.get("prop", 0.0)), 0.0, 1.0)
		prop_sum += prop
		prop_low = minf(prop_low, prop)
		prop_high = maxf(prop_high, prop)
		slow_sum += lerpf(flat_slow, 1.0, prop)
		old_sum += lerpf(flat_slow, 1.0,
			1.0 - clampf(Vector3(p["nrm"]).y, 0.0, 1.0))
	if n == 0:
		return
	print("Тормоз лианы: опора под звеном от ", snappedf(prop_low, 0.01), " до ",
		snappedf(prop_high, 0.01), ", в среднем ", snappedf(prop_sum / n, 0.01),
		" — отсюда рост идёт в ", snappedf(slow_sum / n, 0.01),
		" силы; прежней меркой по наклону вышло бы ", snappedf(old_sum / n, 0.01),
		" (предел замедления ", flat_slow, ")")


# ВСПЛЕСК РОСТА ОТ РУКИ — ПРИ ОСТАНОВЛЕННОМ ВРЕМЕНИ.
#
# Проверяем ровно то, ради чего он делался (решение пользователя 2026-08-28):
# мир стоит, игрок трогает землю у лианы — и она всё равно тянется, а НЕ ОДНИМ
# КАДРОМ. Требование «плавно» тут не про красоту: скачок в один кадр увидеть
# нельзя, а увиденное и есть весь смысл отклика на действие.
#
# ТРИ ЧИСЛА, И КАЖДОЕ ЛОВИТ СВОЮ БЕДУ: сколько наросло при стоящем времени без
# всякого мазка (норма ноль — иначе «стоп» не останавливает), сколько от одного
# мазка (ноль значил бы, что всплеск не работает вовсе) и за сколько разных
# кадров это набралось (единица значила бы тот самый рывок).
func _burst_check() -> void:
	var at := Vector3.ZERO
	for pid in plants.patches:
		var p: Dictionary = plants.patches[pid]
		if String(p["id"]) == "vine" and int(p.get("kids", 0)) == 0:
			at = p["pos"]
			break
	if at == Vector3.ZERO:
		return
	var was_time: float = plants.time_scale
	plants.time_scale = 0.0
	var start: int = _vine_count()
	for _i in range(60):
		plants._process(1.0 / 60.0)
	var idle: int = _vine_count() - start
	_wake_plants(at, _brush_radius())
	var seen: int = _vine_count()
	var frames := 0
	for _i in range(240):
		plants._process(1.0 / 60.0)
		var now: int = _vine_count()
		if now != seen:
			seen = now
			frames += 1
	plants.time_scale = was_time
	print("Всплеск от руки: при стоящем времени само наросло ", idle,
		" звеньев (норма ноль), от одного мазка — ", seen - start,
		" за ", frames, " разных кадров из 240 — единица значила бы рывок")


# ТОЛЧОК ПРИ ПОСАДКЕ (решение пользователя 2026-08-29). Меряем при СТОЯЩЕМ
# времени, и в этом вся сила проверки: мир не идёт, значит всё, что кочка
# набрала, пришло из подарка. Без толчка зрелость осталась бы ровно такой, какой
# её посадили, — спорить тут не о чем.
#
# ЧЕРЕЗ `_process`, А НЕ ЧЕРЕЗ `_tick`. Подарок проливается своим сердцем, по
# настоящим секундам; прямой вызов `_tick(0.15)` (каким растят сад все прочие
# проверки) подаренного не берёт ВОВСЕ — оттого их числа толчок и не сдвинул.
func _plant_gift_check() -> void:
	var was_time: float = plants.time_scale
	plants.time_scale = 0.0
	var pid: int = plants.plant_at(_test_spot(), "moss")
	if pid < 0:
		plants.time_scale = was_time
		print("Толчок при посадке: посадить не вышло — мерить нечего")
		return
	var born: float = float(plants.patches[pid]["m"])
	for _i in range(180):
		plants._process(1.0 / 60.0)
	var grown: float = born
	if plants.patches.has(pid):
		grown = float(plants.patches[pid]["m"])
	plants.time_scale = was_time
	print("Толчок при посадке: зрелость ", snappedf(born, 0.01), " → ",
		snappedf(grown, 0.01), ", ступень ", int(born * 9.0) + 1, " → ",
		int(grown * 9.0) + 1, " из девяти. Время стояло: без толчка осталась бы",
		" прежней")
	if plants.patches.has(pid):
		plants.remove_at(pid)


# =============================================================================
#  СТЕНД ПОКАЗА РОСТА  (`--showbench`)
# =============================================================================
#
# ЧЕГО СТОИТ НЕ САМ РОСТ, А ЕГО ПОКАЗ. Это две разные цены, и мерились они до
# сих пор только порознь и разово: самопроверка печатает одну пересборку сада
# целиком, а сколько их набегает ЗА ВРЕМЯ РОСТА — не считал никто.
#
# Между тем платим мы именно за это: кочка за жизнь переходит с ступени на
# ступень много раз, и каждый переход собирает свой кусок заново. Убавь показ
# вдвое — счёт пересборок должен упасть примерно вдвое, и увидеть это можно
# только здесь.
#
# ИДЁТ КАДРАМИ, А НЕ УДАРАМИ. `_tick` только помечает куски; собирает их
# `_process` с запасом на кадр. Гони стенд ударами — и все пометки схлопнулись бы
# в одну пересборку на весь прогон, то есть стенд мерил бы не то, что в игре.
func _show_bench(args: PackedStringArray) -> void:
	# СТОРОЖ НАГРУЗКИ ПЕРВОЙ СТРОКОЙ — как и в самопроверке. Стенд весь про
	# миллисекунды, а машина у неё бывает занята редактором: без этого числа два
	# прогона сравнивать нельзя вовсе.
	var busy: float = _load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01),
		"× — " + ("ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ" if busy > LOAD_ALARM
			else "замерам можно верить"))
	var secs: float = _arg_num(args, "--secs", 45.0)
	plants.use_modules = _arg_num(args, "--modules", 1.0) > 0.5
	# ЧЕЙ ПОКАЗ МЕРЯЕМ. Мох и мак стоят разного: у кочки под сотню треугольников,
	# у маковой куртины под четыре тысячи на куст. `--kind=poppy` сеет мак.
	var kind: String = "moss"
	for a in args:
		if a.begins_with("--kind="):
			kind = a.substr(7)
	# `--beat-ms=N` — сколько кадр отдаёт удару сердца; большое число даёт прежнее
	# «весь удар в одном кадре», и так видно, что дало его разложение.
	plants.beat_ms = _arg_num(args, "--beat-ms", plants.BEAT_MS)
	# `--slices=1` собирает куст целиком, как до 12.09.2026: этим и видно, что
	# дало деление тяжёлого растения на доли.
	plants.slice_cap = int(_arg_num(args, "--slices", float(plants.PART_MAX)))
	# `--steps=0` — подготовка куста мака без деления на шаги, как до 13.09.2026:
	# сравнивать с ним прогонами вперемешку, а не с числами прошлого дня.
	plants.step_split = _arg_num(args, "--steps", 1.0) > 0.5
	plants._rng.seed = 20260904
	_seed_moss(int(_arg_num(args, "--seeds", 6.0)), kind)
	_flush_chunks()
	plants.flush_now()
	plants.built_reset()
	# `--switch` — ВРЕМЯ ПЕРЕКЛЮЧАЕТСЯ ПО РАСПИСАНИЮ, как его переключает игрок: 1×,
	# 2×, ½×, стоп и снова 1×. Её слово 14.09.2026: «время поломано. Рост скачет
	# только при переключении скоростей течения времени и стопа». Стенд смотрит на
	# каждое растение глазами экрана — каким его ВИДНО (память догона) и какое оно
	# ЕСТЬ (зрелость) — и по каждому отрезку печатает, поспевает ли видимое за
	# настоящим (`_switch_leg_report`).
	var plan: Array = []
	if "--switch" in args:
		plan = [[1.0, 12.0], [2.0, 12.0], [0.5, 12.0], [0.0, 8.0], [1.0, 12.0]]
		secs = 0.0
		for leg in plan:
			secs += float(leg[1])
	var frames: int = int(secs * 60.0)
	var leg_i: int = -1
	var leg_start: int = 0
	var leg_end: int = 0
	var probe: Dictionary = {}
	var win: Dictionary = {}
	var leg: Dictionary = {}
	var prev_vis: float = 0.0
	var t0 := Time.get_ticks_usec()
	# ОЧЕРЕДЬ МЕРЯЕМ ТОЖЕ, И ОНА ВАЖНЕЕ СЧЁТА. Запас на кадр (`REBUILD_MS`)
	# держит цену сверху сам: набралась очередь — и кусков в секунду собирается
	# ровно столько, сколько влезает в запас, сколько бы их ни пометили. Тогда
	# лишние метки уходят не в счёт, а в ОТСТАВАНИЕ: сад показан таким, каким
	# был. Значит, у правки два разных исхода, и по одному счёту их не различить.
	var queue_top: int = 0
	var queue_sum: float = 0.0
	# ЦЕНА КАДРА — ТО, ЧТО ВИДИТ ГЛАЗ (11.09.2026). Счёт пересборок говорит, сколько
	# работы, а рывок делает не работа вообще, а ОДИН дорогой кадр. Кадр при
	# шестидесяти в секунду — 16.7 мс на всё, и сад из них берёт свою долю: рост и
	# пересборку. Считаем самый дорогой кадр и сколько кадров сад один вытянул за
	# половину и за весь срок кадра.
	var frame_top: float = 0.0
	var frames_half: int = 0
	var frames_full: int = 0
	var full_by: Array = []
	full_by.resize(int(ceil(float(frames) / 300.0)))
	full_by.fill(0)
	for i in range(frames):
		if not plan.is_empty() and i >= leg_end:
			if leg_i >= 0:
				_switch_leg_report(plan[leg_i], leg, probe, prev_vis)
				prev_vis = float(leg["vis"])
			leg_i += 1
			plants.time_scale = float(plan[leg_i][0])
			leg_start = i
			leg_end = i + int(float(plan[leg_i][1]) * 60.0)
			leg = {"vis": 0.0, "tru": 0.0, "windows": 0, "rush": 0, "stall": 0,
				"moved_at": -1, "start": i}
			win.clear()
		var tf: int = Time.get_ticks_usec()
		plants._process(1.0 / 60.0)
		var spent: float = float(Time.get_ticks_usec() - tf) / 1000.0
		frame_top = maxf(frame_top, spent)
		if spent > 8.3:
			frames_half += 1
		if spent > 16.7:
			frames_full += 1
			full_by[int(float(i) / 300.0)] = int(full_by[int(float(i) / 300.0)]) + 1
		var q: int = plants.dirty_count()
		queue_top = maxi(queue_top, q)
		queue_sum += float(q)
		if plan.is_empty():
			continue
		# ГЛАЗАМИ ЭКРАНА: насколько каждое растение подросло на вид и на деле за
		# этот кадр. Окно в секунду — чтобы настоящий рост, идущий ударами по 0.15 с,
		# успел набраться и отношение видимого к настоящему что-то значило.
		var moved: bool = false
		for pid in plants.patches:
			var pv: Vector2 = plants.show_probe(plants.patches[pid])
			if pv.x < 0.0:
				continue
			if probe.has(pid):
				var was: Vector2 = probe[pid]
				var dv: float = maxf(pv.x - was.x, 0.0)
				var dtru: float = maxf(pv.y - was.y, 0.0)
				leg["vis"] = float(leg["vis"]) + dv / maxf(pv.y, 0.000001)
				leg["tru"] = float(leg["tru"]) + dtru / maxf(pv.y, 0.000001)
				if dv > pv.y * 0.00002:
					moved = true
				win[pid] = Vector2(win.get(pid, Vector2.ZERO)) + Vector2(dv, dtru) \
					/ maxf(pv.y, 0.000001)
			probe[pid] = pv
		if moved:
			leg["moved_at"] = i
		if (i - leg_start) % 60 == 59:
			for pid in win:
				var w: Vector2 = win[pid]
				if w.y > 0.002:
					leg["windows"] = int(leg["windows"]) + 1
					if w.x > 2.0 * w.y:
						leg["rush"] = int(leg["rush"]) + 1
					elif w.x < 0.25 * w.y:
						leg["stall"] = int(leg["stall"]) + 1
			win.clear()
	if not plan.is_empty():
		_switch_leg_report(plan[leg_i], leg, probe, prev_vis)
		plants.time_scale = 1.0
	plants.flush_now()
	var whole: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var live: int = plants.patches.size()
	print("Показ роста (", kind, "): ", secs, " с роста, растений ", live,
		"; пересборок ", plants.built_all, " на ",
		snappedf(plants.built_ms, 0.1), " мс — это ",
		snappedf(plants.built_ms / maxf(secs, 0.001), 0.1),
		" мс на секунду роста, ",
		snappedf(plants.built_ms / maxf(float(plants.built_all), 1.0), 0.01),
		" мс на кусок и ",
		snappedf(float(plants.built_all) / maxf(float(live), 1.0), 0.01),
		" пересборки на кочку")
	print("Показ роста: меток от ступеней роста — ", plants.marks_step,
		"; остальные пересборки завели рождения, гибель и правка земли")
	print("Показ роста: очередь кусков — в среднем ",
		snappedf(queue_sum / maxf(float(frames), 1.0), 0.1),
		", самая длинная ", queue_top,
		" (пусто — цену держат метки, набралась — запас на кадр,",
		" а лишние метки уходят в отставание сада)")
	print("Показ роста: весь прогон ", snappedf(whole, 0.1), " мс, из них ",
		snappedf(100.0 * plants.built_ms / maxf(whole, 0.001), 0.1),
		"% — пересборка; остальное сам рост")
	print("Показ роста: кадры — самый дорогой ", snappedf(frame_top, 0.1),
		" мс; дороже половины кадра (8.3 мс) ", frames_half, ", дороже целого",
		" (16.7 мс) ", frames_full, " из ", frames,
		" — второе число и есть рывки, которые видно")
	print("Показ роста: кадров дороже целого по пятисекундкам — ", full_by)
	if plants.bush_lays > 0:
		print("Показ роста: куст мака по частям — укладка стеблей ",
			plants.bush_lays, " раз, в среднем ",
			snappedf(plants.bush_lay_ms / float(plants.bush_lays), 0.01),
			" мс, самая дорогая ", snappedf(plants.bush_lay_top, 0.1),
			" мс; помехи с отворотом листьев — в среднем ",
			snappedf(plants.bush_block_ms / float(plants.bush_lays), 0.01),
			" мс, самые дорогие ", snappedf(plants.bush_block_top, 0.1),
			" мс; сборка стеблей одной доли — самая дорогая ",
			snappedf(plants.bush_emit_top, 0.1), " мс. Пересборке отведено ",
			plants.REBUILD_MS, " мс на кадр")
	print("Показ роста: укладка стеблей по частям — самый долгий шаг ",
		snappedf(plants.lay_step_top, 0.1), " мс (целиком куст — до ", snappedf(plants.bush_lay_top, 0.1), " мс)")
	print("Показ роста: головки — показано ", plants.heads_noted, ", цветком мимо бутона ",
		plants.heads_skip_flower, ", коробочкой мимо цветка ", plants.heads_skip_pod,
		" (её правило: открытый цветок — только после бутона; норма — нули)")
	print("Показ роста: плавность — простой ",
		snappedf(100.0 * plants.morph_idle_s / maxf(plants.morph_span_s, 0.001), 0.1),
		"% времени между показами (доехало и стоит; после посадки ",
		snappedf(100.0 * plants.morph_born_idle_s
			/ maxf(plants.morph_born_span_s, 0.001), 0.1),
		"%), скачок при пересборке — в",
		" среднем ", snappedf(100.0 * plants.morph_jump_sum
			/ maxf(float(plants.morph_shows), 1.0), 0.01),
		"%, худший ", snappedf(100.0 * plants.morph_jump_top, 0.1),
		"% размера; перетасовок куста ", plants.morph_reshuffles, " на ",
		plants.morph_shows, " показов")
	# НАГРУЗКА В КОНЦЕ ПРОГОНА — вторым замером. В начале машина может быть
	# свободна, а к середине занята: 13.09.2026 прогон начался при 1.02×, соседние
	# шли при 2.9×, и сама укладка куста «подорожала» у него втрое при той же
	# работе. Миллисекундам верить, только если свободна и в начале, и в конце.
	var busy_end: float = _load_factor()
	print("Нагрузка машины в конце прогона: ", snappedf(busy_end, 0.01), "× — ",
		"ЗАМЕРАМ ВЫШЕ НЕ ВЕРИТЬ" if busy_end > LOAD_ALARM else "замерам можно верить")


# ОДИН ОТРЕЗОК РАСПИСАНИЯ `--switch`. Рост меряется в долях размера растения и
# складывается по всем растениям: «видимый к настоящему» — единица, когда экран
# поспевает; окна по секунде считают рывки (видимое быстрее настоящего вдвое) и
# стоянки (видимое четверти настоящего не набирает, а растение растёт). На стопе
# настоящего роста нет, и мерка другая: сколько сад ещё рос на вид и как долго.
func _switch_leg_report(plan_leg: Array, leg: Dictionary, probe: Dictionary,
		prev_vis: float) -> void:
	var speed: float = float(plan_leg[0])
	var leg_name: String = "стоп" if is_zero_approx(speed) else "%s×" % str(speed)
	var lag_sum := 0.0
	var lag_n := 0
	for pid in probe:
		var pv: Vector2 = probe[pid]
		if plants.patches.has(pid) and pv.y > 0.000001:
			lag_sum += (pv.y - pv.x) / pv.y
			lag_n += 1
	var moved_at: int = int(leg["moved_at"])
	var last_move: float = -1.0 if moved_at < 0 \
		else float(moved_at - int(leg["start"]) + 1) / 60.0
	if is_zero_approx(speed):
		print("Переключение времени, отрезок «стоп» (", plan_leg[1], " с): на вид сад",
			" ещё вырос на ", snappedf(float(leg["vis"]), 0.01),
			" размера растения в сумме — это ",
			snappedf(100.0 * float(leg["vis"]) / maxf(prev_vis, 0.000001), 0.1),
			"% видимого роста прошлого отрезка; последнее движение через ",
			snappedf(last_move, 0.01), " с после стопа (норма — ни одного движения)",
			"; отставание видимого от настоящего к концу — ",
			snappedf(100.0 * lag_sum / maxf(float(lag_n), 1.0), 0.1), "% размера")
		return
	var windows: int = maxi(int(leg["windows"]), 1)
	print("Переключение времени, отрезок «", leg_name, "» (", plan_leg[1],
		" с): видимый рост к настоящему ",
		snappedf(float(leg["vis"]) / maxf(float(leg["tru"]), 0.000001), 0.01),
		"; растение-секунд ", leg["windows"], ", из них рывков (видимое вдвое быстрее",
		" настоящего) ", snappedf(100.0 * float(leg["rush"]) / float(windows), 0.1),
		"%, стоянок (растёт, а на вид стоит) ",
		snappedf(100.0 * float(leg["stall"]) / float(windows), 0.1),
		"%; отставание видимого к концу отрезка ",
		snappedf(100.0 * lag_sum / maxf(float(lag_n), 1.0), 0.1), "% размера")


# =============================================================================
#  ОТПЕЧАТОК РОСТА  (`--printbench`)
# =============================================================================
#
# ЗАЧЕМ ОН ЕСТЬ. Ускорить рост можно двумя путями: делать ТО ЖЕ САМОЕ дешевле или
# делать МЕНЬШЕ. Второе судит её глаз. Первое глазом не судится вовсе — сад обязан
# выйти прежним до последнего знака, и доказать это может только число.
#
# Стенд растит сад УДАРАМИ СЕРДЦА, а не кадрами: кадры идут по часам машины, и
# что успело пересобраться к какому кадру, зависит от её нагрузки. Удары же
# одинаковы всегда. Каждые три секунды роста сад пересобирается целиком, и в
# отпечаток складываются все растения (место, зрелость, вид, размер, родитель) и
# все меши — вершины, нормали, развёртки, цвет и догон, в том порядке, в каком
# их собрала сборка.
#
# ЧИТАТЬ ТАК: отпечаток совпал с прогоном до правки — правка не изменила ни сада,
# ни его облика. Разошёлся — изменила, и «дешевле то же самое» не вышло.
#
# Заодно меряется цена: удар сердца в среднем и ХУДШИЙ (худший и есть рывок кадра
# в игре) и пересборка. `--kind=moss|poppy|vine`, `--secs=N`.
func _print_bench(args: PackedStringArray) -> void:
	var busy: float = _load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01),
		"× — " + ("ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ" if busy > LOAD_ALARM
			else "замерам можно верить"))
	var kind: String = "moss"
	for a in args:
		if a.begins_with("--kind="):
			kind = a.substr(7)
	var secs: float = _arg_num(args, "--secs", 45.0)
	# `--beat-slice=N` — рвать каждый удар сердца на куски по N растений (см.
	# `_tick` в `SpacePlants.gd`): проверка, что разложение удара по кадрам сада
	# не меняет.
	var slice: int = int(_arg_num(args, "--beat-slice", 0.0))
	# ЧАСЫ ДОГОНА — С НУЛЯ. Пока строился мир, кадры шли по настоящему времени, и
	# часы успели убежать на столько, сколько заняла постройка у этой машины в
	# этот раз. Догон пишет их в меш, и без обнуления меши у одного и того же
	# сада выходили разными от прогона к прогону.
	plants._grow_clock = 0.0
	plants._world_clock = 0.0
	plants._rng.seed = 20260904
	if kind == "vine" or kind == "liapoppy":
		_seed_structures()
		_flush_chunks()
		_seed_vine(kind)
	else:
		_seed_moss(6, kind)
	_flush_chunks()
	plants.flush_now()
	plants.built_reset()
	plants.mesh_print = 0
	plants.shape_print = 0
	plants.shape_verts = 0
	# СКОЛЬКО ДОЛЕЙ РАЗРЕШЕНО РАСТЕНИЮ. `--slices=1` собирает куст целиком, как
	# до 12.09.2026: этим и доказывается, что деление на доли не меняет формы —
	# сравнивать надо строку «форма».
	plants.slice_cap = int(_arg_num(args, "--slices", float(plants.PART_MAX)))
	# `--neighbors=0` — куст мака не смотрит на соседей. С ними укладка зависит от
	# порядка пересборки, и сравнение «целиком против долями» по форме честно только
	# без них: так проверяется, что остальная сборка облика не трогает.
	plants.neighbor_aware = _arg_num(args, "--neighbors", 1.0) > 0.5
	plants.use_modules = _arg_num(args, "--modules", 1.0) > 0.5
	plants.print_meshes = true
	var ticks: int = int(round(secs / plants.TICK))
	var beat_sum: float = 0.0
	var beat_top: float = 0.0
	var garden: int = 0
	for i in range(ticks):
		var t0: int = Time.get_ticks_usec()
		# ТОЛЧОК ПРИ ПОСАДКЕ ЛЬЁТСЯ, КАК В ИГРЕ: пока подарок не вылит, удар несёт
		# и его долю. Без этого посеянное стартовало бы без толчка, и сад вышел бы
		# вдвое реже того, что растёт на экране.
		var gift: float = plants.TICK if plants._burst_left > 0.0 else 0.0
		plants._burst_left -= plants.TICK
		if slice > 0:
			# УДАР НАРОЧНО РВЁТСЯ НА МЕЛКИЕ КУСКИ — так же, как в игре его рвёт
			# запас на кадр, только в предсказуемых местах. Отпечаток обязан выйти
			# тем же, что и без разрыва.
			plants.beat_slice = slice
			plants._beat_begin(plants.TICK, gift)
			while not plants._beat_run(1):
				pass
			plants.beat_slice = 0
		else:
			plants._tick(plants.TICK, gift)
		var took: float = float(Time.get_ticks_usec() - t0) / 1000.0
		beat_sum += took
		beat_top = maxf(beat_top, took)
		if (i + 1) % 20 == 0 or i == ticks - 1:
			plants.flush_now()
			garden = hash([garden, _garden_print()])
	# КОРОБОЧКИ ВИДА — тем же счётом, что у самопроверки (`spore_stats`): сад в
	# отпечатке один и тот же до знака, и число их сравнимо между прогонами кода —
	# а в самопроверке сад двигается от всякой правки рельефа.
	var spores: Vector2i = plants.spore_stats(kind)
	print("Отпечаток роста: коробочек у вида ", kind, " — ", spores.y, " на ",
		spores.x, " растениях")
	# ОТПЕЧАТОК ФОРМЫ СНИМАЕТСЯ ОДНОЙ ПОЛНОЙ ПЕРЕСБОРКОЙ В КОНЦЕ, а не копится
	# по ходу прогона. Копить его нельзя: с делением куста на доли соседняя
	# пометка пересобирает заодно и чужую долю, и накопленная сумма зависела бы
	# от того, сколько раз что пересобиралось, а не от того, что вышло.
	plants.shape_print = 0
	plants.shape_verts = 0
	# ОТПЕЧАТОК МЕШЕЙ ЭТА ПЕРЕСБОРКА НЕ ТРОГАЕТ. Он копится по ходу прогона, и
	# прибавь к нему лишнюю пересборку — эталоны всех видов сменились бы от
	# самого стенда при том же саде и тех же мешах. Так и вышло 13.09.2026: у
	# лианы, мха и лиамоха сменились меши при совпавших садах.
	var mesh_kept: int = plants.mesh_print
	plants.sedum_probe_reset()
	plants.sedum_probe = true
	for cell in plants.by_cell.keys():
		plants._mark_cell(cell)
	plants.flush_now()
	plants.sedum_probe = false
	plants.mesh_print = mesh_kept
	plants.print_meshes = false
	if PlantsData.ITEMS.has(kind) and PlantsData.ITEMS[kind].has("sedum"):
		var tufts: int = maxi(plants.sedum_tufts, 1)
		var stems: int = maxi(plants.sedum_stems, 1)
		print("Мах: кочек ", plants.sedum_tufts, ", стебельков ", plants.sedum_stems,
			" (", snappedf(float(plants.sedum_stems) / float(tufts), 0.1), " на кочку), веточек ",
			plants.sedum_twigs, ", коробочек ", plants.sedum_pods, ", волосков ",
			plants.sedum_hairs, "; высота стебелька в среднем ",
			snappedf(plants.sedum_tall_sum / float(stems) * 100.0, 0.1), " см, наибольшая ",
			snappedf(plants.sedum_tall_top * 100.0, 0.1), " см; краснота в среднем ",
			snappedf(plants.sedum_red_sum / float(stems) * float(PlantsData.ITEMS[kind].get("red_reach", 0.5)) * 100.0, 0.1),
			"% длины; треугольников ", plants.sedum_tris, " (", plants.sedum_tris / tufts, " на кочку)")
	if PlantsData.ITEMS.has(kind) and PlantsData.is_plant(kind) \
			and SpacePlantsScript._needs_cushion(PlantsData.ITEMS[kind]):
		print("Площадь ковра ", kind, ": ", snappedf(plants.carpet_area(kind), 0.01), " м²")
	print("Отпечаток роста (", kind, "): ", secs, " с роста, ударов ", ticks,
		", растений ", plants.patches.size(), "; удар сердца в среднем ",
		snappedf(beat_sum / maxf(float(ticks), 1.0), 0.01), " мс, худший ",
		snappedf(beat_top, 0.1), " мс; пересборка ",
		snappedf(plants.built_ms, 0.1), " мс на ", plants.built_all, " кусков")
	print("Отпечаток роста: сад ", garden, ", меши ", plants.mesh_print,
		", форма ", plants.shape_print, " на ", plants.shape_verts, " вершинах",
		" — совпали с прогоном до правки, значит сад и его облик прежние. ФОРМА",
		" не зависит от того, на сколько мешей разложен куст: её и сравнивать,",
		" если менялось деление на доли")


func _garden_print() -> int:
	var keys: Array = plants.patches.keys()
	keys.sort()
	var h: int = 0
	for pid in keys:
		var p: Dictionary = plants.patches[pid]
		h = hash([h, pid, p["pos"], p["m"], p["id"], p["bulk"],
			p.get("from", -1)])
	return h


# =============================================================================
#  СТЕНД СОСТОЯНИЙ  (`--statebench`)
# =============================================================================
#
# Семь ступеней (её решения 02.10.2026) на каждом виде: один и тот же посев растёт
# при каждой ступени, рядом — сколько выросло и сколько цветёт против нейтральной.
# Дальше: до какой секунды жизни растение расползается (высшая фаза — дольше на
# треть), спасается ли умирающее за 15 секунд и не спасается ли позже, родится ли
# гибрид от угнетённых родителей. Ключи `--kind=`, `--secs=N`.
func _state_bench(args: PackedStringArray) -> void:
	var busy: float = _load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01), "×")
	var secs: float = _arg_num(args, "--secs", 45.0)
	var kinds: Array = ["moss", "liamoss", "vine", "poppy"]
	var levels: Array = [0, -3, -2, -1, 1, 2, 3]
	for a in args:
		if a.begins_with("--kind="):
			kinds = Array(a.substr(7).split(","))
		if a.begins_with("--levels="):
			levels = []
			for part in a.substr(9).split(","):
				levels.append(part.to_int())
	_seed_structures()
	_flush_chunks()
	# ЛОЗУ — ДО КОНЦА ЖИЗНИ: она ветвится, и прибавка скорости у неё множится сама на
	# себя, так что честно сравнивать только доросшие (высшая фаза живёт 117 с).
	var vine_secs: float = maxf(secs, plants.GROW_SPAN * plants.OVER_GROW + 10.0)
	for kind in kinds:
		var base: Dictionary = {}
		for lv in levels:
			var got: Dictionary = _state_grow(kind, str(lv), secs) if kind != "vine" \
				else _state_vines(str(lv), vine_secs)
			if lv == 0 or base.is_empty():
				base = got
			print("Состояния, ", kind, (" (середина по семи посевам, метёлки — сумма, "
				+ str(vine_secs) + " с)" if kind == "vine" else ""),
				", ступень ", "%+d" % lv, ": растений ",
				got["plants"], " (", _state_share(got["plants"], base["plants"]),
				"), цветения ", got["organs"], " (",
				_state_share(got["organs"], base["organs"]), ")",
				(", первое цветение на " + str(snappedf(float(got["first"]), 0.1))
					+ "-й секунде" if float(got["first"]) >= 0.0 else ", не цвёл"),
				(", зацвело лоз " + str(got.get("bloomers", 0)) + " из "
					+ str(BENCH_SEEDS.size()) + ", метёлка "
					+ str(snappedf(float(got["plume"]), 0.1))
					+ " звена, узлов годного поколения выбрано цвести "
					+ str(got["picked"]) + " из " + str(got["able"]) + " ("
					+ _state_share(got["picked"], got["able"]) + ")"
					if kind == "vine" else ""),
				", перерос ×", snappedf(float(got["over"]), 0.01),
				", умерло ", got["dead"], ", умирает ", got["dying"])
	for mode in ["0", "3"]:
		print("Состояния, предел роста: при ступени ", mode,
			" мох расползается до ", snappedf(_state_life(mode), 0.1),
			"-й секунды жизни (обычный предел ", plants.GROW_SPAN, ", высшая фаза ×",
			plants.OVER_GROW, ")")
	for hold in [10.0, 16.0]:
		_state_reset("")
		_state_seed("moss")
		_state_ticks(20.0)
		var before: int = plants.patches.size()
		plants.state_test = "-3"
		plants.restate_all()
		_state_ticks(hold)
		plants.state_test = ""
		plants.restate_all()
		_state_ticks(10.0)
		var after: Dictionary = plants.state_stats("moss")
		print("Состояния, умирание: мох ", before, " кочек, ", hold,
			" с при ступени −3, затем нейтрально — умерло ", after["dead"],
			", живых ", int(after["plants"]) - int(after["dead"]),
			" (спасти можно только раньше ", plants.DYING_SECS, " с)")
	for mode in ["-1", "0"]:
		_state_reset(mode)
		var was: Vector3i = plants.meet_stats()
		var at: Vector3 = _test_spot()
		plants.plant_at(at, "vine")
		for i in range(8):
			var a: float = TAU * float(i) / 8.0
			plants.plant_at(at + Vector3(cos(a), 0.0, sin(a)) * 0.45, "moss")
		_state_ticks(69.0)
		var met: Vector3i = plants.meet_stats() - was
		print("Состояния, гибрид: родители на ступени ", mode, " — касаний ", met.x,
			", родилось лиамоха ", met.y, " (её решение: пока с нейтральной)")


func _state_reset(mode: String) -> void:
	plants.clear_all()
	plants._next = 1
	plants._rng.seed = 20260904
	plants._state_clock = 0.0
	plants._burst_left = 0.0
	plants.state_test = mode


func _state_seed(kind: String) -> void:
	if kind == "vine":
		_seed_vine()
	else:
		_seed_moss(6, kind)


# На какой секунде роста появился первый орган цветения — у вида `kind`, если он
# задан; меряется раз в секунду. Минус единица — не цвёл.
var _state_first: float = -1.0

func _state_ticks(secs: float, kind: String = "") -> void:
	var per_sec: int = maxi(1, int(round(1.0 / plants.TICK)))
	var trace: bool = "--trace" in OS.get_cmdline_user_args()
	var t0: int = Time.get_ticks_msec()
	for i in range(int(round(secs / plants.TICK))):
		var gift: float = plants.TICK if plants._burst_left > 0.0 else 0.0
		plants._burst_left -= plants.TICK
		var tb: int = Time.get_ticks_msec()
		plants._tick(plants.TICK, gift)
		if trace and (i % 20 == 0 or Time.get_ticks_msec() - tb > 500):
			print("  след: ", snappedf(float(i) * plants.TICK, 0.1), " с, растений ",
				plants.patches.size(), ", живых ", plants._live.size(), ", удар ",
				Time.get_ticks_msec() - tb, " мс, всего ", Time.get_ticks_msec() - t0, " мс")
		if kind != "" and _state_first < 0.0 and (i + 1) % per_sec == 0 \
				and int(plants.state_stats(kind)["organs"]) > 0:
			_state_first = float(i + 1) * plants.TICK


func _state_grow(kind: String, mode: String, secs: float) -> Dictionary:
	_state_reset(mode)
	_state_seed(kind)
	_state_first = -1.0
	_state_ticks(secs, kind)
	var got: Dictionary = plants.state_stats(kind)
	got["first"] = _state_first
	return got


# ЛОЗА — ПО СЕМИ ПОСЕВАМ, СЕРЕДИНОЙ: одна лоза от посева к посеву разнится вчетверо
# (стенд лианы), и по одному прогону ступень от случая не отличить.
func _state_vines(mode: String, secs: float) -> Dictionary:
	var rows: Array = []
	var firsts: Array = []
	for s in BENCH_SEEDS:
		_state_reset(mode)
		plants._rng.seed = int(s)
		if "--trace" in OS.get_cmdline_user_args():
			print("  след: посев ", s, ", ступень ", mode)
		_seed_vine()
		_state_first = -1.0
		_state_ticks(secs, "vine")
		rows.append(plants.state_stats("vine"))
		if _state_first >= 0.0:
			firsts.append(_state_first)
	var out: Dictionary = rows[0].duplicate()
	# ПЕРВОЕ ЦВЕТЕНИЕ — середина по тем лозам, что зацвели вообще.
	firsts.sort()
	@warning_ignore("integer_division")
	var mid_first: int = firsts.size() / 2
	out["first"] = float(firsts[mid_first]) if not firsts.is_empty() else -1.0
	out["bloomers"] = firsts.size()
	for key in ["plants", "dead", "dying"]:
		var vals: Array = []
		for r in rows:
			vals.append(float(r[key]))
		vals.sort()
		@warning_ignore("integer_division")
		var mid: int = vals.size() / 2
		out[key] = int(vals[mid])
	# МЕТЁЛКИ — СУММОЙ ПО ВСЕМ СЕМИ, а не серединой: за полторы минуты у большинства
	# лоз их ноль-две, и середина говорила бы «ноль» на любой ступени.
	var heads: int = 0
	var long_sum: float = 0.0
	out["able"] = 0
	out["picked"] = 0
	for r in rows:
		heads += int(r["organs"])
		long_sum += float(r["plume"]) * float(r["organs"])
		out["able"] += int(r["able"])
		out["picked"] += int(r["picked"])
	out["organs"] = heads
	out["plume"] = long_sum / maxf(float(heads), 1.0)
	return out


# ДО КАКОЙ СЕКУНДЫ ЖИЗНИ ИДЁТ РАСПОЛЗАНИЕ: сад растёт нейтрально, часы всех кочек
# переводятся на 80-ю секунду, ступень ставится, и ловится последнее рождение.
func _state_life(mode: String) -> float:
	_state_reset("")
	_state_seed("moss")
	_state_ticks(30.0)
	for pid in plants.patches:
		plants.patches[pid]["lived"] = 80.0
		plants._live[pid] = true
	plants.state_test = mode
	plants.restate_all()
	var n: int = plants.patches.size()
	var last: float = 0.0
	for i in range(int(round(50.0 / plants.TICK))):
		plants._tick(plants.TICK)
		if plants.patches.size() > n:
			n = plants.patches.size()
			last = float(i + 1) * plants.TICK
	return 80.0 + last


func _state_share(a, b) -> String:
	if int(b) <= 0:
		return "—"
	return str(int(round(100.0 * float(a) / float(b)))) + "%"


# =============================================================================
#  СТЕНД ОТКЛИКА  (`--dabbench`)
# =============================================================================
#
# ЗАЧЕМ ОН ЕСТЬ. Самопроверка меряет мазок ОДНИМ ЧИСЛОМ — `_dab` плюс пересборка
# всех помеченных кусков разом. В игре так не бывает никогда: куски собирает
# кадр за кадром `_flush_chunks_some` с запасом. Значит, за одним числом прячутся
# ДВЕ РАЗНЫЕ БЕДЫ, и лечатся они разным:
#
#   1. ДОРОГОЙ КАДР — рывок. Кусок пересобирается целиком, и если он один стоит
#      дороже запаса, кадр всё равно столько стоит: запас его не удержит.
#   2. ОТСТАВАНИЕ — земля догоняет руку не сразу. Само по себе не беда (рост
#      именно так и показывается), но у ЗЕМЛИ есть тонкость, которой нет у
#      растений: курсор целится по телу столкновений куска. Пока кусок не
#      пересобран, кисть бьёт по вчерашнему рельефу.
#
# Стенд идёт кадрами, как игра, и печатает обе порознь. Три случая:
#
#   • ОДИН МАЗОК — щелчок. Сколько кусков помечено, во что они обходятся и
#     сколько кадров земля догоняет руку.
#   • УДЕРЖАНИЕ НА МЕСТЕ — так насыпают холм. Кисть повторяется сама, метя раз
#     за разом те же куски.
#   • ВЕДЁННЫЙ МАЗОК — так проводят гряду. Худший случай: под кисть всё время
#     заходят новые куски, и очередь пополняется быстрее, чем убывает.
#
# Скорость руки в ведённом мазке взята 2 м/с и меняется ключом `--speed=`:
# остров 32 м поперёк, то есть это неспешное движение секунд на пятнадцать
# через весь мир. Число условное, и потому вынесено в ключ.
func _dab_bench(args: PackedStringArray) -> void:
	var busy: float = _load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01),
		"× — " + ("ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ" if busy > LOAD_ALARM
			else "замерам можно верить"))
	var speed: float = _arg_num(args, "--speed", 2.0)
	var secs: float = _arg_num(args, "--secs", 2.0)
	print("Запас на кадр ", snappedf(CHUNK_MS, 0.1), " мс; весь кадр при 60 в",
		" секунду — 16.7 мс")
	var home: Vector3 = _test_spot()
	for width in [1, 2, 3]:
		brush = width
		var rad: float = _brush_radius()
		# КАЖДАЯ ШИРИНА РАБОТАЕТ ПО СВОЕЙ ЗЕМЛЕ, а не по перекопанной предыдущей:
		# иначе третья кисть мерила бы холм, насыпанный первыми двумя.
		var at: Vector3 = home + Vector3(0.0, 0.0, float(width - 2) * 9.0)

		# --- один мазок -----------------------------------------------------
		_flush_chunks()
		built_reset()
		grid.dab_reset()
		var t_dab: int = Time.get_ticks_usec()
		_dab(at, _stroke_amount(), "ground", false)
		var dab_ms: float = float(Time.get_ticks_usec() - t_dab) / 1000.0
		var marked: int = _dirty_chunks.size()
		var frames: int = 0
		var worst_frame: float = 0.0
		while not _dirty_chunks.is_empty() and frames < 900:
			var t0: int = Time.get_ticks_usec()
			_flush_chunks_some()
			worst_frame = maxf(worst_frame,
				float(Time.get_ticks_usec() - t0) / 1000.0)
			frames += 1
		# САМА ПРАВКА ЗЕМЛИ И СБОРКА МЕШЕЙ — ДВЕ РАЗНЫЕ ЦЕНЫ, и путать их нельзя.
		# Правку кадр платит ЦЕЛИКОМ И СРАЗУ: её не разложить по кадрам, поле
		# должно измениться в тот же миг, когда рука нажала. Меши идут с запасом.
		print("Кисть ", width, " (радиус ", snappedf(rad, 0.01),
			" м), щелчок: правка земли ", snappedf(dab_ms, 0.1),
			" мс ЦЕЛИКОМ В ОДНОМ КАДРЕ, меши ", snappedf(built_ms, 0.1),
			" мс на ", marked, " кусков с запасом — из них форма ",
			snappedf(built_form_ms, 0.1), ", тело столкновений ",
			snappedf(built_body_ms, 0.1), "; самый дорогой кусок ",
			snappedf(built_worst, 0.2), " мс")
		print("Кисть ", width, ", правка земли по частям: семена ",
			snappedf(grid.dab_seeds_ms, 0.1), " (перебрано ", grid.dab_seeds_seen,
			", правку получили ", grid.dab_seeds_hit, "), растушёвка ",
			snappedf(grid.dab_relax_ms, 0.1), ", складки и швы ",
			snappedf(grid.dab_stone_ms, 0.1), ", поле и огранка ",
			snappedf(grid.dab_fill_ms, 0.1), ", впадина и затенение ",
			snappedf(grid.dab_look_ms, 0.1), ", порода и метка кусков ",
			snappedf(after_ms, 0.1), " мс")
		print("Кисть ", width, ", щелчок кадрами: земля догнала руку за ", frames,
			" кадров (", snappedf(float(frames) / 60.0, 0.01),
			" с), самый дорогой кадр ", snappedf(worst_frame, 0.1), " мс")

		# --- удержание на месте и мазок с ведением --------------------------
		for moving in [false, true]:
			built_reset()
			var step: float = _hold_step()
			var wait: float = HOLD_FIRST
			var pos: Vector3 = at
			var nframes: int = int(secs * 60.0)
			var worst: float = 0.0
			var over: int = 0
			var queue_top: int = 0
			var queue_sum: float = 0.0
			var dabs: int = 0
			# КАДР МЕРЯЕМ ЦЕЛИКОМ, вместе с правкой земли. В игре обе работы
			# делает один и тот же `_process`: сперва `_hold_tick` повторяет
			# мазок, следом `_flush_chunks_some` собирает меши. Мерить их порознь
			# значит не увидеть самого рывка — он-то и приходится на кадр,
			# которому досталось и то и другое.
			for _f in range(nframes):
				var dt: float = 1.0 / 60.0
				var t1: int = Time.get_ticks_usec()
				wait -= dt
				var hit: bool = false
				if wait <= 0.0:
					wait = step
					_dab(pos, _stroke_amount(), "ground", false)
					dabs += 1
					hit = true
				# Ровно как в игре (см. `_process`): кадру с мазком не даём
				# ничего, в первом пустом досчитываем облик, в остальных меши.
				if not hit:
					if grid.look_pending():
						grid.flush_look(LOOK_MS)
					if not _dirty_chunks.is_empty():
						_flush_chunks_some()
				var ms: float = float(Time.get_ticks_usec() - t1) / 1000.0
				if moving:
					pos += Vector3(1, 0, 0) * speed * dt
				worst = maxf(worst, ms)
				if ms > 16.7:
					over += 1
				queue_top = maxi(queue_top, _dirty_chunks.size())
				queue_sum += float(_dirty_chunks.size())
			# И ДОГОНЯЕМ ХВОСТ: сколько кадров земля доводит начатое уже после
			# того, как руку отпустили. Это и есть то, что видно глазом.
			var tail: int = 0
			while (grid.look_pending() or not _dirty_chunks.is_empty()) and tail < 900:
				if grid.look_pending():
					grid.flush_look(LOOK_MS)
				if not _dirty_chunks.is_empty():
					_flush_chunks_some()
				tail += 1
			print("Кисть ", width, ", ", ("ведённый мазок" if moving
					else "удержание на месте"), ": ", dabs, " мазков за ",
				snappedf(secs, 0.1), " с, повтор раз в ", snappedf(step, 0.01),
				" с; кадров дороже 16.7 мс — ", over, " из ", nframes,
				", самый дорогой ", snappedf(worst, 0.1), " мс")
			print("Кисть ", width, ", ", ("ведённый мазок" if moving
					else "удержание на месте"), ": очередь в среднем ",
				snappedf(queue_sum / maxf(float(nframes), 1.0), 0.1),
				" кусков, самая длинная ", queue_top, "; после отпускания земля",
				" догоняла ещё ", tail, " кадров (",
				snappedf(float(tail) / 60.0, 0.01), " с)")
	brush = 1


# =============================================================================
#  СТЕНД РОСТА КИСТЬЮ  (`--growbench`)
# =============================================================================
#
# ЗАЧЕМ ОН ЕСТЬ. Сад растёт двумя путями — временем и рукой, — и кисть роста
# задумана ГЛАВНЫМ из них: бегущее время доживает своё. Значит, выращенная кистью
# лоза обязана выходить такой же, как выращенная временем. Все прежние проверки
# растили её `_tick`-ом, то есть ВРЕМЕНЕМ, и разницы между путями не видели вовсе.
#
# А разница была, и крупная: по жалобе пользователя 2026-08-29 «лианы поломались,
# почти не ветвятся, листья аномально мелкие». Стенд растит одну и ту же лозу
# обоими путями и печатает числа рядом.
#
# ЧИТАТЬ ТАК: развилок на звено и листьев на звено должно быть ОДНОГО ПОРЯДКА в
# обеих строках. Ноль развилок во второй строке — это и есть та поломка.
# РАСТИМ У ГЛЫБЫ, А НЕ НА ЛУГУ, и это не мелочь. Арки родятся ТАМ, ГДЕ ЕСТЬ
# ОПОРА: на ровном месте вольной ветви и отрываться реже (`air_flat`), и вверх
# ходу нет вовсе (`air_rise_prop`). Кадры пользователя — лоза на камне, туда же
# ставим и стенд.
func _grow_bench() -> void:
	plants._rng.seed = 20260829
	_seed_structures()
	_flush_chunks()
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	_seed_vine()
	var at := Vector3.ZERO
	for pid in plants.patches:
		if String(plants.patches[pid]["id"]) == "vine":
			at = plants.patches[pid]["pos"]
			break
	for _i in range(600):
		plants._tick(0.15)
	var by_time: Dictionary = plants.vine_stats()
	var arch_time: Dictionary = plants.arch_stats()

	# КИСТЬЮ — ПО ТРЁМ ПОСЕВАМ, И ЭТО НЕ ПРИДИРКА. У лозы разброс огромный, а
	# всякая правка роста ещё и сдвигает общий поток случайности: сравнив «до» и
	# «после» по одному прогону, читаешь шум и принимаешь его за работу. На арках
	# я на это и наступил — 1.27 против 1.09 оказались одним и тем же.
	var was_tool: String = current_tool
	var was_time: float = plants.time_scale
	var by_hand: Dictionary = {}
	var arch_hand: Dictionary = {}
	for s in [20260829, 7, 424242]:
		for pid in plants.patches.keys():
			plants.remove_at(pid)
		plants._rng.seed = int(s)
		# Для сравнения с ростом от времени меряем кисть отдельно, на паузе.
		current_tool = "grow"
		plants.time_scale = 0.0
		plants.plant_at(at, "vine")
		# Мазок ДЕРЖАТ: в игре он повторяется десятками раз в секунду, пока
		# кнопка нажата. Раз в шесть кадров — примерно то же, потолок подарка
		# всё равно не даёт скопить больше своего.
		for i in range(2400):
			if i % 6 == 0:
				_wake_plants(at, _brush_radius())
			plants._process(1.0 / 60.0)
		plants.time_scale = was_time
		current_tool = was_tool
		var one: Dictionary = plants.vine_stats()
		var arcs_one: Dictionary = plants.arch_stats()
		for k in one:
			if one[k] is int or one[k] is float:
				by_hand[k] = (by_hand.get(k, 0) if by_hand.has(k) else 0) + one[k]
		for k in arcs_one:
			arch_hand[k] = int(arch_hand.get(k, 0)) + int(arcs_one[k])

	for row in [["временем", by_time, arch_time], ["кистью  ", by_hand, arch_hand]]:
		var out: Dictionary = row[1]
		var arcs: Dictionary = row[2]
		var links: float = maxf(1.0, float(out["links"]))
		print("Стенд роста ", row[0], ": звеньев ", out["links"],
			", развилок ", out["forks"], " (", snappedf(float(out["forks"]) / links, 0.001),
			" на звено), листьев ", out["leaves"], " (",
			snappedf(float(out["leaves"]) / links, 0.01),
			" на звено), дальний порядок ветви ", out["order"])
		# АРКИ — на сотню звеньев, иначе два прогона разной величины не сравнить.
		# И ПОРОЗНЬ: при спуске (их и просили убавить) и всего.
		print("Стенд роста ", row[0], ": арок ПРИ СПУСКЕ ", arcs["falling"],
			" — ", snappedf(float(arcs["falling"]) / links * 100.0, 0.01),
			" на сто звеньев; из них перелазов ", arcs["fall_rode"],
			", плетей ", arcs["fall_hang"], " (вольных ",
			arcs["fall_hang_free"], ")",
			"; всего арок ", arcs["arches"], " (перелазов ", arcs["rode"],
			", плетей ", arcs["hang"], ") из ", arcs["runs"], " пробегов")
		# ПЛЕТИ РЯДОМ С АРКАМИ — чтобы видеть цену: арки-то делают они, и убавить
		# арки, потеряв заодно все занавесы, было бы не починкой, а разменом.
		print("Стенд роста ", row[0], ": свисающих плетей ", out["plaits"],
			", звеньев в них ", out["hangs"], ", самая длинная ", out["plait"],
			" звеньев и свесилась на ", snappedf(float(out["drop"]) * 100.0, 0.1),
			" см")
	for pid in plants.patches.keys():
		plants.remove_at(pid)
	await get_tree().physics_frame
	_check_growth_brush()
	plants.flush_now()


func _check_growth_brush() -> void:
	for speed in range(SPEEDS.size()):
		_set_time_scale(speed)
		_select_tool("grow")
		_seed_moss(1)
		var points: Array = plants.patches.keys()
		if points.size() != 1:
			push_error("Проверка кисти: не удалось посадить мох")
			return
		var point: Dictionary = plants.patches[points[0]]
		point["burst"] = 0.0
		var at: Vector3 = point["pos"]
		camera.global_position = at + Vector3(0, 5, 0.1)
		camera.look_at(at)
		_apply_at(get_viewport().get_visible_rect().get_center(), false)
		var gift: float = point.get("burst", 0.0)
		print("Кисть «Рост» при скорости ", time_scale, "×: добавлено %.2f с роста" % gift)
		if gift <= 0.0 or time_scale != SPEEDS[speed]["value"]:
			push_error("Кисть «Рост» не сработала на выбранной скорости")
		plants.remove_at(points[0])


func _seed_vine(id: String = "vine") -> void:
	if _cliff_focus == Vector3.ZERO:
		return
	# ИЩЕМ ПО ЯЧЕЙКАМ, А НЕ ПО КОЛЬЦУ ВОКРУГ. Кольцо на высоте самой глыбы висит
	# в воздухе: земля вокруг неё ниже, и поиск поверхности оттуда не достаёт.
	# Ячейка же сама лежит там, где лежит.
	var near: Array = []
	var in_band := 0
	var flat_enough := 0
	var on_face := 0
	for cell in range(grid.seeds.size()):
		if not grid.in_play(cell):
			continue
		var s: Vector3 = grid.seeds[cell]
		var flat: float = Vector2(s.x - _cliff_focus.x, s.z - _cliff_focus.z).length()
		# ПОЯС ОТОДВИНУТ. Глыба сложена из четырёх колонн и вширь идёт метра на
		# три: в поясе 1.2–2.6 м от середины лежат её же бока, а не ровная земля,
		# и лиане неоткуда было бы к ней идти. Замерено: годных мест там ноль.
		if flat < 2.4 or flat > 4.5:
			continue
		in_band += 1
		# СПРАШИВАЕМ ТУ ЖЕ ЗЕМЛЮ, ЧТО И ПОСАДКА, и требуем, чтобы она смотрела
		# ВВЕРХ. Остров — замкнутая оболочка, у него есть и низ; рядом с глыбой
		# ближайшей поверхностью к ячейке нередко оказывается исподняя сторона, и
		# посадка такие места отвергает — правильно, но молча.
		var spot: Dictionary = grid.surface_near(s)
		if spot.is_empty() or spot["nrm"].y < 0.6:
			continue
		flat_enough += 1
		# НЕ НА КАМНЕ — вот и всё условие. По крутизне глыбу от острова не
		# отличить (замерено: на камне 0.214, на земле 0.186, а местами земля и
		# круче), а порода у ячейки либо есть, либо нет.
		#
		# ГРАБЛИ: сперва порода спрашивалась у ячейки-СЕМЕНИ, а посадка съезжает
		# на поверхность и садится в соседнюю. Лиана оказывалась на глыбе с самого
		# начала, и проверка бодро рапортовала «на камне 42 звена из 42», ничего
		# при этом не проверив.
		if grid.stone_of(int(spot["cell"])) > 0.02:
			continue
		on_face += 1
		near.append([flat, cell])
	# ПРОБУЕМ ВСЕ, а не только ближайшую: посадка отказывает по своим причинам —
	# наклон не тот, место занято, — и одной попытки мало, чтобы отличить «не
	# нашлось места» от «отказали на первой же».
	near.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	for item in near:
		var root: Vector3 = grid.seeds[int(item[1])]
		if plants.plant_at(root, id) >= 0:
			# ВИДИТ ЛИ ОНА ГЛЫБУ С ТОГО МЕСТА, КУДА СЕЛА. Без этого числа
			# «на круче ноль звеньев» ни о чём не говорит: то ли лиана не умеет
			# выбирать сторону, то ли ей и выбирать было не из чего.
			print("Посев лианы: у подошвы глыбы, в ", snappedf(float(item[0]), 0.1),
				" м от её середины; опора вокруг, на всю даль её",
				" взгляда — ", snappedf(plants.support_around(root,
					CELL_SPACING * 5.0), 0.01))
			return
	var why := ""
	if not near.is_empty():
		var spot: Dictionary = grid.surface_near(grid.seeds[int(near[0][1])])
		why = "; у ближайшей земля " + ("не найдена" if spot.is_empty()
			else "с наклоном " + str(snappedf(spot["nrm"].y, 0.01)))
	print("Посев лианы: места не нашлось — в поясе ", in_band, " ячеек, из них ",
		flat_enough, " пологих, из них ", on_face, " у поверхности", why)


# ВТОРАЯ ЛИАНА — ПРЯМО НА БОКУ ГЛЫБЫ.
#
# Первая проверяет, дойдёт ли лиана до опоры с ровного места. А рука сажает её и
# просто на камень, и жалуется, что там она застревает. Это другой случай: у
# такой лианы под ногами не ровная земля, а гранёный бок, и находить место
# отростку может быть попросту негде. Проверка должна трогать то, что проверяет.
func _seed_vine_on_rock() -> void:
	if _cliff_focus == Vector3.ZERO:
		return
	for cell in range(grid.seeds.size()):
		if not grid.in_play(cell) or grid.stone_of(cell) <= 0.02:
			continue
		var s: Vector3 = grid.seeds[cell]
		if s.y < _cliff_focus.y - 0.5:
			continue                 # берём повыше, чтобы было куда лезть
		var spot: Dictionary = grid.surface_near(s)
		if spot.is_empty():
			continue
		# Именно БОК: не макушка и не подошва.
		if spot["nrm"].y > 0.65 or spot["nrm"].y < 0.15:
			continue
		if plants.plant_at(spot["pos"], "vine") >= 0:
			print("Посев лианы на боку глыбы: наклон земли ",
				snappedf(spot["nrm"].y, 0.01))
			return
	print("Посев лианы на боку глыбы: подходящего бока не нашлось")


# ПОСЕВ НА ЗЕМЛЕ — мхом по умолчанию, но стенду показа нужен и мак: цена показа
# у них разная на порядок, и мерить мак посевом мха значит не мерить его вовсе.
func _seed_moss(count: int, id: String = "moss") -> void:
	var tops: Array = []
	for cell in solid:
		var s: Vector3 = grid.seeds[cell]
		# Не на камне: там уже сидят лианы, и в макро-кадре мха за ними не видно.
		if Vector2(s.x, s.z).length() > 5.0 or _buried(cell) \
				or grid.stone_of(cell) > 0.15:
			continue
		tops.append([s.y, cell])
	tops.sort_custom(func(a, b): return a[0] > b[0])

	var planted := 0
	for item in tops:
		if planted >= count:
			break
		var pid: int = plants.plant_at(grid.seeds[int(item[1])], id)
		if pid >= 0:
			if planted == 0:
				_macro_focus = plants.patches[pid]["pos"]
			planted += 1


# Лианы заводим у камня — там, где у них есть опора.
func _seed_vines(count: int) -> void:
	var planted := 0
	for cell in solid:
		if planted >= count:
			break
		if _buried(cell) or grid.stone_of(cell) < 0.3:
			continue
		if plants.plant_at(grid.seeds[cell], "vine") >= 0:
			planted += 1


# Голые кадры кладём ПОД ДРУГИМ ИМЕНЕМ. Оба прогона нужны рядом — их и
# сравнивают, — а второй прогон затирал бы файлы первого, и сравнивать было бы
# не с чем. Перекладывать их руками между прогонами — лишний повод ошибиться.
func _shot_name(base: String) -> String:
	return "user://" + base + ("_plain" if _plain else "") \
		+ ("_flat" if flat_moss else "") \
		+ ("_pix" if pixel_zoom > 0 else "") \
		+ ("_state" + plants.state_test.replace("@", "at")
			if plants != null and plants.state_test != "" else "") + ".png"


func _lia_shot(args: PackedStringArray) -> void:
	var kind: String = "liapoppy"
	for a in args:
		if a.begins_with("--kind="):
			kind = a.substr(7)
	frame_node.visible = false
	_hide_cursor = true
	for child in get_children():
		if child is CanvasLayer:
			child.visible = false
	var stem: bool = SpacePlantsScript._is_stem(PlantsData.ITEMS[kind])
	plants._rng.seed = int(_arg_num(args, "--sow", 20260904.0))
	if stem:
		_seed_structures()
		_flush_chunks()
		_seed_vine(kind)
	else:
		# КОВЁР — НА ОТКРЫТОЙ ЗЕМЛЕ, без глыбы: у маха опоры нет и не нужно.
		_seed_moss(int(_arg_num(args, "--many", 1.0)), kind)
	var secs: float = _arg_num(args, "--secs", 90.0)
	for i in range(int(secs / plants.TICK)):
		plants._tick(plants.TICK)
		if i % 15 == 14:
			await get_tree().process_frame
	plants.time_scale = 0.0
	plants.flush_now()
	plants.settle_show()
	weather.freeze(WeatherScript.SHOT_CLOCK)
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	var heads: Array = []
	for pid in plants.patches:
		var q: Dictionary = plants.patches[pid]
		if String(q["id"]) != kind:
			continue
		var at: Vector3 = q["pos"]
		lo = Vector3(minf(lo.x, at.x), minf(lo.y, at.y), minf(lo.z, at.z))
		hi = Vector3(maxf(hi.x, at.x), maxf(hi.y, at.y), maxf(hi.z, at.z))
		if int(q.get("bloom", 0)) == 3:
			heads.append(at)
		elif q.has("bush") and float(q["m"]) >= 0.7:
			heads.append(at + Vector3.UP * 0.22)
		elif not stem and float(q["m"]) >= 0.85:
			heads.append(at + Vector3.UP * 0.12)
	if lo.x == INF:
		print("Кадры: растения ", kind, " нет")
		get_tree().quit()
		return
	var mid: Vector3 = (lo + hi) * 0.5
	var span: float = maxf((hi - lo).length(), 2.0)
	var views: Array = [[mid, span * 1.1, -24.0, 25.0, "wide_a"],
		[mid, span * 1.1, -24.0, 145.0, "wide_b"],
		[mid, span * 0.55, -14.0, 265.0, "near"]]
	if not heads.is_empty():
		var pick: Vector3 = heads[0]
		for h in heads:
			if Vector3(h).distance_to(mid) < pick.distance_to(mid):
				pick = h
		var close: float = 1.5 if SpacePlantsScript._is_shrub(PlantsData.ITEMS[kind]) else 0.9
		views.append([pick, close, -10.0, 25.0, "flowers_a"])
		views.append([pick, close, -10.0, 205.0, "flowers_b"])
	for v in views:
		cur_pivot = v[0]
		target_pivot = cur_pivot
		cur_zoom = float(v[1])
		target_zoom = cur_zoom
		cur_pitch = float(v[2])
		target_pitch = cur_pitch
		cur_yaw = float(v[3])
		target_yaw = cur_yaw
		_apply_camera()
		for _i in range(6):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
			"user://" + kind + "_" + String(v[4]) + ".png")
	print("Кадры ", kind, ": ", views.size(), " снимков в user://, ",
		("звеньев %d" % plants.vine_stats(kind)["links"]) if stem
			else ("кочек %d" % _plant_count(kind)))
	get_tree().quit()


func _limakh_preview(args: PackedStringArray) -> void:
	var spot: Dictionary = grid.calm_surface_near(Vector3.ZERO)
	if spot.is_empty():
		push_error("Нет земли для показа лимаха")
		get_tree().quit(1)
		return
	var pid: int = plants._create(spot, "limakh", 1.0, 1.25)
	if pid < 0:
		push_error("Не удалось посадить лимах")
		get_tree().quit(1)
		return
	plants.time_scale = 0.0
	plants.patches[pid]["salt"] = int(_arg_num(args, "--form", 1892733))
	if "--forms" in args:
		var sample: Dictionary = plants.patches[pid].duplicate()
		var failed := 0
		for i in range(24):
			var arms: Array = plants._coral_plan(sample, PlantsData.ITEMS["limakh"])
			if "--joints" in args:
				for age in [0.35, 0.6, 1.0]:
					sample["m"] = age
					var report: Vector2i = plants.coral_joint_check(sample, arms)
					print("Стыки ", i, " возраст ", age, " проверено ", report.x, " выступает ", report.y)
					failed += int(report.y > 0 or report.x == 0)
			var stems := 0
			var forks := 0
			var flowers := 0
			var tips := 0
			for arm in arms:
				if arm.has("blocked"):
					continue
				stems += 1
				var ends := 0
				var parents := {}
				var shoots: Array = arm["shoots"]
				for shoot in shoots:
					if shoot.has("blocked"):
						continue
					ends += int(shoot.has("terminal"))
					flowers += int(shoot.has("flower_pose"))
					parents[shoot["parent"]] = true
				for j in range(shoots.size()):
					if not shoots[j].has("blocked") and not parents.has(j):
						tips += 1
				forks += int(ends >= 2)
			print("Форма ", i, " осей ", stems, " развилок ", forks, " кончиков ", tips, " цветков ", flowers)
			failed += int(forks != stems or flowers == 0)
			sample["salt"] += 1
		get_tree().quit(int(failed > 0))
		return
	plants.flush_now()
	plants.settle_show()
	var plan: Dictionary = plants._coral_plans[pid]
	var bounds := AABB(spot["pos"], Vector3.ZERO)
	for arm in plan["arms"]:
		for shoot in arm["shoots"]:
			if shoot.has("flower"):
				bounds = bounds.expand(shoot["path"][-1])
	var centre: Vector3 = plan["arms"][0]["path"][8]
	if not plants.open_coral_at(centre + Vector3.RIGHT, centre - Vector3.RIGHT):
		push_error("Лимах не открылся")
		get_tree().quit(1)
		return
	plants._coral_unfold(1.3)
	print("Лимах ", bounds, " венчиков ", plan["flowers"][0].multimesh.instance_count, " огней ", plan["lights"].size())
	_hide_cursor = true
	for child in get_children():
		if child is CanvasLayer:
			child.visible = false
	weather.freeze(WeatherScript.SHOT_CLOCK)
	cur_pivot = bounds.get_center()
	if "--crown" in args:
		cur_pivot = plan["arms"][0]["path"][15]
	target_pivot = cur_pivot
	cur_zoom = bounds.size.y * (0.72 if "--crown" in args else 1.12)
	target_zoom = cur_zoom
	cur_pitch = -12.0
	target_pitch = cur_pitch
	var views := [265.0, 25.0, 145.0]
	var names := ["265", "25", "145"]
	if "--joint" in args:
		var widest := 0.0
		for arm in plan["arms"]:
			if arm.has("blocked") or arm["parent_arc"] < 0:
				continue
			var source: Dictionary = plan["arms"][arm["parent_arc"]]
			var radius: float = source["thick"] * lerpf(1.0, source["taper"], arm["joint"] / 18.0)
			if arm["thick"] / radius <= widest:
				continue
			widest = arm["thick"] / radius
			var heading: Vector3 = (arm["path"][3] - arm["path"][0]).normalized()
			cur_pivot = arm["path"][0] + heading * radius * arm["scale"] * plants.CORAL_RADIUS
			cur_zoom = radius * arm["scale"] * plants.CORAL_RADIUS * 3.25
			cur_yaw = rad_to_deg(atan2(heading.x, heading.z))
		target_zoom = cur_zoom
		target_pivot = cur_pivot
		views = [cur_yaw - 72.0, cur_yaw + 72.0, cur_yaw + 25.0]
		names = ["-joint", "-joint-side", "-joint-low"]
	if "--flower" in args:
		var best := -INF
		for arm in plan["arms"]:
			for shoot in arm["shoots"]:
				if not shoot.has("flower_pose") or shoot.has("flower_scale"):
					continue
				var pose: Transform3D = shoot["flower_pose"]
				var score := pose.origin.y + pose.basis.y.y * 0.17
				if score > best:
					best = score
					cur_pivot = pose.origin + pose.basis.y * 0.014
					cur_yaw = rad_to_deg(atan2(pose.basis.y.x, pose.basis.y.z))
					cur_pitch = -rad_to_deg(asin(clampf(pose.basis.y.y, -1.0, 1.0)))
		target_pivot = cur_pivot
		cur_zoom = 0.145
		target_zoom = cur_zoom
		views = [cur_yaw, cur_yaw + 28.0, cur_yaw - 35.0]
		names = ["-flower", "-flower-side", "-flower-low"]
	var initial_pitch := cur_pitch
	for index in range(views.size()):
		var angle: float = views[index]
		if "--joint" in args:
			cur_pitch = [7.0, -18.0, 27.0][index]
			target_pitch = cur_pitch
		if "--flower" in args:
			target_pitch = clampf(initial_pitch + [0.0, 31.0, 51.0][index], -89.0, 0.0)
			cur_pitch = target_pitch
		cur_yaw = angle
		target_yaw = angle
		_apply_camera()
		if not "--capture" in args:
			return
		for i in range(10):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var result := get_viewport().get_texture().get_image().save_png("res://.limakh%s.png" % names[index])
		if result != OK:
			push_error(error_string(result))
			get_tree().quit(1)
			return
	get_tree().quit()


func _shot_mode() -> void:
	frame_node.visible = false
	_seed_moss(8)
	_seed_props()
	_seed_structures()
	_seed_vines(14)
	# Отпускаем кадр по ходу роста. Здесь сорок пять секунд жизни сада
	# проматываются подряд, без единого кадра, — а видеокарта освобождает
	# отпущенное как раз на границе кадра. В самой игре такого не бывает: там
	# между толчками роста кадры идут своим чередом.
	for _i in range(260):
		plants._tick(0.15)
		if _i % 15 == 14:
			await get_tree().process_frame
	# КАДР ПОКАЗЫВАЕТ САД ТАКИМ, КАКОЙ ОН ЕСТЬ. Три условия, и все три нужны:
	# время стоит (иначе между четырьмя снимками сад успевает подрасти, и они
	# перестают быть одним и тем же садом), меши собраны все до одного (сам по
	# себе рост собирает их по кусочку за кадр, и к снимку успевала бы едва
	# сотня), а догон роста доведён до конца — иначе последние собранные кочки
	# попали бы в кадр поджатыми (см. `settle_show`).
	plants.time_scale = 0.0
	plants.flush_now()
	plants.settle_show()
	# И погода: смена доведена, облака и капли стоят в одном и том же миге.
	weather.freeze(WeatherScript.SHOT_CLOCK)
	for _i in range(12):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shot_name("space"))

	cur_zoom = 14.0
	target_zoom = 14.0
	cur_pitch = -22.0
	_apply_camera()
	# Показываем подсветку места посадки: выбираем мох и целимся в центр.
	_select_tool("ground")
	frame_node.visible = true
	Input.warp_mouse(get_viewport().get_visible_rect().size * 0.5)
	for _i in range(6):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shot_name("space_close"))
	# Макро-кадр: подлетаем вплотную к кочке мха — но выбираем ту, что ПОДАЛЬШЕ
	# ОТ КАМНЯ. У камня сидят лианы, они крупнее мха, и вблизи кадр упирался в
	# их плети: мха за ними было не разглядеть.
	var pick_best: float = 1e9
	for pid in plants.patches:
		var pp: Dictionary = plants.patches[pid]
		if String(pp["id"]) != "moss":
			continue
		var here: Vector3 = pp["pos"]
		# Ближе к середине острова и подальше от камня. У кромки камера
		# оказывалась НИЖЕ уровня земли и смотрела вдоль обрыва в море.
		var from_edge: float = Vector2(here.x, here.z).length()
		var from_rock: float = 99.0 if _cliff_focus == Vector3.ZERO \
			else here.distance_to(_cliff_focus)
		var score: float = from_edge - minf(from_rock, 8.0)
		if score < pick_best:
			pick_best = score
			_macro_focus = here
	if _macro_focus != Vector3.ZERO:
		# Подсветку прицела прячем: вблизи её накладка ложится поперёк кадра
		# зелёной плоскостью — она не пишет глубину и рисуется поверх всего.
		_hide_cursor = true
		frame_node.visible = false
		cur_pivot = _macro_focus
		target_pivot = cur_pivot
		# Не ближе четырёх метров: кочка меньше полуметра, и с полутора метров
		# камера оказывалась ВНУТРИ неё — дощечки шли поперёк кадра полосами.
		cur_zoom = 4.0
		target_zoom = 4.0
		cur_pitch = -42.0
		_apply_camera()
		for _i in range(4):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_name("space_macro"))

	# Кадр на обрыв: по нему видно слоистость породы и край зелени на кромке.
	# Надписи убираем — тут смотрят на породу, а не на управление.
	if _cliff_focus != Vector3.ZERO:
		_hide_cursor = true          # курсор светит ровно на глыбу и мешает судить
		frame_node.visible = false
		for child in get_children():
			if child is CanvasLayer:
				child.visible = false
		cur_pivot = _cliff_focus
		target_pivot = cur_pivot
		# Вплотную: с семи с половиной саженей глыба занимала пятую часть кадра,
		# и судить по ней облик породы было нельзя — ни трещины, ни край зелени
		# на таком удалении не разобрать.
		cur_zoom = 3.4
		target_zoom = 3.4
		cur_pitch = -8.0
		# ТРИ ПОВОРОТА, А НЕ ОДИН. Кадр с одной стороны — это лотерея: беда у
		# подошвы глыбы вылезает с той стороны, с какой легли складки, и с
		# другой её просто не видно. Углы разнесены на треть оборота, мир и
		# камера заданы жёстко — значит, эти же три кадра, снятые с `--plain`,
		# ложатся на прежние точка в точку и сравниваются напрямую.
		var shots := [[25.0, "space_cliff"], [145.0, "space_cliff_b"],
			[265.0, "space_cliff_c"]]
		for shot in shots:
			cur_yaw = float(shot[0])
			_apply_camera()
			for _i in range(4):
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(_shot_name(String(shot[1])))

	print("Кадры сохранены в: ", ProjectSettings.globalize_path("user://"))
	get_tree().quit()
