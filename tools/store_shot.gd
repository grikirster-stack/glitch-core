extends SceneTree
## Кадры карточки магазина (docs/adr/0017-store-card-and-money.md, § 3.5; store/README.md):
## четыре кадра 1920×1080 с телефонной раскладкой — Мурград, машина из света, задание
## истории, игра вчетвером. Ложатся в store/ru/shots/, их проверяет tools/store/card.py.
##
## Один запуск — один кадр: у каждого свой мир и свои флаги игры. Все четыре разом снимает
## tools/store/shots.py. Headless не рисует — окно за экраном, без звука, скрипт сам выходит:
##
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1920x1080 --script res://tools/store_shot.gd -- --touch --seed=31337 \
##     --view=murgrad [--out=res://store/ru/shots] [--ui-scale=2] [--lang=en]
##
## --view=murgrad — деревня котиков днём: герой у домиков, житель просит о деле;
## --view=light   — машина из света вечером: «Кодовый замок» из тетради схем — огоньки,
##                  заслонки с рычагами и дверь, которую открывает луч;
## --view=story   — глава «Первого рейса Мурграда» (к флагам добавить --mission=<глава>);
## --view=coop    — четыре котика у Большого дерева: сессию и товарищей кадр заводит сам.
##
## Кадр — то, что видит игрок на телефоне: сенсорные кнопки и крупный интерфейс (--touch,
## --ui-scale). Окно без рамки: с рамкой 1920×1080 не влезает в экран такого же размера, и
## система молча делает его меньше. Профиль и сохранения у прогона свои (TestEnv).

const SIZE: Vector2i = Vector2i(1920, 1080)
const HARD_LIMIT: float = 60.0
## Файл кадра по виду: номер задаёт порядок в карточке.
const FILES: Dictionary = {
	"murgrad": "01_murgrad.png", "light": "02_light.png", "story": "03_story.png", "coop": "04_coop.png",
}
## Как кадр скомпонован: зум камеры (игрок меняет его щипком, ViewZoom: от 1,1 до 4,4) и
## куда камера смотрит от героя, клеток: вправо и вверх. Вверх — потому что низ кадра занят
## джойстиком, кнопками и плашкой цели: главное стоит над землёй, герои — выше плашки. В
## сторону — чтобы главное встало между блоками раскладки, а не под ними.
const FRAMES: Dictionary = {
	"murgrad": {"zoom": 2.4, "look": Vector2(0.0, 2.0)},
	"light": {"zoom": 2.8, "look": Vector2(6.0, 1.2)},
	"story": {"zoom": 2.8, "look": Vector2(-3.5, 2.0)},
	# «Вчетвером» — правее героя: указатель двора (HomeYard.SIGN_X) входит в кадр целиком,
	# крона и крыльцо с Пушком — между часами и кнопками раскладки.
	"coop": {"zoom": 1.9, "look": Vector2(-0.5, 3.4)},
}
## Товарищи кадра «вчетвером»: ник, облик, где стоит от героя (px), куда смотрит, какую
## готовую фразу говорит (ChatRules.PHRASES; −1 — молчит).
const MATES: Array = [
	["Аня", 0x2315, Vector2(-86.0, 0.0), 1, 0],
	["Боря", 0x1104, Vector2(64.0, 0.0), -1, 10],
	["Вера", 0x0512, Vector2(126.0, 0.0), -1, -1],
]
## Те же товарищи на кадре другого языка (--lang=en): ник — то, что ввёл игрок, игра его не
## переводит, поэтому и игроки у английской карточки свои.
const MATE_NICKS_OTHER: Array = ["Annie", "Bobby", "Vera"]
const COOP_PORT: int = 47917
## Житель кадра «Мурград»: Рыжик-кузнец (Village.NPCS).
const SMITH: int = 1
## Страница тетради схем для кадра «машина из света»: «Кодовый замок» (SchemeBook.PAGES).
const SCHEME_PAGE: int = 2
## Поляна под неё: ширина, клеток (схема — восемь, герой слева и запас по краям), и где её
## искать — в стольких клетках от лагеря: ближе стоят его постройки, дальше незачем.
const MEADOW_W: int = 15
const MEADOW_NEAR: int = 16
const MEADOW_FAR: int = 140
## Где на поляне герой ставит схему и где стоит в кадре: клеток от её левого края.
const HERO_BUILDS: int = 4
const HERO_STANDS: int = 1
## Кадр главы: на столько px герой стоит правее жителя, с которым говорит, — дальше, чем
## игра показывает «E» (Player.E_TALK, 46) и имя жителя (VillageCat.NAME_DIST, 64).
const STORY_ASIDE: float = 72.0
const TILE: float = 16.0

