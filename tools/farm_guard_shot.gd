extends SceneTree
## Кадр «Чужую постройку не снять» (Ф5, #984; docs/come-back.md, «Заброшенная ферма»;
## ADR-018 § 3.5): что видит гость, когда жмёт [X] у постройки другого игрока на выделенном
## сервере.
##   docs/img/shots/farm_guard.png — раздатчик, горелка и зеркало Ани, вплотную к ним — зеркало,
##     которое поставил сам Борис; Борис нажал [X] у её зеркала: зеркало на месте, в ленте — почему.
##
## Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 --windowed \
##     --position -10000,-10000 --resolution 1280x720 --script res://tools/farm_guard_shot.gd \
##     -- --seed=31337 [--dir=res://docs/img/shots/]
##
## Классы с автозагрузками в --script заранее не компилируются — мир, игра и правила охраны
## берутся узлами и загруженными скриптами.

const HARD_LIMIT: float = 30.0
const ANNA: int = 7201
const BORIS: int = 7202
const DAY: int = 86400
const GUARD: String = "Это постройка котика Аня: забрать её может только он."

var _elapsed: float = 0.0
var _dir: String = "res://docs/img/shots/"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			_dir = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("farm_guard_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("farm_guard_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
		push_error("farm_guard_shot: героя нет")
		quit(1)
		return
	# Ровный пол у лагеря: раздатчик, горелка и зеркало Ани; вплотную слева — зеркало Бориса.
	var bx: int = int(world.beacon_cell.x)
	var row: int = int(world.beacon_cell.y)
	for x in range(bx + 1, bx + 18):
		world.set_tile(x, row, IDs.T.AIR)
	var mine_c: Vector2i = Vector2i(bx + 8, row)
	var hers: Dictionary = {Vector2i(bx + 9, row): "Dispenser", Vector2i(bx + 10, row): "Burner", Vector2i(bx + 11, row): "Mirror"}
	var kinds: Dictionary = hers.duplicate()
	kinds[mine_c] = "Mirror"
	for c in kinds:
		if world.machines.has(c):
			world.machines[c].queue_free()
			world.machines.erase(c)
		machines.place_machine(String(kinds[c]), c)
	for c in hers:
		world.machines[c].set("placed_by", ANNA)
	world.machines[mine_c].set("placed_by", BORIS)
	var mirror_c: Vector2i = Vector2i(bx + 11, row)
	var mirror: Node2D = world.machines[mirror_c]
	# Выделенный сервер: Аня ушла три дня назад. В мире — Борис, он стоит у её зеркала.
	var now: int = 1900000000
	away.set("now_override", now)
	lapse.call("reset")
	lapse.set("forced", true)
	(lapse.get("seen") as Dictionary)[ANNA] = now - 3 * DAY
	(net.get("parked") as Dictionary)[ANNA] = {"nick": "Аня", "state": {}}
	player.set("net_uid", BORIS)
	player.set("nick", "Борис")
	player.set("invuln", 1.0e9)
	player.global_position = world.cell_to_world(Vector2i(bx + 13, row)) + Vector2(0.0, -3.0)
	player.set("facing", -1)
	var inv: Object = player.get("inv")
	for k in int(inv.get("hotbar_size")):
		if inv.slots[k].is_empty():
			inv.set("selected", k)
			break
	player.set("test_input", {"keys": {}, "mouse": mirror.global_position, "mouse_buttons": {}})
	var hud: Node = ui.get("hud")
	hud.set("notes", [])
	await _frames(10)
	var handled: bool = bool(player.call("_try_pickup", mirror_c))
	await _frames(40)
	var stays: bool = world.machines.get(mirror_c) == mirror and is_instance_valid(mirror)
	var told: bool = false
	for note in hud.get("notes"):
		if String(note.get("text", "")) == GUARD:
			told = true
	# В кадр — постройки Ани, зеркало Бориса вплотную к ним, сам Борис и строка ленты справа
	# внизу экрана: полоса от построек до правого края, вдвое крупнее.
	var hero_at: Vector2 = player.get_global_transform_with_canvas().origin
	var left: int = maxi(0, int(hero_at.x) - 170)
	var top: int = int(hero_at.y) - 75
	var notes: Rect2 = hud.call("layout_screen_rect", "notes")
	var bottom: int = int(notes.end.y) + 4 if notes.has_area() else top + 150
	print("farm_guard_shot: герой %s, лента %s" % [str(hero_at), str(notes)])
	var shot_ok: bool = await _grab("farm_guard.png", Rect2i(left, top, 1280 - left, bottom - top), 2)
	print("farm_guard_shot: [X] обработан %s, зеркало на месте %s, строка в ленте %s" % [handled, stays, told])
	var fine: bool = handled and stays and told
	if not fine:
		push_error("farm_guard_shot: не то на экране — [X] %s, зеркало %s, строка %s" % [handled, stays, told])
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
		push_error("farm_guard_shot: пустой кадр %s" % name)
		return false
	if region.has_area():
		img = img.get_region(region.intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	if zoom > 1:
		img.resize(img.get_width() * zoom, img.get_height() * zoom, Image.INTERPOLATE_NEAREST)
	var path: String = ProjectSettings.globalize_path(_dir + name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("farm_guard_shot: %s (%d), %dx%d" % [path, err, img.get_width(), img.get_height()])
	return err == OK


func _frames(n: int) -> void:
	for i in n:
		await process_frame
