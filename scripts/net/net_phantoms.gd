class_name NetPhantoms
extends Node
## Фантомы по сети (ADR-002 § 4.2.5, § 4.3, D1, D6; MP-F, #92).
##
## ИИ, путь, свет, урон — только на хосте. Узел живёт под NetPlayers и молчит без сессии.
##
## Хост: в каждом сетевом такте (NetPlayers._send_state, 20 Гц) сверяет группу «phantom»
##   со списком объявленных: новый фантом получает номер (u16, Phantom.net_id) и уходит
##   клиентам событием SPAWN вида NetCodec.Ent.PHANTOM {вид, стая, имя, позиция} по
##   каналу 0; исчезнувший (убит, растворился, сброс мира) — DESPAWN. Клиент, которому
##   только что ушёл снимок мира (NetWorld.synced), получает SPAWN всех живых — после
##   снимка в том же канале, порядок держит ENet. Позиции и флаги — строки по 12 Б
##   (NetCodec._put_phantom) в пакете состояния, только фантомы в зоне интереса
##   клиента (Net.AOI_HALF вокруг его героя, § 4.2.1).
## Клиент: фантом — марионетка (Phantom.net_puppet): ИИ не работает, _draw прежний.
##   Строки копятся в буфер по номеру и рисуются на Net.INTERP_DELAY в прошлом по тем
##   же часам, что и чужие герои (NetPlayers.render_time): интерполяция между пакетами,
##   за последним — экстраполяция не дальше Net.EXTRAP_MAX, скачок дальше SNAP_DIST —
##   без интерполяции. Строк нет дольше STALE (фантом ушёл из зоны интереса) — марионетка
##   прячется до следующей строки.

## Строк фантома нет дольше этого (часы хоста, с) — ушёл из зоны интереса: прячем.
const STALE: float = 0.3
## Скачок между пакетами — телепорт, без интерполяции, px.
const SNAP_DIST: float = 96.0
## Сколько секунд строк держит буфер марионетки.
const BUF_SEC: float = 1.0

var np: NetPlayers = null
## Замеры и проверки сценариев: хост — spawn/despawn/rows; клиент — rx_rows, spawned.
var stats: Dictionary = {}

var _active: bool = false
# --- хост
var _next_id: int = 1
var _known: Dictionary = {}       ## instance_id фантома → Phantom (объявленные)
var _known_ids: Dictionary = {}   ## instance_id → номер: у освобождённого узла его не прочесть
var _peers_sent: Dictionary = {}  ## peer_id → true: получил SPAWN всех живых
var _rows: Array = []             ## строки этого такта (все объявленные фантомы)
# --- клиент
## Номер → Phantom-марионетка.
var puppets: Dictionary = {}
var _buf: Dictionary = {}         ## номер → Array[{t, pos, vel, row}]
## Кот (#176): одна марионетка. Хост шлёт Msg.CAT тем же тактом, что STATE.
var cat_puppet: RainbowCat = null
var _cat_buf: Array = []
var _cat_id: int = 0
var _cat_sent: bool = false       ## хост: кадр кота уходил прошлым тактом
## Ночные птицы: хост шлёт Msg.BIRDS тем же тактом; клиент — марионетки по номеру.
var bird_puppets: Dictionary = {}
var _birds_sent: bool = false
## Котики-мобы (ниндзя, Большой Мур) и звёздочки: хост шлёт Msg.MOBS тем же тактом.
var mob_puppets: Dictionary = {}
var star_puppets: Dictionary = {}
## Мячики (ToyBall, ADR-022): идут строками звёздочек с флагом «мячик», номера у них свои.
var ball_puppets: Dictionary = {}
## Склянки воды (WaterFlask, #1058): строки звёздочек с флагом «склянка», номера свои.
var flask_puppets: Dictionary = {}
## Сколько склянок разбилось на глазах у клиента (сценарии).
var flasks_seen_broken: int = 0
var _mobs_sent: bool = false


func start(p_np: NetPlayers) -> void:
	np = p_np
	Net.session_started.connect(_begin)
	Net.session_ended.connect(_end)
	if Net.is_online():
		_begin()


