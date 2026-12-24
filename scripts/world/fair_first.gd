extends RefCounted
## «В счёт идёт первый раз» (ADR-034, «Ярмарка — правило мира»). Одиночная игра хранит несколько
## прошлых рассветов (SaveHistory), и проигранный раунд можно было загрузить и сыграть заново. Рыбки от
## этого закрыты отметкой в профиле (Profile.credit_fish), очки ярмарки — нет.
##
## Теперь профиль помнит, чем закрылась каждая смена этого мира: очки и бонус двора игрока, Снежка и
## Ириски. Смена с тем же номером, сыгранная после загрузки ещё раз, закрывается теми же очками. Загружать
## можно сколько угодно, ни рыбок, ни вещей это не отнимает; смена, которую ещё не доиграли до рассвета
## (вылет, гибель, выключили телефон), в память не попала и считается как обычно.
##
## На сервере и в игре по сети памяти нет: там мир хранит хост. Нет её и у карты из мастерской: каждая
## игра на ней начинается с первого дня под тем же ключом.

const SECTION: String = "fair"
const KEY: String = "first"
## Ключи миров от давнего к последнему. Порядок самого словаря для этого не годится: ConfigFile пишет
## его ключи по алфавиту, и забывался бы не тот мир.
const RECENT: String = "recent"
## Дворы записи по порядку: свой, Снежок, Ириска. На двор — два числа: очки и бонус (last_focus).
const YARDS: int = 3
## Двор ту смену не закрыл.
const NONE: int = -1
## Больше за смену не бывает; число крупнее в профиле — мусор.
const SCORE_MAX: int = 99
## Сколько последних смен мира и сколько миров помнит профиль.
const DAYS_MAX: int = 40
const WORLDS_MAX: int = 8

## Сценарии играют смены подряд и сами перематывают день: память — только кто попросил.
static var in_scenario: bool = false


static func on() -> bool:
	return not Net.is_online() and not Game.creative and not Game.handmade and not Game.on_paper \
			and not Game.in_mission() and (not Game.scenario_mode or in_scenario)


## Один мир — один ключ, как у рыбок (Game._cash_prefix): копия файла мира делит память с оригиналом.
static func world_key() -> String:
	return "%s_%d_%s" % [Game.fish_run, World.world_seed, World.biome]


## Чем закрылась смена на рассвете day: шесть чисел или пусто — её ещё не доигрывали.
static func recall(day: int, path: String = "") -> Array:
	if not on():
		return []
	var days: Variant = _worlds(_file(path)).get(world_key())
	var row: Variant = days.get(day) if days is Dictionary else null
	return row.duplicate() if _valid(row) else []


## Записать смену. Уже записанная не меняется: в счёт идёт первый раз.
static func keep(day: int, row: Array, path: String = "") -> void:
	if not on() or not _valid(row) or not recall(day, path).is_empty():
		return
	if path == "":
		path = Profile.default_path()
	var cfg: ConfigFile = _file(path)
	var worlds: Dictionary = _worlds(cfg)
	var key: String = world_key()
	var days: Dictionary = {}
	if worlds.get(key) is Dictionary:
		for old in worlds[key]:
			if old is int and _valid(worlds[key][old]):
				days[old] = worlds[key][old]
	days[day] = row.duplicate()
	var order: Array = days.keys()
	order.sort()
	for old in order.slice(0, maxi(0, order.size() - DAYS_MAX)):
		days.erase(old)
	worlds[key] = days
	# Мир, в который играют, — последним: забываем те, куда давно не заходили. Мира нет в списке
	# (файл правили руками) — он и есть самый давний.
	var listed: Variant = cfg.get_value(SECTION, RECENT, [])
	var recent: Array = []
	if listed is Array:
		for world in listed:
			if worlds.has(world) and world != key and not recent.has(world):
				recent.append(world)
	recent.append(key)
	recent = recent.slice(maxi(0, recent.size() - WORLDS_MAX))
	for world in worlds.keys():
		if not recent.has(world):
			worlds.erase(world)
	cfg.set_value(SECTION, KEY, worlds)
	cfg.set_value(SECTION, RECENT, recent)
	Profile.store(cfg, path)


static func _file(path: String) -> ConfigFile:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, path if path != "" else Profile.default_path())
	return cfg


static func _worlds(cfg: ConfigFile) -> Dictionary:
	var raw: Variant = cfg.get_value(SECTION, KEY, {})
	return raw if raw is Dictionary else {}


static func _valid(row: Variant) -> bool:
	if not row is Array or row.size() != YARDS * 2:
		return false
	for i in YARDS:
		var score: Variant = row[i * 2]
		var focus: Variant = row[i * 2 + 1]
		if not score is int or score < NONE or score > SCORE_MAX or not focus is int or focus < 0 or focus > 3:
			return false
	return int(row[0]) != NONE
