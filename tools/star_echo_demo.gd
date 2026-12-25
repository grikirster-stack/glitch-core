extends SceneTree
## Быстрый вход для показа. Слот и профиль изолирует TestEnv, как у прочих --script.
## godot --path . --script res://tools/star_echo_demo.gd -- --seed=31337 --no-intro
## --out=res://.tools/echo.png — снять ответ рощи и выйти.

var _out: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if _out != "":
		root.set_flag(Window.FLAG_NO_FOCUS, true)
		root.position = Vector2i(-10000, -10000)
	_start.call_deferred()


func _start() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var game: Node = root.get_node("Game")
	var world: Node = root.get_node("World")
	var hero = scene.player
	var echo = game.star_echo
	game.time_of_day = 0.30
	game.game_time = 75.0
	game.day_number = 2
	# Вступаем в момент после сбора цветов. Сама встреча,
	# выбор имени и рисунок на небе — игровые, без собственной постановки.
	game.light_blooms = 2
	game.star_song.load_state({"fallen": true}, true)
	hero.inv.add(IDs.I.PETAL_B, 3)
	hero.inv.add(IDs.I.PETAL_R, 3)
	for slot in hero.inv.slots.size():
		if hero.inv.slots[slot].id == IDs.I.PETAL_B:
			hero.inv.selected = slot
			break
	root.get_node("UI").hud.notes.clear()
	for i in 120:
		await process_frame
		if echo.bank.x >= 0:
			break
	if echo.bank.x < 0:
		push_error("Нет озера для встречи. Попробуй --seed=31337")
		quit(1)
		return
	var side: int = 1 if world.cell_to_world(echo.bank).x < echo.global_position.x else -1
	var spot: Vector2i = echo.bank - Vector2i(2 * side, 0)
	world.reveal_around(spot, 32)
	hero.global_position = world.cell_to_world(spot) + Vector2(0, -6)
	hero.vel = Vector2.ZERO
	hero.facing = side
	hero.view_zoom.skip_intro()
	hero.view_zoom.zoom_to(2.6)
	hero.camera.reset_smoothing()
	if _out == "" and DisplayServer.get_name() != "headless":
		return
	for i in 45:
		await process_frame
	echo.interact(hero)
	for i in 62:
		await process_frame
	echo.interact(hero)
	for i in 120:
		await process_frame
		if echo.echo_pulse > 0.0:
			break
	if game.star_song.color == 0 or echo.echo_pulse == 0.0:
		push_error("Роща не ответила")
		quit(1)
		return
	print("Роща: цвет %d, слогов %d" % [game.star_song.color, game.star_song.beats])
	if _out != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var err := root.get_texture().get_image().save_png(_out)
		quit(0 if err == OK else 1)
	else:
		quit(0)
