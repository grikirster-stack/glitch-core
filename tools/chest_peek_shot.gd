extends SceneTree
## Два кадра: плашка «что внутри» над закрытым сундуком (docs/img/shots/chest_peek.png) и рюкзак с кнопкой
## «Разложить» рядом с этим сундуком (docs/img/shots/sort_bag.png).
## Профиль подставной (user://chest_peek_shot.cfg), настоящий не трогается.
## Ключи: --out=папка — кадр туда; --phone — телефон; --ui-scale=1.5 — размер интерфейса; --lang=en.
##
## Headless не рисует. Окно за экраном:
##   godot --path . --audio-driver Dummy --disable-vsync --windowed --position -10000,-10000 \
##     --resolution 1600x720 --script res://tools/chest_peek_shot.gd -- --seed=31337 --phone --ui-scale=1.5

const HARD_LIMIT: float = 90.0
const PROFILE: String = "user://chest_peek_shot.cfg"

var _elapsed: float = 0.0
var _out: String = "res://docs/img/shots/"


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("chest_peek_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("chest_peek_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var phone: bool = false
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
	await _frames(30)
	var world: Node = root.get_node("World")
	var at: Vector2i = world.call("world_to_cell", player.global_position)
	var chest: Object = null
	var bases: GDScript = load("res://scripts/machines/machine_base.gd")
	for dx in [2, -2, 3, -3, 1, -1]:
		for dy in [0, 1, -1]:
			var c: Vector2i = at + Vector2i(dx, dy)
			if chest == null and world.call("is_solid_cell", c + Vector2i(0, 1)) and not world.call("is_solid_cell", c) \
					and not (world.get("machines") as Dictionary).has(c) and bases.call("place_machine", "Chest", c):
				chest = (world.get("machines") as Dictionary).get(c)
	if chest == null:
		push_error("chest_peek_shot: сундук негде поставить")
		quit(1)
		return
	chest.set("owner_uid", (load("res://scripts/world/worm_pets.gd") as GDScript).call("uid_of", player))
	var kinds: Array = [IDs.I.LOG, IDs.I.STONE, IDs.I.GLASS, IDs.I.COAL, IDs.I.CLAY, IDs.I.SAND, IDs.I.APPLE]
	for k in kinds.size():
		(chest.get("slots") as Array)[k] = ItemStack.new(int(kinds[k]), 48 - k * 6)
	for i in int(inv.get("hotbar_size")):
		if (inv.get("slots") as Array)[i].is_empty():
			inv.set("selected", i)
	player.set("test_input", {"keys": {}, "mouse": chest.get("global_position"), "mouse_buttons": {}})
	await _frames(60)
	var err: int = await _save("chest_peek.png")
	(ui.get("panel") as Object).call("open", player)
	await _frames(20)
	err = maxi(err, await _save("sort_bag.png"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	quit(0 if err == OK else 1)


func _save(file: String) -> int:
	await RenderingServer.frame_post_draw
	var err: int = root.get_texture().get_image().save_png(ProjectSettings.globalize_path(_out + file))
	print("chest_peek_shot: %s — %s" % [_out + file, "готово" if err == OK else "ошибка %d" % err])
	return err


func _frames(n: int) -> void:
	for _i in n:
		await process_frame
