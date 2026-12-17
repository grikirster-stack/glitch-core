extends SceneTree
## Кадры Города котиков (docs/city.md). Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/city_shot.gd -- --seed=31337 [--view=square|street|night|land|cable|inside|shop|roofs|ninjas|salute|balcony] \
##     [--trade=bank|fish|green|toys|hall|bakery|home|attic] [--at=вещь] [--errand=done] [--time=0…1] [--day=N]
##     [--out=res://…png]
##
## --day — номер смены: какой в лавках товар дня; в смены 4, 8, 12… одна лавка кладёт редкость
##   (CityShop.RARE, #1323): --trade=toys --day=4 — салютница в золотом ценнике.
## --seed — сид стартового мира: сид города считается от него, как при перелёте котолётом.
##   square — площадь: ратуша с часами, площадка лагеря и пекарня (масштаб — чтобы влезли обе);
##   street — улица кварталов с прохожими, как её видит игрок;
##   night  — та же площадь ночью: окна и циферблат светятся, горожане дома; вдали — огни в
##            окнах далёких домов (#1040). --time=0.70 — вечер: горят почти все окна вдали,
##            --time=0.90 — глубокая ночь: город заснул, остались ночники;
##   land   — первый кадр после посадки: общий план, которым город встречает (туман как в игре);
##   cable  — герой едет в гондоле городской канатки над крышами (первый пролёт от площади);
##   inside — герой внутри дома с делом --trade (ближний к площади): вся карта дома в кадре,
##            герой стоит у вещи --at (без неё — у первой вещи первого этажа); в ратуше
##            --errand=done — поручение города этой смены уже выполнено: на листке печать;
##            --trade=attic — ближний к площади дом с мансардой: верхний этаж у́же и внутри (#1044);
##   shop   — фасад дома с делом --trade: вывеска над дверью и навес;
##   roofs  — котик на крыше лавки в три этажа: под ним карнизы, навес и подоконник,
##            по которым он туда залез (уступы домов, docs/adr/0026-city-ledges.md);
##   ninjas — та же крыша после заката: ниндзя клана Крыш лезут за котиком по карнизам (§ 9);
##   salute — вечер смены, в которую выполнено поручение города: салют над ратушей
##            (docs/adr/0028-city-board.md);
##   balcony — горожанин на балкончике ближнего к площади дома, а котик залез к нему по
##            карнизам и стоит рядом: тот здоровается сверху (#1010).

