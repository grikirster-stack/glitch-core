extends ScenarioBase
## Заброшенная ферма, продолжение (docs/adr/0018-farmilka-calls.md, § 3.5; docs/come-back.md,
## «Заброшенная ферма») — замок от построек, замок на экране игрока и срок на замке. Считает
## выделенный сервер; здесь — без второго процесса (NetLapse.forced), по сети — mp_lapse.
##  * постройка помнит, кто её поставил, и пишет это в сохранение; постройка мира или сборки
##    старше отметки — ничья;
##  * сундук ушедшей хозяйки не отдаёт вещи чужим постройкам: раздатчик, горелка, огонёк, пресс,
##    тележка, заводной котик, кормушка, прилавок, верстак, почтовая площадка и склад котолёта;
##    её собственные постройки и постройки без отметки работают, как раньше;
##  * обменом стопок взять из него тоже нельзя — ни другую вещь, ни семечко с другой памятью;
##  * раздатчик и тележка говорят почему (подсказка, подпись над работником, запись сети), а
##    тому, кто поставил постройку, — строка в ленту, один раз;
##  * тележка и заводной котик хозяйки груз из её сундука возят только в её же постройки: чужой
##    сундук на пути его не получает;
##  * запись сети сундука несёт замок и срок — окно сундука и плашка знают о замке заранее:
##    на ячейках замочки, «Забрать всё» выключена, взять нельзя — положить можно;
##  * до общего хозяйства меньше десяти дней — сундук говорит, через сколько дней он станет общим;
##  * хозяйка в мире — замок тот же (решение владельца 19.12.2026, #984, п. 1; эпик #1516, Ф1):
##    чужие постройки из её сундука не берут, окно и плашка говорят «чужой сундук», запись сети
##    несёт «сундук хозяйский»; её постройки работают, как и без неё; склад котолёта при ней
##    сундук берёт, её тележка возит и в чужой сундук — это правило «пока хозяина нет» (#969);
##  * срок вышел, своя игра по сети — замка от построек нет.

const ANNA: int = 7101
const BORIS: int = 7102
const T0: int = 1900000000
const DAY: int = NetLapse.DAY_SEC
const REFUSED: String = "Раздатчик: сундук котика Аня заперт, пока его нет в мире, — из него не берёт."
const REFUSED_HERE: String = "Раздатчик: сундук котика Аня чужой — из него не берёт."
const LOCKED: String = "Это сундук котика Аня, а его сейчас нет в мире: положить можно, взять — нет."
const LOCKED_HERE: String = "Это сундук котика Аня: положить можно, взять — нет."


## Игрок «в мире»: хозяйка вошла — её сундук по-прежнему заперт для чужих (Ф1).
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false


var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _chron0: Array = []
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
	_chron0 = Chronicle.list.duplicate(true)
	Game.farm.clear()
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	# Аня вышла из мира в час T0; в мире — Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	await wait(0.3)
	_stamps()
	_hands()
	_dispenser()
	_fuel()
	_press()
	_cart()
	_console()
	_feeder()
	_farm()
	_warehouse()
	_record()
	await _window()
	_soon()
	_after()
	_cleanup()
	finish()


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row + dy)


## Постройка в клетке c: ставит герой с uid хозяина (как Player._place_selected), uid 0 — ставит
## мир: ни хозяина, ни отметки «кто поставил».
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
	Game.players.append(_anna)


func _anna_out() -> void:
	Game.players.erase(_anna)
	_anna.free()
	_anna = null


## Сколько строк ленты со словами part.
func _notes(part: String) -> int:
	var n: int = 0
	for row in UI.hud.notes:
		if String(row.get("text", "")).contains(part):
			n += 1
	return n


## Выброшенное раздатчиком убираем сразу: проверяем сундук, а не полёт предмета.
func _sweep_item(d: Dispenser) -> void:
	if is_instance_valid(d._last):
		d._last.queue_free()
	d._last = null
	d._wait_id = IDs.I.NONE


# ------------------------------------------------------------------ КТО ПОСТАВИЛ

