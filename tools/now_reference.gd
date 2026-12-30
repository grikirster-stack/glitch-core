extends "res://tools/load_reference.gd"
## Эталон ADR-037: карточка «Сейчас». В каждом крае инструмент строит двор у лагеря: доску склада,
## сундуки с грузом, котолёт, ядро с горелками и ростками света, споровую грядку и коллектор, — пишет мир в файл и
## открывает его. Дальше меняет всё, от чего зависит карточка: рюкзак, сундуки, вещи на земле, где
## стоит котик, топливо и поворот горелок, поручения, груз, отсчёт, часы, этапы сигнала. После каждого дела
## мир живёт несколько кадров, и карточку спрашивают у настоящего HUD. Двор с работниками — в
## tools/farm_goal_reference.gd.
## Вулкан, стук снизу и письма Первой семёрки работают как в игре. Перекличка тоже зовёт к ядру. Карточка о схемах
## автоматики — тоже как в игре, но призраков в этих мирах нет: их детали ядро ищет нарочно иначе
## (engine/tests/scheme_card.rs). Ярмарки в этой сверке пока нет. А зовы к истории, минуту в дороге, ближний росток и
## двор у готового котолёта инструмент считает как новый движок (STORY_CALLS, LONG_WAY, NEAR_BUD, READY_ROCKET,
## ROCKET_YARD).
## В engine/target/now.bin — файлы, дела и карточки. То же самое повторяет engine/examples/verify_now.rs.
##
##     python3 -B tools/ci_tool.py res://tools/now_reference.gd --quit-after 2

const NOW_OUTPUT := "res://engine/target/now.bin"
const WORLDS := 16
## С таким кошельком котик входит в мир.
const FISH := 60
const NEVER := Vector2(-1.0, -1.0)
## Чего карточка просит, ищет и из чего она делает остальное.
const THINGS: Array[int] = [IDs.I.LOG, IDs.I.LOG, IDs.I.STONE, IDs.I.CLAY, IDs.I.COAL, IDs.I.COAL, IDs.I.COPPER_ORE,
	IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.CRYSTAL, IDs.I.CRYSTAL, IDs.I.SAND, IDs.I.SULFUR, IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT,
	IDs.I.GLASS, IDs.I.PANEL, IDs.I.LAMP, IDs.I.SPORE_FIBER, IDs.I.SPORE_BED, IDs.I.COLLECTOR, IDs.I.MIXER, IDs.I.BURNER,
	IDs.I.STORAGE, IDs.I.CHEST, IDs.I.RAINBOW_CORE, IDs.I.SEED_SAKURA, IDs.I.SEED_SPRUCE, IDs.I.SPORE, IDs.I.FLOWER,
	IDs.I.CHERRY, IDs.I.MUSHROOM, IDs.I.WHEAT, IDs.I.EGG, IDs.I.MILK]
