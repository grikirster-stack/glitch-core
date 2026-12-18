class_name NetMachines
extends Node
## Машины и предметы по сети (ADR-002, MP-E #90; § 4.2.1, § 4.2.4, § 4.3).
## Узел живёт под Game рядом с NetWorld (секция «СЕТЬ» game.gd) и идёт в физическом
## кадре сразу после него: дельты тайлов такта уходят раньше построек и предметов —
## клиент ставит машину и пускает предмет уже по новым тайлам. Без сессии молчит.
##
## Постройка и снос (§ 4.2.1): хост раз в сетевой такт (20 Гц) сверяет World.machines
##   со своим списком; новая машина — MACHINE_ADD = var_to_bytes(save_state()) всем
##   клиентам в рассылке (NetWorld.synced), снесённая — MACHINE_DEL = u32 клетка.
## Состояние (§ 4.2.4): раз в 0.25 с (Net.MACHINE_HZ) хост собирает net_state() машин
##   в зоне интереса клиента (±Net.AOI_HALF вокруг его героя) и шлёт MACHINES только с
##   теми, чей net_state() изменился с прошлой отправки этому клиенту. Выстрел турели —
##   в ближайший такт, не ждёт 4 Гц. Мягкий предел (§ 4.3): если хост отдаёт клиенту
##   больше Net.SOFT_BUDGET Б/с, машины переходят на 1 Гц.
## Предметы (§ 4.2.1): хост выдаёт предмету net_id и шлёт SPAWN (вид ENT_ITEM, запись
##   ItemEntity.net_record() + мешок) клиенту, в чью зону интереса он попал; при смене
##   числа, приземлении, отказе в подборе — SPAWN заново (обновление); исчез —
##   DESPAWN тем, кто его знает. У клиента предмет — марионетка (item_entity.gd).
## Вход: снимок (NetWorld) уже несёт машины и предметы. Новый клиент в рассылке — его
##   кэш пуст: машины в зоне придут net_state, предметы — SPAWN; предметы снимка у
##   клиента без net_id убираются (их заменят марионетки с номерами хоста).

## Вид сущности в SPAWN/DESPAWN. Остальные виды (фантомы — MP-F) — entity_handlers.
const ENT_ITEM: int = 1
## Машины раз в столько сетевых тактов: 20 / 4 Гц.
const MACHINE_EVERY: int = Net.TICK_HZ / Net.MACHINE_HZ
## Сверх мягкого предела — 1 Гц.
const SLOW_EVERY: int = Net.TICK_HZ
## Центр зоны интереса — с шагом ZONE_SNAP px: герой, переступающий на месте, не
## заставляет заново обходить машины его зоны.
const ZONE_SNAP: float = 32.0
## Окно замеров трафика, тактов (1 с).
const WINDOW_TICKS: int = Net.TICK_HZ

## Чужие виды сущностей: kind → {spawn: Callable(id, data), despawn: Callable(id)}.
var entity_handlers: Dictionary = {}

# --- хост
## Мягкий предел, Б/с на клиента (сценарий меряет и с другим).
var soft_budget: int = Net.SOFT_BUDGET
## true — машины идут раз в секунду (трафик сверх мягкого предела).
var slow: bool = false

var _frame: int = 0
var _tick: int = 0
## хост: клиент → {"ms": {клетка: net_state, отправленный ему}, "items": {net_id: true}}
var _peers: Dictionary = {}
var _snap_seen: int = 0
var _machines: Dictionary = {}  ## хост: клетка (y·W + x) → машина, какой её знают клиенты
var _last: Dictionary = {}      ## хост: клетка → net_state прошлого машинного такта
var _ids: Dictionary = {}       ## хост: клетка → instance_id той машины

var _items: Dictionary = {}     ## хост: net_id → ItemEntity
var _item_sig: Dictionary = {}  ## хост: net_id → подпись (число, приземлён, мешок)
var _next_item: int = 1
var _rate_prev: int = 0
var _puppets: Dictionary = {}   ## клиент: net_id → ItemEntity
var _snap_got: int = 0


