class_name LightScreen
extends MachineBase
## Экран (docs/logic.md, «Экран») — знакоместо 8×8 точек, как у старых компьютеров. Экраны,
## поставленные вплотную, — один большой экран: строка, табло, стена любой формы.
##
## Что на нём — решает игрок:
##   * E — окно (ScreenPanel): буквы с клавиатуры или с палитры, рисунок по точкам, семь цветов;
##   * свет — печатная машинка: две вспышки подряд — один знак (7 цветов × 7 цветов = 49 знаков,
##     char_at). Лучи складываются по всему экрану: два луча разом — смешанный цвет. Знак встаёт
##     в место курсора, курсор едет дальше; место кончилось — строка сдвигается. Луч сверху
##     стирает всё.
##
## Печать считает хозяин мира (одиночная — сам): точки, цвет и курсор приходят клиенту net_state.
## Окно меняет экран командой (InvOp.NEURON, как окно нейрона). Слова на экране видят все,
## поэтому в сети они проходят фильтр чата (tame_words), а где чат — только готовые фразы, буквы
## не показываются вовсе (shown).

const SIZE: int = 8
## Точка на блоке, px.
const DOT: float = 2.0
## Больше экранов в одно табло не складывается.
const GROUP_MAX: int = 128
## Вторая вспышка опоздала — знак начинается заново (тактов логики).
const FLASH_WAIT: int = 5 * Balance.LOGIC_HZ

## Знаки световой печати: строка таблицы — первая вспышка, столбец — вторая (по 7).
const TABLES: Array[String] = ["АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ0123456789 .!?-:",   # i18n: нет — таблица знаков
		"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .!?-:,+=/<>♥"]
## Все знаки шрифта: номер знака — место в этой строке (команда ACT_CHAR).
const CHARS: String = "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ0123456789 .!?-:ABCDEFGHIJKLMNOPQRSTUVWXYZ,+=/<>♥()*%"   # i18n: нет — таблица знаков
## Шрифт 5×7: по семь строк на знак, строка — пять точек одним знаком 0–9 A–V.
const FONT: String = "EHHVHHHVGGUHHUUHHUHHUVGGGGGG6AAAAVHVGGUGGVA0VGUGVLLE4ELLEH161HEHHJLPHHE0HJLPHHIKOKIH799999HHRLLHHH" \
		+ "HHHVHHHEHHHHHEVHHHHHHUHHUGGGEHGGGHEV444444HHHF1HE4ELLLE4HHA4AHHIIIIIV1HHHF111LLLLLLVLLLLLV1O88E99E" \
		+ "HHHPLLPGGGUHHUEH171HEILLTLLIFHHF59HEHJLPHE4C4444EEH1248VV2421HE26AIV22VGU11HE68GUHHEV124444EHHEHHE" \
		+ "EHHF12C000000000000CC4444404EH12404000V0000CC0CC0EHHVHHHUHHUHHUEHGGGHEUHHHHHUVGGUGGVVGGUGGGEHGNHHE" \
		+ "HHHVHHHE44444E72222ICHIKOKIHGGGGGGVHRLLHHHHPLJHHHEHHHHHEUHHUGGGEHHHLIDUHHUKIHFGGE11UV444444HHHHHHE" \
		+ "HHHHHA4HHHLLRHHHA4AHHHHA4444V1248GV0000CC8044V44000V0V0011248GG248G84284212480AVVVE424888428422248" \
		+ "04LEL40OP248J3"
const DIGITS32: String = "0123456789ABCDEFGHIJKLMNOPQRSTUV"
## Русские и латинские буквы с одним рисунком (фильтр читает экран обоими способами).
const TWIN_RU: String = "АВЕКМНОРСТХ"   # i18n: нет — таблица знаков
const TWIN_LA: String = "ABEKMHOPCTX"
## Буквы других языков — к той же букве без значка.
const FOLD: Dictionary = {"ÁÀÂÃÄÅ": "A", "ÇĆ": "C", "ÉÈÊË": "E", "ÍÌÎÏİ": "I", "ÑŃ": "N", "ÓÒÔÕÖ": "O",
		"ÚÙÛÜ": "U", "ĞĢ": "G", "ŞŚ": "S", "Ý": "Y", "¡": "!", "¿": "?", "—–−_": "-", ";": ":", "’'\"`": " "}

