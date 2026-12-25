extends ScenarioBase
## Код друга по сети (ADR-033, второй этап): окно отправителя и друга против подставной службы.
## Настоящую службу проверяет tools/server/test_share_codes.py; вместе их сводит --share-url
## (docs/share-codes.md). --write-rules переписывает share_rules.json и share_samples.json.

const RULES: String = "res://tools/server/share_rules.json"
const SAMPLES: String = "res://tools/server/share_samples.json"
const CODE: String = "7H9KP3W2"

var _profile: String
var _panel: FriendSharePanel
var _layer: CanvasLayer
## Подставная служба: что спросили и что ответить дальше.
var _asked: Array = []
var _answers: Array = []
var _during: Callable = Callable()


func run() -> void:
	_profile = TestEnv.file("user://friend_code.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "nick", "НикНеУходит")
	ok("исходный профиль записан", Profile.store(cfg, _profile) == OK)
	var live: String = ShareCodes.service()
	if live != "":
		await _live_service()
	else:
		_rules_match()
		_codes_read()
		await _switched_off()
		ShareCodes.service_override = "http://127.0.0.1:1"
		ShareCodes.transport = _serve
		await _sender()
		await _sender_answers()
		await _receiver()
		await _receiver_troubles()
		await _narrow_screen()
		await _two_windows()
	ShareCodes.service_override = ""
	ShareCodes.transport = Callable()
	for path in [_profile, _profile + Profile.TMP]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	finish()


# ------------------------------------------------------------------ ПОДСТАВНАЯ СЛУЖБА

func _serve(what: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	_asked.append({"what": what, "headers": headers, "body": body, "saved": ShareCodes._records(_profile)})
	if _during.is_valid():
		_during.call()
	return _answers.pop_front() if not _answers.is_empty() else {"http": 0, "data": PackedByteArray()}


func _say(http: int, answer: Variant) -> void:
	_answers.append({"http": http, "data": answer if answer is PackedByteArray else JSON.stringify(answer).to_utf8_buffer()})


func _lost() -> void:
	_answers.append({"http": 0, "data": PackedByteArray()})


func _header(ask: Dictionary, title: String) -> String:
	for h in ask["headers"]:
		if h.begins_with(title + ": "):
			return h.substr(title.length() + 2)
	return ""


func _body(ask: Dictionary) -> Dictionary:
	return JSON.parse_string(ask["body"].get_string_from_utf8())


func _patch(at: int = 9) -> Dictionary:
	var cells := Atelier.blank()
	cells[at] = 6
	cells[Atelier.CELLS - 1] = 12
	return FriendShare.patch(cells)


func _open_window(send: Dictionary, room: Vector2 = Vector2.ZERO) -> void:
	_close()
	_layer = CanvasLayer.new()
	add_child(_layer)
	var parent: Node = _layer
	if room != Vector2.ZERO:
		var box := Control.new()
		box.size = room
		_layer.add_child(box)
		parent = box
	_panel = FriendSharePanel.new()
	parent.add_child(_panel)
	if send.is_empty():
		_panel.open_receive(_profile)
	else:
		_panel._path = _profile
		_panel.open_send(send)


func _close() -> void:
	if _layer != null:
		_layer.hide()   # до конца кадра окно ещё в дереве
		_layer.queue_free()
	_layer = null


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


# ------------------------------------------------------------------ ПРОВЕРКИ

func _samples() -> Dictionary:
	var scheme: Dictionary = FriendShare.scheme({"beams": [[1, 4, 5, 4, 2], [9, 2, 14, 11, 0]],
			"cells": [[1, 4, IDs.I.LEVER, "", 3, -1], [5, 4, IDs.I.LIGHT_DOOR, "", -1, -1], [24, 16, IDs.I.SCREEN, "", 5, 77]]})
	var n: int = World.W * World.H
	var tiles := PackedByteArray()
	tiles.resize(n)
	tiles.fill(IDs.T.AIR)
	var fluid := PackedByteArray()
	fluid.resize(n)
	var surface: Array = []
	for x in World.W:
		var top: int = 60 + (x / 7) % 9
		surface.append(top)
		for y in range(top, World.H):
			var cell: int = y * World.W + x
			tiles[cell] = IDs.T.DIRT if y < top + 5 else IDs.T.STONE
			if (x * 31 + y * 17) % 23 == 0:
				tiles[cell] = IDs.T.COAL_ORE
		if x % 40 < 6:
			tiles[top * World.W + x] = IDs.T.WATER
			fluid[top * World.W + x] = World.FLUID_MAX
	var buildings: Array = []
	for kind in GhostPlan.LOGIC_KINDS:
		var setting: int = 1 if FriendShare._building_setting(kind, 1) else -1
		buildings.append([20 + buildings.size() * 9, 40, kind, buildings.size() % 4, setting])
	var map: Dictionary = FriendShare.normalize({"kind": FriendShare.MAP, "biome": Biomes.MEADOW, "canvas": "flat",
			"seed": 4242, "village": -1, "tiles": Marshalls.raw_to_base64(tiles), "fluid": Marshalls.raw_to_base64(fluid),
			"surface": surface, "start": [30, 50], "buildings": buildings})
	return {FriendShare.PATCH: _patch(), FriendShare.SCHEME: scheme, FriendShare.MAP: map}


static func _digest(image: Image) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(image.get_data())
	return hash.finish().hex_encode()


## Служба на Python судит о копии по этим двум файлам: блоки, постройки и цвета — как в игре.
func _rules_match() -> void:
	var samples: Dictionary = _samples()
	if OS.get_cmdline_user_args().has("--write-rules"):
		var out: Dictionary = {}
		for kind in samples:
			out[kind] = {"copy": Marshalls.raw_to_base64(FriendShare.encode(samples[kind])),
					"picture": _digest(FriendSharePanel.preview_image(samples[kind]))}
		for page in [[RULES, ShareCodes.rules()], [SAMPLES, out]]:
			var file := FileAccess.open(page[0], FileAccess.WRITE)
			ok("записан " + page[0], file != null and file.store_string(JSON.stringify(page[1], " ", false) + "\n"))
			file.close()
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(RULES))
	# Туда и обратно через JSON: числа по обе стороны одного вида.
	ok("правила службы совпадают с игрой (иначе: --scenario=friend_code --write-rules)",
			said is Dictionary and said == JSON.parse_string(JSON.stringify(ShareCodes.rules())))
	var kept: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAMPLES))
	for kind in samples:
		var sample: Dictionary = kept.get(kind, {}) if kept is Dictionary else {}
		ok("образец для службы (%s) — как из игры, с той же картинкой" % kind, not samples[kind].is_empty()
				and FriendShare.decode(Marshalls.base64_to_raw(sample.get("copy", ""))) == samples[kind]
				and sample.get("picture") == _digest(FriendSharePanel.preview_image(samples[kind])))


