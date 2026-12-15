extends ScenarioBase
## Язык игры, этап Л2ж (docs/adr/0013-localization.md): чат и карточки «Наших миров» по-английски.
##  * готовые фразы чата: по сети идёт номер, каждый видит фразу на своём языке — по-английски
##    все фразы без кириллицы и все разные (одинаковые надписи на двух кнопках путали бы);
##  * отказы и замечания хоста (ChatRules.NOTE_*), причины жалобы и закрытого чата — ключи:
##    строку переводит игра того, кто её видит;
##  * окно чата: «почему нет своего текста», подсказка клавиш, кнопки фраз, «Отправить»,
##    подсказка в строке, «не слушать», «жалоба» и причины жалобы — надписи переводит движок;
##  * сосед по миру в одиночной игре отвечает готовой фразой — строка в уведомлениях на языке
##    игрока;
##  * карточка мира: «в сети, но …» с причиной пробы — мир новее или старее, разные версии,
##    мест нет, ответил непонятно;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
const NICK: String = "Murzik"

var _bad: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()


func run() -> void:
	await wait(0.3)
	var panel: ChatPanel = UI.chat
	ok("окно чата есть, игра одиночная", panel != null and not Net.is_online())
	if panel == null or Net.is_online():
		finish()
		return
	Game.notification.connect(_on_note)
	var ru: Dictionary = _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("окно/почему"), ru.get("мир/версия новее")],
			String(ru.get("окно/почему", "")) == "Чат есть только в игре по сети. Выбери фразу:"
			and String(ru.get("мир/версия новее", "")) == "в сети, но у мира версия 9.9.9, у тебя 1.0.0 — обнови игру"
			and String(ru.get("сосед/фраза", "")) == NICK + ": Привет!")
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.notification.disconnect(_on_note)
	finish()


## Все строки чата и карточки мира, что можно собрать без сети. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	for i in ChatRules.PHRASES.size():
		out["фраза/%d" % i] = tr(ChatRules.PHRASES[i])
	var notes: Array = [ChatRules.NOTE_OFF, ChatRules.NOTE_PHRASES_ONLY, ChatRules.NOTE_FAST, ChatRules.NOTE_REPEAT,
			ChatRules.NOTE_RUDE, ChatRules.NOTE_PERSONAL, ChatRules.NOTE_PURR_START, ChatRules.NOTE_PURRED,
			ChatRules.NOTE_REPORTED, ChatRules.NOTE_REPORT_FAST]
	for i in notes.size():
		out["замечание/%d" % i] = tr(String(notes[i]))
	for i in ChatRules.REPORT_LABELS.size():
		out["жалоба/%d" % i] = tr(ChatRules.REPORT_LABELS[i])
	out["чат/закрыт"] = tr(NetChat.closed_reason())
	_window(out)
	# Сосед по миру в одиночной игре отвечает готовой фразой: строка «Ник: фраза» в уведомлениях.
	var was: int = NetChat.solo_setting
	NetChat.solo_setting = ChatRules.Mode.PHRASES
	_notes.clear()
	NetChat.resident_say(NICK, ChatRules.PHRASES[0], Vector2.ZERO, KeeperPost.CASE_READY, 0, NetCodec.TEAM_NO_SLOT)
	NetChat.solo_setting = was
	out["сосед/фраза"] = _notes[_notes.size() - 1] if not _notes.is_empty() else ""
	_worlds(out)
	return out