## Команды окна (InvOp.NEURON: act, arg).
const ACT_CHAR: int = 1     ## arg — номер знака в CHARS
const ACT_COLOR: int = 2    ## arg — цвет 1..7; +8 — всему экрану
const ACT_DOT: int = 3      ## arg — номер точки 0..63; +64 — зажечь
const ACT_CLEAR: int = 4    ## arg — 0: это место, 1: весь экран
const ACT_ABC: int = 5      ## arg — таблица световой печати: 0 — русская, 1 — латинская
const ACT_CURSOR: int = 6   ## печатать отсюда
const ACT_ROW: int = 16     ## 16..23 — строка точек целиком (arg — восемь точек)
const NO_TEXT: String = "Здесь в чате только готовые фразы — букв на экране нет. Рисуй точками!"   # i18n: таблица

## Точки: байт на строку, старший бит — слева.
var dots: PackedByteArray = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
var color: int = Beams.W
## Таблица световой печати (одна на весь экран).
var abc: int = 0
## У первого экрана табло (head): куда встанет следующий знак и цвет первой вспышки.
var cursor: int = 0
var first: int = 0
## Сколько знаков напечатано светом (проверки).
var typed: int = 0

var _in: int = 0
var _in_now: int = 0
var _top: bool = false
var _top_now: bool = false
var _acc: int = 0
## Свет горел ещё до постановки или загрузки — это не вспышка.
var _hold: bool = false
var _top_was: bool = false
var _primed: bool = false
var _rebuilt: bool = false
var _first_until: int = 0
## Хозяин мира: слова на экране ещё не прошли фильтр.
var _tame_due: bool = true

## Экран поставили или сняли — табло у всех собирается заново.
static var _rev: int = 0
var _group: Array = []
var _group_rev: int = -1
var _drawn_rev: int = -1

static var _glyphs: Array = []
static var _by_dots: Dictionary = {}
static var _back: ImageTexture = null


func _init() -> void:
	kind = "Screen"
	z_index = 3
	beam_passer = true
	beam_logic = true


func _enter_tree() -> void:
	_rev += 1


func _exit_tree() -> void:
	_rev += 1


# ------------------------------------------------------------------ ТАБЛО
## Экраны табло по порядку чтения: сверху вниз, слева направо.
func group() -> Array:
	if _group_rev == _rev and not _group.is_empty():
		return _group
	var found: Dictionary = {cell: self}
	var queue: Array[Vector2i] = [cell]
	while not queue.is_empty() and found.size() < GROUP_MAX:
		var c: Vector2i = queue.pop_front()
		for d in 4:
			var n: Vector2i = c + Beams.DIR[d]
			if found.has(n) or found.size() >= GROUP_MAX:
				continue
			var s: LightScreen = at(n)
			if s != null:
				found[n] = s
				queue.append(n)
	var cells: Array = found.keys()
	cells.sort_custom(before)
	_group = []
	for c in cells:
		_group.append(found[c])
	_group_rev = _rev
	return _group


static func at(c: Vector2i) -> LightScreen:
	var m = World.machines.get(c)
	if m is LightScreen and is_instance_valid(m) and not (m as Node).is_queued_for_deletion():
		return m
	return null


static func before(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)


func head() -> LightScreen:
	return group()[0]


## Место этого экрана в табло.
func place() -> int:
	return group().find(self)


## Что написано на табло; пустое место и рисунок — пробел. Строки табло разделяет sep.
func text(sep: String = " ") -> String:
	var out: String = ""
	var y: int = head().cell.y
	for s in group():
		if s.cell.y != y:
			y = s.cell.y
			out += sep
		var ch: String = letter(s.dots)
		out += ch if ch != "" else " "
	return out


