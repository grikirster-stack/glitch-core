class_name NetWorld
extends Node
## Мир по сети (ADR-002, MP-C #88; § 3 D4, D5; § 4.2.1, § 4.2.2, § 4.2.6, § 4.3).
## Узел живёт под Game (секция «СЕТЬ» game.gd) всю жизнь процесса; без сессии молчит.
##
## Вход (D4): клиент строит мир по сиду из рукопожатия (main.gd), затем просит снимок и раз в
##   SnapFeed.ASK_MS говорит, каких частей ещё нет. Хост сначала отдаёт накопленные дельты
##   остальным, потом собирает Save.encode(Save.gather_join(peer)), с этого момента включает
##   клиента в рассылку и шлёт снимок частями ненадёжным каналом (SnapFeed). Дельты идут каналом
##   0, личное — 2; что новее снимка, клиент придерживает до него (Net.hold_main).
##   Клиент кладёт снимок Save.apply_join() — без героя и без пересчёта питания.
## Тайлы и вода (D5): World отмечает изменённые клетки (секция «СЕТЬ» world.gd); раз в
##   сетевой такт — каждый TICK_FRAMES-й физический кадр, 20 Гц — хост шлёт TILES и
##   FLUID (NetCodec.encode_cells: u32 = idx << 8 | значение). Вода — через очередь с
##   бюджетом FLUID_CELLS_PER_TICK клеток за такт (§ 4.3, мягкий предел; порядок клеток
##   сохраняется); уровень, вернувшийся к уже отправленному, не шлётся; у клетки, где
##   правили тайл, уровень идёт сразу с тайлом. Вода и оборона считаются только на хосте.
## Глобальное (§ 4.2.6): GLOBAL раз в секунду и в ближайший такт после события
##   (рассвет, этап цели, состояние забега, задание, браун-аут) — Game.net_global() /
##   Game.net_apply_global(): часы клиента подтягиваются, смена и этап — с уведомлением.
## Сверка (§ 4.2.2 п. 5): раз в Net.WORLD_HASH_PERIOD хост кладёт в GLOBAL world_hash()
##   (тайлы и уровни воды) после дельт того же такта и только при пустой очереди воды;
##   у клиента к этому кадру мир тот же — расхождение значит рассинхрон, клиент просит
##   снимок заново.
## Туман: каждый процесс сам открывает круги вокруг всех героев Game.players (свой
##   герой — World._explore_tick, как в одиночной). Сам туман приходит в снимке.
## Угроза: у клиента директор (Threat) на время сессии выключен — фантомов ведёт хост.

## Клиент: снимок применён, герой в мире хоста.
signal joined
## Клиент: любой снимок применён (вход, заново, после перелёта котолёта).
signal snapshot_applied

## Сетевой такт: каждый 3-й физический кадр (60 / 20 Гц).
const TICK_FRAMES: int = 3
## Хост: снимков подряд одному клиенту и секунд на возврат одного (_snapshot_allowed).
const SNAPSHOT_BURST: float = 2.0
const SNAPSHOT_REFILL_SEC: float = 2.0
## Больше клеток в одном кадре TILES/FLUID не кладём (u16 n в кодеке — до 65535).
const CELLS_PER_FRAME: int = 16384
## Окно замера пика трафика мира: столько тактов = 1 с.
const WINDOW_TICKS: int = 20
## Бюджет воды (§ 4.3, мягкий предел): не больше стольких клеток за такт — 60 × 4 Б ×
## 20 Гц ≈ 4.9 КБ/с на клиента; остаток ждёт в очереди по порядку. Обрушение озера
## без бюджета — 13 КБ/с (замер mp_world_deltas --mp-fluid-cap=0).
const FLUID_CELLS_PER_TICK: int = 60
## Хроника мира (Chronicle) уходит клиентам не чаще раза в столько мс: записи правятся редко
## (рассвет, вошёл игрок, рейс, рекорд), но несколько правок подряд — один кадр.
const CHRONICLE_GAP_MS: int = 2000
## Клиент: список хроники больше этого не разбирается (сорок самых длинных записей — 68 КБ,
## обычных — 11 КБ; в кадре они сжаты).
const CHRONICLE_MAX_BYTES: int = 131072

