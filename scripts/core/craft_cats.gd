class_name CraftCats
extends RefCounted
## Разделы списка рецептов в окне «Рюкзак и крафт». Рецептов больше шестидесяти, а в окне
## видно семь-восемь строк: «список крафта очень длинный, надо сделать категории, чтоб иметь
## быстрый доступ» (владелец, декабрь 2026). Раздел — по тому, для чего вещь, а не из чего
## она сделана. Рецепт записывают сюда руками (OF): сценарий craft_cats роняет прогон, если
## новому рецепту раздел не дали, — иначе он молча осел бы в «Основе».

enum { ALL, BASE, BEAMS, LOGIC, FARM, WORM, RESORT }
const COUNT: int = 7
## Короткие имена: шапка списка («РЕЦЕПТЫ · Хозяйство») и подсказка значка.
## Таблицы — русские ключи перевода: показывают их через name_of и about_of.
const NAMES: Array[String] = ["Всё", "Основа", "Лучи", "Логика", "Хозяйство", "Червь", "Курорт"]   # i18n: таблица
## Что лежит в разделе — вторая строка подсказки значка.
# i18n: таблица
const ABOUT: Array[String] = [
	"Все рецепты подряд",
	"Слитки, стекло, сундук, стены, двери, резина, кирка-коготь — с чего всё начинается",
	"Горелка и всё, что ведёт, красит и ловит её луч",
	"Огонёк, рычаги, датчики и блоки, которые думают",
	"Места для работников, сундук, ящик заказа, копилка, прилавок, удочка, почта, мука и печка",
	"Нора, кормушка, ящик червя и снаряжение червя",
	"Снег, санки и лыжи, канатка, табло и прокат",
]
## Значок раздела — предмет из него (у «Всё» значка нет: там слово).
const ICONS: Array[int] = [IDs.I.NONE, IDs.I.CHEST, IDs.I.BURNER, IDs.I.LEVER, IDs.I.WORK_BASKET,
		IDs.I.WORM_BURROW, IDs.I.SKIS]

## Предмет, который делает рецепт, → раздел.
const OF: Dictionary = {
	IDs.I.COPPER_INGOT: BASE, IDs.I.IRON_INGOT: BASE, IDs.I.GLASS: BASE, IDs.I.PANEL: BASE,
	IDs.I.LAMP: BASE, IDs.I.CHEST: BASE, IDs.I.STORAGE: BASE, IDs.I.DOOR: BASE, IDs.I.SHEATH: BASE,
	IDs.I.STEEL_WALL: BASE, IDs.I.VENT_GRATE: BASE, IDs.I.CAT_BED: BASE, IDs.I.FIREWORK: BASE,
	IDs.I.RUBBER: BASE, IDs.I.CLAW_PICK: BASE, IDs.I.CLAW_PICK_IRON: BASE, IDs.I.CLAW_PICK_CRYSTAL: BASE,
	IDs.I.PLANKS: BASE, IDs.I.PLANK_WALL: BASE, IDs.I.ROOF: BASE,
	IDs.I.BARK: BASE, IDs.I.BARK_HOLLOW: BASE, IDs.I.FOLIAGE: BASE, IDs.I.GARLAND: BASE,
	IDs.I.FLOWER_LAMP: BASE, IDs.I.BALL: BASE, IDs.I.GOAL: BASE, IDs.I.BASKETBALL: BASE, IDs.I.HOOP: BASE, IDs.I.STATUE: BASE, IDs.I.CURE_CANDY: BASE, IDs.I.ELYTRA: BASE, IDs.I.FLASK: BASE, IDs.I.NET: BASE, IDs.I.FLASHLIGHT: BASE,
	IDs.I.DYNAMITE: BASE, IDs.I.ATOM_BOMB: BASE,

	IDs.I.BURNER: BEAMS, IDs.I.MIRROR: BEAMS, IDs.I.MIXER: BEAMS, IDs.I.PRISM: BEAMS,
	IDs.I.COLLECTOR: BEAMS, IDs.I.ACCUMULATOR: BEAMS, IDs.I.PHAROS: BEAMS, IDs.I.LENS: BEAMS,
	IDs.I.RAINBOW_CORE: BEAMS, IDs.I.SIREN: BEAMS, IDs.I.SPORE_BED: BEAMS, IDs.I.PRESS: BEAMS,
	IDs.I.LIGHT_BUD: BEAMS,

	IDs.I.EMBER: LOGIC, IDs.I.COLOR_GLASS: LOGIC, IDs.I.SHUTTER: LOGIC, IDs.I.LEVER: LOGIC,
	IDs.I.BUTTON: LOGIC, IDs.I.LIGHT_DOOR: LOGIC, IDs.I.PLATE: LOGIC, IDs.I.SENSOR: LOGIC,
	IDs.I.SIGNAL_LAMP: LOGIC, IDs.I.PIANO: LOGIC, IDs.I.LAUNCHER: LOGIC, IDs.I.LATCH: LOGIC,
	IDs.I.DELAY: LOGIC, IDs.I.BLINKER: LOGIC, IDs.I.DISPENSER: LOGIC, IDs.I.NEURON: LOGIC,
	IDs.I.COUNTER: LOGIC, IDs.I.CLOCKWORK: LOGIC, IDs.I.SCREEN: LOGIC,

	IDs.I.WORK_BASKET: FARM, IDs.I.WORK_CART: FARM, IDs.I.FISH_PAIL: FARM, IDs.I.WORKBENCH: FARM,
	IDs.I.GUARD_POST: FARM, IDs.I.STALL: FARM, IDs.I.WORK_ROD: FARM, IDs.I.BUCKET: FARM,
	IDs.I.RAIN_BARREL: FARM, IDs.I.MAIL_PAD: FARM, IDs.I.FLOUR: FARM, IDs.I.OVEN: FARM,
	IDs.I.ORDER_BOX: FARM, IDs.I.WORK_LUMBER: FARM, IDs.I.CAULDRON: FARM,
	IDs.I.FLASK_MOUSE: FARM, IDs.I.FLASK_FIRE: FARM, IDs.I.FLASK_ICE: FARM, IDs.I.FLASK_MOUNTAIN: FARM,
	IDs.I.FLASK_MUSHROOM: FARM, IDs.I.FLASK_CITY: FARM, IDs.I.FLASK_FOREST: FARM, IDs.I.FLASK_SAND: FARM,

	IDs.I.WORM_BURROW: WORM, IDs.I.WORM_FEEDER: WORM, IDs.I.REQUEST_BOX: WORM, IDs.I.WORM_TOOTH: WORM,
	IDs.I.WORM_DRILL: WORM,

	IDs.I.SHAPER: RESORT, IDs.I.SLED: RESORT, IDs.I.SKIS: RESORT, IDs.I.SNOWBOARD: RESORT,
	IDs.I.ICE: RESORT, IDs.I.PYLON: RESORT, IDs.I.CABLE: RESORT, IDs.I.GONDOLA: RESORT,
	IDs.I.SCOREBOARD: RESORT, IDs.I.SKI_RENTAL: RESORT,
}

