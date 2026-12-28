extends SceneTree
## Показ в Мурграде. Житель сам замечает наряд, благодарит и открывает схему.
## FashionShow и Atelier читают и пишут один профиль ConfigFile в памяти.

const OUTPUT := "res://engine/target/fashion_show.bin"
const PROFILE := {
	"extends RefCounted": "extends RefCounted\nstatic var _reference",
	"Profile.fetch(": "_reference._fetch(", "Profile.store(": "_reference._store(",
	"Profile.default_path()": '"memory://fashion"',
}

class Hero:
	var chest := PackedByteArray()

var _show: GDScript
var _book: GDScript
var _profile := ""
var _npcs: Array = []
var _hero := Hero.new()
var _cases: Array = []
var _steps: Array = []
var _biome := "meadow"
var _notes: Array = []
var _fanfare := false


func _fetch(cfg: ConfigFile, _file: String) -> Error:
	return OK if _profile.is_empty() else cfg.parse(_profile)


func _store(cfg: ConfigFile, _file: String) -> Error:
	_profile = cfg.encode_to_text()
	return OK


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _sound(key: String, _db: float) -> void:
	_fanfare = key == "fanfare"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_show = recorder.open("res://scripts/core/fashion_show.gd", PROFILE)
	_book = recorder.open("res://scripts/core/atelier.gd", PROFILE)
	_show._reference = self
	_book._reference = self
	var village: GDScript = load("res://scripts/world/village.gd")
	var cat: GDScript = recorder.open("res://scripts/entities/village_cat.gd", {
		"extends Node2D": "extends Node2D\nvar sample: Dictionary = {}",
		"FashionShow.": "sample.show.", "Atelier.unlock_world_guide(": "sample.book.unlock_world_guide(",
		"Village.biome": "sample.biome", "World.village_npcs": "sample.npcs",
		"Game.creative": "sample.creative", "Game.day_number": "sample.day",
		"Game.notify(": "sample.log._hear(", "Sfx.play(": "sample.log._sound(",
	})
	for i in village.count():
		var npc = cat.new()
		npc.index = i
		root.add_child(npc)
		npc.set_process(false)
		_npcs.append(npc)
	var praise: Array = []
	for i in range(-1, _npcs.size() + 2):
		praise.append({"index": i, "name": village.shown_name(i), "praise": _show.praise(i)})
	var worlds: Array = []
	for biome: String in Atelier.WORLD_GUIDES.keys() + ["луна"]:
		worlds.append({"biome": biome, "fresh": _show.world_note(biome, true),
				"again": _show.world_note(biome, false)})
	var wears: Array = []
	for cells in [null, PackedByteArray(), _cloth(0), _cloth(1), _cloth(_show.MIN_CELLS - 1),
			_cloth(_show.MIN_CELLS), _cloth(_show.MIN_CELLS + 1), _cloth(56), _cloth(6, 32),
			_cloth(6, 55), _cloth(6, 57), Array(_cloth(6))]:
		wears.append({"cells": cells, "wears": _show.wears(cells)})
	var audience: Array = []
	for members: Array in [[], [0], [1], [1, 0, 2, 1, 3], [2, 3], [1, 1, 1, 1, 1, 1]]:
		audience.append({"members": members, "count": _audience(members)})
	_play()
	for npc in _npcs:
		npc.free()
	var data := {
		"min_cells": _show.MIN_CELLS, "see": _show.SEE, "wears": wears,
		"audience": audience, "praise": praise, "worlds": worlds, "cases": _cases,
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


func _cloth(n: int, length: int = Atelier.CELLS) -> PackedByteArray:
	var cells := PackedByteArray()
	cells.resize(length)
	for i in n:
		cells[length - i - 1] = 1 + i % 15
	return cells


## 0 — пустая ссылка, 1 — житель, 2 — уже уходит, 3 — удалён.
func _audience(members: Array) -> int:
	var nodes: Array = []
	for status in members:
		if status == 0:
			nodes.append(null)
			continue
		var node := Node.new()
		nodes.append(node)
		if status == 2:
			root.add_child(node)
			node.queue_free()
		elif status == 3:
			node.free()
	var count: int = _show.audience(nodes)
	for i in members.size():
		if members[i] == 1:
			nodes[i].free()
	return count


func _start(initial: Dictionary, biome: String) -> void:
	var cfg := ConfigFile.new()
	for key: String in initial:
		cfg.set_value(Atelier.SECTION, key, initial[key])
	_store(cfg, "")
	_show.reset()
	_biome = biome
	_steps = []
	_cases.append({"initial": initial, "steps": _steps})
	_step(["open"])


func _step(op: Array, day: int = 1, cells: PackedByteArray = PackedByteArray(), distance: float = 0.0,
		inside: bool = false, creative: bool = false) -> void:
	_notes = []
	_fanfare = false
	var say := ""
	match op[0]:
		"open": pass
		"reset": _show.reset()
		"add": _show.add_thanks(op[1])
		"visit":
			var npc = _npcs[op[1]]
			npc.sample = {"show": _show, "book": _book, "npcs": _npcs, "day": day,
					"biome": _biome, "creative": creative, "log": self}
			npc._at_home_inside = inside
			npc.say_text = ""
			_hero.chest = cells
			npc._outfit_notice(_hero, Vector2(distance, 0.0))
			say = npc.say_text
	_steps.append({
		"op": op, "biome": _biome, "day": day, "cells": cells, "distance": distance,
		"inside": inside, "creative": creative, "all": _show.audience(_npcs),
		"seen": _show.seen_on(day), "previous": _show.seen_on(day - 1),
		"thanks": _show.thanks(), "world_guides": _book.world_guides(),
		"say": say, "notes": _notes, "fanfare": _fanfare,
	})


func _play() -> void:
	var exact := _cloth(_show.MIN_CELLS)
	var heart := Atelier.guide_cells(0)
	_start({}, "snow")
	_step(["visit", 0], 1, _cloth(_show.MIN_CELLS - 1))
	_step(["visit", 0], 1, exact, _show.SEE + 0.125)
	_step(["visit", 0], 1, exact, 12.0, true)
	_step(["visit", 0], 1, exact, 12.0, false, true)
	_step(["visit", 0], 1, exact, _show.SEE)
	_step(["visit", 0], 1, heart, 12.0)
	for i in range(1, _npcs.size()):
		_step(["visit", i], 1, heart, 12.0)
	for i in range(_npcs.size() - 1, -1, -1):
		_step(["visit", i], 2, exact)
	_step(["reset"], 2)
	_step(["visit", 0], 2, heart)
	# В каждом новом мире та же смена, а память зрителей своя. Схемы и счёт общие.
	_start({"thanks": 17, "world_guides": []}, "meadow")
	for biome: String in Atelier.WORLD_GUIDES:
		_biome = biome
		_step(["reset"])
		for i in _npcs.size():
			_step(["visit", i], 1, heart)
	_start({"thanks": -7, "world_guides": ["city", "city", "луна"]}, "city")
	_step(["add", -3])
	_step(["add", 0])
	_step(["add", 3])
	for i in _npcs.size():
		_step(["visit", i], 1, exact)
	_start({"thanks": "99"}, "forest")
	_step(["add", 2])
	_step(["add", -1])
