extends SceneTree
## Кадры переклички (docs/adr/0039-answer-me.md, глава 4; RollCall):
##  * roll_call.png — ночь, сигнал ушёл: огоньки Первой семёрки слетаются к ядру, последний называет себя;
##  * roll_call_sings.png — все замолчали, и первым запел тот, кто только повторял;
##  * roll_call_eighth.png — «А кто восьмой?» — звезда над котиком игрока;
##  * roll_call_sky.png — телескоп: семь огоньков вокруг пустого места, посередине новый мир;
##  * roll_call_journal.png — журнал: огонёк у письма того, кто отозвался.
##
## Headless не рисует. Окно за экраном; телефон — «--phone», кадры с окончанием _phone:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/roll_call_shot.gd -- --seed=4242 [--out=папка] [--phone] [--day]

const HARD_LIMIT: float = 150.0
const SLOT: String = "roll_call_shot"
const NICK: String = "Мурка"

var _out: String = "res://docs/img/shots/"
var _phone: bool = false
var _hour: float = 0.93
var _elapsed: float = 0.0
var _game: Node = null
var _world: Node = null
var _tech: Node = null
var _ui: Node = null
var _player: Node2D = null
var _fx: GDScript = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("roll_call_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
		elif a == "--phone":
			_phone = true
		elif a == "--day":
			_hour = 0.3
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
		push_error("roll_call_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_tech = root.get_node("Tech")
	_ui = root.get_node("UI")
	current_scene.set("scenario_mode", true)
	_game.set("scenario_mode", true)
	_game.set("help_hidden", true)
	_game.set("game_time", 90.0)
	(load("res://scripts/core/save.gd") as GDScript).set("slot", SLOT)
	await _frames(8)
	if _phone:
		_ui.set("touch_on", true)
		_ui.call("set_ui_scale", 2.5, false)
	_player = current_scene.get("player")
	_player.get("view_zoom").call("skip_intro")
	_player.set("look", Profile.DEFAULT_LOOK)
	_player.set("nick", NICK)
	_player.set("invuln", 1.0e9)
	_player.set("test_input", {"keys": {}, "mouse": Vector2(-10000.0, -10000.0), "mouse_buttons": {}})   # рамки цели в кадре нет
	var rules: GDScript = load("res://scripts/world/roll_call.gd")
	_fx = load("res://scripts/entities/roll_call_fx.gd")
	rules.set("staged", true)
	_stage()
	await _frames(60)
	# Письма: четверо отзываются, трое молчат.
	_fold([0, 1, 3, 4])
	_names(3)
	var fine: bool = await _shoot("roll_call", 1, 4, 24)
	_fold(range(7))
	_names(6)
	fine = await _shoot("roll_call_sings", 6, 1, 8) and fine
	fine = await _shoot("roll_call_eighth", 9, 0, 80) and fine
	_fx.call("stop")
	fine = await _sky() and fine
	# Самая полная страница журнала — письмо котика с двойником: подпись и приписка.
	var role: String = String((root.get_node("Lore").get("impostor") as Dictionary)["role"])
	var journal: Node = _ui.get("journal")
	journal.call("open")
	journal.set("selected", 9 + ((load("res://scripts/core/seven_letters.gd") as GDScript).get("ROLES") as Array).find(role))
	await _frames(10)
	fine = _save("roll_call_journal") and fine
	quit(0 if fine else 1)


## Поляна с ядром, шесть дуг горят; котик рядом.
func _stage() -> void:
	var camp: Vector2i = _world.get("beacon_cell")
	var cell: Vector2i = camp + Vector2i(24, 0)
	var floor_y: int = int((_world.get("surface") as Array)[cell.x])
	cell.y = floor_y - 1
	for x in range(cell.x - 3, cell.x + 4):
		for y in range(floor_y - 8, floor_y):
			_world.call("set_tile", x, y, 0)
		_world.call("set_tile", x, floor_y, _world.call("get_tile", cell.x, floor_y))
	(load("res://scripts/machines/machine_base.gd") as GDScript).call("place_machine", "RainbowCore", cell)
	for color in [1, 2, 4, 3, 6, 5]:
		_game.call("core_feed", color)
	_game.set("time_of_day", _hour)
	_player.global_position = (_world.call("cell_to_world", cell) as Vector2) + Vector2(38.0, -3.0)
	_player.set("vel", Vector2.ZERO)
	_player.set("facing", -1)
	(_player.get("camera") as Camera2D).reset_smoothing()


func _fold(lands: Array) -> void:
	var letters: GDScript = load("res://scripts/core/seven_letters.gd")
	var pages: Array = []
	for land in lands:
		for part in 3:
			pages.append(letters.call("page", land, part))
	_tech.set("read_chapters", pages)


func _names(words: int) -> void:
	var song: RefCounted = _game.get("star_song")
	song.call("load_state", {"color": 5, "beats": 2, "worked": 0x1FE}, false)
	for i in words:
		var mask: int = [2, 4, 3, 6, 1, 7][i]
		song.call("learn", i + 1, mask, (song.get_script() as GDScript).call("compose", mask, 5, 2))


## Послать сигнал, прокрутить до события what (номер k) и снять через hold кадров.
func _shoot(shot: String, what: int, k: int, hold: int = 14) -> bool:
	var hud: Node = _ui.get("hud")
	hud.call("clear_notes")
	_game.set("time_of_day", _hour)
	_game.call("_signal_finish")
	var fx: Node = _fx.get("live")
	if fx == null:
		push_error("roll_call_shot: перекличка не началась")
		return false
	for i in 2000:
		var struck: int = int(fx.get("struck"))
		if struck > 0:
			var step: Array = (fx.get("score") as Array)[struck - 1]
			if int(step[1]) == what and int(step[2]) >= k:
				break
		fx.call("_process", 0.05)
	await _frames(hold)
	return _save(shot)


## Телескоп ночью: огоньки и новый мир.
func _sky() -> bool:
	var view: Node = _ui.get("telescope")
	var house = _world.call("house_of", 4)
	if house == null:
		return false
	_player.call("_enter_house", house)
	await _frames(12)
	view.set("closed_ms", -100000)
	view.set("_told", {"mountains": true, "hell": true, "bones": true, "lit": 7})
	view.call("open", _player)
	view.set("_star_in", 100.0)
	await _frames(12)
	var fine: bool = _save("roll_call_sky")
	view.call("close")
	_player.call("_leave_house")
	await _frames(6)
	return fine


func _save(shot: String) -> bool:
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out + shot + ("_phone" if _phone else "") + ("_day" if _hour < 0.5 else "") + ".png")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("roll_call_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