## Рецепт, который нужен и в другом разделе: показывается и там (в «Всё» — один раз). Своим
## разделом он остаётся в OF. Сундук — ещё и в «Хозяйстве»: без сундука рядом корзине, лесорубу,
## верстаку и прилавку некуда класть и неоткуда брать. Игра ребёнка 21.12.2026: всё хозяйство —
## корзина, копилка, удочка, три ящика заказа и прилавок — собрано из «Хозяйства», сундука там
## не было, и корзина весь вечер ждала «поставь сундук рядом». Раздел ALSO не создаёт: значок
## «Хозяйства» встаёт по своим рецептам, как раньше.
const ALSO: Dictionary = {IDs.I.CHEST: [FARM]}


## Раздел мастерской (Creative.catalog): вещи, которые лапками не делают, — руда, семена, еда,
## находки. В обычной игре его нет: в списке одни рецепты, поэтому в COUNT и в таблицы выше он
## не входит. Имя, пояснение и значок любого раздела — name_of, about_of, icon_of.
const RAW: int = 7
const RAW_NAME: String = "Сырьё"   # i18n: таблица
const RAW_ABOUT: String = "Руда, семена, еда и находки — то, что лапками не делают"   # i18n: таблица
const RAW_ICON: int = IDs.I.COAL


## Имя раздела на языке игрока.
static func name_of(c: int) -> String:
	return Tr.s(RAW_NAME if c == RAW else String(NAMES[c]))


## Что в разделе — на языке игрока.
static func about_of(c: int) -> String:
	return Tr.s(RAW_ABOUT if c == RAW else String(ABOUT[c]))


static func icon_of(c: int) -> int:
	return RAW_ICON if c == RAW else int(ICONS[c])


## Раздел рецепта, который делает предмет item. Незаписанный — «Основа» (и провал craft_cats).
static func of(item: int) -> int:
	return int(OF.get(item, BASE))


## Записан ли предмет в раздел.
static func known(item: int) -> bool:
	return OF.has(item)


## Показывается ли рецепт предмета item в разделе c: его раздел или ещё один из ALSO.
static func in_cat(item: int, c: int) -> bool:
	return of(item) == c or (ALSO.get(item, []) as Array).has(c)


## Разделы, где рецепт item показан ещё (ALSO), кроме своего.
static func also_of(item: int) -> Array:
	return ALSO.get(item, [])
