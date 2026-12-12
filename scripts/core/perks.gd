class_name Perks
extends RefCounted
## Подарок рассвета (docs/adr/0021-dawn-gift.md, идея из Noita: между уровнями выбирают один
## перк из трёх). Пережил ночь — на рассвете котик получает подарок: три карточки, взять
## можно одну. Подарок остаётся с котиком в этом мире и пишется в его сохранение.
##
##   * Пружинные лапки — прыжок выше на клетку;
##   * Мягкие подушечки — падение с 10 клеток не ушибает (без подарка — с 6);
##   * Магнитный хвост — вещи летят в лапы с расстояния вдвое больше;
##   * Рыбий хвост — воздуха под водой вдвое больше, плывёт быстрее;
##   * Сытый животик — еда лечит в полтора раза сильнее;
##   * Ночные глаза — под землёй обзор шире на 4 клетки;
##   * Девять жизней — раз в смену удар, который свалил бы котика, оставляет его на лапах.
##
## Подарков семь, а в одном мире котик соберёт четыре (MAX): выбор что-то значит, и два мира
## играются по-разному. Приходят не каждый рассвет, а после 1-й, 3-й, 6-й и 10-й ночи мира
## (NIGHTS): каждый следующий ждать на ночь дольше. Рыбок подарки не дают и навыки за рыбки
## (Skills) не заменяют: навык — навсегда и в профиле, подарок — на этот мир.
##
## Три карточки подарка задают сид мира, ключ героя и уже взятые подарки (offer): у хоста и у
## клиента они одни и те же без пересылки, а перезагрузка мира других карточек не даст.
##
## По сети решает хост. Маска подарков и «подарок ждёт» идут владельцу героя байтом пакета OWN
## (семь бит и старший), выбор клиента — командой InvOp.UNLOCK с номером подарка. Прыжок,
## плавание и обзор своего героя считает сам клиент, остальное — хост.
##
## От автозагрузок класс не зависит: его читают кодек сети и инструменты под --script.

const SPRING: String = "spring"
const PADS: String = "pads"
const MAGNET: String = "magnet"
const FISHTAIL: String = "fishtail"
const BELLY: String = "belly"
const EYES: String = "eyes"
const LIVES: String = "lives"

## Биты маски — по порядку LIST: действие подарка проверяется каждый кадр (воздух, плавание,
## подбор каждой вещи в мире), и искать подарок по имени там дорого.
const B_SPRING: int = 1 << 0
const B_PADS: int = 1 << 1
const B_MAGNET: int = 1 << 2
const B_FISHTAIL: int = 1 << 3
const B_BELLY: int = 1 << 4
const B_EYES: int = 1 << 5
const B_LIVES: int = 1 << 6

## Сколько подарков котик соберёт в одном мире.
const MAX: int = 4
## После скольких ночей мира приходит первый, второй, третий и четвёртый подарок.
const NIGHTS: Array = [1, 3, 6, 10]
## Карточек в одном подарке.
const CARDS: int = 3
## Подарки в байте OWN: семь младших бит — маска, старший — «подарок ждёт выбора».
const MASK: int = 0x7F
const PENDING: int = 0x80

## Во сколько раз сильнее толчок прыжка: высота растёт как квадрат — с 3,2 до 4,3 клетки.
const JUMP_K: float = 1.16
## С какой высоты падение не ушибает, клеток (без подарка — Balance.FALL_SAFE_TILES).
const FALL_SAFE: float = 10.0
## Во сколько раз дальше вещь начинает лететь в лапы (ItemEntity.MAGNET_DIST).
const MAGNET_K: float = 2.0
## Во сколько раз больше воздуха под водой и во сколько раз быстрее котик плывёт.
const AIR_K: float = 2.0
const SWIM_K: float = 1.4
## Во сколько раз сильнее лечит еда.
const FOOD_K: float = 1.5
## На сколько клеток шире обзор под землёй (Balance.FOG_RADIUS).
const SIGHT: int = 4
## «Девять жизней»: сколько здоровья остаётся и сколько секунд котика после этого не задеть.
const LIFE_HP: float = 15.0
const LIFE_INVULN: float = 2.0

## Порядок — и на странице, и в маске (бит по номеру). Только дописывать в конец; мест в
## байте OWN семь — восьмому подарку нужен новый формат. icon — предмет, чьей картинкой
## нарисована карточка.
# i18n: таблица
const LIST: Array = [
	{"id": SPRING, "name": "Пружинные лапки", "line": "прыгает на клетку выше", "icon": IDs.I.RUBBER},
	{"id": PADS, "name": "Мягкие подушечки", "line": "падает с 10 клеток и не ушибается", "icon": IDs.I.CAT_BED},
	{"id": MAGNET, "name": "Магнитный хвост", "line": "вещи летят в лапы издалека", "icon": IDs.I.IRON_INGOT},
	{"id": FISHTAIL, "name": "Рыбий хвост", "line": "под водой дышит вдвое дольше и плывёт быстрее",
		"icon": IDs.I.BUCKET_FISH},
	{"id": BELLY, "name": "Сытый животик", "line": "еда лечит в полтора раза сильнее", "icon": IDs.I.PIE},
	{"id": EYES, "name": "Ночные глаза", "line": "в пещере видит дальше", "icon": IDs.I.LAMP},
	{"id": LIVES, "name": "Девять жизней", "line": "раз в смену встаёт на лапы после удара, который свалил бы",
		"icon": IDs.I.RAINBOW_CORE},
]

