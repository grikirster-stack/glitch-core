extends SceneTree
## ЛЛМ-игрок: котиком управляют снаружи (файл команд), а скрипт отдаёт состояние.
##
##   Хост-бот (обычный kid_playtest / mp_playtest) поднимает лобби, а этот скрипт
##   подключается клиентом и слушает команды:
##     godot --path . --audio-driver Dummy --rendering-driver opengl3 \
##       --resolution 1280x720 --write-movie out.avi --fixed-fps 30 \
##       --script res://tools/llm_play.gd -- --mp=client --nick=Пятныш --port=24700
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

const OUT_DIR: String = "res://.work/llm/"
const GAME_SCENE: String = "res://scenes/main.tscn"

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
var _batch_until: int = 0
var _cur_keys: Dictionary = {}
var _cur_mouse: Vector2 = Vector2.ZERO
var _cur_buttons: Dictionary = {}
var _cur_screen: Vector2 = Vector2(-1.0, -1.0)
var _shot_n: int = 0
var _tick: int = 0
var _last_status: int = 0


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
		elif a.begins_with("--res="):
			var wh: PackedStringArray = a.substr(6).split("x")
			if wh.size() == 2:
				_res = Vector2i(int(wh[0]), int(wh[1]))
	root.size = _res
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	ids = load("res://scripts/core/ids.gd")
	_boot.call_deferred()


func _boot() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	ui = root.get_node("UI")
	hud = ui.get("hud")
	if _role == "single":
		var net: Node = root.get_node("Net")
		net.set("session", {"mode": "single", "seed": 31337, "hardcore": false})
		change_scene_to_file(GAME_SCENE)
		await _frames(30)
	elif _role == "host":
		var net2: Node = root.get_node("Net")
		net2.set("local_profile", {"uid": 0, "nick": _nick, "look": 0})
		net2.set("dedicated", false)
		net2.set("upnp_wanted", false)
		var LobbyS: GDScript = load("res://scripts/net/net_lobby.gd")
		var lobby = LobbyS.ensure(self)
		lobby.host(_port, "127.0.0.1", 31337, "Мурград", 4, _port + 1)
		var t: float = 0.0
		while t < 120.0 and not _in_game():
			await _frames(10)
			t += 0.34
	else:
		var net3: Node = root.get_node("Net")
		net3.set("local_profile", {"uid": 0, "nick": _nick, "look": 0})
		net3.set("dedicated", false)
		net3.set("upnp_wanted", false)
		var LobbyS2: GDScript = load("res://scripts/net/net_lobby.gd")
		var lobby2 = LobbyS2.ensure(self)
		lobby2.join("127.0.0.1", _port)
		var t2: float = 0.0
		while t2 < 240.0 and not bool(net3.call("is_online")):
			await _frames(10)
			t2 += 0.34
		await _frames(30)
		lobby2.set_ready(true)
		var t3: float = 0.0
		while t3 < 240.0 and not _in_game():
			await _frames(10)
			t3 += 0.34
	scene = current_scene
	if scene != null:
		player = scene.get("player")
	_pick_player()
	# Меню держит мир на паузе — в игре время должно идти (как в kid_playtest).
	Engine.time_scale = 1.0
	_write_status()
	_control_loop()


## Локальный игрок: на клиенте scene.player — прокси, а мой котик — Game.local_player.
func _pick_player() -> void:
	if game != null:
		var lp = game.get("local_player")
		if lp != null and is_instance_valid(lp):
			player = lp
			return
	if scene != null:
		player = scene.get("player")


func _in_game() -> bool:
	var sc: Node = current_scene
	return sc != null and str(sc.scene_file_path) == GAME_SCENE


## Ждать n кадров.
func _frames(n: int) -> void:
	for i in n:
		await process_frame


# ------------------------------------------------------------------ ЦИКЛ

func _control_loop() -> void:
	while true:
		await process_frame
		_tick += 1
		_fps_n += 1.0
		if player == null or not is_instance_valid(player):
			scene = current_scene
			_pick_player()
			continue
		if Time.get_ticks_msec() - _last_status > 400:
			_last_status = Time.get_ticks_msec()
			_write_status()
		if _batch_active:
			if _game_time() >= _batch_until:
				_next_action()
			else:
				_apply_input(_cur_keys, _cur_mouse, _cur_buttons, _cur_screen)
			continue
		if _tick % 4 == 0:
			var cmd = _read_cmd()
			if cmd != null and int(cmd.get("seq", 0)) > _last_seq:
				_last_seq = int(cmd.get("seq", 0))
				_start_batch(cmd.get("actions", []))


