extends SceneTree
## ЛЛМ-игрок: котиком управляют снаружи (файл команд), а скрипт отдаёт состояние.
##
##   Запись одиночной игры. Контракт и кооператив — docs/llm-agent.md.
##     godot --path . --audio-driver Dummy --rendering-driver opengl3 \
##       --resolution 1280x720 --write-movie out.avi --fixed-fps 30 \
##       --script res://tools/llm_play.gd -- --mp=single --step --nick=Пятныш
##
## Протокол (папка res://.work/llm/):
##   cmd.json    {"seq": N, "actions": [{"keys": {"87": true}, "dur": 1.0, ...}]}
##   ack.json    {"seq": N}                       — батч выполнен
##   status.json {"card": {...}, "player": {...}, "cam": {...}, "inv": {...},
##                "threats": N, "machines": [...], "game": {...}}
##   shot.png / shot_<seq>.png                  — кадр после батча
##
## Клавиши — коды Godot (W=87, A=65, S=83, D=68, E=69, SPACE=32, 1..9=49..57, 0=48,
## SHIFT=4194325). Мышь — мировые координаты; кнопки: 1=ЛКМ, 2=ПКМ.

const GAME_SCENE: String = "res://scenes/main.tscn"

var _out_dir: String = ""
var _seed: int = 31337
var _look: int = 0
## Рисунок из ателье на грудке героя (--chest=<запись Atelier.encode>): по сети едет в
## приветствии, в одиночной игре надевается при входе.
var _chest: String = ""
var _step: bool = false
var _start_frame: int = 0
var _deaths: int = 0
var _death_cell: Array = []
var _expected_deaths: int = -1
var _started_actions: int = 0
var _route_target := Vector2i(-1, -1)
var _inspect_cell := Vector2i(-1, -1)
var _shaft_rect := Rect2i()
var _dig_only := Vector2i(-1, -1)
var _role: String = "single"
var _nick: String = "Пятныш"
var _port: int = 24700
var _res: Vector2i = Vector2i(1280, 720)

var world: Node = null
var game: Node = null
var ui: Node = null
var hud: Node = null
var player: Node2D = null
var scene: Node = null
var ids: GDScript = null

var _last_seq: int = -1
var _batch_active: bool = false
var _remaining: float = 0.0
var _cur_keys: Dictionary = {}
var _cur_mouse: Vector2 = Vector2.ZERO
var _cur_buttons: Dictionary = {}
var _cur_screen: Vector2 = Vector2(-1.0, -1.0)
var _tick: int = 0
var _last_status: int = 0
var _watch: bool = false
var _guarding: bool = false
var _guard_events: Array = []
var _last_guard: String = ""
var _raid_notice: String = ""
var _skills_db: GDScript
var _profile_db: GDScript
var _balance: GDScript
var _pack: GDScript
var _requested_input: Dictionary = {}
var _throttle: int = 0
var _throttle_t: int = 0
var _clock_out: String = ""
var _lobby_reason: String = ""
var _clock_in: String = ""
var _clock_offset: int = -2147483648
var _join_ip: String = "127.0.0.1"
var _join_port: int = -1
## Ключ героя на чужом сервере (--uid=число): тот же ключ — тот же герой. Ноль — случайный.
var _uid: int = 0
var _load_slot: String = ""
## Номер слота мастерской (--creative[=k]); 0 — обычная игра.
var _creative: int = 0
## Край новой мастерской (--shop-biome=, #1523); "" — Мурград.
var _shop_biome: String = ""
## Холст новой мастерской (--canvas=flat); пусто — обычный мир.
var _canvas: String = ""
var _footing_note: String = ""
## Игра «с телефона» (--touch): пустой ввод шва не подменяет палец — см. _apply_input.
var _touch_mode: bool = false
## Где на холсте был последний палец и сколько пальцев сейчас на экране (см. _touch_cursor).
var _touch_last: Vector2 = Vector2.INF
var _touch_fingers: int = 0


## MovieWriter выбирает размер AVI до _initialize(), ещё при создании SceneTree.
func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--res="):
			var wh := arg.trim_prefix("--res=").split("x")
			if wh.size() == 2 and int(wh[0]) > 0 and int(wh[1]) > 0:
				_res = Vector2i(int(wh[0]), int(wh[1]))
	if not Engine.get_write_movie_path().is_empty():
		ProjectSettings.set_setting("display/window/size/window_width_override", _res.x)
		ProjectSettings.set_setting("display/window/size/window_height_override", _res.y)


func _initialize() -> void:
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	physics_frame.connect(_on_phys)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mp="):
			_role = a.substr(5)
		elif a.begins_with("--nick="):
			_nick = a.substr(7)
		elif a.begins_with("--port="):
			_port = int(a.substr(7))
		elif a.begins_with("--seed="):
			_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--look="):
			_look = int(a.trim_prefix("--look=")) & 0xffff
		elif a.begins_with("--chest="):
			_chest = a.trim_prefix("--chest=").strip_edges()
		elif a.begins_with("--io="):
			_out_dir = a.trim_prefix("--io=")
		elif a == "--step":
			_step = true
		elif a == "--touch":
			# Сенсорный слой включает сама игра (TouchControls читает тот же флаг); харнессу
			# остаётся не мешать пальцу своим швом и уметь тапать — макрос «tap».
			_touch_mode = true
		elif a == "--real-files":
			# Съёмка: обычные имена сохранений и профиля (без «~t<pid>» тестового прогона):
			# карту курорта сохраняют и грузят между запусками. APPDATA у процесса свой.
			TestEnv._active = 0
		elif a.begins_with("--clock-out="):
			# Съёмка: хост пишет номер своего кадра в файл каждый кадр (часы для клиента).
			_clock_out = a.substr(12)
		elif a.begins_with("--clock-in="):
			# Клиент без окна идёт кадр в кадр с хостом: не обгоняет его часы (--fixed-fps
			# у обоих — кадр есть время игры). Хост в Movie Maker то 3, то 8 кадров/с.
			_clock_in = a.substr(11)
		elif a.begins_with("--throttle="):
			# Съёмка по сети (docs/llm-agent.md): процесс без окна держит столько кадров
			# в секунду, сколько успевает записывать хост в Movie Maker, — часы игры у
			# обоих идут одинаково (--fixed-fps у обоих).
			_throttle = maxi(1, int(a.substr(11)))
		elif a.begins_with("--join="):
			# Клиент: войти на чужой сервер «адрес:порт» (по умолчанию — свой хост 127.0.0.1:--port).
			var addr: String = a.substr(7).strip_edges()
			var colon: int = addr.rfind(":")
			if colon > 0:
				_join_port = int(addr.substr(colon + 1))
				addr = addr.substr(0, colon)
			_join_ip = addr
		elif a.begins_with("--uid="):
			# Клиент на чужом сервере: войти прежним героем. Сервер помнит героя по этому ключу;
			# без флага ключ случайный, и каждый вход оставляет в сохранении мира нового героя.
			_uid = int(a.substr(6))
		elif a.begins_with("--build="):
			# Клиент из исходников на сервере выпущенной версии: назвать её номер (хост сверяет
			# версии). Только когда сетевой код и правда тот же, что у этой версии.
			ProjectSettings.set_setting("application/config/version", a.substr(8).strip_edges())
		elif a.begins_with("--load="):
			# Хост и одиночная игра: загрузить сохранение (слот save_<слот>.sav в данных игры) —
			# как «Загрузить» в лобби или в меню. Сид одиночной игры — тот, с которым мир сохраняли.
			_load_slot = a.substr(7)
		elif a.begins_with("--creative"):
			# Одиночная игра в мастерской (ADR-011), как кнопка «Мастерская N» в меню:
			# --creative или --creative=2 — номер слота.
			_creative = maxi(1, int(a.substr(11))) if a.begins_with("--creative=") else 1
		elif a.begins_with("--canvas="):
			# Холст новой мастерской (вместе с --creative): flat — ровная площадка.
			_canvas = a.substr(9)
		elif a.begins_with("--shop-biome="):
			# Край новой мастерской (вместе с --creative, #1523): snow, bones… — как кнопка «Край» меню.
			_shop_biome = a.substr(13)
	root.size = _res
	if _res.x < _res.y:
		root.content_scale_size = _res
	if _role not in ["single", "host", "client"] or (_step and _role != "single"):
		push_error("Ожидание между кадрами (--step) доступно только в одиночной игре; проверьте --mp.")
		quit(2)
		return
	if _out_dir.is_empty():
		_out_dir = "res://.work/llm-host" if _role == "host" else "res://.work/llm"
	_out_dir = ProjectSettings.globalize_path(_out_dir)
	if DirAccess.make_dir_recursive_absolute(_out_dir) != OK:
		push_error("Не удалось создать папку обмена: " + _out_dir)
		quit(2)
		return
	ids = load("res://scripts/core/ids.gd")
	_skills_db = load("res://scripts/core/skills.gd")
	_profile_db = load("res://scripts/core/profile.gd")
	_balance = load("res://scripts/core/balance.gd")
	_pack = load("res://scripts/world/world_pack.gd")
	_boot.call_deferred()


func _boot() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	ui = root.get_node("UI")
	hud = ui.get("hud")
	game.connect("notification", _on_game_note)
	if _role != "single":
		(get_multiplayer() as SceneMultiplayer).peer_packet.connect(_on_film_packet)
	var net: Node = root.get_node("Net")
	net.set("local_profile", {"uid": _uid, "nick": _nick, "look": _look, "chest": _chest})
	if _role == "single":
		net.set("session", {"mode": "single", "seed": _seed, "nick": _nick, "hardcore": false})
		if _load_slot != "":
			net.get("session")["load"] = _load_slot
		if _creative > 0:
			net.get("session")["creative"] = _creative
			if _canvas != "":
				net.get("session")["canvas"] = _canvas
			if _shop_biome != "":
				net.get("session")["biome"] = _shop_biome
		change_scene_to_file(GAME_SCENE)
		await _frames(30)
	elif _role == "host":
		net.set("dedicated", false)
		net.set("upnp_wanted", false)
		var LobbyS: GDScript = load("res://scripts/net/net_lobby.gd")
		var lobby = LobbyS.ensure(self)
		if lobby.host(_port, "127.0.0.1", _seed, "Мурград", 4, _port + 1) != OK:
			push_error(str(lobby.last_reason))
			quit(2)
			return
		if _load_slot != "":
			net.get("session")["load"] = _load_slot
		_write_json("lobby.json", {"port": _port})
		var deadline: int = Time.get_ticks_msec() + LOBBY_WAIT_MS
		while Time.get_ticks_msec() < deadline and not _in_game():
			if _quit_requested():
				return
			if not lobby.ready_peers.is_empty() and lobby.can_start():
				lobby.start_game()
			_patient_net()
			await process_frame
	else:
		net.set("dedicated", false)
		net.set("upnp_wanted", false)
		var LobbyS2: GDScript = load("res://scripts/net/net_lobby.gd")
		var lobby2 = LobbyS2.ensure(self)
		if lobby2.join(_join_ip, _join_port if _join_port > 0 else _port) != OK:
			push_error(str(lobby2.last_reason))
			quit(2)
			return
		var deadline: int = Time.get_ticks_msec() + LOBBY_WAIT_MS
		while Time.get_ticks_msec() < deadline and not _in_game() and is_instance_valid(lobby2) and lobby2.last_reason == "":
			if _quit_requested():
				return
			if lobby2._got_state and not lobby2.started and not lobby2.my_ready:
				lobby2.set_ready(true)
			_patient_net()
			await process_frame
		if is_instance_valid(lobby2):
			_lobby_reason = " (" + str(lobby2.last_reason) + ")"
	if not _in_game():
		push_error("Лобби не запустило игру: " + _role + _lobby_reason)
		quit(2)
		return
	scene = current_scene
	if scene != null:
		player = scene.get("player")
	_pick_player()
	if _chest != "" and _role == "single" and is_instance_valid(player):
		# Одиночная игра: рисунок из флага — на героя (в сети его надевает NetPlayers).
		var atelier0: GDScript = load("res://scripts/core/atelier.gd")
		player.call("set_chest", atelier0.decode(_chest))
	# Меню держит мир на паузе — в игре время должно идти (как в kid_playtest).
	Engine.time_scale = 1.0
	_write_status()
	_control_loop()


## Локальный игрок: на клиенте scene.player — прокси, а мой котик — Game.local_player.
func _pick_player() -> void:
	var local = game.get("local_player") if game != null else null
	if is_instance_valid(local):
		player = local
	elif scene != null:
		player = scene.get("player")
	if is_instance_valid(player) and not player.died.is_connected(_on_local_death):
		player.died.connect(_on_local_death)


func _on_local_death() -> void:
	_deaths += 1
	_death_cell = _cell_of(player.global_position)
	if _expected_deaths >= 0:
		_guarding = false
		_cur_keys.clear()
		_cur_buttons.clear()
		_apply_input({}, Vector2.ZERO, {})


func _in_game() -> bool:
	var sc: Node = current_scene
	return sc != null and str(sc.scene_file_path) == GAME_SCENE


## Клиент съёмки: ждать, пока хост не догонит (его кадр — в файле --clock-in). Смещение
## кадров берём при первом чтении; ждём не дольше 2 с за кадр (хост мог зависнуть).
## Файл в этот миг может переписывать хост (#462): тогда берём прошлое значение, а не
## пропускаем ожидание — иначе клиент убегает вперёд на сотни кадров и потом стоит.
func _clock_wait() -> void:
	var own: int = Engine.get_process_frames()
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000:
		var host: int = _read_clock()
		if host < 0:
			if _clock_last < 0:
				return
			host = _clock_last
		else:
			_clock_last = host
		if _clock_offset == -2147483648:
			_clock_offset = host - own
		if own + _clock_offset <= host:
			return
		OS.delay_msec(2)


## Последний кадр хоста, который удалось прочитать (-1 — ещё ни разу).
var _clock_last: int = -1


## Хост: номер своего кадра — в файл часов. Сначала во временный файл, потом переименование:
## читатель не увидит пустой файл (#462). Не вышло переименовать (Windows: файл открыт
## клиентом) — пишем на месте, как раньше.
func _write_clock() -> void:
	var text: String = str(Engine.get_process_frames())
	var tmp: String = _clock_out + ".tmp"
	var fo := FileAccess.open(tmp, FileAccess.WRITE)
	if fo != null:
		fo.store_string(text)
		fo.close()
		if DirAccess.rename_absolute(tmp, _clock_out) == OK:
			return
	fo = FileAccess.open(_clock_out, FileAccess.WRITE)
	if fo != null:
		fo.store_string(text)
		fo.close()


func _read_clock() -> int:
	var f := FileAccess.open(_clock_in, FileAccess.READ)
	if f == null:
		return -1
	var s: String = f.get_as_text().strip_edges()
	f.close()
	return int(s) if s.is_valid_int() else -1


## Ждать n кадров.
func _frames(n: int) -> void:
	for i in n:
		await process_frame


# ------------------------------------------------------------------ ЦИКЛ

func _control_loop() -> void:
	while true:
		await process_frame
		if _throttle > 0:
			var now_us: int = Time.get_ticks_usec()
			var wait_ms: int = int((1000000 / _throttle - (now_us - _throttle_t)) / 1000)
			if wait_ms > 0:
				OS.delay_msec(wait_ms)
			_throttle_t = Time.get_ticks_usec()
		if _clock_out != "":
			_write_clock()
		if _clock_in != "":
			_clock_wait()
		_tick += 1
		_fps_n += 1.0
		if player == null or not is_instance_valid(player):
			if _quit_requested():
				return
			scene = current_scene
			_pick_player()
			continue
		if Time.get_ticks_msec() - _last_status > 400:
			_last_status = Time.get_ticks_msec()
			_write_status()
		if _batch_active:
			if _expected_deaths >= 0 and (_expected_deaths != _deaths or player.dead):
				_finish_batch({"started": _started_actions, "remaining": maxf(0.0, _remaining)})
			else:
				_remaining -= root.get_process_delta_time()
				if _remaining <= 0.000001:
					_next_action()
			if _batch_active:
				continue
		if _step or _tick % 4 == 0:
			var cmd = _read_cmd()
			if _step:
				# Между кадрами одиночной записи ждём драйвер. В сеть такой барьер не ставим.
				var deadline: int = Time.get_ticks_msec() + 180000
				while cmd == null and Time.get_ticks_msec() < deadline:
					OS.delay_msec(15)
					cmd = _read_cmd()
				if cmd == null:
					push_error("Драйвер не прислал команду за 180 секунд")
					quit(2)
					return
			if cmd != null:
				_last_seq = int(cmd.get("seq", 0))
				_watch = bool(cmd.get("watch", _watch))
				if cmd.get("quit", false):
					quit()
					return
				var target = cmd.get("route_to", [])
				var point = cmd.get("inspect_cell", [])
				var shaft = cmd.get("shaft_view", null)
				if shaft is Dictionary:
					_shaft_rect = Rect2i(int(shaft.left), int(shaft.top), 2, clampi(int(shaft.depth) + 1, 1, 65))
				elif shaft is bool and not shaft:
					_shaft_rect = Rect2i()
				if point is Array and point.size() == 2:
					_inspect_cell = Vector2i(int(point[0]), int(point[1]))
				if target is Array and target.size() == 2:
					_route_target = Vector2i(int(target[0]), int(target[1]))
				_start_frame = Engine.get_process_frames()
				_expected_deaths = int(cmd.get("if_deaths", -1))
				if _expected_deaths >= 0 and (_expected_deaths != _deaths or player.dead):
					_finish_batch({"started": 0, "remaining": 0.0})
				else:
					_start_batch(cmd.get("actions", []))


func _start_batch(actions: Array) -> void:
	_started_actions = 0
	_dig_max = 0.0
	_dig_broken = []
	_dig_used = false
	_dig_watch_cell = Vector2i(-1, -1)
	_queue = actions.duplicate()
	_next_action()


var _queue: Array = []


func _finish_batch(interrupted: Dictionary = {}) -> void:
	_macro_abort = true
	_batch_active = false
	_expected_deaths = -1
	_queue.clear()
	_cur_keys.clear()
	_cur_buttons.clear()
	_apply_input({}, Vector2.ZERO, {})
	_shot()
	var state := _write_status()
	var ack := {"seq": _last_seq, "t": Time.get_ticks_msec(),
		"start_frame": _start_frame, "end_frame": Engine.get_process_frames(), "status": state}
	if not interrupted.is_empty():
		ack["interrupted"] = interrupted
	# Копка за батч (#421): после отпускания ЛКМ mining_progress в статусе уже 0 — итог тут.
	if _dig_used:
		ack["dig"] = {"max_progress": snappedf(_dig_max, 0.01), "broken": _dig_broken.duplicate(),
			"last": _dig_last.duplicate()}
	if not _macro_log.is_empty():
		ack["macro"] = _macro_log.duplicate(true)
		_macro_log.clear()
	if _save_result:
		ack["saved"] = true
		_save_result = false
	if not _probe.is_empty():
		ack["probe"] = _probe
		_probe = {}
	if not _mprobe.is_empty():
		ack["mprobe"] = _mprobe
		_mprobe = []
	if _launch_reply != "~":
		ack["launch"] = _launch_reply
		_launch_reply = "~"
	_write_json("ack.json", ack)


## Следующее действие батча; когда очередь пуста — отпускаем ввод и пишем ack.
func _next_action() -> void:
	if _queue.is_empty():
		_finish_batch()
		return
	var a: Dictionary = _queue.pop_front()
	_started_actions += 1
	# Макросы (съёмка, docs/llm-agent.md): дойти, копать, ставить, лепить, нажать E —
	# по кадрам через тот же шов ввода, что и обычные действия (и по сети — как у игрока).
	for mk in MACROS:
		if a.has(mk):
			_remaining = INF
			_batch_active = true
			_run_macro(a)
			return
	if a.has("setup"):
		_setup(a["setup"])
	var only = a.get("dig_only", [])
	_dig_only = Vector2i(int(only[0]), int(only[1])) if only is Array and only.size() == 2 else Vector2i(-1, -1)
	if a.has("zoom") and player.get("view_zoom") != null:
		player.get("view_zoom").zoom_to(float(a["zoom"]))
	if a.has("hud") and hud != null:
		hud.visible = bool(a["hud"])
	if a.has("desk"):
		_desk_press(a["desk"])
	if a.has("ui_key"):
		var key := InputEventKey.new()
		key.keycode = int(a["ui_key"])
		key.pressed = true
		root.push_input(key, true)
		key = key.duplicate()
		key.pressed = false
		root.push_input(key, true)
	if a.has("click"):
		var pos: Array = a["click"]
		if pos.size() == 2:
			for down in [true, false]:
				var click := InputEventMouseButton.new()
				click.position = Vector2(float(pos[0]), float(pos[1]))
				click.global_position = click.position
				click.button_index = int(a.get("button", MOUSE_BUTTON_LEFT))
				click.shift_pressed = bool(a.get("shift", false))   # Shift+ЛКМ — переложить стопку
				click.pressed = down
				root.push_input(click, true)
	_cur_keys = _to_int_dict(a.get("keys", {}))
	_cur_buttons = _to_int_dict(a.get("buttons", {}))
	var m = a.get("mouse", null)
	if m is Dictionary:
		_cur_mouse = Vector2(float(m.get("x", 0.0)), float(m.get("y", 0.0)))
	var sm = a.get("screen_mouse", null)
	if sm is Dictionary:
		_cur_screen = Vector2(float(sm.get("x", -1.0)), float(sm.get("y", -1.0)))
	else:
		_cur_screen = Vector2(-1.0, -1.0)
	_apply_input(_cur_keys, _cur_mouse, _cur_buttons, _cur_screen)
	# Длительность — в ИГРОВЫХ секундах: при --fixed-fps один кадр = 1/30 игровой секунды,
	# а кадров в секунду мало (llvmpipe), поэтому по стенным часам длительность не совпадёт.
	_remaining = maxf(0.0, float(a.get("dur", 0.5)))
	_batch_active = true