## Окно чата без сети: строка «почему нет своего текста», клавиши и надписи кнопок, как их
## покажет движок (atr — тот же перевод, что у Label и Button).
func _window(out: Dictionary) -> void:
	var panel: ChatPanel = UI.chat
	panel.refresh()
	out["окно/почему"] = panel.text_note.text
	if not UI.touch_on:
		out["окно/клавиши"] = panel.title_hint.text
	for i in panel.phrase_buttons.size():
		var phrase: Button = panel.phrase_buttons[i]
		out["окно/фраза %d" % i] = phrase.atr(phrase.text)
	for i in panel.report_buttons.size():
		var reason: Button = panel.report_buttons[i]
		out["окно/причина %d" % i] = reason.atr(reason.text)
	out["окно/отправить"] = panel.send_button.atr(panel.send_button.text)
	out["окно/строка"] = panel.text_edit.atr(panel.text_edit.placeholder_text)
	var row: Dictionary = panel.recent_rows[0]
	var mute: Button = row["mute"]
	var report: Button = row["report"]
	out["окно/не слушать"] = mute.atr(mute.text)
	out["окно/жалоба"] = report.atr(report.text)


## Строка состояния мира на карточке «Наших миров» по итогу пробы.
func _worlds(out: Dictionary) -> void:
	var proto: int = Net.PROTO
	var cases: Dictionary = {
		"мир/версия новее": ServerProbe.why_not({"build": "9.9.9"}, proto, "1.0.0"),
		"мир/версия старее": ServerProbe.why_not({"build": "0.9.0"}, proto, "1.0.0"),
		"мир/версии разные": ServerProbe.why_not({"build": "1.0.0-b"}, proto, "1.0.0-a"),
		"мир/обновился": ServerProbe.why_not({"proto": proto + 1}, proto, ""),
		"мир/обновляется": ServerProbe.why_not({"proto": proto - 1}, proto, ""),
		"мир/мест нет": ServerProbe.why_not({"max": 4, "n": 4}, proto, ""),
		"мир/непонятно": String(ServerProbe.parse_reply({}, 40, proto, "1.0.0").get("why", "")),
	}
	for key in cases:
		out[key] = WorldList.status_line({"online": true, "why": cases[key]})
	out["мир/спрашиваю"] = WorldList.status_line({})
	out["мир/спит"] = WorldList.status_line({"online": false, "why": ServerProbe.WHY_SILENT})
	out["мир/в сети"] = WorldList.status_line({"online": true})
	out["мир/никого"] = WorldList.status_line({"online": true, "n": 0})
	out["мир/котики"] = WorldList.status_line({"online": true, "n": 3})


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("чат и карточки миров (%d строк) — по-английски, без кириллицы" % en.size(),
			_bad.is_empty() and en.size() >= 2 * ChatRules.PHRASES.size() + 30, " | ".join(_bad.slice(0, 6)))
	var seen: Dictionary = {}
	for i in ChatRules.PHRASES.size():
		seen[String(en.get("фраза/%d" % i, ""))] = true
	ok("готовых фраз %d — по-английски все разные" % ChatRules.PHRASES.size(), seen.size() == ChatRules.PHRASES.size())
	ok("окно чата: «%s», «%s», «%s»" % [en.get("окно/почему"), en.get("окно/не слушать"), en.get("окно/жалоба")],
			String(en.get("окно/почему", "")) == "Chat is only in online games. Pick a phrase:"
			and String(en.get("окно/фраза 0", "")) == "Hi!" and String(en.get("окно/отправить", "")) == "Send"
			and String(en.get("окно/не слушать", "")) == "mute" and String(en.get("окно/жалоба", "")) == "report"
			and String(en.get("окно/причина 0", "")) == "Is being rude")
	ok("замечание хоста: «%s»" % en.get("замечание/0"), String(en.get("замечание/0", "")) == "Chat is off in this game")
	ok("сосед по миру в одиночной игре: «%s»" % en.get("сосед/фраза"), String(en.get("сосед/фраза", "")) == NICK + ": Hi!")
	ok("карточка мира: «%s»" % en.get("мир/версия новее"),
			String(en.get("мир/версия новее", "")) == "online, but the world has version 9.9.9, you have 1.0.0 — update the game"
			and String(en.get("мир/обновился", "")) == "online, but the world has updated — update the game"
			and String(en.get("мир/спит", "")) == "asleep")


func _on_note(note: String, _color: Color) -> void:
	_notes.append(note)


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