# --- хост
## Клиенты, получившие снимок (в рассылке дельт): peer_id → true.
var synced: Dictionary = {}
var snapshots_sent: int = 0
## Запас снимков клиента: peer_id → [сколько осталось, мс последнего счёта].
var _snap_budget: Dictionary = {}
var snapshots_refused: int = 0
## Снимки в пути: peer_id → SnapFeed.Out.
var _out: Dictionary = {}
var hash_sent: int = 0
## Замер: Б полезной нагрузки (с байтом типа) TILES + FLUID на одного клиента.
var world_bytes_total: int = 0
## Пик за любое окно в 1 с (WINDOW_TICKS тактов), Б/с.
var world_peak_bps: int = 0
var tiles_tx: int = 0          ## клеток тайлов отправлено (на клиента)
var fluid_tx: int = 0          ## клеток воды отправлено (на клиента)
var fluid_skipped: int = 0     ## уровней воды не отправлено: равны уже отправленному
var fluid_backlog_max: int = 0 ## самая длинная очередь воды, клеток
## Бюджет воды за такт (0 — без бюджета; сценарий меряет и так).
var fluid_cells_per_tick: int = FLUID_CELLS_PER_TICK
var last_gather_ms: float = 0.0

# --- клиент
var is_joined: bool = false
## Подключение (Net.join) → снимок применён (герой управляем), мс; −1 — не входил.
var join_total_ms: int = -1
var snapshots_got: int = 0
var last_apply_ms: float = 0.0
var tiles_rx: int = 0
var fluid_rx: int = 0
var hash_checks: int = 0
var hash_bad: int = 0
var last_host_hash: int = 0
var globals_rx: int = 0
## Хост: сколько раз GLOBAL ушёл сразу, не дожидаясь такта (сигнал, перенос метки).
var globals_now: int = 0
## Хроника мира (Chronicle): сколько раз хост её разослал, сколько раз клиент её получил и
## сколько байт был последний кадр хоста.
var chronicle_tx: int = 0
var chronicle_rx: int = 0
var chronicle_bytes: int = 0

# --- оба
## Размер последнего снимка, Б.
var snapshot_bytes: int = 0

var _frame: int = 0
var _global_t: float = 0.0
var _hash_t: float = 0.0
var _global_dirty: bool = false
var _hash_now: bool = false
## Хост: какую правку хроники (Chronicle.rev) клиенты уже получили и когда (мс) её слали.
var _chron_rev: int = -1
var _chron_ms: int = -1000000
var _fluid_sent: PackedByteArray = PackedByteArray()   ## хост: уровни, которые есть у клиентов
var _fl_queue: PackedInt32Array = PackedInt32Array()   ## хост: клетки воды к отправке, по порядку
var _fl_flag: PackedByteArray = PackedByteArray()      ## 1 — клетка уже в очереди
var _win: PackedInt32Array = PackedInt32Array()
var _win_i: int = 0
var _win_sum: int = 0
var _tick_bytes: int = 0
var _want_snapshot: bool = false
var _req_ms: int = 0
## Клиент: приёмник снимка и сколько раз ещё сказать хосту «всё получено».
var _feed: SnapFeed = SnapFeed.new()
var _done_left: int = 0
## Клиент: с какого момента ждём снимок, мс.
var _want_ms: int = 0
var _hero_cells: Dictionary = {}
## Луч фонарика товарищей (#1229): ключ прошлого открытия по герою (World.beam_tick).
var _beam_keys: Dictionary = {}


func _ready() -> void:
	set_physics_process(false)
	Net.session_started.connect(_on_session_started)
	Net.session_ended.connect(_on_session_ended)
	Net.peer_left.connect(_on_peer_left)
	Net.on(NetCodec.Msg.SNAPSHOT, _on_snapshot)
	Net.on(NetCodec.Msg.TILES, _on_tiles)
	Net.on(NetCodec.Msg.FLUID, _on_fluid)
	Net.on(NetCodec.Msg.GLOBAL, _on_global)
	Net.on(NetCodec.Msg.MISSION, _on_mission)   # ADR-004: глава кампании хоста
	Net.on(NetCodec.Msg.GRAVES, _on_graves)     # могилки героев (Graves)
	Net.on(NetCodec.Msg.SCHEMES, _on_schemes)   # тетрадь этого мира (SchemeBook)
	Net.on(NetCodec.Msg.SCHEME_UP, _on_scheme_up)
	Net.on(NetCodec.Msg.CARDS, _on_cards)   # перфокарты этого мира (ClockworkCards)
	Net.on(NetCodec.Msg.CARD_UP, _on_card_up)
	Net.on(NetCodec.Msg.CABLE, _on_cable)       # канатка: канаты и гондолы (Cableway)
	Net.on(NetCodec.Msg.CHRONICLE, _on_chronicle)   # хроника мира (Chronicle)
	Net.on(NetCodec.Msg.GHOSTS, _on_ghosts)   # призраки схем команды (GhostPlan.team)
	Net.on(NetCodec.Msg.GHOST_UP, _on_ghost_up)
	# События глобального состояния — в ближайший такт, а не через секунду.
	Game.day_started.connect(_mark_global.unbind(1))
	Game.objective_changed.connect(_mark_global.unbind(1))
	Game.state_changed.connect(_mark_global.unbind(1))
	Game.task_completed.connect(_mark_global.unbind(2))
	# Сессия могла начаться раньше, чем узел вошёл в дерево.
	if Net.is_online() and Net.session.has("mode"):
		_on_session_started()


