class_name NetPlayers
extends Node
## Игроки по сети (ADR-002 § 4.2.3, § 4.4, D3, D6; MP-D, #89).
##
## Роли героев (Player.NetRole):
##   LOCAL  — одиночная игра и свой герой хоста: всё как раньше;
##   PROXY  — чужой герой на хосте: движение не интегрирует (позиция из пакета ввода
##            после проверки), действия — обычным кодом Player через шов test_input;
##   OWNER  — свой герой клиента: движется сам (World.move_body по своим тайлам),
##            действия уходят хосту пакетом ввода, HP и флаги — с хоста (OWN);
##   PUPPET — чужой герой у клиента: рисуется на Net.INTERP_DELAY в прошлом.
##
## Хост: ввод клиента (канал 3, 30 Гц) → test_input прокси; каждый 3-й физический кадр
## (20 Гц) — пакет состояния всем (канал 1) и личное OWN каждому владельцу; инвентарь
## прокси — владельцу при изменении (канал 2). Позиция проверяется:
## |Δ| ≤ (SPRINT_SPEED + MAX_FALL)·dt·1.5 + 8 px и тело не в сплошной клетке; иначе —
## жёсткая поправка. Хост сам двигает прокси (возрождение, телепорт) — тоже поправка.
## Поправка несёт эпоху (2 бита): клиент повторяет её в пакете ввода, и только тогда
## хост снова верит его позициям — отправленные до телепорта пакеты не мешают. Перестановку
## хост замечает и на своём такте, и по приходу пакета ввода (_host_moved): пакет, успевший
## между перестановкой и тактом, — тоже «до телепорта».
##
## Клиент: пакет ввода собирается из шва Player (_key, _mouse_down, _mouse_pos) —
## клавиатура, сценарий и сенсорное управление (#81) идут одной дорогой; нажатия
## E/Q/V/G — счётчиками по 4 бита (фронт не теряется при потере пакета).
##
## Обратная связь героев (звук, личные уведомления, FX, удар) — обёртки Player
## (_sfx_here, _notify, _fx, _feedback_hit) → статические send_* отсюда → событие EVENT;
## принимает UI.net_event.
##
## «Без связи» (§ 4.4): ввода от клиента нет дольше LINK_LOST — прокси стоит (ввод
## сброшен), урона не получает и целью не служит (Player.net_targetable). У клиента
## пакетов состояния нет дольше Net.LINK_WARN — уведомление; марионетки
## экстраполируются не дальше Net.EXTRAP_MAX и стоят. Оба срока — по времени, когда
## процесс работал: своя заминка в тишину не идёт (STALL_MS), а пока клиент входит
## и мир хоста не получен, уведомления нет. Нет его и в полёте: хозяин строит новый край.

const LINK_LOST: float = 1.0          ## ввода нет дольше — прокси «без связи», с
const POS_FACTOR: float = 1.5         ## запас проверки позиции по скорости (§ 4.2.3)
const POS_SLACK: float = 8.0          ## постоянный запас проверки позиции, px
const SNAP_DIST: float = 96.0         ## скачок между пакетами марионетки — телепорт, без интерполяции
const BUF_SEC: float = 1.0            ## сколько секунд состояний держит марионетка
const STATE_EVERY: int = 3            ## физических кадров на пакет состояния (60 / 20 Гц)
const INPUT_EVERY: int = 2            ## физических кадров на пакет ввода (60 / 30 Гц)
const INV_REPEAT: int = 40            ## неизменный инвентарь повторяется раз в столько тактов (2 с)

## Сцена main.gd (герой, end_screen).
var main: Node = null
## peer_id → Player: прокси у хоста, марионетки у клиента.
var heroes: Dictionary = {}
## Замеры и проверки сценариев: хост — по прокси (rx, rej, corr, err); клиент — tx, rx.
var stats: Dictionary = {}
## Клиент: свой герой, которому список виденного уже пришёл (_on_inv): первый пакет — молча.
var _seen_synced: Player = null

var _active: bool = false
var _frame: int = 0
## Хост: peer_id → состояние ввода прокси.
var _st: Dictionary = {}
## Клиент: свой ввод.
var _seq: int = 0
var _presses: int = 0
var _down_prev: Dictionary = {}
## Клиент: тест «без связи» — не слать ввод (сценарий mp_move).
var mute_input: bool = false
## Клиент: часы хоста. Растянутый номер такта, время хоста последнего пакета
## состояния и местное время его приёма, с.
var _ext_tick: int = -1
var _last_t: float = 0.0
var _last_rx: float = 0.0
var _rt_ok: bool = false
var _last_state_ms: int = 0
var _link_warned: bool = false
## Тишина связи считается по времени, когда сам процесс работал. Длинный кадр (клиент строит мир и
## разбирает снимок, идёт запись) — это стоял он сам, а не связь: пакеты за это время лежат в
## очереди и разбираются в этом же кадре, после физических тактов. Всё, что кадр простоял сверх
## STALL_MS, из тишины вычитается (_forgive_stall). По часам после заминки дольше Net.LINK_WARN у
## клиента выходило «Связь с хостом прерывается…» — при каждом входе в мир; у хоста после заминки
## дольше LINK_LOST все прокси на несколько тактов оставались «без связи» (ввод сброшен, цели нет).
const STALL_MS: int = 100
var _tick_ms: int = 0
## Клиент: время, в котором рисуются марионетки (часы хоста, с) — для замера mp_move.
var render_time: float = 0.0
## Клиент: peer_id → Array[{t, pos, vel, row}] — буфер интерполяции.
var _buf: Dictionary = {}
## Фантомы по сети (MP-F, #92): строки пакета состояния, марионетки у клиента.
var phantoms: NetPhantoms = null
## «Рисунки других котиков» на этом экране (ателье, docs/adr/0010-atelier.md): настройка
## устройства Atelier.read_show. Меняют через set_show_patterns — герои переодеваются сразу.
var show_patterns: bool = true
## «Скрыть рисунок этого котика» (ADR-010, § 7е): метки игроков, чьи рисунки на этом экране
## скрыты по одному (Atelier.read_hidden). Меняют через toggle_hidden — герой переодевается сразу.
var hidden_patterns: Dictionary = {}
## Игроку с рисунком сказали, что в этой игре рисунки выключены.
var said_patterns_off: bool = false


