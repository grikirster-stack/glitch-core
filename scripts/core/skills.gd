class_name Skills
extends RefCounted
## Навыки котика (хотелка детей: «на что тратить рыбки — прокачка героя, навыки,
## скорость копания»). Шесть навыков по три уровня; каждый преподаёт свой житель
## Мурграда. Рыбки и навыки живут в профиле (как лавка): из забега в забег.
##
##   * Острые коготки (Рыжик-кузнец) — копка быстрее;
##   * Быстрые лапки (Уголёк-разведчик) — ходьба и бег быстрее;
##   * Крепкий котик (Бабушка Мурлыка) — здоровья больше (вместо «Тёплой шубки»:
##     полоску здоровья видно, проценты урона — нет; купленные уровни шубки стали им);
##   * Бодрый котик (Мятка-садовница) — усталость копится медленнее;
##   * Котячья удача (Звёздочка-звездочёт) — шанс найти в руде вторую;
##   * Заряд Зелёнчика (Зелёнчик) — импульс Q перезаряжается быстрее;
##   * Большой рюкзак (Уголёк-разведчик) — рюкзак шире: он конечен (BAG_BASE ячеек с
##     хотбаром), лишнее — в сундук; каждый уровень открывает ряд из BAG_STEP ячеек.
##
## Числа — в таблице ниже: умеренные, чтобы прокачанный котик был сильнее, но ночь и
## тени оставались интересными. Цена растёт с уровнем: вся прокачка ≈ 800 рыбок
## (≈ 40 смен при 19 рыбках за смену), лавка окрасов — ещё 405 (docs/economy.md).
##
## По сети: уровни — 12 бит (по 2 на навык) в рукопожатии и командой InvOp.SKILLS после
## покупки; копку, урон, усталость, удачу и импульс героя клиента считает хост, ходьбу —
## сам клиент.

const DIG: String = "dig"
const RUN: String = "run"
const HP: String = "hp"
const VIGOR: String = "vigor"
const LUCK: String = "luck"
const PULSE: String = "pulse"
const BAG: String = "bag"
const MAX_LEVEL: int = 3
## Рюкзак без навыка: столько ячеек вместе с хотбаром (на телефоне — три ряда по 6),
## каждый уровень «Большого рюкзака» — ещё ряд. Все уровни — полный рюкзак (36).
const BAG_BASE: int = 18
const BAG_STEP: int = 6
## Здоровье за уровень «Крепкого котика».
const HP_STEP: float = 15.0

## Порядок — и в окне, и в упаковке (по 2 бита). Только дописывать в конец.
## per — прибавка за уровень (доля), teacher — житель (Village.NPCS), line — что даёт.
const LIST: Array = [
	{"id": DIG, "name": "Острые коготки", "teacher": 1, "per": 0.15, "prices": [20, 40, 70],
		"line": "копка быстрее на %d %%", "icon": "claw"},
	{"id": RUN, "name": "Быстрые лапки", "teacher": 2, "per": 0.06, "prices": [20, 40, 70],
		"line": "ходит и бегает быстрее на %d %%", "icon": "paw"},
	# Место бывшей «Тёплой шубки» (биты в профиле по порядку LIST — купленное не пропадает).
	{"id": HP, "name": "Крепкий котик", "teacher": 0, "per": HP_STEP, "prices": [25, 50, 80],
		"line": "здоровье +%d", "icon": "heart", "abs": true},
	{"id": VIGOR, "name": "Бодрый котик", "teacher": 3, "per": 0.15, "prices": [15, 30, 50],
		"line": "усталость копится медленнее на %d %%", "icon": "moon"},
	{"id": LUCK, "name": "Котячья удача", "teacher": 4, "per": 0.10, "prices": [25, 50, 90],
		"line": "шанс второй руды %d %%", "icon": "star"},
	{"id": PULSE, "name": "Заряд Зелёнчика", "teacher": 5, "per": 0.15, "prices": [20, 40, 70],
		"line": "импульс Q перезаряжается быстрее на %d %%", "icon": "bolt"},
	{"id": BAG, "name": "Большой рюкзак", "teacher": 2, "per": float(BAG_STEP), "prices": [20, 40, 60],
		"line": "рюкзак +%d ячеек", "icon": "bag", "abs": true},
]

## Путь профиля для покупок ("" — обычный профиль). Сценарии подменяют на свой файл.
static var profile_path: String = ""