# ------------------------------------------------------------------ СЕССИЯ

func _on_session_started() -> void:
	_frame = 0
	_global_t = 0.0
	_hash_t = 0.0
	_hero_cells.clear()
	_beam_keys.clear()
	GhostPlan.team_reset()
	if Net.is_host():
		GhostPlan.announce_again()   # мир открыт посреди стройки — свой призрак в список команды
		synced.clear()
		_snap_budget.clear()
		_out.clear()
		snapshots_refused = 0
		snapshots_sent = 0
		hash_sent = 0
		reset_traffic()
		World.net_track(true)
		_fluid_sent = World.fluid.duplicate()
		_fl_flag = PackedByteArray()          # flush() заведёт заново
		_fl_queue = PackedInt32Array()
		fluid_cells_per_tick = FLUID_CELLS_PER_TICK
	elif Net.is_client():
		is_joined = false
		join_total_ms = -1
		snapshots_got = 0
		hash_checks = 0
		hash_bad = 0
		tiles_rx = 0
		fluid_rx = 0
		globals_rx = 0
		_begin_request()
		Threat.set_process(false)
	set_physics_process(true)


func _on_session_ended(_reason: String) -> void:
	GhostPlan.team_reset()
	World.net_track(false)
	synced.clear()
	_out.clear()
	is_joined = false
	_want_snapshot = false
	_done_left = 0
	_feed.forget()
	Threat.set_process(true)
	set_physics_process(false)


func _on_peer_left(id: int, _info: Dictionary) -> void:
	synced.erase(id)
	_snap_budget.erase(id)
	_out.erase(id)
	if Net.is_host():
		GhostPlan.peer_gone(id)   # ушёл — его призрак схемы тоже


func _mark_global() -> void:
	_global_dirty = true


## Хост: в ближайший такт — глобальный пакет со сверкой мира (тесты зовут на барьерах).
func check_now() -> void:
	_hash_now = true


## Хост: обнулить замер трафика мира.
func reset_traffic() -> void:
	world_bytes_total = 0
	world_peak_bps = 0
	tiles_tx = 0
	fluid_tx = 0
	fluid_skipped = 0
	fluid_backlog_max = 0
	_win = PackedInt32Array()
	_win.resize(WINDOW_TICKS)
	_win.fill(0)
	_win_i = 0
	_win_sum = 0
	_tick_bytes = 0


# ------------------------------------------------------------------ ТАКТ

func _physics_process(delta: float) -> void:
	_explore_others()
	if Net.is_host():
		_host_tick(delta)
	elif Net.is_client():
		_client_tick()


func _host_tick(delta: float) -> void:
	_frame += 1
	_global_t += delta
	_hash_t += delta
	_feed_out()
	if _frame % TICK_FRAMES != 0:
		return
	flush()
	_push_window()
	if synced.is_empty():
		_global_dirty = false
		return
	_send_chronicle()
	# Сверка — только когда хвост воды отправлен: иначе клиент законно отстаёт.
	var with_hash: bool = (_hash_now or _hash_t >= Net.WORLD_HASH_PERIOD) and _fl_queue.is_empty()
	if with_hash or _global_dirty or _global_t >= 1.0 / float(Net.GLOBAL_HZ):
		_send_global(with_hash)
		_global_t = 0.0
		_global_dirty = false
		if with_hash:
			_hash_t = 0.0
			_hash_now = false


## Хост: части снимков — тем, кто их ждёт.
func _feed_out() -> void:
	if _out.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	for id in _out:
		var o: SnapFeed.Out = _out[id]
		for part in o.take(SnapFeed.PARTS_PER_FRAME, now):
			Net.send(NetCodec.Msg.SNAPSHOT, part, int(id))
		if not o.done and now - o.asked_ms > SnapFeed.IDLE_MS:
			o.finish()
			print("СЕТЬ: пир %d больше не просит снимок — убран" % id)


func _begin_request() -> void:
	_want_snapshot = true
	_req_ms = 0
	_want_ms = Time.get_ticks_msec()
	_done_left = 0
	_feed.begin()
	Net.hold_main()


