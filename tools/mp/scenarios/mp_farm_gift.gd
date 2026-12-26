extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_farm_gift (Ф3, #984; docs/adr/0018-farmilka-calls.md, § 3.5): подарочный режим раздатчика
## по сети — выделенный сервер и два игрока, цветок вешают настоящим вводом клиента.
##
##  * у Ани сундук с яблоками и раздатчик носиком к Борису; у обоих в лапе цветы;
##  * Борис жмёт E с цветком у её раздатчика — цветок остаётся у него, раздатчик обычный, в ленте
##    отказ с её ником;
##  * Аня жмёт E с цветком — цветок уходит из её рюкзака, раздатчик дарит: у Бориса на экране
##    это видно из записи сети (плашка зовёт снять цветок);
##  * Аня выходит из мира; раздатчик бросает яблоко — оно никого не ждёт, Борис его поднимает;
##  * цветок снят (у хоста) — следующее яблоко ждёт Аню: у Бориса на нём замок, в лапы не идёт.
## Друг хозяйства, раздатчик без отметки, срок и сохранение — в одиночном сценарии farm_gift.

const WAIT: float = 12.0
const JOIN_WAIT: float = 100.0
const DENIED: String = "Это раздатчик котика Аня: дарить из него или нет, решает он."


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
	var chest_c: Vector2i = at + Vector2i(2, 0)
	var disp_c: Vector2i = at + Vector2i(3, 0)
	MachineBase.place_machine("Chest", chest_c)
	MachineBase.place_machine("Dispenser", disp_c)
	var chest: Chest = World.machines.get(chest_c) as Chest
	var disp: Dispenser = World.machines.get(disp_c) as Dispenser
	if chest == null or disp == null:
		ok("сундук и раздатчик Ани поставлены", false)
		finish()
		return
	chest.owner_uid = anna
	chest.lock = 30
	chest.placed_by = anna
	chest.receive_item(IDs.I.APPLE, 8)
	disp.placed_by = anna
	p0.inv.add(IDs.I.FLOWER, 2)
	p1.inv.add(IDs.I.FLOWER, 2)
	ok("Аня у своего сундука, Борис — перед носиком её раздатчика", await teleport_proxy(p0, World.cell_to_world(at + Vector2i(1, 0)))
			and await teleport_proxy(p1, World.cell_to_world(at + Vector2i(5, 0))))
	share_put("plan", {"chest": chest_c, "disp": disp_c})
	await barrier("built")

	await barrier("guest_done")
	ok("хост: цветок Бориса на раздатчик Ани не лёг — раздатчик обычный, цветы у Бориса", not disp.gift
			and p1.inv.count_of(IDs.I.FLOWER) == 2, "цветов у Бориса %d" % p1.inv.count_of(IDs.I.FLOWER))
	await barrier("tied")
	ok("хост: Аня повязала цветок — раздатчик дарит, цветок ушёл из её рюкзака", disp.gift
			and p0.inv.count_of(IDs.I.FLOWER) == 1, "цветов у Ани %d" % p0.inv.count_of(IDs.I.FLOWER))

	# --- Аня вышла: подарочный раздатчик работает без неё.
	ok("Аня вышла, Борис в мире", await wait_until(func() -> bool: return Net.peers.size() == clients, 30.0),
			"пиров %d" % Net.peers.size())
	var apples: int = p1.inv.count_of(IDs.I.APPLE)
	var given: int = disp.dispense()
	var gift: ItemEntity = disp._last
	ok("хост: без Ани раздатчик с цветком бросил яблоко — оно никого не ждёт", given == IDs.I.APPLE and gift != null
			and gift.kept_for == 0 and not NetLapse.online(anna), "выдал %d" % given)
	await barrier("gift", 1, 60.0)
	ok("хост: яблоко досталось Борису", p1.inv.count_of(IDs.I.APPLE) == apples + 1,
			"яблок у Бориса %d → %d" % [apples, p1.inv.count_of(IDs.I.APPLE)])

	# --- Цветок снят: то же яблоко из того же сундука снова ждёт хозяйку.
	disp.gift = false
	disp._wait_id = IDs.I.NONE
	var again: int = disp.dispense()
	var kept: ItemEntity = disp._last
	ok("хост: без цветка яблоко ждёт Аню", again == IDs.I.APPLE and kept != null and kept.kept_for == anna
			and kept.kept_from(p1), "выдал %d" % again)
	await barrier("plain", 1, 60.0)
	ok("хост: Борису оно в лапы не пошло", is_instance_valid(kept) and not kept.is_queued_for_deletion()
			and p1.inv.count_of(IDs.I.APPLE) == apples + 1, "яблок у Бориса %d" % p1.inv.count_of(IDs.I.APPLE))
	if is_instance_valid(kept):
		kept.queue_free()
	for s in chest.slots:
		s.take(s.count)
	disp.dismantle()
	chest.dismantle()
	NetLapse.reset()
	await barrier("done", 1)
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
	ok("c%d: сундук и раздатчик Ани видны, цветы в рюкзаке" % i, await wait_until(_ready_to_tie.bind(plan), WAIT))
	if i == 0:
		await _anna(plan)
	else:
		await _boris(plan)


## Сундук и раздатчик пришли с хоста, цветы — в рюкзаке.
func _ready_to_tie(plan: Dictionary) -> bool:
	return World.machines.get(plan["chest"]) is Chest and World.machines.get(plan["disp"]) is Dispenser \
			and player.inv.count_of(IDs.I.FLOWER) == 2


func _boris(plan: Dictionary) -> void:
	var disp: Dispenser = World.machines.get(plan["disp"]) as Dispenser
	ok("c1: цветок в лапе", await _hold_item(IDs.I.FLOWER))
	aim(disp.global_position)
	await wait(0.4)
	ok("c1: у чужого раздатчика с цветком в лапе плашка зовёт повязать цветок — клиент не знает, чей он",
			String(UI.hud.hint_text) == "[E] — цветок на раздатчик: дарить всем", "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("c1: цветок на раздатчик Ани не лёг — отказ словами с её ником, цветы на месте", await wait_until(func() -> bool:
		return notes_with(DENIED) >= 1, WAIT) and not disp.gift and player.inv.count_of(IDs.I.FLOWER) == 2, str(notes.slice(-3)))
	await barrier("guest_done")
	ok("c1: Аня повязала цветок — раздатчик у Бориса на экране дарит", await wait_until(func() -> bool: return disp.gift, 40.0))
	aim(disp.global_position)
	await wait(0.4)
	ok("c1: плашка у подарочного раздатчика зовёт снять цветок, сам раздатчик говорит «дарит»",
			String(UI.hud.hint_text) == "[E] — снять цветок: не дарить гостям"
			and disp.logic_hint() == "Дарит вещь любому · [E] — повернуть носик", "«%s»" % UI.hud.hint_text)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	await barrier("tied")
	clear_input()
	ok("c1: Ани нет в мире — яблоко из её подарочного раздатчика Борис поднял", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.APPLE) == apples + 1, 60.0), "яблок %d → %d" % [apples, player.inv.count_of(IDs.I.APPLE)])
	await barrier("gift")
	ok("c1: цветок снят — яблоко лежит рядом с замком: ждёт Аню", await wait_until(func() -> bool:
		return _waiting_apple() != null, 40.0))
	await wait(1.5)
	ok("c1: в лапы оно не идёт", _waiting_apple() != null and player.inv.count_of(IDs.I.APPLE) == apples + 1,
			"яблок %d" % player.inv.count_of(IDs.I.APPLE))
	await barrier("plain")
	await barrier("done")
	finish()