func _stamps() -> void:
	var his: Dispenser = _place("Dispenser", _c(30), BORIS) as Dispenser
	var old: Dispenser = _place("Dispenser", _c(31), 0) as Dispenser
	var cart: WorkCart = _place("Cart", _c(32), ANNA) as WorkCart
	var chest: Chest = _place("Chest", _c(33), ANNA) as Chest
	ok("постройка помнит, кто её поставил: раздатчик Бориса — его, тележка и сундук Ани — её, постройка мира — ничья",
			his.placed_by == BORIS and NetLapse.keeper_of(his) == BORIS and old.placed_by == 0 and NetLapse.keeper_of(old) == 0
			and cart.owner_uid == ANNA and cart.placed_by == ANNA and NetLapse.keeper_of(cart) == ANNA
			and chest.owner_uid == ANNA and NetLapse.keeper_of(chest) == ANNA,
			"раздатчик %d, старый %d, тележка %d" % [his.placed_by, old.placed_by, NetLapse.keeper_of(cart)])
	var copy: Dispenser = Dispenser.new()
	copy.load_state(his.save_state())
	var blank: Dispenser = Dispenser.new()
	blank.load_state(old.save_state())
	ok("отметка пишется в сохранение; у постройки без отметки ключа нет — старый файл читается как раньше",
			copy.placed_by == BORIS and blank.placed_by == 0 and int(his.save_state().get("by", 0)) == BORIS
			and not old.save_state().has("by"))
	copy.free()
	blank.free()
	# uid игрока — ключ к его герою на сервере: клиентам отметка не идёт ни при входе, ни с
	# новой постройкой.
	var in_file: int = 0
	var in_join: int = 0
	for rec in Save.gather()["machines"]:
		if rec is Dictionary and rec.has("by"):
			in_file += 1
	for rec in Save.gather_join()["machines"]:
		if rec is Dictionary and (rec.has("by") or int(rec.get("owner_uid", -1)) == ANNA):
			in_join += 1
	ok("в файл мира отметка идёт, клиентам — нет: ни в снимке входа, ни в записи новой постройки", in_file == 3 and in_join == 0
			and not MachineBase.for_client(his.save_state()).has("by")
			and int(MachineBase.for_client(chest.save_state()).get("owner_uid", -1)) == Chest.owner_tag(ANNA),
			"в файле %d, в снимке входа %d" % [in_file, in_join])
	# Хозяйство стало общим: место ничьё, но чьим оно было, постройка помнит — к запертому
	# сундуку другого ушедшего оно не свой.
	cart.owner_uid = -1
	ok("место, ставшее ничьим, помнит, кто его ставил", NetLapse.owner_of(cart) < 0 and NetLapse.keeper_of(cart) == ANNA)
	_drop([_c(30), _c(31), _c(32), _c(33)])


# ------------------------------------------------------------------ ЛАПЫ

## Команда клиента «положить с обменом» (InvOps, MOVE_SWAP) в запертый сундук: положить к такой же стопке
## можно, а обмен вынес бы чужое — и другую вещь, и семечко с другой памятью.
func _hands() -> void:
	var tree: int = Dna.with_coat(Dna.from_patch(Atelier.guide_cells(0)), 0)
	var chest: Chest = _place("Chest", _c(40), ANNA) as Chest
	chest.slots[0] = ItemStack.new(IDs.I.SEED_APPLE, 3, tree)
	chest.slots[1] = ItemStack.new(IDs.I.COAL, 3)
	var at: Vector2 = player.global_position
	player.global_position = chest.global_position
	var bag: Array = player.inv.slots
	var kept: ItemStack = bag[0]
	var ops: InvOps = InvOps.new()
	var put: Callable = func(stack: ItemStack, cell: int) -> bool:
		bag[0] = stack
		return bool(ops._exec_move(player, NetCodec.InvOp.MOVE, {"from": NetCodec.Box.INV, "fslot": 0,
				"to": NetCodec.Box.CHEST, "tslot": cell, "id": stack.id, "n": stack.count,
				"flags": NetCodec.MOVE_SWAP, "cell": InvOps.cell_of(chest)})["ok"])
	var plain: bool = put.call(ItemStack.new(IDs.I.SEED_APPLE, 2), 0)
	var other: bool = put.call(ItemStack.new(IDs.I.SEED_APPLE, 2), 1)
	ok("обменом из запертого сундука не взять ни другую вещь, ни семечко с другой памятью", not plain and not other
			and chest.slots[0].count == 3 and chest.slots[0].dna == tree and chest.slots[1].id == IDs.I.COAL,
			"%s; %s" % [chest.slots[0], chest.slots[1]])
	ok("к такому же семечку положить можно", put.call(ItemStack.new(IDs.I.SEED_APPLE, 2, tree), 0)
			and chest.slots[0].count == 5 and bag[0].is_empty(), str(chest.slots[0]))
	ops.free()
	bag[0] = kept
	player.global_position = at
	_drop([_c(40)])


# ------------------------------------------------------------------ РАЗДАТЧИК

