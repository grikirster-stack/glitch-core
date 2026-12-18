class_name Atelier
extends RefCounted
## Ателье (docs/adr/0010-atelier.md): свой рисунок на котике за рыбки. Владелец, 09.12.2026:
## «тратить рыбки на скин — интересно, дети такое предлагали; редактор скинов, за рыбки
## покупать возможность менять какое-то количество пикселей».
##
## Котик рисуется частями, и части двигаются: рисовать «по всему котику» нельзя — пиксель
## уедет вместе с лапой. Рисунок вышивают на том, что движется целиком, — на грудке. Холст —
## W × H клеток, клетка — пиксель котика. Цвет клетки — номер в палитре, 0 — пусто.
##
## Нитки: одна нитка — одна вышитая клетка. Перекрасить вышитую клетку — даром; распороть —
## нитка возвращается. Катушка — SPOOL ниток за рыбки, каждая следующая дороже; первая — в
## подарок: ателье начинается с рисунка, а не с цены. Рисунок и катушки живут в профиле, как
## окрас: из мира в мир.
##
## Нитки света (docs/light-flower.md, ADR-018 § 4.9): за лепестки цветка света котик вшивает в
## нашивку нитку света — клетки её цветов ночью и в шахте не темнеют. Какие нитки есть — маска
## в профиле, рядом с рисунком; по сети она едет в той же записи игрока.
##
## По сети (этап А2): рисунок уходит хосту в приветствии той же записью, что лежит в
## профиле, хост раздаёт его всем в списке игроков. Хозяин игры может рисунки выключить
## (флаг --patterns=off или настройка «Рисунки других котиков» на его устройстве): тогда их
## не видит никто. Та же настройка у игрока прячет чужие рисунки только на его экране.
##
## Avatar грузят и меню, и тесты в режиме --script — без автозагрузок. Этот класс к
## автозагрузкам не обращается.

## Холст грудки: вся ширина тела котика и семь рядов между головой и лапками. Тело выше и
## ниже на ряд, но верхние два ряда закрывают голова и её контур, а нижний — передняя лапка:
## что вышито, то и видно.
const W: int = 8
const H: int = 7
const CELLS: int = W * H
## На столько рядов холст ниже верха тела.
const TOP: int = 2
## Ниток в катушке; столько же — в подарок при первом входе в ателье.
const SPOOL: int = 8
const GIFT: int = SPOOL
## Цена первой катушки и на сколько дороже каждая следующая, рыбок.
const SPOOL_PRICE: int = 10
const SPOOL_STEP: int = 5
## Наряды про запас (ADR-010, А3б; #1335): рисунков на грудке — до OUTFITS. Первый есть у всех,
## следующий открывается за рыбки (OUTFIT_PRICES[k] — цена наряда k, считая с нуля). Носится
## один — выбранный; его же видят товарищи по сети. Нитки общие: вышитая клетка любого наряда
## держит свою нитку, поэтому катушки продаются, пока ниток меньше, чем клеток во всех открытых
## нарядах. Все три целиком — около полутора тысяч рыбок: долгая цель, как «Мастер червей».
const OUTFITS: int = 3
const OUTFIT_PRICES: Array[int] = [0, 100, 200]
## Палитра: номер клетки → цвет. Нулевой — пусто (ткань не вышита).
const PALETTE: Array[Color] = [
	Color(0, 0, 0, 0),
	Color("#F4F0E6"), Color("#1E1A22"), Color("#8C8794"), Color("#E0483E"),
	Color("#F08A2E"), Color("#F2D03B"), Color("#8ED443"), Color("#3E9E55"),
	Color("#2FB5A8"), Color("#5CC3F0"), Color("#3E6FD8"), Color("#7B4BC8"),
	Color("#F07AB0"), Color("#8E623E"), Color("#F4C89A"),
]
# i18n: таблица
const PALETTE_NAMES: Array[String] = ["ластик", "белый", "чёрный", "серый", "красный", "оранжевый", "жёлтый",
		"салатовый", "зелёный", "бирюзовый", "голубой", "синий", "фиолетовый", "розовый", "коричневый", "персиковый"]
