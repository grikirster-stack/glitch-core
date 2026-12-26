class_name HouseInterior
extends Node2D
## Внутри домика Мурграда — отдельная карта (отзыв ребёнка: «когда провалились
## внутрь, там отдельная карта домика, и если домик в два этажа — можно полазить
## по двум этажам и что-то поделать»).
##
## Карту собирает build() из чертежа домика (VillageHouse): ширина — от ширины
## дома, этажей — сколько у дома снаружи (второй этаж или мансарда — наверх по
## лесенке через люк), пристройка снаружи — кладовка за аркой внутри. Вокруг —
## тёмный фон во весь экран: улицы не видно, ты в гостях. Стены и полы — своя
## коллизия (move_body): мир снаружи не мешает, и внутри ничего не копается.
##
## Дом Города котиков внутри такой же высокий, как снаружи: два, три или четыре этажа, одна
## лесенка сквозь все люки. Ратуша — зал, кабинет и узкая комната часов в башне над входом.
## Первый этаж занят делом дома (VillageHouse.trade): что на вывеске — то и внутри. В банке
## окошко кассира, сейф и стопки монет, в рыбной лавке прилавок со льдом, аквариум и бочка,
## в зелёной — яблоки и ящики, в лавке игрушек — заводная мышка, в пекарне — печь, витрина
## и мешки с мукой, в ратуше — стол с печатью, доска объявлений и флаг. Выше — жильё.
## Прилавки лавок и витрина пекарни торгуют: E — купить товар дня за рыбки (CityShop).
##
## Что поделать (E рядом с вещью):
##   * лежанка — вздремнуть: здоровье полное;
##   * рыбка-секретик — в каждом домике спрятана одна: +2 рыбки (один раз на мир);
##   * книжная полка — обрывки историй мира;
##   * у каждой профессии своё: кресло-качалка старейшины рассказывает про Мурград,
##     наковальня кузнеца звенит, искрит и учит, горшки садовницы расцветают,
##     пульт Зелёнчика пищит, карта Уголька открывает окрестности на миникарте,
##     телескоп Звездочёта показывает небо, мольберт героя — его рисунок.

const C: float = 16.0
## Комната этажа — 4 клетки в высоту, с перекрытием — 5.
const ROOM: int = 4
const STOREY: int = 5
## Ближе — E по вещи; дверь — чуть дальше.
const REACH: float = 20.0
const DOOR_REACH: float = 18.0
## Поверх мира: фон закрывает улицу, герой и хозяин — ещё выше.
const Z: int = 40
const Z_ACTOR: int = 44
## Дальше этого от двери карта не лежит — по сторонам и вверх, px: 15 клеток в ширину, два
## этажа со стенами, с запасом. Так хост проверяет слово клиента «я в домике» (may_cover).
## Дом Города котиков в три-четыре этажа выше: его высоту считает reach_up.
const SPAN: Vector2 = Vector2(260.0, 200.0)
## Этажей внутри самое большее: столько же, сколько у самого высокого дома города снаружи.
const MAX_FLOORS: int = 4
## Самая узкая карта дома Города котиков, клеток со стенами (у домика Мурграда — 10): в пекарне
## в один этаж должны встать печь, витрина, лежанка, мешки с мукой и секретик.
const TRADE_MIN_COLS: int = 11
## Этажей в ратуше: зал, кабинет и комната часов в башне.
const HALL_FLOORS: int = 3
## Комната в башне ратуши: столько свободных колонок (лесенка, механизм часов и секретик).
const TOWER_COLS: int = 5
## Мансарда внутри не у́же стольких свободных колонок: лежанка, секретик, полка и лесенка.
const ATTIC_MIN: int = 6
const BACKDROP: Color = Color("#120C16")
## Обои жилых этажей городского дома (выше первого, по кругу): тёплый, мятный, сиреневый.
const ROOM_TONES: Array = [Color("#FFD8A8"), Color("#BFE8D0"), Color("#D8C8F0")]
const OUT: Color = Color("#2A1E24")
const WOOD: Color = Color("#B08258")
const WOOD_D: Color = Color("#8E623E")
const WOOD_DD: Color = Color("#6A4030")
const GLOW: Color = Color("#FFF27A")

## VOID — мимо дома: ни стены, ни комнаты (над крышей ратуши по бокам от башни). Твёрдая,
## как стена, но не рисуется.
enum Cell { AIR, WALL, LADDER, HATCH, VOID }

## Подписи вещей для подсказки «[E] — …».
# i18n: таблица
const ACTIONS: Dictionary = {
	"bed": "вздремнуть на лежанке",
	"bowl": "заглянуть в миску",
	"secret": "что-то блестит… поискать",
	"shelf": "почитать книжку",
	"chair": "послушать историю",
	"yarn": "поиграть с клубком",
	"anvil": "постучать по наковальне",
	"forge": "погреться у горна",
	"chest": "открыть сундучок",
	"easel": "посмотреть рисунок",
	"pots": "полить цветы",
	"console": "нажать кнопки пульта",
	"map": "посмотреть карту",
	"backpack": "заглянуть в рюкзак",
	"telescope": "посмотреть в телескоп: куда летит котолёт",
	"globe": "покрутить глобус",
	"oven": "испечь пирог: мука, яйцо, вишни и уголь",
	"stove": "погреться у печки",
	"picks": "посмотреть кирки горняков",
	"fan": "включить вентилятор",
	"lava_lamp": "посмотреть на лавовую лампу",
	"glowcaps": "погладить грибочки-ночники",
	"clock": "посмотреть на часы",
	"picture": "посмотреть картину",
	# Город котиков: лавки, банк, пекарня и ратуша (TRADE_ITEMS).
	# У прилавков лавок подписи нет: их подсказка — товар дня и цена (CityShop).
	"aquarium": "посмотреть на рыбок в аквариуме",
	"barrel": "заглянуть в бочку",
	"teller": "спросить в окошке про свои рыбки",
	"safe": "покрутить ручку сейфа",
	"coins": "пересчитать монетки",
	"toy_shelf": "потрогать игрушки на полке",
	"flour": "потрогать мешок с мукой",
	"desk": "поставить печать ратуши",
	"board": "почитать объявления",
	"flagpole": "помахать флагом города",
	"gears": "посмотреть, как идут часы на башне",
}
## Ширина вещи в клетках.
const WIDTH: Dictionary = {"bed": 2, "forge": 2, "pots": 2, "console": 2, "map": 2, "oven": 2,
		"counter_fish": 2, "aquarium": 2, "counter_green": 2, "teller": 2, "counter_toys": 2,
		"counter_pie": 2, "desk": 2, "board": 2, "gears": 3, "counter_snow": 2, "counter_home": 2}
## Вещи края (Village.biome, как VillageHouse.BIOME_LOOK снаружи): в Снегу печка, в
## Горах кирки горняков и печка, в Адском краю вентилятор и лавовая лампа, в Грибном
## лесу грибочки-ночники, в Городе часы и картина, в Ёлочном лесу — печка в срубе, в Костяном
## краю — кирки раскопщиков.
const BIOME_PROPS: Dictionary = {
	"snow": ["stove"],
	"mountains": ["picks", "stove"],
	"hell": ["fan", "lava_lamp"],
	"mushroom": ["glowcaps"],
	"city": ["clock", "picture"],
	"forest": ["stove"],
	"bones": ["picks"],
}
## Стены комнаты по краю: основа и линии (брёвна, камень, базальт, грибные обои).
const BIOME_ROOM: Dictionary = {
	"snow": [Color("#C08A5A"), Color("#8E5E3A")],
	"mountains": [Color("#A8A6B0"), Color("#7E7C88")],
	"hell": [Color("#5A3A40"), Color("#3A2228")],
	"mushroom": [Color("#E6D6F2"), Color("#C8B0E0")],
	"forest": [Color("#B48A5E"), Color("#82603E")],
	"bones": [Color("#D8B88A"), Color("#AE8A5C")],
}
## Вещи по профессии хозяина (первый этаж) — домики Мурграда. У домов Города котиков
## обстановка по делу дома: TRADE_ITEMS.
const PROF: Dictionary = {
	"elder": ["chair", "yarn"],
	"smith": ["anvil", "forge"],
	"hero": ["easel", "chest", "yarn"],
	"garden": ["pots", "pots"],
	"alien": ["console"],
	"scout": ["map", "backpack"],
	"stars": ["telescope", "globe"],
}
## Первый этаж дома Города котиков — по его делу (VillageHouse.trade): что на вывеске снаружи,
## то и внутри (слова владельца: «банк — значит банк, магазин — значит магазин»). Вещи встают
## по порядку, пока есть место: главная — первой.
const TRADE_ITEMS: Dictionary = {
	"fish": ["counter_fish", "aquarium", "barrel"],
	"green": ["counter_green", "crates", "pots"],
	"bank": ["teller", "safe", "coins"],
	"toys": ["counter_toys", "toy_shelf", "yarn"],
	"bakery": ["oven", "counter_pie", "flour"],
	"hall": ["desk", "board", "flagpole"],
	"home": ["yarn", "pots", "bowl"],
}
## Продавцы за прилавками лавок (#1269, ADR-020 § 6): [шерсть, фартук, шапка, глаза]; шапка — ""
## (видны уши), "baker" — колпак пекаря, "ushanka" — ушанка. Раньше за прилавками было пусто —
## кассир сидел только в банке (teller). Продавец стоит у правого края прилавка, голова над
## товаром; ценник товара дня висит над левым краем (ware_card).
const SELLERS: Dictionary = {
	"counter_fish": [Color("#E8A15A"), Color("#4A8EC8"), "", OUT],
	"counter_green": [Color("#F2E6CC"), Color("#3E9E6A"), "", OUT],
	# Чёрный кот с жёлтыми глазами: тёмные глаза на тёмной шерсти не видно.
	"counter_toys": [Color("#3A3238"), Color("#9A6AC8"), "", Color("#F2C84A")],
	"counter_pie": [Color("#D8B890"), Color("#FFF8EA"), "baker", OUT],
	# Лавка курорта в Снегу (#1328): подмастерье кузнеца — серый, в ушанке и кожаном фартуке.
	"counter_snow": [Color("#B8B4BE"), Color("#7A5038"), "ushanka", OUT],
	# Лавка разведчика в Мурграде (#1877): помощник Уголька — песочный, в мятном фартуке.
	"counter_home": [Color("#E2C08A"), Color("#4FA890"), "", OUT],
}
## Насколько шапка продавца выше головы, px: уши, колпак пекаря, ушанка.
const SELLER_HAT: Dictionary = {"": 3.0, "baker": 6.0, "ushanka": 5.0}
## Лавки вне Города стоят в домах жителей (ADR-020 § 6 и § 9): край (Village.biome) → [вид дома
## (VillageHouse.STYLES, "kind"), прилавок]. В Снегу — лавка курорта в срубе кузнеца (#1328), в
## Мурграде — лавка разведчика в его норе (#1877).
const HOME_SHOPS: Dictionary = {
	"snow": ["smith", "counter_snow"],
	"meadow": ["scout", "counter_home"],
}
## На столько клеток шире комната домика в один этаж, где стоит такой прилавок.
const HOME_SHOP_COLS: int = 3
## Голова продавца с рамкой — квадрат стольких px; верх головы — на столько выше пола: глаза
## (на 4 px ниже верха) над самым высоким товаром прилавка (верх товара — 22 px над полом).
const SELLER_W: float = 10.0
const SELLER_TOP: float = 31.0
## Верх ценника товара дня над полом: ценник с рамкой кончается на 34 px над полом — там, где
## начинаются уши продавца; шнурок — до потолка (комната — 64 px).
const WARE_TOP: float = 61.0
## Ценник редкости (CityShop.RARE, #1323): золотая рамка, бумага потеплее; звёздочка в углу
## вспыхивает раз в RARE_BLINK секунд.
const RARE_GOLD: Color = Color("#E3B341")
const RARE_PAPER: Color = Color("#FFF1C2")
const RARE_BLINK: float = 1.0
## Продавец моргает раз в столько секунд и на столько секунд.
const SELLER_BLINK: float = 4.0
const SELLER_BLINK_LEN: float = 0.15
## Жилые этажи между первым и верхним (по кругу): кухня и детская.
const MIDDLE_ROOMS: Array = [["bowl", "clock", "pots"], ["yarn", "picture", "globe"]]
## Верхний этаж жилого дома и лавки — спальня: лежанка, секретик и полка.
const TOP_ROOM: Array = ["bed", "secret", "shelf"]
## Кабинет ратуши (второй этаж): книги, глобус, картина и часы.
const HALL_OFFICE: Array = ["shelf", "globe", "picture", "shelf", "clock"]
## Комната часов в башне ратуши: механизм — и секретик тому, кто долез.
const HALL_TOWER: Array = ["gears", "secret"]
## Объявления на доске ратуши (по кругу).
# i18n: таблица
const HALL_NOTES: Array = [
	"Объявление: «В Городе праздник! Несите пироги: печь в пекарне всегда горячая».",
	"Объявление: «Канатка ходит от площади над крышами — до самого конца улицы».",
	"Объявление: «Потерялся красный клубок. Нашедшему — мур-спасибо от лавки игрушек».",
	"Объявление: «Часы на башне идут верно. Не веришь — поднимись и проверь».",
	"Объявление: «Колоски для муки растут в сквере у площади, там же гнездо пыхтунов».",
]
# i18n: таблица — сказку переводит interact
const ELDER_TALES: Array = [
	"Давным-давно Мурград был одной лежанкой под звёздами. Потом пришёл второй котик…",
	"Говорят, тени боятся света. Ставь фонари — и спи спокойно.",
	"Котики-летуны шили элитры из перьев ночных птиц. Соберёшь дюжину — сошьёшь и ты!",
	"Рыбки — котячьи монетки. За них в лавке героя новые окрасы и одёжка.",
	"Каждый домик в Мурграде свой. Двух одинаковых не бывает — как котиков.",
]
# i18n: таблица
const SMITH_TIPS: Array = [
	"Дзынь! Кирку не роняй в лаву — не вернётся.",
	"Дзынь-дзынь! Медь — в кузню, камень — на стены, стекло — на окна.",
	"Дзынь! Машину забирают обратно клавишей X — смело переставляй.",
	"Дзынь! Ночью стены из стали держат теней лучше камня.",
]
# i18n: таблица
const ALIEN_LINES: Array = [
	"Бип-буп! Связь с родной планетой… Там всё зелёное, даже облака.",
	"Бип! На Мурре восемь краёв: в одном всё в снегу, в другом грибы выше дома!",
	"Буп-бип-бип! Зелёнчик просит не трогать красную кнопку. Ой.",
]

var house: VillageHouse = null
var cols: int = 10
var rows: int = 6
var floors: int = 1
var grid: PackedByteArray = PackedByteArray()
var door_c: int = 2
var ladder_c: int = -1
## Кладовка (от пристройки): колонки [x, y) первого этажа; x < 0 — нет.
var store: Vector2i = Vector2i(-1, -1)
## Свободные колонки каждого этажа: [x, y) (span_of). Пусто — у всех от стены до стены.
var spans: Array = []
## Вещи: {"kind", "c", "w", "f", "done"}.
var items: Array = []
## Окна на задней стене: Rect2 в локальных px.
var windows: Array = []
var host_c: int = 4
var cv = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _tex: ImageTexture = null
var _tex_at: Vector2 = Vector2.ZERO
var _t: float = 0.0
## Короткие анимации: [вид, центр, сколько осталось].
var _fx: Array = []
var _bloom: bool = false
var _talk_i: int = 0
## Какой листок доски ратуши читали последним (−1 — ещё не читали): первым идёт поручение города.
var _board_i: int = -1


func _ready() -> void:
	z_as_relative = false
	z_index = Z
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(delta: float) -> void:
	_t += delta
	for f in _fx:
		f[2] = float(f[2]) - delta
	_fx = _fx.filter(func(f: Array) -> bool: return float(f[2]) > 0.0)
	queue_redraw()


# ------------------------------------------------------------------ КАРТА