# ------------------------------------------------------------------ ШРИФТ
static func _load_font() -> void:
	if not _glyphs.is_empty():
		return
	for i in CHARS.length():
		var g: PackedByteArray = PackedByteArray()
		g.resize(SIZE)
		for y in 7:
			g[y] = DIGITS32.find(FONT[i * 7 + y]) << 2
		_glyphs.append(g)
		var key: String = g.hex_encode()
		if not _by_dots.has(key):
			_by_dots[key] = CHARS[i]


static func glyph(i: int) -> PackedByteArray:
	_load_font()
	return _glyphs[clampi(i, 0, CHARS.length() - 1)]


## Какой знак нарисован: "" — рисунок. Нижняя строка (под буквой) не важна.
static func letter(d: PackedByteArray) -> String:
	_load_font()
	var g: PackedByteArray = d.duplicate()
	g[SIZE - 1] = 0
	return String(_by_dots.get(g.hex_encode(), ""))


## Буква ли это (цифры и знаки — не слова).
static func is_word(ch: String) -> bool:
	return ch != "" and ch.to_upper() != ch.to_lower()


## Номер знака, который набрали на клавиатуре (−1 — такого в шрифте нет).
static func index_of(ch: String) -> int:
	var up: String = ch.to_upper()
	if up.length() != 1:
		return -1
	for keys in FOLD:
		if String(keys).contains(up):
			up = FOLD[keys]
	return CHARS.find(up)


## Знак световой печати: вспышки a и b (цвета 1..7), таблица table.
static func char_at(table: int, a: int, b: int) -> String:
	return TABLES[clampi(table, 0, 1)][(clampi(a, 1, 7) - 1) * 7 + clampi(b, 1, 7) - 1]


## Две вспышки для знака ([] — в таблице его нет): обратное к char_at.
static func flashes(table: int, ch: String) -> Array[int]:
	var i: int = TABLES[clampi(table, 0, 1)].find(ch)
	if i < 0:
		return []
	return [i / 7 + 1, i % 7 + 1]


# ------------------------------------------------------------------ ЛУЧ
func beam_reset_inputs() -> void:
	_in = _in_now
	_in_now = 0
	_top = _top_now
	_top_now = false
	_rebuilt = true


## Луч гаснет в экране: сбоку и снизу — печать, сверху — стереть.
func beam_pass(in_dir: int, c: int) -> Array:
	if in_dir == 1:
		_top_now = _top_now or (c & 7) != 0
	else:
		_in_now |= c & 7
	return []


func logic_step(tick: int) -> void:
	if _drawn_rev != _rev:
		_drawn_rev = _rev
		queue_redraw()
	if not Net.is_authority() or head() != self:
		return
	var light: int = 0
	var top: bool = false
	for s in group():
		light |= s._in
		top = top or s._top
	if not _primed:
		if _rebuilt:
			_primed = true
			_hold = light != 0
			_top_was = top
		return
	if top and not _top_was:
		clear_all()
	_top_was = top
	if light != 0:
		_acc |= light
	elif _acc != 0:
		if not _hold:
			flash(_acc, tick)
		_acc = 0
		_hold = false
	if first != 0 and tick >= _first_until and light == 0:
		_set_first(0)
	if _tame_due and Net.is_online():
		tame_words()


## Вспышка кончилась: первая — запомнить, вторая — напечатать знак.
func flash(c: int, tick: int) -> void:
	if first == 0:
		_first_until = tick + FLASH_WAIT
		_set_first(c)
		return
	var ch: String = char_at(abc, first, c)
	_set_first(0)
	typed += 1
	type_char(CHARS.find(ch))


func _set_first(c: int) -> void:
	first = c
	for s in group():
		s.queue_redraw()