## Клиент: сколько мира получено (0..1) — для экрана входа.
func snapshot_progress() -> float:
	return _feed.progress() if _want_snapshot else 1.0


## Клиент вошёл, а мира хоста ещё нет: перед ним мир-заготовка по сиду. Пока это так, герой стоит, а
## игрок видит экран входа (LoadingScreen). В перелёте котолёта ждать есть где — там свой показ.
func entering() -> bool:
	return Net.is_client() and _want_snapshot and not is_joined and not Net.hopping \
			and (Game.voyage == null or Game.voyage.flight < 0.0)


func _client_tick() -> void:
	var now: int = Time.get_ticks_msec()
	if _req_ms != 0 and now - _req_ms < SnapFeed.ASK_MS:
		return
	if not _want_snapshot:
		if _done_left > 0:
			_done_left -= 1
			_req_ms = now
			Net.send_on(3, NetCodec.Msg.SNAPSHOT, _feed.ask(true))
		return
	# Мир по сиду готов (main.gd строит его в том же кадре, что и вход).
	var p = Game.player
	if p == null or not is_instance_valid(p) or World.tiles.size() != World.W * World.H \
			or World.world_seed != int(Net.session.get("seed", World.world_seed)):
		return
	_req_ms = now
	Net.send_on(3, NetCodec.Msg.SNAPSHOT, _feed.ask())


## Туман общий: круг открывается и вокруг чужих героев (свой — World._explore_tick).
func _explore_others() -> void:
	if Game.players.is_empty():
		return
	for p in Game.players:
		if p == null or not is_instance_valid(p) or p == Game.player:
			continue
		var c: Vector2i = World.world_to_cell(p.global_position)
		var k: int = p.get_instance_id()
		# Луч фонарика товарища (#1229) открывает карту и нам: при смене клетки и взгляда.
		_beam_keys[k] = World.beam_tick(p, c, _beam_keys.get(k, Vector3i(-9999, -9999, 0)))
		if _hero_cells.get(k, Vector2i(-9999, -9999)) == c:
			continue
		_hero_cells[k] = c
		World.reveal_around(c, World.explore_radius_of(p, c))
		World.yard_view(c)   # товарищ на макушке Большого дерева: карта открывается всем


# ------------------------------------------------------------------ ХОСТ: ДЕЛЬТЫ

## Отдать изменения тайлов и воды всем клиентам в рассылке. Тайлы — все сразу (вместе с
## уровнем воды их клеток: клиент ставит тайл тем же set_tile, а он трогает воду).
## Вода — из очереди по порядку, не больше fluid_cells_per_tick клеток (all — всю).
## Без клиентов — только запомнить «отправленное»: тень уровней равна миру.
func flush(all: bool = false) -> void:
	if not Net.is_host():
		return
	var d: Dictionary = World.net_take_dirty()
	var ti: PackedInt32Array = d["tiles"]
	var n: int = World.fluid.size()
	if _fluid_sent.size() != n:
		_fluid_sent = World.fluid.duplicate()
	if _fl_flag.size() != n:
		_fl_flag.resize(n)
		_fl_flag.fill(0)
		_fl_queue = PackedInt32Array()
	for i in d["fluid"]:
		if _fl_flag[i] == 0:
			_fl_flag[i] = 1
			_fl_queue.append(i)
	if ti.is_empty() and _fl_queue.is_empty():
		return
	var fluid: PackedByteArray = World.fluid
	var fo: PackedInt32Array = PackedInt32Array()
	var fv: PackedByteArray = PackedByteArray()
	var tv: PackedByteArray = PackedByteArray()
	tv.resize(ti.size())
	for k in ti.size():
		var i: int = ti[k]
		tv[k] = World.tiles[i]
		fo.append(i)
		fv.append(fluid[i])
		_fluid_sent[i] = fluid[i]
	var cap: int = fluid_cells_per_tick if not all and fluid_cells_per_tick > 0 and not synced.is_empty() \
			else n
	var taken: int = 0
	var q: int = 0
	while q < _fl_queue.size() and taken < cap:
		var i: int = _fl_queue[q]
		q += 1
		_fl_flag[i] = 0
		var lvl: int = fluid[i]
		if lvl == _fluid_sent[i]:
			fluid_skipped += 1       # за время в очереди вернулся к отправленному
			continue
		_fluid_sent[i] = lvl
		fo.append(i)
		fv.append(lvl)
		taken += 1
	_fl_queue = _fl_queue.slice(q)
	fluid_backlog_max = maxi(fluid_backlog_max, _fl_queue.size())
	if synced.is_empty():
		return
	if not ti.is_empty():
		_send_cells(NetCodec.Msg.TILES, ti, tv)
		tiles_tx += ti.size()
	if not fo.is_empty():
		_send_cells(NetCodec.Msg.FLUID, fo, fv)
		fluid_tx += fo.size()


