extends ScenarioBase
## Язык игры, этап Л3б (docs/adr/0013-localization.md; задача #1133): строку с подстановкой
## переводит тот, кто её показывает.
##  * Tr.pack: шаблон и подстановки едут вместе, Tr.shown переводит их у получателя — число,
##    строка как есть (ник, название мира), слово каталога (Tr.word), слово по числу
##    (Tr.plural), вложенная строка; подстановки списком и по именам;
##  * сток: уведомление героя (Player._notify), общая строка (NetCoop.team_notify) и событие
##    NOTIFY, пришедшее по сети (кодек несёт упакованную строку как есть), — на языке игрока;
##  * «… прилетел из мира …» (Links) и строки героя (player.gd: шаблон, слово со строчной буквы,
##    список через запятую) — упакованной строкой;
##  * отказ хоста при входе: «версии разные…» хост шлёт по-прежнему русской строкой (её понимает
##    и старая игра), получатель переводит её с теми же числами (Net.reason_shown), а
##    MainMenu.version_hint всё так же знает, кому обновляться; причина «недопустимый ник» —
##    упакованной строкой: до ника доходит только та же версия игры;
##  * кривая упаковка (не JSON, не те подстановки, лишняя вложенность) игру не роняет;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const WORLD: String = "Meadow"

var _notes: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("по-русски — прежние строки: «%s», «%s»" % [ru.get("ник/коротко"), ru.get("отказ/протокол")],
			String(ru.get("ник/коротко", "")) == "короче 2 символов"
			and String(ru.get("число", "")) == "длиннее 16 символов"
			and String(ru.get("отказ/протокол", "")) == "версии разные: протокол хоста %d, у вас %d" % [Net.PROTO, Net.PROTO + 1]
			and String(ru.get("отказ/ник", "")) == "недопустимый ник: недопустимый символ «!»"
			and String(ru.get("прилёт", "")) == "Котик прилетел из мира «%s»!" % WORLD
			and String(ru.get("по числу", "")) == "И ещё 3 дела ждут."
			and String(ru.get("слово/строчное", "")) == "Котячья удача! Ещё уголь"
			and String(ru.get("список", "")) == "Ням! Яблоко: +20 здоровья, −10 усталости"
			and String(ru.get("герой/прокат", "")) == "Срок проката вышел: прокат забрал санки", str(ru))
	_robust()
	_reasons_raw()
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	finish()


## Строки этапа на текущем языке. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	out["ник/коротко"] = Net.nick_error("a")
	out["число"] = Tr.shown(Tr.pack("длиннее %d символов", [Net.NICK_MAX]))
	out["строка"] = Tr.shown(Tr.pack("недопустимый символ «%s»", ["@"]))
	out["вложенная"] = Tr.shown(Tr.pack("недопустимый ник: %s", [Tr.pack("короче %d символов", [2])]))
	out["по числу"] = Tr.shown(Tr.pack("И ещё {n} {deeds}.", {"n": 3, "deeds": Tr.plural(3, ["дело ждёт", "дела ждут", "дел ждут"])}))
	out["слово"] = Tr.shown(Tr.word("Котик"))
	out["слово/строчное"] = Tr.shown(Tr.pack("Котячья удача! Ещё %s", [Tr.word("Уголь", true)]))
	out["список"] = Tr.shown(Tr.pack("Ням! %s: %s", [Tr.word("Яблоко"),
			Tr.join([Tr.pack("+%d здоровья", [20]), Tr.pack("−%d усталости", [10])])]))
	# Строка героя из player.gd: прокат забрал снаряжение — шаблон передан функции (_rent_return).
	_notes.clear()
	player._rent_return(IDs.I.SLED, "Срок проката вышел: прокат забрал %s")
	out["герой/прокат"] = _last_note()
	# Сток: свой герой, вся команда и событие NOTIFY, пришедшее от хоста.
	var arrived: String = Tr.pack("{who} прилетел из мира «{world}»!", {"who": Tr.word("Котик"), "world": WORLD})
	_notes.clear()
	player._notify(arrived)
	out["прилёт"] = _last_note()
	_notes.clear()
	NetCoop.team_notify(Tr.pack("{who} прилетел из мира «{world}»!", {"who": "Murzik", "world": WORLD}), Color.WHITE)
	out["прилёт/ник"] = _last_note()
	_notes.clear()
	UI.net_event(1, NetCodec.encode_notify(Vector2.ZERO, Tr.pack("короче %d символов", [3]), Color.WHITE))
	out["сеть"] = _last_note()
	out["сеть/журнал"] = String(UI.net_events[UI.net_events.size() - 1].get("text", "")) if not UI.net_events.is_empty() else ""
	# Отказы хоста при входе — как их покажет меню получателя.
	var hs: Dictionary = {"proto": Net.PROTO, "build": "0.5.0", "open": true, "free_slot": 1, "nicks": []}
	var hello: Dictionary = {"proto": Net.PROTO + 1, "build": "0.5.0", "uid": 7, "nick": "Borya", "look": 1}
	out["отказ/протокол"] = Net.reason_shown(String(Net.check_hello(hello, hs)["reason"]))
	hello["proto"] = Net.PROTO
	hello["build"] = "0.4.2"
	out["отказ/сборка"] = Net.reason_shown(String(Net.check_hello(hello, hs)["reason"]))
	hello["build"] = "0.5.0"
	hello["nick"] = "!!"
	out["отказ/ник"] = Net.reason_shown(String(Net.check_hello(hello, hs)["reason"]))
	out["отказ/мест нет"] = Net.reason_shown(Net.R_FULL)
	return out


