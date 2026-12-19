extends SceneTree
## Кадр «Подарочный раздатчик» (Ф3, #984; docs/come-back.md, «Заброшенная ферма»; ADR-018 § 3.5):
## раздатчик хозяйки с цветком дарит и без неё.
##   docs/img/shots/farm_gift.png — раздатчик Ани с цветком на корпусе, над ним её сундук, справа
##     яблоко, которое он бросил: замка на яблоке нет; слева Борис с цветком в лапе.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/farm_gift_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и правила хозяйства
## берутся узлами и загруженными скриптами.

const HARD_LIMIT: float = 30.0
const ANNA: int = 7301
const BORIS: int = 7302
const DAY: int = 86400

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("farm_gift_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_gift_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var net: Node = root.get_node("Net")
	var ui: Node = root.get_node("UI")
	var lapse: GDScript = load("res://scripts/net/net_lapse.gd")
	var away: GDScript = load("res://scripts/core/away.gd")
	var machines: GDScript = load("res://scripts/machines/machine_base.gd")
	game.set("time_of_day", 0.30)
	game.set("game_time", 40.0)
	await _frames(8)
	var player: Node2D = current_scene.get("player")
	if player == null:
		push_error("farm_gift_shot: героя нет")
		quit(1)
		return
	# Ровный пол у лагеря: раздатчик Ани носиком вправо, над ним её сундук; Борис — слева.
	var bx: int = int(world.beacon_cell.x)
	var row: int = int(world.beacon_cell.y)
	for x in range(bx + 1, bx + 18):
		world.set_tile(x, row, IDs.T.AIR)
	var chest_c: Vector2i = Vector2i(bx + 10, row - 1)
	var disp_c: Vector2i = Vector2i(bx + 10, row)
	world.set_tile(chest_c.x, chest_c.y, IDs.T.AIR)
	for c in [chest_c, disp_c]:
		if world.machines.has(c):
			world.machines[c].queue_free()
			world.machines.erase(c)
	machines.place_machine("Chest", chest_c)
	machines.place_machine("Dispenser", disp_c)
	var chest: Node2D = world.machines[chest_c]
	var disp: Node2D = world.machines[disp_c]
	chest.set("owner_uid", ANNA)
	chest.set("placed_by", ANNA)
	chest.call("receive_item", IDs.I.APPLE, 8)
	disp.set("placed_by", ANNA)
	disp.set("gift", true)
	disp.queue_redraw()
	# Выделенный сервер: Аня ушла три дня назад. В мире — Борис, в лапе у него цветок.
	var now: int = 1900000000
	away.set("now_override", now)
	lapse.call("reset")
	lapse.set("forced", true)
	(lapse.get("seen") as Dictionary)[ANNA] = now - 3 * DAY
	(net.get("parked") as Dictionary)[ANNA] = {"nick": "Аня", "state": {}}
	player.set("net_uid", BORIS)
	player.set("nick", "Борис")
	player.set("invuln", 1.0e9)
	player.global_position = world.cell_to_world(Vector2i(bx + 8, row)) + Vector2(0.0, -3.0)
	player.set("facing", 1)
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.slots[k] = ItemStack.new(IDs.I.FLOWER, 3)
			inv.set("selected", k)
			break
	player.set("test_input", {"keys": {}, "mouse": disp.global_position, "mouse_buttons": {}})
	var hud: Node = ui.get("hud")
	hud.set("notes", [])
	await _frames(10)
	var given: int = int(disp.call("dispense"))
	var item: Node2D = disp.get("_last")
	if is_instance_valid(item):
		item.set("pickup_delay", 600.0)   # пусть полежит в кадре: Борис его не поднимает
	await _frames(70)
	var free_gift: bool = given == IDs.I.APPLE and is_instance_valid(item) and int(item.get("kept_for")) == 0 \
			and not bool(item.call("kept_here"))
	var hint: String = String(hud.get("hint_text"))
	# Плашка прочитана — курсор в сторону: клавиша «E» над раздатчиком не закрывает сундук.
	player.set("test_input", {"keys": {}, "mouse": player.global_position + Vector2(-60.0, -70.0), "mouse_buttons": {}})
	await _frames(8)
	var hero_at: Vector2 = player.get_global_transform_with_canvas().origin
	var shot_ok: bool = await _grab("farm_gift.png", Rect2i(int(hero_at.x) - 22, int(hero_at.y) - 70, 200, 100), 3)
	print("farm_gift_shot: яблоко — подарок %s; плашка «%s»" % [free_gift, hint])
	var fine: bool = free_gift and hint == "[E] — снять цветок: не дарить гостям"
	if not fine:
		push_error("farm_gift_shot: не то на экране — подарок %s, плашка «%s»" % [free_gift, hint])
	lapse.set("forced", false)
	lapse.call("reset")
	away.set("now_override", -1)
	quit(0 if shot_ok and fine else 1)


## Кадр окна в файл name; region — вырезать эту часть (пусто — весь кадр), zoom — увеличить её
## во столько раз без сглаживания.
func _grab(name: String, region: Rect2i = Rect2i(), zoom: int = 1) -> bool:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("farm_gift_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	if zoom > 1:
		img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_gift_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
