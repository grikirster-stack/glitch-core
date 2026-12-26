extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_symbol_lock: замок со значками на сундуке по сети (решение владельца 25.12.2026, #984; ADR-018 § 3.5) —
## выделенный сервер и два игрока. Правила и окно на всех экранах — в одиночном symbol_lock.
##
##  * Аня в окне своего сундука ставит три значка — замок у хоста, у неё её значки, у Бориса сундук заперт;
##  * разгадки в том, что пришло Борису, нет: ни номера, ни uid;
##  * Борис открывает сундук и пробует: не подошло; подошло — сундук ему открыт, уголь берётся, замка на
##    экране нет; Ане — строка с его ником и имя в окне;
##  * Борис вышел и вошёл снова — сундук ему по-прежнему открыт;
##  * Аня сменила значки — Борису угадывать заново.

const WAIT: float = 12.0
const JOIN_WAIT: float = 100.0
const VISIT_FLAG: String = "--lock-visit="
const S1: int = 20


func client_args(i: int) -> PackedStringArray:
	var a: PackedStringArray = super(i)
	a.append("%s%d" % [VISIT_FLAG, int(_launches.get(i, 1)) - 1])
	return a


static func visit() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(VISIT_FLAG):
			return int(a.substr(VISIT_FLAG.length()))
	return 0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост и два клиента вошли", await wait_players(1 + clients, 60.0))
	ok("прокси обоих с вводом", await wait_proxies(clients, 20.0))
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var at: Vector2i = flat_cell()
	if p0 == null or p1 == null or at.x < 0:
		ok("прокси Ани и Бориса, ровная площадка", false)
		finish()
		return
	await barrier("in")
	NetLapse.reset()
	var anna: int = client_uid(0)
	var boris: int = client_uid(1)
	var c: Vector2i = at + Vector2i(2, 0)
	MachineBase.place_machine("Chest", c)
	var chest: Chest = World.machines.get(c) as Chest
	if chest == null:
		ok("сундук Ани поставлен", false)
		finish()
		return
	chest.owner_uid = anna
	chest.receive_item(IDs.I.COAL, 5)
	p0.invuln = 1.0e9
	p1.invuln = 1.0e9
	ok("Аня и Борис у её сундука", await teleport_proxy(p0, World.cell_to_world(at))
			and await teleport_proxy(p1, World.cell_to_world(at + Vector2i(3, 0))))
	ok("хост: без замка сундук открыт всем", NetLapse.active() and not NetLapse.locked(chest, p1))
	share_put("plan", {"chest": c})
	await barrier("built")
	await barrier("set", -1, 60.0)
	ok("хост: замок Ани висит, Борису сундук заперт", chest.lock == LockSigns.code_of([1, 2, 3]) and NetLapse.locked(chest, p1)
			and not NetLapse.locked(chest, p0), "замок %d" % chest.lock)
	await barrier("wrong", -1, 60.0)
	ok("хост: чужие значки не подошли — сундук заперт, уголь на месте", NetLapse.locked(chest, p1) and chest.solved.is_empty()
			and _coal(chest) == 5)
	await barrier("right", -1, 60.0)
	ok("хост: Борис угадал и взял уголь", chest.solved == [boris] and not NetLapse.locked(chest, p1) and _coal(chest) == 4,
			"угля %d" % _coal(chest))
	await barrier("told", -1, 60.0)
	ok("Борис вышел, Аня в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 30.0), "пиров %d" % Net.peers.size())
	relaunch(1)
	ok("Борис вошёл снова", await wait_players(1 + clients, JOIN_WAIT))
	ok("барьер «back»", await barrier("back", clients, JOIN_WAIT))
	await barrier("again", -1, 60.0)
	ok("хост: и после возвращения Борис взял уголь", _coal(chest) == 3, "угля %d" % _coal(chest))
	await barrier("changed", -1, 60.0)
	ok("хост: Аня сменила значки — Борису заперто", chest.lock == LockSigns.code_of([0, 2, 3]) and chest.solved.is_empty())
	await barrier("shut", -1, 60.0)
	NetLapse.reset()
	await barrier("done", clients)
	share_clear(["plan"])
	finish()


func _coal(ch: Chest) -> int:
	var n: int = 0
	for s in ch.slots:
		if s.id == IDs.I.COAL:
			n += s.count
	return n


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	if i == 1 and visit() > 0:
		await _boris_again()
		return
	await barrier("in")
	await barrier("built")
	await wait_until(func() -> bool: return share_get("plan") is Dictionary, WAIT)
	var chest: Chest = await _chest()
	if chest == null:
		ok("c%d: сундук Ани виден" % i, false)
		finish()
		return
	player.invuln = 1.0e9
	if i == 0:
		await _anna(chest)
	else:
		await _boris(chest)


func _chest() -> Chest:
	var plan = share_get("plan")
	if not (plan is Dictionary):
		return null
	await wait_until(func() -> bool: return World.machines.get(plan["chest"]) is Chest and (World.machines[plan["chest"]] as Chest).owner_uid >= 0, WAIT)
	return World.machines.get(plan["chest"]) as Chest


## Открыть сундук клавишей E, как игрок.
func _open(chest: Chest) -> bool:
	aim(chest.global_position)
	await wait(0.2)
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, WAIT)
	release(KEY_E)
	clear_input()
	return opened


## Набрать значки в ряду тапами.
func _dial(signs: Array) -> void:
	for k in LockSigns.PLACES:
		while int(UI.panel._signs[k]) != int(signs[k]):
			UI.panel._click(UI.panel._sign_rect(k).get_center(), false)


func _anna(chest: Chest) -> void:
	ok("c0: сундук открыт клавишей E", await _open(chest))
	ok("c0: у хозяйки кнопка «Значки», сундук открыт всем", await wait_until(func() -> bool:
		return UI.panel._lock_rect().has_area() and UI.panel._lock_code() == 0, WAIT)
			and UI.panel._chest_caption() == "СУНДУК · открыт всем: поставь значки", UI.panel._chest_caption())
	UI.panel._click(UI.panel._lock_rect().get_center(), false)
	_dial([1, 2, 3])
	UI.panel._click(UI.panel._sign_go_rect().get_center(), false)
	ok("c0: замок повешен, в окне её значки", await wait_until(func() -> bool:
		return UI.panel._lock_code() == LockSigns.code_of([1, 2, 3]), WAIT) and UI.panel.last_feedback == Chest.LOCK_ON
			and not UI.panel._signs_on(), "%d · %s" % [UI.panel._lock_code(), UI.panel.last_feedback])
	await barrier("set")
	await barrier("wrong", -1, 60.0)
	await barrier("right", -1, 60.0)
	ok("c0: строка — кто угадал", await wait_until(func() -> bool:
		return notes_with("Котик Борис угадал значки твоего сундука!") >= 1, WAIT), str(notes.slice(-3)))
	ok("c0: и в окне сундука его имя", await wait_until(func() -> bool:
		return NetLapse.lock_of(chest, player).get("who") == ["Борис"], WAIT), str(NetLapse.lock_of(chest, player)))
	await barrier("told")
	await barrier("back", -1, 200.0)
	await barrier("again", -1, 60.0)
	UI.panel._click(UI.panel._lock_rect().get_center(), false)
	ok("c0: в ряду прежние значки", UI.panel._signs == [1, 2, 3], str(UI.panel._signs))
	_dial([0, 2, 3])
	UI.panel._click(UI.panel._sign_go_rect().get_center(), false)
	ok("c0: значки сменила, угадавших больше нет", await wait_until(func() -> bool:
		return UI.panel._lock_code() == LockSigns.code_of([0, 2, 3]) and (NetLapse.lock_of(chest, player)["who"] as Array).is_empty(), WAIT))
	await barrier("changed")
	await barrier("shut", -1, 60.0)
	await barrier("done")
	finish()


func _boris(chest: Chest) -> void:
	await barrier("set", -1, 60.0)
	ok("c1: сундук заперт, плашка зовёт угадать", await wait_until(func() -> bool: return chest.sign_lock() and chest.locked_to(player), WAIT)
			and chest.locked_hint() == "Замок: угадай три значка · [E] — открыть", chest.locked_hint())
	ok("c1: сундук открыт клавишей E, в окне три значка", await _open(chest) and UI.panel._signs_on() and UI.panel._sign_go_label() == "Открыть")
	await wait(0.6)
	ok("c1: разгадки в данных сети нет", chest.lock <= 0 and chest.solved.is_empty() and NetLapse.net_lock.is_empty() and NetLapse.net_open.is_empty(),
			"%d %s" % [chest.lock, str(NetLapse.net_lock)])
	_dial([1, 2, 2])
	UI.panel._click(UI.panel._sign_go_rect().get_center(), false)
	ok("c1: не подошло — хост так и ответил", await wait_until(func() -> bool:
		return UI.panel.last_feedback == Chest.LOCK_WRONG, WAIT) and UI.panel._sign_go_label() == "Уже было" and chest.locked_to(player),
			UI.panel.last_feedback)
	await barrier("wrong")
	_dial([1, 2, 3])
	await wait(1.3)
	UI.panel._click(UI.panel._sign_go_rect().get_center(), false)
	ok("c1: подошло — сундук открыт, замка на экране нет", await wait_until(func() -> bool:
		return not chest.locked_to(player) and not UI.panel._signs_on(), WAIT) and UI.panel.last_feedback == Chest.LOCK_RIGHT,
			UI.panel.last_feedback)
	var coal: int = player.inv.count_of(IDs.I.COAL)
	var took: Array = await _take(chest)
	ok("c1: уголь берётся", bool(took[0]) and await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal + 1, WAIT), str(took[1]))
	await barrier("right")
	await barrier("told", -1, 60.0)
	finish()