func _ready() -> void:
	set_physics_process(false)
	Net.session_started.connect(_on_session_started)
	Net.session_ended.connect(_on_session_ended)
	Net.on(NetCodec.Msg.MACHINE_ADD, _on_add)
	Net.on(NetCodec.Msg.MACHINE_DEL, _on_del)
	Net.on(NetCodec.Msg.MACHINES, _on_machines)
	Net.on(NetCodec.Msg.SPAWN, _on_spawn)
	Net.on(NetCodec.Msg.DESPAWN, _on_despawn)
	if Net.is_online() and Net.session.has("mode"):
		_on_session_started()


# ------------------------------------------------------------------ СЕССИЯ

func _on_session_started() -> void:
	_frame = 0
	_tick = 0
	_peers.clear()
	_machines.clear()
	_last.clear()
	_ids.clear()
	_items.clear()
	_item_sig.clear()
	_puppets.clear()
	_snap_seen = Game.net_world.snapshots_sent if Game.net_world != null else 0
	_snap_got = 0
	slow = false
	_rate_prev = _net_total()
	if Net.is_host():
		_scan_machines(false)
		# Предметы, упавшие до сессии, — тоже в рассылку.
		for e in Save._item_nodes():
			e.add_to_group(ItemEntity.NET_GROUP)
	set_physics_process(true)


func _on_session_ended(_reason: String) -> void:
	_peers.clear()
	_puppets.clear()
	set_physics_process(false)


# ------------------------------------------------------------------ ТАКТ

func _physics_process(_delta: float) -> void:
	if Net.is_host():
		_frame += 1
		if _frame % NetWorld.TICK_FRAMES == 0:
			_host_tick()
	elif Net.is_client():
		_client_tick()


func _host_tick() -> void:
	_tick += 1
	_sync_peers()
	var send: bool = not _peers.is_empty()
	_scan_machines(send)
	if not send:
		return
	if _tick % WINDOW_TICKS == 0:
		_check_budget()
	var every: int = SLOW_EVERY if slow else MACHINE_EVERY
	var machine_tick: bool = _tick % every == 0
	_scan_items(machine_tick)
	if machine_tick:
		send_states()


## Клиенты в рассылке — те, кому NetWorld отдал снимок. Новый — с пустым кэшем;
## снимок заново тому, кто уже был (сверка разошлась), — кэш пуст у всех.
func _sync_peers() -> void:
	var nw: NetWorld = Game.net_world
	for id in _peers.keys():
		if not nw.synced.has(id):
			_peers.erase(id)
	var fresh: int = 0
	for id in nw.synced:
		if not _peers.has(id):
			_peers[id] = {"ms": {}, "items": {}}
			fresh += 1
	if nw.snapshots_sent != _snap_seen:
		if nw.snapshots_sent - _snap_seen > fresh:
			for id in _peers:
				_peers[id] = {"ms": {}, "items": {}}
		_snap_seen = nw.snapshots_sent


## Мягкий предел (§ 4.3): всё, что Net отдал за секунду, на одного клиента.
func _check_budget() -> void:
	var total: int = _net_total()
	var rate: int = (total - _rate_prev) / maxi(1, _peers.size())
	_rate_prev = total
	slow = rate > soft_budget


func _net_total() -> int:
	var s: int = 0
	for k in Net.sent_bytes:
		s += int(Net.sent_bytes[k])
	return s


# ------------------------------------------------------------------ ХОСТ: ПОСТРОЙКИ

## Сверить World.machines со списком, который знают клиенты: новые — MACHINE_ADD,
## пропавшие и заменённые — MACHINE_DEL (send = false — только запомнить).
func _scan_machines(send: bool) -> void:
	var matched: int = 0
	for c in World.machines:
		var m = World.machines[c]
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var idx: int = c.y * World.W + c.x
		var iid: int = m.get_instance_id()
		matched += 1
		if int(_ids.get(idx, 0)) == iid:
			continue
		if _ids.has(idx) and send:
			_send_del(idx)                   # та же клетка, другая машина: замена
		_ids[idx] = iid
		_machines[idx] = m
		_last.erase(idx)
		if send:
			_send_add(m)
	if matched == _ids.size():
		return
	for idx in _ids.keys():
		var m = _machines.get(idx)
		var c: Vector2i = Vector2i(idx % World.W, idx / World.W)
		if is_instance_valid(m) and not m.is_queued_for_deletion() and World.machines.get(c) == m:
			continue
		_ids.erase(idx)
		_machines.erase(idx)
		_last.erase(idx)
		if send:
			_send_del(idx)


