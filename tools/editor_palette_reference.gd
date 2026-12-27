extends SceneTree
## Палитра и быстрый ряд мастерской (ADR-037). Вкладки даёт EditorPalette,
## состояние после каждого нажатия снимаем с настоящего MapEditor.

const OUTPUT := "res://engine/target/editor_palette.bin"
const ALBUM := [
	{"id": 42, "title": "Дом у ели"},
	{"id": 7, "title": "Мост"},
	{"id": 103, "title": "Теплица № 2"},
]

var _game: Node
var _palette: GDScript
var _editor: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_game = root.get_node("Game")
	_game.creative = true
	TranslationServer.set_locale("ru")
	_palette = load("res://scripts/core/editor_palette.gd")
	_editor = load("res://scripts/world/map_editor.gd")
	var world := root.get_node("World")
	var biomes := load("res://scripts/world/biomes.gd")
	var sketches := load("res://scripts/core/sketches.gd")
	# Подменяем только кэш, чтобы Sketches.all() не читал альбом с диска.
	var old_cache: Array = sketches._cache
	var old_path: String = sketches._cache_path
	sketches._cache_path = sketches.path()
	var lands: Array = []
	for i in biomes.ORDER.size():
		world.biome = biomes.ORDER[i]
		sketches._cache = ALBUM if i == 0 else []
		var tabs := _tabs()
		var cases := [_case({}, _actions(tabs))]
		if i == 0:
			cases.append_array(_saved_cases())
		lands.append({"biome": i, "sketches": sketches.all(), "tabs": tabs, "cases": cases})
	sketches._cache = old_cache
	sketches._cache_path = old_path
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(lands))
	var ok := file.get_error() == OK
	file.close()
	print("Палитра редактора — %d краёв в %s" % [lands.size(), OUTPUT])
	quit(0 if ok else 1)


func _tabs() -> Array:
	var tabs: Array = _palette.tabs()
	for tab: Dictionary in tabs:
		tab["icon"] = _palette.to_pair(tab["icon"])
		var brushes: Array = []
		for b: Dictionary in _palette.brushes(tab["id"]):
			brushes.append({"pair": _palette.to_pair(b), "name": _palette.name_of(b),
					"seed": _palette.is_seed(b), "sheath": _palette.sheath_code(b),
					"machine": _palette.is_machine(b)})
		tab["brushes"] = brushes
	return tabs


func _actions(tabs: Array) -> Array:
	var ops := [["select", 8], ["tool", 1], ["size", 1], ["pick", ["tile", IDs.T.GRASS]],
			["tool", 2], ["size", 2], ["pick", ["tile", IDs.T.DOOR_OPEN]],
			["tool", 3], ["size", -1], ["tool", 3], ["density"], ["restore"]]
	for tab: Dictionary in tabs:
		for b: Dictionary in tab["brushes"]:
			ops.append(["pick", b["pair"]])
	ops.append_array([["tool", 4], ["select", -1], ["select", 9]])
	for pair in [["tile", 0], ["tile", -1], ["tile", 9999], ["item", IDs.I.STONE],
			["seed_dna", IDs.I.CHEST], ["mark", 3], ["sketch", 0], ["sketch", 9999], ["other", 1]]:
		ops.append(["pick", pair])
	ops.append_array([["pick", ["mark", 2]], ["tool", 99], ["select", 0], ["size", 99],
			["tool", -1], ["size", -99], ["restore"]])
	return ops


func _saved_cases() -> Array:
	# Повторы, пустые ячейки, пропавший набросок, лишний десятый слот и размеры между ступенями.
	var stone := ["tile", IDs.T.STONE]
	var quick := [stone, ["sketch", 42], [], stone, ["sketch", 9999], ["mark", 0],
			["item", IDs.I.CHEST], ["seed_dna", IDs.I.SEED_APPLE], ["mark", 1], ["sketch", 7]]
	return [
		_case({"quick": quick, "sel": 10, "tool": 8, "sizes": [2, 4, 6, 8, 99], "density": 7},
				[["select", 4], ["select", 3], ["pick", stone], ["tool", 2], ["select", 1],
				["tool", 3], ["pick", ["sketch", 7]], ["select", 2], ["restore"]]),
		_case({"quick": [[], ["tile", 0]], "sel": -1, "tool": -2, "sizes": [9], "density": -1},
				[["tool", 1], ["select", 8], ["pick", stone], ["restore"]]),
		_case({"quick": [], "sizes": [-1, 3, 5, 7, 9]}, [["tool", 3], ["tool", 3], ["restore"]]),
	]


func _case(saved: Dictionary, actions: Array) -> Dictionary:
	_game.editor_state = saved.duplicate(true)
	var ed: Node2D = _editor.new()
	ed._fill_quick([])
	var steps: Array = []
	for op: Array in [["open"]] + actions:
		match op[0]:
			"open", "restore":
				if op[0] == "restore":
					_game.editor_state = ed.state()
				ed._restore(Vector2.ZERO)
			"pick":
				ed.pick(_palette.from_pair(op[1]))
			"select":
				ed.select_quick(op[1])
			"tool":
				ed.set_tool(op[1])
			"size":
				ed.step_size(op[1])
			"density":
				ed.step_density()
		var state: Dictionary = ed.state()
		for key in ["x", "y", "zoom"]:
			state.erase(key)
		steps.append({"op": op, "state": state, "tool_name": _editor.TOOL_NAMES[ed.tool],
				"size": ed.size(), "chance": _editor.DENSITIES[ed.density]})
	ed.free()
	return {"saved": saved, "steps": steps}
