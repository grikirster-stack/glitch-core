extends SceneTree
## Кадр «призрак схемы для всей команды» (docs/logic.md, «Что дальше», п. 2):
## слева — копия призрака товарища (золотистая рамка, «Аня строит «Автодверь» · осталось 2»,
## огонёк и кнопка уже стоят), справа — свой призрак котика (голубая рамка) —
## docs/img/shots/team_ghost.png. Список призраков команды подаётся так, как его шлёт хост
## (GhostPlan.set_team), без сети.
##
## Классы с автозагрузками (GhostPlan, SchemeBook) в --script заранее не компилируются —
## скрипты берутся через load().
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/team_ghost_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/team_ghost.png"
const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var world: Node = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("team_ghost_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_boot.call_deferred()


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("team_ghost_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	world = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	await _frames(30)
	var o: Vector2i = Vector2i(world.W / 2 - 60, 12)
	for x in range(o.x - 6, o.x + 24):
		for y in range(o.y - 6, o.y + 3):
			world.set_tile(x, y, IDs.T.AIR)
		world.set_tile(x, o.y + 1, IDs.T.STONE)
	var book = ui.get("schemes")
	var gp: GDScript = load("res://scripts/world/ghost_plan.gd")
	var door: Dictionary = book.PAGES[0]
	var plate: Dictionary = book.PAGES[1]
	# Товарищ Аня поставила «Автодверь»: огонёк и кнопка уже на местах.
	_put("Ember", o, 0)
	_put("Button", o + Vector2i(2, 0), 0)
	gp.set_team([{"peer": 2, "nick": "Аня", "title": door["title"], "anchor": [o.x, o.y], "cells": door["cells"]}])
	# Свой призрак котика — справа.
	gp.start(plate, o + Vector2i(12, 0))
	var player: Node2D = current_scene.get("player")
	if player != null:
		player.global_position = world.cell_to_world(o + Vector2i(8, 0)) + Vector2(0.0, -4.0)
		player.set("facing", -1)
		# Новая игра начинается показом двора (ViewZoom.intro): четыре секунды общий план
		# сам пишет зум камеры — для кадра его обрываем.
		var vz = player.get("view_zoom")
		if vz != null:
			vz.skip_intro()
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			# Обе подписи целиком: от левого края копии Ани до конца подписи своего призрака.
			cam.zoom = Vector2(3.3, 3.3)
			cam.global_position = world.cell_to_world(o) + Vector2(160.0, -20.0)
			cam.reset_smoothing()
	var hud: Node = ui.get("hud")
	if hud != null:
		hud.set("notes", [])
		hud.visible = false
	await _frames(40)
	var copy = gp.team.get(2)
	var left: int = copy.pending() if copy != null else -1
	var e1: int = _save(OUT)
	gp.stop()
	gp.team_reset()
	print("team_ghost_shot: %s (%d), у копии Ани осталось %d" % [OUT, e1, left])
	quit(0 if e1 == OK and left == 2 else 1)


func _save(out: String) -> int:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return img.save_png(path)


func _put(kind: String, cell: Vector2i, dir: int):
	var mb: GDScript = load("res://scripts/machines/machine_base.gd")
	world.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not mb.place_machine(kind, cell):
		return null
	var m = world.machines[cell]
	m.dir = dir
	m._on_turned()
	if m.has_method("add_coal"):
		m.add_coal(4)
	return m


func _frames(n: int) -> void:
	for i in n:
		await process_frame
