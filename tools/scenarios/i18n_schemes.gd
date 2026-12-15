extends ScenarioBase
## Язык игры, этап Л2г (docs/adr/0013-localization.md): тетрадь схем по-английски.
##  * встроенные страницы — русские ключи (по ним тетрадь узнаёт свою страницу в схеме из кода
##    друга); по-английски название, «что делает», шаги и подписи клеток переведены, без
##    кириллицы, на телефоне в шагах нет слов мыши;
##  * то, что тетрадь пишет в схему, — русские ключи и в английской игре: «Моя схема N»,
##    «Схема котика …: N блоков.», шаги, подписи клеток; показ — «My blueprint N»,
##    «…'s blueprint: N blocks.»; «0,5 с» — «0.5 s», «ДО» — «C», «осн. 2» — «base 2»;
##  * схема из чужих рук без своего текста получает русский ключ «Схема на N блоков»;
##  * окно на ПК, телефоне лёжа и стоя: шапка, вкладка, строки списка, кнопки, «Нужно:» и строка
##    управления — по-английски и в своих рамках;
##  * ответы тетради и призрака — по-английски;
##  * снова по-русски — ключи и показ как были.

const EN: String = "en"
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1600, 720), true, "телефон лёжа"],
		[Vector2(1280, 2844), true, "экран стоя"]]
## Слова мыши в английских шагах: на телефоне их меняет HUD.touch_words.
const MOUSE: Array = ["right click", "Right-click", "right-click"]

var book: SchemeBook = null
var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	await wait(0.3)
	player.invuln = 1.0e9
	book = UI.schemes
	var mine0: Array = Profile.read_schemes()
	Profile.write_schemes([])
	_russian()
	Tr.set_language(EN, false)
	_pages()
	_key_words()
	await _capture()
	_screens()
	_replies()
	Tr.set_language(Tr.SOURCE, false)
	ok("снова по-русски — показ ключей прежний", GhostPlan.title_shown("Моя схема 3") == "Моя схема 3"
			and GhostPlan.line_shown("Схема котика Аня: 7 блоков.") == "Схема котика Аня: 7 блоков."
			and GhostPlan.label_shown("0,5 с") == "0,5 с" and book.tab_text() == "‹ Журнал")
	book.close()
	GhostPlan.stop()
	Profile.write_schemes(mine0)
	finish()


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, text: String) -> void:
	if text == "" or has_cyrillic(text):
		_bad.append("%s: «%s»" % [what, text])


func _russian() -> void:
	var p0: Dictionary = SchemeBook.PAGES[0]
	ok("по-русски ключи и показ прежние: «%s», «%s»" % [GhostPlan.auto_line("Аня", 7), GhostPlan.title_shown("Моя схема 3")],
			GhostPlan.auto_line("Аня", 7) == "Схема котика Аня: 7 блоков." and GhostPlan.auto_line("", 2) == "Схема: 2 блока."
			and GhostPlan.title_shown("Моя схема 3") == "Моя схема 3" and GhostPlan.label_shown("0,5 с") == "0,5 с"
			and GhostPlan.label_shown("ДА") == "ДА" and GhostPlan.title_shown(String(p0["title"])) == "Автодверь"
			and SchemeBook.page_line({"src": "base", "s": p0}) == String(p0["line"]))


# ------------------------------------------------------------------ СТРАНИЦЫ

