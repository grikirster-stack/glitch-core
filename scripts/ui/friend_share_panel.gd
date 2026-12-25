class_name FriendSharePanel
extends Control
## Одно окно отправки, предпросмотра и явного приёма трёх локальных форматов (ADR-033).
##
## Окно — слой поверх меню или тетради схем, а не отдельное окно Godot (PopupPanel): так оно в
## масштабе экрана под ним (меню на телефоне, «Размер интерфейса» в игре), не просвечивает, а
## высота — по содержимому. PopupPanel считал строку с переносом при нулевой ширине и вырастал
## до ~1500 px: после «Посмотреть» картинка занимала весь экран, а «Взять копию» и «Назад»
## уходили за его нижний край. Под окном — затемнение: экран под ним не нажимается, фокус
## клавиатуры и геймпада из окна не уходит. Закрывают окно «Назад», Esc и B геймпада
## (ui_cancel), а «Назад» Android — экран под окном (MainMenu.go_back, в игре UI.go_back).

signal accepted(copy: Dictionary)
signal guide_selected(cells: PackedByteArray)

## Ширина окна и высота картинки предпросмотра, px в масштабе экрана под окном.
const WIDTH: float = 590.0
const PICTURE_H: float = 140.0
## Поля внутри окна и самый малый зазор до края экрана, px.
const PAD: int = 14
const EDGE_GAP: float = 8.0
## Затемнение под окном, фон и рамка окна.
const SHADE: Color = Color(0.02, 0.03, 0.06, 0.72)
const BACK: Color = Color(0.07, 0.09, 0.14)
const EDGE: Color = Color(0.25, 0.32, 0.45)

var _payload: Dictionary = {}
var _path: String = ""
var _sending: bool = false
var _archive: bool = false
var _paste: Button
var _draft_index: int = 0
var _remove_armed: bool = false
var _frame: PanelContainer
var _taking_focus: bool = false
var _title: Label
var _note: Label
var _picture: TextureRect
var _edit: LineEdit
var _file: Button
var _preview: Button
var _back: Button
var _accept: Button
var _delete: Button
var _previous: Button
var _next: Button
## Код друга (ShareCodes): строки кода есть, только когда у игры есть адрес службы.
var _codes: ShareCodes
var _code_box: VBoxContainer
var _code_big: Label
var _code_note: Label
var _code_go: Button
var _code_stop: Button
var _report: Button
var _record: Dictionary = {}
var _asking: bool = false
var _stop_armed: bool = false
## У друга: код, который посмотрели, вид работы и номер попытки взять её.
var _code: String = ""
var _code_kind: String = ""
var _take_op: String = ""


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
	if ShareCodes.enabled():
		_note.text = _receive_hint()
		_edit.placeholder_text = tr("Код или текст от друга")
	_open()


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
		if ShareCodes.enabled():
			_open_code()
	_open()


func open_drafts(profile_path: String = "") -> void:
	_path = profile_path
	_archive = true
	_build()
	_title.text = tr("Нашивки от друзей")
	_accept.text = tr("Взять как подсказку")
	_show_draft()
	_open()


## Окно на экране. Играют геймпадом или клавиатурой — фокус на первой кнопке окна (поле ввода
## не берём: на телефоне оно подняло бы клавиатуру).
func _open() -> void:
	show()
	if GamePad.nav:
		GamePad.focus_first(_frame)


func _button(row: HBoxContainer, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size.y = 44
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	row.add_child(b)
	return b


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = SHADE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_frame = PanelContainer.new()
	_frame.theme = MainMenu.make_theme()
	_frame.add_theme_stylebox_override("panel", _frame_box())
	_frame.custom_minimum_size = Vector2(WIDTH, 0)
	center.add_child(_frame)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, PAD)
	_frame.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	margin.add_child(box)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	box.add_child(_title)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Ширина строки — сразу: перенос, посчитанный при нулевой ширине, ставит по букве в строку.
	_note.custom_minimum_size = Vector2(WIDTH - 2.0 * PAD - 8.0, 0)
	_note.add_theme_font_size_override("font_size", 17)
	box.add_child(_note)
	_picture = TextureRect.new()
	_picture.custom_minimum_size = Vector2(0, PICTURE_H)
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
	if ShareCodes.enabled():
		_build_code(box)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	_back = _button(actions, tr("Назад"), hide)
	_accept = _button(actions, tr("Взять копию"), _take)
	_accept.hide()
	resized.connect(_fit)
	# Раскладывая окно, контейнер возвращает ему масштаб 1 — свой ставим после раскладки.
	center.sort_children.connect(_fit)
	visibility_changed.connect(_on_visibility_changed)
	if is_inside_tree():
		get_viewport().gui_focus_changed.connect(_keep_focus)


