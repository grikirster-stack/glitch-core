extends SceneTree
## Кадр котла и мышиного зелья (docs/adr/0029-cauldron.md):
##   docs/img/shots/cauldron.png — день у лагеря: один котёл варит (огонь, пузыри, дары сверху),
##   над вторым облачко неудачной варки с двумя искорками — два дара из трёх верные, и две
##   заклёпки на его боку горят; между котлами герой-мышка в окрасе котика, плашка считает
##   её секунды.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/cauldron_shot.gd -- --seed=31337
##   docs/img/shots/mouse_hole.png — мышка в лазе в одну клетку: зелье кончилось, котику тут
##   тесно, плашка велит выбраться на простор (--hole).
##   docs/img/shots/salamander.png — огненное зелье Адского края (§ 14): саламандра плывёт в
##   лавовой ванне, на дне — серная жила, плашка считает секунды (--lava; запуск с --biome=hell).
##   docs/img/shots/penguin.png — ледяное зелье Снега (§ 15): пингвин плывёт подо льдом у
##   проруби, плашка считает секунды (--ice; запуск с --biome=snow).
##   docs/img/shots/mole.png — горное зелье Гор (§ 16): крот в забое глубоко под землёй, вокруг
##   туман, а в нём проступают жилы руды (--ore; запуск с --biome=mountains).
##   docs/img/shots/snail.png — грибное зелье Грибного леса (§ 17): улитка ползёт вниз головой
##   под каменной плитой над ямой (--snail; запуск с --biome=mushroom).
##   docs/img/shots/city_ball.png — городское зелье Города котиков (§ 18): мячик скачет по
##   карнизу дома — только что отскочил (--ball; запуск с --biome=city).
##   docs/img/shots/potion_flask.png — розыгрыш склянкой зелья (§ 19): котик бросил мышиную
##   склянку в друга, склянка летит дугой, у котика в лапе ещё одна (--prank).
##   docs/img/shots/squirrel.png — лесное зелье Ёлочного леса (§ 21): белка на лапе ели у лагеря,
##   над елями — значки шишек, у края — стрелка к грибам (--squirrel; запуск с --biome=forest;
##   с --climb белка держится за ствол, с --leap — летит с ели на соседнюю).
##   docs/img/shots/sand_lizard.png — песчаное зелье Костяного края (§ 22): ящерица-песчанка плывёт
##   сквозь песок, под ним в песчанике — окаменелые кости (--lizard; запуск с --biome=bones).
##   docs/img/shots/potion_mix.png — смесь двух зелий (§ 24): герой — заколдованный тирекспингвин,
##   плашка зовёт съесть «Расколдунчик», рядом друзья — мышкоулитка, саламандрокрот и другие (--mix).
##   С --all — вся таблица: восемь тел на семь голов, для проверки рисунков глазами.
##   docs/img/shots/potion_cats.png — склянка зелья в жителя (§ 25): житель Мурграда —
##   тирекспингвин и рычит, сосед смеётся, рядом мышка и мячик (--cats).
##   docs/img/shots/trex_roar.png — рык тирекса (§ 26): герой-тирекспингвин рычит, тени бегут,
##   житель-тирекс рычит в ответ (--roar).
##   docs/img/shots/mix_sneeze.png — чих смеси (§ 27): герой-саламандрокрот чихнул огнём, фитиль
##   динамита загорелся; за спиной прудик, замороженный прошлым чихом, котики говорят «Будь здоров!» (--sneeze).
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 90.0
const OUT: String = "res://docs/img/shots/cauldron.png"
const OUT_HOLE: String = "res://docs/img/shots/mouse_hole.png"
const OUT_LAVA: String = "res://docs/img/shots/salamander.png"
const OUT_ICE: String = "res://docs/img/shots/penguin.png"
const OUT_ORE: String = "res://docs/img/shots/mole.png"
const OUT_SNAIL: String = "res://docs/img/shots/snail.png"
const OUT_BALL: String = "res://docs/img/shots/city_ball.png"
const OUT_PRANK: String = "res://docs/img/shots/potion_flask.png"
const OUT_SQUIRREL: String = "res://docs/img/shots/squirrel.png"
const OUT_LIZARD: String = "res://docs/img/shots/sand_lizard.png"
const OUT_MIX: String = "res://docs/img/shots/potion_mix.png"
const OUT_CATS: String = "res://docs/img/shots/potion_cats.png"
const OUT_ROAR: String = "res://docs/img/shots/trex_roar.png"
const OUT_SNEEZE: String = "res://docs/img/shots/mix_sneeze.png"
## На сколько клеток правее места высадки стоит сцена; лаз — за краем площадки лагеря, где
## нет ни ящиков, ни фонарей.
const SIDE: int = 8
const SIDE_HOLE: int = 21
## Лавовая ванна — за краем площадки лагеря Адского края (настил — 13 клеток в обе стороны).
const SIDE_LAVA: int = 18
## Озеро подо льдом — тоже за краем площадки лагеря (в Снегу).
const SIDE_ICE: int = 18
## Смеси зелий — правее дорожного указателя.
const SIDE_MIX: int = 28

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("cauldron_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("cauldron_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var out: String = ""
	var hole: bool = false
	var lava: bool = false
	var ice: bool = false
	var ore: bool = false
	var snail: bool = false
	var ball: bool = false
	var prank: bool = false
	var squirrel: bool = false
	var lizard: bool = false
	var mix: bool = false
	var all: bool = false
	var cats: bool = false
	var roar: bool = false
	var sneeze: bool = false
	var pose: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--hole":
			hole = true
		elif a == "--lava":
			lava = true
		elif a == "--ice":
			ice = true
		elif a == "--ore":
			ore = true
		elif a == "--snail":
			snail = true
		elif a == "--ball":
			ball = true
		elif a == "--prank":
			prank = true
		elif a == "--squirrel":
			squirrel = true
		elif a == "--lizard":
			lizard = true
		elif a == "--mix":
			mix = true
		elif a == "--all":
			all = true
		elif a == "--cats":
			cats = true
		elif a == "--roar":
			roar = true
		elif a == "--sneeze":
			sneeze = true
		elif a == "--climb" or a == "--leap":
			pose = a.substr(2)
	if out == "":
		out = OUT_LAVA if lava else (OUT_ICE if ice else (OUT_ORE if ore else (OUT_SNAIL if snail else (OUT_HOLE if hole else OUT))))
		if ball:
			out = OUT_BALL
		elif prank:
			out = OUT_PRANK
		elif squirrel:
			out = OUT_SQUIRREL
		elif lizard:
			out = OUT_LIZARD
		elif mix:
			out = OUT_MIX
		elif cats:
			out = OUT_CATS
		elif roar:
			out = OUT_ROAR
		elif sneeze:
			out = OUT_SNEEZE
	var player: Node2D = current_scene.get("player")
	var zoom: Node = player.get("view_zoom")
	zoom.call("skip_intro")
	# Крупный план — вдвое ближе обычного (ViewZoom.MAX). Поля ставим сами: zoom_to записал бы
	# зум в профиль игрока.
	zoom.set("target", 4.4)
	zoom.set("current", 4.4)
	zoom.call("_apply")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	hud.call("clear_notes")
	var tile: float = 16.0
	# Правее Большого дерева: на светлом небе видны и кромки котлов, и ушки мышки.
	var side: int = SIDE_LAVA if lava or snail or ball or prank or lizard or mix else (SIDE_ICE if ice else (SIDE_HOLE if hole else SIDE))
	if (mix and not all) or cats or roar or sneeze:
		side = SIDE_MIX
	player.global_position += Vector2(tile * float(side), 0.0)
	player.set("vel", Vector2.ZERO)
	await _frames(6)
	var here: Vector2i = world.call("world_to_cell", player.global_position)
	if ore:
		await _ore_scene(world, player, here, zoom)
	elif squirrel:
		await _squirrel_scene(world, player, zoom, pose)
	elif lizard:
		await _lizard_scene(world, player, here)
	elif mix:
		await _mix_scene(world, player, here, zoom, all)
	elif cats:
		await _cats_scene(world, player, here, zoom)
	elif roar:
		await _roar_scene(world, player, here, zoom)
	elif sneeze:
		await _sneeze_scene(world, player, here, zoom)
	elif snail:
		await _snail_scene(world, player, here)
	elif ball:
		await _ball_scene(world, player, here)
	elif prank:
		await _prank_scene(world, player, here)
	elif lava:
		await _lava_scene(world, player, here)
	elif ice:
		await _ice_scene(world, player, here)
	elif hole:
		await _hole_scene(world, player, here)
	else:
		_pots_scene(world, player, here)
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("cauldron_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


## Два котла и мышка между ними: один варит, над вторым — облачко неудачной варки.
func _pots_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	var machines: GDScript = load("res://scripts/machines/machine_base.gd")
	var pots: Array = []
	for dx in [2, 5]:
		var c: Vector2i = Vector2i(here.x + dx, here.y)
		world.call("set_tile", c.x, c.y, 0)
		if bool(machines.call("place_machine", "Cauldron", c)):
			pots.append((world.get("machines") as Dictionary)[c])
	if pots.size() == 2:
		var boiling: Node = pots[0]
		boiling.set("pot", [IDs.I.APPLE, IDs.I.FLOWER, IDs.I.EGG])
		boiling.set("brewing", true)
		boiling.set("job", 2.4)
		var missed: Node = pots[1]
		missed.set("last", [IDs.I.CHERRY, IDs.I.WHEAT, IDs.I.COAL])
		missed.set("last_hits", 2)
		missed.set("_puff", 1.9)
		missed.set("_puff_hits", 2)
	player.call("mouse_begin")
	player.global_position += Vector2(16.0 * 3.5 + 2.0, 0.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)


## Лаз в одну клетку: каменный потолок над пятью клетками пола, в лазе — мышка, у которой
## зелье только что кончилось: она ждёт простора, и плашка говорит об этом.
func _hole_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	# Свой ровный пол из камня и чистое небо над ним: рельеф за площадкой лагеря не мешает.
	for dx in range(0, 9):
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
		for up in range(0, 5):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	for dx in range(2, 7):
		world.call("set_tile", here.x + dx, here.y - 1, IDs.T.STONE)
	player.call("mouse_begin")
	player.global_position = Vector2(float((here.x + 4) * 16) + 8.0, float((here.y + 1) * 16) - 5.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	await _frames(4)
	player.call("mouse_over")
	root.get_node("UI").get("hud").call("clear_notes")
	# Плашка обновляется раз в четверть секунды: ждём, пока она скажет про тесноту.
	await _frames(30)


## Лавовая ванна вровень с каменным полом, на дне — серная жила; в лаве у поверхности —
## саламандра (огненное зелье, § 14), плашка считает её секунды.
func _lava_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	for dx in range(0, 13):
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
		for up in range(0, 6):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	for dx in range(2, 11):
		for dy in range(1, 4):
			var edge: bool = dx == 2 or dx == 10 or dy == 3
			world.call("set_tile", here.x + dx, here.y + dy, IDs.T.STONE if edge else IDs.T.LAVA)
	for dx in [6, 7]:
		world.call("set_tile", here.x + dx, here.y + 3, IDs.T.SULFUR_ORE)
	player.call("salamander_begin", 23.6)
	player.global_position = Vector2(float((here.x + 5) * 16) + 8.0, float((here.y + 1) * 16) + 3.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	root.get_node("UI").get("hud").call("clear_notes")
	# Плашка обновляется раз в четверть секунды: ждём, пока она начнёт считать секунды.
	await _frames(30)


## Озеро подо льдом вровень со снежным полом, во льду прорубь; подо льдом плывёт пингвин
## (ледяное зелье, § 15), плашка считает его секунды. Кадр — на ходу: физика героя стоит.
func _ice_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	for dx in range(0, 13):
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.SNOW)
		for up in range(0, 6):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	for dx in range(2, 11):
		for dy in range(1, 5):
			var edge: bool = dx == 2 or dx == 10 or dy == 4
			var t: int = IDs.T.STONE if edge else (IDs.T.ICE if dy == 1 else IDs.T.WATER)
			world.call("set_tile", here.x + dx, here.y + dy, t)
	world.call("set_tile", here.x + 4, here.y + 1, IDs.T.AIR)
	player.call("penguin_begin", 23.6)
	player.global_position = Vector2(float((here.x + 7) * 16) + 8.0, float((here.y + 2) * 16) + 10.0)
	player.set("vel", Vector2(90.0, 0.0))
	player.set("facing", 1)
	player.set_physics_process(false)
	player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(30)


## Ванна песка вровень с каменным полом: песок над песчаником, в песчанике — окаменелые кости; в
## песке плывёт ящерица-песчанка (песчаное зелье, § 22), плашка считает её секунды. Кадр — на ходу:
## физика героя стоит.
func _lizard_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	for dx in range(0, 15):
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
		for up in range(0, 6):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	for dx in range(1, 14):
		for dy in range(1, 8):
			var edge: bool = dx == 1 or dx == 13 or dy == 7
			var t: int = IDs.T.STONE if edge else (IDs.T.SAND if dy <= 3 else IDs.T.SANDSTONE)
			world.call("set_tile", here.x + dx, here.y + dy, t)
	for c in [Vector2i(3, 5), Vector2i(4, 5), Vector2i(4, 6), Vector2i(9, 4), Vector2i(10, 4), Vector2i(10, 5), Vector2i(7, 6)]:
		world.call("set_tile", here.x + c.x, here.y + c.y, IDs.T.FOSSIL)
	player.call("lizard_begin", 23.6)
	player.global_position = Vector2(float((here.x + 7) * 16) + 8.0, float((here.y + 2) * 16) + 10.0)
	player.set("vel", Vector2(90.0, 0.0))
	player.set("facing", 1)
	player.set_physics_process(false)
	player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	# Плашка обновляется раз в четверть секунды: ждём, пока она начнёт считать секунды.
	await _frames(30)


## Забой глубоко под землёй: пещерка в сплошном камне, жилы в 10–14 клетках, всё вокруг —
## неразведанный туман. Крот (горное зелье, § 16) чует руду: жилы проступают в темноте за
## кругом обзора. Зум — пошире, чтобы жилы влезли в кадр.
func _ore_scene(world: Node, player: Node2D, here: Vector2i, zoom: Node) -> void:
	zoom.set("target", 2.6)
	zoom.set("current", 2.6)
	zoom.call("_apply")
	var cy: int = here.y + 28
	for dx in range(-22, 23):
		for dy in range(-13, 10):
			world.call("set_tile", here.x + dx, cy + dy, IDs.T.STONE)
	for dx in range(-4, 5):
		for dy in range(-3, 1):
			world.call("set_tile", here.x + dx, cy + dy, IDs.T.AIR)
	var veins: Array = [
		[Vector2i(11, -6), IDs.T.IRON_ORE], [Vector2i(12, -6), IDs.T.IRON_ORE], [Vector2i(12, -5), IDs.T.IRON_ORE],
		[Vector2i(-12, -2), IDs.T.COPPER_ORE], [Vector2i(-13, -2), IDs.T.COPPER_ORE], [Vector2i(-12, -1), IDs.T.COPPER_ORE],
		[Vector2i(9, 5), IDs.T.COAL_ORE], [Vector2i(10, 5), IDs.T.COAL_ORE], [Vector2i(10, 6), IDs.T.COAL_ORE],
		[Vector2i(-8, -10), IDs.T.CRYSTAL_ORE], [Vector2i(-7, -10), IDs.T.CRYSTAL_ORE],
		[Vector2i(4, -11), IDs.T.IRON_ORE], [Vector2i(-6, 7), IDs.T.COAL_ORE], [Vector2i(-5, 7), IDs.T.COAL_ORE],
	]
	for v in veins:
		var vc: Vector2i = v[0]
		world.call("set_tile", here.x + vc.x, cy + vc.y, int(v[1]))
	# Туман: вокруг забоя всё неразведано — как в глубине шахты.
	var w: int = int(world.get("W"))
	for dx in range(-40, 41):
		for dy in range(-24, 18):
			world.explored[(cy + dy) * w + here.x + dx] = 0
	world.emit_signal("explored_reset")
	player.global_position = Vector2(float(here.x * 16) + 8.0, float((cy + 1) * 16) - 11.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.call("mole_begin", 23.6)
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(45)
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(20)


## Каменная плита на двух столбах над ямой; под плитой вниз головой ползёт улитка (грибное
## зелье, § 17), плашка считает её секунды.
func _snail_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	var slab: int = here.y - 4
	for dx in range(-2, 15):
		for up in range(-1, 8):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
	# Яма под плитой, плита и столбы.
	for dx in range(3, 10):
		for dy in range(1, 4):
			world.call("set_tile", here.x + dx, here.y + dy, IDs.T.AIR)
		world.call("set_tile", here.x + dx, here.y + 4, IDs.T.STONE)
	for dx in range(0, 13):
		world.call("set_tile", here.x + dx, slab, IDs.T.STONE)
	for dy in range(slab + 1, here.y + 1):
		world.call("set_tile", here.x, dy, IDs.T.STONE)
		world.call("set_tile", here.x + 12, dy, IDs.T.STONE)
	player.call("snail_begin", 23.6)
	player.global_position = Vector2(float((here.x + 6) * 16) + 8.0, float((slab + 1) * 16) + 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("on_ground", false)
	player.set("_snail_ceil", true)
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(30)


## Мячик (городское зелье, § 18) скачет по карнизу ближнего дома: сел на карниз и только что
## отскочил — ещё сплющенный; плашка говорит, как скакать. Кадр — на лету: физика героя стоит.
## Домов с карнизами рядом нет — мостовая и дощатая стенка, от которой мячик отлетает.
func _ball_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	var cornice: PackedVector2Array = _cornice(world, player.global_position.x)
	player.call("ball_begin", 23.6)
	if cornice.size() == 2:
		player.global_position = Vector2((cornice[0].x + cornice[1].x) * 0.5 - 56.0, cornice[0].y - 11.0 - 24.0)
		player.set("vel", Vector2(40.0, 0.0))
		player.set("facing", 1)
		player.set("on_ground", false)
		var b0: int = int(player.get("ball_bounces"))
		for i in 180:
			await process_frame
			if int(player.get("ball_bounces")) > b0:
				break
		await _frames(4)
	else:
		for dx in range(-3, 14):
			world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
			for up in range(0, 9):
				world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
		for up in range(0, 6):
			world.call("set_tile", here.x + 10, here.y - up, IDs.T.PLANKS)
		player.global_position = Vector2(float((here.x + 9) * 16) + 5.0, float((here.y + 1) * 16) - 11.0 - 38.0)
		player.set("vel", Vector2(-160.0, -150.0))
		player.set("facing", -1)
		player.set("on_ground", false)
		player.set("_ball_squash", 0.09)
	player.set_physics_process(false)
	player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(30)


## Розыгрыш склянкой зелья (§ 19): котик бросил мышиную склянку в друга — она летит дугой, друг
## ещё котик; в лапе у котика вторая склянка, плашка «облить друга». Кадр — на лету: физика стоит.
func _prank_scene(world: Node, player: Node2D, here: Vector2i) -> void:
	for dx in range(-3, 14):
		world.call("set_tile", here.x + dx, here.y + 1, IDs.T.STONE)
		for up in range(0, 8):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	var feet: float = float((here.y + 1) * 16)
	player.global_position = Vector2(float(here.x * 16) + 8.0, feet - 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.set("on_ground", true)
	var inv = player.get("inv")
	inv.slots[0] = ItemStack.new(int(IDs.I.FLASK_MOUSE), 2)
	inv.selected = 0
	# Друг — марионетка (как товарищ по сети): стоит там, где поставили, подписан ником.
	var friend: Node2D = load("res://scripts/entities/player.gd").new()
	friend.set("net_role", 3)
	friend.set("look", 0x0142)   # Рыжик с бантиком
	friend.set("nick", "Аня")
	friend.set("facing", -1)
	current_scene.add_child(friend)
	friend.global_position = Vector2(float((here.x + 7) * 16) + 8.0, feet - 11.0)
	var tag_script: Variant = load("res://scripts/net/net_players.gd").get("NickTag")
	if tag_script != null:
		friend.add_child(tag_script.new())
	var flask: Node2D = load("res://scripts/entities/water_flask.gd").new()
	flask.set("potion", int(IDs.I.MOUSE_POTION))
	flask.set("vel", Vector2(150.0, -40.0))
	flask.set("_spin", 0.7)
	current_scene.add_child(flask)
	flask.global_position = Vector2(float((here.x + 4) * 16) + 4.0, feet - 44.0)
	flask.set_physics_process(false)
	flask.queue_redraw()
	player.set_physics_process(false)
	player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(30)


## Смеси двух зелий (§ 24). Герой — тирекспингвин: его облили, плашка зовёт съесть «Расколдунчик»;
## справа и слева — друзья-марионетки. all — вся таблица без героя:
## строка — тело, столбец — голова.
func _mix_scene(world: Node, player: Node2D, here: Vector2i, zoom: Node, all: bool) -> void:
	var mixes: GDScript = load("res://scripts/entities/potion_mix.gd")
	if not all:
		here.y -= 14   # над площадкой: позади только небо, дома и статуи кадр не загораживают
	var rows: int = 8 if all else 1
	var wide: int = 16 if all else 13
	for row in rows:
		var floor_y: int = here.y + 1 - row * 3
		for dx in range(-wide, wide + 1):
			for down in (1 if all else 8):
				world.call("set_tile", here.x + dx, floor_y + down, IDs.T.STONE)
			for up in range(1, 3 if row < rows - 1 else 7):
				world.call("set_tile", here.x + dx, floor_y - up, IDs.T.AIR)
	var feet: float = float((here.y + 1) * 16)
	var mid: float = float(here.x * 16) + 8.0
	if all:
		zoom.set("target", 1.7)
		zoom.set("current", 1.7)
		zoom.call("_apply")
		player.visible = false
		for tag in 8:
			var kind: int = tag + 1
			var col: int = 0
			for head in range(1, 9):
				if head == kind:
					continue
				_mix_friend(kind, head, Vector2(mid + (float(col) - 3.0) * 64.0, feet - float(tag) * 48.0))
				col += 1
		player.global_position = Vector2(mid, feet - 11.0 - 168.0)
	else:
		zoom.set("target", 5.0)
		zoom.set("current", 5.0)
		zoom.call("_apply")
		_mix_friend(mixes.SNAIL, mixes.MOUSE, Vector2(mid - 96.0, feet))
		_mix_friend(mixes.MOLE, mixes.FIRE, Vector2(mid - 48.0, feet))
		_mix_friend(mixes.BALL, mixes.SQUIRREL, Vector2(mid + 48.0, feet))
		_mix_friend(mixes.TREX, mixes.ICE, Vector2(mid + 96.0, feet))
		player.call("_become", mixes.ICE, 71.0)
		player.call("_set_head", mixes.TREX)
		player.set("prank_short", true)
		player.set("cure_item", int(IDs.I.CLAY))
		player.global_position = Vector2(mid, feet - (player.get("body") as Vector2).y * 0.5)
		player.set("facing", 1)
	player.set("vel", Vector2.ZERO)
	player.set("on_ground", true)
	player.set_physics_process(false)
	player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(30)


## Склянка зелья в жителя (§ 25): герой со склянкой в лапе, перед ним житель-тирекспингвин рычит,
## сосед смеётся; по краям — житель-мышка и житель-мячик. Жители живые: стоят у героя сами.
func _cats_scene(world: Node, player: Node2D, here: Vector2i, zoom: Node) -> void:
	var mixes: GDScript = load("res://scripts/entities/potion_mix.gd")
	var spells: GDScript = load("res://scripts/entities/npc_spell.gd")
	here.y -= 14   # над площадкой, как у смесей: позади только небо
	for dx in range(-13, 14):
		for down in 8:
			world.call("set_tile", here.x + dx, here.y + 1 + down, IDs.T.STONE)
		for up in range(0, 7):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	zoom.set("target", 4.4)
	zoom.set("current", 4.4)
	zoom.call("_apply")
	var feet: float = float((here.y + 1) * 16)
	var mid: float = float(here.x * 16) + 8.0
	player.global_position = Vector2(mid - 52.0, feet - 11.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.set("on_ground", true)
	player.set_physics_process(false)
	var inv = player.get("inv")
	inv.slots[0] = ItemStack.new(int(IDs.I.FLASK_SAND), 2)
	inv.selected = 0
	var people: Array = world.get("village_npcs")
	var at: Array = [-20.0, 58.0, -160.0, -110.0]
	for i in at.size():
		var cat: Node2D = people[i]
		var spot: Vector2 = Vector2(mid + float(at[i]), feet - 11.0)
		cat.set("home", spot)
		cat.global_position = spot
		cat.set("_target_x", spot.x)
	await _frames(4)
	spells.set("pick", 0)
	_spell_cat(spells, people[2], [mixes.MOUSE])
	_spell_cat(spells, people[3], [mixes.BALL])
	_spell_cat(spells, people[0], [mixes.ICE, mixes.TREX])
	for i in [2, 3]:
		people[i].set("say_t", 0.0)   # облачка — только у рычащего и у того, кто смеётся
	player.queue_redraw()
	# Сосед засмеётся через Balance.NPC_SPELL_LAUGH, 1,6 с; ещё чуть — и облачко раскрылось.
	await _frames(125)
	root.get_node("UI").get("hud").call("clear_notes")


## Рык тирекса (§ 26): герой-тирекспингвин рычит влево, две тени там бегут, позади житель-тирекс
## рычит в ответ, рядом котик. Рычит сама игра: сцена только ставит всех на места.
func _roar_scene(world: Node, player: Node2D, here: Vector2i, zoom: Node) -> void:
	var mixes: GDScript = load("res://scripts/entities/potion_mix.gd")
	var spells: GDScript = load("res://scripts/entities/npc_spell.gd")
	here.y -= 14   # над площадкой, как у смесей: позади только небо
	for dx in range(-13, 14):
		for down in 8:
			world.call("set_tile", here.x + dx, here.y + 1 + down, IDs.T.STONE)
		for up in range(0, 7):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	zoom.set("target", 4.4)
	zoom.set("current", 4.4)
	zoom.call("_apply")
	var feet: float = float((here.y + 1) * 16)
	var mid: float = float(here.x * 16) + 8.0
	player.call("_become", mixes.ICE, 71.0)
	player.call("_set_head", mixes.TREX)
	player.set("prank_short", true)
	player.set("cure_item", int(IDs.I.CLAY))
	player.global_position = Vector2(mid, feet - (player.get("body") as Vector2).y * 0.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("on_ground", true)
	player.set_physics_process(false)
	var people: Array = world.get("village_npcs")
	var at: Array = [58.0, 100.0]
	for i in at.size():
		var cat: Node2D = people[i]
		var spot: Vector2 = Vector2(mid + float(at[i]), feet - 11.0)
		cat.set("home", spot)
		cat.global_position = spot
		cat.set("_target_x", spot.x)
	await _frames(4)
	spells.set("pick", 0)
	_spell_cat(spells, people[0], [mixes.SNAIL, mixes.TREX])
	var phantom: GDScript = load("res://scripts/entities/phantom.gd")
	var shades: Array = []
	for x in [-48.0, -88.0]:
		var shade: Node2D = phantom.call("create", "shade")
		shade.position = Vector2(mid + float(x), feet - 24.0)
		world.call("add_world_node", shade)
		shade.set_physics_process(false)
		shades.append(shade)
	await _frames(110)   # облачко «кто я?!» погасло
	for n in people:
		n.set("say_t", 0.0)
	player.set("emp_cd", 0.0)
	player.call("_empulse")
	player.queue_redraw()   # физика героя стоит — перерисовать, с открытой пастью
	for shade in shades:
		shade.set_physics_process(true)
	await _frames(16)
	root.get_node("UI").get("hud").call("clear_notes")


## Чих смеси (§ 27): сначала герой с головой пингвина морозит прудик слева, потом с головой саламандры
## чихает вправо, на динамит. Мир меняет сама игра: сцена только ставит всех на места.
func _sneeze_scene(world: Node, player: Node2D, here: Vector2i, zoom: Node) -> void:
	var mixes: GDScript = load("res://scripts/entities/potion_mix.gd")
	here.y -= 34   # высоко: у домов котиков фитиль не загорается (Blast.refusal_pack)
	for dx in range(-13, 14):
		for down in 8:
			world.call("set_tile", here.x + dx, here.y + 1 + down, IDs.T.STONE)
		for up in range(0, 7):
			world.call("set_tile", here.x + dx, here.y - up, IDs.T.AIR)
	for dx in range(-9, -1):
		for down in 2:
			world.call("set_tile", here.x + dx, here.y + 1 + down, IDs.T.AIR)
			world.call("set_tile", here.x + dx, here.y + 1 + down, IDs.T.WATER)
	zoom.set("target", 4.4)
	zoom.set("current", 4.4)
	zoom.call("_apply")
	var feet: float = float((here.y + 1) * 16)
	var mid: float = float(here.x * 16) + 8.0
	player.call("_become", mixes.MOLE, 71.0)
	player.call("_set_head", mixes.ICE)
	player.global_position = Vector2(mid, feet - (player.get("body") as Vector2).y * 0.5)
	player.set("vel", Vector2.ZERO)
	player.set("facing", -1)
	player.set("on_ground", true)
	player.set_physics_process(false)
	load("res://scripts/machines/machine_base.gd").call("place_machine", "Dynamite", here + Vector2i(5, 0))
	player.call("_empulse")
	var people: Array = world.get("village_npcs")
	var at: Array = [-46.0, -92.0]
	for i in at.size():
		var cat: Node2D = people[i]
		var spot: Vector2 = Vector2(mid + float(at[i]), feet - 11.0)
		cat.set("home", spot)
		cat.global_position = spot
		cat.set("_target_x", spot.x)
	await _frames(70)
	for n in people:
		n.set("say_t", 0.0)
	player.call("_set_head", mixes.FIRE)
	player.set("facing", 1)
	player.set("emp_cd", 0.0)
	player.call("_empulse")
	player.queue_redraw()
	var charge: Node2D = (world.get("machines") as Dictionary)[here + Vector2i(5, 0)]
	if not bool(charge.call("lit")):
		push_error("cauldron_shot: фитиль не загорелся")
	await _frames(10)
	root.get_node("UI").get("hud").call("clear_notes")


## Зелья kinds на жителе cat — по очереди, как от склянок.
func _spell_cat(spells: GDScript, cat: Node2D, kinds: Array) -> void:
	var spell: Node = spells.call("_on", cat)
	for kind in kinds:
		spell.call("turn", int(kind), 1)


## Марионетка-смесь ступнями в точке feet.
func _mix_friend(kind: int, head: int, feet: Vector2) -> void:
	var friend: Node2D = load("res://scripts/entities/player.gd").new()
	friend.set("net_role", 3)
	friend.set("look", 0x0142)   # Рыжик с бантиком
	friend.set("facing", 1)
	current_scene.add_child(friend)
	friend.call("_become", kind, 60.0)
	friend.call("_set_head", head)
	friend.set("on_ground", true)
	friend.global_position = feet - Vector2(0.0, (friend.get("body") as Vector2).y * 0.5)
	friend.set_physics_process(false)
	friend.queue_redraw()


## Белка (лесное зелье, § 21) у лагеря Ёлочного леса: стоит на лапе ели, мордочкой к соседней
## ели — с ветки на ветку. Над елями в кадре — значки шишек, у края — стрелка к ближним
## боровикам; плашка зовёт на ёлку. Физика героя идёт: лапа держит белку, чутьё — живое.
## pose: "climb" — держится за ствол на середине ели, "leap" — летит к соседней ели (физика стоит).
func _squirrel_scene(world: Node, player: Node2D, zoom: Node, pose: String) -> void:
	zoom.set("target", 3.0)
	zoom.set("current", 3.0)
	zoom.call("_apply")
	var trees: Array = []
	for p in world.get("plants"):
		if is_instance_valid(p) and bool(p.call("climbable")):
			trees.append(p)
	trees.sort_custom(func(a: Node2D, b: Node2D) -> bool: return a.global_position.x < b.global_position.x)
	var pick: Node2D = null
	var best: float = INF
	for i in range(trees.size() - 1):
		var t: Node2D = trees[i]
		var gap: float = (trees[i + 1] as Node2D).global_position.x - t.global_position.x
		var d: float = absf(t.global_position.x - player.global_position.x)
		if gap >= 64.0 and gap <= 112.0 and absf((trees[i + 1] as Node2D).global_position.y - t.global_position.y) < 20.0 and d < best:
			best = d
			pick = t
	if pick == null:
		return
	player.call("squirrel_begin", 23.6)
	var tier: Array = (pick.call("fir_tiers") as Array)[2]
	player.global_position = Vector2(pick.global_position.x + float(tier[1]) - 9.0, pick.global_position.y + float(tier[0]) - 12.0)
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.set("on_ground", false)
	var inv = player.get("inv")
	for k in 9:
		if inv.slots[k] == null or inv.slots[k].is_empty():
			inv.selected = k
			break
	await _frames(40)
	if pose == "climb":
		player.global_position = Vector2(pick.global_position.x, pick.global_position.y - 52.0)
		player.set("_sq_trunk", pick)
		player.set("vel", Vector2.ZERO)
		player.set("on_ground", false)
	elif pose == "leap":
		var next_x: float = pick.global_position.x + float(tier[1]) + 22.0
		player.global_position = Vector2(next_x, pick.global_position.y + float(tier[0]) - 34.0)
		player.set("vel", Vector2(150.0, -60.0))
		player.set("on_ground", false)
		player.set_physics_process(false)
		player.queue_redraw()
	root.get_node("UI").get("hud").call("clear_notes")
	await _frames(20)


## Ровный карниз ближнего к x дома, не ниже второго этажа и шириной от четырёх клеток: две точки
## [левая, правая] в мире. Нет такого — пусто.
func _cornice(world: Node, x: float) -> PackedVector2Array:
	var best: PackedVector2Array = PackedVector2Array()
	var best_d: float = INF
	for h in world.get("village_houses"):
		if not is_instance_valid(h):
			continue
		var floor_y: float = (h.get("floor_left") as Vector2).y
		for l in h.call("ledges"):
			var line: PackedVector2Array = l
			if line.size() != 2 or absf(line[0].y - line[1].y) > 0.5 or line[1].x - line[0].x < 64.0:
				continue
			if floor_y - line[0].y < 80.0:
				continue
			var d: float = absf((line[0].x + line[1].x) * 0.5 - x) + (floor_y - line[0].y) * 0.5
			if d < best_d:
				best_d = d
				best = line
	return best


func _frames(n: int) -> void:
	for i in n:
		await process_frame
