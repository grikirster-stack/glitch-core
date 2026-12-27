extends SceneTree
## Рамка мастерской. Геометрию проверяем на всём мире, заливку и историю —
## на участке неба от (0, 0). Между действиями мир не тикает.

const OUTPUT := "res://engine/target/editor_area.bin"
const WIDTH := 32
const HEIGHT := 28

var _game: Node
var _world: Node
var _ui: Node
var _ed: Node2D
var _palette: GDScript
var _first: int
var _steps: Array = []
var _note := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_game.creative = true
	_game.scenario_mode = true
	_ui = root.get_node("UI")
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	_first = _world.plants.size()
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	hero.nick = "Рыжик"
	hero.look = 3
	hero.set_chest(Atelier.guide_cells(0))
	_game.player = hero
	_game.editing = true
	hero.set_editing(true)
	_palette = load("res://scripts/core/editor_palette.gd")
	var editor: GDScript = load("res://scripts/world/map_editor.gd")
	_ed = editor.new()
	_ed._fill_quick([])
	_ed.set_tool(editor.Tool.AREA)
	_ed.active = true
	var dna := Dna.with_coat(hero.dna, Avatar.resolve(hero.look, Profile.Look.COLOR))
	var data := {"seed": _world.world_seed, "nick": hero.nick, "dna": dna, "width": WIDTH,
			"height": HEIGHT, "rects": _rects()}
	_game.connect("notification", _hear)
	var played := _play()
	_game.disconnect("notification", _hear)
	_ed.active = false
	_game.editing = false
	_game.player = null
	_ed.free()
	hero.free()
	if not played or dna == Dna.NONE:
		printerr("Не удалось проверить рощу и предел построек в рамке")
		quit(1)
		return
	data["steps"] = _steps
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _rects() -> Array:
	# Обе крайние клетки входят. Лишние строки обрезаются у дальнего края.
	var rows: Array = []
	for box in [[0, 0, 0, 0], [3, 5, 8, 8], [-15, -3, -1, -8], [660, 200, 640, 180],
			[-8, 4, 12, 4], [634, 177, 688, 201], [6, 250, 6, -7],
			[40, 30, 159, 129], [40, 30, 159, 130], [160, 30, 40, 130],
			[0, 0, 639, 179], [-30, 199, 681, -40]]:
		var a := Vector2i(box[0], box[1])
		var b := Vector2i(box[2], box[3])
		for ends in [[a, b], [b, a]]:
			var r: Rect2i = _ed.area_rect(ends[0], ends[1])
			rows.append([ends[0], ends[1], r.position, r.size])
	return rows