func _begin() -> void:
	if _active:
		return
	_active = true
	stats = {"spawn": 0, "despawn": 0, "rows": 0, "rx_rows": 0, "spawned": 0, "despawned": 0}
	_known.clear()
	_known_ids.clear()
	_peers_sent.clear()
	_rows.clear()
	_buf.clear()
	_cat_buf.clear()
	_cat_id = 0
	_cat_sent = false
	_birds_sent = false
	_mobs_sent = false
	_free_puppets()
	_free_cat()
	_free_birds()
	_free_mobs()
	_hook()


func _end(_reason: String = "") -> void:
	_active = false
	_known.clear()
	_known_ids.clear()
	_peers_sent.clear()
	_rows.clear()
	_cat_buf.clear()
	_free_puppets()
	_free_cat()
	_free_birds()
	_free_mobs()


# ------------------------------------------------------------------ ХОСТ

## Сетевой такт хоста (из NetPlayers._send_state): объявить новых, убрать исчезнувших,
## разослать живых вошедшим клиентам, собрать строки такта.
func host_sync() -> void:
	if not _active or not Net.is_host():
		return
	# Исчезнувшие — первыми: место в лимите MAX_PHANTOMS у клиента освобождается раньше,
	# чем приходит новый.
	for key in _known.keys():
		if is_instance_valid(_known[key]) and (_known[key] as Phantom).alive \
				and (_known[key] as Phantom).is_inside_tree():
			continue
		_send_all(NetCodec.encode_despawn(NetCodec.Ent.PHANTOM, int(_known_ids.get(key, 0))))
		_known.erase(key)
		_known_ids.erase(key)
		stats["despawn"] = int(stats["despawn"]) + 1
	for n in get_tree().get_nodes_in_group("phantom"):
		var p: Phantom = n as Phantom
		if p == null or not p.alive or _known.has(p.get_instance_id()):
			continue
		p.net_id = _next_id
		_next_id = _next_id % 0xFFFF + 1     # 1..65535, 0 — «не объявлен»
		_known[p.get_instance_id()] = p
		_known_ids[p.get_instance_id()] = p.net_id
		_send_all(_spawn_payload(p))
		stats["spawn"] = int(stats["spawn"]) + 1
	# Вошедшие клиенты (снимок ушёл) — все живые фантомы разом.
	var synced: Dictionary = Game.net_world.synced if Game.net_world != null else {}
	for id in synced:
		if _peers_sent.has(id):
			continue
		_peers_sent[id] = true
		for key in _known:
			Net.send(NetCodec.Msg.SPAWN, _spawn_payload(_known[key]), int(id))
		if _cat_id != 0 and RainbowCat.live != null and is_instance_valid(RainbowCat.live):
			Net.send(NetCodec.Msg.SPAWN, NetCodec.encode_spawn(NetCodec.Ent.CAT, _cat_id,
					{"pos": RainbowCat.live.global_position}), int(id))
	for id in _peers_sent.keys():
		if not synced.has(id):
			_peers_sent.erase(id)
	_rows.clear()
	for key in _known:
		_rows.append((_known[key] as Phantom).net_row())
	_host_cat()
	_host_birds()
	_host_mobs()


## Котики-мобы и звёздочки: строки всех каждым тактом; пустой кадр — один раз, когда пропали.
func _host_mobs() -> void:
	var mobs: Array = []
	for n in get_tree().get_nodes_in_group("cat_mob"):
		var m: CatMob = n as CatMob
		if m != null and not m.net_puppet and m.is_inside_tree() and not m.is_queued_for_deletion():
			mobs.append(m.net_row())
	var stars: Array = []
	for n in get_tree().get_nodes_in_group("shuriken"):
		var s: Shuriken = n as Shuriken
		if s != null and not s.net_puppet and s.is_inside_tree() and not s.is_queued_for_deletion():
			stars.append(s.net_row())
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		var ball: ToyBall = n as ToyBall
		if ball != null and not ball.net_puppet and ball.is_inside_tree() and not ball.is_queued_for_deletion():
			stars.append(ball.net_row())
	for n in get_tree().get_nodes_in_group(WaterFlask.GROUP):
		var flask: WaterFlask = n as WaterFlask
		if flask != null and not flask.net_puppet and flask.is_inside_tree() and not flask.is_queued_for_deletion():
			stars.append(flask.net_row())
	if mobs.is_empty() and stars.is_empty() and not _mobs_sent:
		return
	_mobs_sent = not (mobs.is_empty() and stars.is_empty())
	var payload: PackedByteArray = NetCodec.encode_mobs(mobs, stars)
	for id in _peers_sent:
		Net.send(NetCodec.Msg.MOBS, payload, int(id))


