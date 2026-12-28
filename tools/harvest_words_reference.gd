extends SceneTree
## Подсказка у растения до нажатия E и слова после сбора из настоящей ленты HUD.
## python3 -B tools/engine_check.py harvest_words

const OUTPUT := "res://engine/target/harvest_words.bin"
const SEED := 31337

var _game: Node
var _world: Node
var _ui: Node
var _hud: Control
var _hero: Node2D
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not TestEnv.tool_loop(self) or not TestEnv.active():
		printerr("Для проверки урожая нужен тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_ui = root.get_node("UI")
	_hud = _ui.hud
	_hud.set_process(false)
	_game.scenario_mode = true
	_game.game_time = 600.0
	var scene := Node2D.new()   # сюда падают плоды с деревьев
	root.add_child(scene)
	current_scene = scene
	_world.blind = true
	_world._generate_terrain(SEED)
	_hero = load("res://scripts/entities/player.gd").new()
	scene.add_child(_hero)
	_hero.set_physics_process(false)
	_game.player = _hero
	_hud.player = _hero
	# Две лесные ели (на второй белка), затем весь справочник, включая снежную ёлочку.
	var species: GDScript = load("res://scripts/entities/plant.gd")
	for kind: String in ["spruce", "spruce"] + species.KINDS.keys():
		var number: int = _world.plants.size()
		var plant: Node2D = species.create(kind, number, Vector2(2808 + 160 * number, 240))
		scene.add_child(plant)
		_world.plants.append(plant)
	_game._ensure_flora()
	var plants: Array = []
	for plant in _world.plants:
		_world.biome = "snow" if plant.kind == "spruce" else "meadow"
		if plant.index < 2:
			_world.biome = "forest"
		_hero.global_position = plant.reach_point()
		_hero.building_cell = _world.world_to_cell(plant.global_position)
		if _hero.interact_target().get("node") != plant:
			printerr("Герой не видит растение ", plant.index, " ", plant.kind)
			quit(1)
			return
		plants.append({"kind": plant.kind, "biome": _world.biome, "steps": _stages(plant)})
	_hud.player = null
	_game.player = null
	if not _ok:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"seed": SEED, "seconds": _game.game_time, "plants": plants}))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _stages(plant: Node2D) -> Array:
	var info: Dictionary = plant.info(plant.kind)
	var full: int = info.max
	var steps: Array = []
	if not info.get("fixed", false):
		# В 99,9 % плашка уже округляет до 100 %, а дерево ещё растёт.
		for share: float in [0.0, 0.125, 0.6, 0.8, 0.999, 1.0]:
			steps.append(_pick(plant, _game.game_time - share * float(info.grow), 0))
	steps.append(_pick(plant, -1.0, 0))
	steps.append(_pick(plant, -1.0, 1))
	if full > 1:
		steps.append(_pick(plant, plant.BORN_GROWN, full))
	if plant.kind in ["sakura", "spruce"]:
		steps.append(_pick(plant, -1.0, 0, true))
		steps.append(_pick(plant, -1.0, full, true))
	if plant.has_squirrel():
		# Сначала белка берёт шишку даже на пустой ели, сразу после этого отдыхает.
		steps.append(_pick(plant, -1.0, 0, false, true))
		steps.append(_pick(plant, -1.0, full, false, true))
	return steps


func _pick(plant: Node2D, born: float, fruit: int, anchor := false, cone := false) -> Dictionary:
	plant.born = born
	plant.no_chop = anchor
	_game.flora[plant.index] = fruit
	_hero.inv.slots[0] = ItemStack.new(IDs.I.SEED_SPRUCE, 2) if cone else ItemStack.new()
	var step := {"born": born, "fruit": fruit, "anchor": anchor, "cone": cone}
	for touch: bool in [false, true]:
		_ui.touch_on = touch
		_hud._set_hint(_hud._compute_hint(_hero.global_position))
		step["touch" if touch else "desktop"] = _hud.plate_text()
	var said: String = Tr.shown(_game.plant_pick(_hero, plant.index))
	_hud.notes.clear()
	_game.notify(said)
	# «from» хранит целиком и те сообщения, которые лента разбила на несколько строк.
	if said == "" or _hud.notes.is_empty() or _hud.notes.back()["from"] != said:
		printerr("Не совпало сообщение о сборе ", plant.kind, " ", step, " ", said, " ", _hud.notes)
		_ok = false
	step["picked"] = said
	step["left"] = _game.flora_at(plant.index)
	return step
