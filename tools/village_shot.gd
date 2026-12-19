extends SceneTree
## Кадр Мурграда (docs/cats.md): деревня котиков днём, герой-котик среди жителей,
## Рыжик говорит облачком. Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/village_shot.gd -- --seed=31337 [--out=res://…png] [--night]

const HARD_LIMIT: float = 25.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/village.png"
var _night: bool = false
## Кадр изнутри домика жителя (номер) или -1 — улица.
var _inside: int = -1
var _cam_cell: Vector2i = Vector2i(0, -5)
var _zoom: float = 3.0
## Навести камеру на первую пальму или лиану: --find=palm | --find=liana; на приставную
## лестницу у домика жителя: --find=ladder; котик на санках на снежной крыше своего сруба:
## --find=ski_roof (с --biome=snow); росток, юное дерево и взрослое: --find=young_tree; ящик
## «Трюм» в кабине котолёта с грузом в отсеке (созвездие с соседом): --find=cabin_hold; доска
## почты с заказом мира созвездия и обменом излишками: --find=mail_barter; очередь прилавка у
## стены и ступеньки (покупатели идут по полу): --find=stall_lane; котик несёт могилку в лапах
## (перенос, #1528): --find=grave_move.
var _find: String = ""
## Строки уведомлений, которые кадр показывает уже после того, как убрал строки загрузки.
var _notes_after: Array = []
## Мир другого биома (--biome=snow): одёжка котиков и враги края (BiomeStyle).
var _biome: String = ""
## Где Мурград (--village=sky|deep|surface, docs/hidden_village.md); −1 — по сиду.
var _village: int = -1


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--night":
			_night = true
		elif a.begins_with("--inside="):
			_inside = int(a.substr(9))
		elif a.begins_with("--find="):
			_find = a.substr(7)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
		elif a.begins_with("--biome="):
			_biome = a.substr(8)
		elif a.begins_with("--village="):
			_village = {"surface": 0, "sky": 1, "deep": 2}.get(a.substr(10), -1)
		elif a.begins_with("--cam="):
			var p: PackedStringArray = a.substr(6).split(",")
			_cam_cell = Vector2i(int(p[0]), int(p[1]))
	if DisplayServer.get_name() == "headless":
		print("village_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("village_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	if _village >= 0:
		world.set("village_force", _village)
	if _biome != "" or _village >= 0:
		if _biome != "":
			world.set("biome", _biome)
		if world.get("tilemap"):
			world.get("tilemap").clear()
		world.call("generate", int(world.get("world_seed")))
		game.call("reset_run")
	game.set("time_of_day", 0.80 if _night else 0.30)
	game.set("game_time", 30.0)
	await _frames(6)
	var vc: Vector2i = world.get("village_cell")
	if vc.x < 0:
		push_error("village_shot: деревни нет")
		quit(1)
		return
	var player: Node2D = current_scene.get("player")
	var npcs: Array = world.get("village_npcs")
	if player != null:
		player.global_position = world.cell_to_world(Vector2i(vc.x + 1, vc.y - 1))
		player.set("facing", -1)
		player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
		world.reveal_around(vc, 60 if _biome == "" else 130)
		# Показ двора в начале новой игры (ViewZoom.intro) двигает родителя камеры: камера,
		# поставленная поверх него, после показа съезжала на его сдвиг (кадр прилавка с 11.12 —
		# земля на весь кадр, прилавок у верхнего края). Как в остальных инструментах съёмки.
		player.get("view_zoom").call("skip_intro")
		var cam: Camera2D = player.get("camera")
		if cam != null:
			cam.position_smoothing_enabled = false
			cam.zoom = Vector2(_zoom, _zoom)
			cam.global_position = world.cell_to_world(vc + _cam_cell)
			cam.reset_smoothing()
	if _find != "" and _find != "skills" and player != null:
		var target: Vector2 = Vector2.INF
		if _find == "palm" or _find == "spruce" or _find == "mushroom":
			for p in world.get("plants"):
				if String(p.kind) == _find:
					target = p.global_position + Vector2(0.0, -40.0)
					break
		elif _find == "ladder" or _find.begins_with("ladder:"):
			# Приставная лестница (#1010): домик, на крышу которого с земли не залезть (--find=ladder:N —
			# у жителя N); котик — на ступеньке.
			var want: int = int(_find.substr(7)) if _find.begins_with("ladder:") else -99
			for h in world.get("village_houses"):
				var plan: Dictionary = h.get("ladder")
				if plan.is_empty() or (want != -99 and int(h.call("owner_index")) != want):
					continue
				var base: Vector2 = h.get("floor_left")
				target = base + Vector2(float(plan["x0"]) + 28.0, float(plan["top"]) * 0.55)
				player.global_position = base + Vector2((float(plan["x0"]) + float(plan["x1"])) * 0.5,
						float((plan["rungs"] as PackedFloat32Array)[0]) - 11.5)
				break
		elif _find == "ski_roof":
			# Санки по снежной крыше (#1010, --biome=snow): котик на санках на скате своего сруба —
			# санки лежат по скату. Ход героя стоит: на снежном скате он сразу поехал бы.
			var vh_script = load("res://scripts/entities/village_house.gd")
			for h in world.get("village_houses"):
				if int(h.call("owner_index")) != -1:
					continue
				var roof: PackedVector2Array = PackedVector2Array()
				for l in h.call("ledges"):
					var line: PackedVector2Array = l
					if line.size() == 3 and line[1].y < line[0].y and (roof.is_empty() or line[1].y < roof[1].y):
						roof = line
				if roof.is_empty():
					break
				var rx: float = lerpf(roof[1].x, roof[2].x, 0.45)
				var ry: float = float(vh_script.line_y(roof, rx))
				var inv4 = player.get("inv")
				inv4.slots[0] = ItemStack.new(int(IDs.I.SLED), 1)
				inv4.selected = 0
				player.global_position = Vector2(rx, ry - 11.01)
				player.set("on_ground", true)
				player.set("on_ledge", true)
				player.set("on_slope", true)
				player.set("_slope_snow", true)
				player.set("_slope_dy", (roof[2].y - roof[1].y) / maxf(roof[2].x - roof[1].x, 1.0))
				player.set("facing", 1)
				player.set_physics_process(false)
				player.queue_redraw()
				target = Vector2(roof[1].x + 8.0, roof[1].y + 24.0)
				break
		elif _find == "young_tree":
			# Юное дерево (#955): четыре яблони в ряд — росток, юное дерево двух размеров и взрослое.
			# Время посадки — после начала мира (born < 0 — «выросло само»), герой — посреди ряда:
			# камера идёт за ним.
			var yx: int = vc.x + 30
			var yg: int = int(world.surface[yx])
			for x in range(yx - 4, yx + 36):
				for y in range(yg - 9, yg):
					world.set_tile(x, y, 0)   # воздух
				world.set_tile(x, yg, int(IDs.T.GRASS))
				world.set_tile(x, yg + 1, int(IDs.T.DIRT))
			for p in world.get("plants"):
				var ppx: float = (p as Node2D).global_position.x
				if ppx > float((yx - 6) * 16) and ppx < float((yx + 38) * 16):
					(p as Node2D).visible = false
			game.set("game_time", 1000.0)
			var grow: float = 200.0
			var stages: Array = [0.35, 0.65, 0.85, 1.0]
			for k in stages.size():
				var np = world.call("add_planted", "apple", yx + 10 + k * 7, yg, 1000.0 - grow * float(stages[k]), 0, "")
				print("village_shot: яблоня ", np.global_position, " рост ", np.call("growth"), " размер ", np.call("young_scale"),
						" вид ", np.call("variant"))
			player.global_position = world.cell_to_world(Vector2i(yx + 21, yg - 1))
			target = world.cell_to_world(Vector2i(yx + 21, yg - 3))
		elif _find == "lake":
			var lakes: Array = world.get("lakes")
			if not lakes.is_empty():
				var lk: Array = lakes[0]
				target = world.cell_to_world(Vector2i(int(lk[0]) + int(lk[1]) / 2, int(lk[2]) + 1))
		elif _find == "worm":
			# Червь края (BiomeStyle.WORMS): комната в глубине, червь рядом, свет фонарей.
			var wx: int = vc.x + 20
			var wy: int = int(world.surface[wx]) + 34
			for x in range(wx - 12, wx + 13):
				for y in range(wy - 5, wy + 1):
					world.set_tile(x, y, 0)   # воздух
				world.set_tile(x, wy + 1, 1)   # камень под лапами
			player.global_position = world.cell_to_world(Vector2i(wx - 6, wy))
			var wm = game.call("spawn_worm_near", player, 11)
			if wm != null:
				# След головы заново: червь вытянулся волной справа налево.
				var head: Vector2 = world.cell_to_world(Vector2i(wx + 2, wy - 2))
				wm.set("_path", PackedVector2Array())
				for k in 60:
					wm.global_position = head + Vector2(90.0 - float(k) * 1.5, roundf(sin(float(k) * 0.12) * 6.0))
					wm.call("_remember")
				wm.set_physics_process(false)
				wm.set("dir", Vector2.LEFT)
			world.set_tile(wx - 2, wy - 5, int(IDs.T.LIGHT_CRYSTAL))
			world.set_tile(wx + 8, wy - 5, int(IDs.T.LIGHT_CRYSTAL))
			target = world.cell_to_world(Vector2i(wx, wy - 2))
		elif _find == "logic":
			# Кодовый замок (docs/logic.md): два рычага — две заслонки «ДА» — дверь на луче.
			var lx: int = vc.x + 46
			var g: int = int(world.surface[lx])
			for x in range(lx - 2, lx + 14):
				for y in range(g - 9, g):
					world.set_tile(x, y, 0)
				world.set_tile(x, g, int(IDs.T.STONE))
			var mb = load("res://scripts/machines/machine_base.gd")
			var put = func(kind: String, c: Vector2i, d: int):
				mb.place_machine(kind, c)
				var m = world.machines.get(c)
				m.dir = d
				m._on_turned()
				return m
			var a = put.call("Ember", Vector2i(lx, g - 1), 0)
			a.add_coal(3)
			var s1 = put.call("Shutter", Vector2i(lx + 3, g - 1), 0)
			s1.set_mode(1)
			var s2 = put.call("Shutter", Vector2i(lx + 6, g - 1), 0)
			s2.set_mode(1)
			var gl = put.call("ColorGlass", Vector2i(lx + 8, g - 1), 0)
			gl.set_filter(1)
			for k in 2:
				var cx: int = lx + 3 + k * 3
				var e = put.call("Ember", Vector2i(cx, g - 6), 1)
				e.add_coal(3)
				e.set_color(2 if k == 0 else 4)
				var lv = put.call("Lever", Vector2i(cx, g - 4), 0)
				lv.set_on(true)
			world.set_tile(lx + 10, g - 1, int(IDs.T.LIGHT_DOOR))
			world.set_tile(lx + 10, g - 2, int(IDs.T.LIGHT_DOOR))
			player.global_position = world.cell_to_world(Vector2i(lx - 1, g - 1))
			target = world.cell_to_world(Vector2i(lx + 5, g - 4))
		elif _find == "ski_lift":
			# Канатка (docs/ski.md, пакет 2): гора из снега, опора на краю плато и опора
			# у подножия, канат над склоном, котик едет в гондоле.
			var lx0: int = vc.x + 34
			var lg: int = int(world.surface[lx0])
			var ltop: int = lg - 12
			for x in range(lx0 - 2, lx0 + 30):
				for y in range(ltop - 8, lg + 1):
					world.set_tile(x, y, 0)
				world.set_tile(x, lg, int(IDs.T.SNOW))
			for x in range(lx0, lx0 + 5):
				for y in range(ltop, lg):
					world.set_tile(x, y, int(IDs.T.SNOW))
			for i in 9:
				world.set_tile(lx0 + 5 + i, ltop + i, int(IDs.T.SNOW_RAMP_L))
				for y in range(ltop + i + 1, lg):
					world.set_tile(lx0 + 5 + i, y, int(IDs.T.SNOW))
			var lrun: int = ltop + 9
			for x in range(lx0 + 14, lx0 + 30):
				for y in range(lrun, lg):
					world.set_tile(x, y, int(IDs.T.SNOW))
			for p in world.get("plants"):
				var ppx: float = (p as Node2D).global_position.x
				if ppx > float((lx0 - 4) * 16) and ppx < float((lx0 + 32) * 16):
					(p as Node2D).visible = false
			world.reveal_around(Vector2i(lx0 + 12, ltop), 40)
			var mbl = load("res://scripts/machines/machine_base.gd")
			var pa: Vector2i = Vector2i(lx0 + 4, ltop - 1)
			var pb: Vector2i = Vector2i(lx0 + 22, lrun - 1)
			mbl.place_machine("Pylon", pa)
			mbl.place_machine("Pylon", pb)
			var cw = world.get("cableway")
			print("village_shot: канат ", cw.can_link(pa, pb))
			cw.link(pa, pb)
			cw.add_cabin(pb)
			var cab: Dictionary = cw.cabins[0]
			cab["f"] = 0.45
			cab["goal"] = pa
			cab["st"] = 1
			player.set("riding", int(cab["id"]))
			player.set("facing", -1)
			player.global_position = cw.seat(cab)
			var inv2 = player.get("inv")
			inv2.slots[0] = ItemStack.new(int(IDs.I.SKIS), 1)
			inv2.selected = 0
			target = world.cell_to_world(Vector2i(lx0 + 13, ltop + 3))
		elif _find == "lift":
			# Автоматический лифт (docs/ski.md, пакет 2): шахта в клетку шириной, опора на
			# дне и опора над шахтой, огонёк светит в нижнюю — кабинка ходит сама.
			var sx2: int = vc.x + 40
			var g2: int = int(world.surface[sx2])
			for y in range(g2 - 4, g2 + 12):
				world.set_tile(sx2, y, 0)
			for x in range(sx2 - 4, sx2 + 5):
				for y in range(g2 - 4, g2):
					world.set_tile(x, y, 0)
				world.set_tile(x, g2, int(IDs.T.STONE) if x != sx2 else 0)
			for x in range(sx2 - 4, sx2):
				for y in range(g2 + 9, g2 + 12):
					world.set_tile(x, y, 0)
				world.set_tile(x, g2 + 12, int(IDs.T.STONE))
			world.set_tile(sx2, g2 + 12, int(IDs.T.STONE))
			world.set_tile(sx2 - 4, g2 + 11, int(IDs.T.LIGHT_CRYSTAL))
			world.reveal_around(Vector2i(sx2, g2 + 5), 30)
			var mb3 = load("res://scripts/machines/machine_base.gd")
			var lo: Vector2i = Vector2i(sx2, g2 + 11)
			var hi: Vector2i = Vector2i(sx2, g2 - 1)
			mb3.place_machine("Pylon", lo)
			mb3.place_machine("Pylon", hi)
			mb3.place_machine("Ember", Vector2i(sx2 - 3, g2 + 11))
			var em = world.machines.get(Vector2i(sx2 - 3, g2 + 11))
			em.dir = 0
			em._on_turned()
			em.add_coal(3)
			var cw2 = world.get("cableway")
			print("village_shot: лифт ", cw2.can_link(lo, hi))
			cw2.link(lo, hi)
			cw2.add_cabin(lo)
			var cab2: Dictionary = cw2.cabins[0]
			cab2["f"] = 0.4
			cab2["goal"] = hi
			cab2["st"] = 1
			player.set("riding", int(cab2["id"]))
			player.global_position = cw2.seat(cab2)
			target = world.cell_to_world(Vector2i(sx2 + 3, g2 + 8))
		elif _find == "ski" or _find == "ski_air":
			# Горнолыжный курорт (docs/ski.md): склон из горок ◣, выкат, трамплин ◢ и
			# котик на санках (ski) или на сноуборде в сальто над трамплином (ski_air).
			var sx0: int = vc.x + 34
			var g0: int = int(world.surface[sx0])
			var top: int = g0 - 12
			for x in range(sx0 - 2, sx0 + 30):
				for y in range(top - 8, g0 + 1):
					world.set_tile(x, y, 0)
				world.set_tile(x, g0, int(IDs.T.SNOW))
			for x in range(sx0, sx0 + 5):
				for y in range(top, g0):
					world.set_tile(x, y, int(IDs.T.SNOW))
			for i in 9:
				world.set_tile(sx0 + 5 + i, top + i, int(IDs.T.SNOW_RAMP_L))
				for y in range(top + i + 1, g0):
					world.set_tile(sx0 + 5 + i, y, int(IDs.T.SNOW))
			var run: int = top + 9
			for x in range(sx0 + 14, sx0 + 30):
				for y in range(run, g0):
					world.set_tile(x, y, int(IDs.T.SNOW))
			var jx: int = sx0 + 20
			world.set_tile(jx, run - 1, int(IDs.T.SNOW_RAMP_R))
			world.set_tile(jx + 1, run - 2, int(IDs.T.SNOW_RAMP_R))
			world.set_tile(jx + 1, run - 1, int(IDs.T.SNOW))
			world.set_tile(jx + 2, run - 2, int(IDs.T.SNOW_HALF))
			for x in range(jx + 3, sx0 + 30):
				for y in range(run, g0):
					world.set_tile(x, y, 0)
			world.reveal_around(Vector2i(sx0 + 12, top), 40)
			var inv = player.get("inv")
			var gear: int = int(IDs.I.SLED) if _find == "ski" else int(IDs.I.SNOWBOARD)
			inv.slots[0] = ItemStack.new(gear, 1)
			inv.selected = 0
			player.set("facing", 1)
			for p in world.get("plants"):
				var px: float = (p as Node2D).global_position.x
				if px > float((sx0 - 4) * 16) and px < float((sx0 + 32) * 16):
					(p as Node2D).visible = false
			if _find == "ski":
				# Стоит на горке ◣ углом: левый край тела — на снегу (World.move_hero).
				player.global_position = Vector2(float((sx0 + 9) * 16 + 10), float((top + 4) * 16 + 4) - 11.0)
				player.set("vel", Vector2(220.0, 0.0))
				player.set("on_ground", true)
				player.set_physics_process(false)
			else:
				player.global_position = Vector2(float((jx + 3) * 16), float((run - 5) * 16))
				player.set("vel", Vector2(260.0, -120.0))
				player.set("on_ground", false)
				player.set("_ski_air", true)
				player.set("_rode_snow", true)   # в воздух поставлен кодом: «слетел со снега»
				player.set("ski_trick", 0.3)
				player.set_physics_process(false)
			player.call("queue_redraw")
			target = world.cell_to_world(Vector2i(sx0 + 14, top + 4) if _find == "ski" else Vector2i(jx, run - 4))
		elif _find == "worm_shaft":
			# Шахта героя сквозь глиняные пласты (#418): червь появляется в пласте и ползёт.
			var sx: int = vc.x + 40
			var top: int = int(world.surface[sx])
			var bottom: int = top + Balance.WORM_DEPTH + 12
			for y in range(top - 1, bottom + 1):
				world.set_tile(sx, y, 0)
				world.set_tile(sx + 1, y, 0)
			world.reveal_around(Vector2i(sx, bottom - 10), 40)
			player.global_position = world.cell_to_world(Vector2i(sx, bottom))
			var wm2 = game.call("spawn_worm_near", player, 11)
			if wm2 != null:
				player.set("noise", 46.0)
			target = world.cell_to_world(Vector2i(sx, bottom - 8))
		elif _find == "giant" or _find == "ninja" or _find == "giant_smash":
			# Котики-мобы (docs/cats.md): Большой Мур у дома; ниндзя — отряд ночью у героя.
			var game2: Node = root.get_node("Game")
			game2.call("_tick_giant")
			var g = game2.call("giant")
			if g != null:
				target = g.global_position + Vector2(-20.0, -10.0)
				if _find == "giant_smash":
					# Сердитый Мур упёрся в стену из блоков — «БАМ!», стена трескается.
					var gc0: Vector2i = world.world_to_cell(g.global_position)
					var wx: int = gc0.x + 2
					var fy: int = int(world.surface[wx])
					for y in range(fy - 5, fy):
						world.set_tile(wx, y, 17)   # стена станции (обшивка)
						world.set_tile(wx + 1, y, 1)
					g.set("facing", 1)
					g.set("state", 2)   # сердится
					g.set("_smash_t", 0.4)
					g.set("_bam_t", 0.8)
					g.get("_cracks")[Vector2i(wx, fy - 2)] = 2.0
					g.get("_cracks")[Vector2i(wx, fy - 3)] = 2.0
					g.set_physics_process(false)
					g.queue_redraw()
					player.global_position = world.cell_to_world(Vector2i(wx + 6, fy - 1))
					target = g.global_position + Vector2(24.0, -14.0)
				if _find == "ninja":
					player.global_position = g.global_position + Vector2(-260.0, 0.0)
					game2.set("time_of_day", 0.80)
					var squad: Array = game2.call("spawn_ninja_squad", 7)
					for n in squad:
						n.set_physics_process(false)
						n.global_position = player.global_position + Vector2(60.0 + 40.0 * float(squad.find(n)), 0.0)
					if not squad.is_empty():
						squad[0].set("state", 1)   # замах: на лапке блестит звёздочка
						var s = load("res://scripts/entities/shuriken.gd").create(squad[0].global_position + Vector2(-30.0, -6.0),
								Vector2(-190.0, 0.0), squad[0])
						world.call("add_world_node", s)
						s.set_physics_process(false)
						s.global_position = squad[0].global_position + Vector2(-30.0, -6.0)
					target = player.global_position + Vector2(60.0, -10.0)
				else:
					g.set("state", 0)
		elif _find in ["rocket", "rocket_cd", "cabin", "cabin_map", "cabin_hold", "storage", "flight", "build"]:
			# Котолёт (docs/rocket.md): площадка у места высадки, доска склада и сундуки.
			var v = game.get("voyage")
			var sp: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var pad: Vector2i = v.find_pad(sp + Vector2i(14, 0))
			v.rocket_cell = pad
			v.rocket_build = 0.55 if _find == "build" else 1.0
			v._sync_rocket_node()
			var bc: Vector2i = Vector2i(pad.x - 5, pad.y)
			# Машины — через load: в режиме --script автозагрузки при компиляции не видны.
			var mbase = load("res://scripts/machines/machine_base.gd")
			if mbase.place_machine("Storage", bc):
				mbase.place_machine("Chest", bc + Vector2i(-1, 0))
				mbase.place_machine("Chest", bc + Vector2i(-2, 0))
				var ch = world.machines.get(bc + Vector2i(-1, 0))
				ch.receive_item(IDs.I.STONE, 80)
				ch.receive_item(IDs.I.LOG, 12)
				ch.receive_item(IDs.I.APPLE, 8)
				ch.receive_item(IDs.I.COAL, 5)
			v._recount()
			target = v.rocket.door_pos() + Vector2(-30.0, -30.0)
			if _find == "rocket_cd":
				v.countdown = 7.4
			if _find == "flight":
				v.flight = 2.0
			if _find == "storage":
				v.rocket_cell = Vector2i(-1, -1)
				v._sync_rocket_node()
				v._recount()
				target = world.cell_to_world(bc) + Vector2(-40.0, -20.0)
				player.global_position = target + Vector2(30.0, 0.0)
				root.get_node("UI").call("open_storage")
			if _find == "cabin_hold":
				# Созвездие с соседом (ADR-009 § 7): папка с карточкой «Космосклона» — ящик «Трюм»
				# в кабине открыт; в отсеке героя три стопки груза.
				var links = load("res://scripts/net/links.gd")
				links.set("forced", true)
				links.configure("user://links_shot_%d/" % OS.get_process_id(), "home")
				var wdir: String = String(links.get("dir")) + "worlds"
				DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(wdir))
				var fcard: FileAccess = FileAccess.open(wdir + "/kosmo.json", FileAccess.WRITE)
				fcard.store_string(JSON.stringify({"id": "kosmo", "name": "Космосклон", "biome": "snow", "port": 24652,
						"addrs": [], "t": Time.get_unix_time_from_system() + 600.0, "players": 0, "max": 8,
						"proto": int(root.get_node("Net").get("PROTO"))}))
				fcard.close()
				links.neighbors(true)
				v._recount()
				player.set("net_uid", 4242)
				v.hold.receive(4242, [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20], [IDs.I.COAL, 10]])
			if _find == "cabin" or _find == "cabin_map" or _find == "cabin_hold":
				player.global_position = v.rocket.door_pos() + Vector2(0.0, 4.0)
				player.call("_enter_house", v.rocket)
				var it2 = v.rocket.interior
				player.global_position = it2.door_spawn() + Vector2(70.0, 0.0)
				if _find == "cabin_hold":
					# У ящика «Трюм» с пустой лапой: подсказка «забрать из трюма».
					for it3 in it2.items:
						if String(it3["kind"]) == "hold":
							player.global_position = it2.item_pos(it3)
					var pinv = player.get("inv")
					for k in pinv.hotbar_size:
						if pinv.slots[k].is_empty():
							pinv.selected = k
							break
				target = it2.global_position + Vector2(it2.cols * 8.0, -40.0)
				var cam4: Camera2D = player.get("camera")
				if cam4 != null:
					cam4.global_position = target
					cam4.reset_smoothing()
				target = Vector2.INF
				if _find == "cabin_map":
					# Карта в кабине — вид телескопа от бортового компьютера.
					root.get_node("UI").call("open_telescope", player, true)
		elif _find.begins_with("pack"):
			# Свой мир сервера (--world=файл): камера на постройку файла номер N (--find=pack:N).
			var idx: int = int(_find.get_slice(":", 1)) if _find.contains(":") else 0
			var ps: Array = world.get("pack_structures")
			if idx < ps.size():
				var rc: Rect2i = ps[idx]["rect"]
				target = world.cell_to_world(rc.position + rc.size / 2)
		elif _find == "graves":
			# Могилки (Graves): витрина — все виды мест рядком, у каждой своя форма и украшение.
			var sp3: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var kinds: Array = ["meadow", "snow", "mushroom", "cave", "deep", "water", "lava", "village", "camp",
					"peak", "ash", "city"]
			var causes: Array = ["fall", "shadow", "", "worm", "lava", "drown", "lava", "giant", "ninja",
					"fall", "worm", "ninja"]
			var list: Array = []
			for k in kinds.size():
				var gx: int = sp3.x + 24 + k * 3
				list.append({"x": gx, "y": int(world.surface[gx]) - 1, "nick": ["Пятныш", "Рыжик", "Мятка"][k % 3],
						"coat": (k * 5) % 16, "day": 2 + k, "cause": causes[k], "kind": kinds[k],
						"seed": 1000 + k * 7777, "flowers": k % 4, "life": 1 + k % 3, "depth": 12})
			world.call("set_graves", list)
			# Кусты и деревья под витриной прячем: камни видно целиком.
			for p in world.get("plants"):
				var gpx: float = (p as Node2D).global_position.x
				if gpx > float((sp3.x + 22) * 16) and gpx < float((sp3.x + 26 + kinds.size() * 3) * 16):
					(p as Node2D).visible = false
			var mid3: int = sp3.x + 24 + (kinds.size() * 3) / 2
			target = world.cell_to_world(Vector2i(mid3, int(world.surface[mid3]) - 2))
		elif _find == "grave_move":
			# Могилку можно перенести (#1528, docs/cats.md): котик несёт свою могилку в лапах над
			# головой, рядом стоит чужая; плашка говорит, как поставить.
			var sp4: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var gx4: int = sp4.x + 26
			var who4: String = String(player.call("grave_nick"))
			world.call("set_graves", [
				{"x": gx4 + 2, "y": int(world.surface[gx4 + 2]) - 1, "nick": "Мятка", "coat": 5, "day": 3, "cause": "fall",
						"kind": "meadow", "seed": 8777, "flowers": 2, "life": 1, "depth": 0},
				{"x": gx4 - 3, "y": int(world.surface[gx4 - 3]) - 1, "nick": who4, "coat": 0, "day": 2, "cause": "",
						"kind": "meadow", "seed": 1000, "flowers": 1, "life": 2, "depth": 0, "lift": who4},
			])
			for p in world.get("plants"):
				var gpx4: float = (p as Node2D).global_position.x
				if gpx4 > float((gx4 - 8) * 16) and gpx4 < float((gx4 + 8) * 16):
					(p as Node2D).visible = false
			player.global_position = Vector2(float(gx4 * 16) + 8.0, float(int(world.surface[gx4]) * 16) - 11.5)
			player.set("facing", 1)
			target = player.global_position + Vector2(0.0, -20.0)
		elif _find == "blocks":
			# Сверка блоков: у лагеря — по столбику 2×3 каждого блока, который ставит игрок
			# (все "tile:" предметы), над ровной землёй; под ними — земля мира.
			var db: Node = root.get_node("DB")
			var sp2: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var ids2: Array = []
			for iid in db.item_defs.keys():
				var pl: String = db.item_place(int(iid))
				if pl.begins_with("tile:") and not db.item_legacy(int(iid)):
					ids2.append(int(pl.substr(5)))
			var x0: int = sp2.x + 4
			var gy: int = int(world.surface[x0])
			for k in ids2.size():
				for dx in 2:
					var cx: int = x0 + k * 3 + dx
					for dy in range(1, 12):
						world.set_tile(cx, gy - dy, 0)
					for dy2 in range(0, 3):
						world.set_tile(cx, gy - 1 - dy2, int(ids2[k]))
				for dy3 in range(1, 12):
					world.set_tile(x0 + k * 3 + 2, gy - dy3, 0)
			target = world.cell_to_world(Vector2i(x0 + ids2.size() * 3 / 2, gy - 3))
		elif _find == "fireworks":
			# Фейерверки: герой на элитрах в рывке (след искр) и салют над ним.
			var sp4: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var gx2: int = sp4.x + 20
			target = world.cell_to_world(Vector2i(gx2, int(world.surface[gx2]) - 9))
			player.inv.add(IDs.I.ELYTRA, 1)
			player.inv.add(IDs.I.FIREWORK, 5)
			player.set("gliding", true)
			player.set("boost_t", 30.0)
			player.set("glide_pitch", -0.8)
			player.set("facing", 1)
			player.set("vel", Vector2(180.0, -200.0))
		elif _find in ["sleep", "collapse", "tired"]:
			# Усталость и сон: лежанка у лагеря, герой спит на ней (sleep), свалился с ног
			# рядом (collapse) или зевает (tired).
			var sp5: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx5: int = sp5.x + 6
			var by5: int = int(world.surface[bx5]) - 1
			for dx5 in range(-3, 4):
				for dy5 in range(0, 4):
					world.set_tile(bx5 + dx5, by5 - dy5, 0)
			var mb5 = load("res://scripts/machines/machine_base.gd")
			mb5.place_machine("CatBed", Vector2i(bx5, by5))
			var bed5 = world.machines.get(Vector2i(bx5, by5))
			target = world.cell_to_world(Vector2i(bx5, by5 - 1))
			player.set("look", Profile.DEFAULT_LOOK)
			if _find == "sleep":
				player.set("fatigue", 60.0)
				player.call("sleep_on_bed", bed5.call("sleep_spot"))
			elif _find == "collapse":
				player.set("fatigue", 99.99)
			else:
				player.set("fatigue", 80.0)
		elif _find == "worm_pet":
			# Ручной червь (docs/worms.md): четыре норы — малыш дома; второй уровень с Каменным
			# зубом спит (нора с цветами и фонариком); взрослый с Кристальным буром сыт пирогом
			# (нора украшена целиком); четвёртый в рейсе. Кормушка, ящик запроса и дикий червь
			# с двумя сердечками рядом.
			var sp6: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx6: int = sp6.x + 8
			var by6: int = int(world.surface[bx6]) - 1
			for dx6 in range(-8, 16):
				for dy6 in range(0, 5):
					world.set_tile(bx6 + dx6, by6 - dy6, 0)
				world.set_tile(bx6 + dx6, by6 + 1, int(IDs.T.GRASS))
			for p in world.get("plants"):
				var wpx: float = (p as Node2D).global_position.x
				if wpx > float((bx6 - 6) * 16) and wpx < float((bx6 + 17) * 16):
					(p as Node2D).visible = false
			var mb6 = load("res://scripts/machines/machine_base.gd")
			var kinds6: Array = [["WormFeeder", -1], ["WormBurrow", 1], ["RequestBox", 3], ["WormBurrow", 6], ["WormBurrow", 9],
					["WormBurrow", 12]]
			for k6 in kinds6:
				mb6.place_machine(String(k6[0]), Vector2i(bx6 + int(k6[1]), by6))
			world.machines[Vector2i(bx6 - 1, by6)].receive_item(int(IDs.I.APPLE), 6)
			# Клетка, состояние (1 дома, 3 спит, 2 в рейсе), имя, рейсов, снаряжение, украшений, пирог.
			var states6: Array = [[1, 1, 3, 2, 0, 0, 0], [6, 3, 7, 25, 1, 2, 0], [9, 1, 11, 70, 2, 4, 2], [12, 2, 5, 8, 0, 1, 0]]
			for s6 in states6:
				var hole = world.machines[Vector2i(bx6 + int(s6[0]), by6)]
				hole.adopt(player, int(s6[2]))
				hole.set("state", int(s6[1]))
				hole.set("trips", int(s6[3]))
				hole.set("gear", int(s6[4]))
				hole.set("decor", int(s6[5]))
				hole.set("boost", int(s6[6]))
				hole.set("progress", 0.6)
				hole.set("_pet_t", 0.9 if int(s6[0]) == 1 else 0.0)
				hole.set_process(false)
				hole.queue_redraw()
			var wild = load("res://scripts/entities/giant_worm.gd").create(world.cell_to_world(Vector2i(bx6 - 4, by6 - 1)), 7)
			world.call("add_world_node", wild)
			wild.set("_path", PackedVector2Array())
			for k7 in 60:
				wild.global_position = world.cell_to_world(Vector2i(bx6 - 5, by6 - 1)) + Vector2(-90.0 + float(k7) * 1.5, roundf(sin(float(k7) * 0.12) * 5.0))
				wild.call("_remember")
			wild.set_physics_process(false)
			wild.set("dir", Vector2.RIGHT)
			wild.set("hearts", 2)
			player.inv.slots[0] = ItemStack.new(int(IDs.I.APPLE), 4)
			player.inv.slots[1] = ItemStack.new(int(IDs.I.WORM_BURROW), 1)
			player.inv.slots[2] = ItemStack.new(int(IDs.I.WORM_FEEDER), 1)
			player.inv.slots[3] = ItemStack.new(int(IDs.I.REQUEST_BOX), 1)
			player.inv.slots[4] = ItemStack.new(int(IDs.I.WORM_SCALE), 3)
			player.inv.slots[5] = ItemStack.new(int(IDs.I.WORM_TOOTH), 1)
			player.inv.slots[6] = ItemStack.new(int(IDs.I.WORM_DRILL), 1)
			player.inv.selected = 0
			player.set("facing", -1)
			player.set("look", Profile.DEFAULT_LOOK)
			player.global_position = world.cell_to_world(Vector2i(bx6 - 3, by6)) + Vector2(8.0, -3.0)
			target = world.cell_to_world(Vector2i(bx6 + 4, by6 - 2))
		elif _find == "workers":
			# Хозяйство (docs/workers.md, этап 1): копилка, корзина с сундуком и яблоней, тележка
			# между двумя сундуками; работники — в пути, ждёт рыбку, спит.
			var sp8: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx8: int = sp8.x + 8
			var by8: int = int(world.surface[bx8]) - 1
			for dx8 in range(-8, 22):
				for dy8 in range(0, 5):
					world.set_tile(bx8 + dx8, by8 - dy8, 0)
				world.set_tile(bx8 + dx8, by8 + 1, int(IDs.T.GRASS))
			for p8 in world.get("plants"):
				var wpx8: float = (p8 as Node2D).global_position.x
				if wpx8 > float((bx8 - 6) * 16) and wpx8 < float((bx8 + 23) * 16):
					(p8 as Node2D).visible = false
			var mb8 = load("res://scripts/machines/machine_base.gd")
			for k8 in [["Pail", -2], ["Basket", 0], ["Chest", 1], ["Chest", 8], ["Cart", 9], ["Chest", 14], ["Basket", 17],
					["Cart", 19]]:
				mb8.place_machine(String(k8[0]), Vector2i(bx8 + int(k8[1]), by8))
			world.call("add_planted", "apple", bx8 + 5, by8 + 1, -1.0)
			world.machines[Vector2i(bx8 - 2, by8)].set("fish", 14)
			# Клетка, имя, состояние (2 в пути, 3 ждёт рыбку, 4 спит), доля ходки, цель ходки, за смену.
			for s8 in [[0, 1, 2, 0.7, Vector2i(5, 0), 6], [9, 3, 2, 0.3, Vector2i(5, 0), 12], [17, 6, 3, 0.0, Vector2i.ZERO, 0],
					[19, 8, 4, 0.0, Vector2i.ZERO, 0]]:
				var place8 = world.machines[Vector2i(bx8 + int(s8[0]), by8)]
				place8.stamp(player)
				place8.set("worker", int(s8[1]) + 1)
				place8.set("state", int(s8[2]))
				place8.set("progress", float(s8[3]))
				place8.set("trip_cells", s8[4])
				place8.set("moved", int(s8[5]))
				place8.set_process(false)
				place8.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.WORK_BASKET), 1)
			player.inv.slots[1] = ItemStack.new(int(IDs.I.WORK_CART), 1)
			player.inv.slots[2] = ItemStack.new(int(IDs.I.FISH_PAIL), 1)
			player.inv.selected = 0
			player.set("look", Profile.DEFAULT_LOOK)
			# Герой у тележки: над хотбаром — её подсказка.
			player.global_position = world.cell_to_world(Vector2i(bx8 + 10, by8)) + Vector2(0.0, -3.0)
			target = world.cell_to_world(Vector2i(bx8 + 8, by8 - 2))
		elif _find == "guard":
			# Хозяйство, этап 7 (docs/workers.md § 3): ночь, сторож с фонарём идёт вдоль поста,
			# круг звона расходится; рядом копилка и сундук, которые он бережёт.
			var sp13: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx13: int = sp13.x + 8
			var by13: int = int(world.surface[bx13]) - 1
			for dx13 in range(-10, 14):
				for dy13 in range(0, 6):
					world.set_tile(bx13 + dx13, by13 - dy13, 0)
				world.set_tile(bx13 + dx13, by13 + 1, int(IDs.T.GRASS))
			for p13 in world.get("plants"):
				var wpx13: float = (p13 as Node2D).global_position.x
				if wpx13 > float((bx13 - 11) * 16) and wpx13 < float((bx13 + 15) * 16):
					(p13 as Node2D).visible = false
			var mb13 = load("res://scripts/machines/machine_base.gd")
			for k13 in [["Pail", -5], ["Chest", -4], ["Guard", 1]]:
				mb13.place_machine(String(k13[0]), Vector2i(bx13 + int(k13[1]), by13))
			world.machines[Vector2i(bx13 - 5, by13)].set("fish", 14)
			world.machines[Vector2i(bx13 - 5, by13)].stamp(player)
			var post13 = world.machines[Vector2i(bx13 + 1, by13)]
			post13.stamp(player)
			post13.set("worker", 9)
			post13.set("state", 2)
			post13.set("progress", 0.62)
			post13.set("trip_cells", Vector2i(3, 0))
			post13.set("moved", 2)
			post13.set_process(false)
			post13.set("_ring_t", 0.45)
			post13.call("_sync_light")
			post13.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.GUARD_POST), 1)
			player.inv.selected = 0
			player.set("look", Profile.DEFAULT_LOOK)
			player.global_position = world.cell_to_world(Vector2i(bx13 - 1, by13)) + Vector2(4.0, -3.0)
			target = world.cell_to_world(Vector2i(bx13 + 1, by13 - 2))
		elif _find == "pail_raid":
			# Ночь (docs/workers.md § 8): тень у копилки тащит рыбку — над ней рыбка; рядом пост
			# сторожа с горящим фонарём, сторож идёт к ней.
			var sp14: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx14: int = sp14.x + 8
			var by14: int = int(world.surface[bx14]) - 1
			for dx14 in range(-10, 14):
				for dy14 in range(0, 6):
					world.set_tile(bx14 + dx14, by14 - dy14, 0)
				world.set_tile(bx14 + dx14, by14 + 1, int(IDs.T.GRASS))
			for p14 in world.get("plants"):
				var wpx14: float = (p14 as Node2D).global_position.x
				if wpx14 > float((bx14 - 11) * 16) and wpx14 < float((bx14 + 15) * 16):
					(p14 as Node2D).visible = false
			var mb14 = load("res://scripts/machines/machine_base.gd")
			mb14.place_machine("Pail", Vector2i(bx14 - 2, by14))
			mb14.place_machine("Guard", Vector2i(bx14 + 3, by14))
			var pail14 = world.machines[Vector2i(bx14 - 2, by14)]
			pail14.stamp(player)
			pail14.set("fish", 9)
			pail14.set_process(false)
			var post14 = world.machines[Vector2i(bx14 + 3, by14)]
			post14.stamp(player)
			post14.set("worker", 9)
			post14.set("state", 2)
			post14.set("progress", 0.35)
			post14.set("trip_cells", Vector2i(-3, 0))
			post14.set("moved", 1)
			post14.set_process(false)
			post14.call("_sync_light")
			post14.queue_redraw()
			var made14: Array = root.get_node("Threat").call("spawn_phantom", "shade",
					pail14.global_position + Vector2(-14.0, -4.0))
			if not made14.is_empty():
				made14[0].set("loot_fish", 1)
				made14[0].set_physics_process(false)
				made14[0].set_process(false)
				made14[0].queue_redraw()
			player.set("look", Profile.DEFAULT_LOOK)
			player.global_position = world.cell_to_world(Vector2i(bx14 + 6, by14)) + Vector2(0.0, -3.0)
			player.set("facing", -1)
			target = world.cell_to_world(Vector2i(bx14, by14 - 2))
		elif _find == "workbench":
			# Хозяйство, этап 6 (docs/workers.md § 3): два верстака у одного сундука — первый мастер
			# плавит медные слитки, второй ждёт стекла для зеркала; над верстаками — образцы.
			var sp12: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx12: int = sp12.x + 8
			var by12: int = int(world.surface[bx12]) - 1
			for dx12 in range(-8, 14):
				for dy12 in range(0, 5):
					world.set_tile(bx12 + dx12, by12 - dy12, 0)
				world.set_tile(bx12 + dx12, by12 + 1, int(IDs.T.GRASS))
			for p12 in world.get("plants"):
				var wpx12: float = (p12 as Node2D).global_position.x
				if wpx12 > float((bx12 - 9) * 16) and wpx12 < float((bx12 + 15) * 16):
					(p12 as Node2D).visible = false
			var mb12 = load("res://scripts/machines/machine_base.gd")
			for k12 in [["Pail", -4], ["Bench", 0], ["Chest", 2], ["Bench", 5]]:
				mb12.place_machine(String(k12[0]), Vector2i(bx12 + int(k12[1]), by12))
			world.machines[Vector2i(bx12 - 4, by12)].set("fish", 14)
			world.machines[Vector2i(bx12 - 4, by12)].stamp(player)
			# Клетка, имя, состояние (2 работает, 1 ждёт), причина, образец, чего не хватает, за смену.
			for s12 in [[0, 1, 2, 0, int(IDs.I.COPPER_INGOT), 0, 7], [5, 4, 1, 6, int(IDs.I.MIRROR), int(IDs.I.GLASS), 2]]:
				var place12 = world.machines[Vector2i(bx12 + int(s12[0]), by12)]
				place12.stamp(player)
				place12.set("worker", int(s12[1]) + 1)
				place12.set("state", int(s12[2]))
				place12.set("why", int(s12[3]))
				place12.set("sample", int(s12[4]))
				place12.set("missing", int(s12[5]))
				place12.set("moved", int(s12[6]))
				place12.set("progress", 0.4)
				place12.set_process(false)
				place12.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.WORKBENCH), 1)
			player.inv.slots[1] = ItemStack.new(int(IDs.I.MIRROR), 2)
			player.inv.selected = 0
			player.set("look", Profile.DEFAULT_LOOK)
			# Герой у второго верстака: над хотбаром — чего мастеру не хватает.
			player.global_position = world.cell_to_world(Vector2i(bx12 + 7, by12)) + Vector2(-6.0, -3.0)
			player.set("facing", -1)
			target = world.cell_to_world(Vector2i(bx12 + 3, by12 - 2))
		elif _find == "order_box" or _find == "order_window" or _find == "order_worm":
			# Хозяйство, этап 8 (docs/workers.md § 3): ящики заказа. Слева мастер делает стекло — в
			# ящике рядом его три из пяти; справа заказ на слитки набран, мастер стоит: «заказ
			# выполнен». --find=order_window — окно ящика заказа с рядом «что держать»;
			# --find=order_worm — окно ящика запроса с числом «сколько держать».
			var sp15: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx15: int = sp15.x + 8
			var by15: int = int(world.surface[bx15]) - 1
			for dx15 in range(-8, 16):
				for dy15 in range(0, 5):
					world.set_tile(bx15 + dx15, by15 - dy15, 0)
				world.set_tile(bx15 + dx15, by15 + 1, int(IDs.T.GRASS))
			for p15 in world.get("plants"):
				var wpx15: float = (p15 as Node2D).global_position.x
				if wpx15 > float((bx15 - 9) * 16) and wpx15 < float((bx15 + 17) * 16):
					(p15 as Node2D).visible = false
			var mb15 = load("res://scripts/machines/machine_base.gd")
			for k15 in [["Chest", -2], ["Bench", 0], ["OrderBox", 3], ["Bench", 9], ["OrderBox", 12]]:
				mb15.place_machine(String(k15[0]), Vector2i(bx15 + int(k15[1]), by15))
			Inventory.stack_into(world.machines[Vector2i(bx15 - 2, by15)].slots, int(IDs.I.SAND), 14)
			Inventory.stack_into(world.machines[Vector2i(bx15 - 2, by15)].slots, int(IDs.I.COPPER_ORE), 6)
			# Клетка, имя, состояние (2 работает, 1 ждёт), причина (7 — заказ выполнен), образец, за смену.
			for s15 in [[0, 1, 2, 0, int(IDs.I.GLASS), 3], [9, 4, 1, 7, int(IDs.I.COPPER_INGOT), 4]]:
				var place15 = world.machines[Vector2i(bx15 + int(s15[0]), by15)]
				place15.stamp(player)
				place15.set("worker", int(s15[1]) + 1)
				place15.set("state", int(s15[2]))
				place15.set("why", int(s15[3]))
				place15.set("sample", int(s15[4]))
				place15.set("moved", int(s15[5]))
				place15.set("progress", 0.4)
				place15.set_process(false)
				place15.queue_redraw()
			# Ящик заказа: клетка, [вещь, число, лежит] по ячейкам ряда.
			for o15 in [[3, [[int(IDs.I.GLASS), 5, 3], [int(IDs.I.LAMP), 2, 0]]], [12, [[int(IDs.I.COPPER_INGOT), 4, 4]]]]:
				var box15 = world.machines[Vector2i(bx15 + int(o15[0]), by15)]
				box15.set("owner_uid", 0)
				var rows15: Array = o15[1]
				for r15 in rows15.size():
					box15.want_id[r15] = int(rows15[r15][0])
					box15.want_n[r15] = int(rows15[r15][1])
					Inventory.stack_into(box15.slots, int(rows15[r15][0]), int(rows15[r15][2]))
				box15.queue_redraw()
			if _find == "order_worm":
				mb15.place_machine("RequestBox", Vector2i(bx15 - 5, by15))
				var worm15 = world.machines[Vector2i(bx15 - 5, by15)]
				worm15.set("asks", 0b10101)   # уголь, камень и песок
				# Число «держать» у каждого груза своё (#1393): угля 20, камня 60, песок — без предела.
				var keeps15: PackedInt32Array = worm15.get("keeps")
				keeps15[0] = 20
				keeps15[2] = 60
				worm15.set("keeps", keeps15)
				Inventory.stack_into(worm15.slots, int(IDs.I.COAL), 16)
				Inventory.stack_into(worm15.slots, int(IDs.I.STONE), 30)
				Inventory.stack_into(worm15.slots, int(IDs.I.SAND), 8)
			player.inv.slots[0] = ItemStack.new(int(IDs.I.ORDER_BOX), 1)
			player.inv.slots[1] = ItemStack.new(int(IDs.I.GLASS), 2)
			player.inv.slots[2] = ItemStack.new(int(IDs.I.LAMP), 1)
			player.inv.selected = 3
			player.set("look", Profile.DEFAULT_LOOK)
			# Герой у первого ящика заказа: над хотбаром — что заказано и сколько лежит.
			player.global_position = world.cell_to_world(Vector2i(bx15 + 5, by15)) + Vector2(0.0, -3.0)
			player.set("facing", -1)
			target = world.cell_to_world(Vector2i(bx15 + 4, by15 - 2))
		elif _find == "stall" or _find == "stall_evening" or _find == "stall_lane":
			# Хозяйство, этап 2 (docs/workers.md § 8): прилавок с очередью — двое ждут (зелёная и
			# жёлтая полоска), третий уходит с покупкой; вечером — прогноз на завтра. stall_lane —
			# очередь у ступеньки и стены (аудит § 13): двое ждут на полу, третий выходит из-за
			# стены дымком, его облачко — выше соседнего.
			var sp9: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx9: int = sp9.x + 8
			var by9: int = int(world.surface[bx9]) - 1
			for dx9 in range(-10, 12):
				for dy9 in range(0, 6):
					world.set_tile(bx9 + dx9, by9 - dy9, 0)
				world.set_tile(bx9 + dx9, by9 + 1, int(IDs.T.GRASS))
			if _find == "stall_lane":
				# Слева с третьей клетки пол на ступеньку выше, на шестой — каменная стена.
				for dx9 in range(-10, -2):
					world.set_tile(bx9 + dx9, by9, int(IDs.T.GRASS))
					world.set_tile(bx9 + dx9, by9 + 1, int(IDs.T.DIRT))
				for dx9 in range(-10, -5):
					for dy9 in range(1, 5):
						world.set_tile(bx9 + dx9, by9 - dy9, int(IDs.T.STONE))
			for p9 in world.get("plants"):
				var wpx9: float = (p9 as Node2D).global_position.x
				if wpx9 > float((bx9 - 11) * 16) and wpx9 < float((bx9 + 13) * 16):
					(p9 as Node2D).visible = false
			var mb9 = load("res://scripts/machines/machine_base.gd")
			mb9.place_machine("Stall", Vector2i(bx9, by9))
			mb9.place_machine("Chest", Vector2i(bx9 + 1, by9))
			mb9.place_machine("Basket", Vector2i(bx9 + 3, by9))
			world.call("add_planted", "apple", bx9 + 6, by9 + 1, -1.0)
			var stall9 = world.machines[Vector2i(bx9, by9)]
			stall9.stamp(player)
			var evening9: bool = _find == "stall_evening"
			stall9.set("hearts", 30 if evening9 else 13)
			stall9.set("streak", 7 if evening9 else 4)
			stall9.set("why", 2 if evening9 else 0)
			stall9.set("has_chest", true)
			stall9.set("side", -1)
			if evening9:
				stall9.set("forecast", [int(IDs.I.APPLE), int(IDs.I.COPPER_INGOT), int(IDs.I.LAMP)])
			elif _find == "stall_lane":
				# Дорожка — пять клеток: места теснее (24, 53, 82 px), третий ещё за стеной.
				var lane9: Array = [[2, 0, int(IDs.I.APPLE), 5, 0.85, 24.0], [2, 5, int(IDs.I.COPPER_INGOT), 4, 0.35, 53.0],
						[1, 9, int(IDs.I.COAL), 3, 1.0, 96.0]]
				var queue_l9: Array = []
				for r9 in lane9:
					queue_l9.append({"st": int(r9[0]), "who": int(r9[1]), "id": int(r9[2]), "n": int(r9[3]), "price": 1,
							"left": float(r9[4]) * 70.0, "full": 70.0, "t": 1.0, "pay": 0, "x": float(r9[5])})
				stall9.set("queue", queue_l9)
				stall9.call("_lane_update", 1.0)
			else:
				# Состояние (2 ждёт, 3 уходит довольным), кто, предмет, сколько, терпение, рыбок, место.
				var rows9: Array = [[2, 0, int(IDs.I.APPLE), 5, 0.85, 0, 24.0], [2, 5, int(IDs.I.COPPER_INGOT), 4, 0.35, 0, 56.0],
						[3, 9, int(IDs.I.COAL), 5, 0.6, 2, 104.0]]
				var queue9: Array = []
				for r9 in rows9:
					queue9.append({"st": int(r9[0]), "who": int(r9[1]), "id": int(r9[2]), "n": int(r9[3]), "price": 1,
							"left": float(r9[4]) * 70.0, "full": 70.0, "t": 1.1, "pay": int(r9[5]), "x": float(r9[6])})
				stall9.set("queue", queue9)
			stall9.set_process(false)
			stall9.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.STALL), 1)
			player.inv.slots[1] = ItemStack.new(int(IDs.I.APPLE), 5)
			player.inv.selected = 1
			player.set("look", Profile.DEFAULT_LOOK)
			player.set("facing", -1)
			player.global_position = world.cell_to_world(Vector2i(bx9 + 2, by9)) + Vector2(0.0, -3.0)
			target = world.cell_to_world(Vector2i(bx9 - 2, by9 - 2))
		elif _find == "fishing":
			# Хозяйство, этап 3 (docs/workers.md § 4): пруд, слева рыбачит работник (улов — в
			# копилка), справа герой закинул удочку — клюёт. В пруду плавают рыбки — по запасу
			# удочек (WaterLife, «Свой пруд», #1413).
			var sp10: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx10: int = sp10.x + 8
			var by10: int = int(world.surface[bx10]) - 1
			for dx10 in range(-10, 14):
				for dy10 in range(0, 6):
					world.set_tile(bx10 + dx10, by10 - dy10, 0)
				world.set_tile(bx10 + dx10, by10 + 1, int(IDs.T.GRASS))
				world.set_tile(bx10 + dx10, by10 + 2, int(IDs.T.DIRT))
				world.set_tile(bx10 + dx10, by10 + 3, int(IDs.T.DIRT))
				world.set_tile(bx10 + dx10, by10 + 4, int(IDs.T.STONE))
			for p10 in world.get("plants"):
				var wpx10: float = (p10 as Node2D).global_position.x
				if wpx10 > float((bx10 - 11) * 16) and wpx10 < float((bx10 + 15) * 16):
					(p10 as Node2D).visible = false
			for dx10 in range(0, 7):
				for dy10 in [1, 2]:
					world.set_tile(bx10 + dx10, by10 + dy10, 0)
					world.set_fluid(Vector2i(bx10 + dx10, by10 + dy10), 8)
			var mb10 = load("res://scripts/machines/machine_base.gd")
			mb10.place_machine("Pail", Vector2i(bx10 - 4, by10))
			mb10.place_machine("Rod", Vector2i(bx10 - 1, by10))
			mb10.place_machine("Rod", Vector2i(bx10 + 7, by10))
			world.machines[Vector2i(bx10 - 4, by10)].set("fish", 9)
			var rod_a = world.machines[Vector2i(bx10 - 1, by10)]
			rod_a.stamp(player)
			rod_a.set("worker", 4)
			rod_a.set("state", 2)
			rod_a.set("progress", 0.3)
			rod_a.set("moved", 3)
			rod_a.set("water", Vector2i(1, 1))
			rod_a.set("fish_n", 5)
			rod_a.set("fish_cap", 7)
			rod_a.set_process(false)
			rod_a.queue_redraw()
			var rod_b = world.machines[Vector2i(bx10 + 7, by10)]
			rod_b.stamp(player)
			rod_b.set("water", Vector2i(-1, 1))
			rod_b.set("fish_n", 5)
			rod_b.set("fish_cap", 7)
			rod_b.set("cast", 2)
			rod_b.set_process(false)
			rod_b.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.WORK_ROD), 1)
			player.inv.selected = 5
			player.set("look", Profile.DEFAULT_LOOK)
			player.set("facing", -1)
			player.global_position = world.cell_to_world(Vector2i(bx10 + 8, by10)) + Vector2(4.0, -3.0)
			target = world.cell_to_world(Vector2i(bx10 + 3, by10 - 2))
		elif _find == "pond_stock":
			# Табличка запаса над своим прудом без удочки (WaterLife, «Табличка запаса»): в пруду
			# пять рыб из семи — рыбки плавают, над водой «5/7».
			var sp12: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx12: int = sp12.x + 8
			var by12: int = int(world.surface[bx12]) - 1
			for dx12 in range(-10, 14):
				for dy12 in range(0, 6):
					world.set_tile(bx12 + dx12, by12 - dy12, 0)
				world.set_tile(bx12 + dx12, by12 + 1, int(IDs.T.GRASS))
				world.set_tile(bx12 + dx12, by12 + 2, int(IDs.T.DIRT))
				world.set_tile(bx12 + dx12, by12 + 3, int(IDs.T.DIRT))
				world.set_tile(bx12 + dx12, by12 + 4, int(IDs.T.STONE))
			for p12 in world.get("plants"):
				var wpx12: float = (p12 as Node2D).global_position.x
				if wpx12 > float((bx12 - 11) * 16) and wpx12 < float((bx12 + 15) * 16):
					(p12 as Node2D).visible = false
			for dx12 in range(0, 7):
				for dy12 in [1, 2]:
					world.set_tile(bx12 + dx12, by12 + dy12, 0)
					world.set_fluid(Vector2i(bx12 + dx12, by12 + dy12), 8)
			var fishery12 = load("res://scripts/world/fishery.gd")
			var body12: Dictionary = fishery12.body_at(Vector2i(bx12 + 1, by12 + 2))
			body12["fish"] = 5.0
			player.inv.slots[0] = ItemStack.new(int(IDs.I.BUCKET_FISH), 1)
			player.inv.selected = 5
			player.set("look", Profile.DEFAULT_LOOK)
			player.set("facing", -1)
			player.global_position = world.cell_to_world(Vector2i(bx12 + 9, by12)) + Vector2(4.0, -3.0)
			target = world.cell_to_world(Vector2i(bx12 + 3, by12 - 2))
		elif _find == "mail" or _find == "mail_launch" or _find == "mail_barter":
			# Хозяйство, этап 4 (docs/workers.md § 5): почтовая площадка с ракетой, над ней — доска
			# трёх заказов; рядом сундук с посылками и копилка. mail_launch — ракета взлетает;
			# mail_barter — третий заказ от мира созвездия с обменом (ADR-009 § 7, #1078): звёздочка
			# над кружком края, значок излишка соседа перед рыбками и строка «доплатил за посылку».
			var sp11: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx11: int = sp11.x + 8
			var by11: int = int(world.surface[bx11]) - 1
			for dx11 in range(-10, 12):
				for dy11 in range(0, 9):
					world.set_tile(bx11 + dx11, by11 - dy11, 0)
				world.set_tile(bx11 + dx11, by11 + 1, int(IDs.T.GRASS))
			for p11 in world.get("plants"):
				var wpx11: float = (p11 as Node2D).global_position.x
				if wpx11 > float((bx11 - 11) * 16) and wpx11 < float((bx11 + 13) * 16):
					(p11 as Node2D).visible = false
			var mb11 = load("res://scripts/machines/machine_base.gd")
			mb11.place_machine("Mail", Vector2i(bx11, by11))
			mb11.place_machine("Chest", Vector2i(bx11 + 1, by11))
			mb11.place_machine("Pail", Vector2i(bx11 + 3, by11))
			world.machines[Vector2i(bx11 + 3, by11)].set("fish", 12)
			var pad11 = world.machines[Vector2i(bx11, by11)]
			pad11.stamp(player)
			pad11.set("why", 0)
			# Край, предмет, сколько, рыбок, флаги (1 — в сундуке, 2 — дороже, 4 — дешевле).
			pad11.set("orders", [["snow", int(IDs.I.LOG), 30, 4, 1], ["hell", int(IDs.I.LAMP), 7, 5, 2],
					["city", int(IDs.I.APPLE), 20, 3, 4]])
			if _find == "mail_barter":
				# Мир, край его биома, предмет, сколько, рыбок, флаги и обмен: излишек соседа и сколько.
				pad11.set("orders", [["snow", int(IDs.I.LOG), 30, 4, 1, "snow"], ["hell", int(IDs.I.LAMP), 7, 5, 2, "hell"],
						["@", int(IDs.I.RUBBER), 6, 1, 0, "mushroom", int(IDs.I.STONE), 8]])
				# Классы с автозагрузками — через load: при разборе этого скрипта автозагрузок ещё нет.
				var mail11 = load("res://scripts/world/mail.gd")
				var uid11: int = int(pad11.get("owner_uid"))
				mail11.call("receive_back", uid11, "Поляна Попрыгуна", [[int(IDs.I.STONE), 8]], 0)
				var st11: Dictionary = mail11.call("state", uid11)
				_notes_after = (st11["news"] as Array).duplicate()
				st11["news"] = []
				st11["inbox"] = []
			pad11.set("till", 0 if _find == "mail_launch" else 8)
			if _find == "mail_launch":
				pad11.set("away", true)
				pad11.set("_fly_t", 0.62)
				pad11.set("_fly_up", true)
			pad11.set_process(false)
			pad11.queue_redraw()
			player.inv.slots[0] = ItemStack.new(int(IDs.I.MAIL_PAD), 1)
			player.inv.selected = 5
			player.set("look", Profile.DEFAULT_LOOK)
			player.set("facing", -1)
			player.global_position = world.cell_to_world(Vector2i(bx11 + 5, by11)) + Vector2(0.0, -3.0)
			target = world.cell_to_world(Vector2i(bx11 + 1, by11 - 3))
		elif _find == "worm_raid":
			# Набег (docs/worms.md, этап 4): у ящика запроса жуёт дикий червь, хозяйский спит
			# в норе. С --night — как в игре.
			var sp7: Vector2i = world.world_to_cell(world.get("spawn_point"))
			var bx7: int = sp7.x + 8
			var by7: int = int(world.surface[bx7]) - 1
			for dx7 in range(-8, 12):
				for dy7 in range(0, 5):
					world.set_tile(bx7 + dx7, by7 - dy7, 0)
				world.set_tile(bx7 + dx7, by7 + 1, int(IDs.T.GRASS))
			for p7 in world.get("plants"):
				var px7: float = (p7 as Node2D).global_position.x
				if px7 > float((bx7 - 9) * 16) and px7 < float((bx7 + 13) * 16):
					(p7 as Node2D).visible = false
			var mb7 = load("res://scripts/machines/machine_base.gd")
			mb7.place_machine("WormFeeder", Vector2i(bx7 - 3, by7))
			mb7.place_machine("WormBurrow", Vector2i(bx7 - 1, by7))
			mb7.place_machine("RequestBox", Vector2i(bx7 + 4, by7))
			var hole7 = world.machines[Vector2i(bx7 - 1, by7)]
			hole7.adopt(player, 3)
			hole7.set("state", 3)
			hole7.set("trips", 25)
			hole7.set_process(false)
			var box7 = world.machines[Vector2i(bx7 + 4, by7)]
			box7.put(int(IDs.I.COAL), 12)
			var raider7 = load("res://scripts/entities/giant_worm.gd").raider(box7, 7)
			world.call("add_world_node", raider7)
			raider7.set("_raid_t", 999.0)
			player.set("facing", -1)
			player.set("look", Profile.DEFAULT_LOOK)
			player.global_position = world.cell_to_world(Vector2i(bx7 + 8, by7)) + Vector2(8.0, -3.0)
			target = world.cell_to_world(Vector2i(bx7 + 3, by7 - 2))
		elif _find == "fountain":
			# Фонтан желаний: цветы в чаше, радуга над крылатой кошкой, герой рядом.
			var fn = world.call("fountain")
			if fn != null:
				world.set("fountain_flowers", 4)
				fn.call("play", 3, 4)
				target = fn.call("pool_center") + Vector2(0.0, -20.0)
		elif _find == "bakery" or _find == "bakery_in":
			# Пекарня Города котиков: вывеска и фонари снаружи или печь внутри.
			var bk = world.get("bakery")
			if bk != null:
				target = bk.door_pos() + Vector2(0.0, -24.0)
				if _find == "bakery_in":
					player.global_position = bk.door_pos()
					player.call("_enter_house", bk)
					var itb = bk.interior
					if itb != null:
						target = itb.global_position + Vector2(float(itb.cols) * 8.0, -float(itb.rows) * 8.0 + 16.0)
		elif _find == "liana":
			for l in world.get("lianas"):
				var lv: Vector3i = l
				if lv.y < int(world.surface[lv.x]) + 2:
					target = world.cell_to_world(Vector2i(lv.x, lv.y + 2))
					break
		if target.is_finite() and _find != "sleep" and _find != "bakery_in" and not _find.begins_with("ski") and _find != "lift" \
				and _find != "worm_pet" and _find != "worm_raid" and not _find.begins_with("stall") \
				and _find != "fishing" and _find != "pond_stock" and not _find.begins_with("mail") and _find != "workbench" and _find != "guard" and _find != "pail_raid" \
				and not _find.begins_with("order_") and _find != "young_tree" and _find != "grave_move":   # герой поставлен сам
			player.global_position = target + Vector2(30.0, 0.0)
		if target.is_finite():
			world.reveal_around(world.world_to_cell(target), 30)
			var cam3: Camera2D = player.get("camera")
			if cam3 != null:
				cam3.global_position = target
				cam3.reset_smoothing()
		else:
			print("village_shot: не нашёл ", _find)
	if _inside >= 0 and player != null:
		var h = world.house_of(_inside)
		if h != null:
			player.call("_enter_house", h)
			var it = h.interior
			var cam2: Camera2D = player.get("camera")
			if cam2 != null and it != null:
				cam2.zoom = Vector2(_zoom, _zoom)
				cam2.global_position = it.global_position + Vector2(float(it.cols) * 8.0, -float(it.rows) * 8.0 + 16.0)
				cam2.reset_smoothing()
	elif npcs.size() > 1:
		npcs[1].say("Клац-клац! В кузне кончилась руда. Принеси: Медная руда × 8")
	if _find == "telescope" and player != null:
		# Телескоп звездочёта: в обсерватории (дом жителя 4), вид в небо — миры котолёта.
		var hs = world.house_of(4)
		if hs != null:
			player.call("_enter_house", hs)
			await _frames(3)
			root.get_node("UI").call("open_telescope", player)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.set("tutorial_text", "")
		hud.set("notes", [])
		for note in _notes_after:
			game.call("notify", String(note), Color(0.75, 0.95, 1.0))
	if _find == "inventory" and ui != null and player != null:
		# Полный рюкзак (отзыв: «когда предметов много, на телефоне криво и через тап странно»).
		var inv = player.get("inv")
		if OS.get_cmdline_user_args().has("--bag"):
			game.set("bag_limit", true)   # рюкзак как в игре: 18 ячеек, остальные заперты
			player.call("apply_skills", {})
		var ids_list: Array = [IDs.I.STONE, IDs.I.CLAY, IDs.I.LOG, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.IRON_ORE,
				IDs.I.CRYSTAL, IDs.I.SAND, IDs.I.GLASS, IDs.I.LAMP, IDs.I.FLOWER, IDs.I.APPLE, IDs.I.CHERRY,
				IDs.I.SEED_APPLE, IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.PANEL, IDs.I.DOOR, IDs.I.CHEST,
				IDs.I.FIREWORK, IDs.I.SCRAP, IDs.I.SPORE_FIBER, IDs.I.ICE, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE,
				IDs.I.BURNER, IDs.I.MIRROR, IDs.I.STEEL_WALL, IDs.I.COCONUT, IDs.I.SEED_BUSH]
		for id in ids_list:
			inv.add(int(id), 7)
		if OS.get_cmdline_user_args().has("--chest"):
			var mbase = load("res://scripts/machines/machine_base.gd")
			var cc: Vector2i = world.world_to_cell(player.global_position) + Vector2i(1, 0)
			world.set_tile(cc.x, cc.y, 0)
			if mbase.place_machine("Chest", cc):
				var ch = world.machines.get(cc)
				ch.receive_item(IDs.I.STONE, 40)
				ch.receive_item(IDs.I.COAL, 9)
				ui.call("open_chest", ch)
		else:
			ui.get("panel").call("open", player)
	if (_find == "order_window" or _find == "order_worm") and ui != null and player != null:
		# Окно ящика заказа: ячейки с грузом, под ними ряд «что держать» и кнопки числа; окно
		# ящика запроса — ряд «что носить» и те же кнопки. Без имени класса: в режиме --script
		# автозагрузок при компиляции ещё нет.
		for m15 in world.machines.values():
			var kind15: String = String(m15.get("kind"))
			if (_find == "order_window" and kind15 == "OrderBox" and int(m15.call("order_count")) > 1) \
					or (_find == "order_worm" and kind15 == "RequestBox"):
				ui.call("open_chest", m15)
				break
	if _find == "skills" and ui != null:
		# Навыки котика (docs/economy.md): пауза на странице навыков, часть уже выучена.
		var sk = load("res://scripts/core/skills.gd")
		sk.profile_path = "user://shot_skills.cfg"
		Profile.write_shop(135, PackedStringArray(), sk.profile_path)
		# Самые длинные строки: почти у каждого навыка есть уровень («сейчас → дальше»).
		Profile.write_skills(sk.pack({"dig": 2, "run": 1, "hp": 1, "vigor": 1, "luck": 3, "pulse": 1, "bag": 1,
				"worms": 1}), sk.profile_path)
		ui.get("pause").call("show_skills", true)
	await _frames(10)
	if _find in ["sleep", "collapse", "tired"]:
		await _frames(20)   # упал на пол, свалился с ног, рисунок лёг до конца
	if _find in ["worm_pet", "workers", "stall", "stall_evening", "stall_lane", "fishing", "pond_stock", "mail", "mail_launch", "mail_barter",
			"order_box", "order_window", "order_worm"]:
		await _frames(140)   # иконки построек в хотбаре запекаются по одной за кадр
	if _find == "fireworks":
		# Салют над героем: хлопки разлетаются шаром, ещё одна ракета летит.
		var fx2 = root.get_node("UI").get("fireworks")
		var c0: Vector2 = player.get_viewport().get_camera_2d().get_screen_center_position()
		var t0: int = Time.get_ticks_msec()
		fx2.burst(c0 + Vector2(-120.0, -60.0), 3)
		fx2.burst(c0 + Vector2(110.0, -70.0), 8)
		fx2.launch(c0 + Vector2(-60.0, 70.0), 5)
		await _frames(4)
		fx2.burst(c0 + Vector2(0.0, -95.0), 1)
		await _frames(8)
		print("village_shot: салют %d мс" % (Time.get_ticks_msec() - t0))
		print("village_shot: искр %d, ракет %d, хлопков %d, герой %s, камера %s" % [fx2.sparks.size(),
				fx2.rockets.size(), fx2.stat_bursts, str(player.global_position),
				str(player.get_viewport().get_camera_2d().get_screen_center_position())])
	if _find == "young_tree" and player != null:
		var cam_y: Camera2D = player.get_viewport().get_camera_2d()
		print("village_shot: камера ", cam_y.get_screen_center_position(), " зум ", cam_y.zoom.x, " герой ", player.global_position)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("village_shot: %s (%d)" % [path, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
