extends Node
# =============================================================================
#  СТЕНД КАДРА С ОКНОМ (`--framebench`, 05.11.2026)
#
#  Все прочие стенды идут без окна и меряют только счёт процессора: рост,
#  пересборку, укладку. А кадр на экране — это ещё и отрисовка: процессор
#  раздаёт видеокарте работу, видеокарта рисует тени, затенение щелей,
#  сглаживание и миллионы вершин мака. У неё ноутбук со встроенной видеокартой
#  (Ryzen 7 4700U, экран 1366×768), и без окна эту половину кадра не видно вовсе.
#
#  Что делает. Сеет сад (по умолчанию шесть семян мака, как `--showbench`) и
#  мерит три вещи кадрами, как игра, с выключенной вертикальной синхронизацией:
#    1. рост на глазах — первые `--live=N` секунд (по умолчанию 20);
#    2. сад доращивается ударами до `--grow=N` секунд и стоит; по нему — кадр
#       при всём включённом и при выключенном по одному: тени, мягкость теней,
#       затенение щелей, сглаживание, сами растения; вблизи и общим планом;
#    3. ещё раз рост — `--again=N` секунд времени 1× на выросшем саду (новые
#       кусты самосева, дозревание).
#  По каждому — время кадра (середина, девять десятых, худший), работа
#  процессора над игрой (`TIME_PROCESS`), над раздачей отрисовки и время
#  видеокарты, вызовы отрисовки и треугольники.
#
#  Окно на минуту появляется на экране. Кадров не снимает.
# =============================================================================

var main: Node3D
var kind: String = "poppy"
var _rid: RID
var _phases: Array = []
var _phase: int = -1
var _left: float = 0.0
var _skip: float = 0.0
var _rows: Array = []
var _last_us: int = 0
var _undo: Callable = Callable()
var _report: Array = []
var _idle0: Array = [0.0, 0.0, 0.0, 0.0]


