class_name HomeYard
extends RefCounted
## Двор у Большого дерева (ADR-012, docs/home-yard.md): дерево с домиком над лагерем.
##
## Отзыв детей — «место старта не нравится»: ровная площадка, над ней пусто, потрогать
## нечего. Теперь лагерь стоит под деревом из блоков: его видно с первой секунды, на него
## лезут, в домике на ветке — сундук с гостинцами, с макушки видно далеко. Блоки дерева —
## обычные: домик можно достроить, крону — разобрать на листву.
##
## Дерево стоит **по центру**, над лагерем (просьба владельца: «чтоб оно было по центру»).
## Вещи лагеря остаются, где были: ствол начинается с шестой клетки над настилом, под ним —
## арка, её тёмная кора — фон. Пустая середина лагеря (место ядра) — как раз посреди арки, а
## панели и лампы по бокам от неё встали, как столбики и фонари у ворот.
##
## Здесь — только рисунок и числа. Ставит дерево генератор (World._place_yard), и только
## на лугу без файла мира и без главы кампании: у них у лагеря своё.
##
## Клетки считаются от лагеря: X — столбец от его середины (влево — минус), высота — от
## ряда, где стоит герой на настиле лагеря (0), вверх.

## Столбец левого края рисунка.
const X0: int = -15
## Рисунок сверху вниз. L — листва, T — кора, p — доски, R — черепица, o — гирлянда,
## G — стекло (окно). Фоны (клетка остаётся, какой была): w — дощатая стенка, h — дупло
## (арка под стволом и клетка ветки под домиком, где её пересекает лиана), C — сундук с
## гостинцами (за ним та же стенка). Пробел — не трогать.
const ROWS: PackedStringArray = [
	"          LLLLLLLLLLL          ",
	"    LLLLLLLLLLoLLLLLLLLLLLL    ",
	"  LLLLLLLLLLLLLLLLLLoLLLLLLLL  ",
	" LLLLLLoLLLLLLLLLLLLLLLLoLLLLL ",
	"LLLLLLLLLLLLLLLLLLLLLLLLLLLLLLL",
	"LLLLLLLLLoLLLLLLLLLLLLLLLLLLLLL",
	"LLoLLLLLLLLL     TLLLLLLLLLoLLL",
	" LLLRRRRLLL      TLLLLLoLLLLLL ",
	" LRRRRRRRRL TTTTTTLLLLLLLLLLL  ",
	" RRRRRRRRRR TTTTTT LoLLLLLL    ",
	"  pwwowwwpo  TTTTT             ",
	"  Gwwwwww    TTTTT             ",
	"  pwCwwww    TTTTT             ",
	"  ppppppppp  TTTTT             ",
	"         TThTTTTTT             ",
	"             TTTTT             ",
	"             TTTTT             ",
	"             ThhhT             ",
	"             hhhhh             ",
	"             hhhhh             ",
	"             hhhhh             ",
	"             hhhhh             ",
	"             hhhhh             ",
]
## Ствол: столбцы от и до, высота верхней клетки. На ней стоят — это макушка. Слева к ней
## прирос сук (столбец TOP_X.x): с лианы шаг вправо — и котик наверху. Справа на макушке
## перила из коры в две клетки: с пятнадцати клеток падают все.
const TRUNK_X: Vector2i = Vector2i(-2, 2)
const TRUNK_TOP: int = 14
## Где стоят на макушке: столбцы от и до (сук и ствол без перил).
const TOP_X: Vector2i = Vector2i(-3, 1)
## Высоты клеток коры посреди ствола: стоят все три — дерево стоит, без подсчёта
## (World.yard_stands).
const STAND_H: Array[int] = [6, 9, 13]
## Клетки двора (#1471): иначе дерево узнаётся по ним на местах рисунка, а не по трём клеткам
## коры — комната в стволе из тех же блоков дерево не рушит (World.yard_share).
const YARD_TILES: Array[int] = [IDs.T.BARK, IDs.T.FOLIAGE, IDs.T.PLANKS, IDs.T.ROOF, IDs.T.GARLAND,
		IDs.T.GLASS]
