extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_farm_guard (Ф5, #984; docs/adr/0018-farmilka-calls.md, § 3.5): чужую постройку на
## выделенном сервере не снять — по сети, с настоящими клиентами. Аня и Борис оба в мире.
##
##  * Борис жмёт [X] у зеркала Ани: зеркало на месте, у Бориса в ленте — отказ с её ником (клиент
##    не знает, кто поставил постройку, — решает и говорит хост);
##  * Борис держит E у её зеркала: у него копится удержание, как у своего, а по его концу хост
##    отвечает тем же отказом; зеркало на месте;
##  * пустой сундук Ани при ней тоже не унести — это замок сундука (Ф1);
##  * своё зеркало Борис снимает, как раньше, и ставит его вплотную к зеркалу Ани: строить рядом
##    можно, сервер помнит, что новое зеркало его;
##  * Аня снимает своё зеркало и свой сундук.
## Без хозяйки, срок и общее хозяйство — в одиночном сценарии farm_guard.

const WAIT: float = 12.0
const JOIN_WAIT: float = 100.0
const GUARD: String = "Это постройка котика Аня: забрать её может только он."


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, JOIN_WAIT))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 20.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	var at: Vector2i = flat_cell()
	if p0 == null or p1 == null or at.x < 0:
		ok("прокси Ани и Бориса, ровная площадка", false)
		finish()
		return
	NetLapse.reset()
	var anna: int = client_uid(0)
	var boris: int = client_uid(1)
	var near_c: Vector2i = at + Vector2i(1, 0)
	var hers_c: Vector2i = at + Vector2i(2, 0)
	var his_c: Vector2i = at + Vector2i(4, 0)
	var chest_c: Vector2i = at + Vector2i(5, 0)
	MachineBase.place_machine("Mirror", hers_c)
	MachineBase.place_machine("Mirror", his_c)
	MachineBase.place_machine("Chest", chest_c)
	var hers: MachineBase = World.machines.get(hers_c) as MachineBase
	var his: MachineBase = World.machines.get(his_c) as MachineBase
	var chest: Chest = World.machines.get(chest_c) as Chest
	if hers == null or his == null or chest == null:
		ok("зеркала и сундук поставлены", false)
		finish()
		return
	hers.placed_by = anna
	his.placed_by = boris
	chest.owner_uid = anna
	chest.placed_by = anna
	var mirror_item: int = MachineBase.machine_item_id("Mirror")
	p1.inv.add(mirror_item, 1)
	ok("Аня у своего зеркала, Борис — между её зеркалом и своим", await teleport_proxy(p0, World.cell_to_world(at))
			and await teleport_proxy(p1, World.cell_to_world(at + Vector2i(3, 0))))
	ok("хост: выделенный сервер охраняет зеркало Ани от Бориса, его собственное — нет", NetLapse.active()
			and NetLapse.dismantle_barred(hers, p1) and not NetLapse.dismantle_barred(his, p1)
			and not NetLapse.dismantle_barred(hers, p0))
	share_put("plan", {"near": near_c, "hers": hers_c, "his": his_c, "chest": chest_c})
	await barrier("built")

	await barrier("x_done")
	ok("хост: [X] Бориса зеркало Ани не снял", World.machines.get(hers_c) == hers and p1.inv.count_of(mirror_item) == 1,
			"зеркал у Бориса %d" % p1.inv.count_of(mirror_item))
	await barrier("e_done")
	ok("хост: удержание E Бориса зеркало Ани не сняло", World.machines.get(hers_c) == hers and p1.inv.count_of(mirror_item) == 1)
	await barrier("chest_done")
	ok("хост: пустой сундук Ани при ней Борис не унёс", World.machines.get(chest_c) == chest)
	await barrier("own_done")
	ok("хост: своё зеркало Борис снял", World.machines.get(his_c) == null and p1.inv.count_of(mirror_item) == 2,
			"зеркал у Бориса %d" % p1.inv.count_of(mirror_item))
	await barrier("near_done")
	var placed: MachineBase = World.machines.get(near_c) as MachineBase
	ok("хост: Борис поставил зеркало вплотную к зеркалу Ани — сервер помнит, что оно его", placed is Mirror
			and placed.placed_by == boris and World.machines.get(hers_c) == hers,
			"поставил %d" % (placed.placed_by if placed != null else -1))
	await barrier("anna_done")
	ok("хост: Аня сняла своё зеркало и свой сундук", World.machines.get(hers_c) == null and World.machines.get(chest_c) == null
			and p0.inv.count_of(mirror_item) >= 1 and p0.inv.count_of(MachineBase.machine_item_id("Chest")) >= 1)
	if placed != null and is_instance_valid(placed):
		placed.dismantle()
	NetLapse.reset()
	await barrier("done")
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("built")
	await wait_until(func() -> bool: return share_get("plan") is Dictionary, WAIT)
	var plan = share_get("plan")
	if not (plan is Dictionary):
		ok("c%d: план от хоста" % i, false)
		finish()
		return
	player.invuln = 1.0e9
	ok("c%d: зеркала и сундук видны" % i, await wait_until(_built.bind(plan), WAIT))
	if i == 0:
		await _anna(plan)
	else:
		await _boris(plan)
	await barrier("done")
	finish()