func _start_batch(actions: Array) -> void:
	_queue = actions.duplicate()
	_next_action()


var _queue: Array = []


## Следующее действие батча; когда очередь пуста — отпускаем ввод и пишем ack.
func _next_action() -> void:
	if _queue.is_empty():
		_batch_active = false
		_apply_input({}, Vector2.ZERO, {})
		_write_ack()
		_shot()
		return
	var a: Dictionary = _queue.pop_front()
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
	_batch_until = _game_time() + float(a.get("dur", 0.5))
	_batch_active = true


## Игровое время (Game.game_time) — единица длительностей команд.
func _game_time() -> float:
	if game != null:
		var v = _raw(game, "game_time")
		if v is float or v is int:
			return float(v)
	return float(_tick) / 30.0


func _apply_input(keys: Dictionary, mouse: Vector2, buttons: Dictionary, screen: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if player == null or not is_instance_valid(player):
		return
	var ti: Dictionary = {"keys": keys, "mouse": mouse, "mouse_buttons": buttons}
	# Экранный курсор — для кликов по панелям UI (крафт, инвентарь).
	if screen.x >= 0.0:
		ti["screen_mouse"] = screen
	player.set("test_input", ti)


func _to_int_dict(d) -> Dictionary:
	var out: Dictionary = {}
	if d is Dictionary:
		for k in d:
			out[int(str(k))] = bool(d[k])
	return out


# ------------------------------------------------------------------ ФАЙЛЫ

func _read_cmd() -> Variant:
	var p: String = ProjectSettings.globalize_path(OUT_DIR + "cmd.json")
	if not FileAccess.file_exists(p):
		return null
	var txt: String = FileAccess.get_file_as_string(p)
	if txt.strip_edges() == "":
		return null
	var j = JSON.parse_string(txt)
	return j


func _write_ack() -> void:
	var p: String = ProjectSettings.globalize_path(OUT_DIR + "ack.json")
	var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
	f.store_string(JSON.stringify({"seq": _last_seq, "t": Time.get_ticks_msec()}))
	f.close()


func _shot() -> void:
	if player == null or not is_instance_valid(player):
		return
	var img: Image = root.get_texture().get_image()
	if img == null:
		return
	_shot_n += 1
	img.save_png(ProjectSettings.globalize_path(OUT_DIR + "shot.png"))
	img.save_png(ProjectSettings.globalize_path(OUT_DIR + "shot_%d.png" % _last_seq))


func _write_status() -> void:
	var st: Dictionary = {}
	st["seq"] = _last_seq
	st["t"] = Time.get_ticks_msec()
	if player != null and is_instance_valid(player):
		var pos: Vector2 = player.global_position
		st["player"] = {"pos": [pos.x, pos.y], "cell": _cell_of(pos)}
		st["diag"] = {
			"vel": _v2(player, "vel"),
			"hiding": _flag(player, "hiding"),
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
			"house": _flag(player, "house"),
			"paused": bool(paused),
			"ts": Engine.time_scale,
			"ptps": Engine.physics_ticks_per_second,
			"maxsteps": Engine.max_physics_steps_per_frame,
			"fps": _fps(),
			"frame": _tick,
			"players": _player_list(),
			"phys_n": _phys_n,
			"phys_vel": _phys_vel,
			"walk": _phys_walk,
			"mining": _num(player, "mining_progress"),
			"tiles": _tiles_around(),
		}
		var inv = player.get("inv")
		if inv != null:
			var hot: Array = []
			for i in int(inv.get("hotbar_size")):
				var s = inv.get("slots")[i]
				if s == null:
					continue
				var empty: bool = true
				if s.has_method("is_empty"):
					empty = bool(s.call("is_empty"))
				if empty:
					continue
				hot.append({"slot": i, "item": int(s.get("id")), "n": int(s.get("count")), "name": _item_name(int(s.get("id")))})
			st["inv"] = {"hotbar": hot, "selected": int(inv.get("selected"))}
		st["threats"] = _threats().size()
	# Жители Мурграда: где и кто (деревня с заданиями).
	var npcs: Array = []
	if world != null:
		var nlst = _raw(world, "village_npcs")
		if nlst is Array:
			for n in nlst:
				if n == null or not is_instance_valid(n):
					continue
				var cc: Vector2i = world.world_to_cell((n as Node2D).global_position)
				npcs.append({"cell": [cc.x, cc.y], "idx": int(_num(n, "index")),
					"near": bool(_raw(n, "near")), "say": str(_raw(n, "say_text"))})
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
	# камера: экран -> мир
	var cam: Node = null
	if scene != null:
		cam = scene.get("cam")
		if cam == null:
			for c in scene.get_children():
				if c is Camera2D:
					cam = c
					break
	if cam != null:
		st["cam"] = {"pos": [cam.global_position.x, cam.global_position.y],
			"zoom": float(cam.get("zoom").x), "view": [root.size.x, root.size.y]}
	# машины рядом
	var near: Array = []
	if world != null and player != null and is_instance_valid(player):
		var pc: Vector2i = world.world_to_cell(player.global_position)
		for cell in world.get("machines"):
			var d: int = absi(cell.x - pc.x) + absi(cell.y - pc.y)
			if d <= 40:
				var m = world.get("machines")[cell]
				near.append({"cell": [cell.x, cell.y], "kind": String(m.get("kind")),
					"dir": int(m.get("dir"))})
		st["machines"] = near
	if game != null:
		st["game"] = {"time": float(game.get("game_time")), "state": int(game.get("state")),
			"day": int(game.get("day_number"))}
	var p: String = ProjectSettings.globalize_path(OUT_DIR + "status.json")
	var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
	f.store_string(JSON.stringify(st))
	f.close()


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


## Тайлы вокруг котика и ближайшие деревья — как миникарта.
func _tiles_around() -> Dictionary:
	var out: Dictionary = {}
	if world == null or player == null or not is_instance_valid(player):
		return out
	var c: Vector2i = world.world_to_cell(player.global_position)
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
					"alive": str(_raw(p, "alive"))})
	pl.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	out["plants"] = pl.slice(0, 14)
	out["logs"] = _logs_around(c)
	out["ores"] = _ores_around(c)
	return out