func run(main_ref: Node3D, args: PackedStringArray) -> void:
	main = main_ref
	for a in args:
		if a.begins_with("--kind="):
			kind = a.substr(7)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if "--full" in args:
		get_window().mode = Window.MODE_MAXIMIZED
	_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_rid, true)
	var busy: float = main._load_factor()
	print("Нагрузка машины: ", snappedf(busy, 0.01), "× — ",
		"ЗАМЕРАМ НИЖЕ НЕ ВЕРИТЬ" if busy > main.LOAD_ALARM else "замерам можно верить")
	print("Кадр: окно ", get_window().size.x, "×", get_window().size.y, ", видеокарта ",
		RenderingServer.get_video_adapter_name(), ", отрисовщик ",
		RenderingServer.get_current_rendering_method())
	main.plants._rng.seed = 20260904
	if "--limakhlights" not in args:
		main._seed_moss(int(main._arg_num(args, "--seeds", 6.0)), kind)
	main._flush_chunks()
	main.plants.flush_now()
	_look(main._macro_focus, 5.0, -32.0)
	var live: float = main._arg_num(args, "--live", 20.0)
	var grow: float = main._arg_num(args, "--grow", 45.0)
	var again: float = main._arg_num(args, "--again", 10.0)
	_phases = [
		["рост на глазах, первые %d с" % int(live), live, Callable()],
		["доращивание", 0.0, _grow_to.bind(grow - live)],
		["выросший сад вблизи, всё включено", 3.0, Callable()],
		["растения без вырезки по прозрачности", 3.0,
			_blade_variant.bind("discard;", "c.a = 1.0;")],
		["растения одной стороной", 3.0,
			_blade_variant.bind("cull_disabled", "cull_back")],
		["растения без рельефа", 3.0, _blade_param.bind("bump", 0.0)],
		["растения не отбрасывают тени", 3.0, _plants_no_shadow],
		["без теней вовсе", 3.0, _toggle_shadows],
		["без мягкости теней", 3.0, _toggle_soft],
		["карта теней 2048 вместо 4096", 3.0, _shadow_atlas.bind(2048)],
		["затенение щелей попроще", 3.0, _ssao_quality.bind(RenderingServer.ENV_SSAO_QUALITY_VERY_LOW)],
		["без затенения щелей", 3.0, _toggle_ssao],
		["без отражённого света", 3.0, _toggle_ssil],
		["без сглаживания", 3.0, _toggle_msaa],
		["сглаживание FXAA вместо MSAA", 3.0, _fxaa],
		["3D в 0.75 разрешения", 3.0, _scale3d.bind(0.75)],
		["качество «среднее»", 3.0, _quality.bind(1)],
		["качество «низкое»", 3.0, _quality.bind(2)],
		["без растений", 3.0, _toggle_plants],
		["без растений, земля одним цветом", 3.0, _plain_ground],
		["земля без теней, отражённого света, щелей и сглаживания", 3.0, _floor],
		["общим планом, всё включено", 3.0, _wide_view],
		["общим планом, качество «среднее»", 3.0, _quality.bind(1)],
		["рост на выросшем саду, %d с" % int(again), again, _run_time],
	]
	# `--growth` — только рост, без проб отрисовки: для сравнения запаса пересборки
	# (`--spare=0` — прежний, четыре миллисекунды на кадр при любой видеокарте).
	if "--growth" in args:
		_phases = [_phases[0], _phases[1], _phases[-1]]
	# `--ab` — ВПЕРЕМЕШКУ, а не подряд: ноутбук греется и от прогона к прогону сбавляет
	# частоту, и пробы, снятые одна за другой, меряют нагрев, а не правку (05.11.2026:
	# одна и та же проба подряд давала 52, 55 и 59 мс). Здесь качество «высокое» и
	# «среднее» чередуются по три раза вблизи и общим планом, а последней идёт проба,
	# ломающая сад: копии (тычинки и сердцевина) выброшены из мешей совсем — сколько
	# стоит их проход через видеокарту. Сравнивать середины одинаковых строк.
	if "--ab" in args:
		_phases = [["рост на глазах, первые 3 с", 3.0, Callable()],
			["доращивание", 0.0, _grow_to.bind(grow - 3.0)]]
		for view in [["вблизи", _near_view], ["общим планом", _wide_view]]:
			_phases.append(["переход " + String(view[0]), 1.0, view[1]])
			for _i in range(3):
				_phases.append([String(view[0]) + ": высокое", 2.0, Callable()])
				_phases.append([String(view[0]) + ": среднее", 2.0, _quality.bind(1)])
		_phases.append(["общим планом: копий нет вовсе (проба)", 2.0, _drop_copies])
		_phases.append(["переход вблизи", 1.0, _near_view])
		_phases.append(["вблизи: копий нет вовсе (проба)", 2.0, Callable()])
	main.plants.spare_on = main._arg_num(args, "--spare", 1.0) > 0.5
	# `--quality=N` — весь прогон на этом уровне картинки (0 высокое, 1 среднее, 2 низкое).
	main.quality.try_level(int(main._arg_num(args, "--quality", 0.0)))
	print("Кадр: качество «", main.quality.label(main.quality.level), "»")
	print("Кадр: запас пересборки ", "из простоя видеокарты" if main.plants.spare_on
		else "прежний, 4 мс на кадр")
	main.plants.time_scale = 1.0
	if "--limakhlights" in args:
		_coral_phases("--coral69" in args)
	_probe = Probe.new()
	_probe.process_priority = -1000
	main.add_child(_probe)
	process_priority = 1000
	_next()


# Миг начала обработки кадра: первым из всех узлов. Конец — `_process` стенда,
# он идёт последним. Разность — вся работа игры на процессоре в этом кадре.
class Probe extends Node:
	var at: int = 0

	func _process(_delta: float) -> void:
		at = Time.get_ticks_usec()


var _probe: Probe


func _look(at: Vector3, zoom: float, pitch: float) -> void:
	main.target_pivot = at + Vector3.UP * 0.3
	main.target_zoom = zoom
	main.target_pitch = pitch
	main.cur_pivot = main.target_pivot
	main.cur_zoom = zoom
	main.cur_pitch = pitch
	main.cur_yaw = main.target_yaw
	main._apply_camera()


