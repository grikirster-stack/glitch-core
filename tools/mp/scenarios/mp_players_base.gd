extends MpScenarioBase
## Общее сценариев «Игроки по сети» (MP-D, #89): mp_move, mp_actions, mp_feedback.
##
## Хост находит прокси клиента i по uid, клиент — марионетку по uid. Телепорт героя
## клиента делает хост (переставить прокси → жёсткая поправка владельцу): так же,
## как возрождение. Данные между процессами (план сценария, траектории для замера)
## идут файлами user://mp_share/<порт>_<ключ>.bin — процессы на одной машине, порт
## сессии у каждого запуска свой; хост стирает файлы в конце.

const SHARE_DIR: String = "user://mp_share/"


func np() -> NetPlayers:
	return scene.get("net_players") as NetPlayers


## peer_id игрока с этим uid (−1 — нет такого). Хост знает uid всех; клиенту приходит
## только свой (Net.roster_for), остальных он узнаёт по карте хоста сценария
## (MpRunner.roster_share_path) — и только тех, кто сейчас в его списке игроков.
func peer_of_uid(uid: int) -> int:
	for id in Net.peers:
		if int(Net.peers[id].get("uid", 0)) == uid:
			return int(id)
	if is_host_side():
		return -1
	var path: String = MpRunner.roster_share_path(_share_port())
	if not FileAccess.file_exists(path):
		return -1
	var map = bytes_to_var(FileAccess.get_file_as_bytes(path))
	if map is Dictionary and map.has(uid) and Net.peers.has(int(map[uid])):
		return int(map[uid])
	return -1


## Хост: прокси клиента i. Клиент: марионетка клиента i (у себя — null).
func hero_of(i: int) -> Player:
	var n: NetPlayers = np()
	if n == null:
		return null
	return n.heroes.get(peer_of_uid(client_uid(i))) as Player


## Ждать, пока у хоста появятся прокси всех клиентов и придёт их ввод.
func wait_proxies(n: int, timeout: float) -> bool:
	return await wait_until(func() -> bool:
		for i in n:
			var p: Player = hero_of(i)
			if p == null or not np()._st.has(p.peer_id) or int(np()._st[p.peer_id]["rx"]) < 5:
				return false
		return true, maxf(timeout, BARRIER_LIMIT))


## Клиент: ждать марионеток остальных клиентов.
func wait_puppets(others: Array, timeout: float) -> bool:
	return await wait_until(func() -> bool:
		for i in others:
			var p: Player = hero_of(int(i))
			if p == null or (np()._buf.get(p.peer_id, []) as Array).size() < 3:
				return false
		return true, timeout)


## Хост: поставить прокси в точку (поправка владельцу) и дождаться, пока владелец
## её принял (пакеты ввода с новой эпохой, позиция рядом).
func teleport_proxy(p: Player, pos: Vector2, timeout: float = 3.0) -> bool:
	p.global_position = pos
	p.vel = Vector2.ZERO
	await wait(0.1)
	return await wait_until(func() -> bool:
		var st: Dictionary = np()._st.get(p.peer_id, {})
		return not st.is_empty() and not bool(st["corr"]) and p.global_position.distance_to(pos) < 24.0,
		timeout)


