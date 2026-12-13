extends SceneTree
## Кадры «Хозяйство ушедшего работает на хозяина» (docs/come-back.md, «Заброшенная ферма»;
## ADR-018 § 3.5, #969): что видит гость у хозяйства игрока, которого нет в мире сервера.
##   docs/img/shots/lapse_owner_world.png — сундук Ани (заперт), её раздатчик и уголь, который
##     он бросил: на вещи замочек, в лапы Борису она не идёт; в ленте — почему;
##   docs/img/shots/lapse_owner_box.png — окно её ящика запроса: ряд «что носить» притушен,
##     «−» и «+» выключены, нажатие отвечает строкой «настройки менять нельзя».
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/lapse_owner_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и правила замка
## берутся узлами и загруженными скриптами.

const HARD_LIMIT: float = 30.0
const ANNA: int = 7201
const BORIS: int = 7202
const DAY: int = 86400

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("lapse_owner_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("lapse_owner_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
		push_error("lapse_owner_shot: героя нет")
		quit(1)
		return
	# Ровный пол у лагеря: сундук Ани, её раздатчик носиком вправо, дальше — её ящик запроса.
	var bx: int = int(world.beacon_cell.x)
	var row: int = int(world.beacon_cell.y)
	for x in range(bx + 1, bx + 18):
		world.set_tile(x, row, IDs.T.AIR)
	var chest_c: Vector2i = Vector2i(bx + 11, row)
	var disp_c: Vector2i = Vector2i(bx + 12, row)
	var box_c: Vector2i = Vector2i(bx + 3, row)
	var kinds: Dictionary = {chest_c: "Chest", disp_c: "Dispenser", box_c: "RequestBox"}
	for c in kinds:
		if world.machines.has(c):
			world.machines[c].queue_free()
			world.machines.erase(c)
		machines.place_machine(String(kinds[c]), c)
	var chest: Node2D = world.machines[chest_c]
	var disp: Node2D = world.machines[disp_c]
	var box: Node2D = world.machines[box_c]
	chest.set("owner_uid", ANNA)
	chest.call("receive_item", IDs.I.COAL, 12)
	disp.set("placed_by", ANNA)
	box.set("owner_uid", ANNA)
	box.set("asks", 0b101)
	box.set("keep", 40)
	box.call("receive_item", IDs.I.COAL, 30)
	box.call("receive_item", IDs.I.STONE, 22)
	# Выделенный сервер: Аня ушла три дня назад. В мире — Борис, он стоит перед раздатчиком.
	var now: int = 1900000000
	away.set("now_override", now)
	lapse.call("reset")
	lapse.set("forced", true)
	(lapse.get("seen") as Dictionary)[ANNA] = now - 3 * DAY
	(net.get("parked") as Dictionary)[ANNA] = {"nick": "Аня", "state": {}}
	player.set("net_uid", BORIS)
	player.set("nick", "Борис")
	player.set("invuln", 1.0e9)
	player.global_position = world.cell_to_world(Vector2i(bx + 15, row)) + Vector2(0.0, -3.0)
	player.set("facing", -1)
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.set("selected", k)
			break
	player.set("test_input", {"keys": {}, "mouse": player.global_position + Vector2(-40.0, -40.0), "mouse_buttons": {}})
	var hud: Node = ui.get("hud")
	hud.set("notes", [])
	await _frames(10)
	var given: int = int(disp.call("dispense"))
	var item: Node2D = disp.get("_last")
	await _frames(70)
	var waits: bool = given == IDs.I.COAL and is_instance_valid(item) and bool(item.call("kept_here")) and bool(item.get("grounded"))
	var told: bool = false
	for note in hud.get("notes"):
		if String(note.get("text", "")).contains("из хозяйства котика Аня"):
			told = true
	# В кадр — сундук, раздатчик, уголь с замочком и герой рядом: крупно, втрое (замочек на
	# вещи — шесть пикселей).
	var hero_at: Vector2 = player.get_global_transform_with_canvas().origin
	var world_ok: bool = await _grab("lapse_owner_world.png", Rect2i(int(hero_at.x) - 170, int(hero_at.y) - 66, 240, 100), 3)
	# Окно запертого ящика запроса: ряд «что носить» выключен, нажатие отвечает строкой.
	player.set("test_input", {"keys": {}, "mouse": box.global_position, "mouse_buttons": {}})
	ui.call("open_chest", box)
	var panel: Control = ui.get("panel")
	await _frames(6)
	panel.call("pick_ask", 3)
	await _frames(4)
	var said: String = String(panel.get("last_feedback"))
	var window_ok: bool = await _grab("lapse_owner_box.png")
	print("lapse_owner_shot: вещь ждёт хозяйку %s, строка в ленте %s; окно ящика: «%s»" % [waits, told, said])
	var fine: bool = waits and told and said.contains("настройки менять нельзя") and int(box.get("asks")) == 0b101
	if not fine:
		push_error("lapse_owner_shot: не то на экране — вещь ждёт %s, строка %s, окно «%s»" % [waits, told, said])
	quit(0 if world_ok and window_ok and fine else 1)


## Кадр окна в файл name; region — вырезать эту часть (пусто — весь кадр), zoom — увеличить её
## во столько раз без сглаживания.
func _grab(name: String, region: Rect2i = Rect2i(), zoom: int = 1) -> bool:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("lapse_owner_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	if zoom > 1:
		img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("lapse_owner_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
