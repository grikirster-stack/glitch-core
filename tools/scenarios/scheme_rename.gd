extends ScenarioBase
## Имя своей схемы с клавиатуры (docs/logic.md, «Мои схемы»; SchemeBook.start_rename):
##  * у своей схемы название нажимается (карандаш), у встроенной и у схемы мира — нет;
##  * нажал — на месте названия строка ввода с прежним именем, буквы идут ей, а не герою и не
##    клавишам тетради: N тетрадь не закрывает;
##  * Enter — имя записано в профиль, в списке и на странице новое; пустое и прежнее — как
##    было; Esc — передумал; нажатие мимо строки и закрытая тетрадь — записать;
##  * грубое слово фильтр чата меняет, как в названии из кода друга;
##  * новое имя уходит в код схемы и в тетрадь мира; где своего текста нет (чат выключен),
##    мир видит «Схема на N блоков»;
##  * на четырёх экранах строка названия и строка ввода — в окне и не налезают на кнопки, у
##    пальца строка не ниже 44.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]

var _mine0: Array = []
var _world0: Array = []


func run() -> void:
	player.invuln = 1.0e9
	_mine0 = Profile.read_schemes()
	_world0 = Game.world_schemes.duplicate(true)
	var s: Dictionary = SchemeBook.clean(SchemeBook.PAGES[0]).duplicate(true)
	s["title"] = GhostPlan.TITLE_MINE % 1
	Profile.write_schemes([s])
	var book: SchemeBook = UI.schemes
	var mine_page: int = SchemeBook.PAGES.size()
	book.open(0)
	await wait(0.1)
	ok("у встроенной схемы название не нажимается", not book._title_rect().has_area())
	book.open(mine_page)
	await wait(0.1)
	ok("у своей схемы название нажимается", String(book.current()["src"]) == "mine" and book._title_rect().has_area())
	book.click(book._title_rect().get_center())
	await wait(0.05)
	ok("нажал на название — строка ввода с прежним именем, буквы идут ей", book.renaming() and book.name_edit.visible
			and book.name_edit.text == "Моя схема 1" and book.name_edit.has_focus() and UI.typing(),
			"«%s»" % (book.name_edit.text if book.name_edit != null else "нет строки"))
	# Клавиша N, пока пишут имя, тетрадь не закрывает.
	_key(KEY_N)
	await wait(0.1)
	ok("N, пока пишут имя, тетрадь не закрывает", book.visible and book.renaming())
	book.name_edit.text = "Дверь для мамы"
	book.name_edit.text_submitted.emit(book.name_edit.text)
	await wait(0.05)
	ok("Enter — имя записано в профиль, строка ввода спряталась", not book.renaming() and not UI.typing()
			and _title0() == "Дверь для мамы" and String(book.current()["s"]["title"]) == "Дверь для мамы"
			and book.last_note.begins_with("Схема теперь называется «Дверь для мамы»"), book.last_note)
	ok("в списке слева — новое имя", _row_title(book, mine_page) == "Дверь для мамы", _row_title(book, mine_page))
	# Esc — передумал.
	book.start_rename()
	book.name_edit.text = "Совсем другое"
	_key(KEY_ESCAPE)
	await wait(0.1)
	ok("Esc — имя как было, тетрадь открыта", not book.renaming() and book.visible and _title0() == "Дверь для мамы")
	# Пустое — как было.
	book.start_rename()
	book.name_edit.text = "   "
	book.name_edit.text_submitted.emit(book.name_edit.text)
	ok("пустое имя — как было, тетрадь так и говорит", _title0() == "Дверь для мамы"
			and book.last_note == Tr.shown(SchemeBook.NAME_KEPT), book.last_note)
	# Нажатие мимо строки — записать; щелчок больше ничего не делает.
	book.start_rename()
	book.name_edit.text = "Мигалка у крыльца"
	book.click(book._buttons()[0]["r"].get_center())
	ok("нажал мимо строки — имя записано, а «Построить» не сработало", _title0() == "Мигалка у крыльца"
			and (GhostPlan.active == null or not is_instance_valid(GhostPlan.active)) and book.visible)
	# Закрыл тетрадь — тоже записать.
	book.start_rename()
	book.name_edit.text = "Сигнализация"
	book.close()
	ok("закрыл тетрадь — имя записано", _title0() == "Сигнализация" and not book.renaming())
	book.open(mine_page)
	# Грубое слово — фильтр чата.
	book.start_rename()
	book.name_edit.text = "Замок для дебил"
	book.name_edit.text_submitted.emit(book.name_edit.text)
	ok("грубое слово в имени фильтр меняет, как в названии из кода друга", not _title0().contains("дебил")
			and _title0().begins_with("Замок для "), _title0())
	# Имя уходит в код и в тетрадь мира.
	book.start_rename()
	book.name_edit.text = "Ночной фонарь"
	book.name_edit.text_submitted.emit(book.name_edit.text)
	book.press("code")
	ok("новое имя — в коде схемы", String(SchemeCode.decode(book.last_code).get("title", "")) == "Ночной фонарь")
	ok("где своего текста нет, мир видит «Схема на N блоков»", String(SchemeBook.tame(book.current()["s"], false)["title"])
			== GhostPlan.TITLE_BLOCKS % GhostPlan.blocks_key((book.current()["s"]["cells"] as Array).size())
			and String(SchemeBook.tame(book.current()["s"], true)["title"]) == "Ночной фонарь")
	await _screens(book, mine_page)
	book.close()
	Profile.write_schemes(_mine0)
	Game.world_schemes = _world0
	clear_input()
	finish()


func _title0() -> String:
	var mine: Array = Profile.read_schemes()
	return String(mine[0].get("title", "")) if not mine.is_empty() and mine[0] is Dictionary else ""


## Название страницы page в списке слева — как его рисует тетрадь.
func _row_title(book: SchemeBook, page: int) -> String:
	for r in book._rows():
		if String(r["kind"]) == "page" and int(r["page"]) == page:
			return GhostPlan.title_shown(String(SchemeBook.pages()[page]["s"]["title"]))
	return ""


func _key(code: int) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	var up: InputEventKey = ev.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


## Четыре экрана: строка названия и строка ввода — внутри окна, не налезают на кнопки
## страницы и на «Журнал» с «×»; у пальца строка ввода не ниже 44.
func _screens(book: SchemeBook, mine_page: int) -> void:
	var touch0: bool = UI.touch_on
	var fails: Array = []
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		book.open(mine_page)
		await wait(0.05)
		var label: String = String(screen[2])
		var win: Rect2 = Rect2(book._panel_pos(), book._panel_size()).grow(0.5)
		var t: Rect2 = book._title_rect()
		if not win.encloses(t):
			fails.append("%s: название за краем окна %s" % [label, str(t)])
		for b in book._buttons():
			if t.intersects(b["r"] as Rect2):
				fails.append("%s: название налезает на кнопку «%s»" % [label, b["text"]])
		for other in [book._close_rect(), book._tab_rect()]:
			if t.intersects(other):
				fails.append("%s: название налезает на шапку" % label)
		book.start_rename()
		await wait(0.05)
		var e: Rect2 = Rect2(book.name_edit.position, book.name_edit.size)
		if not win.encloses(e):
			fails.append("%s: строка ввода за краем окна %s" % [label, str(e)])
		if UI.touch_on and e.size.y < 43.5:
			fails.append("%s: строка ввода низкая для пальца (%.0f)" % [label, e.size.y])
		book.cancel_rename()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	ok("на четырёх экранах название и строка ввода — в окне и не налезают на кнопки", fails.is_empty(),
			"; ".join(fails.slice(0, 4)))
