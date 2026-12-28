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
## Блестящие нитки (ADR-010, А3б; #1340): их покупают в ателье за рыбки. Нитка — на три цвета
## палитры: клетки этих цветов блестят — по рисунку пробегает блик и вспыхивают искорки. Ночью они
## не светятся (это нитки света), но одно другому не мешает. Маска — тоже в профиле и в записи игрока.
##
## По сети (этап А2): рисунок уходит хосту в приветствии той же записью, что лежит в
## профиле, хост раздаёт его всем в списке игроков. Хозяин игры может рисунки выключить
## (флаг --patterns=off или настройка «Рисунки других котиков» на его устройстве): тогда их
## не видит никто. Та же настройка у игрока прячет чужие рисунки только на его экране.
## Скрыть можно и рисунок одного игрока (hides, toggle_hidden): по его метке, в профиле устройства.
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
## Блестящие нитки: номер нитки 1…SHINE_KINDS, у котика — маска, бит (номер − 1), shine_bit. Каждая
## — на три цвета палитры, все пятнадцать цветов разобраны ровно по одному разу: какой цвет ни
## выбери, у него есть своя блестящая нитка.
const SHINE_KINDS: int = 5
const SHINE_COLORS: Array = [[], [6, 5, 14], [1, 3, 2], [4, 13, 15], [7, 8, 9], [10, 11, 12]]
# i18n: таблица
const SHINE_NAMES: Array[String] = ["", "золотая", "серебряная", "рубиновая", "изумрудная", "сапфировая"]
## Цвет блика: у золота тёплый, у серебра белый, у камней — в свой оттенок.
const SHINE_TINTS: Array[Color] = [Color.WHITE, Color("#FFF0B0"), Color("#FFFFFF"), Color("#FFD2DE"),
		Color("#D2FFE0"), Color("#D6E6FF")]
## Цена: первая блестящая нитка — SHINE_PRICE рыбок, каждая следующая на SHINE_STEP дороже, в
## любом порядке: 50, 75, 100, 125, 150 — все пять 500 рыбок (§ 2: «редкие цвета по 50–150»).
const SHINE_PRICE: int = 50
const SHINE_STEP: int = 25
## Блик: раз в SHINE_PERIOD секунд полоса шириной SHINE_BAND клеток пробегает рисунок наискосок
## — за долю периода SHINE_SWEEP_SHARE, остальное время рисунок отдыхает; в её середине цвет на
## SHINE_SWEEP ушёл к цвету блика.
const SHINE_PERIOD: float = 2.6
const SHINE_SWEEP_SHARE: float = 0.4
const SHINE_BAND: float = 1.6
const SHINE_SWEEP: float = 0.6
## Искорки: каждая клетка вспыхивает раз в 1 / SHINE_TWINKLE секунд, у каждой своя фаза; вспышка
## длится долю SHINE_SPARK этого времени. На сердечке в тридцать клеток так горят две-три разом.
const SHINE_TWINKLE: float = 0.4
const SHINE_SPARK: float = 0.08
const SHINE_SPARK_MIX: float = 0.9
## Пайетки: соседние клетки наискосок через одну светлее и темнее — ткань с блёстками не гладкая.
const SHINE_GRAIN: float = 0.1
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
## Наряды мира (ADR-010, А5, § 7г; #1361): схема края, которую открывает показ в Мурграде этого
## края — все его жители увидели наряд за одну смену (FashionShow). Край → схема, как в GUIDES.
## Своим номером в GUIDES они не идут: тот список — общий для всех и в файле мира (keeper.patches).
# i18n: таблица
const WORLD_GUIDES: Dictionary = {
	"meadow": {"name": "домик", "rows": ["...44...", "..4444..", ".444444.", "44444444", ".1a11a1.", ".111e11.", ".111e11."]},
	"snow": {"name": "снежинка", "rows": ["a..aa..a", ".a.aa.a.", "..aaaa..", "aaa11aaa", "..aaaa..", ".a.aa.a.", "a..aa..a"]},
	"mushroom": {"name": "грибок", "rows": ["..4444..", ".414414.", "44444444", "41444414", "..ffff..", "..ffff..", "..ffff.."]},
	"city": {"name": "часы", "rows": ["..3333..", ".311113.", "31121113", "31122213", "31111113", ".311113.", "..3333.."]},
	"mountains": {"name": "горы", "rows": ["...1....", "..131.1.", ".3333131", "33333333", "88333388", "88888888", "88888888"]},
	"hell": {"name": "огонёк", "rows": ["...4....", "..44.4..", ".4454.4.", ".455544.", "44566544", "45666654", ".456654."]},
	"forest": {"name": "ёлочка", "rows": ["...88...", "..8888..", "...88...", ".888888.", "..8888..", "88888888", "...ee..."]},
	"bones": {"name": "косточка", "rows": ["........", "11....11", "11111111", "11111111", "11....11", "........", "........"]},
}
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
	if k < 0 or k >= GUIDES.size():
		return blank()
	return cells_of_guide(GUIDES[k])


