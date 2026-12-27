extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_star_pie: звёздочка ниндзя в лапах и пирог своими лапами по сети (docs/cats.md).
##
## Всё считает хост. Хост ставит клиента в коридор между двумя каменными стенками и пускает
## в правую звёздочку ниндзя: она втыкается и торчит предметом — клиент видит её воткнутой
## (флаг записи предмета), ему говорят, что её можно забрать; он подходит и забирает. ПКМ
## клиента со звёздочкой в лапе бросает её у хоста по пакету ввода — она втыкается в левую
## стенку. Потом хост ставит клиенту печку и даёт припасы: E клиента закладывает их, клиент
## видит, что пирог печётся (запись сети печки), и получает пирог. В конце — колоски: список
## растений у клиента тот же, что у хоста, E клиента срезает колосья у хоста.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "stuck", "picked", "thrown", "oven", "baked", "wheat", "cut", "done"]


## Звёздочки, что торчат в стенах (у хоста и у клиента — предметы с флагом «воткнута»).
func _pins() -> Array:
	var out: Array = []
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and bool(e.pinned) and int(e.item_id) == IDs.I.NINJA_STAR:
			out.append(e)
	return out


## Торчит ли звёздочка у стенки в столбце wall_x (не дальше полутора клеток от него).
func _pin_at(wall_x: int) -> bool:
	for e in _pins():
		if absf(e.global_position.x - (float(wall_x) + 0.5) * float(World.TILE)) <= 1.5 * float(World.TILE):
			return true
	return false


