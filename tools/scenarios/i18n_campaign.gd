extends "res://tools/scenarios/campaign_common.gd"
## Язык игры, этап Л1г (docs/adr/0013-localization.md): кампания «Первый рейс Мурграда»
## по-английски.
##  * таблицы глав — русские ключи: по-русски станции, этапы, «что стало» и кнопки прежние, и в
##    конце, снова по-русски, — те же;
##  * по-английски у каждой станции пяти глав надпись, текст, «что стало» и кнопка, у каждого этапа
##    название и строка, у маршрутов надпись и подсказка, у подсказок станций — текст без кириллицы;
##  * пульты: надписи кнопок, строка пульта во всех состояниях и ответы на неверный ход — без
##    кириллицы, кнопка влезает в столбец окна станции;
##  * первая глава по-английски от начала до конца: окно станции, путевой журнал, карточка этапа и
##    подсказка в HUD, реплика Бабушки, плашка тени, экран итога — без кириллицы;
##  * телефон: слово клавиатуры в английской подсказке меняется на кнопку телефона так же, как в
##    русской (держи W, Tab, Q, правая кнопка мыши).

const EN: String = "en"
const Tool = preload("res://scripts/campaign/flight_instrument.gd")
const Book = preload("res://scripts/campaign/flight_script.gd")
const Flight = preload("res://scripts/campaign/first_flight.gd")
## Все виды пультов глав (FirstFlight.mechanism): по ним — кнопки, строка пульта и ответы.
const KINDS: Array = ["beam", "beam_short", "beam_return", "scope", "signal", "observe", "probe", "guard",
		"glass", "crew", "fault", "order", "kit", "trial", "shutter", "card", "load", "sled", "cat", "read",
		"bearing", "trail", "align", "stow", "deck", "deck_far", "gallery", "gallery_far"]
## Ширина столбца кнопок окна станции на ПК: окно 590 px, два столбца (FlightDesk.PANEL_W).
const BUTTON_ROOM: float = 270.0

var m
var _font: Font = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	await runner.get_tree().process_frame
	_font = ThemeDB.fallback_font
	var ru: Dictionary = _snapshot()
	ok("по-русски таблицы глав прежние: станция, этап, «что стало», кнопка",
			String(Book.chapter(1).spots[0].label) == "Поговори с Бабушкой Мурлыкой"
			and String(Book.AFTER["card"]).begins_with("На открытке") and String(Book.BUTTON["vine"]) == "Снять сумку"
			and tr(String(Book.chapter(1).spots[0].label)) == "Поговори с Бабушкой Мурлыкой")
	Tr.set_language(EN, false)
	_tables()
	_instruments()
	_scope_hints()
	await _chapter_one()
	_touch()
	Tr.set_language(Tr.SOURCE, false)
	ok("снова по-русски — тексты глав те же, что в начале", _snapshot() == ru)
	finish()


## Строки глав для сверки «по-русски — как было»: всё, что видит игрок, как его покажут.
func _snapshot() -> Dictionary:
	var out: Dictionary = {}
	for n in range(1, 6):
		var book: Dictionary = Book.chapter(n)
		for spot in book.spots:
			out["%d:%s" % [n, spot.key]] = [tr(String(spot.label)), tr(String(spot.text)), tr(String(spot.after))]
		for ep in book.episodes:
			out["%d:%s" % [n, ep.title]] = tr(String(ep.line))
	return out


## Строка по-английски: перевод есть (не русская), кириллицы нет.
func _english(what: String, ru: String) -> String:
	if ru == "":
		return ""
	var shown: String = tr(ru)
	if shown == ru or has_cyrillic(shown):
		_bad.append("%s: «%s» → «%s»" % [what, ru, shown])
	return shown


# ------------------------------------------------------------------ ТАБЛИЦЫ ГЛАВ

