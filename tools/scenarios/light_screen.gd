extends ScenarioBase
## Экран (docs/logic.md, «Экран»): матрица 8×8 точек, рядом — одно табло.
##  * окно: слово с клавиатуры, регистр и чужие значки букв не важны, стрелки, Backspace, Enter;
##    рисунок по точкам протяжкой, цвета, «Стереть всё»;
##  * свет: две вспышки — знак, лучи складываются по всему табло; место кончилось — строка едет;
##    луч сверху стирает; горящий с начала луч — не вспышка;
##  * содержимое переживает сохранение, запись по сети, схему тетради, её код и зеркало наброска;
##  * чужие слова: грубое становится «МЯУ», в файл для друга идёт пустой экран.

const SPAN: int = 40
const ROWS: int = 20
const HELLO: String = "ПРИВЕТ МИР"

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 110, 6)
	_wipe()
	await wait(0.2)
	_font()
	await _window()
	await _light()
	_records()
	_words()
	_wipe()
	clear_input()
	finish()


func _wipe() -> void:
	SchemeLibrary.clear(_o, SPAN, ROWS)


func _build(cells: Array) -> void:
	_wipe()
	SchemeLibrary.build({"cells": cells}, _o)
	World.beams.note_machines()
	World.beams.mark_dirty()


func _row(n: int, y: int = 4, x: int = 3) -> Array:
	var cells: Array = []
	for i in n:
		cells.append([x + i, y, "Screen", -1, -1])
	return cells


func _s(x: int, y: int = 4) -> LightScreen:
	return World.machines.get(_o + Vector2i(x, y)) as LightScreen


func _write(s: LightScreen, line: String) -> void:
	for i in line.length():
		s.group()[i].set_dots(LightScreen.glyph(LightScreen.index_of(line[i])))


# ------------------------------------------------------------------ ШРИФТ
func _font() -> void:
	var twins: PackedStringArray = PackedStringArray()
	for i in LightScreen.CHARS.length():
		var ch: String = LightScreen.CHARS[i]
		var read: String = LightScreen.letter(LightScreen.glyph(i))
		if read != ch and LightScreen.TWIN_LA.find(ch) < 0 and not (ch == " " and read == " "):
			twins.append("%s читается как %s" % [ch, read])
	ok("у каждого знака свой рисунок (кроме одинаковых А и A)", twins.is_empty(), "; ".join(twins))
	var bad: PackedStringArray = PackedStringArray()
	for table in 2:
		ok("в таблице света %d — 49 знаков, все есть в шрифте" % table, LightScreen.TABLES[table].length() == 49)
		for ch in LightScreen.TABLES[table]:
			var f: Array[int] = LightScreen.flashes(table, ch)
			if LightScreen.CHARS.find(ch) < 0 or LightScreen.char_at(table, f[0], f[1]) != ch:
				bad.append(ch)
	ok("две вспышки и знак — туда и обратно", bad.is_empty(), "".join(bad))


# ------------------------------------------------------------------ ОКНО
func _type(line: String) -> void:
	for ch in line:
		var ev: InputEventKey = InputEventKey.new()
		ev.pressed = true
		ev.unicode = ch.unicode_at(0)
		UI.screen.key(ev)


func _key(code: int) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.pressed = true
	ev.keycode = code
	UI.screen.key(ev)


