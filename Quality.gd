extends Node
# =============================================================================
#  КАЧЕСТВО КАРТИНКИ — три уровня и самовыбор (её решение 06.11.2026)
#
#  Её слово опросом: «настройка качества» — в панели пункт «качество»: высокое
#  (как было), среднее, низкое; при первом запуске игра сама мерит видеокарту и
#  выбирает, игрок меняет. Кадры для показа снимаются на высоком.
#
#  ОТКУДА ЧИСЛА. Стенд кадра с окном (`--framebench`, 05.11.2026) на её ноутбуке
#  (Ryzen 7 4700U, встроенная видеокарта, окно 1152×648), выросшая куртина мака из
#  шести семян, видеокарта на кадр: всё включено 52 мс; без затенения щелей 41; без
#  сглаживания 42.6, со сглаживанием по готовому кадру (FXAA) 42.8 — то есть
#  дёшево, как без него; 3D в 0.75 разрешения 44.9. Тени, мягкость теней и размер
#  их карты в уровни не входят: тени от растений — её решение («тень отбрасывают»),
#  а мягкость и размер карты почти ничего не стоят (1.4 и 0.4 мс).
#
#    высокое — как было: затенение щелей, сглаживание краёв по образцам (MSAA);
#    среднее — без затенения щелей, сглаживание по готовому кадру (FXAA);
#    низкое  — то же, и 3D рисуется в три четверти разрешения (FSR растягивает).
#
#  САМОВЫБОР — НЕ ПО ПЕРВОЙ СЕКУНДЕ, А ПО ИГРЕ. Первый остров маленький и голый, и
#  видеокарта на нём успевает даже у неё; тяжело становится, когда вырастет куртина.
#  Поэтому, пока игрок не выбрал рукой, игра смотрит на время видеокарты
#  (`main.gpu_ms`) и, если кадр долго не успевает, сама спускается на ступень —
#  только вниз, не больше двух раз, и говорит об этом строкой на экране. Выбор
#  рукой самовыбор выключает насовсем. Помнится в `user://settings.cfg`; стенды
#  его не читают и не пишут, у них всегда высокое.
# =============================================================================

const PATH := "user://settings.cfg"
const LEVELS := [
	{"id": "high", "label": "высокое", "ssao": true, "msaa": true, "fxaa": false, "scale": 1.0},
	{"id": "mid", "label": "среднее", "ssao": false, "msaa": false, "fxaa": true, "scale": 1.0},
	{"id": "low", "label": "низкое", "ssao": false, "msaa": false, "fxaa": true, "scale": 0.75},
]
# Когда спускаться: видеокарта дольше стольких мс на кадр, в сумме столько секунд.
# С высокого — уже на 22 мс (кадр не успевает в 45 в секунду): среднее почти ничего
# не отнимает у вида. Со среднего на низкое — только на 40 (меньше 25 в секунду):
# низкое мягчит картинку, и на её ноутбуке выросшая куртина на среднем идёт около 30.
const STEP_DOWN_MS := [22.0, 40.0]
const STEP_DOWN_SECS: float = 5.0
const SETTLE_SECS: float = 3.0
const NOTE_SECS: float = 5.0

var main: Node3D
var level: int = 0
var auto: bool = true
var bench: bool = false
var _msaa_high: Viewport.MSAA = Viewport.MSAA_4X
var _settle: float = 0.0
var _slow: float = 0.0
var _web_last_usec: int = 0
var _web_time: float = 0.0
var _web_frames: int = 0
var _web_desktop: bool = false
var _web_size: Vector2i
var _web_density: float = 1.0
var _web_resize_wait: float = 0.0
var switching_resolution: bool = false
var _note: Label
var _note_left: float = 0.0


func setup(main_ref: Node3D, is_bench: bool) -> void:
	main = main_ref
	bench = is_bench
	_msaa_high = ProjectSettings.get_setting_with_override("rendering/anti_aliasing/quality/msaa_3d")
	_web_desktop = OS.has_feature("web") and not bench and not main._touch_ui() and main.pixel_zoom <= 0
	if not bench:
		var cfg := ConfigFile.new()
		if cfg.load(PATH) == OK:
			level = _index_of(String(cfg.get_value("graphics", "quality", "high")))
			auto = bool(cfg.get_value("graphics", "auto", true))
	else:
		auto = false
	apply()


func _index_of(id: String) -> int:
	for i in range(LEVELS.size()):
		if String(LEVELS[i]["id"]) == id:
			return i
	return 0


func apply() -> void:
	var lv: Dictionary = LEVELS[level]
	var forward: bool = RenderingServer.get_current_rendering_method() != "gl_compatibility"
	main.sky_env.ssao_enabled = bool(lv["ssao"])
	main.sky_env.ssil_enabled = level == 0 and RenderingServer.get_current_rendering_method() == "forward_plus"
	var vp: Viewport = main.get_viewport()
	# В пробе пикселя сглаживание снято нарочно (`--pixel`), его не возвращаем.
	if main.pixel_zoom <= 0:
		vp.msaa_3d = _msaa_high if bool(lv["msaa"]) else Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if forward and bool(lv["fxaa"]) \
			else Viewport.SCREEN_SPACE_AA_DISABLED
	# FSR — только когда и правда растягивает: в полном разрешении он всё равно
	# прошёл бы по кадру своей резкостью, и высокое перестало бы быть прежним.
	var scale: float = float(lv["scale"])
	if _web_desktop:
		scale = _web_resolution(scale)
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if forward and scale < 1.0 \
		else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale


func _web_resolution(scale: float) -> float:
	var window := get_window()
	var before := window.get_visible_rect().size
	switching_resolution = window.size == _web_size and is_equal_approx(_web_density, main._screen_density())
	_web_size = window.size
	_web_density = main._screen_density()
	if scale < 1.0 and _web_density >= 1.5:
		var shrink := clampf(minf(_web_size.x / 900.0, _web_size.y / 600.0), 1.0, minf(_web_density, 2.0))
		var target := Vector2i((Vector2(_web_size) / shrink).round())
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		window.content_scale_size = target.maxi(1)
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		scale = 1.0
	else:
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var after := window.get_visible_rect().size
	if switching_resolution and before != after:
		main._rescale_web_ui(after.x / maxf(1.0, before.x))
	switching_resolution = false
	return scale


# Выбор рукой: самовыбор выключается насовсем.
func choose(index: int) -> void:
	level = clampi(index, 0, LEVELS.size() - 1)
	auto = false
	apply()
	_save()


# Для стенда кадра: поставить уровень, ничего не запоминая.
func try_level(index: int) -> void:
	level = clampi(index, 0, LEVELS.size() - 1)
	apply()


func label(index: int) -> String:
	return String(LEVELS[index]["label"])


func _save() -> void:
	if bench:
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("graphics", "quality", String(LEVELS[level]["id"]))
	cfg.set_value("graphics", "auto", auto)
	cfg.save(PATH)


func _web_slow(now_usec: int, focused: bool) -> bool:
	var elapsed := float(now_usec - _web_last_usec) / 1000000.0
	var first := _web_last_usec == 0
	_web_last_usec = now_usec if focused else 0
	if first or not focused or elapsed > 2.0:
		_web_time = 0.0
		_web_frames = 0
		_slow = 0.0
		_settle = 0.0
		return false
	elapsed = minf(elapsed, 0.25)
	_settle += elapsed
	if _settle < SETTLE_SECS:
		return false
	_web_time += elapsed
	_web_frames += 1
	if _web_time < 1.0:
		return false
	if 1000.0 * _web_time / _web_frames > float(STEP_DOWN_MS[level]):
		_slow += _web_time
	else:
		_slow = 0.0
	_web_time = 0.0
	_web_frames = 0
	return _slow >= STEP_DOWN_SECS


func _process(delta: float) -> void:
	if _web_desktop:
		_web_resize_wait -= delta
		if _web_resize_wait <= 0.0:
			_web_resize_wait = 0.25
			var density_changed := not is_equal_approx(_web_density, main._screen_density())
			if density_changed or get_window().size != _web_size:
				_web_last_usec = 0
				get_viewport().scaling_3d_scale = _web_resolution(float(LEVELS[level]["scale"]))
				main._on_window_resized()
	if _note_left > 0.0:
		_note_left -= delta
		if _note != null:
			_note.modulate.a = clampf(_note_left, 0.0, 1.0)
			if _note_left <= 0.0:
				_note.get_parent().queue_free()
				_note = null
	if not auto or bench or level >= LEVELS.size() - 1 or main.fill_done < 1.0:
		return
	var web_frame: bool = _web_desktop and _web_density >= 1.5 and main.gpu_ms <= 0.0
	if web_frame:
		if not _web_slow(Time.get_ticks_usec(), get_window().has_focus()):
			return
		if Input.get_mouse_button_mask() != 0 or main._menu_probe or main._resize_wait:
			return
	else:
		if main.gpu_ms <= 0.0:
			return
		_settle += delta
		if _settle < SETTLE_SECS:
			return
		if main.gpu_ms > float(STEP_DOWN_MS[level]):
			_slow += delta
		if _slow < STEP_DOWN_SECS:
			return
	_slow = 0.0
	_settle = 0.0
	level += 1
	apply()
	_save()
	if web_frame:
		_say("Качество — %s. Изменить можно в панели «Время»." % label(level))
	else:
		_say("Качество картинки — %s: видеокарта не успевала. Вернуть можно в панели «Время»."
			% label(level))
	main._refresh_toolbar()


# Строка на экране сверху посередине: сама гаснет.
func _say(text: String) -> void:
	if _note != null:
		_note.get_parent().queue_free()
	var layer := CanvasLayer.new()
	layer.layer = 3
	main.add_child(layer)
	_note = Label.new()
	_note.text = text
	_note.add_theme_font_size_override("font_size", main.UI_FONT_SMALL * main.ui_scale)
	_note.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
	_note.anchor_left = 0.5
	_note.anchor_right = 0.5
	_note.offset_top = 12.0 * float(main.ui_scale)
	_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(_note)
	_note_left = NOTE_SECS