## Ровное место у лагеря под склад и котолёт: 11 клеток одной высоты, небо над ними, под ногами
## земля, а не вода, и озера рядом нет (сид 4242: «ровное место» было песком на берегу озера —
## выброшенное уплывало, вода затекала в выкопанный пруд, очередь прилавка упиралась в воду).
## away — клетка, от которой держаться дальше gap клеток по x (склад и сундук «вдали от него»).
## Жителей рядом тоже нет: правая кнопка по котику — разговор, а не стройка (сид 20261227 — площадка вышла
## у ног Зелёнчика, и ни зеркало, ни огонёк клиента там не вставали).
func flat_cell(away: int = -1, gap: int = 0) -> Vector2i:
	var bx: int = World.beacon_cell.x
	for dx in range(20, 120):
		for side in [1, -1]:
			var x: int = bx + side * dx
			if away >= 0 and absi(x - away) <= gap:
				continue
			var g: int = World.surface[x]
			var flat: bool = true
			for cc in range(x - 3, x + 8):
				if World.surface[clampi(cc, 0, World.W - 1)] != g:
					flat = false
					break
			if not flat or _cats_near(x, g):
				continue
			var ok_air: bool = true
			for cc in range(x - 3, x + 8):
				if not World.is_solid_cell(Vector2i(cc, g)):
					ok_air = false
				for dy in range(1, 10):
					if World.get_tile(cc, g - dy) != IDs.T.AIR or World.machines.has(Vector2i(cc, g - dy)):
						ok_air = false
			for cc in range(x - 8, x + 13):
				for dy in range(-3, 4):
					if World.get_tile(cc, g + dy) == IDs.T.WATER:
						ok_air = false
			if ok_air and World.is_solid_cell(Vector2i(x, g)):
				return Vector2i(x, g - 1)
	return _make_flat()


## Стоит ли рядом с площадкой у столбца x житель.
func _cats_near(x: int, g: int) -> bool:
	for group in ["village_cat", "city_cat", "yard_neighbour"]:
		for cat in get_tree().get_nodes_in_group(group):
			var c: Vector2i = World.world_to_cell((cat as Node2D).global_position)
			if c.x >= x - 8 and c.x <= x + 13 and absi(c.y - g) <= 12:
				return true
	return false


## Ровного места у лагеря нет — делаем его сами. На холмистом сиде 2718 такое место у лагеря одно, и
## его занимал двор Снежка (mp_fair_server, mp_workers): flat_cell возвращал (−1, −1), и сценарий
## падал на «ровная площадка есть» или ошибкой на World.machines[c]. Первый столбец в 40–120 клетках
## от маяка, где рядом нет воды, лавы и построек: 11 столбцов на высоте его земли, небо над ними,
## земля под ними. На сидах CI ровное место находится и так — сюда не доходит.
## World.surface о насыпи не знает (там прежняя трава), поэтому высоту помним сами (_pads): surface_stand
## ставил героя клиента под площадку (сид 2026, mp_team_ghost).
var _pads: Dictionary = {}


func _make_flat() -> Vector2i:
	var bx: int = World.beacon_cell.x
	for dx in range(40, 120, 4):
		for side in [1, -1]:
			var x: int = bx + side * dx
			if x < 16 or x > World.W - 16:
				continue
			var g: int = World.surface[x]
			if g > World.SEA_LEVEL - 2 or not _clear_around(x, g) or _cats_near(x, g):
				continue
			for cc in range(x - 3, x + 8):
				_pads[cc] = g
				for y in range(g - 10, g):
					World.set_tile(cc, y, IDs.T.AIR)
				for y in range(g, g + 4):
					if not World.is_solid_cell(Vector2i(cc, y)):
						World.set_tile(cc, y, IDs.T.DIRT)
			return Vector2i(x, g - 1)
	return Vector2i(-1, -1)


## Вокруг будущей площадки нет воды, лавы и построек.
func _clear_around(x: int, g: int) -> bool:
	for cc in range(x - 8, x + 13):
		for dy in range(-10, 5):
			var c := Vector2i(cc, g + dy)
			var t: int = World.get_tile(c.x, c.y)
			if t == IDs.T.WATER or t == IDs.T.LAVA or World.machines.has(c):
				return false
	return true