## Зеркала Ани и Бориса и сундук Ани пришли с хоста.
static func _built(plan: Dictionary) -> bool:
	return World.machines.get(plan["hers"]) is Mirror and World.machines.get(plan["his"]) is Mirror \
			and World.machines.get(plan["chest"]) is Chest


func _boris(plan: Dictionary) -> void:
	var hers_c: Vector2i = plan["hers"]
	var mirror_item: int = MachineBase.machine_item_id("Mirror")
	player.inv.selected = empty_slot()
	await wait(0.2)
	await _press_x(World.cell_to_world(hers_c))
	ok("c1: [X] у зеркала Ани — отказ словами с её ником, зеркало на месте", await wait_until(func() -> bool:
		return notes_with(GUARD) >= 1, WAIT) and World.machines.get(hers_c) is Mirror, str(notes.slice(-3)))
	await barrier("x_done")
	# Удержание E: у клиента копится, как у своего, — отказ приходит от хоста по концу удержания.
	aim(World.cell_to_world(hers_c))
	await wait(0.2)
	hold(KEY_E)
	await wait(Player.DISMANTLE_HOLD + 0.8)
	release(KEY_E)
	clear_input()
	ok("c1: удержание E у зеркала Ани — по концу отказ словами, зеркало на месте", await wait_until(func() -> bool:
		return notes_with(GUARD) >= 2, WAIT) and World.machines.get(hers_c) is Mirror, str(notes.slice(-3)))
	await barrier("e_done")
	await _press_x(World.cell_to_world(plan["chest"]))
	ok("c1: пустой сундук Ани при ней не унести — замок сундука (Ф1)", await wait_until(func() -> bool:
		return notes_with("забрать его нельзя") >= 1, WAIT) and World.machines.get(plan["chest"]) is Chest, str(notes.slice(-3)))
	await barrier("chest_done")
	await _press_x(World.cell_to_world(plan["his"]))
	ok("c1: своё зеркало — в рюкзаке", await wait_until(func() -> bool:
		return player.inv.count_of(mirror_item) == 2 and World.machines.get(plan["his"]) == null, WAIT),
			"зеркал %d" % player.inv.count_of(mirror_item))
	await barrier("own_done")
	ok("c1: зеркало встало вплотную к зеркалу Ани", await _place(mirror_item, plan["near"]))
	await barrier("near_done")
	await barrier("anna_done")


func _anna(plan: Dictionary) -> void:
	for step in ["x_done", "e_done", "chest_done", "own_done", "near_done"]:
		await barrier(step)
	var mirror_item: int = MachineBase.machine_item_id("Mirror")
	var chest_item: int = MachineBase.machine_item_id("Chest")
	var mirrors: int = player.inv.count_of(mirror_item)
	var chests: int = player.inv.count_of(chest_item)
	player.inv.selected = empty_slot()
	await wait(0.2)
	await _press_x(World.cell_to_world(plan["hers"]))
	ok("c0: своё зеркало Аня сняла", await wait_until(func() -> bool:
		return player.inv.count_of(mirror_item) == mirrors + 1 and World.machines.get(plan["hers"]) == null, WAIT))
	await _press_x(World.cell_to_world(plan["chest"]))
	ok("c0: свой пустой сундук Аня унесла", await wait_until(func() -> bool:
		return player.inv.count_of(chest_item) == chests + 1 and World.machines.get(plan["chest"]) == null, WAIT))
	ok("c0: отказов про её постройки она не слышала", notes_with("забрать её может только") == 0, str(notes.slice(-3)))
	await barrier("anna_done")


## Поставить предмет item из хотбара в клетку c: выбрать, навести, ПКМ. true — постройка встала.
func _place(item: int, c: Vector2i) -> bool:
	var slot: int = -1
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == item and not player.inv.slots[k].is_empty():
			slot = k
			break
	if slot < 0:
		return false
	player.inv.selected = slot
	await wait(0.3)
	aim(World.cell_to_world(c))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var placed: bool = await wait_until(func() -> bool:
		var m = World.machines.get(c)
		return m != null and is_instance_valid(m), WAIT)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	return placed


## [X] по постройке в точке at.
func _press_x(at: Vector2) -> void:
	aim(at)
	await wait(0.2)
	hold(KEY_X)
	await wait(0.4)
	release(KEY_X)
	await wait(0.2)