const PLANS: Array = [[], ["COLLECTOR"], ["COLLECTOR", "SPORE_BED"], ["COLLECTOR", "SPORE_BED"], ["COLLECTOR", "SPORE_BED", "MIXER"]]
const BLOCKS: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.STONE, IDs.T.FOLIAGE, IDs.T.ROOM_PANEL]
## В игре к части истории зовут пять раз за сеанс, а в новом движке — пять раз к одному шагу: сдвинулось дело — счёт
## заново (ADR-039, проход 19). Так карточка доводит до седьмого имени. В копии эталона правило новое.
const STORY_CALLS := {
	"static var _tired: Array = []": "static var _tired: Array = []\nstatic var _story: Dictionary = {}",
	"_knock_calls.clear()": "_knock_calls.clear()\n\t_story.clear()",
	"_part_called(Game.knock.step(p, _tired))": "_story_called(Game.knock.step(p, _tired))",
	"if _knock_day != Game.day_number:   # посреди дня список не меняем: карточка не перескочит во время зова": "if true:",
	"_knock_calls.keys().filter(func(part: String) -> bool: return int(_knock_calls[part]) >= KNOCK_TIMES)": "_tired_now(p)",
	"if _part_turn(Game.knock.step(p, _tired), _knock_day):": "if _story_turn(Game.knock.step(p, _tired)):",
	"return Game.knock.step(p, _tired)": "return Game.knock.step(p, _tired_now(p))",
	"static func _part_called(step: Dictionary) -> void:": """## _story — к каждой части: сколько раз подряд звали, в какой день и что было сделано.
static func _story_turn(step: Dictionary) -> bool:
	return not step.is_empty() and (_knock_day != Game.day_number or not _story.has(story_part(step)))


static func _story_called(step: Dictionary) -> void:
	var last: Array = _story.get(story_part(step), [0, -1, 0])
	var done: int = _story_done(step)
	_story[story_part(step)] = [1 if done > int(last[2]) else int(last[0]) + 1, Game.day_number, maxi(done, int(last[2]))]


static func _tired_now(p) -> Array:
	var tired: Array = []
	var step: Dictionary = Game.knock.step(p)
	while not step.is_empty() and _is_tired(step):
		tired.append(story_part(step))
		step = Game.knock.step(p, tired)
	return tired


static func _is_tired(step: Dictionary) -> bool:
	var last: Array = _story.get(story_part(step), [0, -1, 0])
	return int(last[0]) >= KNOCK_TIMES and _story_done(step) <= int(last[2]) and int(last[1]) != Game.day_number


## Каждое имя за озером — новый шаг.
static func _story_done(step: Dictionary) -> int:
	return int(step.get("done", 0)) + (10 * Game.star_song.words.size() if story_part(step) == Knock.VOICES_TITLE else 0)


static func _part_called(step: Dictionary) -> void:""",
}
## В игре карточка гаснет через минуту и тогда, когда котик ещё идёт, куда позвали. В новом движке подошёл на
## шестнадцать клеток ближе — минута заново (ADR-039, проход 20).
const LONG_WAY := {
	"static var _early_done: int = 0": "static var _early_done: int = 0\nstatic var _trail: Array = []",
	"if int(step.get(\"done\", 0)) > _early_done:":
			"if _is_coming(p, step):\n\t\t\t\t\t_early_from = now\n\t\t\t\tif int(step.get(\"done\", 0)) > _early_done:",
	"_early_done = int(called.get(\"done\", 0))":
			"_early_done = int(called.get(\"done\", 0))\n\t_trail = []\n\t_is_coming(p, called)",
	"static func _early_pick(p, bound: bool) -> int:": """## _trail — куда идти и сколько оставалось, когда минута в последний раз пошла заново.
static func _is_coming(p, step: Dictionary) -> bool:
	var at: Vector2 = step.get("at", Vector2.INF)
	if not at.is_finite():
		return false
	var left: float = at.distance_to(p.global_position)
	var same: bool = not _trail.is_empty() and _trail[0] == at
	var closer: bool = same and left <= float(_trail[1]) - 256.0
	if not same or closer:
		_trail = [at, left]
	return closer


static func _early_pick(p, bound: bool) -> int:""",
}
## Из ростков, которым нужно одно и то же, игра ведёт к посаженному раньше, а новый движок — к ближнему. С цветами
## так же.
const NEAR_BUD := {
	"var top: float = -1.0": "var top: float = -1.0\n\tvar near: float = 0.0",
	"if rank > top:": "if rank > top or (rank == top and _away(p, bud) < near):\n\t\t\tnear = _away(p, bud)",
	"masks.has(bud.bloom) and bud.mine(p):": "bud == _ripe(p, masks):",
	"static func _bell() -> YardBell:": """static func _away(p, bud: LightBud) -> float:
	return bud.global_position.distance_to(p.global_position)


## Ближний раскрывшийся цветок одного из цветов masks.
static func _ripe(p, masks: Array) -> LightBud:
	var best: LightBud = null
	for m in World.machines.values():
		var bud: LightBud = m as LightBud
		if bud == null or not is_instance_valid(bud) or not masks.has(bud.bloom) or not bud.mine(p):
			continue
		if best == null or _away(p, bud) < _away(p, best):
			best = bud
	return best


static func _bell() -> YardBell:""",
}
## В игре готовый рейс держит карточку, пока котик не улетит: «Загрузи котолёт у доски» висело у ребёнка два с лишним
## часа. В новом движке котолёт и двор сменяют друг друга каждые пять минут, а к истории зовут и у заправленного
## котолёта (ADR-039, проход 21).
const READY_ROCKET := {
	"static var _side_key: String = \"\"": "static var _side_key: String = \"\"\nstatic var _side_used: bool = false",
	"_side_what = what": "_side_what = what\n\t\t_side_used = false",
	"_side = true": "_side = true\n\t\t_side_used = true",
	"var hired: Dictionary = card(p, \"\", true)": """var hired: Dictionary = {}
	if _side or what.begins_with("village|") or what.begins_with("cargo|"):
		hired = card(p, "", true)""",
	"if bound and _early != SIGNAL and _early != LETTER:":
			"if bound and _early != SIGNAL and _early != LETTER and _early != KNOCK:",
	"if bound:": "if false:",
	"if _mend_turn(p):": "if bound:\n\t\treturn IDs.I.NONE\n\tif _mend_turn(p):",
}
## И сам котолёт: груз собран, ждёт дуг или котика — рядом карточка ведёт двор.
const ROCKET_YARD := {
	"if cargo_ready:": """var ready_farm: Dictionary = _farm_beside(("load|" if has_rocket else "build|") + tb, 0) if cargo_ready else {}
		if not ready_farm.is_empty():
			return ready_farm
		if cargo_ready:""",
	"var core_at: Vector2 = World.cell_to_world(Game.core_cell) if Game.core_placed() else door":
			"""var fuel_farm: Dictionary = {} if fueling or ArcGoal.at_work(Game.player, step) else _farm_fuel(tb)
			if not fuel_farm.is_empty():
				return fuel_farm
			var core_at: Vector2 = World.cell_to_world(Game.core_cell) if Game.core_placed() else door""",
	"var before: Dictionary = FarmGoal.early(Game.player, true)": "var before: Dictionary = _farm_waits(tb)",
	"func _farm_beside(what: String, done: int) -> Dictionary:": """## Из глубины не отзываем: там копают кристалл для дуг.
func _farm_fuel(tb: String) -> Dictionary:
	var p = Game.player
	if FarmGoal._depth(World.world_to_cell(p.global_position)) > FarmGoal.EARLY_DEEP:
		return {}
	if not core_near or not Game.core_placed():
		return _farm_beside("fuel|" + tb, FarmGoal._gathered(p, IDs.I.RAINBOW_CORE))
	var done: int = 2000 + 100 * arcs_have + 30 * mini(ArcGoal._burners().size(), 2)
	done += mini(FarmGoal._gathered(p, IDs.I.BURNER), 8)
	for id: int in [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]:
		done += mini(p.inv.count_of(id), 9)
	return _farm_beside("fuel|" + tb, done)


## Пять минут зовём в котолёт. Не сел — остался дома: дальше двор и котолёт по очереди. Память двора — в поправленном
## скрипте, а имя FarmGoal знает только прежний.
func _farm_waits(tb: String) -> Dictionary:
	var goal: GDScript = load("res://scripts/world/farm_goal.gd")
	var what: String = "ready|" + tb
	var stays: bool = goal._side_used and goal._side_what == what
	var step: Dictionary = FarmGoal.hire(Game.player) if stays else {}
	if not step.is_empty():
		return step
	if stays:
		step = SchemeGoal.build(Game.player)
	if step.is_empty():
		step = FarmGoal.early(Game.player, not stays)
	if step.is_empty():
		return _farm_beside(what, 0)
	store_step = int(step["item"])
	return step


func _farm_beside(what: String, done: int) -> Dictionary:""",
}

