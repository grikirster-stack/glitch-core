extends ScenarioBase
## Офлайн-обмен: очищенная копия, явный приём, дубли и сохранность своего.

var _profile: String


func run() -> void:
	_profile = TestEnv.file("user://friend_share.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "nick", "НикНеУходит")
	cfg.set_value("atelier", "chest", "свой рисунок")
	cfg.set_value("schemes", "mine", [{"title": FriendShare.shown_kind(FriendShare.SCHEME), "cells": [[0, 0, IDs.I.LEVER, "", 0, -1]]}])
	ok("исходный профиль записан", Profile.store(cfg, _profile) == OK)
	await _small_copies()
	await _scheme_book_send()
	_map_copy()
	if OS.get_cmdline_user_args().has("--share-sizes"):
		_measure_maps()
	for path in [_profile, _profile + Profile.TMP]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	finish()


func _small_copies() -> void:
	var patch := Atelier.blank()
	patch[Atelier.W + 2] = 6
	patch[Atelier.CELLS - 1] = 12
	var patch_data: Dictionary = FriendShare.patch(patch)
	var code: String = FriendShare.to_text(patch_data)
	ok("нашивка проходит через текст без потери клеток", not code.is_empty() and FriendShare.from_text(code) == patch_data)
	# Окно — слой, как в меню и тетради: на своём холсте, без камеры мира.
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := FriendSharePanel.new()
	layer.add_child(panel)
	panel.open_receive(_profile)
	await _settle()
	ok("окно «Принять от друга» по размеру экрана: «Взять копию» и «Назад» видны",
			_on_screen(panel._accept) and _on_screen(panel._back), _rect_of(panel._frame))
	var before: PackedByteArray = FileAccess.get_file_as_bytes(_profile)
	ok("пустое окно не принимает копию", panel._accept.disabled)
	panel._edit.text = code
	panel._preview.pressed.emit()
	ok("предпросмотр показывает рисунок и предлагает взять", not panel._accept.disabled and panel._picture.texture != null)
	await _settle()
	# Окно Godot (PopupPanel) вырастало до ~1500 px: картинка занимала экран, кнопки — под краем.
	ok("с картинкой предпросмотра «Взять копию» и «Назад» остаются на экране",
			_on_screen(panel._picture) and _on_screen(panel._accept) and _on_screen(panel._back), _rect_of(panel._frame))
	ok("просмотр ничего не меняет в профиле", FileAccess.get_file_as_bytes(_profile) == before)
	panel._edit.text_changed.emit("другой текст")
	ok("смена текста сбрасывает предыдущий выбор", panel._accept.disabled)
	panel._edit.text = code
	panel._preview.pressed.emit()
	panel._accept.pressed.emit()
	ok("явный приём пишет отдельный черновик", FriendShare.drafts(_profile).size() == 1 and panel._accept.disabled)
	var latest: PackedByteArray = FileAccess.get_file_as_bytes(_profile)
	var again: Dictionary = FriendShare.take(patch_data, _profile)
	ok("повторный приём нашивки ничего не перезаписывает", again.get("existing", false) and FileAccess.get_file_as_bytes(_profile) == latest)
	panel.hide()
	await get_tree().process_frame
	layer.queue_free()

	var page: Dictionary = {"title": "мой ник", "by": "не отправлять", "line": "текст",
		"steps": ["личное"], "beams": [[1, 4, 5, 4, 2]],
		"cells": [[1, 4, IDs.I.LEVER, "чужое", 3, -1], [5, 4, IDs.I.LIGHT_DOOR, "", -1, -1]]}
	var scheme: Dictionary = FriendShare.scheme(page)
	var shown: Dictionary = FriendShare.from_text(FriendShare.to_text(scheme))
	ok("схема сохраняет клетки, ориентацию и лучи", scheme.size() == 3 and shown == scheme
			and shown.get("cells", []) == [[1, 4, IDs.I.LEVER, 3, -1], [5, 4, IDs.I.LIGHT_DOOR, -1, -1]]
			and shown.get("beams") == [[1, 4, 5, 4, 2]])
	var record: Dictionary = FriendShare.take(shown, _profile)
	var mine: Array = Profile.read_schemes(_profile)
	ok("одноимённая своя схема не меняется", mine.size() == 2 and mine[0]["cells"][0][2] == IDs.I.LEVER
			and record.get("title") == FriendShare.shown_kind(FriendShare.SCHEME) + " 2")
	ok("в принятой схеме нет автора и подписи", mine.size() == 2 and mine[1].get("by", "?") == ""
			and mine[1]["cells"][0][3] == "" and mine[1]["steps"].is_empty())
	ok("повтор схемы не добавляет третью", FriendShare.take(scheme, _profile).get("existing", false)
			and Profile.read_schemes(_profile).size() == 2)
	var cfg := ConfigFile.new()
	ok("ник и рисунок наряда остались в профиле", Profile.fetch(cfg, _profile) == OK
			and cfg.get_value("profile", "nick") == "НикНеУходит" and cfg.get_value("atelier", "chest") == "свой рисунок")
	var newer: PackedByteArray = FriendShare.encode(patch_data)
	if newer.size() > FriendShare.HEADER:
		newer.encode_u32(4, FriendShare.VERSION + 1)
	ok("новая версия не открывается как работа", FriendShare.decode(newer).get("new_version", false))
	ok("посторонний текст и пустой рисунок не принимаются", FriendShare.from_text("не копия").is_empty()
			and FriendShare.patch(Atelier.blank()).is_empty())
	var large: String = "x".repeat(FriendShare.SCHEME_RAW_LIMIT + 1)
	ok("ограничиваем размер распакованного текста", FriendShare.from_text(_wire_text({"kind": FriendShare.SCHEME,
			"cells": scheme.get("cells", []), "beams": [], "unrelated": large})).is_empty())
	var sealed: PackedByteArray = FriendShare.encode(patch_data)
	if sealed.size() > FriendShare.HEADER:
		sealed.encode_u32(8, sealed.decode_u32(8) + 1)
	ok("заявленная длина должна совпасть с распакованной", FriendShare.decode(sealed).is_empty())
	ok("байты после конца работы не вешают игру",
			FriendShare.decode(FriendShare.encode(scheme) + PackedByteArray([0, 0, 0])) == scheme)
	var invalid: Dictionary = scheme.duplicate(true)
	if not invalid.is_empty():
		invalid["cells"][0][0] = 25
	ok("неверная клетка и лишнее поле отвергаются", FriendShare.take(invalid, _profile).is_empty()
			and FriendShare.from_text(_wire_text({"kind": FriendShare.PATCH, "cells": patch_data.get("cells"), "player": "ник"})).is_empty())
	var full := ConfigFile.new()
	Profile.fetch(full, _profile)
	var drafts: Array = []
	for _i in FriendShare.PROFILE_MAX:
		drafts.append({"title": "занято", "cells": patch_data.get("cells")})
	full.set_value("friend_share", FriendShare.DRAFTS, drafts)
	Profile.store(full, _profile)
	latest = FileAccess.get_file_as_bytes(_profile)
	ok("заполненное ателье не вытесняет старые работы", FriendShare.take(patch_data, _profile).get("full", false)
			and FileAccess.get_file_as_bytes(_profile) == latest)
	ok("черновик можно удалить отдельно", FriendShare.remove_draft(0, _profile)
			and FriendShare.drafts(_profile).size() == FriendShare.PROFILE_MAX - 1)


func _scheme_book_send() -> void:
	var book: SchemeBook = UI.schemes
	book.open(0)
	book.list_scroll = 0
	book._layout()
	var old_code: String = book.last_code
	var expected: Dictionary = FriendShare.scheme(book.current()["s"])
	var rows: Array = book._rows()
	for i in mini(rows.size(), book._vis_rows):
		if rows[i]["kind"] == "friend_share":
			book.click(book._row_rect(i).get_center())
			break
	var panel: FriendSharePanel = book._share_panel
	ok("в списке тетради открывается предпросмотр чистой схемы, без копирования старого кода",
			is_instance_valid(panel) and panel.visible and panel._payload == expected
			and panel._preview.visible and not panel._preview.disabled and book.last_code == old_code)
	ok("своё отправляют без «друга»", is_instance_valid(panel)
			and panel._note.text.begins_with(FriendShare.sent_kind(FriendShare.SCHEME) + " · "), panel._note.text)
	book.press("friend_share")
	ok("повторное нажатие не открывает второе окно", is_instance_valid(panel) and book._share_panel == panel)
	await _settle()
	ok("окно тетради — в её масштабе и целиком на экране", is_instance_valid(panel) and book.is_ancestor_of(panel)
			and _on_screen(panel._preview) and _on_screen(panel._back), _rect_of(panel._frame))
	_key(KEY_ESCAPE, true)
	await _settle()
	_key(KEY_ESCAPE, false)
	ok("Esc закрывает окно обмена, тетрадь остаётся открытой", not is_instance_valid(panel) and book.visible)
	book.press("friend_share")
	panel = book._share_panel
	ok("после Esc окно открывается снова", is_instance_valid(panel) and panel.visible)
	UI.go_back()
	await _settle()
	ok("«Назад» Android закрывает окно обмена, тетрадь остаётся открытой", not is_instance_valid(panel) and book.visible)
	book.press("friend_share")
	panel = book._share_panel
	book.close()
	await get_tree().process_frame
	await get_tree().process_frame
	ok("закрытие тетради убирает окно обмена и освобождает ввод", not is_instance_valid(panel) and not book.visible)


## Кадры на раскладку: контейнеры и строки с переносом раскладываются отложенно.
func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


## Кнопка или картинка окна видна целиком: на экране, а не под его краем.
func _on_screen(c: Control) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return false
	var r: Rect2 = _screen_rect(c)
	return r.size.y > 1.0 and get_viewport().get_visible_rect().grow(1.0).encloses(r)


func _screen_rect(c: Control) -> Rect2:
	var xf: Transform2D = c.get_global_transform_with_canvas()
	return Rect2(xf.origin, c.size * xf.get_scale())


func _rect_of(c: Control) -> String:
	if c == null or not is_instance_valid(c):
		return "нет окна"
	return "окно %s, экран %s" % [_screen_rect(c), get_viewport().get_visible_rect().size]


func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _wire_text(data: Dictionary) -> String:
	var bytes: PackedByteArray = FriendShare.MAGIC.to_ascii_buffer()
	bytes.resize(FriendShare.HEADER)
	bytes.encode_u32(4, FriendShare.VERSION)
	var raw: PackedByteArray = JSON.stringify(data).to_utf8_buffer()
	bytes.encode_u32(8, raw.size())
	bytes.append_array(raw.compress(FileAccess.COMPRESSION_GZIP))
	return FriendShare.TEXT_PREFIX + Marshalls.raw_to_base64(bytes)


func _map_copy() -> void:
	const SOURCE: String = "friend_share_source"
	var point := Vector2i(World.W / 2, 4)
	var original: Dictionary = Save.gather()
	var d: Dictionary = original.duplicate(true)
	d["title"] = "Карта с именем автора"
	d["game"]["creative"] = true
	d["game"]["day_number"] = 77
	d["game"]["world_schemes"] = [{"by": "не переносить"}]
	d["world"]["start_cell"] = point
	d["world"]["tiles"][point.y * World.W + point.x] = IDs.T.AIR
	d["world"]["fluid"][point.y * World.W + point.x] = 0
	d["world"]["graves"] = [{"nick": "не переносить"}]
	d["machines"] = [{"kind": "Chest", "cell": point + Vector2i.RIGHT, "by": 998765, "inv": [123]},
		{"kind": "ColorGlass", "cell": point + Vector2i.LEFT, "dir": 1, "filter": 3}]
	ok("тестовая мастерская записана", Save._write_slot(SOURCE, Save.encode(d)))
	var before: PackedByteArray = FileAccess.get_file_as_bytes(Save.path_for(SOURCE))
	var data: Dictionary = FriendShare.map_from_slot(SOURCE)
	var file_name: String = TestEnv.file("user://friend_share.murcopy")
	var file := FileAccess.open(file_name, FileAccess.WRITE)
	if file != null:
		file.store_buffer(FriendShare.encode(data))
		file.close()
	var imported: Dictionary = FriendShare.from_file(file_name)
	ok("файл карты читается без профиля и названия", data.size() == 10 and imported == data
			and data.get("start") == [point.x, point.y] and FriendShare.to_text(data) == "")
	ok("копируются выставленные постройки и разрешённые настройки", data.get("buildings", []).size() == 2
			and data["buildings"][1] == [point.x - 1, point.y, "ColorGlass", 1, 3])
	var duplicates_before: PackedStringArray = Save.slots()
	if not imported.is_empty():
		_map_preview(imported)
		var t0: int = Time.get_ticks_usec()
		var image: Image = FriendSharePanel.preview_image(imported)
		print("  [замер] мини-карта карты %d×%d: %.1f мс" % [World.W, World.H, float(Time.get_ticks_usec() - t0) / 1000.0])
		ok("мини-карта строится без записи слота", image.get_size() == Vector2i(160, 45) and Save.slots() == duplicates_before)
	var result: Dictionary = FriendShare.take(imported)
	var new_slot: String = result.get("slot", "")
	ok("приём добавляет новый слот, не меняя источник", new_slot != "" and new_slot != SOURCE
			and FileAccess.get_file_as_bytes(Save.path_for(SOURCE)) == before)
	if new_slot != "":
		var clean: Dictionary = Save.decode(FileAccess.get_file_as_bytes(Save.path_for(new_slot)))
		ok("сохранение копии не содержит состояния автора", not clean.has("player") and not clean.has("items")
				and not clean["game"].has("world_schemes") and not clean["world"].has("graves")
				and not clean["machines"][0].has("inv") and not clean["machines"][0].has("by"))
		var info: Dictionary = Save.slot_info(new_slot)
		ok("сохранение помечено как локальная мастерская", info.get("creative", false) and info.get("offline_friend_map", false))
		ok("читается штатным загрузчиком и сохраняет точку старта", Save.load_game(new_slot)
				and World.start_cell == point and Game.creative and Game.offline_friend_map and Game.day_number != 77)
		ok("метка локальной копии переживает очередное сохранение", Save.gather()["game"].get("offline_friend_map", false))
		ok("повтор карты ссылается на тот же слот", FriendShare.take(imported).get("slot") == new_slot
				and FriendShare.take(imported).get("existing", false))
		Save.apply(original)
		Save.delete_world(new_slot)
	if FileAccess.file_exists(file_name):
		DirAccess.remove_absolute(file_name)
	Save.delete_world(SOURCE)


## Одна точка превью — квадрат 4×4. Узкая стенка, мостик над водой, ручей не пропадают при сдвиге
## на клетку; россыпь руды в земле — земля; у входа и построек остаются свои отметки.
func _map_preview(copy: Dictionary) -> void:
	var sample := copy.duplicate(true)
	var cells := PackedByteArray()
	cells.resize(World.W * World.H)
	cells.fill(IDs.T.AIR)
	var water := PackedByteArray()
	water.resize(cells.size())
	for shift in 4:
		var x0: int = 8 + shift * 4
		for i in 4:
			cells[(4 + i) * World.W + x0 + shift] = IDs.T.STONE
			cells[(8 + shift) * World.W + x0 + i] = IDs.T.LOG
			var stream: int = (12 + shift) * World.W + x0 + i
			cells[stream] = IDs.T.WATER
			water[stream] = World.FLUID_MAX
			for k in 4:
				var lake: int = (16 + k) * World.W + x0 + i
				cells[lake] = IDs.T.WATER
				water[lake] = World.FLUID_MAX
			var bridge: int = (16 + shift) * World.W + x0 + i
			cells[bridge] = IDs.T.LOG
			water[bridge] = 0
	for y in range(4, 8):
		for x in range(28, 32):
			cells[y * World.W + x] = IDs.T.DIRT
	cells[5 * World.W + 29] = IDs.T.COAL_ORE
	sample["tiles"] = Marshalls.raw_to_base64(cells)
	sample["fluid"] = Marshalls.raw_to_base64(water)
	sample["start"] = [World.W - 1, World.H - 1]
	sample["buildings"] = [[1, 1, "Lever", 0, -1], [World.W - 2, World.H - 1, "Chest", 0, -1]]
	var preview: Image = FriendSharePanel.preview_image(sample)
	var sky: Color = preview.get_pixel(1, 0)
	var visible: int = 0
	var same: bool = true
	for row in range(1, 5):
		for col in range(2, 6):
			if preview.get_pixel(col, row) != sky:
				visible += 1
			if preview.get_pixel(col, row) != preview.get_pixel(2, row):
				same = false
	ok("стенка, мост и ручей толщиной в клетку видны при любом сдвиге", visible == 16 and same,
			"видны %d из 16" % visible)
	ok("мостик над водой — мост, а не вода; руда в земле — земля", _same_color(preview.get_pixel(3, 4), DB.tile_color(IDs.T.LOG))
			and _same_color(preview.get_pixel(3, 3), DB.tile_color(IDs.T.WATER))
			and _same_color(preview.get_pixel(7, 1), DB.tile_color(IDs.T.DIRT)))
	ok("отметка постройки над рельефом, белый старт поверх неё на краю карты",
			preview.get_pixel(0, 0).to_html(false) == "ffc777"
			and preview.get_pixel(preview.get_width() - 1, preview.get_height() - 1) == Color.WHITE)


## Цвета картинки — по 8 бит на канал: сравниваем с запасом в одну ступень.
func _same_color(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.005 and absf(a.g - b.g) < 0.005 and absf(a.b - b.b) < 0.005


## По запросу --share-sizes: воспроизводимый замер ADR-033 § 5. Не крутим четыре дополнительных
## генерации на каждом сиде CI. Только тестовые слоты, без загрузки личных миров.
func _measure_maps() -> void:
	var original := Save.gather()
	for spec in [[Biomes.MEADOW, 31337, 0], [Biomes.SNOW, 4242, 0], [Biomes.CITY, 12345, 0],
			[Biomes.SNOW, 4242, FriendShare.MAP_MACHINES_MAX], [Biomes.SNOW, 4242, FriendShare.MAP_MACHINES_MAX, true]]:
		World.biome = String(spec[0])
		regen_world(int(spec[1]))
		_measure_copy(int(spec[2]), spec.size() > 3)
	Save.apply(original)


func _measure_copy(count: int, noise: bool = false) -> void:
	const SOURCE: String = "friend_size_source"
	var d: Dictionary = Save.gather()
	d["game"]["creative"] = true
	# Худший случай для сжатия: каждая клетка — случайный разрешённый блок.
	if noise:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1531
		var allowed: Array = []
		for id in IDs.T.size():
			if not FriendShare._omitted_tile(id):
				allowed.append(id)
		var tiles: PackedByteArray = d["world"]["tiles"]
		for i in tiles.size():
			tiles[i] = int(allowed[rng.randi_range(0, allowed.size() - 1)])
		d["world"]["tiles"] = tiles
	# Три карты — чистый рельеф. Большая — витражи в небе: 256 в ряд, цвета и повороты разные.
	var machines: Array = []
	for i in count:
		var pos := Vector2i(120 + i % 256, 3 + floori(float(i) / 256.0))
		machines.append({"kind": "ColorGlass", "cell": pos, "dir": i % 4, "filter": i % 7 + 1})
	d["machines"] = machines
	var saved: bool = Save._write_slot(SOURCE, Save.encode(d))
	var clean: Dictionary = FriendShare.map_from_slot(SOURCE) if saved else {}
	var file: PackedByteArray = FriendShare.encode(clean)
	var decoded: Dictionary = FriendShare.decode(file)
	var received: Dictionary = FriendShare.take(decoded) if not decoded.is_empty() else {}
	var slot: String = received.get("slot", "")
	var roundtrip: bool = slot != "" and FriendShare.map_from_slot(slot) == clean
	var raw_size: int = file.decode_u32(8) if file.size() >= FriendShare.HEADER else 0
	var report: String = "%s, сид %d, построек %d%s: файл %d Б, данные %d Б" % [
			World.biome, World.world_seed, count, ", шум блоков" if noise else "", file.size(), raw_size]
	print("  [размер карты] " + report)
	ok("карта помещается в лимиты, все клетки и постройки после приёма прежние", roundtrip and clean == decoded
			and clean.get("buildings", []).size() == count and file.size() <= FriendShare.MAP_LIMIT
			and raw_size > 0 and raw_size <= FriendShare.RAW_LIMIT, report)
	if slot != "" and not received.get("existing", false):
		Save.delete_world(slot)
	Save.delete_world(SOURCE)