## Отпечаток списка растений: вид и клетка каждого по порядку.
func _plants_print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for p in World.plants:
		var c: Vector2i = World.world_to_cell(p.global_position)
		rows.append("%s:%d:%d" % [String(p.kind), c.x, c.y])
	return hash(";".join(rows))


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	# Коридор: стенки по четыре клетки в трёх клетках слева и в семи справа от героя.
	var left_x: int = spot.x - 3
	var right_x: int = spot.x + 7
	for dy in 4:
		World.set_tile(left_x, spot.y - dy, IDs.T.STONE)
		World.set_tile(right_x, spot.y - dy, IDs.T.STONE)
	ok("клиент в коридоре", await teleport_proxy(p0, World.cell_to_world(spot)))
	share_put("plan", {"spot": [spot.x, spot.y], "left": left_x, "right": right_x})
	await barrier("plan")

	# --- 1. Звёздочка ниндзя летит в правую стенку и втыкается.
	var from: Vector2 = World.cell_to_world(spot + Vector2i(2, 0)) + Vector2(0.0, -3.0)
	var star: Shuriken = Shuriken.create(from, Vector2(Balance.SHURIKEN_SPEED, 0.0), null)
	World.add_world_node(star)
	star.global_position = from
	var stuck: bool = await wait_until(func() -> bool: return _pin_at(right_x), 4.0)
	ok("хост: звёздочка ниндзя воткнулась в стенку и торчит предметом", stuck and _pins().size() == 1
			and p0.inv.count_of(IDs.I.NINJA_STAR) == 0, "торчит %d" % _pins().size())
	await barrier("stuck")

	# --- 2. Клиент сам идёт к стенке и забирает звёздочку.
	await barrier("picked", -1, 40.0)
	ok("хост: герой клиента подошёл — звёздочка у него, в стене её нет", p0.inv.count_of(IDs.I.NINJA_STAR) == 1
			and _pins().is_empty(), "в рюкзаке %d, торчит %d" % [p0.inv.count_of(IDs.I.NINJA_STAR), _pins().size()])

	# --- 3. ПКМ клиента: бросок по пакету ввода, звёздочка втыкается в левую стенку.
	await barrier("thrown", -1, 40.0)
	ok("хост: ПКМ клиента бросил звёздочку — она воткнулась в левую стенку", p0.stars_thrown == 1
			and p0.inv.count_of(IDs.I.NINJA_STAR) == 0 and _pin_at(left_x), "бросков %d, торчит %d" % [p0.stars_thrown, _pins().size()])
	for e in _pins():
		e.queue_free()

	# --- 4. Печка: припасы клиента, E клиента, пирог клиенту.
	ok("клиент у печки", await teleport_proxy(p0, World.cell_to_world(spot)))
	var oven_c: Vector2i = spot + Vector2i(2, 0)
	MachineBase.place_machine("Oven", oven_c)
	var oven: Oven = World.machines.get(oven_c) as Oven
	for s in p0.inv.slots:
		s.take(s.count)
	p0.inv.add(IDs.I.FLOUR, Balance.PIE_FLOUR)
	p0.inv.add(IDs.I.EGG, Balance.PIE_EGGS)
	p0.inv.add(IDs.I.CHERRY, Balance.PIE_CHERRIES)
	p0.inv.add(IDs.I.COAL, Balance.PIE_COAL)
	share_put("oven", [oven_c.x, oven_c.y])
	await barrier("oven")
	await barrier("baked", -1, 60.0)
	ok("хост: E клиента заложил припасы, печка испекла пирог — он у клиента", oven != null and oven.made == 1
			and not oven.baking and p0.inv.count_of(IDs.I.PIE) == 1 and p0.inv.count_of(IDs.I.FLOUR) == 0
			and p0.inv.count_of(IDs.I.EGG) == 0, "испечено %d, пирогов у клиента %d" % [oven.made if oven != null else -1,
			p0.inv.count_of(IDs.I.PIE)])

	# --- 5. Колоски: список растений общий, E клиента срезает колосья.
	var wheat: Plant = null
	for p in World.plants:
		# Колоски у самой печки не годятся: E у постройки раньше, чем у растения (сид 90210).
		if is_instance_valid(p) and String(p.kind) == "wheat" and p.grown() and Game.flora_at(p.index) > 0 \
				and p.reach_point().distance_to(World.cell_to_world(oven_c)) > 6.0 * float(World.TILE):
			wheat = p
			break
	if wheat == null:
		ok("хост: в мире есть колоски", false)
		await _skip(["wheat", "cut", "done"])
		share_clear(["plan", "oven"])
		finish()
		return
	for s in p0.inv.slots:
		s.take(s.count)
	var ears: int = Game.flora_at(wheat.index)
	ok("клиент у колосков", await teleport_proxy(p0, wheat.global_position + Vector2(-14.0, -12.0)))
	share_put("wheat", {"i": wheat.index, "n": World.plants.size(), "print": _plants_print()})
	await barrier("wheat")
	await barrier("cut", -1, 40.0)
	ok("хост: E клиента срезал колосья — они у него в рюкзаке", Game.flora_at(wheat.index) == 0
			and p0.inv.count_of(IDs.I.WHEAT) == ears, "колосьев осталось %d, у клиента %d" % [Game.flora_at(wheat.index),
			p0.inv.count_of(IDs.I.WHEAT)])
	await barrier("done", -1, 40.0)
	share_clear(["plan", "oven", "wheat"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select(id: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == id and not player.inv.slots[k].is_empty():
			player.inv.selected = k


func _select_empty() -> void:
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("spot"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var spot: Vector2i = Vector2i(int(plan["spot"][0]), int(plan["spot"][1]))
	var left_x: int = int(plan["left"])
	var right_x: int = int(plan["right"])
	UI.hud.clear_notes()

	# --- 1. Звёздочка воткнулась: у клиента она торчит в стене и не падает.
	await barrier("stuck", -1, 40.0)
	var seen: bool = await wait_until(func() -> bool: return _pin_at(right_x), WAIT)
	var pins: Array = _pins()
	var was: Vector2 = pins[0].global_position if not pins.is_empty() else Vector2.ZERO
	await wait(0.6)
	pins = _pins()
	ok("c0: звёздочка ниндзя торчит в стенке и у клиента — не падает; клиенту сказали, что её можно забрать", seen
			and pins.size() == 1 and pins[0].global_position.distance_to(was) < 0.5 and note_has("Звёздочка воткнулась рядом"),
			"торчит %d" % pins.size())

	# --- 2. Подойти и забрать.
	hold(KEY_D)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.NINJA_STAR) == 1, WAIT)
	release(KEY_D)
	ok("c0: подошёл к стенке — звёздочка в рюкзаке, в стене её больше нет", got and await wait_until(func() -> bool:
		return _pins().is_empty(), 4.0), "в рюкзаке %d" % player.inv.count_of(IDs.I.NINJA_STAR))
	await barrier("picked")

	# --- 3. Бросить в левую стенку.
	_select(IDs.I.NINJA_STAR)
	aim(Vector2((float(left_x) + 0.5) * float(World.TILE), player.global_position.y - 4.0))
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == HUD.HINT_THROW, 4.0)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var thrown: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.NINJA_STAR) == 0 and _pin_at(left_x), WAIT)
	ok("c0: со звёздочкой в лапе подсказка зовёт бросить; ПКМ — улетела и воткнулась в левую стенку", hinted and thrown,
			"«%s», в рюкзаке %d, торчит %d" % [UI.hud.hint_text, player.inv.count_of(IDs.I.NINJA_STAR), _pins().size()])
	await barrier("thrown")

	# --- 4. Печка.
	await barrier("oven", -1, 40.0)
	var oc = share_get("oven")
	if not (oc is Array):
		ok("c0: клетка печки пришла", false)
		await _skip(["baked", "wheat", "cut", "done"])
		finish()
		return
	var oven_c: Vector2i = Vector2i(int(oc[0]), int(oc[1]))
	ok("c0: печка пришла клиенту", await wait_until(func() -> bool: return World.machines.get(oven_c) is Oven, WAIT))
	var oven: Oven = World.machines.get(oven_c) as Oven
	var packed: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOUR) == Balance.PIE_FLOUR and player.inv.count_of(IDs.I.EGG) == Balance.PIE_EGGS \
				and player.inv.count_of(IDs.I.COAL) == Balance.PIE_COAL, WAIT)
	_select_empty()
	aim(World.cell_to_world(oven_c))
	var oven_hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — в печку: мука, яйцо"), 4.0)
	ok("c0: припасы в рюкзаке, подсказка у печки называет их", packed and oven_hint, "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _press_e()
	var hot: bool = await wait_until(func() -> bool: return oven != null and oven.baking, WAIT)
	ok("c0: E — припасы ушли, клиент видит, что пирог печётся", hot and note_has("Заложено!") and await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOUR) == 0 and String(UI.hud.hint_text).contains("Пирог печётся"), 4.0),
		"«%s»" % UI.hud.hint_text)
	var pie: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PIE) == 1, Balance.OVEN_BAKE_TIME + 8.0)
	ok("c0: пирог испёкся и попал в рюкзак клиента; печка остыла", pie and await wait_until(func() -> bool:
		return oven != null and not oven.baking, 4.0), "пирогов %d" % player.inv.count_of(IDs.I.PIE))
	await barrier("baked")

	# --- 5. Колоски.
	await barrier("wheat", -1, 40.0)
	var wp = share_get("wheat")
	if not (wp is Dictionary):
		ok("c0: колоски хоста названы", false)
		await _skip(["cut", "done"])
		finish()
		return
	var wi: int = int(wp["i"])
	var same: bool = World.plants.size() == int(wp["n"]) and _plants_print() == int(wp["print"]) \
			and wi < World.plants.size() and String(World.plants[wi].kind) == "wheat"
	ok("c0: список растений у клиента тот же, что у хоста: колоски и гнёзда на тех же местах", same,
			"растений %d из %d" % [World.plants.size(), int(wp["n"])])
	if not same:
		await _skip(["cut", "done"])
		finish()
		return
	var wheat: Plant = World.plants[wi]
	var ears: int = Game.flora_at(wi)
	_select_empty()
	aim(wheat.reach_point())
	var wheat_hint: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text).begins_with("[E] — срезать колоски"), 6.0)
	UI.hud.clear_notes()
	await _press_e()
	var cut: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.WHEAT) == ears and Game.flora_at(wi) == 0, WAIT)
	ok("c0: E у колосков — колосья в рюкзаке клиента, куртинка срезана и у него", wheat_hint and ears > 0 and cut
			and note_has("Собрано: колосок"), "«%s», колосков %d" % [UI.hud.hint_text, player.inv.count_of(IDs.I.WHEAT)])
	await barrier("cut")
	clear_input()
	await barrier("done")
	finish()
