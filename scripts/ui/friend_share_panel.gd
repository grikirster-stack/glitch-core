class_name FriendSharePanel
extends PopupPanel
## Одно окно отправки, предпросмотра и явного приёма трёх локальных форматов (ADR-033).

signal accepted(copy: Dictionary)
signal guide_selected(cells: PackedByteArray)

var _payload: Dictionary = {}
var _path: String = ""
var _sending: bool = false
var _archive: bool = false
var _paste: Button
var _draft_index: int = 0
var _remove_armed: bool = false
var _title: Label
var _note: Label
var _picture: TextureRect
var _edit: LineEdit
var _file: Button
var _preview: Button
var _accept: Button
var _delete: Button
var _previous: Button
var _next: Button


func open_receive(profile_path: String = "") -> void:
	_path = profile_path
	_build()
	_title.text = tr("Принять от друга")
	_note.text = tr("Выбери файл карты или вставь текст схемы или нашивки.")
	_edit.visible = true
	_file.visible = true
	_preview.visible = true
	_paste.visible = DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	_accept.visible = true
	_accept.disabled = true
	popup_centered_clamped(Vector2i(590, 330), 0.96)


func open_send(payload: Dictionary) -> void:
	_sending = true
	_build()
	_title.text = tr("Поделиться")
	_file.visible = payload.get("kind") == FriendShare.MAP
	_preview.visible = not _file.visible
	_preview.text = tr("Копировать текст")
	_file.text = tr("Сохранить файл")
	_show(payload)
	if _payload.is_empty():
		_file.disabled = true
		_preview.disabled = true
	else:
		_note.text += "\n" + tr("Копия без имени и прогресса игрока.")
		if _payload["kind"] == FriendShare.MAP:
			_note.text += "\n" + tr("Часть построек и настроек не переносится.")
	popup_centered_clamped(Vector2i(590, 330), 0.96)


func open_drafts(profile_path: String = "") -> void:
	_path = profile_path
	_archive = true
	_build()
	_title.text = tr("Нашивки от друзей")
	_accept.text = tr("Взять как подсказку")
	_show_draft()
	popup_centered_clamped(Vector2i(590, 330), 0.96)


