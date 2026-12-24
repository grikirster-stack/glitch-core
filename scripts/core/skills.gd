class_name Skills
extends RefCounted
## Навыки котика (хотелка детей: «на что тратить рыбки — прокачка героя, навыки,
## скорость копания»). Восемь навыков по три уровня; каждый преподаёт свой житель
## Мурграда. Рыбки и навыки живут в профиле (как лавка): из забега в забег. Восьмой —
## «Мастер червей» (docs/worms.md): долгая и дорогая цель, не прибавка, а предел.
##
##   * Острые коготки (Рыжик-кузнец) — копка быстрее;
##   * Быстрые лапки (Уголёк-разведчик) — ходьба и бег быстрее;
##   * Крепкий котик (Бабушка Мурлыка) — здоровья больше (вместо «Тёплой шубки»:
##     полоску здоровья видно, проценты урона — нет; купленные уровни шубки стали им);
##   * Бодрый котик (Мятка-садовница) — усталость копится медленнее;
##   * Котячья удача (Звёздочка-звездочёт) — шанс найти в руде вторую;
##   * Заряд Зелёнчика (Зелёнчик) — импульс заряжается быстрее;
##   * Большой рюкзак (Уголёк-разведчик) — рюкзак шире: он конечен (BAG_BASE ячеек с
##     хотбаром), лишнее — в сундук; каждый уровень открывает ряд из BAG_STEP ячеек;
##   * Мастер червей (Уголёк-разведчик) — ручных червей больше: 2, 3 и 5 вместо одного.
##     Цена намеренно высокая (150, 400, 900 рыбок — главная трата рыбок), а учат только
##     того, чьи черви уже сделали PET_MASTER_TRIPS рейсов (need).
##
## Числа — в таблице ниже: умеренные, чтобы прокачанный котик был сильнее, но ночь и
## тени оставались интересными. Цена растёт с уровнем: вся прокачка ≈ 800 рыбок
## (≈ 40 смен при 19 рыбках за смену), лавка окрасов — ещё 405 (docs/economy.md).
##
## По сети: уровни — 16 бит (по 2 на навык) в рукопожатии и командой InvOp.SKILLS после
## покупки; копку, урон, усталость, удачу и импульс героя клиента считает хост, ходьбу —
## сам клиент.

const DIG: String = "dig"
const RUN: String = "run"
const HP: String = "hp"
const VIGOR: String = "vigor"
const LUCK: String = "luck"
const PULSE: String = "pulse"
const BAG: String = "bag"
const WORMS: String = "worms"
const MAX_LEVEL: int = 3
## Рюкзак без навыка: столько ячеек вместе с хотбаром (на телефоне — три ряда по 6),
## каждый уровень «Большого рюкзака» — ещё ряд. Все уровни — полный рюкзак (36).
const BAG_BASE: int = 18
const BAG_STEP: int = 6
## Здоровье за уровень «Крепкого котика».
const HP_STEP: float = 15.0

## Порядок — и в окне, и в упаковке (по 2 бита). Только дописывать в конец.
## per — прибавка за уровень (доля), teacher — житель (Village.NPCS), line — что даёт.
## values — значение по уровням вместо per (предел червей: 2, 3, 5); need — что нужно,
## кроме рыбок, чтобы выучить уровень (рейсов своих червей в этом мире).
## name и line — русские: на языке игрока их отдают name_of(), effect_text() и step_text().
# i18n: таблица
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
		"line": "импульс заряжается быстрее на %d %%", "icon": "bolt"},
	{"id": BAG, "name": "Большой рюкзак", "teacher": 2, "per": float(BAG_STEP), "prices": [20, 40, 60],
		"line": "рюкзак +%d ячеек", "icon": "bag", "abs": true},
	{"id": WORMS, "name": "Мастер червей", "teacher": 2, "per": 1.0, "prices": [150, 400, 900],
		"line": "ручных червей: %d", "icon": "worm", "abs": true,
		"values": [Balance.PET_LIMITS[1], Balance.PET_LIMITS[2], Balance.PET_LIMITS[3]],
		"need": Balance.PET_MASTER_TRIPS},
]

## Путь профиля для покупок ("" — обычный профиль). Сценарии подменяют на свой файл.
static var profile_path: String = ""
## Навыки не учатся: идёт мастерская (ставит Game.creative). Свой флаг, а не
## WorldPack.peaceful: тот класс живёт на автозагрузках, и ссылка на него отсюда ломала
## инструменты в режиме --script — tools/net_test.gd не собирался и молча терял проверки.
static var frozen: bool = false


static func info(id: String) -> Dictionary:
	for s in LIST:
		if String(s["id"]) == id:
			return s
	return {}


## Навык, которому учит житель i (Village.NPCS), — название на языке игрока или "". Два и
## больше — через «» и «»: внешние кавычки ставит фраза жителя.
static func taught_by(i: int) -> String:
	return Tr.shown(taught_word(i))


## То же для Tr.pack: реплику жителя хост шлёт и герою клиента — названия и связку переведёт он сам.
static func taught_word(i: int) -> String:
	var parts: Array = []
	for s in LIST:
		if int(s["teacher"]) == i:
			if not parts.is_empty():
				# TRANSLATORS: между названиями навыков внутри кавычек: «Быстрые лапки» и «Крепкий котик»
				parts.append(Tr.word("» и «"))
			parts.append(Tr.word(String(s["name"])))
	return Tr.join(parts, "")