## Птицы: строки всех живых птиц каждым тактом; пустой кадр — один раз, когда улетели.
func _host_birds() -> void:
	var rows: Array = []
	for n in get_tree().get_nodes_in_group("bird"):
		var b: Bird = n as Bird
		if b != null and b.alive and b.is_inside_tree():
			rows.append(b.net_row())
	if rows.is_empty() and not _birds_sent:
		return
	_birds_sent = not rows.is_empty()
	var payload: PackedByteArray = NetCodec.encode_birds(rows)
	for id in _peers_sent:
		Net.send(NetCodec.Msg.BIRDS, payload, int(id))


## Строки фантомов в зоне интереса героя (у хоста герой клиента — прокси).
func rows_for(hero: Node2D) -> Array:
	if hero == null or not is_instance_valid(hero) or _rows.is_empty():
		return []
	var c: Vector2 = hero.global_position
	var out: Array = []
	for r in _rows:
		var d: Vector2 = (r["pos"] as Vector2) - c
		if absf(d.x) <= Net.AOI_HALF.x and absf(d.y) <= Net.AOI_HALF.y:
			out.append(r)
	stats["rows"] = int(stats["rows"]) + out.size()
	return out


## Сколько фантомов объявлено клиентам.
func known_count() -> int:
	return _known.size()


## Кот жив — SPAWN один раз, потом 8 Б на такте. Сел — DESPAWN и пустой CAT один раз,
## как у птиц: раньше пустой кадр уходил каждому клиенту двадцать раз в секунду всю игру.
func _host_cat() -> void:
	var cat: RainbowCat = RainbowCat.live
	var up: bool = cat != null and is_instance_valid(cat) and cat.alive and cat.is_inside_tree()
	if up and cat.net_id == 0:
		cat.net_id = _next_id
		_next_id = _next_id % 0xFFFF + 1
		_send_all(NetCodec.encode_spawn(NetCodec.Ent.CAT, cat.net_id, {"pos": cat.global_position}))
		stats["spawn"] = int(stats["spawn"]) + 1
	elif not up and _cat_id != 0:
		_send_all(NetCodec.encode_despawn(NetCodec.Ent.CAT, _cat_id))
		_cat_id = 0
		stats["despawn"] = int(stats["despawn"]) + 1
	if up:
		_cat_id = cat.net_id
	if not up and not _cat_sent:
		return
	_cat_sent = up
	var row: Dictionary = cat.net_row() if up else {}
	var payload: PackedByteArray = NetCodec.encode_cat(row)
	for id in _peers_sent:
		Net.send(NetCodec.Msg.CAT, payload, int(id))


func _spawn_payload(p: Phantom) -> PackedByteArray:
	return NetCodec.encode_phantom_spawn(p.net_id, {"kind": maxi(0, NetCodec.PHANTOM_KINDS.find(p.kind)),
			"pack": p.pack_id, "name": p.display_name, "pos": p.global_position})


## Каждому клиенту, получившему снимок (до снимка его мир ещё не тот).
func _send_all(payload: PackedByteArray) -> void:
	var msg: int = NetCodec.Msg.SPAWN if payload.size() > 3 else NetCodec.Msg.DESPAWN
	for id in _peers_sent:
		Net.send(msg, payload, int(id))


# ------------------------------------------------------------------ КЛИЕНТ

## SPAWN и DESPAWN принимает NetMachines (MP-E) — и отдаёт вид Ent.PHANTOM сюда:
## уже от хоста, уже после снимка.
func _hook() -> bool:
	if Game.net_machines == null:
		return false
	Game.net_machines.entity_handlers[NetCodec.Ent.PHANTOM] = {"spawn": _on_spawn, "despawn": _on_despawn}
	Game.net_machines.entity_handlers[NetCodec.Ent.CAT] = {"spawn": _on_cat_spawn, "despawn": _on_cat_despawn}
	return true