func _codes_read() -> void:
	var fine: bool = true
	for typed in ["MUR-7H9K-P3W2", "7h9kp3w2", " mur 7H9K P3W2 ", "МУР-7Н9К-Р3W2", "7Н9К—Р3w2"]:
		if ShareCodes.read_code(typed) != CODE:
			fine = false
			print("  не прочитан код: ", typed)
	ok("код читается в любом виде: регистр, пробелы, дефисы, русские двойники, «МУР»", fine)
	fine = true
	for typed in ["", "7H9K-P3W", "7H9K-P3W22", "7H9K-P3WO", "murcopy1:AAAA", "7H9KP3W2".repeat(9)]:
		fine = fine and ShareCodes.read_code(typed) == ""
	ok("не код — не код: коротко, длинно, похожие O и 0, длинный текст", fine)
	ok("код показан двумя группами", ShareCodes.show_code(CODE) == "MUR-7H9K-P3W2")


func _switched_off() -> void:
	_asked.clear()
	ShareCodes.transport = _serve
	_open_window(_patch())
	await _settle()
	ok("службы нет — кнопок кода у отправителя нет", _panel._codes == null and _panel._code_box == null)
	_open_window({})
	_panel._edit.text = "MUR-7H9K-P3W2"
	_panel._text_action()
	await _settle()
	ok("службы нет — код друга просто не читается, запросов нет", _asked.is_empty() and _panel._accept.disabled
			and _panel._note.text == tr("Копию не прочитать."))
	ShareCodes.service_override = "http://example.com"
	ok("чужой адрес без HTTPS не включает коды", not ShareCodes.enabled())
	ShareCodes.service_override = ""
	_close()


