class_name Village
extends RefCounted
## Мурград — деревня котиков на поверхности (docs/cats.md). Здесь — жители, их
## задания «принеси» и что они говорят. Дома и места жителей ставит World
## (_place_village), самих котиков рисует VillageCat, состояние заданий живёт в
## Game.village ([[уровень, принесено], …] по жителю) — оно сохраняется и по сети
## общее для всей команды: принести может любой, награда — тому, кто принёс.
##
## Задание жителя на уровне L — QUESTS[L % n]: предмет и сколько нужно; каждый
## новый круг просит больше (STEP за круг, не больше MAX_NEED). Награды по уровню —
## REWARDS[L % n] — стоят столько же или больше, чем просят (docs/economy.md):
## за железо с глубины (последнее задание круга) разведчик Уголёк отдаёт свои элитры.

## Жители: имя, вид (Profile.Look: окрас, голова, одёжка, за спиной), чем занят.
## Имя, роль и реплики помечены для перевода построчно: имя — shown_name, реплики переводит talk
## (у жителя своего мира сервера реплика — текст автора: перевода у неё нет, она остаётся как есть).
const NPCS: Array = [
	{"name": "Бабушка Мурлыка", "look": [4, 4, 3, 2], "role": "старейшина",   # i18n: таблица
		"hello": "Мур-р, внучек! Ядро опять глючит — тени лезут по ночам.",   # i18n: таблица
		# Ревизия баланса (docs/economy.md § 7): вишен 10, а не 6 — второе задание не
		# легче первого вдвое; за 12 брёвен — 5 кристаллов (в грибном лесу брёвна дороже).
		"quests": [[IDs.I.STONE, 20], [IDs.I.CHERRY, 10], [IDs.I.GLASS, 8], [IDs.I.LOG, 12]],
		"rewards": [[IDs.I.LAMP, 4], [IDs.I.COPPER_INGOT, 4], [IDs.I.COLLECTOR, 2], [IDs.I.CRYSTAL, 5]],
		"thanks": "Вот это котёнок! Держи гостинец."},   # i18n: таблица
	{"name": "Рыжик-кузнец", "look": [2, 4, 3, 1], "role": "кузнец",   # i18n: таблица
		"hello": "Клац-клац! В кузне кончилась руда.",   # i18n: таблица
		"quests": [[IDs.I.COPPER_ORE, 8], [IDs.I.COAL, 10], [IDs.I.IRON_ORE, 8], [IDs.I.COPPER_INGOT, 5]],
		"rewards": [[IDs.I.IRON_INGOT, 4], [IDs.I.STEEL_WALL, 8], [IDs.I.MIRROR, 2], [IDs.I.CHEST, 2]],
		"thanks": "Отличная руда! Вот, сковал тебе."},   # i18n: таблица
	{"name": "Уголёк-разведчик", "look": [3, 4, 0, 0], "role": "разведчик",   # i18n: таблица
		"hello": "Тс-с! Я хожу в пещеры, где светятся кристаллы.",   # i18n: таблица
		# Чёрный ящик вскрывается сам, едва попав в рюкзак (2 кристалла и обрывок) — его не
		# принести. Последнее задание разведчика — железо с глубины, за него — его элитры. Руды
		# 10, а не 12 (ревизия экономики, #1615): шаг после четырёх кристаллов — не тяжелее
		# втрое и на мирах, где кристаллы у лагеря дешёвые (×3,1–3,2 на сиде 8128 было при 12).
		"quests": [[IDs.I.CRYSTAL, 3], [IDs.I.SCRAP, 10], [IDs.I.CRYSTAL, 4], [IDs.I.IRON_ORE, 10]],
		"rewards": [[IDs.I.LAMP, 3], [IDs.I.COAL, 12], [IDs.I.SIREN, 1], [IDs.I.ELYTRA, 1]],
		"thanks": "Вот это разведка! Держи находку."},   # i18n: таблица
	{"name": "Мятка-садовница", "look": [10, 4, 1, 1], "role": "садовница",   # i18n: таблица
		"hello": "Мяу! Собери мне цветов с кустов — сплету венок.",   # i18n: таблица
		"quests": [[IDs.I.FLOWER, 5], [IDs.I.APPLE, 4], [IDs.I.LOG, 10], [IDs.I.SPORE_FIBER, 6]],
		"rewards": [[IDs.I.SPORE_FIBER, 8], [IDs.I.SPORE_BED, 1], [IDs.I.PANEL, 24], [IDs.I.DOOR, 4]],
		"thanks": "Мур-мур, умница! Вот тебе из сада."},   # i18n: таблица
	{"name": "Звёздочка-звездочёт", "look": [12, 6, 2, 2], "role": "звездочёт",   # i18n: таблица
		"hello": "Мур! В мой телескоп видно всю Мурру и края, куда летает котолёт. Загляни ко мне в обсерваторию!",   # i18n: таблица
		"quests": [[IDs.I.GLASS, 5], [IDs.I.CRYSTAL, 4], [IDs.I.IRON_INGOT, 4], [IDs.I.COPPER_ORE, 12]],
		"rewards": [[IDs.I.PRISM, 2], [IDs.I.MIRROR, 3], [IDs.I.LENS, 2], [IDs.I.ACCUMULATOR, 2]],
		"thanks": "Звёзды говорят: ты молодец! Держи."},   # i18n: таблица
	{"name": "Зелёнчик", "look": [1, 5, 2, 0], "role": "гость со звёзд",   # i18n: таблица
		"hello": "Бип-мяу! Я прилетел со звезды. Хочу послать сигнал домой — через Радужное ядро.",   # i18n: таблица
		"quests": [[IDs.I.CRYSTAL, 2], [IDs.I.COPPER_INGOT, 4], [IDs.I.GLASS, 10], [IDs.I.IRON_INGOT, 6]],
		"rewards": [[IDs.I.BURNER, 2], [IDs.I.PHAROS, 1], [IDs.I.ACCUMULATOR, 1], [IDs.I.RAINBOW_CORE, 1]],
		"thanks": "Бип! Спасибо, друг! Это поможет моему маяку."},   # i18n: таблица
]
## Биом мира деревни (котолёт): World.generate ставит. В снежном мире котики в шарфиках,
## а у Бабушки Мурлыки первое задание — дрова к печке; в грибном лесу все в грибных
## шляпках, а Бабушка варит грибной суп.
static var biome: String = "meadow"
const SNOW_HELLO: String = "Брр, внучек! Печка остывает — принеси дров, согреемся!"   # i18n: таблица — переводит talk
const MUSH_HELLO: String = "Ох, внучек, сварим грибной суп! Грибочки растут у ножек больших грибов — потряси их."   # i18n: таблица
## Первое задание Бабушки Мурлыки (житель 0) в биоме: [предмет, сколько], приветствие и
## своя награда "r" (иначе — обычная): за фонари — не фонари (ревизия баланса, § 7).
const BIOME_FIRST: Dictionary = {
	"snow": {"q": [IDs.I.LOG, 15], "hello": SNOW_HELLO},
	"mushroom": {"q": [IDs.I.MUSHROOM, 10], "hello": MUSH_HELLO},
	"city": {"q": [IDs.I.PIE, 3], "hello": CITY_HELLO, "r": [IDs.I.LAMP, 6]},
	"mountains": {"q": [IDs.I.IRON_ORE, 12], "hello": MOUNT_HELLO, "r": [IDs.I.CHEST, 3]},
	"hell": {"q": [IDs.I.OBSIDIAN, 4], "hello": HELL_HELLO, "r": [IDs.I.GLASS, 16]},
	"forest": {"q": [IDs.I.MUSHROOM, 8], "hello": FOREST_HELLO},
	"bones": {"q": [IDs.I.BONE, 6], "hello": BONES_HELLO, "r": [IDs.I.LAMP, 4], "thanks": BONES_THANKS},
}
const CITY_HELLO: String = "Мур, внучек! В Городе праздник — испеки вишнёвые пироги! Мука — из колосков, яйца — в гнёздах пыхтунов, вишни — на сакурах, печку топят углём."   # i18n: таблица
const MOUNT_HELLO: String = "Ох, внучек, в горах руды — хоть отбавляй! Кузне нужно железо."   # i18n: таблица
## Адский край (#1286, хотелка детей «принести обсидиан»): обсидиан — корка у лавы.
const HELL_HELLO: String = "Кхе-кхе, внучек! У лавы застывает обсидиан — чёрный, как ночь, и крепче стали. Принеси четыре — выложим очаг, что не прогорит!"   # i18n: таблица
const FOREST_HELLO: String = "Ох, внучек, в лесу грибная пора! Принеси боровиков — они прячутся под ёлками."   # i18n: таблица
const BONES_HELLO: String = "Ох, внучек, в обрывах кости древних зверей! Принеси шесть — сложим из них скелет на площади."   # i18n: таблица
## Спасибо за первое задание в Костяном краю — и подсказка, где искать мурозавра (#1263, этап 2).
const BONES_THANKS: String = "Ну и кости! А самый большой скелет — мурозавра, древнего кота-великана, — спит в пещере под уступами. Ищи, где из земли торчат огромные рёбра!"   # i18n: таблица
## Своё приветствие жителя (не Бабушки) при первом задании в краю: край → {номер жителя: слова}.
## Горы (#1297, хотелка детей «добыть кристаллы на вершине»): у Уголька-разведчика первое задание —
## кристаллы, а в Горах они растут друзами на вершинах (World.peak_cells).
const BIOME_HELLO: Dictionary = {
	"mountains": {2: MOUNT_SCOUT_HELLO},   # 2 — Уголёк-разведчик (SCOUT)
}
const MOUNT_SCOUT_HELLO: String = "Мур! На самых высоких вершинах растут кристаллы глитча — ночью они светятся. Залезешь за ними?"   # i18n: таблица
## Своё задание жителя (не Бабушки) первым на круге в краю: край → {житель: {"q": [предмет,
## сколько], "hello", "thanks", "garden" — что сажать за него (Game.plant_garden)}}.
## Грибной лес (#1300, хотелка детей «вырастить грибной сад»): Мятка-садовница просит споры, и у
## её дома прорастают гигантские грибы. На каждом новом круге сад прирастает, пока есть место.
const BIOME_QUESTS: Dictionary = {
	"mushroom": {3: {"q": [IDs.I.SPORE, 6], "hello": MUSH_GARDEN_HELLO, "thanks": MUSH_GARDEN_THANKS,
			"garden": "mushroom"}},   # 3 — Мятка-садовница (GARDENER)
}
const MUSH_GARDEN_HELLO: String = "Мур-мяу! Давай вырастим грибной сад у моего дома! Споры падают, когда рубишь гигантский гриб."   # i18n: таблица
const MUSH_GARDEN_THANKS: String = "Ура, споры! Сажаю их рядом с домом — скоро тут вырастет грибной сад."   # i18n: таблица
## Одёжка жителей в биоме (индекс аксессуара котика): шарфики в снегу, шляпки в грибах.
const BIOME_ACC: Dictionary = {"snow": 0, "mushroom": 4}