## Хост: клеток воды ещё ждут отправки (0 — клиенты видят ту же воду).
func fluid_backlog() -> int:
	return _fl_queue.size()


func _send_cells(msg: int, idx: PackedInt32Array, val: PackedByteArray) -> void:
	var n: int = idx.size()
	var start: int = 0
	while start < n:
		var end: int = mini(start + CELLS_PER_FRAME, n)
		var payload: PackedByteArray = NetCodec.encode_cells(idx.slice(start, end), val.slice(start, end))
		for id in synced:
			Net.send(msg, payload, int(id))
		var b: int = payload.size() + 1     # + байт типа кадра
		world_bytes_total += b
		_tick_bytes += b
		start = end


func _push_window() -> void:
	if _win.size() != WINDOW_TICKS:
		reset_traffic()
	_win_sum += _tick_bytes - _win[_win_i]
	_win[_win_i] = _tick_bytes
	_win_i = (_win_i + 1) % WINDOW_TICKS
	_tick_bytes = 0
	world_peak_bps = maxi(world_peak_bps, _win_sum)


func _send_global(with_hash: bool) -> void:
	var g: Dictionary = Game.net_global()
	g["hash"] = world_hash() if with_hash else 0
	if with_hash:
		hash_sent += 1
	var payload: PackedByteArray = NetCodec.encode_global(g)
	var paid: PackedByteArray = PackedByteArray()
	for id in synced:
		var bonus: int = int(Game.dawn_paid.get(int(id), 0))
		if bonus > 0 and paid.is_empty():
			g["bonus"] = bonus
			paid = NetCodec.encode_global(g)
		Net.send(NetCodec.Msg.GLOBAL, paid if bonus > 0 else payload, int(id))


## Хост: хроника мира изменилась — всем, кто в мире (весь список: он короткий). Вошедший
## получает её в снимке; правку, сделанную позже, — этим кадром.
func _send_chronicle() -> void:
	if Chronicle.rev == _chron_rev:
		return
	var now: int = Time.get_ticks_msec()
	if now - _chron_ms < CHRONICLE_GAP_MS:
		return
	_chron_rev = Chronicle.rev
	_chron_ms = now
	var payload: PackedByteArray = pack_chronicle(Chronicle.list)
	for id in synced:
		Net.send(NetCodec.Msg.CHRONICLE, payload, int(id))
	chronicle_tx += 1
	chronicle_bytes = payload.size()


## Кадр CHRONICLE: длина несжатого списка u32 и сам список (var_to_bytes), сжатый ZSTD. В
## записях повторяются ключи и ники: сорок записей — 11 КБ списком, а в кадре — в разы меньше.
static func pack_chronicle(list: Array) -> PackedByteArray:
	var raw: PackedByteArray = var_to_bytes(list)
	var out: PackedByteArray = PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


## Список записей из кадра CHRONICLE (null — кадр кривой или список больше CHRONICLE_MAX_BYTES).
static func unpack_chronicle(payload: PackedByteArray):
	if payload.size() < 5:
		return null
	var raw_size: int = payload.decode_u32(0)
	if raw_size <= 0 or raw_size > CHRONICLE_MAX_BYTES:
		return null
	var raw: PackedByteArray = payload.slice(4).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return null
	var v = bytes_to_var(raw)
	return v if v is Array else null


## Хост: отдать GLOBAL сейчас, не ждать такта. Сигнал и перенос метки зовут это,
## чтобы поздний вход и уже вошедшие увидели клетку в том же кадре, не через секунду.
func publish_global() -> void:
	globals_now += 1
	if not Net.is_host() or synced.is_empty():
		_global_dirty = true
		return
	_send_global(false)
	_global_dirty = false
	_global_t = 0.0


# ------------------------------------------------------------------ СНИМОК

func _on_snapshot(sender: int, payload: PackedByteArray) -> void:
	if Net.is_host():
		if sender != 1 and Net.peers.has(sender):
			_on_ask(sender, NetCodec.decode_snap_ask(payload))
	elif Net.is_client() and sender == 1 and _want_snapshot:
		_on_part(NetCodec.decode_snap_part(payload))


