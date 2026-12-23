extends SceneTree
## Кадр вылазки заводного котика (docs/adr/0034-neighbor-rivalry.md, «Заводной котик в ночной вражде»),
## телефон, интерфейс 150 %: docs/img/shots/farm_toy_heist.png — котик снимает рыбку у Снежка, пока
## красный замок погас, хозяин ждёт у края двора.
## С «--all» — ещё журнал вражды (user://toy_book.png) и страница схемы (user://toy_page.png).
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/farm_toy_heist_shot.gd -- --seed=31337

const OUT: String = "res://docs/img/shots/"
const HARD_LIMIT: float = 150.0
const FAR: int = 15
const HEIST_TAPE: int = 2

var _elapsed: float = 0.0
var _world: Node = null
var _player: Node2D = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("farm_toy_heist_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_toy_heist_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_world = root.get_node("World")
	var game: Node = root.get_node("Game")
	game.set("day_number", 12)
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
	root.get_node("Threat").set("last_raid_day", 12)
	for layer in ["_cross", "_build_fx", "_world_mark"]:
		if hud.get(layer) != null:
			(hud.get(layer) as CanvasItem).visible = false
	var fair: RefCounted = game.get("fair")
	fair.call("command", _player, 1)
	fair.get("sites").call("build_lock", 1)
	await _frames(30)
	var book: Dictionary = (fair.get("_yards") as Dictionary)[(fair.get("_members") as Dictionary).values()[0]]
	book["phase"] = load("res://scripts/world/neighbor_fair.gd").Phase.PLAY
	book["target"] = 1
	book["heist_told"] = true
	book["spy_day"] = 12
	var cell: Vector2i = (fair.get("sites").get("lots") as Dictionary)[1]
	var bank: Node2D = _world.machines.get(cell)
	bank.set("fish", 14)
	# Дорожка от пульта до двора: ровная земля, над ней пусто.
	for d in range(13, FAR + 5):
		for up in range(0, 6):
			_world.set_tile(cell.x - d, cell.y - up, IDs.T.AIR)
		_world.set_tile(cell.x - d, cell.y + 1, IDs.T.GRASS)
	load("res://scripts/machines/machine_base.gd").call("place_machine", "Clockwork", cell - Vector2i(FAR, 0))
	var con: Node2D = _world.machines.get(cell - Vector2i(FAR, 0))
	con.set("dir", 0)
	con.call("_on_turned")
	con.call("set_starter", HEIST_TAPE)
	# Котик и крючки ночью темны: два светлых кристалла над двором.
	for dx in [-4, 2]:
		_world.set_tile(cell.x + int(dx), cell.y - 3, IDs.T.LIGHT_CRYSTAL)
	var tile: float = float(_world.TILE)
	_player.set("vel", Vector2.ZERO)
	# Свет ночью считается вокруг героя: ждёт он не у пульта, а у края двора.
	_player.global_position = Vector2(float(cell.x - 10) * tile + 4.0, float(cell.y + 1) * tile - 11.0)
	_player.set("facing", 1)
	game.set("time_of_day", 0.85)
	await _frames(90)
	# Заводим в такт замку: первое «возьми» — на середину тёмной паузы. Не вышло — ещё раз.
	var heist: RefCounted = fair.get("heist")
	var took: bool = false
	for _try in 6:
		game.set("time_of_day", 0.85)
		(heist.get("runs") as Dictionary).clear()
		(heist.get("_toy_reds") as Dictionary).clear()
		for key in ["heists", "heist_day"]:
			book.erase(key)
		con.call("go_home")
		await _until(bank, false)
		await _until(bank, true)
		var began: int = Time.get_ticks_msec()
		await _until(bank, false)
		var half: float = float(Time.get_ticks_msec() - began) / 1000.0
		var eta: float = 0.2 + float(FAR - 1) * float(con.call("tick_time"))
		await create_timer(fposmod(half * 0.4 - eta, half * 2.0)).timeout
		hud.call("clear_notes")
		con.call("run")
		for _i in 900:
			await _frames(1)
			for run in (heist.get("runs") as Dictionary).values():
				took = took or int(run["n"]) > 0
			if took or int(con.get("state")) == 3:
				break
		if took:
			break
	_aim(cell)
	await _frames(8)
	var fine: bool = _save_to(OUT + "farm_toy_heist.png")
	print("farm_toy_heist_shot: взял %s · состояние %s · замок %s" % [took, con.get("state"), bank.get("locked")])
	if OS.get_cmdline_user_args().has("--all"):
		fair.call("publish")
		ui.call("open_farm_page")
		await _frames(20)
		_save_to("user://toy_book.png")
		ui.get("journal").call("close")
		var pages: Array = load("res://scripts/ui/scheme_book.gd").PAGES
		for i in pages.size():
			if String(pages[i]["title"]) == "Заводной лазутчик":
				ui.call("toggle_schemes", i)
		await _frames(20)
		_save_to("user://toy_page.png")
	quit(0 if fine and took else 1)


func _until(bank: Node2D, locked: bool) -> void:
	for _i in 600:
		if bool(bank.get("locked")) == locked:
			return
		await _frames(1)


func _aim(cell: Vector2i) -> void:
	var cam: Camera2D = _player.get("camera")
	cam.position_smoothing_enabled = false
	cam.zoom = Vector2(5.0, 5.0)
	cam.global_position = Vector2(cell - Vector2i(5, 0)) * float(_world.TILE) + Vector2(8.0, -4.0)
	cam.reset_smoothing()


func _save_to(where: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(where)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_toy_heist_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