func _sender() -> void:
	var work: Dictionary = _patch()
	_asked.clear()
	_open_window(work)
	await _settle()
	ok("открыть «Поделиться» — ещё ничего не отправить", _asked.is_empty() and _panel._code_go.is_visible_in_tree()
			and _panel._code_go.text == tr("Получить код") and not _panel._code_stop.visible and not _panel._code_big.visible)
	_lost()
	_panel._code_go.pressed.emit()
	await _settle()
	var first: Dictionary = _asked[0] if _asked.size() == 1 else {}
	ok("просьба записана в профиль раньше, чем ушла", not first.is_empty() and first["saved"].size() == 1
			and first["saved"][0]["op"] == _header(first, "X-Op") and first["saved"][0]["state"] == "new")
	ok("ушла очищенная копия и два случайных номера", FriendShare.decode(first["body"]) == work
			and _header(first, "X-Op").length() == 32 and _header(first, "X-Key").length() == 32
			and _header(first, "X-Op") != _header(first, "X-Key"))
	ok("ника в запросе нет", not (str(first["headers"]) + FriendShare._key(work) + JSON.stringify(FriendShare.decode(first["body"]))).contains("Ник"))
	ok("нет связи — сказано, что делать, и кнопка снова нажимается", _panel._code_note.text == _panel._trouble("offline")
			and not _panel._code_go.disabled and _panel._code_go.text == tr("Получить код"))
	_say(200, {"state": "wait"})
	_panel._code_go.pressed.emit()
	await _settle()
	ok("повтор после обрыва — с тем же номером, второй работы в очереди нет", _asked.size() == 2
			and _header(_asked[1], "X-Op") == _header(first, "X-Op") and _header(_asked[1], "X-Key") == _header(first, "X-Key"))
	ok("работу смотрит взрослый: кода ещё нет", _panel._code_go.text == tr("Проверить") and not _panel._code_big.visible
			and _panel._code_stop.visible)
	# Закрыл и открыл снова: игра сама узнаёт, готов ли код.
	_say(200, {"state": "ok", "code": "MUR-7H9K-P3W2", "until": 1800000000, "left": 10})
	_open_window(work)
	await _settle()
	ok("открыл работу снова — код уже на экране", _asked[-1]["what"] == "state" and _panel._code_big.visible
			and _panel._code_big.text == "MUR-7H9K-P3W2" and _panel._code_note.text.contains(ShareCodes.day_text(1800000000)))
	ok("«Скопировать код» и «Перестать делиться» видны", _panel._code_go.text == tr("Скопировать код") and _panel._code_stop.visible)
	var asked: int = _asked.size()
	_panel._code_stop.pressed.emit()
	await _settle()
	ok("первое нажатие «Перестать делиться» только переспрашивает", _asked.size() == asked
			and _panel._code_stop.text == tr("Точно перестать?"))
	_say(200, {"state": "stopped"})
	_panel._code_stop.pressed.emit()
	await _settle()
	ok("второе — отзывает код", _asked[-1]["what"] == "stop" and _body(_asked[-1])["key"] == _header(first, "X-Key")
			and not _panel._code_big.visible and _panel._code_go.text == tr("Получить код"))
	_say(200, {"state": "wait"})
	_panel._code_go.pressed.emit()
	await _settle()
	ok("новый код после отзыва — новая просьба", _asked[-1]["what"] == "share" and _header(_asked[-1], "X-Op") != _header(first, "X-Op")
			and ShareCodes._records(_profile).size() == 1)
	var other: Dictionary = _patch(3)
	_open_window(other)
	ok("у другой работы своя просьба", _panel._record.is_empty())
	var cfg := ConfigFile.new()
	ok("ник в профиле цел", Profile.fetch(cfg, _profile) == OK and cfg.get_value("profile", "nick") == "НикНеУходит")