func start(p_main: Node) -> void:
	main = p_main
	phantoms = NetPhantoms.new()   # MP-F (#92): фантомы по сети
	phantoms.name = "NetPhantoms"
	add_child(phantoms)
	phantoms.start(self)
	process_physics_priority = -10   # раньше героев: прокси получают ввод в этом же кадре
	# Настройку игрока читает только настоящая игра: проверки от неё не зависят.
	show_patterns = Atelier.read_show() if Game.bag_limit else true
	hidden_patterns = Atelier.read_hidden() if Game.bag_limit else {}
	Net.session_started.connect(_begin)
	Net.session_ended.connect(_end)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.roster_changed.connect(_on_roster_changed)
	if Net.is_online():
		_begin()


func _begin() -> void:
	if _active:
		return
	_active = true
	_frame = 0
	_st.clear()
	_buf.clear()
	stats = {"tx": 0, "rx_state": 0, "rx_own": 0}
	_seq = 0
	_presses = 0
	_down_prev.clear()
	_ext_tick = -1
	_rt_ok = false
	process_priority = -10
	_last_state_ms = Time.get_ticks_msec()
	_tick_ms = _last_state_ms
	_link_warned = false
	Net.on(NetCodec.Msg.INPUT, _on_input)
	Net.on(NetCodec.Msg.STATE, _on_state)
	Net.on(NetCodec.Msg.CAT, _on_cat)
	Net.on(NetCodec.Msg.BIRDS, _on_birds)
	Net.on(NetCodec.Msg.MOBS, _on_mobs)
	Net.on(NetCodec.Msg.VILLAGE, _on_village)
	Net.on(NetCodec.Msg.FARM, _on_farm)
	Net.on(NetCodec.Msg.FAIR, _on_fair)
	Net.on(NetCodec.Msg.FRIENDS, _on_friends)
	Net.on(NetCodec.Msg.FLORA, _on_flora)
	Net.on(NetCodec.Msg.OWN, _on_own)
	Net.on(NetCodec.Msg.INV, _on_inv)
	Net.on(NetCodec.Msg.EVENT, UI.net_event)
	var own: Player = _own()
	if own != null:
		own.peer_id = Net.my_id()
		own.nick = String(Net.session.get("nick", Net.local_profile.get("nick", "")))
		own.net_epoch = 0
		_dress_own(own)
	for id in Net.peers:
		_on_peer_joined(int(id), Net.peers[id])


func _end(_reason: String = "") -> void:
	for id in heroes.keys():
		_remove(int(id))
	_active = false
	Game.fair = Game.NeighborFair.new()
	NetLapse.net_reset_friends()   # друзья хозяйства (Ф2) — слово хоста этой сессии


func _own() -> Player:
	return main.get("player") as Player if main != null else null


## Часы хоста, с: физические кадры сессии (такт состояния k — время k / TICK_HZ).
func host_time() -> float:
	return float(_frame) / float(Engine.physics_ticks_per_second)


# ------------------------------------------------------------------ РИСУНКИ ИЗ АТЕЛЬЕ

## Рисунок, в котором на этом экране ходит игрок из списка. Игра рисунки не раздаёт или
## на этом устройстве чужие рисунки скрыты — все или именно его — без рисунка.
func chest_of(info: Dictionary) -> PackedByteArray:
	if not shows(info):
		return PackedByteArray()
	return Atelier.decode(String(info.get("chest", "")))


## ДНК игрока из списка (Dna) — с его нашивки, и тогда, когда чужие рисунки на этом экране
## скрыты: ДНК — не рисунок, дерево берёт по ней только цвета и стать. Игра рисунки не
## раздаёт — нашивки в списке нет, нет и ДНК.
func dna_of(info: Dictionary) -> int:
	if not Net.patterns_on():
		return Dna.NONE
	return Dna.from_patch(Atelier.decode(String(info.get("chest", ""))))


## Шапка из ателье (ADR-010, А4), в которой на этом экране ходит игрок из списка: как рисунок —
## игра рисунки не раздаёт или чужие на этом устройстве скрыты (все или его), шапки нет.
func hat_of(info: Dictionary) -> PackedByteArray:
	if not shows(info):
		return PackedByteArray()
	return Atelier.decode_hat(String(info.get("hat", "")))


## Нитки света, с которыми на этом экране рисуется рисунок игрока из списка: в списке их нет,
## когда игра рисунки не раздаёт.
func light_of(info: Dictionary) -> int:
	return Atelier.light_clean(int(info.get("light", 0)))


## Блестящие нитки на рисунке игрока из списка: так же — их нет, когда игра рисунки не раздаёт.
func shine_of(info: Dictionary) -> int:
	return Atelier.shine_clean(int(info.get("shine", 0)))


## Одеть героя игрока из списка: рисунок и нитки света и блестящие на нём — как велят настройки,
## ДНК — с нашивки. Хост ещё помнит, какие нитки света у игрока есть (запись threads из его
## приветствия): по ним прокси отвечает «такая нитка уже вшита».
func _dress(h: Player, info: Dictionary) -> void:
	h.set_hat(hat_of(info))
	h.set_chest(chest_of(info), light_of(info), shine_of(info))
	h.dna = dna_of(info)
	if info.has("threads"):
		h.threads = Atelier.light_clean(int(info["threads"]))


## Список игроков сменился (кто-то вшил нитку света): герои переодеваются сразу.
func _on_roster_changed() -> void:
	if not _active:
		return
	for id in heroes:
		var h: Player = heroes[id]
		if is_instance_valid(h) and Net.peers.has(id):
			_dress(h, Net.peers[id])


## Свой герой в сети носит тот рисунок, что ушёл хосту в приветствии. Игра рисунки не
## раздаёт — и свой не носит: иначе казалось бы, что его видят все. Об этом сказано словами.
func _dress_own(own: Player) -> void:
	var mine: PackedByteArray = Atelier.decode(String(Net.local_profile.get("chest", "")))
	own.threads = Atelier.light_clean(int(Net.local_profile.get("light", own.threads)))
	# Наряд работникам (ADR-010, А4): тот, что ушёл хосту в приветствии, — его видят и товарищи.
	Workers.local_crew = Atelier.runs(Atelier.decode(String(Net.local_profile.get("crew", ""))), 0,
			Atelier.shine_clean(int(Net.local_profile.get("shine", 0))))
	var my_hat: PackedByteArray = Atelier.decode_hat(String(Net.local_profile.get("hat", "")))
	if Net.patterns_on():
		# Шапка (ADR-010, А4) — та, что ушла хосту в приветствии.
		if Net.local_profile.has("hat"):
			own.set_hat(my_hat)
		if Net.local_profile.has("chest"):
			own.set_chest(mine, own.threads, Atelier.shine_clean(int(Net.local_profile.get("shine", 0))))
		return
	if not own.chest.is_empty() or Atelier.used(mine) > 0 or not own.hat.is_empty() or Atelier.used(my_hat) > 0:
		Game.notify(tr(Atelier.NOTE_OFF) + ".", Color(0.8, 0.8, 0.85))
		said_patterns_off = true
	own.set_hat(PackedByteArray())
	own.set_chest(PackedByteArray())