func _dispenser() -> void:
	var chest: Chest = _place("Chest", _c(40), ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 5)
	var his: Dispenser = _place("Dispenser", _c(41), BORIS, 0) as Dispenser
	var hers: Dispenser = _place("Dispenser", _c(39), ANNA, 2) as Dispenser
	var old: Dispenser = _place("Dispenser", _c(40, -1), 0, 3) as Dispenser
	ok("Борис в мире, Ани нет: её сундук заперт для него и для его раздатчика, а для её раздатчика и для старого — нет",
			NetLapse.hero_of(BORIS) == player and not NetLapse.online(ANNA) and NetLapse.locked(chest, player)
			and NetLapse.locked_for(chest, his) and not NetLapse.locked_for(chest, hers) and not NetLapse.locked_for(chest, old)
			and not chest.gives_to(his) and chest.gives_to(hers) and chest.gives_to(old))
	var told0: int = _notes(REFUSED)
	NetLapse._told.clear()
	var got: int = his.dispense()
	ok("раздатчик Бориса у запертого сундука Ани ничего не выдал: уголь на месте", got == IDs.I.NONE
			and chest_count(chest, IDs.I.COAL) == 5 and his.given == 0, "выдал %d, угля %d" % [got, chest_count(chest, IDs.I.COAL)])
	ok("подсказка раздатчика говорит почему", his.logic_hint() == "Сундук рядом заперт: он чужой" and his._locked
			and his._empty, his.logic_hint())
	var twin: Dispenser = Dispenser.new()
	twin.apply_net_state(his.net_state())
	ok("запись сети раздатчика несёт «сундук заперт» — у клиента та же подсказка", twin._locked and twin._empty
			and twin.logic_hint() == his.logic_hint() and (int(his.net_state()[2]) & Dispenser.NF_LOCKED) != 0)
	twin.free()
	ok("тому, кто поставил раздатчик, — строка в ленту", _notes(REFUSED) == told0 + 1 and NetLapse._told.size() == 1,
			"строк %d" % (_notes(REFUSED) - told0))
	his.dispense()
	ok("второй раз о том же сундуке не говорим", _notes(REFUSED) == told0 + 1 and NetLapse._told.size() == 1,
			"строк %d" % (_notes(REFUSED) - told0))
	# Раздатчик самой Ани и постройка без отметки работают, как раньше.
	got = hers.dispense()
	_sweep_item(hers)
	ok("раздатчик самой Ани выдаёт из её сундука и без неё", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 4
			and not hers._locked, "выдал %d" % got)
	got = old.dispense()
	_sweep_item(old)
	ok("раздатчик без отметки (поставлен до неё) работает, как раньше", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 3,
			"выдал %d" % got)
	# Хозяйка в мире — сундук всё равно заперт для постройки Бориса (Ф1); её раздатчик работает.
	_anna_in()
	NetLapse._told.clear()
	var here0: int = _notes(REFUSED_HERE)
	got = his.dispense()
	_sweep_item(his)
	ok("Аня в мире — раздатчик Бориса из её сундука всё равно не берёт, подсказка о замке на месте", got == IDs.I.NONE
			and chest_count(chest, IDs.I.COAL) == 3 and his._locked and NetLapse.locked_for(chest, his)
			and his.logic_hint() == "Сундук рядом заперт: он чужой", "выдал %d" % got)
	ok("тому, кто поставил раздатчик, — строка без «пока его нет в мире»: сундук просто чужой",
			_notes(REFUSED_HERE) == here0 + 1, "строк %d" % (_notes(REFUSED_HERE) - here0))
	got = hers.dispense()
	_sweep_item(hers)
	ok("Аня в мире — её раздатчик выдаёт из её сундука, как и без неё", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 2
			and not hers._locked, "выдал %d" % got)
	_anna_out()
	# Ничей сундук рядом: из него раздатчик Бориса берёт, из запертого — по-прежнему нет.
	var free: Chest = _place("Chest", _c(41, -1), 0) as Chest
	free.receive_item(IDs.I.STONE, 2)
	got = his.dispense()
	_sweep_item(his)
	ok("рядом запертый и ничей сундуки: раздатчик берёт из ничьего", got == IDs.I.STONE and chest_count(chest, IDs.I.COAL) == 2
			and not his._locked, "выдал %d" % got)
	_drop([_c(41, -1)])
	# Своя игра по сети и одиночная: сроков и замков нет.
	NetLapse.forced = false
	got = his.dispense()
	_sweep_item(his)
	NetLapse.forced = true
	ok("своя игра по сети — замка от построек нет", got == IDs.I.COAL and chest_count(chest, IDs.I.COAL) == 1, "выдал %d" % got)
	_drop([_c(39), _c(40, -1)])


# ------------------------------------------------------------------ ГОРЕЛКА И ОГОНЁК

