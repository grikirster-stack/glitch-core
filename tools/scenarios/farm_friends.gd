extends ScenarioBase
## Друзья хозяйства (Ф2 эпика #1516, #984; docs/adr/0018-farmilka-calls.md, § 3.5): хозяин сам
## выбирает, с кем делит хозяйство. Считает выделенный сервер; здесь — без второго процесса
## (NetLapse.forced), по сети и кнопками страницы «Котики в игре» — mp_farm_friends.
##  * пока Аня ни с кем не делит хозяйство, её сундук заперт для Бориса — и без неё, и при ней;
##    его раздатчик из её сундука не берёт, её корзина без неё в его сундук не кладёт;
##  * Аня делит хозяйство с Борисом (NetLapse.set_friend по метке): ей — строка, ему — строка;
##    делят направленно — Борис берёт из её сундуков, она из его — нет;
##  * друг берёт из её сундука и без неё: лапами, его раздатчик, настройки её ящика меняет; её
##    корзина без неё кладёт добычу и в его сундук; вещь, что ждёт Аню на земле, ему в лапы
##    идёт, его кормушка её берёт; в её пруду он ловит; её постройки он снимает, как она сама, —
##    и пустой сундук: охрана построек (Ф5) спрашивает ту же NetLapse.may_take;
##  * список — в записи мира: читается обратно; файл без ключа — ни с кем;
##  * Аня больше не делит — замок на месте сразу, Борису строка; друга, которого нет в игре,
##    убирают по метке из списка; чужая метка — «нет в игре», своя — отказ; друзей не больше
##    восьми;
##  * кадр Msg.FRIENDS и команда InvOp.FRIEND — туда-обратно; своя игра по сети — без друзей.

const ANNA: int = 7301
const BORIS: int = 7302
const VERA: int = 7303
const T0: int = 1900000000
const SHARED: String = "Хозяйство общее с котиком Борис: он берёт из твоих сундуков, а твои работники без тебя кладут и в его."
const UNSHARED: String = "Хозяйство больше не общее с котиком Борис."
const TOLD_ON: String = "Котик Аня делит с тобой хозяйство: бери из его сундуков."
const TOLD_OFF: String = "Котик Аня больше не делит с тобой хозяйство."


## Игрок «в мире»: Аня и Вера входят и выходят.
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false
	var told: Array = []

	func tell(text: String, _color: Color = Color.WHITE) -> void:
		told.append(Tr.shown(text))


var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _time0: float = 0.0
var _cells: Array = []
var _anna: Guest = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_row = stand_in_corridor(0) - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	Game.farm.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	# Аня вышла из мира в час T0; в мире — Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	Net.parked[VERA] = {"nick": "Вера", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	await wait(0.3)
	_alone()
	_share()
	_hands()
	_machines()
	_farm()
	_ground()
	_save()
	_unshare()
	_rules()
	_wire()
	_cleanup()
	finish()


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c: ставит герой с uid хозяина (как Player._place_selected).
func _place(kind: String, c: Vector2i, uid: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, c, d)
	if m != null and uid > 0:
		var was: int = int(player.net_uid)
		var nick: String = String(player.nick)
		player.net_uid = uid
		player.nick = "Аня" if uid == ANNA else "Борис"
		player._stamp_placed(kind, c)
		player.net_uid = was
		player.nick = nick
		if kind == "Chest":
			(m as Chest).lock = 30   # замок со значками: без него сундук открыт всем (symbol_lock)
	if not _cells.has(c):
		_cells.append(c)
	return m


func _drop(at: Array) -> void:
	for c in at:
		var m = World.machines.get(c)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		if m is Workplace:
			(m as Workplace).worker = 0
		remove_machine(c)
		_cells.erase(c)


## Аня входит в мир и выходит из него.
func _anna_in() -> void:
	_anna = Guest.new()
	_anna.net_uid = ANNA
	_anna.nick = "Аня"
	Game.players.append(_anna)


func _anna_out() -> void:
	Game.players.erase(_anna)
	_anna.free()
	_anna = null


## Аня (в мире) делит хозяйство с котиком uid или больше не делит. Ответ — как его прочтёт она.
func _anna_shares(uid: int, on: bool) -> String:
	var was_in: bool = _anna != null
	if not was_in:
		_anna_in()
	var res: Dictionary = NetLapse.set_friend(_anna, Chest.owner_tag(uid), on)
	if not was_in:
		_anna_out()
	return Tr.shown(String(res["text"]))


func _notes(part: String) -> int:
	var n: int = 0
	for row in UI.hud.notes:
		if String(row.get("text", "")).contains(part):
			n += 1
	return n


func _sweep_item(d: Dispenser) -> void:
	if is_instance_valid(d._last):
		d._last.queue_free()
	d._last = null
	d._wait_id = IDs.I.NONE