var _voyage: Node
var _hud: Control
var _ui: Node
var _ore: GDScript
var _biomes: GDScript
var _buy: GDScript
var _village: GDScript
## Клетки двора: сундуки и горелки по порядку стройки.
var _boxes: Array[Vector2i] = []
var _burners: Array[Vector2i] = []
var _rests := false


func _run() -> void:
	_prepare_card()
	_ask_worlds(NOW_OUTPUT, "Карточка «Сейчас»", 130)


## Настоящие HUD и котолёт, а карточка — без того, чего в ядре ещё нет.
func _prepare_card() -> void:
	_reword("res://scripts/world/knock.gd", NEAR_BUD)
	_prepare()
	_voyage = _game.voyage
	_game.add_child(_voyage)   # сама игра повесит его на себя только в конце кадра
	_ui = root.get_node("UI")
	_hud = _ui.hud
	_ore = load("res://scripts/world/ore_goal.gd")
	_biomes = load("res://scripts/world/biomes.gd")
	_village = load("res://scripts/world/village.gd")
	_game.fair_rule = 2
	# На груз и памятник смотрят в один кошелёк. Как и у удочки, здесь он свой у проверки.
	var fish := "int(load(\"res://scripts/world/cargo_buy.gd\").fish)"
	_reword("res://scripts/world/farm_goal.gd", {"[SCHOOL, FAIR, ": "[SCHOOL, ",
			"Game.wallet() >=": fish + " >=", "Game.wallet() <": fish + " <", ", Game.wallet()]": ", " + fish + "]"}
			.merged(STORY_CALLS).merged(LONG_WAY).merged(READY_ROCKET))
	_reword("res://scripts/world/voyage.gd", ROCKET_YARD)
	# Слова под клавиши и пальцы подгоняет устройство, а не карточка.
	_replace("res://scripts/ui/hud.gd", {"device_words": "(text: String) -> String:\n\treturn text"})
	# Кошелёк — свой, а не того, кто снимает эталон.
	_buy = load("res://scripts/world/cargo_buy.gd")
	_buy.source_code = _buy.source_code.replace("Game.wallet()", "fish").replace("not Game.fish_in_scenario", "false") \
			+ "\n\nstatic var fish: int = 0\n"
	_buy.reload()
	_reword("res://scripts/machines/work_rod.gd", {"(Game.creative or true)":
			"int(load(\"res://scripts/world/cargo_buy.gd\").fish) >= Balance.FISH_RESTOCK"})


## Построить миры, в каждом спросить карточку после каждого из стольких дел и записать всё в файл.
func _ask_worlds(path: String, title: String, count: int, worlds := WORLDS) -> void:
	var cases: Array = []
	var frames := 0
	var thought := 0
	for number in worlds:
		_rng.seed = 7000 + number
		seed(7000 + number)
		var file := _settle(number)
		if not _open(file):
			return
		_hud.player = _hero
		_hud.reset_calls()
		_hud._pharos_seen = 0
		_hud.raid_line = ""   # в игре строку прошлого налёта стирает новый забег
		_buy.fish = FISH
		_voyage.home_seed = _game.voyage.home_seed
		var deeds: Array = []
		for i in count:
			_leave()
			var deed: Array = _deed()
			var wait := _wait_after(deed)
			var start := Time.get_ticks_usec()
			for frame in wait:
				_frame()
			_hud._bag_t -= wait * FRAME
			_spent += Time.get_ticks_usec() - start
			frames += wait
			var touch: bool = _rng.randi_range(0, 2) == 0
			start = Time.get_ticks_usec()
			deeds.append([deed, wait, touch, _ask(touch)])
			thought += Time.get_ticks_usec() - start
		_leave()
		cases.append(_note_world({"file": file, "skills": Skills.pack(_hero.skills), "boxes": _boxes.duplicate(),
				"burners": _burners.duplicate(), "deeds": deeds, "lived": var_to_bytes(_save.gather())}))
	_game.remove_child(_voyage)
	print("%s — %d миров по %d вопросов, %d мкс на вопрос и %d мкс на кадр" % [title, cases.size(), count,
			thought / (cases.size() * count), _spent / frames])
	_finish(path, {"worlds": cases})