func _on_spawn(id_: int, data: Dictionary) -> void:
	if not _active or not Net.is_client():
		return
	var d: Dictionary = NetCodec.phantom_spawn_data(id_, data)
	if d.is_empty():
		return
	var id: int = int(d["id"])
	var p: Phantom = puppets[id] if is_instance_valid(puppets.get(id)) else null
	if p == null:
		var host: Node = get_tree().current_scene
		if host == null:
			return
		p = Phantom.create(String(NetCodec.PHANTOM_KINDS[int(d["kind"])]))
		p.net_puppet = true
		p.net_id = id
		host.add_child(p)
		puppets[id] = p
		_buf[id] = []
		stats["spawned"] = int(stats["spawned"]) + 1
	p.pack_id = int(d["pack"])
	if String(d["name"]) != "":
		p.display_name = String(d["name"])
	p.global_position = d["pos"]
	p.spawn_point = d["pos"]
	p.visible = false        # покажется с первой строкой состояния


func _on_cat_spawn(id_: int, data: Dictionary) -> void:
	if not _active or not Net.is_client():
		return
	var pos: Vector2 = data.get("pos", Vector2.ZERO) if typeof(data.get("pos")) == TYPE_VECTOR2 else Vector2.ZERO
	if not is_instance_valid(cat_puppet):
		var host: Node = get_tree().current_scene
		if host == null:
			host = get_tree().root
		cat_puppet = RainbowCat.create(pos)
		cat_puppet.net_puppet = true
		cat_puppet.name = "RainbowCat"
		host.add_child(cat_puppet)
		stats["spawned"] = int(stats["spawned"]) + 1
	cat_puppet.net_id = id_
	cat_puppet.global_position = pos
	cat_puppet.visible = true
	_cat_buf.clear()


func _on_cat_despawn(_id: int) -> void:
	if not _active or not Net.is_client():
		return
	_free_cat()
	stats["despawned"] = int(stats["despawned"]) + 1


## Строка Msg.CAT (часы — те же, что у STATE этого такта).
## Пустой кадр — кот сел: марионетку прячем, DESPAWN снимет её по каналу 0.
## Непустой без SPAWN — всё равно рисуем: кадр сам говорит, что кот снаружи.
func on_cat(t: float, row: Dictionary) -> void:
	if not _active or not Net.is_client():
		return
	if row.is_empty():
		return
	if not is_instance_valid(cat_puppet):
		_on_cat_spawn(int(row.get("id", 1)), {"pos": row["pos"]})
	if not is_instance_valid(cat_puppet):
		return
	if not _cat_buf.is_empty() and t - float(_cat_buf[_cat_buf.size() - 1]["t"]) > STALE:
		_cat_buf.clear()
	_cat_buf.append({"t": t, "pos": row["pos"], "row": row})
	while _cat_buf.size() > 2 and float(_cat_buf[0]["t"]) < t - BUF_SEC:
		_cat_buf.pop_front()
	stats["rx_rows"] = int(stats["rx_rows"]) + 1


func _on_despawn(id: int) -> void:
	if not _active or not Net.is_client():
		return
	_remove(id)
	stats["despawned"] = int(stats["despawned"]) + 1


## Строки пакета состояния (NetPlayers._on_state): t — часы хоста этого такта, с.
func on_state(t: float, rows: Array) -> void:
	if not _active:
		return
	for row in rows:
		var id: int = int(row["id"])
		if not _buf.has(id):
			continue          # SPAWN ещё не дошёл (каналы разные) — строку пропускаем
		var b: Array = _buf[id]
		# Перерыв (фантом выходил из зоны интереса): старые строки не интерполируем.
		if not b.is_empty() and t - float(b[b.size() - 1]["t"]) > STALE:
			b.clear()
		b.append({"t": t, "pos": row["pos"], "vel": row["vel"], "row": row})
		while b.size() > 2 and float(b[0]["t"]) < t - BUF_SEC:
			b.pop_front()
		stats["rx_rows"] = int(stats["rx_rows"]) + 1


## Марионетки — в кадре отрисовки, после NetPlayers._process (часы рисования).
func _process(_delta: float) -> void:
	if not _active or not Net.is_client() or np == null:
		return
	if Game.net_machines != null and not Game.net_machines.entity_handlers.has(NetCodec.Ent.CAT):
		_hook()                 # NetMachines заводится отложенно; кот — отдельно от фантома
	var rt: float = np.render_time
	for id in puppets.keys():
		if not is_instance_valid(puppets[id]):
			puppets.erase(id)
			_buf.erase(id)
			continue
		var p: Phantom = puppets[id]
		var b: Array = _buf.get(id, [])
		if b.is_empty() or rt - float(b[b.size() - 1]["t"]) > STALE:
			p.visible = false
			continue
		p.visible = true
		_interp(p, b, rt)
	_interp_cat(rt)


