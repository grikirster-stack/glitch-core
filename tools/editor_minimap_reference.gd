extends SceneTree
## Миникарта мастерской. _map_img — рабочий буфер RGBA8, fresh — публикация
## нового круга. Постройки панель рисует поверх текстуры по World.machines.

const OUTPUT := "res://engine/target/editor_minimap.bin"

var _world: Node
var _ed: Node2D
var _panel: Control
var _frames: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := root.get_node("Game")
	game.creative = true
	game.scenario_mode = true
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(31337)
	game.voyage.reset()
	game.voyage.home_seed = _world.world_seed
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	scene.add_child(hero)
	hero.set_physics_process(false)
	hero.global_position = _world.spawn_point
	game.player = hero
	var save: GDScript = load("res://scripts/core/save.gd")
	var data := {"seed": _world.world_seed, "save": save.encode(save.gather())}
	game.editing = true
	hero.set_editing(true)
	_ed = load("res://scripts/world/map_editor.gd").new()
	scene.add_child(_ed)
	_ed.active = true
	_panel = load("res://scripts/ui/editor_panel.gd").new()
	scene.add_child(_panel)
	_panel.show_panel(_ed)
	var ok := _play()
	data["frames"] = _frames
	data["views"] = [_view(Vector2(1280, 720), false), _view(Vector2(1280, 720), true),
			_view(Vector2(480, 900), true)]
	_panel.hide_panel()
	_ed.active = false
	game.editing = false
	game.player = null
	_panel.free()
	_ed.free()
	hero.free()
	if not ok:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	ok = file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _play() -> bool:
	# Полость в сплошной породе, на чётной клетке первого прохода.
	var depth := 0
	for y in range(100, 170, 2):
		if _world.get_tile(24, y) == IDs.T.STONE and not _world.machines.has(Vector2i(24, y)):
			depth = y
			break
	if depth == 0:
		printerr("Не нашли породу для полости")
		return false
	var base := load("res://scripts/machines/machine_base.gd")
	# Нечётные координаты пропускаются. Клетки 30 и 32 попадают в разные
	# порции. Блок за спиной прохода станет виден только на следующем круге.
	var ops := [
		["tick", 1], ["tick", 9], ["tick", 9], ["tick", 1],
		["tile", 24, depth, IDs.T.AIR], ["tile", 30, 8, IDs.T.STONE],
		["tile", 31, 8, IDs.T.GLASS], ["tile", 30, 9, IDs.T.COPPER_ORE],
		["tile", 32, 8, IDs.T.WATER], ["tile", 638, 10, IDs.T.LAVA],
		["place", 18, 9, "Mirror"], ["tick", 1], ["tile", 30, 8, IDs.T.GLASS],
		["place", 631, 10, "Chest"], ["tick", 1], ["erase", 18, 9],
		["tick", 17], ["tick", 1], ["tick", 1], ["tick", 19],
	]
	for op: Array in ops:
		var ok := true
		if op[0] == "tick":
			for _i in op[1]:
				_panel._tick_map()
		else:
			var c := Vector2i(op[1], op[2])
			match op[0]:
				"tile":
					ok = _ed.paint_tile(c, op[3])
				"place":
					ok = _ed.place_item(c, base.machine_item_id(op[3]))
				"erase":
					ok = _ed.erase_cell(c)
			_ed._finish_stroke()
		if not ok:
			printerr("Не изменили карту на шаге ", op)
			return false
		_frames.append({"op": op, "col": _panel._map_col, "fresh": _panel._map_fresh,
				"rgba": _panel._map_img.get_data(), "cells": _world.machines.keys()})
		_panel._map_fresh = false
	return true


func _view(size: Vector2, touch: bool) -> Dictionary:
	var ui := root.get_node("UI")
	ui.ui_scale = 1.0
	ui.force_canvas = size
	ui.touch_on = touch
	ui.place_full(_panel, ui.editor_scale() / ui.ui_scale)
	_panel.show_panel(_ed)
	_ed.jump_to(Vector2.ZERO)
	var r: Rect2 = _panel.screen_rects()["map"]
	var mid := r.get_center()
	var far := r.end + Vector2(70, 50)
	var ops := [
		["press", mid], ["drag", r.position + r.size * Vector2(0.27, 0.81)],
		["drag", Vector2(r.position.x - 12, mid.y)], ["drag", far],
		["drag", r.position - Vector2(8, 4)], ["lift"], ["drag", mid],
		["press", r.end], ["press", r.position], ["drag", r.end], ["lift"],
		["press", r.end - Vector2(1, 1)], ["lift"], ["drag", r.position],
	]
	var steps: Array = []
	for op: Array in ops:
		var used := false
		match op[0]:
			"press":
				used = _panel.press_at(op[1])
			"drag":
				_panel.drag_at(op[1])
			"lift":
				_panel.release()
		steps.append({"op": op, "used": used, "grab": _panel._grab == "map", "center": _ed.cam_pos})
	return {"size": size, "touch": touch, "rect": [r.position, r.size], "steps": steps}