## Нитки света: номер нитки — маска цвета луча её лепестка (красная 1, зелёная 2, жёлтая 3,
## синяя 4, пурпурная 5, голубая 6, белая 7), радужная — LIGHT_RAINBOW. Что есть у котика —
## маска: бит (номер − 1), light_bit.
const LIGHT_KINDS: int = 8
const LIGHT_RAINBOW: int = 8
## Какие цвета палитры зажигает нитка (индекс — номер нитки): свой цвет и его сосед по
## палитре. Радужная зажигает весь рисунок — и чёрный с коричневым, у которых своей нитки нет.
const LIGHT_COLORS: Array = [[], [4, 5], [7, 8], [6, 15], [11], [12, 13], [9, 10], [1, 3], []]
# i18n: таблица
const LIGHT_NAMES: Array[String] = ["", "красная", "зелёная", "жёлтая", "синяя", "пурпурная", "голубая", "белая",
		"радужная"]
## Полоска рисунка: обычная, светится своим цветом, переливается (радужная нитка).
enum Glow { NONE, LIT, RAINBOW }
## Свечение дышит: на столько светлее в пике и так быстро (рад/с). Днём нитку видно по этому
## мерцанию, ночью — ещё и потому, что клетка не темнеет.
const GLOW_PULSE: float = 0.16
const GLOW_RATE: float = 2.6
## Радужная нитка: доля радуги в цвете клетки, шаг оттенка на клетку и скорость перелива.
const RAINBOW_MIX: float = 0.42
const RAINBOW_STEP: float = 0.07
const RAINBOW_RATE: float = 0.22
## Схемы для вышивки: готовые рисунки-подсказки. Схема сама ничего не вышивает — на
## холсте редактора она лежит канвой: в клетке бледная точка того цвета, каким её вышить.
## Ряды сверху вниз, знак на клетку: точка — пусто, иначе цифра палитры (как в записи).
## Имя схемы для игрока переводит guide_title.
# i18n: таблица
const GUIDES: Array = [
	{"name": "сердечко", "rows": [".44..44.", "41444444", "44444444", ".444444.", "..4444..", "...44...", "........"]},
	{"name": "звезда", "rows": ["...66...", "...66...", "66666666", ".666666.", "..6666..", ".66..66.", "66....66"]},
	{"name": "цветок", "rows": ["..dddd..", ".dd66dd.", ".dd66dd.", "..dddd..", "...88...", "..7887..", "...88..."]},
	{"name": "рыбка", "rows": ["........", ".aaaa..a", "aa2aaaaa", "aaaaaaaa", ".aaaa..a", "........", "........"]},
	{"name": "лапка", "rows": ["..d..d..", "d.d..d.d", "d......d", "..dddd..", ".dddddd.", ".dddddd.", "..dddd.."]},
	{"name": "радуга", "rows": ["..4444..", ".455554.", "45666654", "456..654", "45....54", "........", "........"]},
	{"name": "молния", "rows": ["....666.", "...666..", "..666...", ".666666.", "...666..", "..666...", ".666...."]},
	{"name": "котик", "rows": ["5......5", "55....55", "55555555", "52555525", "555dd555", ".555555.", "..5555.."]},
	{"name": "улыбка", "rows": [".666666.", "66266266", "66666666", "66666666", "64666646", "66444466", ".666666."]},
]
## Раздел профиля.
const SECTION: String = "atelier"
const HEX: String = "0123456789abcdef"
## Байт на рисунок в списке игроков: по две клетки на байт.
const WIRE_BYTES: int = CELLS / 2
## Слова флага сервера --patterns= и настройки устройства.
const FLAG: String = "--patterns="
const NOTE_OFF: String = "В этой игре рисунки на котиках выключены"   # i18n: таблица


# ------------------------------------------------------------------ РИСУНОК

## Пустой холст: CELLS нулей.
static func blank() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(CELLS)
	return out