## Звёздочка-звездочёт (номер в NPCS): телескоп, задание «кодовый замок» (Game.lock_quest).
const STARGAZER: int = 4
## Зелёнчик (номер в NPCS): прилетел со звезды и ждёт сигнала Радужного ядра.
const GREENIE: int = 5
## Пушок-сосед — не житель Мурграда: дремлет на крыльце домика у Большого дерева (ADR-012, этап
## Д3б, YardNeighbour). Номер — вне списка жителей (в команде InvOp.TALK — байт), его задание
## не входит в Game.village: оно одно на мир (Game.neighbour_state). Имя и вид — как у жителей.
const NEIGHBOUR: int = 200
const NEIGHBOUR_NPC: Dictionary = {"name": "Пушок-сосед", "look": [11, 4, 0, 3], "role": "сосед"}   # i18n: таблица
## Жители, которые играют в кампании «Первый рейс» (FirstFlight.look_of, flight_markers):
## Бабушка и Рыжик встречают героя у станций, Мятка стережёт линзу, а Уголёк улетел в Снег.
const ELDER: int = 0
const SMITH: int = 1
const SCOUT: int = 2
const GARDENER: int = 3

## Сигнал ушёл (Game.signal_sent): что говорит каждый житель, по разу за игру (Game._cheer_talk).
## Номер — как в NPCS; реплика — до 140 знаков. Кто стучит снизу и ответит ли, здесь не говорим:
## это дело писем и переклички (ADR-039).
# i18n: таблица
# TRANSLATORS: житель деревни радуется сигналу, который игрок послал к звёздам через Радужное ядро
const AFTER_SIGNAL: Array[String] = [
	"Этот сигнал, внучек, я записала в книгу легенд — рядом с первой лежанкой под звёздами.",
	"Клац! Такой радуги и в горне не раздуть! Вся деревня выбежала смотреть — даже молоко убежало.",
	"Тс-с! Когда ударил радужный свет, двойник с красными глазами перестал дразниться и замурлыкал. Сам слышал!",
	"Мяу! Как вспыхнула радуга, мои цветы раскрылись все разом — даже те, что ещё спали.",
	"Мур! Шесть цветов сразу — и прямо к звёздам! Смотрю в телескоп, а они подмигивают.",
	"Бип-мяу! Сигнал ушёл к моей звезде! Теперь думаю, что сказать ей в следующий раз.",
]
## Приветствие Зелёнчика в краю, куда прилетели после сигнала: просить о нём уже не нужно.
const GREENIE_SENT_HELLO: String = "Бип-мяу! Я прилетел со звезды. Сигнал домой уже ушёл — спасибо тебе!"   # i18n: таблица

