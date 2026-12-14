extends SceneTree
## Кадр крыш Мурграда (docs/adr/0026-city-ledges.md, § 8): котик стоит на скате крыши дома
## Бабушки Мурлыки, а она замечает его облачком.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/roof_shot.gd -- --seed=31337 [--who=0] [--at=slope] [--out=путь]
## Ключи: --who=N — на чей дом залез котик (номер жителя, −1 — дом героя); --at — где он
## стоит: slope — на скате у конька, chimney — на трубе, wall — на верху стены под крышей,
## sill — на подоконнике; --biome=snow — другой край.
## --kitten=sit — котёнок на крыше (docs/adr/0027-roof-kitten.md): малыш хозяина --who сидит
## наверху и зовёт, котик стоит внизу у хозяина; --kitten=ride — котик на крыше, малыш уже у
## него на спине.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 90.0
const OUT: String = "res://docs/img/shots/house_roofs.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("roof_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("roof_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var world: Node = root.get_node("World")
	var who: int = 0
	var at: String = "slope"
	var biome: String = ""
	var kitten_mode: String = ""
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--who="):
			who = int(a.substr(6))
		elif a.begins_with("--at="):
			at = a.substr(5)
		elif a.begins_with("--kitten="):
			kitten_mode = a.substr(9)
		elif a.begins_with("--biome="):
			biome = a.substr(8)
		elif a.begins_with("--out="):
			out = a.substr(6)
	if biome != "":
		world.set("biome", biome)
		if world.get("tilemap"):
			world.get("tilemap").clear()
		world.call("generate", int(world.get("world_seed")))
		game.call("reset_run")
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.3)
	game.set("game_time", 30.0)
	await _frames(10)
	var house = world.call("house_of", who)
	if house == null:
		push_error("roof_shot: дома жителя %d в этом мире нет" % who)
		quit(1)
		return
	var base: Vector2 = house.get("floor_left")
	var wide: float = float(house.call("wall_w"))
	# Конёк — самая высокая точка наклонных уступов дома; труба — самая высокая из ровных.
	var ridge: Vector2 = Vector2(base.x + wide * 0.5, INF)
	var cap: Vector2 = Vector2(base.x + wide * 0.5, INF)
	for l in house.call("ledges"):
		var line: PackedVector2Array = l
		var sloped: bool = bool(world.call("ledge_sloped", line))
		for k in line.size():
			var pt: Vector2 = line[k]
			if sloped and pt.y < ridge.y:
				ridge = pt
			if not sloped and pt.y < cap.y:
				cap = Vector2((line[0].x + line[line.size() - 1].x) * 0.5, pt.y)
	# Котик встаёт сам: уступ ловит того, кто пришёл «с неба».
	var x: float = cap.x if at == "chimney" else ridge.x + 18.0
	var top: float = float(world.call("ledge_below", -INF, x, 6.0))
	if at == "wall" or at == "sill":
		# Верх стены первого этажа — в 67 px над землёй, подоконник — ближний к земле уступ.
		x = base.x + wide * 0.5 - 20.0
		top = base.y - 67.0
		if at == "sill":
			top = -INF
			for l in house.call("ledges"):
				var sill: PackedVector2Array = l
				if not bool(world.call("ledge_sloped", sill)) and sill[0].y > top and sill[0].y < base.y - 8.0:
					top = sill[0].y
					x = (sill[0].x + sill[1].x) * 0.5
	player.global_position = Vector2(x, top - 11.1)
	var kitten: Node2D = null
	if kitten_mode != "":
		kitten = game.call("spawn_kitten", who)
		var owners: Array = world.get("village_npcs")
		if kitten == null or who < 0 or who >= owners.size():
			push_error("roof_shot: малыша у жителя %d нет — или на его дом с земли не залезть" % who)
			quit(1)
			return
		if kitten_mode == "ride":
			# Рядом с малышом на его скате: он сам прыгнет на спину.
			var near_x: float = kitten.global_position.x + 7.0
			var near_y: float = float(world.call("ledge_near", kitten.global_position.y + 4.5, near_x, 6.0, 24.0))
			player.global_position = Vector2(near_x, near_y - 11.1)
		else:
			player.global_position = (owners[who] as Node2D).get("home") + Vector2(-34.0, 0.0)
	player.set("vel", Vector2.ZERO)
	player.set("on_ground", true)
	player.set("on_slope", false)
	player.set("_ledge_from", -INF)
	player.set("facing", 1)
	var inv = player.get("inv")
	if inv != null:
		inv.selected = 9   # в лапах пусто: призрак постройки в кадр не попадает
	world.call("reveal_around", world.call("world_to_cell", player.global_position), 70)
	var cam: Camera2D = player.get("camera")
	if cam != null:
		cam.position_smoothing_enabled = false
		cam.zoom = Vector2(2.6, 2.6)
		cam.global_position = Vector2(base.x + wide * 0.5 + 8.0, base.y - 104.0)
		cam.reset_smoothing()
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	await _frames(30)
	hud.call("clear_notes")   # лента закрыла бы облачко хозяйки
	await _frames(20)
	if kitten != null and is_instance_valid(kitten):
		kitten.set("breath", 0.4)   # в кадре малыш мяукает: рот открыт, «мяу!» над головой
		await _frames(2)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("roof_shot: %s (%d), ступни %.1f, уступ %.1f, на уступе %s, на скате %s" % [out, err,
			player.global_position.y + 11.0, top, str(player.get("on_ledge")), str(player.get("on_slope"))])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