## «Рисунки других котиков»: показать или скрыть на этом экране — сразу, без перезахода.
func set_show_patterns(on: bool) -> void:
	show_patterns = on
	for id in heroes:
		var h: Player = heroes[id]
		if is_instance_valid(h) and Net.peers.has(id):
			_dress(h, Net.peers[id])


## Видны ли на этом экране рисунки игрока из списка: игра их раздаёт, чужие рисунки не скрыты
## настройкой и не скрыт именно его (ADR-010, § 7е).
func shows(info: Dictionary) -> bool:
	return Net.patterns_on() and show_patterns and not Atelier.hides(hidden_patterns, info)


## Скрыт ли рисунок игрока id по одному — «Скрыть рисунок» в паузе или в лобби.
func is_hidden(id: int) -> bool:
	return Net.peers.has(id) and Atelier.hides(hidden_patterns, Net.peers[id])


## «Скрыть рисунок» / «Показать рисунок» у игрока id — только на этом экране: герой переодевается
## сразу, фартуки его работников рисуются по новому списку сами. С меткой — запись в профиле
## (переживёт новый ник и перезаход), без метки — до выхода из игры. true — теперь скрыт.
func toggle_hidden(id: int) -> bool:
	if id == Net.my_id() or not Net.peers.has(id):
		return false
	var now: bool = Atelier.toggle_hidden(hidden_patterns, Net.peers[id])
	var h: Player = heroes.get(id) as Player
	if h != null and is_instance_valid(h):
		_dress(h, Net.peers[id])
	return now


# ------------------------------------------------------------------ ГЕРОИ

func _on_peer_joined(id: int, info: Dictionary) -> void:
	if not _active or id == Net.my_id():
		return
	# Выделенный сервер (--server): у хоста нет героя — марионетку не заводим.
	if (int(info.get("look", 0)) & 0xFFFF) == Net.SERVER_LOOK:
		return
	if heroes.has(id):
		var h: Player = heroes[id]
		h.nick = String(info.get("nick", h.nick))
		h.look = int(info.get("look", h.look)) & 0xFFFF
		_dress(h, info)
		if Net.is_host():
			h.apply_skills(Skills.unpack(int(info.get("skills", 0))))
		return
	var p: Player = Player.new()
	p.net_role = Player.NetRole.PROXY if Net.is_host() else Player.NetRole.PUPPET
	p.peer_id = id
	p.look = int(info.get("look", 0)) & 0xFFFF
	p.nick = String(info.get("nick", ""))
	_dress(p, info)
	if Net.is_host():   # навыки героя клиента: копку, урон, усталость считает хост
		p.apply_skills(Skills.unpack(int(info.get("skills", 0))))
	main.add_child(p)
	p.global_position = World.spawn_point
	p.add_child(NickTag.new())
	heroes[id] = p
	if Net.is_host():
		main.give_starter_kit(p)
		main._grant_starter_blueprints()
		p.died.connect(_on_proxy_died.bind(p))
		_st[id] = {"seq": -1, "keys": 0, "presses": 0, "mouse": p.global_position,
			"last_ms": Time.get_ticks_msec(), "epoch": 0, "corr": false,
			"applied": p.global_position, "inv_sum": -1, "pulse": {}, "edge": 0, "edge_mouse": p.global_position,
			"rx": 0, "rej": 0, "corr_n": 0, "err": PackedFloat32Array()}
	else:
		_buf[id] = []
	Game.players.append(p)
	Game.player_joined.emit(p)


func _on_peer_left(id: int, info: Dictionary) -> void:
	if not heroes.has(id):
		return
	_remove(id)
	# «Из игры», а не «из Мурграда»: Мурград — деревня котиков, а миров у нас несколько.
	Game.notify(tr("%s выходит из игры.") % String(info.get("nick", tr("Игрок"))), Color(0.8, 0.8, 0.85))


func _remove(id: int) -> void:
	var p: Player = heroes.get(id)
	heroes.erase(id)
	_st.erase(id)
	_buf.erase(id)
	if p == null or not is_instance_valid(p):
		return
	# Ушёл с могилкой в лапах (перенос, Graves) — она встаёт там, где он был.
	if Net.is_host():
		World.grave_drop(p.grave_nick(), p.global_position)
		Game.fair.disconnect_hero(p)
	Game.players.erase(p)
	Game.player_left.emit(p)
	p.get_parent().remove_child(p)
	p.queue_free()


## Смерть прокси (хост): мешок уже выпал (Player._die); респаун, вайп и зритель
## --hardcore — NetCoop (scripts/net/net_coop.gd, MP-I #94).
func _on_proxy_died(p: Player) -> void:
	var coop: NetCoop = main.get("net_coop") as NetCoop if main != null else null
	if coop != null:
		coop.on_hero_died(p)


# ------------------------------------------------------------------ КАДР

func _physics_process(_delta: float) -> void:
	if not _active:
		return
	_frame += 1
	var now: int = Time.get_ticks_msec()
	var stall: int = now - _tick_ms - STALL_MS
	_tick_ms = now
	if stall > 0:
		_forgive_stall(stall, now)
	if Net.is_host():
		_host_tick()
	elif Net.is_client():
		_client_tick()


## Процесс простоял ms сверх обычного кадра: это время — не тишина связи (см. STALL_MS).
func _forgive_stall(ms: int, now: int) -> void:
	_last_state_ms = mini(_last_state_ms + ms, now)
	for id in _st:
		var st: Dictionary = _st[id]
		st["last_ms"] = mini(int(st["last_ms"]) + ms, now)


# ------------------------------------------------------------------ ХОСТ

func _host_tick() -> void:
	var now: int = Time.get_ticks_msec()
	for id in _st:
		var p: Player = heroes[id]
		var st: Dictionary = _st[id]
		var linked: bool = now - int(st["last_ms"]) <= int(LINK_LOST * 1000.0)
		if linked != p.net_linked:
			p.net_linked = linked
			if not linked:
				st["pulse"] = {}
		_apply_input(p, st)
		# Хост сам переставил прокси (возрождение, телепорт): поправка владельцу.
		if _host_moved(p, st):
			_correct(p, st)
	if _st.is_empty():
		return
	if _frame % STATE_EVERY == 0:
		_send_state()
	# Личное (OWN, инвентарь) — те же 20 Гц каждому, но игроки поделены на три кадра:
	# при полном сервере такт состояния иначе нёс всё разом и не укладывался в шаг.
	for id in _st:
		if (_frame + int(id)) % STATE_EVERY == 0:
			_send_own(int(id))
			_send_inv(int(id))