## Запись рисунка: по шестнадцатеричной цифре на клетку, CELLS знаков. Пустой холст — "".
static func encode(cells: PackedByteArray) -> String:
	if cells.size() != CELLS or used(cells) == 0:
		return ""
	var out: String = ""
	for i in CELLS:
		out += HEX[int(cells[i]) & 15]
	return out


## Рисунок из записи. Чужая длина или знак — пустой холст: битый профиль котика не портит.
static func decode(s: String) -> PackedByteArray:
	var out: PackedByteArray = blank()
	if s.length() != CELLS:
		return out
	for i in CELLS:
		var v: int = HEX.find(s[i].to_lower())
		if v < 0:
			return blank()
		out[i] = v
	return out


## Сколько схем для вышивки.
static func guide_count() -> int:
	return GUIDES.size()


## Имя схемы k ("" — такой нет). Оно же ключ в файле мира (keeper.patches) — его не
## переводят; игроку показывают guide_title.
static func guide_name(k: int) -> String:
	return String(GUIDES[k]["name"]) if k >= 0 and k < GUIDES.size() else ""


## Имя схемы k на языке игрока — для меню.
static func guide_title(k: int) -> String:
	return Tr.s(guide_name(k)) if k >= 0 and k < GUIDES.size() else ""


## Клетки схемы k: тот же холст, что у рисунка. Нет такой схемы — пустой холст.
static func guide_cells(k: int) -> PackedByteArray:
	var out: PackedByteArray = blank()
	if k < 0 or k >= GUIDES.size():
		return out
	var rows: Array = GUIDES[k]["rows"]
	for y in mini(rows.size(), H):
		var row: String = String(rows[y])
		for x in mini(row.length(), W):
			var v: int = HEX.find(row[x])
			if v > 0:
				out[y * W + x] = v
	return out


## Сколько клеток схемы guide ещё не вышито её цветом (0 — схема готова).
static func guide_left(cells: PackedByteArray, guide: PackedByteArray) -> int:
	if cells.size() != CELLS or guide.size() != CELLS:
		return 0
	var n: int = 0
	for i in CELLS:
		if int(guide[i]) != 0 and int(cells[i]) != int(guide[i]):
			n += 1
	return n


## Чужая запись рисунка (из сети, из флага) — в свою: что не рисунок, то пустая строка.
static func clean(s: String) -> String:
	return encode(decode(s))