## Фон окна — непрозрачный, с рамкой, как кнопки меню: экран под окном сквозь него не читается.
func _frame_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = BACK
	box.border_color = EDGE
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	return box


## Окно целиком на экране: шире или выше места (низкий экран, длинный перевод) — мельче.
func _fit() -> void:
	if _frame == null or size.x <= 0.0 or size.y <= 0.0 or _frame.size.x <= 0.0 or _frame.size.y <= 0.0:
		return
	var room: Vector2 = size - Vector2(EDGE_GAP, EDGE_GAP) * 2.0
	var k: float = minf(1.0, minf(room.x / _frame.size.x, room.y / _frame.size.y))
	_frame.pivot_offset = _frame.size * 0.5
	_frame.scale = Vector2(k, k)
	# Контейнер не бывает ниже своего окна: на низком экране его середина ниже середины экрана.
	_frame.position = ((size - _frame.size) * 0.5).floor()


## Esc и B геймпада закрывают окно, а не экран под ним.
func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()


## Фокус ушёл под окно (стрелки, Tab, крестовина, экран под окном взял его себе) — обратно на
## кнопку окна: кнопку под затемнением не нажать.
func _keep_focus(focused: Control) -> void:
	if _taking_focus or not is_visible_in_tree() or focused == null or is_ancestor_of(focused):
		return
	# Взял фокус — сигнал пришёл всем. Второе такое же окно ответит тем же, и без отметки они
	# отбирали бы его друг у друга без конца.
	_taking_focus = true
	GamePad.focus_first(_frame)
	_taking_focus = false


## Закрыли («Назад», Esc, закрылась тетрадь) — окна больше нет: открывают новое.
func _on_visibility_changed() -> void:
	if not visible:
		queue_free()


func _clear_selection(_value: String) -> void:
	_payload = {}
	_forget_code()
	_accept.disabled = true
	_picture.hide()
	_note.text = _receive_hint()


func _receive_hint() -> String:
	if ShareCodes.enabled():
		return tr("Введи код друга. Или выбери файл карты, или вставь текст схемы или нашивки.")
	return tr("Выбери файл карты или вставь текст схемы или нашивки.")


func _show(payload: Dictionary) -> bool:
	_payload = FriendShare.normalize(payload)
	_accept.disabled = _payload.is_empty()
	_picture.visible = not _payload.is_empty()
	if _payload.is_empty():
		if _sending:
			_note.text = tr("Пока нечего отправить.")
		else:
			_note.text = tr("Версия копии новее игры.") if payload.get("new_version", false) else tr("Копию не прочитать.")
		return false
	var kind: String = _payload["kind"]
	# Своё отправляют без «друга»: «Схема · Блоков: 6», а не «Схема друга».
	var title: String = FriendShare.sent_kind(kind) if _sending else FriendShare.shown_kind(kind)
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
			var blocks: PackedByteArray = _map_blocks(tiles, STEP)
			var colors: Dictionary = {}
			for y in image.get_height():
				for x in image.get_width():
					var id: int = blocks[y * image.get_width() + x]
					if not colors.has(id):
						colors[id] = Color("#769cbc") if id == IDs.T.AIR else DB.tile_color(id)
					image.set_pixel(x, y, colors[id])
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