## Напечатать знак у курсора; табло кончилось — строка едет на одно место.
func type_char(i: int) -> void:
	var g: Array = group()
	if cursor >= g.size():
		for k in g.size() - 1:
			g[k].set_dots(g[k + 1].dots)
		cursor = g.size() - 1
	g[cursor].set_dots(glyph(i))
	cursor += 1


# ------------------------------------------------------------------ СОДЕРЖИМОЕ
func set_dots(d: PackedByteArray) -> void:
	if d.size() != SIZE or d == dots:
		return
	dots = d.duplicate()
	head()._tame_due = true
	queue_redraw()


func has_dot(i: int) -> bool:
	return (dots[(i >> 3) & 7] >> (7 - (i & 7))) & 1 == 1


func set_dot(i: int, on: bool) -> void:
	var d: PackedByteArray = dots.duplicate()
	var bit: int = 1 << (7 - (i & 7))
	var y: int = (i >> 3) & 7
	d[y] = (d[y] | bit) if on else (d[y] & ~bit)
	set_dots(d)


func set_color(c: int) -> void:
	color = clampi(c, 1, 7)
	queue_redraw()


func clear_all() -> void:
	var h: LightScreen = head()
	for s in group():
		s.set_dots(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	h.cursor = 0
	h._set_first(0)


func set_abc(v: int) -> void:
	for s in group():
		s.abc = v & 1


## Команда окна у хозяина мира. Ответ — для строки окна.
func net_cmd(_p, act: int, arg: int) -> String:
	match act:
		ACT_CHAR:
			if arg < 0 or arg >= CHARS.length():
				return ""
			if is_word(CHARS[arg]) and not NetChat.free_text():
				return NO_TEXT
			set_dots(glyph(arg))
			head().cursor = place() + 1
		ACT_COLOR:
			if (arg & 8) != 0:
				for s in group():
					s.set_color(arg & 7)
			else:
				set_color(arg & 7)
		ACT_DOT:
			set_dot(arg & 63, (arg & 64) != 0)
		ACT_CLEAR:
			if arg == 1:
				clear_all()
			else:
				set_dots(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
		ACT_ABC:
			set_abc(arg)
		ACT_CURSOR:
			head().cursor = place()
		_:
			if act >= ACT_ROW and act < ACT_ROW + SIZE:
				var d: PackedByteArray = dots.duplicate()
				d[act - ACT_ROW] = arg & 0xFF
				set_dots(d)
	return ""


## Команда из окна: хозяин и одиночная — сразу, клиент — хозяину (InvOp.NEURON). cb(текст).
func command(p, act: int, arg: int, cb: Callable = Callable()) -> void:
	if Net.is_authority():
		var said: String = Tr.shown(net_cmd(p, act, arg))
		if cb.is_valid():
			cb.call(said)
		return
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": act, "arg": arg},
			func(_ok: bool, reason: String) -> void:
				if cb.is_valid():
					cb.call(reason))


# ------------------------------------------------------------------ СЛОВА В СЕТИ
## Точки, которые можно показать здесь: где чат — только готовые фразы, букв нет.
func shown() -> PackedByteArray:
	if is_word(letter(dots)) and not NetChat.free_text():
		return PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
	return dots


## Чисты ли слова: табло читаем по-русски и латиницей, строки — слитно и врозь.
static func words_ok(rows: Array) -> bool:
	for sep in [" ", ""]:
		var s: String = sep.join(PackedStringArray(rows))
		var la: String = s
		for i in TWIN_RU.length():
			la = la.replace(TWIN_RU[i], TWIN_LA[i])
		if not ChatFilter.is_clean(s) or not ChatFilter.is_clean(la):
			return false
	return true


## Хозяин мира в сети: грубое слово становится «МЯУ», как в чате; не помогло — буквы гаснут.
func tame_words() -> void:
	_tame_due = false
	if words_ok(text("\n").split("\n")):
		return
	var g: Array = group()
	var from: int = 0
	while from < g.size():
		var to: int = from
		var word: String = ""
		while to < g.size() and letter(g[to].dots).strip_edges() != "" \
				and (to == from or g[to].cell == g[to - 1].cell + Vector2i(1, 0)):
			word += letter(g[to].dots)
			to += 1
		if word != "" and not words_ok([word]):
			for k in range(from, to):
				g[k].set_dots(glyph(CHARS.find("МЯУ!"[mini(k - from, 3)])))   # i18n: нет — знаки шрифта
		from = maxi(to, from + 1)
	if not words_ok(text("\n").split("\n")):
		for s in g:
			if letter(s.dots) != "":
				s.set_dots(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	_tame_due = false


## Клетки схемы из чужих рук (SchemeBook.tame): грубые слова и — если своего текста здесь
## нет — любые буквы с экранов уходят, рисунки остаются.
static func tame_cells(cells: Array, free: bool) -> void:
	var by_cell: Dictionary = {}
	for c in cells:
		if int(c[2]) == IDs.I.SCREEN:
			by_cell[Vector2i(int(c[0]), int(c[1]))] = c
	if by_cell.is_empty():
		return
	var order: Array = by_cell.keys()
	order.sort_custom(before)
	var rows: Array = [""]
	var last: Vector2i = order[0]
	for at_cell in order:
		if at_cell.y != last.y:
			rows.append("")
		elif at_cell.x > last.x + 1:
			rows[-1] += " "
		last = at_cell
		var got: Array = unpacked(int(by_cell[at_cell][4]), int(by_cell[at_cell][5]))
		var ch: String = letter(got[0]) if not got.is_empty() else ""
		rows[-1] += ch if ch != "" else " "
	var ok: bool = words_ok(rows)
	if free and ok:
		return
	for at_cell in order:
		var c: Array = by_cell[at_cell]
		var got: Array = unpacked(int(c[4]), int(c[5]))
		if got.is_empty():
			continue
		var ch: String = letter(got[0])
		if is_word(ch) or (not ok and ch != ""):
			c[4] = 0
			c[5] = PACKED | (int(got[2]) << 35) | (int(got[1]) << 32)


# ------------------------------------------------------------------ СХЕМА
## Содержимое экрана — направление и режим клетки схемы (GhostPlan, SchemeCode): верхние четыре
## строки — направление, нижние, цвет и таблица — режим. Число до 2^53: проходит через JSON.
const PACKED: int = 1 << 40


static func pack_top(d: PackedByteArray) -> int:
	return (d[0] << 24) | (d[1] << 16) | (d[2] << 8) | d[3]


static func pack_rest(d: PackedByteArray, c: int, table: int) -> int:
	return PACKED | ((table & 1) << 35) | ((c & 7) << 32) | (d[4] << 24) | (d[5] << 16) | (d[6] << 8) | d[7]


## [точки, цвет, таблица]; [] — содержимого в клетке нет.
static func unpacked(top: int, rest: int) -> Array:
	if top < 0 or top > 0xFFFFFFFF or rest < PACKED or rest >= PACKED << 1:
		return []
	var d: PackedByteArray = PackedByteArray()
	for v in [top, rest]:
		for k in [24, 16, 8, 0]:
			d.append((v >> k) & 0xFF)
	return [d, maxi(1, (rest >> 32) & 7), (rest >> 35) & 1]


func unpack(top: int, rest: int) -> bool:
	var got: Array = unpacked(top, rest)
	if got.is_empty():
		return false
	set_dots(got[0])
	set_color(int(got[1]))
	abc = int(got[2])
	return true


## Клиент построил экран по схеме: то же — командами окна.
static func send_setup(c: Vector2i, top: int, rest: int) -> void:
	var got: Array = unpacked(top, rest)
	if got.is_empty():
		return
	var acts: Array = [[ACT_COLOR, int(got[1])], [ACT_ABC, int(got[2])]]
	for y in SIZE:
		if int(got[0][y]) != 0:
			acts.append([ACT_ROW + y, int(got[0][y])])
	for a in acts:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(c), "act": a[0], "arg": a[1]})


