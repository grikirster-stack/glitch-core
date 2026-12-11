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
const NOTE_OFF: String = "В этой игре рисунки на котиках выключены"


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


## Полоски рисунка для рисования: [x, y, длина, номер цвета] — соседние клетки одного цвета
## в ряду сливаются в одну полоску. Котик рисуется каждый кадр: шестьдесят четыре квадратика
## на героя — это лишнее, полосок обычно втрое меньше.
static func runs(cells: PackedByteArray) -> Array:
	var out: Array = []
	if cells.size() != CELLS:
		return out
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
			out.append([x0, y, x - x0, c])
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
## k — насколько котик покраснел от удара (0…1): рисунок краснеет вместе с ним.
static func draw(canvas: CanvasItem, torso: Rect2, f: int, runs_list: Array, flash: float = 0.0) -> void:
	for run in runs_list:
		var r: Rect2 = run_rect(torso, f, run)
		if not r.has_area():
			continue
		var col: Color = PALETTE[int(run[3]) & 15]
		if flash > 0.0:
			col = col.lerp(Color(1.0, 0.74, 0.64), flash * 0.6)
		canvas.draw_rect(r, col)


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


static func write(cells: PackedByteArray, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "chest", encode(cells))
	Profile.store(cfg, _path(path))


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


## Сколько ниток у котика всего: подарок и купленные катушки.
static func threads(path: String = "") -> int:
	return threads_for(spools(path))


## Свободных ниток: всего минус вышитые клетки. Меньше нуля не бывает.
static func free_threads(cells: PackedByteArray, path: String = "") -> int:
	return maxi(0, threads(path) - used(cells))


## Цена следующей катушки, рыбок.
static func spool_price(path: String = "") -> int:
	return price_for(spools(path))


## Нужны ли ещё катушки: ниток хватает на весь холст — покупать нечего.
static func can_buy(path: String = "") -> bool:
	return threads(path) < CELLS


## Купить катушку за рыбки. "" — куплена; иначе почему нет (кошелёк не тронут).
static func buy_spool(path: String = "") -> String:
	if not can_buy(path):
		return Tr.s("Ниток хватает на весь рисунок")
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
## делает редактор в конце мазка. "" — готово; иначе почему нет.
static func paint(cells: PackedByteArray, i: int, color: int, path: String = "") -> String:
	return paint_with(cells, i, color, threads(path))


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