## Мини-карта карты: номер блока для каждой точки — квадрата step × step клеток. Квадрат из одного
## блока — этот блок. В пёстром — твёрдый блок, которого больше всего (поровну — с меньшим номером):
## так стенка, мостик или платформа толщиной в клетку видны при любом сдвиге. Раньше точка брала одну
## угловую клетку, и они пропадали в трёх случаях из четырёх. Твёрдого нет — вода или лава, пусто —
## небо. Узкий лаз или окно уже квадрата не видны: точка рисуется блоком вокруг них. Счёт — в одном
## массиве на всю картинку, без словарей: на телефоне превью открывается по нажатию.
static func _map_blocks(tiles: PackedByteArray, step: int) -> PackedByteArray:
	var bw: int = ceili(float(World.W) / step)
	var bh: int = ceili(float(World.H) / step)
	var out := PackedByteArray()
	out.resize(bw * bh)
	var counts := PackedInt32Array()
	counts.resize(256)
	var seen := PackedByteArray()
	for by in bh:
		var y0: int = by * step
		var y1: int = mini(y0 + step, World.H)
		for bx in bw:
			var x0: int = bx * step
			var x1: int = mini(x0 + step, World.W)
			var first: int = tiles[y0 * World.W + x0]
			var mixed: bool = false
			for y in range(y0, y1):
				var row: int = y * World.W
				for x in range(x0, x1):
					if tiles[row + x] != first:
						mixed = true
						break
				if mixed:
					break
			if not mixed:
				out[by * bw + bx] = first
				continue
			seen.clear()
			for y in range(y0, y1):
				var row: int = y * World.W
				for x in range(x0, x1):
					var id: int = tiles[row + x]
					if counts[id] == 0:
						seen.append(id)
					counts[id] += 1
			var solid: int = IDs.T.AIR
			var solid_n: int = 0
			var fluid: int = IDs.T.AIR
			var fluid_n: int = 0
			for id in seen:
				var n: int = counts[id]
				counts[id] = 0
				if id == IDs.T.AIR:
					continue
				if id == IDs.T.WATER or id == IDs.T.LAVA:
					if n > fluid_n or (n == fluid_n and id < fluid):
						fluid = id
						fluid_n = n
				elif n > solid_n or (n == solid_n and id < solid):
					solid = id
					solid_n = n
			out[by * bw + bx] = solid if solid_n > 0 else fluid
	return out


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
	var code: String = ShareCodes.read_code(_edit.text) if ShareCodes.enabled() else ""
	if code != "":
		_look_at_code(code)
		return
	_forget_code()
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
		_forget_code()
		_show(FriendShare.from_file(path))
		return
	var bytes: PackedByteArray = FriendShare.encode(_payload)
	var file := FileAccess.open(path, FileAccess.WRITE) if not bytes.is_empty() else null
	if file == null or not file.store_buffer(bytes):
		_note.text = tr("Копию не удалось сохранить.")
	else:
		_note.text = tr("Файл готов. Отправь его другу.")


func _take() -> void:
	if _code != "" and _payload.is_empty():
		await _fetch_by_code()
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


# ------------------------------------------------------------------ КОД ДРУГА

func _build_code(box: VBoxContainer) -> void:
	_codes = ShareCodes.new()
	add_child(_codes)
	_code_box = VBoxContainer.new()
	_code_box.add_theme_constant_override("separation", 7)
	box.add_child(_code_box)
	_code_big = Label.new()
	_code_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_big.add_theme_font_size_override("font_size", 38)
	_code_big.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	_code_box.add_child(_code_big)
	_code_note = Label.new()
	_code_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_code_note.custom_minimum_size = _note.custom_minimum_size
	_code_note.add_theme_font_size_override("font_size", 17)
	_code_box.add_child(_code_note)
	var row := HBoxContainer.new()
	_code_box.add_child(row)
	_code_go = _button(row, "", _code_action)
	_code_stop = _button(row, "", _stop_sharing)
	_report = _button(row, tr("Пожаловаться"), _complain)
	_code_box.hide()


## Отправитель открыл работу. Код для неё уже просил — сразу узнаём, что с ним.
func _open_code() -> void:
	_code_box.show()
	_report.hide()
	_record = ShareCodes.record_of(_payload, _own_path())
	_show_record()
	if _record.get("state", "") in ["wait", "ok"]:
		_ask_code(_codes.refresh.bind(_record, _own_path()))


func _own_path() -> String:
	return _path if _path != "" else Profile.default_path()


func _show_record() -> void:
	var state: String = _record.get("state", "")
	_stop_armed = false
	_code_big.visible = state == "ok"
	_code_stop.visible = state in ["wait", "ok"]
	_code_go.visible = state != "no"
	_code_stop.text = tr("Перестать делиться")
	_code_go.text = tr("Получить код")
	match state:
		"ok":
			_code_big.text = ShareCodes.show_code(_record["code"])
			_code_note.text = tr("Скажи код другу. Копию возьмёт тот, кто знает код. Действует до %s.") % ShareCodes.day_text(int(_record["until"]))
			_code_go.text = tr("Скопировать код")
		"wait":
			_code_note.text = tr("Взрослый ещё смотрит твою работу. Загляни сюда позже.")
			_code_go.text = tr("Проверить")
		"no":
			_code_note.text = tr("Эту работу по коду отправить нельзя. Измени её и попробуй ещё раз.")
		"late":
			_code_note.text = tr("Работу не успели посмотреть. Попроси код ещё раз.")
		"gone":
			_code_note.text = tr("Старый код кончился. Можно получить новый.")
		"stopped":
			_code_note.text = tr("Код больше не действует. Кто взял копию — у того она останется.")
		_:
			_code_note.text = tr("Или короткий код: работу посмотрит взрослый, и появится код для друга.")


