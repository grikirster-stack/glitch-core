extends SceneTree
## Кадры чата по сети (docs/chat.md): облачка над котиками и строки «Ник: текст» в HUD,
## окно чата на ПК и на телефоне — docs/img/shots/chat_*.png.
##
## Сессия настоящая: игра сама поднимает хост на петле (--mp-host), чат в режиме «фразы и
## свой текст» (--chat=text). Товарищей изображают два героя без клиентов за ними — кадру
## нужны только их облачка и строки в плашке команды.
##
## Headless не рисует. Окно за экраном, без звука, скрипт сам выходит:
##   godot --path . --audio-driver Dummy --disable-vsync --fixed-fps 60 \
##     --windowed --position -10000,-10000 --resolution 1280x720 \
##     --script res://tools/chat_shot.gd -- --seed=31337 --mp-host=24990 --mp-bind=127.0.0.1 \
##     --chat=text --nick=Мурка --view=world --out=res://docs/img/shots/chat_world.png
##
## --view=world — мир с облачками; --view=panel — открыто окно чата; --muted — в окне есть
## строка «Не слушаешь» (Борис); --report — в окне нажата «жалоба» у сообщения Бориса: на
## месте фраз стоят причины; --rest — кот-цензор отдыхает (ADR-014, § 3.12): строки ввода в окне
## нет, вместо неё сказано почему.
## Телефон: добавить --touch, размер окна --size=ШxВ (соотношение сторон телефона) и
## --ui-scale=2 (--size меньше экрана стенда: холст всё равно считает растяжка проекта).

const HARD_LIMIT: float = 40.0
const MATES: Array = [["Аня", 0x0143, Vector2(-58.0, 0.0)], ["Борис", 0x0321, Vector2(64.0, 0.0)]]
## Что игроки пишут сами: своим текстом у Бориса и в строке ввода у героя.
const TYPED: Array = ["я нашёл пещеру с рудой!", "привет! идём копать?"]
## То же на кадре другого языка (--lang=en): ники и свой текст игра не переводит — у английского
## кадра и игроки свои.
const MATE_NICKS_OTHER: Array = ["Annie", "Boris"]
const TYPED_OTHER: Array = ["found a cave with ore!", "hi! let's go dig?"]