func _pages() -> void:
	_bad = PackedStringArray()
	var mouse: PackedStringArray = PackedStringArray()
	var count: int = 0
	var touch0: bool = UI.touch_on
	for p in SchemeBook.PAGES:
		var title: String = GhostPlan.title_shown(String(p["title"]))
		_english("название", title)
		_english(title + ": что делает", SchemeBook.page_line({"src": "base", "s": p}))
		for st in p["steps"]:
			var en: String = Tr.s(String(st))
			_english(title + ": шаг", en)
			var phone: String = HUD.touch_words(en, HUD.TOUCH_NOTE_WORDS)
			for w in MOUSE:
				if phone.contains(String(w)):
					mouse.append("%s: «%s»" % [title, phone])
			count += 1
		for c in p["cells"]:
			if String(c[3]) != "":
				_english(title + ": подпись", GhostPlan.label_shown(String(c[3])))
	UI.touch_on = touch0
	ok("десять встроенных страниц (%d шагов) по-английски: название, что делает, шаги, подписи клеток" % count,
			_bad.is_empty() and count >= 30, " | ".join(_bad.slice(0, 4)))
	ok("на телефоне в английских шагах нет слов мыши", mouse.is_empty(), " | ".join(mouse.slice(0, 3)))
	var quest0: int = Game.lock_quest
	Game.lock_quest = 1
	var quest: String = SchemeBook.page_line({"src": "base", "s": SchemeBook.PAGES[SchemeBook.quest_page()]})
	Game.lock_quest = quest0
	ok("задание Звездочёта на странице замка — по-английски: «%s»" % quest, quest.begins_with("★ The Stargazer's task")
			and not has_cyrillic(quest))


# ------------------------------------------------------------------ КЛЮЧИ

func _key_words() -> void:
	ok("в схему тетрадь пишет русские ключи и в английской игре: «%s», «%s»" % [GhostPlan.auto_line("Murzik", 7),
			GhostPlan.blocks_key(2)], GhostPlan.auto_line("Murzik", 7) == "Схема котика Murzik: 7 блоков."
			and GhostPlan.blocks_key(2) == "2 блока" and GhostPlan.blocks(2) == "2 blocks"
			and GhostPlan.TITLE_MINE % 3 == "Моя схема 3")
	var titles: Dictionary = {"Моя схема 3": "My blueprint 3", "Схема друга": "Friend's blueprint",
			"Схема друга 2": "Friend's blueprint 2", "Схема на 7 блоков": "Blueprint with 7 blocks",
			"Схема на 1 блок 2": "Blueprint with 1 block 2", "Схема": "Blueprint", "Автодверь": "Auto door",
			"Мой замок": "Мой замок"}
	var lines: Dictionary = {"Схема котика Murzik: 7 блоков.": "Murzik's blueprint: 7 blocks.",
			"Схема: 1 блок.": "Blueprint: 1 block.", "Схема котика Murzik: 7 blocks.": "Murzik's blueprint: 7 blocks.",
			"Моя строка": "Моя строка"}
	var labels: Dictionary = {"ДА": "YES", "НЕ": "NOT", "ДО": "C", "ВРАГ": "ENEMY", "0,5 с": "0.5 s", "1 с": "1 s",
			"1,0 с": "1.0 s", "осн. 2": "base 2", "≥3": "≥3", "→": "→"}
	_bad = PackedStringArray()
	for t in titles:
		if GhostPlan.title_shown(String(t)) != String(titles[t]):
			_bad.append("«%s» → «%s»" % [t, GhostPlan.title_shown(String(t))])
	for t in lines:
		if GhostPlan.line_shown(String(t)) != String(lines[t]):
			_bad.append("«%s» → «%s»" % [t, GhostPlan.line_shown(String(t))])
	for t in labels:
		if GhostPlan.label_shown(String(t)) != String(labels[t]):
			_bad.append("«%s» → «%s»" % [t, GhostPlan.label_shown(String(t))])
	ok("показ ключей по-английски: названия, строка «что это», подписи клеток (%d); своё — как написано" % (
			titles.size() + lines.size() + labels.size()), _bad.is_empty(), " | ".join(_bad))
	var foreign: Dictionary = {"title": "Мой замок", "line": "строка", "steps": ["шаг"],
			"cells": [[0, 0, IDs.I.EMBER, "", 0, Beams.R], [2, 0, IDs.I.LEVER, "", -1, -1]], "beams": []}
	var tamed: Dictionary = SchemeBook.tame(foreign, false)
	ok("схема из чужих рук без своего текста — ключ «%s», показ «%s»" % [tamed.get("title", ""),
			GhostPlan.title_shown(String(tamed.get("title", "")))], String(tamed.get("title", "")) == "Схема на 2 блока"
			and String(tamed.get("line", "")) == "Схема: 2 блока." and GhostPlan.title_shown(String(tamed["title"])) == "Blueprint with 2 blocks")