## Рисунок для списка игроков: WIRE_BYTES байт, по две клетки на байт. Пустой холст —
## пустой массив.
static func pack(cells: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	if cells.size() != CELLS or used(cells) == 0:
		return out
	out.resize(WIRE_BYTES)
	for i in WIRE_BYTES:
		out[i] = ((int(cells[i * 2]) & 15) << 4) | (int(cells[i * 2 + 1]) & 15)
	return out


## Рисунок из списка игроков. Чужая длина — пустой холст.
static func unpack(b: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = blank()
	if b.size() != WIRE_BYTES:
		return out
	for i in WIRE_BYTES:
		out[i * 2] = (int(b[i]) >> 4) & 15
		out[i * 2 + 1] = int(b[i]) & 15
	return out


## Сколько клеток вышито.
static func used(cells: PackedByteArray) -> int:
	var n: int = 0
	for v in cells:
		if v != 0:
			n += 1
	return n


## Полоски рисунка для рисования: [x, y, длина, номер цвета, свечение Glow] — соседние клетки
## одного цвета в ряду сливаются в одну полоску. Котик рисуется каждый кадр: шестьдесят четыре
## квадратика на героя — это лишнее, полосок обычно втрое меньше. light — нитки света котика
## (маска light_bit): полоска цвета, который зажигает его нитка, светится, а с радужной ниткой
## переливается весь рисунок.
static func runs(cells: PackedByteArray, light: int = 0) -> Array:
	var out: Array = []
	if cells.size() != CELLS:
		return out
	var lit: int = lit_colors(light)
	var rainbow: bool = light_has(light, LIGHT_RAINBOW)
	for y in H:
		var x: int = 0
		while x < W:
			var c: int = int(cells[y * W + x])
			if c == 0:
				x += 1
				continue
			var x0: int = x
			while x < W and int(cells[y * W + x]) == c:
				x += 1
			var glow: int = Glow.RAINBOW if rainbow else (Glow.LIT if ((lit >> c) & 1) != 0 else Glow.NONE)
			out.append([x0, y, x - x0, c, glow])
	return out


## Где на котике лежит полоска run: тело torso (уже повёрнутое), f — куда смотрит котик.
## Холст начинается под головой (TOP рядов тела закрыты ею). Влево рисунок зеркалится вместе
## с котиком. Ряд, который не помещается в присевшее тело, — Rect2().
static func run_rect(torso: Rect2, f: int, run: Array) -> Rect2:
	var y: float = torso.position.y + float(TOP) + float(run[1])
	if y + 1.0 > torso.end.y - 1.0 + 0.01:
		return Rect2()
	var x: float = torso.position.x + float(run[0])
	if f < 0:
		x = torso.end.x - float(int(run[0]) + int(run[2]))
	return Rect2(x, y, float(run[2]), 1.0)


## Нарисовать рисунок на теле котика (Avatar._draw_cat, сразу после тела и узора окраса).
## flash — насколько котик покраснел от удара (0…1): рисунок краснеет вместе с ним.
## amb — чем мир сейчас затемнён (цвет CanvasModulate; в меню затемнения нет — белый): полоски,
## что светятся, рисуются во столько же раз ярче — ночь умножает обратно, и нитка света выходит
## в своём цвете при любом времени суток (тот же приём, что у слоя Emission). t — время, с:
## свечение дышит, радужная нитка переливается.
static func draw(canvas: CanvasItem, torso: Rect2, f: int, runs_list: Array, flash: float = 0.0,
		amb: Color = Color.WHITE, t: float = 0.0) -> void:
	for run in runs_list:
		var r: Rect2 = run_rect(torso, f, run)
		if not r.has_area():
			continue
		var glow: int = int(run[4]) if run.size() > 4 else Glow.NONE
		var col: Color = PALETTE[int(run[3]) & 15]
		if glow == Glow.RAINBOW:
			# По клетке: у каждой свой оттенок радуги — полоска одного цвета иначе не переливалась бы.
			for i in int(run[2]):
				var cell: Rect2 = Rect2(r.position.x + float(i), r.position.y, 1.0, 1.0)
				var cx: int = int(run[0]) + (i if f >= 0 else int(run[2]) - 1 - i)
				canvas.draw_rect(cell, unlit(_flashed(rainbow_color(col, cx, int(run[1]), t), flash), amb))
			continue
		if glow == Glow.LIT:
			col = col.lightened(GLOW_PULSE * (0.5 + 0.5 * sin(t * GLOW_RATE + float(run[0]) * 0.9 + float(run[1]) * 0.6)))
		col = _flashed(col, flash)
		canvas.draw_rect(r, unlit(col, amb) if glow == Glow.LIT else col)


static func _flashed(col: Color, flash: float) -> Color:
	return col.lerp(Color(1.0, 0.74, 0.64), flash * 0.6) if flash > 0.0 else col


## Цвет, который после затемнения мира amb выйдет самим собой. Белый amb — цвет как есть.
static func unlit(col: Color, amb: Color) -> Color:
	return Color(col.r / maxf(amb.r, 0.01), col.g / maxf(amb.g, 0.01), col.b / maxf(amb.b, 0.01), col.a)


## Цвет клетки (x, y) под радужной ниткой в момент t: свой цвет, в который подмешана радуга —
## оттенок бежит по рисунку наискосок. Рисунок остаётся читаемым: своего цвета больше половины.
static func rainbow_color(col: Color, x: int, y: int, t: float) -> Color:
	var hue: float = fposmod(float(x + y) * RAINBOW_STEP - t * RAINBOW_RATE, 1.0)
	return col.lerp(Color.from_hsv(hue, 0.65, 1.0), RAINBOW_MIX)


# ------------------------------------------------------------------ НИТКИ СВЕТА

## Бит нитки kind в маске ниток (0 — такой нитки нет).
static func light_bit(kind: int) -> int:
	return 1 << (kind - 1) if kind >= 1 and kind <= LIGHT_KINDS else 0


static func light_has(mask: int, kind: int) -> bool:
	return light_bit(kind) != 0 and (mask & light_bit(kind)) != 0


## Сколько ниток света в маске.
static func light_count(mask: int) -> int:
	var n: int = 0
	for kind in range(1, LIGHT_KINDS + 1):
		if light_has(mask, kind):
			n += 1
	return n


## Чужая маска ниток (из сети, из флага) — в свою: лишние биты долой.
static func light_clean(mask: int) -> int:
	return mask & ((1 << LIGHT_KINDS) - 1)


## Имя нитки на языке игрока: «красная».
static func light_name(kind: int) -> String:
	return Tr.s(LIGHT_NAMES[kind]) if kind >= 1 and kind <= LIGHT_KINDS else ""


## Какие цвета палитры светятся у котика с нитками mask: бит — номер цвета. С радужной
## ниткой — все.
static func lit_colors(mask: int) -> int:
	if light_has(mask, LIGHT_RAINBOW):
		return (1 << PALETTE.size()) - 2
	var out: int = 0
	for kind in range(1, LIGHT_KINDS):
		if light_has(mask, kind):
			for c in LIGHT_COLORS[kind]:
				out |= 1 << int(c)
	return out


## Нитка, что зажигает цвет палитры color (0 — своей нитки у цвета нет: только радужная).
static func light_of_color(color: int) -> int:
	for kind in range(1, LIGHT_KINDS):
		if (LIGHT_COLORS[kind] as Array).has(color):
			return kind
	return 0


## Какие цвета зажигает нитка kind, словами: «красный и оранжевый». Радужная — весь рисунок.
static func light_colors_text(kind: int) -> String:
	if kind == LIGHT_RAINBOW:
		return Tr.s("весь рисунок")
	var names: PackedStringArray = PackedStringArray()
	for c in (LIGHT_COLORS[kind] as Array if kind >= 1 and kind < LIGHT_KINDS else []):
		names.append(Tr.s(PALETTE_NAMES[int(c)]))
	if names.size() == 2:
		return Tr.f("{a} и {b}", {"a": names[0], "b": names[1]})
	return names[0] if names.size() == 1 else ""


# ------------------------------------------------------------------ ПРОФИЛЬ

static func _path(path: String) -> String:
	return path if path != "" else Profile.default_path()


## Рисунок грудки из профиля (пустой холст — рисунка нет).
static func read(path: String = "") -> PackedByteArray:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return blank()
	var v: Variant = cfg.get_value(SECTION, "chest", "")
	return decode(String(v)) if v is String else blank()


## Записать рисунок носимого наряда: он же — в его ячейке гардероба.
static func write(cells: PackedByteArray, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "chest", encode(cells))
	if _opened(cfg) > 1:
		var all: Array = _wardrobe_of(cfg)
		all[_worn(cfg)] = encode(cells)
		cfg.set_value(SECTION, "wardrobe", all)
	Profile.store(cfg, _path(path))


# ------------------------------------------------------------------ НАРЯДЫ ПРО ЗАПАС

## Сколько нарядов открыто в профиле cfg (1…OUTFITS). Старый профиль — один.
static func _opened(cfg: ConfigFile) -> int:
	var v: Variant = cfg.get_value(SECTION, "outfits", 1)
	return clampi(int(v), 1, OUTFITS) if v is int else 1


## Какой наряд носится (0…открыто − 1).
static func _worn(cfg: ConfigFile) -> int:
	var v: Variant = cfg.get_value(SECTION, "outfit", 0)
	return clampi(int(v), 0, _opened(cfg) - 1) if v is int else 0


## Записи рисунков всех открытых нарядов. Носимый — всегда запись chest: её пишет и прежняя
## версия игры, гардероб она не знает.
static func _wardrobe_of(cfg: ConfigFile) -> Array:
	var out: Array = []
	var v: Variant = cfg.get_value(SECTION, "wardrobe", [])
	var saved: Array = v if v is Array else []
	for k in _opened(cfg):
		out.append(clean(String(saved[k])) if k < saved.size() and saved[k] is String else "")
	var chest: Variant = cfg.get_value(SECTION, "chest", "")
	out[_worn(cfg)] = clean(String(chest)) if chest is String else ""
	return out


## Сколько нарядов открыто.
static func outfits(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 1
	return _opened(cfg)


## Какой наряд носится: 0 — первый.
static func outfit(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	return _worn(cfg)


## Сколько нарядов открыто и какой носится — одним чтением профиля (экран ателье спрашивает
## на каждую вышитую клетку): Vector2i(открыто, носимый).
static func outfit_state(path: String = "") -> Vector2i:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return Vector2i(1, 0)
	return Vector2i(_opened(cfg), _worn(cfg))


## Рисунки всех открытых нарядов по порядку; носимый — тот же, что read().
static func wardrobe(path: String = "") -> Array:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	var out: Array = []
	for s in _wardrobe_of(cfg):
		out.append(decode(String(s)))
	return out


## Сколько ниток держат наряды, кроме носимого.
static func others_used(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var all: Array = _wardrobe_of(cfg)
	var n: int = 0
	for k in all.size():
		if k != _worn(cfg):
			n += used(decode(String(all[k])))
	return n


## Сколько ниток у носимого наряда: все нитки котика минус те, что держат остальные наряды.
static func threads_here(path: String = "") -> int:
	return maxi(0, threads(path) - others_used(path))


## Цена следующего наряда, рыбок; 0 — все наряды открыты.
static func outfit_price(path: String = "") -> int:
	var n: int = outfits(path)
	return OUTFIT_PRICES[n] if n < OUTFITS else 0


## Открыть следующий наряд за рыбки: он пустой, носимый не меняется. "" — открыт; иначе почему
## нет (кошелёк не тронут).
static func buy_outfit(path: String = "") -> String:
	var n: int = outfits(path)
	if n >= OUTFITS:
		return Tr.s("Все наряды уже твои")
	var price: int = OUTFIT_PRICES[n]
	var have: int = Profile.read_fish(_path(path))
	if have < price:
		return Tr.s("Нужно %d рыбок, а у тебя %d") % [price, have]
	if not Profile.spend_fish(price, _path(path)):
		return Tr.s("Рыбки не списались — попробуй ещё раз")
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	var all: Array = _wardrobe_of(cfg)
	all.append("")
	cfg.set_value(SECTION, "wardrobe", all)
	cfg.set_value(SECTION, "outfits", n + 1)
	Profile.store(cfg, _path(path))
	return ""


## Надеть наряд k. cells — рисунок носимого, каким его оставил редактор (ещё не записанный):
## он уходит в свою ячейку. Итог — рисунок наряда k; такого наряда нет — прежний рисунок.
static func wear(k: int, cells: PackedByteArray, path: String = "") -> PackedByteArray:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	var all: Array = _wardrobe_of(cfg)
	var worn: int = _worn(cfg)
	if k < 0 or k >= all.size():
		return cells
	all[worn] = encode(cells)
	cfg.set_value(SECTION, "wardrobe", all)
	cfg.set_value(SECTION, "outfit", k)
	cfg.set_value(SECTION, "chest", String(all[k]))
	Profile.store(cfg, _path(path))
	return decode(String(all[k]))


## Нитки света котика из профиля: маска light_bit (0 — ни одной).
static func read_light(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var v: Variant = cfg.get_value(SECTION, "light", 0)
	return light_clean(int(v)) if v is int else 0


static func write_light(mask: int, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "light", light_clean(mask))
	Profile.store(cfg, _path(path))


## Вшить нитку света kind: она остаётся в профиле насовсем — во всех мирах. true — нитка
## новая; false — уже была (или такой нитки нет).
static func grant_light(kind: int, path: String = "") -> bool:
	var bit: int = light_bit(kind)
	var had: int = read_light(path)
	if bit == 0 or (had & bit) != 0:
		return false
	write_light(had | bit, path)
	return true


## «Рисунки других котиков» — настройка устройства, раздел [access] patterns. Для
## взрослого: показывать ли на этом экране то, что вышили другие игроки. Поля нет —
## показывать. Для игры, созданной с этого устройства, — ещё и режим всей игры.
static func read_show(path: String = "") -> bool:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return true
	var v: Variant = cfg.get_value("access", "patterns", true)
	return bool(v) if v is bool else true


static func write_show(on: bool, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value("access", "patterns", on)
	Profile.store(cfg, _path(path))


## Раздаёт ли рисунки игра, которую поднимает этот процесс: флаг --patterns=off|on важнее
## всего; без него — настройка хозяина (серверу без флага — раздаёт).
static func host_allows(args: PackedStringArray, own_setting: bool) -> bool:
	for a in args:
		if a.begins_with(FLAG):
			var word: String = a.substr(FLAG.length()).strip_edges().to_lower()
			if word == "off":
				return false
			if word == "on":
				return true
	return own_setting


## Сколько катушек куплено за рыбки (подарок не в счёт).
static func spools(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var v: Variant = cfg.get_value(SECTION, "spools", 0)
	return maxi(0, int(v)) if v is int else 0


## Сколько ниток даёт подарок и n купленных катушек.
static func threads_for(n: int) -> int:
	return GIFT + SPOOL * maxi(0, n)


## Цена катушки, когда n уже куплено, рыбок.
static func price_for(n: int) -> int:
	return SPOOL_PRICE + SPOOL_STEP * maxi(0, n)


## Сколько ниток у котика всего: подарок и купленные катушки — на все наряды.
static func threads(path: String = "") -> int:
	return threads_for(spools(path))


## Свободных ниток: всего минус вышитые клетки носимого рисунка cells и других нарядов.
## Меньше нуля не бывает.
static func free_threads(cells: PackedByteArray, path: String = "") -> int:
	return maxi(0, threads_here(path) - used(cells))


## Цена следующей катушки, рыбок.
static func spool_price(path: String = "") -> int:
	return price_for(spools(path))


## Нужны ли ещё катушки: ниток хватает на все клетки всех открытых нарядов — покупать нечего.
static func can_buy(path: String = "") -> bool:
	return threads(path) < CELLS * outfits(path)


## Купить катушку за рыбки. "" — куплена; иначе почему нет (кошелёк не тронут).
static func buy_spool(path: String = "") -> String:
	if not can_buy(path):
		return Tr.s("Ниток хватает на весь рисунок") if outfits(path) <= 1 else Tr.s("Ниток хватает на все наряды")
	var price: int = spool_price(path)
	var have: int = Profile.read_fish(_path(path))
	if have < price:
		return Tr.s("Нужно %d рыбок, а у тебя %d") % [price, have]
	var n: int = spools(path)
	if not Profile.spend_fish(price, _path(path)):
		return Tr.s("Рыбки не списались — попробуй ещё раз")
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "spools", n + 1)
	Profile.store(cfg, _path(path))
	return ""


## Вышить клетку i цветом color (0 — распороть). Меняет cells, в профиль не пишет — это
## делает редактор в конце мазка. Ниток у рисунка — сколько не держат другие наряды. "" —
## готово; иначе почему нет.
static func paint(cells: PackedByteArray, i: int, color: int, path: String = "") -> String:
	return paint_with(cells, i, color, threads_here(path))


## То же, когда число ниток total уже известно: редактор красит по клетке на каждое движение
## пальца и за профилем на диск каждый раз не ходит.
static func paint_with(cells: PackedByteArray, i: int, color: int, total: int) -> String:
	if cells.size() != CELLS or i < 0 or i >= CELLS or color < 0 or color >= PALETTE.size():
		return Tr.s("Мимо холста")
	if int(cells[i]) == color:
		return ""
	if int(cells[i]) == 0 and used(cells) >= total:
		return Tr.s("Нитки кончились: нужна катушка")
	cells[i] = color
	return ""