## Дерево стоит, пока клетки двора держат хотя бы такую долю клеток рисунка. В сохранении
## ребёнка с комнатой в стволе — 0,87 (268 из 307); в файле, записанном до двора, — 0.
const KEEP: float = 0.25
## Арка под стволом: столько клеток над настилом свободно под всем стволом (посередине — на
## клетку больше): вещи лагеря, луч вдоль настила и прыжок на бегу — котик в прыжке достаёт
## головой до 4,6 клетки и за ствол не цепляется. Кора ствола начинается выше.
const ARCH_H: int = 5
## Лиана у ствола: столбец воздуха от этой высоты и до настила (нижняя клетка лианы — та,
## где стоит герой: с настила за неё берутся клавишей «вверх»). Столбец свободен от вещей
## лагеря: между панелью и лампой.
const SHAFT_X: int = -4
const LIANA_TOP: int = 15
## Ветка под домиком: высота её клеток. Идёт от ствола под пол домика; в столбце лианы ветка —
## фон (тёмная кора): лиана висит перед ней и не рвётся, по ней лезут насквозь.
const BRANCH_H: int = 8
## Под деревом мягко — опавшая листва: в этих столбцах падение не ранит (World.yard_soft).
## С домика, крыши и макушки падают все, а двор — не место, где новичок гибнет в первую
## минуту. Вся площадка лагеря: крона накрывает её целиком.
const SOFT_X: Vector2i = Vector2i(-17, 17)
## Листва лежит на настиле, а не в шахте: мягко там, где герой приземлился не глубже стольких
## клеток под ним. Вырыл под деревом колодец на сорок клеток — падать в него больно.
const SOFT_DEPTH: int = 2
## Гостинцы в сундуке домика.
const GIFTS: Array = [[IDs.I.APPLE, 6], [IDs.I.FIREWORK, 6], [IDs.I.SEED_APPLE, 2], [IDs.I.LAMP, 4]]
## Первый кадр новой игры (main.gd, ViewZoom.intro): камера смотрит на этот столбец и эту
## высоту — середину дерева.
const INTRO_X: int = 0
const INTRO_H: int = 11
## С самого начала туман открыт над двором, лагерем и лугом вокруг — на весь первый кадр и
## на широкий экран телефона: столбцы от и до. По высоте — от неба над кроной до пары клеток
## под травой (World._yard_reveal): пещеры под двором остаются закрытыми.
const OPEN_X: Vector2i = Vector2i(-48, 48)
const OPEN_SKY: int = 10
const OPEN_GROUND: int = 2
## Дом — на виду всегда: в этих столбцах (двор и лагерь) исследованное не затемняется, даже
## когда герой отошёл (World.yard_lit_rect, FogLayer). Луг по бокам темнеет как обычно.
const LIT_X: Vector2i = Vector2i(-24, 24)
## С макушки открывается карта: столько столбцов в каждую сторону от ствола, столько рядов
## неба над макушкой и столько рядов под травой.
const VIEW_HALF: int = 110
const VIEW_SKY: int = 10
const VIEW_GROUND: int = 3
## Коды фона клетки — те же, что World.SHEATH_PLANK и World.SHEATH_HOLLOW (сценарий сверяет).
const BACK_PLANK: int = 2
const BACK_HOLLOW: int = 3