func build(h: VillageHouse) -> void:
	house = h
	_rng.seed = h.signature().hash()
	floors = HouseInterior.storeys_of(h)
	cols = HouseInterior.cols_of(h)
	rows = 1 + floors * STOREY
	grid.resize(cols * rows)
	grid.fill(Cell.AIR)
	for r in rows:
		_put(0, r, Cell.WALL)
		_put(cols - 1, r, Cell.WALL)
	for c in cols:
		_put(c, 0, Cell.WALL)
		_put(c, rows - 1, Cell.WALL)
	for f in range(1, floors):
		for c in cols:
			_put(c, slab_row(f), Cell.WALL)
	spans.clear()
	for f in floors:
		spans.append(Vector2i(1, cols - 1))
	# Дверь — там же, где снаружи (по доле ширины дома); карта стоит дверью к двери.
	var dcx: float = h.door_x() + VillageHouse.DOOR_W * 0.5
	door_c = HouseInterior.door_col(h, cols)
	position = Vector2(dcx - (float(door_c) + 0.5) * C, 0.0)
	ladder_c = -1
	if floors > 1:
		ladder_c = 2 if door_c >= cols / 2 else cols - 3
		if h.trade() == "hall":
			_carve_tower()
		else:
			_carve_attic(h)
		# Одна лесенка сквозь все этажи: в каждом перекрытии люк, под ним — ступеньки.
		for f in range(1, floors):
			for r in range(slab_row(f) + 1, slab_row(f - 1)):
				_put(ladder_c, r, Cell.LADDER)
			_put(ladder_c, slab_row(f), Cell.HATCH)
	var ws: int = h.wing_side()
	if ws != 0:
		store = Vector2i(1, 4) if ws < 0 else Vector2i(cols - 4, cols - 1)
	host_c = clampi(cols / 2 + (1 if door_c < cols / 2 else -1), 1, cols - 2)
	_place_items()
	_place_windows()
	# Секретик, найденный в этом мире раньше, уже пуст (флажок профиля).
	for it in items:
		if String(it["kind"]) == "secret":
			it["done"] = Profile.read_flag("secrets", secret_key())
	_tex = null


## Сколько этажей внутри дома h. Домик Мурграда — один, с мансардой или вторым этажом — два.
## Дом Города котиков — сколько снаружи (два, три или четыре): большой дом и внутри большой.
## Ратуша — три: зал, кабинет и комната часов в башне.
static func storeys_of(h: VillageHouse) -> int:
	if h.trade() == "hall":
		return HALL_FLOORS
	if h.townhouse():
		return clampi(h.floors(), 2, MAX_FLOORS)
	return 2 if h.has_upper() else 1


## Башня ратуши стоит над входом: верхний этаж — узкая комната над дверью, по бокам от неё
## над крышей пусто (Cell.VOID). Лесенка идёт вдоль стены башни, с дальней от двери стороны.
func _carve_tower() -> void:
	var lo: int = clampi(door_c - TOWER_COLS / 2, 2, cols - 2 - TOWER_COLS)
	var hi: int = lo + TOWER_COLS
	_carve_top(lo, hi)
	ladder_c = hi - 1 if hi - 1 - door_c >= door_c - lo else lo


## Мансарда (#1044) и второй этаж над домом с пристройкой снаружи у́же корпуса — внутри верхний
## этаж той же доли ширины (upper_span), по бокам от его стен пусто, как у башни ратуши.
## Лесенка, если оказалась мимо мансарды, — у её стены, дальней от двери.
func _carve_attic(h: VillageHouse) -> void:
	var room: Vector2i = HouseInterior.upper_span(h, cols)
	if room == Vector2i(1, cols - 1):
		return
	_carve_top(room.x, room.y)
	if ladder_c < room.x or ladder_c >= room.y:
		ladder_c = room.y - 1 if room.y - 1 - door_c >= door_c - room.x else room.x


## Верхний этаж у́же карты: свободны колонки [lo, hi), по бокам — стены, за ними над крышей
## нижнего этажа пустота (Cell.VOID).
func _carve_top(lo: int, hi: int) -> void:
	var top: int = floors - 1
	spans[top] = Vector2i(lo, hi)
	for r in range(0, slab_row(top)):
		for c in cols:
			if c < lo - 1 or c > hi:
				_put(c, r, Cell.VOID)
			elif c == lo - 1 or c == hi:
				_put(c, r, Cell.WALL)


## Свободные колонки верхнего этажа дома h на карте шириной n: та же доля ширины, что у верхнего
## этажа снаружи (VillageHouse.upper_cols), но не у́же ATTIC_MIN. Во всю ширину — Vector2i(1, n - 1).
static func upper_span(h: VillageHouse, n: int) -> Vector2i:
	var full: Vector2i = Vector2i(1, n - 1)
	var up: Vector2i = h.upper_cols()
	if up.x < 0 or h.body_cols <= 0 or (up.x <= 0 and up.y >= h.body_cols):
		return full
	var inner: float = float(n - 2)
	var lo: int = 1 + int(round(float(up.x) / float(h.body_cols) * inner))
	var hi: int = 1 + int(round(float(up.y) / float(h.body_cols) * inner))
	while hi - lo < ATTIC_MIN and (lo > 1 or hi < n - 1):
		if lo > 1:
			lo -= 1
		if hi - lo < ATTIC_MIN and hi < n - 1:
			hi += 1
	return Vector2i(lo, hi)


## Свободные колонки этажа f: [x, y). Обычно — от стены до стены; башня ратуши у́же.
func span_of(f: int) -> Vector2i:
	if f >= 0 and f < spans.size():
		return spans[f]
	return Vector2i(1, cols - 1)


## Ряд перекрытия под этажом f (у первого этажа — пол всей карты).
func slab_row(f: int) -> int:
	return rows - 1 - f * STOREY


## Пол этажа f (локальный y поверхности).
func floor_y(f: int) -> float:
	return -float(f * STOREY) * C


func _put(c: int, r: int, v: int) -> void:
	if c >= 0 and c < cols and r >= 0 and r < rows:
		grid[r * cols + c] = v


func cell(c: int, r: int) -> int:
	if c < 0 or c >= cols or r < 0 or r >= rows:
		return Cell.WALL
	return grid[r * cols + c]


## Прилавок лавки в доме жителя h (HOME_SHOPS): лавки других краёв стоят в домах жителей, а не в
## городских домах. "" — в этом доме не торгуют.
static func home_shop(h) -> String:
	var shop: Array = HOME_SHOPS.get(Village.biome, [])
	if h == null or shop.is_empty() or String(h.s()["kind"]) != String(shop[0]):
		return ""
	return String(shop[1])


## Вещи-прилавки дома h, где продают за рыбки (CityShop): в Городе — по делу дома (TRADE_ITEMS),
## в других краях — прилавок в доме жителя (HOME_SHOPS). Хост сверяет по ним покупку героя клиента: карты
## чужого дома у него нет, а вид дома и край — есть.
static func counters_of(h: VillageHouse) -> Array:
	if h == null:
		return []
	var out: Array = (TRADE_ITEMS.get(h.trade(), []) as Array).filter(func(k) -> bool: return CityShop.sells(String(k)))
	if home_shop(h) != "":
		out.append(home_shop(h))
	return out


func _place_items() -> void:
	items.clear()
	var kind: String = String(house.s()["kind"])
	var taken: Array = []
	for f in floors:
		taken.append({})
	taken[0][door_c] = true
	if ladder_c >= 0:
		for f in floors:
			taken[f][ladder_c] = true
	var top: int = floors - 1
	var trade: String = house.trade()
	if trade != "":
		_place_trade(trade, taken)
		return
	# Лавка в доме жителя — первой: прилавку нужны две клетки подряд, а вещей у хозяина много (у
	# кузнеца наковальня, горн и печка, у разведчика карта и рюкзак).
	if home_shop(house) != "":
		_add(home_shop(house), 0, taken, Vector2i(-1, -1), true)
	# Секретик — в кладовке, наверху или где найдётся; лежанка — в спальне наверху.
	if store.x >= 0 and floors == 1:
		_add("secret", 0, taken, store)
	else:
		_add("secret", top, taken)
	_add("bed", top, taken)
	for k in PROF.get(kind, []):
		_add(String(k), 0, taken)
	# Полка — раньше миски: на ней может стоять старая книжка с рецептом (recipe_book), а в
	# тесном домике в один этаж места хватает не всем.
	_add("shelf", top, taken)
	_add("bowl", 0, taken)
	# Вещи края — на первом этаже, нет места — наверху.
	for k2 in BIOME_PROPS.get(Village.biome, []):
		var n0: int = items.size()
		_add(String(k2), 0, taken)
		if items.size() == n0 and floors > 1:
			_add(String(k2), top, taken)


## Обстановка дома Города котиков: первый этаж — по делу дома (TRADE_ITEMS), выше — жильё
## (MIDDLE_ROOMS), на самом верху — спальня с секретиком (TOP_ROOM). Ратуша: зал, кабинет
## и комната часов в башне. Пекарня — тот же порядок: печь, витрина и мешки с мукой встают
## первыми, пока место не занято.
func _place_trade(trade: String, taken: Array) -> void:
	var top: int = floors - 1
	var all: Vector2i = Vector2i(-1, -1)
	var ground: Array = (TRADE_ITEMS.get(trade, TRADE_ITEMS["home"]) as Array).duplicate()
	if floors == 1:
		# Дом в один этаж (пекарня): лежанка и секретик — тут же, за прилавком. Секретик — в
		# кладовке за аркой, если она есть; широкие вещи встают первыми — им нужны две клетки подряд.
		if store.x >= 0:
			_add("secret", 0, taken, store, true)
		for k in TOP_ROOM:
			if not _has_item(String(k)):
				ground.append(k)
		var wide: Array = ground.filter(func(k) -> bool: return int(WIDTH.get(String(k), 1)) > 1)
		ground = wide + ground.filter(func(k) -> bool: return int(WIDTH.get(String(k), 1)) <= 1)
	for k in ground:
		_add(String(k), 0, taken, all, true)
	for f in range(1, floors):
		var room: Array = TOP_ROOM if f == top else MIDDLE_ROOMS[(f - 1) % MIDDLE_ROOMS.size()]
		if trade == "hall":
			room = HALL_TOWER if f == top else HALL_OFFICE
		for k in room:
			_add(String(k), f, taken, all, true)
	if trade == "hall":
		return
	# Часы и картина горожан (BIOME_PROPS) — там, где их ещё нет: внизу, нет места — наверху.
	for k2 in BIOME_PROPS.get(Village.biome, []):
		if _has_item(String(k2)):
			continue
		var n0: int = items.size()
		_add(String(k2), 0, taken, all, true)
		if items.size() == n0:
			_add(String(k2), top, taken, all, true)


func _has_item(kind: String) -> bool:
	for it in items:
		if String(it["kind"]) == kind:
			return true
	return false


## Поставить вещь на свободные клетки этажа f (в диапазоне span, если задан; иначе — во всю
## ширину этажа, span_of). snug — плотно: вплотную к стене или к уже занятой клетке, чтобы
## свободное место не дробилось и широкой вещи (прилавку, аквариуму) хватило двух клеток подряд.
func _add(kind: String, f: int, taken: Array, span: Vector2i = Vector2i(-1, -1), snug: bool = false) -> void:
	var w: int = int(WIDTH.get(kind, 1))
	var room: Vector2i = span if span.x >= 0 else span_of(f)
	var lo: int = room.x
	var hi: int = room.y - w
	var opts: Array = []
	for c in range(lo, hi + 1):
		var ok_c: bool = true
		for k in w:
			if taken[f].has(c + k):
				ok_c = false
		if ok_c:
			opts.append(c)
	if snug:
		var tight: Array = []
		for c in opts:
			if c == lo or c + w == room.y or taken[f].has(c - 1) or taken[f].has(c + w):
				tight.append(c)
		if not tight.is_empty():
			opts = tight
	if opts.is_empty():
		return
	var c0: int = opts[_rng.randi_range(0, opts.size() - 1)]
	for k in w:
		taken[f][c0 + k] = true
	items.append({"kind": kind, "c": c0, "w": w, "f": f, "done": false})


## Окна на задней стене — мимо двери, лесенки и высокой мебели (полка, горн, карта…).
const TALL: Array = ["shelf", "forge", "map", "console", "easel", "telescope", "oven", "stove", "picks",
		"fan", "clock", "picture", "aquarium", "teller", "toy_shelf", "board", "flagpole", "gears"]


func _place_windows() -> void:
	windows.clear()
	for f in floors:
		var busy: Dictionary = {}
		if f == 0:
			busy[door_c] = true
			busy[door_c + 1] = true
			busy[door_c - 1] = true
		if ladder_c >= 0:
			busy[ladder_c] = true
		for it in items:
			if int(it["f"]) == f and String(it["kind"]) in TALL:
				for k in int(it["w"]):
					busy[int(it["c"]) + k] = true
		var room: Vector2i = span_of(f)
		var opts: Array = []
		for c in range(room.x, room.y - 1):
			if not busy.has(c) and not busy.has(c + 1):
				opts.append(c)
		var n: int = 1 if room.y - room.x < 10 else 2
		for k in n:
			if opts.is_empty():
				break
			var c: int = opts.pop_at(_rng.randi_range(0, opts.size() - 1))
			var r: Rect2 = Rect2(float(c) * C + 2.0, floor_y(f) - float(ROOM) * C + 12.0, 24.0, 22.0)
			var clash: bool = false
			for wr in windows:
				if (wr as Rect2).grow(6.0).intersects(r):
					clash = true
			if not clash:
				windows.append(r)


# ------------------------------------------------------------------ ДВИЖЕНИЕ

## Как World.move_body, но по клеткам этой карты. through — сквозь люк (лезем по
## лесенке или жмём вниз): иначе люк — пол сверху.
func move_body(gpos: Vector2, motion: Vector2, size: Vector2, through: bool) -> Dictionary:
	var half: Vector2 = size * 0.5
	var p: Vector2 = gpos - global_position
	var hit_x: bool = false
	var hit_y: bool = false
	if motion.x != 0.0:
		p.x += motion.x
		if _solid_rect(Rect2(p - half, size)):
			hit_x = true
			if motion.x > 0.0:
				p.x = floorf((p.x + half.x) / C) * C - half.x - 0.01
			else:
				p.x = (floorf((p.x - half.x) / C) + 1.0) * C + half.x + 0.01
	if motion.y != 0.0:
		var prev_bottom: float = p.y + half.y
		p.y += motion.y
		var land_hatch: bool = motion.y > 0.0 and not through and _hatch_under(p, half, prev_bottom)
		if _solid_rect(Rect2(p - half, size)) or land_hatch:
			hit_y = true
			if motion.y > 0.0:
				p.y = floorf((p.y + half.y) / C) * C - half.y - 0.01
			else:
				p.y = (floorf((p.y - half.y) / C) + 1.0) * C + half.y + 0.01
	return {"position": p + global_position, "hit_x": hit_x, "hit_y": hit_y}


func _solid_rect(r: Rect2) -> bool:
	var c0: int = floori(r.position.x / C)
	var c1: int = floori((r.end.x - 0.001) / C)
	var r0: int = floori(r.position.y / C) + rows - 1
	var r1: int = floori((r.end.y - 0.001) / C) + rows - 1
	for rr in range(r0, r1 + 1):
		for cc in range(c0, c1 + 1):
			var v: int = cell(cc, rr)
			if v == Cell.WALL or v == Cell.VOID:
				return true
	return false


func _hatch_under(p: Vector2, half: Vector2, prev_bottom: float) -> bool:
	var bottom: float = p.y + half.y
	var rr: int = floori((bottom - 0.001) / C) + rows - 1
	var row_top: float = float(rr - (rows - 1)) * C
	if prev_bottom > row_top + 0.5:
		return false
	for cc in range(floori((p.x - half.x) / C), floori((p.x + half.x - 0.001) / C) + 1):
		if cell(cc, rr) == Cell.HATCH:
			return true
	return false


## Тело касается лесенки (середина тела над её клеткой).
func ladder_at(gpos: Vector2, size: Vector2) -> bool:
	var p: Vector2 = gpos - global_position
	var c: int = floori(p.x / C)
	var r0: int = floori((p.y - size.y * 0.5) / C) + rows - 1
	var r1: int = floori((p.y + size.y * 0.5 + 1.0) / C) + rows - 1
	for rr in range(r0, r1 + 1):
		var v: int = cell(c, rr)
		if v == Cell.LADDER or v == Cell.HATCH:
			return true
	return false


