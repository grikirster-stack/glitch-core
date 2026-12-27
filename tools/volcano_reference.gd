extends SceneTree
## Вулкан Адского края. Время суток задаём отдельно от шага Volcano._process:
## извержение по расписанию следует часам, разбуженное взрывом — кадрам.
## В engine/target/volcano.bin записаны действия и снимки горы после каждого.
## python -B tools/engine_check.py volcano

const OUTPUT := "res://engine/target/volcano.bin"
const SEEDS := [31337, 4242, 12345]

var _game: Node
var _world: Node
var _save: GDScript
var _volcano: GDScript
var _v
var _area: Rect2i
var _steps: Array
var _glitch: GDScript
var _rects := PackedFloat32Array()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_save = load("res://scripts/core/save.gd")
	_volcano = load("res://scripts/world/volcano.gd")
	_glitch = load("res://scripts/ui/glitch_calm.gd")
	# Обе кисти настоящей горы направляем в запись до создания первого узла.
	_volcano.source_code = _volcano.source_code.replace("on.draw_rect(", "paint.call(on, ") \
			.replace("_fire.draw_rect(", "paint.call(_fire, ") + "\n\nvar paint: Callable\n"
	if _volcano.reload() != OK:
		printerr("Не собрался скрипт рисунка вулкана")
		quit(1)
		return
	_game.scenario_mode = true
	_volcano.in_scenario = true
	_world.blind = true
	root.get_node("Net").no_view = true
	root.get_node("Lore").quiet = true
	var cases: Array = []
	for number: int in SEEDS:
		_save._clear_world_nodes()
		_game.creative = false
		_game.voyage.home_seed = number
		_world.biome = "hell"
		_world.generate(number)
		_v = _world.volcano
		if _v == null:
			continue
		_v.paint = _paint
		_v._check()
		# Вся область потоков и фонтана, с запасом в пару клеток.
		var top := maxi(0, _v.peak - 10)
		_area = Rect2i(_v.cx - 24, top, 49, _v.base + 3 - top)
		_steps = []
		_schedule()
		_blasts()
		cases.append({"seed": number, "area": _area, "steps": _steps})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null or cases.size() < 2:
		printerr("Не удалось записать эталон вулкана, найдено гор: ", cases.size())
		quit(1)
		return
	file.store_buffer(var_to_bytes(cases))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _schedule() -> void:
	_time(3, -1.0)
	_time(4, -30.125)
	_time(4, -29.875)
	_time(4, -29.5)
	_time(4, -1.0)   # скачок часов прервал предупреждение
	_time(4, 0.125)   # второй попытки в тот же день нет
	# Крыша преграждает путь потоку. В озере пустота, камень и неполная клетка лавы.
	var roof: Array = []
	for dx in range(16, 23):
		roof.append(Vector2i(_v.cx + dx, _v.slope_y(16) - 5))
	_tiles(roof, IDs.T.ROOM_PANEL)
	var pool: Array = _v.pool_cells()
	_tiles([pool[0]], IDs.T.AIR)
	_tiles([pool[1]], IDs.T.STONE)
	_world.set_lava_level(pool[-1], 2)
	_record(["lava", pool[-1], 2])
	for age: float in [-29.875, -29.5, -12.0, -0.125]:
		_time(6, age)
	for i in 51:
		_time(6, 0.001 + 0.5 * i)
	for age: float in [37.5, 50.0, 64.999, 65.001]:
		_time(6, age)
	# По обе стороны порога пробки. Убрали один камень — день уже пропущен.
	var plug := ceili(pool.size() * 0.6)
	_tiles(pool.slice(0, plug - 1), IDs.T.STONE)
	_tiles([pool[plug - 1]], IDs.T.STONE)
	_time(8, -1.0)
	_tiles([pool[plug - 1]], IDs.T.AIR)
	_time(8, 0.125)