func _send_add(m) -> void:
	# uid хозяина — ключ к его герою на сервере: клиентам идёт метка (Chest.owner_tag),
	# как в снимке входа (Save.gather_join). Сундук, ящик запроса, нора червя. «Кто поставил»
	# (placed_by) — тоже uid: клиентам не идёт вовсе.
	var payload: PackedByteArray = NetCodec.encode_machine_add(MachineBase.for_client(m.save_state()))
	for id in _peers:
		_peers[id]["ms"].erase(m.cell.y * World.W + m.cell.x)
		Net.send(NetCodec.Msg.MACHINE_ADD, payload, id)


## Хост: запись постройки m — клиентам заново (MACHINE_ADD; у клиента та же постройка берёт
## состояние, load_state). Для того, что в хвост net_state не помещается: ники на табличке
## помощников соседа (KeeperPost). Постройку, которой клиенты ещё не знают, пришлёт обход.
func resend(m) -> void:
	if not Net.is_host() or not is_instance_valid(m) or not _machines.values().has(m):
		return
	_send_add(m)


func _send_del(idx: int) -> void:
	var payload: PackedByteArray = NetCodec.encode_u32(idx)
	for id in _peers:
		_peers[id]["ms"].erase(idx)
		Net.send(NetCodec.Msg.MACHINE_DEL, payload, id)


# ------------------------------------------------------------------ ХОСТ: СОСТОЯНИЕ

## Машинный такт: каждому клиенту — изменённые net_state машин его зоны интереса.
## net_state каждой машины строится один раз за такт и сравнивается с прошлым (_last):
## изменённые идут всем клиентам, у кого машина в зоне. Клиенту, чья зона сдвинулась
## (герой ушёл дальше ZONE_SNAP) или кто только вошёл, — полный проход по его кэшу:
## машины, вошедшие в зону, получат своё состояние.
func send_states() -> void:
	var changed: Array = []
	for idx in _machines:
		var m = _machines[idx]
		if not is_instance_valid(m):
			continue
		var st: PackedByteArray = m.net_state()
		if _last.get(idx) != st:
			_last[idx] = st
			changed.append(idx)
	var out: Dictionary = {}
	for id in _peers:
		var pd: Dictionary = _peers[id]
		var cache: Dictionary = pd["ms"]
		var has_c: Array = [false]
		var rect: Rect2 = _aoi(id, has_c)
		var list: Array = []
		if bool(pd.get("full", true)) or pd.get("rect") != rect:
			pd["full"] = false
			pd["rect"] = rect
			for idx in _machines:
				var m = _machines[idx]
				if not is_instance_valid(m) or (has_c[0] and not rect.has_point(m.global_position)):
					continue
				var st = _last.get(idx)
				if st == null or cache.get(idx) == st:
					continue
				cache[idx] = st
				list.append([idx, st])
		else:
			for idx in changed:
				if has_c[0] and not rect.has_point(_machines[idx].global_position):
					continue
				cache[idx] = _last[idx]
				list.append([idx, _last[idx]])
		out[id] = list
	for id in out:
		_send_states_to(id, out[id])


func _send_states_to(id: int, list: Array) -> void:
	if list.is_empty():
		return
	var payload: PackedByteArray = NetCodec.encode_machines(list)
	Net.send(NetCodec.Msg.MACHINES, payload, id)


## Зона интереса клиента: ±Net.AOI_HALF вокруг его героя (Game.players, peer_id).
## Героя нет (он ещё не поставлен) — has[0] = false: зона — весь мир.
func _aoi(peer: int, has: Array) -> Rect2:
	for p in Game.players:
		if is_instance_valid(p) and int(p.get("peer_id")) == peer:
			has[0] = true
			var c: Vector2 = (p.global_position / ZONE_SNAP).round() * ZONE_SNAP
			return Rect2(c - Net.AOI_HALF, Net.AOI_HALF * 2.0)
	has[0] = false
	return Rect2()


# ------------------------------------------------------------------ ХОСТ: ПРЕДМЕТЫ

