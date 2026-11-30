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
var _step: bool = false
var _start_frame: int = 0
var _route_target := Vector2i(-1, -1)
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
		elif a.begins_with("--io="):
			_out_dir = a.trim_prefix("--io=")
		elif a == "--step":
			_step = true
		elif a.begins_with("--res="):
			var wh: PackedStringArray = a.substr(6).split("x")
			if wh.size() == 2:
				_res = Vector2i(int(wh[0]), int(wh[1]))
	root.size = _res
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
	_boot.call_deferred()


func _boot() -> void:
	world = root.get_node("World")
	game = root.get_node("Game")
	ui = root.get_node("UI")
	hud = ui.get("hud")
	var net: Node = root.get_node("Net")
	net.set("local_profile", {"uid": 0, "nick": _nick, "look": _look})
	if _role == "single":
		net.set("session", {"mode": "single", "seed": _seed, "nick": _nick, "hardcore": false})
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
		_write_json("lobby.json", {"port": _port})
		var deadline: int = Time.get_ticks_msec() + 120000
		while Time.get_ticks_msec() < deadline and not _in_game():
			if _quit_requested():
				return
			if not lobby.ready_peers.is_empty() and lobby.can_start():
				lobby.start_game()
			await process_frame
	else:
		net.set("dedicated", false)
		net.set("upnp_wanted", false)
		var LobbyS2: GDScript = load("res://scripts/net/net_lobby.gd")
		var lobby2 = LobbyS2.ensure(self)
		if lobby2.join("127.0.0.1", _port) != OK:
			push_error(str(lobby2.last_reason))
			quit(2)
			return
		var deadline: int = Time.get_ticks_msec() + 120000
		while Time.get_ticks_msec() < deadline and not _in_game() and is_instance_valid(lobby2) and lobby2.last_reason == "":
			if _quit_requested():
				return
			if lobby2._got_state and not lobby2.started and not lobby2.my_ready:
				lobby2.set_ready(true)
			await process_frame
	if not _in_game():
		push_error("Лобби не запустило игру: " + _role)
		quit(2)
		return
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
			if _quit_requested():
				return
			scene = current_scene
			_pick_player()
			continue
		if Time.get_ticks_msec() - _last_status > 400:
			_last_status = Time.get_ticks_msec()
			_write_status()
		if _batch_active:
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
				if cmd.get("quit", false):
					quit()
					return
				var target = cmd.get("route_to", [])
				if target is Array and target.size() == 2:
					_route_target = Vector2i(int(target[0]), int(target[1]))
				_start_frame = Engine.get_process_frames()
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
		_shot()
		var state := _write_status()
		_write_json("ack.json", {"seq": _last_seq, "t": Time.get_ticks_msec(),
			"start_frame": _start_frame, "end_frame": Engine.get_process_frames(), "status": state})
		return
	var a: Dictionary = _queue.pop_front()
	if a.has("zoom") and player.get("view_zoom") != null:
		player.get("view_zoom").zoom_to(float(a["zoom"]))
	if a.has("hud") and hud != null:
		hud.visible = bool(a["hud"])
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
				click.button_index = MOUSE_BUTTON_LEFT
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
	if player != null and is_instance_valid(player):
		var pos: Vector2 = player.global_position
		st["player"] = {"pos": [pos.x, pos.y], "cell": _cell_of(pos), "nick": player.nick,
			"look": player.look, "peer": player.peer_id, "hp": player.hp}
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
			"tiles": _tiles_around(),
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
		st["panel"] = _panel_status()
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
					"near": bool(n.near), "say": str(n.say_text), "quest": {"level": progress[0],
					"delivered": progress[1], "item": q.item, "name": _item_name(q.item), "need": q.need}})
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
				near.append({"cell": [cell.x, cell.y], "kind": String(m.get("kind")),
					"dir": int(m.get("dir"))})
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
	_write_json("status.json", st)
	return st


func _panel_status() -> Dictionary:
	var panel = ui.get("panel")
	var rows: Array = []
	if panel != null and panel.visible:
		panel._count_inventory()
		var recipes: Array = panel._recipes(panel.STATIONS[panel.station_tab])
		var first := mini(panel.scroll, panel._max_scroll())
		for i in range(first, mini(first + panel.RECIPE_ROWS, recipes.size())):
			var rec: Dictionary = recipes[i]
			var center: Vector2 = panel.get_global_transform_with_canvas() * panel._recipe_row_rect(i - first).get_center()
			rows.append({"item": rec.out, "name": _item_name(rec.out), "status": panel._recipe_code(rec),
				"click": [center.x, center.y]})
	return {"open": panel != null and panel.visible, "recipes": rows}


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
	for n in game.players:
		if not is_instance_valid(n):
			continue
		var role = _raw(n, "net_role")
		if role is int:
			out.append({
				"name": str(n.name),
				"nick": n.nick, "peer": n.peer_id, "look": n.look,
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
	for kind in ["phantom", "ninja"]:
		for n in get_nodes_in_group(kind):
			if not n.alive or (kind == "phantom" and n.harmless) or (kind == "ninja" and n.state == n.St.FREED):
				continue
			var pos: Vector2 = n.global_position
			var d := pos.distance_to(player.global_position)
			if d < 480.0:
				out.append({"kind": kind, "d": d, "cell": _cell_of(pos), "pos": [pos.x, pos.y]})
	out.sort_custom(func(a, b): return a.d < b.d)
	return out