## Что хозяин говорит котику, который залез на крышу его дома (ADR-026): облачком над
## хозяином, видит его только сам игрок. Номер жителя → реплики по кругу; переводит Tr.s.
## У норы Уголька крыши нет.
# i18n: таблица
const ROOF_LINES: Dictionary = {
	0: ["Ох, внучек, осторожнее там, на крыше!", "Слезай к чаю, верхолаз! Только черепицу не урони."],
	1: ["Эй, на крыше! Трубу мне не погни!", "Крыша крепкая: гвозди ковал сам."],
	3: ["С крыши мой сад как на ладони, правда?", "Мяу! Только цветы под окном не помни."],
	4: ["Мур! С крыши звёзды ближе.", "Телескоп лапами не трогай — собьёшь наводку!"],
	5: ["Бип! Купол скользкий — я проверял.", "Бип-мяу! Оттуда видно мою звезду?"],
}

## Что житель говорит, увидев мышку: герой выпил мышиное зелье (ADR-029), а жители — котики.
## Облачком над жителем; видит его только сам игрок. Реплики идут по кругу; переводит Tr.s.
# i18n: таблица
const MOUSE_SEEN: Array = ["Ой, мышка!", "Мышь! Лови её!", "Мяу?! Кто это тут бегает?"]
## Житель догнал мышку — и узнал котика по бубенчику.
# i18n: таблица
const MOUSE_CAUGHT: Array = ["Попалась! Ой… да это же ты!", "Хвать! Постой, а бубенчик-то котика!"]