## Дойти своим героем до x шагом — по улице или в гостях. На медленной машине котик пробегает за кадр больше
## допуска и проскакивает место, а отпустил клавишу — ещё скользит: заметили — возвращаемся. Клавишу держим,
## пока котик не прошёл сколько надо, а не кадр: на быстрой машине кадр короче такта физики, и такое нажатие
## котик не замечает (CI: прилавок в шаге от двери — а он так и стоял у двери).
func walk_to(x: float, near: float = 5.0) -> bool:
	for turn in 12:
		var left: float = absf(x - player.global_position.x)
		if left < near:
			return true
		var way: float = signf(x - player.global_position.x)
		var key: int = KEY_D if way > 0.0 else KEY_A
		# Издалека — до последних полклетки, рядом — полпути: дальше скользит сам.
		var stop: float = 10.0 if left > 24.0 else left * 0.5
		hold(key)
		var came: bool = await wait_until(func() -> bool: return (x - player.global_position.x) * way < stop, 8.0)
		release(key)
		await wait(0.35)
		if not came:
			break   # упёрся
	return absf(player.global_position.x - x) < near


## Точка «стоя на поверхности» в столбце x (или рядом), не в стене.
func surface_stand(x: int) -> Vector2:
	for dx in [0, 1, -1, 2, -2, 3, -3, 4, -4]:
		var cx: int = clampi(x + int(dx), 2, World.W - 3)
		var p: Vector2 = Vector2(float(cx * World.TILE) + 8.0, float(int(_pads.get(cx, World.surface[cx])) * World.TILE) - 11.0)
		if not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			return p
	return World.spawn_point


## Ни одной вентиляции ближе d px.
func far_from_vents(pos: Vector2, d: float) -> bool:
	for v in World.vents:
		if World.cell_to_world(v).distance_to(pos) < d:
			return false
	return true


## Точка на поверхности без вентиляций рядом, начиная со столбца x0 в сторону dir.
func vent_free_spot(x0: int, dir: int) -> Vector2:
	for k in 60:
		var p: Vector2 = surface_stand(x0 + dir * k * 3)
		if far_from_vents(p, 96.0):
			return p
	return surface_stand(x0)


static func p95(v: PackedFloat32Array) -> float:
	if v.is_empty():
		return 0.0
	var s: PackedFloat32Array = v.duplicate()
	s.sort()
	return s[clampi(int(ceil(0.95 * s.size())) - 1, 0, s.size() - 1)]


static func vmax(v: PackedFloat32Array) -> float:
	var m: float = 0.0
	for x in v:
		m = maxf(m, x)
	return m


static func wall_clock() -> float:
	return Time.get_unix_time_from_system()


## Принятые события UI.net_event (звук по имени / FX по виду) не дальше d от точки.
static func events_near(type: int, key: String, value, pos: Vector2, d: float) -> int:
	var n: int = 0
	for e in UI.net_events:
		if int(e["type"]) == type and e.get(key) == value and (e["pos"] as Vector2).distance_to(pos) <= d:
			n += 1
	return n


## Есть ли у клиента приём дельт мира (MP-C, #88): без него тайлы у второго клиента
## не меняются, и эта часть приёмки ждёт MP-C.
static func has_world_deltas() -> bool:
	return Net._handlers.has(NetCodec.Msg.TILES)


# ------------------------------------------------------------------ ФАЙЛЫ ОБМЕНА

func _share_port() -> int:
	if is_host_side():
		return mp().port
	# Сессия дописывает порт после рукопожатия. До него он уже есть в --mp-join.
	var from_session: int = int(Net.session.get("port", 0))
	if from_session != 0:
		return from_session
	var joined: Dictionary = Net.parse_args(OS.get_cmdline_user_args())
	return int(joined.get("join_port", 0))


func _share_path(key: String) -> String:
	return SHARE_DIR + "%d_%s.bin" % [_share_port(), key]


func share_put(key: String, value) -> void:
	DirAccess.make_dir_recursive_absolute(SHARE_DIR)
	var f: FileAccess = FileAccess.open(_share_path(key), FileAccess.WRITE)
	if f != null:
		f.store_buffer(var_to_bytes(value))
		f.close()


func share_get(key: String):
	var path: String = _share_path(key)
	if not FileAccess.file_exists(path):
		return null
	return bytes_to_var(FileAccess.get_file_as_bytes(path))


## Хост: стереть файлы обмена этого запуска.
func share_clear(keys: Array) -> void:
	for k in keys:
		var path: String = _share_path(String(k))
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