func _fuel() -> void:
	var chest: Chest = _place("Chest", _c(44), ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 6)
	var his: Burner = _place("Burner", _c(45), BORIS) as Burner
	var hers: Burner = _place("Burner", _c(43), ANNA) as Burner
	his._pull_from_chests()
	var kept: bool = chest_count(chest, IDs.I.COAL) == 6 and his.fuel_units() == 0 and not his.burning()
	hers._pull_from_chests()
	ok("горелка Бориса не берёт топливо из запертого сундука Ани, её собственная — берёт", kept
			and chest_count(chest, IDs.I.COAL) == 5, "угля %d" % chest_count(chest, IDs.I.COAL))
	var ember: Ember = _place("Ember", _c(44, -1), BORIS) as Ember
	ember._pull_from_chests()
	var dark: bool = ember.coal == 0 and chest_count(chest, IDs.I.COAL) == 5
	ember.placed_by = ANNA
	ember._pull_from_chests()
	ok("огонёк Бориса угля не получает, огонёк Ани — получает", dark and ember.coal == 1 and chest_count(chest, IDs.I.COAL) == 4,
			"угля в огоньке %d, в сундуке %d" % [ember.coal, chest_count(chest, IDs.I.COAL)])
	_drop([_c(43), _c(44), _c(45), _c(44, -1)])


# ------------------------------------------------------------------ ПРЕСС

func _press() -> void:
	var press: Press = _place("Press", _c(48), BORIS) as Press
	var chest: Chest = _place("Chest", press.in_cell(), ANNA) as Chest
	chest.receive_item(IDs.I.SPORE_FIBER, Balance.PRESS_FIBER_IN)
	press._pull()
	var kept: bool = press.batch == 0 and chest_count(chest, IDs.I.SPORE_FIBER) == Balance.PRESS_FIBER_IN
	press.placed_by = ANNA
	press._pull()
	ok("пресс Бориса не берёт волокно из запертого сундука Ани, её пресс — берёт", kept and press.batch == Balance.PRESS_FIBER_IN
			and chest_count(chest, IDs.I.SPORE_FIBER) == 0, "партия %d" % press.batch)
	_drop([_c(48), chest.cell])


# ------------------------------------------------------------------ ТЕЛЕЖКА

func _cart() -> void:
	# Сундук Ани — тележка — сундук Бориса — сундук Ани: тележка смотрит вправо.
	var from: Chest = _place("Chest", _c(52), ANNA) as Chest
	from.receive_item(IDs.I.COAL, 5)
	var cart: WorkCart = _place("Cart", _c(53), BORIS, 0) as WorkCart
	var his: Chest = _place("Chest", _c(54), BORIS) as Chest
	var hers: Chest = _place("Chest", _c(55), ANNA) as Chest
	ok("тележка Бориса у запертого сундука Ани стоит: причина — «сундук заперт»", cart.work_why() == Workplace.Why.LOCKED,
			"причина %d" % cart.work_why())
	cart.worker = 1
	cart.state = Workplace.St.IDLE
	cart.why = Workplace.Why.LOCKED
	ok("работник говорит почему: подпись над ним, подсказка и строка по E", cart.why_short() == "сундук заперт"
			and cart.short_line().ends_with("ждёт: сундук заперт")
			and cart.status_line().contains("Сундук за тележкой чужой: взять из него нельзя. Поставь за ней свой сундук."),
			"%s | %s" % [cart.short_line(), cart.status_line()])
	ok("доска хозяйства зовёт к такой тележке: «?»", FarmBoard.work_mark(cart) == FarmBoard.Mark.ASK)
	var twin: WorkCart = WorkCart.new()
	twin.apply_net_state(cart.net_state())
	ok("запись сети рабочего места несёт причину «сундук заперт» — девятую, под неё четвёртый бит",
			twin.why == Workplace.Why.LOCKED and twin.why_short() == "сундук заперт" and int(Workplace.Why.LOCKED) == 8,
			"причина у клиента %d" % twin.why)
	twin.free()
	cart.worker = 0
	cart.state = Workplace.St.EMPTY
	cart.why = Workplace.Why.NONE
	ok("из запертого сундука тележка Бориса ничего не взяла", chest_count(from, IDs.I.COAL) == 5)
	# Тележка самой Ани: возит, но только в её сундук — сундук Бориса на пути проезжает.
	player.net_uid = ANNA
	cart.stamp(player)
	cart.placed_by = ANNA
	player.net_uid = BORIS
	var plan: Dictionary = cart._plan()
	ok("тележка Ани возит из её сундука и без неё — в её же сундук, а сундук Бориса на пути проезжает",
			int(plan["why"]) == Workplace.Why.NONE and int(plan.get("k", 0)) == 2 and int(plan.get("id", 0)) == IDs.I.COAL
			and NetLapse.locked_for(from, his) and not NetLapse.locked_for(from, hers), str(plan))
	_drop([_c(55)])
	ok("впереди только сундук Бориса — везти некуда", cart.work_why() == Workplace.Why.NO_TARGET, "причина %d" % cart.work_why())
	_anna_in()
	plan = cart._plan()
	ok("Аня в мире — тележка возит и в сундук Бориса, как раньше", int(plan["why"]) == Workplace.Why.NONE
			and int(plan.get("k", 0)) == 1, str(plan))
	_anna_out()
	_drop([_c(52), _c(53), _c(54)])