# ------------------------------------------------------------------ СВОЯ СХЕМА

func _capture() -> void:
	var base: int = stand_in_corridor(3)
	var c: Vector2i = World.world_to_cell(player.global_position)
	var row: int = c.y
	var placed: Array = []
	var shutter: Shutter = put_machine("Shutter", Vector2i(c.x + 1, row), 0) as Shutter
	if shutter != null:
		shutter.set_mode(Shutter.MODE_YES)
		placed.append(shutter.cell)
	for e in [["Piano", 2, 0], ["Delay", 3, 4]]:
		var m: MachineBase = put_machine(String(e[0]), Vector2i(c.x + int(e[1]), row), int(e[2]))
		if m != null:
			placed.append(m.cell)
	await wait(0.3)
	book.capture()
	var mine: Array = Profile.read_schemes()
	var s: Dictionary = mine[mine.size() - 1] if not mine.is_empty() else {}
	var tags: Array = []
	for cell in s.get("cells", []):
		tags.append(String(cell[3]))
	var n: int = tags.size()
	ok("схема, запомненная в английской игре, записана ключами: «%s», «%s», подписи %s" % [s.get("title", ""),
			s.get("line", ""), str(tags)], String(s.get("title", "")) == "Моя схема 1"
			and String(s.get("line", "")).begins_with("Схема котика ")
			and String(s.get("line", "")).ends_with(" %s." % GhostPlan.blocks_key(n))
			and Array(s.get("steps", [])) == Array(GhostPlan.AUTO_STEPS) and tags.has("ДА") and tags.has("ДО") and tags.has("1,0 с"),
			"база %d" % base)
	ok("ответ «запомнила» по-английски: «%s»" % book.last_note,
			book.last_note.begins_with("Saved “My blueprint 1”: %s." % GhostPlan.blocks(n)) and not has_cyrillic(book.last_note))
	book.open(book.page)
	var cur: Dictionary = book.current()
	var shown_line: String = SchemeBook.page_line(cur)
	ok("её страница по-английски: «%s» — «%s»" % [GhostPlan.title_shown(String(cur["s"]["title"])), shown_line],
			GhostPlan.title_shown(String(cur["s"]["title"])) == "My blueprint 1"
			and shown_line.ends_with("'s blueprint: %s." % GhostPlan.blocks(n))
			and Tr.s(String(cur["s"]["steps"][0])) == "Tap the ghosts — the right block goes in and sets itself up.")
	book.close()
	for cell in placed:
		remove_machine(cell)


# ------------------------------------------------------------------ ОКНО

