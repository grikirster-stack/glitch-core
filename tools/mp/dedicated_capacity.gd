extends SceneTree
## Проверка мест выделенного сервера с настоящими ENet-сессиями и обычным вводом.
## godot --headless --path . --script res://tools/mp/dedicated_capacity.gd -- --capacity-ports=24642,24652
## Для проверки экспортированной сборки добавьте --capacity-build=0.13.23.
## --capacity-hold=N — держать сорок игроков N секунд (по умолчанию 15): за 200 с на сервере
## наступает ночь, и строка «СЕРВЕР: …» в его журнале (ServerStats) показывает кадр под
## настоящей нагрузкой. --capacity-walk — игроки ходят туда-сюда, а не стоят.
## --capacity-players=N — занять N мест из сорока (замер нагрузки на 10, 20, 30 игроков):
## отказ сорок первому тогда не проверяется, сервер ещё не полон.
## --capacity-dig — игроки держат ЛКМ и водят курсором по клеткам под ногами: сервер
## считает удар, рубку, прицел копки и саму копку там, где земля не под защитой.

const NET_SCRIPT := preload("res://scripts/autoload/net.gd")
const CAPACITY: int = 40
const JOIN_LIMIT_MS: int = 55000
const HOLD_MS: int = 15000


class Client:
	var scope: Node
	var net: Node
	var slot: int = -1
	var error: String = ""
	var roster_size: int = 0
	var snapshot: bool = false
	var feed: SnapFeed = SnapFeed.new()
	var next_snapshot: int = 0
	var position: Vector2 = Vector2.INF
	var frames: int = 0
	var state_slots: int = 0
	var next_input: int = 0
	var seq: int = 0
	var retries: int = 0


class Room:
	var port: int
	var clients: Array[Client] = []
	var overflow: Client


var _host: String = "127.0.0.1"
var _rooms: Array[Room] = []
var _hold_ms: int = HOLD_MS
var _walk: bool = false
var _dig: bool = false
var _players: int = CAPACITY


func _initialize() -> void:
	_run.call_deferred()


func _start_client(room: Room, i: int, retries: int = 0) -> Client:
	var client := Client.new()
	client.retries = retries
	client.scope = Node.new()
	client.scope.name = "Probe%d_%d_%d" % [room.port, i, retries]
	root.add_child(client.scope)
	set_multiplayer(SceneMultiplayer.new(), client.scope.get_path())
	client.net = NET_SCRIPT.new()
	client.net.name = "Net"
	client.net.local_profile = {"uid": room.port * 10000 + i + 1, "nick": "Check %02d" % (i + 1), "look": 0}
	client.scope.add_child(client.net)
	client.net.session_started.connect(func(): client.slot = int(client.net.session.get("slot", -1)))
	client.net.connection_failed.connect(func(reason: String): client.error = reason)
	client.net.session_ended.connect(func(reason: String): client.error = reason)
	client.net.roster_changed.connect(func(): client.roster_size = client.net.peers.size())
	client.net.on(NetCodec.Msg.SNAPSHOT, func(_from: int, payload: PackedByteArray):
		if not client.snapshot and client.feed.take(NetCodec.decode_snap_part(payload)) and client.feed.complete():
			client.snapshot = client.feed.bytes().slice(0, 4).get_string_from_ascii() == "GCSV")
	client.net.on(NetCodec.Msg.STATE, func(_from: int, payload: PackedByteArray):
		client.frames += 1
		if client.position.is_finite() and client.state_slots == _players:
			return
		var rows: Array = NetCodec.decode_state(payload).get("players", [])
		client.state_slots = 0
		for row in rows:
			if int(row["slot"]) > 0:
				client.state_slots += 1
			if int(row["slot"]) == client.slot:
				client.position = row["pos"])
	var result: int = client.net.join(_host, room.port)
	if result != OK:
		client.error = client.net.last_error
	return client


func _tick_inputs() -> void:
	var now: int = Time.get_ticks_msec()
	for room in _rooms:
		for client in room.clients:
			if client.slot > 0 and not client.snapshot and now >= client.next_snapshot:
				client.next_snapshot = now + SnapFeed.ASK_MS
				client.net.send_on(3, NetCodec.Msg.SNAPSHOT, client.feed.ask())
			if not client.position.is_finite() or now < client.next_input:
				continue
			client.next_input = now + 50
			client.seq += 1
			if _walk:
				# Шаг в клетку туда и обратно по своей фазе: позиция меняется, сервер сверяет
				# её и рассылает, как у живого игрока (в стену шаг не уводит — рядом со входом).
				client.position.x += 2.0 if ((now / 1500 + client.slot) % 2) == 0 else -2.0
			var input: Dictionary = {"seq": client.seq, "pos": client.position}
			if _dig:
				# Курсор ходит по пяти клеткам под ногами и раз в двадцать секунд опускается глубже.
				var side: float = float(((now / 4000 + client.slot) % 5) - 2) * 16.0
				input["keys"] = 1 << NetCodec.BIT_LMB
				input["mouse"] = client.position + Vector2(side, 20.0 + float((now / 20000) % 3) * 16.0)
			client.net.send(NetCodec.Msg.INPUT, NetCodec.encode_input(input))


