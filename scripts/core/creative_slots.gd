class_name CreativeSlots
extends RefCounted
## Мастерская глазами меню (docs/adr/0011-workshop.md): сколько их, слоты и названия, холсты,
## край и номер мира новой. Каталог вещей, слова при входе и игра на своей карте — Creative,
## наследник: ему нужна вся игра, а экрану «Мастерская» — только это (быстрый старт, #1516).

## Сколько мастерских в меню.
const SLOTS: int = 3

## Холсты новой мастерской (этап М4): на каком мире она строится. «world» — обычный мир
## сида; «flat» — ровная земля без холмов, пещер, руды и озёр, леса почти нет: чистый лист.
## Лагерь, Мурград и то, что растёт у лагеря по сюжету (каучук, колоски, гнёзда), остаются на
## обоих. Холст — файл мира (WorldPack) с настройками генератора; он живёт в сохранении, как
## любой свой мир сервера.
const CANVASES: Array[String] = ["world", "flat"]
const CANVAS_NAMES: Dictionary = {"world": "обычный мир", "flat": "ровная площадка"}   # i18n: таблица
# i18n: таблица
const CANVAS_ABOUT: Dictionary = {
	"world": "Холмы, пещеры, руда и деревья — как в игре.",
	"flat": "Ровная земля без холмов, пещер и руды, леса почти нет: строй с чистого листа.",
}


## Следующий холст по кругу (кнопка на экране «Мастерская»).
static func next_canvas(canvas: String) -> String:
	return CANVASES[(maxi(0, CANVASES.find(canvas)) + 1) % CANVASES.size()]


## Номер мира новой мастерской (#1523): не длиннее пяти цифр — его легко запомнить и сказать
## другу. Тот же номер и тот же край — тот же мир.
const SEED_MAX: int = 99999


## Случайный номер мира для новой мастерской.
static func random_seed() -> int:
	return randi_range(1, SEED_MAX)


## Номер мира из строки меню: пусто — случайный; число — как есть; другой текст — по нему
## (как «Номер мира» свободной игры: слово тоже даёт свой мир).
static func seed_from(text: String) -> int:
	var s: String = text.strip_edges()
	if s == "":
		return random_seed()
	if s.is_valid_int() and int(s) >= 0:
		return int(s)
	return absi(hash(s))


## Край новой мастерской — следующий по кругу (кнопка на экране «Мастерская»). Все восемь краёв:
## в мастерской всё открыто, котолёт не нужен.
static func next_biome(biome: String) -> String:
	return Biomes.ORDER[(maxi(0, Biomes.ORDER.find(biome)) + 1) % Biomes.ORDER.size()]


## Название мастерской k (1…SLOTS) — оно же название сохранения: его не переводят, иначе
## на другом языке мастерская потеряла бы свой файл. Игроку показывают shown_title.
static func title(k: int) -> String:
	return "Мастерская %d" % clampi(k, 1, SLOTS)   # i18n: нет


## Название мастерской k на языке игрока — для меню.
static func shown_title(k: int) -> String:
	return Tr.s("Мастерская %d") % clampi(k, 1, SLOTS)


## Слот сохранения мастерской k: названный, как у «Сохранить как…».
static func slot(k: int) -> String:
	return SaveFiles.title_slot(title(k))


## Сессия новой мастерской k для main.gd (формат Net.session). canvas — холст (CANVASES):
## у обычного мира ключа нет. biome — край (#1523; у Мурграда ключа нет), number — номер мира
## (−1 — случайный).
static func session(k: int, canvas: String = "world", biome: String = Biomes.MEADOW, number: int = -1) -> Dictionary:
	var s: Dictionary = {"mode": "single", "seed": maxi(-1, number), "hardcore": false, "creative": clampi(k, 1, SLOTS)}
	if canvas != "world" and CANVASES.has(canvas):
		s["canvas"] = canvas
	if biome != Biomes.MEADOW and Biomes.is_known(biome):
		s["biome"] = biome
	return s