## Ноги тела — над самым полом этажа, не выше reach px: отпустишь лесенку — встанешь на него. Пол
## у лесенки — люк (держит, пока не лезешь сквозь него), а внизу — земля.
func over_floor(gpos: Vector2, size: Vector2, reach: float = 3.0) -> bool:
	var p: Vector2 = gpos - global_position
	var bottom: float = p.y + size.y * 0.5
	var rr: int = floori((bottom + reach) / C) + rows - 1
	var row_top: float = float(rr - (rows - 1)) * C
	return bottom <= row_top + 0.5 and cell(floori(p.x / C), rr) in [Cell.HATCH, Cell.WALL]


## Ноги тела — в верхней половине люка: чуть ниже пола этажа. Отпустил клавиши — котик
## долезает до пола сам, а не висит в перекрытии.
func in_hatch_top(gpos: Vector2, size: Vector2) -> bool:
	var p: Vector2 = gpos - global_position
	var bottom: float = p.y + size.y * 0.5
	var rr: int = floori(bottom / C) + rows - 1
	var depth: float = bottom - float(rr - (rows - 1)) * C
	return depth > 0.5 and depth <= C * 0.5 and cell(floori(p.x / C), rr) == Cell.HATCH


## Середина лесенки по x (глобально) — на ней герой выравнивается.
func ladder_x() -> float:
	return global_position.x + (float(ladder_c) + 0.5) * C


## Ширина карты дома h, клеток со стенами. Домик в один этаж с лавкой (HOME_SHOPS) — шире: прилавок
## не должен выживать вещи хозяина (карту и рюкзак разведчика).
static func cols_of(h: VillageHouse) -> int:
	var shop: int = HOME_SHOP_COLS if home_shop(h) != "" and not h.has_upper() else 0
	return clampi(h.body_cols + 4 + shop, TRADE_MIN_COLS if h.trade() != "" else 10, 15)


## Колонка двери на карте шириной cols: там же, где снаружи, — по доле ширины дома.
static func door_col(h: VillageHouse, cols: int) -> int:
	var dcx: float = h.door_x() + VillageHouse.DOOR_W * 0.5
	var frac: float = clampf(dcx / maxf(h.wall_w(), 1.0), 0.0, 1.0)
	return clampi(int(round(frac * float(cols - 3))) + 1, 1, cols - 2)


## Края карты дома h по x в мире — (левый, правый) — без самой карты: она стоит дверью к двери.
## Карта шире дома, поэтому у домов Города котиков, что стоят стена к стене, карты накрывают
## друг друга на две-шесть клеток: по месту героя его дом не угадать (#1037, Player.net_house).
static func span_x(h: VillageHouse) -> Vector2:
	var n: int = cols_of(h)
	var x0: float = h.door_pos().x - (float(door_col(h, n)) + 0.5) * C
	return Vector2(x0, x0 + float(n) * C)


## Точка лежит на этой карте (вместе со стенами), глобально.
func covers(gpos: Vector2) -> bool:
	var p: Vector2 = gpos - global_position
	return p.x >= 0.0 and p.x < float(cols) * C and p.y >= -float(rows - 1) * C and p.y < C


## Может ли карта домика с дверью door (мировые px) накрывать точку p — без самой карты:
## хост её не строит, пока в домик не вошёл его герой. up — насколько выше двери лежит карта
## (reach_up: у высокого дома города — больше).
static func may_cover(door: Vector2, p: Vector2, up: float = SPAN.y) -> bool:
	return absf(p.x - door.x) <= SPAN.x and p.y >= door.y - up and p.y <= door.y + 3.0 * C


## Насколько выше двери лежит карта дома h, px. Домик в один-два этажа — SPAN.y, как было; дом
## Города котиков в три-четыре этажа — по своим этажам. Одной большой меркой на все дома
## обойтись нельзя: над норой разведчика, что ниже улицы, «в гостях» оказался бы и герой,
## стоящий на этой улице.
static func reach_up(h: VillageHouse) -> float:
	return maxf(SPAN.y, float(storeys_of(h) * STOREY + 1) * C + 24.0)


# ------------------------------------------------------------------ ТОЧКИ И E

## Где стоит герой, когда вошёл (глобально, центр тела).
func door_spawn() -> Vector2:
	return global_position + Vector2((float(door_c) + 0.5) * C, -11.0)


func door_near(gpos: Vector2) -> bool:
	return gpos.distance_to(door_spawn()) < DOOR_REACH


## E у двери — выйти: герой у двери, и дверь к нему не дальше ближней вещи. Вещь вплотную к
## двери (прилавок, миска) — не дверь: кто ближе к герою, тому и E. Раньше дверь забирала E
## у всего, что стояло в соседней клетке: подошёл к миске — вышел на улицу.
func door_first(gpos: Vector2) -> bool:
	if not door_near(gpos):
		return false
	var it: Dictionary = item_near(gpos)
	return it.is_empty() or gpos.distance_to(door_spawn()) <= item_pos(it).distance_to(gpos)


## Где стоит хозяин дома (глобально).
func host_pos() -> Vector2:
	return global_position + Vector2((float(host_c) + 0.5) * C, -11.0)


## Этаж, на котором точка (по высоте).
func floor_of(gpos: Vector2) -> int:
	var y: float = gpos.y - global_position.y
	return clampi(int(floorf(-y / (float(STOREY) * C))), 0, floors - 1)


func item_pos(it: Dictionary) -> Vector2:
	return global_position + Vector2((float(it["c"]) + float(it["w"]) * 0.5) * C, floor_y(int(it["f"])) - 11.0)