# ------------------------------------------------------------------ ЗАВОДНОЙ КОТИК

func _console() -> void:
	var chest: Chest = _place("Chest", _c(58), ANNA) as Chest
	chest.receive_item(IDs.I.APPLE, 3)
	var console: ClockworkConsole = _place("Clockwork", _c(60), BORIS) as ClockworkConsole
	# Котик стоит между пультом и сундуком и смотрит на сундук.
	console.at_home = false
	console.cat = Vector2i(-1, 0)
	console.face = -1
	var why: int = console._take()
	ok("заводной котик Бориса из запертого сундука Ани не берёт: для него сундук пуст", why == ClockworkConsole.Why.EMPTY
			and console.hold_n == 0 and chest_count(chest, IDs.I.APPLE) == 3, "причина %d, в лапах %d" % [why, console.hold_n])
	console.placed_by = ANNA
	why = console._take()
	ok("заводной котик Ани берёт из её сундука и без неё", why == ClockworkConsole.Why.NONE and console.hold_n == 3
			and console.hold_from == chest.cell and chest_count(chest, IDs.I.APPLE) == 0, "причина %d, в лапах %d" % [why, console.hold_n])
	# Теперь он стоит у пульта и смотрит вправо: там сундук Бориса.
	console.cat = Vector2i.ZERO
	console.face = 1
	var his: Chest = _place("Chest", _c(61), BORIS) as Chest
	why = console._put()
	ok("груз из сундука Ани её котик в сундук Бориса не кладёт: «некуда положить», груз в лапах",
			why == ClockworkConsole.Why.NOWHERE and console.hold_n == 3 and his.is_empty(), "причина %d, в лапах %d" % [why, console.hold_n])
	his.owner_uid = ANNA
	why = console._put()
	ok("а в сундук самой Ани — кладёт", why == ClockworkConsole.Why.NONE and console.hold_n == 0
			and chest_count(his, IDs.I.APPLE) == 3, "причина %d" % why)
	_drop([_c(58), _c(60), _c(61)])


# ------------------------------------------------------------------ КОРМУШКА

func _feeder() -> void:
	var chest: Chest = _place("Chest", _c(64), ANNA) as Chest
	chest.receive_item(IDs.I.APPLE, 4)
	var feeder: WormFeeder = _place("WormFeeder", _c(66), BORIS) as WormFeeder
	feeder.fed_from(chest.cell)
	var shut: bool = feeder.supply_chest() == null and feeder.stock_ahead() == 0 and feeder.paper_refill() == 0
	feeder.placed_by = ANNA
	ok("кормушку Бориса запертый сундук Ани не кормит, её собственную — кормит", shut and feeder.supply_chest() == chest
			and feeder.stock_ahead() == 4 and feeder.paper_refill() == 4 and chest_count(chest, IDs.I.APPLE) == 0,
			"в кормушке %d" % feeder.stock.size())
	feeder.stock.clear()
	_drop([_c(64), _c(66)])


# ------------------------------------------------------------------ ПРИЛАВОК, ВЕРСТАК, ПОЧТА

func _farm() -> void:
	var chest: Chest = _place("Chest", _c(70), ANNA) as Chest
	chest.receive_item(IDs.I.APPLE, 5)
	var stall: Stall = _place("Stall", _c(72), BORIS) as Stall
	stall.set_process(false)
	var bench: WorkBench = _place("Bench", _c(69), BORIS) as WorkBench
	bench.set_process(false)
	var pad: MailPad = _place("Mail", _c(73), BORIS) as MailPad
	pad.set_process(false)
	ok("прилавок Бориса товар из запертого сундука Ани не продаёт", stall.stock().is_empty()
			and stall.goods(IDs.I.APPLE) == 0 and not stall._stores().has(chest) and Workplace.chests_near(stall.cell).has(chest))
	ok("верстак Бориса припасы из него не берёт", not bench.stores().has(chest) and bench._count_near(IDs.I.APPLE) == 0)
	ok("почтовая ракета Бориса заказанное из него не увозит", not pad.stores().has(chest))
	# Те же постройки — самой Ани.
	for m in [stall, bench, pad]:
		m.set("owner_uid", ANNA)
	ok("прилавок, верстак и почта самой Ани работают с её сундуком и без неё", int(stall.stock().get(IDs.I.APPLE, 0)) == 5
			and stall.goods(IDs.I.APPLE) == 5 and stall._stores().has(chest) and bench.stores().has(chest) and bench._count_near(IDs.I.APPLE) == 5
			and pad.stores().has(chest))
	for m in [stall, bench, pad]:
		m.set("owner_uid", BORIS)
	_anna_in()
	ok("Аня в мире — её сундук всё равно закрыт для прилавка, верстака и почты Бориса (Ф1)", stall.stock().is_empty()
			and not stall._stores().has(chest) and not bench.stores().has(chest) and not pad.stores().has(chest))
	_anna_out()
	_drop([_c(69), _c(70), _c(72), _c(73)])
	Game.farm.clear()