func _next() -> void:
	if _undo.is_valid():
		_undo.call()
		_undo = Callable()
	if _phase >= 0 and not _rows.is_empty():
		_sum_up(String(_phases[_phase][0]))
	_phase += 1
	_rows.clear()
	if _phase >= _phases.size():
		for line in _report:
			print(line)
		get_tree().quit()
		return
	_skip = 0.5
	_idle0 = [main.plants.morph_span_s, main.plants.morph_idle_s,
		main.plants.morph_born_span_s, main.plants.morph_born_idle_s]
	var act: Callable = _phases[_phase][2]
	if act.is_valid():
		var back = act.call()
		if back is Callable:
			_undo = back
	_left = float(_phases[_phase][1])
	_last_us = Time.get_ticks_usec()
	if _left <= 0.0:
		_next()


func _process(_delta: float) -> void:
	if _phase < 0 or _phase >= _phases.size():
		return
	var now: int = Time.get_ticks_usec()
	var ms: float = float(now - _last_us) / 1000.0
	_last_us = now
	var dt: float = ms / 1000.0
	if _skip > 0.0:
		_skip -= dt
		return
	_rows.append([ms,
		float(now - _probe.at) / 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(_rid)
			+ RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(_rid),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		float(main.plants._dirty.size())])
	_left -= dt
	if _left <= 0.0:
		_next()


func _sum_up(title: String) -> void:
	var n: int = _rows.size()
	var cols: Array = []
	for c in range(7):
		var v: Array = []
		for r in _rows:
			v.append(float(r[c]))
		v.sort()
		cols.append(v)
	var frame: Array = cols[0]
	if not _beds.is_empty():
		print("LAMP ", title, " ", n, " ", _mid(frame), " ", _at(frame, 0.9), " ", _mid(cols[3]), " ", _mid(cols[1]), " ", _mid(cols[2]), " ", _mid(cols[5]))
	var over: int = 0
	var over33: int = 0
	for f in frame:
		if float(f) > 16.7:
			over += 1
		if float(f) > 33.3:
			over33 += 1
	_report.append("Кадр — %s: кадров %d, %.0f в секунду; время кадра середина %.1f мс, девять десятых %.1f, худший %.1f; дольше 16.7 мс — %d (%.0f%%), дольше 33 мс — %d; игра на процессоре %.1f мс (середина), раздача отрисовки %.1f, видеокарта %.1f (середина) / %.1f (девять десятых); вызовов отрисовки %d, треугольников %.0f тыс."
		% [title, n, 1000.0 / maxf(_mid(frame), 0.001), _mid(frame), _at(frame, 0.9), frame[-1],
		over, 100.0 * float(over) / float(maxi(n, 1)), over33, _mid(cols[1]), _mid(cols[2]),
		_mid(cols[3]), _at(cols[3], 0.9), int(_mid(cols[4])), _mid(cols[5]) / 1000.0])
	# ПОКАЗ РОСТА — только там, где сад растёт: очередь кусков и стоянки (растёт, а на
	# вид стоит; у только что севших — порознь), те же мерки, что в `--showbench`.
	var p = main.plants
	var span: float = p.morph_span_s - float(_idle0[0])
	var born: float = p.morph_born_span_s - float(_idle0[2])
	if span + born > 0.0:
		var queue: Array = cols[6]
		var qsum: float = 0.0
		for q in queue:
			qsum += float(q)
		_report.append("      показ роста: очередь кусков в среднем %.1f, самая длинная %d; стоянки %.1f%% времени между показами, у только что севших %.1f%%; игра на процессоре девять десятых %.1f мс, худший %.1f"
			% [qsum / float(maxi(queue.size(), 1)), int(queue[-1]),
			100.0 * (p.morph_idle_s - float(_idle0[1])) / maxf(span, 0.001),
			100.0 * (p.morph_born_idle_s - float(_idle0[3])) / maxf(born, 0.001),
			_at(cols[1], 0.9), cols[1][-1]])


func _mid(v: Array) -> float:
	return _at(v, 0.5)


func _at(v: Array, q: float) -> float:
	if v.is_empty():
		return 0.0
	return float(v[clampi(int(float(v.size() - 1) * q), 0, v.size() - 1)])


# Доращивание ударами, без кадров, и пересборка всего сразу: дальше сад стоит.
func _grow_to(secs: float) -> void:
	var p = main.plants
	for _i in range(int(maxf(secs, 0.0) / p.TICK)):
		p._tick(p.TICK)
	p.flush_now()
	p.time_scale = 0.0
	print("Кадр: сад дорощен, растений ", p.patches.size())