## Интерполяция марионетки между строками (Net.sample — как у героев).
func _interp(p: Phantom, b: Array, rt: float) -> void:
	var s: Array = Net.sample(b, rt, NetCodec.PHF_ON_GROUND, SNAP_DIST)
	p.net_apply(s[0], s[1], s[2])


func _interp_cat(rt: float) -> void:
	if not is_instance_valid(cat_puppet):
		return
	if _cat_buf.is_empty() or rt - float(_cat_buf[_cat_buf.size() - 1]["t"]) > STALE:
		cat_puppet.visible = false
		return
	cat_puppet.visible = true
	var last: Dictionary = _cat_buf[_cat_buf.size() - 1]
	var pos: Vector2 = last["pos"]
	var row: Dictionary = last["row"]
	if rt < float(last["t"]) and _cat_buf.size() >= 2:
		var a: Dictionary = _cat_buf[_cat_buf.size() - 2]
		var f: float = (rt - float(a["t"])) / maxf(float(last["t"]) - float(a["t"]), 0.0001)
		f = clampf(f, 0.0, 1.0)
		pos = (a["pos"] as Vector2).lerp(last["pos"], f)
		row = last["row"] if f >= 0.5 else a["row"]
	cat_puppet.net_apply(pos, row)


## Кадр Msg.BIRDS: новые номера — новые марионетки, пропавшие — снимаем.
func on_birds(rows: Array) -> void:
	if not _active or not Net.is_client():
		return
	var seen: Dictionary = {}
	for r in rows:
		var id: int = int(r["id"])
		seen[id] = true
		var b: Bird = bird_puppets[id] if is_instance_valid(bird_puppets.get(id)) else null
		if b == null:
			var host: Node = get_tree().current_scene
			if host == null:
				return
			b = Bird.create(r["pos"], id)
			b.net_puppet = true
			b.net_id = id
			host.add_child(b)
			b.global_position = r["pos"]
			bird_puppets[id] = b
			stats["spawned"] = int(stats["spawned"]) + 1
		b.net_apply(r)
	for id in bird_puppets.keys():
		if seen.has(id):
			continue
		if is_instance_valid(bird_puppets[id]):
			(bird_puppets[id] as Node).queue_free()
		bird_puppets.erase(id)
		stats["despawned"] = int(stats["despawned"]) + 1