func _blasts() -> void:
	_time(9, -1.0)
	_tick(Balance.VOLCANO_REST)
	var at := Vector2i(_v.cx, _v.peak + 1)
	var outside := at + Vector2i(9, 0)
	var wall: Vector2i = _v.pool_cells()[0] + Vector2i.LEFT
	_tiles(_v.pool_cells(), IDs.T.STONE)
	_tiles([wall], IDs.T.AIR)
	_blast(outside, false)
	_blast(at, false)
	_tick(0.125)   # пролом затягивается до извержения
	_tick(7.875)
	_tick(7.5)
	_tick(17.5)
	_tick(40.0)
	_tiles([wall], IDs.T.AIR)
	_blast(at, false)   # во время отдыха стена чинится, гора спит
	_tick(0.25)
	_tick(Balance.VOLCANO_REST - 0.25)
	# В мастерской — только от взрыва. Атомный достаёт снаружи, но не чинит стенку.
	_game.creative = true
	_time(10, -1.0)
	_tiles([wall, _v.pool_cells()[0]], IDs.T.AIR)
	_blast(outside, true)
	_tick(0.125)
	_tick(2.0, true)
	_tick(7.875)
	_tick(25.0)
	_tick(40.0)
	# Снесли обе стороны кратера. Через секунду гора замечает разрушение.
	var broken: Array = []
	for x in range(_v.cx - 12, _v.cx + 13):
		for y in range(_v.peak, _v.peak + 9):
			broken.append(Vector2i(x, y))
	_tiles(broken, IDs.T.AIR)
	_tick(Balance.VOLCANO_REST)
	_blast(at, false)
	_game.creative = false
	_time(12, -1.0)


func _time(day: int, age: float) -> void:
	_game.day_number = day
	_game.time_of_day = _game.play_phase(Balance.VOLCANO_AT + age)
	_tick(0.125)


func _tick(dt: float, editing := false) -> void:
	_game.editing = editing
	_v._process(dt)
	_record(["tick", dt, _game.day_number, _game.time_of_day, _game.creative, editing])


func _blast(at: Vector2i, atomic: bool) -> void:
	_v.on_blast(at, 4, atomic)
	_record(["blast", at, 4, atomic])


func _tiles(cells: Array, tile: int) -> void:
	for c: Vector2i in cells:
		_world.set_tile(c.x, c.y, tile)
	_record(["tiles", cells, tile])


func _record(op: Array) -> void:
	var tiles := PackedByteArray()
	var lava := PackedByteArray()
	var hot := PackedByteArray()
	for y in range(_area.position.y, _area.end.y):
		var start: int = y * _world.W + _area.position.x
		tiles.append_array(_world.tiles.slice(start, start + _area.size.x))
		lava.append_array(_world.lava.slice(start, start + _area.size.x))
		if _v.phase == _volcano.Phase.ERUPT:
			for x in range(_area.position.x, _area.end.x):
				hot.append(int(_v._hot(Vector2i(x, y))))
	var drops: Array = []
	for item in _save._item_nodes():
		drops.append([item.item_id, item.count, item.global_position])
	_steps.append({"op": op, "alive": _v.alive, "standing": _v.standing(), "plugged": _v.plugged(),
			"phase": _v.phase, "key": _v.key, "blast": _v.by_blast, "age": _v.age, "heat": _volcano.heat(),
			"mouth": _v._mouth_y, "flows": _v._flows.duplicate(true), "lengths": [_v.flow_len(0), _v.flow_len(1)],
			"rocks": _v._rocks.duplicate(true), "drops": drops, "tiles": tiles, "lava": lava, "hot": hot})
	# Смена фазы, пробка, разрушение, несколько кадров полёта и остывания.
	var prev: Dictionary = _steps[-2] if _steps.size() > 1 else {}
	if prev.get("phase") != _v.phase or prev.get("alive") != _v.alive or prev.get("plugged") != _steps[-1]["plugged"] \
			or _v.phase == _volcano.Phase.COOL or (_v.phase == _volcano.Phase.ERUPT and _steps.size() % 5 == 0):
		_picture(_steps[-1])


func _paint(_node: Node2D, r: Rect2, c: Color) -> void:
	_rects.append_array([r.position.x, r.position.y, r.size.x, r.size.y, c.r, c.g, c.b, c.a])


func _picture(step: Dictionary) -> void:
	step["clock"] = _v._clock
	_rects = PackedFloat32Array()
	_v._draw()
	step["smoke"] = _rects
	var was: bool = _glitch.calm
	for calm: bool in [false, true]:
		_glitch.set_calm(calm)
		_rects = PackedFloat32Array()
		_v._on_fire_draw()
		step["calm" if calm else "fire"] = _rects
	_glitch.set_calm(was)