## Борис вошёл снова: значки он уже угадал.
func _boris_again() -> void:
	await wait_until(func() -> bool: return Game.net_world != null and Game.net_world.is_joined, 60.0)
	var chest: Chest = await _chest()
	player.invuln = 1.0e9
	await barrier("back", -1, 60.0)
	ok("c1: после возвращения сундук ему открыт", chest != null and await wait_until(func() -> bool:
		return chest.sign_lock() and not chest.locked_to(player), WAIT))
	var coal: int = player.inv.count_of(IDs.I.COAL)
	var took: Array = await _take(chest) if chest != null else [false, "сундука нет"]
	ok("c1: и уголь берётся", bool(took[0]) and await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == coal + 1, WAIT), str(took[1]))
	await barrier("again")
	await barrier("changed", -1, 60.0)
	ok("c1: Аня сменила значки — снова заперто", await wait_until(func() -> bool: return chest.locked_to(player), WAIT))
	took = await _take(chest)
	ok("c1: и хост не отдаёт", not bool(took[0]) and String(took[1]) == "На сундуке котика Аня замок: угадай три значка — и он откроется.", str(took[1]))
	await barrier("shut")
	await barrier("done")
	finish()


## Взять один уголь из сундука командой клиента: [получилось, текст].
func _take(chest: Chest) -> Array:
	var slot: int = -1
	for k in chest.slots.size():
		if chest.slots[k].id == IDs.I.COAL and not chest.slots[k].is_empty():
			slot = k
			break
	var done: Array = [false, false, ""]
	InvOps.send(NetCodec.InvOp.MOVE, {"from": NetCodec.Box.CHEST, "fslot": maxi(slot, 0), "to": NetCodec.Box.INV, "tslot": S1,
			"id": IDs.I.COAL, "n": 1, "flags": 0, "cell": InvOps.cell_of(chest)}, func(okk: bool, text: String) -> void:
		done[0] = true
		done[1] = okk
		done[2] = text)
	await wait_until(func() -> bool: return bool(done[0]), WAIT)
	return [bool(done[1]), String(done[2])]