# ------------------------------------------------------------------ НИ С КЕМ

func _alone() -> void:
	var chest: Chest = _place("Chest", _c(3), ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 6)
	var his: Dispenser = _place("Dispenser", _c(4), BORIS, 0) as Dispenser
	var got: int = his.dispense()
	_sweep_item(his)
	ok("Аня ни с кем не делит хозяйство: её сундук заперт для Бориса, его раздатчик из него не берёт",
			NetLapse.locked(chest, player) and not NetLapse.may_take(ANNA, BORIS) and got == IDs.I.NONE
			and chest_count(chest, IDs.I.COAL) == 6 and NetLapse.friends_of(ANNA).is_empty(), "выдал %d" % got)
	var mirror: MachineBase = _place("Mirror", _c(15), ANNA)
	ok("её зеркало Борису не снять (Ф5)", mirror != null and mirror.placed_by == ANNA
			and NetLapse.dismantle_barred(mirror, player) and mirror.pickup_denied_for(player) != "")
	_anna_in()
	var shut: bool = NetLapse.locked(chest, player)
	_anna_out()
	ok("и при ней — тоже (Ф1)", shut)


# ------------------------------------------------------------------ ДЕЛИТЬ

func _share() -> void:
	var told0: int = _notes(TOLD_ON)
	var said: String = _anna_shares(BORIS, true)
	ok("Аня делит хозяйство с Борисом по его метке: ей — строка", said == SHARED and NetLapse.friends_of(ANNA) == [BORIS]
			and NetLapse.is_friend(ANNA, BORIS), said)
	ok("Борису — строка в ленту", _notes(TOLD_ON) == told0 + 1, "строк %d" % (_notes(TOLD_ON) - told0))
	ok("делят направленно: Борис берёт из хозяйства Ани, она из его — нет", NetLapse.may_take(ANNA, BORIS)
			and not NetLapse.may_take(BORIS, ANNA) and NetLapse.may_take(BORIS, BORIS))
	var again: String = _anna_shares(BORIS, true)
	ok("второй раз — то же, друг один", again == SHARED and NetLapse.friends_of(ANNA) == [BORIS])
	var mine: Dictionary = NetLapse.friends_view(ANNA)
	var his: Dictionary = NetLapse.friends_view(BORIS)
	ok("что знает каждый: у Ани в списке Борис с ником, у Бориса — что Аня делит с ним",
			mine["mine"] == [[Chest.owner_tag(BORIS), "Борис"]] and (mine["me"] as Array).is_empty()
			and (his["mine"] as Array).is_empty() and his["me"] == [Chest.owner_tag(ANNA)] and bool(mine["on"]),
			"%s | %s" % [str(mine), str(his)])


# ------------------------------------------------------------------ ЛАПАМИ

func _hands() -> void:
	var chest: Chest = World.machines.get(_c(3)) as Chest
	var empty: Chest = _place("Chest", _c(6), ANNA) as Chest
	var box: RequestBox = _place("RequestBox", _c(7), ANNA) as RequestBox
	var take: Dictionary = {"flags": 0, "id": IDs.I.COAL}
	ok("Ани нет в мире, а Борис — друг: её сундук и ящик ему открыты", not NetLapse.online(ANNA)
			and not NetLapse.locked(chest, player) and not chest.locked_to(player) and not box.locked_to(player)
			and not InvOps._takes_from_locked(player, chest, NetCodec.Box.CHEST, NetCodec.Box.INV, 0, take))
	var coal0: int = player.inv.count_of(IDs.I.COAL)
	var r: Dictionary = InvOps.take_all(player.inv, chest)
	ok("«Забрать всё» из её сундука у друга работает", int(r["n"]) == 6 and player.inv.count_of(IDs.I.COAL) == coal0 + 6
			and chest.is_empty(), "забрано %d" % int(r["n"]))
	chest.receive_item(IDs.I.COAL, 6)
	player.inv.remove_id(IDs.I.COAL, 6)
	ok("настройки её ящика друг меняет", box.settings_denied(player) == "")
	var mirror: MachineBase = World.machines.get(_c(15)) as MachineBase
	ok("её постройки друг снимает, как она сама, — и пустой сундук (Ф5 спрашивает ту же may_take)",
			empty.pickup_denied_for(player) == "" and mirror.pickup_denied_for(player) == ""
			and not NetLapse.dismantle_barred(mirror, player),
			"%s | %s" % [Tr.shown(empty.pickup_denied_for(player)), Tr.shown(mirror.pickup_denied_for(player))])
	_drop([_c(6), _c(7)])


# ------------------------------------------------------------------ ПОСТРОЙКИ