# ------------------------------------------------------------------ СКЛАД КОТОЛЁТА

func _warehouse() -> void:
	var board0: Vector2i = Game.voyage.board_cell
	_place("Storage", _c(76), BORIS)
	var hers: Chest = _place("Chest", _c(77), ANNA) as Chest
	var free: Chest = _place("Chest", _c(78), 0) as Chest
	Game.voyage.board_cell = _c(76)
	var away: Array = Game.voyage.store_chests()
	_anna_in()
	var here: Array = Game.voyage.store_chests()
	_anna_out()
	ok("запертый сундук в склад котолёта не идёт: груз из него в трюм не уйдёт; хозяйка в мире — он снова на складе",
			not away.has(hers) and away.has(free) and here.has(hers) and here.has(free), "без неё %d, при ней %d" % [away.size(), here.size()])
	Game.voyage.board_cell = board0
	_drop([_c(76), _c(77), _c(78)])


# ------------------------------------------------------------------ ЗАПИСЬ СЕТИ СУНДУКА

func _record() -> void:
	var full: Chest = World.machines.get(_c(40)) as Chest          # уголь остался
	var empty: Chest = _place("Chest", _c(42, -1), ANNA) as Chest
	var mine: Chest = _place("Chest", _c(43, -1), BORIS) as Chest
	var twin: Chest = Chest.new()
	twin.apply_net_state(full.net_state())
	var seen_full: Array = [twin.net_locked, twin.net_fill, twin.net_days, twin.net_guard]
	twin.apply_net_state(empty.net_state())
	var seen_empty: Array = [twin.net_locked, twin.net_fill, twin.net_days, twin.net_guard]
	twin.apply_net_state(mine.net_state())
	var seen_mine: Array = [twin.net_locked, twin.net_fill, twin.net_days, twin.net_guard]
	ok("запись сети сундука несёт замок: Ани нет — её сундуки заперты; оба сундука игроков — хозяйские (Ф1); «пуст ли сундук» читается, как раньше",
			seen_full == [true, Chest.FILL_SOME, 0, true] and seen_empty == [true, Chest.FILL_EMPTY, 0, true]
			and seen_mine == [false, Chest.FILL_EMPTY, 0, true], "%s %s %s" % [str(seen_full), str(seen_empty), str(seen_mine)])
	var free: Chest = _place("Chest", _c(44, -1), 0) as Chest
	twin.apply_net_state(free.net_state())
	ok("«хозяйский» — бит в байте флагов базы: поворот на месте, у ничьего сундука бита нет",
			((int(full.net_state()[1]) & Chest.NF_GUARD) != 0) and (((int(full.net_state()[1]) >> MachineBase.NF_DIR_SHIFT) & 3) == full.dir)
			and not twin.net_guard and ((int(free.net_state()[1]) & Chest.NF_GUARD) == 0), str(full.net_state()))
	_drop([_c(44, -1)])
	ok("длина записи прежняя; сборка без этих битов видит запертый пустой сундук непустым — забрать его всё равно нельзя",
			full.net_state().size() == mine.net_state().size() and clampi(int(empty.net_state()[2]), 0, Chest.FILL_SOME) == Chest.FILL_SOME
			and int(mine.net_state()[2]) == Chest.FILL_EMPTY)
	ok("кнопки «Забрать» у запертого пустого сундука нет, у своего — есть", not UI.hud._can_show_pickup(empty)
			and empty.pickup_denied() == "Это сундук котика Аня, а его сейчас нет в мире: забрать его нельзя."
			and UI.hud._can_show_pickup(mine) and mine.pickup_denied() == "", empty.pickup_denied())
	_anna_in()
	twin.apply_net_state(full.net_state())
	ok("хозяйка вошла — «её нет в мире» запись больше не несёт, но сундук по-прежнему хозяйский: чужим заперт",
			not twin.net_locked and twin.net_guard and twin.net_fill == Chest.FILL_SOME and twin.net_days == 0
			and NetLapse.locked(full, player) and not UI.hud._can_show_pickup(empty)
			and empty.pickup_denied() == "Это сундук котика Аня: забрать его нельзя.", empty.pickup_denied())
	_anna_out()
	twin.free()
	_drop([_c(42, -1), _c(43, -1)])


# ------------------------------------------------------------------ ОКНО СУНДУКА И ПЛАШКА

