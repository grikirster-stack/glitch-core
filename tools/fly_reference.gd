extends SceneTree
## Полёт мастерской (ADR-011, ADR-037). Те же нажатия в обычной игре и в мастерской.
## python3 -B tools/engine_check.py fly

const OUTPUT := "res://engine/target/fly.bin"
const SEEDS := [31337, 4242, 12345]
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
const DT := 1.0 / 60.0

var _world: Node
var _game: Node
var _hero: Node2D
var _frames: Array


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_world.blind = true
	var worlds: Array = []
	for seed_value: int in SEEDS:
		_world._generate_terrain(seed_value)
		# На ровном полу между двух стен. Над головой — весь путь до границы камеры.
		var x := 30 + seed_value % 17
		var floor_y := 16 + seed_value % 3
		var tiles: PackedByteArray = _world.tiles
		tiles.fill(IDs.T.AIR)
		for i in range(x - 10, x + 11):
			tiles[floor_y * _world.W + i] = IDs.T.STONE
		for y in floor_y:
			tiles[y * _world.W + x - 10] = IDs.T.STONE
			tiles[y * _world.W + x + 10] = IDs.T.STONE
		_world.tiles = tiles
		var start: Vector2 = _world.cell_to_world(Vector2i(x, floor_y - 2))
		worlds.append({"seed": seed_value, "tiles": tiles, "start": start,
				"runs": [_run_keys(start, false), _run_keys(start, true)]})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(worlds))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _run_keys(start: Vector2, creative: bool) -> Dictionary:
	_game.creative = creative
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_game.player = _hero
	_hero.global_position = start
	_hero.auto_step = false
	_hero.test_input = {"keys": {}, "mouse": Vector2.ZERO, "mouse_buttons": {}}
	_frames = []
	_hold(16)
	# Два прыжка, диагональ, зависание, потолок, стена и посадка на S.
	_double_tap()
	_hold(12, [KEY_W, KEY_D])
	_hold(15)
	_hold(60, [KEY_W, KEY_SHIFT])
	_hold(35, [KEY_D, KEY_SHIFT])
	_hold(12, [KEY_A, KEY_W, KEY_S])
	_hold(20, [KEY_A, KEY_S, KEY_SHIFT])
	_hold(50, [KEY_S])
	_hold(12)
	# Двойное нажатие в воздухе выключает полёт, два далёких по времени — нет.
	_double_tap()
	_hold(5)
	_double_tap()
	_hold(65)
	_hold(1, [KEY_SPACE])
	_hold(22)
	_hold(1, [KEY_SPACE])
	_hold(60)
	# Кнопка телефона останавливает падение. Повтор той же команды ничего не меняет.
	_hold(1, [KEY_SPACE])
	_hold(25)
	_hold(6, [], 1)
	_hold(12, [KEY_W], 1)
	_hold(12)
	_hold(60, [], -1)
	_hold(1, [], -1)
	var ceiling: float = _hero.fly_ceiling()
	_game.player = null
	_hero.free()
	return {"creative": creative, "ceiling": ceiling, "frames": _frames}


func _double_tap() -> void:
	_hold(1, [KEY_SPACE])
	_hold(4)
	_hold(1, [KEY_SPACE])


func _hold(ticks: int, keys: Array = [], button: int = 0) -> void:
	var bits := 0
	for i in KEYS.size():
		_hero.test_input["keys"][KEYS[i]] = KEYS[i] in keys
		bits |= int(KEYS[i] in keys) << i
	for i in ticks:
		var before: bool = _hero.flying
		if button != 0:
			_hero.set_flying(button > 0)
		var changed: bool = _hero.flying != before
		_hero._physics_process(DT)
		_frames.append({"keys": bits, "button": button, "changed": changed,
				"pos": _hero.global_position, "vel": _hero.vel, "facing": _hero.facing,
				"ground": _hero.on_ground, "climbing": _hero.climbing, "flying": _hero.flying})
		button = 0
