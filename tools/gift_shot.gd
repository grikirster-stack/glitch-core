extends SceneTree
## Кадр страницы «Подарок рассвета» (docs/adr/0021-dawn-gift.md): три карточки на выбор.
##   docs/img/shots/dawn_gift.png — страница поверх лагеря на рассвете.
## Headless не рисует: окно за экраном, без звука, скрипт сам выходит.
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/gift_shot.gd -- --seed=31337
## Кадр для документов снят в мире 31337: в его тройке есть восьмой подарок, «Огнеупорные усы».
## Ключи: --out=путь — куда записать; --perks=N — подарки, что уже с котиком (маска по порядку
## Perks.LIST; взяты через три рассвета один после другого — сроки у них разные); --list —
## подарок не ждёт: страница со списком взятых, сроками и строкой «когда следующий»
## (docs/img/shots/dawn_gift_list.png); --day=N — какая идёт смена.
##
## Классы с автозагрузками в --script заранее не компилируются — мир и игра берутся узлами.

const HARD_LIMIT: float = 60.0
const OUT: String = "res://docs/img/shots/dawn_gift.png"
const OUT_LIST: String = "res://docs/img/shots/dawn_gift_list.png"

var _elapsed: float = 0.0


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("gift_shot: headless не рендерит — нужен прогон с окном за экраном")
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
		push_error("gift_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	var out: String = ""
	var mask: int = 0
	var list: bool = false
	var day: int = 2
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--perks="):
			mask = int(a.substr(8))
		elif a.begins_with("--day="):
			day = maxi(1, int(a.substr(6)))
		elif a == "--list":
			list = true
	if out == "":
		out = OUT_LIST if list else OUT
	var player: Node2D = current_scene.get("player")
	player.get("view_zoom").call("skip_intro")
	player.set("look", Profile.DEFAULT_LOOK)
	player.set("invuln", 1.0e9)
	# Только что рассвело.
	game.set("time_of_day", 0.06)
	game.set("day_number", day)
	game.set("game_time", 30.0)
	await _frames(10)
	var hud: Node = ui.get("hud")
	for layer in ["_cross", "_build_fx"]:
		var aim: CanvasItem = hud.get(layer) if hud != null else null
		if aim != null:
			aim.visible = false
	player.call("_set_perks", mask)
	# Сроки (ADR-021, § 8): подарки взяты через три рассвета один после другого, последний —
	# только что: давнему осталось меньше всех.
	var terms: PackedInt32Array = player.get("perk_until")
	var held: PackedInt32Array = Perks.taken(mask)
	var dawns: int = int(player.get("gift_dawns"))
	for k in held.size():
		terms[held[k]] = dawns + maxi(1, Perks.LIFE - 3 * (held.size() - 1 - k))
	player.set("perk_until", terms)
	player.set("gift_at", float(player.get("gift_clock")))
	player.set("gift_pending", not list)
	await _frames(4)
	var shown: bool = bool(ui.get("pause").call("show_gift", true))
	await _frames(12)
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = img.save_png(path)
	print("gift_shot: %s (%d), страница %s, карточки %s" % [out, err, str(shown), str(player.call("gift_offer"))])
	quit(0 if err == OK and shown else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