## Котята жителей (ADR-027): номер жителя → имя малыша; тёзок у них нет (ADR-039, правило 10). Иногда малыш забирается на крышу
## своего дома и боится слезть (Kitten). Малыши есть у тех, на чей дом залезают с земли — сам
## или по приставной лестнице (обсерватория Звёздочки, капсула Зелёнчика; #1010). У норы
## Уголька крыши нет.
# i18n: таблица
const KITTENS: Dictionary = {0: "Вареник", 1: "Шурупчик", 3: "Лютик", 4: "Пылинка", 5: "Бипик"}
## Как зовут хозяина в строках о малыше — коротко, без ремесла: «Рыжик ждёт внизу».
# i18n: таблица
const KITTEN_OWNERS: Dictionary = {0: "Бабушка Мурлыка", 1: "Рыжик", 3: "Мятка", 4: "Звёздочка", 5: "Зелёнчик"}
## Хозяин просит снять малыша с крыши — облачком, когда герой рядом.
# i18n: таблица
const KITTEN_HELP: Dictionary = {
	0: "Ох, внучек! Вареник залез на крышу и боится слезть. Сними его, а?",
	1: "Клац! Шурупчик опять на крыше — и ни туда ни сюда. Снимешь его?",
	3: "Мяу! Лютик полез за бабочкой и сидит на крыше. Помоги ему слезть!",
	4: "Мур! Пылинка залезла на обсерваторию к звёздам и боится слезть. У стены лестница — снимешь её?",
	5: "Бип-мяу! Бипик на крыше капсулы и боится слезть! По лестнице у стены можно подняться.",
}
## Хозяин благодарит за малыша.
# i18n: таблица
const KITTEN_THANKS: Dictionary = {
	0: "Вареник дома! Спасибо, внучек, ты настоящий верхолаз.",
	1: "Вот он, Шурупчик! Спасибо. Крепкие у тебя лапы!",
	3: "Лютик! Спасибо тебе. Больше за бабочками — ни-ни.",
	4: "Пылинка дома! Мур-спасибо: звёзды тобой гордятся.",
	5: "Бип-бип! Бипик дома! Спасибо, друг!",
}