var view: String = "murgrad"
var out_dir: String = "res://store/ru/shots"
var ui_scale: float = 2.0
var _elapsed: float = 0.0
## Час суток кадра, доля цикла (−1 — не задан). Пока кадр готовится, часы стоят: мир строится
## и схема встаёт за разное время, и на машине помедленнее вечер успевал стать сумерками —
## кадр выходил другим, с плашкой «НОЧЬ 8 с».
var _clock: float = -1.0
## Вид не сложился: об этом уже сказано, кадр не снимаем.
var _failed: bool = false


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("store_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			view = a.substr(7)
		elif a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.substr(11))
	if not FILES.has(view):
		push_error("store_shot: вида «%s» нет — есть %s" % [view, ", ".join(FILES.keys())])
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.set_flag(Window.FLAG_BORDERLESS, true)
	root.position = Vector2i(-10000, -10000)
	root.size = SIZE
	_boot.call_deferred()


func _boot() -> void:
	if view == "coop":
		# Сессия до сцены: main.gd поднимает NetPlayers и NetTeam, когда мир готов.
		var net: Node = root.get_node("Net")
		net.get("local_profile")["nick"] = "Мурка"
		if net.host(COOP_PORT, "127.0.0.1", 31337, "store_shot") != OK:
			push_error("store_shot: сессия хоста не поднялась: %s" % String(net.get("last_error")))
			quit(1)
			return
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _clock >= 0.0:
		root.get_node("Game").set("time_of_day", _clock)
	if _elapsed > HARD_LIMIT:
		push_error("store_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	root.size = SIZE
	ui.call("set_ui_scale", ui_scale, false)
	await _frames(20)
	var tc: Node = get_first_node_in_group("touch_controls")
	if tc == null or not bool(tc.get("enabled")):
		push_error("store_shot: сенсорное управление не включено (нужен флаг --touch)")
		quit(1)
		return
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("store_shot: героя нет")
		quit(1)
		return
	# Прицел мыши в кадр не идёт: настоящая мышь у окна за экраном — где-то сбоку, а на
	# телефоне её нет вовсе (рамка цели копки hud._cross, призрак вещи из лапы hud._build_fx).
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	match view:
		"murgrad":
			await _murgrad(game, player)
		"light":
			await _light(game, player)
		"story":
			await _story(game, player)
		"coop":
			await _coop(game, player)
	if _failed:
		return
	# Камера: зум — как щипком на телефоне, взгляд — выше героя.
	var frame: Dictionary = FRAMES[view]
	player.get("view_zoom").call("skip_intro")
	player.get("view_zoom").call("set_now", float(frame["zoom"]))
	player.set("vel", Vector2.ZERO)
	player.set_physics_process(false)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		var look: Vector2 = frame["look"]
		cam.position_smoothing_enabled = false
		cam.position = Vector2(look.x, -look.y) * TILE
		cam.reset_smoothing()
	root.get_node("World").call("reveal_around", root.get_node("World").call("world_to_cell", player.global_position), 80)
	await _frames(30)
	_quiet_hud()
	await _frames(4)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty() or img.get_size() != SIZE:
		push_error("store_shot: кадр %s, а нужен %s" % [str(img.get_size()) if img != null else "пустой", str(SIZE)])
		quit(1)
		return
	var path: String = ProjectSettings.globalize_path(out_dir.path_join(String(FILES[view])))
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	img.convert(Image.FORMAT_RGB8)            # без прозрачности: магазину она не нужна, а файл легче
	var err: int = img.save_png(path)
	var bytes: int = FileAccess.get_file_as_bytes(path).size() if err == OK else 0
	print("store_shot: %s — %dx%d, %d КБ, код %d" % [path, img.get_width(), img.get_height(), bytes / 1024, err])
	quit(0 if err == OK else 1)


## Чистый кадр: стартовые строки ленты — не часть раскладки.
func _quiet_hud() -> void:
	var hud: Node = root.get_node("UI").get("hud")
	if hud != null:
		hud.call("clear_notes")


## Поставить часы суток кадра и остановить их (см. _clock).
func _hold_clock(game: Node, hour: float) -> void:
	_clock = hour
	game.set("time_of_day", hour)


func _fail(why: String) -> void:
	_failed = true
	push_error("store_shot: " + why)
	quit(1)


# ------------------------------------------------------------------ МУРГРАД

func _murgrad(game: Node, player: Node2D) -> void:
	var world: Node = root.get_node("World")
	world.set("village_force", 0)              # деревня на траве: её видно целиком
	if world.get("tilemap"):
		world.get("tilemap").clear()
	world.call("generate", int(world.get("world_seed")))
	game.call("reset_run")
	_hold_clock(game, 0.30)
	game.set("game_time", 40.0)
	await _frames(6)
	var vc: Vector2i = world.get("village_cell")
	if vc.x < 0:
		_fail("деревни нет")
		return
	player.global_position = world.cell_to_world(Vector2i(vc.x + 1, vc.y - 1))
	player.set("facing", -1)
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	# Кузнец говорит то, что сказал бы герою с пустым рюкзаком: слова — из самой игры.
	var village: GDScript = load("res://scripts/world/village.gd")
	var npcs: Array = world.get("village_npcs")
	if npcs.size() > SMITH:
		npcs[SMITH].say(String(village.call("talk", village.call("fresh_state"), SMITH, null)["say"]))
	await _frames(10)


# ------------------------------------------------------------------ МАШИНА ИЗ СВЕТА

## «Кодовый замок» из тетради схем: главный огонёк светит в дверь через две заслонки, над
## каждой — свой огонёк и рычаг. Оба рычага включены — дверь открыта. Схема встаёт по
## странице тетради так же, как её ставит мастерская (целиком и с углём в огоньках), — на
## ровной поляне у лагеря.
func _light(game: Node, player: Node2D) -> void:
	var world: Node = root.get_node("World")
	var ui: Node = root.get_node("UI")
	# Вечер: небо уже темнеет, и лучи видно лучше, а плашки «НОЧЬ … с» ещё нет — она встаёт с
	# сумерками (Balance.DUSK_START, 0,60).
	_hold_clock(game, 0.59)
	game.set("game_time", 40.0)
	await _frames(8)
	var spot: Vector2i = _meadow(world, player, MEADOW_W)
	if spot.x < 0:
		_fail("ровной поляны под схему рядом с лагерем нет")
		return
	# Схему тетрадь ставит от героя: в двух клетках перед ним. Потом он отойдёт назад.
	var stand: Vector2 = world.cell_to_world(Vector2i(spot.x + HERO_BUILDS, spot.y - 1)) + Vector2(0.0, -3.0)
	player.global_position = stand
	player.set("vel", Vector2.ZERO)
	player.set("facing", 1)
	player.set("look", Profile.DEFAULT_LOOK)
	await _frames(20)
	var ghost_plan: GDScript = load("res://scripts/world/ghost_plan.gd")
	var page: Dictionary = ui.get("schemes").PAGES[SCHEME_PAGE]
	var plan = ghost_plan.call("start", page, ghost_plan.call("anchor_for", player, page))
	game.set("creative", true)                 # целиком и даром схема встаёт только в мастерской
	plan.build_all(player)
	game.set("creative", false)
	if int(plan.pending()) != 0:
		var left: Array = []
		for e in plan.cells:
			if not bool(e["done"]):
				left.append("%s в %s" % [String(e["kind"]), str(e["c"])])
		_fail("схема «%s» не встала целиком: %s" % [String(page["title"]), ", ".join(left)])
		return
	var anchor: Vector2i = plan.cells[0]["c"]   # главный огонёк: нижний ряд, левая клетка
	for dx in [2, 4]:
		var lever = world.machines.get(anchor + Vector2i(dx, -2))
		if lever != null:
			lever.set_on(true)
	world.beams.mark_dirty()
	var door: Vector2i = anchor + Vector2i(7, 0)
	var opened: bool = false
	for i in 300:
		await process_frame
		if int(world.get_tile(door.x, door.y)) == IDs.T.LIGHT_DOOR_OPEN:
			opened = true
			break
	if not opened:
		_fail("дверь на луче не открылась")
		return
	ghost_plan.call("stop")                    # схема собрана: призрак больше не нужен
	# Вплотную к огоньку игра предлагает его забрать: плашка «Забрать» и рамка на огоньке
	# кадру ни к чему — герой смотрит на машину со стороны.
	player.global_position = stand - Vector2(float(HERO_BUILDS - HERO_STANDS) * TILE, 0.0)
	await _frames(20)


## Поляна под схему у лагеря: столько клеток травы подряд, где ничего не построено — ни
## домиков, ни фонтана, ни табличек — и рельеф почти ровный (перепад не больше двух клеток).
## Её остаётся подровнять: трава на одной высоте, над ней пусто. Что на ней росло — убрано
## так же, как это делает топор: растение «срублено», узел остаётся (номера растений не
## съезжают). Возвращает левую клетку травы или (−1, −1).
func _meadow(world: Node, player: Node2D, need: int) -> Vector2i:
	var surface: PackedInt32Array = world.get("surface")
	var camp: Vector2i = world.get("beacon_cell")
	var plants: Array = world.get("plants")
	# Что стоит в мире узлом и не растёт: по колонкам. Узлы мира висят под сценой или под
	# самим World: кто из них был «текущей сценой», когда мир строился. Что глубоко под землёй
	# (сундуки руин), поляне не мешает.
	var taken: Dictionary = {}
	for node in current_scene.get_children() + world.get_children():
		if not (node is Node2D) or node == player or plants.has(node) or (node as Node2D).global_position == Vector2.ZERO:
			continue
		var at: Vector2i = world.call("world_to_cell", (node as Node2D).global_position)
		if at.x < 0 or at.x >= surface.size() or at.y > surface[at.x] + 2:
			continue
		for dx in range(-3, 4):
			taken[at.x + dx] = true
	for step in range(MEADOW_NEAR, MEADOW_FAR):
		for side in [1, -1]:
			var x0: int = camp.x + side * step
			if x0 < 4 or x0 + need >= surface.size() - 4:
				continue
			var lo: int = surface[x0]
			var hi: int = surface[x0]
			var free: bool = true
			for x in range(x0, x0 + need):
				lo = mini(lo, surface[x])
				hi = maxi(hi, surface[x])
				if taken.has(x) or int(world.get_tile(x, surface[x])) != IDs.T.GRASS:
					free = false
					break
			if not free or hi - lo > 2:
				continue
			for x in range(x0, x0 + need):
				for y in range(hi - 9, hi):
					world.set_tile(x, y, IDs.T.AIR)
				world.set_tile(x, hi, IDs.T.GRASS)
			for p in plants:
				if not is_instance_valid(p):
					continue
				var trunk: int = (world.call("world_to_cell", (p as Node2D).global_position) as Vector2i).x
				if trunk >= x0 - 1 and trunk <= x0 + need:
					p.set("alive", false)
					(p as CanvasItem).queue_redraw()
			return Vector2i(x0, hi)
	return Vector2i(-1, -1)


# ------------------------------------------------------------------ ЗАДАНИЕ ИСТОРИИ

func _story(game: Node, player: Node2D) -> void:
	if not bool(game.call("in_mission")):
		_fail("главы нет — нужен флаг --mission=<глава> (Campaign.CHAPTERS)")
		return
	_hold_clock(game, float(game.get("time_of_day")))   # час, с которого глава начинается
	await _frames(40)
	# Глава начинается вплотную к жителю, с которым надо поговорить: подсказку «E» игра рисует
	# прямо на его мордочке, а имя — на высоте стрелки задания, буквы под стрелкой. Герой
	# встаёт в стороне и смотрит на него: стрелка задания на месте, лицо видно.
	var who: Node2D = null
	for npc in root.get_node("World").get("village_npcs"):
		if is_instance_valid(npc) and (npc as Node2D).visible and (who == null
				or (npc as Node2D).global_position.distance_to(player.global_position) < who.global_position.distance_to(player.global_position)):
			who = npc
	if who == null:
		_fail("жителя, с которым говорит глава, рядом нет")
		return
	player.global_position.x = who.global_position.x + STORY_ASIDE
	player.set("facing", -1)
	await _frames(10)


# ------------------------------------------------------------------ ВЧЕТВЕРОМ

func _coop(game: Node, player: Node2D) -> void:
	var net: Node = root.get_node("Net")
	var np: Node = current_scene.get("net_players")
	var chat: Node = current_scene.get("net_chat")
	if np == null or chat == null or not bool(net.call("is_host")):
		_fail("сессии нет")
		return
	_hold_clock(game, 0.34)
	game.set("game_time", 40.0)
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("facing", 1)
	# Товарищи кадра — не настоящие клиенты: слать им нечего и некуда. Без канала хост молчит
	# (Net.send_on), а не сыплет в журнал «unknown peer ID» на каждое письмо.
	net.set("_peer", null)
	# Товарищи: запись в списке игроков и герой, как после входа клиента.
	var peers: Dictionary = net.get("peers")
	for i in MATES.size():
		var id: int = 1000 + i
		var nick: String = String(MATES[i][0]) if Tr.language() == Tr.SOURCE else String(MATE_NICKS_OTHER[i])
		var info: Dictionary = {"peer": id, "slot": i + 1, "uid": 500 + i, "nick": nick,
				"look": MATES[i][1], "skills": 0, "tag": "%012x" % (0xabc000 + i)}
		peers[id] = info
		np.call("_on_peer_joined", id, info)
		var mate: Node2D = (np.get("heroes") as Dictionary)[id]
		mate.set_physics_process(false)
		mate.global_position = player.global_position + (MATES[i][2] as Vector2)
		mate.set("facing", int(MATES[i][3]))
	await _frames(20)
	for i in MATES.size():
		if int(MATES[i][4]) >= 0:
			chat.call("_show", i + 1, false, int(MATES[i][4]), "")
	chat.call("_show", 0, false, 15, "")
	await _frames(6)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