## Ввод владельца → шов test_input прокси. Нажатия, пропавшие между пакетами, —
## импульсом на один кадр. Цифры хотбара — всегда «отпущены» (слот — из пакета).
## Десять бит клавиш 0–9 остаются в пакете (#161): формат не меняется, PROTO не растёт.
## Ячейки за hotbar_size хост не выбирает — лишние нажатия просто не доходят до слота.
func _apply_input(p: Player, st: Dictionary) -> void:
	var mask: int = int(st["keys"]) if p.net_linked else 0
	var pulse: Dictionary = st["pulse"]
	var mouse: Vector2 = st["mouse"]
	# Короткое нажатие (_edges_to_pulses), уже отпущенное следующим пакетом этого же
	# кадра: один кадр «нажата» — там, где нажали.
	var edge: int = int(st.get("edge", 0))
	st["edge"] = 0
	if p.net_linked and edge != 0 and (mask & edge) != edge:
		mask |= edge
		mouse = st["edge_mouse"]
	# Тот же ввод, что кадр назад (игрок стоит или держит клавишу), и импульсов нет:
	# словари шва не пересобираем — на сорок прокси это шестьдесят раз в секунду.
	# Player шов только читает, так что прошлые словари годятся; меняется курсор.
	if pulse.is_empty() and mask == int(st.get("mask_in", -1)) and is_same(p.test_input, st.get("shim")):
		p.test_input["mouse"] = mouse
		return
	# После импульса кадр ещё собираем заново: клавиша должна вернуться к маске.
	st["mask_in"] = mask if pulse.is_empty() else -1
	var inp: Dictionary = NetCodec.mask_to_input(mask)
	var keys: Dictionary = inp["keys"]
	for i in 10:
		keys[KEY_0 + i] = false
	for code in pulse.keys():
		var seq: Array = pulse[code]
		if seq.is_empty():
			pulse.erase(code)
			continue
		keys[code] = bool(seq.pop_front())
	p.net_window_open = p.net_linked and (mask & (1 << NetCodec.BIT_WINDOW)) != 0
	p.test_input = {"keys": keys, "mouse": mouse, "mouse_buttons": inp["mouse_buttons"]}
	st["shim"] = p.test_input


func _on_input(sender: int, payload: PackedByteArray) -> void:
	var p: Player = heroes.get(sender)
	if p == null or not _st.has(sender):
		return
	var st: Dictionary = _st[sender]
	var d: Dictionary = NetCodec.decode_input(payload)
	if d.is_empty():
		return
	var steps: int = 1
	if int(st["seq"]) >= 0:
		steps = ((int(d["seq"]) - int(st["seq"]) + 0x8000) & 0xFFFF) - 0x8000
		if steps <= 0:
			return               # устаревший пакет
		_presses_to_pulses(st, int(d["presses"]))
		_edges_to_pulses(st, int(d["keys"]), d["mouse"])
	st["seq"] = int(d["seq"])
	st["keys"] = int(d["keys"])
	st["presses"] = int(d["presses"])
	st["mouse"] = d["mouse"]
	st["last_ms"] = Time.get_ticks_msec()
	st["rx"] = int(st["rx"]) + 1
	var flags: int = int(d["flags"])
	p.net_touch = (flags & NetCodec.IF_TOUCH) != 0
	# В гостях (BIT_INSIDE, #949): владелец на карте домика или каюты — на улице его нет.
	# В какой дом он вошёл, прокси запоминает на входе (Player.net_set_inside, #1037).
	p.net_set_inside((int(d["keys"]) & (1 << NetCodec.BIT_INSIDE)) != 0 and indoor_spot(d["pos"]), d["pos"])
	# Малое тело (BIT_SMALL, ADR-029): мышка, у которой срок зелья вышел, растёт у владельца —
	# когда ему хватило места. Прокси узнаёт об этом здесь.
	p.net_small((int(d["keys"]) & (1 << NetCodec.BIT_SMALL)) != 0)
	# Граница хотбара — как у владельца (шесть ячеек или десять), а не как у хоста: по ней
	# выбирается ячейка, перекладывается стопка и собирается мешок при гибели. Стопки не
	# двигаем: ячейки 7–10 у владельца с шестью — обычный рюкзак.
	var bar: int = Inventory.HOTBAR_MIN if (flags & NetCodec.IF_HOTBAR6) != 0 else Inventory.HOTBAR_MAX
	if p.inv.hotbar_size != bar:
		p.inv.hotbar_size = bar
	p.inv.selected = clampi(int(d["slot"]), 0, p.inv.hotbar_size - 1)
	if p.dead:
		return                   # мёртвый стоит, позиция владельца не важна
	var pos: Vector2 = d["pos"]
	# Хост переставил прокси, а пакет ввода пришёл раньше его следующего такта: место в
	# пакете — ещё до перестановки. Поправку выдаём здесь же. Иначе близкая перестановка
	# (в пределах position_ok) молча отменялась: место «из прошлого» сходило за обычный шаг,
	# прокси возвращался назад, а владелец о телепорте так и не узнавал.
	if _host_moved(p, st):
		_correct(p, st)
	if ((flags >> NetCodec.IF_EPOCH_SHIFT) & 3) == int(st["epoch"]):
		st["corr"] = false       # поправка принята; пакеты до неё (другая эпоха) не верим
		var dt: float = clampf(float(steps) / float(Net.INPUT_HZ), 1.0 / float(Net.INPUT_HZ), 1.0)
		# В гондоле (IF_RIDE) — только скорость: у станции на краю плато кабинка с
		# седоком может чиркнуть углом о снег, это не стена.
		var riding: bool = (flags & NetCodec.IF_RIDE) != 0
		# В кабине котолёта у героя своя карта, а её клетки в мире — земля и постройки справа от
		# котолёта. Сверка «не в стене» там не к месту: котолёт, севший у лагеря или у холма,
		# не давал клиенту дойти до красной кнопки — хост возвращал его к дверце.
		var in_cabin: bool = Game.voyage != null and (Game.voyage.aboard as Dictionary).has(sender)
		# То же в домике Мурграда: дом у холма или с соседом вплотную — клетки мира под его
		# картой твёрдые, и хост возвращал героя к двери.
		if position_ok(p.global_position, pos, dt, riding or in_cabin or p.net_inside, p.body, p.is_lizard()):
			p.global_position = pos
			p.vel = d["vel"]
			p.facing = -1 if (flags & NetCodec.IF_FACING_LEFT) != 0 else 1
			p.on_ground = (flags & NetCodec.IF_ON_GROUND) != 0
			p.gliding = (flags & NetCodec.IF_GLIDE) != 0
			p.net_ride = (flags & NetCodec.IF_RIDE) != 0
			if p.gliding:
				p.glide_pitch = atan2(p.vel.y, maxf(absf(p.vel.x), 1.0))
			st["applied"] = pos
		else:
			st["rej"] = int(st["rej"]) + 1
			_correct(p, st)
	# Расхождение «хост ↔ владелец» на этом пакете (замер mp_move).
	var err: PackedFloat32Array = st["err"]   # Packed* в словаре — копия: кладём обратно
	err.append(p.global_position.distance_to(pos))
	st["err"] = err