## --- Занятия первой минуты (этап Д3а): батут, яблоня и лужа с рыбкой — без рецептов, лапами.
## Всё слева от ядра и на площадке, которую выровнял лагерь (World._flatten, ±17 столбцов):
## землю за ней двор не трогает, коридор справа от ядра пуст, как был (ADR-012 § 3), а вещи
## лагеря стоят, где стояли. Ставит World._place_yard_toys; яблоню — World._place_plants.
## Батут: резина вместо травы и земли слева от лагеря — столбцы от и до и сколько слоёв (чем
## толще резина, тем выше подбрасывает: два слоя — до пятнадцати клеток, Balance.RUBBER_*).
## Над ним открытое небо: домик правее, а листва кроны проходная.
const TRAMPOLINE_X: Vector2i = Vector2i(-17, -15)
const TRAMPOLINE_LAYERS: int = 2
## Яблоня со спелыми яблоками: столбец ствола — между батутом и вентиляцией лагеря (−13).
const APPLE_X: int = -14
## Лужа с рыбкой — на настиле лагеря, между панелью (−9) и терминалом (−6): они держат воду, как
## стенки корытца, дно — плита. Столбцы от и до; вода — в ряду над настилом (высота 0). Не яма:
## через лужу идут, как шли, только шлёпают по воде, а выпрыгнуть из неё — на клетку, как на
## панель рядом.
const POND_X: Vector2i = Vector2i(-8, -7)
## Сколько рыбы держит лужа (Fishery, пятое поле её записи в World.lakes). Новый мир начинается с
## полной лужей; рыба не клюёт, когда её меньше двух (Balance.FISH_MIN): две рыбки ловятся сразу,
## а дальше лужа ждёт, пока рыба подрастёт, — ферму из неё не сделать.
const POND_FISH: int = 3
## Рыбок в луже видно столько (WaterLife): лужа маленькая.
const POND_CRITTERS: int = 1

## --- Пушок-сосед и колокольчик (этап Д3б): первое задание — от котика, а не от экрана.
## Пушок дремлет на крыльце домика: открытый край пола домика у лианы (столбцы −6…−5, высота 10 —
## над полом на высоте 9). С лианы до него шаг. Где он стоит: столбец и высота клетки.
const NEIGHBOUR_X: int = -5
const NEIGHBOUR_H: int = 10
## Колокольчик на столбике — в арке под стволом, у самой лианы: до него дотягиваются с первой
## секунды. Позвонил — Пушок наверху просыпается и зовёт к себе. Клетка ряда над настилом
## между панелью лагеря (−2) и местом ядра (0); это узел, не тайл: проходу он не мешает.
const BELL_X: int = -1
const BELL_H: int = 0

## --- Указатель (этап Д4): столбик с дощечками «Мурград» и «Озеро» — направление без карты.
## Справа на ровной траве площадки, за настилом: виден с первой секунды. Узел, не тайл.
const SIGN_X: int = 14


static func width() -> int:
	return ROWS[0].length()


static func height() -> int:
	return ROWS.size()


## Тайл символа рисунка; −1 — символ не тайл (фон, сундук, пробел).
static func tile_of(ch: String) -> int:
	match ch:
		"L":
			return IDs.T.FOLIAGE
		"T":
			return IDs.T.BARK
		"p":
			return IDs.T.PLANKS
		"R":
			return IDs.T.ROOF
		"o":
			return IDs.T.GARLAND
		"G":
			return IDs.T.GLASS
	return -1


## Фон клетки для символа рисунка (код World.SHEATH_*); 0 — символ не фон.
static func back_of(ch: String) -> int:
	match ch:
		"w", "C":
			return BACK_PLANK
		"h":
			return BACK_HOLLOW
	return 0


## Клетка мира для столбца рисунка i и его ряда r. camp — клетка героя посреди лагеря
## (World.beacon_cell: столбец середины и ряд над настилом).
static func cell(camp: Vector2i, i: int, r: int) -> Vector2i:
	return Vector2i(camp.x + X0 + i, camp.y - (ROWS.size() - 1 - r))


## Клетка мира по столбцу от лагеря и высоте над настилом.
static func at(camp: Vector2i, x: int, h: int) -> Vector2i:
	return Vector2i(camp.x + x, camp.y - h)