func _tables() -> void:
	_bad = PackedStringArray()
	var count: int = 0
	for n in range(1, 6):
		var book: Dictionary = Book.chapter(n)
		for field in ["title", "brief", "teaches", "outro"]:
			_english("глава %d, %s" % [n, field], String(book[field]))
			count += 1
		for spot in book.spots:
			for field in ["label", "text", "after", "button"]:
				_english("глава %d, станция %s, %s" % [n, spot.key, field], String(spot[field]))
				count += 1
		for ep in book.episodes:
			_english("глава %d, этап «%s»" % [n, ep.title], String(ep.title))
			_english("глава %d, строка этапа" % n, String(ep.line))
			count += 2
	for route in Book.ROUTES:
		for line in Book.ROUTES[route]:
			_english("маршрут %s" % route, String(line))
			count += 1
	for key in Flight.INSTRUCTION:
		_english("подсказка станции %s" % key, String(Flight.INSTRUCTION[key]))
		count += 1
	for name in Flight.ARC_NAME:
		_english("дуга", String(name))
	for color in Flight.FLAME:
		for step in Flight.FLAME[color]:
			_english("горелка", String(step))
	_english("подсказка у зеркал", Flight.RADIO_TURN)
	ok("по-английски тексты пяти глав (%d) — станции, этапы, маршруты, подсказки — переведены, кириллицы нет" % count,
			_bad.is_empty() and count > 250, "%d: %s" % [_bad.size(), " | ".join(_bad.slice(0, 5))])


# ------------------------------------------------------------------ ПУЛЬТЫ

func _instruments() -> void:
	_bad = PackedStringArray()
	var wide: PackedStringArray = PackedStringArray()
	var size: int = 16
	for kind in KINDS:
		for label in Tool.options(kind):
			var shown: String = _english("кнопка «%s»" % kind, String(label))
			if _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > BUTTON_ROOM:
				wide.append(shown)
	ok("надписи кнопок пультов (%d видов) по-английски и влезают в столбец окна станции" % KINDS.size(),
			_bad.is_empty() and wide.is_empty(), " | ".join((_bad + wide).slice(0, 5)))
	# Строка пульта во всех состояниях — собирает само устройство на языке игрока.
	_bad = PackedStringArray()
	var states: Array = [
		["beam", {}], ["signal", {"tape": ""}], ["signal", {"tape": "ssl"}], ["probe", {"n": 0}], ["probe", {"n": 7}],
		["guard", {"n": 0}], ["guard", {"n": 7}], ["kit", {"n": 0}], ["kit", {"n": 1}], ["kit", {"n": 2}],
		["card", {"n": 0}], ["card", {"n": 1}], ["scope", {"world": 1, "zoom": 2}], ["scope", {"world": 2, "zoom": 0}],
		["bearing", {"flags": 0}], ["bearing", {"flags": 1}], ["bearing", {"flags": 3}], ["stow", {}],
		["deck", {}], ["gallery", {}]]
	for pair in states:
		var shown: String = Tool.readout(String(pair[0]), (pair[1] as Dictionary).duplicate())
		if shown == "" or has_cyrillic(shown):
			_bad.append("%s: «%s»" % [pair[0], shown])
	ok("строка пульта в %d состояниях — по-английски" % states.size(), _bad.is_empty(), " | ".join(_bad.slice(0, 4)))
	# Ответы на неверный ход: хост кладёт в v.note русский ключ (или собирает на своём языке).
	_bad = PackedStringArray()
	var wrong: Array = [["beam", {}, 4], ["signal", {"tape": "s"}, 3], ["probe", {"n": 0}, 1], ["guard", {"n": 0}, 2],
		["kit", {"n": 0}, 2], ["card", {"n": 0}, 1], ["glass", {}, 0], ["crew", {}, 1], ["fault", {}, 0], ["order", {}, 0],
		["scope", {"zoom": 0}, 6], ["scope", {"zoom": 2, "p": Vector2i(-3, 1)}, 6], ["scope", {"zoom": 2, "p": Vector2i(2, -2)}, 6],
		["scope", {"zoom": 2, "p": Vector2i(0, 0)}, 6], ["bearing", {}, 4], ["deck", {}, 3], ["gallery", {}, 3]]
	var notes: int = 0
	for row in wrong:
		var v: Dictionary = (row[1] as Dictionary).duplicate()
		Tool.operate(String(row[0]), v, int(row[2]))
		var note: String = String(v.get("note", ""))
		if note == "":
			continue
		notes += 1
		var shown: String = tr(note)
		if has_cyrillic(shown):
			_bad.append("%s: «%s»" % [row[0], shown])
	# Флажок на карте: ответ собран из частей — на языке хоста.
	var flag: Dictionary = {"p": Vector2i(1, 1), "boxes": [], "flags": 0}
	Tool.operate("bearing", flag, 4)
	if has_cyrillic(String(flag.get("note", ""))) or String(flag.get("note", "")) == "":
		_bad.append("флажок: «%s»" % flag.get("note", ""))
	ok("ответы пультов на неверный ход (%d) — по-английски, ответ с флажка собран по-английски" % notes,
			_bad.is_empty() and notes >= 14, " | ".join(_bad.slice(0, 4)))


