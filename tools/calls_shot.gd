extends SceneTree
## Кадры зова фармилки (docs/adr/0016-come-back.md, § 5.2, этап В9а; docs/workers.md § 8):
##   docs/img/shots/farm_calls.png — монитор сразу после звонка: колокольчик со счётом слева от
##   строки суток, карточка «Сейчас» ведёт к зовущему, у края экрана — стрелка с числом шагов.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/calls_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --touch — раскладка телефона (счётчик на кнопке журнала);
## --list — открыть список: журнал, страница «Хозяйство». Кадры документов:
##   --list --out=res://docs/img/shots/farm_calls_list.png
##   --touch --out=res://docs/img/shots/farm_calls_touch.png
##   --touch --list --out=res://docs/img/shots/farm_calls_touch_list.png
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/farm_calls.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("calls_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("calls_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	var list: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--list":
			list = true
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
	# Хозяйство в двадцати клетках от лагеря: ящик запроса, нора с червём и пустая кормушка,
	# пустая копилка, сундук и корзина с работником. Червь голоден, копилка пуста — зовут двое.
	var camp: Vector2i = world.get("beacon_cell")
	var surface: PackedInt32Array = world.get("surface")
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var kinds: Array = ["RequestBox", "WormBurrow", "WormFeeder", "Pail", "Chest", "Basket"]
	var x0: int = camp.x + 20
	var ground: int = surface[x0]
	var burrow: Node = null
	for k in kinds.size():
		var c: Vector2i = Vector2i(x0 + k, ground - 1)
		for y in range(ground - 4, ground):
			world.call("set_tile", c.x, y, IDs.T.AIR)
		world.call("set_tile", c.x, ground, IDs.T.STONE)
		if not bool(base.call("place_machine", String(kinds[k]), c)):
			continue
		var m: Node = (world.get("machines") as Dictionary).get(c)
		if m.has_method("stamp"):
			m.call("stamp", player)
		if m.has_method("hire"):
			m.call("hire", player, 4)
		elif m.has_method("adopt"):
			m.call("adopt", player, 0)
			burrow = m
	world.call("reveal_around", Vector2i(camp.x, camp.y - 8), 80)
	# Мир только что открыт, и первые секунды колокольчик считает зовы молча: кадру нужен звонок.
	hud.set("_call_mute", 0.0)
	if burrow != null:
		burrow.call("_try_leave")
	# Журнал перечитывает доску и закрытым — раз в две секунды; колокольчик — следом.
	await _frames(170)
	if list:
		ui.call("open_farm_page")
		await _frames(20)
	print("calls_shot: зовут %d, звонков %d" % [int(hud.get("calls")), int(hud.get("call_rings"))])
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("calls_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
