extends SceneTree
## Карточка кратера и награда за первый подъём. Двигаем только героя и часы вулкана.
## Рыбки настоящие, в отдельном профиле процесса.

const OUTPUT := "res://engine/target/crater_goal.bin"
const SEEDS := [31337, 4242, 12345]

var _game: Node
var _world: Node
var _hero: Node2D
var _volcano: GDScript
var _v
var _steps: Array


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var profile: GDScript = load("res://scripts/core/profile.gd")
	if not TestEnv.tool_loop(self) or not TestEnv.active() or profile.default_path() != TestEnv.file(profile.PATH):
		printerr("Для проверки награды нужен отдельный тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_world.blind = true
	root.get_node("Net").no_view = true
	root.get_node("Lore").quiet = true
	_game.scenario_mode = true
	_game.fish_in_scenario = true
	_volcano = load("res://scripts/world/volcano.gd")
	_volcano.in_scenario = true
	var save: GDScript = load("res://scripts/core/save.gd")
	var cases: Array = []
	for number: int in SEEDS:
		save._clear_world_nodes()
		_game.voyage.home_seed = number
		_world.biome = "hell"
		_world.generate(number)
		_v = _world.volcano
		if _v == null:
			continue
		var cfg := ConfigFile.new()
		cfg.set_value("wallet", "fish", 0)
		if profile.store(cfg, profile.default_path()) != OK:
			printerr("Не записался тестовый кошелёк")
			quit(1)
			return
		_game.fish_run = str(number)
		_game.day_number = 1
		_game.volcano_seen = [17, number + 20]
		_hero = load("res://scripts/entities/player.gd").new()
		root.add_child(_hero)
		_hero.set_physics_process(false)
		_game.player = _hero
		_game.local_player = _hero
		_steps = []
		_walk(cases.size())
		cases.append({"seed": number, "steps": _steps})
		_game.player = null
		_game.local_player = null
		_hero.free()
	_game.fish_in_scenario = false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null or cases.size() < 2:
		printerr("Не удалось записать подъёмы к вулкану, найдено гор: ", cases.size())
		quit(1)
		return
	file.store_buffer(var_to_bytes(cases))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _walk(i: int) -> void:
	var before: Dictionary = _game.save_state()
	var top := Vector2i(_v.cx, _v.peak)
	var camp: Vector2 = _world.cell_to_world(Vector2i(_world.W / 2, _v.peak))
	_move(camp)
	_v.on_blast(top, 4, false)
	_move(camp, 0.5, "blast")
	_move(camp, 7.5)
	_move(camp, 65.0)
	# Снаружи каждой из границ, затем точно на углу. Проверка — раз в полсекунды.
	for gap: Vector2i in [Vector2i(-10, 0), Vector2i(10, 0), Vector2i(0, -11), Vector2i(0, 3)]:
		_move(_world.cell_to_world(top + gap))
	var corner: Vector2i = [Vector2i(-9, -10), Vector2i(9, 2), Vector2i(9, -10)][i]
	var edge: Vector2 = _world.cell_to_world(top + corner)
	_game.creative = true
	_move(edge, 0.5, "workshop")
	_game.creative = false
	_move(edge, 0.125, "early")
	_move(edge, 0.375, "edge")
	_move(camp)
	_move(_v.rim_at(), 0.5, "back")
	_open(_game.save_state(), "open")
	_move(_v.rim_at())
	# Старая запись мира ещё зовёт к кратеру. Кошелёк уже помнит выплату.
	_open(before, "rollback")
	_move(_v.rim_at(), 0.5, "again")
	_open(_game.save_state(), "reopen")
	_open(before, "rollback")
	for x in range(top.x - 12, top.x + 13):
		for y in range(top.y, top.y + 9):
			_world.set_tile(x, y, IDs.T.AIR)
	_move(edge, 1.0, "broken")


func _open(saved: Dictionary, op: String) -> void:
	_game.volcano_seen = []
	_game.load_state(saved)
	_v.visited = false
	_v.reset()
	_record(op, 0.0)


func _move(point: Vector2, dt := 0.5, op := "walk") -> void:
	_hero.global_position = point
	_v._process(dt)
	_record(op, dt)


func _record(op: String, dt: float) -> void:
	_steps.append({"op": op, "dt": dt, "at": _hero.global_position, "phase": _v.phase, "alive": _v.alive,
			"visited": _game.volcano_seen.has(0), "seen": _game.volcano_seen.duplicate(),
			"fish": _game.wallet(), "card": _volcano.card()})