## Подсказка не отправляет котика от телескопа: масштаб меняет его кнопка.
func _scope_hints() -> void:
	var zoom_button: String = tr(String(Tool.options("scope")[5]))
	var distant: Dictionary = {"zoom": 0}
	Tool.operate("scope", distant, 6)
	var close_hint: String = tr(String(distant.get("note", "")))
	ok("телескоп: советует увеличить масштаб той же кнопкой, что на пульте",
			close_hint.contains("“%s”" % zoom_button) and close_hint.contains("closest view"), close_hint)
	var missed: Dictionary = {"zoom": 2, "p": Vector2i.ZERO}
	Tool.operate("scope", missed, 6)
	var wide_hint: String = tr(String(missed.get("note", "")))
	Tool.operate("scope", missed, 5)
	ok("телескоп: если цель не в кружке, предлагает отдалить её названной кнопкой",
			wide_hint.contains("“%s”" % zoom_button) and wide_hint.contains("zoom out") and int(missed.zoom) == 0,
			wide_hint)


# ------------------------------------------------------------------ ПЕРВАЯ ГЛАВА

func _tap(key: String, buttons: String = "0") -> void:
	player.global_position = m.action_point(key)
	m.open_station(key)
	for digit in buttons:
		m.operate(player, key, int(digit), m.station_version(key), m.stage)
	m.close_station()


func _path(key: String) -> void:
	var kind: String = m.mechanism(key)
	if Tool.Crossing.handles(kind):
		var solution: String = {"deck": "03", "deck_far": "0001123", "gallery": "1121123", "gallery_far": "2112111123"}[kind]
		_tap(key, solution)
		return
	for mask in 16:
		if Tool.trace(kind, mask).back() == Tool.outlet(kind):
			var buttons: String = ""
			for bit in 4:
				if mask & (1 << bit):
					buttons += str(bit)
			_tap(key, buttons + "4")
			return


## Всё, что окно станции сейчас показывает: заголовок, текст, строка пульта, кнопки.
func _desk_text() -> String:
	var parts: PackedStringArray = PackedStringArray([m.desk.heading.text, m.desk.body.text, m.desk.status.text])
	for child in m.desk.choices.get_children():
		if child is Button:
			parts.append((child as Button).text)
	return " | ".join(parts)


func _last_note() -> String:
	var notes: Array = UI.hud.notes
	return String(notes[notes.size() - 1]["text"]) if not notes.is_empty() else ""


func _notes_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for note in UI.hud.notes:
		parts.append(String(note["text"]))
	return " | ".join(parts)


## Как start_chapter, но язык включается после сброса мира: сброс возвращает сценариям русский
## (ScenarioRunner._reset_world), а глава говорит первую строку уже при запуске.
func _start_english(id: String) -> Mission:
	end_chapter()
	if _seed0 == 0:
		_seed0 = int(scene.get("seed_value"))
	scene.set("seed_value", Campaign.SEED)
	World.yard_skip = true
	runner._reset_world()
	Tr.set_language(EN, false)
	# Оповещения сброса мира (стартовый набор открывает рецепты) сказаны ещё по-русски.
	UI.hud.notes.clear()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.invuln = 1.0e9
	mission = Campaign.start(scene, id)
	if mission != null:
		mission.give_kit(player)
	return mission