## Точки слева направо наоборот (Sketches: набросок зеркалом).
static func mirrored(d: Array) -> Array:
	var out: Array = []
	for v in d:
		var r: int = 0
		for k in SIZE:
			r |= ((int(v) >> k) & 1) << (7 - k)
		out.append(r)
	return out


# ------------------------------------------------------------------ ВИД
func logic_hint() -> String:
	return tr("Экран · [E] — написать и нарисовать · свет печатает буквы")


## Погашенная матрица: тёмное стекло с еле заметными точками.
static func back() -> ImageTexture:
	if _back == null:
		var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(C_SCREEN)
		for y in SIZE:
			for x in SIZE:
				img.set_pixel(x * 2, y * 2, C_SCREEN.lightened(0.07))
		_back = ImageTexture.create_from_image(img)
	return _back


## Точки d цветом col в квадрате со стороной точки px от угла at_pos; соседние — одним куском.
static func draw_dots(ci: CanvasItem, at_pos: Vector2, d: PackedByteArray, px: float, col: Color) -> void:
	for y in SIZE:
		var x: int = 0
		while x < SIZE:
			var from: int = x
			while x < SIZE and (d[y] >> (7 - x)) & 1 == 1:
				x += 1
			if x > from:
				ci.draw_rect(Rect2(at_pos + Vector2(from, y) * px, Vector2(float(x - from) * px, px)), col)
			x += 1


