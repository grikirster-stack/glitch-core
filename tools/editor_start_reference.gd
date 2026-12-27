extends SceneTree
## Блок «Старт» в мастерской (ADR-011, § 6). Как в сценарии editor_start,
## строим площадку над миром. В файл идут команды и состояние после каждой.

const OUTPUT := "res://engine/target/editor_start.bin"

var _world: Node
var _ed: Node2D
var _palette: GDScript
var _frames: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := root.get_node("Game")
	game.creative = true
	TranslationServer.set_locale("ru")
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	if not _world.machines.has(_world.camp_chest_cell):
		printerr("В лагере нет сундука для проверки старта")
		quit(1)
		return
	_palette = load("res://scripts/core/editor_palette.gd")
	_ed = load("res://scripts/world/map_editor.gd").new()
	_ed._fill_quick([])
	game.editing = true
	_ed.active = true
	_play()
	_ed.active = false
	game.editing = false
	_ed.free()
	if _world.start_cell != _world.NO_START or _world.spawn_point != _world.camp_spawn:
		printerr("Стирание старта не вернуло точку появления в лагерь")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_frames))
	var ok := file.get_error() == OK
	file.close()
	print("Старт в мастерской — %d шагов в %s" % [_frames.size(), OUTPUT])
	quit(0 if ok else 1)


func _play() -> void:
	var x := clampi(_world.beacon_cell.x + 50, 12, _world.W - 12)
	var y := 20
	_step(["finish"])
	for col in range(x - 5, x + 6):
		for row in [y - 1, y]:
			if _world.get_tile(col, row) != IDs.T.AIR:
				_step(["tile", col, row, IDs.T.AIR])
		_step(["tile", col, y + 1, IDs.T.STEEL])
	# Ноги в стене, низкий потолок, под лапами нет пола, клетка за краем мира.
	_step(["tile", x - 5, y, IDs.T.STONE])
	_step(["tile", x - 4, y - 1, IDs.T.STONE])
	_step(["tile", x - 3, y + 1, IDs.T.AIR])
	for col in [x - 5, x - 4, x - 3, -1, _world.W]:
		_tap(col, y)
	var chest: Vector2i = _world.camp_chest_cell
	_tap(chest.x, chest.y)
	# Горка и полублок под лапами, в клетке тела и над головой.
	for tile in [IDs.T.SNOW_HALF, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_RAMP_R]:
		for row in [y + 1, y, y - 1]:
			_step(["tile", x - 2, row, tile])
			_tap(x - 2, y)
			_step(["tile", x - 2, row, IDs.T.STEEL if row == y + 1 else IDs.T.AIR])
	# После отказа ведём кисть на свободную клетку. Ставит только нажатие.
	_step(["to", x - 3, y, 3, false, true])
	_step(["to", x, y, 3, false, false])
	_step(["finish"])
	_step(["to", x, y, 9, false, true])
	_step(["to", x + 3, y, 9, false, false])
	_step(["finish"])
	_step(["pipette", x, y])
	_step(["pipette", x + 3, y])
	_tap(x, y, 3)  # тот же старт — без нового шага
	_tap(x + 3, y, 3)
	_step(["undo"])
	_step(["to", x + 1, y, 1, false, true])
	_step(["cancel"])
	_step(["redo"])
	_step(["pipette", x, y])
	_step(["pipette", x + 3, y])
	# Один взмах захватывает и метку, и пол. Отмена возвращает оба.
	_tap(x + 3, y, 3, true)
	_step(["undo"])
	_step(["redo"])
	_step(["undo"])
	# Пипетка и ластик встречают сначала метку, затем лежащий под ней блок.
	_step(["tile", x + 3, y, IDs.T.WATER])
	_step(["pipette", x + 3, y])
	_tap(x + 3, y, 1, true)
	_step(["pipette", x + 3, y])
	_step(["undo"])
	_step(["pipette", x + 3, y])
	_tap(x + 3, y, 1, true)


func _tap(x: int, y: int, n := 1, erase := false) -> void:
	_step(["to", x, y, n, erase, true])
	_step(["finish"])


func _step(op: Array) -> void:
	var frame := {"op": op}
	match op[0]:
		"tile":
			_world.set_tile(op[1], op[2], op[3])
		"to", "pipette":
			var cell := Vector2i(op[1], op[2])
			frame["fits"] = _ed.start_fits(cell)
			if op[0] == "pipette":
				_ed.pick(_palette.tile(IDs.T.STONE))
				frame["brush"] = _palette.to_pair(_ed.brush()) if _ed.pipette(cell) else []
			else:
				_ed.pick(_palette.start())
				_ed.sizes[_ed.tool] = op[3]
				var before: String = _ed._stroke.get("denied", "")
				_ed._stroke_to(cell, op[4], op[5])
				var after: String = _ed._stroke.get("denied", "")
				frame["denied"] = after if after != before else ""
		"finish":
			_ed._finish_stroke()
		"cancel":
			_ed._cancel_stroke()
		"undo":
			_ed.undo()
		"redo":
			_ed.redo()
	frame.merge({"start": _world.start_cell, "spawn": _world.spawn_point, "camp": _world.camp_spawn,
			"undo": _ed._undo.size(), "redo": _ed._redo.size(), "strokes": _ed.strokes,
			"painted": _ed.painted, "erased": _ed.erased})
	_frames.append(frame)