func _chapter_one() -> void:
	m = _start_english("postcard")
	m.evaluate()
	UI.hud._compute_tracker()
	var card: String = UI.hud.card_text
	var title: String = UI.hud.tracker_title
	var help: String = UI.hud._mission_help()
	ok("глава по-английски: «Chapter 1. A Light on the Tablecloth», строка этапа, карточка и подсказка — английские",
			_notes_text().contains("Chapter 1. A Light on the Tablecloth") and not has_cyrillic(_notes_text())
			and title == "The White Light" and card == "Talk to Granny Purr" and help != "" and not has_cyrillic(help),
			"%s | %s | %s | %s" % [_notes_text(), title, card, help])
	# Окно станции: разговор с Бабушкой.
	player.global_position = m.action_point("table")
	m.open_station("table")
	var desk: String = _desk_text()
	ok("окно станции по-английски: заголовок, реплика Бабушки, кнопка «Got it!»", not has_cyrillic(desk)
			and desk.begins_with("Talk to Granny Purr") and desk.contains("Got it!"), desk)
	m.close_station()
	_tap("table")
	UI.toggle_journal()
	var log: String = _desk_text()
	ok("путевой журнал по-английски: «Travel log · …», «Now — …», записи о сделанном", log.begins_with("Travel log · A Light on the Tablecloth")
			and m.desk.body.text.begins_with("Now — Close the forge shutter") and not has_cyrillic(log), log)
	m.close_station()
	_tap("shutter")
	ok("«что стало» после ставни — реплика по-английски", _last_note().begins_with("The orange light went out"), _last_note())
	# Неверный ход: строка пульта и ответ в окне.
	player.global_position = m.action_point("puddle")
	m.open_station("puddle")
	var record_button: String = (m.desk.choices.get_child(3) as Button).text
	ok("в луже копируют вспышки кнопками, а не рисуют; подсказка называет кнопку записи",
			m.desk.heading.text.begins_with("Copy the flashes")
			and m.desk.body.text.contains("“Short”") and m.desk.body.text.contains("“Long”")
			and m.desk.body.text.contains("“%s”" % record_button), _desk_text())
	m.operate(player, "puddle", 1, m.station_version("puddle"), m.stage)
	m.operate(player, "puddle", 1, m.station_version("puddle"), m.stage)
	m.operate(player, "puddle", 1, m.station_version("puddle"), m.stage)
	m.operate(player, "puddle", 3, m.station_version("puddle"), m.stage)
	var wrong: String = _desk_text()
	ok("неверный ритм в луже — ответ пульта в окне по-английски", wrong.contains("Wrong pattern") and not has_cyrillic(wrong), wrong)
	m.close_station()
	_tap("puddle", "0013")
	UI.hud._compute_tracker()
	ok("карточка с выбором: «Find the light: tower or creek»", UI.hud.card_text.contains("tower") and UI.hud.card_text.contains("creek"),
			UI.hud.card_text)
	_tap("creek", "00001001001114222332200433111333314")
	_path("loft")
	_tap("card", "01")
	# Плашка тени: заголовок и строка — ключи, переводит HUD.
	m.announce("Пробная тень", "Тень идёт слева! Свет её гонит. Удар лапой — тоже.")
	var banner: String = "%s | %s" % [tr(String(m.banner)), tr(String(m.banner_sub))]
	ok("плашка тени и её реплика — по-английски", not has_cyrillic(banner) and banner.begins_with("Test shadow")
			and not has_cyrillic(_last_note()), banner)
	m.banner_until = -1.0
	_tap("scope", "4333322556")
	ok("первая глава пройдена по-английски", m.result == Mission.Result.WON, str(m.found))
	await runner.get_tree().process_frame
	var es = scene.get("end_screen")
	var screen: String = "%s | %s | %s" % [tr(String(es.title)), es.subtitle, es.epilogue]
	ok("экран итога главы по-английски: «CHAPTER 1 COMPLETE», название главы, итог",
			es.visible and screen.begins_with("CHAPTER 1 COMPLETE") and screen.contains("Chapter 1 “A Light on the Tablecloth”")
			and not has_cyrillic(screen), screen)
	end_chapter()


# ------------------------------------------------------------------ ТЕЛЕФОН

## Слова клавиатуры в английской подсказке на телефоне меняются так же, как в русской: каждая
## русская пара, которая встречается в строке главы, встречается и в переводе этой строки.
func _touch() -> void:
	var keys: PackedStringArray = PackedStringArray()
	for key in Flight.INSTRUCTION:
		keys.append(String(Flight.INSTRUCTION[key]))
	for route in Book.ROUTES:
		keys.append(String(Book.ROUTES[route][1]))
	keys.append(Flight.RADIO_TURN)
	keys.append("Тень рядом! Щёлкай по ней — бей лапой. Импульс (Q) её оглушит.")
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	_bad = PackedStringArray()
	var swapped: int = 0
	for ru in keys:
		var en: String = tr(ru)
		for pair in HUD.TOUCH_NOTE_WORDS:
			if not ru.contains(String(pair[0])):
				continue
			swapped += 1
			var shown: String = HUD.device_words(en)
			var from: String = tr(String(pair[0]))
			if not en.contains(from) or shown.contains(from) or (String(pair[1]) != "" and not shown.contains(tr(String(pair[1])))):
				_bad.append("«%s» → «%s»" % [en, shown])
	UI.touch_on = touch0
	ok("телефон: в английских подсказках главы слова клавиатуры (%d) заменены кнопками, как в русских" % swapped,
			_bad.is_empty() and swapped >= 5, " | ".join(_bad.slice(0, 4)))
