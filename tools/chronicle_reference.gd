extends "res://tools/load_reference.gd"
## Эталон ADR-037: страница «Мир» журнала. Сначала хроника: смена за сменой в мире что-то случается, а на
## рассвете записи сливаются. Часть историй начинается с файла сетевой игры. Потом карточка мира в каждом
## крае и дорога к скелету мурозавра: заметила ли игра котика, что сказала и запомнила ли его.
## В engine/target/chronicle.bin — файлы, события и строки страницы, а то же самое на Rust считает
## engine/examples/verify_chronicle.rs.
##
##     python3 -B tools/ci_tool.py res://tools/chronicle_reference.gd --quit-after 2

const CHRONICLE_OUTPUT := "res://engine/target/chronicle.bin"
const STORIES := 16
## Событий и рассветов в истории. На стольких из них записываем, что стало с хроникой.
const ACTS := 240
const CHECK := 8
## Карточек в каждом крае.
const CARDS := 3
const CATS: Array[String] = ["Кира", "Тим", "Мурзик", "Боб", "Шуша", "Лео", "Ася", "Рыжик"]
## Тон строки карточки — номер `Tone` ядра.
const TONES: Dictionary[String, int] = {"": 1, "ok": 2, "ask": 3, "dim": 4, "gold": 5}

var _chronicle: GDScript
var _page: Control
var _sky: Node2D
var _heard: Array = []


func _run() -> void:
	_prepare()
	_chronicle = load("res://scripts/world/chronicle.gd")
	_page = load("res://scripts/ui/journal_panel.gd").new()
	_sky = load("res://scripts/ui/firework_fx.gd").new()
	root.get_node("UI").fireworks = _sky
	_game.connect("notification", func(text: String, _color: Color) -> void: _heard.append(text))
	_rng.seed = 37
	var stories: Array = []
	for i in STORIES:
		stories.append(_story(i % 2 == 0))
	var worlds: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		_found(SEEDS[i % SEEDS.size()], biomes[i])
		for k in CARDS:
			worlds.append(_card())
	var walks: Array = []
	_game.muro_in_scenario = true
	for seed_value: int in SEEDS:
		_found(seed_value, "bones")
		for case in 6:
			walks.append(_walk(case))
	_page.free()
	_sky.free()
	print("Страница «Мир» — историй %d, карточек %d, прогулок к скелету %d" % [stories.size(), worlds.size(), walks.size()])
	_finish(CHRONICLE_OUTPUT, {"stories": stories, "worlds": worlds, "walks": walks})


# ------------------------------------------------------------------ ХРОНИКА

func _story(is_new: bool) -> Dictionary:
	_game.day_number = _rng.randi_range(1, 30)
	_chronicle.from_save({} if is_new else {"list": _past(_game.day_number)})
	var story := {"file": _chronicle.to_save(), "day": _game.day_number, "acts": [], "checks": []}
	for i in ACTS:
		story["acts"].append(_dawn() if _rng.randi_range(0, 3) == 0 else _happen())
		if i % CHECK == CHECK - 1:
			story["checks"].append({"file": _chronicle.to_save(), "lines": _lines()})
	return story


## Сетевая игра: в соседние смены играют то одни и те же, то другие.
func _past(day: int) -> Array:
	var out: Array = []
	var cats: Array = _friends()
	for shift in range(maxi(1, day - 9), day + 1):
		if _rng.randi_range(0, 2) == 0:
			cats = _friends()
		else:
			cats.shuffle()
		out.append({"a": shift, "b": shift, "who": cats.duplicate(), "n": {}, "ev": []})
	return out


func _friends() -> Array:
	var cats: Array = CATS.duplicate()
	cats.shuffle()
	return cats.slice(0, _rng.randi_range(0, CATS.size()))


