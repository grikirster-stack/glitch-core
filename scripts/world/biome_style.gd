class_name BiomeStyle
extends RefCounted
## Как выглядят котики и враги в каждом биоме (хотелка детей, ноябрь 2026: «если там
## холодно, коты в шапках-ушанках и варежках, если дюна — в респираторах; червь в
## каждом биоме свой, и все враги выглядят по-своему»).
##
## Только данные и выбор по биому — рисуют сами: Avatar (одёжка котиков), NinjaCat
## и Shuriken (клан и звёздочка), GiantWorm (червь), Bird (ночная птица), Phantom
## (тени ядра перенимают кусочек своего края). Сети нечего передавать: все игроки
## одного мира в одном биоме (World.biome), каждый рисует сам.
##
## Биомы будущего (Город, Горы, Адский край, Дюны) уже одеты: когда их мир появится,
## котики и враги в нём сразу будут свои.

## Дюны — биома ещё нет в цепочке котолёта (Biomes.ORDER), одёжка и враги придуманы.
const DESERT: String = "desert"

## Одёжка котиков биома: герой и товарищи, жители Мурграда, Большой Мур, двойник.
##   hat   — "ushanka" ушанка, "miner" каска с фонариком, "fire" огнеупорный шлем,
##           "mushroom" грибная шляпка, "cap" кепка горожанина, "fir" колпачок-ёлочка,
##           "" — своя одёжка героя;
##   paws  — "mittens" варежки;
##   feet  — "valenki" валенки;
##   face  — "respirator" респиратор;
##   eyes  — "goggles" очки от песка на лбу;
##   why   — зачем (уведомление при прилёте). Строка — ключ: переводит Game.notify.
# i18n: таблица
# TRANSLATORS: зачем котики края так одеты — уведомление при посадке котолёта
const OUTFITS: Dictionary = {
	"snow": {"hat": "ushanka", "paws": "mittens", "feet": "valenki",
		"why": "В Снегу холодно — котики в ушанках, варежках и валенках!"},
	"mushroom": {"hat": "mushroom",
		"why": "В Грибном лесу все носят грибные шляпки — от спор."},
	"city": {"hat": "cap",
		"why": "В Городе котиков все ходят в кепках — так заведено у горожан."},
	"mountains": {"hat": "miner", "paws": "mittens",
		"why": "В Горах тёмные пещеры — у котиков каски с фонариком."},
	"hell": {"hat": "fire", "face": "respirator",
		"why": "В Адском краю жарко и дымно — огнеупорный шлем и респиратор!"},
	"forest": {"hat": "fir",
		"why": "В Ёлочном лесу котики в колпачках-ёлочках — среди елей их и не заметишь!"},
	# Костяной край (#1263) одет, как задуманные Дюны: ветер с уступов несёт песок.
	"bones": {"face": "respirator", "eyes": "goggles",
		"why": "В Костяном краю ветер несёт песок — котики в респираторах и очках, как настоящие раскопщики."},
	DESERT: {"face": "respirator", "eyes": "goggles",
		"why": "В Дюнах песок летит в нос — котики в респираторах и очках."},
}