## Правдоподобие позиции владельца (§ 4.2.3): скорость и не в стене.
## size — коробка тела героя: у мышки (мышиное зелье, ADR-029) она ниже котиковой, и в лазе в
## одну клетку мышка «не в стене». sand — герой ящерица-песчанка (§ 22): песок и песчаник ей не
## стена, она в них плывёт.
static func position_ok(from: Vector2, to: Vector2, dt: float, riding: bool = false,
		size: Vector2 = Player.SIZE, sand: bool = false) -> bool:
	var limit: float = (Player.SPRINT_SPEED + Player.MAX_FALL) * dt * POS_FACTOR + POS_SLACK
	if from.distance_to(to) > limit:
		return false
	if riding:
		return true
	if sand:
		return not World.rect_solid_lizard(Rect2(to - size * 0.5, size))
	return not World.rect_solid_hero(Rect2(to - size * 0.5, size))   # горки — по поверхности


## Может ли точка лежать на карте домика или каюты котолёта: у двери, не дальше размаха
## карты (HouseInterior.may_cover). Слову клиента «я в гостях» хост верит только там: иначе
## правленый клиент ходил бы без урона и сквозь стены где угодно.
static func indoor_spot(p: Vector2) -> bool:
	if World.house_around(p) != null:
		return true
	var v = Game.voyage
	if v != null and v.rocket != null and is_instance_valid(v.rocket):
		return HouseInterior.may_cover((v.rocket as Rocket).door_pos(), p)
	return false


## Счётчики нажатий E/Q/V/G: каждое новое нажатие — хотя бы один кадр «нажата» у
## прокси, даже если пакет с зажатой клавишей затёрт следующим в том же кадре или
## нажали и отпустили между пакетами. Была зажата и в прошлом пакете — сначала кадр
## «отпущена» (фронт для V и E).
func _presses_to_pulses(st: Dictionary, presses: int) -> void:
	var old_keys: int = int(st["keys"])
	var old: int = int(st["presses"])
	for i in NetCodec.PRESS_KEYS.size():
		if NetCodec.presses_get(presses, i) == NetCodec.presses_get(old, i):
			continue
		var code: int = int(NetCodec.PRESS_KEYS[i])
		var was: bool = (old_keys & (1 << NetCodec.key_bit(code))) != 0
		st["pulse"][code] = [false, true] if was else [true]


## Биты уровня, у которых важно каждое нажатие: ЛКМ, ПКМ и X (забор постройки).
const EDGE_MASK: int = (1 << NetCodec.BIT_LMB) | (1 << NetCodec.BIT_RMB) | (1 << NetCodec.BIT_X)


## Тап пальца держит кнопку три-четыре кадра — это один-два пакета ввода. Пришли они
## пачкой в один кадр хоста вместе со следующим, «отпущенным» (джиттер сети, заминка
## сервера), — последний пакет затирал нажатие: тап по клетке или по плашке «Забрать»
## пропадал без следа. Каждый фронт «0 → 1» между соседними пакетами — хотя бы один
## кадр «нажата» у прокси, с курсором того пакета.
func _edges_to_pulses(st: Dictionary, mask: int, mouse: Vector2) -> void:
	var rose: int = mask & ~int(st["keys"]) & EDGE_MASK
	if rose == 0:
		return
	st["edge"] = int(st.get("edge", 0)) | rose
	st["edge_mouse"] = mouse


## Прокси стоит не там, где хост его запомнил (st["applied"]: место из последнего принятого
## пакета владельца или место прошлой поправки). Сам прокси не двигается (не интегрирует),
## значит его переставил хост: возрождение, телепорт, посадка котолёта.
static func _host_moved(p: Player, st: Dictionary) -> bool:
	return p.global_position.distance_to(st["applied"]) > 0.5


## Жёсткая поправка: владелец встаёт туда, где прокси на хосте.
func _correct(p: Player, st: Dictionary) -> void:
	st["epoch"] = (int(st["epoch"]) + 1) & 3
	st["corr"] = true
	st["corr_n"] = int(st["corr_n"]) + 1
	st["applied"] = p.global_position
	p.vel = Vector2.ZERO


func _send_state() -> void:
	var rows: Array = []
	var own: Player = _own()
	# Невидимый «сервер» (--server) не герой: его строку клиентам не шлём.
	if own != null and not own.server_ghost:
		rows.append(own.net_state_row(_slot_of(Net.my_id())))
	for id in heroes:
		rows.append((heroes[id] as Player).net_state_row(_slot_of(int(id))))
	var tick: int = (_frame / STATE_EVERY) & 0xFFFF
	var players: PackedByteArray = NetCodec.encode_state_players(tick, rows)
	# MP-F (#92): пакет — каждому клиенту свой, фантомы — в зоне интереса его героя.
	# Предметы MP-E (#90) идут своими SPAWN-обновлениями, строки предметов пусты.
	phantoms.host_sync()
	for id in _st:
		Net.send(NetCodec.Msg.STATE, NetCodec.encode_state_for_peer(players, phantoms.rows_for(heroes[id]), []), int(id))


func _send_own(id: int) -> void:
	var p: Player = heroes[id]
	var st: Dictionary = _st[id]
	var d: Dictionary = p.net_own(maxi(int(st["seq"]), 0), int(st["epoch"]), bool(st["corr"]))
	Net.send(NetCodec.Msg.OWN, NetCodec.encode_own(d), id)


