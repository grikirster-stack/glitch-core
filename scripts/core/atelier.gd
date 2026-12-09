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
const PALETTE_NAMES: Array[String] = ["ластик", "белый", "чёрный", "серый", "красный", "оранжевый", "жёлтый",
		"салатовый", "зелёный", "бирюзовый", "голубой", "синий", "фиолетовый", "розовый", "коричневый", "персиковый"]
## Раздел профиля.
const SECTION: String = "atelier"
const HEX: String = "0123456789abcdef"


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
		return "Ниток хватает на весь рисунок"
	var price: int = spool_price(path)
	var have: int = Profile.read_fish(_path(path))
	if have < price:
		return "Нужно %d рыбок, а у тебя %d" % [price, have]
	var n: int = spools(path)
	if not Profile.spend_fish(price, _path(path)):
		return "Рыбки не списались — попробуй ещё раз"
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
		return "Мимо холста"
	if int(cells[i]) == color:
		return ""
	if int(cells[i]) == 0 and used(cells) >= total:
		return "Нитки кончились: нужна катушка"
	cells[i] = color
	return ""