func _run() -> void:
	var ports: PackedStringArray = PackedStringArray(["24642"])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capacity-host="):
			_host = arg.get_slice("=", 1)
		elif arg.begins_with("--capacity-ports="):
			ports = arg.get_slice("=", 1).split(",", false)
		elif arg.begins_with("--capacity-build="):
			ProjectSettings.set_setting("application/config/version", arg.get_slice("=", 1))
		elif arg.begins_with("--capacity-hold="):
			_hold_ms = maxi(1, int(arg.get_slice("=", 1))) * 1000
		elif arg == "--capacity-walk":
			_walk = true
		elif arg == "--capacity-dig":
			_dig = true
		elif arg.begins_with("--capacity-players="):
			_players = clampi(int(arg.get_slice("=", 1)), 1, CAPACITY)
	for raw_port in ports:
		var room := Room.new()
		room.port = int(raw_port)
		_rooms.append(room)
	if _rooms.is_empty():
		quit(2)
		return

	for i in _players:
		for room in _rooms:
			room.clients.append(_start_client(room, i))
		await create_timer(0.18).timeout
		_tick_inputs()

	var deadline: int = Time.get_ticks_msec() + JOIN_LIMIT_MS
	while Time.get_ticks_msec() < deadline:
		var ready: bool = true
		for room in _rooms:
			for i in room.clients.size():
				var client: Client = room.clients[i]
				if client.retries < 2 and client.error in [NET_SCRIPT.R_NO_HOST, NET_SCRIPT.R_HOST_LEFT]:
					client.net.leave()
					set_multiplayer(null, client.scope.get_path())
					client.scope.queue_free()
					client = _start_client(room, i, client.retries + 1)
					room.clients[i] = client
				ready = ready and client.snapshot and client.roster_size == _players + 1 \
					and client.state_slots == _players and client.error.is_empty()
		if ready:
			break
		_tick_inputs()
		await process_frame
	if Time.get_ticks_msec() >= deadline:
		for room in _rooms:
			print("CAPACITY_FAILED port=%d joined=%d snapshots=%d full_rosters=%d full_state=%d errors=%s" % [
				room.port,
				room.clients.filter(func(c): return c.slot > 0).size(),
				room.clients.filter(func(c): return c.snapshot).size(),
				room.clients.filter(func(c): return c.roster_size == _players + 1).size(),
				room.clients.filter(func(c): return c.state_slots == _players).size(),
				room.clients.filter(func(c): return not c.error.is_empty()).map(func(c): return c.error)])
		quit(3)
		return

	var full: bool = _players == CAPACITY
	if full:
		for room in _rooms:
			room.overflow = _start_client(room, CAPACITY)
	print("CAPACITY_JOINED rooms=%d clients_per_room=%d" % [_rooms.size(), _players])
	var frame_baseline: Dictionary = {}
	for room in _rooms:
		for client in room.clients:
			frame_baseline[client] = client.frames
	deadline = Time.get_ticks_msec() + _hold_ms
	while Time.get_ticks_msec() < deadline:
		_tick_inputs()
		await process_frame

	var passed: bool = true
	for room in _rooms:
		var slots: Dictionary = {}
		var fewest_frames: int = 1000000
		var retries: int = 0
		for client in room.clients:
			slots[client.slot] = true
			retries += client.retries
			fewest_frames = mini(fewest_frames, client.frames - int(frame_baseline[client]))
			passed = passed and client.error.is_empty()
		var refused: bool = full and room.overflow.error == NET_SCRIPT.R_FULL
		# Не меньше половины из 20 пакетов состояния в секунду у самого невезучего игрока.
		var hold_sec: int = _hold_ms / 1000
		passed = passed and slots.size() == _players and (not full or (slots.has(CAPACITY) and refused)) \
				and fewest_frames >= 10 * hold_sec
		print("CAPACITY_RESULT port=%d players=%d player_slots=%d entry_41_rejected=%s snapshots=%d min_state_frames_%ds=%d retries=%d" % [
			room.port, _players, slots.size(), refused, _players, hold_sec, fewest_frames, retries])
	for room in _rooms:
		for client in room.clients:
			client.net.leave()
		if room.overflow != null:
			room.overflow.net.leave()
	quit(0 if passed else 4)
