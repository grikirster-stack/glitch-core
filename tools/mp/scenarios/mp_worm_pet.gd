extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_worm_pet (docs/worms.md, этап 1): ручной червь у героя клиента.
##
## На сервере все игроки — клиенты: приручает, кормит и выбирает образец клиент, считает
## хост. Хост ставит в тёмной пещере нору клиента, кормушку, ящик запроса и дикого червя
## с одним сердечком. Клиент видит сердечко у марионетки, дважды угощает червя по E —
## у хоста червь заселяется в нору клиента, у клиента нора показывает своего червя и
## зовёт «погладить». Клиент кладёт яблоки в кормушку, червь уходит в рейс и приносит
## уголь; клиент ПКМ меняет образец ящика — у хоста образец другой.

const WAIT: float = 10.0

var _room: Vector2i = Vector2i.ZERO


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		for b in ["plan", "tamed", "fed", "trip", "turned", "done"]:
			await barrier(b)
		finish()
		return
	Game.time_of_day = 0.3
	_dig_room()
	await wait(0.3)
	var stand: Vector2i = _room + Vector2i(0, -1)
	ok("клиент в пещере", await teleport_proxy(p0, World.cell_to_world(stand)))
	p0.invuln = 1.0e9
	p0.inv.add(IDs.I.APPLE, 6)
	var burrow_c: Vector2i = stand + Vector2i(2, 0)
	var feeder_c: Vector2i = stand + Vector2i(-2, 0)
	var box_c: Vector2i = stand + Vector2i(1, -1)
	MachineBase.place_machine("WormBurrow", burrow_c)
	MachineBase.place_machine("WormFeeder", feeder_c)
	MachineBase.place_machine("RequestBox", box_c)
	var home: WormBurrow = World.machines.get(burrow_c) as WormBurrow
	var feeder: WormFeeder = World.machines.get(feeder_c) as WormFeeder
	var box: RequestBox = World.machines.get(box_c) as RequestBox
	home.stamp(p0)
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(stand + Vector2i(-6, -1)), 11)
	World.add_world_node(w)
	Game._worm = w
	w.hearts = 1
	await wait(0.6)
	share_put("plan", {"worm": w.net_id, "burrow": [burrow_c.x, burrow_c.y], "feeder": [feeder_c.x, feeder_c.y],
			"box": [box_c.x, box_c.y]})
	await barrier("plan")

	# --- Клиент дважды угощает: червь заселяется в его нору.
	var moved: bool = await wait_until(func() -> bool: return home.has_worm, 30.0)
	ok("хост: червь заселился в нору клиента", moved and home.is_owner(p0) and p0.inv.count_of(IDs.I.APPLE) == 4,
			"хозяин %d, яблок %d" % [home.owner_uid, p0.inv.count_of(IDs.I.APPLE)])
	share_put("name", home.worm_name())
	await barrier("tamed")

	# --- Клиент кладёт яблоки в кормушку; червь уходит в рейс и приносит уголь.
	var fed: bool = await wait_until(func() -> bool: return feeder.stock.size() + home.trips >= 4, WAIT)
	ok("хост: E клиента положило яблоки в кормушку", fed and p0.inv.count_of(IDs.I.APPLE) == 0,
			"в кормушке %d, яблок %d" % [feeder.stock.size(), p0.inv.count_of(IDs.I.APPLE)])
	await barrier("fed")
	var left: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.AWAY, Balance.PET_REST + 4.0)
	home._timer = 0.3
	var back: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.HOME and home.trips == 1, 4.0)
	var coal: int = 0
	for s in box.slots:
		if s.id == IDs.I.COAL:
			coal += s.count
	ok("хост: рейс — уголь × %d в ящике запроса" % WormPets.cargo_count(IDs.I.COAL), left and back
			and coal == WormPets.cargo_count(IDs.I.COAL), "угля %d, рейсов %d" % [coal, home.trips])
	await barrier("trip")

	# --- Клиент ПКМ меняет образец.
	ok("хост: ПКМ клиента сменил образец на медную руду", await wait_until(func() -> bool:
		return box.wanted() == IDs.I.COPPER_ORE, WAIT), DB.item_name(box.wanted()))
	await barrier("turned")
	await barrier("done")
	share_clear(["plan", "name"])
	finish()


