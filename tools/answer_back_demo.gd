extends SceneTree
## Сразу в обсерваторию после переклички. Ввод остаётся у игрока.
## godot --path . --script res://tools/answer_back_demo.gd -- --seed=31337 --no-intro
## --partial — три ответа, --sky — начать с карты, --lake — сыграть «Лу-ми».
## --phone — масштаб телефона, --wave — все семь имён и приветствие.
## --meeting — посадка у рощи, --guest — к звонарю, --gift — подарок следующему гостю.
## --out=res://.tools/test.png — снять кадр за экраном и выйти.

const STARGAZER := 4
var _partial := false
var _sky := false
var _lake := false
var _out := ""
var _wave := false
var _phone := false
var _meeting := false
var _guest := false
var _gift := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_partial = args.has("--partial")
	_sky = args.has("--sky")
	_lake = args.has("--lake")
	_wave = args.has("--wave")
	_phone = args.has("--phone")
	_guest = args.has("--guest")
	_gift = args.has("--gift")
	_meeting = args.has("--meeting") or _guest or _gift
	for arg in args:
		if arg.begins_with("--out="):
			_out = arg.substr(6)
	if _out != "" and DisplayServer.get_name() != "headless":
		root.set_flag(Window.FLAG_NO_FOCUS, true)
		root.position = Vector2i(-10000, -10000)
	_start.call_deferred()


func _fail(reason: String) -> void:
	push_error("answer_back_demo: " + reason)
	quit(1)


## У красного озера в имени две ноты, у синей рощи — три.
## В коротком варианте слышали ЛУ, НА и РА. У РА ещё нет имени,
## а вторую ноту «Лу-ми» знает роща, но рудокоп пока не ответил.
func _prepare(game: Node) -> bool:
	var roll: GDScript = load("res://scripts/world/roll_call.gd")
	var letters: GDScript = load("res://scripts/core/seven_letters.gd")
	roll.set("staged", true)
	var seats: Array = [0, 1, 3] if _partial else range(7)
	var pages: Array = []
	var parts: int = letters.get_script_constant_map()["PARTS"]
	for seat in seats:
		var land: int = roll.call("land_at", seat)
		for part in parts:
			pages.append(letters.call("page", land, part))
	root.get_node("Tech").set("read_chapters", pages)
	var song = game.get("star_song")
	song.load_state({"color": 4, "beats": 3, "worked": 0x1FE}, true)
	var previous := 4
	var shape := 1
	for mask: int in [1, 2, 3, 6, 5, 7]:
		var notes: Array[int] = [mask, previous]
		if mask != 1:
			notes.append(mask)
		if not song.learn(shape, mask, notes):
			return false
		if _partial and mask == 2:
			break
		previous = mask
		shape += 1
	game.set("signal_sent", true)
	game.set("signal_sends", 1)
	var heard: int = roll.call("answers")
	game.set("signal_heard", heard if _partial else 255)
	return roll.call("enabled") and heard == (0b1011 if _partial else 127)


func _start() -> void:
	# Инструмент --script получает собственные профиль и сохранения по PID.
	var env: GDScript = load("res://scripts/core/test_env.gd")
	if not env.call("active"):
		_fail("нет изоляции TestEnv")
		return
	var headless := DisplayServer.get_name() == "headless"
	if headless and _out != "":
		_fail("для снимка запусти без --headless")
		return
	if (_lake or _wave or _meeting) and (_partial or _sky):
		_fail("для --lake, --wave и --meeting нужны полная перекличка и открытые ответы")
		return
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var game := root.get_node("Game")
	var ui := root.get_node("UI")
	if _phone:
		ui.set("touch_on", true)
		ui.call("set_ui_scale", 2.5, false)
	var hero = scene.get("player")
	hero.view_zoom.skip_intro()
	hero.invuln = 1.0e9
	game.set("time_of_day", 0.93)
	game.set("game_time", 75.0)
	if not _prepare(game):
		_fail("не удалось собрать письма и имена")
		return
	var house = root.get_node("World").call("house_of", STARGAZER)
	if house == null:
		_fail("нет обсерватории")
		return
	hero.call("_enter_house", house)
	var item: Dictionary = {}
	for thing in house.interior.items:
		if thing["kind"] == "telescope":
			item = thing
			break
	if item.is_empty():
		_fail("в обсерватории нет телескопа")
		return
	hero.global_position = house.interior.item_pos(item)
	hero.vel = Vector2.ZERO
	hero.camera.reset_smoothing()
	await process_frame
	var telescope = ui.get("telescope")
	# Догадки Звёздочки о прочитанных письмах уже слышали.
	telescope.set("_told", {"mountains": true, "hell": true, "bones": true, "lit": 7, "all": true})
	if not ui.call("open_telescope", hero) or not telescope.night():
		_fail("телескоп не открыл ночное небо")
		return
	if not _sky and not telescope.open_answers():
		_fail("ответы не открылись")
		return
	if _wave:
		for seat in 7:
			telescope.answers.press(seat)
			while telescope.answers.expected >= 0:
				telescope.answers.press(telescope.answers.expected)
		await create_timer(2.4).timeout
		if not telescope.answers.waving:
			_fail("лапа не ответила")
			return
	elif _lake:
		telescope.answers.press(0)
		await create_timer(0.35).timeout
		telescope.answers.press(2)
		await create_timer(1.5).timeout
	if _meeting:
		if not telescope.open_meeting():
			_fail("нет приглашения в рощу")
			return
		if _out != "" or headless or _guest or _gift:
			await create_timer(2.8).timeout
		if _guest or _gift:
			telescope.key(KEY_1)
			await create_timer(1.6).timeout
		if _gift:
			telescope.key(KEY_ENTER)
			await create_timer(1.6).timeout
			telescope.key(KEY_ENTER)
			await create_timer(1.8).timeout
			if game.get("star_song").gift != 1:
				_fail("семечко не появилось")
				return
	if _out == "" and not headless:
		return
	await process_frame
	if not telescope.visible:
		_fail("телескоп закрылся")
		return
	if _out != "":
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path(_out)
		var err := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		if err == OK:
			err = root.get_texture().get_image().save_png(path)
		if err != OK:
			_fail("не записан кадр %s (%s)" % [path, error_string(err)])
			return
	print("answer_back_demo: OK, ответов %d" % (3 if _partial else 7))
	quit(0)
