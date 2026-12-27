extends SceneTree
## Быстрый вход для показа. Слот и профиль изолирует TestEnv, как у прочих --script.
## godot --path . --script res://tools/star_echo_demo.gd -- --seed=31337 --no-intro
## --out=res://.tools/echo.png — снять ответ рощи и выйти.
## --piano — начать с «Ми-ми-ми» у клавиш после возвращения с озера.
## --words — после улова и выпечки, перед вторым именем. --dream — ночной визит.
## --glint — горелка на берегу светит на воду: лапа ловит солнечного зайчика.

var _out: String = ""
var _piano: bool = false
var _words: bool = false
var _dream: bool = false
var _glint: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--words":
			_words = true
		if a == "--dream":
			_dream = true
		if a == "--piano":
			_piano = true
		if a == "--glint":
			_glint = true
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
	if _words or _dream:
		var song = game.star_song
		song.load_state({"color": 4, "beats": 3, "worked": 510}, true)
		var former: int = 4
		var shape := 1
		for mask: int in [1, 2, 3, 6, 5, 7]:
			if _dream:
				var notes: Array[int] = [mask, former, mask]
				song.learn(shape, mask, notes)
			else:
				hero.inv.add(IDs.I.PETAL_R + mask - 1, 3)
			shape += 1
			former = mask
		if _words:
			for slot in hero.inv.slots.size():
				if hero.inv.slots[slot].id == IDs.I.PETAL_R:
					hero.inv.selected = slot
					break
	elif not _piano:
		hero.inv.add(IDs.I.PETAL_B, 3)
		hero.inv.add(IDs.I.PETAL_R, 3)
		for slot in hero.inv.slots.size():
			if hero.inv.slots[slot].id == IDs.I.PETAL_B:
				hero.inv.selected = slot
				break
	root.get_node("UI").hud.notes.clear()
	root.get_node("UI").hud.colors_seen = 0xFE   # плашка «Новый цвет» закрыла бы лапу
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
	var piano
	if _piano:
		game.star_song.load_state({"color": 4, "beats": 3}, true)
		spot = echo.bank - Vector2i(10 * side, 0)
		var key := spot + Vector2i(2 * side, 0)
		# Выровнять короткую площадку для показа на любом рельефе.
		for x in range(mini(spot.x, key.x) - 1, maxi(spot.x, key.x) + 2):
			for y in range(spot.y - 3, spot.y + 1):
				world.set_tile(x, y, IDs.T.AIR)
			world.set_tile(x, spot.y + 1, IDs.T.GRASS)
		var maker = load("res://scripts/machines/machine_base.gd")
		if not maker.place_machine("Piano", key):
			push_error("Нет места для пианино")
			quit(1)
			return
		piano = world.machines[key]
		piano.dir = 2
		piano.queue_redraw()
	if _glint and not _post(world, echo.bank, side):
		push_error("Нет места для горелки")
		quit(1)
		return
	world.reveal_around(spot, 32)
	hero.global_position = world.cell_to_world(spot) + Vector2(0, -6)
	hero.vel = Vector2.ZERO
	hero.facing = side
	hero.view_zoom.skip_intro()
	hero.view_zoom.zoom_to(2.0 if _dream or _words else 2.6)
	hero.camera.reset_smoothing()
	if _dream:
		game.day_number = 1
		game.time_of_day = 0.93
		hero.invuln = 60.0
	if _out == "" and DisplayServer.get_name() != "headless":
		return
	for i in 45:
		await process_frame
	if _dream:
		for i in 200:
			await process_frame
			if echo._guest_started and echo._pulse > 0.0:
				break
	elif _glint:
		for i in 300:
			await process_frame
			if echo.glint.phase == echo.Glint.TOP and echo.glint._t > 0.25:
				break
	elif _piano:
		for note in 3:
			var target: Dictionary = hero.interact_target()
			if target.get("node") != piano:
				push_error("Клавиши недоступны по E")
				quit(1)
				return
			target["node"].interact(hero)
			for i in 24:
				await process_frame
	else:
		echo.interact(hero)
		for i in 62:
			await process_frame
		if not _words:
			echo.interact(hero)
	for i in (0 if _words or _dream or _glint else 120):
		await process_frame
		if echo.echo_pulse > 0.0:
			break
	var shown: bool = game.star_song.color != 0 and echo.echo_pulse > 0.0
	if _words:
		shown = echo.preview != 0
	elif _dream:
		shown = echo._guest_started
	elif _glint:
		shown = echo.glint.catches > 0
	if not shown:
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


## Столбик из досок на берегу, наверху горелка с медью: луч идёт наискосок и падает на воду за лапой.
func _post(world: Node, bank: Vector2i, side: int) -> bool:
	var top := bank - Vector2i(0, 4)
	for k in 5:
		world.set_tile(top.x + k * side, top.y + k, IDs.T.AIR)
	for y in range(top.y + 1, bank.y + 1):
		world.set_tile(bank.x, y, IDs.T.PLANKS)
	if not load("res://scripts/machines/machine_base.gd").place_machine("Burner", top):
		return false
	var burner = world.machines[top]
	while burner.dir != world.beams.DIR.find(Vector2i(side, 1)):
		burner.turn()
	burner.add_fuel(IDs.I.COPPER_ORE, 2)
	return true