## Ближайшая вещь в радиусе E на том же этаже ({} — нет) и расстояние до неё.
func item_near(gpos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = REACH + 8.0
	var f: int = floor_of(gpos)
	for it in items:
		if int(it["f"]) != f:
			continue
		var reach: float = REACH + float(int(it["w"]) - 1) * 8.0
		var d: float = item_pos(it).distance_to(gpos)
		if d < reach and d < best_d:
			best_d = d
			best = it
	return best


## Подсказка внизу экрана: дверь, вещь, лесенка ("" — ничего). host — где хозяин, до которого
## достаёт E: он ближе вещи — E говорит с ним, и о вещи подсказка молчит. Раньше она звала
## «вздремнуть на лежанке», а E заводила разговор.
func hint_at(gpos: Vector2, host: Vector2 = Vector2.INF) -> String:
	if door_first(gpos):
		return Tr.s("[E] — выйти из домика")
	# Стоишь прямо у лесенки — сначала про неё (вещь рядом подождёт).
	if ladder_c >= 0 and absf(gpos.x - ladder_x()) < 6.0 and ladder_at(gpos, Vector2(12.0, 22.0)):
		return Tr.s("W / S — лезть по лесенке")
	var it: Dictionary = item_near(gpos)
	if not it.is_empty() and host.distance_to(gpos) < item_pos(it).distance_to(gpos):
		return ""
	if not it.is_empty():
		# Прилавок лавки: подсказка говорит, что сегодня продают и почём (CityShop); в редкую
		# смену — что это редкость.
		var deal: String = CityShop.hint(String(it["kind"]), Game.day_number)
		if deal != "":
			return deal
		# Ратуша: на доске — поручение города, у стола с печатью его сдают (CityBoard).
		var errand: String = errand_hint(String(it["kind"]))
		if errand != "":
			return errand
		return "[E] — %s" % Tr.s(String(ACTIONS.get(String(it["kind"]), "посмотреть")))   # i18n: таблица — «посмотреть» переводит Tr.s
	if ladder_c >= 0 and ladder_at(gpos, Vector2(12.0, 22.0)):
		return Tr.s("W / S — лезть по лесенке")
	return ""


## Подсказка у доски и стола ратуши, пока в городе есть поручения ("" — обычная подпись вещи).
static func errand_hint(kind: String) -> String:
	if not CityBoard.active():
		return ""
	if kind == "board":
		return Tr.s("[E] — почитать, что просит город")
	if kind == "desk" and not CityBoard.done_today():
		return Tr.f("[E] — сдать поручение города: {ask}", {"ask": CityBoard.ask_text()})
	return ""


## Старая книжка с рецептом зелья края (ADR-029, этап К4; в Адском краю зелье огненное, § 14):
## стоит на полке в доме жителя Brew.book_owner и называет второй дар рецепта — тому, у кого
## котёл уже был в лапах (как и садовница). Первый дар называет садовница, третий ищут котлом.
## "" — полка обычная.
func recipe_book(p) -> String:
	if house == null or Cauldron.book_house() != house:
		return ""
	if p == null or p.get("inv") == null or not bool(p.inv.call("has_seen", IDs.I.CAULDRON)):
		return ""
	var gift: Dictionary = {"gift": Cauldron.names([Cauldron.world_recipe()[1]])}
	match Brew.potion_of(World.biome):   # своё зелье края (ADR-029 § 14–15)
		IDs.I.FIRE_POTION:
			return Tr.f("Старая книжка с рецептами: «Огненное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.ICE_POTION:
			return Tr.f("Старая книжка с рецептами: «Ледяное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.MOUNTAIN_POTION:
			return Tr.f("Старая книжка с рецептами: «Горное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.MUSHROOM_POTION:
			return Tr.f("Старая книжка с рецептами: «Грибное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.CITY_POTION:
			return Tr.f("Старая книжка с рецептами: «Городское зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.FOREST_POTION:
			return Tr.f("Старая книжка с рецептами: «Лесное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
		IDs.I.SAND_POTION:
			return Tr.f("Старая книжка с рецептами: «Песчаное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)
	return Tr.f("Старая книжка с рецептами: «Мышиное зелье нашего края. Один из трёх даров — {gift}. Остальные знают садовница и котёл».", gift)


## E по вещи: что случилось — строка для уведомления.
func interact(it: Dictionary, p) -> String:
	var kind: String = String(it["kind"])
	var at: Vector2 = item_pos(it) - global_position
	var oi: int = house.owner_index()
	# TRANSLATORS: чья миска: «Миска: пекарни.», «Миска: горожанина.», «Миска: героя.»
	var host: String = Village.shown_name(oi) if oi >= 0 else (Tr.s("пекарни") if oi == VillageHouse.BAKERY else
			(Tr.s("горожанина") if oi == VillageHouse.TOWN else Tr.s("героя")))
	# Прилавок лавки Города котиков: E — купить товар дня за рыбки (строку о покупке пишет герой).
	if CityShop.sells(kind) and p != null:
		_fx.append(["mouse" if kind == "counter_toys" else "sparkle", at + (Vector2.ZERO if kind == "counter_toys"
				else Vector2(0.0, -44.0)), 1.6 if kind == "counter_toys" else 0.8])
		p.shop_buy(kind)
		return ""
	match kind:
		"bed":
			# Лежанка в домике — как своя (усталость и сон): котик ложится, спит быстро
			# и лечится; прыжок — проснуться. Уведомление пишет сам герой.
			var spot: Vector2 = item_pos(it) + Vector2(0.0, -9.0)
			if p.sleep_on_bed(spot):
				_fx.append(["zzz", at + Vector2(0.0, -14.0), 2.0])
			return ""
		"secret":
			var key: String = secret_key()
			# Задание дня «найди секретик» (ADR-023, § 7): заглянул в тайник — нашёл, даже если
			# рыбки из него уже забрал в прошлый раз.
			DailyTask.note("secret")
			if bool(it["done"]) or Profile.read_flag("secrets", key):
				it["done"] = true
				return Tr.s("Тут пусто — этот секретик уже найден.")
			it["done"] = true
			Profile.write_flag("secrets", key)
			Game.fish_local(2, "", 0, "secret")
			_fx.append(["sparkle", at + Vector2(0.0, -10.0), 1.4])
			return Tr.s("Секретик! Под подушкой спрятаны рыбки: +2")
		"bowl":
			return Tr.s("Миска: %s. Пахнет рыбкой, но чужое не едим!") % host
		"shelf":
			_fx.append(["page", at + Vector2(0.0, -30.0), 1.2])
			var book: String = recipe_book(p)
			if book != "":
				return book
			return Tr.s("Книжка: «%s»") % Lore.fragment(_rng)
		"chair":
			_talk_i = (_talk_i + 1) % ELDER_TALES.size()
			return Tr.s(String(ELDER_TALES[_talk_i]))
		"yarn":
			_fx.append(["yarn", at, 1.6])
			return Tr.s("Клубок покатился — котик за ним! Мяу!")
		"anvil":
			_fx.append(["sparks", at + Vector2(0.0, -12.0), 0.7])
			_talk_i = (_talk_i + 1) % SMITH_TIPS.size()
			return Tr.s(String(SMITH_TIPS[_talk_i]))
		"forge":
			_fx.append(["sparks", at + Vector2(0.0, -16.0), 0.5])
			return Tr.s("У горна тепло-тепло. Лапки согрелись!")
		"chest":
			return Tr.s("Твой сундучок: камушки, фантики и рисунки. Всё на месте!")
		"easel":
			return Tr.s("Это твой рисунок: розовый домик с трубой, окошком и кустом!")
		"pots":
			_bloom = true
			_fx.append(["drops", at + Vector2(0.0, -20.0), 1.0])
			return Tr.s("Цветы политы — и расцвели!")
		"console":
			_fx.append(["beep", at + Vector2(0.0, -18.0), 1.0])
			_talk_i = (_talk_i + 1) % ALIEN_LINES.size()
			return Tr.s(String(ALIEN_LINES[_talk_i]))
		"map":
			if World.village_cell.x >= 0:
				World.reveal_around(World.village_cell, 70)
			return Tr.s("Уголёк показал тебе карту: окрестности Мурграда открыты на миникарте!")
		"backpack":
			return Tr.s("Рюкзак разведчика: верёвка, фонарик и сухарик в форме рыбки.")
		"telescope":
			# Телескоп звездочёта — миры котолёта (TelescopeView): куда летим, что там, груз.
			if UI.open_telescope(p):
				_fx.append(["spin", at + Vector2(0.0, -26.0), 1.0])
				DailyTask.note("scope")   # задание дня «загляни в телескоп» (ADR-023, § 7)
			return ""
		"globe":
			_fx.append(["spin", at + Vector2(0.0, -16.0), 1.2])
			return Tr.s("Глобус Мурры крутится: вот горы, вот снег, вот грибной лес…")
		"stove":
			_fx.append(["sparks", at + Vector2(0.0, -14.0), 0.5])
			return Tr.s("У печки тепло-тепло! Лапки отогрелись — на морозе без печки никуда.")
		"picks":
			return Tr.s("Кирки горняков: эта — для меди, эта — для железа. В Горах руды больше!")
		"fan":
			_fx.append(["fan", at, 3.0])
			return Tr.s("Вжжж! Вентилятор гонит прохладу — в Адском краю без него жарко.")
		"lava_lamp":
			return Tr.s("Лавовая лампа: пузыри всплывают и тонут. Красиво — и совсем не обжигает!")
		"glowcaps":
			_fx.append(["sparkle", at + Vector2(0.0, -8.0), 1.0])
			return Tr.s("Грибочки-ночники светятся мягко. Тсс, они спят.")
		"clock":
			# Ночь — та же, что у теней (Game.is_night): часы говорили «день», когда они уже вышли.
			return Tr.s("Тик-так! На часах день %d, сейчас %s.") % [Game.day_number,
					Tr.s("ночь — пора спать") if Game.is_night() else Tr.s("день — пора строить")]
		"picture":
			return Tr.s("Картина: фонтан Мурграда с крылатой кошкой и радугой.")
		# --- Город котиков: что на вывеске, то и внутри.
		"aquarium":
			_fx.append(["bubbles", at + Vector2(0.0, -14.0), 1.6])
			return Tr.s("Буль-буль! Рыбки пускают пузыри. Эти не на продажу — это друзья.")
		"barrel":
			_fx.append(["drops", at + Vector2(0.0, -26.0), 0.8])
			return Tr.s("Бочка с селёдкой. Одна машет хвостиком — свежая!")
		"teller":
			# Рыбки живут в профиле игрока (Profile): кассир их только пересчитывает.
			_fx.append(["sparkle", at + Vector2(0.0, -22.0), 1.0])
			Sfx.play("coin", -10.0)
			var fish: int = Game.wallet()
			return Tr.f("Банк Города котиков. Кассир пересчитал: у тебя {n} {fish}. Всё сходится!",
					{"n": fish, "fish": Tr.n(fish, ["рыбка", "рыбки", "рыбок"])})
		"safe":
			_fx.append(["spin", at + Vector2(0.0, -10.0), 1.0])
			return Tr.s("Щёлк-щёлк… Не открывается: сейф закрыт на лапку-замок. Тут рыбки всего города!")
		"coins":
			_fx.append(["sparkle", at + Vector2(0.0, -14.0), 1.0])
			Sfx.play("coin", -12.0, 1.2)
			return Tr.s("Раз монетка, два монетка… Мяу, сбился! Монетки тут — золотые рыбки.")
		"toy_shelf":
			_fx.append(["spin", at + Vector2(0.0, -34.0), 1.0])
			return Tr.s("На полке кубики, мишка и маленький котолёт. Вжух — полетел!")
		"flour":
			_fx.append(["puff", at + Vector2(0.0, -16.0), 0.9])
			return Tr.f("Мешки с мукой. Мука — из колосков: из {n} колосков — мешочек. Апчхи!",
					{"n": Balance.FLOUR_WHEAT})
		"desk":
			_fx.append(["stamp", at + Vector2(-9.0, -15.0), 1.2])
			# Поручение города (CityBoard): сдают здесь; что вышло — говорит герой.
			if CityBoard.active() and p != null:
				p.city_errand()
				return ""
			return Tr.s("Шлёп! На листке — печать ратуши: кошачья лапка.")
		"board":
			_fx.append(["page", at + Vector2(0.0, -30.0), 1.2])
			# Первым листком — поручение города, дальше объявления по кругу, потом снова оно.
			var pages: int = HALL_NOTES.size() + (1 if CityBoard.active() else 0)
			_board_i = (_board_i + 1) % pages
			if CityBoard.active():
				if _board_i == 0:
					return CityBoard.board_line()
				return Tr.s(String(HALL_NOTES[_board_i - 1]))
			return Tr.s(String(HALL_NOTES[_board_i]))
		"flagpole":
			_fx.append(["flag", at, 2.0])
			return Tr.s("Флаг Города котиков: золотая рыбка на синем. Мяу-ура!")
		"gears":
			_fx.append(["chime", at + Vector2(0.0, -30.0), 1.4])
			Sfx.play("gondola_bell", -8.0, 0.55)
			return Tr.s("Бом! Ты внутри часов ратуши: шестерёнки крутят стрелки, маятник считает секунды.")
		"oven":
			# Печь пекарни: у клиента пекёт хост (припасы в инвентаре героя — у него).
			_fx.append(["sparks", at + Vector2(0.0, -14.0), 0.6])
			if p != null and p.get("net_role") == Player.NetRole.OWNER:
				InvOps.send(NetCodec.InvOp.BAKE, {}, func(_ok: bool, text: String) -> void:
					if text != "":
						p._notify(text, Color(1.0, 0.85, 0.6)))
				return ""
			return Tr.shown(HouseInterior.bake(p))
	return ""


## Печь пекарни (Город котиков): печёт то же, что своя печка (Oven.recipe), и выбирает так же —
## по лапе героя (Oven.bake_for): вишня — вишнёвый пирог, яблоко — яблочный, кокос — печенье,
## мука — хлеб; другое в лапе — вишнёвый пирог. Только готово сразу: печь пекарни всегда горячая.
## Считает тот, у кого инвентарь героя (одиночная, хост; клиенту — команда InvOp.BAKE: лапу
## прокси хост знает из ввода). Строка — что сказать: ключ или Tr.pack (переведёт тот, кто
## покажет; выпечка готова — строка из BAKE_READY).
static func bake(p) -> String:
	if p == null or not is_instance_valid(p):
		return ""
	var inv: Inventory = p.get("inv")
	var b: int = Oven.bake_for(Oven.paw_id(p))
	if b < 0:
		b = Oven.PIE
	var todo: Dictionary = Oven.plan(inv, {}, 1, b)
	if not (todo["lack"] as Array).is_empty():
		return Oven.lack_pack(todo["lack"], b)
	for row in todo["take"]:
		inv.remove_id(int(row[0]), int(row[1]))
	var item: int = Oven.item_of(b)
	var left: int = inv.add(item, Oven.out_of(b))
	if left > 0:
		ItemEntity.drop(item, left, p.global_position)
	return String(BAKE_READY[Oven.bake_index(b)])


## Ответ печи пекарни, когда пирог вышел: по нему InvOps отличает «испекла» от «не хватает».
const PIE_READY: String = "Пирог готов! Вишнёвый, с хрустящей корочкой. Ешь (ПКМ) или неси на праздник."   # i18n: таблица
## Ответы печи пекарни по выпечке (номер — Oven.BAKES): вишнёвый пирог, яблочный, хлеб, печенье,
## блинчики.
# i18n: таблица
const BAKE_READY: Array = [
	PIE_READY,
	"Пирог готов! Яблочный, румяный. Ешь (ПКМ) или неси на праздник.",
	"Хлеб готов! Тёплый, с хрустящей корочкой. Ешь (ПКМ) или угости друзей.",
	"Печенье готово! Целая горсть, с кокосовой стружкой. Ешь (ПКМ) или угости друзей.",
	"Блинчики готовы! Горячие, прямо со сковородки. Ешь (ПКМ) или угости друзей.",
]


## Ключ секретика: мир и дом (в профиле — один раз на мир). У домов Города котиков — мир и
## дело дома: свой секретик у банка, у каждой лавки, у ратуши (в башне), у пекарни и один на
## все жилые дома. Раньше ключом был вид фасада: секретик ратуши оказывался «уже найденным»
## в доме горожанина с такими же стенами.
func secret_key() -> String:
	var trade: String = house.trade()
	if trade != "":
		return "%d_%s" % [int(World.world_seed), trade]
	return "%d_%d" % [int(World.world_seed), house.style]


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if house == null or not PixelCanvas.can_draw():
		return
	# Тёмный фон во весь экран: улицы не видно — ты в гостях.
	draw_rect(Rect2(-2400.0, -1800.0, 4800.0 + float(cols) * C, 3600.0), BACKDROP)
	if _tex == null:
		_bake()
	draw_texture(_tex, _tex_at)
	cv = PixelCanvas.live(self)
	_draw_live()
	_draw_wares()
	_draw_errand()


## Товар дня лавок (CityShop): над прилавком висит ценник — значок товара, сколько штук и
## цена в рыбках (над прилавком — у левого края, справа продавец: ware_card). Рисуется каждый
## кадр: со сменой товар другой. Ценник редкости — в золотой рамке, в углу мигает звёздочка.
func _draw_wares() -> void:
	for it in items:
		var deal: Array = CityShop.offer(String(it["kind"]), Game.day_number)
		if deal.is_empty():
			continue
		var card: Rect2 = ware_card(it)
		var rare: bool = CityShop.is_rare(String(it["kind"]), Game.day_number)
		draw_rect(Rect2(card.position.x + 9.0, card.position.y - 3.0, 2.0, 2.0), OUT)
		draw_rect(card.grow(1.0), OUT)
		var paper: Color = RARE_PAPER if rare else Color("#FFF8EA")
		if rare:
			draw_rect(card, RARE_GOLD)
			draw_rect(card.grow(-1.0), paper)
		else:
			draw_rect(card, paper)
		var tex: Texture2D = DB.item_texture(int(deal[0]))
		if tex != null:
			draw_texture_rect(tex, Rect2(card.position + Vector2(2.0, 1.0), Vector2(16.0, 16.0)), false)
		if int(deal[1]) > 1:
			var many: String = "×%d" % int(deal[1])
			var mw: float = PixelCanvas.glyphs_width(many)
			# У ценника редкости число — внутри золотой рамки.
			var right: float = card.end.x - (1.0 if rare else 0.0)
			draw_rect(Rect2(right - mw - 2.0, card.position.y + 11.0, mw + 2.0, 7.0), paper)
			PixelCanvas.draw_glyphs(self, Vector2(right - mw - 1.0, card.position.y + 12.0), many, OUT)
		# Цена: число и рыбка — посередине нижней строки.
		var label: String = str(int(deal[2]))
		var lw: float = PixelCanvas.glyphs_width(label)
		var lx: float = card.position.x + roundf((card.size.x - lw - 9.0) * 0.5)
		var ly: float = card.position.y + 19.0
		PixelCanvas.draw_glyphs(self, Vector2(lx, ly), label, OUT)
		var fish: Color = Color("#F09A4A")
		draw_rect(Rect2(lx + lw + 2.0, ly + 1.0, 4.0, 3.0), fish)
		draw_rect(Rect2(lx + lw + 3.0, ly, 2.0, 5.0), fish)
		draw_rect(Rect2(lx + lw + 6.0, ly, 1.0, 5.0), fish.darkened(0.2))
		draw_rect(Rect2(lx + lw + 3.0, ly + 2.0, 1.0, 1.0), OUT)
		if rare:
			_rare_star(card)


## Звёздочка редкости в правом верхнем углу ценника: крестик из пикселей, раз в секунду вспыхивает.
func _rare_star(card: Rect2) -> void:
	var c: Vector2 = Vector2(card.end.x - 3.0, card.position.y + 2.0)
	var glow: bool = fmod(_t, RARE_BLINK) < RARE_BLINK * 0.5
	var col: Color = Color.WHITE if glow else RARE_GOLD
	draw_rect(Rect2(c.x - 1.0, c.y, 3.0, 1.0), col)
	draw_rect(Rect2(c.x, c.y - 1.0, 1.0, 3.0), col)
	if glow:
		draw_rect(Rect2(c.x - 2.0, c.y, 1.0, 1.0), RARE_GOLD)
		draw_rect(Rect2(c.x + 2.0, c.y, 1.0, 1.0), RARE_GOLD)


## Поручение города (CityBoard): на доске ратуши — листок «что принести», над столом с
## печатью — «что дадут» в золотой рамке. Выполнено — на листке доски печать-лапка, над столом
## пусто. Рисуется каждый кадр: со сменой поручение другое.
func _draw_errand() -> void:
	if house.trade() != "hall" or not CityBoard.active():
		return
	var done: bool = CityBoard.done_today()
	var ord: Dictionary = CityBoard.order()
	for it in items:
		var kind: String = String(it["kind"])
		if (kind != "board" and kind != "desk") or (kind == "desk" and done):
			continue
		var cx: float = roundf((float(it["c"]) + float(it["w"]) * 0.5) * C)
		var card: Rect2 = Rect2(cx - 10.0, floor_y(int(it["f"])) - (47.0 if kind == "board" else 52.0), 20.0, 19.0)
		draw_rect(card.grow(1.0), OUT if kind == "board" else Color("#C8962A"))
		draw_rect(card, Color("#FFFCF6"))
		if kind == "board":
			draw_rect(Rect2(cx - 1.0, card.position.y - 1.0, 2.0, 2.0), Color("#D81E50"))   # кнопка
		if done:
			# Печать ратуши — кошачья лапка: подушечка и три пальчика.
			var ink: Color = Color("#C8283A")
			draw_rect(Rect2(cx - 4.0, card.position.y + 9.0, 8.0, 5.0), ink)
			draw_rect(Rect2(cx - 3.0, card.position.y + 14.0, 6.0, 1.0), ink)
			for dx in [-6.0, -1.0, 4.0]:
				draw_rect(Rect2(cx + float(dx), card.position.y + 4.0, 2.0, 3.0), ink)
			continue
		var pair: Array = ord["ask"] if kind == "board" else ord["give"]
		var tex: Texture2D = DB.item_texture(int(pair[0]))
		if tex != null:
			draw_texture_rect(tex, Rect2(card.position + Vector2(2.0, 1.0), Vector2(16.0, 16.0)), false)
		if int(pair[1]) > 1:
			var many: String = "×%d" % int(pair[1])
			var mw: float = PixelCanvas.glyphs_width(many)
			draw_rect(Rect2(card.end.x - mw - 2.0, card.position.y + 11.0, mw + 2.0, 7.0), Color("#FFFCF6"))
			PixelCanvas.draw_glyphs(self, Vector2(card.end.x - mw - 1.0, card.position.y + 12.0), many, OUT)


func _bake() -> void:
	var st: Dictionary = house.pal if not house.pal.is_empty() else house.s()
	cv = PixelCanvas.baked(Rect2(-4.0, -float(rows - 1) * C - 4.0, float(cols) * C + 8.0, float(rows) * C + 8.0))
	var wall: Color = (st["wall"] as Color).darkened(0.25)
	var paper: Color = (st["wall"] as Color).lightened(0.35)
	var stripe: Color = (st["wall"] as Color).lightened(0.18)
	# Комнаты: обои с полосками и плинтус; в других краях — брёвна, камень, базальт.
	for f in floors:
		var y0: float = floor_y(f) - float(ROOM) * C
		var room: Vector2i = span_of(f)
		var rx: float = float(room.x) * C
		var rw: float = float(room.y - room.x) * C
		if house.cabin():
			_log_wall(y0, st, room)
		elif BIOME_ROOM.has(Village.biome):
			_room_wall(y0, room)
		else:
			# Жилые этажи городского дома — каждый в свой тон; комната часов в башне ратуши —
			# голая кладка. Домик Мурграда и первый этаж — обои в цвет дома, как были.
			var tone: Color = paper
			var line: Color = stripe
			if f > 0 and house.townhouse():
				tone = paper.lerp(ROOM_TONES[(f - 1) % ROOM_TONES.size()], 0.35)
				if house.trade() == "hall" and f == floors - 1:
					tone = (st["wall"] as Color).lightened(0.12)
				line = tone.darkened(0.08)
			cv.draw_rect(Rect2(rx, y0, rw, float(ROOM) * C), tone)
			var x: float = rx + 4.0
			while x < rx + rw - 2.0:
				cv.draw_rect(Rect2(x, y0 + 2.0, 2.0, float(ROOM) * C - 8.0), line)
				x += 10.0
		cv.draw_rect(Rect2(rx, floor_y(f) - 4.0, rw, 4.0), WOOD_D)
	if Village.biome == "snow":
		_fur_rug()
	# Стены — кирпич, перекрытия и пол — доски.
	for r in rows:
		for c in cols:
			if cell(c, r) != Cell.WALL:
				continue
			var cp: Vector2 = Vector2(float(c) * C, float(r - (rows - 1)) * C)
			var slab: bool = r != 0 and c != 0 and c != cols - 1 and not _by_void(c, r)
			if slab:
				cv.draw_rect(Rect2(cp, Vector2(C, C)), WOOD)
				cv.draw_rect(Rect2(cp.x, cp.y + 5.0, C, 1.0), WOOD_D)
				cv.draw_rect(Rect2(cp.x, cp.y + 11.0, C, 1.0), WOOD_D)
				cv.draw_rect(Rect2(cp.x + float((c * 7) % 13), cp.y, 1.0, 5.0), WOOD_D)
			else:
				cv.draw_rect(Rect2(cp, Vector2(C, C)), wall)
				cv.draw_rect(Rect2(cp.x + 2.0, cp.y + 4.0, 10.0, 1.0), (st["line"] as Color).darkened(0.2))
				cv.draw_rect(Rect2(cp.x + 6.0, cp.y + 11.0, 9.0, 1.0), (st["line"] as Color).darkened(0.2))
	# Толстый контур комнат.
	for f in floors:
		var y0: float = floor_y(f) - float(ROOM) * C
		var room: Vector2i = span_of(f)
		cv.draw_rect(Rect2(float(room.x) * C - 1.0, y0 - 1.0, float(room.y - room.x) * C + 2.0, float(ROOM) * C + 2.0),
				OUT, false, 2.0)
	# Кладовка за аркой.
	if store.x >= 0:
		var bx: float = float(store.y if store.x == 1 else store.x) * C
		_arch(bx)
	# Лесенка с люком.
	if ladder_c >= 0:
		_ladder()
	_door(st)
	for it in items:
		_item(it, st)
	_tex = cv.texture()
	_tex_at = cv.top_left()


## Стена комнаты в краю (BIOME_ROOM): Снег — брёвна сруба, Горы — каменная кладка,
## Адский край — базальт с огненными трещинками, Грибной лес — обои в пятнышках.
func _room_wall(y0: float, room: Vector2i) -> void:
	var base: Color = BIOME_ROOM[Village.biome][0]
	var line: Color = BIOME_ROOM[Village.biome][1]
	var x0: float = float(room.x) * C
	var w: float = float(room.y - room.x) * C
	var h: float = float(ROOM) * C
	cv.draw_rect(Rect2(x0, y0, w, h), base)
	match Village.biome:
		"snow", "forest":
			var y: float = y0 + 7.0
			while y < y0 + h:
				cv.draw_rect(Rect2(x0, y, w, 1.0), line)
				cv.draw_rect(Rect2(x0, y - 6.0, w, 1.0), base.lightened(0.12))
				y += 8.0
		"mountains", "hell", "bones":
			var row: int = 0
			var yy: float = y0
			while yy < y0 + h:
				cv.draw_rect(Rect2(x0, yy, w, 1.0), line)
				var xx: float = x0 + (8.0 if row % 2 == 1 else 0.0)
				while xx < x0 + w:
					cv.draw_rect(Rect2(xx, yy, 1.0, 8.0), line)
					xx += 16.0
				yy += 8.0
				row += 1
			if Village.biome == "hell":
				# Огненные трещинки в базальте (тот же жар, что у трещин глубины).
				var k: int = 0
				var cx: float = x0 + 10.0
				while cx < x0 + w - 8.0:
					var cy: float = y0 + 10.0 + float((k * 13) % 30)
					cv.draw_rect(Rect2(cx, cy, 3.0, 1.0), DB.pal("d_glow"))
					cv.draw_rect(Rect2(cx + 2.0, cy + 1.0, 1.0, 3.0), DB.pal("d_glow"))
					cx += 37.0
					k += 1
		"mushroom":
			var k2: int = 0
			var sx: float = x0 + 6.0
			while sx < x0 + w - 4.0:
				var sy: float = y0 + 8.0 + float((k2 * 11) % 36)
				cv.draw_rect(Rect2(sx, sy, 3.0, 2.0), line)
				sx += 13.0
				k2 += 1


## Сруб изнутри (Луг, Снег, Горы — как снаружи): те же брёвна в тон дома, посветлее.
func _log_wall(y0: float, st: Dictionary, room: Vector2i) -> void:
	var tint: Color = (st["wall"] as Color).lightened(0.2)
	cv.use_pattern(PixelCanvas.material("logs", tint))
	cv.draw_rect(Rect2(float(room.x) * C, y0, float(room.y - room.x) * C, float(ROOM) * C), tint)
	cv.use_pattern(null)


## Пушистая шкура на полу избы (Снег): белая с серыми пятнами.
func _fur_rug() -> void:
	var y: float = floor_y(0)
	var x: float = float(cols) * C * 0.5 - 18.0
	cv.draw_rect(Rect2(x, y - 3.0, 36.0, 3.0), Color("#F2EEE8"))
	cv.draw_rect(Rect2(x + 2.0, y - 4.0, 32.0, 1.0), Color("#F2EEE8"))
	for k in 4:
		cv.draw_rect(Rect2(x + 5.0 + float(k) * 8.0, y - 3.0, 3.0, 1.0), Color("#B8B4B0"))


func _arch(x: float) -> void:
	var y: float = floor_y(0)
	cv.draw_rect(Rect2(x - 3.0, y - 44.0, 6.0, 44.0), WOOD_D)
	cv.draw_rect(Rect2(x - 3.0, y - 44.0, 6.0, 44.0), OUT, false, 1.0)
	cv.draw_arc(Vector2(x, y - 44.0), 10.0, PI, TAU, 10, WOOD_D, 3.0)
	cv.draw_rect(Rect2(x - 6.0, y - 64.0, 12.0, 6.0), WOOD_D)


## Лесенка: с каждого этажа, кроме верхнего, — ступеньки до люка в перекрытии над ним.
func _ladder() -> void:
	var x: float = float(ladder_c) * C
	for f in range(1, floors):
		var top: float = floor_y(f) - 2.0
		var bot: float = floor_y(f - 1)
		# Люк — тёмный проём в перекрытии.
		cv.draw_rect(Rect2(x, floor_y(f), C, C), Color("#3A2A30"))
		cv.draw_rect(Rect2(x + 2.0, top, 2.0, bot - top), OUT)
		cv.draw_rect(Rect2(x + 12.0, top, 2.0, bot - top), OUT)
		cv.draw_rect(Rect2(x + 3.0, top, 1.0, bot - top), WOOD)
		cv.draw_rect(Rect2(x + 13.0, top, 1.0, bot - top), WOOD)
		var y: float = bot - 5.0
		while y > top:
			cv.draw_rect(Rect2(x + 3.0, y, 10.0, 2.0), WOOD_D)
			y -= 6.0


## Клетка стены граничит с пустотой над крышей (Cell.VOID): это наружная стена, а не пол.
func _by_void(c: int, r: int) -> bool:
	for dr in [-1, 0, 1]:
		for dc in [-1, 0, 1]:
			var cc: int = c + dc
			var rr: int = r + dr
			if cc >= 0 and cc < cols and rr >= 0 and rr < rows and grid[rr * cols + cc] == Cell.VOID:
				return true
	return false


func _door(st: Dictionary) -> void:
	var x: float = float(door_c) * C - 3.0
	var y: float = floor_y(0)
	cv.draw_rect(Rect2(x - 2.0, y - 48.0, 26.0, 48.0), OUT)
	cv.draw_rect(Rect2(x, y - 46.0, 22.0, 46.0), st["door"])
	cv.draw_rect(Rect2(x + 4.0, y - 41.0, 14.0, 9.0), GLOW)
	cv.draw_rect(Rect2(x + 10.0, y - 41.0, 2.0, 9.0), OUT)
	cv.draw_colored_polygon(PackedVector2Array([Vector2(x + 15.0, y - 24.0), Vector2(x + 20.0, y - 24.0),
			Vector2(x + 17.5, y - 20.0)]), Color.WHITE)
	# Коврик у двери.
	cv.draw_rect(Rect2(x - 4.0, y - 2.0, 30.0, 2.0), Color("#D84A5A"))


## Вещь it: рисунок от левого нижнего угла её клеток.
func _item(it: Dictionary, st: Dictionary) -> void:
	var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
	var w: float = float(it["w"]) * C
	match String(it["kind"]):
		"bed":
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 12.0, w - 2.0, 12.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 10.0, w - 6.0, 8.0), st["roof"])
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 10.0, w - 6.0, 2.0), (st["roof"] as Color).lightened(0.3))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 15.0, 10.0, 5.0), OUT)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 14.0, 8.0, 3.0), Color("#FFFCF6"))
		"bowl":
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 6.0, 12.0, 6.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 5.0, 10.0, 4.0), Color("#5CA8E8"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 8.0, 6.0, 3.0), Color("#F09A4A"))
		"secret":
			# Подушка-пуфик, из-под неё торчит хвостик рыбки.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 10.0, 14.0, 10.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 9.0, 12.0, 8.0), Color("#FFAEC9"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 9.0, 12.0, 2.0), Color("#FFD0E4"))
		"shelf":
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 40.0, 14.0, 40.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 39.0, 12.0, 38.0), WOOD_D)
			var cols_b: Array = [Color("#D84A5A"), Color("#4A90E8"), Color("#FFD84A"), Color("#5CB88A"), Color("#B07AE0")]
			for shelf in 3:
				var sy: float = b.y - 37.0 + float(shelf) * 12.0
				for k in 4:
					cv.draw_rect(Rect2(b.x + 3.0 + float(k) * 3.0, sy, 2.0, 9.0), cols_b[(k + shelf * 2) % cols_b.size()])
				cv.draw_rect(Rect2(b.x + 2.0, sy + 9.0, 12.0, 2.0), WOOD_DD)
		"chair":
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 24.0, 4.0, 20.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 23.0, 2.0, 18.0), WOOD)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 12.0, 13.0, 4.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 11.0, 11.0, 2.0), Color("#D84A5A"))
			cv.draw_arc(Vector2(b.x + 8.0, b.y - 12.0), 9.0, PI * 0.2, PI * 0.8, 8, WOOD_DD, 2.0)
		"yarn":
			pass   # клубок катается — его рисует _draw_live
		"anvil":
			cv.draw_rect(Rect2(b.x, b.y - 13.0, 16.0, 6.0), OUT)
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 12.0, 14.0, 4.0), Color("#7A8794"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 8.0, 8.0, 8.0), OUT)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 8.0, 6.0, 7.0), Color("#5E6B78"))
		"forge":
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 22.0, w - 4.0, 22.0), OUT)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 20.0, w - 8.0, 20.0), Color("#8E4A3A"))
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 12.0, w - 18.0, 9.0), Color("#3A2020"))
			cv.draw_rect(Rect2(b.x + 12.0, b.y - 40.0, 8.0, 18.0), OUT)
			cv.draw_rect(Rect2(b.x + 13.0, b.y - 40.0, 6.0, 18.0), Color("#6A3428"))
		"chest":
			cv.draw_rect(Rect2(b.x, b.y - 13.0, 16.0, 13.0), OUT)
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 12.0, 14.0, 11.0), WOOD)
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 8.0, 14.0, 1.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 9.0, 2.0, 3.0), Color("#E3B341"))
		"easel":
			cv.draw_line(Vector2(b.x + 3.0, b.y), Vector2(b.x + 8.0, b.y - 30.0), WOOD_D, 2.0)
			cv.draw_line(Vector2(b.x + 13.0, b.y), Vector2(b.x + 8.0, b.y - 30.0), WOOD_D, 2.0)
			cv.draw_rect(Rect2(b.x - 1.0, b.y - 30.0, 18.0, 16.0), OUT)
			cv.draw_rect(Rect2(b.x, b.y - 29.0, 16.0, 14.0), Color("#FFFCF6"))
			# Рисунок ребёнка: розовый домик с треугольной крышей и кустом.
			cv.draw_colored_polygon(PackedVector2Array([Vector2(b.x + 3.0, b.y - 22.0), Vector2(b.x + 8.0, b.y - 27.0),
					Vector2(b.x + 13.0, b.y - 22.0)]), Color("#FBC4DE"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 22.0, 8.0, 6.0), Color("#E6CCDA"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 21.0, 2.0, 2.0), GLOW)
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 20.0, 2.0, 4.0), Color("#F7B8D6"))
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 19.0, 3.0, 3.0), Color("#B5E61D"))
		"pots":
			for k in 2:
				var px: float = b.x + 3.0 + float(k) * 15.0
				cv.draw_rect(Rect2(px - 1.0, b.y - 9.0, 11.0, 9.0), OUT)
				cv.draw_rect(Rect2(px, b.y - 8.0, 9.0, 8.0), Color("#B8705A"))
				cv.draw_rect(Rect2(px + 4.0, b.y - 15.0, 1.0, 6.0), Color("#3E8E3A"))
		"console":
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 16.0, w - 2.0, 16.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 15.0, w - 4.0, 14.0), Color("#22B14C"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 30.0, w - 12.0, 13.0), OUT)
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 29.0, w - 14.0, 11.0), Color("#103A20"))
		"map":
			var my: float = b.y - 46.0
			cv.draw_rect(Rect2(b.x + 1.0, my, w - 2.0, 20.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 3.0, my + 2.0, w - 6.0, 16.0), Color("#F2E6CC"))
			cv.draw_line(Vector2(b.x + 6.0, my + 14.0), Vector2(b.x + 14.0, my + 6.0), Color("#D84A5A"), 1.0)
			cv.draw_line(Vector2(b.x + 14.0, my + 6.0), Vector2(b.x + 24.0, my + 12.0), Color("#D84A5A"), 1.0)
			cv.draw_rect(Rect2(b.x + 23.0, my + 10.0, 3.0, 3.0), Color("#D84A5A"))
			cv.draw_rect(Rect2(b.x + 8.0, my + 4.0, 3.0, 3.0), Color("#5CB88A"))
		"backpack":
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 14.0, 12.0, 14.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 13.0, 10.0, 12.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 13.0, 10.0, 4.0), WOOD)
		"telescope":
			cv.draw_line(Vector2(b.x + 8.0, b.y), Vector2(b.x + 3.0, b.y - 14.0), Color("#5E6B78"), 2.0)
			cv.draw_line(Vector2(b.x + 8.0, b.y), Vector2(b.x + 13.0, b.y - 14.0), Color("#5E6B78"), 2.0)
			cv.draw_line(Vector2(b.x + 2.0, b.y - 14.0), Vector2(b.x + 18.0, b.y - 28.0), OUT, 6.0)
			cv.draw_line(Vector2(b.x + 2.0, b.y - 14.0), Vector2(b.x + 18.0, b.y - 28.0), Color("#E3DDCD"), 4.0)
		"globe":
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 6.0, 4.0, 6.0), WOOD_D)
			cv.draw_circle(Vector2(b.x + 8.0, b.y - 14.0), 7.0, OUT)
			cv.draw_circle(Vector2(b.x + 8.0, b.y - 14.0), 6.0, Color("#4A90E8"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 17.0, 4.0, 3.0), Color("#5CB88A"))
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 13.0, 3.0, 3.0), Color("#5CB88A"))
		"stove":
			# Чугунная печка-буржуйка с трубой в потолок, топка светится.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 18.0, 14.0, 18.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 17.0, 12.0, 16.0), Color("#4E4A56"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 17.0, 12.0, 2.0), Color("#6A6676"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 11.0, 8.0, 6.0), Color("#2A1E24"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 64.0, 4.0, 46.0), OUT)
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 64.0, 2.0, 46.0), Color("#5E5A66"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 1.0, 2.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 12.0, b.y - 1.0, 2.0, 1.0), OUT)
		"picks":
			# Стойка на стене: две кирки крест-накрест и фонарик горняка.
			var py: float = b.y - 44.0
			cv.draw_rect(Rect2(b.x + 1.0, py + 20.0, 14.0, 3.0), WOOD_DD)
			cv.draw_line(Vector2(b.x + 3.0, py + 20.0), Vector2(b.x + 12.0, py + 4.0), WOOD_D, 2.0)
			cv.draw_line(Vector2(b.x + 13.0, py + 20.0), Vector2(b.x + 4.0, py + 4.0), WOOD_D, 2.0)
			cv.draw_line(Vector2(b.x + 8.0, py + 1.0), Vector2(b.x + 15.0, py + 6.0), Color("#9CA6B4"), 2.0)
			cv.draw_line(Vector2(b.x + 8.0, py + 1.0), Vector2(b.x + 1.0, py + 6.0), Color("#C8885A"), 2.0)
			_paint_nugget_dot(Vector2(b.x + 4.0, py + 26.0), Color("#E2CDB2"))
			_paint_nugget_dot(Vector2(b.x + 10.0, py + 26.0), Color("#FFA862"))
		"fan":
			# Вентилятор на стене: решётка и лопасти (крутятся в _draw_live).
			var fc: Vector2 = Vector2(b.x + 8.0, b.y - 40.0)
			cv.draw_circle(fc, 8.0, OUT)
			cv.draw_circle(fc, 7.0, Color("#9CA6B4"))
			cv.draw_circle(fc, 5.0, Color("#3E3A44"))
			cv.draw_rect(Rect2(fc.x - 1.0, fc.y + 7.0, 2.0, 6.0), OUT)
		"lava_lamp":
			# Лавовая лампа на тумбочке: колба с оранжевыми пузырями (живые).
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 6.0, 12.0, 6.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 5.0, 10.0, 4.0), WOOD)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 24.0, 8.0, 18.0), OUT)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 23.0, 6.0, 16.0), Color("#5A1E28"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 26.0, 6.0, 2.0), Color("#C8A040"))
		"glowcaps":
			# Грибочки-ночники в горшке: шляпки с пятнышками (светятся, _draw_live).
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 6.0, 12.0, 6.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 5.0, 10.0, 4.0), Color("#B8705A"))
			for g in [[4.0, 11.0], [9.0, 15.0], [12.0, 9.0]]:
				var gx: float = b.x + float(g[0])
				var gh: float = float(g[1])
				cv.draw_rect(Rect2(gx, b.y - gh, 1.0, gh - 5.0), Color("#F4EBCF"))
		"clock":
			# Часы на стене: круглый циферблат (стрелки идут в _draw_live).
			var cc: Vector2 = Vector2(b.x + 8.0, b.y - 44.0)
			cv.draw_circle(cc, 7.0, OUT)
			cv.draw_circle(cc, 6.0, Color("#FFF8EA"))
			for k in 4:
				var a: float = float(k) * PI * 0.5
				cv.draw_rect(Rect2((cc + Vector2(cos(a), sin(a)) * 4.5).round(), Vector2(1.0, 1.0)), OUT)
		"picture":
			# Картина в раме: фонтан с крылатой кошкой и радуга. Рама шире клетки на два пикселя
			# с каждой стороны: у стены картина сдвигается в комнату, а не заходит на кирпич.
			var wall_gap: Vector2i = span_of(int(it["f"]))
			var px0: float = b.x - 2.0
			if int(it["c"]) == wall_gap.x:
				px0 = b.x + 1.0
			elif int(it["c"]) + 1 == wall_gap.y:
				px0 = b.x - 5.0
			var pr: Rect2 = Rect2(px0, b.y - 52.0, 20.0, 16.0)
			cv.draw_rect(pr.grow(1.0), OUT)
			cv.draw_rect(pr, Color("#C8A040"))
			cv.draw_rect(pr.grow(-2.0), Color("#9ED8F0"))
			for k in 3:
				cv.draw_rect(Rect2(pr.position.x + 3.0, pr.position.y + 3.0 + float(k), 14.0, 1.0),
						[Color("#ED1C24"), Color("#FFD84A"), Color("#5CB88A")][k])
			cv.draw_rect(Rect2(pr.position.x + 6.0, pr.position.y + 10.0, 8.0, 3.0), Color("#8E9AA8"))
			cv.draw_rect(Rect2(pr.position.x + 9.0, pr.position.y + 7.0, 2.0, 3.0), Color("#FFFFFF"))
		"oven":
			# Печь пекарни: кирпичный купол, топка с огнём, на полке — пирог.
			var brick: Color = Color("#C0603A")
			cv.draw_rect(Rect2(b.x - 1.0, b.y - 27.0, 34.0, 27.0), OUT)
			cv.draw_rect(Rect2(b.x, b.y - 26.0, 32.0, 26.0), brick)
			for k in 4:
				cv.draw_rect(Rect2(b.x, b.y - 22.0 + float(k) * 6.0, 32.0, 1.0), brick.darkened(0.25))
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 14.0, 14.0, 10.0), OUT)
			cv.draw_rect(Rect2(b.x + 10.0, b.y - 13.0, 12.0, 9.0), Color("#3A1E14"))
			cv.draw_rect(Rect2(b.x + 12.0, b.y - 8.0, 8.0, 4.0), Color("#FF8A2A"))
			cv.draw_rect(Rect2(b.x + 14.0, b.y - 10.0, 4.0, 3.0), Color("#FFE27A"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 31.0, 24.0, 4.0), Color("#E0A458"))
			cv.draw_rect(Rect2(b.x + 8.0, b.y - 32.0, 3.0, 1.0), Color("#D81E50"))
			cv.draw_rect(Rect2(b.x + 16.0, b.y - 32.0, 3.0, 1.0), Color("#D81E50"))
		# --- Город котиков: лавки, банк, пекарня, ратуша.
		"counter_fish":
			# Прилавок под синей скатертью: лёд и три рыбки.
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#4A8EC8"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 18.0, w - 8.0, 3.0), Color("#DDF2FF"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 18.0, w - 8.0, 1.0), Color("#FFFFFF"))
			_small_fish(Vector2(b.x + 5.0, b.y - 21.0), Color("#F09A4A"))
			_small_fish(Vector2(b.x + 13.0, b.y - 22.0), Color("#8EA8C0"))
			_small_fish(Vector2(b.x + 21.0, b.y - 21.0), Color("#5CA8E8"))
		"aquarium":
			# Аквариум на тумбе: вода, песок и водоросли (рыбки плавают в _draw_live).
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 10.0, w - 6.0, 10.0), OUT)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 9.0, w - 8.0, 8.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 32.0, w - 2.0, 22.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 31.0, w - 4.0, 20.0), Color("#3E8ED8"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 31.0, w - 4.0, 2.0), Color("#8EC8F4"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 14.0, w - 4.0, 3.0), Color("#E8D49A"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 23.0, 1.0, 9.0), Color("#3E9E6A"))
			cv.draw_rect(Rect2(b.x + 8.0, b.y - 20.0, 1.0, 6.0), Color("#5CB88A"))
			cv.draw_rect(Rect2(b.x + w - 8.0, b.y - 21.0, 1.0, 7.0), Color("#3E9E6A"))
		"barrel":
			# Бочка с селёдкой: обручи, из бочки торчит хвост.
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 16.0, 12.0, 16.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 15.0, 10.0, 14.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 15.0, 6.0, 14.0), WOOD)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 12.0, 10.0, 1.0), Color("#5E6B78"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 5.0, 10.0, 1.0), Color("#5E6B78"))
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 19.0, 2.0, 3.0), Color("#8EA8C0"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 21.0, 6.0, 2.0), Color("#8EA8C0"))
		"counter_green":
			# Прилавок под зелёной скатертью: горка яблок, вишни и кокос.
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#3E9E6A"))
			for ap: Vector2 in [Vector2(4.0, -19.0), Vector2(9.0, -19.0), Vector2(6.0, -23.0)]:
				cv.draw_rect(Rect2(b.x + ap.x, b.y + ap.y, 4.0, 4.0), Color("#D8383E"))
				cv.draw_rect(Rect2(b.x + ap.x, b.y + ap.y, 1.0, 1.0), Color("#FFC8C0"))
			cv.draw_rect(Rect2(b.x + 16.0, b.y - 18.0, 3.0, 3.0), Color("#C8283A"))
			cv.draw_rect(Rect2(b.x + 19.0, b.y - 17.0, 3.0, 3.0), Color("#C8283A"))
			cv.draw_rect(Rect2(b.x + 18.0, b.y - 20.0, 1.0, 2.0), Color("#4E9E3A"))
			cv.draw_rect(Rect2(b.x + 24.0, b.y - 20.0, 5.0, 5.0), Color("#7A5A3A"))
			cv.draw_rect(Rect2(b.x + 25.0, b.y - 18.0, 1.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 27.0, b.y - 18.0, 1.0, 1.0), OUT)
		"crates":
			# Два ящика друг на друге: морковка и капуста.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 9.0, 14.0, 9.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 8.0, 12.0, 7.0), WOOD)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 5.0, 12.0, 1.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 17.0, 12.0, 8.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 16.0, 10.0, 6.0), WOOD)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 13.0, 10.0, 1.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 19.0, 2.0, 3.0), Color("#F08A2A"))
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 19.0, 2.0, 3.0), Color("#F08A2A"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 21.0, 2.0, 2.0), Color("#4E9E3A"))
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 21.0, 2.0, 2.0), Color("#4E9E3A"))
			cv.draw_rect(Rect2(b.x + 10.0, b.y - 20.0, 3.0, 4.0), Color("#8ED06A"))
		"teller":
			# Окошко кассира: прилавок под золотой скатертью, решётка, за ней — кассир.
			_counter(b, w, Color("#E0A030"))
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 27.0, 10.0, 12.0), Color("#9AA4B0"))
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 30.0, 3.0, 3.0), Color("#9AA4B0"))
			cv.draw_rect(Rect2(b.x + 18.0, b.y - 30.0, 3.0, 3.0), Color("#9AA4B0"))
			cv.draw_rect(Rect2(b.x + 13.0, b.y - 24.0, 1.0, 2.0), OUT)
			cv.draw_rect(Rect2(b.x + 18.0, b.y - 24.0, 1.0, 2.0), OUT)
			cv.draw_rect(Rect2(b.x + 15.0, b.y - 21.0, 2.0, 1.0), Color("#FFAEC9"))
			var bx: float = b.x + 6.0
			while bx < b.x + w - 5.0:
				cv.draw_rect(Rect2(bx, b.y - 42.0, 1.0, 20.0), Color("#C8A040"))
				bx += 5.0
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 44.0, 2.0, 29.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + w - 4.0, b.y - 44.0, 2.0, 29.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 47.0, w - 2.0, 5.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 46.0, w - 4.0, 3.0), Color("#C8A040"))
			cv.draw_circle(Vector2(b.x + w * 0.5, b.y - 44.5), 4.0, OUT)
			cv.draw_circle(Vector2(b.x + w * 0.5, b.y - 44.5), 3.0, Color("#F2C84A"))
		"safe":
			# Сейф: стальной ящик на ножках, круглый замок и ручка.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 21.0, 14.0, 20.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 20.0, 12.0, 18.0), Color("#5E6B78"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 19.0, 10.0, 16.0), Color("#7A8794"))
			cv.draw_circle(Vector2(b.x + 7.0, b.y - 11.0), 3.5, OUT)
			cv.draw_circle(Vector2(b.x + 7.0, b.y - 11.0), 2.5, Color("#C8D0DC"))
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 13.0, 2.0, 5.0), Color("#E3B341"))
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 1.0, 3.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 1.0, 3.0, 1.0), OUT)
		"coins":
			# Столик со стопками монет-рыбок.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 9.0, 14.0, 2.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 7.0, 2.0, 7.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 7.0, 2.0, 7.0), WOOD_D)
			var heights: Array = [6.0, 10.0, 4.0]
			for k in 3:
				var sx: float = b.x + 3.0 + float(k) * 4.0
				var sh: float = heights[k]
				cv.draw_rect(Rect2(sx, b.y - 9.0 - sh, 3.0, sh), Color("#F2C84A"))
				var ly: float = b.y - 10.0
				while ly > b.y - 9.0 - sh:
					cv.draw_rect(Rect2(sx, ly, 3.0, 1.0), Color("#B88A20"))
					ly -= 2.0
		"counter_toys":
			# Прилавок под сиреневой скатертью: мячик и пирамидка (мышка бегает в _draw_live).
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#9A6AC8"))
			cv.draw_circle(Vector2(b.x + 18.0, b.y - 18.0), 3.0, Color("#E8483A"))
			cv.draw_rect(Rect2(b.x + 15.0, b.y - 19.0, 6.0, 1.0), Color("#FFFFFF"))
			cv.draw_rect(Rect2(b.x + 23.0, b.y - 17.0, 7.0, 2.0), Color("#4A90E8"))
			cv.draw_rect(Rect2(b.x + 24.0, b.y - 19.0, 5.0, 2.0), Color("#FFD84A"))
			cv.draw_rect(Rect2(b.x + 25.0, b.y - 21.0, 3.0, 2.0), Color("#5CB88A"))
			cv.draw_rect(Rect2(b.x + 26.0, b.y - 22.0, 1.0, 1.0), Color("#ED1C24"))
		"toy_shelf":
			# Полка с игрушками: котолёт, мишка и кубики.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 40.0, 14.0, 40.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 39.0, 12.0, 38.0), WOOD_D)
			for shelf in 3:
				cv.draw_rect(Rect2(b.x + 2.0, b.y - 28.0 + float(shelf) * 12.0, 12.0, 2.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 37.0, 3.0, 2.0), Color("#E8483A"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 35.0, 3.0, 7.0), Color("#E9E2D0"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 30.0, 1.0, 2.0), Color("#E8483A"))
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 30.0, 1.0, 2.0), Color("#E8483A"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 25.0, 2.0, 2.0), WOOD)
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 25.0, 2.0, 2.0), WOOD)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 23.0, 6.0, 7.0), WOOD)
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 21.0, 1.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 21.0, 1.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 12.0, 4.0, 4.0), Color("#ED1C24"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 8.0, 4.0, 4.0), Color("#4A90E8"))
			cv.draw_rect(Rect2(b.x + 8.0, b.y - 8.0, 4.0, 4.0), Color("#FFD84A"))
		"counter_pie":
			# Витрина пекарни: под стеклом два вишнёвых пирога.
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#D8483E"))
			for k in 2:
				var px: float = b.x + 6.0 + float(k) * 11.0
				cv.draw_rect(Rect2(px, b.y - 19.0, 9.0, 4.0), Color("#E0A458"))
				cv.draw_rect(Rect2(px + 1.0, b.y - 21.0, 7.0, 2.0), Color("#F2C888"))
				cv.draw_rect(Rect2(px + 2.0, b.y - 22.0, 2.0, 1.0), Color("#D81E50"))
				cv.draw_rect(Rect2(px + 5.0, b.y - 22.0, 2.0, 1.0), Color("#D81E50"))
			# Правая стойка стекла — на пиксель правее глаза пекаря (_seller), а не поперёк него.
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 28.0, w - 5.0, 1.0), Color("#C8D0DC"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 28.0, 1.0, 13.0), Color("#C8D0DC"))
			cv.draw_rect(Rect2(b.x + w - 3.0, b.y - 28.0, 1.0, 13.0), Color("#C8D0DC"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 26.0, 4.0, 1.0), Color("#FFFFFF"))
		"counter_snow":
			# Лавка курорта у кузнеца Снега (#1328): прилавок под голубой скатертью, на нём —
			# игрушечная гондола на крючке и моток троса; за прилавком подмастерье в ушанке.
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#6FA8DC"))
			cv.draw_rect(Rect2(b.x + 8.0, b.y - 26.0, 1.0, 4.0), OUT)
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 27.0, 5.0, 1.0), OUT)
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 23.0, 11.0, 8.0), OUT)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 22.0, 9.0, 6.0), Color("#D8483E"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 21.0, 3.0, 2.0), Color("#BFE3F8"))
			cv.draw_rect(Rect2(b.x + 9.0, b.y - 21.0, 3.0, 2.0), Color("#BFE3F8"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 17.0, 9.0, 1.0), Color("#A8302A"))
			cv.draw_rect(Rect2(b.x + 15.0, b.y - 20.0, 6.0, 5.0), OUT)
			cv.draw_rect(Rect2(b.x + 16.0, b.y - 19.0, 4.0, 3.0), Color("#8E9AA8"))
			cv.draw_rect(Rect2(b.x + 17.0, b.y - 18.0, 2.0, 1.0), Color("#3A4250"))
			cv.draw_rect(Rect2(b.x + 16.0, b.y - 19.0, 2.0, 1.0), Color("#C8D0DC"))
		"counter_home":
			# Лавка разведчика в Мурграде (#1877): прилавок под мятной скатертью, на нём — баскетбольный
			# мяч и фонарик-светлячок; за прилавком помощник Уголька.
			_seller(String(it["kind"]), b, w)
			_counter(b, w, Color("#4FA890"))
			var ball: Vector2 = Vector2(b.x + 7.0, b.y - 19.0)
			cv.draw_circle(ball, 4.5, OUT)
			cv.draw_circle(ball, 3.5, Color("#E8762C"))
			cv.draw_rect(Rect2(ball.x - 3.0, ball.y, 6.0, 1.0), Color("#8A3E14"))
			cv.draw_rect(Rect2(ball.x, ball.y - 3.0, 1.0, 6.0), Color("#8A3E14"))
			cv.draw_rect(Rect2(b.x + 13.0, b.y - 19.0, 8.0, 4.0), OUT)
			cv.draw_rect(Rect2(b.x + 14.0, b.y - 18.0, 4.0, 2.0), Color("#4A5A8C"))
			cv.draw_rect(Rect2(b.x + 18.0, b.y - 18.0, 2.0, 2.0), Color("#FFE27A"))
		"flour":
			# Мешки с мукой: нижний с колоском, верхний лежит на нём.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 11.0, 14.0, 11.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 10.0, 12.0, 9.0), Color("#F2E6CC"))
			cv.draw_rect(Rect2(b.x + 7.0, b.y - 8.0, 2.0, 5.0), Color("#E0A030"))
			cv.draw_rect(Rect2(b.x + 6.0, b.y - 7.0, 4.0, 1.0), Color("#E0A030"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 19.0, 11.0, 8.0), OUT)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 18.0, 9.0, 6.0), Color("#FFF8EA"))
			cv.draw_rect(Rect2(b.x + 12.0, b.y - 17.0, 2.0, 4.0), Color("#C8B48A"))
		"desk":
			# Стол ратуши: бумаги, печать и флажок.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 14.0, w - 2.0, 14.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 13.0, w - 4.0, 12.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 13.0, w - 4.0, 2.0), WOOD)
			cv.draw_rect(Rect2(b.x + 11.0, b.y - 9.0, 10.0, 9.0), Color("#3A2A30"))
			cv.draw_rect(Rect2(b.x + 5.0, b.y - 7.0, 2.0, 1.0), Color("#E3B341"))
			cv.draw_rect(Rect2(b.x + 25.0, b.y - 7.0, 2.0, 1.0), Color("#E3B341"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 16.0, 9.0, 2.0), Color("#FFFCF6"))
			cv.draw_rect(Rect2(b.x + 19.0, b.y - 20.0, 2.0, 4.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 17.0, b.y - 16.0, 6.0, 2.0), Color("#C8283A"))
			cv.draw_rect(Rect2(b.x + 28.0, b.y - 23.0, 1.0, 9.0), OUT)
			cv.draw_rect(Rect2(b.x + 23.0, b.y - 23.0, 5.0, 3.0), Color("#4A8EC8"))
		"board":
			# Доска объявлений: пробка в раме, листки на кнопках.
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 50.0, w - 2.0, 26.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 49.0, w - 4.0, 24.0), WOOD_DD)
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 47.0, w - 8.0, 20.0), Color("#D8A868"))
			var notes: Array = [[5.0, -46.0, 8.0, 8.0, Color("#FFFCF6")], [15.0, -45.0, 7.0, 6.0, Color("#FFE27A")],
					[8.0, -36.0, 9.0, 7.0, Color("#FFAEC9")], [19.0, -37.0, 7.0, 8.0, Color("#9ED8F0")]]
			for n in notes:
				cv.draw_rect(Rect2(b.x + float(n[0]), b.y + float(n[1]), float(n[2]), float(n[3])), n[4])
				cv.draw_rect(Rect2(b.x + float(n[0]) + 1.0, b.y + float(n[1]) + 3.0, float(n[2]) - 2.0, 1.0),
						(n[4] as Color).darkened(0.3))
				cv.draw_rect(Rect2(b.x + float(n[0]) + floorf(float(n[2]) * 0.5), b.y + float(n[1]), 1.0, 1.0),
						Color("#D81E50"))
		"flagpole":
			# Древко на подставке (полотнище колышется в _draw_live).
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 4.0, 8.0, 4.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 3.0, 6.0, 2.0), Color("#7A8794"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 50.0, 2.0, 46.0), Color("#C8A040"))
			cv.draw_rect(Rect2(b.x + 4.0, b.y - 50.0, 1.0, 46.0), Color("#F2C84A"))
			cv.draw_rect(Rect2(b.x + 3.0, b.y - 53.0, 4.0, 3.0), Color("#F2C84A"))
		"gears":
			# Механизм часов: циферблат с изнанки светится, станина (шестерёнки и маятник — живые).
			var dc: Vector2 = Vector2(b.x + 15.0, b.y - 36.0)
			cv.draw_circle(dc, 14.0, OUT)
			cv.draw_circle(dc, 13.0, Color("#FFF2C8"))
			for k in 12:
				var ta: float = float(k) * TAU / 12.0
				cv.draw_rect(Rect2((dc + Vector2(cos(ta), sin(ta)) * 11.0).round(), Vector2(1.0, 1.0)), Color("#B88A20"))
			cv.draw_rect(Rect2(b.x + 1.0, b.y - 5.0, w - 2.0, 5.0), OUT)
			cv.draw_rect(Rect2(b.x + 2.0, b.y - 4.0, w - 4.0, 3.0), WOOD_D)
			cv.draw_rect(Rect2(b.x + 38.0, b.y - 33.0, 3.0, 3.0), OUT)