## Что ещё записать об этом мире.
func _note_world(case: Dictionary) -> Dictionary:
	return case


## Сколько кадров проживёт мир после этого дела. Сменилась карта лучей или время суток — дадим это заметить
## всем, как в игре. А в кабине котик только на один вопрос.
func _wait_after(deed: Array) -> int:
	if deed[0] == "cabin":
		return 0
	return maxi([0, 1, 1, 2, 2, 16][_rng.randi_range(0, 5)], {"burner": 1, "tile": 1, "clock": 16}.get(deed[0], 0))


## Поправить слова скрипта: каждые встречаются в нём ровно раз. Не нашлись — эталона не будет (_finish).
func _reword(path: String, swaps: Dictionary) -> void:
	var script: GDScript = load(path)
	for words: String in swaps:
		if script.source_code.count(words) != 1:
			printerr("Нет слов ", words, " в ", path)
			_broken = true
		script.source_code = script.source_code.replace(words, swaps[words])
	if script.reload(true) != OK:
		printerr("Не собрался ", path)
		_broken = true


## Поставить вместо статических функций скрипта свои.
func _replace(path: String, bodies: Dictionary) -> void:
	var script: GDScript = load(path)
	for name: String in bodies:
		var head := "static func %s(" % name
		if script.source_code.count(head) != 1:
			printerr("Нет функции ", name, " в ", path)
			_broken = true
		script.source_code = script.source_code.replace(head, "static func _old_%s(" % name)
		script.source_code += "\n\nstatic func %s%s\n" % [name, bodies[name]]
	if script.reload(true) != OK:
		printerr("Не собрался ", path)
		_broken = true


# ------------------------------------------------------------------ ДВОР

func _settle(number: int) -> PackedByteArray:
	var biome := _land(number)
	_save._clear_world_nodes()
	_world.biome = biome
	_world.village_force = [-1, 1, 2][_rng.randi_range(0, 2)]
	_world.generate(SEEDS[(number + number / 8) % SEEDS.size()])
	_world.village_force = -1
	# Сигнал ушёл, а лететь некуда: карточка зовёт к терминалам, а прочли все — к маякам.
	_rests = number % 4 == 3
	if number % 8 < 4:
		_world.terminals.clear()
	_game.time_of_day = _rng.randf_range(0.1, 0.6)
	_game.day_number = _rng.randi_range(1, 40)
	_game.game_time = _rng.randf_range(0.0, 9000.0)
	_game.relay_active = false
	_game.relay_timer = 0.0
	_game.signal_sent = _rests or _rng.randi_range(0, 5) == 0
	_game.core_arcs = [0, _rng.randi_range(0, 0x3F)][_rng.randi_range(0, 1)]
	_game.objective_stage = _rng.randi_range(0, 5)
	_game.stats_ore = _rng.randi_range(0, 14)
	_game.nights_survived = _rng.randi_range(0, 1)
	_game.tasks_done = 0
	_game.blueprints = PLANS[_rng.randi_range(0, PLANS.size() - 1)].duplicate()
	_help()
	_game.farm = {}
	_game.workers_waiting = {}
	_voyage.reset_world()
	_voyage.biome = biome
	_voyage.home_seed = SEEDS[_rng.randi_range(0, 2)]
	_voyage.flights = [0, 0, 3][_rng.randi_range(0, 2)]
	var been: Array = _biomes.ORDER.slice(0, [_rng.randi_range(0, 8), _rng.randi_range(0, 8), 8][_rng.randi_range(0, 2)])
	_voyage.visited = PackedStringArray(been if been.has(biome) else been + [biome])
	if _rests:
		_voyage.visited = PackedStringArray(_biomes.ORDER)
	elif _rng.randi_range(0, 3) == 0:
		_voyage.target = _biomes.ORDER[_rng.randi_range(0, 7)]
	_hero.trees_chopped = [0, 5][_rng.randi_range(0, 1)]
	_yard()
	_grove(number)
	_reveal()
	_pack()
	_hero.global_position = _spot()
	_hero.vel = Vector2.ZERO
	_save.title = ""
	return _save.encode(_save.gather())


func _land(number: int) -> String:
	return _biomes.ORDER[number % _biomes.ORDER.size()]