## Хост: просьба игрока. Новый номер — новый снимок, прежний — чего не хватает или «всё получено».
func _on_ask(sender: int, d: Dictionary) -> void:
	if d.is_empty():
		return
	var o: SnapFeed.Out = _out.get(sender)
	if o == null or o.want != int(d["want"]) or (o.done and o.bytes.is_empty() and not o.confirmed and not bool(d["done"])):
		if not bool(d["done"]) and _snapshot_allowed(sender):
			send_snapshot(sender, int(d["want"]))
		return
	var was: bool = o.confirmed
	o.asked(d, Time.get_ticks_msec())
	if o.confirmed and not was:
		Net.join_settled(sender)   # снимок у игрока: ещё JOIN_GRACE_MS связь терпеливая, дальше обычная
		print("СЕТЬ: снимок у пира %d: частей %d, отправлено с повторами %d" % [sender, o.count, o.sent])


## Клиент, сценарии mp_*: доля частей снимка, которые «теряются» по дороге.
var test_loss: float = 0.0


## Клиент: часть снимка. Собрался весь — применить.
func _on_part(d: Dictionary) -> void:
	if test_loss > 0.0 and randf() < test_loss:
		return
	var was: int = _feed.after
	if not _feed.take(d):
		return
	if _feed.after != was:
		var asked: int = _feed.want
		Net.hold_after(_feed.after)
		if not _want_snapshot or _feed.want != asked:
			return   # среди кадров до снимка был перелёт: этот снимок уже не нужен
	if _feed.complete():
		_apply_snapshot(_feed.bytes())


## Хост: можно ли отдать снимок этому клиенту сейчас. Снимок — это весь мир, собранный в
## главном потоке (десятки мс), и сброс кэша машин у всех клиентов; просить его мог любой
## клиент сколько угодно раз в секунду. Честному хватает запаса: вход и сразу снимок
## заново (перелёт, сверка) — два подряд, дальше один в SNAPSHOT_REFILL_SEC. Лишняя
## просьба молча пропускается — клиент повторит её сам через SnapFeed.ASK_MS.
func _snapshot_allowed(peer: int) -> bool:
	var now: int = Time.get_ticks_msec()
	var st: Array = _snap_budget.get(peer, [SNAPSHOT_BURST, now])
	var have: float = minf(SNAPSHOT_BURST, float(st[0]) + float(now - int(st[1])) / 1000.0 / SNAPSHOT_REFILL_SEC)
	if have < 1.0:
		_snap_budget[peer] = [have, now]
		snapshots_refused += 1
		return false
	_snap_budget[peer] = [have - 1.0, now]
	return true


## Хост: снимок мира клиенту. Сначала дельты остальным — после этого тень воды равна
## миру, и новый клиент встаёт в рассылку с тем же состоянием, что у всех.
func send_snapshot(peer: int, want: int) -> void:
	flush(true)
	var t0: int = Time.get_ticks_usec()
	var d: Dictionary = Save.gather_join(peer)
	if not d.has("version") or not (d.get("world") is Dictionary):
		printerr("СЕТЬ: снимок пиру %d не собран (%s)" % [peer, Save.last_error])   # i18n: нет — журнал сервера
		return
	var bytes: PackedByteArray = Save.encode(d)
	if SnapFeed.part_count(bytes.size()) > NetCodec.SNAP_PARTS_MAX:
		printerr("СЕТЬ: снимок пиру %d слишком большой: %d Б" % [peer, bytes.size()])   # i18n: нет — журнал сервера
		return
	last_gather_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	snapshot_bytes = bytes.size()
	# Всё, что уйдёт каналами 0 и 2 после этой строки, клиент применит после снимка.
	_out[peer] = SnapFeed.Out.new(want, Net.main_seq, bytes, Time.get_ticks_msec())
	_fluid_sent = World.fluid.duplicate()
	synced[peer] = true
	snapshots_sent += 1
	_global_dirty = true
	# Хроника — в снимке: единственному клиенту слать её следом незачем.
	if synced.size() == 1:
		_chron_rev = Chronicle.rev
	# Дуги уже в снимке. Повтор CORE — после него: кадр до снимка клиент
	# отбрасывает, а между снимком и следующим CORE окно пустое (#180).
	Game.net_core_to(peer)
	# Котолёт — так же: в снимке только то, что пишется в файл (где стоит, бак, трюм), а доска
	# склада, список груза и соседние миры созвездия — в кадре ROCKET. Без повтора вошедший
	# до десяти секунд видел чужую цель («Котолёт → Снег» на сервере, который летает к соседям).
	if Game.voyage != null:
		Game.voyage.net_state_to(peer)
	# Призраки схем товарищей — после снимка: вошедший сразу видит, что строят вместе.
	GhostPlan.net_team_to(peer)
	# Кот-цензор отдыхает — вошедшему сразу: свой текст закрыт (ADR-014, § 3.12).
	NetChat.state_to(peer)
	print("СЕТЬ: снимок пиру %d: %d Б (сырые %d Б), сборка %.1f мс" % [peer, bytes.size(),
			Save.last_raw_size, last_gather_ms])