## Продавец за прилавком (#1269): голова над товаром у правого края прилавка, плечи в фартуке
## цвета лавки, у пекаря — белый колпак. Рисуется до прилавка: прилавок и товар закрывают его
## снизу, как будто он стоит за ними. Моргает в _draw_live (_seller_blink).
func _seller(kind: String, b: Vector2, w: float) -> void:
	var look: Array = SELLERS.get(kind, [])
	if look.is_empty():
		return
	var fur: Color = look[0]
	var x: float = b.x + w - SELLER_W
	var top: float = b.y - SELLER_TOP
	# Плечи в фартуке — за товаром.
	cv.draw_rect(Rect2(x - 1.0, top + SELLER_W - 1.0, SELLER_W + 2.0, 9.0), OUT)
	cv.draw_rect(Rect2(x, top + SELLER_W, SELLER_W, 8.0), look[1])
	# Голова с рамкой, уши, глаза и розовый нос — как у кассира банка; глаза над товаром.
	cv.draw_rect(Rect2(x, top, SELLER_W, SELLER_W), OUT)
	cv.draw_rect(Rect2(x + 1.0, top + 1.0, SELLER_W - 2.0, SELLER_W - 2.0), fur)
	match String(look[2]):
		"baker":
			# Колпак пекаря: белый, с полосой у края.
			cv.draw_rect(Rect2(x, top - 6.0, SELLER_W, 7.0), OUT)
			cv.draw_rect(Rect2(x + 1.0, top - 5.0, SELLER_W - 2.0, 5.0), Color("#FFFCF6"))
			cv.draw_rect(Rect2(x + 1.0, top - 1.0, SELLER_W - 2.0, 1.0), Color("#E0D6C4"))
		"ushanka":
			# Ушанка, как у котиков Снега (Avatar): бурый верх, светлый мех отворота, уши-клапаны
			# по щекам.
			cv.draw_rect(Rect2(x, top - 5.0, SELLER_W, 7.0), OUT)
			cv.draw_rect(Rect2(x + 1.0, top - 4.0, SELLER_W - 2.0, 3.0), Avatar.FUR_HAT)
			cv.draw_rect(Rect2(x + 1.0, top - 1.0, SELLER_W - 2.0, 2.0), Avatar.FUR_TRIM)
			cv.draw_rect(Rect2(x + 1.0, top + 1.0, 1.0, 4.0), Avatar.FUR_TRIM)
			cv.draw_rect(Rect2(x + SELLER_W - 2.0, top + 1.0, 1.0, 4.0), Avatar.FUR_TRIM)
		_:
			for ex: float in [1.0, 6.0]:
				cv.draw_rect(Rect2(x + ex, top - 3.0, 3.0, 4.0), OUT)
				cv.draw_rect(Rect2(x + ex + 1.0, top - 2.0, 1.0, 3.0), fur)
	cv.draw_rect(Rect2(x + 3.0, top + 4.0, 1.0, 2.0), look[3])
	cv.draw_rect(Rect2(x + 6.0, top + 4.0, 1.0, 2.0), look[3])
	cv.draw_rect(Rect2(x + 4.0, top + 7.0, 2.0, 1.0), Color("#FFAEC9"))


