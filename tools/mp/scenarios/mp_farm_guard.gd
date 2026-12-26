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
##  * клиент знает заранее, что постройка чужая (метка хоста в записи постройки, net_keeper):
##    у Бориса у зеркала Ани нет «[X] — забрать» и кнопки «Забрать», у своего — есть; отказ
##    по [X] и по удержанию E приходит один раз — от хоста, клиент его не повторяет;
##  * у Ани её зеркало с той же меткой — её собственное: «Забрать» есть;
##  * Аня делит хозяйство с Борисом (Ф2) — у него на экране «Забрать» у её зеркала появляется,
##    перестала делить — пропадает;
##  * Аня снимает своё зеркало и свой сундук;
##  * зеркало котика, которого нет в мире: пока срок не вышел — у Бориса оно чужое (без ника);
##    срок вышел — хост присылает запись заново, без метки, и «Забрать» есть.
## Без хозяйки, срок и общее хозяйство — в одиночном сценарии farm_guard.

const WAIT: float = 12.0
const JOIN_WAIT: float = 100.0
const GUARD: String = "Это постройка котика Аня: забрать её может только он."
const GUARD_NAMELESS: String = "Это чужая постройка: забрать её может только хозяин."
## uid котика, который поставил зеркало и ушёл (его нет среди клиентов).
const GHOST: int = 7731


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
	chest.lock = 30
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
	ok("хост: Аня делит хозяйство с Борисом", bool(NetLapse.set_friend(p0, Chest.owner_tag(boris), true)["ok"])
			and not NetLapse.dismantle_barred(hers, p1))
	await barrier("friend_on")
	await barrier("friend_seen")
	NetLapse.set_friend(p0, Chest.owner_tag(boris), false)
	ok("хост: Аня больше не делит — зеркало снова охраняется от Бориса", NetLapse.dismantle_barred(hers, p1))
	await barrier("friend_off")
	await barrier("friend_gone")
	await barrier("anna_done")
	ok("хост: Аня сняла своё зеркало и свой сундук", World.machines.get(hers_c) == null and World.machines.get(chest_c) == null
			and p0.inv.count_of(mirror_item) >= 1 and p0.inv.count_of(MachineBase.machine_item_id("Chest")) >= 1)
	if placed != null and is_instance_valid(placed):
		placed.dismantle()
	# Зеркало котика, которого нет в мире: срок не вышел — охраняется, вышел — ничьё.
	var ghost_c: Vector2i = at + Vector2i(7, 0)
	MachineBase.place_machine("Mirror", ghost_c)
	var ghost: MachineBase = World.machines.get(ghost_c) as MachineBase
	if ghost != null:
		ghost.placed_by = GHOST
		NetLapse.seen[GHOST] = Away.now()
	ok("хост: зеркало ушедшего котика поставлено, срок не вышел — Борису его не снять", ghost != null
			and NetLapse.dismantle_barred(ghost, p1))
	share_put("ghost", ghost_c)
	await barrier("ghost")
	await barrier("ghost_seen")
	NetLapse.seen[GHOST] = Away.now() - NetLapse.term() - NetLapse.DAY_SEC
	NetLapse.sweep()
	ok("хост: срок вышел — зеркало ничьё", ghost != null and not NetLapse.dismantle_barred(ghost, p1))
	await barrier("ghost_free")
	await barrier("ghost_done")
	if ghost != null and is_instance_valid(ghost):
		ghost.dismantle()
	NetLapse.reset()
	await barrier("done")
	share_clear(["plan", "ghost"])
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
	await barrier("ghost")
	if i == 1:
		await _ghost()
	else:
		for step in ["ghost_seen", "ghost_free", "ghost_done"]:
			await barrier(step)
	await barrier("done")
	finish()


## Зеркала Ани и Бориса и сундук Ани пришли с хоста.
static func _built(plan: Dictionary) -> bool:
	return World.machines.get(plan["hers"]) is Mirror and World.machines.get(plan["his"]) is Mirror \
			and World.machines.get(plan["chest"]) is Chest


