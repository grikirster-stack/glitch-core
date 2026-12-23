extends SceneTree
## Кадр тесного сада под землёй (docs/cats.md, «Тесный сад и грядки под землёй»), телефон, интерфейс
## 150 %: docs/img/shots/garden_levels.png — три этажа колосков и кустов вплотную, корзина с котиком
## на среднем этаже и сундук.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/garden_levels_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/garden_levels.png"
const HARD_LIMIT: float = 120.0
const TIERS: int = 3
const COLS: int = 6
const TIER_H: int = 3

var _elapsed: float = 0.0
var _world: Node = null
var _player: Node2D = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("garden_levels_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("garden_levels_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("day_number", 6)
	game.set("time_of_day", 0.3)
	game.set("help_hidden", true)
	game.set("game_time", 30.0)
	await _frames(8)
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	hud.set("quiet_card", true)
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	game.call("_ensure_flora")
	var x0: int = int((_world.get("beacon_cell") as Vector2i).x) + 30
	var y0: int = int(_world.get("surface")[x0]) + 14
	var low: int = y0 + 2 + (TIERS - 1) * TIER_H
	for x in range(x0 - 3, x0 + COLS + 8):
		for y in range(y0 - 3, low + 4):
			var open: bool = x >= x0 and x < x0 + COLS + 4 and y >= y0 and y < low
			_world.call("set_tile", x, y, IDs.T.AIR if open else IDs.T.STONE)
	var bad: int = 0
	for k in TIERS:
		var soil: int = y0 + 2 + k * TIER_H
		for i in COLS:
			_world.call("set_tile", x0 + i, soil, IDs.T.DIRT)
			var seed_id: int = IDs.I.SEED_BUSH if i % 3 == 2 else IDs.I.WHEAT
			if String(game.call("plant_seed", _player, seed_id, Vector2i(x0 + i, soil - 1))) != "":
				bad += 1
		# Фонарь — под полкой верхнего этажа: свет ложится на все клетки ряда.
		_world.call("set_tile", x0 - 1, soil - 2, IDs.T.LIGHT_CRYSTAL)
	var mid: int = y0 + 2 + TIER_H
	for dx in 2:
		_world.call("set_tile", x0 + COLS + dx, mid, IDs.T.PLANKS)
	_world.call("set_tile", x0 + COLS + 4, mid - 2, IDs.T.LIGHT_CRYSTAL)
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	base.call("place_machine", "Basket", Vector2i(x0 + COLS, mid - 1))
	base.call("place_machine", "Chest", Vector2i(x0 + COLS + 1, mid - 1))
	var basket: Node2D = (_world.get("machines") as Dictionary).get(Vector2i(x0 + COLS, mid - 1))
	basket.call("stamp", _player)
	game.set("game_time", 400.0)
	for _i in 12:
		game.call("_tick_flora", 15.0)
	basket.set("worker", 4)
	basket.set("paid_day", 6)
	_player.set("vel", Vector2.ZERO)
	var tile: float = float(_world.TILE)
	_player.global_position = Vector2(float(x0 + COLS + 2) * tile + 8.0, float(low) * tile - 11.0)
	_player.set("facing", -1)
	await _frames(100)
	hud.call("clear_notes")
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(4.0, 4.0)
	cam.global_position = Vector2(float(x0) + COLS * 0.5 + 1.5, float(y0) + 4.5) * tile
	cam.reset_smoothing()
	await _frames(8)
	var img: Image = root.get_texture().get_image()
	var err: int = img.save_png(ProjectSettings.globalize_path(OUT))
	print("garden_levels_shot: %s (%d), не посажено %d" % [OUT, err, bad])
	quit(0 if err == OK and bad == 0 else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
