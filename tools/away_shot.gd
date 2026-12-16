extends SceneTree
## Кадр карточки «С возвращением!» (docs/come-back.md): игрока не было час — мир рос.
##   docs/img/shots/come_back.png — карточка поверх лагеря под Большим деревом.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/away_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --touch — раскладка телефона; --pause — вместо карточки
## обычная пауза со строкой «Пока тебя нет, мир не замрёт…»; --farm — у лагеря хозяйство: копилка
## с рыбками, сундук, корзина и пенёк с работниками у сада (карточка говорит, что принесли
## котики; docs/img/shots/come_back_farm.png); --farms=N — N таких хозяйств в ряд (замер счёта:
## время печатается строкой «away_shot: счёт … мс»); --worm — у каждого хозяйства ещё нора с
## червём, кормушка с восемью яблоками и ящик запроса (docs/img/shots/come_back_worm.png);
## --light — слева от лагеря два ростка света под горелками: одной угля хватит на цветок, другой —
## нет (карточка говорит про цветок и про росток без луча; docs/img/shots/come_back_light.png);
## --calls — зов на телефон ещё не включали (PhoneCalls в сухом режиме, свой файл профиля): червь
## встал без игрока — на карточке вопрос «Позвать тебя…?» и две одинаковые кнопки
## (docs/img/shots/phone_calls_offer.png; вместе с --worm).
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/come_back.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("away_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("away_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	var pause_only: bool = false
	var farms: int = 0
	var worm: bool = false
	var light: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--pause":
			pause_only = true
		elif a == "--farm":
			farms = 1
		elif a.begins_with("--farms="):
			farms = maxi(0, int(a.substr(8)))
		elif a == "--worm":
			worm = true
			farms = maxi(farms, 1)
		elif a == "--light":
			light = true
		elif a == "--calls":
			var calls: GDScript = load("res://scripts/core/phone_calls.gd")
			calls.set("dry", true)
			calls.set("path", "user://calls_shot.cfg")
			DirAccess.remove_absolute("user://calls_shot.cfg")
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.30)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	# Перед уходом: саженец у лагеря, обобранные деревья, пустая бочка под небом, выкопанный уголь.
	var camp: Vector2i = world.get("beacon_cell")
	var surface: PackedInt32Array = world.get("surface")
	for dx in range(18, 60):
		var x: int = camp.x + dx
		if String(world.call("plant_denial", "apple", Vector2i(x, surface[x] - 1))) == "":
			world.call("add_planted", "apple", x, surface[x], float(game.get("game_time")))
			game.call("note_planted")
			break
	game.call("_ensure_flora")
	var flora: Array = game.get("flora")
	for i in flora.size():
		flora[i] = 0
	world.call("reveal_around", Vector2i(camp.x, camp.y - 8), 80)
	var spot: Vector2i = camp + Vector2i(8, 0)
	world.call("set_tile", spot.x, spot.y, IDs.T.AIR)
	load("res://scripts/machines/machine_base.gd").call("place_machine", "Barrel", spot)
	var tiles: PackedByteArray = world.get("tiles")
	var w: int = int(world.get("W"))
	var dug: int = 0
	for idx in tiles.size():
		if dug >= 60:
			break
		if tiles[idx] == IDs.T.COAL_ORE:
			world.call("set_tile", idx % w, int(idx / w), IDs.T.STONE)
			dug += 1
	for k in farms:
		_farm(world, game, player, camp.x + 14 + k * FARM_STEP, worm)
	if light:
		_light_garden(world, game, player, camp.x - 15)
	await _frames(6)
	if pause_only:
		ui.get("pause").call("open")
	else:
		var away: GDScript = load("res://scripts/core/away.gd")
		var stamp: int = 1_800_000_000
		away.set("now_override", stamp + 3600)
		var t0: int = Time.get_ticks_usec()
		var report: Array = away.call("welcome", stamp)
		print("away_shot: счёт %.1f мс, хозяйств %d, итог %s, ростки света %s" % [float(Time.get_ticks_usec() - t0) / 1000.0,
				farms, str((away.get("got") as Dictionary).get("farm", {})), str((away.get("got") as Dictionary).get("light", {}))])
		ui.get("pause").call("show_away", report)
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("away_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


## Шаг между хозяйствами в ряду, клеток (сад корзины — BASKET_REACH в обе стороны).
const FARM_STEP: int = 20


## Хозяйство у клетки x0 поверхности: копилка с рыбками, сундук, корзина и пенёк с работниками;
## справа от них три взрослые яблони без плодов — корзине и лесорубу на двоих.
func _farm(world: Node, game: Node, player: Node2D, x0: int, worm: bool = false) -> void:
	var surface: PackedInt32Array = world.get("surface")
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var kinds: Array = ["Pail", "Chest", "Basket", "Lumber"]
	# С червём: слева от копилки — ящик запроса, нора и кормушка с восемью яблоками.
	var first: int = 0
	if worm:
		kinds = ["RequestBox", "WormBurrow", "WormFeeder"] + kinds
		first = -3
	var ground: int = surface[x0]
	for k in kinds.size():
		var c: Vector2i = Vector2i(x0 + first + k, ground - 1)
		# Ровная полка под постройки: пол на высоте первой клетки, над ним — воздух.
		for y in range(ground - 4, ground):
			world.call("set_tile", c.x, y, IDs.T.AIR)
		world.call("set_tile", c.x, ground, IDs.T.STONE)
		if not bool(base.call("place_machine", String(kinds[k]), c)):
			continue
		var m: Node = (world.get("machines") as Dictionary).get(c)
		if m.has_method("stamp"):
			m.call("stamp", player)
		if String(kinds[k]) == "Pail":
			m.set("fish", 30)
		elif m.has_method("hire"):
			m.call("hire", player, 3 + k)
		elif m.has_method("adopt"):
			m.call("adopt", player, k)
		elif String(kinds[k]) == "WormFeeder":
			m.call("receive_item", IDs.I.APPLE, 8)
	for dx in [6, 9, 12]:
		var x: int = x0 + int(dx)
		world.call("add_planted", "apple", x, surface[x], -1.0)
		game.call("note_planted")


## Два ростка света на ровной полке травы от клетки x0: слева сундук с углём и горелка светят
## вправо в первый росток — угля хватит на цветок; справа горелка с пятью угольками светит
## влево во второй — её хватит на четверть роста.
func _light_garden(world: Node, game: Node, player: Node2D, x0: int) -> void:
	var surface: PackedInt32Array = world.get("surface")
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var machines: Dictionary = world.get("machines")
	var ground: int = surface[x0]
	for dx in range(0, 10):
		for y in range(ground - 5, ground):
			world.call("set_tile", x0 + dx, y, IDs.T.AIR)
		world.call("set_tile", x0 + dx, ground, IDs.T.GRASS)
	# [постройка, сдвиг, носик]: носик 0 — вправо, 2 — влево.
	for spec in [["Chest", 0, 0], ["Burner", 1, 0], ["LightBud", 4, 0], ["LightBud", 6, 0], ["Burner", 9, 2]]:
		var c: Vector2i = Vector2i(x0 + int(spec[1]), ground - 1)
		if not bool(base.call("place_machine", String(spec[0]), c)):
			continue
		var m: Node = machines.get(c)
		m.set("dir", int(spec[2]))
		m.call("_on_turned")
		if m.has_method("stamp"):
			m.call("stamp", player)
		if String(spec[0]) == "Chest":
			m.call("receive_item", IDs.I.COAL, 30)
		elif String(spec[0]) == "Burner":
			m.call("add_fuel", IDs.I.COAL, 12 if int(spec[2]) == 0 else 5)
	# Первый цветок мира уже был: срок обычный, восемь минут красного луча.
	game.set("light_blooms", 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