func _apply_snapshot(payload: PackedByteArray) -> void:
	var t0: int = Time.get_ticks_usec()
	var d: Dictionary = Save.decode(payload)
	if d.is_empty() or not Save.apply_join(d):
		push_warning("СЕТЬ: снимок не применён: %s" % Save.last_error)
		var since: int = _want_ms
		_begin_request()
		_want_ms = since
		return
	last_apply_ms = float(Time.get_ticks_usec() - t0) / 1000.0
	snapshot_bytes = payload.size()
	snapshots_got += 1
	_want_snapshot = false
	_done_left = SnapFeed.DONE_TIMES
	_req_ms = 0
	_feed.forget()
	Net.join_settled(1)   # снимок разобран: ещё JOIN_GRACE_MS связь терпеливая, дальше обычная
	snapshot_applied.emit()
	if is_joined:
		print("СЕТЬ: снимок заново: %d Б, %.1f мс" % [payload.size(), last_apply_ms])
	else:
		_enter(d, payload.size())
	# Изменения мира, пришедшие, пока снимок шёл, — после него и по порядку.
	Net.release_main()


## Клиент: первый снимок сессии применён — герой в мире хоста.
func _enter(d: Dictionary, bytes: int) -> void:
	if d.get("mission") is Dictionary:   # ADR-004: глава кампании — марионеткой
		Campaign.net_apply(d["mission"])
		if Game.first_flight() and is_instance_valid(Game.player):
			# Кадр главы бывает раньше снимка: станции тогда считались по своему миру, а не по миру хоста.
			Game.mission._map_positions()
			Game.player.global_position = World.spawn_point
	is_joined = true
	# От Net.join() (Net._join_t0): рукопожатие, мир по сиду (main.gd строит его в
	# обработчике session_started — раньше или позже нашего), просьба и снимок.
	join_total_ms = Time.get_ticks_msec() - int(Net._join_t0)
	print("СЕТЬ: мир хоста получен: снимок %d Б, применён за %.1f мс; вход %d мс" % [
			bytes, last_apply_ms, join_total_ms])
	joined.emit()