## Клан котиков-ниндзя: окрас (Avatar.CAT_COATS), повязка, звёздочка, одёжка.
##   star — "star" стальная, "snowflake" снежинка, "spore" спора, "rock" камешек,
##          "fire" огонёк, "sand" песчаная, "cone" шишка (Shuriken рисует).
##   roofs — клан знает уступы домов: стоит на карнизах и скатах и лезет за героем на крышу
##          (CatMob.ledge_walker, ADR-026, § 9). Это клан Крыш Города котиков.
##   clan — имя клана после слова «клана» (родительный падеж) — ключ: переводит строка, где он стоит.
# i18n: таблица
# TRANSLATORS: имя клана котиков-ниндзя, стоит в строке «Пришли котики-ниндзя клана %s»: «Тени» — «Shadow» (the Shadow clan)
const NINJA: Dictionary = {
	"meadow": {"clan": "Тени", "coat": 3, "band": Color("#D8283A"), "star": "star"},
	"snow": {"clan": "Метели", "coat": 5, "band": Color("#4A90E8"), "star": "snowflake",
		"outfit": {"paws": "mittens"}},
	"mushroom": {"clan": "Спор", "coat": 9, "band": Color("#5CC870"), "star": "spore"},
	"city": {"clan": "Крыш", "coat": 11, "band": Color("#E0C040"), "star": "star", "roofs": true},
	"mountains": {"clan": "Скал", "coat": 4, "band": Color("#6E9A3A"), "star": "rock"},
	"hell": {"clan": "Пепла", "coat": 3, "band": Color("#FF8A2A"), "star": "fire",
		"outfit": {"face": "respirator"}},
	"forest": {"clan": "Хвои", "coat": 7, "band": Color("#2F744C"), "star": "cone"},
	# Костяной край (#1263): клан Ветра — ветер с уступов несёт песок; ржавая повязка.
	"bones": {"clan": "Ветра", "coat": 14, "band": Color("#C0502E"), "star": "sand",
		"outfit": {"face": "respirator"}},
	DESERT: {"clan": "Барханов", "coat": 14, "band": Color("#2FA39A"), "star": "sand",
		"outfit": {"face": "respirator"}},
}

## Большой червь биома: имя, тело, тёмное колечко, брюшко, светящиеся пятнышки,
## украшение колечек (deco), что он грызёт сверх мягкой породы (digs — тайлы), плавает
## ли в лаве (lava) и что дрожит, когда он рядом (tip — уведомление); treat — любимое
## лакомство: при приручении даёт сразу два сердечка (docs/worms.md).
##   deco — "" нет, "icicles" сосульки, "caps" грибочки, "plates" каменные пластины,
##          "embers" тлеющие трещинки, "bolts" заклёпки, "sand" песчаный гребень,
##          "moss" мох и корешки.
# i18n: таблица
# TRANSLATORS: имя дикого червя края и его подсказка, когда он рядом: «Ледяной червь» — «Ice worm»
const WORMS: Dictionary = {
	"meadow": {"name": "Большой червь", "treat": IDs.I.APPLE, "body": Color("#C9779E"), "dark": Color("#8E4A72"),
		"belly": Color("#E8A7C2"), "spot": Color("#7FE6D2"), "deco": "",
		"tip": "Земля дрожит… рядом Большой червь! Он слепой и идёт на шум — копай тише, свети фонарём; каменную стену он не прогрызёт. После трёх ударов огрызается — отскочи!"},
	"snow": {"name": "Ледяной червь", "treat": IDs.I.CHERRY, "body": Color("#BFDDF2"), "dark": Color("#7EA6CC"),
		"belly": Color("#F2FAFF"), "spot": Color("#8CF0FF"), "deco": "icicles", "digs": [IDs.T.ICE],
		"tip": "Лёд трещит… рядом Ледяной червь! Грызёт лёд и снег, идёт на шум; камень и свет фонаря его останавливают."},
	"mushroom": {"name": "Грибной червь", "treat": IDs.I.MUSHROOM, "body": Color("#9A72D0"), "dark": Color("#6A4AA8"),
		"belly": Color("#CDB6E6"), "spot": Color("#B5FF6A"), "deco": "caps",
		"tip": "Грибница шевелится… рядом Грибной червь! Слепой, идёт на шум, боится света; камень не прогрызёт."},
	"city": {"name": "Трубный червь", "treat": IDs.I.PIE, "body": Color("#A08C78"), "dark": Color("#6A5A4C"),
		"belly": Color("#CDBFA8"), "spot": Color("#FFE27A"), "deco": "bolts",
		"tip": "Трубы гудят… рядом Трубный червь! Слепой, идёт на шум, боится света; камень не прогрызёт."},
	"mountains": {"name": "Каменный червь", "treat": IDs.I.COCONUT, "body": Color("#8E929C"), "dark": Color("#5C6068"),
		"belly": Color("#B8BCC4"), "spot": Color("#7FE6D2"), "deco": "plates", "digs": [IDs.T.STONE, IDs.T.SANDSTONE],
		"tip": "Скалы гудят… рядом Каменный червь! Грызёт даже камень — спасают стальная стена, руда и свет фонаря."},
	# Костяной край (#1263): червь цвета слоновой кости, колечки в пластинах-позвонках.
	"bones": {"name": "Костяной червь", "treat": IDs.I.BONE, "body": Color("#E2D2AE"), "dark": Color("#A8906A"),
		"belly": Color("#F4EAD2"), "spot": Color("#F2B84A"), "deco": "plates", "digs": [IDs.T.SANDSTONE],
		"tip": "Кости стучат… рядом Костяной червь! Грызёт песчаник, идёт на шум; свет фонаря его отпугивает."},
	"forest": {"name": "Корневой червь", "treat": IDs.I.MUSHROOM, "body": Color("#9A7650"), "dark": Color("#6A4E34"),
		"belly": Color("#C8A880"), "spot": Color("#86B65A"), "deco": "moss",
		"tip": "Корни шевелятся… рядом Корневой червь! Слепой, идёт на шум, боится света; камень не прогрызёт."},
	"hell": {"name": "Огненный червь", "treat": IDs.I.COAL, "body": Color("#C4482E"), "dark": Color("#7A2418"),
		"belly": Color("#FF9A5C"), "spot": Color("#FFE27A"), "deco": "embers", "lava": true,
		"tip": "Лава булькает… рядом Огненный червь! Плавает в лаве, идёт на шум, боится света; камень не прогрызёт."},
	DESERT: {"name": "Песчаный червь", "treat": IDs.I.COCONUT, "body": Color("#D4B07A"), "dark": Color("#A07A48"),
		"belly": Color("#F0DCB0"), "spot": Color("#F2B84A"), "deco": "sand", "digs": [IDs.T.SANDSTONE],
		"tip": "Песок шуршит… рядом Песчаный червь! Ныряет в песок и песчаник, идёт на шум; свет фонаря его отпугивает."},
}