func _play() -> bool:
	# Пустую рамку и метки заливать нельзя. Для наброска нужен лишь его вид,
	# альбом игрока не открываем. Проверяем подсказку и для мыши, и для тача.
	for brush in [{}, _palette.start(), _palette.worker(), _palette.sketch(7)]:
		_area(brush, 2, 2, 4, 4)
	_area(_palette.sketch(7), 2, 2, 4, 4, false, true)
	_area(_palette.tile(IDs.T.VENT_GRATE), 6, 6, 3, 3)
	# Те же клетки перекрашиваем, затем снимаем за раз и фон, и содержимое.
	_area(_palette.tile(IDs.T.GLASS), 6, 6, -2, -3)
	_area(_palette.tile(IDs.T.CRYSTAL_BLOCK), 0, 0, 6, 6)
	_area(_palette.tile(IDs.T.CRYSTAL_BLOCK), 6, 6, 0, 0)
	_area(_palette.item(IDs.I.SHEATH), 0, 0, 17, 7)
	_area(_palette.item(IDs.I.PLANK_WALL), 3, 3, 13, 5)
	_area(_palette.tile(IDs.T.WATER), 9, 2, 10, 4)
	_area(_palette.tile(IDs.T.LAVA), 16, 5, 13, 4)
	_area(_palette.item(IDs.I.CHEST), 15, 5, 5, 3)
	_area(_palette.item(IDs.I.CHEST), 5, 3, 15, 5)
	_area(_palette.tile(IDs.T.STONE), 4, 4, 15, 4)
	_area(_palette.start(), 17, 7, 0, 0, true)
	_history("undo")
	_area(_palette.worker(), 0, 0, 2, 2)
	_history("redo")
	_area({}, 0, 0, 17, 7, true)
	# Два яруса. В каждом столбце сначала ищется нижняя подходящая клетка.
	_area(_palette.item(IDs.I.SEED_APPLE), 3, 15, 26, 22)
	_area(_palette.tile(IDs.T.GRASS), 3, 23, 26, 23)
	_area(_palette.tile(IDs.T.DIRT), 26, 18, 3, 18)
	_area(_palette.tile(IDs.T.STONE), 12, 21, 14, 21)
	if _area(_palette.seed_dna(IDs.I.SEED_SAKURA), 26, 22, 3, 15) == 0:
		return false
	_area(_palette.item(IDs.I.SEED_APPLE), 3, 15, 26, 22)
	_area(_palette.item(IDs.I.SEED_APPLE), 3, 15, 26, 22)
	_history("undo")
	_history("redo")
	_area(_palette.item(IDs.I.SHEATH), 3, 17, 26, 22)
	_area(_palette.tile(IDs.T.GLASS), 3, 22, 10, 22)
	_area({}, 26, 23, 3, 15, true)
	_history("undo")
	_history("redo")
	# 210 клеток. После первой заливки незаполненная часть должна остаться
	# справа в верхнем ряду. Следующая заливка заканчивает его.
	var lever: Dictionary = _palette.item(IDs.I.LEVER)
	if _area(lever, 24, 14, 4, 5) != 200:
		return false
	_history("undo")
	_history("redo")
	_area(lever, 4, 5, 24, 14)
	_area(lever, 4, 5, 24, 14)
	_area({}, 4, 5, 24, 14, true)
	_history("undo")
	_history("redo")
	return true


func _hear(text: String, _color: Color) -> void:
	_note = text


func _area(brush: Dictionary, x: int, y: int, u: int, v: int, clear := false, touch := false) -> int:
	var a := Vector2i(x, y)
	var b := Vector2i(u, v)
	_ui.touch_on = touch
	_ed.quick[0] = brush
	_ed.selection = _ed.area_rect(a, b)
	_ed.last_deny = ""
	_note = ""
	var n: int = _ed.area_clear() if clear else _ed.area_fill()
	_record(["area", _palette.to_pair(brush), a, b, clear, touch], n)
	return n


func _history(op: String) -> void:
	_ed.last_deny = ""
	_note = ""
	if op == "undo":
		_ed.undo()
	else:
		_ed.redo()
	_record([op], 0)


func _record(op: Array, n: int) -> void:
	var machines: Array = []
	for y in HEIGHT:
		for x in WIDTH:
			var m: Node = _world.machines.get(Vector2i(x, y))
			if m != null:
				machines.append([x, y, m.kind, m.dir])
	var plants: Array = []
	for i in range(_first, _world.plants.size()):
		var p: Node2D = _world.plants[i]
		var g: Vector2i = _world.world_to_cell(p.home_pos)
		plants.append([p.kind, g.x, g.y, p.born, p.alive, _game.flora[i], p.dna, p.by])
	_steps.append({"op": op, "n": n, "denied": _ed.last_deny, "note": _note,
			"tiles": _crop(_world.tiles), "fluid": _crop(_world.fluid),
			"lava": _crop(_world.lava), "sheath": _crop(_world.sheath),
			"machines": machines, "plants": plants, "undo": _ed._undo.size(), "redo": _ed._redo.size(),
			"strokes": _ed.strokes, "painted": _ed.painted, "erased": _ed.erased})


func _crop(layer: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	for y in HEIGHT:
		var i: int = y * _world.W
		data.append_array(layer.slice(i, i + WIDTH))
	return data
