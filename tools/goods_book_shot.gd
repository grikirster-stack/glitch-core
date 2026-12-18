extends SceneTree
## Кадр книги товаров (#1371; docs/workers.md § 8, «Книга товаров»):
##   docs/img/shots/goods_book.png — журнал, страница «Хозяйство»: раздел «КНИГА ТОВАРОВ» —
##   значки всех товаров края (проданные яркие с зелёной точкой, ещё не проданные бледные, со
##   звездой — тёмные со звёздочкой) и края почты (получил посылку — ярко, ждёт — бледно).
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/goods_book_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/goods_book.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("goods_book_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("goods_book_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.30)
	game.set("game_time", 30.0)
	await _frames(10)
	# Хозяйство в двадцати клетках от лагеря: прилавок с сундуком, почтовая площадка с сундуком.
	var camp: Vector2i = world.get("beacon_cell")
	var surface: PackedInt32Array = world.get("surface")
	var base: GDScript = load("res://scripts/machines/machine_base.gd")
	var kinds: Array = ["Stall", "Chest", "Mail", "Chest"]
	var x0: int = camp.x + 20
	var ground: int = surface[x0]
	var uid: int = int(load("res://scripts/world/worm_pets.gd").call("uid_of", player))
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
		elif m.get("owner_uid") != null:
			m.set("owner_uid", uid)
	# Третья звезда прилавка; продано семь товаров; посылки улетали в три края. Состояние
	# хозяйства завёл прилавок (Stall.stamp); классы Farm и Biomes здесь не компилируются —
	# края названы строками.
	var farm: Dictionary = game.get("farm")
	if not farm.has(uid):
		print("goods_book_shot: хозяйства нет — прилавок не встал")
		quit(1)
		return
	var st: Dictionary = farm[uid]
	st["hearts"] = 14
	st["sold"] = 40
	st["goods"] = {IDs.I.APPLE: 9, IDs.I.CHERRY: 4, IDs.I.LOG: 12, IDs.I.COAL: 7, IDs.I.STONE: 5, IDs.I.GLASS: 3,
			IDs.I.COPPER_INGOT: 2}
	var mail: Dictionary = st["mail"]
	mail["trust"] = {"snow": 3, "city": 1, "mountains": 2}
	world.call("reveal_around", Vector2i(camp.x, camp.y - 8), 80)
	await _frames(40)
	ui.call("open_farm_page")
	await _frames(10)
	# Раздел книги — наверх видимой части доски.
	var journal: Node = ui.get("journal")
	var lines: Array = journal.get("_farm_lines")
	for i in lines.size():
		if String(lines[i].get("kind", "")) == "head" and String(lines[i].get("title", "")) == "КНИГА ТОВАРОВ":
			journal.set("farm_scroll", mini(i, int(journal.call("farm_max_scroll"))))
	journal.call("queue_redraw")
	await _frames(20)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("goods_book_shot: %s (%d)" % [out, err])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
