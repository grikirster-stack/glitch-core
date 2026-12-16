extends ScenarioBase
## Язык игры, этап Л2о (docs/adr/0013-localization.md): журнал вокруг страниц по-английски.
##  * вкладки «Дневник», «Находки», «Хозяйство», «Мир», шапка дневника, кнопка тетради схем;
##  * подвал каждой страницы на ПК и на телефоне, «листай» под списками и под карточкой;
##  * счёт в шапке каждой страницы, легенда значков доски «Хозяйства»;
##  * карточка мира на странице «Мир»: название, смена, номер мира, что такое хроника;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"


func run() -> void:
	player.invuln = 1.0e9
	var journal: JournalPanel = UI.journal
	var page0: String = journal.page
	var ru: Array = _texts(journal)
	Tr.set_language(EN, false)
	var en: Array = _texts(journal)
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts(journal)
	journal.page = page0
	ok("по-русски журнал прежний: «%s», «%s»" % [_first(ru, "title"), _first(ru, "tab")],
			_first(ru, "title") == "ДНЕВНИК ПЕРВОЙ СЕМЁРКИ" and _first(ru, "tab") == "Дневник")
	var bad: PackedStringArray = PackedStringArray()
	for t in en:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	ok("журнал по-английски: строк %d, без кириллицы" % en.size(), bad.is_empty() and en.size() >= 25, " | ".join(bad.slice(0, 6)))
	ok("вкладки и шапка: «%s», «%s»" % [", ".join(_all(en, "tab")), _first(en, "title")],
			_all(en, "tab") == PackedStringArray(["Diary", "Finds", "Farm", "World"])
			and _first(en, "title") == "DIARY OF THE FIRST SEVEN" and _all(en, "schemes").has("Blueprint notebook ›"))
	var feet: PackedStringArray = _all(en, "foot")
	var touch_ok: bool = true
	for i in feet.size():
		# Чётные — ПК (клик и колесо), нечётные — телефон (тап и палец).
		var pc: bool = i % 2 == 0
		if pc and not (feet[i].begins_with("Click") or feet[i].begins_with("Newest")):
			touch_ok = false
		if not pc and not (feet[i].begins_with("Tap") or feet[i].contains("swipe")):
			touch_ok = false
	ok("подвалы страниц на ПК и телефоне — свои слова: «%s»" % feet[0], feet.size() == 8 and touch_ok, " | ".join(feet))
	ok("«листай» и счёт в шапке: «%s», «%s»" % [_first(en, "scroll"), " / ".join(_all(en, "stats"))],
			_all(en, "scroll") == PackedStringArray(["▼ 3 more — scroll", "▲ scroll up", "▼ more — scroll · ▲ back"])
			and _first(en, "stats").begins_with("chapters ") and _all(en, "stats").has("day %d" % Game.day_number))
	ok("карточка мира: «%s»" % " / ".join(_all(en, "card").slice(0, 3)), _all(en, "card").size() >= 3
			and _all(en, "card")[0].begins_with("WORLD “") and _all(en, "card")[1] == "Day %d" % Game.day_number)
	ok("легенда доски: «%s»" % ", ".join(_all(en, "legend")),
			_all(en, "legend") == PackedStringArray(["working", "waiting for its time", "asleep", "your paw is needed"]))
	ok("снова по-русски — те же строки", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	finish()


## Все проверяемые строки журнала: [что, текст].
func _texts(journal: JournalPanel) -> Array:
	var out: Array = []
	out.append(["title", JournalPanel.diary_title()])
	for p in JournalPanel.PAGES:
		out.append(["tab", JournalPanel.tab_label(p)])
		out.append(["foot", JournalPanel.footer_text(p, false)])
		out.append(["foot", JournalPanel.footer_text(p, true)])
		journal.page = p
		var stats: String = journal.header_stats()
		if stats != "":
			out.append(["stats", stats])
	journal.page = JournalPanel.PAGE_DIARY
	out.append(["schemes", JournalPanel.schemes_label(true)])
	out.append(["schemes", JournalPanel.schemes_label(false)])
	out.append(["scroll", JournalPanel.scroll_note(3)])
	out.append(["scroll", JournalPanel.scroll_note(0)])
	out.append(["scroll", journal.card_scroll_note({"down": true, "up": true})])
	for m in JournalPanel.legend_marks():
		out.append(["legend", String(m[1])])
	for row in journal.world_card():
		out.append(["card", String(row[0])])
	return out


func _first(texts: Array, kind: String) -> String:
	for t in texts:
		if String(t[0]) == kind:
			return String(t[1])
	return ""


func _all(texts: Array, kind: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in texts:
		if String(t[0]) == kind:
			out.append(String(t[1]))
	return out