## Продавец за прилавком it моргает: раз в SELLER_BLINK секунд верх глаз — цвета шерсти. У
## каждого прилавка свой такт (по колонке), чтобы продавцы двух лавок не моргали хором.
func _seller_blink(it: Dictionary, b: Vector2) -> void:
	var look: Array = SELLERS.get(String(it["kind"]), [])
	if look.is_empty() or fmod(_t + float(it["c"]) * 0.7, SELLER_BLINK) >= SELLER_BLINK_LEN:
		return
	var x: float = b.x + float(it["w"]) * C - SELLER_W
	cv.draw_rect(Rect2(x + 3.0, b.y - SELLER_TOP + 4.0, 1.0, 1.0), look[0])
	cv.draw_rect(Rect2(x + 6.0, b.y - SELLER_TOP + 4.0, 1.0, 1.0), look[0])


## Где продавец за прилавком it (с рамкой, ушами или колпаком; низ — верх прилавка). Пустой
## Rect2 — у вещи продавца нет.
func seller_rect(it: Dictionary) -> Rect2:
	var look: Array = SELLERS.get(String(it["kind"]), [])
	if look.is_empty():
		return Rect2()
	var x: float = float(it["c"]) * C + float(it["w"]) * C - SELLER_W
	var top: float = floor_y(int(it["f"])) - SELLER_TOP - float(SELLER_HAT.get(String(look[2]), 3.0))
	return Rect2(x, top, SELLER_W, floor_y(int(it["f"])) - 15.0 - top)