## Скольким навыкам учит житель i.
static func taught_count(i: int) -> int:
	var n: int = 0
	for s in LIST:
		if int(s["teacher"]) == i:
			n += 1
	return n


## Название навыка на языке игрока: «Острые коготки».
static func name_of(id: String) -> String:
	var s: Dictionary = info(id)
	return Tr.s(String(s["name"])) if not s.is_empty() else ""


static func level(skills: Dictionary, id: String) -> int:
	return clampi(int(skills.get(id, 0)), 0, MAX_LEVEL)


## Прибавка навыка на уровне lv, доля (0.15 → «на 15 %»).
static func bonus(id: String, lv: int) -> float:
	return float(info(id).get("per", 0.0)) * float(clampi(lv, 0, MAX_LEVEL))


## Что даёт уровень lv словами: «копка быстрее на 30 %», «здоровье +30».
static func effect_text(id: String, lv: int) -> String:
	return _line(id) % _value(id, lv)


## Строка навыка на языке игрока, с местом под число: «копка быстрее на %d %%».
static func _line(id: String) -> String:
	var s: Dictionary = info(id)
	return Tr.s(String(s["line"])) if s.has("line") else "%d"


## Число уровня lv для строки навыка: проценты, штуки или значение из values.
static func _value(id: String, lv: int) -> int:
	var s: Dictionary = info(id)
	var v: float = bonus(id, lv) if bool(s.get("abs", false)) else bonus(id, lv) * 100.0
	var values: Array = s.get("values", [])
	if not values.is_empty():
		v = float(values[clampi(lv, 1, values.size()) - 1])
	return roundi(v)


## Что даст следующий уровень после lv — с нынешним значением через стрелку: «копка
## быстрее на 30 → 45 %». Короче, чем «…на 45 % (сейчас: копка быстрее на 30 %)»: строка
## навыка не длиннее двух строк, и все восемь видны без прокрутки.
static func step_text(id: String, lv: int) -> String:
	if lv <= 0:
		return effect_text(id, 1)
	return _line(id).replace("%d", "%s") % ("%d → %d" % [_value(id, lv), _value(id, lv + 1)])


## Цена следующего уровня (0 — уже всё выучено).
static func next_price(skills: Dictionary, id: String) -> int:
	var lv: int = level(skills, id)
	var prices: Array = info(id).get("prices", [])
	return int(prices[lv]) if lv < prices.size() else 0


## Сколько рейсов своих червей нужно, чтобы выучить следующий уровень (0 — не нужно).
static func next_need(skills: Dictionary, id: String) -> int:
	var lv: int = level(skills, id)
	var need: Array = info(id).get("need", [])
	return int(need[lv]) if lv < need.size() else 0


## Самый дешёвый следующий уровень из тех, что уже можно учить (0 — таких нет): навык,
## которому нужно больше рейсов червей, чем сделано (done), не в счёт.
static func cheapest_next(skills: Dictionary, done: int = 0) -> int:
	var best: int = 0
	for s in LIST:
		if next_need(skills, String(s["id"])) > done:
			continue
		var p: int = next_price(skills, String(s["id"]))
		if p > 0 and (best == 0 or p < best):
			best = p
	return best


## Навык, на который рыбок fish уже хватает, а рейсов червей (done) ещё нет ("" — такого нет): о долгой
## цели говорят рыбки, когда всё остальное выучено.
static func short_of_need(skills: Dictionary, done: int, fish: int) -> String:
	for s in LIST:
		var id: String = String(s["id"])
		var price: int = next_price(skills, id)
		if price > 0 and fish >= price and next_need(skills, id) > done:
			return id
	return ""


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

## Уровни → число: по 2 бита на навык в порядке LIST (8 навыков — 16 бит: u16 в сети
## занят целиком, девятому навыку нужен новый формат).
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


## Название кнопки в меню и в подсказке; в некоторых языках короче заголовка страницы.
static func menu_label() -> String:
	return Tr.s("Навыки котика", "skills_menu_button")


static func menu_button_text(fish: int) -> String:
	return Tr.f("{skills} (рыбок: {fish})", {"skills": menu_label(), "fish": fish})


# ------------------------------------------------------------------ ПРОФИЛЬ

static func load_profile() -> Dictionary:
	return unpack(Profile.read_skills(profile_path))


## Выучить следующий уровень навыка id за рыбки профиля. "" — выучен, иначе почему нет.
## done — сколько уже сделано того, что навык требует сверх рыбок (рейсы червей героя).
static func buy(id: String, done: int = 0) -> String:
	if frozen:
		return Tr.s("В мастерской навыки не учат: рыбки и навыки профиля она не трогает")
	var skills: Dictionary = load_profile()
	if info(id).is_empty():
		return Tr.s("Такого навыка нет")
	var lv: int = level(skills, id)
	if lv >= MAX_LEVEL:
		return Tr.s("Уже выучено до конца")
	var need: int = next_need(skills, id)
	if done < need:
		return Tr.f("Сначала пусть твои черви сделают {need} рейсов: пока {done}", {"need": need, "done": done})
	var price: int = next_price(skills, id)
	var fish: int = Profile.read_fish(profile_path)
	if fish < price:
		return Tr.f("Не хватает рыбок: есть {have}, нужно {need}", {"have": fish, "need": price})
	skills[id] = lv + 1
	Profile.write_shop(fish - price, Profile.read_owned(profile_path), profile_path)
	Profile.write_skills(pack(skills), profile_path)
	return ""
