extends SceneTree
## Встреча с Пушком и первое яблоко. Настоящие рыбки в отдельном профиле процесса.
## python -B tools/engine_check.py yard_apple

const OUTPUT := "res://engine/target/yard_apple.bin"
const CAMP := Vector2i(180, 52)

var _game: Node
var _world: Node
var _hero: Node2D
var _pal: Node2D
var _yard: GDScript
var _neighbour: GDScript
var _village: GDScript
var _words: GDScript
var _steps: Array
var _saved: Dictionary = {}
var _last_note := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var profile: GDScript = load("res://scripts/core/profile.gd")
	if not TestEnv.tool_loop(self) or not TestEnv.active() or profile.default_path() != TestEnv.file(profile.PATH):
		printerr("Для проверки награды Пушка нужен отдельный тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_game.scenario_mode = true
	_game.fish_in_scenario = true
	_game.connect("notification", _note)
	_world = root.get_node("World")
	_world.beacon_cell = CAMP
	_world.tiles.resize(_world.W * _world.H)
	_world.tiles.fill(IDs.T.AIR)
	_yard = load("res://scripts/world/home_yard.gd")
	_neighbour = load("res://scripts/entities/yard_neighbour.gd")
	_village = load("res://scripts/world/village.gd")
	_words = load("res://scripts/core/tr.gd")
	var floor_cell: Vector2i = _yard.at(CAMP, _yard.NEIGHBOUR_X, _yard.NEIGHBOUR_H - 1)
	_world.set_tile_raw(floor_cell.x, floor_cell.y, IDs.T.PLANKS)
	_stands(true)
	var cases: Array = []
	for mode in [_world.V_SURFACE, _world.V_SKY, _world.V_DEEP]:
		for dx: int in [-80, 80]:
			cases.append({"mode": mode, "village": CAMP + Vector2i(dx, 0), "creative": false})
	cases.append({"mode": _world.V_SURFACE, "village": Vector2i(-1, -1), "creative": false})
	cases.append({"mode": _world.V_SURFACE, "village": CAMP, "creative": true})
	for i in cases.size():
		var cfg := ConfigFile.new()
		cfg.set_value("wallet", "fish", 0)
		if profile.store(cfg, profile.default_path()) != OK:
			printerr("Не записался тестовый кошелёк")
			quit(1)
			return
		_visit(cases[i], i)
		var reward: int = 0 if cases[i].creative else Balance.NEIGHBOUR_FISH
		if _game.wallet() != reward or _game.neighbour_state != _neighbour.St.DONE or _steps.back().apples != 1:
			printerr("Не удалось проверить угощение Пушка, случай ", i)
			quit(1)
			return
	_game.fish_in_scenario = false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(cases))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _visit(data: Dictionary, i: int) -> void:
	_world.world_seed = 31337 + i
	_world.village_cell = data.village
	_world.village_mode = data.mode
	_game.reset_run()
	_game.fish_run = str(_world.world_seed)
	_game.creative = data.creative
	_hero = load("res://scripts/entities/player.gd").new()
	_pal = _neighbour.create(_yard.neighbour_pos(CAMP))
	for node: Node2D in [_hero, _pal]:
		root.add_child(node)
		node.set_process(false)
		node.set_physics_process(false)
	_hero.quiet_finds = true
	_hero.global_position = _pal.global_position
	_game.player = _hero
	_game.local_player = _hero
	root.get_node("UI").player = _hero
	_world.yard_neighbour = _pal
	_steps = []
	_saved.clear()
	_step(["open"])
	if i == 0:
		# Быстрое E не стирает просьбу. С яблоком можно ответить сразу.
		_step(["press", 0.0])
		_step(["press", 2.875])
		_step(["press", 0.125])
		_step(["add", 2])
		_step(["press", 0.0])
		_step(["press", 2.875])
		_step(["press", 0.125])
		for k in _neighbour.TIPS.size() + 1:
			_step(["press", 3.0])
	else:
		# Даже если яблоко было с самого начала, при знакомстве его не берут.
		_step(["add", 2])
		_step(["talk"])
		if i == 1:
			_step(["stands", false])
			_step(["talk"])
			_step(["stands", true])
			_step(["save", 0])
		_step(["talk"])
		# Весь круг, дорога в Мурград и снова первая подсказка.
		for k in _neighbour.TIPS.size() + 2:
			_step(["talk"])
		if i == 1:
			_step(["save", 1])
			_step(["load", 1])
			_step(["talk"])
			# Вернулись до угощения. Яблоко вернулось, а кошелёк помнит награду.
			_step(["load", 0])
			_step(["talk"])
	data.merge({"camp": CAMP, "run": _game.fish_run, "steps": _steps})
	_game.player = null
	_game.local_player = null
	root.get_node("UI").player = null
	_world.yard_neighbour = null
	_hero.free()
	_pal.free()


func _stands(on: bool) -> void:
	for h: int in _yard.STAND_H:
		var c: Vector2i = _yard.at(CAMP, 0, h)
		_world.set_tile_raw(c.x, c.y, IDs.T.BARK if on else IDs.T.AIR)
	_world.yard_recount()


func _note(text: String, _color: Color) -> void:
	_last_note = text


func _step(op: Array) -> void:
	var line := ""
	var note := ""
	match op[0]:
		"add":
			_hero.inv.add(IDs.I.APPLE, op[1])
		"stands":
			_stands(op[1])
		"press":
			_pal._process(op[1])
			_last_note = ""
			_hero._talk_to(_hero._village_target(_hero.global_position))
			note = _last_note
			if note != "":
				line = _pal.say_text
		"talk":
			var reply: String = _game.village_talk(_hero, _village.NEIGHBOUR)
			if reply != "":
				line = _words.shown(reply)
				note = _words.shown(_village.note_pack(_village.NEIGHBOUR, reply))
		"save":
			_saved[op[1]] = var_to_bytes([_game.save_state(), _hero.save_state()])
		"load":
			var saved: Array = bytes_to_var(_saved[op[1]])
			_game.reset_run()
			_game.load_state(saved[0])
			_hero.load_state(saved[1])
	_steps.append({"op": op, "state": _game.neighbour_state, "apples": _hero.inv.count_of(IDs.I.APPLE),
			"fish": _game.wallet(), "marker": _neighbour.marker_for(_hero.inv),
			"line": line, "note": note, "say_t": _pal.say_t})