## Клетки схемы g ({name, rows}, как в GUIDES и WORLD_GUIDES).
static func cells_of_guide(g: Dictionary) -> PackedByteArray:
	var out: PackedByteArray = blank()
	var rows: Array = g.get("rows", [])
	for y in mini(rows.size(), H):
		var row: String = String(rows[y])
		for x in mini(row.length(), W):
			var v: int = HEX.find(row[x])
			if v > 0:
				out[y * W + x] = v
	return out


## Наряды мира, открытые показом (края по порядку WORLD_GUIDES): профиль, [atelier] world_guides.
static func world_guides(path: String = "") -> Array:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return []
	var v: Variant = cfg.get_value(SECTION, "world_guides", [])
	var have: Array = v if v is Array else []
	var out: Array = []
	for biome in WORLD_GUIDES:
		if have.has(biome):
			out.append(biome)
	return out


## Открыть наряд мира края biome. true — новый; false — уже был (или такого края нет).
static func unlock_world_guide(biome: String, path: String = "") -> bool:
	if not WORLD_GUIDES.has(biome):
		return false
	var have: Array = world_guides(path)
	if have.has(biome):
		return false
	have.append(biome)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "world_guides", have)
	Profile.store(cfg, _path(path))
	return true


## Схемы для меню ателье: свои (GUIDES) и наряды мира, которые открыл показ, — по порядку краёв.
static func menu_guides(path: String = "") -> Array:
	var out: Array = GUIDES.duplicate()
	for biome in world_guides(path):
		out.append(WORLD_GUIDES[biome])
	return out


## Сколько клеток схемы guide ещё не вышито её цветом (0 — схема готова). Холст любой — грудка
## или шапка, лишь бы схема была того же размера.
static func guide_left(cells: PackedByteArray, guide: PackedByteArray) -> int:
	if cells.size() != guide.size() or (cells.size() != CELLS and cells.size() != HAT_CELLS):
		return 0
	var n: int = 0
	for i in cells.size():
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


## Полоски рисунка для рисования: [x, y, длина, номер цвета, свечение Glow, блестящая нитка] —
## соседние клетки одного цвета в ряду сливаются в одну полоску. Котик рисуется каждый кадр:
## шестьдесят четыре квадратика на героя — это лишнее, полосок обычно втрое меньше. light — нитки
## света котика (маска light_bit): полоска цвета, который зажигает его нитка, светится, а с
## радужной ниткой переливается весь рисунок. shine — блестящие нитки (маска shine_bit): у
## полоски их цвета последнее поле — номер нитки (по нему цвет блика), у остальных — 0.
static func runs(cells: PackedByteArray, light: int = 0, shine: int = 0) -> Array:
	if cells.size() != CELLS:
		return []
	return _runs_wh(cells, W, H, light, shine)