## Предметы: новые — номер; изменённые — обновление тем, кто знает; попавшие в зону
## интереса — появление (новые сразу, остальные — в машинный такт); исчезнувшие —
## DESPAWN тем, кто знал.
func _scan_items(full: bool) -> void:
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if e.is_queued_for_deletion():
			continue
		var fresh: bool = false
		if e.net_id == 0:
			e.net_id = _alloc_item()
			_items[e.net_id] = e
			_item_sig[e.net_id] = _sig(e)
			fresh = true
		var id: int = e.net_id
		var sig: int = _sig(e)
		var old: int = int(_item_sig.get(id, sig))
		var changed: bool = sig != old
		_item_sig[id] = sig
		# Начало притяжения к герою клиент предсказывает сам — его не шлём.
		if changed and (old ^ sig) == SIG_MAGNET and (sig & SIG_MAGNET) != 0:
			changed = false
		if not (fresh or changed or full):
			continue
		var payload: PackedByteArray = PackedByteArray()
		for pid in _peers:
			var known: Dictionary = _peers[pid]["items"]
			if known.has(id):
				if not changed:
					continue
			elif not _in_aoi(pid, e.global_position):
				continue
			known[id] = true
			# Вещь, что ждёт хозяина (kept_for): ему самому — запись без замка, у него она летит
			# в лапы, как любая. Остальным — общая запись.
			if e.kept_for != 0 and _peer_uid(pid) == e.kept_for:
				Net.send(NetCodec.Msg.SPAWN, _item_payload(e, true), pid)
				continue
			if payload.is_empty():
				payload = _item_payload(e)
			Net.send(NetCodec.Msg.SPAWN, payload, pid)
	for id in _items.keys():
		var e = _items[id]
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e.is_inside_tree():
			continue
		_items.erase(id)
		_item_sig.erase(id)
		var payload: PackedByteArray = NetCodec.encode_despawn(ENT_ITEM, id)
		for pid in _peers:
			if _peers[pid]["items"].erase(id):
				Net.send(NetCodec.Msg.DESPAWN, payload, pid)


const SIG_GROUNDED: int = 1 << 20
const SIG_MAGNET: int = 1 << 21
## Предмет ждёт хозяина (ItemEntity.keep): срок жизни снят. Клиенту это уходит флагом записи
## (NIF_DESPAWN) — подпись меняется, даже если предмет уже снова лежит, как лежал.
const SIG_KEEP: int = 1 << 30
## Выброшенная вещь ждёт, пока бросивший отойдёт (ItemEntity.dropped_by): клиент такую «на
## глаз» не притягивает — и должен узнать, когда ждать она перестала.
const SIG_HELD: int = 1 << 31
## Вещь ждёт хозяина (ItemEntity.kept_for): чужой клиент её не притягивает и рисует замочек — и
## должен узнать, когда ждать она перестала (срок вышел, хозяйство стало общим).
const SIG_KEPT: int = 1 << 32


func _sig(e) -> int:
	return (e.count & 0xFFFFF) | (SIG_GROUNDED if e.grounded else 0) | (SIG_MAGNET if e.magnet else 0) \
			| (e.bag.size() << 22) | (0 if e.despawn else SIG_KEEP) | (SIG_HELD if e.dropped_by != 0 else 0) \
			| (SIG_KEPT if e.kept_for != 0 and e.kept() else 0)


## uid игрока клиента peer (0 — его героя в мире нет).
func _peer_uid(peer: int) -> int:
	for p in Game.players:
		if is_instance_valid(p) and int(p.get("peer_id")) == peer:
			return WormPets.uid_of(p)
	return 0


## Запись предмета для рассылки. mine — клиенту-хозяину вещи, что ждёт хозяина: без замка.
func _item_payload(e, mine: bool = false) -> PackedByteArray:
	var data: Dictionary = {"r": e.net_record(mine)}
	if not e.bag.is_empty():
		data["b"] = e.bag.duplicate(true)
	return NetCodec.encode_spawn(ENT_ITEM, e.net_id, data)


func _alloc_item() -> int:
	for _k in 0xFFFF:
		var id: int = _next_item
		_next_item = _next_item % 0xFFFF + 1
		if not _items.has(id):
			return id
	return _next_item


func _in_aoi(peer: int, pos: Vector2) -> bool:
	var has_c: Array = [false]
	var rect: Rect2 = _aoi(peer, has_c)
	return not has_c[0] or rect.has_point(pos)


# ------------------------------------------------------------------ КЛИЕНТ