func _yard() -> void:
	_boxes.clear()
	_burners.clear()
	var camp: Vector2i = _world.beacon_cell
	var board := _ground(camp.x + _rng.randi_range(-24, 24))
	if _rng.randi_range(0, 3) > 0 and _place("Storage", board):
		for i in _rng.randi_range(0, 2):
			_box(board + Vector2i(_rng.randi_range(-7, 7), -_rng.randi_range(0, 5)))
	for i in 5:
		_box(_ground(camp.x + [-1, 1][i % 2] * _rng.randi_range(12, [60, 200][_rng.randi_range(0, 1)])) - Vector2i(0, _rng.randi_range(0, 3)))
	if not _boxes.is_empty() and _rng.randi_range(0, 4) == 0:
		_game.base_mark = _boxes[_rng.randi_range(0, _boxes.size() - 1)]
		_game.base_mark_set = true
	else:
		_game.base_mark = Vector2i(-1, -1)
		_game.base_mark_set = false
	var pad: Vector2i = _voyage.find_pad(board)
	if pad.x >= 0 and _rng.randi_range(0, 2) > 0 and not _rests:
		_voyage.rocket_cell = pad
		_voyage.rocket_build = 1.0
		_voyage.fuel = [0.0, 0.0, 0.4, 1.0][_rng.randi_range(0, 3)]
		_voyage._recount()
		_voyage.loaded_for = [_voyage.target_biome(), _voyage.target_biome(), ""][_rng.randi_range(0, 2)]
	# Ядро у котолёта, поодаль или нигде, а вокруг него горелки: в ряд, наискосок и как попало.
	var away: int = [_rng.randi_range(3, 12), _rng.randi_range(3, 12), _rng.randi_range(17, 24)][_rng.randi_range(0, 2)]
	var core: Vector2i = (pad if pad.x >= 0 else board) + Vector2i([-1, 1][_rng.randi_range(0, 1)] * away, -_rng.randi_range(3, 9))
	if _rng.randi_range(0, 4) > 0 and _place("RainbowCore", core):
		for i in _rng.randi_range(0, 4):
			var far: int = _rng.randi_range(2, 11)
			var way: Vector2i = [Vector2i(far, 0), Vector2i(0, -far), Vector2i(-far, 0), Vector2i(far, -far), Vector2i(far, -2)][_rng.randi_range(0, 4)]
			if _place("Burner", core + way):
				_burners.append(core + way)
				_stoke(_world.machines[core + way])
				if _rng.randi_range(0, 2) == 0:
					_crowd(_world.machines[core + way])
	if _rng.randi_range(0, 2) == 0:
		_place("Mixer", board - Vector2i(3, 9))
	# Грядка в воздухе у лагеря, а коллектор — в ряд с ней, выше или нигде.
	var bed := _ground(camp.x + _rng.randi_range(-40, 40)) - Vector2i(0, _rng.randi_range(4, 8))
	if _rng.randi_range(0, 2) > 0 and _place("SporeBed", bed):
		_world.machines[bed].tray = [0, 0, 0, 2][_rng.randi_range(0, 3)]
		_world.machines[bed].raid_stopped = _rng.randi_range(0, 6) == 0
		var lamp: Vector2i = bed + Vector2i([-1, 1][_rng.randi_range(0, 1)] * _rng.randi_range(2, 30), -[0, 0, 3][_rng.randi_range(0, 2)])
		if _rng.randi_range(0, 2) > 0 and _place("Collector", lamp):
			_world.machines[lamp].dir = _rng.randi_range(0, 3)
			_world.machines[lamp].raid_stopped = _rng.randi_range(0, 6) == 0
			if _rng.randi_range(0, 2) == 0:
				_world.set_tile(bed.x + signi(lamp.x - bed.x), bed.y, BLOCKS[_rng.randi_range(1, 4)])
	for i in _rng.randi_range(0, 2):
		_place("Pharos", _ground(camp.x + _rng.randi_range(-60, 60)) - Vector2i(0, 2))


## На пути луча к ядру стоит сундук. Или у горелки растёт росток света: она светит в него прямо, через зеркало
## либо смотрит мимо.
func _crowd(burner: Node) -> void:
	if _rng.randi_range(0, 2) == 0:
		_box(burner.cell + (_game.core_cell - burner.cell).sign())
		return
	var side: int = _rng.randi_range(0, 7)
	var home: Vector2i = burner.cell + _world.beams.DIR[side] * _rng.randi_range(1, 4)
	if _rng.randi_range(0, 1) == 0 and _place("Mirror", home):
		var mirror: Node = _world.machines[home]
		mirror.dir = _rng.randi_range(0, 7)
		home += _world.beams.DIR[mirror.beam_pass(side, 1)[0][0]] * _rng.randi_range(1, 4)
	if not _world.machines.has(home + Vector2i.DOWN):
		_world.set_tile(home.x, home.y + 1, IDs.T.DIRT)
	if _place("LightBud", home) and _rng.randi_range(0, 3) > 0:
		burner.dir = side


