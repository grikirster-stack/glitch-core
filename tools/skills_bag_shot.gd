extends SceneTree
## Кадр рюкзака с кнопкой навыков: рыбок хватает — звезда и золотая рамка (docs/img/shots/skills_bag.png).
## Профиль подставной (user://skills_bag_shot.cfg), настоящий не трогается.
## --pad — рюкзак закрыт: звезда на самой кнопке телефона (docs/img/shots/bag_star.png).
## Ключи: --out=папка — кадр туда; --phone — телефон; --ui-scale=1.5 — размер интерфейса; --lang=en.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/skills_bag_shot.gd -- --seed=31337 --phone --ui-scale=1.5

const HARD_LIMIT: float = 90.0
const PROFILE: String = "user://skills_bag_shot.cfg"

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("skills_bag_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("skills_bag_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var phone: bool = false
	var pad: bool = false
	var ui_scale: float = 0.0
	var lang: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6).trim_suffix("/") + "/"
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.substr(11))
		elif a.begins_with("--lang="):
			lang = a.substr(7)
		elif a == "--phone":
			phone = true
		elif a == "--pad":
			pad = true
			phone = true
	var skills: GDScript = load("res://scripts/core/skills.gd")
	skills.set("profile_path", PROFILE)
	Profile.write_shop(221, PackedStringArray(), PROFILE)
	Profile.write_skills(0, PROFILE)
	await _frames(8)
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("invuln", 1.0e9)
	game.set("bag_limit", true)
	player.call("apply_skills", {})
	if lang != "":
		TranslationServer.set_locale(lang)
	if ui_scale > 0.0:
		ui.call("set_ui_scale", ui_scale, false)
	if phone:
		ui.set("touch_on", true)
	var inv: Object = player.get("inv")
	for pair in [[IDs.I.LOG, 14], [IDs.I.STONE, 40], [IDs.I.CLAY, 12], [IDs.I.COPPER_INGOT, 9], [IDs.I.IRON_INGOT, 4],
			[IDs.I.GLASS, 6], [IDs.I.COAL, 11], [IDs.I.APPLE, 5], [IDs.I.FLOWER, 3]]:
		inv.call("add", int(pair[0]), int(pair[1]))
	await _frames(20)
	if pad:
		get_first_node_in_group("touch_controls").call("set_enabled", true)
	else:
		(ui.get("panel") as Object).call("open", player)
	await _frames(20)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var file: String = _out + ("bag_star.png" if pad else "skills_bag.png")
	var err: int = img.save_png(ProjectSettings.globalize_path(file))
	print("skills_bag_shot: %s — %s" % [file, "готово" if err == OK else "ошибка %d" % err])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