func _screens() -> void:
	var touch0: bool = UI.touch_on
	var font: Font = ThemeDB.fallback_font
	var fs: int = int(UI.FONT["small"])
	var fails: PackedStringArray = PackedStringArray()
	var checked: int = 0
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		var label: String = String(screen[2])
		for p in [0, SchemeBook.PAGES.size() - 1, SchemeBook.PAGES.size()]:
			book.open(p)
			book._lay_key = []
			book._layout()
			var win: Rect2 = book._pr.grow(0.5)
			# Шапка: вкладка «‹ Journal» влезает в свою кнопку.
			var tab: Rect2 = book._tab_rect()
			if font.get_string_size(book.tab_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > tab.size.x - 4.0:
				fails.append("%s: «%s» шире вкладки" % [label, book.tab_text()])
			# Строка управления — в окне.
			if font.get_string_size(book.help_line(UI.touch_on), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > book._pr.size.x - 32.0:
				fails.append("%s: строка управления шире окна" % label)
			# Строки списка — в своих рамках.
			var rows: Array = book._rows()
			var ps: Array = SchemeBook.pages()
			for k in mini(rows.size(), book._vis_rows):
				var rr: Dictionary = rows[k]
				var text: String = String(rr.get("text", ""))
				if rr["kind"] == "page":
					var pi: int = int(rr["page"])
					text = GhostPlan.title_shown(String(ps[pi]["s"]["title"]))
					if String(ps[pi]["src"]) == "base":
						text = "%d. %s" % [pi + 1, text]
				checked += 1
				if has_cyrillic(text):
					fails.append("%s: строка списка «%s»" % [label, text])
				if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > book._row_rect(k).size.x - 10.0:
					fails.append("%s: строка «%s» шире списка" % [label, text])
			# Кнопки страницы: в окне, не налезают друг на друга, подпись — английская.
			var btns: Array = book._buttons()
			for i in btns.size():
				var br: Rect2 = btns[i]["r"]
				checked += 1
				if has_cyrillic(String(btns[i]["text"])) or not win.encloses(br):
					fails.append("%s: кнопка «%s» %s" % [label, btns[i]["text"], str(br)])
				for j in range(i + 1, btns.size()):
					if br.intersects(btns[j]["r"]):
						fails.append("%s: кнопки «%s» и «%s» налезают" % [label, btns[i]["text"], btns[j]["text"]])
			# Название и «что делает» — без кириллицы (ник игрока — какой есть).
			var cur: Dictionary = book.current()
			for text in [GhostPlan.title_shown(String(cur["s"]["title"])), SchemeBook.page_line(cur)]:
				checked += 1
				if has_cyrillic(String(text).replace(String(player.nick), "")):
					fails.append("%s: «%s»" % [label, text])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	book.close()
	ok("окно тетради по-английски на трёх экранах (%d подписей): шапка, список, кнопки, строка управления — в своих рамках" % checked,
			fails.is_empty() and checked > 30, " | ".join(fails.slice(0, 5)))
	var lack: String = SchemeBook.lack_text({IDs.I.PIANO: 2, IDs.I.DELAY: 1})
	ok("шапка, «Нужно:» и чего не хватает — по-английски: «%s», «%s», «%s»" % [tr("ТЕТРАДЬ СХЕМ"), tr("Нужно:"), lack],
			tr("ТЕТРАДЬ СХЕМ") == "BLUEPRINT NOTEBOOK" and tr("Нужно:") == "Needs:" and not has_cyrillic(lack)
			and lack.contains(" ×2"))


# ------------------------------------------------------------------ ОТВЕТЫ

func _replies() -> void:
	_bad = PackedStringArray()
	book.open(0)
	book.press("code")
	_english("код", book.last_note)
	var auto_door: String = book.last_note
	book.paste_code("просто слова")
	if not book.last_note.begins_with("The blueprint didn't paste: "):
		_bad.append("не код: «%s»" % book.last_note)
	book.press("build")
	_english("призрак", book.last_note)
	var ghost: GhostPlan = GhostPlan.active
	var ghost_line: String = ""
	if ghost != null and is_instance_valid(ghost):
		ghost_line = tr("%s · осталось %d") % [GhostPlan.title_shown(ghost.title), ghost.pending()]
		_english("подпись призрака", ghost_line)
		_english("уголь огоньку", ghost.fuel_tip() if ghost.fuel_tip() != "" else tr("Огоньку нужен уголь или солнце."))
	book.open(0)
	book.press("stop")
	_english("призрак убран", book.last_note)
	ok("ответы тетради и призрака по-английски: «%s», «%s»" % [auto_door, ghost_line], _bad.is_empty()
			and auto_door.contains("“Auto door”") and ghost_line.begins_with("Auto door · "), " | ".join(_bad))
	book.close()
