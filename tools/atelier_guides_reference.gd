extends SceneTree
## Схемы ателье, оставшиеся клетки и порядок нарядов мира в меню.
## Только чтение и запись профиля подменены строкой ConfigFile в памяти.

const OUTPUT := "res://engine/target/atelier_guides.bin"
const PROFILE := "memory://atelier"
const MEMORY := """
extends RefCounted
static var _text: String = ""

static func _fetch(cfg: ConfigFile, _file: String) -> Error:
	return OK if _text.is_empty() else cfg.parse(_text)

static func _store(cfg: ConfigFile, _file: String) -> Error:
	_text = cfg.encode_to_text()
	return OK
"""

var _book: GDScript
var _left: Array = []
var _cases: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_book = recorder.open("res://scripts/core/atelier.gd", {
		"extends RefCounted": MEMORY,
		"Profile.fetch(": "_fetch(", "Profile.store(": "_store(",
	})
	var palette: Array = []
	for color: Color in Atelier.PALETTE:
		palette.append(color.to_rgba32())
	var chest: Array = []
	var hats: Array = []
	for k in range(-1, Atelier.guide_count() + 1):
		var cells := Atelier.guide_cells(k)
		chest.append({"index": k, "name": Atelier.guide_name(k),
				"title": Atelier.guide_title(k), "cells": cells})
		_samples(cells)
	for k in range(-1, Atelier.hat_guide_count() + 1):
		var cells := Atelier.hat_guide_cells(k)
		hats.append({"index": k, "title": Atelier.hat_guide_title(k), "cells": cells})
		_samples(cells)
	var worlds: Array = []
	for biome: String in Atelier.WORLD_GUIDES:
		var g: Dictionary = Atelier.WORLD_GUIDES[biome]
		var cells := Atelier.cells_of_guide(g)
		worlds.append({"biome": biome, "name": g["name"], "cells": cells})
		_samples(cells)
	# Ноль, точка, заглавные буквы, знаки вне палитры, короткие и лишние ряды.
	var custom: Array = []
	for rows: Array in [
		[], ["", "1", "..f"], ["01234567", "89abcdef", "ABCDEF.0", "ж1я2!3?f"],
		["123456789", "f", "a", "", "444", "......e", ".......9", "ffffffff"],
	]:
		var cells := Atelier.cells_of_guide({"rows": rows})
		custom.append({"rows": rows, "cells": cells})
		_samples(cells)
	_check(Atelier.blank(), PackedByteArray())
	_check(Atelier.blank(), Atelier.hat_guide_cells(0))
	_check(Atelier.hat_blank(), Atelier.guide_cells(0))
	_check(PackedByteArray([0, 0]), PackedByteArray([1, 2]))
	var reverse := Atelier.WORLD_GUIDES.keys()
	reverse.reverse()
	_case({}, ["луна", "snow", "snow"] + reverse)
	_case({"world_guides": ["bones", "unknown", "forest", "bones", 42, "snow"]},
			["bones", "meadow", "city", "Snow"])
	_case({"world_guides": "meadow"}, ["meadow", "meadow"])
	var data := {
		"palette": palette, "count": Atelier.guide_count(), "hat_count": Atelier.hat_guide_count(),
		"chest": chest, "hats": hats, "worlds": worlds, "custom": custom,
		"left": _left, "cases": _cases,
	}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не открыть ", OUTPUT, ": ", FileAccess.get_open_error())
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _check(cells: PackedByteArray, guide: PackedByteArray) -> void:
	_left.append({"cells": cells, "guide": guide, "left": Atelier.guide_left(cells, guide)})


func _samples(guide: PackedByteArray) -> void:
	var blank := PackedByteArray()
	blank.resize(guide.size())
	var extra := guide.duplicate()
	var mixed := guide.duplicate()
	for i in guide.size():
		if guide[i] == 0:
			extra[i] = 15
		elif i % 3 == 0:
			mixed[i] = 0
		elif i % 3 == 1:
			mixed[i] = guide[i] % 15 + 1
	_check(blank, guide)
	_check(guide, guide)
	_check(extra, guide)
	_check(mixed, guide)


func _case(initial: Dictionary, unlock: Array) -> void:
	var cfg := ConfigFile.new()
	for key: String in initial:
		cfg.set_value(Atelier.SECTION, key, initial[key])
	_book._store(cfg, PROFILE)
	var steps: Array = []
	for biome: String in [""] + unlock:
		var op := ["open"] if biome == "" else ["unlock", biome]
		var changed: bool = biome != "" and _book.unlock_world_guide(biome, PROFILE)
		var menu: Array = []
		for g: Dictionary in _book.menu_guides(PROFILE):
			menu.append({"name": g["name"], "cells": Atelier.cells_of_guide(g)})
		steps.append({"op": op, "changed": changed,
				"world_guides": _book.world_guides(PROFILE), "menu": menu})
	_cases.append({"initial": initial, "steps": steps})
