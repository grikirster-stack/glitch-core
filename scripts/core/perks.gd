class_name Perks
extends RefCounted
## Подарок рассвета (docs/adr/0021-dawn-gift.md, идея из Noita: между уровнями выбирают один
## перк из трёх). Пережил ночь — на рассвете котик получает подарок: три карточки, взять
## можно одну. Подарок приходит на время — на девять рассветов — и пишется в сохранение героя.
##
##   * Пружинные лапки — прыжок выше на клетку;
##   * Мягкие подушечки — падение с 10 клеток не ушибает (без подарка — с 6);
##   * Магнитный хвост — вещи летят в лапы с расстояния вдвое больше;
##   * Рыбий хвост — воздуха под водой вдвое больше, плывёт быстрее;
##   * Сытый животик — еда лечит в полтора раза сильнее;
##   * Ночные глаза — под землёй обзор шире на 4 клетки;
##   * Девять жизней — раз в смену удар, который свалил бы котика, оставляет его на лапах;
##   * Огнеупорные усы — лава жжёт вдвое слабее (#1045).
##
## Подарков восемь, а носит котик не больше трёх сразу (HOLD). Правила — ADR-021, § 8 (слова
## владельца: «подарки не чаще 10 минут», «со сроком», «одни заменяют другие, чтоб не было
## халявы»):
##   * подарок приходит на рассвете, но не чаще раза в десять минут игры героя (GAP); первый —
##     на первом же рассвете;
##   * подарки приходят всё время: предела «столько-то на мир» нет;
##   * каждый подарок — на LIFE рассветов, которые герой встретил на лапах; срок вышел — на
##     рассвете подарок уходит;
##   * три подарка уже с котиком — новый встаёт на место самого давнего.
## Постоянной силы подарки не копят: навсегда — только навыки за рыбки (Skills), и те в профиле.
## Рыбок подарки не дают.
##
## Три карточки подарка задают сид мира, ключ героя и уже взятые подарки (offer): у хоста и у
## клиента они одни и те же без пересылки, а перезагрузка мира других карточек не даст.
##
## По сети решает хост. Маска подарков и «подарок ждёт» идут владельцу героя двумя байтами
## пакета OWN (пятнадцать бит и старший), выбор клиента — командой InvOp.UNLOCK с номером подарка. Прыжок,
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
const FIREPROOF: String = "fireproof"

## Биты маски — по порядку LIST: действие подарка проверяется каждый кадр (воздух, плавание,
## подбор каждой вещи в мире), и искать подарок по имени там дорого.
const B_SPRING: int = 1 << 0
const B_PADS: int = 1 << 1
const B_MAGNET: int = 1 << 2
const B_FISHTAIL: int = 1 << 3
const B_BELLY: int = 1 << 4
const B_EYES: int = 1 << 5
const B_LIVES: int = 1 << 6
const B_FIREPROOF: int = 1 << 7

## Сколько подарков котик носит сразу: четвёртый встаёт на место самого давнего.
const HOLD: int = 3
## На сколько рассветов приходит подарок. Считаются рассветы, которые герой встретил на лапах в
## этом мире: пока его нет в игре, подарок не тает. При сутках в четыре минуты — 36 минут.
const LIFE: int = 9
## Между подарками — не меньше стольких секунд игры героя в этом мире (от взятого подарка до
## следующего). Сутки Мурры — четыре минуты: подарок приходит на каждом третьем рассвете, и к
## четвёртому подарку первый как раз уходит.
const GAP: float = 600.0
## Карточек в одном подарке.
const CARDS: int = 3
## Подарки в двух байтах OWN: пятнадцать младших бит — маска, старший — «подарок ждёт выбора».
## До «Огнеупорных усов» (#1045, PROTO 110) это был один байт: семь бит и старший.
const MASK: int = 0x7FFF
const PENDING: int = 0x8000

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
## «Огнеупорные усы»: во сколько раз слабее порция ожога лавы (Balance.LAVA_BITE). Порции идут
## так же часто: со ста здоровья котик выдерживает в лаве не двенадцать секунд, а двадцать четыре.
const LAVA_K: float = 0.5

## Порядок — и на странице, и в маске (бит по номеру). Только дописывать в конец; мест в
## двух байтах OWN пятнадцать. icon — предмет, чьей картинкой нарисована карточка.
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
	{"id": FIREPROOF, "name": "Огнеупорные усы", "line": "лава жжёт вдвое слабее", "icon": IDs.I.OVEN},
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


## Имя и строка подарка для строки другому (Tr.pack): переведёт тот, кто её прочтёт, — хост
## говорит о подарке и герою клиента.
static func name_word(i: int) -> String:
	return Tr.word(String(LIST[i]["name"])) if valid(i) else ""


static func line_word(i: int) -> String:
	return Tr.word(String(LIST[i]["line"])) if valid(i) else ""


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


## Маска и «подарок ждёт» → два байта пакета OWN (u16) и обратно.
static func pack(mask: int, pending: bool) -> int:
	return (mask & MASK) | (PENDING if pending else 0)


static func mask_of(word: int) -> int:
	return word & MASK


static func pending_of(word: int) -> bool:
	return (word & PENDING) != 0


# ------------------------------------------------------------------ КОГДА И ЧТО

## Пора ли новый подарок на этом рассвете: ночь пережита, а с прошлого взятого подарка прошло
## не меньше GAP секунд игры героя (since; до первого подарка пауза считается выдержанной).
static func due(nights: int, since: float) -> bool:
	return nights >= 1 and since >= GAP


## Сколько секунд игры героя ещё ждать, прежде чем рассвет принесёт подарок.
static func wait_left(since: float) -> float:
	return clampf(GAP - since, 0.0, GAP)


## На каком по счёту рассвете придёт следующий подарок (1 — на ближайшем): wait — секунд игры
## ещё ждать (wait_left), to_dawn — секунд до ближайшего рассвета, day — секунд в сутках.
static func dawns_until(wait: float, to_dawn: float, day: float) -> int:
	if wait <= to_dawn:
		return 1
	# Рассвет номер k придёт через to_dawn + (k − 1) · day секунд: нужен первый не раньше wait.
	return 1 + int(ceil((wait - to_dawn) / maxf(day, 1.0)))


## Какой подарок уйдёт, если взять новый: самый давний — тот, чей срок кончается раньше всех
## (until — рассвет героя, на котором подарок уйдёт, по номерам LIST; 0 — срок неизвестен, такой
## считается самым давним). −1 — места хватает, никто не уйдёт.
static func leaving(mask: int, until: PackedInt32Array) -> int:
	if count(mask) < HOLD:
		return -1
	var best: int = -1
	var best_until: int = 0
	for i in LIST.size():
		if (mask & (1 << i)) == 0:
			continue
		var u: int = until[i] if i < until.size() else 0
		if best < 0 or u < best_until:
			best = i
			best_until = u
	return best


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


## Лава: множитель порции ожога.
static func lava_k(mask: int) -> float:
	return LAVA_K if (mask & B_FIREPROOF) != 0 else 1.0