func _boris(plan: Dictionary) -> void:
	var hers_c: Vector2i = plan["hers"]
	var hers: MachineBase = World.machines.get(hers_c) as MachineBase
	var his: MachineBase = World.machines.get(plan["his"]) as MachineBase
	var mirror_item: int = MachineBase.machine_item_id("Mirror")
	player.inv.selected = empty_slot()
	# Клиент знает заранее (метка хоста в записи постройки): у чужого зеркала «Забрать» не предлагает.
	ok("c1: зеркало Ани с меткой хоста — «Забрать» у него нет заранее, у своего зеркала есть",
			await wait_until(func() -> bool: return hers.net_keeper >= 0, WAIT) and hers.net_keeper_nick == "Аня"
			and Tr.shown(hers.pickup_denied_for(player)) == GUARD and not UI.hud._can_show_pickup(hers)
			and his.pickup_denied_for(player) == "" and UI.hud._can_show_pickup(his),
			"метка %d «%s», отказ «%s»" % [hers.net_keeper, hers.net_keeper_nick, Tr.shown(hers.pickup_denied_for(player))])
	await wait(0.2)
	await _press_x(World.cell_to_world(hers_c))
	ok("c1: [X] у зеркала Ани — отказ словами с её ником, зеркало на месте", await wait_until(func() -> bool:
		return notes_with(GUARD) >= 1, WAIT) and World.machines.get(hers_c) is Mirror, str(notes.slice(-3)))
	await wait(1.0)
	ok("c1: отказ — один раз: его говорит хост, клиент не повторяет", notes_with(GUARD) == 1, str(notes.slice(-4)))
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
	await wait(1.0)
	ok("c1: и этот отказ — один раз", notes_with(GUARD) == 2, str(notes.slice(-4)))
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
	await barrier("friend_on")
	ok("c1: Аня делит с ним хозяйство — у её зеркала «Забрать» есть", await wait_until(func() -> bool:
		return hers.pickup_denied_for(player) == "" and UI.hud._can_show_pickup(hers), WAIT),
			"делит %s" % NetLapse.shares_with_me(hers.net_keeper))
	await barrier("friend_seen")
	await barrier("friend_off")
	ok("c1: перестала делить — «Забрать» у её зеркала снова нет", await wait_until(func() -> bool:
		return hers.pickup_denied_for(player) != "" and not UI.hud._can_show_pickup(hers), WAIT))
	await barrier("friend_gone")
	await barrier("anna_done")


## Зеркало котика, которого нет в мире: пока срок не вышел — чужое, вышел — хост прислал запись
## заново, без метки.
func _ghost() -> void:
	await wait_until(func() -> bool: return share_get("ghost") is Vector2i, WAIT)
	var ghost_c = share_get("ghost")
	var got: bool = ghost_c is Vector2i and await wait_until(func() -> bool:
		return World.machines.get(ghost_c) is Mirror and (World.machines.get(ghost_c) as MachineBase).net_keeper >= 0, WAIT)
	var ghost: MachineBase = World.machines.get(ghost_c) as MachineBase if ghost_c is Vector2i else null
	ok("c1: зеркало ушедшего котика — чужое, отказ без ника", got and ghost != null
			and Tr.shown(ghost.pickup_denied_for(player)) == GUARD_NAMELESS and not UI.hud._can_show_pickup(ghost),
			Tr.shown(ghost.pickup_denied_for(player)) if ghost != null else "нет зеркала")
	await barrier("ghost_seen")
	await barrier("ghost_free")
	var freed: bool = ghost != null and await wait_until(func() -> bool:
		return is_instance_valid(ghost) and ghost.net_keeper < 0 and ghost.pickup_denied_for(player) == "", WAIT)
	ok("c1: срок вышел — запись пришла заново, без метки: «Забрать» есть", freed and UI.hud._can_show_pickup(ghost),
			"метка %d" % (ghost.net_keeper if ghost != null else -2))
	await barrier("ghost_done")


func _anna(plan: Dictionary) -> void:
	var hers: MachineBase = World.machines.get(plan["hers"]) as MachineBase
	ok("c0: у Ани её зеркало с той же меткой — своё: «Забрать» есть", await wait_until(func() -> bool:
		return hers.net_keeper >= 0, WAIT) and hers.pickup_denied_for(player) == "" and UI.hud._can_show_pickup(hers),
			"метка %d" % hers.net_keeper)
	for step in ["x_done", "e_done", "chest_done", "own_done", "near_done", "friend_on", "friend_seen", "friend_off", "friend_gone"]:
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