## Ночная птица биома: тельце, контур, кончики крыльев, глаз, клюв; kind — подпись;
## tufts — ушки-пёрышки (сова), horns — рожки-перья (огнептица).
# i18n: нет — подпись kind для того, кто читает код: на экран она не выходит
const BIRDS: Dictionary = {
	"meadow": {"kind": "ночная птица", "body": Color(0.86, 0.84, 0.96), "edge": Color(0.20, 0.16, 0.30),
		"tip": Color(0.55, 0.95, 0.92), "eye": Color(1.0, 0.85, 0.40), "beak": Color(1.0, 0.7, 0.3)},
	"snow": {"kind": "снежная сова", "body": Color("#FFFFFF"), "edge": Color("#4A5A70"),
		"tip": Color("#9AB8D8"), "eye": Color("#FFC83A"), "beak": Color("#3A3238"), "tufts": true},
	"mushroom": {"kind": "грибной мотылёк", "body": Color("#B48CFF"), "edge": Color("#3A2458"),
		"tip": Color("#7FE6D2"), "eye": Color("#B5FF6A"), "beak": Color("#E07AA8")},
	"city": {"kind": "голубь", "body": Color("#8A94A8"), "edge": Color("#2E3440"),
		"tip": Color("#5CC8B0"), "eye": Color("#FF8A5C"), "beak": Color("#E8C8B0")},
	"mountains": {"kind": "горный орёл", "body": Color("#6A5040"), "edge": Color("#241A14"),
		"tip": Color("#F4EEE6"), "eye": Color("#FFE27A"), "beak": Color("#E0C040")},
	"hell": {"kind": "огнептица", "body": Color("#FF7A2A"), "edge": Color("#5A1A10"),
		"tip": Color("#FFE27A"), "eye": Color("#FFFFFF"), "beak": Color("#FFE27A"), "horns": true},
	"bones": {"kind": "гриф", "body": Color("#9A7A5A"), "edge": Color("#2E2218"),
		"tip": Color("#E8D2B0"), "eye": Color("#F2B84A"), "beak": Color("#E8C8A0")},
	"forest": {"kind": "филин", "body": Color("#8A6A4A"), "edge": Color("#2A1E16"),
		"tip": Color("#D8B888"), "eye": Color("#FF9A2A"), "beak": Color("#3A2E28"), "tufts": true},
	DESERT: {"kind": "гриф", "body": Color("#9A7A5A"), "edge": Color("#2E2218"),
		"tip": Color("#E8D2B0"), "eye": Color("#F2B84A"), "beak": Color("#E8C8A0")},
}