func _toggle_shadows() -> Callable:
	main.sun.shadow_enabled = false
	return func(): main.sun.shadow_enabled = true


func _toggle_soft() -> Callable:
	var was: float = main.sun.light_angular_distance
	main.sun.light_angular_distance = 0.0
	return func(): main.sun.light_angular_distance = was


func _toggle_ssao() -> Callable:
	main.sky_env.ssao_enabled = false
	return func(): main.sky_env.ssao_enabled = true


func _toggle_msaa() -> Callable:
	var was: Viewport.MSAA = get_viewport().msaa_3d
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	return func(): get_viewport().msaa_3d = was


func _toggle_plants() -> Callable:
	main.plants.visible = false
	return func(): main.plants.visible = true


func _blade_variant(from: String, to: String) -> Callable:
	var mat: ShaderMaterial = main.plants.blade_material()
	var was: Shader = mat.shader
	var sh := Shader.new()
	sh.code = was.code.replace(from, to)
	mat.shader = sh
	_skip = 1.0
	return func(): mat.shader = was


func _blade_param(pname: String, v: float) -> Callable:
	var mat: ShaderMaterial = main.plants.blade_material()
	var was = mat.get_shader_parameter(pname)
	mat.set_shader_parameter(pname, v)
	return func(): mat.set_shader_parameter(pname, was)


func _plants_no_shadow() -> Callable:
	for mi in main.plants.get_children():
		if mi is GeometryInstance3D:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return func():
		for mi in main.plants.get_children():
			if mi is GeometryInstance3D:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _shadow_atlas(size: int) -> Callable:
	RenderingServer.directional_shadow_atlas_set_size(size, true)
	return func(): RenderingServer.directional_shadow_atlas_set_size(
		int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096)), true)


func _toggle_ssil() -> Callable:
	var was: bool = main.sky_env.ssil_enabled
	main.sky_env.ssil_enabled = false
	return func(): main.sky_env.ssil_enabled = was


func _ssao_quality(q: int) -> Callable:
	RenderingServer.environment_set_ssao_quality(q, true, 0.5, 2, 50.0, 300.0)
	return func(): RenderingServer.environment_set_ssao_quality(
		int(ProjectSettings.get_setting("rendering/environment/ssao/quality", 2)),
		bool(ProjectSettings.get_setting("rendering/environment/ssao/half_size", true)),
		float(ProjectSettings.get_setting("rendering/environment/ssao/adaptive_target", 0.5)),
		int(ProjectSettings.get_setting("rendering/environment/ssao/blur_passes", 2)),
		float(ProjectSettings.get_setting("rendering/environment/ssao/fadeout_from", 50.0)),
		float(ProjectSettings.get_setting("rendering/environment/ssao/fadeout_to", 300.0)))


func _fxaa() -> Callable:
	var vp := get_viewport()
	var was: Viewport.MSAA = vp.msaa_3d
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	return func():
		vp.msaa_3d = was
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED


func _scale3d(k: float) -> Callable:
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = k
	return func(): vp.scaling_3d_scale = 1.0


func _quality(index: int) -> Callable:
	main.quality.try_level(index)
	_skip = 1.0
	return func(): main.quality.try_level(0)


func _plain_ground() -> Callable:
	main.plants.visible = false
	var was: Shader = main.rock_mat.shader
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(0.4, 0.45, 0.3); }\n"
	main.rock_mat.shader = sh
	_skip = 1.0
	return func():
		main.rock_mat.shader = was
		main.plants.visible = true


func _floor() -> Callable:
	main.plants.visible = false
	main.sun.shadow_enabled = false
	main.sky_env.ssao_enabled = false
	var restore_ssil := _toggle_ssil()
	var vp := get_viewport()
	var was: Viewport.MSAA = vp.msaa_3d
	vp.msaa_3d = Viewport.MSAA_DISABLED
	return func():
		main.plants.visible = true
		main.sun.shadow_enabled = true
		main.sky_env.ssao_enabled = true
		restore_ssil.call()
		vp.msaa_3d = was