## Рудные тайлы вокруг: COPPER_ORE=8, IRON_ORE=9, CRYSTAL_ORE=10, COAL_ORE=11.
func _ores_around(c: Vector2i) -> Array:
	var out: Array = []
	if world == null:
		return out
	for dx in range(-30, 31):
		for dy in range(-18, 19):
			var cc := Vector2i(c.x + dx, c.y + dy)
			var t: int = int(world.get_tile_v(cc))
			if t >= 8 and t <= 11:
				out.append({"cell": [cc.x, cc.y], "tile": t, "d": absi(dx) + absi(dy)})
	out.sort_custom(func(a, b): return int(a["d"]) < int(b["d"]))
	return out.slice(0, 12)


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


func _on_phys() -> void:
	_phys_n += 1
	if player != null and is_instance_valid(player):
		_phys_vel = _v2(player, "vel")
		_phys_walk = _num(player, "walk_anim")


var _phys_n: int = 0
var _phys_vel: Array = [0.0, 0.0]
var _phys_walk: float = 0.0


## Все Player-подобные узлы сцены: кто реально симулируется.
func _player_list() -> Array:
	var out: Array = []
	var stack: Array = []
	if scene != null:
		stack.append(scene)
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == null or not is_instance_valid(n):
			continue
		for c in n.get_children():
			stack.append(c)
		var role = _raw(n, "net_role")
		if role is int:
			out.append({
				"name": str(n.name),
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
		_fps_n = _fps_n * 1000.0 / float(now - _fps_t0)
		_fps_t0 = now
		_fps_n = 0.0
	return round(_fps_n * 10.0) / 10.0


var _fps_t0: int = 0
var _fps_n: float = 0.0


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
	for n in get_nodes_in_group("phantom"):
		if not is_instance_valid(n) or not bool(n.get("alive")) or bool(n.get("harmless")):
			continue
		var d: float = (n as Node2D).global_position.distance_to(player.global_position)
		if d < 160.0:
			out.append({"d": d, "pos": [(n as Node2D).global_position.x, (n as Node2D).global_position.y]})
	return out
