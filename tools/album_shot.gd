extends SceneTree
## Кадр птичьего альбома (docs/adr/0025-bird-feather.md, § 9): журнал, страница «Находки»,
## карточка пера ночной птицы — в альбоме три птицы из шести, под полоской — где водятся остальные.
##   docs/img/shots/bird_album.png
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/album_shot.gd -- --seed=4242
## Ключи: --out=путь — куда записать; --full — все шесть птиц.
## Профиль у инструмента свой (TestEnv): альбом игрока он не трогает.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/bird_album.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("album_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("album_shot: превышен лимит %.0f с" % HARD_LIMIT)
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
	# Перо побывало в рюкзаке, котик уже летал на лугу, в Снегу и в Городе (или везде).
	var inv: Object = player.get("inv")
	inv.call("add", IDs.I.FEATHER, 2)
	var album: GDScript = load("res://scripts/core/bird_album.gd")
	var lands: Array = album.call("lands") if full else ["meadow", "snow", "city"]
	for b in lands:
		album.call("note", String(b))
	var journal: Node = ui.get("journal")
	journal.call("open")
	journal.call("show_page", "finds", IDs.I.FEATHER)
	await _frames(6)
	# Карточка длинная: листаем её до конца — альбом стоит последним.
	journal.set("finds_card_scroll", 99)
	journal.queue_redraw()
	await _frames(12)
	var lines: Array = journal.call("bird_album_lines", IDs.I.FEATHER)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("album_shot: %s (%d) %dx%d, строк альбома %d: %s" % [out, err, img.get_width(), img.get_height(),
			lines.size(), String(lines[0][0]) if not lines.is_empty() else "нет"])
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