## Полоски холста w × h (грудка или шапка) — как в runs.
static func _runs_wh(cells: PackedByteArray, w: int, h: int, light: int, shine: int) -> Array:
	var out: Array = []
	var lit: int = lit_colors(light)
	var rainbow: bool = light_has(light, LIGHT_RAINBOW)
	var shiny: int = shiny_colors(shine)
	for y in h:
		var x: int = 0
		while x < w:
			var c: int = int(cells[y * w + x])
			if c == 0:
				x += 1
				continue
			var x0: int = x
			while x < w and int(cells[y * w + x]) == c:
				x += 1
			var glow: int = Glow.RAINBOW if rainbow else (Glow.LIT if ((lit >> c) & 1) != 0 else Glow.NONE)
			out.append([x0, y, x - x0, c, glow, shine_of_color(c) if ((shiny >> c) & 1) != 0 else 0])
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
## свечение дышит, радужная нитка переливается, по блестящей бежит блик. clips — рисовать только
## внутри этих прямоугольников (вышивка на фартуке работника — по его форме); пусто — везде.
static func draw(canvas: CanvasItem, torso: Rect2, f: int, runs_list: Array, flash: float = 0.0,
		amb: Color = Color.WHITE, t: float = 0.0, clips: Array = []) -> void:
	if not clips.is_empty():
		for clip in clips:
			draw(canvas, torso, f, clip_runs(torso, f, runs_list, clip), flash, amb, t)
		return
	for run in runs_list:
		var r: Rect2 = run_rect(torso, f, run)
		if not r.has_area():
			continue
		var glow: int = int(run[4]) if run.size() > 4 else Glow.NONE
		var shine: int = int(run[5]) if run.size() > 5 else 0
		var col: Color = PALETTE[int(run[3]) & 15]
		if glow == Glow.LIT:
			col = col.lightened(GLOW_PULSE * (0.5 + 0.5 * sin(t * GLOW_RATE + float(run[0]) * 0.9 + float(run[1]) * 0.6)))
		if glow == Glow.RAINBOW or shine != 0:
			# По клетке: у каждой свой оттенок радуги и свой блеск — полоска одного цвета иначе не
			# переливалась бы и не искрилась.
			for i in int(run[2]):
				var cell: Rect2 = Rect2(r.position.x + float(i), r.position.y, 1.0, 1.0)
				var cx: int = int(run[0]) + (i if f >= 0 else int(run[2]) - 1 - i)
				var c: Color = rainbow_color(col, cx, int(run[1]), t) if glow == Glow.RAINBOW else col
				if shine != 0:
					c = shine_color(c, shine, cx, int(run[1]), t)
				c = _flashed(c, flash)
				canvas.draw_rect(cell, unlit(c, amb) if glow != Glow.NONE else c)
			continue
		col = _flashed(col, flash)
		canvas.draw_rect(r, unlit(col, amb) if glow == Glow.LIT else col)


## Полоски, обрезанные по clip (в координатах котика, как torso): то, что от рисунка видно внутри
## прямоугольника. Клетка сохраняет свой номер на холсте — радуга и блеск бегут по фартуку так же,
## как по грудке; котик повёрнут влево — номер считается от зеркала.
static func clip_runs(torso: Rect2, f: int, runs_list: Array, clip: Rect2) -> Array:
	var cut: Array = []
	for run in runs_list:
		var r: Rect2 = run_rect(torso, f, run).intersection(clip)
		if not r.has_area():
			continue
		# Какие клетки холста остались: x на экране → номер клетки (с зеркалом влево).
		var first: int = int(roundf(r.position.x - torso.position.x)) if f >= 0 \
				else int(roundf(torso.end.x - r.end.x))
		var piece: Array = (run as Array).duplicate()
		piece[0] = first
		piece[2] = int(roundf(r.size.x))
		cut.append(piece)
	return cut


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


## Цвет клетки (x, y), вышитой блестящей ниткой kind, в момент t: пайетки (через клетку светлее и
## темнее), блик наискосок и искорка этой клетки — оба уводят цвет к цвету блика нитки.
static func shine_color(col: Color, kind: int, x: int, y: int, t: float) -> Color:
	var out: Color = col.lightened(SHINE_GRAIN) if (x + y) % 2 == 0 else col.darkened(SHINE_GRAIN * 0.5)
	var k: float = shine_sweep(x, y, t) * SHINE_SWEEP
	k = maxf(k, shine_spark(x, y, t) * SHINE_SPARK_MIX)
	return out.lerp(SHINE_TINTS[clampi(kind, 0, SHINE_KINDS)], k)