## Роща у склада: где-то всё вырублено, где-то растут новые деревья.
func _grove(number: int) -> void:
	_thin_plants()
	var camp: int = _world.beacon_cell.x
	for p in _world.plants:
		if number % 3 == 0 and absi(_world.world_to_cell(p.global_position).x - camp) < 180 and p != _world.yard_apple:
			p.alive = false
	for i in 8:
		var kind := SEEDLINGS[_rng.randi_range(0, SEEDLINGS.size() - 1)]
		var x: int = clampi(camp + _rng.randi_range(-120, 120), 4, _world.W - 5)
		_world.add_planted(kind, x, _world.surface[x], maxf(0.0, _game.game_time - _rng.randf_range(0.0, 260.0)), 0, "")
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


## Туман открыт кусками: где-то видны жилы.
func _reveal() -> void:
	var seen: PackedByteArray = _world.explored
	for i in 14:
		var x: int = _world.beacon_cell.x + _rng.randi_range(-160, 160)
		var y: int = _world.surface[clampi(x, 0, _world.W - 1)] + _rng.randi_range(-6, 90)
		for row in range(maxi(0, y), mini(y + _rng.randi_range(4, 16), _world.H)):
			for column in range(maxi(0, x), mini(x + 24, _world.W)):
				seen[row * _world.W + column] = 1
	_world.explored = seen


func _ground(x: int) -> Vector2i:
	x = clampi(x, 6, _world.W - 7)
	return Vector2i(x, _world.surface[x] - 1)


func _place(kind: String, c: Vector2i) -> bool:
	return _world.in_bounds(c.x, c.y) and _machines.place_machine(kind, c)


func _box(c: Vector2i) -> void:
	if not _place("Chest", c):
		return
	_boxes.append(c)
	var box: Node = _world.machines[c]
	box.owner_uid = [-1, 0, 0, 0, 77][_rng.randi_range(0, 4)]
	box.stash = _rng.randi_range(0, 4) == 0
	_fill(box)


func _fill(box: Node) -> void:
	var rich: float = [0.0, 0.15, 0.6][_rng.randi_range(0, 2)]
	for k in box.slots.size():
		box.slots[k] = _parcel() if _rng.randf() < rich else ItemStack.new()


## Груз нынешнего рейса или вещь, о которой карточка вообще говорит.
func _parcel() -> ItemStack:
	var ids: Array = _voyage.cargo_need.keys() if _rng.randi_range(0, 1) == 0 else []
	ids = ids if not ids.is_empty() else THINGS
	var id: int = ids[_rng.randi_range(0, ids.size() - 1)]
	var full: int = root.get_node("DB").item_max_stack(id)
	return ItemStack.new(id, [full, _rng.randi_range(1, mini(full, 12))][_rng.randi_range(0, 1)])


func _pack() -> void:
	var rich: float = [0.0, 0.1, 0.3, 1.0][_rng.randi_range(0, 3)]
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
		if _rng.randf() < rich:
			_hero.inv.slots[i] = _parcel() if rich < 1.0 or _rng.randi_range(0, 3) == 0 else ItemStack.new(IDs.I.SCRAP, 99)


## Горелка: чем заряжена, горит ли, включена ли и куда смотрит.
func _stoke(m: Node) -> void:
	m.fuel = []
	m.burn_left = 0.0
	m.color = 0
	m.enabled = _rng.randi_range(0, 5) > 0
	m.dir = _rng.randi_range(0, 7)
	if _rng.randi_range(0, 3) == 0:
		return
	var item: int = FUEL[_rng.randi_range(0, 2)]
	m.fuel = [[item, _rng.randi_range(1, 12)]]
	if _rng.randi_range(0, 2) > 0:
		m.color = m.color_of(item)
		m.burn_left = _rng.randf_range(2.0, 15.0)
	var core: Vector2i = _game.core_cell
	if core.x >= 0 and _rng.randi_range(0, 1) == 0:
		var way: Vector2i = (core - m.cell).sign()
		m.dir = _world.beams.DIR.find(way)


func _help() -> void:
	for i in _game.village.size():
		var level: int = _rng.randi_range(0, 2) if _rng.randi_range(0, 2) == 0 else 0
		var need: int = _village.quest(i, level)["need"]
		_game.village[i] = [level, _rng.randi_range(0, need - 1) if _rng.randi_range(0, 2) == 0 else 0]


## Где стоит котик: на траве, глубоко под ней, у склада, у растения, на острове или в пещере Мурграда.
func _spot() -> Vector2:
	var camp: Vector2i = _world.beacon_cell
	var x: int = clampi(camp.x + _rng.randi_range(-150, 150), 4, _world.W - 5)
	var c := Vector2i(x, _world.surface[x] - 1)
	match _rng.randi_range(0, 7):
		0, 1:
			c.y = _world.surface[x] + _rng.randi_range(2, 110)
		2:
			c = _voyage.board_cell if _voyage.board_cell.x >= 0 else camp
		3:
			var p: Node2D = _world.plants[_rng.randi_range(0, _world.plants.size() - 1)]
			return p.global_position + Vector2(_rng.randf_range(-30.0, 30.0), -11.0)
		4:
			c = _world.village_cell + Vector2i(_rng.randi_range(-60, 60), -_rng.randi_range(0, 2))
		5:
			if _game.core_cell.x >= 0:
				c = _game.core_cell + Vector2i(_rng.randi_range(-6, 6), _rng.randi_range(0, 40))
	return _world.cell_to_world(Vector2i(clampi(c.x, 1, _world.W - 2), clampi(c.y, 1, _world.H - 4)))


