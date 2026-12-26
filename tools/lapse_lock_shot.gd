extends SceneTree
## Кадры «Замок на сундуке ушедшего хозяина» (docs/come-back.md, «Заброшенная ферма»; ADR-018
## § 3.5, #959): как игрок видит запертый сундук в мире выделенного сервера.
##   docs/img/shots/lapse_lock_world.png — слева её сундук под замком со значками (замок
##     стальной, с дужкой, под крышкой три точки), рядом свой под своим замком (точки латунные), дальше
##     её ящик червя и ящик заказа с замком в углу; над хотбаром — плашка;
##   docs/img/shots/lapse_lock.png — окно запертого сундука: заголовок, замочки на ячейках с
##     вещами, выключенная «Забрать всё», три значка, строка о сроке внизу.
## До общего хозяйства три дня — срок виден в плашке и в окне.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/lapse_lock_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и правила замка
## берутся узлами и загруженными скриптами.

const HARD_LIMIT: float = 60.0
const ANNA: int = 7101
const BORIS: int = 7102
const DAY: int = 86400

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("lapse_lock_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("lapse_lock_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
		push_error("lapse_lock_shot: героя нет")
		quit(1)
		return
	# Ровный пол у лагеря: герой, запертый сундук Ани и свой сундук Бориса.
	var bx: int = int(world.beacon_cell.x)
	var row: int = int(world.beacon_cell.y)
	for x in range(bx + 1, bx + 18):
		world.set_tile(x, row, IDs.T.AIR)
	var hers_c: Vector2i = Vector2i(bx + 5, row)
	var mine_c: Vector2i = Vector2i(bx + 7, row)
	# Ящик червя и ящик заказа Ани — тоже сундуки: замок у них в углу.
	var boxes: Dictionary = {Vector2i(bx + 9, row): "RequestBox", Vector2i(bx + 11, row): "OrderBox"}
	for c in [hers_c, mine_c] + boxes.keys():
		if world.machines.has(c):
			world.machines[c].queue_free()
			world.machines.erase(c)
		machines.place_machine(String(boxes.get(c, "Chest")), c)
	var hers: Node2D = world.machines[hers_c]
	var mine: Node2D = world.machines[mine_c]
	hers.set("owner_uid", ANNA)
	hers.set("lock", 30)
	mine.set("owner_uid", BORIS)
	mine.set("lock", 45)
	for c in boxes:
		world.machines[c].set("owner_uid", ANNA)
	for e in [[IDs.I.COAL, 24], [IDs.I.APPLE, 12], [IDs.I.IRON_INGOT, 6], [IDs.I.GLASS, 9], [IDs.I.LOG, 30]]:
		hers.call("receive_item", int(e[0]), int(e[1]))
	mine.call("receive_item", IDs.I.STONE, 8)
	# Выделенный сервер: Аня ушла 97 дней назад — до общего хозяйства три дня. В мире — Борис.
	var now: int = 1900000000
	away.set("now_override", now)
	lapse.call("reset")
	lapse.set("forced", true)
	(lapse.get("seen") as Dictionary)[ANNA] = now - 97 * DAY
	(net.get("parked") as Dictionary)[ANNA] = {"nick": "Аня", "state": {}}
	player.set("net_uid", BORIS)
	player.set("nick", "Борис")
	player.set("invuln", 1.0e9)
	player.global_position = world.cell_to_world(Vector2i(bx + 4, row)) + Vector2(0.0, -3.0)
	player.set("facing", 1)
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.set("selected", k)
			break
	player.set("test_input", {"keys": {}, "mouse": hers.global_position, "mouse_buttons": {}})
	hers.queue_redraw()
	mine.queue_redraw()
	var hud: Node = ui.get("hud")
	hud.set("notes", [])
	await _frames(40)
	var hint: String = String(hud.get("hint_text"))
	# В кадр — герой, сундуки, ящики и плашка над хотбаром: середина экрана.
	var size: Vector2i = root.size
	var world_ok: bool = await _grab("lapse_lock_world.png", Rect2i(size.x / 2 - 260, size.y / 2 - 80, 560, size.y / 2 + 60))
	# Окно запертого сундука.
	ui.call("open_chest", hers)
	var panel: Control = ui.get("panel")
	await _frames(6)
	var caption: String = String(panel.call("_chest_caption"))
	var line: String = String(panel.call("_locked_line"))
	var window_ok: bool = await _grab("lapse_lock.png")
	print("lapse_lock_shot: плашка «%s»; заголовок «%s»; строка «%s»" % [hint, caption, line])
	var said: bool = hint.contains("Замок") and hint.contains("через 3 дня") and caption.contains("замок") \
			and line.contains("Через 3 дня")
	if not said:
		push_error("lapse_lock_shot: замка на экране нет — плашка «%s», заголовок «%s», строка «%s»" % [hint, caption, line])
	quit(0 if world_ok and window_ok and said else 1)


## Кадр окна в файл name; region — вырезать эту часть (пусто — весь кадр).
func _grab(name: String, region: Rect2i = Rect2i()) -> bool:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("lapse_lock_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("lapse_lock_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