func _window() -> void:
	var chest: Chest = _place("Chest", _c(4), ANNA) as Chest
	chest.receive_item(IDs.I.COAL, 5)
	var coal0: int = player.inv.count_of(IDs.I.COAL)
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE))
	player.inv.add(IDs.I.STONE, 3)
	player.global_position = World.cell_to_world(_c(3))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(chest.global_position)
	await wait(0.3)
	ok("плашка у запертого сундука говорит о замке раньше, чем его открыли", String(UI.hud.hint_text) == chest.locked_hint()
			and chest.locked_hint() == "Заперт: хозяина нет в мире · [E] — открыть", "«%s»" % UI.hud.hint_text)
	UI.panel.open_chest(player, chest)
	await wait(0.1)
	ok("окно сундука: заголовок говорит о замке, отказ — теми же словами, что у хоста", UI.panel._chest_locked()
			and UI.panel._chest_caption() == "СУНДУК · заперт: хозяина нет в мире" and UI.panel._locked_line() == LOCKED,
			"«%s» | «%s»" % [UI.panel._chest_caption(), UI.panel._locked_line()])
	var taken: int = UI.panel.take_all()
	ok("«Забрать всё» у запертого сундука не забирает и говорит почему", taken == 0 and chest_count(chest, IDs.I.COAL) == 5
			and UI.panel.last_feedback == LOCKED, "забрано %d, «%s»" % [taken, UI.panel.last_feedback])
	UI.panel.last_feedback = ""
	UI.panel._click_chest(0, false)
	var no_hand: bool = UI.panel.held.is_empty() and UI.panel.last_feedback == LOCKED
	UI.panel.last_feedback = ""
	var quick: int = UI.panel.quick_move_chest(0)
	var no_quick: bool = quick == 0 and UI.panel.last_feedback == LOCKED
	UI.panel.last_feedback = ""
	var thrown: int = UI.panel.drop_slot("chest", 0, 1)
	ok("взять стопку в лапу, переложить её и бросить из сундука нельзя — уголь на месте", no_hand and no_quick and thrown == 0
			and UI.panel.last_feedback == LOCKED and chest_count(chest, IDs.I.COAL) == 5 and player.inv.count_of(IDs.I.COAL) == coal0,
			"в лапе пусто %s, переложено %d, брошено %d" % [no_hand, quick, thrown])
	# Положить можно: камень из рюкзака — в пустую ячейку; обменять на лежащий уголь — нельзя.
	var stone: int = slot_of(IDs.I.STONE)
	UI.panel._click_inv(stone, false)
	var holding: bool = not UI.panel.held.is_empty() and UI.panel.held.id == IDs.I.STONE
	UI.panel.last_feedback = ""
	UI.panel._click_chest(0, false)
	var no_swap: bool = UI.panel.held.id == IDs.I.STONE and UI.panel.held.count == 3 and UI.panel.last_feedback == LOCKED
	UI.panel._click_chest(5, false)
	ok("положить в запертый сундук можно, обменять стопку на лежащую в нём — нельзя", holding and no_swap
			and UI.panel.held.is_empty() and chest_count(chest, IDs.I.STONE) == 3 and chest_count(chest, IDs.I.COAL) == 5,
			"камня в сундуке %d" % chest_count(chest, IDs.I.STONE))
	UI.panel.close()
	await wait(0.1)
	# Хозяйка в мире — окно Бориса всё равно заперто (Ф1), только без «хозяина нет в мире». (Без
	# ожиданий: «гостья» — не герой, кадр с ней в списке игроков рисовать нечем.)
	_anna_in()
	UI.panel.open_chest(player, chest)
	var here_caption: String = UI.panel._chest_caption()
	var here_line: String = UI.panel._locked_line()
	var here_hint: String = chest.locked_hint()
	UI.panel.last_feedback = ""
	var here_take: int = UI.panel.take_all()
	var here_said: String = UI.panel.last_feedback
	UI.panel.close()
	_anna_out()
	ok("хозяйка в мире — окно Бориса заперто: «чужой сундук», «Забрать всё» не забирает", here_caption == "СУНДУК · заперт: чужой сундук"
			and here_line == LOCKED_HERE and here_take == 0 and here_said == LOCKED_HERE and chest_count(chest, IDs.I.COAL) == 5
			and here_hint == "Заперт: чужой сундук · [E] — открыть",
			"«%s» | «%s» | «%s», забрано %d" % [here_caption, here_line, here_hint, here_take])
	# Сама хозяйка у своего сундука — окно как окно.
	player.net_uid = ANNA
	UI.panel.open_chest(player, chest)
	var open_caption: String = UI.panel._chest_caption()
	var open_take: int = UI.panel.take_all()
	UI.panel.close()
	player.net_uid = BORIS
	ok("хозяйка у своего сундука — замка в окне нет, «Забрать всё» забирает", not open_caption.contains("заперт") and open_take == 8
			and chest.is_empty(), "«%s», забрано %d" % [open_caption, open_take])
	player.inv.remove_id(IDs.I.COAL, 5)
	player.inv.remove_id(IDs.I.STONE, 3)
	_drop([_c(4)])
	aim(player.global_position + Vector2(0.0, -60.0))