## Ценник товара дня над вещью it — без рамки (рамка на 1 px шире). Висит под самым потолком,
## над головами продавцов (раньше — на 6 px ниже). Над прилавком лавки — у левого края: справа
## стоит продавец, а колпак пекаря выше головы. Над ящиками — посередине.
func ware_card(it: Dictionary) -> Rect2:
	var y: float = floor_y(int(it["f"])) - WARE_TOP
	if SELLERS.has(String(it["kind"])):
		return Rect2(float(it["c"]) * C + 1.0, y, 20.0, 26.0)
	var cx: float = roundf((float(it["c"]) + float(it["w"]) * 0.5) * C)
	return Rect2(cx - 10.0, y, 20.0, 26.0)


## Прилавок лавки: дощатый, сверху скатерть цвета навеса (как у лавки снаружи).
func _counter(b: Vector2, w: float, cloth: Color) -> void:
	cv.draw_rect(Rect2(b.x + 1.0, b.y - 15.0, w - 2.0, 15.0), OUT)
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 14.0, w - 4.0, 13.0), WOOD)
	var x: float = b.x + 8.0
	while x < b.x + w - 3.0:
		cv.draw_rect(Rect2(x, b.y - 10.0, 1.0, 9.0), WOOD_D)
		x += 7.0
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 14.0, w - 4.0, 3.0), cloth)
	cv.draw_rect(Rect2(b.x + 2.0, b.y - 11.0, w - 4.0, 1.0), cloth.darkened(0.25))
	var sx: float = b.x + 4.0
	while sx < b.x + w - 5.0:
		cv.draw_rect(Rect2(sx, b.y - 14.0, 3.0, 3.0), Color("#FFF8EA"))
		sx += 6.0


## Рыбка в шесть пикселей: тело, хвост и глаз. at — левый верхний угол тела; dir — куда
## смотрит (1 — влево, хвост справа; −1 — вправо).
func _small_fish(at: Vector2, col: Color, dir: int = 1) -> void:
	var p: Vector2 = at.round()
	cv.draw_rect(Rect2(p.x, p.y, 6.0, 3.0), col)
	cv.draw_rect(Rect2(p.x + 1.0, p.y - 1.0, 3.0, 1.0), col.darkened(0.15))
	if dir > 0:
		cv.draw_rect(Rect2(p.x + 6.0, p.y - 1.0, 2.0, 5.0), col.darkened(0.2))
		cv.draw_rect(Rect2(p.x + 1.0, p.y + 1.0, 1.0, 1.0), OUT)
	else:
		cv.draw_rect(Rect2(p.x - 2.0, p.y - 1.0, 2.0, 5.0), col.darkened(0.2))
		cv.draw_rect(Rect2(p.x + 4.0, p.y + 1.0, 1.0, 1.0), OUT)


## Шестерёнка: обод с зубцами, спицы и ось. rot — поворот, рад.
func _gear(c: Vector2, r: float, teeth: int, rot: float, col: Color) -> void:
	for k in teeth:
		var a: float = rot + float(k) * TAU / float(teeth)
		cv.draw_rect(Rect2((c + Vector2(cos(a), sin(a)) * (r + 1.0)).round() - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), col)
	cv.draw_circle(c, r, OUT)
	cv.draw_circle(c, r - 1.0, col)
	cv.draw_circle(c, r - 3.0, col.darkened(0.3))
	for k in 3:
		var sa: float = rot + float(k) * TAU / 3.0
		cv.draw_line(c, c + Vector2(cos(sa), sin(sa)) * (r - 1.5), col.lightened(0.2), 1.0)
	cv.draw_rect(Rect2(c.x - 1.0, c.y - 1.0, 2.0, 2.0), OUT)


## Самородок руды на полочке у кирок (как на рисунке детей): кружок с бликом.
func _paint_nugget_dot(c: Vector2, col: Color) -> void:
	cv.draw_rect(Rect2(c.x - 2.0, c.y - 2.0, 5.0, 4.0), OUT)
	cv.draw_rect(Rect2(c.x - 1.0, c.y - 1.0, 3.0, 2.0), col)
	cv.draw_rect(Rect2(c.x - 1.0, c.y - 1.0, 1.0, 1.0), col.lightened(0.5))


func _yarn_ball(c: Vector2, col: Color) -> void:
	cv.draw_circle(c, 5.0, OUT)
	cv.draw_circle(c, 4.0, col)
	cv.draw_rect(Rect2(c + Vector2(-2.0, -2.0), Vector2(3.0, 1.0)), col.lightened(0.35))
	cv.draw_line(c + Vector2(4.0, 3.0), c + Vector2(10.0, 4.0), col, 1.0)


func _fx_has(kind: String) -> bool:
	for f in _fx:
		if String(f[0]) == kind:
			return true
	return false


## Сколько осталось короткой анимации kind, с (0 — её нет).
func _fx_left(kind: String) -> float:
	for f in _fx:
		if String(f[0]) == kind:
			return float(f[2])
	return 0.0