## Каждый новый круг заданий просит больше: + STEP за круг, не больше MAX_NEED.
const STEP: float = 0.5
const MAX_NEED: int = 60


## Сколько жителей.
static func count() -> int:
	return NPCS.size()


static func npc(i: int) -> Dictionary:
	if i == NEIGHBOUR:
		return NEIGHBOUR_NPC
	var base: Dictionary = NPCS[clampi(i, 0, NPCS.size() - 1)]
	if overrides.is_empty() or not overrides.has(i):
		return base
	# Свой мир сервера (WorldPack): имя, роль, реплики, задания, награды и вид — из файла.
	var d: Dictionary = base.duplicate()
	for k in overrides[i].keys():
		if k != "i":
			d[k] = overrides[i][k]
	return d


## Жители своего мира сервера (WorldPack): номер → поля поверх NPCS.
static var overrides: Dictionary = {}


static func npc_name(i: int) -> String:
	return String(npc(i)["name"])


## Имя жителя на языке игрока: «Рыжик-кузнец» — «Ginger the Blacksmith». Имя жителя своего мира
## (WorldPack) у наших миров тоже лежит в каталоге («Брат Уголёк» — «Brother Sooty»); имя из
## чужого файла мира, которого в каталоге нет, остаётся как есть.
static func shown_name(i: int) -> String:
	return Tr.shown(name_word(i))


## То же словом для Tr.pack: имя переведёт тот, кто прочтёт; слово, которого в каталоге нет, — как есть.
static func name_word(i: int) -> String:
	return Tr.word(npc_name(i))


## Уведомление о разговоре «Имя: реплика» — Tr.pack. Реплика бывает ключом (Звездочёт) или
## Tr.pack (Village.talk): Tr.part, иначе ключ в подстановке остался бы непереведённым.
static func note_pack(i: int, line: String) -> String:
	return Tr.pack("%s: %s", [name_word(i), Tr.part(line)])


