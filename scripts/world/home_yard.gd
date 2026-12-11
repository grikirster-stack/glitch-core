class_name HomeYard
extends RefCounted
## Двор у Большого дерева (ADR-012, docs/home-yard.md): дерево с домиком слева от лагеря.
##
## Отзыв детей — «место старта не нравится»: ровная площадка, над ней пусто, потрогать
## нечего. Теперь у лагеря стоит дерево из блоков: его видно с первой секунды, на него
## лезут, в домике на ветке — сундук с гостинцами, с макушки видно далеко. Блоки дерева —
## обычные: домик можно достроить, крону — разобрать на листву.
##
## Здесь — только рисунок и числа. Ставит дерево генератор (World._place_yard), и только
## на лугу без файла мира и без главы кампании: у них у лагеря своё.
##
## Клетки считаются от лагеря: X — столбец от его середины (влево — минус), высота — от
## ряда, где стоит герой на настиле лагеря (0), вверх.

## Столбец левого края рисунка.
const X0: int = -33
## Рисунок сверху вниз. L — листва, T — кора, H — дупло (арка под стволом), p — доски,
## R — черепица, o — гирлянда, G — стекло (окно), w — дощатая стенка (фон: клетка остаётся
## воздухом), C — сундук с гостинцами (за ним та же стенка). Пробел — не трогать.
const ROWS: PackedStringArray = [
	"          LLLLLLLLLLL        ",
	"   LLLLLLLLLoLLLLLLLLLLLL    ",
	"  LLLLLLLLLLLLLLLoLLLLLLLLL  ",
	" LLLLLLoLLLLLLLLLLLLLLoLLLLL ",
	" LLLLLLLLLLLLLLLLLLLLLLLLLLLL",
	"LLLLLLLLLLoLLLLLLLLLLLLLLLLLL",
	"LLoLLLLLLLLLLL   TLLLLLLLLoLL",
	" LLLLRRRRRLLL    TLLLLLoLLLLL",
	" LLRRRRRRRRRL TTTTLLLLLLLLLL ",
	"  RRRRRRRRRRR TTTT LoLLLLLL  ",
	"   pwwwwowwpo TTTT           ",
	"   Gwwwwwww   TTTT           ",
	"   pwCwwwww   TTTT           ",
	"   pppppppppp TTTT           ",
	"           TT TTTT           ",
	"              TTTT           ",
	"              TTTT           ",
	"              TTTT           ",
	"           pp TTTT           ",
	"           oT TTTT           ",
	"              THHT           ",
	"              HHHH           ",
	"              HHHH           ",
]
## Ствол: столбцы от и до, высота верхней клетки. На ней стоят — это макушка. Справа на
## макушке — перила из коры в две клетки: с пятнадцати клеток падать больно, а слева под
## макушкой лаз с резиной на дне.
const TRUNK_X: Vector2i = Vector2i(-19, -16)
const TRUNK_TOP: int = 14
## Лаз вдоль левого бока ствола: столбец воздуха с лианой от этой высоты и до самой земли
## (нижняя клетка лианы — та, где стоит герой: с земли за неё берутся клавишей «вверх»).
const SHAFT_X: int = -20
const LIANA_TOP: int = 15
## Резина под лазом, вровень с землёй: столбцы от и до, слоёв. Упал с домика — подбросило.
const PIT_X: Vector2i = Vector2i(-21, -20)
const PIT_LAYERS: int = 2
## Полоса земли под деревом, которую двор ровняет под уровень лагеря. Её левый столбец и ещё
## один за ним (−24) — ступеньки к лугу слева (World._place_yard). Левее не трогаем: растения
## мира встают по рельефу (World._place_plants) и нумеруются по порядку — сдвинь рельеф у
## клетки −27 (она сверяет ровность до −25), и в старом сохранении срубленным окажется другое дерево.
const FLAT_X: Vector2i = Vector2i(-23, -18)
## Под деревом мягко — опавшая листва: в этих столбцах падение не ранит (World.yard_soft).
## С домика, крыши и макушки падают все, а двор — не место, где новичок гибнет в первую
## минуту. От края рисунка слева (с запасом на разбег) до вентиляции у настила лагеря.
const SOFT_X: Vector2i = Vector2i(-36, -13)
## Листва лежит на земле, а не в шахте: мягко там, где герой приземлился не глубже стольких
## клеток под травой. Вырыл под деревом колодец на сорок клеток — падать в него больно.
const SOFT_DEPTH: int = 2
## Гостинцы в сундуке домика.
const GIFTS: Array = [[IDs.I.APPLE, 6], [IDs.I.FIREWORK, 6], [IDs.I.SEED_APPLE, 2], [IDs.I.LAMP, 4]]
## Первый кадр новой игры (main.gd, ViewZoom.intro): камера смотрит на этот столбец и эту
## высоту — середину двора, от края кроны до правого края лагеря. INTRO_SPAN — сколько клеток
## по ширине должно влезть в кадр; не влезло (телефон стоя) — камера смотрит на INTRO_X_NARROW,
## на дерево.
const INTRO_X: int = -8
const INTRO_X_NARROW: int = -17
const INTRO_H: int = 11
const INTRO_SPAN: int = 54
## С самого начала туман открыт над двором, лагерем и лугом вокруг — на весь первый кадр и
## на широкий экран телефона: столбцы от и до. По высоте — от неба над кроной до пары клеток
## под травой (World._yard_reveal): пещеры под двором остаются закрытыми.
const OPEN_X: Vector2i = Vector2i(-56, 40)
const OPEN_SKY: int = 10
const OPEN_GROUND: int = 2
## Дом — на виду всегда: в этих столбцах (двор и лагерь) исследованное не затемняется, даже
## когда герой отошёл (World.yard_lit_rect, FogLayer). Луг по бокам темнеет как обычно.
const LIT_X: Vector2i = Vector2i(-40, 22)
## С макушки открывается карта: столько столбцов в каждую сторону от ствола, столько рядов
## неба над макушкой и столько рядов под травой.
const VIEW_HALF: int = 110
const VIEW_SKY: int = 10
const VIEW_GROUND: int = 3


static func width() -> int:
	return ROWS[0].length()


static func height() -> int:
	return ROWS.size()


## Тайл символа рисунка; −1 — символ не тайл (стенка, сундук, пробел).
static func tile_of(ch: String) -> int:
	match ch:
		"L":
			return IDs.T.FOLIAGE
		"T":
			return IDs.T.BARK
		"H":
			return IDs.T.BARK_HOLLOW
		"p":
			return IDs.T.PLANKS
		"R":
			return IDs.T.ROOF
		"o":
			return IDs.T.GARLAND
		"G":
			return IDs.T.GLASS
	return -1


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
	return Rect2i(camp.x + TRUNK_X.x, camp.y - TRUNK_TOP - 2, TRUNK_X.y - TRUNK_X.x + 1, 2)