# ------------------------------------------------------------------ ДЕЛА

func _numbers(s: ItemStack) -> Array:
	return [s.id, s.count]


func _deed() -> Array:
	match _rng.randi_range(0, 29):
		0, 1, 2, 3:
			var i: int = _rng.randi_range(0, _hero.inv.slots.size() - 1)
			_hero.inv.slots[i] = _parcel() if _rng.randi_range(0, 3) > 0 else ItemStack.new()
			return ["slot", i, _numbers(_hero.inv.slots[i])]
		4:
			_pack()
			return ["bag", _hero.inv.slots.map(_numbers)]
		5, 6:
			# Недостающее в рюкзак: всё или кроме пары строк.
			var given: Array = []
			for id: int in _voyage.cargo_need:
				var short: int = _voyage.cargo_need[id] - _voyage.cargo_have.get(id, 0) - _hero.inv.count_of(id)
				if short > 0 and _rng.randi_range(0, 2) > 0:
					given.append([id, [short, _rng.randi_range(1, short)][_rng.randi_range(0, 1)]])
					_hero.inv.add(given[-1][0], given[-1][1])
			return ["give", given]
		7, 8:
			if not _boxes.is_empty():
				var number: int = _rng.randi_range(0, _boxes.size() - 1)
				var box: Node = _world.machines[_boxes[number]]
				_fill(box)
				return ["chest", number, box.slots.map(_numbers)]
		9, 10, 11, 12:
			_hero.global_position = _spot()
			return ["move", _hero.global_position]
		13:
			var thing := _parcel()
			var at: Vector2 = _hero.global_position + Vector2(_rng.randf_range(-450.0, 450.0), _rng.randf_range(-20.0, 20.0))
			var e: Node2D = _items.drop(thing.id, thing.count, at)
			e.grounded = true
			e.vel = Vector2.ZERO
			return ["drop", _numbers(thing), e.global_position]
		14:
			for e: Node in _save._item_nodes():
				e.free()
			return ["sweep"]
		15, 16, 17:
			if not _burners.is_empty():
				var number: int = _rng.randi_range(0, _burners.size() - 1)
				var m: Node = _world.machines.get(_burners[number])
				if m == null or m.kind != "Burner":
					return ["rest"]   # её переставили
				_stoke(m)
				m._lit = m.burning()   # иначе горелка решит, что её луч прежний
				m._lit_color = m.color if m._lit else 0
				_world.beams.dirty = true
				return ["burner", number, m.fuel.duplicate(true), m.burn_left, m.color, m.enabled, m.dir]
		18:
			_game.core_arcs = [0, 0x3F, _rng.randi_range(0, 0x3F), _rng.randi_range(0, 0x3F)][_rng.randi_range(0, 3)]
			if _game.core_placed():
				_game.core_feed(_world.machines[_game.core_cell]._beam)   # этот луч ядро уже видит
			return ["arcs", _game.core_arcs]
		19, 20:
			var jump: float = [9.0, 35.0, 65.0, 130.0, 250.0][_rng.randi_range(0, 4)]
			_game.game_time += jump
			_hud._bag_t -= jump
			return ["later", jump]
		21:
			if not _world.beams.dirty:   # иначе лучи пересчитались бы раньше, чем коллектор заметит рассвет
				_game.time_of_day = [0.12, 0.3, 0.66, 0.9][_rng.randi_range(0, 3)]
				return ["clock", _game.time_of_day]
		22:
			_help()
			return ["help", _game.village.duplicate(true)]
		23:
			_game.objective_stage = _rng.randi_range(0, 5)
			_game.stats_ore = _rng.randi_range(0, 14)
			_game.nights_survived = _rng.randi_range(0, 1)
			_game.signal_sent = _rng.randi_range(0, 3) == 0
			_game.relay_active = _game.core_placed() and _rng.randi_range(0, 4) == 0
			_game.relay_timer = _rng.randf_range(5.0, 90.0) if _game.relay_active else 0.0
			if _game.relay_active:
				_game.objective_stage = 6
			_game.blueprints = PLANS[_rng.randi_range(0, PLANS.size() - 1)].duplicate()
			return ["signal", _game.objective_stage, _game.stats_ore, _game.nights_survived, _game.signal_sent, _game.relay_active,
					_game.relay_timer, Array(_game.blueprints)]
		24:
			if _voyage.rocket_cell.x >= 0:
				_voyage.fuel = [0.0, 0.4, 1.0][_rng.randi_range(0, 2)]
				_voyage.loaded_for = [_voyage.target_biome(), _voyage.target_biome(), ""][_rng.randi_range(0, 2)]
				_voyage.fueling = false
				return ["rocket", _voyage.fuel, _voyage.loaded_for]
		25:
			_buy.fish = _rng.randi_range(0, 120)
			_voyage.bought_day = [-1, _game.day_number][_rng.randi_range(0, 1)]
			return ["purse", _buy.fish, _voyage.bought_day]
		26:
			return _wall()
		27:
			if _rng.randi_range(0, 2) == 0:
				return _sack()
		28, 29:
			if _voyage.rocket != null:
				return _board()
	return ["rest"]