func _machines() -> void:
	var chest: Chest = World.machines.get(_c(3)) as Chest
	var his: Dispenser = World.machines.get(_c(4)) as Dispenser
	var got: int = his.dispense()
	_sweep_item(his)
	ok("раздатчик Бориса берёт из её сундука и без неё", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 5
			and not his._locked and not NetLapse.locked_for(chest, his), "выдал %d" % got)
	var vera_disp: Dispenser = _place("Dispenser", _c(3, -1), VERA, 3) as Dispenser
	got = vera_disp.dispense()
	_sweep_item(vera_disp)
	ok("раздатчик Веры (не друг) — по-прежнему нет", got == IDs.I.NONE and NetLapse.locked_for(chest, vera_disp)
			and chest_count(chest, IDs.I.COAL) == 5, "выдал %d" % got)
	_drop([_c(3, -1)])


# ------------------------------------------------------------------ ХОЗЯЙСТВО БЕЗ ХОЗЯЙКИ

func _farm() -> void:
	# Корзина Ани; вплотную — сундук Бориса, дальше — сундук Веры.
	var basket: WorkBasket = _place("Basket", _c(20), ANNA) as WorkBasket
	basket.set_process(false)
	var boris: Chest = _place("Chest", _c(21), BORIS) as Chest
	var vera: Chest = _place("Chest", _c(19), VERA) as Chest
	ok("корзина Ани без неё: сундук друга не чужой, сундук Веры — чужой", not NetLapse.stranger_to(basket, boris)
			and NetLapse.stranger_to(basket, vera) and basket.chests() == [boris] and basket.linked_chest() == boris,
			"сундуков у корзины %d" % basket.chests().size())
	basket._carry_id = IDs.I.CHERRY
	basket._carry_n = 3
	basket._finish_trip()
	ok("добыча корзины Ани без неё легла в сундук друга", chest_count(boris, IDs.I.CHERRY) == 3 and vera.is_empty(),
			"у Бориса %d" % chest_count(boris, IDs.I.CHERRY))
	# Пруд Ани: друг ловит и без неё, Вера — нет.
	var pond: Dictionary = {"owner": ANNA}
	ok("в пруду Ани друг ловит и без неё, Вера — нет", Fishery.owner_of(pond) == ANNA
			and not NetLapse.pond_locked(pond, BORIS) and NetLapse.pond_locked(pond, VERA), str(Fishery.owner_of(pond)))
	_drop([_c(19), _c(20), _c(21)])


# ------------------------------------------------------------------ ВЕЩЬ НА ЗЕМЛЕ

func _ground() -> void:
	var e: ItemEntity = ItemEntity.drop(IDs.I.APPLE, 2, World.cell_to_world(_c(10)))
	e.wait_for(ANNA)
	var feeder: WormFeeder = _place("WormFeeder", _c(12), BORIS) as WormFeeder
	var vera: Guest = Guest.new()
	vera.net_uid = VERA
	ok("вещь, что ждёт Аню, другу в лапы идёт, его кормушке — тоже; Вере — нет", e.kept() and not e.kept_from(player)
			and e.gives_to(feeder) and e.kept_from(vera), "ждёт %d" % e.kept_for)
	vera.free()
	e.queue_free()
	_drop([_c(12)])


# ------------------------------------------------------------------ ЗАПИСЬ МИРА

func _save() -> void:
	var d: Dictionary = NetLapse.to_save()
	ok("друзья хозяйства — в записи мира", d.has("friends") and (d["friends"] as Dictionary).get(ANNA, []) == [BORIS],
			str(d.get("friends")))
	NetLapse.from_save(d)
	ok("читаются обратно", NetLapse.friends_of(ANNA) == [BORIS] and NetLapse.may_take(ANNA, BORIS))
	var old: Dictionary = d.duplicate(true)
	old.erase("friends")
	NetLapse.from_save(old)
	var none: bool = NetLapse.friends.is_empty()
	NetLapse.from_save({"seen": d["seen"], "friends": {ANNA: [BORIS, BORIS, ANNA, -3, "x"], -1: [BORIS], 0: [VERA]}})
	ok("файл без ключа — ни с кем; повтор, сама хозяйка и мусор отброшены", none and NetLapse.friends_of(ANNA) == [BORIS]
			and NetLapse.friends.size() == 1, str(NetLapse.friends))
	NetLapse.touch(ANNA)
	Away.now_override = T0


# ------------------------------------------------------------------ БОЛЬШЕ НЕ ДЕЛИТЬ