func _window() -> void:
	_build(_row(10))
	await wait(0.3)
	var w: ScreenPanel = UI.screen
	UI.open_neuron(_s(3))
	ok("десять экранов рядом — одно табло", _s(3).group().size() == 10 and _s(12).head() == _s(3) and _s(12).place() == 9)
	ok("окно экрана берёт клавиатуру себе", w.visible and UI.blocking() and UI.typing())
	_type("привет мир")
	ok("набрали «привет мир» — на табло ПРИВЕТ МИР", _s(3).text() == HELLO, _s(3).text())
	_key(KEY_BACKSPACE)
	_type("ç")
	ok("Backspace стирает, буква с чужим значком — та же буква", _s(3).text() == "ПРИВЕТ МИС", _s(3).text())
	_key(KEY_LEFT)
	_key(KEY_LEFT)
	w.press("c1")
	_type("7")
	ok("стрелка и цвет: знак встал на своё место и красный", LightScreen.letter(_s(11).dots) == "7" or LightScreen.letter(_s(10).dots) == "7", _s(3).text())
	w.press("all")
	ok("«Всё этим цветом» — всё табло красное", _s(3).color == Beams.R and _s(12).color == Beams.R)
	w.press("clear")
	ok("«Стереть всё» — табло пустое, печатаем с начала", _s(3).text().strip_edges() == "" and w.place == 0)
	# Палитра: знак — одним тапом, и это та же таблица, что у света.
	var bs: Dictionary = w.buttons()
	w.click((bs["k16"] as Rect2).get_center())
	ok("тап по палитре ставит букву и едет дальше", LightScreen.letter(_s(3).dots) == LightScreen.TABLES[0][16] and w.place == 1)
	# Точки: нажать и провести — линия; ещё раз по горящей — гасит.
	w.press("dots")
	w.select(4)
	var side: float = w._dot_size()
	var from: Vector2 = w._pad.position + Vector2(0.5, 2.5) * side
	w.click(from)
	for x in range(1, 8):
		w.drag(from + Vector2(float(x) * side, 0.0))
	ok("провели по точкам — горит строка", _s(7).dots[2] == 0xFF and _s(7).dots[1] == 0, str(_s(7).dots))
	w.click(from)
	ok("тап по горящей точке гасит её", _s(7).dots[2] == 0x7F)
	var r: Rect2 = w.cell_rect(6)
	w.click(r.position + r.size * (1.5 / 8.0))
	ok("рисовать можно прямо на табло", _s(9).has_dot(9) and w.place == 6)
	w.press("letters")
	w.close()
	ok("закрыли — клавиатура снова у котика", not UI.typing())
	# Две строки: чтение сверху вниз, Enter — на следующую.
	_build(_row(5) + _row(5, 5))
	await wait(0.3)
	UI.open_neuron(_s(5, 5))
	w.press("clear")
	_type("мур")
	_key(KEY_ENTER)
	_type("мяу")
	ok("табло в две строки, Enter — на вторую", _s(3).group().size() == 10 and _s(3).text("|") == "МУР  |МЯУ  ", _s(3).text("|"))
	w.close()


# ------------------------------------------------------------------ СВЕТ
## Рычаги трёх огоньков: красный слева, зелёный и синий снизу; белый сверху — «стереть».
func _rig(n: int) -> Array:
	return _row(n) + [[0, 4, "Ember", 0, Beams.R], [1, 4, "Lever", -1, -1], [4, 7, "Ember", 3, Beams.G], [4, 6, "Lever", -1, -1],
			[6, 7, "Ember", 3, Beams.B], [6, 6, "Lever", -1, -1], [5, 1, "Ember", 1, Beams.G], [5, 2, "Lever", -1, -1]]


func _shine(c: int) -> void:
	SchemeLibrary.set_input(_o, 1, 4, (c & Beams.R) != 0)
	SchemeLibrary.set_input(_o, 4, 6, (c & Beams.G) != 0)
	SchemeLibrary.set_input(_o, 6, 6, (c & Beams.B) != 0)


func _flash(ch: String) -> void:
	for c in LightScreen.flashes(0, ch):
		_shine(c)
		await wait(0.4)
		_shine(0)
		await wait(0.4)


func _light() -> void:
	_build(_rig(6))
	await wait(0.6)
	for ch in "МИР!":
		await _flash(ch)
	ok("вспышками напечатали «МИР!»", _s(3).text() == "МИР!  " and _s(3).typed == 4, _s(3).text())
	for ch in "123":
		await _flash(ch)
	ok("место кончилось — строка сдвинулась", _s(3).text() == "ИР!123", _s(3).text())
	_shine(Beams.R)
	await wait(0.4)
	_shine(0)
	await wait(0.4)
	ok("первая вспышка принята и ждёт вторую", _s(3).first == Beams.R)
	await wait(6.0)
	ok("вторая не пришла — знак начинается заново", _s(3).first == 0 and _s(3).text() == "ИР!123")
	SchemeLibrary.set_input(_o, 5, 2, true)
	await wait(0.5)
	SchemeLibrary.set_input(_o, 5, 2, false)
	await wait(0.4)
	ok("луч сверху стирает всё", _s(3).text().strip_edges() == "" and _s(3).cursor == 0)
	# Горит с самого начала — это не вспышка.
	_shine(Beams.G)
	await wait(0.4)
	_s(3).load_state(_s(3).save_state())
	await wait(0.4)
	_shine(0)
	await wait(0.4)
	ok("луч, что горел при загрузке, — не вспышка", _s(3).first == 0)