func _draw() -> void:
	if has_meta("icon"):
		_draw_body(BODY, true, false)
		draw_rect(Rect2(-7.0, -7.0, 14.0, 14.0), C_SCREEN)
		draw_dots(self, Vector2(-8.0, -7.0), glyph(0), DOT, Beams.COLOR[Beams.G])
		return
	draw_texture(back(), Vector2(-8.0, -8.0))
	draw_dots(self, Vector2(-8.0, -8.0), shown(), DOT, Beams.COLOR[color & 7])
	# Рамка — только по краю всего табло: между соседями матрица сплошная.
	for d in 4:
		if at(cell + Beams.DIR[d]) != null:
			continue
		var r: Rect2 = [Rect2(8.0, -9.0, 1.0, 18.0), Rect2(-9.0, 8.0, 18.0, 1.0),
				Rect2(-9.0, -9.0, 1.0, 18.0), Rect2(-9.0, -9.0, 18.0, 1.0)][d]
		draw_rect(r, C_METAL if d == 3 else C_METAL_D)
	# Первая вспышка принята: черта её цвета под местом, куда встанет знак.
	var h: LightScreen = head()
	if h.first != 0 and place() == mini(h.cursor, group().size() - 1):
		draw_rect(Rect2(-6.0, 6.0, 12.0, 2.0), Beams.COLOR[h.first & 7])


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["dots"] = Array(dots)
	d["color"] = color
	d["abc"] = abc
	d["cursor"] = cursor
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var v = d.get("dots", [])
	if v is Array and (v as Array).size() == SIZE:
		for y in SIZE:
			dots[y] = int(v[y]) & 0xFF
	color = clampi(int(d.get("color", color)), 1, 7)
	abc = int(d.get("abc", abc)) & 1
	cursor = clampi(int(d.get("cursor", cursor)), 0, GROUP_MAX)
	first = 0
	_acc = 0
	_primed = false
	_rebuilt = false
	_tame_due = true
	_rev += 1
	queue_redraw()


## Хвост: восемь строк точек · цвет и таблица · цвет первой вспышки · курсор.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append_array(shown())
	b.append(color | (abc << 3))
	b.append(first)
	b.append(cursor & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + SIZE + 3:
		return -1
	dots = b.slice(o, o + SIZE)
	color = maxi(1, int(b[o + SIZE]) & 7)
	abc = (int(b[o + SIZE]) >> 3) & 1
	first = int(b[o + SIZE + 1]) & 7
	cursor = int(b[o + SIZE + 2])
	for s in group():
		s.queue_redraw()
	return o + SIZE + 3
