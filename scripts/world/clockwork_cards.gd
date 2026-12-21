class_name ClockworkCards
extends RefCounted
## Перфокарты заводного котика (ADR-008 § 3.7, docs/clockwork.md): лента пульта, которую
## можно сохранить, показать другим и загрузить в любой пульт.
##
## Карта — {tape: байты клеток ленты, by: кто записал, name: название}. Название есть только
## у карт хозяина мира (их пишет автор файла мира); карту игрока зовут по номеру — свой текст
## игрока к другим детям не идёт (как у схем тетради). У карты своё лицо: дырочки — двоичный
## код клеток ленты, колонка на клетку (draw).
##
##   * «Мои карты» — в профиле игрока, из мира в мир (mine, save_mine);
##   * «Карты этого мира» — Game.world_cards: сохранение мира и сеть, их видят все, кто здесь
##     играет; первыми стоят карты хозяина мира из файла мира (cards);
##   * код карты — одной строкой, «murcard1:» и буквы с цифрами (encode, decode): её отправляют
##     другу и вставляют из буфера обмена.
## Карта годится, только если её ленту котик поймёт: чужие команды и несошедшиеся блоки — не карта.

const PREFIX: String = "murcard1:"
## Своих карт в профиле, карт игроков в мире и карт хозяина мира — не больше: в окне пульта
## список — двенадцать мест.
const MINE_MAX: int = 12
const WORLD_MAX: int = 8
const PACK_MAX: int = 4
const NAME_MAX: int = 20
const BY_MAX: int = 24
const C_PAPER: Color = Color("#F0E4C8")
const C_PAPER_EDGE: Color = Color("#B8A67E")
const C_HOLE: Color = Color("#2A2630")
const C_GUIDE: Color = Color("#D9CBA6")

## Почему decode вернул пусто (для строки окна).
static var last_error: String = ""
## Свои карты, прочитанные из профиля, и прочитаны ли они (mine).
static var _mine: Array = []
static var _mine_read: bool = false


## Карта из профиля, сети или файла мира — только простые поля и лента, которую котик
## поймёт. Битая — {}.
static func clean(v) -> Dictionary:
	if not (v is Dictionary):
		return {}
	var src = (v as Dictionary).get("tape", [])
	if src is String:
		var read: Array = ClockworkConsole.words_to_tape(String(src))
		if String(read[1]) != "":
			return {}
		src = read[0]
	if not (src is Array or src is PackedByteArray):
		return {}
	var cells: Array = []
	for c in src:
		if not (c is int or c is float):
			return {}
		var b: int = ClockworkConsole.cell_byte(int(c))
		if b == 0 or cells.size() >= Balance.CLOCKWORK_TAPE:
			return {}
		cells.append(b)
	if cells.is_empty() or int(ClockworkConsole.parse(PackedByteArray(cells))["why"]) != ClockworkConsole.Why.NONE:
		return {}
	return {"tape": cells, "by": String((v as Dictionary).get("by", "")).strip_edges().left(BY_MAX),
			"name": String((v as Dictionary).get("name", "")).strip_edges().left(NAME_MAX)}


## Карта с лентой пульта m, записал by. {} — лента пуста или блоки в ней не сходятся.
static func of_console(m: ClockworkConsole, by: String) -> Dictionary:
	return clean({"tape": Array(m.tape.slice(0, m.tape_len())), "by": by})


## Та же ли на картах лента.
static func same(a: Dictionary, b: Dictionary) -> bool:
	return a.get("tape", []) == b.get("tape", [1])