## Кадр Msg.MOBS: марионетки котиков-мобов и звёздочек по номерам.
func on_mobs(d: Dictionary) -> void:
	if not _active or not Net.is_client():
		return
	var host: Node = get_tree().current_scene
	if host == null:
		return
	var seen: Dictionary = {}
	for r in d["mobs"]:
		var id: int = int(r["id"])
		seen[id] = true
		var m: CatMob = mob_puppets[id] if is_instance_valid(mob_puppets.get(id)) else null
		if m == null:
			if int(r["kind"]) == CatMob.Kind.GIANT:
				m = GiantCat.create(r["pos"], id)
			elif int(r["kind"]) == CatMob.Kind.WORM:
				m = GiantWorm.create(r["pos"], id)
			elif int(r["kind"]) == CatMob.Kind.KITTEN:
				m = Kitten.create(r["pos"], 0)   # чей он и что делает — в флагах строки (net_apply)
			else:
				m = NinjaCat.create(r["pos"], id)
			m.net_puppet = true
			m.net_id = id
			host.add_child(m)
			m.global_position = r["pos"]
			mob_puppets[id] = m
			stats["spawned"] = int(stats["spawned"]) + 1
		m.net_apply(r)
	for id in mob_puppets.keys():
		if seen.has(id):
			continue
		if is_instance_valid(mob_puppets[id]):
			var gone: Node2D = mob_puppets[id]
			# Спасённый котёнок убежал в дом: дымка, как у ниндзя, ему не нужна.
			if not (gone is Kitten and (gone as Kitten).state == Kitten.St.HOME):
				CatMob.puff(gone.global_position)
			gone.queue_free()
		mob_puppets.erase(id)
	var seen_s: Dictionary = {}
	var seen_b: Dictionary = {}
	var seen_f: Dictionary = {}
	for r in d["stars"]:
		var sid: int = int(r["id"])
		if bool(r.get("flask", false)):
			seen_f[sid] = true
			var flask: WaterFlask = flask_puppets[sid] if is_instance_valid(flask_puppets.get(sid)) else null
			if flask == null:
				flask = WaterFlask.puppet(r["pos"], sid)
				host.add_child(flask)
				flask.global_position = r["pos"]
				flask_puppets[sid] = flask
			flask.net_apply(r)
			continue
		if bool(r.get("ball", false)):
			seen_b[sid] = true
			var ball: ToyBall = ball_puppets[sid] if is_instance_valid(ball_puppets.get(sid)) else null
			if ball == null:
				ball = ToyBall.puppet(r["pos"], sid)
				host.add_child(ball)
				ball.global_position = r["pos"]
				ball_puppets[sid] = ball
			ball.net_apply(r)
			continue
		seen_s[sid] = true
		var s: Shuriken = star_puppets[sid] if is_instance_valid(star_puppets.get(sid)) else null
		if s == null:
			s = Shuriken.create(r["pos"], r["vel"], null)
			s.net_puppet = true
			s.net_id = sid
			host.add_child(s)
			s.global_position = r["pos"]
			star_puppets[sid] = s
		s.net_apply(r)
	for sid in star_puppets.keys():
		if seen_s.has(sid):
			continue
		if is_instance_valid(star_puppets[sid]):
			(star_puppets[sid] as Node).queue_free()
		star_puppets.erase(sid)
	for bid in ball_puppets.keys():
		if seen_b.has(bid):
			continue
		if is_instance_valid(ball_puppets[bid]):
			(ball_puppets[bid] as Node).queue_free()
		ball_puppets.erase(bid)
	# Склянки, которых больше нет в кадре, разбились у хоста: звон и брызги — там, где её видно.
	for fid in flask_puppets.keys():
		if seen_f.has(fid):
			continue
		if is_instance_valid(flask_puppets[fid]):
			var gone_f: WaterFlask = flask_puppets[fid]
			WaterFlask.burst(gone_f.global_position, gone_f.liquid())
			NpcSpell.splash(gone_f.global_position, gone_f.potion, int(fid))   # жители у каждого свои (ADR-029 § 25)
			flasks_seen_broken += 1
			gone_f.queue_free()
		flask_puppets.erase(fid)


func _free_mobs() -> void:
	for id in mob_puppets.keys():
		if is_instance_valid(mob_puppets[id]):
			(mob_puppets[id] as Node).queue_free()
	mob_puppets.clear()
	for id in star_puppets.keys():
		if is_instance_valid(star_puppets[id]):
			(star_puppets[id] as Node).queue_free()
	star_puppets.clear()
	for id in ball_puppets.keys():
		if is_instance_valid(ball_puppets[id]):
			(ball_puppets[id] as Node).queue_free()
	ball_puppets.clear()
	for id in flask_puppets.keys():
		if is_instance_valid(flask_puppets[id]):
			(flask_puppets[id] as Node).queue_free()
	flask_puppets.clear()


func _free_birds() -> void:
	for id in bird_puppets.keys():
		if is_instance_valid(bird_puppets[id]):
			(bird_puppets[id] as Node).queue_free()
	bird_puppets.clear()


func _free_cat() -> void:
	_cat_buf.clear()
	_cat_id = 0
	if is_instance_valid(cat_puppet):
		cat_puppet.queue_free()
	cat_puppet = null


func _remove(id: int) -> void:
	var ok: bool = is_instance_valid(puppets.get(id))
	var p: Phantom = puppets[id] if ok else null
	puppets.erase(id)
	_buf.erase(id)
	if p == null:
		return
	# Из дерева сразу: в этом же кадре может прийти новый, а лимит MAX_PHANTOMS
	# считает группу.
	if p.get_parent() != null:
		p.get_parent().remove_child(p)
	p.queue_free()


func _free_puppets() -> void:
	for id in puppets.keys():
		_remove(int(id))
	puppets.clear()
	_buf.clear()
