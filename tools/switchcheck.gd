extends SceneTree
# =============================================================================
#  СМЕНА ОСТРОВА ПОСРЕДИ ДОСТРОЙКИ — проверка вылета 04.11.2026.
#
#  Её случай: из уровня вышла на свободный остров и, пока он достраивался,
#  открыла третий уровень — игра встала с сотнями ошибок в отладчике. Остров
#  достраивается по кадрам, а сцену выбрасывали посреди этого.
#
#  Прибор проходит её путь по-настоящему, игровой веткой, без ключей стендов —
#  теми же действиями, что кнопки: первый уровень → «на свободный остров» →
#  посреди его достройки третий уровень → «заново» посреди достройки уровня →
#  посреди неё второй уровень → снова свободный остров. Ошибки движка идут в
#  тот же вывод — их и считать: норма ноль.
#
#  Запуск:
#    godot --headless --path E:\vi\pilot --script res://tools/switchcheck.gd
#
#  Ничего не пишет: игровая ветка сама не сохраняет, пока не нажато
#  «сохранить», уровень за эти секунды не проходится, а «новый остров» (он
#  стирает сад) прибор не нажимает.
# =============================================================================

# Шаги: чего дождаться и что сделать. «готов» — остров достроен; «строится» —
# достройка идёт, но не кончилась.
const PLAN: Array = [
	["готов", "на свободный остров"],
	["строится", "уровень glade"],
	["готов", "заново"],
	["строится", "уровень shelf"],
	["строится", "на свободный остров"],
	["готов", "конец"],
]
const LIMIT_MS: int = 300000

var _step := 0
var _scene: Node = null
var _began := 0
var _calm := 0


func _initialize() -> void:
	_began = Time.get_ticks_msec()
	change_scene_to_file("res://Space.tscn")


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _began > LIMIT_MS:
		print("Смена острова: НЕ ДОШЛИ до конца за ", LIMIT_MS / 1000.0, " с, застряли на шаге ",
			_step + 1, " (", PLAN[_step][1], ")")
		return true
	var now: Node = current_scene
	if now == null or now == _scene or not now.is_inside_tree():
		return false
	var fill: float = float(now.get("fill_done"))
	var want: String = PLAN[_step][0]
	if want == "готов":
		if fill < 1.0:
			_calm = 0
			return false
		# Пару кадров даём осесть: после достройки ещё ставится сцена и сад.
		_calm += 1
		if _calm < 10:
			return false
	elif fill <= 0.0 or fill >= 1.0:
		return false
	_calm = 0
	var story: Node = now.get("story")
	var where: String = ("уровень «%s»" % story.level["name"]) if story.active() else "свободный остров"
	var act: String = PLAN[_step][1]
	print("Смена острова, шаг ", _step + 1, ": ", where, ", достроен на ",
		int(fill * 100.0), "% — ", act)
	_step += 1
	if act == "конец":
		print("Смена острова: все ", PLAN.size() - 1, " переходов сделаны")
		return true
	_scene = now
	if act == "на свободный остров":
		story.leave()
	elif act == "заново":
		story.restart()
	elif act.begins_with("уровень "):
		story.start_level(act.substr(8))
	return false