## Вид жителя для Avatar (u16 Profile.Look).
static func npc_look(i: int) -> int:
	var l: Array = npc(i)["look"]
	var own: bool = overrides.has(i) and (overrides[i] as Dictionary).has("look")
	var acc: int = int(l[2]) if own else int(BIOME_ACC.get(biome, l[2]))   # снег — шарфики, грибы — шляпки
	return Profile.Look.pack(PackedInt32Array([int(l[0]), int(l[1]), acc, int(l[3])]))


## Задание жителя i на уровне lvl: {item, need}.
static func quest(i: int, lvl: int) -> Dictionary:
	var qs: Array = npc(i)["quests"]
	var q: Array = qs[posmod(lvl, qs.size())]
	var own_q: bool = overrides.has(i) and (overrides[i] as Dictionary).has("quests")
	if BIOME_FIRST.has(biome) and i == 0 and posmod(lvl, qs.size()) == 0 and not own_q:
		q = BIOME_FIRST[biome]["q"]   # дрова к печке, грибы на суп
	var own: Dictionary = biome_quest(i)
	if not own.is_empty() and posmod(lvl, qs.size()) == 0 and not own_q:
		q = own["q"]   # споры на грибной сад (Грибной лес)
	var lap: int = lvl / qs.size()
	var need: int = mini(MAX_NEED, int(ceil(float(q[1]) * (1.0 + STEP * float(lap)))))
	# Вишни и яблоки в снегу и грибах не растут — просят местный плод (Biomes.local_item).
	return {"item": Biomes.local_item(biome, int(q[0])), "need": need}


## Награда за задание уровня lvl: {item, count}.
static func reward(i: int, lvl: int) -> Dictionary:
	var rs: Array = npc(i)["rewards"]
	var r: Array = rs[posmod(lvl, rs.size())]
	var own_r: bool = overrides.has(i) and (overrides[i] as Dictionary).has("rewards")
	if i == 0 and posmod(lvl, rs.size()) == 0 and not own_r and BIOME_FIRST.has(biome) \
			and (BIOME_FIRST[biome] as Dictionary).has("r"):
		r = BIOME_FIRST[biome]["r"]   # праздник в Городе — фонари, в горах — сундуки под руду
	return {"item": int(r[0]), "count": int(r[1])}


## Спасибо жителя i за задание уровня lvl: своё у Бабушки за первое задание края, где оно есть
## (BIOME_FIRST "thanks": в Костяном краю — подсказка, где искать мурозавра), иначе — обычное.
static func thanks_of(i: int, lvl: int) -> String:
	var qs: Array = npc(i)["quests"]
	var own_q: bool = overrides.has(i) and (overrides[i] as Dictionary).has("quests")
	if i == 0 and posmod(lvl, qs.size()) == 0 and not own_q and BIOME_FIRST.has(biome) \
			and (BIOME_FIRST[biome] as Dictionary).has("thanks"):
		return String(BIOME_FIRST[biome]["thanks"])
	var own: Dictionary = biome_quest(i)
	if not own.is_empty() and posmod(lvl, qs.size()) == 0 and not own_q and own.has("thanks"):
		return String(own["thanks"])
	return String(npc(i)["thanks"])


## Своё задание жителя i в краю (BIOME_QUESTS) или {} — нет такого. В своём мире сервера, где у
## жителя свои задания, — нет.
static func biome_quest(i: int) -> Dictionary:
	if not BIOME_QUESTS.has(biome) or not (BIOME_QUESTS[biome] as Dictionary).has(i):
		return {}
	if overrides.has(i) and (overrides[i] as Dictionary).has("quests"):
		return {}
	return BIOME_QUESTS[biome][i]