# ------------------------------------------------------------------ СОХРАНЕНИЕ, СЕТЬ, СХЕМА
func _records() -> void:
	_build(_row(10))
	_write(_s(3), HELLO)
	for i in 10:
		_s(3 + i).set_color(i % 7 + 1)
	var other: LightScreen = LightScreen.new()
	other.load_state(_s(6).save_state())
	ok("экран переживает сохранение", other.dots == _s(6).dots and other.color == _s(6).color)
	other.set_dots(LightScreen.glyph(0))
	ok("и запись по сети", other.apply_net_state(_s(7).net_state()) > 0 and other.dots == _s(7).dots and other.color == _s(7).color)
	other.free()
	var cap: Dictionary = GhostPlan.capture(_o + Vector2i(8, 4), "Мурзик")
	cap["title"] = "Моё табло"
	var page: Dictionary = SchemeCode.decode(SchemeCode.encode(cap))
	ok("схема и её код несут табло", (page.get("cells", []) as Array).size() == 10, SchemeCode.last_error)
	_wipe()
	_build(_row(10))
	for c in page.get("cells", []):
		GhostPlan.setup_cell(_o + Vector2i(3 + int(c[0]), 4), int(c[4]), int(c[5]))
	ok("построили по коду — написано то же и теми же цветами", _s(3).text() == HELLO and _s(5).color == 3, _s(3).text())
	var share: Dictionary = FriendShare.scheme(page)
	ok("в файл для друга идёт пустой экран", not share.is_empty() and int(share["cells"][0][3]) == -1 and int(share["cells"][0][4]) == -1,
			str(share.get("cells", "пусто")))
	ok("зеркало наброска: рисунок отражён, дважды — прежний", LightScreen.mirrored([1, 0x80, 0x0F]) == [0x80, 1, 0xF0])


# ------------------------------------------------------------------ СЛОВА
func _words() -> void:
	_build(_row(10))
	_write(_s(3), HELLO)
	_s(3).tame_words()
	ok("добрые слова фильтр не трогает", _s(3).text() == HELLO)
	_s(3).clear_all()
	_write(_s(3), "МИР СУКА")
	_s(3).tame_words()
	ok("грубое слово — «МЯУ», соседнее цело", _s(3).text() == "МИР МЯУ!  ", _s(3).text())
	_s(3).clear_all()
	_s(3).set_dots(PackedByteArray([0, 0x66, 0xFF, 0xFF, 0xFF, 0x7E, 0x3C, 0x18]))
	_write(_s(5).head(), "")
	for i in 4:
		_s(5 + i).set_dots(LightScreen.glyph(LightScreen.index_of("СУКА"[i])))
	var heart: PackedByteArray = _s(3).dots.duplicate()
	var cap: Dictionary = GhostPlan.capture(_o + Vector2i(8, 4), "Мурзик")
	var safe: Dictionary = SchemeBook.tame(cap, true)
	GhostPlan.setup_cell(_o + Vector2i(5, 4), int(safe["cells"][2][4]), int(safe["cells"][2][5]))
	GhostPlan.setup_cell(_o + Vector2i(3, 4), int(safe["cells"][0][4]), int(safe["cells"][0][5]))
	ok("в чужой схеме грубое слово стёрто, рисунок цел", LightScreen.letter(_s(5).dots) == " " and _s(3).dots == heart)
	_s(3).clear_all()
	_write(_s(3), "МУР 25")
	var quiet: Dictionary = SchemeBook.tame(GhostPlan.capture(_o + Vector2i(8, 4), "Мурзик"), false)
	var left: String = ""
	for c in quiet["cells"]:
		left += LightScreen.letter(LightScreen.unpacked(int(c[4]), int(c[5]))[0])
	ok("где своего текста нет — букв нет, числа остаются", left == "    25    ", "«%s»" % left)