const HARD_LIMIT: float = 40.0

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/city_square.png"
var _view: String = "square"
var _trade: String = "bank"
var _at: String = ""
## Поручение города этой смены уже выполнено (кадр зала ратуши с печатью на листке).
var _errand_done: bool = false
## Время суток кадра (Game.time_of_day); меньше нуля — как положено виду.
var _time: float = -1.0
## Номер смены кадра (Game.day_number); 0 — как после начала забега.
var _day: int = 0
## Какую часть окна сохранить (пусто — всё окно).
var _crop: Rect2i = Rect2i()
## Сколько кадров дать сцене перед снимком.
var _wait_frames: int = 40


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--view="):
			_view = a.substr(7)
		elif a.begins_with("--trade="):
			_trade = a.substr(8)
		elif a.begins_with("--at="):
			_at = a.substr(5)
		elif a == "--errand=done":
			_errand_done = true
		elif a.begins_with("--time="):
			_time = clampf(a.substr(7).to_float(), 0.0, 0.999)
		elif a.begins_with("--day="):
			_day = maxi(1, a.substr(6).to_int())
	if DisplayServer.get_name() == "headless":
		print("city_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("city_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var biomes = load("res://scripts/world/biomes.gd")
	world.set("biome", "city")
	if world.get("tilemap"):
		world.get("tilemap").clear()
	world.call("generate", int(biomes.world_seed(int(world.get("world_seed")), "city")))
	game.call("reset_run")
	# Ниндзя приходят ночью: сразу после заката, пока город ещё видно.
	game.set("time_of_day", 0.80 if _view == "night" else (0.68 if _view == "ninjas" or _view == "salute" else 0.30))
	if _time >= 0.0:
		game.set("time_of_day", _time)
	if _day > 0:
		game.set("day_number", _day)
	game.set("game_time", 30.0)
	if _errand_done:
		game.set("city_board_key", "%d:%d" % [int(world.get("world_seed")), int(game.get("day_number"))])
		game.set("city_board_done", 1)
		game.set("city_salute_key", String(game.get("city_board_key")))   # салют в кадр зала не нужен
	await _frames(6)
	var hall = world.get("town_hall")
	var bakery = world.get("bakery")
	if hall == null or bakery == null:
		push_error("city_shot: города нет")
		quit(1)
		return
	var player: Node2D = current_scene.get("player")
	player.set("look", Profile.DEFAULT_LOOK)   # герой-котик (меню здесь не грузит профиль)
	var ui: Node = root.get_node_or_null("UI")
	var hud: Node = ui.get("hud") if ui != null else null
	if hud != null:
		hud.visible = false
	var surface = world.get("surface")
	var w: int = int(world.get("W"))
	var bx: int = w / 2
	# Показ двора в начале новой игры (ViewZoom.intro) держит зум у себя — обрываем.
	var vz = player.get("view_zoom")
	if vz != null:
		vz.call("skip_intro")
	var cam: Camera2D = player.get("camera")
	cam.position_smoothing_enabled = false
	var hall_x: int = int(floor((hall as Node2D).global_position.x / 16.0))
	var bakery_x: int = int(floor((bakery as Node2D).global_position.x / 16.0))
	var x0: int = mini(hall_x, bakery_x) - 2
	var x1: int = maxi(hall_x + int(hall.get("body_cols")), bakery_x + int(bakery.get("body_cols"))) + 3
	var view_w: float = float(root.get_visible_rect().size.x)
	var zoom: float = 2.0
	var center: Vector2i = Vector2i(bx, int(surface[bx]) - 6)
	var hero_x: int = bx - 4
	match _view:
		"square", "night":
			# Вся площадь в кадре: ратуша, площадка, пекарня.
			zoom = clampf(view_w / (float(x1 - x0) * 16.0), 1.0, 2.0)
			center = Vector2i((x0 + x1) / 2, int(surface[bx]) - int(round(9.0 / zoom * 1.4)))
			hero_x = bx + (5 if bakery_x > bx else -5)
		"salute":
			# Площадь издалека: над ратушей — небо для ракет. Поручение этой смены «выполнено» —
			# салют начинается сам, как только стемнело (Game._tick_city_salute).
			zoom = 1.3
			center = Vector2i((x0 + x1) / 2, int(surface[bx]) - 11)
			hero_x = bx + (5 if bakery_x > bx else -5)
			game.set("city_board_key", "%d:%d" % [int(world.get("world_seed")), int(game.get("day_number"))])
			_wait_frames = 142
		"street":
			# Середина самого длинного ряда домов по одну сторону лагеря.
			var lots: Array = world.get("city_lots")
			var left: Array = []
			var right: Array = []
			for l in lots:
				if (l as Vector2i).x < bx:
					left.append(l)
				else:
					right.append(l)
			var row: Array = left if left.size() > right.size() else right
			var mid: Vector2i = row[row.size() / 2]
			center = Vector2i(mid.x + 2, int(surface[mid.x]) - 6)
			hero_x = mid.x + 3
		"land":
			# Общий план, которым город встречает после посадки (Voyage._city_intro).
			zoom = 1.1
			center = world.world_to_cell(world.call("city_view"))
			hero_x = bx - 4
	player.global_position = world.cell_to_world(Vector2i(hero_x, int(surface[hero_x]) - 1))
	player.set("facing", 1)
	# Точка камеры в px (INF — по клетке center, как у видов улицы).
	var cam_px: Vector2 = Vector2.INF
	if _view == "inside" or _view == "shop":
		var house = _house_of(world, _trade)
		if house == null:
			push_error("city_shot: в городе нет дома «%s»" % _trade)
			quit(1)
			return
		var door: Vector2 = house.call("door_pos")
		var left: Vector2 = house.get("floor_left")
		if _view == "shop":
			# Фасад крупно: дверь с вывеской посередине, герой у двери.
			zoom = 3.0
			player.global_position = door + Vector2(26.0, 5.0)
			player.set("facing", -1)
			cam_px = Vector2(left.x + float(house.call("wall_w")) * 0.5, left.y - 62.0)
			center = world.world_to_cell(door)
		else:
			player.call("_enter_house", house)
			var it = house.get("interior")
			var size: Vector2 = Vector2(float(it.get("cols")), float(it.get("rows"))) * 16.0
			var view: Vector2 = root.get_visible_rect().size
			zoom = clampf(floorf(minf(view.x / (size.x + 48.0), view.y / (size.y + 40.0)) * 2.0) * 0.5, 1.0, 4.0)
			cam_px = (it as Node2D).global_position + Vector2(size.x * 0.5, -(size.y - 32.0) * 0.5)
			# В файл идёт только дом с полями: вокруг него на экране — тёмный фон во всё окно.
			var half: Vector2i = Vector2i((size * zoom * 0.5).ceil()) + Vector2i(24, 24)
			_crop = Rect2i(Vector2i(view * 0.5) - half, half * 2).intersection(Rect2i(Vector2i.ZERO, Vector2i(view)))
			var stand: Dictionary = {}
			for x in it.get("items"):
				if (_at == "" and int(x["f"]) == 0 and stand.is_empty()) or String(x["kind"]) == _at:
					stand = x
			if not stand.is_empty():
				player.global_position = it.call("item_pos", stand) + Vector2(10.0, 0.0)
				player.set("facing", -1)
			await _frames(30)
			# В кадре — только дом: значки клавиш и рамки поверх мира (слои интерфейса) прячем.
			_hide_layers(root)
	if _view == "roofs" or _view == "ninjas":
		var climb = _climbable(world)
		if climb == null:
			push_error("city_shot: в городе нет лавки в три этажа")
			quit(1)
			return
		var base: Vector2 = climb.get("floor_left")
		var wide: float = float(climb.call("wall_w"))
		# Герой встаёт на крышу сам — на её скат или верх стены: уступ ловит того, кто пришёл «с неба».
		var px: float = base.x + wide * 0.62
		var top: float = float(world.call("ledge_below", -INF, px, 6.0))
		zoom = 2.5
		player.global_position = Vector2(px, top - 12.0)
		player.set("vel", Vector2.ZERO)
		player.set("_ledge_from", -INF)
		player.set("facing", 1)
		cam_px = Vector2(base.x + wide * 0.5, base.y - 96.0)
		center = world.world_to_cell(cam_px)
		if _view == "ninjas":
			# Отряд клана Крыш: один ниндзя уже на карнизе этого дома, второй лезет с улицы.
			zoom = 2.2
			player.set("invuln", 1.0e9)
			var ninja_script: GDScript = load("res://scripts/entities/ninja_cat.gd")
			var spots: Array = [Vector2(base.x + wide * 0.2, top + 48.0 - 11.1), Vector2(base.x + wide + 40.0, base.y - 11.5),
					Vector2(base.x - 60.0, base.y - 11.5)]
			for k in spots.size():
				var ninja = ninja_script.call("create", spots[k], 21 + k)
				world.call("add_world_node", ninja)
				ninja.global_position = spots[k]
				ninja.set("_ledge_from", -INF)
			_wait_frames = 150
	if _view == "balcony":
		var resident = _balcony_cat(world)
		if resident == null:
			push_error("city_shot: в городе нет горожанина на балкончике")
			quit(1)
			return
		var deck: Rect2 = resident.get("balcony")
		# Котик — на плите рядом с горожанином, лицом к нему; камера — на балкончике.
		var side: float = -1.0 if (resident as Node2D).global_position.x > deck.get_center().x else 1.0
		player.global_position = Vector2((resident as Node2D).global_position.x + side * 13.0, deck.end.y - 3.0 - 11.0)
		player.set("vel", Vector2.ZERO)
		player.set("_ledge_from", -INF)
		player.set("facing", -int(side))
		player.set("invuln", 1.0e9)
		zoom = 3.0
		cam_px = Vector2(deck.get_center().x, deck.position.y - 10.0)
		center = world.world_to_cell(cam_px)
		_wait_frames = 90
	if _view == "cable":
		# Гондола ждёт у площади: герой садится, и она уже над крышами — в первом пролёте.
		var plan: Dictionary = world.get("city_cable")
		var cw = world.get("cableway")
		if plan.is_empty() or cw == null:
			push_error("city_shot: канатки в городе нет")
			quit(1)
			return
		var pyl: Array = plan["pylons"]
		var cab: Dictionary = cw.call("cabin_on_line", pyl[0])
		player.call("_ride_board", cab)
		cab["a"] = pyl[1]
		cab["b"] = pyl[2]
		cab["f"] = 0.55
		cab["goal"] = pyl[pyl.size() - 1]
		cab["st"] = 1   # Cableway.ST_GO
		player.set("facing", signi((pyl[2] as Vector2i).x - (pyl[1] as Vector2i).x))
		# Камера — дитя героя: ставим его в кабинку сразу, иначе кадр уедет вместе с ним.
		player.global_position = cw.call("seat", cab)
		zoom = 1.4
		# Кадр держим ниже гондолы: под ней — крыши и улица.
		var seat: Vector2i = world.world_to_cell(player.global_position)
		center = Vector2i(seat.x + 2 * signi((pyl[2] as Vector2i).x - (pyl[1] as Vector2i).x), seat.y + 9)
	# В лапах пусто: призрак постройки под курсором в кадр не попадает.
	var inv = player.get("inv")
	if inv != null:
		inv.selected = 9
	if _view != "land":
		world.reveal_around(center, 70)
	cam.zoom = Vector2(zoom, zoom)
	cam.global_position = cam_px if cam_px.is_finite() else world.cell_to_world(center)
	cam.reset_smoothing()
	await _frames(_wait_frames)
	var img: Image = root.get_texture().get_image()
	if _crop.has_area():
		img = img.get_region(_crop)
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("city_shot: %s (%d) %dx%d, вид %s, масштаб %.2f, ратуша %d, пекарня %d" % [path, err, img.get_width(),
			img.get_height(), _view, zoom, hall_x, bakery_x])
	quit(0 if err == OK else 1)


## Ближний к площади дом города с делом trade (VillageHouse.trade); null — такого нет.
func _house_of(world: Node, trade: String):
	var best = null
	var best_d: float = INF
	var mid: float = float(int(world.get("W")) / 2 * 16)
	for h in world.get("village_houses"):
		if trade == "attic":
			# Дом с мансардой (#1044): верхний этаж снаружи у́же корпуса — и внутри у́же. Скрипт
			# карты дома — по пути: инструмент собирается раньше, чем встают синглтоны игры.
			var hi: GDScript = load("res://scripts/entities/house_interior.gd")
			var n: int = int(hi.call("cols_of", h))
			if String(h.call("trade")) == "hall" or hi.call("upper_span", h, n) == Vector2i(1, n - 1):
				continue
		elif String(h.call("trade")) != trade:
			continue
		var d: float = absf((h.get("floor_left") as Vector2).x + float(h.call("wall_w")) * 0.5 - mid)
		if d < best_d:
			best_d = d
			best = h
	return best


## Горожанин на балкончике ближе всех к площади (CityCat.on_balcony_now); null — таких нет.
func _balcony_cat(world: Node):
	var best = null
	var best_d: float = INF
	var mid: float = float(int(world.get("W")) / 2 * 16)
	for c in world.get("village_decor"):
		if not is_instance_valid(c) or not c.has_method("on_balcony_now") or not c.call("on_balcony_now"):
			continue
		var d: float = absf((c as Node2D).global_position.x - mid)
		if d < best_d:
			best_d = d
			best = c
	return best


## Ближняя к площади лавка в три этажа (не ратуша): по её навесу и карнизам лезут на крышу.
func _climbable(world: Node):
	var best = null
	var best_d: float = INF
	var mid: float = float(int(world.get("W")) / 2 * 16)
	for h in world.get("village_houses"):
		if String(h.get("landmark")) != "" or not (h.get("deco") as Dictionary).has("shop") or int(h.call("floors")) != 3:
			continue
		var d: float = absf((h.get("floor_left") as Vector2).x + float(h.call("wall_w")) * 0.5 - mid)
		if d < best_d:
			best_d = d
			best = h
	return best


func _hide_layers(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
		else:
			_hide_layers(child)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