## Что шевелится: небо в окнах, огонь горна, мигание пульта, блеск секретика,
## цветы после полива и короткие анимации.
func _draw_live() -> void:
	var night: bool = Game.is_night()
	var sky: Color = Color("#2A2850") if night else Color("#9ED8F0")
	var view: Array = WINDOW_VIEW.get(Village.biome, [])
	if not view.is_empty():
		sky = view[1] if night else view[0]
	# Окна сруба (Луг, Снег, Горы) — арочные, как снаружи.
	var arch: bool = house.cabin()
	# Рамы внутри — той же краской, что наличники снаружи (у каждого дома своя).
	var frame: Color = house.frame_bar() if arch else OUT
	for wr in windows:
		var r: Rect2 = wr
		if arch:
			r = Rect2(r.position.x, r.position.y - 4.0, r.size.x, r.size.y + 4.0)
			VillageHouse.arch_fill(cv, r, frame, 2.0)
			VillageHouse.arch_fill(cv, r, sky)
		else:
			cv.draw_rect(r.grow(2.0), OUT)
			cv.draw_rect(r, sky)
		if night:
			cv.draw_rect(Rect2(r.position + Vector2(5.0, 4.0), Vector2(1.0, 1.0)), Color("#FFE7A0"))
			cv.draw_rect(Rect2(r.position + Vector2(17.0, 9.0), Vector2(1.0, 1.0)), Color("#FFE7A0"))
		elif view.is_empty():
			cv.draw_rect(Rect2(r.position + Vector2(3.0, 13.0), Vector2(8.0, 3.0)), Color.WHITE)
		_window_view(r)
		cv.draw_rect(Rect2(r.position.x + r.size.x * 0.5 - 1.0, r.position.y, 2.0, r.size.y), frame)
		cv.draw_rect(Rect2(r.position.x, r.position.y + r.size.y * 0.5 - 1.0, r.size.x, 2.0), frame)
		if Village.biome == "snow" and not arch:
			# Иней в верхних углах стекла.
			var frost: Color = Color(0.94, 0.98, 1.0)
			cv.draw_rect(Rect2(r.position, Vector2(3.0, 1.0)), frost)
			cv.draw_rect(Rect2(r.position, Vector2(1.0, 3.0)), frost)
			cv.draw_rect(Rect2(r.end.x - 3.0, r.position.y, 3.0, 1.0), frost)
			cv.draw_rect(Rect2(r.end.x - 1.0, r.position.y, 1.0, 3.0), frost)
	for it in items:
		var b: Vector2 = Vector2(float(it["c"]) * C, floor_y(int(it["f"])))
		_seller_blink(it, b)
		match String(it["kind"]):
			"stove":
				var fl2: float = 0.5 + 0.5 * sin(_t * 8.0)
				cv.draw_rect(Rect2(b.x + 5.0, b.y - 9.0, 6.0, 3.0), Color(1.0, 0.45 + 0.35 * fl2, 0.15))
				cv.draw_rect(Rect2(b.x + 7.0, b.y - 10.0, 2.0, 1.0), Color("#FFD84A"))
			"fan":
				var spin: float = _t * (14.0 if _fx_has("fan") else 2.0)
				var fc: Vector2 = Vector2(b.x + 8.0, b.y - 40.0)
				for k in 3:
					var a: float = spin + float(k) * TAU / 3.0
					cv.draw_line(fc, fc + Vector2(cos(a), sin(a)) * 4.5, Color("#E3DDCD"), 2.0)
				cv.draw_rect(Rect2(fc.x - 1.0, fc.y - 1.0, 2.0, 2.0), OUT)
			"lava_lamp":
				for k in 2:
					var ph: float = fmod(_t * 0.25 + float(k) * 0.5, 1.0)
					var by: float = b.y - 9.0 - (sin(ph * PI) * 12.0)
					cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 2.0, roundf(by), 3.0, 3.0), DB.pal("lava"))
					cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 2.0, roundf(by), 1.0, 1.0), DB.pal("lava_hi"))
			"glowcaps":
				var pulse: bool = fmod(_t, 2.4) < 1.6
				for g in [[4.0, 11.0], [9.0, 15.0], [12.0, 9.0]]:
					var gx: float = b.x + float(g[0])
					var gy: float = b.y - float(g[1])
					cv.draw_rect(Rect2(gx - 2.0, gy - 2.0, 5.0, 2.0), Color("#A880E0"))
					cv.draw_rect(Rect2(gx - 1.0, gy - 3.0, 3.0, 1.0), Color("#A880E0"))
					if pulse:
						cv.draw_rect(Rect2(gx, gy - 2.0, 1.0, 1.0), DB.pal("bio"))
			"clock":
				var cc: Vector2 = Vector2(b.x + 8.0, b.y - 44.0)
				var hour_a: float = Game.time_of_day * TAU * 2.0 - PI * 0.5
				var min_a: float = Game.time_of_day * TAU * 24.0 - PI * 0.5
				cv.draw_line(cc, cc + Vector2(cos(hour_a), sin(hour_a)) * 3.0, OUT, 1.0)
				cv.draw_line(cc, cc + Vector2(cos(min_a), sin(min_a)) * 5.0, Color("#D84A5A"), 1.0)
			"forge":
				var fl: float = 0.5 + 0.5 * sin(_t * 9.0)
				cv.draw_rect(Rect2(b.x + 10.0, b.y - 10.0, 12.0, 6.0), Color(1.0, 0.45 + 0.35 * fl, 0.15))
				cv.draw_rect(Rect2(b.x + 13.0 + roundf(fl * 3.0), b.y - 13.0, 3.0, 3.0), Color("#FFD84A"))
			"console":
				for k in 4:
					var on: bool = fmod(_t * 2.0 + float(k) * 0.7, 2.0) < 1.0
					cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 6.0, b.y - 10.0, 3.0, 3.0),
							Color("#FFF200") if on else Color("#FF7A5A"))
				var wave: float = floorf(fmod(_t * 8.0, 16.0))
				cv.draw_rect(Rect2(b.x + 8.0 + wave, b.y - 25.0, 2.0, 2.0), Color("#8CF0E0"))
			"secret":
				if not bool(it["done"]):
					# Хвостик рыбки торчит из-под подушки вправо; у правой стены — влево, в комнату.
					if int(it["c"]) + 1 == span_of(int(it["f"])).y:
						cv.draw_rect(Rect2(b.x - 1.0, b.y - 4.0, 5.0, 3.0), Color("#F09A4A"))
						cv.draw_rect(Rect2(b.x - 2.0, b.y - 5.0, 2.0, 5.0), Color("#F09A4A"))
					else:
						cv.draw_rect(Rect2(b.x + 12.0, b.y - 4.0, 5.0, 3.0), Color("#F09A4A"))
						cv.draw_rect(Rect2(b.x + 16.0, b.y - 5.0, 2.0, 5.0), Color("#F09A4A"))
					if fmod(_t, 1.4) < 0.5:
						cv.draw_rect(Rect2(b.x + 4.0 + roundf(fmod(_t * 7.0, 8.0)), b.y - 14.0, 2.0, 2.0), Color.WHITE)
			"pots":
				for k in 2:
					var px: float = b.x + 3.0 + float(k) * 15.0
					var col: Color = [Color("#ED1C24"), Color("#FFD84A")][k]
					var rr: float = 3.5 if _bloom else 1.5
					cv.draw_circle(Vector2(px + 4.5, b.y - 16.0), rr, col)
			"yarn":
				# Раньше клубок оставался ещё и на своём месте: стены и мебель запечены одной картинкой.
				var dx: float = 0.0
				for f in _fx:
					if String(f[0]) == "yarn":
						dx = roundf((1.6 - float(f[2])) * 30.0)
				_yarn_ball(b + Vector2(8.0 + dx, -5.0), Color("#D84A5A") if house.owner_index() == 0 else Color("#4A90E8"))
			"aquarium":
				# Две рыбки плавают туда-сюда, со дна идут пузырьки.
				var lane: float = float(it["w"]) * C - 16.0
				for k in 2:
					var ph: float = fmod(_t * (0.22 + 0.07 * float(k)) + 0.4 * float(k), 2.0)
					var back: bool = ph > 1.0
					var fx0: float = b.x + 4.0 + (2.0 - ph if back else ph) * lane
					_small_fish(Vector2(fx0, b.y - 27.0 + float(k) * 7.0), [Color("#F09A4A"), Color("#FFD84A")][k],
							-1 if back else 1)
				var bub: float = fmod(_t * 0.5, 1.0)
				cv.draw_rect(Rect2(b.x + 12.0, roundf(b.y - 15.0 - bub * 14.0), 1.0, 1.0), Color("#DDF2FF"))
			"counter_toys":
				# Заводная мышка: стоит у края прилавка, а заведёшь — бегает по нему.
				var run: float = _fx_left("mouse")
				var mx: float = b.x + 4.0
				if run > 0.0:
					var ph2: float = fmod((1.6 - run) * 1.6, 2.0)
					mx += (2.0 - ph2 if ph2 > 1.0 else ph2) * 7.0
				mx = roundf(mx)
				cv.draw_rect(Rect2(mx, b.y - 18.0, 6.0, 3.0), Color("#B8B4B0"))
				cv.draw_rect(Rect2(mx + 1.0, b.y - 20.0, 2.0, 2.0), Color("#FFAEC9"))
				cv.draw_rect(Rect2(mx + 6.0, b.y - 16.0, 3.0, 1.0), Color("#FFAEC9"))
				cv.draw_rect(Rect2(mx, b.y - 17.0, 1.0, 1.0), OUT)
			"flagpole":
				# Полотнище города: синее с золотой рыбкой, колышется (помашешь — сильнее).
				var wave: float = 3.0 if _fx_has("flag") else 1.0
				for k in 5:
					var fy: float = b.y - 49.0 + roundf(sin(_t * (6.0 if wave > 1.0 else 2.5) + float(k) * 0.9) * wave * float(k) / 4.0)
					cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 2.0, fy, 2.0, 9.0), Color("#4A8EC8"))
					if k == 2 or k == 3:
						cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 2.0, fy + 3.0, 2.0, 3.0), Color("#F2C84A"))
					elif k == 4:
						cv.draw_rect(Rect2(b.x + 6.0 + float(k) * 2.0, fy + 2.0, 1.0, 5.0), Color("#F2C84A"))
			"gears":
				# Стрелки с изнанки идут в обратную сторону; шестерёнки крутятся, маятник качается.
				var dc: Vector2 = Vector2(b.x + 15.0, b.y - 36.0)
				var hour_b: float = PI - (Game.time_of_day * TAU * 2.0 - PI * 0.5)
				var min_b: float = PI - (Game.time_of_day * TAU * 24.0 - PI * 0.5)
				cv.draw_line(dc, dc + Vector2(cos(hour_b), sin(hour_b)) * 6.0, Color("#8E623E"), 2.0)
				cv.draw_line(dc, dc + Vector2(cos(min_b), sin(min_b)) * 10.0, Color("#8E623E"), 1.0)
				_gear(Vector2(b.x + 35.0, b.y - 46.0), 6.0, 8, _t * 1.2, Color("#C8885A"))
				_gear(Vector2(b.x + 30.0, b.y - 22.0), 5.0, 6, -_t * 1.6 + 0.4, Color("#9CA6B4"))
				var swing: float = sin(_t * 2.6) * 0.28
				var pivot: Vector2 = Vector2(b.x + 39.5, b.y - 31.0)
				var bob: Vector2 = pivot + Vector2(sin(swing), cos(swing)) * 19.0
				cv.draw_line(pivot, bob, OUT, 1.0)
				cv.draw_circle(bob, 3.5, OUT)
				cv.draw_circle(bob, 2.5, Color("#F2C84A"))
	for f in _fx:
		var at: Vector2 = f[1]
		var k: float = float(f[2])
		match String(f[0]):
			"sparks":
				for i in 6:
					var a: float = float(i) * 1.05 + _t * 3.0
					var d: float = (0.7 - k) * 30.0
					cv.draw_rect(Rect2((at + Vector2(cos(a), sin(a) - 0.6) * d).round(), Vector2(2.0, 2.0)), Color("#FFD84A"))
			"zzz":
				var zy: float = (2.0 - k) * 10.0
				_z_letter(at + Vector2(roundf(sin(_t * 3.0) * 3.0), -zy))
				_z_letter(at + Vector2(8.0, -zy - 10.0))
			"sparkle":
				for i in 8:
					var a2: float = float(i) * TAU / 8.0
					var d2: float = (1.4 - k) * 18.0
					cv.draw_rect(Rect2((at + Vector2(cos(a2), sin(a2)) * d2).round(), Vector2(2.0, 2.0)), Color("#FFE7A0"))
			"drops":
				for i in 4:
					var dy: float = fmod((1.0 - k) * 40.0 + float(i) * 6.0, 18.0)
					cv.draw_rect(Rect2(at + Vector2(-6.0 + float(i) * 4.0, dy), Vector2(1.0, 2.0)), Color("#5CA8E8"))
			"beep", "page", "spin":
				cv.draw_rect(Rect2((at + Vector2(0.0, -(1.0 - k) * 16.0)).round(), Vector2(3.0, 3.0)), Color("#FFF200"))
			"bubbles":
				for i in 5:
					var by: float = fmod((1.6 - k) * 16.0 + float(i) * 5.0, 22.0)
					cv.draw_rect(Rect2((at + Vector2(-8.0 + float(i) * 4.0 + sin(_t * 4.0 + float(i)) * 1.5, -by)).round(),
							Vector2(2.0, 2.0)), Color("#DDF2FF"))
			"puff":
				for i in 6:
					var pa: float = float(i) * TAU / 6.0 + 0.3
					var pd: float = (0.9 - k) * 16.0
					cv.draw_rect(Rect2((at + Vector2(cos(pa), sin(pa) * 0.6) * pd).round(), Vector2(3.0, 2.0)), Color("#FFF8EA"))
			"stamp":
				# Печать-лапка на листке: подушечка и три пальчика.
				var sp: Vector2 = at.round()
				cv.draw_rect(Rect2(sp.x + 1.0, sp.y + 0.0, 3.0, 1.0), Color("#C8283A"))
				cv.draw_rect(Rect2(sp.x, sp.y - 2.0, 1.0, 1.0), Color("#C8283A"))
				cv.draw_rect(Rect2(sp.x + 2.0, sp.y - 2.0, 1.0, 1.0), Color("#C8283A"))
				cv.draw_rect(Rect2(sp.x + 4.0, sp.y - 2.0, 1.0, 1.0), Color("#C8283A"))
			"chime":
				# Звон часов: кольца расходятся от механизма.
				for i in 2:
					var cr: float = (1.4 - k) * 18.0 - float(i) * 8.0
					if cr > 2.0:
						cv.draw_arc(at, cr, 0.0, TAU, 20, Color("#FFE7A0"), 1.0)


## Вид из окна по краю: небо днём и ночью (Снег — морозное с снежинками, Горы —
## вершины, Адский край — рыжее зарево с искрами, Грибной — сиреневое, Город — крыши,
## Ёлочный лес — ели).
const WINDOW_VIEW: Dictionary = {
	"snow": [Color("#CFE6F5"), Color("#1E2A48")],
	"mountains": [Color("#A8C8E8"), Color("#222A48")],
	"hell": [Color("#F08048"), Color("#5A1E1E")],
	"mushroom": [Color("#D8C0F0"), Color("#2E2048")],
	"city": [Color("#F8D8A8"), Color("#2A2850")],
	"forest": [Color("#CFE6D0"), Color("#14261E")],
	"bones": [Color("#F0D8A8"), Color("#2A1C1C")],
}


func _window_view(r: Rect2) -> void:
	var bot: float = r.end.y
	match Village.biome:
		"snow":
			for k in 4:
				var fy: float = fmod(_t * 6.0 + float(k) * 5.5, r.size.y)
				cv.draw_rect(Rect2(r.position.x + 3.0 + float(k) * 5.0, roundf(r.position.y + fy), 1.0, 1.0), Color.WHITE)
			cv.draw_rect(Rect2(r.position.x, bot - 3.0, r.size.x, 3.0), Color("#F6FAFF"))
		"mountains":
			cv.draw_colored_polygon(PackedVector2Array([Vector2(r.position.x, bot), Vector2(r.position.x + 8.0, bot - 12.0),
					Vector2(r.position.x + 14.0, bot - 6.0), Vector2(r.position.x + 19.0, bot - 14.0),
					Vector2(r.end.x, bot - 8.0), Vector2(r.end.x, bot)]), Color("#7E7C88"))
			cv.draw_rect(Rect2(r.position.x + 18.0, bot - 14.0, 2.0, 1.0), Color("#F6FAFF"))
		"hell":
			cv.draw_rect(Rect2(r.position.x, bot - 4.0, r.size.x, 4.0), DB.pal("lava"))
			for k in 3:
				var ey: float = fmod(_t * 9.0 + float(k) * 6.0, r.size.y - 4.0)
				cv.draw_rect(Rect2(r.position.x + 4.0 + float(k) * 7.0, roundf(bot - 4.0 - ey), 1.0, 1.0), DB.pal("lava_hi"))
		"mushroom":
			cv.draw_rect(Rect2(r.position.x + 4.0, bot - 9.0, 2.0, 9.0), Color("#F4EBCF"))
			cv.draw_rect(Rect2(r.position.x + 1.0, bot - 12.0, 8.0, 3.0), Color("#E0483E"))
		"bones":
			# Костяной край: за окном — столовая гора с плоской вершиной.
			cv.draw_colored_polygon(PackedVector2Array([Vector2(r.position.x, bot), Vector2(r.position.x + 4.0, bot - 10.0),
					Vector2(r.end.x - 6.0, bot - 10.0), Vector2(r.end.x - 2.0, bot)]), Color("#B07A4A"))
		"forest":
			# Ёлочный лес: за окном две ели.
			for k in 2:
				var ex: float = r.position.x + 5.0 + float(k) * 12.0
				var eh: float = 12.0 + float(k) * 3.0
				cv.draw_colored_polygon(PackedVector2Array([Vector2(ex - 5.0, bot), Vector2(ex, bot - eh),
						Vector2(ex + 5.0, bot)]), Color("#2F744C"))
		"city":
			cv.draw_rect(Rect2(r.position.x, bot - 7.0, 9.0, 7.0), Color("#8E5A7A"))
			cv.draw_rect(Rect2(r.position.x + 12.0, bot - 10.0, 12.0, 10.0), Color("#5E8EC8"))
			cv.draw_rect(Rect2(r.position.x + 15.0, bot - 8.0, 2.0, 2.0), Color("#FFE9A0"))


func _z_letter(at: Vector2) -> void:
	var p: Vector2 = at.round()
	cv.draw_rect(Rect2(p, Vector2(5.0, 1.0)), Color.WHITE)
	cv.draw_rect(Rect2(p + Vector2(3.0, 1.0), Vector2(1.0, 1.0)), Color.WHITE)
	cv.draw_rect(Rect2(p + Vector2(2.0, 2.0), Vector2(1.0, 1.0)), Color.WHITE)
	cv.draw_rect(Rect2(p + Vector2(1.0, 3.0), Vector2(1.0, 1.0)), Color.WHITE)
	cv.draw_rect(Rect2(p + Vector2(0.0, 4.0), Vector2(5.0, 1.0)), Color.WHITE)