## Котик в кабине: заправлен ли котолёт, идёт ли отсчёт и не летит ли он уже.
func _board() -> Array:
	_voyage.fuel = [1.0, 1.0, 0.4][_rng.randi_range(0, 2)]
	_voyage.loaded_for = _voyage.target_biome()
	_voyage.fueling = false
	_voyage.countdown = [-1.0, -1.0, _rng.randf_range(0.0, 10.0)][_rng.randi_range(0, 2)]
	_voyage.flight = [-1.0, -1.0, -1.0, _rng.randf_range(0.0, 6.0)][_rng.randi_range(0, 3)]
	_voyage.set_aboard(_hero, true)
	_hero.house = _voyage.rocket
	return ["cabin", _voyage.fuel, _voyage.loaded_for, _voyage.countdown, _voyage.flight]


## Котик на улице, и котолёт никуда не летит.
func _leave() -> void:
	if _hero.house != null:
		_voyage.set_aboard(_hero, false)
	_hero.house = null
	_voyage.countdown = -1.0
	_voyage.flight = -1.0


## Блок у котолёта, у горелки или под лапами.
func _wall() -> Array:
	var near: Array = [_world.world_to_cell(_hero.global_position), _voyage.rocket_cell - Vector2i(0, 9)]
	var c: Vector2i = near[_rng.randi_range(0, 1)] + Vector2i(_rng.randi_range(-2, 2), _rng.randi_range(-4, 4))
	if not _burners.is_empty() and _rng.randi_range(0, 1) == 0:
		var from: Vector2i = _burners[_rng.randi_range(0, _burners.size() - 1)]
		c = from + (_game.core_cell - from).sign()
	if not _world.in_bounds(c.x, c.y) or _world.machines.has(c) or _world.get_tile_v(c) == IDs.T.BEDROCK:
		return ["rest"]
	var id: int = BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)]
	_world.set_tile(c.x, c.y, id)
	return ["tile", c, id]


## Котик погиб, и мешок лежит неподалёку — или его уже забрали, или прошло пять минут.
func _sack() -> Array:
	var spot: Vector2 = _hero.global_position
	_hud._bag_spot = spot
	_hud._bag_t = _hud.BAG_CARD_SEC
	if _rng.randi_range(0, 4) == 0:
		_hud._bag_t = 0.0
		_game.game_time += _hud.BAG_CARD_SEC
		return ["fell", spot, NEVER, [], true]
	var at: Vector2 = spot + Vector2(_rng.randf_range(-1100.0, 1100.0), _rng.randf_range(-30.0, 90.0))
	var bag: Array = []
	for i in _rng.randi_range(1, 7):
		bag.append(_numbers(_parcel()))
	var e: Node2D = _items.drop(IDs.I.LOOT_BAG, 1, at)
	e.bag = bag
	e.bag_owner = 0
	e.despawn = false
	e.grounded = true
	e.vel = Vector2.ZERO
	return ["fell", spot, e.global_position, bag, false]


# ------------------------------------------------------------------ КАРТОЧКА

## Что на карточке: слова, счёт, картинка, куда стрелка, что считают, зачем и как, рецепт под
## нажатием, сундук ли это с грузом, на какой строке открыть доску хозяйства и ради какой вещи всё. За ней
## дуги ядра, этап сигнала и страница тетради схем под нажатием (−1 — никакой), а последнее — чьё это дело: у сигнала
## строк «зачем» и «как» нет.
func _ask(touch: bool) -> Array:
	for memory in ["_asked", "_far", "_left"]:   # жилу игра ищет раз в секунду настоящего времени
		_ore.set(memory, {})
	_ore._rects = -1
	_ui.touch_on = touch
	_hud._compute_tracker()
	var mine: bool = _hud._voyage_card_active
	var sack: bool = _hud._call_card_active
	var make: int = 0
	if _hud._card_recipe and _hud.card_icon > 0:
		make = _hud._card_make if _hud._card_make > 0 else _hud.card_icon
	return [_hud.card_text, _hud.card_have, _hud.card_need, _hud.card_icon if _hud.card_icon != -1 else 0,
			_hud.card_at if _hud.card_at != Vector2.INF else NEVER, _hud._voyage_counter if mine else "",
			_hud.tracker_title if mine else (_hud._call_caption if sack else ""), _hud.tracker_detail if mine else "", make,
			_hud._card_send, _hud._card_board, _voyage.store_step if mine else IDs.I.NONE, _game.core_arcs, _game.objective_stage,
			_hud._card_scheme, "котолёт" if mine else ("мешок" if sack else "сигнал")]