## Хост шлёт «версии разные» прежней русской строкой: её понимает и игра другой версии, а меню
## по ней говорит, кому обновляться.
func _reasons_raw() -> void:
	var hs: Dictionary = {"proto": Net.PROTO, "build": "0.13.18", "open": true, "free_slot": 1, "nicks": []}
	var hello: Dictionary = {"proto": Net.PROTO - 1, "build": "0.13.18", "uid": 7, "nick": "Borya", "look": 1}
	var proto_raw: String = String(Net.check_hello(hello, hs)["reason"])
	# Сборка у хоста старее: обновляться ему.
	hello["proto"] = Net.PROTO
	hs["build"] = "0.13.9"
	var build_raw: String = String(Net.check_hello(hello, hs)["reason"])
	hello["build"] = "0.13.9"
	hello["nick"] = "a"
	var nick_raw: String = String(Net.check_hello(hello, hs)["reason"])
	ok("хост шлёт «версии разные» прежней строкой, «недопустимый ник» — упакованной",
			proto_raw == "версии разные: протокол хоста %d, у вас %d" % [Net.PROTO, Net.PROTO - 1]
			and build_raw == "версии разные: хост 0.13.9, у вас 0.13.18" and Tr.packed(nick_raw)
			and not Tr.packed(proto_raw) and not Tr.packed(build_raw), "%s | %s | %s" % [proto_raw, build_raw, nick_raw])
	ok("по строке хоста меню по-прежнему знает, кому обновляться",
			MainMenu.version_hint(proto_raw).begins_with("У тебя") and MainMenu.version_hint(build_raw).begins_with("У хоста")
			and MainMenu.version_hint(nick_raw) == "", "%s | %s" % [MainMenu.version_hint(proto_raw), MainMenu.version_hint(build_raw)])


## Кривая упаковка не роняет игру: не JSON, без шаблона, не те подстановки, глубокая вложенность.
func _robust() -> void:
	var deep: String = Tr.pack("короче %d символов", [2])
	for i in Tr.PACK_DEPTH + 2:
		deep = Tr.pack("недопустимый ник: %s", [deep])
	var cases: Dictionary = {
		"не JSON": Tr.PACKED + "мусор{",
		"без шаблона": Tr.PACKED + "{}",
		"лишняя подстановка": Tr.PACKED + JSON.stringify({"t": "короче %d символов", "a": [["i", 1], ["i", 2]]}),
		"чужой вид": Tr.PACKED + JSON.stringify({"t": "недопустимый символ «%s»", "a": [["?", "x"]]}),
		"слово по числу без форм": Tr.PLURAL + "[3]",
		"глубоко": deep,
	}
	var shown: Dictionary = {}
	for key in cases:
		shown[key] = Tr.shown(String(cases[key]))
	ok("кривая упаковка не роняет игру: строка как есть, шаблон без подстановок или пусто",
			String(shown["не JSON"]) == "мусор{" and String(shown["без шаблона"]) == ""
			and String(shown["лишняя подстановка"]) == "короче %d символов"
			and String(shown["чужой вид"]) == "недопустимый символ «x»" and String(shown["слово по числу без форм"]) == ""
			and String(shown["глубоко"]).begins_with("недопустимый ник: недопустимый ник:"), str(shown))


## По-английски каждая строка — без кириллицы (кроме подстановок как есть) и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	var bad: PackedStringArray = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			bad.append("%s: «%s»" % [key, line])
	ok("по-английски все %d строк — без кириллицы и не русские" % en.size(), bad.is_empty() and en.size() >= 17,
			" | ".join(bad.slice(0, 6)))
	ok("слово со строчной, список и строка героя: «%s», «%s», «%s»" % [en.get("слово/строчное"), en.get("список"), en.get("герой/прокат")],
			String(en.get("слово/строчное", "")) == "Kitty luck! One more coal"
			and String(en.get("список", "")) == "Yum! Apple: +20 health, −10 tiredness"
			and String(en.get("герой/прокат", "")) == "The rental time is up: the rental stand took back the sled")
	ok("подстановки на месте: «%s», «%s», «%s»" % [en.get("прилёт"), en.get("по числу"), en.get("вложенная")],
			String(en.get("прилёт", "")) == "Kitty flew in from the world “%s”!" % WORLD
			and String(en.get("прилёт/ник", "")) == "Murzik flew in from the world “%s”!" % WORLD
			and String(en.get("по числу", "")) == "And 3 more things are waiting."
			and String(en.get("вложенная", "")) == "nickname not allowed: shorter than 2 characters"
			and String(en.get("сеть", "")) == "shorter than 3 characters" and String(en.get("сеть/журнал", "")) == String(en.get("сеть", "")))
	ok("отказы хоста — у получателя по-английски: «%s», «%s»" % [en.get("отказ/протокол"), en.get("отказ/ник")],
			String(en.get("отказ/протокол", "")) == "versions differ: the host has protocol %d, you have %d" % [Net.PROTO, Net.PROTO + 1]
			and String(en.get("отказ/сборка", "")) == "versions differ: the host has 0.5.0, you have 0.4.2"
			and String(en.get("отказ/ник", "")) == "nickname not allowed: the character “!” is not allowed")


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)


func _last_note() -> String:
	return _notes[_notes.size() - 1] if not _notes.is_empty() else ""


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