## Блик в клетке (x, y) в момент t: 1 — середина полосы прямо на клетке, 0 — полосы рядом нет.
static func shine_sweep(x: int, y: int, t: float) -> float:
	var span: float = float(W + H) + SHINE_BAND * 2.0
	var band: float = fposmod(t, SHINE_PERIOD) / (SHINE_PERIOD * SHINE_SWEEP_SHARE) * span - SHINE_BAND
	return clampf(1.0 - absf(float(x + y) - band) / SHINE_BAND, 0.0, 1.0)


## Искорка клетки (x, y) в момент t: 1 — вспыхнула, гаснет до 0 за долю SHINE_SPARK своего круга.
## Фаза у клетки своя (золотое сечение разносит соседей), поэтому вспыхивают вразнобой.
static func shine_spark(x: int, y: int, t: float) -> float:
	var phase: float = fposmod(t * SHINE_TWINKLE + float(x * 37 + y * 101) * 0.618034, 1.0)
	return 1.0 - phase / SHINE_SPARK if phase < SHINE_SPARK else 0.0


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
	return Tr.shown(light_colors_pack(kind))


## То же для Tr.pack: про нитку говорит хост, а цвета назовёт тот, кто читает.
static func light_colors_pack(kind: int) -> String:
	if kind == LIGHT_RAINBOW:
		return Tr.word("весь рисунок")
	var names: Array = []
	for c in (LIGHT_COLORS[kind] as Array if kind >= 1 and kind < LIGHT_KINDS else []):
		names.append(Tr.word(PALETTE_NAMES[int(c)]))
	if names.size() == 2:
		return Tr.pack("{a} и {b}", {"a": names[0], "b": names[1]})
	return names[0] if names.size() == 1 else ""


## Строка ателье в меню: сколько ниток света у котика и откуда они берутся. Стоит и у того,
## кто цветка света ещё не видел: это цель, а не секрет.
static func light_line(owned: int) -> String:
	if light_count(owned) == 0:
		return Tr.s("Нитки света: пока нет. Вырасти цветок света — лепестки зажгут рисунок.")
	if light_count(owned) >= LIGHT_KINDS:
		return Tr.s("Нитки света: все восемь — рисунок светится целиком и переливается.")
	var names: PackedStringArray = PackedStringArray()
	for kind in range(1, LIGHT_KINDS + 1):
		if light_has(owned, kind):
			names.append(light_name(kind))
	return Tr.f("Нитки света: {n} из {all} — {names}.", {"n": names.size(), "all": LIGHT_KINDS,
			"names": ", ".join(names)})


# ------------------------------------------------------------------ БЛЕСТЯЩИЕ НИТКИ

## Бит блестящей нитки kind в маске (0 — такой нитки нет).
static func shine_bit(kind: int) -> int:
	return 1 << (kind - 1) if kind >= 1 and kind <= SHINE_KINDS else 0


static func shine_has(mask: int, kind: int) -> bool:
	return shine_bit(kind) != 0 and (mask & shine_bit(kind)) != 0


## Сколько блестящих ниток в маске.
static func shine_count(mask: int) -> int:
	var n: int = 0
	for kind in range(1, SHINE_KINDS + 1):
		if shine_has(mask, kind):
			n += 1
	return n


## Чужая маска блестящих ниток (из сети, из флага) — в свою: лишние биты долой.
static func shine_clean(mask: int) -> int:
	return mask & ((1 << SHINE_KINDS) - 1)


## Имя блестящей нитки на языке игрока: «золотая».
static func shine_name(kind: int) -> String:
	return Tr.s(SHINE_NAMES[kind]) if kind >= 1 and kind <= SHINE_KINDS else ""


## Какие цвета палитры блестят у котика с нитками mask: бит — номер цвета.
static func shiny_colors(mask: int) -> int:
	var out: int = 0
	for kind in range(1, SHINE_KINDS + 1):
		if shine_has(mask, kind):
			for c in SHINE_COLORS[kind]:
				out |= 1 << int(c)
	return out