## Клиент: могилки героев с хоста (новая или цветок) — весь список.
func _on_graves(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > 65536:
		return
	var v = bytes_to_var(payload)
	if v is Array:
		World.set_graves(v)


## Клиент: хроника мира с хоста — весь список записей (Chronicle.clean приводит его в порядок).
func _on_chronicle(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > CHRONICLE_MAX_BYTES:
		return
	var v = unpack_chronicle(payload)
	if v is Array:
		Chronicle.from_net(v)
		chronicle_rx += 1
		Game.passport_help_check()   # помог соседу — звёздочка на штампе (ADR-009, К6)


## Клиент: призраки схем команды с хоста — весь список (GhostPlan.set_team).
func _on_ghosts(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > 262144:
		return
	var v = bytes_to_var(payload)
	if v is Array:
		GhostPlan.set_team(v)


## Хост: свой призрак клиента (или {} — убрал) — в список команды и всем.
func _on_ghost_up(sender: int, payload: PackedByteArray) -> void:
	GhostPlan.on_up(sender, payload)


## Клиент: тетрадь этого мира с хоста — весь список схем.
func _on_schemes(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > 262144:
		return
	var v = bytes_to_var(payload)
	if v is Array:
		Game.set_world_schemes(v)


## Хост: схема клиента «В мир» — автор по нику его героя, в тетрадь мира и всем.
func _on_scheme_up(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_host() or sender == 1 or payload.size() > 32768:
		return
	# Не чаще раза в SCHEME_UP_EVERY секунд от одного игрока: тетрадь мира — не лента.
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	if now - float(_scheme_up_at.get(sender, -1.0e9)) < SCHEME_UP_EVERY:
		return
	if _scheme_up_at.size() > 256:
		_scheme_up_at.clear()
	_scheme_up_at[sender] = now
	var v = bytes_to_var(payload)
	if not (v is Dictionary):
		return
	var s: Dictionary = v
	var nick: String = String(Net.peers.get(sender, {}).get("nick", "котик"))   # i18n: нет — подпись схемы хранится в мире
	s["by"] = nick
	Game.add_world_scheme(s)


## Хост: игрок → когда он последний раз отправлял схему «В мир», с.
const SCHEME_UP_EVERY: float = 3.0
var _scheme_up_at: Dictionary = {}


## Клиент: перфокарты этого мира с хоста — весь список.
func _on_cards(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > 32768:
		return
	var v = bytes_to_var(payload)
	if v is Array:
		Game.set_world_cards(v)


## Хост: перфокарта клиента «В мир» — автор по нику его героя, в карты мира и всем.
func _on_card_up(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_host() or sender == 1 or payload.size() > 4096:
		return
	var v = bytes_to_var(payload)
	if not (v is Dictionary):
		return
	var card: Dictionary = v
	card["by"] = String(Net.peers.get(sender, {}).get("nick", "котик"))   # i18n: нет — подпись карты хранится в мире
	Game.add_world_card(card)


## Клиент: канатка хоста — канаты и гондолы (Cableway.state_dict).
func _on_cable(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or payload.size() > 65536 or World.cableway == null:
		return
	var v = bytes_to_var(payload)
	if v is Dictionary:
		World.cableway.set_state(v, true)


## Клиент: состояние главы кампании (кадр MISSION). До снимка — мимо: главу создаст снимок.
func _on_mission(sender: int, payload: PackedByteArray) -> void:
	if Net.is_host() and synced.has(sender) and Game.first_flight():
		var command := NetCodec.decode_mission(payload)
		if command.get("id") != Game.mission.id or typeof(command.get("key")) != TYPE_STRING \
				or typeof(command.get("button")) != TYPE_INT or typeof(command.get("rev")) != TYPE_INT \
				or typeof(command.get("stage")) != TYPE_INT: return
		for h in Game.players:
			if is_instance_valid(h) and h.peer_id == sender:
				Game.mission.operate(h,command.key,command.button,command.rev,command.stage)
				break
		return
	if not Net.is_client() or sender != 1 or not is_joined:
		return
	var d: Dictionary = NetCodec.decode_mission(payload)
	if not d.is_empty():
		Campaign.net_apply(d)


## Хост: котолёт улетает в другой мир — дельты старого мира клиентам больше не шлём.
## Клиенты в рассылку вернутся снимком нового мира (просят сами по кадру TRAVEL).
func stop_for_travel() -> void:
	if not Net.is_host():
		return
	flush(true)
	synced.clear()
	_fl_queue = PackedInt32Array()
	_fl_flag = PackedByteArray()


## Просить снимок заново (расхождение сверки).
func request_snapshot() -> void:
	if Net.is_client():
		_begin_request()


# ------------------------------------------------------------------ КЛИЕНТ: ДЕЛЬТЫ

func _on_tiles(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or not is_joined:
		return
	var d: Dictionary = NetCodec.decode_cells(payload)
	if d.is_empty():
		return
	World.net_apply_tiles(d["idx"], d["val"])
	tiles_rx += (d["idx"] as PackedInt32Array).size()


func _on_fluid(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or not is_joined:
		return
	var d: Dictionary = NetCodec.decode_cells(payload)
	if d.is_empty():
		return
	World.net_apply_fluid(d["idx"], d["val"])
	fluid_rx += (d["idx"] as PackedInt32Array).size()


func _on_global(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1 or not is_joined:
		return
	var d: Dictionary = NetCodec.decode_global(payload)
	if d.is_empty():
		return
	globals_rx += 1
	Game.net_apply_global(d)
	var h: int = int(d["hash"])
	if h == 0 or _want_snapshot:
		return
	hash_checks += 1
	last_host_hash = h
	if world_hash() != h:
		hash_bad += 1
		print("СЕТЬ: мир разошёлся с хостом (сверка %08x ≠ %08x) — снимок заново" % [world_hash(), h])
		request_snapshot()


# ------------------------------------------------------------------ СВЕРКА

## Хэш мира для сверки: тайлы и уровни воды (u32, не 0 — 0 в GLOBAL значит «без сверки»).
static func world_hash() -> int:
	var h: int = (hash(World.tiles) ^ (hash(World.fluid) * 16777619)) & 0xFFFFFFFF
	return h if h != 0 else 1


static func tiles_hash() -> int:
	return hash(World.tiles) & 0xFFFFFFFF


static func fluid_hash() -> int:
	return hash(World.fluid) & 0xFFFFFFFF


## Хэш построек: клетка и тип каждой машины (состояние машин по сети — MP-E).
static func machines_hash() -> int:
	var list: Array = []
	for c in World.machines.keys():
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			list.append([c.y * World.W + c.x, String(m.get("kind"))])
	list.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	return hash(list) & 0xFFFFFFFF