## Символ рисунка в клетке мира c; пробел — клетка не из рисунка.
static func char_at(camp: Vector2i, c: Vector2i) -> String:
	var i: int = c.x - camp.x - X0
	var r: int = ROWS.size() - 1 - (camp.y - c.y)
	if r < 0 or r >= ROWS.size() or i < 0 or i >= ROWS[r].length():
		return " "
	return ROWS[r][i]


## Рамка рисунка в клетках мира.
static func rect(camp: Vector2i) -> Rect2i:
	return Rect2i(camp.x + X0, camp.y - (ROWS.size() - 1), ROWS[0].length(), ROWS.size())


## Макушка: клетки, где стоит герой на верху ствола (и клетка над ними — прыгнул).
static func top_rect(camp: Vector2i) -> Rect2i:
	return Rect2i(camp.x + TOP_X.x, camp.y - TRUNK_TOP - 2, TOP_X.y - TOP_X.x + 1, 2)


## Клетки занятий первой минуты, которые меняют землю лагеря: батут (резина) и лужа (вода), в
## том порядке, в каком их ставит генератор. camp — как у cell.
static func toy_cells(camp: Vector2i) -> Dictionary:
	var out: Dictionary = {}
	var ground: int = camp.y + 1
	for x in range(TRAMPOLINE_X.x, TRAMPOLINE_X.y + 1):
		for k in TRAMPOLINE_LAYERS:
			out[Vector2i(camp.x + x, ground + k)] = IDs.T.RUBBER
	for x in range(POND_X.x, POND_X.y + 1):
		out[Vector2i(camp.x + x, camp.y)] = IDs.T.WATER
	return out


## Где стоит Пушок-сосед: середина тела над полом крыльца, px мира.
static func neighbour_pos(camp: Vector2i) -> Vector2:
	return _stand_pos(at(camp, NEIGHBOUR_X, NEIGHBOUR_H))


## Где стоит колокольчик: низ столбика — на настиле, px мира.
static func bell_pos(camp: Vector2i) -> Vector2:
	var c: Vector2i = at(camp, BELL_X, BELL_H)
	return Vector2(float(c.x * World.TILE) + World.TILE * 0.5, float((c.y + 1) * World.TILE))


## Где стоит указатель: низ столбика — на траве площадки, px мира.
static func signpost_pos(camp: Vector2i) -> Vector2:
	var c: Vector2i = at(camp, SIGN_X, 0)
	return Vector2(float(c.x * World.TILE) + World.TILE * 0.5, float((c.y + 1) * World.TILE))


## Индексы клеток мира (y * w + x), где рисунок ставит клетку (tile_of ≥ 0); за краем мира —
## мимо. По ним World.yard_share узнаёт дерево.
static func drawing_cells(camp: Vector2i, w: int, h: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for r in ROWS.size():
		var row: String = ROWS[r]
		for i in row.length():
			if tile_of(row[i]) < 0:
				continue
			var c: Vector2i = cell(camp, i, r)
			if c.x >= 0 and c.x < w and c.y >= 0 and c.y < h:
				out.append(c.y * w + c.x)
	return out


## Где стоит котик в клетке c, px мира: Пушок на крыльце или там, куда перебрался
## (YardNeighbour.perch_cell).
static func stand_pos(c: Vector2i) -> Vector2:
	return _stand_pos(c)


## Середина тела котика, стоящего в клетке c на полу под ней (рост котика — 22 px).
static func _stand_pos(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + World.TILE * 0.5, float((c.y + 1) * World.TILE) - 11.0)


## Запись лужи для World.lakes: [левый край, ширина, уровень воды, глубина, сколько рыбы держит].
static func pond_lake(camp: Vector2i) -> Array:
	return [camp.x + POND_X.x, POND_X.y - POND_X.x + 1, camp.y, 1, POND_FISH]