func _sender_answers() -> void:
	var works: Array = [[200, {"state": "no"}, "no"], [200, {"state": "late"}, "late"], [404, {"error": "gone"}, "gone"],
			[200, {"state": "ok", "code": "MUR-7H9K-P3W2", "until": 1800000000, "left": 0}, "gone"]]
	for i in works.size():
		var work: Dictionary = _patch(20 + i)
		_open_window(work)
		_say(200, {"state": "wait"})
		_panel._code_go.pressed.emit()
		await _settle()
		_say(works[i][0], works[i][1])
		_panel._code_go.pressed.emit()
		await _settle()
		var state: String = works[i][2]
		ok("ответ службы «%s» %d понятен и запомнен" % [state, i], ShareCodes.record_of(work, _profile).get("state") == state
				and _panel._code_note.text != "" and not _panel._code_big.visible and not _panel._code_stop.visible
				and _panel._code_go.visible == (state != "no"), _panel._code_note.text)
	_open_window(_patch(30))
	for trouble in [[429, "slow"], [503, "busy"], [500, "offline"], [400, "bad"]]:
		_say(trouble[0], {"error": trouble[1]})
		_panel._code_go.pressed.emit()
		await _settle()
		ok("отказ %d назван словами" % trouble[0], _panel._code_note.text == _panel._trouble(trouble[1]) and not _panel._code_go.disabled)
	_say(200, {"state": "ok", "code": "не код"})
	_panel._code_go.pressed.emit()
	await _settle()
	ok("испорченный ответ кодом не становится", not _panel._code_big.visible
			and ShareCodes.record_of(_patch(30), _profile).get("state") == "new")
	for i in ShareCodes.KEPT + 3:
		ShareCodes._remember({"digest": "d%d" % i, "op": "", "key": "", "state": "wait", "code": "", "until": 0}, _profile)
	ok("профиль помнит не больше %d просьб" % ShareCodes.KEPT, ShareCodes._records(_profile).size() == ShareCodes.KEPT)


func _seen(work: Dictionary) -> Dictionary:
	return {"kind": work["kind"], "until": 1800000000,
			"picture": Marshalls.raw_to_base64(FriendSharePanel.preview_image(work).save_png_to_buffer())}


func _receiver() -> void:
	var work: Dictionary = _patch()
	var before: PackedByteArray = FileAccess.get_file_as_bytes(_profile)
	_asked.clear()
	_answers.clear()
	_open_window({})
	_panel._edit.text = "мур 7н9к р3w2"
	_panel._edit.text_changed.emit(_panel._edit.text)
	ok("набрать код — ещё ничего не спросить", _asked.is_empty() and _panel._accept.disabled)
	_say(200, _seen(work))
	_panel._edit.text_submitted.emit(_panel._edit.text)
	await _settle()
	ok("«Посмотреть» показывает вид и картинку, самой копии ещё нет", _asked.size() == 1 and _body(_asked[0]) == {"code": CODE}
			and _panel._picture.visible and not _panel._accept.disabled and _panel._payload.is_empty()
			and _panel._note.text.begins_with(FriendShare.shown_kind(FriendShare.PATCH)))
	ok("просмотр ничего не пишет в профиль", FileAccess.get_file_as_bytes(_profile) == before)
	ok("«Пожаловаться» рядом", _panel._report.is_visible_in_tree() and not _panel._code_go.visible)
	_lost()
	_panel._accept.pressed.emit()
	await _settle()
	ok("обрыв на «Взять копию»: ничего не записано, можно нажать ещё раз", FriendShare.drafts(_profile).is_empty()
			and not _panel._accept.disabled and _panel._note.text == _panel._trouble("offline"))
	_say(200, FriendShare.encode(work))
	_panel._accept.pressed.emit()
	await _settle()
	ok("повтор — с тем же номером: вторая выдача не тратится", _body(_asked[-1])["op"] == _body(_asked[-2])["op"])
	ok("копия принята один раз", FriendShare.drafts(_profile).size() == 1 and _panel._accept.disabled
			and _panel._note.text.begins_with(tr("Копия принята: %s") % ""))