func _client_tick() -> void:
	var nw: NetWorld = Game.net_world
	if nw == null or nw.snapshots_got == _snap_got:
		return
	# Снимок применён (вход или заново): предметы снимка — без номеров хоста, их
	# заменят марионетки из SPAWN; старые марионетки снимок уже убрал.
	_snap_got = nw.snapshots_got
	for id in _puppets.keys():
		if not is_instance_valid(_puppets[id]):
			_puppets.erase(id)
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if e.net_id == 0 and not e.is_queued_for_deletion():
			e.queue_free()


func _joined_from(sender: int) -> bool:
	return Net.is_client() and sender == 1 and Game.net_world != null and Game.net_world.is_joined


func _on_add(sender: int, payload: PackedByteArray) -> void:
	if not _joined_from(sender):
		return
	var d = NetCodec.decode_machine_add(payload)
	if d == null:
		return
	var c: Vector2i = d.get("cell", Vector2i(-1, -1))
	var kind: String = String(d.get("kind", ""))
	if not World.in_bounds(c.x, c.y):
		return
	var old = World.machines.get(c)
	if is_instance_valid(old):
		if String(old.kind) == kind:
			old.load_state(d)                # уже есть (пришла и снимком) — состояние
			return
		old.net_remove()
	# Постройку ставит хост: у клиента в её клетке на миг может быть не воздух
	# (вода натекла) — как Save, на время постановки воздух.
	var t: int = World.get_tile_v(c)
	if t != IDs.T.AIR:
		World.set_tile_raw(c.x, c.y, IDs.T.AIR)
	var placed: bool = MachineBase.place_machine(kind, c)
	if t != IDs.T.AIR:
		World.set_tile_raw(c.x, c.y, t)
	if placed:
		World.machines[c].load_state(d)
		World.machines[c].seat()   # поставили при нас — та же посадка, что у хоста
	else:
		push_warning("СЕТЬ: постройка «%s» в %s не поставлена" % [kind, str(c)])


func _on_del(sender: int, payload: PackedByteArray) -> void:
	if not _joined_from(sender):
		return
	var idx: int = NetCodec.decode_u32(payload)
	if idx < 0:
		return
	var m = World.machines.get(Vector2i(idx % World.W, idx / World.W))
	if is_instance_valid(m):
		m.net_remove()


func _on_machines(sender: int, payload: PackedByteArray) -> void:
	if not _joined_from(sender):
		return
	var list = NetCodec.decode_machines(payload)
	if list == null:
		return
	for e in list:
		var idx: int = int(e[0])
		var m = World.machines.get(Vector2i(idx % World.W, idx / World.W))
		if is_instance_valid(m) and m.has_method("apply_net_state"):
			m.apply_net_state(e[1])


func _on_spawn(sender: int, payload: PackedByteArray) -> void:
	if not _joined_from(sender):
		return
	var s: Dictionary = NetCodec.decode_spawn(payload)
	if s.is_empty():
		return
	var kind: int = int(s["kind"])
	var id: int = int(s["id"])
	if kind != ENT_ITEM:
		var h: Dictionary = entity_handlers.get(kind, {})
		if h.has("spawn"):
			h["spawn"].call(id, s["data"])
		return
	var rec = s["data"].get("r")
	if not (rec is PackedByteArray):
		return
	var bag: Array = []
	var b = s["data"].get("b", [])
	if b is Array:
		bag = b
	var e = _puppets.get(id)
	if not is_instance_valid(e) or e.is_queued_for_deletion():
		e = ItemEntity.new()
		e.net_id = id
		World.add_world_node(e)          # _ready даёт случайный подброс — запись поверх
		_puppets[id] = e
	e.net_apply(rec, bag)


func _on_despawn(sender: int, payload: PackedByteArray) -> void:
	if not _joined_from(sender):
		return
	var s: Dictionary = NetCodec.decode_despawn(payload)
	if s.is_empty():
		return
	var kind: int = int(s["kind"])
	var id: int = int(s["id"])
	if kind != ENT_ITEM:
		var h: Dictionary = entity_handlers.get(kind, {})
		if h.has("despawn"):
			h["despawn"].call(id)
		return
	var e = _puppets.get(id)
	_puppets.erase(id)
	if is_instance_valid(e):
		e.queue_free()
