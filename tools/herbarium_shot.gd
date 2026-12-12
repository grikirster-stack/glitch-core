extends SceneTree
## Кадр гербария света (docs/light-flower.md, ADR-018 § 4, этап Ц2а): журнал, страница «Находки»,
## карточка жёлтого лепестка — в гербарии три цветка из восьми, под полоской — каким лучом
## вырастить остальные.
##   docs/img/shots/light_herbarium.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/herbarium_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --touch — раскладка телефона; --full — все восемь цветков.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/light_herbarium.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("herbarium_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("herbarium_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = OUT
	var full: bool = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a == "--full":
			full = true
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	game.set("time_of_day", 0.30)
	await _frames(10)
	# В рюкзаке побывали росток и три лепестка (или все семь): красный, зелёный и жёлтый.
	var inv: Object = player.get("inv")
	var grown: Array = [IDs.I.PETAL_R, IDs.I.PETAL_G, IDs.I.PETAL_Y]
	if full:
		grown = [IDs.I.PETAL_R, IDs.I.PETAL_G, IDs.I.PETAL_Y, IDs.I.PETAL_B, IDs.I.PETAL_M, IDs.I.PETAL_C, IDs.I.PETAL_W,
				IDs.I.PETAL_RAINBOW]
	inv.call("add", IDs.I.LIGHT_BUD, 1)
	for id in grown:
		inv.call("add", int(id), 3)
	var journal: Node = ui.get("journal")
	journal.call("open")
	journal.call("show_page", "finds", IDs.I.PETAL_Y)
	await _frames(12)
	var lines: Array = journal.call("herbarium_lines", IDs.I.PETAL_Y)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("herbarium_shot: %s (%d) %dx%d, строк гербария %d: %s" % [out, err, img.get_width(), img.get_height(),
			lines.size(), String(lines[0][0]) if not lines.is_empty() else "нет"])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