func _receiver_troubles() -> void:
	_answers.clear()
	for trouble in [[404, "gone"], [429, "slow"], [0, "offline"]]:
		_open_window({})
		_panel._edit.text = CODE
		_say(trouble[0], {"error": trouble[1]})
		_panel._preview.pressed.emit()
		await _settle()
		ok("код друга, отказ «%s» назван словами" % trouble[1], _panel._note.text == _panel._trouble(trouble[1])
				and _panel._accept.disabled and not _panel._preview.disabled)
	for bad in [{"kind": "nick", "picture": ""}, {"kind": "patch", "picture": "AAAA"}, {"kind": "map"}]:
		_say(200, bad)
		_panel._preview.pressed.emit()
		await _settle()
		ok("чужая картинка не открывается: %s" % str(bad), _panel._accept.disabled and not _panel._picture.visible)
	var huge: PackedByteArray = FriendSharePanel.preview_image(_patch()).save_png_to_buffer()
	huge[17] = 0xFF
	_say(200, {"kind": "patch", "picture": Marshalls.raw_to_base64(huge), "until": 0})
	_panel._preview.pressed.emit()
	await _settle()
	ok("огромная картинка отвергнута по заголовку", _panel._accept.disabled)
	# Пока шёл запрос, ребёнок набрал другое: старый ответ не показываем.
	_say(200, _seen(_patch()))
	_during = func() -> void: _panel._edit.text = "MUR-CCCC-CCCC"
	_panel._preview.pressed.emit()
	await _settle()
	_during = Callable()
	ok("ответ на прежний код не появляется под новым", _panel._accept.disabled and not _panel._picture.visible)
	# Пришло не то, что показали.
	_panel._edit.text = CODE
	_say(200, _seen(_patch()))
	_panel._preview.pressed.emit()
	await _settle()
	var drafts: int = FriendShare.drafts(_profile).size()
	_say(200, FriendShare.encode(_samples()[FriendShare.SCHEME]))
	_panel._accept.pressed.emit()
	await _settle()
	ok("показали нашивку, прислали схему — не берём", FriendShare.drafts(_profile).size() == drafts
			and Profile.read_schemes(_profile).is_empty() and _panel._note.text == _panel._trouble("bad"))
	_say(200, {"state": "held"})
	_panel._report.pressed.emit()
	await _settle()
	ok("жалоба ушла, копию больше не взять", _asked[-1]["what"] == "report" and _panel._accept.disabled
			and not _panel._report.is_visible_in_tree())
	_panel._edit.text = FriendShare.to_text(_patch(5))
	var asked: int = _asked.size()
	_panel._preview.pressed.emit()
	await _settle()
	ok("длинный текст друга читается без сети, как раньше", _asked.size() == asked and not _panel._accept.disabled)


## Самое высокое окно — у друга с картинкой и у отправителя с кодом; самое тесное — телефон.
func _narrow_screen() -> void:
	for room in [Vector2.ZERO, Vector2(720, 330)]:
		_open_window({}, room)
		_panel._edit.text = CODE
		_say(200, _seen(_samples()[FriendShare.MAP]))
		_panel._preview.pressed.emit()
		await _settle()
		ok("у друга всё на экране %s" % room, _inside([_panel._edit, _panel._preview, _panel._picture, _panel._report,
				_panel._accept, _panel._back]))
		ShareCodes._remember({"digest": FriendShare._key(_patch()), "op": "0", "key": "0", "state": "wait", "code": "", "until": 0}, _profile)
		_say(200, {"state": "ok", "code": "MUR-7H9K-P3W2", "until": 1800000000, "left": 10})
		_open_window(_patch(), room)
		await _settle()
		ok("у отправителя всё на экране %s" % room, _inside([_panel._picture, _panel._preview, _panel._code_big, _panel._code_go,
				_panel._code_stop, _panel._back]))
	_close()