func _happen() -> Array:
	var letters: Array = load("res://scripts/core/seven_letters.gd").TITLES
	var cat: String = CATS[_rng.randi_range(0, 2)] if _rng.randi_range(0, 3) > 0 else ""
	var event: Array = [
		["jump", CATS[_rng.randi_range(0, 2)], "", _rng.randi_range(3, 40)],
		["speed", CATS[_rng.randi_range(0, 2)], "", _rng.randi_range(20, 90)],
		["raid", "", "", 1],
		["hit", "", "", 1],
		["signal", "", "", _rng.randi_range(1, 9)],
		["brew", cat, "", 1],
		["kitten", cat, ["Вареник", "Тыква"][_rng.randi_range(0, 1)], 1],
		["muro", cat, "", 1],
		["knock", cat, "", 1],
		["letter", "", letters[_rng.randi_range(0, letters.size() - 1)], 1],
		["grove", "", "", _rng.randi_range(1, 8) * 10 + _rng.randi_range(1, 4)],
		["seed", cat, "", 1],
	][_rng.randi_range(0, 11)]
	_chronicle.note(event[0], event[1], event[2], event[3])
	return event


## Рассвет. Проспать можно и несколько смен.
func _dawn() -> Array:
	_game.day_number += 1 if _rng.randi_range(0, 9) > 0 else 3
	_chronicle.on_day(_game.day_number)
	return [_game.day_number]


## Страница: дни и что в них было.
func _lines() -> Array:
	var out: Array = []
	for i in range(_chronicle.list.size() - 1, -1, -1):
		var span: Dictionary = _chronicle.list[i]
		out.append([_chronicle.head(span, false)] + Array(_chronicle.sentences(span)))
	return out


# ------------------------------------------------------------------ КАРТОЧКА

func _card() -> Dictionary:
	_game.voyage.home_seed = _world.world_seed if _world.biome == "meadow" else SEEDS[_rng.randi_range(0, 2)]
	_game.day_number = _rng.randi_range(1, 200)
	_game.kittens_saved = [0, 0, 1, 7][_rng.randi_range(0, 3)]
	_game.city_board_done = [0, 1, 4, 5, 15, 40][_rng.randi_range(0, 5)]
	_game.city_board_key = ["", "%d:%d" % [_world.world_seed, _game.day_number]][_rng.randi_range(0, 1)]
	_game.handmade = _rng.randi_range(0, 4) == 0
	_game.creative = _rng.randi_range(0, 5) == 0
	_save.title = ["", "Дом Кирилла", "мой мир №3"][_rng.randi_range(0, 2)]
	_chronicle.from_save({"list": _past(_game.day_number)})
	for i in 4:
		_happen()
	return {"file": _save.encode(_save.gather()), "lines": _lines(),
			"card": _page.world_card().map(func(row: Array) -> Array: return [row[0], TONES[row[1]]])}


# ------------------------------------------------------------------ СКЕЛЕТ

## Котик подходит к пещере, стоит у её стены и заходит. Кто здесь уже был, решает case.
func _walk(case: int) -> Dictionary:
	_game.muro_found = case in [1, 2, 3]
	_game.muro_by = "Кира" if case == 1 else ""
	_game.muro_seen = [0] if case == 3 else []
	_game.creative = case == 5
	_hero.nick = NICKS[case % 3]
	_hero.dead = case == 4
	_chronicle.reset()
	var walk := {"file": _save.encode(_save.gather()), "nick": _hero.nick, "dead": _hero.dead, "stops": []}
	var cave: Rect2i = _world.murosaur_rect
	for cell: Vector2i in [Vector2i(cave.position.x - 2, cave.end.y - 1), Vector2i(cave.position.x - 1, cave.end.y - 1),
			Vector2i(cave.position.x + 3, cave.end.y - 1), Vector2i(cave.end.x, cave.position.y - 1), cave.end + Vector2i.RIGHT]:
		_hero.global_position = _world.cell_to_world(cell)
		_heard = []
		_sky.rockets.clear()
		_ears.take()
		for frame in 31:
			_game._tick_murosaur(FRAME)
		walk["stops"].append({"at": _hero.global_position, "heard": _heard, "sounds": _ears.take(),
				"rockets": _sky.rockets.map(func(r: Dictionary) -> Array: return [r["p"], r["seed"]])})
	return walk.merged({"found": _game.muro_found, "by": _game.muro_by, "seen": _game.muro_seen.duplicate(),
			"chronicle": _chronicle.to_save()})


## Новый мир, в котором ещё ничего не случилось.
func _found(seed_value: int, biome: String) -> void:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.voyage.home_seed = seed_value
	_save.title = ""
	_game.creative = false
	_game.handmade = false