static func info(id: String) -> Dictionary:
	for s in LIST:
		if String(s["id"]) == id:
			return s
	return {}


## Навык, которому учит житель i (Village.NPCS), — название или "".
static func taught_by(i: int) -> String:
	var names: PackedStringArray = PackedStringArray()
	for s in LIST:
		if int(s["teacher"]) == i:
			names.append(String(s["name"]))
	return "» и «".join(names)


static func level(skills: Dictionary, id: String) -> int:
	return clampi(int(skills.get(id, 0)), 0, MAX_LEVEL)


## Прибавка навыка на уровне lv, доля (0.15 → «на 15 %»).
static func bonus(id: String, lv: int) -> float:
	return float(info(id).get("per", 0.0)) * float(clampi(lv, 0, MAX_LEVEL))


## Что даёт уровень lv словами: «копка быстрее на 30 %», «здоровье +30».
static func effect_text(id: String, lv: int) -> String:
	var s: Dictionary = info(id)
	var v: float = bonus(id, lv) if bool(s.get("abs", false)) else bonus(id, lv) * 100.0
	return String(s.get("line", "%d")) % roundi(v)


## Цена следующего уровня (0 — уже всё выучено).
static func next_price(skills: Dictionary, id: String) -> int:
	var lv: int = level(skills, id)
	var prices: Array = info(id).get("prices", [])
	return int(prices[lv]) if lv < prices.size() else 0


## Самый дешёвый следующий уровень (0 — всё выучено).
static func cheapest_next(skills: Dictionary) -> int:
	var best: int = 0
	for s in LIST:
		var p: int = next_price(skills, String(s["id"]))
		if p > 0 and (best == 0 or p < best):
			best = p
	return best


# ------------------------------------------------------------------ ДЕЙСТВИЕ

## Копка: множитель скорости.
static func dig_k(skills: Dictionary) -> float:
	return 1.0 + bonus(DIG, level(skills, DIG))


## Ходьба и бег: множитель скорости.
static func run_k(skills: Dictionary) -> float:
	return 1.0 + bonus(RUN, level(skills, RUN))


## Здоровье сверх 100 («Крепкий котик»).
static func hp_bonus(skills: Dictionary) -> float:
	return bonus(HP, level(skills, HP))


## Ячеек рюкзака вместе с хотбаром («Большой рюкзак»): 18, 24, 30, 36.
static func bag_slots(skills: Dictionary) -> int:
	return BAG_BASE + BAG_STEP * level(skills, BAG)


## Усталость: множитель прироста (меньше 1).
static func fatigue_k(skills: Dictionary) -> float:
	return 1.0 - bonus(VIGOR, level(skills, VIGOR))


## Шанс второй руды при копке.
static func luck(skills: Dictionary) -> float:
	return bonus(LUCK, level(skills, LUCK))


## Импульс Q: множитель перезарядки (меньше 1).
static func pulse_k(skills: Dictionary) -> float:
	return 1.0 - bonus(PULSE, level(skills, PULSE))


# ------------------------------------------------------------------ УПАКОВКА

## Уровни → число: по 2 бита на навык в порядке LIST (7 навыков — 14 бит, u16 в сети).
static func pack(skills: Dictionary) -> int:
	var v: int = 0
	for i in LIST.size():
		v |= level(skills, String(LIST[i]["id"])) << (i * 2)
	return v


static func unpack(v: int) -> Dictionary:
	var out: Dictionary = {}
	for i in LIST.size():
		var lv: int = (v >> (i * 2)) & 3
		if lv > 0:
			out[String(LIST[i]["id"])] = lv
	return out


# ------------------------------------------------------------------ ПРОФИЛЬ

static func load_profile() -> Dictionary:
	return unpack(Profile.read_skills(profile_path))


## Выучить следующий уровень навыка id за рыбки профиля. "" — выучен, иначе почему нет.
static func buy(id: String) -> String:
	var skills: Dictionary = load_profile()
	if info(id).is_empty():
		return "Такого навыка нет"
	var lv: int = level(skills, id)
	if lv >= MAX_LEVEL:
		return "Уже выучено до конца"
	var price: int = next_price(skills, id)
	var fish: int = Profile.read_fish(profile_path)
	if fish < price:
		return "Не хватает рыбок: есть %d, нужно %d" % [fish, price]
	skills[id] = lv + 1
	Profile.write_shop(fish - price, Profile.read_owned(profile_path), profile_path)
	Profile.write_skills(pack(skills), profile_path)
	return ""
