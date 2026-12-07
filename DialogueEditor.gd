extends Window

const LevelsData = preload("res://Levels.gd")
const Book = preload("res://DialogueBook.gd")

var book: Book
var _islands := OptionButton.new()
var _moments := OptionButton.new()
var _list := ItemList.new()
var _text := TextEdit.new()
var _status := Label.new()
var _save: Button
var _delete: Button
var _clear: Button
var _discard := ConfirmationDialog.new()
var _level: Dictionary
var _moment: String
var _pages := PackedStringArray()
var _page := -1
var _dirty := false


func _ready() -> void:
	title = "Редактор диалогов"
	transient = true
	exclusive = true
	close_requested.connect(_request_close)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	var label := Label.new()
	label.text = "Остров и момент разговора"
	column.add_child(label)
	for level in LevelsData.LEVELS:
		_islands.add_item(level["name"])
	column.add_child(_islands)
	var moment_row := HBoxContainer.new()
	column.add_child(moment_row)
	_moments.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moments.clip_text = true
	moment_row.add_child(_moments)
	_clear = _button(moment_row, "Удалить разговор", _clear_dialogue)
	_islands.item_selected.connect(_select_island)
	_moments.item_selected.connect(_load_dialogue)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	_list.custom_minimum_size.x = 150
	body.add_child(_list)
	_list.item_selected.connect(_select_page)
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text.placeholder_text = "Текст реплики Спутника"
	_text.text_changed.connect(_edit_page)
	body.add_child(_text)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	_button(actions, "Добавить реплику", _add_page)
	_delete = _button(actions, "Удалить реплику", _delete_page)
	_save = _button(actions, "Сохранить", _save_dialogue)
	_button(actions, "Закрыть", _request_close)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	_discard.dialog_text = "Закрыть редактор без сохранения правок?"
	_discard.ok_button_text = "Закрыть без сохранения"
	_discard.cancel_button_text = "Продолжить правку"
	_discard.confirmed.connect(queue_free)
	add_child(_discard)
	_select_island(0)


func select_island(index: int) -> void:
	_islands.select(index)
	_select_island(index)


func _button(row: HBoxContainer, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	row.add_child(button)
	return button


func _select_island(index: int) -> void:
	_level = LevelsData.LEVELS[index]
	_moments.clear()
	for moment in Book.MOMENTS:
		_moments.add_item(Book.MOMENTS[moment])
		_moments.set_item_metadata(_moments.item_count - 1, moment)
	_moments.select(0)
	_load_dialogue(0)


func _load_dialogue(index: int) -> void:
	_moment = _moments.get_item_metadata(index)
	_pages = book.lines(_level, _moment)
	_refresh_pages(0 if not _pages.is_empty() else -1)
	_set_dirty(false)
	if book.load_error != OK:
		_status.text = "Не удалось прочитать файл диалогов. Сохранение недоступно."
	elif _pages.is_empty():
		_status.text = "Здесь пока нет реплик."
	else:
		_status.text = ""


func _refresh_pages(index: int) -> void:
	_list.clear()
	for i in range(_pages.size()):
		_list.add_item("Реплика %d" % (i + 1))
	_clear.disabled = _pages.is_empty()
	_select_page(index)


func _select_page(index: int) -> void:
	_page = index
	if index >= 0:
		_list.select(index)
	_text.set_text(_pages[index] if index >= 0 else "")
	_text.editable = index >= 0
	_delete.disabled = index < 0


func _edit_page() -> void:
	if _page >= 0 and _pages[_page] != _text.text:
		_pages[_page] = _text.text
		_set_dirty(true)


func _add_page() -> void:
	_pages.append("")
	_refresh_pages(_pages.size() - 1)
	_set_dirty(true)
	_text.grab_focus()


func _delete_page() -> void:
	_pages.remove_at(_page)
	_refresh_pages(mini(_page, _pages.size() - 1))
	_set_dirty(true)


func _clear_dialogue() -> void:
	_pages.clear()
	_refresh_pages(-1)
	_set_dirty(true)


func _set_dirty(dirty: bool) -> void:
	_dirty = dirty
	_islands.disabled = dirty
	_moments.disabled = dirty
	_save.disabled = not dirty or book.load_error != OK
	if dirty:
		_status.text = "Сохраните правки перед выбором другого разговора."


func _save_dialogue() -> void:
	var pages := PackedStringArray()
	for page in _pages:
		if not page.strip_edges().is_empty():
			pages.append(page)
	var result := book.save_lines(_level, _moment, pages)
	if result != OK:
		_status.text = "Правки не сохранены. " + error_string(result)
		return
	_load_dialogue(_moments.selected)
	_status.text = "Сохранено. Правки появятся при следующем показе разговора."


func _request_close() -> void:
	if _dirty:
		_discard.popup_centered()
	else:
		queue_free()
