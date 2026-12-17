class_name BirdAlbum
extends RefCounted
## Птичий альбом (docs/adr/0025-bird-feather.md, § 9): в каких птиц котик уже превращался пером
## ночной птицы — по птице на край котолёта (Biomes.ORDER): ночная птица луга, снежная сова,
## грибной мотылёк, голубь, горный орёл, огнептица, филин и гриф. Альбом лежит в профиле игрока (раздел
## "birds"): он один на все миры, как рыбки и навыки. Страница — в карточке пера
## (JournalPanel.bird_album_lines). Наград, кроме салюта за полный альбом, нет.
##
## Профиль — файл: читаем его один раз на путь профиля и дальше держим в памяти.

const SECTION: String = "birds"
## Имена птиц для строк альбома — те же, что у птицы края (BiomeStyle.BIRDS, поле kind; сверяет
## сценарий bird_feather): отдельной таблицей, чтобы их знал перевод.
# i18n: таблица
const NAMES: Dictionary = {"meadow": "ночная птица", "snow": "снежная сова", "mushroom": "грибной мотылёк",
		"city": "голубь", "mountains": "горный орёл", "hell": "огнептица", "forest": "филин",
		"bones": "гриф"}
## Где искать птицу, которой в альбоме ещё нет.
# i18n: таблица
const WHERE: Dictionary = {"meadow": "ночная птица — на лугах Мурграда", "snow": "снежная сова — в Снегу",
		"mushroom": "грибной мотылёк — в Грибном лесу", "city": "голубь — в Городе котиков",
		"mountains": "горный орёл — в Горах", "hell": "огнептица — в Адском краю",
		"forest": "филин — в Ёлочном лесу", "bones": "гриф — в Костяном краю"}

## Что уже в альбоме: край → true. _path — для какого файла профиля это прочитано.
static var _known: Dictionary = {}
static var _path: String = ""


## Края по порядку страницы — края котолёта, у птиц которых есть имя в альбоме.
static func lands() -> Array:
	var out: Array = []
	for b in Biomes.ORDER:
		if NAMES.has(b) and BiomeStyle.BIRDS.has(b):
			out.append(b)
	return out


static func _load() -> void:
	var path: String = Profile.default_path()
	if path == _path:
		return
	_path = path
	_known = {}
	for b in lands():
		if Profile.read_flag(SECTION, String(b)):
			_known[String(b)] = true


## Превращался ли котик в птицу края biome.
static func has(biome: String) -> bool:
	_load()
	return _known.has(biome)


static func count() -> int:
	_load()
	var n: int = 0
	for b in lands():
		if _known.has(String(b)):
			n += 1
	return n


static func full() -> bool:
	return count() >= lands().size()


## Имя птицы края: «снежная сова».
static func bird_name(biome: String) -> String:
	return Tr.s(String(NAMES.get(biome, NAMES["meadow"])))


## Записать птицу края biome. Возвращает строку герою о новой птичке; "" — такая уже была
## или в этом краю птиц нет.
static func note(biome: String) -> String:
	if not lands().has(biome) or has(biome):
		return ""
	Profile.write_flag(SECTION, biome)
	_known[biome] = true
	return Tr.f("В птичьем альбоме новая птичка: {name}. Собрано {n} из {all}.",
			{"name": bird_name(biome), "n": count(), "all": lands().size()})


## Заголовок страницы: «ПТИЧИЙ АЛЬБОМ: 2 ИЗ 6».
static func title() -> String:
	return Tr.s("ПТИЧИЙ АЛЬБОМ: %d ИЗ %d") % [count(), lands().size()]


## Кого в альбоме ещё нет: [[край, «снежная сова — в Снегу»], …].
static func missing() -> Array:
	var out: Array = []
	for b in lands():
		if not has(String(b)):
			out.append([String(b), Tr.s(String(WHERE[String(b)]))])
	return out


## Забыть прочитанное: профиль сменили или стёрли (тесты).
static func forget() -> void:
	_path = ""
	_known = {}