func _button(row: HBoxContainer, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 44
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	row.add_child(b)
	return b


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.theme = MainMenu.make_theme()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	margin.add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	box.add_child(_title)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_font_size_override("font_size", 17)
	box.add_child(_note)
	_picture = TextureRect.new()
	_picture.custom_minimum_size = Vector2(0, 100)
	_picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_picture.hide()
	box.add_child(_picture)
	_edit = LineEdit.new()
	_edit.placeholder_text = tr("Вставь текст от друга")
	_edit.custom_minimum_size.y = 44
	_edit.max_length = 22000
	_edit.text_changed.connect(_clear_selection)
	_edit.text_submitted.connect(func(_value: String) -> void: _text_action())
	box.add_child(_edit)
	_edit.hide()
	var tools := HBoxContainer.new()
	box.add_child(tools)
	_file = _button(tools, tr("Выбрать файл"), _pick_file)
	_paste = _button(tools, tr("Вставить"), _paste_text)
	_paste.hide()
	_preview = _button(tools, tr("Посмотреть"), _text_action)
	_file.hide()
	_preview.hide()
	var navigation := HBoxContainer.new()
	box.add_child(navigation)
	_previous = _button(navigation, "◀", _step_draft.bind(-1))
	_next = _button(navigation, "▶", _step_draft.bind(1))
	_delete = _button(navigation, tr("Удалить"), _delete_draft)
	_previous.hide()
	_next.hide()
	_delete.hide()
	var actions := HBoxContainer.new()
	box.add_child(actions)
	_button(actions, tr("Назад"), hide)
	_accept = _button(actions, tr("Взять копию"), _take)
	_accept.hide()
	popup_hide.connect(queue_free)


func _clear_selection(_value: String) -> void:
	_payload = {}
	_accept.disabled = true
	_picture.hide()
	_note.text = tr("Выбери файл карты или вставь текст схемы или нашивки.")


func _show(payload: Dictionary) -> bool:
	_payload = FriendShare.normalize(payload)
	_accept.disabled = _payload.is_empty()
	_picture.visible = not _payload.is_empty()
	if _payload.is_empty():
		_note.text = tr("Версия копии новее игры.") if payload.get("new_version", false) else tr("Копию не прочитать.")
		return false
	var kind: String = _payload["kind"]
	var title: String = FriendShare.shown_kind(kind)
	if kind == FriendShare.MAP:
		title += " · " + Tr.s(Biomes.name_of(_payload["biome"]))
	elif kind == FriendShare.SCHEME:
		title += tr(" · Блоков: %d") % _payload["cells"].size()
	_note.text = title
	if not _sending:
		_note.text += "\n" + tr("Не проверено — принимай только от знакомого.")
	_picture.texture = ImageTexture.create_from_image(preview_image(_payload))
	return true


static func preview_image(copy: Dictionary) -> Image:
	match copy.get("kind", ""):
		FriendShare.MAP:
			var tiles: PackedByteArray = Marshalls.base64_to_raw(copy["tiles"])
			const STEP: int = 4
			var image := Image.create_empty(ceili(float(World.W) / STEP), ceili(float(World.H) / STEP), false, Image.FORMAT_RGB8)
			for y in image.get_height():
				for x in image.get_width():
					var id: int = tiles[y * STEP * World.W + x * STEP]
					image.set_pixel(x, y, Color("#769cbc") if id == IDs.T.AIR else DB.tile_color(id))
			for b in copy["buildings"]:
				image.set_pixel(floori(float(b[0]) / STEP), floori(float(b[1]) / STEP), Color("#ffc777"))
			var start: Array = copy["start"]
			if not start.is_empty():
				image.set_pixel(floori(float(start[0]) / STEP), floori(float(start[1]) / STEP), Color.WHITE)
			return image
		FriendShare.SCHEME:
			const CELL: int = 6
			var image := Image.create_empty(25 * CELL, 17 * CELL, false, Image.FORMAT_RGB8)
			image.fill(Color("#25314a"))
			for x in 25:
				image.fill_rect(Rect2i(x * CELL, 0, 1, image.get_height()), Color("#465370"))
			for y in 17:
				image.fill_rect(Rect2i(0, y * CELL, image.get_width(), 1), Color("#465370"))
			for b in copy["beams"]:
				var a := Vector2(b[0] * CELL + 3, b[1] * CELL + 3)
				var end := Vector2(b[2] * CELL + 3, b[3] * CELL + 3)
				var length: int = ceili(a.distance_to(end))
				for i in range(length + 1):
					var point: Vector2i = Vector2i(a.lerp(end, float(i) / maxi(1, length))).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
					image.set_pixelv(point, Color("#ffdf93"))
			for b in copy["cells"]:
				image.fill_rect(Rect2i(b[0] * CELL + 1, b[1] * CELL + 1, CELL - 1, CELL - 1), DB.item_color(b[2]))
			return image
	var image := Image.create_empty(Atelier.W, Atelier.H, false, Image.FORMAT_RGB8)
	image.fill(Color("#35415a"))
	var cells: PackedByteArray = Atelier.decode(String(copy.get("cells", "")))
	for i in cells.size():
		if cells[i] > 0:
			image.set_pixel(i % Atelier.W, floori(float(i) / Atelier.W), Atelier.PALETTE[cells[i]])
	return image


func _text_action() -> void:
	if _sending:
		var code: String = FriendShare.to_text(_payload)
		if code != "" and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
			DisplayServer.clipboard_set(code)
			_note.text = tr("Текст скопирован. Отправь его другу.")
		elif code != "":
			_edit.show()
			_edit.text = code
			_edit.editable = false
			_edit.grab_focus()
			_edit.select_all()
		return
	_show(FriendShare.from_text(_edit.text))


func _paste_text() -> void:
	_edit.text = DisplayServer.clipboard_get()
	_clear_selection(_edit.text)


func _pick_file() -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if _sending else FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = PackedStringArray(["*.%s" % FriendShare.EXT]) if OS.get_name() != "Android" else PackedStringArray()
	if _sending:
		dialog.current_file = "map.%s" % FriendShare.EXT
	dialog.file_selected.connect(_file_selected)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.file_selected.connect(func(_name: String) -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered_ratio(0.9)


func _file_selected(path: String) -> void:
	if not _sending:
		_edit.clear()
		_show(FriendShare.from_file(path))
		return
	var bytes: PackedByteArray = FriendShare.encode(_payload)
	var file := FileAccess.open(path, FileAccess.WRITE) if not bytes.is_empty() else null
	if file == null or not file.store_buffer(bytes):
		_note.text = tr("Копию не удалось сохранить.")
	else:
		_note.text = tr("Файл готов. Отправь его другу.")


func _take() -> void:
	if _payload.is_empty():
		return
	if _archive:
		guide_selected.emit(Atelier.decode(_payload["cells"]))
		hide()
		return
	var result: Dictionary = FriendShare.take(_payload, _path)
	if result.is_empty() or result.get("full", false):
		_note.text = tr("Нет места для копии. Удали ненужную работу.") if result.get("full", false) \
				else tr("Копию не удалось сохранить.")
		return
	_accept.disabled = true
	_note.text = tr("Копия уже есть: %s") % result["title"] if result["existing"] else tr("Копия принята: %s") % result["title"]
	accepted.emit(result)


func _show_draft() -> void:
	_remove_armed = false
	_delete.text = tr("Удалить")
	var all: Array = FriendShare.drafts(_path)
	var available: bool = not all.is_empty()
	for b in [_accept, _previous, _next, _delete]:
		b.visible = available
	if not available:
		_payload = {}
		_picture.hide()
		_note.text = tr("Пока нет принятых нашивок.")
		return
	_draft_index = posmod(_draft_index, all.size())
	var draft: Variant = all[_draft_index]
	if not (draft is Dictionary):
		_show({})
	elif _show({"kind": FriendShare.PATCH, "cells": draft.get("cells")}):
		_note.text += " · %s · %d/%d" % [String(draft.get("title", "")), _draft_index + 1, all.size()]
	_previous.disabled = all.size() == 1
	_next.disabled = all.size() == 1


func _step_draft(delta: int) -> void:
	_draft_index += delta
	_show_draft()


func _delete_draft() -> void:
	if _remove_armed:
		if FriendShare.remove_draft(_draft_index, _path):
			_show_draft()
	else:
		_remove_armed = true
		_delete.text = tr("Точно удалить?")
