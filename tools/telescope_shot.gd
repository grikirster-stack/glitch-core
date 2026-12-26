extends SceneTree
## Кадры телескопа Звёздочки (docs/adr/0039-answer-me.md, «Телескоп показывает то, что уже узнали»):
##  * telescope_murra.png — три окуляра рядом: первый вечер (одна планета, дальние края с «?»), письмо из
##    Адского края (в серединке огонёк) и письмо из Костяного края (ушки и хвост);
##  * с ключом --full — ещё и окна целиком: telescope_start, telescope_ember, telescope_cat.
##
## Headless не рисует. Окно за экраном; телефон — «--phone» и окно 1600x720 (или 720x1600), кадры с _phone:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1280x720 --script res://tools/telescope_shot.gd -- --seed=31337 [--out=папка] [--full] [--phone]

const HARD_LIMIT: float = 240.0
const SLOT: String = "telescope_shot"
const STARGAZER: int = 4
## Кадр → [сколько краёв открыто, из каких краёв сложены письма (номера SevenLetters.LANDS), секунда вдоха].
const VIEWS: Dictionary = {"telescope_start": [1, [], 0.0], "telescope_ember": [6, [3, 4], 0.7], "telescope_cat": [8, [3, 4, 5, 6], 0.7]}
## Поле вокруг окуляра на общем кадре, px: дальше уже стрелки.
const PAD: float = 9.0

var _out: String = "res://docs/img/shots/"
var _phone: bool = false
var _full: bool = false
var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("telescope_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
		_phone = _phone or a == "--phone"
		_full = _full or a == "--full"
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
		push_error("telescope_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var tech: Node = root.get_node("Tech")
	var ui: Node = root.get_node("UI")
	current_scene.set("scenario_mode", true)
	game.set("scenario_mode", true)
	var save: GDScript = load("res://scripts/core/save.gd")
	save.set("slot", SLOT)
	await _frames(8)
	if _phone:
		ui.set("touch_on", true)
		ui.call("set_ui_scale", 2.5, false)
	var player: Node2D = current_scene.get("player")
	player.set("look", Profile.DEFAULT_LOOK)
	player.call("_enter_house", root.get_node("World").call("house_of", STARGAZER))
	game.set("time_of_day", 0.9)   # ночь: звёзды и пустое место среди них
	var biomes: GDScript = load("res://scripts/world/biomes.gd")
	var letters: GDScript = load("res://scripts/core/seven_letters.gd")
	var voyage: Node = game.get("voyage")
	var lenses: Array = []
	var fine: bool = true
	for shot in VIEWS:
		var lands: Array = (biomes.get("ORDER") as Array).slice(0, int(VIEWS[shot][0]))
		voyage.set("visited", PackedStringArray(lands))
		for land in VIEWS[shot][1]:
			for part in 3:
				tech.call("read_chapter", letters.call("page", land, part))
		await _frames(3)
		var view: Control = ui.get("telescope")
		view.set("closed_ms", -100000)
		view.set("wish_day", game.get("day_number"))
		view.set("wish_run", game.get("fish_run"))
		ui.call("open_telescope", player)
		view.set("_t", float(VIEWS[shot][2]) - 0.02)
		view.set("_star_in", 1000.0)
		await _frames(2)
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		var scale: float = float(img.get_width()) / view.size.x
		var r: float = (float(view.call("lens_r")) + PAD) * scale
		var c: Vector2 = (view.call("lens_center") as Vector2) * scale
		lenses.append(img.get_region(Rect2i(Vector2i(c - Vector2(r, r)), Vector2i(int(r * 2.0), int(r * 2.0)))))
		if _full:
			fine = _save(img, shot) and fine
		ui.get("telescope").call("close")
	var side: int = (lenses[0] as Image).get_width()
	var strip: Image = Image.create_empty(side * lenses.size(), side, false, (lenses[0] as Image).get_format())
	for i in lenses.size():
		strip.blit_rect(lenses[i], Rect2i(0, 0, side, side), Vector2i(side * i, 0))
	fine = _save(strip, "telescope_murra") and fine
	save.call("remove", SLOT)
	quit(0 if fine else 1)


func _save(img: Image, shot: String) -> bool:
	var path: String = ProjectSettings.globalize_path(_out + shot + ("_phone" if _phone else "") + ".png")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("telescope_shot: %s (%d)" % [path, err])
	return err == OK


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