# ------------------------------------------------------------------ СРОК НА ЗАМКЕ

func _soon() -> void:
	var chest: Chest = World.machines.get(_c(40)) as Chest
	var lines: Array = []
	var left: Array = []
	for day in [90, 91, 97, 99]:
		Away.now_override = T0 + int(day) * DAY
		left.append(NetLapse.days_left(chest))
		lines.append(chest.locked_line())
	ok("до общего хозяйства десять дней и больше — срока в строке нет; девять, три, один — есть, слово по числу",
			left == [0, 9, 3, 1] and lines[0] == LOCKED and lines[1] == LOCKED + " Через 9 дней он станет общим."
			and lines[2] == LOCKED + " Через 3 дня он станет общим." and lines[3] == LOCKED + " Через 1 день он станет общим.",
			"%s | %s" % [str(left), str(lines)])
	Away.now_override = T0 + 97 * DAY
	ok("о сроке говорят и отказ забрать сундук, и плашка", Tr.shown(chest.pickup_denied_for(player))
			== "Это сундук котика Аня, а его сейчас нет в мире: забрать его нельзя. Через 3 дня он станет общим."
			and chest.locked_hint() == "Заперт, через 3 дня станет общим · [E] — открыть", "%s | %s" % [
			Tr.shown(chest.pickup_denied_for(player)), chest.locked_hint()])
	# Самый длинный срок входит в плашку ПК целиком; на телефоне от плашки остаётся состояние.
	Away.now_override = T0 + 91 * DAY
	var longest: String = chest.locked_hint()
	Away.now_override = T0 + 97 * DAY
	ok("плашка с самым длинным сроком влезает на ПК целиком, на телефоне остаётся сам замок и срок",
			UI.hud._fit_text(longest, UI.FONT["body"], 584.0) == longest
			and UI.hud._touch_hint(longest) == "Заперт, через 9 дней станет общим"
			and UI.hud._touch_hint("Заперт: хозяина нет в мире · [E] — открыть") == "Заперт: хозяина нет в мире", longest)
	var twin: Chest = Chest.new()
	twin.apply_net_state(chest.net_state())
	ok("срок уходит клиенту в записи сети сундука", twin.net_locked and twin.net_days == 3 and twin.net_fill == Chest.FILL_SOME,
			"дней у клиента %d" % twin.net_days)
	twin.free()
	Away.now_override = T0 + 99 * DAY + DAY / 2
	var half: int = NetLapse.days_left(chest)
	Away.now_override = T0 + 100 * DAY
	ok("последний неполный день — «через 1 день»; срок вышел, а проверки ещё не было — срока в строке нет, замок на месте",
			half == 1 and NetLapse.days_left(chest) == 0 and NetLapse.locked(chest, player) and chest.locked_line() == LOCKED)
	# Срок сервера — «никогда»: говорить не о чем.
	Away.now_override = T0 + 97 * DAY
	NetLapse.days = 0
	var never: int = NetLapse.days_left(chest)
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	_anna_in()
	var with_owner: int = NetLapse.days_left(chest)
	_anna_out()
	ok("срок сервера «никогда» и хозяйка в мире — срока нет", never == 0 and with_owner == 0 and NetLapse.days_left(chest) == 3
			and NetLapse.soon_text(0) == "" and NetLapse.soon_short(0) == "")


# ------------------------------------------------------------------ СРОК ВЫШЕЛ

func _after() -> void:
	var chest: Chest = World.machines.get(_c(40)) as Chest
	var his: Dispenser = World.machines.get(_c(41)) as Dispenser
	Away.now_override = T0 + 101 * DAY
	var freed: int = NetLapse.sweep()
	var got: int = his.dispense()
	_sweep_item(his)
	ok("срок вышел — сундук общий: замка нет ни для Бориса, ни для его раздатчика", freed == 1 and chest.owner_uid < 0
			and not NetLapse.locked(chest, player) and not NetLapse.locked_for(chest, his) and got == IDs.I.COAL
			and not chest.locked_to(player), "освободилось %d, выдал %d" % [freed, got])


func _cleanup() -> void:
	_drop(_cells.duplicate())
	if _anna != null:
		_anna_out()
	player.net_uid = _uid0
	player.nick = _nick0
	Net.parked = _parked0
	NetLapse.forced = false
	NetLapse.days = Balance.FARM_LAPSE_DAYS
	NetLapse.reset()
	Away.now_override = -1
	Game.farm.clear()
	Game.workers_waiting.clear()
	Chronicle.list = _chron0
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()
