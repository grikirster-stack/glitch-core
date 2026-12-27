extends SceneTree
## Мазки мастерской (ADR-011). Снимаем четыре слоя в левом верхнем углу
## после каждого события указателя, в том числе до завершения мазка.

const OUTPUT := "res://engine/target/editor_strokes.bin"
const WIDTH := 40
const HEIGHT := 30

var _world: Node
var _ed: Node2D
var _palette: GDScript
var _frames: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := root.get_node("Game")
	game.creative = true
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	_palette = load("res://scripts/core/editor_palette.gd")
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	# Как при входе в редактор, но без камеры и героя. Весь опыт идёт без тиков.
	game.editing = true
	_ed.active = true
	_world.fluid_pushed = Callable(_ed, "_note_pushed")
	_play()
	_more()
	_world.fluid_pushed = Callable()
	game.editing = false
	_ed.active = false
	_ed.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_frames))
	var ok := file.get_error() == OK
	file.close()
	print("Мазки редактора — %d шагов в %s" % [_frames.size(), OUTPUT])
	quit(0 if ok else 1)


func _play() -> void:
	var stone := ["tile", IDs.T.STONE]
	var glass := ["tile", IDs.T.GLASS]
	var dirt := ["tile", IDs.T.DIRT]
	_step(["finish"])
	_step(["undo"])
	_step(["redo"])
	_drag([], 1, [[4, 4], [6, 4]])
	_drag(stone, 1, [[3, 3], [3, 3]], true)
	# Вода из середины уходит вверх, влево, вправо и вниз. Одна порция — плёнка в AIR.
	_drag(["tile", IDs.T.WATER], 1, [[14, 19], [16, 19]])
	for op in [["water", 15, 18, 6], ["water", 14, 19, 7], ["water", 16, 19, 5],
			["water", 10, 18, 1]]:
		_step(op)
	_drag(stone, 1, [[15, 19]], false, "cancel")
	_drag(stone, 1, [[15, 19]])
	_step(["undo"])
	_drag(stone, 1, [[14, 19], [16, 19]], false, "cancel")
	_step(["redo"])
	_drag(stone, 1, [[10, 18]], true)
	_step(["undo"])
	_step(["redo"])
	# Смена тайла сбрасывает лаву. Отмена возвращает и неполные клетки.
	_drag(["tile", IDs.T.LAVA], 1, [[28, 18], [24, 18]])
	_step(["lava", 25, 18, 1])
	_step(["lava", 26, 18, 3])
	_drag(dirt, 3, [[26, 18]])
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	_drag(stone, 1, [[24, 18], [28, 18]], true, "cancel")
	# Фон под породой. Ластик проходит туда и обратно, снимая за мазок лишь один слой.
	_drag(["item", IDs.I.SHEATH], 3, [[4, 6], [16, 6]])
	_drag(["item", IDs.I.PLANK_WALL], 1, [[6, 6], [13, 6]])
	_drag(stone, 3, [[6, 6], [13, 6]])
	_drag(stone, 3, [[6, 6], [13, 6], [6, 6]], true)
	_drag(stone, 3, [[13, 6], [6, 6]], true)
	_step(["undo"])
	_step(["undo"])
	_step(["redo"])
	# Мазок без изменений не сбрасывает повтор, настоящий сбрасывает.
	_drag(stone, 1, [[35, 4]], true)
	_step(["redo"])
	_step(["undo"])
	_drag(glass, 1, [[35, 4]])
	_step(["redo"])
	# Выход за границу, половинные шаги и служебная клетка NO_CELL.
	_drag(glass, 3, [[-3, 2], [3, -1], [0, 0], [-1, -1], [8, 2]])
	_drag(dirt, 5, [[-2, -2], [1, 4]], false, "cancel")
	for n in [1, 3, 5, 7, 9]:
		# Быстрый проход одной прямой, затем два отдельных нажатия с паузой.
		_drag(stone, n, [[6, 11], [32, 24]])
		_drag(dirt, n, [[31, 5], [28, 11], [28, 11]])
		_drag(glass, n, [[23, 24], [17, 7], [5, 13]])
		_drag(glass, n, [[27, 21], [10, 9], [27, 21]], true)
		_step(["undo"])
		_step(["redo"])
	# Отмена во время рисования сначала завершает мазок.
	_drag(glass, 1, [[36, 1], [36, 9]], false, "undo")
	_step(["redo"])


func _drag(pair: Array, n: int, points: Array, erase := false, end := "finish") -> void:
	for i in points.size():
		_step(["to", pair, n, points[i][0], points[i][1], erase, i == 0])
	_step([end])


func _step(op: Array) -> void:
	match op[0]:
		"to":
			_ed.quick[0] = _palette.from_pair(op[1])
			_ed.sizes[_ed.tool] = op[2]
			_ed._stroke_to(Vector2i(op[3], op[4]), op[5], op[6])
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
		"water":
			_world.set_fluid(Vector2i(op[1], op[2]), op[3])
		"lava":
			_world.set_lava_level(Vector2i(op[1], op[2]), op[3])
	_frames.append({"op": op, "tiles": _crop(_world.tiles), "fluid": _crop(_world.fluid),
			"lava": _crop(_world.lava), "sheath": _crop(_world.sheath), "undo": _ed._undo.size(),
			"redo": _ed._redo.size(), "strokes": _ed.strokes, "painted": _ed.painted, "erased": _ed.erased})


func _crop(layer: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	for y in HEIGHT:
		var start: int = y * _world.W
		data.append_array(layer.slice(start, start + WIDTH))
	return data


## Ещё 200 жестов с постоянным сидом и проход за границу истории.
func _more() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var kinds := [["tile", IDs.T.STONE], ["tile", IDs.T.GLASS], ["tile", IDs.T.GRASS],
		["tile", IDs.T.WATER], ["tile", IDs.T.LAVA], ["tile", IDs.T.SAND],
		["item", IDs.I.PLANK_WALL], ["item", IDs.I.SHEATH]]
	for i in 200:
		var points := []
		for j in rng.randi_range(1,4):
			points.append([rng.randi_range(-6,33),rng.randi_range(-6,24)])
		_drag(kinds[rng.randi_range(0,7)], rng.randi_range(0,4)*2+1, points, i%4==0, "cancel" if i%7==3 else "finish")
		if i%6==4:
			_step(["undo"])
			_step(["undo"])
			_step(["redo"])
	for i in 45:
		_step(["undo"])
	for i in 45:
		_step(["redo"])
