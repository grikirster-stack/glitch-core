extends ScenarioBase
## Язык игры, этап Л3а (docs/adr/0013-localization.md): строка целиком переводится у того, кто её
## видит, и своя сторона сети — по-английски.
##  * строки героя целиком (Player._notify — у своего героя Game.notify, у клиента — событие
##    NOTIFY, которое он показывает тем же Game.notify) и общие строки (NetCoop.team_notify)
##    выходят на языке игрока, хотя написаны русскими ключами;
##  * пробуждение после вайпа — ключи, переводит получатель;
##  * список игр в локальной сети: причины «другой протокол», «другая версия», «мест нет»,
##    «с паролем» — по-английски вместе со всей строкой игры;
##  * роутер (UPnP): причина с числами переводится в главном потоке, когда поиск закончился;
##  * строка итогов «Murzik: rests 2»;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const HERO_KEYS: PackedStringArray = [
	"Котик выспался — бодрый и весёлый!",
	"Котику нужен воздух — всплывай!",
	"Ядро не стоит",
]
const TEAM_KEY: String = "Сервер перезапускается. Мир сохранён — заходи снова через минутку!"
const WAKE_KEY: String = "Котик проснулся в лагере. Мешок с вещами ждёт там, где он прилёг."

var _notes: PackedStringArray = PackedStringArray()
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("герой/0"), ru.get("список/пароль")],
			String(ru.get("герой/0", "")) == HERO_KEYS[0] and String(ru.get("общая", "")) == TEAM_KEY
			and String(ru.get("список/пароль", "")).ends_with("— игра с паролем — нужна новая версия"))
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	finish()


## Все строки этапа. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	for i in HERO_KEYS.size():
		_notes.clear()
		player._notify(HERO_KEYS[i])
		out["герой/%d" % i] = _last_note()
	_notes.clear()
	NetCoop.team_notify(TEAM_KEY, Color.WHITE)
	out["общая"] = _last_note()
	_notes.clear()
	Game.notify(WAKE_KEY)
	out["пробуждение"] = _last_note()
	var me: int = Net.PROTO
	var build: String = "1.0.0"
	var game: Dictionary = {"name": "Expedition", "host": "Murzik", "n": 1, "max": 4, "ping_ms": 12, "st": "lobby",
			"ip": "192.168.1.5", "port": 24565, "proto": me, "build": build}
	var cases: Dictionary = {
		"протокол": {"proto": me + 1},
		"версия": {"build": "0.9.0"},
		"мест нет": {"n": 4},
		"пароль": {"pw": true},
	}
	for key in cases:
		var e: Dictionary = game.duplicate()
		e.merge(cases[key], true)
		e["reason"] = LanDiscovery.incompat_reason(e, me, build)
		out["список/%s" % key] = ServerBrowser.row_text(e)
	var opener: PortOpener = PortOpener.new()
	add_child(opener)
	opener._done({"ok": false, "ip": "", "note": "роутер не открыл порт %d (код %d)", "args": [24565, 3]}, null)
	out["роутер/порт"] = opener.note
	opener._done({"ok": false, "ip": "", "note": "роутер найден, но UPnP в нём выключен", "args": []}, null)
	out["роутер/выключен"] = opener.note
	opener.queue_free()
	out["итоги"] = NetCoop._line("Murzik", 2)
	return out


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("строки героя, общие, список игр и роутер (%d строк) — по-английски, без кириллицы" % en.size(),
			_bad.is_empty() and en.size() >= 12, " | ".join(_bad.slice(0, 6)))
	ok("строка героя и общая: «%s», «%s»" % [en.get("герой/0"), en.get("общая")],
			String(en.get("герой/0", "")) == "The kitty slept well — lively and cheerful!"
			and String(en.get("общая", "")) == "The server is restarting. The world is saved — come back in a minute!"
			and String(en.get("пробуждение", "")).begins_with("The kitty woke up at camp."))
	ok("список игр: «%s»" % String(en.get("список/протокол", "")).replace("\n", " / "),
			String(en.get("список/протокол", "")).ends_with("— different protocol: the host has %d, you have %d" % [Net.PROTO + 1, Net.PROTO])
			and String(en.get("список/мест нет", "")).ends_with("— the game is full")
			and String(en.get("список/пароль", "")).ends_with("— the game has a password — a newer version is needed"))
	ok("роутер и итоги: «%s», «%s»" % [en.get("роутер/порт"), en.get("итоги")],
			String(en.get("роутер/порт", "")) == "the router didn't open port 24565 (code 3)"
			and String(en.get("итоги", "")) == "Murzik: rests 2")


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