## Инвентарь прокси — владельцу при изменении (полный, 36 слотов). Команды
## клиента (перекладывание, крафт, сундуки) — слой InvOps MP-G (#91).
func _send_inv(id: int) -> void:
	var p: Player = heroes[id]
	var st: Dictionary = _st[id]
	var sum: int = inv_signature(p.inv)
	var t: int = int(st.get("inv_t", 0)) + 1
	# Без изменений — повтор раз в INV_REPEAT тактов (клиент мог ещё строить мир).
	if sum == int(st["inv_sum"]) and t < INV_REPEAT:
		st["inv_t"] = t
		return
	st["inv_t"] = 0
	st["inv_sum"] = sum
	var slots: Array = []
	for s in p.inv.slots:
		slots.append([s.id, s.count, s.dna])
	Net.send(NetCodec.Msg.INV, NetCodec.encode_inv(slots, p.inv.selected, p.inv.seen_items.keys()), id)


## Подпись инвентаря: меняется, когда меняется любой слот или список виденного. Сверка
## идёт двадцать раз в секунду на каждого игрока, а слать приходится редко — поэтому без
## массивов и хэша (раньше 36 слотов собирались в массив на каждой сверке); полный список
## слотов собирается только к отправке. Всегда ≥ 0: −1 в inv_sum — «слать сейчас» (InvOps).
static func inv_signature(inv: Inventory) -> int:
	var sum: int = inv.seen_items.size()
	for s: ItemStack in inv.slots:
		sum = (sum * 31 + s.id * 257 + s.count + (s.dna & 0xFFFFFF) * 7) & 0x3FFFFFFFFFFF
	return sum


func _slot_of(id: int) -> int:
	return int(Net.peers.get(id, {}).get("slot", 0))


func _peer_of_slot(slot: int) -> int:
	for id in Net.peers:
		if int(Net.peers[id].get("slot", -1)) == slot:
			return int(id)
	return -1


# ------------------------------------------------------------------ КЛИЕНТ

func _client_tick() -> void:
	var own: Player = _own()
	if own == null:
		return
	var s: Dictionary = own.net_input_sample()
	var keys: Dictionary = s["keys"]
	for i in NetCodec.PRESS_KEYS.size():
		var code: int = int(NetCodec.PRESS_KEYS[i])
		var down: bool = bool(keys.get(code, false))
		if down and not bool(_down_prev.get(code, false)):
			_presses = NetCodec.presses_bump(_presses, i)
		_down_prev[code] = down
	if _frame % INPUT_EVERY == 0 and not mute_input:
		var flags: int = (own.net_epoch & 3) << NetCodec.IF_EPOCH_SHIFT
		if own.facing < 0:
			flags |= NetCodec.IF_FACING_LEFT
		if own.on_ground:
			flags |= NetCodec.IF_ON_GROUND
		if own.gliding:
			flags |= NetCodec.IF_GLIDE
		if own.riding >= 0:
			flags |= NetCodec.IF_RIDE
		if UI.touch_on:
			flags |= NetCodec.IF_TOUCH
		if own.inv.hotbar_size <= Inventory.HOTBAR_MIN:
			flags |= NetCodec.IF_HOTBAR6
		Net.send(NetCodec.Msg.INPUT, NetCodec.encode_input({"seq": _seq,
			"keys": NetCodec.keys_mask(keys, s["buttons"], UI.blocking(), own.house != null, own.is_small()),
			"mouse": s["mouse"],
			"slot": own.inv.selected, "presses": _presses, "pos": own.global_position,
			"vel": own.vel, "flags": flags}))
		_seq = (_seq + 1) & 0xFFFF
		stats["tx"] = int(stats.get("tx", 0)) + 1
	# Пока мир хоста не получен, идёт вход, а в полёте хозяин строит новый край и молчит — предупреждать не о чем;
	# тишину считаем со снимка и с посадки.
	if Game.net_world == null or not Game.net_world.is_joined or (Game.voyage != null and Game.voyage.flight >= 0.0):
		_last_state_ms = Time.get_ticks_msec()
	elif not _link_warned and Time.get_ticks_msec() - _last_state_ms > int(Net.LINK_WARN * 1000.0):
		_link_warned = true
		Game.notify("Связь с хостом прерывается…", Color(1.0, 0.7, 0.4))


## Марионетки — в кадре отрисовки (после приёма пакетов этого кадра), на
## INTERP_DELAY в прошлом по часам хоста. Часы рисования идут местным временем и
## плавно подтягиваются к «последний пакет + сколько прошло с его приёма − задержка»;
## скачок больше RT_SNAP (подвисание, смена хоста) — сразу.
const RT_SNAP: float = 0.3
const RT_PULL: float = 5.0            ## скорость подтяжки часов рисования, 1/с


func _process(delta: float) -> void:
	if not _active or not Net.is_client() or _ext_tick < 0:
		return
	var target: float = _last_t + (_now() - _last_rx) - Net.INTERP_DELAY
	if not _rt_ok or absf(target - render_time) > RT_SNAP:
		render_time = target
		_rt_ok = true
	else:
		render_time += delta
		render_time += (target - render_time) * minf(1.0, delta * RT_PULL)
	for id in heroes:
		_interp(heroes[id], _buf.get(id, []), render_time)


static func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func _on_state(sender: int, payload: PackedByteArray) -> void:
	if sender != 1:
		return
	var d: Dictionary = NetCodec.decode_state(payload)
	if d.is_empty():
		return
	var tick: int = int(d["tick"])
	if _ext_tick < 0:
		_ext_tick = tick
	else:
		var step: int = ((tick - (_ext_tick & 0xFFFF) + 0x8000) & 0xFFFF) - 0x8000
		if step <= 0:
			return
		_ext_tick += step
	var t: float = float(_ext_tick) / float(Net.TICK_HZ)
	_last_t = t
	_last_rx = _now()
	_last_state_ms = Time.get_ticks_msec()
	_link_warned = false
	stats["rx_state"] = int(stats.get("rx_state", 0)) + 1
	phantoms.on_state(t, d["phantoms"])   # MP-F (#92)
	var me: int = Net.my_id()
	for row in d["players"]:
		var peer: int = _peer_of_slot(int(row["slot"]))
		if peer == me:
			var own: Player = _own()
			if own != null:
				own.net_apply_own_row(row)
		elif _buf.has(peer):
			var b: Array = _buf[peer]
			b.append({"t": t, "pos": row["pos"], "vel": row["vel"], "row": row})
			while b.size() > 2 and float(b[0]["t"]) < t - BUF_SEC:
				b.pop_front()