func _unshare() -> void:
	var chest: Chest = World.machines.get(_c(3)) as Chest
	var his: Dispenser = World.machines.get(_c(4)) as Dispenser
	var told0: int = _notes(TOLD_OFF)
	var said: String = _anna_shares(BORIS, false)
	var got: int = his.dispense()
	_sweep_item(his)
	ok("Аня больше не делит: замок на месте сразу, раздатчик Бориса не берёт, ей — строка", said == UNSHARED
			and NetLapse.locked(chest, player) and got == IDs.I.NONE and NetLapse.friends_of(ANNA).is_empty(), said)
	ok("Борису — строка в ленту", _notes(TOLD_OFF) == told0 + 1)
	ok("и её зеркало Борису снова не снять", NetLapse.dismantle_barred(World.machines.get(_c(15)), player))
	# Вера была в мире, Аня поделилась с ней, Вера ушла — убрать её из друзей можно и без неё.
	var vera: Guest = Guest.new()
	vera.net_uid = VERA
	vera.nick = "Вера"
	Game.players.append(vera)
	var on: String = _anna_shares(VERA, true)
	Game.players.erase(vera)
	vera.free()
	var off: String = _anna_shares(VERA, false)
	ok("друга, которого нет в игре, убирают по метке из списка", on.contains("Вера") and off == "Хозяйство больше не общее с котиком Вера."
			and NetLapse.friends_of(ANNA).is_empty(), "%s | %s" % [on, off])


# ------------------------------------------------------------------ ПРАВИЛА

func _rules() -> void:
	var nobody: String = _anna_shares(7399, true)
	ok("метка котика, которого нет ни в игре, ни в друзьях, — «нет в игре»", nobody == "Этого котика сейчас нет в игре."
			and NetLapse.friends.is_empty(), nobody)
	var self_share: String = _anna_shares(ANNA, true)
	ok("со своим хозяйством делиться не нужно", self_share == "Своё хозяйство и так твоё.", self_share)
	_anna_in()
	var guests: Array = []
	for k in NetLapse.FRIENDS_MAX + 1:
		var g: Guest = Guest.new()
		g.net_uid = 7400 + k
		g.nick = "Гость %d" % k
		Game.players.append(g)
		guests.append(g)
	var last: String = ""
	for g in guests:
		last = Tr.shown(String(NetLapse.set_friend(_anna, Chest.owner_tag(int(g.net_uid)), true)["text"]))
	ok("друзей хозяйства не больше восьми: девятому — отказ", NetLapse.friends_of(ANNA).size() == NetLapse.FRIENDS_MAX
			and last == "Делить хозяйство можно не больше чем с 8 котиками.", last)
	for g in guests:
		Game.players.erase(g)
		g.free()
	_anna_out()
	NetLapse.friends.clear()
	NetLapse.forced = false
	var home: Dictionary = NetLapse.set_friend(player, Chest.owner_tag(ANNA), true)
	NetLapse.forced = true
	ok("своя игра по сети — друзей хозяйства нет", not bool(home["ok"]) and NetLapse.friends.is_empty()
			and Tr.shown(String(home["text"])) == "Делить хозяйство можно только в мире на сервере.")


# ------------------------------------------------------------------ СЕТЬ

func _wire() -> void:
	var view: Dictionary = {"on": true, "mine": [[Chest.owner_tag(BORIS), "Борис"]], "me": [Chest.owner_tag(ANNA), 0x1234]}
	var back: Dictionary = NetCodec.decode_friends(NetCodec.encode_friends(view))
	ok("кадр Msg.FRIENDS туда-обратно", back == view.merged({"open": [], "lock": {}}), str(back))
	ok("битый кадр — пусто", NetCodec.decode_friends(PackedByteArray([1, 2, 3])).is_empty()
			and NetCodec.decode_friends(var_to_bytes({"mine": "x", "me": []})).is_empty())
	var args: PackedByteArray = NetCodec.encode_inv_args(NetCodec.InvOp.FRIEND, {"tag": 0xBEEF, "on": true})
	var cmd: Dictionary = NetCodec.decode_inv_args(NetCodec.InvOp.FRIEND, args)
	ok("команда InvOp.FRIEND: метка и «делить» туда-обратно, 3 байта", args.size() == 3 and int(cmd["tag"]) == 0xBEEF
			and bool(cmd["on"]), str(cmd))
	NetLapse.net_reset_friends()
	var changed: bool = NetLapse.net_apply_friends(back)
	ok("клиент запомнил слово хоста: кто делит с ним хозяйство", changed and NetLapse.net_friends_on
			and NetLapse.shares_with_me(Chest.owner_tag(ANNA)) and not NetLapse.shares_with_me(Chest.owner_tag(VERA))
			and not NetLapse.net_apply_friends(back))
	NetLapse.net_reset_friends()


func _cleanup() -> void:
	_drop(_cells.duplicate())
	if _anna != null:
		_anna_out()
	player.net_uid = _uid0
	player.nick = _nick0
	Net.parked = _parked0
	NetLapse.forced = false
	NetLapse.reset()
	NetLapse.net_reset_friends()
	Away.now_override = -1
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()