## Блестящая нитка цвета палитры color (0 — ластик: у пустой клетки нитки нет).
static func shine_of_color(color: int) -> int:
	for kind in range(1, SHINE_KINDS + 1):
		if (SHINE_COLORS[kind] as Array).has(color):
			return kind
	return 0


## Какие цвета блестят с ниткой kind, словами: «жёлтый, оранжевый и коричневый».
static func shine_colors_text(kind: int) -> String:
	var names: PackedStringArray = PackedStringArray()
	for c in (SHINE_COLORS[kind] as Array if kind >= 1 and kind <= SHINE_KINDS else []):
		names.append(Tr.s(PALETTE_NAMES[int(c)]))
	if names.size() == 3:
		return Tr.f("{a}, {b} и {c}", {"a": names[0], "b": names[1], "c": names[2]})
	return ", ".join(names)


## Цена блестящей нитки, когда n уже куплено, рыбок.
static func shine_price_for(n: int) -> int:
	return SHINE_PRICE + SHINE_STEP * maxi(0, n)


## Цена следующей блестящей нитки, рыбок; 0 — все уже куплены.
static func shine_price(path: String = "") -> int:
	var n: int = shine_count(read_shine(path))
	return shine_price_for(n) if n < SHINE_KINDS else 0


## Сколько рыбок стоят все блестящие нитки.
static func shine_price_all() -> int:
	var n: int = 0
	for k in SHINE_KINDS:
		n += shine_price_for(k)
	return n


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