## Два окна разом (старое доживает кадр) не отбирают друг у друга фокус геймпада без конца.
func _two_windows() -> void:
	var nav: bool = GamePad.nav
	GamePad.nav = true
	_open_window(_patch())
	var old: CanvasLayer = _layer
	_layer = null
	_open_window(_patch(3))
	var older: FriendSharePanel = old.get_child(0)
	var turns: Array = [0]
	var count: Callable = func(_c: Control) -> void: turns[0] += 1
	get_viewport().gui_focus_changed.connect(count)
	_panel._back.grab_focus()
	get_viewport().gui_focus_changed.disconnect(count)
	ok("два окна обмена не спорят за фокус без конца", older.is_visible_in_tree() and turns[0] <= 3, str(turns[0]))
	GamePad.nav = nav
	old.queue_free()
	_close()
	await _settle()


func _inside(controls: Array) -> bool:
	var room: Rect2 = Rect2(Vector2.ZERO, _panel.size).grow(1.0)
	for c in controls:
		var xf: Transform2D = c.get_global_transform_with_canvas()
		var r := Rect2(xf.origin, c.size * xf.get_scale())
		if not c.is_visible_in_tree() or r.size.y <= 1.0 or not room.encloses(r):
			print("  за краем: %s %s, место %s" % [c, r, room])
			return false
	return true


# ------------------------------------------------------------------ С НАСТОЯЩЕЙ СЛУЖБОЙ

## --share-url=http://127.0.0.1:8787: все три вида через сеть; одобряет человек (или скрипт) рядом.
func _live_service() -> void:
	var samples: Dictionary = _samples()
	# Кадр с загрузкой мира длится десятки секунд, и срок запроса, начатого в нём, вышел бы сразу.
	await _settle()
	for kind in samples:
		_open_window(samples[kind])
		_panel._code_go.pressed.emit()
		var approved: bool = await _until(func() -> bool:
			if _panel._record.get("state") == "wait" and not _panel._asking:
				_panel._code_go.pressed.emit()
			return _panel._record.get("state") == "ok")
		ok("%s: код получен" % kind, approved, _panel._code_note.text)
		if not approved:
			continue
		var code: String = _panel._code_big.text
		_open_window({})
		_panel._edit.text = code
		_panel._preview.pressed.emit()
		var shown: bool = await _until(func() -> bool: return not _panel._accept.disabled)
		ok("%s: друг видит ту же картинку, что и отправитель" % kind, shown
				and _digest(_rgb(_panel._picture.texture.get_image())) == _digest(FriendSharePanel.preview_image(samples[kind])))
		var got: Dictionary = await _panel._codes.take(ShareCodes.read_code(code), kind, ShareCodes._token())
		ok("%s: дошла без потерь" % kind, got == samples[kind])
		_open_window(samples[kind])
		await _until(func() -> bool: return not _panel._asking)
		_panel._code_stop.pressed.emit()
		_panel._code_stop.pressed.emit()
		await _until(func() -> bool: return _panel._record.get("state") == "stopped")
		var gone: Dictionary = await _panel._codes.look_at(ShareCodes.read_code(code))
		ok("%s: после отзыва код не действует" % kind, gone.get("error") == "gone")
	_close()


static func _rgb(image: Image) -> Image:
	image.convert(Image.FORMAT_RGB8)
	return image


## Часы стены: сеть живёт по ним, а не по игровому времени.
func _until(done: Callable) -> bool:
	for i in 60:
		if done.call():
			return true
		await get_tree().create_timer(0.5, true, false, true).timeout
	return false