func _apply_input(keys: Dictionary, mouse: Vector2, buttons: Dictionary, screen: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if player == null or not is_instance_valid(player):
		return
	# Телефон: шов сценария главнее пальца (Player._key, _mouse_pos). Пока харнесс ничего
	# не жмёт, шов снят совсем — иначе «курсор» шва в нуле мира подменял бы последнее касание,
	# и плашка «Забрать» говорила бы не о той постройке, что на настоящем телефоне.
	if _touch_mode and keys.is_empty() and buttons.is_empty() and screen.x < 0.0:
		_requested_input = {}
		player.set("test_input", {})
		return
	var ti: Dictionary = {"keys": keys, "mouse": mouse, "mouse_buttons": buttons}
	# Экранный курсор — для кликов по панелям UI (крафт, инвентарь).
	if screen.x >= 0.0:
		ti["screen_mouse"] = screen
	_requested_input = ti
	player.set("test_input", _safe_input(ti) if _watch else ti)


# Число клеток свободного падения от лап до первой поверхности. Короткий корешок
# по дороге не считается посадкой. У удаляемого из-под ног блока проверяем дно под ним.
func _landing(x: int, foot: float, skip: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	var start := floori((foot + 0.1) / world.TILE)
	for y in range(start, start + 41):
		var c := Vector2i(x, y)
		if c == skip:
			continue
		var tile: int = world.get_tile_v(c)
		var wet: bool = tile == ids.T.WATER
		var lava: bool = tile == ids.T.LAVA
		if not wet and not lava and not world.is_solid_cell(c):
			continue
		var tiles := maxf(0.0, (y * world.TILE - foot) / world.TILE)
		var soft: bool = wet or root.get_node("DB").tile_bouncy(tile)
		var dmg := 0.0 if soft else maxf(0, roundi(tiles) - _balance.FALL_SAFE_TILES) * float(_balance.FALL_DMG_PER_TILE) * float(_pack.fall_damage())
		return {"cell": [x,y], "drop": snappedf(tiles, 0.1), "damage": dmg, "unsafe": lava or dmg > 0.0,
			"surface": "lava" if lava else ("water" if wet else ("cap" if soft else "solid"))}
	return {"cell": [], "drop": 40, "damage": null, "unsafe": true, "surface": "unknown"}


func _vines(c: Vector2i, radius: int) -> Array:
	var found: Array = []
	for i in world.lianas.size():
		var v: Vector3i = world.lianas[i]
		if absi(c.x - v.x) > radius or c.y < v.y - radius or c.y > v.y + v.z + radius:
			continue
		var length: int = world.liana_len(i)
		if length > 0:
			found.append({"x": v.x, "top": v.y, "bottom": v.y + length - 1})
	return found


func _footing_status() -> Dictionary:
	var c: Vector2i = world.world_to_cell(player.global_position)
	var foot: float = player.global_position.y + player.SIZE.y * 0.5
	return {"safe_tiles": _balance.FALL_SAFE_TILES, "damage_per_tile": _balance.FALL_DMG_PER_TILE * _pack.fall_damage(),
		"left": _landing(c.x-1, foot), "below": _landing(c.x, foot), "right": _landing(c.x+1, foot),
		"vines": _vines(c, 24), "holding_vine": player._liana_hold, "decision": _footing_note,
		"last_tiles": player.last_fall_tiles, "last_damage": player.last_fall_damage}


func _footing_event(what: String) -> void:
	if _footing_note != what:
		_notice(what)
	_footing_note = what


func _safe_input(raw: Dictionary) -> Dictionary:
	if player.house != null or player.dead or player.gliding or player.in_water() or ui.blocking():
		return raw
	var keys: Dictionary = raw["keys"].duplicate()
	var buttons: Dictionary = raw.mouse_buttons.duplicate()
	var pos: Vector2 = player.global_position
	var c: Vector2i = world.world_to_cell(pos)
	var foot: float = pos.y + player.SIZE.y * 0.5
	var side := int(bool(keys.get(KEY_D) or keys.get(KEY_RIGHT))) - int(bool(keys.get(KEY_A) or keys.get(KEY_LEFT)))
	var below := _landing(c.x, foot)
	var reason := ""
	if not _guarding and buttons.get(MOUSE_BUTTON_LEFT) and _dig_only.x >= 0 and player.dig_target(raw.mouse) != _dig_only:
		buttons.erase(MOUSE_BUTTON_LEFT)
	# На длинной лиане не отпускать хват над обрывом. Вниз — S вплоть до земли.
	if below.unsafe and world.liana_at(pos) and (player._liana_hold or not player.on_ground):
		var exit_safe := false
		if side and not world.is_solid_cell(c + Vector2i(side, 0)):
			for n in [1, 2]:
				var ledge := _landing(c.x + n * side, foot)
				if not ledge.unsafe and ledge.drop <= 2.0:
					exit_safe = true
					break
		if not exit_safe:
			for k in [KEY_SPACE, KEY_A, KEY_D, KEY_LEFT, KEY_RIGHT]:
				keys.erase(k)
			if not player._liana_hold and not keys.get(KEY_W) and not keys.get(KEY_UP):
				keys[KEY_S] = true
			reason = "hold_vine"
	elif side and not player.climbing:
		var friction: float = player.FRICTION * (player.ICE_GRIP if player.on_ice() else 1.0)
		var brake: float = player.vel.x * player.vel.x / (2.0 * friction)
		var ahead := floori((pos.x + side * (player.SIZE.x * 0.5 + 4.0 + brake)) / world.TILE)
		for x in range(c.x + side, ahead + side, side):
			if not _landing(x, foot).unsafe:
				continue
			var reachable := false
			for vine in _vines(c, 3):
				if (vine.x - c.x) * side < 0 or vine.top > c.y or vine.bottom < c.y:
					continue
				# Спуск годится, только если от нижнего конца до опоры безопасно.
				if absi(vine.x - c.x) <= 2 and not _landing(vine.x, (vine.bottom + 1) * world.TILE).unsafe:
					reachable = true
					break
			# В воздухе новый пробел раскрывает имеющиеся крылья. До фактического
			# раскрытия горизонтальный ввод всё ещё проверяется по кромке.
			if player.on_ground or not player.has_elytra() or not player._can_glide():
				keys.erase(KEY_SPACE)
			keys.erase(KEY_W)
			keys.erase(KEY_UP)
			if reachable:
				keys[KEY_S] = true
				reason = "approach_vine"
			else:
				for k in [KEY_A, KEY_D, KEY_LEFT, KEY_RIGHT, KEY_SHIFT]:
					keys.erase(k)
				reason = "stop_at_drop"
			break
	if buttons.get(MOUSE_BUTTON_LEFT) and raw.mouse.y > pos.y and player.on_ground:
		var block: Vector2i = player.dig_target(raw.mouse)
		var floor_y := floori((foot + 0.2) / world.TILE)
		if block.y == floor_y and absf((block.x + 0.5) * world.TILE - pos.x) < world.TILE and _landing(block.x, foot, block).unsafe:
			buttons.erase(MOUSE_BUTTON_LEFT)
			reason = "keep_floor"
	if reason != "":
		_footing_event(reason)
	else:
		_footing_note = ""
	return raw.merged({"keys": keys, "mouse_buttons": buttons}, true)


func _to_int_dict(d) -> Dictionary:
	var out: Dictionary = {}
	if d is Dictionary:
		for k in d:
			out[int(str(k))] = bool(d[k])
	return out


# ------------------------------------------------------------------ ФАЙЛЫ

func _read_cmd() -> Variant:
	var p: String = _out_dir.path_join("cmd.json")
	if not FileAccess.file_exists(p):
		return null
	var txt: String = FileAccess.get_file_as_string(p)
	if txt.strip_edges() == "":
		return null
	var j = JSON.parse_string(txt)
	return j if j is Dictionary and int(j.get("seq", -1)) > _last_seq else null


func _quit_requested() -> bool:
	var cmd = _read_cmd()
	if cmd != null and cmd.get("quit", false):
		quit()
		return true
	return false


func _write_json(filename: String, data: Dictionary) -> void:
	var p: String = _out_dir.path_join(filename)
	var f: FileAccess = FileAccess.open(p + ".tmp", FileAccess.WRITE)
	if f == null:
		push_error("Не удалось открыть " + p + ".tmp")
		quit(2)
		return
	if not f.store_string(JSON.stringify(data)):
		push_error("Не удалось записать " + p)
		f.close()
		quit(2)
		return
	f.close()
	# Windows запрещает замену, пока Python читает старую версию файла.
	for attempt in 40:
		if DirAccess.rename_absolute(p + ".tmp", p) == OK:
			return
		OS.delay_msec(5)
	# Статус пишется раз в 0,4 с: не вышло сейчас — выйдет в следующий раз. Раньше занятый
	# файл статуса обрывал весь прогон (на съёмке — посреди дубля).
	if filename == "status.json":
		return
	push_error("Не удалось опубликовать " + p)
	quit(2)


func _shot() -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(player):
		return
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	var path := _out_dir.path_join("shot_%d.png" % _last_seq)
	if img.save_png(path) != OK or DirAccess.copy_absolute(path, _out_dir.path_join("shot.png")) != OK:
		push_error("Не удалось сохранить кадр " + path)
		quit(2)


func _write_status() -> Dictionary:
	var st: Dictionary = {}
	st["seq"] = _last_seq
	st["t"] = Time.get_ticks_msec()
	if _film_fx != null and is_instance_valid(_film_fx):
		st["film"] = {"gauges": _film_fx.call("gauges_state"), "dots": _film_fx.call("dots_state"),
				"glow": _film_fx.call("glow_state"), "lines": _film_fx.call("lines_state"),
				"sprites": _film_fx.call("sprites_state"), "arc": _film_fx.call("arc_state"),
				"bubbles": _film_fx.call("bubbles_state"), "boards": _film_fx.call("boards_state"),
				"tags": _film_fx.call("tags_state"), "venns": _film_fx.call("venns_state"),
				"codes": _film_fx.call("codes_state"), "flows": _film_fx.call("flows_state"),
				"cat": _film_fx.call("cat_state")}
	if player != null and is_instance_valid(player):
		var pos: Vector2 = player.global_position
		st["life"] = {"deaths": _deaths, "last_death_cell": _death_cell,
			"hardcore": bool(scene.hardcore)}
		st["player"] = {"pos": [pos.x, pos.y], "cell": _cell_of(pos), "nick": player.nick,
			"look": player.look, "peer": player.peer_id, "hp": player.hp}
		# Что сделает E сейчас (вид цели и клетка) — съёмка и разбор промахов.
		var et: Dictionary = player.interact_target()
		if not et.is_empty():
			var etc = et.get("cell", Vector2i(-1, -1))
			st["player"]["target"] = [String(et.get("kind", "")), [etc.x, etc.y] if etc is Vector2i else []]
		st["diag"] = {
			"vel": _v2(player, "vel"),
			"stun": _num(player, "_stun"),
			"floor": _flag(player, "on_floor"),
			"role": _num(player, "net_role"),
			"keys": _keys_of(player),
			"keyD": _probe_key(player, 68),
			"keyA": _probe_key(player, 65),
			"dead": _flag(player, "dead"),
			"sleeping": _flag(player, "sleeping"),
			"ghost": _flag(player, "server_ghost"),
			"ground": _flag(player, "on_ground"),
			"house": player.get("house") != null,
			"paused": bool(paused),
			"ts": Engine.time_scale,
			"ptps": Engine.physics_ticks_per_second,
			"maxsteps": Engine.max_physics_steps_per_frame,
			"fps": _fps(),
			"frame": Engine.get_process_frames(),
			"players": _player_list(),
			"phys_n": _phys_n,
			"phys_vel": _phys_vel,
			"walk": _phys_walk,
			"mining": _num(player, "mining_progress"),
			"dig": _dig_status(),
			"tiles": _tiles_around(),
			"net": _net_stats(),
		}
		var inv = player.get("inv")
		if inv != null:
			var slots: Array = []
			for i in inv.slots.size():
				var s = inv.get("slots")[i]
				if s == null:
					continue
				var empty: bool = true
				if s.has_method("is_empty"):
					empty = bool(s.call("is_empty"))
				if empty:
					continue
				slots.append({"slot": i, "item": s.id, "n": s.count, "name": _item_name(s.id)})
			var hot := slots.filter(func(slot): return slot.slot < inv.hotbar_size)
			st["inv"] = {"hotbar": hot, "slots": slots, "selected": int(inv.get("selected"))}
		var nearby := _threats()
		st["threats"] = nearby.filter(func(t): return t.kind == "phantom" and t.d < 160.0).size()
		st["nearby_threats"] = nearby
		st["movement"] = {"wall_left": player.touching_wall(-1), "wall_right": player.touching_wall(1),
			"climbing": player.climbing, "ground": player.on_ground, "water": player.in_water(),
			"auto_steps": player.auto_steps,
			"ice": player.on_ice(), "cap": player.on_cap(), "liana": world.liana_at(pos),
			"ladder": player.get("_on_ladder"), "elytra": player.has_elytra(), "can_glide": player._can_glide(),
			"gliding": player.gliding, "boosting": player.boosting(), "fatigue": player.fatigue, "air": player.air,
			"shift_key": KEY_SHIFT}
		st["danger"] = {"night": game.is_night(), "relay": game.relay_active,
			"raid": ["quiet", "warning", "contact", "over"][game.raid_phase], "number": game.raid_number,
			"remaining": game.raid_remain, "target": [game.raid_target.x, game.raid_target.y],
			"announcement": str(hud.raid_line) if hud != null else "", "emp_cd": player.emp_cd,
			"watch": _watch, "events": _guard_events.duplicate()}
		var cw = world.get("cableway")
		if cw != null:
			var cabs: Array = []
			for cab in cw.cabins:
				var fl: Vector2 = cw.cabin_floor(cab)
				cabs.append({"id": cab["id"], "a": [cab["a"].x, cab["a"].y], "b": [cab["b"].x, cab["b"].y],
					"f": snappedf(float(cab["f"]), 0.01), "st": cab["st"], "goal": [cab["goal"].x, cab["goal"].y],
					"floor": [snappedf(fl.x, 0.1), snappedf(fl.y, 0.1)], "powered": cw.powered(cab)})
			var links: Array = []
			for k in cw.links.keys():
				links.append([k.x, k.y, (cw.links[k] as Array).map(func(v): return [v.x, v.y])])
			st["cable"] = {"cabins": cabs, "links": links, "riding": int(player.riding),
				"rec_jump": cw.rec_jump, "rec_speed": cw.rec_speed, "rec_last": cw.rec_last}
		st["training"] = _training_status()
		st["rest"] = _rest_status()
		st["footing"] = _footing_status()
		if _shaft_rect.has_area():
			st["shaft_view"] = _shaft_status()
		if _inspect_cell.x >= 0 and world.in_bounds(_inspect_cell.x, _inspect_cell.y):
			var tile: int = world.get_tile_v(_inspect_cell)
			st["inspected"] = {"cell": [_inspect_cell.x, _inspect_cell.y], "tile": tile,
				"solid": world.is_solid_cell(_inspect_cell), "panel": tile == ids.T.ROOM_PANEL, "air": tile == ids.T.AIR,
				"reachable": player.dig_target(world.cell_to_world(_inspect_cell)) == _inspect_cell,
				"hard": root.get_node("DB").tile_hard(tile)}
		st["panel"] = _panel_status()
		st["mission"] = _mission_status()
		if _route_target.x >= 0:
			st["route"] = _route()
	# Жители Мурграда: где и кто (деревня с заданиями).
	var npcs: Array = []
	if world != null:
		var nlst = _raw(world, "village_npcs")
		if nlst is Array:
			for n in nlst:
				if n == null or not is_instance_valid(n):
					continue
				var cc: Vector2i = world.world_to_cell((n as Node2D).global_position)
				var i: int = int(n.index)
				var village: GDScript = load("res://scripts/world/village.gd")
				var progress: Array = game.village[i]
				var q: Dictionary = village.quest(i, int(progress[0]))
				npcs.append({"cell": [cc.x, cc.y], "idx": i, "name": village.npc_name(i),
					"visible": n.is_visible_in_tree(), "near": bool(n.near), "say": str(n.say_text),
					"quest": {"level": progress[0], "delivered": progress[1], "item": q.item,
							"name": _item_name(q.item), "need": q.need}})
	st["npcs"] = npcs
	if hud != null:
		var at_v = _raw(hud, "card_at")
		st["card"] = {
			"text": str(_raw(hud, "card_text")),
			"have": int(_num(hud, "card_have")),
			"need": int(_num(hud, "card_need")),
			"icon": int(_num(hud, "card_icon")),
			"at": _cell_of(at_v) if at_v is Vector2 and at_v != Vector2.INF else null,
		}
		# Что игра говорит герою прямо сейчас: нижняя плашка (как на экране), подсказка у цели E
		# и строка под карточкой. Прохождение «глазами игрока» читает слова игры, а не код.
		st["hud"] = {
			"plate": str(hud.call("plate_text")) if hud.has_method("plate_text") else "",
			"plate_shown": str(hud.call("plate_shown")) if hud.has_method("plate_shown") else "",
			"hint": str(_raw(hud, "hint_text")),
			"detail": str(_raw(hud, "tracker_detail")),
		}
	var tc: Node = _touch_layer()
	if tc != null and bool(tc.get("enabled")) and hud != null and player != null and is_instance_valid(player):
		# Телефон: режим «строить», куда смотрит прицел (клетка последнего касания), нижняя
		# плашка — где она и кнопка ли это «Забрать», середины кнопок сенсорного слоя.
		var plate: Rect2 = hud.call("layout_screen_rect", "hint")
		var aim: Vector2i = player.get("building_cell")
		var buttons: Dictionary = {}
		var centers: Dictionary = tc.get("btn_center")
		for id in centers:
			var at: Vector2 = centers[id]
			buttons[String(id)] = [int(at.x), int(at.y)]
		st["touch"] = {
			"build": bool(tc.get("build_mode")),
			"hidden": bool(tc.get("controls_hidden")),
			"aim": [aim.x, aim.y],
			# Палец на мире (−1 — нет), кадры отпущенного тапа и все пальцы слоя: видно,
			# не остался ли на мире палец, которого уже нет на экране.
			"world_finger": int(tc.get("_world_finger")),
			"ghost": int(tc.get("_world_ghost")),
			"fingers": str(tc.get("_fingers")),
			"plate_rect": [int(plate.position.x), int(plate.position.y), int(plate.size.x), int(plate.size.y)],
			"pickup": plate.has_area() and bool(hud.call("pickup_plate_at", plate.get_center())),
			"buttons": buttons,
		}
	# камера: экран -> мир
	var cam := root.get_camera_2d()
	if cam != null:
		var center := cam.get_screen_center_position()
		st["cam"] = {"pos": [center.x, center.y],
			"zoom": float(cam.get("zoom").x), "view": [root.size.x, root.size.y]}
	# машины рядом
	var near: Array = []
	if world != null and player != null and is_instance_valid(player):
		var pc: Vector2i = world.world_to_cell(player.global_position)
		for cell in world.get("machines"):
			var d: int = absi(cell.x - pc.x) + absi(cell.y - pc.y)
			if d <= 40:
				var m = world.get("machines")[cell]
				var mi: Dictionary = {"cell": [cell.x, cell.y], "kind": String(m.get("kind")), "dir": int(m.get("dir"))}
				if m.has_method("gear"):
					mi["gear"] = int(m.call("gear"))   # прокат: что выдаст по E
				if m.get("on") != null:
					mi["on"] = bool(m.get("on"))       # рычаг
				# Хозяйство (docs/worms.md, docs/workers.md): что постройка говорит о себе и её счёт —
				# нора (червь, рейсы), рабочее место (работник, перенёс за смену), ведёрко, ящик червя.
				if m.has_method("logic_hint"):
					mi["hint"] = String(m.call("logic_hint"))
				for field in ["has_worm", "trips", "worker", "moved", "fish", "state", "gear"]:
					var fv = m.get(field)
					if fv != null and not mi.has(field) and (fv is int or fv is bool or fv is float):
						mi[field] = fv
				if m.has_method("worm_name") and bool(m.get("has_worm")):
					mi["name"] = String(m.call("worm_name"))
				if m.has_method("worker_name") and int(m.get("worker")) > 0:
					mi["name"] = String(m.call("worker_name"))
				# Прилавок: продавец за ним (docs/workers.md § 8) и сколько покупателей в очереди.
				var seller = m.get("seller")
				if seller != null and is_instance_valid(seller):
					mi["queue"] = (m.get("queue") as Array).size()
					if int(seller.get("worker")) > 0:
						mi["seller"] = {"name": String(seller.call("worker_name")), "state": int(seller.get("state")),
								"sold": int(seller.get("moved")), "text": String(seller.call("state_text"))}
				if m.get("slots") is Array:
					var held: Dictionary = {}
					for ms in m.get("slots"):
						if ms != null and not ms.is_empty():
							var item_name: String = String(root.get_node("DB").call("item_name", ms.id))
							held[item_name] = int(held.get(item_name, 0)) + int(ms.count)
					mi["items"] = held
				near.append(mi)
		st["machines"] = near
	if game != null:
		st["game"] = {"time": float(game.get("game_time")), "state": int(game.get("state")),
			"day": int(game.get("day_number"))}
		var v = game.voyage
		if v != null:
			var cargo: Array = []
			for id in v.cargo_need:
				cargo.append({"item": id, "name": _item_name(id), "need": v.cargo_need[id],
					"have": v.cargo_have.get(id, 0)})
			st["voyage"] = {"biome": v.biome, "target": v.target_biome(), "flights": v.flights,
				"board": [v.board_cell.x, v.board_cell.y], "rocket": [v.rocket_cell.x, v.rocket_cell.y],
				"cargo": cargo, "ready": v.cargo_ready, "fuel": v.fuel, "countdown": v.countdown}
			# Котолёт целиком (съёмка «полёта»): сборка, крепость, ядро и дуги, заправка, отряд.
			st["voyage"].merge({"build": v.rocket_build, "fort": v.fort, "fort_level": v.fort_level,
				"fort_name": v.level_name(v.fort_level), "fueling": v.fueling, "fuel_paused": v.fuel_paused,
				"rocket_hp": v.rocket_hp, "arcs": [v.arcs_have, v.arcs_need], "core_near": v.core_near,
				"raiders": v.raiders_near, "flight": v.flight, "aboard": [v.aboard_n, v.alive_n],
				"core_arcs": int(game.get("core_arcs")),
				# Где Радужное ядро: клетка в мире (нет — [-1, -1]) и сколько ядер у героя в рюкзаке.
				"core": [int(game.get("core_cell").x), int(game.get("core_cell").y)],
				"core_in_bag": player.inv.count_of(IDs.I.RAINBOW_CORE) if player != null else 0})
	st["notes"] = _notes.duplicate()
	# Сосед по миру (табличка KeeperPost): где стоит, чем занят, чего ждёт от игроков.
	var post = world.call("keeper_post") if world != null else null
	if post != null and is_instance_valid(post):
		st["keeper"] = {"cell": [post.cell.x, post.cell.y], "name": String(post.call("keeper_name")),
				"now": String(post.call("now_line")), "asks": String(post.call("asks_text")),
				"hint": String(post.call("logic_hint"))}
	if _board_wanted and player != null and is_instance_valid(player):
		st["board"] = _board_status()
		st["world"] = _world_status()
	_write_json("status.json", st)
	return st


## Пульт станции «Первого рейса» (docs/llm-agent.md): номер кнопки — нажать её, как пальцем
## (сигнал pressed самой кнопки, тот же путь, что и у клика); "close" — «Вернуться в мир».
func _desk_press(what) -> void:
	var m = game.get("mission") if game != null else null
	if m == null or not is_instance_valid(m) or m.get("desk") == null:
		return
	var desk = m.get("desk")
	if not is_instance_valid(desk) or not desk.visible:
		return
	if what is String:
		if what == "close":
			m.close_station()
		return
	var i: int = int(what)
	if i >= 0 and i < desk.choices.get_child_count():
		(desk.choices.get_child(i) as Button).pressed.emit()


## Глава кампании: этап, задачи, подсказка, станции «Первого рейса» и открытый пульт —
## заголовок, текст, показания и подписи кнопок. По этому агент играет главу, как ребёнок:
## читает карточку, идёт к метке, жмёт E, читает пульт и выбирает кнопку.
func _mission_status() -> Dictionary:
	var m = game.get("mission") if game != null else null
	if m == null or not is_instance_valid(m):
		return {}
	var out: Dictionary = {"id": str(m.id), "chapter": int(m.chapter), "title": str(m.title),
		"stage": int(m.stage), "stage_title": str(m.stage_title), "hint": Tr.shown(str(m.hint)),
		"result": int(m.result), "result_title": Tr.shown(str(m.result_title)), "result_text": Tr.shown(str(m.result_text))}
	var goals: Array = []
	for g in m.goals:
		var at = g.get("at", Vector2.INF)
		goals.append({"text": str(g.get("text", "")), "have": int(g.get("have", 0)), "need": int(g.get("need", 1)),
			"at": _cell_of(at) if at is Vector2 and at != Vector2.INF else null})
	out["goals"] = goals
	if m.get("stations") is Dictionary:
		var stations: Array = []
		for key in m.stations:
			var p: Vector2 = m.pos(key)
			stations.append({"key": str(key), "label": str(m.stations[key].label), "kind": str(m.stations[key].kind),
				"cell": _cell_of(p) if p != Vector2.INF else null,
				"open": bool(m.available(key)), "done": bool(m.found.has(key))})
		out["stations"] = stations
		out["opened"] = str(m.opened)
		# Сани (глава 3) и трое спасённых (глава 5): где они сейчас и держит ли их тормоз.
		var runners: Array = []
		if m.get("runners") is Array:
			for p in m.runners:
				runners.append(_cell_of(Vector2(p)))
		out["runners"] = runners
		out["brake"] = bool(m.get("brake"))
		out["cargo"] = str(m.get("cargo"))
		var desk = m.get("desk")
		if desk != null and is_instance_valid(desk) and desk.visible:
			var options: Array = []
			if desk.choices.visible:
				for b in desk.choices.get_children():
					options.append(str((b as Button).text))
			out["desk"] = {"heading": str(desk.heading.text), "body": str(desk.body.text),
				"status": str(desk.status.text), "options": options}
	return out


func _panel_status() -> Dictionary:
	var panel = ui.get("panel")
	var rows: Array = []
	if panel != null and panel.visible:
		panel._count_inventory()
		var recipes: Array = panel.listed()
		var first := mini(panel.scroll, panel._max_scroll())
		for i in range(first, mini(first + panel.recipe_rows(), recipes.size())):
			var rec: Dictionary = recipes[i]
			var center: Vector2 = panel.get_global_transform_with_canvas() * panel._recipe_row_rect(i - first).get_center()
			rows.append({"item": rec.out, "name": _item_name(rec.out), "status": panel._recipe_code(rec),
				"click": [center.x, center.y]})
	var out: Dictionary = {"open": panel != null and panel.visible, "recipes": rows,
		"scroll": panel.scroll, "max_scroll": panel._max_scroll() if panel.visible else 0}
	# Разделы рецептов над списком: какой выбран и куда кликнуть.
	var cats: Array = []
	if panel != null and panel.visible:
		var shown: Array = panel.cat_list()
		# name_of, а не таблица NAMES: у каталога мастерской есть раздел «Сырьё» сверх неё.
		var cats_db: GDScript = load("res://scripts/core/craft_cats.gd")
		for k in shown.size():
			var cc: Vector2 = panel.get_global_transform_with_canvas() * panel._cat_rect(k).get_center()
			cats.append({"cat": int(shown[k]), "name": String(cats_db.name_of(int(shown[k]))),
				"on": int(shown[k]) == int(panel.cat), "click": [cc.x, cc.y]})
	out["cats"] = cats
	# Другие окна, что забирают ввод: склад (доска) и телескоп.
	out["storage"] = ui.get("storage") != null and ui.get("storage").visible
	if out["storage"]:
		# Окно склада: экранный центр большой кнопки «Построить котолёт» (для click).
		var sp = ui.get("storage")
		var sc: Vector2 = sp.get_global_transform_with_canvas() * sp.build_rect().get_center()
		out["storage_build"] = [sc.x, sc.y]
	var np = ui.get("neuron")
	if np != null and np.visible and np.neuron != null and is_instance_valid(np.neuron):
		# Окно нейрона: что видно и экранные центры кнопок (click или setup.neuron_press).
		var nx: Transform2D = np.get_global_transform_with_canvas()
		var nb: Dictionary = {}
		var rects: Dictionary = np.buttons()
		for k in rects:
			var nc: Vector2 = nx * (rects[k] as Rect2).get_center()
			nb[k] = [nc.x, nc.y]
		var nr = np.neuron
		out["neuron"] = {"cell": [nr.cell.x, nr.cell.y], "firing": nr.firing, "weights": Array(nr.weights),
			"threshold": nr.threshold, "sum": nr.total(), "lessons": nr.lessons, "mistakes": nr.mistakes,
			"note": np.note, "buttons": nb}
	var cwp = ui.get("clockwork")
	if cwp != null and cwp.visible and cwp.console != null and is_instance_valid(cwp.console):
		# Окно пульта заводного котика: что на ленте и экранные центры кнопок (click или
		# setup.clockwork_press): close, slot:0…15, cmd:1 (шаг), cmd:2 (кругом), cmd:3 (жди),
		# cmd:4 (вверх), cmd:5 (вниз), cmd:6 (возьми), cmd:7 (положи), блоки cmd:8 (повтори — встаёт
		# с «конец», курсор между ними), cmd:9 (пока), cmd:10 (если), cmd:11 (иначе), дела cmd:13
		# (покрась), cmd:14 (поставь), cmd:15 (копай), cmd:16 (пни), erase, clear,
		# run, stop, home, slow. slot:N ставит курсор за клеткой N; он уже там, а в клетке
		# «повтори» — число кругов на единицу больше.
		var cw_x: Transform2D = cwp.get_global_transform_with_canvas()
		var cw_buttons: Dictionary = {}
		var cw_rects: Dictionary = cwp.buttons()
		for cw_name in cw_rects:
			var cw_center: Vector2 = cw_x * (cw_rects[cw_name] as Rect2).get_center()
			cw_buttons[cw_name] = [cw_center.x, cw_center.y]
		# cards — перфокарты: открыт ли список (кнопка cards), какая вкладка (cards:mine,
		# cards:world), названия карт списка (card:0 …), какая выбрана и строка о ней; кнопки
		# списка — cards:save, cards:paste, cards:load, cards:share, cards:code, cards:del.
		var cw_titles: Array = cwp.card_titles()
		out["clockwork"] = {"cell": [cwp.console.cell.x, cwp.console.cell.y],
			"tape": String(cwp.console.tape_text()), "note": String(cwp.note), "buttons": cw_buttons,
			"want": String(cwp.want_label()), "picking": bool(cwp.picking),
			"cards": {"open": bool(cwp.carding), "world": bool(cwp.cards_world), "list": cw_titles,
				"sel": int(cwp.card_sel), "info": String(cwp.card_info()), "code": String(cwp.last_code)}}
	# Все нейроны мира: горит ли, какие входы горят, веса и порог (съёмка, проверки).
	var neurons: Array = []
	for m in world.get("machines").values():
		if is_instance_valid(m) and m.has_method("teach"):
			var lit: Array = []
			for side in 4:
				if m.input_lit(side):
					lit.append(side)
			neurons.append({"cell": [m.cell.x, m.cell.y], "dir": int(m.dir), "firing": m.firing, "lit": lit,
				"weights": Array(m.weights), "threshold": m.threshold, "lessons": m.lessons, "mistakes": m.mistakes})
	out["neurons"] = neurons
	# Логика у входа и выхода: рычаги, кнопки, плитки, датчики — «on»; лампы — горят ли.
	var logic: Dictionary = {}
	for m in world.get("machines").values():
		if not is_instance_valid(m):
			continue
		if m.has_method("set_on") and m.get("on") != null:
			logic["%d,%d" % [m.cell.x, m.cell.y]] = bool(m.get("on"))
		elif m.get("lit_color") != null:
			logic["%d,%d" % [m.cell.x, m.cell.y]] = int(m.get("lit_color")) != 0
	out["levers"] = logic
	out["telescope"] = ui.get("telescope") != null and ui.get("telescope").visible
	if panel != null and panel.visible:
		# Ячейки рюкзака и кнопки сундука — экранные центры для click (Shift+ЛКМ — стопку в сундук).
		var xf: Transform2D = panel.get_global_transform_with_canvas()
		var inv = player.get("inv")
		var slots: Array = []
		for i in inv.slots.size():
			var it = inv.slots[i]
			if it == null or it.is_empty():
				continue
			var r: Rect2 = panel._inv_slot_rect(i)
			if r.size.x <= 0.0:
				continue
			var cc: Vector2 = xf * r.get_center()
			slots.append({"slot": i, "item": int(it.id), "n": int(it.count), "click": [cc.x, cc.y]})
		out["inv"] = slots
		out["chest_open"] = panel.chest != null
		if panel.chest != null:
			var pa: Vector2 = xf * panel._put_all_rect().get_center()
			var ta: Vector2 = xf * panel._take_all_rect().get_center()
			out["put_all"] = [pa.x, pa.y]
			out["take_all"] = [ta.x, ta.y]
			# Ящик червя: ряд «что носить» — вид груза, выбран ли, под замком ли и куда нажать.
			if panel.chest.has_method("asked"):
				var asks: Array = []
				var cargo: Array = load("res://scripts/world/worm_pets.gd").CARGO
				for k in cargo.size():
					var ac: Vector2 = xf * panel._ask_rect(k).get_center()
					asks.append({"k": k, "item": int(cargo[k][0]), "name": _item_name(int(cargo[k][0])),
						"on": bool(panel.chest.asked(k)), "locked": int(panel.chest.gear_missing_for(k)) > 0,
						"keep": int(panel.chest.keep_of(k)), "focus": int(panel.ask_focus()) == k,
						"click": [ac.x, ac.y]})
				out["asks"] = asks
				out["feedback"] = str(panel.last_feedback)
	return out


func _training_status() -> Dictionary:
	var fish: int = _profile_db.read_fish(_skills_db.profile_path)
	var menu = ui.pause
	var open: bool = menu != null and menu.visible and menu.skills_box.visible
	var options: Array = []
	for s in _skills_db.LIST:
		var lv: int = _skills_db.level(player.skills, s.id)
		var price: int = _skills_db.next_price(player.skills, s.id)
		var option := {"id": s.id, "name": s.name, "level": lv, "price": price,
			"affordable": price > 0 and fish >= price, "next": _skills_db.effect_text(s.id, lv + 1) if price else "",
			"need_worm_trips": _skills_db.next_need(player.skills, s.id)}
		if open:
			for row in menu.skill_rows:
				if row.id == s.id:
					var btn: Button = row.buy
					var xy := btn.get_global_transform_with_canvas() * (btn.size * 0.5)
					option["click"] = [xy.x, xy.y]
					break
		options.append(option)
	return {"fish": fish, "open": open, "skills": options}


func _rest_status() -> Dictionary:
	var shelters: Array = []
	for h in world.village_houses:
		if is_instance_valid(h):
			var door: Vector2 = h.door_pos()
			shelters.append({"at": [door.x,door.y], "cell": _cell_of(door), "owner": h.owner_index()})
	var room := {}
	if player.house != null and player.house.interior != null:
		var inside = player.house.interior
		var door: Vector2 = inside.door_spawn()
		room = {"door":[door.x,door.y],"ladder_x":inside.ladder_x(), "bed":[]}
		for item in inside.items:
			if item.kind == "bed":
				var pos: Vector2 = inside.item_pos(item)
				room.bed = [pos.x,pos.y]
				break
	return {"enabled":game.fatigue_on(), "fatigue":player.fatigue, "tired_at":_balance.FATIGUE_TIRED,
		"exhausted_at":_balance.FATIGUE_EXHAUSTED,"minimum":_balance.SLEEP_MIN,
		"sleeping":player.sleeping,"on_bed":player.sleep_bed,"max_hp":player.max_hp(),"houses":shelters,"room":room}


func _shaft_status() -> Array:
	var tiles: Array = []
	var db := root.get_node("DB")
	for y in range(_shaft_rect.position.y, _shaft_rect.end.y):
		for x in range(_shaft_rect.position.x, _shaft_rect.end.x):
			var c := Vector2i(x, y)
			if not world.in_bounds(x, y):
				continue
			var at: Vector2 = world.cell_to_world(c)
			var tid: int = world.get_tile_v(c)
			var near: bool = at.distance_to(player.global_position) <= player.REACH
			tiles.append({"cell": [x,y], "solid": world.is_solid_cell(c), "air": tid == ids.T.AIR,
				"panel": tid == ids.T.ROOM_PANEL, "hard": db.tile_hard(tid), "diggable": player.can_dig(c),
				"occupied": world.machines.has(c), "reachable": near and player.dig_target(at) == c,
				"placeable": near and player.place_denial(c) == ""})
	return tiles


func _route() -> Dictionary:
	var cells: Array = []
	var grid: AStarGrid2D = world.astar
	var src: Vector2i = world.world_to_cell(player.global_position)
	if grid != null and grid.is_in_boundsv(src) and grid.is_in_boundsv(_route_target):
		for c in grid.get_id_path(src, _route_target):
			cells.append([c.x, c.y])
	return {"target": [_route_target.x, _route_target.y], "cells": cells}


func _cell_of(p: Vector2) -> Array:
	if world == null or p == Vector2.INF:
		return []
	var c: Vector2i = world.world_to_cell(p)
	return [c.x, c.y]


## Безопасное чтение свойства: если это метод (Callable) — отдаём значение по умолчанию.
func _raw(o: Object, name: String):
	if o == null:
		return null
	var v = o.get(name)
	if v is Callable:
		return null
	return v


func _flag(o: Object, name: String) -> bool:
	var v = _raw(o, name)
	return v if v is bool else false


func _num(o: Object, name: String) -> float:
	var v = _raw(o, name)
	return float(v) if (v is int or v is float) else 0.0


func _v2(o: Object, name: String) -> Array:
	var v = _raw(o, name)
	if v is Vector2:
		return [v.x, v.y]
	return [0.0, 0.0]


func _probe_key(o: Object, code: int) -> bool:
	if o == null or not o.has_method("_key"):
		return false
	return bool(o.call("_key", code))


## Название предмета по id (для читаемого состояния).
func _item_name(id: int) -> String:
	var db = root.get_node_or_null("DB")
	if db != null and db.has_method("item_name"):
		return str(db.call("item_name", id))
	return str(id)


## Трафик и здоровье связи (замер съёмки): байт отправлено по типам сообщений с начала
## сессии, время, а у хоста — по каждому прокси: пакетов ввода, отброшенных позиций,
## поправок владельцу.
func _net_stats() -> Dictionary:
	var net: Node = root.get_node("Net")
	if not net.is_online():
		return {}
	var names: Dictionary = {}
	var msg_enum: Dictionary = load("res://scripts/net/net_codec.gd").Msg
	for k in msg_enum.keys():
		names[int(msg_enum[k])] = String(k)
	var sent: Dictionary = {}
	for m in net.sent_bytes:
		sent[String(names.get(int(m), str(m)))] = int(net.sent_bytes[m])
	var out: Dictionary = {"ms": Time.get_ticks_msec(), "frame": Engine.get_process_frames(), "sent": sent}
	var np = current_scene.get("net_players") if current_scene != null else null
	if np != null and np.get("_st") is Dictionary:
		var peers: Dictionary = {}
		for id in np._st:
			var st: Dictionary = np._st[id]
			peers[str(id)] = {"rx": int(st.get("rx", 0)), "rej": int(st.get("rej", 0)), "corr": int(st.get("corr_n", 0))}
		out["peers"] = peers
	return out


## Тайлы вокруг котика и ближайшие деревья — как миникарта.
func _tiles_around() -> Dictionary:
	var out: Dictionary = {}
	if world == null or player == null or not is_instance_valid(player):
		return out
	var c: Vector2i = world.world_to_cell(player.global_position)
	var sites: Array = []
	for dx in range(-4, 5):
		for dy in range(-2, 3):
			var site := c + Vector2i(dx, dy)
			if world.get_tile_v(site) == ids.T.AIR and world.is_solid_cell(site + Vector2i.DOWN) and player.place_denial(site) == "":
				sites.append([site.x, site.y])
	out["build_sites"] = sites
	for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var cc: Vector2i = c + d
		out["%d,%d" % [cc.x, cc.y]] = int(world.get_tile_v(cc))
	var pl: Array = []
	var plants = _raw(world, "plants")
	if plants is Array:
		for p in plants:
			if p == null or not is_instance_valid(p):
				continue
			var alive = _raw(p, "alive")
			if alive is bool and not alive:
				continue
			var pc = world.world_to_cell((p as Node2D).global_position)
			var dist: int = absi(pc.x - c.x) + absi(pc.y - c.y)
			if dist <= 90:
				var rect = Rect2()
				if p.has_method("hit_rect"):
					rect = p.call("hit_rect")
				pl.append({"cell": [pc.x, pc.y], "kind": str(_raw(p, "kind")), "d": dist,
					"pos": [(p as Node2D).global_position.x, (p as Node2D).global_position.y],
					"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
					"alive": str(_raw(p, "alive")), "choppable": p.grown() and not p.no_chop})
	pl.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	out["plants"] = pl.slice(0, 14)
	out["logs"] = _logs_around(c)
	out["ores"] = _ores_around(c)
	return out


## Рудные тайлы вокруг: COPPER_ORE=8, IRON_ORE=9, CRYSTAL_ORE=10, COAL_ORE=11 — и серная жила.
func _ores_around(c: Vector2i) -> Array:
	var out: Array = []
	if world == null:
		return out
	for dx in range(-30, 31):
		for dy in range(-18, 19):
			var cc := Vector2i(c.x + dx, c.y + dy)
			var t: int = int(world.get_tile_v(cc))
			if (t >= 8 and t <= 11) or t == IDs.T.SULFUR_ORE:
				out.append({"cell": [cc.x, cc.y], "tile": t, "d": absi(dx) + absi(dy)})
	out.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	var closest := out.slice(0, 12)
	var db := root.get_node("DB")
	for ore in closest:
		ore["item"] = db.tile_drop(ore.tile)
		ore["name"] = _item_name(ore.item)
	return closest


## Тайлы-брёвна (T.LOG=6) и стволы (T.TREE=35): откуда берётся древесина.
func _logs_around(c: Vector2i) -> Array:
	var out: Array = []
	if world == null:
		return out
	for dx in range(-26, 27):
		for dy in range(-14, 15):
			var cc := Vector2i(c.x + dx, c.y + dy)
			var t: int = int(world.get_tile_v(cc))
			if t == 6 or t == 35:
				out.append({"cell": [cc.x, cc.y], "tile": t, "d": absi(dx) + absi(dy)})
	out.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	return out.slice(0, 10)


## Идёт постановочный набег (setup worm_raid).
var _raid_staged: bool = false
## Что игра сказала герою (Game.notification): последние NOTES_KEEP строк — [кадр, текст].
## Съёмке — слова игры для подписи, пробе — «сказано ли, почему котик не остался».
const NOTES_KEEP: int = 12
var _notes: Array = []
## Доска хозяйства в статусе (setup.journal): считать её каждую запись статуса незачем.
var _board_wanted: bool = false


func _on_game_note(text: String, _color: Color = Color.WHITE) -> void:
	_notes.append([Engine.get_process_frames(), text])
	if _notes.size() > NOTES_KEEP:
		_notes = _notes.slice(_notes.size() - NOTES_KEEP)


## Страница «Мир» журнала своего героя: карточка мира строками (название, смена, сосед и чем
## он занят, кто сейчас в мире, чего соседу не хватает) и хроника — записи строками, новые первыми.
func _world_status() -> Dictionary:
	var jp = ui.get("journal") if ui != null else null
	if jp == null:
		return {}
	var card: Array = []
	for row in jp.call("world_card"):
		card.append(String(row[0]))
	var keeper: Dictionary = (load("res://scripts/world/world_pack.gd") as GDScript).call("keeper")
	var chronicle: GDScript = load("res://scripts/world/chronicle.gd")
	return {"card": card, "log": Array(chronicle.call("lines", String(keeper.get("name", ""))))}


## Доска хозяйства своего героя (FarmBoard): сколько строк с «?» и строки разделов словами.
func _board_status() -> Dictionary:
	var fb: GDScript = load("res://scripts/world/farm_board.gd")
	var board: Dictionary = fb.call("build", player)
	var lines: Array = []
	for section in board.get("sections", []):
		for row in section.get("rows", []):
			if bool(row.get("hint", false)):
				continue
			lines.append({"section": String(section.get("title", "")), "name": String(row.get("name", "")),
					"text": String(row.get("text", "")), "mark": int(row.get("mark", 0)),
					"num": String(row.get("num", ""))})
	var summary: Array = []
	for pair in board.get("summary", []):
		summary.append(String(pair[0]))
	return {"empty": bool(board.get("empty", true)), "asks": int(board.get("asks", 0)),
			"stars": int(board.get("stars", 0)), "summary": summary, "rows": lines}


## Связь харнесса — терпеливая. Загрузка мира держит кадр секунды, а на занятой машине —
## дольше обычного таймаута связи (8 с): хост и клиент на одном компьютере теряли друг друга
## на входе в мир («хост завершил игру»). Таймаут задаётся каждому соединению заново.
const NET_PATIENCE_MS: Vector2i = Vector2i(30000, 90000)
## Сколько хост ждёт клиента в лобби, а клиент — старта игры. Второй процесс на занятой
## машине запускается дольше двух минут: при 120 с хост выходил, не дождавшись.
const LOBBY_WAIT_MS: int = 600000
var _patient_n: int = 0


func _patient_net() -> void:
	if _role == "single":
		return
	var mp: MultiplayerAPI = get_multiplayer()
	var enet: ENetMultiplayerPeer = mp.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or enet.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	for id in mp.get_peers():
		var pp: ENetPacketPeer = enet.get_peer(int(id))
		if pp != null:
			pp.set_timeout(32, NET_PATIENCE_MS.x, NET_PATIENCE_MS.y)


func _on_phys() -> void:
	_patient_n += 1
	if _patient_n % 30 == 0:
		_patient_net()
	_phys_n += 1
	# Постановочный набег: в «мирном» режиме съёмки (peace) игра мобов не считает, поэтому
	# шаги набега ведёт харнесс — по тем же правилам WormRaids.
	if _raid_staged and game != null and bool(game.scenario_mode) and not bool(game.mobs_in_scenario):
		var staged = game.call("raids")
		staged.call("tick", 1.0 / float(Engine.physics_ticks_per_second))
		if (staged.get("plan") as Array).is_empty():
			_raid_staged = false
	if _freeze_time and game != null:
		if not _lapse.is_empty():
			_lapse["t"] = float(_lapse["t"]) + 1.0 / float(Engine.physics_ticks_per_second)
			var lk: float = clampf(float(_lapse["t"]) / float(_lapse["sec"]), 0.0, 1.0)
			_freeze_at = fposmod(float(_lapse["from"]) + float(_lapse["d"]) * lk, 1.0)
			if lk >= 1.0:
				_lapse = {}
		game.time_of_day = _freeze_at
	if not _springs.is_empty() and root.get_node("Net").is_authority():
		_tick_springs(1.0 / float(Engine.physics_ticks_per_second))
	if game != null and root.get_node("Net").is_authority():
		for h in game.players:
			if not is_instance_valid(h):
				continue
			if _sleepy.has(String(h.nick)):
				h.fatigue = maxf(float(h.fatigue), SLEEPY)
			elif _rested:
				h.fatigue = 0.0
	_tick_cam()
	if player != null and is_instance_valid(player) and _batch_active:
		_track_dig()
	if player != null and is_instance_valid(player):
		_phys_vel = _v2(player, "vel")
		_phys_walk = _num(player, "walk_anim")
		if (_watch or _guarding) and _phys_n % 3 == 0:
			_keep_watch()
		if _watch and not _requested_input.is_empty():
			player.set("test_input", _safe_input(_requested_input))
		if _touch_mode and _requested_input.is_empty():
			_touch_cursor()


# --- Копка (#421): что копается, сколько держать ЛКМ и почему не копается.
var _dig_max: float = 0.0
var _dig_broken: Array = []
var _dig_used: bool = false
var _dig_watch_cell := Vector2i(-1, -1)
var _dig_watch_tile: int = -1
var _dig_last: Dictionary = {}


func _lmb_held() -> bool:
	var ti = player.get("test_input")
	if not (ti is Dictionary):
		return false
	var b = ti.get("mouse_buttons", {})
	return b is Dictionary and bool(b.get(MOUSE_BUTTON_LEFT, false))


func _track_dig() -> void:
	_dig_max = maxf(_dig_max, float(player.mining_progress))
	if _dig_watch_cell.x >= 0 and int(world.get_tile_v(_dig_watch_cell)) == 0 and _dig_watch_tile != 0:
		_dig_broken.append([_dig_watch_cell.x, _dig_watch_cell.y])
		_dig_watch_cell = Vector2i(-1, -1)
	if not _lmb_held():
		return
	_dig_used = true
	_dig_last = _dig_status()
	var ti: Dictionary = player.get("test_input")
	var c: Vector2i = player.dig_target(ti.get("mouse", Vector2.ZERO))
	if c.x >= 0 and c != _dig_watch_cell:
		_dig_watch_cell = c
		_dig_watch_tile = int(world.get_tile_v(c))


## Копка под курсором: цель (первая твёрдая по лучу), тайл, сколько секунд держать ЛКМ
## с учётом усталости, навыков и кирки-когтя, прогресс и почему копка не идёт ("" — идёт или ЛКМ нет).
func _dig_status() -> Dictionary:
	var ti = player.get("test_input")
	var mouse: Vector2 = ti.get("mouse", Vector2.ZERO) if ti is Dictionary else Vector2.ZERO
	var lmb: bool = _lmb_held()
	if not lmb:
		return {"lmb": false, "progress": snappedf(float(player.mining_progress), 0.01)}
	var aim: Vector2i = world.world_to_cell(mouse)
	var target: Vector2i = player.dig_target(mouse)
	var cell: Vector2i = target if target.x >= 0 else aim
	var tid: int = int(world.get_tile_v(cell))
	var db: Node = root.get_node("DB")
	var hard: float = float(db.tile_hard(tid))
	var k: float = maxf(0.01, float(player.dig_k()))   # усталость, навык и кирка-коготь
	var why: String = ""
	if lmb:
		if _footing_note == "keep_floor":
			why = "watch: под этой клеткой обрыв — пол под котом не копается (снимите watch или копайте рядом)"
		elif ui.blocking():
			why = "открыто окно — мир не копается"
		elif player.house != null:
			why = "котик в домике"
		elif target.x < 0:
			if tid == 0:
				why = "под курсором воздух"
			elif world.is_protected(aim):
				why = "клетка защищена (фундамент Мурграда)"
			elif hard > 100.0:
				why = "клетку не копают (%s)" % db.tile_name(tid)
			elif world.cell_to_world(aim).distance_to(player.global_position) > player.REACH:
				why = "далеко: до клетки больше %.0f px" % player.REACH
			else:
				why = "по пути луча другая твёрдая клетка"
		elif target != aim:
			why = "копается не клетка под курсором, а первая на луче %s" % str([target.x, target.y])
	return {"lmb": lmb, "aim": [aim.x, aim.y], "target": [target.x, target.y] if target.x >= 0 else null,
		"tile": db.tile_name(tid) if tid != 0 else "",
		"seconds": snappedf(maxf(0.15, hard) / k, 0.01) if tid != 0 and hard <= 100.0 else null,
		"progress": snappedf(float(player.mining_progress), 0.01), "why": why}


func _notice(event: String) -> void:
	_guard_events.append({"event": event, "frame": Engine.get_process_frames(), "cell": _cell_of(player.global_position)})
	if _guard_events.size() > 24:
		_guard_events.pop_front()


func _keep_watch() -> void:
	var phase := "%s/%s" % [game.raid_number, game.raid_phase]
	if phase != _raid_notice:
		_raid_notice = phase
		if game.raid_phase in [1, 2]:
			_notice("raid_warning" if game.raid_phase == 1 else "raid_contact")
	var danger: Array = []
	if _watch and not player.dead and not player.sleeping and player.house == null and not ui.blocking():
		danger = _threats()
	if danger.is_empty() or danger[0].d >= 130.0:
		if _guarding:
			if _batch_active:
				_apply_input(_cur_keys, _cur_mouse, _cur_buttons, _cur_screen)
			else:
				_apply_input({}, Vector2.ZERO, {})
		_guarding = false
		_last_guard = ""
		return
	var foe: Dictionary = danger[0]
	var at := Vector2(foe.pos[0], foe.pos[1])
	var keys: Dictionary = _cur_keys.duplicate() if _batch_active else {}
	var buttons := {}
	var decision := "watch_" + str(foe.kind)
	if foe.kind == "giant_cat" or player.hp <= player.max_hp() * 0.35:
		keys.clear()
		keys[KEY_A if at.x >= player.global_position.x else KEY_D] = true
		keys[KEY_W] = true
		keys[KEY_SHIFT] = true
		decision = "retreat"
	elif foe.d < player.REACH:
		buttons[MOUSE_BUTTON_LEFT] = true
		decision = "swipe_" + str(foe.kind)
	if foe.kind == "phantom" and player.emp_cd <= 0.0 and not _neutral_giant_nearby():
		buttons.clear()
		keys[KEY_Q] = true
		decision = "pulse"
	if decision != _last_guard:
		_notice(decision)
		_last_guard = decision
	_guarding = true
	_apply_input(keys, at, buttons)


func _neutral_giant_nearby() -> bool:
	for cat in get_nodes_in_group("giant_cat"):
		if cat.state != cat.St.ANGRY and player.global_position.distance_to(cat.global_position) < 130.0:
			return true
	return false


var _phys_n: int = 0
var _phys_vel: Array = [0.0, 0.0]
var _phys_walk: float = 0.0


## Все Player-подобные узлы сцены: кто реально симулируется.
func _player_list() -> Array:
	var out: Array = []
	for n in game.players:
		if not is_instance_valid(n):
			continue
		var role = _raw(n, "net_role")
		if role is int:
			out.append({
				"name": str(n.name),
				"nick": n.nick, "peer": n.peer_id, "look": n.look,
				"sleeping": n.sleeping, "dead": n.dead,
				"role": role,
				"pos": [n.global_position.x, n.global_position.y],
				"in_tree": n.is_inside_tree(),
				"mine": n == player,
				"proc": n.is_physics_processing(),
			})
	return out


## Кадров в секунду (счётчик process_frame) — покажет, идёт ли игра.
func _fps() -> float:
	var now: int = Time.get_ticks_msec()
	if now - _fps_t0 > 500:
		_measured_fps = _fps_n * 1000.0 / float(now - _fps_t0)
		_fps_t0 = now
		_fps_n = 0.0
	return snappedf(_measured_fps, 0.1)


var _fps_t0: int = 0
var _fps_n: float = 0.0
var _measured_fps: float = 0.0


func _keys_of(o: Object) -> Dictionary:
	var ti = _raw(o, "test_input")
	if ti is Dictionary:
		var k = ti.get("keys", {})
		if k is Dictionary:
			return k
	return {}


func _threats() -> Array:
	var out: Array = []
	if player == null or not is_instance_valid(player):
		return out
	for kind in ["phantom", "ninja", "worm", "giant_cat"]:
		for n in get_nodes_in_group(kind):
			if kind == "giant_cat":
				if n.state != n.St.ANGRY:
					continue
			elif not n.alive or (kind == "phantom" and n.harmless) or (kind == "ninja" and n.state == n.St.FREED) or (kind == "worm" and n.state == n.St.SINK):
				continue
			var pos: Vector2 = n.global_position
			var d := pos.distance_to(player.global_position)
			if d < 480.0:
				out.append({"kind": kind, "d": d, "cell": _cell_of(pos), "pos": [pos.x, pos.y]})
	out.sort_custom(func(a, b): return a.d < b.d)
	return out


# ------------------------------------------------------------------ МАКРОСЫ (съёмка)
# Длинные действия одним полем партии; каждое идёт по кадрам через шов ввода героя —
# как у живого игрока, и у клиента по сети (прокси на хосте). Итог — ack.macro.
#   {"goto": [x, y], "max": 12}          — дойти до столбца x (прыжки и присоски у стен);
#   {"dig": [[x, y], …], "per": 4}       — копать клетки по очереди (дальние — подойти);
#   {"place": [[x, y], …], "item": id}   — поставить предмет id (из хотбара) в клетки;
#   {"shape": [[x, y, тайл], …]}         — шейпером довести клетку до формы;
#   {"use": [x, y], "key": 69, "n": 1}   — навести и нажать клавишу (E — 69, X — 88);
#   {"turn": [x, y], "n": 1}             — ПКМ по постройке n раз (поворот, выбор проката);
#   {"select": id}                       — взять предмет id в руку (клавиша ячейки хотбара);
#   {"hold": {"keys": {...}}, "until": "ground|stop|air|launch|x<566|x>120", "max": 8} — держать до события;
#   {"wait_cabin": "stop|go", "max": 20} — ждать гондолу (в которой едет герой или любую).
##   {"tower": n, "item": id}             — столбом вверх: прыжок и блок под лапы, n раз;
##   {"wait": с}                          — просто подождать (ввод отпущен);
##   {"glide": ±1}                        — шагнуть с края в сторону и спуститься на элитрах;
##   {"board": [x, y]}                    — к опоре: позвать гондолу (E по опоре), дождаться, сесть;
##   {"ride": true, "max": 60}            — ехать до остановки и выйти (E); [x, y] — выйти у этой опоры.
##   {"fight": "worm", "max": 60, "dodge": true, "wait_hit": 0} — бой с червём: ждать, пока приползёт,
##                                          бить ЛКМ в досягаемости, отскочить, когда замахнулся (dodge);
##                                          wait_hit — сначала стоять, пока не укусит (или столько с);
##                                          ok — червь побеждён (уполз); at — где был в последний раз;
##                                          hits — удары, что сняли здоровье (у клиента 0: считает хост);
##                                          bitten — через сколько с укусил при wait_hit (−1 — нет).
##   {"rocket": ±1, "until_row": r, "max": 8, "gap": 0.5} — взлёт на элитрах с фейерверками: ↑ и
##                                          сторона ±1 зажаты, F — раз в gap с, пока ряд героя > until_row;
##   {"face": ±1}                         — повернуться лицом влево (−1) или вправо (1), не сходя с места;
##   {"parry": n, "max": 20}             — расколдовать n ниндзя: курсор на летящую звёздочку и ЛКМ,
##                                          пока она в досягаемости (отбитая расколдовывает бросившего;
##                                          ok — сколько расколдовано, у клиента — сколько отбито).
##   {"tap": {…}, "press": 0, "to": {…}}  — телефон (--touch): палец лёг в точку и поднялся. Точка:
##                                          {"cell": [x, y]} — клетка мира, {"screen": [x, y]} — px холста,
##                                          {"ui": "hint"} — нижняя плашка (она же кнопка «Забрать»),
##                                          {"slot": n} — ячейка хотбара, {"btn": "e"} — кнопка слоя
##                                          (e, jump, run, build, inv, journal, pause, q, v, fw);
##                                          {"stick": [dx, dy]} — джойстик, отклонённый на долю радиуса;
##                                          press — держать палец столько игровых секунд, to — сначала
##                                          увести его в другую точку и держать уже там. В ack.macro[].tap —
##                                          куда пришёлся палец и что под ним было.
const MACROS: Array = ["goto", "dig", "place", "shape", "use", "turn", "select", "hold", "wait_cabin", "tower", "wait",
		"glide", "board", "ride", "fight", "rocket", "face", "parry", "tap"]
var _macro_log: Array = []
var _trace = null
var _macro_abort: bool = false


func _run_macro(a: Dictionary) -> void:
	_macro_abort = false
	var res: Dictionary = {"ok": 0, "fail": []}
	var kind: String = ""
	for mk in MACROS:
		if a.has(mk):
			kind = mk
			break
	res["kind"] = kind
	match kind:
		"goto":
			var g: Array = a["goto"]
			if await _m_goto(Vector2i(int(g[0]), int(g[1])), float(a.get("max", 12.0)), bool(a.get("sprint", true))):
				res["ok"] = 1
			else:
				res["fail"].append([g, "не дошёл"])
		"dig":
			for c in a["dig"]:
				if _macro_abort:
					break
				var why: String = await _m_dig(Vector2i(int(c[0]), int(c[1])), float(a.get("per", 4.0)), bool(a.get("walk", true)))
				if why == "":
					res["ok"] = int(res["ok"]) + 1
				else:
					res["fail"].append([c, why])
		"place":
			var id: int = int(a.get("item", 0))
			for c in a["place"]:
				if _macro_abort:
					break
				var why2: String = await _m_place(Vector2i(int(c[0]), int(c[1])), id, bool(a.get("walk", true)))
				if why2 == "":
					res["ok"] = int(res["ok"]) + 1
				else:
					res["fail"].append([c, why2])
		"shape":
			for c in a["shape"]:
				if _macro_abort:
					break
				var why3: String = await _m_shape(Vector2i(int(c[0]), int(c[1])), int(c[2]), bool(a.get("walk", true)))
				if why3 == "":
					res["ok"] = int(res["ok"]) + 1
				else:
					res["fail"].append([c, why3])
		"use":
			var u: Array = a["use"]
			for k in int(a.get("n", 1)):
				await _m_press(world.cell_to_world(Vector2i(int(u[0]), int(u[1]))), int(a.get("key", KEY_E)), {})
			res["ok"] = 1
		"turn":
			var tt: Array = a["turn"]
			for k in int(a.get("n", 1)):
				await _m_press(world.cell_to_world(Vector2i(int(tt[0]), int(tt[1]))), -1, {MOUSE_BUTTON_RIGHT: true})
			res["ok"] = 1
		"select":
			res["ok"] = 1 if await _m_select(int(a["select"])) else 0
			if int(res["ok"]) == 0:
				res["fail"].append([a["select"], "нет в хотбаре"])
		"hold":
			_trace = [] if bool(a.get("trace", false)) else null
			res["ok"] = 1 if await _m_hold(a.get("hold", {}), String(a.get("until", "")), float(a.get("max", 6.0))) else 0
			if _trace != null:
				res["trace"] = _trace
				_trace = null
		"wait_cabin":
			res["ok"] = 1 if await _m_wait_cabin(String(a["wait_cabin"]), float(a.get("max", 20.0))) else 0
		"tower":
			res["ok"] = await _m_tower(int(a["tower"]), int(a.get("item", 0)))
			if int(res["ok"]) < int(a["tower"]):
				res["fail"].append([a["tower"], "столб не достроен"])
		"glide":
			res["ok"] = 1 if await _m_glide(int(a["glide"]), float(a.get("max", 10.0))) else 0
		"board":
			var bc: Array = a["board"]
			var why_b: String = await _m_board(Vector2i(int(bc[0]), int(bc[1])), float(a.get("max", 60.0)))
			res["ok"] = 1 if why_b == "" else 0
			if why_b != "":
				res["fail"].append([bc, why_b])
		"ride":
			var rt = a["ride"]
			var at: Vector2i = Vector2i(int(rt[0]), int(rt[1])) if rt is Array and rt.size() == 2 else Vector2i(-1, -1)
			var why_r: String = await _m_ride(float(a.get("max", 60.0)), at)
			res["ok"] = 1 if why_r == "" else 0
			if why_r != "":
				res["fail"].append(["ride", why_r])
		"fight":
			var why_f: String = await _m_fight(String(a["fight"]), float(a.get("max", 60.0)), bool(a.get("advance", true)),
					bool(a.get("dodge", true)), float(a.get("wait_hit", 0.0)))
			res["ok"] = 1 if why_f == "" else 0
			if why_f != "":
				res["fail"].append([a["fight"], why_f])
			res["hits"] = _fight_hits
			res["at"] = [_fight_last.x, _fight_last.y]
			if float(a.get("wait_hit", 0.0)) > 0.0:
				res["bitten"] = snappedf(_fight_bitten, 0.01)
			res["hurt"] = _fight_hurt.duplicate()
		"parry":
			res["ok"] = await _m_parry(maxi(1, int(a["parry"])), float(a.get("max", 20.0)))
			if int(res["ok"]) < maxi(1, int(a["parry"])):
				res["fail"].append(["parry", "расколдовано %d" % int(res["ok"])])
		"rocket":
			res["ok"] = 1 if await _m_rocket(int(a["rocket"]), int(a.get("until_row", -1000)), float(a.get("max", 8.0)),
					float(a.get("gap", 0.5))) else 0
			res["at"] = [_hero_cell().x, _hero_cell().y]
		"face":
			var fk: int = KEY_D if int(a["face"]) > 0 else KEY_A
			for k in 2:
				_apply_input({fk: true}, _cur_mouse, {})
				await _frame()
			_apply_input({}, _cur_mouse, {})
			for k in 6:
				await _frame()
			res["ok"] = 1
		"wait":
			var tw: float = 0.0
			_apply_input({}, _cur_mouse, {})
			while tw < float(a["wait"]) and not _macro_abort:
				tw += await _frame()
			res["ok"] = 1
		"tap":
			var tap: Dictionary = await _m_tap(a["tap"], float(a.get("press", 0.0)), a.get("to", null), int(a.get("finger", 0)))
			res["tap"] = tap
			res["ok"] = 1 if String(tap.get("fail", "")) == "" else 0
			if int(res["ok"]) == 0:
				res["fail"].append([a["tap"], tap["fail"]])
	_apply_input({}, _cur_mouse, {})
	_macro_log.append(res)
	_remaining = 0.0


# ------------------------------------------------------------------ ТЕЛЕФОН (--touch)

## Сенсорный слой игры (TouchControls) или null.
func _touch_layer() -> Node:
	return get_first_node_in_group("touch_controls")


## Точка касания на холсте по записи макроса «tap». Vector2.INF — такой точки сейчас нет.
func _touch_point(spec: Dictionary) -> Vector2:
	if spec.has("cell"):
		var c: Array = spec["cell"]
		var off: Array = spec.get("offset", [0.0, 0.0])
		return root.get_canvas_transform() * (world.cell_to_world(Vector2i(int(c[0]), int(c[1])))
				+ Vector2(float(off[0]), float(off[1])))
	if spec.has("screen"):
		var s: Array = spec["screen"]
		return Vector2(float(s[0]), float(s[1]))
	if spec.has("ui"):
		var r: Rect2 = hud.call("layout_screen_rect", String(spec["ui"]))
		return r.get_center() if r.has_area() else Vector2.INF
	if spec.has("slot"):
		var slot: Rect2 = hud.call("hotbar_slot_rect", int(spec["slot"]))
		return slot.get_center() if slot.has_area() else Vector2.INF
	var tc: Node = _touch_layer()
	if spec.has("btn") and tc != null:
		var centers: Dictionary = tc.get("btn_center")
		var id: String = String(spec["btn"])
		return centers[id] if centers.has(id) else Vector2.INF
	if spec.has("stick") and tc != null:
		var tilt: Array = spec["stick"]
		return Vector2(tc.get("stick_center")) + Vector2(float(tilt[0]), float(tilt[1])) * float(tc.get("stick_radius"))
	return Vector2.INF


## Настоящее касание экрана: то же событие, что шлёт телефон (панели получают из него клик).
func _finger(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = root.get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)
	_touch_last = pos
	_touch_fingers = maxi(0, _touch_fingers + (1 if pressed else -1))


## Телефон: «курсор» остаётся там, где был последний палец. На Android мыши нет, и
## Viewport.get_mouse_position() отдаёт точку последнего касания: по ней герой считает клетку
## под прицелом, а HUD — о какой постройке плашка «Забрать». На ПК движок спрашивает настоящую
## мышь, поэтому то же место держит шов: только точка мира, без клавиш и кнопок — их, как и
## прицел во время касания, по-прежнему даёт сенсорный слой.
func _touch_cursor() -> void:
	var seam: Dictionary = {}
	var touch: Dictionary = player.get("touch_input")
	if _touch_last != Vector2.INF:
		# Точка на экране — тоже последнее касание: по ней герой решает, не лежит ли палец
		# на плашке HUD. Настоящая мышь ПК тут ни при чём (она может стоять над хотбаром).
		seam["screen_mouse"] = _touch_last
		if _touch_fingers <= 0 and not touch.has("mouse"):
			seam["mouse"] = root.get_canvas_transform().affine_inverse() * _touch_last
	player.set("test_input", seam)


## Тап пальцем (см. MACROS). Итог: где был палец, что под ним лежало — кнопка слоя, плашка
## HUD, плашка-кнопка «Забрать» — и почему не вышло ("fail").
func _m_tap(spec: Dictionary, hold: float, to, finger: int) -> Dictionary:
	var out: Dictionary = {}
	var tc: Node = _touch_layer()
	if tc == null or not bool(tc.get("enabled")):
		out["fail"] = "сенсорный слой выключен: запусти харнесс с --touch"
		return out
	var pos: Vector2 = _touch_point(spec)
	if pos == Vector2.INF:
		out["fail"] = "такой точки на экране сейчас нет"
		return out
	# Шов сценария главнее пальца: на время касания он снят.
	_requested_input = {}
	player.set("test_input", {})
	out["screen"] = [int(pos.x), int(pos.y)]
	out["control"] = String(tc.call("control_at", pos))
	out["on_hud"] = bool(hud.call("covers_screen", pos))
	out["pickup_plate"] = bool(hud.call("pickup_plate_at", pos))
	_finger(finger, pos, true)
	for k in 2:
		await _frame()
	if to is Dictionary:
		# Палец уводят (джойстик, листание) и держат уже там.
		var end: Vector2 = _touch_point(to)
		if end != Vector2.INF:
			var steps: int = 6
			for k in range(1, steps + 1):
				var at: Vector2 = pos.lerp(end, float(k) / float(steps))
				var drag := InputEventScreenDrag.new()
				drag.index = finger
				drag.position = root.get_final_transform() * at
				drag.relative = (end - pos) / float(steps)
				Input.parse_input_event(drag)
				await _frame()
			pos = end
			out["to"] = [int(pos.x), int(pos.y)]
	var t: float = 0.0
	while t < hold and not _macro_abort:
		t += await _frame()
	_finger(finger, pos, false)
	# Отпущенный тап ещё несколько кадров держит кнопку шва (TouchControls.PULSE_FRAMES).
	for k in 8:
		await _frame()
	return out


## Взлёт на фейерверках: ↑ и сторона зажаты, F — короткими нажатиями раз в gap с.
## true — герой поднялся выше ряда until_row.
func _m_rocket(side: int, until_row: int, maxt: float, gap: float) -> bool:
	var t: float = 0.0
	var next_f: float = 0.0
	var sk: int = KEY_D if side > 0 else KEY_A
	while t < maxt and not _macro_abort:
		if player.dead:
			return false
		if _hero_cell().y <= until_row:
			_apply_input({}, _cur_mouse, {})
			return true
		var keys: Dictionary = {KEY_W: true, sk: true}
		if t >= next_f:
			keys[KEY_F] = true
			if t >= next_f + 0.05:
				next_f = t + gap
		_apply_input(keys, _cur_mouse, {})
		t += await _frame()
	_apply_input({}, _cur_mouse, {})
	return _hero_cell().y <= until_row


func _frame() -> float:
	await physics_frame
	return 1.0 / float(Engine.physics_ticks_per_second)


func _hero_cell() -> Vector2i:
	return world.world_to_cell(player.global_position)


## Дойти до столбца клетки target: A/D, бег, прыжок и присоски у стены, спуск в ямы.
func _m_goto(target: Vector2i, maxt: float, sprint: bool) -> bool:
	var t: float = 0.0
	var best: float = INF
	var since_best: float = 0.0
	var tx: float = float(target.x * world.TILE) + float(world.TILE) * 0.5
	while t < maxt and not _macro_abort:
		if player.dead:
			return false
		var pos: Vector2 = player.global_position
		var dx: float = tx - pos.x
		if absf(dx) < 4.0 and player.on_ground:
			_apply_input({}, _cur_mouse, {})
			for i in 3:
				await _frame()
			return true
		var side: int = 1 if dx > 0.0 else -1
		var keys: Dictionary = {(KEY_D if side > 0 else KEY_A): true}
		if sprint and absf(dx) > 40.0:
			keys[KEY_SHIFT] = true
		var foot: Vector2 = pos + Vector2(float(side) * (player.SIZE.x * 0.5 + 3.0), player.SIZE.y * 0.5 - 4.0)
		var wall: bool = player.touching_wall(side) or world.is_solid_at(foot)
		if wall or since_best > 0.6:
			keys[KEY_W] = true   # прыжок, у стены — присоски вверх
		# Тормоз у цели: не проскочить.
		if absf(dx) < 14.0 and absf(float(player.vel.x)) > 90.0:
			keys = {(KEY_A if side > 0 else KEY_D): true}
		_apply_input(keys, _cur_mouse, {})
		t += await _frame()
		if absf(dx) < best - 1.0:
			best = absf(dx)
			since_best = 0.0
		else:
			since_best += 1.0 / float(Engine.physics_ticks_per_second)
		if since_best > 3.0:
			return false
	return false


## Клетка в досягаемости копки/стройки (как Player.REACH, с запасом).
func _in_reach(c: Vector2i, slack: float = 6.0) -> bool:
	return world.cell_to_world(c).distance_to(player.global_position) <= player.REACH - slack


## Встать так, чтобы клетка c была в досягаемости: рядом по столбцу, со стороны героя.
func _approach(c: Vector2i) -> void:
	if _in_reach(c):
		return
	var side: int = 1 if player.global_position.x > world.cell_to_world(c).x else -1
	await _m_goto(Vector2i(c.x + side * 2, c.y), 10.0, true)


func _m_dig(c: Vector2i, per: float, walk: bool) -> String:
	if int(world.get_tile_v(c)) == 0:
		return ""
	if walk:
		await _approach(c)
	if not _in_reach(c, 0.0):
		return "далеко"
	var mouse: Vector2 = world.cell_to_world(c)
	var t: float = 0.0
	while t < per and not _macro_abort:
		if int(world.get_tile_v(c)) == 0:
			_apply_input({}, mouse, {})
			await _frame()
			return ""
		_apply_input({}, mouse, {MOUSE_BUTTON_LEFT: true})
		t += await _frame()
	_apply_input({}, mouse, {})
	await _frame()
	return "" if int(world.get_tile_v(c)) == 0 else String(_dig_status().get("why", "не успел"))


## Слот хотбара с предметом id → клавиша 1…0. false — в хотбаре нет.
## Лежит в рюкзаке — переложить в выбранную ячейку хотбара, как перетащил бы игрок
## (у своего героя хоста и одиночной; клиенту инвентарь меняет хост).
func _m_select(id: int) -> bool:
	var inv = player.get("inv")
	if root.get_node("Net").is_authority():
		var in_bar: bool = false
		for i in inv.hotbar_size:
			if int(inv.slots[i].id) == id:
				in_bar = true
				break
		if not in_bar:
			for j in range(inv.hotbar_size, inv.slots.size()):
				if int(inv.slots[j].id) == id:
					inv.swap(int(inv.selected), j)
					break
	for i in inv.hotbar_size:
		if int(inv.slots[i].id) == id:
			if int(inv.selected) == i:
				return true
			var key: int = KEY_0 if i == 9 else KEY_1 + i
			for k in 3:
				_apply_input({key: true}, _cur_mouse, {})
				await _frame()
			_apply_input({}, _cur_mouse, {})
			for k in 4:
				await _frame()
				if int(inv.selected) == i:
					return true
			return int(inv.selected) == i
	return false


## Есть ли в клетке что-то (тайл или постройка) — поставлено.
func _occupied(c: Vector2i) -> bool:
	return int(world.get_tile_v(c)) != 0 or world.get("machines").has(c)


## Тело героя задевает клетку c (ставить в неё нельзя — «пересекается с героем»).
func _hits_hero(c: Vector2i) -> bool:
	var r: Rect2 = Rect2(Vector2(c * world.TILE), Vector2(world.TILE, world.TILE))
	return r.intersects(Rect2(player.global_position - player.SIZE * 0.5, player.SIZE).grow(1.0))


func _m_place(c: Vector2i, id: int, walk: bool) -> String:
	if id > 0 and not await _m_select(id):
		return "нет в хотбаре"
	if walk:
		await _approach(c)
		if _hits_hero(c):
			# Стоим в клетке или вплотную: шаг назад, от клетки.
			var away: int = 1 if player.global_position.x > world.cell_to_world(c).x else -1
			await _m_goto(Vector2i(c.x + away * 2, c.y), 3.0, false)
	if not _in_reach(c, 0.0):
		return "далеко"
	var gondola: bool = String(root.get_node("DB").item_place(id)).begins_with("gondola:")
	var before: int = (world.get("cableway").cabins as Array).size() if gondola else 0
	var mouse: Vector2 = world.cell_to_world(c)
	# До трёх нажатий: по сети нажатие ловит прокси на хосте, оно может прийти, когда
	# прокси ещё в клетке или далеко.
	for attempt in 3:
		await _hold_input({}, mouse, {MOUSE_BUTTON_RIGHT: true}, 3)
		_apply_input({}, mouse, {})
		for k in 20:
			await _frame()
			if gondola and (world.get("cableway").cabins as Array).size() > before:
				return ""
			if not gondola and _occupied(c):
				return ""
		if _hits_hero(c):
			var away: int = 1 if player.global_position.x > world.cell_to_world(c).x else -1
			await _m_goto(Vector2i(c.x + away * 2, c.y), 3.0, false)
	return "не встало"


func _m_shape(c: Vector2i, want: int, walk: bool) -> String:
	if not await _m_select(int(ids.I.SHAPER)):
		return "нет шейпера"
	if walk:
		await _approach(c)
	var mouse: Vector2 = world.cell_to_world(c)
	for n in 5:
		if int(world.get_tile_v(c)) == want:
			return ""
		await _m_press(mouse, -1, {MOUSE_BUTTON_RIGHT: true})
		for k in 8:
			await _frame()
	return "" if int(world.get_tile_v(c)) == want else "форма не та"


## Навести на точку и нажать: клавишу key (−1 — нет) и/или кнопки мыши, ~0,12 с.
func _m_press(mouse: Vector2, key: int, buttons: Dictionary) -> void:
	var keys: Dictionary = {key: true} if key >= 0 else {}
	_apply_input({}, mouse, {})
	await _frame()
	await _hold_input(keys, mouse, buttons, 4)
	await _hold_input({}, mouse, {}, 4)


## Подержать ввод не меньше ticks физкадров и двух кадров процесса. По сети хост берёт
## клавиши из последнего пакета своего кадра: в съёмке (--fixed-fps, 2–6 физкадров на
## кадр) нажатие короче кадра терялось — столб не рос, опора не вставала.
func _hold_input(keys: Dictionary, mouse: Vector2, buttons: Dictionary, ticks: int) -> void:
	var f0: int = Engine.get_process_frames()
	var k: int = 0
	while (k < ticks or Engine.get_process_frames() - f0 < 2) and k < 600:
		_apply_input(keys, mouse, buttons)
		await _frame()
		k += 1


func _m_hold(h: Dictionary, until: String, maxt: float) -> bool:
	var keys: Dictionary = _to_int_dict(h.get("keys", {}))
	var buttons: Dictionary = _to_int_dict(h.get("buttons", {}))
	var m = h.get("mouse", null)
	var mouse: Vector2 = Vector2(float(m.get("x", 0.0)), float(m.get("y", 0.0))) if m is Dictionary else _cur_mouse
	var t: float = 0.0
	var was_air: bool = false
	while t < maxt and not _macro_abort:
		_apply_input(keys, mouse, buttons)
		t += await _frame()
		if _trace != null and int(_phys_n) % 3 == 0:
			_trace.append([snappedf(player.global_position.x / 16.0, 0.01), snappedf(player.global_position.y / 16.0, 0.01),
				roundi(player.vel.x), roundi(player.vel.y), player.on_ground])
		if not player.on_ground:
			was_air = true
		# «x<566» / «x>120» — держать, пока герой не перейдёт столбец (спуск до станции).
		if until.begins_with("x<") and player.global_position.x / 16.0 < float(until.substr(2)):
			return true
		if until.begins_with("x>") and player.global_position.x / 16.0 > float(until.substr(2)):
			return true
		match until:
			"ground":
				if was_air and player.on_ground:
					return true
			"air":
				if not player.on_ground:
					return true
			"launch":
				# Подбросило вверх (трамплин), а не просто сошёл с уступа.
				if not player.on_ground and float(player.vel.y) < -80.0:
					return true
			"stop":
				if t > 0.3 and absf(float(player.vel.x)) < 5.0 and player.on_ground:
					return true
	return until == ""


## Столбом вверх: прыжок, над своей клеткой — блок под лапы, приземлиться на него. Итог —
## сколько блоков встало. По сети блок ставит прокси: жмём ПКМ, пока лапы над клеткой.
func _m_tower(n: int, id: int) -> int:
	if id > 0 and not await _m_select(id):
		return 0
	var built: int = 0
	for k in n:
		if _macro_abort or player.dead:
			break
		# Дождаться опоры под лапами и встать ровно на середину клетки: краем лап котик
		# стоит и на соседнем уступе — тогда столб уезжал на клетку выше (съёмка курорта).
		var tg: float = 0.0
		while not player.on_ground and tg < 2.0:
			_apply_input({}, _cur_mouse, {})
			tg += await _frame()
		await _center_x(world.world_to_cell(player.global_position).x)
		tg = 0.0
		while not player.on_ground and tg < 2.0:   # с уступа мог соскользнуть вниз
			_apply_input({}, _cur_mouse, {})
			tg += await _frame()
		var foot: float = player.global_position.y + player.SIZE.y * 0.5
		var c: Vector2i = world.world_to_cell(Vector2(player.global_position.x, foot - 4.0))
		var mouse: Vector2 = world.cell_to_world(c)
		var t: float = 0.0
		var placed: bool = false
		while t < 1.6 and not _macro_abort:
			var keys: Dictionary = {KEY_W: true} if t < 0.25 else {}
			var above: bool = player.global_position.y + player.SIZE.y * 0.5 < float(c.y * world.TILE) - 3.0
			# ПКМ держим, пока лапы над клеткой: блок встаёт и по сети (хост видит последний
			# пакет кадра — мигание кнопкой по физкадрам на съёмке терялось).
			var btn: Dictionary = {MOUSE_BUTTON_RIGHT: true} if above else {}
			_apply_input(keys, mouse, btn)
			t += await _frame()
			if _occupied(c):
				placed = true
				break
		_apply_input({}, mouse, {})
		if not placed:
			break
		built += 1
		var tl: float = 0.0
		while not player.on_ground and tl < 1.5:
			tl += await _frame()
	return built


## Встать на середину столбца cx: короткими нажатиями A/D, пока лапы не над одной клеткой.
func _center_x(cx: int) -> void:
	var mid: float = float(cx * world.TILE) + float(world.TILE) * 0.5
	var slack: float = (float(world.TILE) - player.SIZE.x) * 0.5 - 0.5
	for i in 60:
		if _macro_abort:
			return
		var dx: float = mid - player.global_position.x
		if absf(dx) <= slack and absf(float(player.vel.x)) < 20.0:
			break
		var keys: Dictionary = {}
		if absf(dx) > slack:
			keys = {(KEY_D if dx > 0.0 else KEY_A): true}
		_apply_input(keys, _cur_mouse, {})
		await _frame()
		_apply_input({}, _cur_mouse, {})
		await _frame()
		await _frame()
	_apply_input({}, _cur_mouse, {})


## Шаг с края и спуск на элитрах (S — пике, чтобы не улететь далеко). Без элитр — просто шаг.
func _m_glide(side: int, maxt: float) -> bool:
	var dir_key: int = KEY_D if side > 0 else KEY_A
	var t: float = 0.0
	while player.on_ground and t < 3.0 and not _macro_abort:
		_apply_input({dir_key: true}, _cur_mouse, {})
		t += await _frame()
	var opened: bool = false
	t = 0.0
	while not player.on_ground and t < maxt and not _macro_abort:
		var keys: Dictionary = {dir_key: true}
		if not player.gliding and not opened and float(player.vel.y) > 60.0:
			keys[KEY_SPACE] = true   # новое нажатие прыжка в воздухе — крылья
			opened = true
		elif player.gliding:
			keys[KEY_S] = true
		_apply_input(keys, _cur_mouse, {})
		t += await _frame()
		if opened and not player.gliding and not player.on_ground and t > 0.6 and float(player.vel.y) > 200.0:
			opened = false   # не раскрылись — ещё раз
	_apply_input({}, _cur_mouse, {})
	for k in 4:
		await _frame()
	return player.on_ground


## Сверка мира после загрузки: жители, дома, таблички и тайники руин ставит генератор, а
## клетки приходят из файла. В толще породы или в воздухе — значит, генератор и файл
## разошлись (старая карта на новой версии). Списки — что именно не на месте.
func _audit_world() -> Dictionary:
	var out: Dictionary = {"npcs": [], "houses": [], "signs": [], "ruins": [], "terminals": [], "counts": {}}
	var tile: int = int(world.get("TILE"))
	var solid: Callable = func(c: Vector2i) -> bool: return bool(world.call("is_solid_cell", c))
	for cat in world.get("village_npcs"):
		if not is_instance_valid(cat):
			continue
		var at: Vector2 = (cat as Node2D).global_position
		if not solid.call(world.call("world_to_cell", at + Vector2(0.0, 12.0))) or solid.call(world.call("world_to_cell", at + Vector2(0.0, -4.0))):
			(out["npcs"] as Array).append([str(cat.get("npc_name")), _cell_of(at)])
	for h in world.get("village_houses"):
		if not is_instance_valid(h):
			continue
		var fl: Vector2 = h.get("floor_left")
		var left: int = int(round(fl.x / float(tile)))
		var row: int = int(round(fl.y / float(tile)))
		var holes: int = 0
		var buried: int = 0
		for k in 3:
			if not solid.call(Vector2i(left + 1 + k, row)):
				holes += 1
			if solid.call(Vector2i(left + 1 + k, row - 1)):
				buried += 1
		if holes > 0 or buried > 1:
			(out["houses"] as Array).append([left, row, holes, buried])
	var signs: Array = (world.get("village_signs") as Array).duplicate()
	for sg in signs:
		if is_instance_valid(sg):
			var sc: Vector2i = world.call("world_to_cell", (sg as Node2D).global_position)
			if solid.call(sc) or not solid.call(sc + Vector2i(0, 1)):
				(out["signs"] as Array).append([sc.x, sc.y])
	out["ruins_absent"] = []
	for rc in world.get("ruin_caches"):
		var cell: Vector2i = rc["cell"]
		var sign_cell: Vector2i = rc["sign_cell"]
		var chest = (world.get("machines") as Dictionary).get(cell)
		# Руины с такой главой в этом мире нет (мир старше её): табличка спрятана — это не ошибка.
		var sign_node = rc.get("sign")
		if is_instance_valid(sign_node) and not (sign_node as Node2D).visible:
			(out["ruins_absent"] as Array).append(str(rc.get("name", "")))
			continue
		var bad: Array = []
		if solid.call(sign_cell):
			bad.append("табличка в породе")
		if chest == null and solid.call(cell):
			bad.append("место сундука в породе")
		if not bad.is_empty():
			(out["ruins"] as Array).append([str(rc.get("name", "")), cell.x, cell.y, bad])
	for tc in world.get("terminals"):
		if int(world.call("get_tile_v", tc)) != int(ids.T.TERMINAL):
			(out["terminals"] as Array).append([tc.x, tc.y, int(world.call("get_tile_v", tc))])
	# Дорога в спрятанный Мурград: лианы деревни, что не достают до своего низа (сакуру
	# срубили, колодец не пробит), и колодец в пещеру.
	out["way"] = []
	var all_lianas: Array = world.get("lianas")
	for vl in world.get("village_lianas"):
		var index: int = all_lianas.find(vl)
		var reach: int = int(world.call("liana_len", index)) if index >= 0 else 0
		if reach < (vl as Vector3i).z:
			(out["way"] as Array).append([(vl as Vector3i).x, (vl as Vector3i).y, (vl as Vector3i).z, reach])
	var well: Vector3i = world.get("village_well")
	out["well"] = [well.x, well.y, well.z]
	out["counts"] = {"npcs": (world.get("village_npcs") as Array).size(), "houses": (world.get("village_houses") as Array).size(),
			"signs": signs.size(), "ruins": (world.get("ruin_caches") as Array).size(), "terminals": (world.get("terminals") as Array).size(),
			"village_mode": int(world.get("village_mode")), "village_cell": [world.get("village_cell").x, world.get("village_cell").y]}
	return out


## Гондола линии опоры c (пусто — нет).
func _cabin_of(c: Vector2i) -> Dictionary:
	return world.get("cableway").cabin_on_line(c)


## К опоре c: позвать гондолу и сесть.
func _m_board(c: Vector2i, maxt: float) -> String:
	var cw = world.get("cableway")
	await _m_goto(c, 12.0, true)
	var t: float = 0.0
	var called: float = -10.0
	while t < maxt and not _macro_abort:
		if int(player.riding) >= 0:
			return ""
		var cab: Dictionary = _cabin_of(c)
		if cab.is_empty():
			return "на линии нет гондолы"
		var here: bool = cw.cabin_stop(cab) == c and int(cab["st"]) == 0
		if here:
			await _m_goto(c, 3.0, false)
			await _m_press(world.cell_to_world(c), KEY_E, {})
			for k in 10:
				await _frame()
				if int(player.riding) >= 0:
					return ""
			t += 0.5
			continue
		if int(cab["st"]) == 0 and t - called > 3.0:
			await _m_press(world.cell_to_world(c), KEY_E, {})   # позвать
			called = t
		_apply_input({}, world.cell_to_world(c), {})
		t += await _frame()
	return "не сел"


## Ехать до остановки и выйти: E, пока не выпустит.
func _m_ride(maxt: float, at: Vector2i = Vector2i(-1, -1)) -> String:
	var cw = world.get("cableway")
	var t: float = 0.0
	var moved: bool = false
	while t < maxt and not _macro_abort:
		if int(player.riding) < 0:
			return "" if moved else "не в гондоле"
		var cab: Dictionary = cw.cabin_by_id(int(player.riding))
		if cab.is_empty():
			return "гондола пропала"
		if int(cab["st"]) == 1:
			moved = true
		elif moved and (at.x < 0 or cw.cabin_stop(cab) == at):
			await _m_press(player.global_position, KEY_E, {})
			for k in 6:
				await _frame()
			if int(player.riding) < 0:
				return ""
		_apply_input({}, _cur_mouse, {})
		t += await _frame()
	return "не вышел"


## Бой (съёмка «Охота на червя»): ближайший живой моб группы group. Ждёт, пока он
## приползёт (червь идёт на шум); ближе досягаемости — целится в голову и бьёт ЛКМ;
## замахнулся рядом (BITE) — шаг назад; далеко на том же уровне — подходит (advance).
## "" — враг побеждён (уполз в глубину), иначе причина.
var _fight_hits: int = 0
var _fight_last: Vector2i = Vector2i(-1, -1)
## wait_hit: через сколько секунд игры укусил (−1 — не дождались).
var _fight_bitten: float = -1.0
## Урон герою в бою: [с от начала, сколько, состояние врага].
var _fight_hurt: Array = []


## Расколдовать n котиков-ниндзя, как это делает игрок на компьютере: курсор на летящую
## звёздочку и ЛКМ, пока она в досягаемости (Player._deflect_shuriken). Отбитая звёздочка
## может и промахнуться, поэтому счёт — по расколдованным (Game.ninjas_freed; его знает
## хост), а у клиента — по отбитым звёздочкам.
func _m_parry(n: int, maxt: float) -> int:
	var done: int = 0
	var t: float = 0.0
	var hold: int = 0
	var by_freed: bool = bool(root.get_node("Net").is_authority())
	var freed0: int = int(game.ninjas_freed)
	while t < maxt and (int(game.ninjas_freed) - freed0 if by_freed else done) < n and not _macro_abort and not player.dead:
		var star: Node2D = null
		var best: float = INF
		for s in get_nodes_in_group("shuriken"):
			if not is_instance_valid(s) or bool(s.get("reflected")) or float(s.get("stuck")) > 0.0:
				continue
			var d: float = (s as Node2D).global_position.distance_to(player.global_position)
			if d < best:
				best = d
				star = s
		var buttons: Dictionary = {}
		var mouse: Vector2 = _cur_mouse
		if star != null:
			mouse = star.global_position
			if best < float(player.REACH) - 12.0 and hold <= 0:
				hold = 3
		if hold > 0:
			hold -= 1
			if hold > 0:
				buttons[MOUSE_BUTTON_LEFT] = true   # два кадра нажато, один отпущено — свежий взмах
		_apply_input({}, mouse, buttons)
		t += await _frame()
		if star != null and is_instance_valid(star) and bool(star.get("reflected")):
			done += 1
			hold = 0
	_apply_input({}, _cur_mouse, {})
	return int(game.ninjas_freed) - freed0 if by_freed else done


func _m_fight(group: String, maxt: float, advance: bool, dodge: bool = true, wait_hit: float = 0.0) -> String:
	var t: float = 0.0
	var seen: bool = false
	var swing_t: float = 0.0
	_fight_hits = 0
	_fight_bitten = -1.0
	_fight_hurt = []
	# Съёмка: сначала дать врагу укусить (или подождать wait_hit с) — драма, потом бой.
	if wait_hit > 0.0:
		var hp_w: float = player.hp
		var tw: float = 0.0
		while tw < wait_hit and player.hp >= hp_w and not _macro_abort and not player.dead:
			_apply_input({}, _cur_mouse, {})
			tw += await _frame()
		t += tw
		_fight_bitten = tw if player.hp < hp_w else -1.0
	while t < maxt and not _macro_abort:
		if player.dead:
			_apply_input({}, _cur_mouse, {})
			return "погиб"
		var foe: Node2D = null
		var best: float = INF
		for n in get_nodes_in_group(group):
			if not is_instance_valid(n) or not (n is Node2D):
				continue
			if group == "worm" and n.state == n.St.SINK:
				continue
			var d: float = (n as Node2D).global_position.distance_to(player.global_position)
			if d < best:
				best = d
				foe = n
		if foe == null:
			if seen:
				_apply_input({}, _cur_mouse, {})
				for k in 10:
					await _frame()
				return ""
			_apply_input({}, _cur_mouse, {})
			t += await _frame()
			continue
		seen = true
		var at: Vector2 = foe.global_position
		_fight_last = world.world_to_cell(at)
		var dx: float = at.x - player.global_position.x
		var keys: Dictionary = {}
		var buttons: Dictionary = {}
		var winding: bool = group == "worm" and foe.state == foe.St.BITE
		if dodge and winding and best < 34.0:
			keys[KEY_A if dx > 0.0 else KEY_D] = true    # отскок от укуса
		elif best < player.REACH - 8.0:
			swing_t -= 1.0 / float(Engine.physics_ticks_per_second)
			if swing_t <= 0.0:
				swing_t = 0.12
			# Короткие взмахи: нажали — отпустили (каждый взмах — новое нажатие ЛКМ).
			if swing_t > 0.06:
				buttons[MOUSE_BUTTON_LEFT] = true
		elif advance and absf(at.y - player.global_position.y) < 40.0 and absf(dx) > 30.0:
			keys[KEY_D if dx > 0.0 else KEY_A] = true
		var hp0: float = float(foe.get("hp")) if foe.get("hp") != null else -1.0
		var my_hp: float = player.hp
		_apply_input(keys, at, buttons)
		t += await _frame()
		if player.hp < my_hp - 0.01 and _fight_hurt.size() < 40:
			_fight_hurt.append([snappedf(t, 0.01), snappedf(my_hp - player.hp, 0.1), int(foe.state)])
		if hp0 >= 0.0 and foe != null and is_instance_valid(foe) and foe.get("hp") != null and float(foe.get("hp")) < hp0:
			_fight_hits += 1
	_apply_input({}, _cur_mouse, {})
	return "не победили" if seen else "враг не пришёл"


func _m_wait_cabin(want: String, maxt: float) -> bool:
	var cw = world.get("cableway")
	var t: float = 0.0
	while t < maxt and not _macro_abort:
		var cab: Dictionary = cw.cabin_by_id(int(player.riding)) if int(player.riding) >= 0 else {}
		if cab.is_empty() and not (cw.cabins as Array).is_empty():
			cab = cw.cabins[0]
		if not cab.is_empty():
			var st: int = int(cab["st"])
			if (want == "stop" and st == 0 and t > 0.5) or (want == "go" and st == 1):
				return true
		_apply_input({}, _cur_mouse, {})
		t += await _frame()
	return false


# ------------------------------------------------------------------ ПОДГОТОВКА СЪЁМКИ
## {"setup": {"fish": N, "skills": {"hp": 3, "dig": 3}, "give": [[ник|"*", id, n], …],
##   "time": 0.3, "freeze": true, "teleport": [[ник, x, y], …], "save": "слот",
##   "cam": {"follow": ник, "at": [x, y], "zoom": 2.2, "smooth": 6}, "clear_inv": true|ник|[ники],
##   "rested": true, "set": [[x, y, тайл], …], "fill": [x0, y0, x1, y1, тайл], "probe": [x0, y0, x1, y1],
##   "reveal": [x0, y0, x1, y1], "fog": false, "quiet_card": true, "ui_scale": 2.5,
##   "fly": true, "clock": 0…3 (мастерская, --creative: полёт и кнопка времени),
##   "chest": "0440…" (рисунок из ателье на грудке героя: 56 цифр палитры, "" — снять),
##   "sheath": [x0, y0, x1, y1, код], "halo": {"at": [x, y], "src": [x, y]} | false,
##   "telescope_sel": n, "sleepy": [ники], "fatigue": [[ник, усталость], …],
##   "time_lapse": {"to": 0.06, "sec": 11}, "visited": [миры], "hire": n,
##   "stock": [[x, y, id, n], …], "pond": [[x, y, рыб], …], "audit": true,
##   "backdrop": {"far": png, "mid": png, "colors": {…}, "glow": "#hex"}, "relief": [[x0, x1, ряд], …],
##   "flight_tap": [["crate", "0"], ["pipe", "0013"], …], "flight_escort": шагов,
##   "cast": {"script": "res://tools/video/….gd", "do": [приказы]} | false}}
## fish, skills, cam, reveal, облачка, подписи, ореол, обшивка и телескоп — свой процесс (у
## каждого свой APPDATA и свой кадр); остальное — только хост (инвентари героев и мир у
## него). probe — карта тайлов в ack.probe. flight_tap — станции главы «Первого рейса» без
## ходьбы, flight_escort — ведомые главы 5 до почты (_flight_tap, _flight_escort).
func _setup(s: Dictionary) -> void:
	var prof: GDScript = _profile_db
	if s.has("cam"):
		# Камера съёмки: следить за героем по нику ("" — за своим), точка и зум.
		var cs: Dictionary = s["cam"]
		_cam_follow = String(cs.get("follow", ""))
		# shift — сдвиг камеры от героя, за которым она следит (px мира): горизонт ниже середины кадра.
		var shift = cs.get("shift", null)
		_cam_shift = Vector2(float(shift[0]), float(shift[1])) if shift is Array and shift.size() == 2 else Vector2.ZERO
		var at = cs.get("at", null)
		_cam_at = Vector2(float(at[0]), float(at[1])) if at is Array and at.size() == 2 else Vector2.INF
		if cs.has("zoom") and player.get("view_zoom") != null:
			# now — склейка: зум и точка сразу, без доводки (иначе после склейки кадр ещё «наезжает»
			# и едет к новому месту через весь мир).
			if bool(cs.get("now", false)):
				player.get("view_zoom").set_now(float(cs["zoom"]))
			else:
				player.get("view_zoom").zoom_to(float(cs["zoom"]))
		if cs.has("smooth"):
			_cam_smooth = float(cs["smooth"])
		if bool(cs.get("now", false)):
			# Камера встаёт на место в этом же кадре — вместе со светом и фоном новой сцены.
			_cam_jump = true
			_tick_cam()
	if s.has("quiet_card") and hud != null:
		hud.quiet_card = bool(s["quiet_card"])   # съёмка: без карточки задания
		hud.card_text = ""
	if s.has("ui_scale"):
		# Проверка окон на телефоне: «Размер интерфейса» (1.0…2.5), в профиль не пишется.
		root.get_node("UI").call("set_ui_scale", float(s["ui_scale"]), false)
	if s.has("fog"):
		# Съёмка: false — без тумана войны (и без затемнения вне круга обзора героя).
		for n in current_scene.get_children():
			if n.get_script() != null and n.get_script().get_global_name() == "FogLayer":
				n.visible = bool(s["fog"])
	if s.has("reveal"):
		# Съёмка: открыть туман над прямоугольником [x0, y0, x1, y1] (у себя — туман свой).
		var rv: Array = s["reveal"]
		var cells: Array = []
		for y in range(int(rv[1]), int(rv[3]) + 1):
			for x in range(int(rv[0]), int(rv[2]) + 1):
				cells.append(Vector2i(x, y))
		world.reveal_cells(cells)
	if s.has("fish"):
		var have: int = int(prof.read_fish(_skills_db.profile_path))
		var want: int = int(s["fish"])
		if want > have:
			prof.add_fish(want - have, _skills_db.profile_path)
	if s.has("skills"):
		var sk: Dictionary = {}
		for k in s["skills"]:
			sk[String(k)] = clampi(int(s["skills"][k]), 0, _skills_db.MAX_LEVEL)
		prof.write_skills(_skills_db.pack(sk), _skills_db.profile_path)
		player.apply_skills(sk)
		var net: Node = root.get_node("Net")
		net.local_profile["skills"] = _skills_db.pack(sk)
		if net.is_client():
			var invops: GDScript = load("res://scripts/net/inv_ops.gd")
			invops.send(load("res://scripts/net/net_codec.gd").InvOp.SKILLS, {"v": _skills_db.pack(sk)})
		player.hp = player.max_hp()
	# --- Съёмка роликов (tools/video/film_fx.gd): облачка реплик, вход в дом, телескоп.
	if s.has("say_style"):
		_film().set_say_style(s["say_style"])
	if s.has("say_colors"):
		for k in s["say_colors"]:
			_film().edge_colors[String(k)] = Color(String(s["say_colors"][k]))
	if s.has("say"):
		var sv = s["say"]
		for one in (sv if sv is Array else [sv]):
			_film().say(String(one.get("who", "")), String(one.get("text", "")), float(one.get("t", 4.0)))
	if s.has("say_plan"):
		# Облачка по часам: [{in, who, text, t}] — появятся сами через in секунд; false — очистить очередь.
		_film().plan_say(s["say_plan"])
	if s.has("hush"):
		_film().hush()
	if s.has("tags"):
		_film().set_tags(s["tags"])
	if s.has("dots"):
		_film().set_dots(s["dots"], world.world_seed)
	if s.has("glow"):
		_film().set_glow(s["glow"])
	if s.has("lines"):
		_film().set_lines(s["lines"])
	if s.has("sprite"):
		_film().set_sprites(s["sprite"])
	if s.has("board"):
		# Табло из клеток (film_fx, #609): [{id, at, cell, head, side, cells, set, mark, row, col, …}] или false.
		_film().set_boards(s["board"])
	if s.has("venn"):
		# Круги множеств (film_fx, #613): [{id, at, r, gap, n, show, mode, regions, labels, title, …}] или false.
		_film().set_venns(s["venn"])
	if s.has("code"):
		# Листинг программы (film_fx, #611): [{id, at, lang, lines, line, error, set, show, screen, type, input,
		# cursor, …}] или false.
		_film().set_codes(s["code"])
	if s.has("flow"):
		# Блок-схема (film_fx, #612): [{id, at, nodes, links, active, walk, speed, pause, grow, panel}] или false.
		_film().set_flows(s["flow"])
	if s.has("arc"):
		var source := get_multiplayer().get_unique_id()
		var arc: Dictionary = _film().start_arc(s["arc"], source)
		if _role != "single" and not arc.is_empty():
			_send_film_arc(arc, source)
	if s.has("gauge"):
		# Приборы в мире (film_fx, #452): [{id, kind, at, min, max, value, to, sec, unit, label, color}] или false.
		_film().set_gauges(s["gauge"])
	if s.has("halo"):
		# Ореол ламп вокруг клетки (film_fx): {"at": [x, y], "src": [x, y], "n", "r", "force"}; false — убрать.
		_film().set_halo(s["halo"] if s["halo"] is Dictionary else {})
	if s.has("folk"):
		# Странные существа для кадра (scripts/entities/strange_folk.gd): список приказов
		# {"name", "kind", "at": [x, y], "out", "air", "walk", "puff", "drift", "talk", …} или false —
		# убрать всех. Что с ними сейчас — в ack.probe.folk. Существа у процесса свои, как облачка.
		var folk = (load("res://scripts/entities/strange_folk.gd") as GDScript).call("stage")
		if s["folk"] is Array:
			for one in s["folk"]:
				folk.order(one)
		elif s["folk"] is bool and not bool(s["folk"]):
			folk.clear()
		_probe["folk"] = folk.report()
	if s.has("cast"):
		# Актёры и реквизит выпуска, которых в игре нет; что с ними сейчас — в ack.probe.cast.
		_film_cast(s["cast"])
	if s.has("sheath"):
		# Обшивка (фон клетки) прямоугольником [x0, y0, x1, y1, код] — у себя (фон в кадре хоста).
		var sh: Array = s["sheath"]
		for y in range(int(sh[1]), int(sh[3]) + 1):
			for x in range(int(sh[0]), int(sh[2]) + 1):
				world.set_sheath(Vector2i(x, y), int(sh[4]) if sh.size() > 4 else 1)
	if s.has("telescope_sel") and ui.get("telescope") != null:
		# Телескоп: какой мир разглядываем (номер в Biomes.ORDER) — как стрелки ◀ ▶.
		ui.get("telescope").sel = int(s["telescope_sel"])
		ui.get("telescope").queue_redraw()
	if s.has("decor"):
		# Съёмка: спрятать украшения деревни (фонтан и т. п.) — чтобы не заслоняли постройку.
		for n in world.get("village_decor"):
			if is_instance_valid(n):
				n.visible = bool(s["decor"])
	if s.has("hide"):
		# Съёмка: убрать из кадра узлы мира по имени класса, растения, живность озёр и ореолы
		# вентиляции и терминалов в полосе столбцов — {"classes": ["SkyWreck", "RuinSign"],
		# "plants": [x0, x1], "critters": [x0, x1], "lights": [x0, x1]}. Только у себя (кадр
		# хоста): мир не меняется.
		var hd: Dictionary = s["hide"]
		var classes: Array = hd.get("classes", [])
		# Узлы мира живут в сцене, а поставленные при генерации до её старта — у самого World.
		for n in current_scene.get_children() + world.get_children():
			var sc = n.get_script()
			if sc != null and n is CanvasItem and classes.has(String(sc.get_global_name())):
				(n as CanvasItem).visible = false
			# Табличка руины — тоже вложенный класс World: узнаём её по полям.
			elif classes.has("RuinSign") and n is CanvasItem and n.get("announced") != null and n.get("title") != null:
				(n as CanvasItem).visible = false
		# Небесный тайник — вложенный класс World: имени у скрипта нет, узел лежит в sky_cache.
		var cache = world.get("sky_cache")
		if classes.has("SkyWreck") and cache is Dictionary and is_instance_valid(cache.get("wreck")):
			(cache["wreck"] as CanvasItem).visible = false
		var band: Array = hd.get("plants", [])
		if band.size() == 2:
			for p in world.get("plants"):
				if is_instance_valid(p) and p is Node2D:
					var col: int = int(floor((p as Node2D).global_position.x / 16.0))
					if col >= int(band[0]) and col <= int(band[1]):
						(p as Node2D).visible = false
		# Рыбки и рачки озёр в полосе столбцов (озеро засыпали — жить им негде): "critters": [x0, x1].
		var pond: Array = hd.get("critters", [])
		var life = world.get("water_life")
		if pond.size() == 2 and is_instance_valid(life):
			for c in life.critters:
				var cx: int = int(floor((c["pos"] as Vector2).x / 16.0))
				if cx >= int(pond[0]) and cx <= int(pond[1]):
					c["gone"] = 1.0e9
		# Вентиляция и терминалы засыпанных пещер: их ореол не от тайла и сам не гаснет.
		var dim: Array = hd.get("lights", [])
		if dim.size() == 2:
			# Подменяем списки только на время пересчёта света. Сами точки нужны миру и после съёмки.
			var original: Dictionary = {}
			for key in ["vents", "terminals"]:
				original[key] = world.get(key)
				var lit_spots: Array[Vector2i] = []
				for spot: Vector2i in original[key]:
					if spot.x < int(dim[0]) or spot.x > int(dim[1]):
						lit_spots.append(spot)
				world.set(key, lit_spots)
			world.call("_rebuild_lights")
			for key in original:
				world.set(key, original[key])
	if s.has("backdrop"):
		_film_backdrop(s["backdrop"])
	if s.has("house"):
		# Войти в дом жителя (номер в Village.NPCS): своему герою — как E у двери.
		for hs in world.get("village_houses"):
			if is_instance_valid(hs) and int(hs.owner_index()) == int(s["house"]):
				player.call("_enter_house", hs)
				break
	if s.has("journal") and ui.get("journal") != null:
		# Журнал своего героя, как J: "farm" — доска хозяйства, "diary", "finds", "world" — хроника
		# мира; false — закрыть. С открытым журналом в статус идут status.board (строки доски) и
		# status.world (карточка мира и записи хроники).
		var jp = ui.get("journal")
		var page = s["journal"]
		if page is String and page != "":
			jp.open()
			jp.show_page(String(page))
			_board_wanted = true
		else:
			jp.close()
			_board_wanted = false
	if s.has("telescope"):
		if bool(s["telescope"]):
			ui.open_telescope(player)
		elif ui.get("telescope") != null:
			ui.get("telescope").close()
	if s.has("neuron_ui"):
		# Окно нейрона своего героя: [x, y] — открыть у нейрона в клетке, false — закрыть.
		var nu = s["neuron_ui"]
		var np = ui.get("neuron")
		if nu is Dictionary:
			# {"at": [x, y], "dock": 1} — окно у правого края, мир виден слева.
			var at: Array = nu.get("at", [])
			if np != null:
				np.dock = int(nu.get("dock", 0))
			if at.size() == 2:
				ui.call("open_neuron", world.get("machines").get(Vector2i(int(at[0]), int(at[1]))))
		elif nu is Array and nu.size() == 2:
			ui.call("open_neuron", world.get("machines").get(Vector2i(int(nu[0]), int(nu[1]))))
		elif np != null:
			np.close()
	if s.has("neuron_press") and ui.get("neuron") != null and ui.get("neuron").visible:
		# Кнопка окна нейрона по имени: yes, no, reset, t-, t+, w-:грань, w+:грань (как ЛКМ).
		ui.get("neuron").press(String(s["neuron_press"]))
	if s.has("clockwork_ui"):
		# Окно пульта заводного котика своего героя: {"at": [x, y], "dock": -1} — открыть у пульта в
		# клетке; dock — где окно: 1 — у правого края, −1 — у левого (мир виден рядом, после «пуска»
		# такое окно остаётся), 0 — посередине. {"dock": n} без клетки — только место окна: открывает
		# его герой сам, клавишей E у пульта. false — закрыть.
		var cw_ui = s["clockwork_ui"]
		var cw_win = ui.get("clockwork")
		if cw_ui is Dictionary:
			if cw_win != null and cw_ui.has("dock"):
				cw_win.dock = int(cw_ui.get("dock", 0))
			var cw_at: Array = cw_ui.get("at", [])
			if cw_at.size() == 2:
				ui.call("open_clockwork", world.get("machines").get(Vector2i(int(cw_at[0]), int(cw_at[1]))))
		elif cw_win != null:
			cw_win.close()
	if s.has("clockwork_press") and ui.get("clockwork") != null and ui.get("clockwork").visible:
		# Кнопка окна пульта по имени (как ЛКМ): cmd:1 … cmd:11, cmd:13 … cmd:16, erase, clear, run, stop, home,
		# slow, close; want — открыть и закрыть выбор образца груза, pick:any и pick:<ячейка
		# рюкзака> — выбрать в нём.
		ui.get("clockwork").press(String(s["clockwork_press"]))
	if s.has("aboard") and game.voyage != null:
		# Свой герой — в кабину котолёта (true, как E у дверцы) или наружу (false). У клиента
		# «на борту» уходит хосту командой, как у живого игрока.
		var rk = game.voyage.get("rocket")
		if bool(s["aboard"]) and player.get("house") == null and rk != null and is_instance_valid(rk):
			player.call("_enter_house", rk)
		elif not bool(s["aboard"]) and player.get("house") != null:
			player.call("_leave_house")
	if s.has("launch") and game.voyage != null:
		# Красная кнопка кабины (как E по ней): ответ — ack.launch ("" — пошёл отсчёт) строкой, как
		# её видит игрок (ответ котолёта — ключ или Tr.pack).
		_launch_reply = Tr.shown(String(game.voyage.request_launch(player)))
	# Пробы — только чтение: у клиента мир тот же (снимок хоста), их можно и на чужом сервере.
	if s.has("mprobe"):
		# Постройки в прямоугольнике [x0, y0, x1, y1]: вид, направление, включена (ack.mprobe).
		var mr: Array = s["mprobe"]
		var found: Array = []
		for m in world.get("machines").values():
			if not is_instance_valid(m):
				continue
			var mc: Vector2i = m.cell
			if mc.x >= int(mr[0]) and mc.y >= int(mr[1]) and mc.x <= int(mr[2]) and mc.y <= int(mr[3]):
				var mi: Dictionary = {"cell": [mc.x, mc.y], "kind": String(m.kind), "dir": int(m.dir),
					"on": m.get("on"), "mode": m.get("mode")}
				# Что горит в схеме (съёмка, разбор дубля): нейрон, заслонка, горелка, маяк, смеситель.
				# plays — сколько раз прозвучало пианино, shots — сколько раз выстрелила салютница,
				# flips — сколько раз щёлкнула защёлка. Раздатчик: given — сколько предметов выдал,
				# waits — сколько раз ждал, пока заберут прежний, misses — сколько раз сундук был пуст.
				# Удочка: cast — заброс (0 — леска смотана, 1 — поплавок на воде, 2 — клюёт), fish_n
				# и fish_cap — сколько рыб в её водоёме и сколько он держит. Коллектор: sky_open —
				# открыто ли над ним небо (под крышей он не светит). Счётчик: value — цифра, base —
				# основание, counted и carries — сколько импульсов сосчитал и сколько раз ушёл перенос.
				# Задержка: out_code — что сейчас на выходе (0 — темно, иначе луч вышел).
				# Огонёк: coal — сколько угля в топке (тот, что горит, из запаса уже вычтен). Печка, пресс
				# и грядка спор: made — сколько сделано.
				for f in ["firing", "color", "active", "lit", "plays", "given", "waits", "misses", "shots", "flips",
						"cast", "fish_n", "fish_cap", "sky_open", "value", "counted", "carries", "out_code",
						"coal", "made"]:
					if m.get(f) != null and not (m.get(f) is Callable):
						mi[f] = m.get(f)
				# Огонёк: lit — горит ли он (от угля или от солнца). У него это метод, а не поле.
				if String(m.kind) == "Ember":
					mi["lit"] = bool(m.call("lit"))
				# Печка: stock — припасы, что ещё не пошли в пирог ({номер предмета: сколько}), sets — на
				# сколько пирогов их хватит, baking — печётся ли пирог.
				if String(m.kind) == "Oven":
					var oven_stock: Dictionary = {}
					for stock_id in (m.get("stock") as Dictionary).keys():
						oven_stock[str(int(stock_id))] = int((m.get("stock") as Dictionary)[stock_id])
					mi["stock"] = oven_stock
					mi["sets"] = int(m.call("sets"))
					mi["baking"] = bool(m.get("baking"))
				if String(m.kind) == "Counter":
					mi["base"] = int(m.call("base"))
				# Пульт заводного котика: tape — лента словами, state — 0 ждёт, 1 идёт, 2 готово,
				# 3 отказ; cat — клетка котика, face — куда смотрит, cur — клетка ленты (−1 — нет),
				# why — причина отказа словом, steps — сколько команд выполнено с пуска; runs — сколько
				# было пусков, beam_runs — сколько из них дал луч, beam — горит ли луч в пульте;
				# hold — что котик несёт в лапах: [номер предмета, сколько] ([0, 0] — лапы пусты);
				# want — образец груза: номер предмета (0 — берёт то, что лежит первым);
				# reps — числа на клетках «повтори» по порядку ленты: пока котик идёт по блоку —
				# сколько кругов осталось, иначе — сколько раз блок повторяет;
				# paint — клетки мира, где котик покрасил пол: [[x, y], …] по порядку.
				if String(m.kind) == "Clockwork":
					var cat_at: Vector2i = m.call("cat_cell")
					var cw_reps: Array = []
					for cw_i in int(m.call("tape_len")):
						if int(m.call("cmd_at", cw_i)) == 8:
							cw_reps.append(int(m.call("reps_shown", cw_i)))
					mi["reps"] = cw_reps
					mi["hold"] = [int(m.get("hold_id")), int(m.get("hold_n"))]
					mi["want"] = int(m.get("want_id"))
					mi["tape"] = String(m.call("tape_text"))
					mi["state"] = int(m.get("state"))
					mi["cat"] = [cat_at.x, cat_at.y]
					mi["face"] = int(m.call("facing"))
					mi["cur"] = int(m.get("cur"))
					mi["why"] = String(m.WHY_TEXT[int(m.get("why"))])
					mi["steps"] = int(m.get("steps"))
					mi["runs"] = int(m.get("runs"))
					mi["beam_runs"] = int(m.get("beam_runs"))
					mi["beam"] = bool(m.call("beam_lit"))
					var cw_paint: Array = []
					for cw_off in m.get("paint"):
						cw_paint.append([int(m.cell.x) + int(cw_off.x), int(m.cell.y) + int(cw_off.y)])
					mi["paint"] = cw_paint
				if m.has_method("is_open"):
					mi["open"] = bool(m.call("is_open"))
				if m.has_method("burning"):
					mi["burning"] = bool(m.call("burning"))
				if m.get("slots") is Array:
					# Что лежит в сундуке или ящике: {номер предмета: сколько}. Съёмка читает «значение
					# переменной» из игры, а не из сценария.
					var held: Dictionary = {}
					for stack in m.get("slots"):
						if stack != null and not stack.is_empty():
							held[str(int(stack.id))] = int(held.get(str(int(stack.id)), 0)) + int(stack.count)
					mi["items"] = held
				found.append(mi)
		_mprobe = found
	if s.has("probe"):
		# Карта тайлов прямоугольника [x0, y0, x1, y1] — строки id (ack.probe), для режиссёра.
		var pr: Array = s["probe"]
		var rows: Array = []
		for y in range(int(pr[1]), int(pr[3]) + 1):
			var row: Array = []
			for x in range(int(pr[0]), int(pr[2]) + 1):
				row.append(world.get_tile(x, y))
			rows.append(row)
		_probe = {"at": [int(pr[0]), int(pr[1])], "rows": rows}
	if s.has("beamprobe") and world.get("beams") != null:
		# Лучи прямоугольника [x0, y0, x1, y1]: маска цвета в каждой клетке (ack.probe.beams).
		var bp: Array = s["beamprobe"]
		var brows: Array = []
		for y in range(int(bp[1]), int(bp[3]) + 1):
			var brow: Array = []
			for x in range(int(bp[0]), int(bp[2]) + 1):
				brow.append(int(world.get("beams").color_at(Vector2i(x, y))))
			brows.append(brow)
		_probe["beams"] = brows
	if s.has("phprobe"):
		# Тени в мире (съёмка): место каждой в клетках и безвредна ли она — ack.probe.phantoms.
		# В списке угроз статуса безвредных теней нет, а датчик «ВРАГ» их видит.
		var shades: Array = []
		for n in get_nodes_in_group("phantom"):
			if is_instance_valid(n) and n is Node2D:
				var shade_at: Vector2 = (n as Node2D).global_position
				shades.append([snappedf(shade_at.x / 16.0, 0.01), snappedf(shade_at.y / 16.0, 0.01),
						bool(n.get("harmless"))])
		_probe["phantoms"] = shades
	if not root.get_node("Net").is_authority():
		return
	if s.has("peace"):
		# Съёмка: без фантомов, птиц, ниндзя, червя и великана (как в сценариях), без усталости.
		game.scenario_mode = bool(s["peace"])
		if bool(s["peace"]):
			for n in get_nodes_in_group("phantom"):
				if is_instance_valid(n):
					n.queue_free()
	if s.has("spring"):
		# Источник воды для кадра (хост): [{"id", "cells": [[x, y], …], "level": 0…8, "sec": с}] —
		# каждый физкадр держит в клетках столько порций воды; дальше вода течёт сама, по правилам
		# мира. level 8 — родник или гейзер, 0 — сток. Тот же id меняет источник, false — убрать все.
		if s["spring"] is Array:
			for sp in s["spring"]:
				var sid: String = String(sp.get("id", "spring"))
				if bool(sp.get("remove", false)) or (sp.get("cells", []) as Array).is_empty():
					_springs.erase(sid)
					continue
				var cells: Array[Vector2i] = []
				for c in sp["cells"]:
					cells.append(Vector2i(int(c[0]), int(c[1])))
				_springs[sid] = {"cells": cells, "level": clampi(int(sp.get("level", 8)), 0, 8),
						"left": float(sp.get("sec", 3600.0))}
		else:
			_springs.clear()
	for cc in s.get("cabin_call", []):
		# Гондолу линии — к опоре [x, y] (подготовка кадра: кабина ждёт у станции, как после E).
		if world.get("cableway") != null:
			world.get("cableway").call_to(Vector2i(int(cc[0]), int(cc[1])))
	if s.has("rocket") and game.voyage != null:
		# Котолёт для кадра: {"near": [x, y], "to": биом, "fuel": 1} — собран на площадке
		# рядом с клеткой, в трюме груз для «to», бак полон (склад, груз и последняя ночь — за
		# кадром); false — убрать.
		var v = game.voyage
		var rs = s["rocket"]
		if rs is Dictionary:
			var near: Array = rs.get("near", [])
			if near.size() == 2:
				var pad: Vector2i = v.find_pad(Vector2i(int(near[0]), int(near[1])))
				if pad.x >= 0:
					v.rocket_cell = pad
					v.rocket_build = 1.0
			if rs.has("to"):
				v.target = String(rs["to"])
				v.loaded_for = String(rs["to"])
			v.fuel = float(rs.get("fuel", 1.0))
		else:
			v.rocket_cell = Vector2i(-1, -1)
		v.call("_sync_rocket_node")
		v.changed.emit()
	for ws in s.get("worm", []):
		# Червь края в клетке (хост): {"at": [x, y], "hp": здоровье, "seed": n} — лава годится
		# Огненному. Как сам он появляется (герой глубже WORM_DEPTH), кадру не дождаться.
		var wsc: GDScript = load("res://scripts/entities/giant_worm.gd")
		var wat: Array = ws.get("at", [0, 0])
		var wm = wsc.call("create", world.cell_to_world(Vector2i(int(wat[0]), int(wat[1]))), int(ws.get("seed", 7)))
		if ws.has("hp"):
			wm.hp = float(ws["hp"])
		world.add_world_node(wm)
	if s.has("ninjas"):
		# Отряд котиков-ниндзя у героев (хост), как приходит ночью сам: {"seed": n} или true.
		# В ack.ninjas — сколько пришло. Ночи кадру не дождаться: приход — жребий 50 % за ночь.
		var nseed: int = int(s["ninjas"].get("seed", -1)) if s["ninjas"] is Dictionary else -1
		_probe["ninjas"] = (game.call("spawn_ninja_squad", nseed) as Array).size()
	if s.has("hire"):
		# Нанять n работников на свободные рабочие места героя (хост) — теми же правилами, что
		# и расколдованный котик (Workers.hire): сцену хозяйства не ждать ночами. В ack.probe.hired —
		# что сказала игра каждому.
		var workers: GDScript = load("res://scripts/world/workers.gd")
		var said: Array = []
		for k in int(s["hire"]):
			game.set("ninjas_freed", int(game.get("ninjas_freed")) + 1)
			said.append(String(workers.call("hire", player, player.global_position)["text"]))
		_probe["hired"] = said
	if s.has("audit"):
		# Что стоит не на месте (проверка старых карт): узлы, которые при загрузке ставит
		# генератор, сверяются с клетками мира из файла — ack.probe.audit.
		_probe["audit"] = _audit_world()
	if s.has("stock"):
		# Положить предметы в сундук или ящик червя клетки (хост): [[x, y, id, n], …] — сцену
		# хозяйства не собирать перетаскиванием. Сколько не влезло — в ack.probe.stock.
		var places: GDScript = load("res://scripts/machines/workplace.gd")
		var ops: GDScript = load("res://scripts/net/inv_ops.gd")
		var over: Array = []
		for row in s["stock"]:
			var box = world.get("machines").get(Vector2i(int(row[0]), int(row[1])))
			if box != null and is_instance_valid(box) and box.get("slots") is Array:
				over.append(int(places.call("stow", box, int(row[2]), int(row[3]))))
				ops.call("chest_changed", box)
			else:
				over.append(int(row[3]))
		_probe["stock"] = over
	if s.has("unstock"):
		# Забрать предметы из сундука клетки (хост): [[x, y, id, n], …]; n = 0 — все такие. Сколько
		# не нашлось — в ack.probe.unstock.
		var chest_ops: GDScript = load("res://scripts/net/inv_ops.gd")
		var lack: Array = []
		for row in s["unstock"]:
			var crate = world.get("machines").get(Vector2i(int(row[0]), int(row[1])))
			var wanted: int = int(row[3]) if row.size() > 3 else 0
			var missing: int = wanted
			if crate != null and is_instance_valid(crate) and crate.get("slots") is Array:
				for stack in crate.get("slots"):
					if stack == null or stack.is_empty() or int(stack.id) != int(row[2]):
						continue
					if wanted <= 0:
						stack.take(int(stack.count))
					elif missing > 0:
						missing -= int(stack.take(missing))
				chest_ops.call("chest_changed", crate)
			lack.append(missing)
		_probe["unstock"] = lack
	if s.has("pond"):
		# Выпустить рыб в водоём клетки (хост): [[x, y, n], …] — пруд съёмки не заселять мальками из ведра.
		# Что стало в каждом водоёме — в ack.probe.pond: [рыб, предел, клеток воды]; [] — в клетке не вода.
		var fishery: GDScript = load("res://scripts/world/fishery.gd")
		var ponds: Array = []
		for row in s["pond"]:
			var water: Dictionary = fishery.call("body_at", Vector2i(int(row[0]), int(row[1])))
			if water.is_empty():
				ponds.append([])
				continue
			fishery.call("add", water, int(row[2]))
			ponds.append([int(fishery.call("count", water)), int(water["cap"]), int(water["cells"])])
		_probe["pond"] = ponds
	for wr in s.get("worm_raid", []):
		# Набег дикого червя на ящик червя в клетке (хост): [x, y, через сколько секунд] —
		# без ночного жребия (он 40 % и раз в 2–3 ночи), по тем же правилам: защищён ящик или нет.
		var raids = game.call("raids")
		raids.set("night", int(game.day_number))   # ночной жребий этой смены не затирает постановку
		raids.call("raid_box", Vector2i(int(wr[0]), int(wr[1])), float(wr[2]) if wr.size() > 2 else 0.0)
		_raid_staged = true
	if s.has("worm_sink"):
		# Червь уходит в глубину (как побеждённый, но без рудного клубка и рыбок): кадр «уплыл».
		for wn in get_nodes_in_group("worm"):
			if is_instance_valid(wn) and wn.alive:
				wn.state = wn.St.SINK
				wn.set("_t", 0.0)
	if s.get("npc_hide") is Array:
		_set_hidden_npcs(s["npc_hide"])
	for b in s.get("build", []):
		# Постройка напрямую, как редактор карты: [x, y, вид, направление, режим].
		var bc: Vector2i = Vector2i(int(b[0]), int(b[1]))
		var mbs: GDScript = load("res://scripts/machines/machine_base.gd")
		if not world.get("machines").has(bc):
			mbs.call("place_machine", String(b[2]), bc)
		var gp: GDScript = load("res://scripts/world/ghost_plan.gd")
		gp.call("configure", world.get("machines").get(bc), int(b[3]) if b.size() > 3 else -1,
				int(b[4]) if b.size() > 4 else -1)
	for u in s.get("unbuild", []):
		var uc: Vector2i = Vector2i(int(u[0]), int(u[1]))
		var um = world.get("machines").get(uc)
		if um != null and is_instance_valid(um):
			world.get("machines").erase(uc)
			um.queue_free()
			if world.get("beams") != null:
				world.get("beams").note_machines()
				world.get("beams").mark_dirty()
	for ns in s.get("neuron", []):
		# Нейрон напрямую (хост): {"at": [x, y], "w": {"грань": вес}, "t": порог, "reset": true, "teach": 0|1}.
		var nn = world.get("machines").get(Vector2i(int(ns["at"][0]), int(ns["at"][1])))
		if nn == null or not nn.has_method("teach"):
			continue
		if bool(ns.get("reset", false)):
			nn.call("reset_learning")
		var nw: Dictionary = ns.get("w", {})
		for side in nw:
			nn.call("set_weight", int(side), int(nw[side]))
		if ns.has("t"):
			nn.call("set_threshold", int(ns["t"]))
		if ns.has("teach"):
			nn.call("teach", int(ns["teach"]) != 0)
	for ms in s.get("machine_set", []):
		# Свойства постройки: [x, y, {поле: значение}] (накопитель — запас и цвет, рычаг — on,
		# пульт заводного котика — tape, want, slow и run, ящик заказа — order).
		var mm = world.get("machines").get(Vector2i(int(ms[0]), int(ms[1])))
		if mm == null or not is_instance_valid(mm):
			continue
		var props: Dictionary = ms[2]
		for k in props:
			if String(k) == "on" and mm.has_method("set_on"):
				mm.call("set_on", bool(props[k]))
			elif String(k) == "tape" and mm.has_method("set_tape"):
				# Пульт заводного котика: лента словами («повтори 3 шаг конец») или команды числами
				# (1 — шаг, 2 — кругом, 3 — жди, …, 8 + 16 × N — повтори N, 9 — пока, 10 — если,
				# 11 — иначе, 12 — конец, 13 — покрась, 14 — поставь, 15 — копай).
				mm.call("set_tape", props[k])
			elif String(k) == "want" and mm.has_method("set_want"):
				# Пульт: образец груза — номер предмета (0 — образца нет, берёт то, что лежит первым).
				mm.call("set_want", int(props[k]))
			elif String(k) == "order" and mm.has_method("set_order") and props[k] is Array:
				# Ящик заказа: [[вещь, сколько], …] по ячейкам ряда «что держать» — теми же шагами, что
				# окно ящика: образец в ячейку, потом «−» и «+» до числа (оно из лесенки OrderBox.STEPS).
				var order_rows: Array = props[k]
				for order_i in order_rows.size():
					var order_want: int = int(order_rows[order_i][1])
					mm.call("set_order", order_i, int(order_rows[order_i][0]))
					for _order_press in 24:
						var order_now: int = int(mm.get("want_n")[order_i])
						if order_now == order_want or order_now <= 0:
							break
						mm.call("step", order_i, order_now < order_want)
			elif String(k) == "run" and mm.has_method("go_home"):
				# Пульт: true — пуск, false — стоп, "home" — на место. Ленту называют раньше.
				if props[k] is String:
					mm.call("go_home")
				elif bool(props[k]):
					mm.call("run")
				else:
					mm.call("stop")
			else:
				mm.set(String(k), props[k])
		mm.queue_redraw()
		if world.get("beams") != null:
			world.get("beams").mark_dirty()
	if s.has("cat"):
		_film_cat(s["cat"])
	for ph in s.get("phantom", []):
		# Фантом в точке мира (px): {"kind": "echo", "at": [x, y], "seek": true} — ночь для кадра.
		var at: Array = ph.get("at", [0, 0])
		root.get_node("Threat").call("spawn_phantom", String(ph.get("kind", "echo")),
				Vector2(float(at[0]), float(at[1])), {"seek": bool(ph.get("seek", true)),
				"harmless": bool(ph.get("harmless", false))})
	if s.has("chest") and player != null and is_instance_valid(player):
		# Свой рисунок из ателье на грудке героя: запись Atelier.encode (56 цифр), "" — снять.
		var atelier: GDScript = load("res://scripts/core/atelier.gd")
		player.call("set_chest", atelier.decode(String(s["chest"])))
	if s.has("fly") and player != null and is_instance_valid(player):
		player.call("set_flying", bool(s["fly"]))   # мастерская (--creative): взлететь или сесть
	if s.has("clock"):
		# Мастерская: кнопка времени — 0 идёт само, 1 утро, 2 день, 3 ночь (часы стоят).
		game.call("set_clock", int(s["clock"]))
	if s.has("time"):
		game.time_of_day = float(s["time"])
	if s.has("freeze"):
		_freeze_time = bool(s["freeze"])
		_freeze_at = float(game.time_of_day)
		_lapse = {}
	if s.has("clear_inv"):
		var who = s["clear_inv"]   # true — все, ник или список ников
		for h in game.players:
			if is_instance_valid(h) and (who is bool and bool(who) or (who is String and String(h.nick) == who)
					or (who is Array and (who as Array).has(String(h.nick)))):
				for i in h.inv.slots.size():
					h.inv.slots[i] = load("res://scripts/core/item_stack.gd").new()
				h.inv.changed.emit()
	for g in s.get("give", []):
		for h in game.players:
			if not is_instance_valid(h):
				continue
			if String(g[0]) == "*" or String(h.nick) == String(g[0]):
				h.inv.add(int(g[1]), int(g[2]))
	for tp in s.get("teleport", []):
		for h in game.players:
			if is_instance_valid(h) and String(h.nick) == String(tp[0]):
				# Прокси: следующий пакет владельца хост отбросит (далеко) и пошлёт поправку.
				h.global_position = Vector2(float(tp[1]), float(tp[2]))
				h.vel = Vector2.ZERO
	if s.has("rested"):
		_rested = bool(s["rested"])
	if s.has("invuln"):
		# Съёмка: героям не больно столько секунд (падения, лава) — 0 снимает.
		for h in game.players:
			if is_instance_valid(h):
				h.invuln = float(s["invuln"])
	if s.has("sleepy"):
		# Сонные герои (ники): усталость не ниже SLEEPY — E по лежанке укладывает спать, сон
		# не кончается сам. Пустой список — отпустить (на лежанке выспятся за миг).
		_sleepy = []
		for nk in s["sleepy"]:
			_sleepy.append(String(nk))
		game.fatigue_in_scenario = not _sleepy.is_empty()
	for fs in s.get("fatigue", []):
		for h in game.players:
			if is_instance_valid(h) and String(h.nick) == String(fs[0]):
				h.fatigue = float(fs[1])
	if s.has("time_lapse"):
		# Таймлапс суток: часы стоят (freeze) и идут к "to" за "sec" с (через полночь — вперёд).
		var tl: Dictionary = s["time_lapse"]
		_freeze_time = true
		_freeze_at = float(game.time_of_day)
		_lapse = {"from": _freeze_at, "d": fposmod(float(tl.get("to", 0.1)) - _freeze_at, 1.0),
				"sec": maxf(0.1, float(tl.get("sec", 8.0))), "t": 0.0}
	if s.has("visited") and game.voyage != null:
		# Телескоп: эти миры «уже видели» (цвета и приметы вместо силуэта с «?»).
		for b in s["visited"]:
			if not game.voyage.visited.has(String(b)):
				game.voyage.visited.append(String(b))
	# Подготовка тестовой площадки (не для кадра): тайлы напрямую, как редактор карты.
	for st in s.get("set", []):
		world.set_tile(int(st[0]), int(st[1]), int(st[2]))
	if s.has("fill"):
		var fl: Array = s["fill"]
		for y in range(int(fl[1]), int(fl[3]) + 1):
			for x in range(int(fl[0]), int(fl[2]) + 1):
				world.set_tile(x, y, int(fl[4]))
	if s.has("relief"):
		# Площадку перекроили (set, fill) — рельеф генерации должен это знать: [[x0, x1, ряд], …] —
		# верхний твёрдый ряд в столбцах. По рельефу рисуются стена за прокопом и декор пещер
		# (иначе на новом дне растут «полки», а в срытом холме видна стена), его читает миникарта.
		var surf: PackedInt32Array = world.get("surface")
		var columns: int = 0
		for span in s["relief"]:
			for x in range(maxi(0, int(span[0])), mini(surf.size() - 1, int(span[1])) + 1):
				surf[x] = int(span[2])
				columns += 1
		world.set("surface", surf)
		_probe["relief"] = columns
		if world.get("decor") != null:
			world.get("decor").reset()
		world.emit_signal("explored_reset")
	if s.has("save"):
		var save: GDScript = load("res://scripts/core/save.gd")
		_save_result = bool(save.call("save_game", String(s["save"])))
	if s.has("flight_tap"):
		_flight_tap(s["flight_tap"])
	if s.has("flight_escort"):
		_flight_escort(int(s["flight_escort"]))


## Глава «Первого рейса» без ходьбы — тем же путём, что сценарий first_flight: станции по
## порядку [["crate", "0"], ["pipe", "0013"]] — котик у точки действия, пульт открыт, кнопки
## нажаты, пульт закрыт. Чтобы проверять руками поздние этапы главы, не проходя ранние заново.
func _flight_tap(steps: Array) -> void:
	var m = game.get("mission") if game != null else null
	if m == null or not is_instance_valid(m) or not m.has_method("action_point"):
		return
	for step in steps:
		var pair: Array = step if step is Array else [step]
		var key: String = str(pair[0])
		var buttons: String = str(pair[1]) if pair.size() > 1 else "0"
		player.global_position = m.action_point(key)
		player.vel = Vector2.ZERO
		m.open_station(key)
		for digit in buttons:
			m.operate(player, key, int(digit), m.station_version(key), m.stage)
		m.close_station()
		m.on_tick(0.0)
	m.evaluate()


## Ведомые главы 5 (трое спасённых) — до почты: котик идёт перед ними к станции «home», как в
## сценарии first_flight; ticks — сколько шагов по 0,12 с не дольше.
func _flight_escort(ticks: int) -> void:
	var m = game.get("mission") if game != null else null
	if m == null or not is_instance_valid(m) or not (m.get("runners") is Array) or m.runners.is_empty():
		return
	for tick in ticks:
		var p: Vector2 = m.runners[0]
		player.global_position = m._surface_pos(move_toward(p.x, m.pos("home").x, 50))
		m.on_tick(0.12)
		if m.found.has("home"):
			break
	m.evaluate()


var _freeze_time: bool = false
var _film_fx: Node2D = null
var _hidden_npcs: Array[int] = []
var _rested: bool = false
## Источники воды съёмки (setup "spring"): id → {cells, level, left}.
var _springs: Dictionary = {}


## Родники и стоки: клетки держат заданный уровень воды, пока не выйдет время источника.
func _tick_springs(dt: float) -> void:
	for sid in _springs.keys():
		var sp: Dictionary = _springs[sid]
		for c in sp["cells"]:
			world.set_fluid(c, int(sp["level"]))
		sp["left"] = float(sp["left"]) - dt
		if float(sp["left"]) <= 0.0:
			_springs.erase(sid)


## Узел неба и далей мира (SkyBackdrop); null — его нет.
func _sky() -> Node:
	if current_scene == null:
		return null
	for n in current_scene.get_children():
		if n.get_script() != null and n.get_script().get_global_name() == "SkyBackdrop":
			return n
	return null


## Фон декорации съёмки (setup "backdrop"): у каждой сцены свои дали, небо и свет. Меняется
## только кадр этого процесса — мир, сеть и сохранения не трогаются.
##   "far", "mid" — PNG силуэтов дальнего (640×96) и среднего (960×128) плана: яркость 40, 80
##       и 120 — три тона слоя, 0 — небо; "" — вернуть силуэты края;
##   "colors": {"day" | "dusk" | "night": {"sky_top", "sky_hor", "far1", "far_alt", "far2",
##       "mid1", "mid2": "#hex"}} — цвета неба и планов по фазам суток;
##   "glow": "#hex" — огоньки среднего плана и споры в воздухе;
##   "reset": true — всё как у края (выполняется первым).
## Что применилось — в ack.probe.backdrop: {"far", "mid" — своя маска встала, "colors" — сколько
## цветов задано, "reset"}.
func _film_backdrop(bd: Dictionary) -> void:
	var sky: Node = _sky()
	if sky == null:
		return
	var mat: ShaderMaterial = sky.get("_mat")
	var biome: String = String(world.get("biome"))
	var applied: Dictionary = {"far": false, "mid": false, "colors": 0, "reset": bool(bd.get("reset", false))}
	_probe["backdrop"] = applied
	if bool(bd.get("reset", false)):
		sky.call("_build_palettes")
		for layer in ["far", "mid"]:
			mat.set_shader_parameter(layer + "_mask", ImageTexture.create_from_image(sky.call("_bake_" + layer, biome)))
		var bio: Color = root.get_node("DB").pal("bio")
		mat.set_shader_parameter("bio", Vector3(bio.r, bio.g, bio.b))
	for layer in ["far", "mid"]:
		if not bd.has(layer):
			continue
		var img: Image = null
		var want: Vector2i = Vector2i(640, 96) if layer == "far" else Vector2i(960, 128)
		if String(bd[layer]) == "":
			img = sky.call("_bake_" + layer, biome)
		else:
			img = Image.load_from_file(String(bd[layer]))
			if img == null or img.get_size() != want:
				push_error("backdrop.%s: нужен PNG %d×%d: %s" % [layer, want.x, want.y, String(bd[layer])])
				continue
			img.convert(Image.FORMAT_L8)
			applied[layer] = true
		mat.set_shader_parameter(layer + "_mask", ImageTexture.create_from_image(img))
	if bd.has("colors"):
		var pal: Array = sky.get("_pal")
		var phases: Array = ["day", "dusk", "night"]
		for i in mini(pal.size(), 3):
			var own: Dictionary = (bd["colors"] as Dictionary).get(phases[i], {})
			for k in own.keys():
				pal[i][String(k)] = Color(String(own[k]))
				applied["colors"] = int(applied["colors"]) + 1
	if bd.has("glow"):
		var glow: Color = Color(String(bd["glow"]))
		mat.set_shader_parameter("bio", Vector3(glow.r, glow.g, glow.b))
	# Цвета фазы шейдер получает при следующей сверке: сбрасываем её ключ.
	sky.set("_key", PackedInt32Array())
	sky.set("_grad_t", 0.0)


## Сонные герои (setup "sleepy") и их усталость — выше «устал», лежанка примет.
var _sleepy: Array = []
const SLEEPY: float = 75.0
## Таймлапс суток (setup "time_lapse"): {from, d, sec, t}.
var _lapse: Dictionary = {}
var _cam_follow: String = ""
var _cam_shift: Vector2 = Vector2.ZERO
var _cam_at: Vector2 = Vector2.INF
var _cam_smooth: float = 6.0
var _cam_pos: Vector2 = Vector2.INF
## Склейка (cam.now): на следующем шаге камеры сбросить её доводку.
var _cam_jump: bool = false
var _freeze_at: float = 0.3
var _save_result: bool = false
var _probe: Dictionary = {}
var _mprobe: Array = []
## Ответ красной кнопки котолёта (setup "launch") для ack; "~" — не жали.
var _launch_reply: String = "~"



func _set_hidden_npcs(indices: Array) -> void:
	_hidden_npcs.clear()
	for id in indices:
		# JSON читает номера как float, а Array.has различает float и int.
		if (id is int or id is float) and id == int(id):
			_hidden_npcs.append(int(id))
	for npc in world.village_npcs:
		if is_instance_valid(npc):
			npc.visible = not _hidden_npcs.has(npc.index)
	if not _hidden_npcs.is_empty() and not node_added.is_connected(_hide_new_npc):
		node_added.connect(_hide_new_npc)
	elif _hidden_npcs.is_empty() and node_added.is_connected(_hide_new_npc):
		node_added.disconnect(_hide_new_npc)


## При пересоздании деревни у нового узла тот же номер жителя.
func _hide_new_npc(node: Node) -> void:
	var script: Script = node.get_script()
	if script != null and script.get_global_name() == &"VillageCat" and _hidden_npcs.has(node.index):
		node.hide()


## Узел съёмки (облачка, кот-актёр) — один на процесс, в мире.
func _film() -> Node2D:
	if _film_fx == null or not is_instance_valid(_film_fx):
		_film_fx = (load("res://tools/video/film_fx.gd") as GDScript).new()
		_film_fx.set("game", game)
		world.add_world_node(_film_fx)
	return _film_fx


## Актёры и реквизит одного выпуска (setup "cast"): узел с рисунками из tools/video/, в саму игру
## он не входит. {"script": "res://tools/video/….gd", "do": [приказ, …], "fresh": true — перечитать
## файл и поставить узел заново}; false — убрать всех. У узла: order(приказ), head_of(имя), report().
func _film_cast(cs) -> void:
	var node: Node = get_first_node_in_group("film_cast")
	var fresh: bool = cs is Dictionary and bool(cs.get("fresh", false))
	if node != null and (fresh or not cs is Dictionary):
		node.remove_from_group("film_cast")
		node.queue_free()
		node = null
	if not cs is Dictionary:
		_probe["cast"] = []
		return
	var path: String = String(cs.get("script", ""))
	if node == null and path.begins_with("res://tools/video/") and not path.contains(".."):
		var mode: int = ResourceLoader.CACHE_MODE_IGNORE if fresh else ResourceLoader.CACHE_MODE_REUSE
		var code: GDScript = ResourceLoader.load(path, "GDScript", mode)
		if code != null and code.can_instantiate():
			node = code.new()
			world.add_world_node(node)
	if node == null:
		_probe["cast"] = "нет узла: " + path
		return
	for one in cs.get("do", []):
		node.call("order", one)
	_probe["cast"] = node.call("report")


## Отдельный пакет съёмки: обычная игра его пропускает. Хост раздаёт серию
## остальным камерам, а отправитель уже запустил её у себя.
func _send_film_arc(arc: Dictionary, source: int) -> void:
	var api := get_multiplayer() as SceneMultiplayer
	var packet := JSON.stringify({"film_arc": arc, "source": source}).to_utf8_buffer()
	for peer in api.get_peers():
		if peer != source:
			api.send_bytes(packet, peer, MultiplayerPeer.TRANSFER_MODE_RELIABLE)


func _on_film_packet(peer: int, packet: PackedByteArray) -> void:
	if not _in_game() or packet.size() > 1024 or (_role == "client" and peer != 1):
		return
	var msg = JSON.parse_string(packet.get_string_from_utf8())
	if not msg is Dictionary or not msg.has("film_arc"):
		return
	var source := peer if _role == "host" else int(msg.get("source", 1))
	var arc: Dictionary = _film().start_arc(msg.film_arc, source)
	if _role == "host" and not arc.is_empty():
		_send_film_arc(arc, source)


## Кот-актёр (хост): {"hatch": [x, y]} — выходит в точке (мир, px); {"to": [x, y], "speed": px/с};
## {"follow": ник, "off": [dx, dy]}; {"stay": true}; {"home": true} — улетает и садится в ядро.
## «Перо»: {"pen": true} — кот оставляет за собой линию цвета "ink" и летит ровно, с постоянной скоростью,
## {"pen": false} — перестаёт, {"erase": true} — стереть нарисованное. Стрелка «куда кот смотрит»:
## {"head": градусы} — показать и довернуть (0 — вправо, 90 — вверх), {"head": false} — убрать.
func _film_cat(cs: Dictionary) -> void:
	var fx: Node2D = _film()
	if cs.has("hatch"):
		var hp: Array = cs["hatch"]
		game.set("cat_state", 0)   # Game.CatState.IN_CORE
		game.set("cat_charge", float(_balance.CAT_RECHARGE))
		var c = game.call("cat_hatch_at", Vector2(float(hp[0]), float(hp[1])))
		if c != null:
			fx.take_cat(c)
	if cs.has("speed"):
		fx.cat_speed = float(cs["speed"])
	if cs.has("to"):
		var tp: Array = cs["to"]
		fx.cat_mode = "to"
		fx.cat_to = Vector2(float(tp[0]), float(tp[1]))
	if cs.has("follow"):
		fx.cat_mode = "follow"
		fx.cat_follow = String(cs["follow"])
		var off: Array = cs.get("off", [0, -30])
		fx.cat_off = Vector2(float(off[0]), float(off[1]))
	if cs.has("stay"):
		fx.cat_mode = ""
	if cs.has("ink"):
		fx.cat_ink = Color(String(cs["ink"]))
	if bool(cs.get("erase", false)):
		fx.cat_erase()
	if cs.has("pen"):
		fx.cat_pen_set(bool(cs["pen"]))
	if cs.has("head"):
		fx.cat_head_set(cs["head"])
	if cs.has("bye") and fx.cat_alive():
		fx.cat.queue_free()
		fx.cat = null
		fx.cat_pen = false
		fx.cat_head_on = false
		game.set("cat_state", 0)   # снова в ядре


## Камера съёмки: за героем по нику (у хоста прокси и марионетки — тоже узлы) или в точку.
func _tick_cam() -> void:
	if player == null or not is_instance_valid(player):
		return
	var cam = player.get("camera")
	if cam == null:
		return
	var want: Vector2 = Vector2.INF
	if _cam_at.is_finite():
		want = _cam_at
	elif _cam_follow.begins_with("@folk:"):
		# Съёмка: за странным существом по имени («@folk:Мак» — надувашка плывёт по реке, камера
		# идёт рядом); shift — где оно в кадре. Нет такого — камера стоит, где была.
		var folk: Node = get_first_node_in_group("strange_folk")
		var being = folk.call("find", _cam_follow.substr(6)) if folk != null else null
		if being != null:
			want = (being.pos as Vector2) + _cam_shift
		elif _cam_pos.is_finite():
			want = _cam_pos
	elif _cam_follow.begins_with("@"):
		# Съёмка: за мобом группы («@worm» — Большой червь), пока он есть. «@worm|Тим» —
		# посередине между червём и героем Тим (оба в кадре, пока червь ползёт к нему),
		# червя нет — за героем.
		var parts: PackedStringArray = _cam_follow.substr(1).split("|")
		for n in get_nodes_in_group(parts[0]):
			if is_instance_valid(n) and n is Node2D:
				want = (n as Node2D).global_position
				break
		if parts.size() > 1:
			for h in game.players:
				if is_instance_valid(h) and String(h.nick) == parts[1]:
					want = h.global_position if not want.is_finite() else (want + h.global_position) * 0.5
					break
		if not want.is_finite() and _cam_pos.is_finite():
			want = _cam_pos   # уполз — камера стоит, где была
	elif _cam_follow != "":
		for h in game.players:
			if is_instance_valid(h) and String(h.nick) == _cam_follow:
				want = h.global_position + _cam_shift
	if not want.is_finite():
		if _cam_pos.is_finite():
			_cam_pos = Vector2.INF
			cam.position = Vector2.ZERO
		return
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	# smooth ≤ 0 — склейка: камера сразу в точке (раньше lerp с нулём стоял на месте).
	_cam_pos = want if not _cam_pos.is_finite() or _cam_smooth <= 0.0 \
			else _cam_pos.lerp(want, clampf(dt * _cam_smooth, 0.0, 1.0))
	cam.global_position = _cam_pos
	if _cam_jump:
		# Склейка ("now"): у камеры героя своя доводка движком — без сброса она ещё треть секунды
		# летит к новой точке. Сброс запоминает цель, а сдвиг холста ставит следующее обновление —
		# делаем его сразу, и небо читает новый сдвиг в этом же кадре (иначе на кадр склейки фон
		# рисуется для прежнего места: в небе висит стена чужих пещер).
		_cam_jump = false
		cam.reset_smoothing()
		cam.force_update_scroll()
		var sky: Node = _sky()
		if sky != null:
			sky.call("_process", 0.0)