var _elapsed: float = 0.0
var out_path: String = "res://docs/img/shots/chat_world.png"
var view: String = "world"
var window_size: Vector2i = Vector2i.ZERO
var ui_scale: float = 0.0
var with_muted: bool = false
var with_report: bool = false
var with_rest: bool = false
## Окно разговора для кота-цензора (--rest) — в своей папке, после кадра убирается. Классы игры —
## через load: скрипт SceneTree разбирается раньше, чем появляются автозагрузки (Net и др.).
var _watch: Node = null
var _cw: GDScript = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("chat_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.substr(6)
		elif a.begins_with("--view="):
			view = a.substr(7)
		elif a.begins_with("--ui-scale="):
			ui_scale = float(a.substr(11))
		elif a == "--muted":
			with_muted = true
		elif a == "--report":
			with_report = true
		elif a == "--rest":
			with_rest = true
		elif a.begins_with("--size="):
			var parts: PackedStringArray = a.substr(7).split("x")
			if parts.size() == 2:
				window_size = Vector2i(int(parts[0]), int(parts[1]))
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	if window_size != Vector2i.ZERO:
		root.size = window_size
	_boot.call_deferred()


func _boot() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_run.call_deferred()


func _process(delta: float) -> bool:
	_elapsed += delta
	if _elapsed > HARD_LIMIT:
		push_error("chat_shot: превышен лимит %.0f с" % HARD_LIMIT)
		quit(2)
		return true
	return false


func _run() -> void:
	var net: Node = root.get_node("Net")
	var game: Node = root.get_node("Game")
	var ui: Node = root.get_node("UI")
	game.set("time_of_day", 0.42)
	game.set("scenario_mode", true)
	if window_size != Vector2i.ZERO:
		root.size = window_size
	if ui_scale > 0.0:
		ui.call("set_ui_scale", ui_scale, false)
	await _frames(40)
	var chat: Node = current_scene.get("net_chat")
	var np: Node = current_scene.get("net_players")
	var player: Node2D = current_scene.get("player")
	if chat == null or np == null or player == null or not bool(net.call("is_host")):
		push_error("chat_shot: сессии нет — нужны флаги --mp-host=порт --mp-bind=127.0.0.1 --chat=text")
		quit(1)
		return
	player.set_physics_process(false)
	# Товарищи: запись в списке игроков и герой, как после входа клиента.
	var peers: Dictionary = net.get("peers")
	for i in MATES.size():
		var id: int = 100 + i
		var info: Dictionary = {"peer": id, "slot": i + 1, "uid": 500 + i, "nick": _nick(i),
				"look": MATES[i][1], "skills": 0, "tag": "%012x" % (0xabc000 + i)}
		peers[id] = info
		np.call("_on_peer_joined", id, info)
		var mate: Node2D = (np.get("heroes") as Dictionary)[id]
		mate.set_physics_process(false)
		mate.global_position = player.global_position + (MATES[i][2] as Vector2)
		mate.set("facing", 1 if i == 0 else -1)
	(player.get("camera") as Camera2D).reset_smoothing()
	await _frames(20)
	ui.get("hud").call("clear_notes")
	chat.call("_show", 1, false, 5, "")
	chat.call("_show", 2, true, 0, _typed(0))
	chat.call("_show", 0, false, 14, "")
	await _frames(6)
	if with_muted:
		chat.call("toggle_mute", _nick(1))
	if with_rest:
		_censor_rests()
		await _frames(4)
	if view == "panel":
		ui.call("toggle_chat")
		var panel: Control = ui.get("chat")
		(panel.get("text_edit") as LineEdit).text = _typed(1)
		await _frames(6)
		if with_report:
			for row in panel.get("recent_rows"):
				if String((row["label"] as Label).text).begins_with(_nick(1)):
					(row["report"] as Button).pressed.emit()
			await _frames(6)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("chat_shot: пустой кадр")
		quit(1)
		return
	var err: int = img.save_png(ProjectSettings.globalize_path(out_path))
	print("chat_shot: окно %s, холст %s, кадр %dx%d → %s (код %d)" % [str(root.size),
			str(root.get_viewport().get_visible_rect().size), img.get_width(), img.get_height(), out_path, err])
	net.call("leave")
	_censor_gone()
	quit(0 if err == OK else 1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Кот-цензор был и замолчал: окно разговора в своей папке, а файл службы говорит «меня нет» и
## почему — как в сценарии mp_chat. Хост закрывает свой текст (ChatWatch.text_closed).
func _censor_rests() -> void:
	_cw = load("res://scripts/net/chat_watch.gd") as GDScript
	var nc: GDScript = load("res://scripts/net/net_chat.gd") as GDScript
	_cw.set("test_dir", "user://chat_shot_watch/")
	_cw.set("test_id", "shot")
	_watch = _cw.call("boot", PackedStringArray(), nc.call("server_mode"))
	if _watch == null:
		push_error("chat_shot: окна разговора нет — нужен --chat=text")
		return
	current_scene.add_child(_watch)
	var folder: String = String(_cw.call("dir"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var f: FileAccess = FileAccess.open(folder + "lines.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "alive": 0, "hold": false, "verdicts": [], "why": "кадр для docs/chat.md"}))
	f.close()
	_watch.call("poll_lines")


## Убрать окно разговора кадра и его папку.
func _censor_gone() -> void:
	if _watch == null:
		return
	var folder: String = ProjectSettings.globalize_path(String(_cw.call("dir")))
	var top: String = ProjectSettings.globalize_path(String(_cw.get("test_dir")))
	_watch.free()
	_watch = null
	for leaf in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + leaf)
	for path in [folder, top + "moderation/", top]:
		DirAccess.remove_absolute(path)
	_cw.set("test_dir", "")
	_cw.set("test_id", "")


## Ник товарища i на языке кадра.
func _nick(i: int) -> String:
	return String(MATES[i][0]) if Tr.language() == Tr.SOURCE else String(MATE_NICKS_OTHER[i])


## Свой текст игрока на языке кадра.
func _typed(i: int) -> String:
	return String(TYPED[i]) if Tr.language() == Tr.SOURCE else String(TYPED_OTHER[i])