## Тёмная пещера 25 × 4 клетки глубоко под землёй: каменные пол, потолок и стены.
func _dig_room() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 70, 40, World.W - 60)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 14
	for x in range(x0 - 12, x0 + 13):
		World.set_tile(x, y0 - 5, IDs.T.STONE)
		for y in range(y0 - 4, y0):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, y0, IDs.T.STONE)
		World.set_tile(x, y0 + 1, IDs.T.STONE)
	for y in range(y0 - 5, y0 + 1):
		World.set_tile(x0 - 13, y, IDs.T.STONE)
		World.set_tile(x0 + 13, y, IDs.T.STONE)
	_room = Vector2i(x0, y0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("worm"):
		ok("c0: план получен", false)
		for b in ["tamed", "fed", "trip", "turned", "done"]:
			await barrier(b)
		finish()
		return
	var wid: int = int(plan["worm"])
	var burrow_c: Vector2i = Vector2i(int(plan["burrow"][0]), int(plan["burrow"][1]))
	var feeder_c: Vector2i = Vector2i(int(plan["feeder"][0]), int(plan["feeder"][1]))
	var box_c: Vector2i = Vector2i(int(plan["box"][0]), int(plan["box"][1]))
	var phs: NetPhantoms = np().phantoms
	ok("c0: яблоки пришли в рюкзак", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.APPLE) == 6, WAIT))
	_take(IDs.I.APPLE)
	ok("c0: марионетка червя пришла", await wait_until(func() -> bool: return _puppet(phs, wid) != null, WAIT))
	var pup: GiantWorm = _puppet(phs, wid)
	ok("c0: у марионетки сердечко хоста", await wait_until(func() -> bool:
		return pup != null and is_instance_valid(pup) and pup.hearts == 1, 3.0))
	var home: WormBurrow = World.machines.get(burrow_c) as WormBurrow
	var feeder: WormFeeder = World.machines.get(feeder_c) as WormFeeder
	var box: RequestBox = World.machines.get(box_c) as RequestBox
	ok("c0: нора, кормушка и ящик запроса пришли клиенту", home != null and feeder != null and box != null)
	if pup == null or home == null or feeder == null or box == null:
		for b2 in ["tamed", "fed", "trip", "turned", "done"]:
			await barrier(b2)
		finish()
		return
	ok("c0: пустая нора — своя (метка хозяина)", home.logic_hint().begins_with("[E] — нора пуста"), home.logic_hint())

	# --- Угостить: цель E — червь, подсказка зовёт угостить.
	var near: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_WORM, 20.0)
	aim(player.global_position + Vector2(0.0, -40.0))   # курсор не на постройке
	await wait(0.3)
	ok("c0: цель E — червь, подсказка — угостить", near and String(UI.hud.hint_text).contains("угостить червя"),
			"«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("c0: второе сердечко видно у марионетки", await wait_until(func() -> bool:
		return is_instance_valid(pup) and pup.hearts == 2, WAIT) and note_has("Сердечко 2"))
	await wait(Balance.PET_EAT_TIME + 0.6)
	await _press_e()
	ok("c0: червь заселился — нора показывает своего червя", await wait_until(func() -> bool:
		return home.has_worm, WAIT))
	await barrier("tamed")
	var name = share_get("name")
	ok("c0: имя червя то же, что у хоста, нора зовёт погладить", home.worm_name() == String(name)
			and home.logic_hint().begins_with("[E] — погладить"), home.logic_hint())

	# --- Кормушка: E с яблоками в лапе.
	_take(IDs.I.APPLE)
	aim(World.cell_to_world(feeder_c))
	await wait(0.3)
	await _press_e()
	ok("c0: яблоки ушли в кормушку", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.APPLE) == 0, WAIT), "яблок %d" % player.inv.count_of(IDs.I.APPLE))
	await barrier("fed")
	await barrier("trip", -1, 30.0)
	ok("c0: рейс виден клиенту — счёт рейсов норы", await wait_until(func() -> bool: return home.trips == 1, WAIT),
			"рейсов %d" % home.trips)

	# --- Образец: ПКМ по ящику пустой лапой.
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(box_c))
	await wait(0.3)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c0: образец ящика сменился и у клиента", await wait_until(func() -> bool:
		return box.wanted() == IDs.I.COPPER_ORE, WAIT), DB.item_name(box.wanted()))
	await barrier("turned")
	clear_input()
	await barrier("done")
	finish()


func _puppet(phs: NetPhantoms, wid: int) -> GiantWorm:
	var m = phs.mob_puppets.get(wid)
	return m as GiantWorm if m != null and is_instance_valid(m) else null


## Взять в лапу ячейку хотбара с предметом id.
func _take(id: int) -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
