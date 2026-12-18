extends SceneTree
## Кадр «Котики в игре» (docs/adr/0010-atelier.md, § 7е; #1388): пауза сетевой игры — котики
## товарищей и кнопки «Скрыть рисунок» / «Показать рисунок» → docs/img/shots/atelier_hide.png.
##
## Сессия настоящая: игра сама поднимает хост на петле (--mp-host). Товарищей изображают три героя
## без клиентов за ними: у Ани рисунок и шапка, но на этом экране её рисунок скрыт; у Бориса
## рисунок виден; у Гостя рисунка нет. Профиль игрока кадр не трогает: скрытое — только в памяти.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/cats_shot.gd -- --seed=31337 --mp-host=24991 --mp-bind=127.0.0.1 \
##     --nick=Мурка --out=res://docs/img/shots/atelier_hide.png
##
## --hidden=0 — ничей рисунок не скрыт.

const HARD_LIMIT: float = 90.0
## Товарищи: ник, вид, рисунок (Atelier.encode), шапка (Atelier.encode_hat), место рядом с героем.
const MATES: Array = [
	["Аня", 0x0143, "04400440414444444444444404444440004444000004400000000000", "dd0000ddddd44dddddd44ddddd0000dd",
			Vector2(-58.0, 0.0)],
	["Борис", 0x0321, "00066000000660006666666606666660006666000660066066000066", "", Vector2(64.0, 0.0)],
	["Гость", 0x0212, "", "", Vector2(120.0, 0.0)],
]

var _elapsed: float = 0.0
var out_path: String = "res://docs/img/shots/atelier_hide.png"
var hide_anya: bool = true


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("cats_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
		elif a == "--hidden=0":
			hide_anya = false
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
		push_error("cats_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var net: Node = root.get_node("Net")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	game.set("scenario_mode", true)
	await _frames(40)
	var np: Node = current_scene.get("net_players")
	var player: Node2D = current_scene.get("player")
	if np == null or player == null or not bool(net.call("is_host")):
		push_error("cats_shot: сессии нет — нужны флаги --mp-host=порт --mp-bind=127.0.0.1")
		quit(1)
		return
	player.set_physics_process(false)
	# Товарищи: запись в списке игроков и герой, как после входа клиента.
	var peers: Dictionary = net.get("peers")
	for i in MATES.size():
		var id: int = 100 + i
		var info: Dictionary = {"peer": id, "slot": i + 1, "uid": 500 + i, "nick": String(MATES[i][0]),
				"look": int(MATES[i][1]), "skills": 0, "tag": "%012d" % (700 + i), "chest": String(MATES[i][2]),
				"hat": String(MATES[i][3])}
		peers[id] = info
		np.call("_on_peer_joined", id, info)
		var mate: Node2D = (np.get("heroes") as Dictionary)[id]
		mate.set_physics_process(false)
		mate.global_position = player.global_position + (MATES[i][4] as Vector2)
		mate.set("facing", 1 if i == 0 else -1)
	if hide_anya:
		# Рисунок Ани скрыт на этом экране — только в памяти кадра, профиль игрока цел.
		(np.get("hidden_patterns") as Dictionary)[String(peers[100]["tag"])] = String(MATES[0][0])
		np.call("_on_roster_changed")
	(player.get("camera") as Camera2D).reset_smoothing()
	await _frames(20)
	var pause: Node = ui.get("pause")
	if not bool(pause.call("show_cats")):
		push_error("cats_shot: страница «Котики в игре» не открылась")
		quit(1)
		return
	await _frames(8)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("cats_shot: пустой кадр")
		quit(1)
		return
	var err: int = img.save_png(ProjectSettings.globalize_path(out_path))
	print("cats_shot: строк котиков %d, кадр %dx%d → %s (код %d)" % [(pause.get("cat_rows") as Array).size(),
			img.get_width(), img.get_height(), out_path, err])
	pause.call("close")
	net.call("leave")
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