## Тени ядра перенимают кусочек края, где бродят: шапочку на макушку и цвет спор.
##   hat — "" нет, "snow" снежная шапка, "mushroom" грибочек, "tophat" цилиндр,
##         "rock" камешек, "horns" рожки, "sand" песчаная чалма, "cone" шишка.
const PHANTOMS: Dictionary = {
	"meadow": {"hat": "", "spore": Color(0, 0, 0, 0)},   # прозрачный — свои споры (Phantom.BIO_TIP)
	"snow": {"hat": "snow", "spore": Color("#E6FAFF")},
	"mushroom": {"hat": "mushroom", "spore": Color("#B5FF6A")},
	"city": {"hat": "tophat", "spore": Color("#FFE27A")},
	"mountains": {"hat": "rock", "spore": Color("#B8C8D8")},
	"hell": {"hat": "horns", "spore": Color("#FF9A5C")},
	"forest": {"hat": "cone", "spore": Color("#86B65A")},
	"bones": {"hat": "sand", "spore": Color("#F2B84A")},
	DESERT: {"hat": "sand", "spore": Color("#F2B84A")},
}


## Цветочный куст края (Plant «bush»): tint — оттенок кроны (умножается на рисунок),
## petal и mid — лепестки и серединка цветка, deco — мелочь поверх:
##   "snow" снежные шапочки, "embers" тлеющие угольки, "box" клумба-ящик, "berries"
##   черника, "" — нет.
## Без записи — зелёный куст Мурграда с розовыми цветами.
const BUSHES: Dictionary = {
	"city": {"tint": Color("#E6F2D0"), "petal": Color("#FFD84A"), "mid": Color("#FF8A5C"), "deco": "box"},
	"mountains": {"tint": Color("#8FB8A8"), "petal": Color("#8FB0FF"), "mid": Color("#FFFFFF"), "deco": "snow"},
	"hell": {"tint": Color("#6E4A44"), "petal": Color("#FF8A2A"), "mid": Color("#FFE27A"), "deco": "embers"},
	# Ёлочный лес: тёмный черничник, белые лесные цветочки.
	"forest": {"tint": Color("#7FA488"), "petal": Color("#F4F2FF"), "mid": Color("#FFE27A"), "deco": "berries"},
	# Костяной край: куст пустыни (как креозотовый) — оливковая листва, мелкие жёлтые цветочки.
	"bones": {"tint": Color("#E0B858"), "petal": Color("#FFD84A"), "mid": Color("#E87A3A")},
}


## Куст края b ({} — как в Мурграде).
static func bush(b: String) -> Dictionary:
	return BUSHES.get(b, {})


## Одёжка котиков в биоме b ({} — своя одёжка, как в Мурграде).
static func outfit(b: String) -> Dictionary:
	return OUTFITS.get(b, {})


## Клан ниндзя биома b (нет своего — клан Тени).
static func ninja(b: String) -> Dictionary:
	return NINJA.get(b, NINJA["meadow"])


static func worm(b: String) -> Dictionary:
	return WORMS.get(b, WORMS["meadow"])


static func bird(b: String) -> Dictionary:
	return BIRDS.get(b, BIRDS["meadow"])


static func phantom(b: String) -> Dictionary:
	return PHANTOMS.get(b, PHANTOMS["meadow"])