## Что сажать за задание жителя i уровня lvl: вид растения («mushroom» — грибной сад) или "".
static func garden_of(i: int, lvl: int) -> String:
	var own: Dictionary = biome_quest(i)
	if own.is_empty() or posmod(lvl, (npc(i)["quests"] as Array).size()) != 0:
		return ""
	return String(own.get("garden", ""))


## Подарок сверх награды за задание уровня lvl: [предмет, число] или []. Мятка-садовница за
## первое задание дарит росток света (docs/light-flower.md, ADR-018 § 4, этап Ц2а): до подарка
## о ростке узнавали только из списка рецептов. Один раз на мир — уровень задания назад не
## идёт. В своём мире сервера, где у садовницы свои задания, подарка нет.
static func gift(i: int, lvl: int) -> Array:
	if i != GARDENER or lvl != 0:
		return []
	if overrides.has(i) and (overrides[i] as Dictionary).has("quests"):
		return []
	return [IDs.I.LIGHT_BUD, 1]


## Что герой слышит вместе с подарком item ("" — про такой подарок сказать нечего).
static func gift_line(item: int) -> String:
	if item == IDs.I.LIGHT_BUD:
		# Ключ: его хост говорит герою (p.tell) — переводит тот, кто прочтёт.
		return "Мятка дарит росток света! Посади его и посвети лучом: какого цвета луч — такого будет цветок."   # i18n: таблица
	return ""


## Новое состояние деревни: у каждого жителя уровень 0, принесено 0.
static func fresh_state() -> Array:
	var out: Array = []
	for i in NPCS.size():
		out.append([0, 0])
	return out


## Состояние из файла или сети: битое и чужое — свежее, длина — по жителям.
static func clean_state(v) -> Array:
	var out: Array = fresh_state()
	if not (v is Array):
		return out
	for i in mini((v as Array).size(), out.size()):
		var e = v[i]
		if e is Array and (e as Array).size() >= 2:
			out[i] = [maxi(0, int(e[0])), maxi(0, int(e[1]))]
	return out


## Строка задания: «Принеси: Камень × 12».
static func ask_line(i: int, lvl: int, got: int) -> String:
	return Tr.shown(ask_pack(i, lvl, got))


## То же для Tr.pack: реплику жителя хост шлёт и герою клиента.
static func ask_pack(i: int, lvl: int, got: int) -> String:
	var q: Dictionary = quest(i, lvl)
	var left: int = maxi(0, int(q["need"]) - got)
	var item: String = Tr.word(DB.item_name(int(q["item"])))
	if got > 0:
		return Tr.pack("Принеси ещё: %s × %d (из %d)", [item, left, int(q["need"])])
	return Tr.pack("Принеси: %s × %d", [item, int(q["need"])])


## Приветствие жителя i, пока он не дал первого задания. Сигнал ушёл — Зелёнчик его уже не просит
## (в своём мире сервера, где у него свои слова, — слова автора мира).
static func hello_of(i: int, signal_sent: bool) -> String:
	if signal_sent and i == GREENIE and not (overrides.has(i) and (overrides[i] as Dictionary).has("hello")):
		return GREENIE_SENT_HELLO
	return String(npc(i)["hello"])