## Сколько ниток держат наряды, кроме носимого, и шапка (§ 7д): рисунку на грудке их не дать.
static func others_used(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var all: Array = _wardrobe_of(cfg)
	var n: int = used(_hat_of(cfg))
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


# ------------------------------------------------------------------ НАРЯД РАБОТНИКАМ

## Какой наряд носят работники героя на фартуках (ADR-010, А4; #1350): 0 — никакой, иначе номер
## наряда с единицы. Нарядов стало меньше (старый профиль) — никакой.
static func crew(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var v: Variant = cfg.get_value(SECTION, "crew", 0)
	var k: int = int(v) if v is int else 0
	return k if k >= 1 and k <= _opened(cfg) else 0


static func set_crew(k: int, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "crew", clampi(k, 0, _opened(cfg)))
	Profile.store(cfg, _path(path))


## Следующий выбор по кругу: никакой → наряд 1 → … → последний открытый → никакой.
static func next_crew(k: int, opened: int) -> int:
	return k + 1 if k < opened else 0


## Рисунок работников — клетки выбранного наряда; никакого — пустой холст.
static func crew_cells(path: String = "") -> PackedByteArray:
	var k: int = crew(path)
	if k <= 0:
		return blank()
	var all: Array = wardrobe(path)
	return all[k - 1] if k - 1 < all.size() else blank()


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


## Блестящие нитки котика из профиля: маска shine_bit (0 — ни одной).
static func read_shine(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var v: Variant = cfg.get_value(SECTION, "shine", 0)
	return shine_clean(int(v)) if v is int else 0


static func write_shine(mask: int, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "shine", shine_clean(mask))
	Profile.store(cfg, _path(path))


## Купить блестящую нитку kind за рыбки: она в профиле насовсем, во всех мирах и на всех нарядах.
## "" — куплена; иначе почему нет (кошелёк не тронут).
static func buy_shine(kind: int, path: String = "") -> String:
	var bit: int = shine_bit(kind)
	if bit == 0:
		return Tr.s("Такой блестящей нитки нет")
	var had: int = read_shine(path)
	if (had & bit) != 0:
		return Tr.f("{name} нитка у тебя уже есть", {"name": Tr.cap(shine_name(kind))})
	var price: int = shine_price_for(shine_count(had))
	var have: int = Profile.read_fish(_path(path))
	if have < price:
		return Tr.s("Нужно %d рыбок, а у тебя %d") % [price, have]
	if not Profile.spend_fish(price, _path(path)):
		return Tr.s("Рыбки не списались — попробуй ещё раз")
	write_shine(had | bit, path)
	return ""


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


## «Скрыть рисунок этого котика» (docs/adr/0010-atelier.md, § 3 и § 7е): рисунок одного игрока
## не виден на этом экране — грудка, шапка и наряд на фартуках его работников; котик и ник
## остаются. Настройка устройства, как «не слушать» в чате: метка игрока (PlayerTag) → ник, под
## которым рисунок скрыли, — раздел [access] hidden. Метка та же после нового ника и перезахода, у
## миров одного созвездия — общая; на другом сервере у того же игрока она другая. Не больше
## HIDDEN_MAX — самые давние забываются.
const HIDDEN_MAX: int = 200
## Ник в записи — не длиннее этого (как у «не слушать», Profile.write_muted).
const HIDDEN_NICK: int = 24
## Рисунки игроков без метки, скрытые по нику: ник → true. Помнятся, пока игра запущена.
static var hidden_nicks: Dictionary = {}
## Подписи кнопки у чужого котика (лобби, пауза «Котики в игре») — ключи: надпись переводит кнопка.
const T_HIDE_ART: String = "Скрыть рисунок"   # i18n: таблица
const T_SHOW_ART: String = "Показать рисунок"   # i18n: таблица


## Метки игроков, чьи рисунки скрыты на этом устройстве: метка → ник. Мусор в файле — мимо.
static func read_hidden(path: String = "") -> Dictionary:
	var out: Dictionary = {}
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return out
	var saved: Variant = cfg.get_value("access", "hidden", {})
	if saved is Dictionary:
		for tag in saved:
			if tag is String and PlayerTag.valid(tag) and saved[tag] is String:
				out[tag] = String(saved[tag]).left(HIDDEN_NICK)
	return out


static func write_hidden(tags: Dictionary, path: String = "") -> void:
	var kept: Dictionary = {}
	var keys: Array = tags.keys()
	for tag in keys.slice(maxi(0, keys.size() - HIDDEN_MAX)):
		if tag is String and PlayerTag.valid(tag):
			kept[tag] = String(tags[tag]).left(HIDDEN_NICK)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value("access", "hidden", kept)
	Profile.store(cfg, _path(path))


## Скрыт ли рисунок игрока из списка игроков (запись Net.peers: tag, nick) по меткам tags
## (read_hidden). Без метки — по нику, если его скрыли в этой игре.
static func hides(tags: Dictionary, entry: Dictionary) -> bool:
	var tag: String = String(entry.get("tag", ""))
	if tag != "":
		return tags.has(tag)
	var nick: String = String(entry.get("nick", ""))
	return nick != "" and hidden_nicks.has(nick)


## Скрыть рисунок игрока entry или вернуть его. tags меняется на месте; с меткой — запись в
## профиле path, без метки — по нику до выхода из игры. true — теперь скрыт.
static func toggle_hidden(tags: Dictionary, entry: Dictionary, path: String = "") -> bool:
	var tag: String = String(entry.get("tag", ""))
	var nick: String = String(entry.get("nick", ""))
	var now: bool = not hides(tags, entry)
	if tag != "" and PlayerTag.valid(tag):
		if now:
			tags[tag] = nick
		else:
			tags.erase(tag)
		write_hidden(tags, path)
	elif tag == "" and nick != "":
		if now:
			hidden_nicks[nick] = true
		else:
			hidden_nicks.erase(nick)
	else:
		return false   # метка кривая: чужому хосту верим не на слово
	return now


## Есть ли у игрока из списка что скрывать: рисунок, шапка или наряд работникам.
static func has_art(entry: Dictionary) -> bool:
	return used(decode(String(entry.get("chest", "")))) > 0 or used(decode_hat(String(entry.get("hat", "")))) > 0 \
			or used(decode(String(entry.get("crew", "")))) > 0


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


## Сколько ниток нужно на все клетки: всех открытых нарядов и шапки.
static func threads_cap(opened: int) -> int:
	return CELLS * clampi(opened, 1, OUTFITS) + HAT_CELLS


## Нужны ли ещё катушки: ниток хватает на все клетки всех открытых нарядов и шапки — покупать нечего.
static func can_buy(path: String = "") -> bool:
	return threads(path) < threads_cap(outfits(path))


## Купить катушку за рыбки. "" — куплена; иначе почему нет (кошелёк не тронут).
static func buy_spool(path: String = "") -> String:
	if not can_buy(path):
		return Tr.s("Ниток хватает на рисунок и шапку") if outfits(path) <= 1 else Tr.s("Ниток хватает на все наряды и шапку")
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
	if (cells.size() != CELLS and cells.size() != HAT_CELLS) or i < 0 or i >= cells.size() \
			or color < 0 or color >= PALETTE.size():
		return Tr.s("Мимо холста")
	if int(cells[i]) == color:
		return ""
	if int(cells[i]) == 0 and used(cells) >= total:
		return Tr.s("Нитки кончились: нужна катушка")
	cells[i] = color
	return ""


# ------------------------------------------------------------------ ШАПКА

## Шапка (ADR-010, А4, § 7д): второй холст — HAT_W × HAT_H клеток над головой котика. Голова, как и
## тело, движется целиком: клетка шапки не уезжает ни в шаге, ни в прыжке, ни на доске. Нижний ряд
## лежит на макушке, крайние клетки заходят на основания ушек — шапка сидит между ними. Шапка одна
## на все наряды: наряд меняют — шапка остаётся. Нитки те же: клетка шапки держит нитку, как клетка
## грудки, — катушки продаются, пока ниток меньше, чем клеток во всех открытых нарядах и в шапке
## (threads_cap). Профиль — [atelier] hat, запись как у рисунка; по сети — поле hat в приветствии и
## блок в записи игрока, рядом с рисунком. Нитки света и блестящие нитки — на котике, поэтому
## светятся и блестят клетки их цветов и на шапке.
const HAT_W: int = 8
const HAT_H: int = 4
const HAT_CELLS: int = HAT_W * HAT_H
## Байт на шапку в списке игроков: по две клетки на байт.
const HAT_WIRE_BYTES: int = HAT_CELLS / 2
## Левый край холста шапки — на столько px от оси котика (котик смотрит вправо): шапка по центру
## головы, между ушками.
const HAT_X: int = -4
## Схемы шапок — канва для холста шапки, как GUIDES для грудки: ряды сверху вниз, точка — пусто.
# i18n: таблица
const HAT_GUIDES: Array = [
	{"name": "корона", "rows": ["6..66..6", "66.66.66", "66666666", "66466466"]},
	{"name": "бантик", "rows": ["dd....dd", "ddd44ddd", "ddd44ddd", "dd....dd"]},
	{"name": "колпак", "rows": ["...cc...", "..cc6c..", ".cccccc.", "cccccccc"]},
	{"name": "цветочек", "rows": ["...11...", "..1661..", "...11...", "...88..."]},
]


## Пустая шапка: HAT_CELLS нулей.
static func hat_blank() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(HAT_CELLS)
	return out


## Запись шапки — как у рисунка: по шестнадцатеричной цифре на клетку, HAT_CELLS знаков. Пустая — "".
static func encode_hat(cells: PackedByteArray) -> String:
	if cells.size() != HAT_CELLS or used(cells) == 0:
		return ""
	var out: String = ""
	for i in HAT_CELLS:
		out += HEX[int(cells[i]) & 15]
	return out


## Шапка из записи. Чужая длина или знак — пустая шапка: битый профиль котика не портит.
static func decode_hat(s: String) -> PackedByteArray:
	var out: PackedByteArray = hat_blank()
	if s.length() != HAT_CELLS:
		return out
	for i in HAT_CELLS:
		var v: int = HEX.find(s[i].to_lower())
		if v < 0:
			return hat_blank()
		out[i] = v
	return out


## Чужая запись шапки (из сети, из флага) — в свою: что не шапка, то пустая строка.
static func clean_hat(s: String) -> String:
	return encode_hat(decode_hat(s))


## Шапка для списка игроков: HAT_WIRE_BYTES байт, по две клетки на байт. Пустая — пустой массив.
static func pack_hat(cells: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	if cells.size() != HAT_CELLS or used(cells) == 0:
		return out
	out.resize(HAT_WIRE_BYTES)
	for i in HAT_WIRE_BYTES:
		out[i] = ((int(cells[i * 2]) & 15) << 4) | (int(cells[i * 2 + 1]) & 15)
	return out


## Шапка из списка игроков. Чужая длина — пустая шапка.
static func unpack_hat(b: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = hat_blank()
	if b.size() != HAT_WIRE_BYTES:
		return out
	for i in HAT_WIRE_BYTES:
		out[i * 2] = (int(b[i]) >> 4) & 15
		out[i * 2 + 1] = int(b[i]) & 15
	return out


## Полоски шапки для рисования — как runs у грудки (те же нитки света и блестящие).
static func hat_runs(cells: PackedByteArray, light: int = 0, shine: int = 0) -> Array:
	if cells.size() != HAT_CELLS:
		return []
	return _runs_wh(cells, HAT_W, HAT_H, light, shine)


## Рамка холста шапки на котике, у которого верх головы — hy: в той же форме, что тело для run_rect
## (холст в ней ниже верха на TOP рядов), — рисует её тот же draw, с бликом, свечением и зеркалом.
static func hat_frame(hy: float) -> Rect2:
	return Rect2(float(HAT_X), hy - float(HAT_H + TOP), float(HAT_W), float(HAT_H + TOP + 1))


## Где на котике клетки шапки (для проверок и обводки): прямоугольники полосок runs_list.
static func hat_rects(hy: float, f: int, runs_list: Array) -> Array:
	var out: Array = []
	var frame: Rect2 = hat_frame(hy)
	for run in runs_list:
		var r: Rect2 = run_rect(frame, f, run)
		if r.has_area():
			out.append(r)
	return out


## Нарисовать шапку на голове (Avatar._draw_cat, поверх головы и ушек): сначала контур out в
## пиксель вокруг вышитых клеток — шапка стоит над головой сама по себе, как ушки и одёжка, — потом
## клетки тем же draw, что рисунок на грудке.
static func draw_hat(canvas: CanvasItem, hy: float, f: int, runs_list: Array, out: Color, flash: float = 0.0,
		amb: Color = Color.WHITE, t: float = 0.0) -> void:
	for r in hat_rects(hy, f, runs_list):
		canvas.draw_rect((r as Rect2).grow(1.0), out)
	draw(canvas, hat_frame(hy), f, runs_list, flash, amb, t)


static func _hat_of(cfg: ConfigFile) -> PackedByteArray:
	var v: Variant = cfg.get_value(SECTION, "hat", "")
	return decode_hat(String(v)) if v is String else hat_blank()


## Шапка из профиля (пустая — шапки нет).
static func read_hat(path: String = "") -> PackedByteArray:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return hat_blank()
	return _hat_of(cfg)


## Записать шапку; прочие поля профиля целы.
static func write_hat(cells: PackedByteArray, path: String = "") -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, "hat", encode_hat(cells))
	Profile.store(cfg, _path(path))


## Сколько ниток у шапки: все нитки котика минус те, что держат рисунки всех нарядов.
static func hat_threads_here(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return GIFT
	var n: int = 0
	for s in _wardrobe_of(cfg):
		n += used(decode(String(s)))
	return maxi(0, threads(path) - n)


## Сколько схем шапок.
static func hat_guide_count() -> int:
	return HAT_GUIDES.size()


## Имя схемы шапки k на языке игрока ("" — такой нет).
static func hat_guide_title(k: int) -> String:
	return Tr.s(String(HAT_GUIDES[k]["name"])) if k >= 0 and k < HAT_GUIDES.size() else ""


## Клетки схемы шапки k: холст шапки. Нет такой — пустая шапка.
static func hat_guide_cells(k: int) -> PackedByteArray:
	var out: PackedByteArray = hat_blank()
	if k < 0 or k >= HAT_GUIDES.size():
		return out
	var rows: Array = HAT_GUIDES[k]["rows"]
	for y in mini(rows.size(), HAT_H):
		var row: String = String(rows[y])
		for x in mini(row.length(), HAT_W):
			var v: int = HEX.find(row[x])
			if v > 0:
				out[y * HAT_W + x] = v
	return out