func _anna(plan: Dictionary) -> void:
	var disp: Dispenser = World.machines.get(plan["disp"]) as Dispenser
	await barrier("guest_done")
	ok("c0: цветок в лапе", await _hold_item(IDs.I.FLOWER))
	aim(disp.global_position)
	await wait(0.4)
	await _press_e()
	ok("c0: Аня повязала цветок: раздатчик дарит, цветок ушёл из рюкзака, ей сказано", await wait_until(func() -> bool:
		return disp.gift and player.inv.count_of(IDs.I.FLOWER) == 1 and notes_with("Раздатчик с цветком дарит") >= 1, WAIT),
			"дарит %s, цветов %d" % [disp.gift, player.inv.count_of(IDs.I.FLOWER)])
	await barrier("tied")
	finish()   # Аня выходит из мира


## Клиент: яблоко на земле, о котором хост сказал «ждёт другого игрока» (null — такого нет).
func _waiting_apple() -> ItemEntity:
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and e.net_id != 0 and e.item_id == IDs.I.APPLE and e.net_kept:
			return e
	return null


## Взять предмет item из хотбара в лапу. true — он в лапе.
func _hold_item(item: int) -> bool:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == item and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			await wait(0.3)
			return true
	return false


## Одно нажатие E.
func _press_e() -> void:
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	await wait(0.2)