## Соль броска карточек.
const SALT: int = 0x47494654


# ------------------------------------------------------------------ СПИСОК

## Номер подарка id в LIST (−1 — такого нет).
static func index_of(id: String) -> int:
	for i in LIST.size():
		if String(LIST[i]["id"]) == id:
			return i
	return -1


static func valid(i: int) -> bool:
	return i >= 0 and i < LIST.size()


static func id_of(i: int) -> String:
	return String(LIST[i]["id"]) if valid(i) else ""


## Название и строка «что даёт» — на языке игрока.
static func name_of(i: int) -> String:
	return Tr.s(String(LIST[i]["name"])) if valid(i) else ""


static func line_of(i: int) -> String:
	return Tr.s(String(LIST[i]["line"])) if valid(i) else ""


static func icon_of(i: int) -> int:
	return int(LIST[i]["icon"]) if valid(i) else IDs.I.NONE


# ------------------------------------------------------------------ МАСКА

static func has(mask: int, id: String) -> bool:
	var i: int = index_of(id)
	return i >= 0 and (mask & (1 << i)) != 0


## Сколько подарков в маске.
static func count(mask: int) -> int:
	var n: int = 0
	for i in LIST.size():
		if (mask & (1 << i)) != 0:
			n += 1
	return n


## Номера взятых подарков по порядку LIST.
static func taken(mask: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for i in LIST.size():
		if (mask & (1 << i)) != 0:
			out.append(i)
	return out


## Маска и «подарок ждёт» → байт пакета OWN и обратно.
static func pack(mask: int, pending: bool) -> int:
	return (mask & MASK) | (PENDING if pending else 0)


static func mask_of(byte: int) -> int:
	return byte & MASK


static func pending_of(byte: int) -> bool:
	return (byte & PENDING) != 0


# ------------------------------------------------------------------ КОГДА И ЧТО

## Пора ли новый подарок: пережито nights ночей мира, а собрано меньше, чем за них положено.
static func due(mask: int, nights: int) -> bool:
	var n: int = count(mask)
	return n < MAX and nights >= int(NIGHTS[n])


## Сколько ещё ночей до следующего подарка (0 — на ближайшем рассвете; −1 — собраны все).
static func nights_left(mask: int, nights: int) -> int:
	var n: int = count(mask)
	if n >= MAX:
		return -1
	return maxi(0, int(NIGHTS[n]) - nights)


## Три карточки подарка — номера в LIST по возрастанию: из тех, что ещё не взяты. Бросок
## задают сид мира, ключ героя и маска, так что тот же герой в том же мире с теми же
## подарками всегда видит одни и те же карточки.
static func offer(world_seed: int, uid: int, mask: int) -> PackedInt32Array:
	var free: Array = []
	for i in LIST.size():
		if (mask & (1 << i)) == 0:
			free.append(i)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _mix(world_seed, uid, mask)
	for i in range(free.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var kept: int = free[i]
		free[i] = free[j]
		free[j] = kept
	var out: PackedInt32Array = PackedInt32Array()
	for i in mini(CARDS, free.size()):
		out.append(int(free[i]))
	out.sort()
	return out


static func _mix(world_seed: int, uid: int, mask: int) -> int:
	var h: int = (world_seed * 73856093) ^ (uid * 19349663) ^ ((mask + 1) * 83492791) ^ SALT
	return h & 0x7FFFFFFFFFFFFFFF


# ------------------------------------------------------------------ ДЕЙСТВИЕ

## Прыжок: множитель толчка.
static func jump_k(mask: int) -> float:
	return JUMP_K if (mask & B_SPRING) != 0 else 1.0


## С какой высоты падение не ушибает, клеток. base — высота без подарка.
static func fall_safe(mask: int, base: float) -> float:
	return maxf(base, FALL_SAFE) if (mask & B_PADS) != 0 else base


## Подбор вещей: множитель расстояния.
static func magnet_k(mask: int) -> float:
	return MAGNET_K if (mask & B_MAGNET) != 0 else 1.0


## Воздух под водой и скорость плавания: множители.
static func air_k(mask: int) -> float:
	return AIR_K if (mask & B_FISHTAIL) != 0 else 1.0


static func swim_k(mask: int) -> float:
	return SWIM_K if (mask & B_FISHTAIL) != 0 else 1.0


## Еда: множитель лечения.
static func food_k(mask: int) -> float:
	return FOOD_K if (mask & B_BELLY) != 0 else 1.0


## Обзор под землёй: сколько клеток сверху.
static func sight(mask: int) -> int:
	return SIGHT if (mask & B_EYES) != 0 else 0
