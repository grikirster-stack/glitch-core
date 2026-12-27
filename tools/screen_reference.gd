extends SceneTree
## Шрифт и команды светового экрана в одиночной игре, без тиков лучей.
## python -B tools/engine_check.py screen

const OUTPUT := "res://engine/target/screen.bin"

var _screen: GDScript
var _machines: Dictionary
var _cases: Array = []
var _steps: Array


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_screen = load("res://scripts/machines/light_screen.gd")
	_machines = root.get_node("World").machines
	var data := _font()
	_single()
	_board()
	_limit()
	data["cases"] = _cases
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	print("Экран — %d знаков, %d табло" % [data["glyphs"].size(), _cases.size()])
	quit(0 if ok else 1)


func _font() -> Dictionary:
	var chars: String = _screen.CHARS
	var glyphs: Array = []
	var letters: Array = []
	for i in chars.length():
		var dots: PackedByteArray = _screen.glyph(i)
		glyphs.append(Array(dots))
		letters.append(_screen.letter(dots))
	var keys := chars
	for variants: String in _screen.FOLD:
		keys += variants
	var fold: Array = []
	for ch in keys + keys.to_lower() + "#☃":
		fold.append([ch, _screen.index_of(ch)])
	return {"chars": chars, "tables": [_screen.TABLES[0], _screen.TABLES[1]],
			"glyphs": glyphs, "letters": letters, "fold": fold}


func _add(cell: Vector2i) -> Node2D:
	var s: Node2D = _screen.new()
	s.cell = cell
	_machines[cell] = s
	root.add_child(s)
	return s


func _start(cells: Array) -> void:
	_steps = []
	_cases.append({"cells": cells, "steps": _steps})
	for cell: Vector2i in cells:
		_add(cell)


func _remove(cell: Vector2i) -> void:
	var s: Node2D = _machines[cell]
	_machines.erase(cell)
	s.free()


func _finish() -> void:
	for cell: Vector2i in _cases.back()["cells"]:
		_remove(cell)


func _record(cell: Vector2i, op: Array = ["read"], note := "") -> void:
	var s: Node2D = _machines[cell]
	var group: Array = []
	for other: Node2D in s.group():
		group.append({"cell": other.cell, "record": other.save_state(), "letter": _screen.letter(other.dots)})
	_steps.append({"cell": cell, "op": op, "note": note, "head": s.head().cell,
			"place": s.place(), "text": s.text("\n"), "group": group})


func _cmd(cell: Vector2i, act: int, arg: int) -> void:
	var note: String = _machines[cell].net_cmd(null, act, arg)
	_record(cell, ["cmd", act, arg], note)


func _reload(cell: Vector2i, saved: Dictionary) -> void:
	_remove(cell)
	var s := _add(cell)
	s.load_state(saved)
	_record(cell, ["load", saved])


func _single() -> void:
	var c := Vector2i(12, 8)
	_start([c])
	_record(c)
	for i in _screen.CHARS.length():
		_cmd(c, _screen.ACT_CHAR, i)
	_cmd(c, _screen.ACT_CHAR, -1)
	_cmd(c, _screen.ACT_CHAR, _screen.CHARS.length())
	# Низ не мешает узнать букву, лишняя точка в верхнем ряду мешает.
	_cmd(c, _screen.ACT_CHAR, 0)
	_cmd(c, _screen.ACT_ROW + 7, 255)
	_cmd(c, _screen.ACT_DOT, 64)
	_cmd(c, _screen.ACT_DOT, 0)
	_cmd(c, _screen.ACT_CLEAR, 0)
	for i in 64:
		_cmd(c, _screen.ACT_DOT, 64 + i)
	for i in [0, 7, 8, 31, 32, 63]:
		_cmd(c, _screen.ACT_DOT, i)
	for y in 8:
		_cmd(c, _screen.ACT_ROW + y, (1 << y) | 256)
	for color in 8:
		_cmd(c, _screen.ACT_COLOR, color)
	_cmd(c, _screen.ACT_ABC, 1)
	_reload(c, _machines[c].save_state())
	var saved: Dictionary = _machines[c].save_state()
	saved.merge({"dots": [-1, 0, 1, 128, 255, 256, 511, 12], "color": 10, "abc": 2, "cursor": 150}, true)
	_reload(c, saved)
	saved = _machines[c].save_state()
	saved.merge({"dots": [1, 2], "color": -1, "abc": 3, "cursor": -1}, true)
	_reload(c, saved)
	_finish()


func _board() -> void:
	var a := Vector2i(10, 5)
	var b := Vector2i(11, 5)
	var c := Vector2i(11, 6)
	var d := Vector2i(12, 6)
	var e := Vector2i(13, 5)  # Касается только углом.
	_start([d, e, c, a, b])
	_record(d)
	_cmd(e, _screen.ACT_CHAR, _screen.index_of("♥"))
	_cmd(c, _screen.ACT_CURSOR, 0)
	_cmd(a, _screen.ACT_CHAR, _screen.index_of("Ё"))
	_cmd(b, _screen.ACT_CHAR, _screen.index_of("A"))
	_cmd(c, _screen.ACT_CHAR, _screen.index_of("3"))
	_cmd(d, _screen.ACT_CHAR, _screen.index_of("Z"))
	_cmd(d, _screen.ACT_CHAR, _screen.index_of("!"))
	_cmd(b, _screen.ACT_COLOR, 8 + 4)
	_cmd(c, _screen.ACT_COLOR, 2)
	_cmd(d, _screen.ACT_ABC, 1)
	_reload(a, _machines[a].save_state())
	_cmd(c, _screen.ACT_CLEAR, 0)
	_cmd(d, _screen.ACT_CURSOR, 0)
	_cmd(b, _screen.ACT_CLEAR, 1)
	_record(e)
	_finish()


func _limit() -> void:
	# Группа собирается от выбранной клетки, сортируется уже после отсечения.
	var cells: Array = []
	for x in 65:
		cells.append(Vector2i(x + 10, 8))
		cells.append(Vector2i(x + 10, 7))
	_start(cells)
	_record(cells.front())
	_cmd(cells[64], _screen.ACT_COLOR, 8 + 3)
	_record(cells.back())
	_finish()