## Кот (#176): тот же такт, что STATE. Пустой кадр — кот сел.
func _on_cat(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var row: Dictionary = NetCodec.decode_cat(payload)
	if row.has("bad"):
		return
	phantoms.on_cat(float(_ext_tick) / float(Net.TICK_HZ), row)


## Плоды растений с хоста (при изменении).
func _on_flora(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	Game.net_flora(payload)


## Задания Мурграда с хоста (при каждом изменении).
func _on_village(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	Game.net_village(payload)


func _on_farm(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	Game.net_farm(payload)


## Друзья хозяйства с хоста (Ф2, #984): с кем этот игрок делит хозяйство и кто делит с ним. Изменилось
## — замки сундуков на экране другие, страница «Котики в игре» — тоже.
func _on_fair(sender: int, payload: PackedByteArray) -> void:
	if sender == 1 and Net.is_client():
		Game.fair.apply_view(NetCodec.decode_fair(payload))


func _on_friends(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	if not NetLapse.net_apply_friends(NetCodec.decode_friends(payload)):
		return
	for m in World.machines.values():
		if m is Chest and is_instance_valid(m):
			(m as Chest).queue_redraw()
	if UI.panel != null and UI.panel.visible:
		UI.panel.queue_redraw()   # окно сундука: замок со значками
	if UI.pause != null and UI.pause.has_method("refresh_cats_if_open"):
		UI.pause.refresh_cats_if_open()


## Ночные птицы: тот же такт, что STATE. Пустой кадр — птицы улетели.
func _on_birds(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var rows = NetCodec.decode_birds(payload)
	if rows == null:
		return
	phantoms.on_birds(rows)


## Котики-ниндзя, Большой Мур и звёздочки: тот же такт, что STATE.
func _on_mobs(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var d = NetCodec.decode_mobs(payload)
	if d == null:
		return
	phantoms.on_mobs(d)


## Интерполяция марионетки между пакетами; за последним — экстраполяция не дальше
## EXTRAP_MAX; скачок дальше SNAP_DIST (возрождение) — без интерполяции.
func _interp(p: Player, b: Array, rt: float) -> void:
	if b.is_empty():
		return
	var s: Array = Net.sample(b, rt, NetCodec.PF_ON_GROUND, SNAP_DIST)
	var vel: Vector2 = s[1]
	# Пакетов нет дольше EXTRAP_MAX — марионетка стоит, а не бежит на месте.
	if rt - float(b[b.size() - 1]["t"]) > Net.EXTRAP_MAX:
		vel = Vector2.ZERO
	p.net_apply_puppet(s[0], vel, s[2])


func _on_own(sender: int, payload: PackedByteArray) -> void:
	var own: Player = _own()
	if sender != 1 or own == null:
		return
	var d: Dictionary = NetCodec.decode_own(payload)
	if d.is_empty():
		return
	stats["rx_own"] = int(stats.get("rx_own", 0)) + 1
	own.net_apply_own(d)


## Инвентарь своего героя с хоста. Выбранный слот — свой (его шлёт пакет ввода).
func _on_inv(sender: int, payload: PackedByteArray) -> void:
	var own: Player = _own()
	if sender != 1 or own == null:
		return
	var d: Dictionary = NetCodec.decode_inv(payload)
	if d.is_empty():
		return
	var slots: Array = d["slots"]
	for i in mini(slots.size(), own.inv.size):
		var e: Array = slots[i]
		own.inv.slots[i] = ItemStack.new(int(e[0]), int(e[1]), Plant.seed_memory(int(e[0]), int(e[2]) if e.size() > 2 else 0)) \
				if int(e[1]) > 0 else ItemStack.new()
	# Хвост seen (#171): потраченное тоже открывает рецепт. Слоты не помечаем
	# сами — иначе пустой подбор на клиенте открыл бы строку без сигнала хоста.
	# Первый пакет после входа (#1514) несёт всё, что герой держал за забег, — это не находки:
	# помечаем молча. Иначе дневник записи прогона писал «впервые в лапах» на каждый давно
	# знакомый предмет, а рюкзак — «Теперь можно сделать» на каждый рецепт.
	var quiet: bool = own != _seen_synced
	_seen_synced = own
	for id in d.get("seen", []):
		if not quiet:
			own.inv.mark_seen(int(id))
		elif int(id) != IDs.I.NONE:
			own.inv.seen_items[int(id)] = true
	own.inv.changed.emit()


# ------------------------------------------------------------------ ОБРАТНАЯ СВЯЗЬ
## Отправители событий (хост). Их зовут обёртки Player; принимает UI.net_event.

## Дальше этого от точки события (по каждой оси, px) клиенту оно не нужно: звук он сам не
## играет дальше Sfx.HEAR_DIST от камеры, а крошка, кольцо и удар — за краем экрана. Запас
## — на камеру, которая смотрит вперёд героя, и на отдалённый вид.
const EVENT_REACH: float = 1200.0


## Звук в точке — клиентам, чей герой рядом (канал 0). skip — пир, которому не слать:
## владелец героя этот звук уже сыграл сам (отскок от резины считает он).
static func send_sound(pos: Vector2, id: String, volume_db: float, pitch: float, skip: int = 0) -> void:
	var sid: int = NetCodec.sound_id(id)
	if sid >= 0:
		_send_near(pos, NetCodec.encode_sound(pos, sid, volume_db, pitch), skip)


## Событие в точке — только тем, кто рядом. Каждое сообщение каждому клиенту стоит хосту
## времени, а копающий игрок шлёт их шесть в секунду: на сорок игроков, разбредшихся по
## карте, рассылка «всем» съедала треть шага мира. Погибший смотрит чужими глазами
## (камера у товарища) — ему шлём всё. Рядом все — одна общая рассылка, как раньше.
## skip — пир, которому событие не нужно (он его причина и уже видел у себя).
static func _send_near(pos: Vector2, payload: PackedByteArray, skip: int = 0) -> void:
	var near: PackedInt32Array = PackedInt32Array()
	var clients: int = 0
	for h in Game.players:
		var p: Player = h as Player
		if p == null or not is_instance_valid(p) or p.net_role != Player.NetRole.PROXY:
			continue
		clients += 1
		if p.peer_id == skip:
			continue
		var d: Vector2 = p.global_position - pos
		if p.dead or (absf(d.x) <= EVENT_REACH and absf(d.y) <= EVENT_REACH):
			near.append(p.peer_id)
	if near.size() == clients:
		Net.send(NetCodec.Msg.EVENT, payload)
		return
	for id in near:
		Net.send(NetCodec.Msg.EVENT, payload, id)


## Личное уведомление — только владельцу (канал 2). icon — предмет в кадре (#171).
static func send_notify(peer: int, pos: Vector2, text: String, color: Color, icon: int = 0) -> void:
	Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_notify(pos, text, color, icon), peer)


## Эффект в мире (канал 0): крошка, кольцо, удар — тем, кто рядом; салют виден издалека,
## а фонтан меняет мир, стук снизу — общая история: они идут всем. skip — пир, которому не слать
## (см. send_sound).
static func send_fx(kind: int, pos: Vector2, arg: int, skip: int = 0, rocks: PackedByteArray = PackedByteArray()) -> void:
	var payload: PackedByteArray = NetCodec.encode_fx(pos, kind, arg, rocks)
	if kind == NetCodec.Fx.FIREWORK or kind == NetCodec.Fx.FOUNTAIN or kind == NetCodec.Fx.KNOCK:
		Net.send(NetCodec.Msg.EVENT, payload)
	else:
		_send_near(pos, payload, skip)


## Удар по герою — владельцу (канал 2): отбрасывание, оглушение, вспышка.
static func send_hit(peer: int, pos: Vector2, knock: Vector2, stun: float) -> void:
	Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_hit(pos, knock, stun), peer)


## Куда летят брызги отскока от резины (аргумент Fx.RUBBER): вверх — от пола, вниз — от
## потолка, вбок и чуть вверх — от стены.
const RUBBER_PUSH: Array = [Vector2(0.0, -1.0), Vector2(0.0, 1.0), Vector2(-1.0, -0.3), Vector2(1.0, -0.3)]


## Сторона отскока по вектору «куда отбросило»: номер в RUBBER_PUSH.
static func rubber_side(away: Vector2) -> int:
	if absf(away.x) > absf(away.y):
		return 2 if away.x < 0.0 else 3
	return 0 if away.y < 0.0 else 1


static func rubber_push(side: int) -> Vector2:
	return RUBBER_PUSH[clampi(side, 0, RUBBER_PUSH.size() - 1)]


## Нарисовать эффект в мире (и у своего героя, и по событию с хоста). Сервер без окна
## рисует только то, что меняет мир (фонтан): крошку и кольца видеть некому.
static func play_fx(kind: int, pos: Vector2, arg: int, rocks: PackedByteArray = PackedByteArray()) -> void:
	if Net.no_view and kind != NetCodec.Fx.FOUNTAIN:
		return
	match kind:
		NetCodec.Fx.CHIP_TILE:
			UI.spawn_chip(World.world_to_cell(pos), DB.tile_color(arg))
		NetCodec.Fx.CHIP_REPAIR:
			UI.spawn_chip(World.world_to_cell(pos), Color(0.75, 0.7, 0.6))
		NetCodec.Fx.RING_EMP:
			var sneeze: int = MixSneeze.kind_of(arg)
			var warm: bool = arg == TrexRoar.FX_ARG or sneeze == PotionMix.FIRE
			UI.flash_ring(pos, TrexRoar.C_WAVE if warm else Color(0.4, 0.9, 1.0))
			if arg == TrexRoar.FX_ARG:
				TrexRoar.roar(pos)
			elif sneeze != 0:
				MixSneeze.sneeze(pos, sneeze)
		NetCodec.Fx.SLASH:
			UI.spawn_slash(pos)
		NetCodec.Fx.FIREWORK:
			if UI.fireworks != null and is_instance_valid(UI.fireworks):
				UI.fireworks.launch(pos, arg)
		NetCodec.Fx.FOUNTAIN:
			World.fountain_event(arg)
		NetCodec.Fx.RUBBER:
			UI.spawn_burst(pos, DB.pal("rubber_gloss"), rubber_push(arg) * 90.0)
		NetCodec.Fx.BLAST:
			Blast.on_fx(pos, arg, {}, rocks)
		NetCodec.Fx.KNOCK:
			Game.knock.on_fx(arg, pos)


# ------------------------------------------------------------------ НИК НАД ГОЛОВОЙ

## Ник товарища над головой (§ 4.2.3): шрифт ThemeDB.fallback_font 8 px, светлый тон
## скафандра. Отдельный узел-ребёнок: рисунок героя (Avatar, MP-B/MP-L) не тронут.
## Родитель — герой или двойник в маске товарища (MP-J, #95): узел читает его поля
## nick и look (у Player и у Phantom они одни и те же), мёртвого не подписывает.
class NickTag extends Node2D:
	const FONT_SIZE: int = 8
	const LIFT: float = 9.0

	var _shown: String = ""

	func _ready() -> void:
		z_index = 1

	## Текст над головой: "" — не подписывать (нет ника, погиб, рассеян).
	func text() -> String:
		var p: Node = get_parent()
		if p == null or p.get("dead") == true or p.get("alive") == false:
			return ""
		return String(p.get("nick"))

	func _process(_delta: float) -> void:
		var p: Node = get_parent()
		var n: String = text()
		var key: String = "" if n == "" else n + "|%d" % int(p.get("look"))
		if key != _shown:
			_shown = key
			queue_redraw()

	func _draw() -> void:
		var n: String = text()
		if n == "":
			return
		NetPlayers.draw_nick(self, Vector2(0.0, -Player.SIZE.y * 0.5 - LIFT), n, int(get_parent().get("look")))


## Ник над головой: буквы с тенью, тон — светлый цвет скафандра этого вида. at — середина
## нижней кромки букв. Так подписаны товарищи (NickTag) и сосед по миру (KeeperPost): он
## выглядит как игрок, а не как работник с табличкой.
static func draw_nick(canvas: CanvasItem, at: Vector2, nick: String, look: int) -> void:
	var font: Font = ThemeDB.fallback_font
	var w: float = font.get_string_size(nick, HORIZONTAL_ALIGNMENT_LEFT, -1, NickTag.FONT_SIZE).x
	canvas.draw_string(font, Vector2(at.x - w * 0.5 + 0.5, at.y + 0.5), nick, HORIZONTAL_ALIGNMENT_LEFT, -1,
			NickTag.FONT_SIZE, Color(0, 0, 0, 0.6))
	canvas.draw_string(font, Vector2(at.x - w * 0.5, at.y), nick, HORIZONTAL_ALIGNMENT_LEFT, -1, NickTag.FONT_SIZE,
			Avatar.tag_color(look).lightened(0.55))
