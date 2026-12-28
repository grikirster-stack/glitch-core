extends SceneTree
## Каждый шаг — одно действие настоящего AtelierEditor и конец мазка.
## Файл профиля заменён строкой ConfigFile в памяти. Покупок нет.

const OUTPUT := "res://engine/target/atelier_edit.bin"
const PROFILE := "memory://atelier"
const MEMORY := """
extends RefCounted
static var _text: String = ""

static func _fetch(cfg: ConfigFile, _path_name: String) -> Error:
	return OK if _text.is_empty() else cfg.parse(_text)

static func _store(cfg: ConfigFile, _path_name: String) -> Error:
	_text = cfg.encode_to_text()
	return OK
"""

var _book: GDScript
var _panel: GDScript
var _cases: Array = []
var _valid := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_book = recorder.open("res://scripts/core/atelier.gd", {
		"extends RefCounted": MEMORY,
		"Profile.fetch(": "_fetch(", "Profile.store(": "_store(",
	})
	_panel = recorder.open("res://scripts/ui/atelier_editor.gd", {
		"extends Control": "extends Control\nvar _book: GDScript",
		"Atelier.read": "_book.read", "Atelier.write": "_book.write",
		"Atelier.wear(": "_book.wear(",
		"Atelier.hat_threads_here(": "_book.hat_threads_here(",
		"Atelier.threads_here(": "_book.threads_here(",
	})
	_play()
	if not _valid or _cases.is_empty():
		printerr("Рисунок на холсте и в профиле разошёлся")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes({"cases": _cases}))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _case(initial: Dictionary, actions: Array) -> void:
	var cfg := ConfigFile.new()
	for key: String in initial:
		cfg.set_value(Atelier.SECTION, key, initial[key])
	_book._store(cfg, PROFILE)
	var editor = _panel.new()
	editor._book = _book
	var steps: Array = []
	for op: Array in [["open"]] + actions:
		match op[0]:
			"open": editor.load_profile(PROFILE)
			"paint": editor.paint_cell(op[1], op[2])
			"hat": editor.set_hat_mode(op[1])
			"wear": editor.wear(op[1])
			"clear": editor.clear_all()
			_: _valid = false
		editor.commit()
		var worn: Vector2i = _book.outfit_state(PROFILE)
		var wardrobe: Array = []
		for cells in _book.wardrobe(PROFILE):
			wardrobe.append(Atelier.encode(cells))
		var chest := Atelier.encode(editor.chest_now())
		var hat := Atelier.encode_hat(editor.hat_now())
		if wardrobe[worn.y] != chest or Atelier.encode_hat(_book.read_hat(PROFILE)) != hat:
			_valid = false
		var used := Atelier.used(editor.cells)
		steps.append({
			"op": op, "chest": chest, "hat": hat, "wardrobe": wardrobe,
			"outfits": worn.x, "outfit": worn.y, "spools": _book.spools(PROFILE),
			"total": _book.threads(PROFILE), "here": editor.threads_total,
			"used": used, "free": maxi(0, editor.threads_total - used),
			"hat_mode": editor.hat_mode, "note": editor.last_note,
		})
	editor.free()
	_cases.append({"initial": initial, "steps": steps})


func _play() -> void:
	# Нитки кончились. Перекрашивать, распарывать и переносить нитку на шапку можно.
	var first: Array = []
	for i in Atelier.GIFT:
		first.append(["paint", i, i + 1])
	_case({}, first + [
		["paint", 55, 15], ["paint", 0, 1], ["paint", 0, 15], ["paint", 3, 0],
		["hat", true], ["paint", 31, 14], ["paint", 0, 1], ["hat", true],
		["paint", 32, 1], ["paint", -1, 0], ["paint", 31, 16], ["paint", 31, -1],
		["hat", false], ["clear"], ["paint", 55, 15], ["paint", 56, 1],
		["hat", true], ["clear"], ["open"],
	])
	# Запись chest главнее wardrobe. Наряд можно сменить, пока на экране шапка.
	var a := "AB" + "0".repeat(54)
	var b := "0".repeat(54) + "cc"
	var cap := "E" + "0".repeat(31)
	_case({"outfits": 3, "outfit": 1, "wardrobe": [a, "f".repeat(56), b],
			"chest": "4" + "0".repeat(55), "hat": cap, "spools": 0}, [
		["paint", 12, 9], ["wear", 2], ["paint", 3, 5], ["hat", true],
		["wear", 0], ["paint", 1, 1], ["paint", 0, 0], ["wear", 1],
		["hat", false], ["paint", 4, 12], ["wear", -1], ["wear", 3], ["wear", 1],
		["clear"], ["wear", 0], ["wear", 2], ["open"],
	])
	# Полные холсты, включая крайние клетки и все цвета.
	var full: Array = []
	for i in Atelier.CELLS:
		full.append(["paint", i, i % 15 + 1])
	full.append(["hat", true])
	for i in Atelier.HAT_CELLS:
		full.append(["paint", i, 15 - i % 15])
	_case({"spools": 10}, full + [["open"], ["clear"], ["hat", true], ["clear"]])
	# Старые и повреждённые записи, в том числе уже вышито больше доступного.
	_case({"outfits": 42, "outfit": 9, "spools": -4, "wardrobe": [a, false, ""],
			"chest": "D".repeat(56), "hat": "F".repeat(32)}, [
		["paint", 4, 3], ["paint", 5, 0], ["paint", 5, 1], ["wear", 1],
		["paint", 0, 7], ["hat", true], ["clear"], ["wear", 2],
		["hat", false], ["clear"], ["wear", 1], ["paint", 0, 7],
	])
	_case({"spools": "3", "outfits": true, "outfit": "1", "chest": 17,
			"hat": false, "wardrobe": a}, [["paint", 0, 1], ["wear", 1], ["open"]])
	_case({"outfits": 3, "outfit": -1, "wardrobe": [a, b + "0"],
			"chest": "0".repeat(55) + "x", "hat": "e".repeat(31)}, [["wear", 1], ["wear", 2]])
	_case({"outfits": 2, "wardrobe": [a, b], "hat": "z".repeat(32)},
			[["wear", 1], ["paint", 2, 4], ["wear", 0], ["open"]])
	_case({"outfits": 0, "chest": "0".repeat(56), "hat": "0".repeat(32)}, [["clear"]])
