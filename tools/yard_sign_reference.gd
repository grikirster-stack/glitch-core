extends SceneTree
## Указатель Большого дерева. Записываем доски, приближение котика и рисунок
## в координатах столбика. Метрика для сверки — шесть пикселей на знак.
## python -B tools/engine_check.py yard_sign

const OUTPUT := "res://engine/target/yard_sign.bin"
const CAMP := Vector2i(180, 52)
## Смещение от столбика, время кадра, есть ли ствол. (84, 112) — ровно 140 px.
const TRACK := [
	[Vector2(141, 0), 0.1, true],
	[Vector2(-139.875, 0), 0.003, true],
	[Vector2(139, 0), 0.001, true],
	[Vector2(83.75, 112), 0.1, true],
	[Vector2(84, 112), 0.03, true],
	[Vector2.ZERO, 0.4, false],
	[Vector2.ZERO, 1.0 / 60.0, true],
	[Vector2(-32, 20), 0.4, true],
	[Vector2(-140, 0), 0.125, true],
	[Vector2(-141, 0), 0.5, false],
	[Vector2(0, -140), 0.1, true],
	[Vector2(0, -140.125), 0.3, true],
]


class Drawing:
	var current: Node2D
	var eye: Vector2
	var commands: Array = []

	func draw_rect(rect: Rect2, color: Color) -> void:
		commands.append(["rect", rect, color])

	func draw_colored_polygon(points: PackedVector2Array, color: Color) -> void:
		assert(points.size() == 3)
		commands.append(["tri", points[0], points[1], points[2], color])

	func draw_string(_font: Font, pos: Vector2, text: String, _align: int, _width: float, _size: int, color: Color) -> void:
		commands.append(["text", pos, text, color])


var _world: Node
var _yard: GDScript
var _sign: GDScript
var _drawn := Drawing.new()
var _cases: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_world = root.get_node("World")
	_world.beacon_cell = CAMP
	_world.tiles.resize(_world.W * _world.H)
	_world.tiles.fill(IDs.T.AIR)
	_yard = load("res://scripts/world/home_yard.gd")
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	Recorder.pen = _drawn
	# create должен создать экземпляр копии с перехватом draw_*, а не исходного класса.
	_sign = Recorder.open_node("res://scripts/entities/yard_signpost.gd", {
		"-> YardSignpost:": "-> Node2D:",
		"var s: YardSignpost = YardSignpost.new()": "var s = new()",
		"World.yard_signpost": "Pen.pen.current",
		"UI.eye()": "Pen.pen.eye",
		"font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x": "float(text.length() * 6)",
	})
	var at: Vector2 = _yard.signpost_pos(CAMP)
	var x: int = _world.world_to_cell(at).x
	var pond: Array = _yard.pond_lake(CAMP)
	# До середин обоих озёр 32 клетки. Лужа ближе, но стрелки к ней нет.
	var left := [x - 37, 10, 52, 4]
	var right := [x + 28, 9, 49, 3]
	var near := [x + 7, 4, 51, 2]
	for mode in [_world.V_SURFACE, _world.V_SKY, _world.V_DEEP]:
		_record(at, Vector2i(x - 64, 54), mode, [pond, left, right])
		_record(at, Vector2i(x + 64, 54), mode, [pond, right, left])
	_record(at, Vector2i(x, 54), _world.V_SURFACE, [pond])
	_record(at, Vector2i(-1, -1), _world.V_SKY, [left, near, right])
	_record(at, Vector2i(-1, -1), _world.V_DEEP, [[x - 6, 13, 51, 2]])
	_record(at, Vector2i(-1, -1), _world.V_SURFACE, [pond])
	Recorder.pen = null
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_cases))
	var ok := file.get_error() == OK
	file.close()
	print("Указатель двора — %d случаев по %d кадров" % [_cases.size(), TRACK.size()])
	quit(0 if ok else 1)


func _record(at: Vector2, village: Vector2i, mode: int, lakes: Array) -> void:
	_world.village_cell = village
	_world.village_mode = mode
	_world.lakes = lakes
	var sign: Node2D = _sign.create(at)
	_drawn.current = sign
	root.add_child(sign)
	sign.set_process(false)
	var lines: Array = []
	for board: Dictionary in sign.boards:
		lines.append(_sign.line_of(board))
	var steps: Array = []
	for frame: Array in TRACK:
		for height: int in _yard.STAND_H:
			var c: Vector2i = _yard.at(CAMP, 0, height)
			_world.set_tile_raw(c.x, c.y, IDs.T.BARK if frame[2] else IDs.T.AIR)
		_world.yard_recount()
		_drawn.eye = at + frame[0]
		_drawn.commands = []
		sign._process(frame[1])
		if sign.visible:
			sign._draw()
		steps.append({"eye": _drawn.eye, "stands": _world.yard_stands(), "dt": frame[1],
				"visible": sign.visible, "alpha": sign._alpha, "draw": _drawn.commands})
	_cases.append({"camp": CAMP, "at": sign.position, "village": village, "mode": mode,
			"lakes": lakes, "boards": sign.boards, "lines": lines, "steps": steps})
	_drawn.current = null
	sign.free()