func _drop_copies() -> void:
	var dropped := 0
	for mi in main.plants.get_children():
		if mi is MeshInstance3D and mi.mesh is ArrayMesh:
			var mesh: ArrayMesh = mi.mesh
			while mesh.get_surface_count() > 1:
				dropped += mesh.surface_get_array_len(mesh.get_surface_count() - 1)
				mesh.surface_remove(mesh.get_surface_count() - 1)
	main.plants.time_scale = 0.0
	print("Кадр: проба — выброшено вершин копий ", dropped)


func _near_view() -> void:
	_look(main._macro_focus, 5.0, -32.0)


func _wide_view() -> void:
	_look(main._macro_focus, 22.0, -26.0)


func _run_time() -> void:
	_look(main._macro_focus, 5.0, -32.0)
	main.plants.time_scale = 1.0


var _lamps: Array[OmniLight3D] = []
var _beds: Array = []


var _repeat_coral := false


func _coral_phases(repeat_coral: bool) -> void:
	_repeat_coral = repeat_coral
	var candidates: Array = []
	for cell in main.solid:
		var seed_pos: Vector3 = main.grid.seeds[cell]
		if Vector2(seed_pos.x, seed_pos.z).length() > 5.0 or main._buried(cell):
			continue
		var spot: Dictionary = main.grid.calm_surface_near(seed_pos)
		if not spot.is_empty() and Vector3(spot["nrm"]).y > 0.8:
			candidates.append(spot)
	for i in range(6):
		var angle := TAU * float(i - 1) / 5.0
		var goal := Vector3(cos(angle), 0.0, sin(angle)) * (0.0 if i == 0 else 2.45)
		var best := INF
		var chosen: Dictionary = {}
		for spot in candidates:
			var pos: Vector3 = spot["pos"]
			var score := Vector2(pos.x - goal.x, pos.z - goal.z).length_squared() - pos.y * 0.12
			if score < best:
				best = score
				chosen = spot
		assert(not chosen.is_empty())
		if repeat_coral and i == 0:
			chosen = main.grid.calm_surface_near(Vector3(0.70618, 0.734565, 0.641825))
		_beds.append(chosen)
	main._macro_focus = _beds[0]["pos"] + Vector3.UP * 0.45
	_phases = [["прогрев", 2.0, _garden_size.bind(0)], ["остров", 2.0, Callable()]]
	for count in [1, 3, 6]:
		_phases.append(["посадка", 0.0, _garden_size.bind(count)])
		var views := [7.0]
		if count == 1:
			views.append(3.5)
		if count == 6:
			views.append(20.0)
		for distance in views:
			for lit in [false, true, true, false]:
				var title := "%d шт., %.1f м, %s" % [count, distance, "свет" if lit else "выкл"]
				_phases.append([title, 2.0, _lamp_view.bind(distance, lit)])


func _garden_size(count: int) -> void:
	var garden = main.plants
	garden.time_scale = 0.0
	for i in range(garden._coral_plans.size(), count):
		var pid: int = garden._create(_beds[i], "limakh", 1.0, 1.25)
		assert(pid >= 0)
		if _repeat_coral:
			garden.patches[pid]["salt"] = 1892733
		garden.patches[pid]["coral_bloom"] = 1.0
		garden.patches[pid]["coral_after"] = 0.0
	garden.flush_now()
	garden.settle_show()
	_lamps.clear()
	var blooms := 0
	for plan in garden._coral_plans.values():
		var lights: Array = plan["lights"]
		_lamps.append_array(lights)
		assert(lights.size() <= garden.CORAL_LIGHT_LIMIT)
		blooms += plan["flowers"][0].multimesh.instance_count
	print("Сад: ", garden._coral_plans.size(), " лимахов, ", blooms, " венчиков, ", _lamps.size(), " источников")
	_lamp_view(7.0, false)


func _lamp_view(distance: float, lit: bool) -> void:
	_look(main._macro_focus, distance, -34.0)
	var active := 0
	for lamp in _lamps:
		lamp.visible = lit
		if lit and main.camera.is_position_in_frustum(lamp.global_position) and main.camera.global_position.distance_to(lamp.global_position) < lamp.distance_fade_begin + lamp.distance_fade_length:
			active += 1
	print("В кадре в пределах дальности: ", active)
