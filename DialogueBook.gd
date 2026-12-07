extends RefCounted

const PATH := "user://dialogues.cfg"
const MOMENTS := {
	"start": "Начало острова",
	"draft": "Предупреждение об острове-заготовке",
	"win": "Победа",
	"lose_apart": "Проигрыш · растения не встретились",
	"lose_luck": "Проигрыш · гибрид не прижился",
	"lose_place": "Проигрыш · неподходящее место",
}

var _path: String
var _overrides := ConfigFile.new()
var load_error: int


func _init(path: String = PATH) -> void:
	_path = path
	var loaded := ConfigFile.new()
	var result := loaded.load(path)
	if result == OK:
		_overrides = loaded
	elif result != ERR_FILE_NOT_FOUND:
		load_error = result


func has_dialogue(level: Dictionary, moment: String) -> bool:
	return _overrides.has_section_key(level["id"], moment) or level["talk"].has(moment)


func lines(level: Dictionary, moment: String) -> PackedStringArray:
	var fallback := PackedStringArray(level["talk"].get(moment, []))
	var saved: Variant = _overrides.get_value(level["id"], moment, fallback)
	return saved if saved is PackedStringArray else fallback


func save_lines(level: Dictionary, moment: String, pages: PackedStringArray) -> int:
	if load_error != OK:
		return load_error
	var updated := ConfigFile.new()
	updated.parse(_overrides.encode_to_text())
	updated.set_value(level["id"], moment, pages)
	var temporary := _path + ".tmp"
	var result := updated.save(temporary)
	if result == OK:
		result = DirAccess.rename_absolute(temporary, _path)
	if result == OK:
		_overrides = updated
	return result