## Разговор с жителем i: забрать из инвентаря inv нужное (сколько есть), при
## выполненном задании выдать награду и открыть следующее. Меняет state.
## Возвращает {"say": что сказал житель — Tr.pack (переведёт тот, кто прочтёт: Tr.shown),
## "done": задание выполнено, "gave": сколько принято, "reward": [предмет, число] или [],
## "gift": подарок сверх награды (gift) или []}. signal_sent — сигнал ядра уже ушёл (Game).
static func talk(state: Array, i: int, inv: Inventory, signal_sent: bool = false) -> Dictionary:
	var e: Array = state[i]
	var lvl: int = int(e[0])
	var got: int = int(e[1])
	var q: Dictionary = quest(i, lvl)
	var item: int = int(q["item"])
	var left: int = int(q["need"]) - got
	var have: int = inv.count_of(item) if inv != null else 0
	if have <= 0:
		# Реплику хост собирает словами (Tr.pack): герою клиента её переведёт он сам. Реплика
		# жителя своего мира — текст автора: слово, которого нет в каталоге, остаётся как есть.
		var hello: String = Tr.word(hello_of(i, signal_sent)) if lvl == 0 and got == 0 else Tr.word("Мяу!")
		if lvl >= 1 and got == 0:
			# Знакомы — житель напоминает, чему учит за рыбки (Skills, пауза → «Навыки котика»).
			var n_sk: int = Skills.taught_count(i)
			if n_sk > 0:
				# TRANSLATORS: %s — «навыку» или «навыкам», потом название навыка (или двух) в кавычках
				hello = Tr.pack("Мяу! А ещё я учу %s «%s» — загляни в «Навыки котика».", [
						Tr.word("навыкам") if n_sk > 1 else Tr.word("навыку"), Skills.taught_word(i)])
		if BIOME_FIRST.has(biome) and i == 0 and lvl == 0 and got == 0 \
				and not (overrides.has(i) and (overrides[i] as Dictionary).has("hello")):
			hello = Tr.word(String(BIOME_FIRST[biome]["hello"]))
		# Своё приветствие жителя в краю (BIOME_HELLO): в Горах разведчик зовёт за кристаллами на вершины.
		if BIOME_HELLO.has(biome) and (BIOME_HELLO[biome] as Dictionary).has(i) and lvl == 0 and got == 0 \
				and not (overrides.has(i) and (overrides[i] as Dictionary).has("hello")):
			hello = Tr.word(String(BIOME_HELLO[biome][i]))
		# Своё задание жителя в краю (BIOME_QUESTS): в Грибном лесу садовница зовёт сажать грибной сад.
		if lvl == 0 and got == 0 and biome_quest(i).has("hello") \
				and not (overrides.has(i) and (overrides[i] as Dictionary).has("hello")):
			hello = Tr.word(String(biome_quest(i)["hello"]))
		return {"say": Tr.pack("%s %s", [hello, ask_pack(i, lvl, got)]), "done": false, "gave": 0, "reward": [], "gift": []}
	var give: int = mini(have, left)
	inv.remove_id(item, give)
	got += give
	if got < int(q["need"]):
		state[i] = [lvl, got]
		return {"say": Tr.pack("Спасибо! %s", [ask_pack(i, lvl, got)]), "done": false, "gave": give, "reward": [], "gift": []}
	var r: Dictionary = reward(i, lvl)
	state[i] = [lvl + 1, 0]
	# TRANSLATORS: спасибо жителя, награда («Фонарь × 4») и следующее задание («Принеси: …»)
	return {"say": Tr.pack("%s %s × %d. Новое задание — %s", [Tr.word(thanks_of(i, lvl)), Tr.word(DB.item_name(int(r["item"]))),
			int(r["count"]), ask_pack(i, lvl + 1, 0)]),
			"done": true, "gave": give, "reward": [int(r["item"]), int(r["count"])], "gift": gift(i, lvl)}


## Есть ли в инвентаре хоть что-то из того, о чём житель i просит сейчас.
static func brings(state: Array, i: int, inv: Inventory) -> bool:
	return inv != null and i >= 0 and i < state.size() and inv.count_of(int(quest(i, int(state[i][0]))["item"])) > 0


## Метка над жителем для этого инвентаря: "!" — есть задание, "?" — хватит, чтобы сдать
## (как в больших онлайн-играх), "..." — часть уже принесли.
static func marker(state: Array, i: int, inv: Inventory) -> String:
	if i < 0 or i >= state.size():
		return ""
	var lvl: int = int(state[i][0])
	var got: int = int(state[i][1])
	var q: Dictionary = quest(i, lvl)
	if inv != null and inv.count_of(int(q["item"])) >= int(q["need"]) - got:
		return "?"
	return "..." if got > 0 else "!"
