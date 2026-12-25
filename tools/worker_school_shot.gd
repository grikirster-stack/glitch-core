extends SceneTree
## Кадры «Учёба работников» (docs/workers.md, § 3 «Учёба»), телефон 1600×720, интерфейс 150 %:
##  * docs/img/shots/worker_school.png — двор: таблички учёных котиков со звёздами;
##  * docs/img/shots/worker_school_board.png — журнал, «Хозяйство»: строка «Научить»;
##  * docs/img/shots/yard_feast.png — праздник двора: салют над теми же верстаками.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/worker_school_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 120.0

var _elapsed: float = 0.0
var _world: Node = null
var _base: GDScript = null
var _player: Node2D = null
var _mid: int = 0
var _stand: int = 0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("worker_school_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("worker_school_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _put(kind: String, dx: int, dir: int = 0, dy: int = 0) -> Node:
	var c: Vector2i = Vector2i(_mid + dx, _stand + dy)
	_base.call("place_machine", kind, c)
	var m: Node = _world.machines.get(c)
	if m == null:
		push_error("worker_school_shot: не встало %s" % kind)
		return null
	m.set("dir", dir)
	if m.has_method("stamp"):
		m.call("stamp", _player)
	elif m.get("owner_uid") != null:
		m.set("owner_uid", int(_player.get("net_uid")) if _player.get("net_uid") != null else 0)
	return m


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("time_of_day", 0.3)
	game.set("help_hidden", true)
	game.set("game_time", 30.0)
	await _frames(8)
	_mid = int(_world.beacon_cell.x) - 48
	var row: int = int(_world.surface[_mid])
	_stand = row - 1
	for x in range(_mid - 52, _mid + 27):
		for y in range(row - 14, row):
			_world.set_tile(x, y, IDs.T.AIR)
		_world.set_tile(x, row, IDs.T.GRASS)
		for y in range(row + 1, row + 5):
			_world.set_tile(x, y, IDs.T.DIRT)
	for plant in _world.plants:
		if is_instance_valid(plant):
			(plant as Node2D).visible = false
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("invuln", 1.0e9)
	_player.global_position = Vector2(float((_mid - 7) * int(_world.TILE)) + 8.0, float(row * int(_world.TILE)) - 11.0)
	_player.set("vel", Vector2.ZERO)
	_base = load("res://scripts/machines/machine_base.gd")
	(_put("Pail", -5) as Node).set("fish", 28)
	(_put("Pail", -4) as Node).set("fish", 9)
	var chest: Node = _put("Chest", 2)
	chest.call("receive_item", IDs.I.SAND, 60)
	var stars: Array = [3, 2, 1]
	var spots: Array = [-2, 1, 4]
	var team: Array = []
	for i in 3:
		var bench: Node = _put("Bench", int(spots[i]))
		bench.set("sample", IDs.I.GLASS)
		bench.call("hire", _player, [9, 12, 4][i])
		bench.set("skill", stars[i])
		team.append(bench)
	var ui: Node = root.get_node("UI")
	var hud: Node = ui.get("hud")
	ui.call("set_ui_scale", 1.5, false)
	hud.call("clear_notes")
	hud.visible = false
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(5.0, 5.0)
	cam.global_position = Vector2(float(_mid * int(_world.TILE)) + 8.0, float(_stand * int(_world.TILE)) - 20.0)
	cam.reset_smoothing()
	for bench in team:
		print(bench.call("tag_name"))
	for dx in [-5, -4]:
		(_world.machines.get(Vector2i(_mid + dx, _stand)) as Node).set("_zone_t", 0.0)
	await _frames(120)
	var fine: bool = _save("worker_school.png")
	hud.visible = true
	hud.call("clear_notes")
	var journal: Node = ui.get("journal")
	journal.call("open")
	journal.set("page", "farm")   # JournalPanel.PAGE_FARM
	journal.call("refresh_board")
	await _frames(10)
	var at: int = -1
	for scroll in range(int(journal.call("farm_max_scroll")) + 1):
		journal.set("farm_scroll", scroll)
		for placed in journal.call("farm_placed"):
			var line: Dictionary = (journal.get("_farm_lines") as Array)[placed["i"]]
			if line["kind"] == "row" and ((line["row"] as Dictionary).get("action", {}) as Dictionary).has("teach"):
				at = scroll
		if at >= 0:
			break
	journal.set("farm_scroll", mini(at + 1, int(journal.call("farm_max_scroll"))) if at >= 0 else 0)
	journal.queue_redraw()
	await _frames(10)
	fine = _save("worker_school_board.png") and at >= 0 and fine
	# --- Праздник двора (YardFeast): десятый, ракет много.
	journal.call("close")
	hud.visible = false
	var farm: Dictionary = load("res://scripts/world/farm.gd").call("state", int(team[0].get("owner_uid")))
	farm["feasts"] = 9
	cam.zoom = Vector2.ONE * float(load("res://scripts/ui/view_zoom.gd").get_script_constant_map()["DEFAULT"])   # как у игрока: хлопки обязаны быть в кадре
	cam.reset_smoothing()
	var feast: Dictionary = load("res://scripts/world/yard_feast.gd").call("hold", _player)
	print("праздник: %s" % str(feast))
	await create_timer(3.4).timeout
	fine = _save("yard_feast.png") and bool(feast["ok"]) and fine
	quit(0 if fine else 1)


func _save(file: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(OUT + file)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("worker_school_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