func _code_action() -> void:
	match _record.get("state", ""):
		"ok":
			if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
				DisplayServer.clipboard_set(ShareCodes.show_code(_record["code"]))
				_code_note.text = tr("Код скопирован. Отправь его другу.")
		"wait":
			_ask_code(_codes.refresh.bind(_record, _own_path()))
		_:
			_ask_code(_codes.share.bind(_payload, _own_path()))


## Второе нажатие — отзыв: код пропадает насовсем.
func _stop_sharing() -> void:
	if not _stop_armed:
		_stop_armed = true
		_code_stop.text = tr("Точно перестать?")
		return
	_ask_code(_codes.stop.bind(_record, _own_path()))


func _ask_code(request: Callable) -> void:
	if _asking:
		return
	_busy_code(true)
	_code_note.text = tr("Спрашиваю…")
	var answer: Dictionary = await request.call()
	_busy_code(false)
	if not answer.has("error"):
		_record = answer
	else:
		_record = ShareCodes.record_of(_payload, _own_path())
	_show_record()
	if answer.has("error"):
		_code_note.text = _trouble(answer["error"])


func _busy_code(on: bool) -> void:
	_asking = on
	for b in [_code_go, _code_stop, _report]:
		b.disabled = on
	if not _sending:
		_preview.disabled = on


func _trouble(why: String) -> String:
	match why:
		"offline": return tr("Нет связи. Попробуй позже или отдай файл или текст.") if _sending \
				else tr("Нет связи. Попробуй позже или прими файл или текст.")
		"slow": return tr("Слишком часто. Подожди немного.")
		"busy": return tr("Сейчас много работ на проверке. Попробуй завтра.")
		"gone": return tr("Код не действует. Попроси друга прислать новый.")
		"version":
			if not _sending:
				return tr("Версия копии новее игры.")
	return tr("Не получилось. Попробуй ещё раз.")


func _forget_code() -> void:
	_code = ""
	_code_kind = ""
	if _code_box != null and not _sending:
		_code_box.hide()


func _look_at_code(code: String) -> void:
	if _asking:
		return
	_payload = {}
	_forget_code()
	_accept.disabled = true
	_picture.hide()
	_note.text = tr("Спрашиваю…")
	_busy_code(true)
	var seen: Dictionary = await _codes.look_at(code)
	_busy_code(false)
	if ShareCodes.read_code(_edit.text) != code:
		return   # пока спрашивали, в поле уже другое
	if seen.has("error"):
		_note.text = _trouble(seen["error"])
		return
	_code = code
	_code_kind = seen["kind"]
	_take_op = ShareCodes._token()
	_picture.texture = ImageTexture.create_from_image(seen["picture"])
	_picture.show()
	_accept.disabled = false
	_note.text = FriendShare.shown_kind(_code_kind) + "\n" + tr("Работу посмотрел взрослый. Код действует до %s.") % ShareCodes.day_text(seen["until"])
	_code_box.show()
	_code_big.hide()
	_code_note.hide()
	_code_go.hide()
	_code_stop.hide()
	_report.show()


## Работа приходит только сейчас, по «Взять копию»; дальше — обычный приём с той же проверкой.
func _fetch_by_code() -> void:
	if _asking:
		return
	var code: String = _code
	_accept.disabled = true
	_busy_code(true)
	var got: Dictionary = await _codes.take(code, _code_kind, _take_op)
	_busy_code(false)
	if _code != code:
		return
	_accept.disabled = false
	if got.has("error"):
		_note.text = _trouble(got["error"])
		return
	_payload = got


func _complain() -> void:
	if _asking or _code == "":
		return
	_busy_code(true)
	var sent: bool = await _codes.report(_code)
	_busy_code(false)
	if not sent:
		_note.text = _trouble("offline")
		return
	_clear_selection("")
	_note.text = tr("Спасибо! Код закрыт, взрослый посмотрит работу ещё раз.")
