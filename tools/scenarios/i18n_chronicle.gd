extends ScenarioBase
## Язык игры, Л2м (docs/adr/0013-localization.md): хроника мира и канатка по-английски.
##  * хроника мира (Chronicle.head, sentences): «Дни 5–7 · в гостях: …», рейсы сюда и отсюда,
##    дела соседа, новая постройка, придуманные постройки, помощь блоками, рекорды, налёты,
##    сигнал, ответ на стук, сложенное письмо и имя рощи — по-английски, без кириллицы (имена и миры
##    в записи — латиницей);
##  * канатка: причины, почему канат не натянуть и гондолу не повесить, — ключи, их переводит
##    сток героя; рекорд курорта приходит герою строкой для получателя (Tr.pack);
##  * фразы соседа по умолчанию (KeeperRules.fill) — на языке игрока, с ником или без;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"

var _notes: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("по-русски — прежние строки: «%s»" % ru.get("хроника/заголовок"),
			String(ru.get("хроника/заголовок", "")) == "Дни 5–7 · в гостях: Kira, Tim"
			and String(ru.get("хроника/одна смена", "")) == "День 4 · играли: Kira"
			and String(ru.get("канатка/рекорд", "")) == "Рекорд курорта: прыжок 9 м!"
			and String(ru.get("сосед/привет", "")) == "Привет, Kira! Я тут живу.", str(ru))
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	var bad: PackedStringArray = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			bad.append("%s: «%s»" % [key, line])
	ok("по-английски все %d строк — без кириллицы и не русские" % en.size(), bad.is_empty() and en.size() >= 9,
			" | ".join(bad.slice(0, 6)))
	ok("хроника по-английски: «%s»" % en.get("хроника/заголовок"),
			String(en.get("хроника/заголовок", "")) == "Days 5–7 · visiting: Kira, Tim"
			and String(en.get("хроника/одна смена", "")) == "Day 4 · played: Kira"
			and String(en.get("хроника/фразы", "")).contains("Flight from the world “Meadow”: Kira")
			and String(en.get("хроника/фразы", "")).contains("Jump record: 12 m — Tim")
			and String(en.get("хроника/фразы", "")).contains("“Mi-mi”")
			and String(en.get("хроника/фразы", "")).contains("A seed was planted in the new world — Kira"), String(en.get("хроника/фразы", "")))
	ok("канатка по-английски: «%s», «%s»" % [en.get("канатка/две опоры"), en.get("канатка/рекорд")],
			String(en.get("канатка/две опоры", "")) == "A cable is stretched between two pylons"
			and String(en.get("канатка/рекорд", "")) == "Resort record: a 9 m jump!")
	ok("сосед по-английски: «%s», «%s»" % [en.get("сосед/привет"), en.get("сосед/без ника")],
			String(en.get("сосед/привет", "")) == "Hi, Kira! I live here."
			and String(en.get("сосед/без ника", "")) == "Look, what a patch I've sewn!")
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, str(back))
	Game.notification.disconnect(_on_note)
	finish()


func _lines() -> Dictionary:
	var out: Dictionary = {}
	var rec: Dictionary = {"a": 5, "b": 7, "who": ["Kira", "Tim"], "n": {"fix": 4, "dig": 2},
			"ev": [["in", "Kira", "Meadow", 0], ["lib", "Tower", "", 0], ["own", "", "", 2], ["gift", "Tim", "", 6],
			["jump", "Tim", "", 12], ["speed", "Kira", "", 40], ["raid", "", "", 2], ["hit", "", "", 1],
			["signal", "", "", 3], ["knock", "Tim", "", 1], ["letter", "", SevenLetters.TITLES[0], 1],
			["grove", "", "", Beams.B * 10 + 2], ["seed", "Kira", "", 1], ["out", "Tim", "Glade", 0]]}
	out["хроника/заголовок"] = Chronicle.head(rec, true)
	out["хроника/одна смена"] = Chronicle.head({"a": 4, "b": 4, "who": ["Kira"]}, false)
	out["хроника/фразы"] = Chronicle.body(rec, "Murzik")
	var cw = World.cableway
	out["канатка/две опоры"] = Tr.shown(cw.can_link(Vector2i(1, 1), Vector2i(1, 1)))
	out["канатка/гондола"] = Tr.shown(cw.add_cabin(Vector2i(-5, -5)))
	# Рекорд курорта: прыжок дальше прежнего — строка герою.
	var was_jump: Array = (cw.rec_jump as Array).duplicate()
	var was_last: Array = (cw.rec_last as Array).duplicate()
	var was_log: Array = Chronicle.list.duplicate(true)
	cw.rec_jump = [0.0, ""]
	_notes.clear()
	cw.note_jump(player, 9.0, false)
	out["канатка/рекорд"] = _notes[_notes.size() - 1] if not _notes.is_empty() else ""
	cw.rec_jump = was_jump
	cw.rec_last = was_last
	Chronicle.list = was_log
	out["хроника/дела соседа"] = String(Chronicle.sentences(rec, "")[1])
	# Фразы соседа по умолчанию (KeeperRules.fill): на языке игрока, с ником на месте «{nick}».
	out["сосед/привет"] = KeeperRules.fill(String(KeeperRules.DEFAULT_PHRASES["hello"][0]), "Kira")
	out["сосед/без ника"] = KeeperRules.fill(String(KeeperRules.DEFAULT_PHRASES["patch"][0]), "")
	return out


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)
