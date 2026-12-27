extends SceneTree
## Колокольчик и сон Пушка у Большого дерева без стука из пролога.
## python -B tools/engine_check.py yard_bell
##
## Непрерывная серия кадров. solid — высоты твёрдых клеток в столбце
## крыльца относительно home (плюс вниз). Сначала два _process(dt), затем
## при ring звон. Рисунок в локальных координатах от основания столбика.

const OUTPUT := "res://engine/target/yard_bell.bin"
const BELL := "res://scripts/entities/yard_bell.gd"
const CAMP := Vector2i(180, 80)


class Drawing:
	var rectangles: Array = []
	var pivot: Vector2
	var angle: float
	var transform := Transform2D.IDENTITY

	func draw_set_transform(at: Vector2, turn: float, scale: Vector2) -> void:
		assert(scale == Vector2.ONE)
		transform = Transform2D(turn, at)
		if at != Vector2.ZERO:
			pivot = at
			angle = turn

	func draw_rect(r: Rect2, color: Color) -> void:
		var a := r.position
		var b := r.end
		rectangles.append([transform * a, transform * Vector2(b.x, a.y),
				transform * b, transform * Vector2(a.x, b.y), color])


var _world: Node
var _yard: GDScript
var _bell_type: GDScript
var _neighbour_type: GDScript
var _hero: Node2D
var _bell: Node2D
var _neighbour: Node2D
var _picture: Node2D
var _pen := Drawing.new()
var _home: Vector2i
var _name: String
var _solid: Array = []
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_world = root.get_node("World")
	_world.beacon_cell = CAMP
	_world.tiles.resize(_world.W * _world.H)
	_world.tiles.fill(IDs.T.AIR)
	_yard = load("res://scripts/world/home_yard.gd")
	_bell_type = load(BELL)
	_neighbour_type = load("res://scripts/entities/yard_neighbour.gd")
	var village: GDScript = load("res://scripts/world/village.gd")
	_name = village.shown_name(village.NEIGHBOUR)
	_home = _yard.at(CAMP, _yard.NEIGHBOUR_X, _yard.NEIGHBOUR_H)
	_hero = load("res://scripts/entities/player.gd").new()
	_neighbour = _neighbour_type.create(_yard.neighbour_pos(CAMP))
	_bell = _bell_type.create(_yard.bell_pos(CAMP))
	for node: Node2D in [_hero, _neighbour, _bell]:
		root.add_child(node)
		node.set_process(false)
		node.set_physics_process(false)
	var ui := root.get_node("UI")
	ui.player = _hero
	_world.yard_neighbour = _neighbour
	_world.yard_bell = _bell
	# near и ring используют настоящие узлы мира. Копия нужна только для перехвата _draw.
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	Recorder.pen = _pen
	_picture = Recorder.open_node(BELL, {
		"World.yard_bell != self": "World.yard_bell != Pen.me(self)",
		"Game.knock.gift_waits()": "false",
	}).new()
	_column([1])
	_ringing()
	_notice()
	_perches()
	Recorder.pen = null
	ui.player = null
	_world.yard_neighbour = null
	_world.yard_bell = null
	for node: Node2D in [_picture, _neighbour, _bell, _hero]:
		node.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Колокольчик и Пушок — %d кадров" % _steps.size())
	quit(0 if ok else 1)


func _ringing() -> void:
	var c: Vector2 = _bell.bell_center()
	_tick(c + Vector2(28.125, 0), 0.0)
	_tick(c + Vector2(28, 0), 0.0, true)
	_tick(c + Vector2(-27.875, 0), 0.125)
	_tick(c + Vector2(0, -28), 0.125, true)
	# Без дерева маятник продолжает идти, время реплики останавливается.
	_tick(c, 0.25, false, false)
	_tick(c + Vector2(0, 28.125), 0.125)
	_tick(c + Vector2(-28, 0), 0.125)
	for i in 12:
		_tick(c, 0.125)
	# До конца реплики осталась 1/8 с. Сначала звон без ответа, потом с ответом.
	_tick(c, 5.875, true)
	_tick(c, 0.125, true)
	for i in 16:
		_tick(c, 0.5)
	# Полсекунды дрёмы прошло в кадре исчезновения облачка.
	_tick(c, 5.375)
	_tick(c, 0.125)


func _notice() -> void:
	var at: Vector2 = _neighbour.global_position
	for dx in [-72.0, -71.875, -64.0, -63.875, 0.0, 63.875, 64.0, 71.875, 72.0]:
		_tick(at + Vector2(dx, 0), 1.0 / 60.0)
	_tick(at + Vector2(0, -72), 5.75)
	_tick(at + Vector2(0, -63), 0.125)
	_tick(at, 0.25, false, false)
	_tick(at + Vector2(-5, 0), 0.125)


func _column(solid: Array) -> void:
	for dy in _solid:
		_world.set_tile_raw(_home.x, _home.y + int(dy), IDs.T.AIR)
	_solid = solid
	for dy in _solid:
		_world.set_tile_raw(_home.x, _home.y + int(dy), IDs.T.PLANKS)


func _perches() -> void:
	var away: Vector2 = _bell.bell_center()
	_tick(away, 0.5)
	# Опора пропала. Снизу дальше, но сначала ищем там. На поиск отведён такт в полсекунды.
	_column([-1, 7])
	_tick(away, 0.25)
	_tick(away, 0.25)
	# Крыльцо заложено — приоритет у свободной клетки выше.
	# По обе стороны проверяем последнюю допустимую клетку и следующую за ней.
	for solid in [[-2, -1, 0, 2], [41], [42], [-39], [-40], [], [1]]:
		_column(solid)
		_tick(away, 0.5)


func _tick(hero: Vector2, dt: float, ring := false, stands := true) -> void:
	for h: int in _yard.STAND_H:
		var c: Vector2i = _yard.at(CAMP, 0, h)
		_world.set_tile_raw(c.x, c.y, IDs.T.BARK if stands else IDs.T.AIR)
	_world.yard_recount()
	_hero.global_position = hero
	_neighbour._process(dt)
	_bell._process(dt)
	var near: bool = _bell_type.near(hero) == _bell
	assert(not ring or near)
	var replied: bool = _bell.ring() if ring else false
	_pen.rectangles = []
	_picture._swing_t = _bell._swing_t
	_picture._draw()
	assert(_pen.transform == Transform2D.IDENTITY and not _pen.rectangles.is_empty())
	_steps.append({"camp": CAMP, "solid": _solid, "stands": stands, "hero": hero, "dt": dt, "ring": ring,
			"at": _bell.position, "center": _bell.bell_center(), "near": near, "visible": _bell.visible,
			"replied": replied, "rings": _bell.rings, "swing": _bell._swing_t,
			"pivot": _pen.pivot, "angle": _pen.angle, "draw": _pen.rectangles,
			"home": _home, "perch": _neighbour_type.perch_cell(_home), "pos": _neighbour.position,
			"shown": _neighbour.visible, "awake": _neighbour.awake, "show_name": _neighbour.show_name,
			"name": _name, "facing": _neighbour.facing, "breath": _neighbour.breath,
			"say": _neighbour.say_text, "say_t": _neighbour.say_t})