## Лента карты словами: «повтори 4, шаг, конец».
static func text(card: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for b in card.get("tape", []):
		out.append(ClockworkConsole.cell_text(int(b)))
	return ", ".join(out)


## То же на языке игрока — для окна пульта: «repeat 4, step, end». В файле мира, в коде карты
## и в сценариях лента пишется словами text().
static func shown_text(card: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for b in card.get("tape", []):
		out.append(ClockworkConsole.cell_shown(int(b)))
	return ", ".join(out)


## Как карту зовут: название из файла мира (на языке игрока, WorldPack.shown) или «Карта N»
## (n — её место в списке с единицы).
static func title(card: Dictionary, n: int) -> String:
	var name: String = String(card.get("name", ""))
	return WorldPack.shown(name) if name != "" else Tr.s("Карта %d") % n


## Добавить карту в список: та же лента уже есть — она переезжает в конец (с новым автором);
## лишние сверх cap уходят с начала. Возвращает место карты в списке.
static func put(list: Array, card: Dictionary, cap: int) -> int:
	var c: Dictionary = clean(card)
	if c.is_empty():
		return -1
	for i in range(list.size() - 1, -1, -1):
		if same(list[i], c):
			# Название хозяина мира остаётся: его карту игрок не переименует.
			if String(c["name"]) == "":
				c["name"] = String((list[i] as Dictionary).get("name", ""))
			list.remove_at(i)
	list.append(c)
	while list.size() > cap:
		list.remove_at(0)
	return list.size() - 1


## Свои карты (только годные). Профиль читается один раз: окно пульта спрашивает список
## каждый кадр, пока он открыт, а файл профиля за это время меняет только save_mine.
static func mine() -> Array:
	if not _mine_read:
		_mine = []
		for v in Profile.read_cards():
			var c: Dictionary = clean(v)
			if not c.is_empty() and _mine.size() < MINE_MAX:
				_mine.append(c)
		_mine_read = true
	return _mine.duplicate()


## Записать свои карты в профиль (негодные и лишние в него не идут).
static func save_mine(list: Array) -> void:
	_mine = []
	for v in list:
		var c: Dictionary = clean(v)
		if not c.is_empty() and _mine.size() < MINE_MAX:
			_mine.append(c)
	_mine_read = true
	Profile.write_cards(_mine)


## Забыть прочитанное: следующий mine() перечитает профиль (сценарии, смена профиля).
static func forget_mine() -> void:
	_mine_read = false


# ------------------------------------------------------------------ КОД КАРТЫ
## Карта → строка кода ("" — карта не годится). В коде только лента: автор — тот, кто вставил.
static func encode(card: Dictionary) -> String:
	var c: Dictionary = clean(card)
	if c.is_empty():
		return ""
	return PREFIX + Marshalls.raw_to_base64(PackedByteArray(c["tape"])).replace("+", "-").replace("/", "_").replace("=", "")


## Строка (или любой текст, в котором есть код) → карта. {} — не получилось, last_error — почему.
static func decode(source: String) -> Dictionary:
	last_error = ""
	var at: int = source.find(PREFIX)
	if at < 0:
		last_error = Tr.s("это не код карты — он начинается с «%s»") % PREFIX
		return {}
	var body: String = ""
	for i in range(at + PREFIX.length(), source.length()):
		var u: int = source.unicode_at(i)
		var ok: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A) \
				or u == 0x2D or u == 0x5F
		if not ok or body.length() > 40:
			break
		body += source[i]
	if body.length() < 2 or body.length() > 40:
		last_error = Tr.s("код оборван — скопируй его целиком")
		return {}
	body = body.replace("-", "+").replace("_", "/")
	while body.length() % 4 != 0:
		body += "="
	var raw: PackedByteArray = Marshalls.base64_to_raw(body)
	var card: Dictionary = clean({"tape": Array(raw)})
	if card.is_empty():
		last_error = Tr.s("на карте лента, которую котик не поймёт")
	return card


# ------------------------------------------------------------------ ЛИЦО КАРТЫ
## Карта картинкой в рамке r: бумага со срезанным уголком. По верху — цветная полоска: клетки
## ленты цветами своих блоков (как лента над пультом), по ней карты отличают с одного взгляда.
## Ниже — шестнадцать колонок по клетке ленты, в колонке восемь мест под дырочки: биты байта
## клетки, младший внизу. lit — карта выбрана: рамка светится цветом edge.
static func draw(canvas: CanvasItem, r: Rect2, card: Dictionary, lit: bool, edge: Color) -> void:
	var cut: float = floorf(minf(r.size.x, r.size.y) * 0.2)
	var shape: PackedVector2Array = PackedVector2Array([r.position + Vector2(cut, 0.0), Vector2(r.end.x, r.position.y),
			r.end, Vector2(r.position.x, r.end.y), r.position + Vector2(0.0, cut)])
	canvas.draw_colored_polygon(shape, C_PAPER)
	var outline: PackedVector2Array = shape.duplicate()
	outline.append(shape[0])
	canvas.draw_polyline(outline, edge if lit else C_PAPER_EDGE, 3.0 if lit else 1.0)
	var cols: int = Balance.CLOCKWORK_TAPE
	var cw: float = floorf((r.size.x - 8.0) / float(cols))
	var band: float = maxf(3.0, floorf(r.size.y * 0.16))
	var ch: float = floorf((r.size.y - 10.0 - band) / 8.0)
	var left: float = r.position.x + floorf((r.size.x - cw * float(cols)) * 0.5)
	var top: float = r.position.y + 4.0 + band + 2.0
	var tape: Array = card.get("tape", [])
	var bytes: PackedByteArray = PackedByteArray(tape)
	var blocks: Dictionary = ClockworkConsole.parse(bytes)
	for x in mini(tape.size(), cols):
		var b: int = int(tape[x])
		# Полоска: клетка блока — его цветом, команда внутри блока — цветом его подчёркивания.
		var paint: Color = ClockworkConsole.cell_fill(bytes, blocks, x, C_HOLE)
		if paint == C_HOLE:
			var hug: Array = ClockworkConsole.cell_bands(bytes, blocks, x)
			for h in hug:
				if (h as Color).a > 0.0:
					paint = h
		var strip: Rect2 = Rect2(left + float(x) * cw, r.position.y + 4.0, cw - 1.0, band)
		if strip.position.x - r.position.x >= cut:
			canvas.draw_rect(strip, paint)
		for bit in 8:
			var at: Rect2 = Rect2(left + float(x) * cw + 1.0, top + float(7 - bit) * ch + 1.0, maxf(1.0, cw - 2.0), maxf(1.0, ch - 2.0))
			if (b >> bit) & 1:
				canvas.draw_rect(at, C_HOLE)
			else:
				canvas.draw_rect(Rect2(at.get_center() - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), C_GUIDE)
