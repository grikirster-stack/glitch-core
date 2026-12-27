extends ScenarioBase
## Хозяйство, этап 1 (docs/workers.md): работники.
##  * рецепты корзины, тележки и копилки закрыты, пока герой не расколдовал котика-ниндзя;
##  * расколдованный остаётся у свободного рабочего места хозяина: имя, первая смена — даром;
##    он не убегает, а белеет и надевает фартук (тот же котик, что был ниндзя); не остался —
##    герою говорят, чего не хватило: мест нет, все заняты или свободное далеко;
##  * предел — WORKERS_PER_HERO работников на героя: четвёртый убегает;
##  * корзина: без сундука ждёт; с сундуком и яблоней рядом — трясёт, плоды в сундуке, счёт за смену;
##  * новая смена: без рыбки работник сидит и зовёт хозяина; рыбка в копилке — за работу;
##    E у копилки кладёт рыбки; чужую копилку не открыть;
##  * тележка: из сундука за спиной — в первую постройку впереди; кормушка берёт только
##    лакомства; нет сундука за спиной — ждёт;
##  * табличка работника — своим слоем над котиками (Workplace.TAG_Z);
##  * ночью работники спят; снял своё место — работник переезжает на новое;
##  * сохранение и записи сети читаются обратно.

var _base: int = 0
var _row: int = 0
var _bx: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	await wait(0.3)
	await _hire()
	await _basket()
	await _pay()
	await _cart()
	await _night_and_move()
	await _hints()
	_net_and_save()
	_cleanup()
	finish()


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _recipes_open() -> bool:
	for id in [IDs.I.WORK_BASKET, IDs.I.WORK_CART, IDs.I.FISH_PAIL]:
		if not DB.recipe_unlocked(DB.find_recipe_for(int(id)), player):
			return false
	return true


# ------------------------------------------------------------------ НАЁМ

func _hire() -> void:
	ok("рецепты хозяйства закрыты до первого расколдованного котика", not _recipes_open())
	var basket: WorkBasket = _place("Basket", 4) as WorkBasket
	ok("корзина поставлена, место свободно, хозяин — герой", basket != null and basket.worker == 0
			and basket.is_owner(player) and basket.status_line().contains("свободно"), basket.status_line())
	# Ниндзя днём сам исчезает в дымке — расколдовываем сразу, как появился.
	var ninja: NinjaCat = NinjaCat.create(World.cell_to_world(Vector2i(_bx + 6, _row)), 5)
	World.add_world_node(ninja)
	ninja._free_cat(player)
	ok("расколдованный котик остался работать у корзины", basket.worker > 0 and basket.worker_name() != ""
			and note_has("остался работать"), basket.worker_name())
	# Табличка (имя и подпись) — своим слоем над котиками: котик соседнего места, что идёт мимо,
	# её не закрывает (плейтест хозяйства, декабрь 2026).
	await wait(0.1)
	var tags: Node2D = basket.get_node_or_null("Tags") as Node2D
	ok("табличка работника — своим слоем над котиками и героем", tags != null and tags.z_as_relative
			and tags.z_index == Workplace.TAG_Z and basket.z_index + tags.z_index > player.z_index,
			"z слоя %d" % (basket.z_index + tags.z_index if tags != null else -1))
	ninja._update_flags()
	ok("нанятый не убегает: идёт к корзине уже работником (клиенту — флагом)", ninja.hired == basket.worker - 1
			and (ninja.flags & NinjaCat.F_HIRED) != 0, "%d" % ninja.hired)
	ok("работник — тот же котик, что был ниндзя (голова, одёжка, «за спиной»), только шубка белая",
			Workers.LOOK_PARTS.slice(1) == NinjaCat.LOOK_PARTS.slice(1)
			and int(Workers.LOOK_PARTS[0]) != int(NinjaCat.LOOK_PARTS[0])
			and Avatar.CAT_COATS[int(Workers.LOOK_PARTS[0])]["base"] == Color.WHITE, str(Workers.LOOK_PARTS))
	ok("первая смена — даром", basket.paid_day == Game.day_number)
	# Имена не повторяются: котик на клетку правее и следующий по счёту давал тот же номер (#593).
	var twin: int = Workers.free_name(player, basket.worker - 1)
	var apart: int = posmod(basket.worker + 4, Workers.NAMES.size())
	if Workers.known_here(apart):
		apart = posmod(apart + 1, Workers.NAMES.size())
	ok("имя новому работнику — не то, что уже носит работник хозяина", twin != basket.worker - 1
			and Workers.free_name(player, apart) == apart, "%s и %s" % [basket.worker_name(), Workers.worker_name(twin)])
	_known_name_goes_last()
	# «Дымовой шаг»: в твёрдой клетке работника не рисуют — только дымок (#593).
	var state0: int = basket.state
	var wall: Vector2i = basket.cell + Vector2i(1, 0)
	var tile0: int = World.get_tile_v(wall)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	basket.state = Workplace.St.WORK
	var hidden: bool = basket.in_wall(Vector2(float(World.TILE), 8.0))
	var shown: bool = not basket.in_wall(Vector2(-float(World.TILE), 8.0))
	basket.state = state0
	World.set_tile(wall.x, wall.y, tile0)
	ok("сквозь стену работник идёт «дымовым шагом»: в камне его не рисуют, рядом — рисуют", hidden and shown,
			"в стене %s, рядом %s" % [hidden, not shown])
	ok("с первым расколдованным открылись рецепты корзины, тележки и копилки", _recipes_open())
	# Предел: у героя не больше WORKERS_PER_HERO работников.
	var extra: Array = []
	for k in Balance.WORKERS_PER_HERO:
		extra.append(_place("Basket", 14 + k))
	var said: Array = []
	for k in Balance.WORKERS_PER_HERO:
		said.append(Workers.try_hire(player, basket.global_position))
	ok("предел — %d работника: следующий убегает" % Balance.WORKERS_PER_HERO,
			Workers.count_of(player) == Balance.WORKERS_PER_HERO and String(said[said.size() - 1]).contains("уже")
			and (extra[extra.size() - 1] as Workplace).worker == 0, "%d · %s" % [Workers.count_of(player), str(said[said.size() - 1])])
	for m in extra:
		(m as Workplace).worker = 0
		remove_machine((m as Workplace).cell)
	Game.workers_waiting.clear()
	ok("лишние места сняты: работник один", Workers.count_of(player) == 1)
	# Котик не остался — герою говорят, чего не хватило.
	ok("все свои места заняты — так и сказано", Tr.shown(String(Workers.hire(player, basket.global_position)["text"]))
			== Workers.NOTE_BUSY)
	var spare: Workplace = _place("Basket", 14) as Workplace
	var far: Vector2 = basket.global_position + Vector2(float((Balance.WORKER_HIRE_CELLS + 20) * World.TILE), 0.0)
	var res: Dictionary = Workers.hire(player, far)
	ok("свободное место дальше %d клеток — так и сказано, котик не нанят" % Balance.WORKER_HIRE_CELLS,
			Tr.shown(String(res["text"])) == Workers.NOTE_FAR and res["place"] == null and spare.worker == 0, Tr.shown(String(res["text"])))
	remove_machine(spare.cell)
	var uid0: int = basket.owner_uid
	basket.owner_uid = uid0 + 7
	ok("своих рабочих мест нет — «поставь корзину или тележку»",
			Tr.shown(String(Workers.hire(player, basket.global_position)["text"])) == Workers.NOTE_NO_PLACE)
	basket.owner_uid = uid0
	var empty: Workplace = MachineBase.create("Basket") as Workplace
	# В мире со спокойными ночами ниндзя не приходят, и котик приходит сам, на рассвете.
	var how: String = "На рассвете придёт котик" if WorldPack.calm_nights() else "отбей звёздочку"
	ok("свободное место говорит, как расколдовать: отбить звёздочку или ударить дважды",
			empty.status_line().contains("свободно") and empty.status_line().contains(how),
			empty.status_line())
	empty.free()


## Тёзок в деревне не бывает (ADR-039, правило 10): имя разведчика Уголька достаётся работнику,
## только когда остальные имена разобраны.
func _known_name_goes_last() -> void:
	var known: int = Workers.NAMES.find("Уголёк")
	var uid: int = WormPets.uid_of(player)
	var before: Array = Workers.waiting_of(uid).duplicate(true)
	var early: int = Workers.free_name(player, known)
	for i in Workers.NAMES.size():
		if i != known:
			Workers.push_waiting(uid, i, 0)
	var last: int = Workers.free_name(player, known)
	Game.workers_waiting[uid] = before
	if before.is_empty():
		Game.workers_waiting.erase(uid)
	ok("имя жителя деревни работнику достаётся последним", Workers.known_here(known) and early != known
			and last == known, "%s, потом %s" % [Workers.NAMES[early], Workers.NAMES[last]])


# ------------------------------------------------------------------ КОРЗИНА

func _basket() -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket
	await wait(2.5)
	ok("без сундука работник ждёт и говорит почему", basket.state == Workplace.St.IDLE
			and basket.why == Workplace.Why.NO_CHEST and basket.status_line().contains("сундук"), basket.status_line())
	var chest: Chest = _place("Chest", 5) as Chest
	await wait(2.5)
	ok("плодов рядом нет — ждёт, пока созреют", basket.why == Workplace.Why.NOTHING, basket.status_line())
	var fruit: int = Biomes.local_item(World.biome, IDs.I.APPLE)   # в снегу и грибном краю яблонь нет
	var tree: Plant = World.add_planted("apple", _bx + 9, _base, -1.0)
	Game._ensure_flora()
	var ti: int = World.plants.find(tree)
	Game.flora[ti] = 4
	var went: bool = await wait_until(func() -> bool: return basket.state == Workplace.St.WORK, 4.0)
	ok("яблоня с плодами в %d клетках — котик пошёл к ней" % Balance.BASKET_REACH, went
			and basket.trip_cells.x == 5, str(basket.trip_cells))
	var got: bool = await wait_until(func() -> bool: return chest_count(chest, fruit) >= 2, Balance.BASKET_EVERY + 3.0)
	ok("плоды в сундуке, на дереве их меньше", got and int(Game.flora[ti]) == 2,
			"в сундуке %d, на дереве %d" % [chest_count(chest, fruit), int(Game.flora[ti])])
	ok("счёт за смену — в подсказке и в строке по E", basket.moved == 2 and basket.logic_hint().contains("за смену 2")
			and basket.status_line().contains("За смену: 2"), basket.logic_hint())
	var all: bool = await wait_until(func() -> bool: return chest_count(chest, fruit) >= 4, Balance.BASKET_EVERY + 4.0)
	ok("вторая ходка — остальные плоды", all and int(Game.flora[ti]) == 0, "%d" % chest_count(chest, fruit))
	# Дальнее дерево корзина не трогает.
	var far: Plant = World.add_planted("apple", _bx + 4 + Balance.BASKET_REACH + 3, _base, -1.0)
	Game._ensure_flora()
	# Список растений перестроен — плоды у всех снова полные: ближнюю яблоню опустошаем.
	Game.flora[ti] = 0
	Game.flora[World.plants.find(far)] = 4
	ok("дерево дальше %d клеток корзина не видит" % Balance.BASKET_REACH, basket._ripe_plant() < 0,
			"нашла %d" % basket._ripe_plant())
	Game.flora[World.plants.find(far)] = 0


# ------------------------------------------------------------------ ЗАРПЛАТА И КОПИЛКА

func _pay() -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket
	Game.day_number += 1
	var rest: bool = await wait_until(func() -> bool: return basket.state == Workplace.St.REST, Balance.WORKER_PAY_CHECK + 2.0)
	ok("новая смена без рыбки: работник сидит и зовёт хозяина", rest and basket.why == Workplace.Why.NO_PAY
			and note_has("ждёт рыбку"), basket.status_line())
	var pail: FishPail = _place("Pail", 2) as FishPail
	ok("копилка пустая, хозяин — герой", pail != null and pail.fish == 0 and pail.mine(player))
	player._pail_put(pail)
	ok("E у копилки кладёт %d рыбок" % Balance.PAIL_STEP, pail.fish == Balance.PAIL_STEP and note_has("В копилку"),
			"%d" % pail.fish)
	var paid: bool = await wait_until(func() -> bool: return basket.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 2.0)
	ok("работник взял рыбку за смену и вернулся к работе", paid and pail.fish == Balance.PAIL_STEP - Balance.WORKER_PAY
			and basket.state != Workplace.St.REST, "в копилке %d" % pail.fish)
	ok("подсказка копилки считает смены", pail.logic_hint().contains("на %s" % FishPail.shifts(
			int(pail.fish / Balance.WORKER_PAY))) and FishPail.shifts(1) == "1 смену" and FishPail.shifts(3) == "3 смены"
			and FishPail.shifts(12) == "12 смен" and FishPail.fishes(21) == "21 рыбка", pail.logic_hint())
	# Чужая копилка: не открыть и не кормит.
	pail.owner_uid = WormPets.uid_of(player) + 7
	var fish0: int = pail.fish
	player._pail_put(pail)
	ok("чужую копилку не открыть", pail.fish == fish0 and note_has("Это копилка"))
	ok("и чужих работников оно не кормит", basket.linked_pail() == null)
	pail.owner_uid = WormPets.uid_of(player)


# ------------------------------------------------------------------ ТЕЛЕЖКА

func _cart() -> void:
	var src: Chest = _place("Chest", 11) as Chest
	var cart: WorkCart = _place("Cart", 12, 0) as WorkCart
	var dst: Chest = _place("Chest", 15) as Chest
	src.receive_item(IDs.I.COAL, 6)
	ok("тележка смотрит вправо: сундук за спиной — источник", cart.source() == src)
	ok("тележке нужен свой работник", Workers.try_hire(player, cart.global_position).contains("остался работать")
			and cart.worker > 0)
	var first: bool = await wait_until(func() -> bool: return chest_count(dst, IDs.I.COAL) == Balance.CART_LOAD, 6.0)
	ok("ходка: %d предмета из сундука за спиной — в сундук впереди" % Balance.CART_LOAD, first
			and chest_count(src, IDs.I.COAL) == 6 - Balance.CART_LOAD and cart.trip_cells == Vector2i(3, 0),
			"впереди %d, сзади %d" % [chest_count(dst, IDs.I.COAL), chest_count(src, IDs.I.COAL)])
	ok("ходка тем дольше, чем дальше везти", is_equal_approx(cart._trip, Balance.CART_BASE + Balance.CART_PER_CELL * 3.0),
			"%.1f с" % cart._trip)
	var rest: bool = await wait_until(func() -> bool: return chest_count(dst, IDs.I.COAL) == 6, 9.0)
	ok("вторая ходка довозит остаток, счёт за смену — 6", rest and cart.moved == 6, "%d" % cart.moved)
	await wait_until(func() -> bool: return cart.state == Workplace.St.IDLE, 5.0)
	await wait(1.5)
	ok("сундук пуст — ждёт: нечего нести", cart.why == Workplace.Why.NOTHING, cart.status_line())
	# Сундук впереди полон — так и говорит: узкое место видно.
	var over: int = Workplace.stow(dst, IDs.I.STONE, 100000)
	ok("сундук набит под крышку: стопки не выше предела", over > 0 and not Workplace.chest_room(dst, IDs.I.FLOWER)
			and dst.slots[1].count == DB.item_max_stack(IDs.I.STONE), "не влезло %d" % over)
	src.receive_item(IDs.I.FLOWER, 2)
	await wait(2.5)
	ok("сундук впереди полон — ждёт и говорит почему", cart.why == Workplace.Why.CHEST_FULL
			and cart.status_line().contains("полон") and chest_count(src, IDs.I.FLOWER) == 2, cart.status_line())
	for s in dst.slots:
		s.take(s.count)
	for s in src.slots:
		s.take(s.count)
	# Приёмник решает, что нести: кормушка берёт только лакомства.
	remove_machine(dst.cell)
	var feeder: WormFeeder = _place("WormFeeder", 15) as WormFeeder
	src.receive_item(IDs.I.STONE, 5)
	src.receive_item(IDs.I.CHERRY, 3)
	ok("из камня и вишен кормушке подходят только вишни", WorkCart.pick(src, feeder) == IDs.I.CHERRY)
	var fed: bool = await wait_until(func() -> bool: return feeder.food() == 3, 8.0)
	ok("тележка довезла вишни в кормушку, камень остался", fed and chest_count(src, IDs.I.STONE) == 5
			and chest_count(src, IDs.I.CHERRY) == 0, "в кормушке %d" % feeder.food())
	remove_machine(src.cell)
	await wait_until(func() -> bool: return cart.state == Workplace.St.IDLE, 5.0)
	await wait(1.5)
	ok("нет сундука за спиной — ждёт и говорит почему", cart.why == Workplace.Why.NO_SOURCE
			and cart.status_line().contains("за спиной"), cart.status_line())


# ------------------------------------------------------------------ НОЧЬ И ПЕРЕЕЗД

func _night_and_move() -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket
	var cart: WorkCart = World.machines.get(Vector2i(_bx + 12, _row)) as WorkCart
	Game.time_of_day = 0.8
	var asleep: bool = await wait_until(func() -> bool:
		return basket.state == Workplace.St.SLEEP and cart.state == Workplace.St.SLEEP, 3.0)
	ok("ночью работники спят", asleep and basket.status_line().contains("спит"), basket.status_line())
	Game.time_of_day = 0.3
	var awake: bool = await wait_until(func() -> bool: return basket.state != Workplace.St.SLEEP, 3.0)
	ok("утром той же смены — снова за работу без новой рыбки", awake and basket.state != Workplace.St.REST)
	var who: String = basket.worker_name()
	var paid: int = basket.paid_day
	basket.dismantle()
	await wait(0.2)
	ok("своё место снято: работник ждёт новое", Game.workers_waiting.has(WormPets.uid_of(player)) and note_has("подождёт"))
	var kept = Game.save_state().get("workers_waiting", {})
	ok("ждущий работник пишется в сохранение (очередью: ждать могут и двое)", kept is Dictionary
			and (kept as Dictionary).has(WormPets.uid_of(player)) and (kept[WormPets.uid_of(player)] as Array).size() == 1
			and int(kept[WormPets.uid_of(player)][0][1]) == paid, str(kept))
	# Старый файл: у хозяина одна запись [имя, смена] — читается как очередь из одного.
	var old_file: Dictionary = Game.save_state()
	old_file["workers_waiting"] = {WormPets.uid_of(player): [3, paid]}
	var keep_waiting: Dictionary = Game.workers_waiting.duplicate(true)
	Game.load_state(old_file)
	ok("сохранение прежнего вида (одна запись на хозяина) читается", Workers.waiting_of(WormPets.uid_of(player)) == [[3, paid]],
			str(Game.workers_waiting))
	Game.workers_waiting = keep_waiting
	var again: WorkBasket = _place("Basket", 4) as WorkBasket
	ok("поставил новую корзину — тот же котик переехал", again.worker > 0 and again.worker_name() == who
			and again.paid_day == paid and Game.workers_waiting.is_empty(), again.worker_name())


# ------------------------------------------------------------------ ПОДСКАЗКИ

## Цель E у рабочего места — своя: E гладит работника и говорит, чем он занят; удержание
## место не снимает. Самые длинные подсказки влезают в плашку ПК целиком.
func _hints() -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket
	player.global_position = World.cell_to_world(Vector2i(_bx + 3, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(basket.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	ok("цель E у корзины — рабочее место", String(tg.get("kind", "")) == Player.ET_WORKPLACE and tg.get("node") == basket,
			String(tg.get("kind", "")))
	ok("подсказка: имя работника и [X] — забрать", String(UI.hud.hint_text).begins_with("[E] — %s" % basket.worker_name())
			and String(UI.hud.hint_text).ends_with("[X] — забрать"), "«%s»" % UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.25)
	ok("E гладит своего работника и говорит, чем он занят", basket._pet_t > 0.0 and note_has(basket.worker_name()))
	await wait(Player.DISMANTLE_HOLD + 0.5)
	release(KEY_E)
	await wait(0.2)
	ok("удержание E место не снимает — работник не съедет случайно", World.machines.get(Vector2i(_bx + 4, _row)) == basket
			and basket.worker > 0)
	aim(player.global_position + Vector2(0.0, -60.0))
	# Длина: самое длинное имя, самый большой счёт, самые длинные причины.
	var longest: int = 0
	for i in Workers.NAMES.size():
		if Workers.NAMES[i].length() > Workers.NAMES[longest].length():
			longest = i
	var worst: Array[String] = []
	var cart: WorkCart = MachineBase.create("Cart") as WorkCart
	worst.append(cart.logic_hint())
	cart.worker = longest + 1
	cart.moved = 9999
	for st in [Workplace.St.WORK, Workplace.St.REST, Workplace.St.SLEEP]:
		cart.state = int(st)
		worst.append(cart.logic_hint())
	cart.state = Workplace.St.IDLE
	for w in [Workplace.Why.NO_CHEST, Workplace.Why.CHEST_FULL, Workplace.Why.NO_TARGET, Workplace.Why.NO_SOURCE,
			Workplace.Why.NOTHING, Workplace.Why.DONE, Workplace.Why.LOCKED]:
		cart.why = int(w)
		worst.append(cart.logic_hint())
	cart.free()
	var twin: WorkBasket = MachineBase.create("Basket") as WorkBasket
	worst.append(twin.logic_hint())
	twin.worker = longest + 1
	twin.state = Workplace.St.IDLE
	twin.why = Workplace.Why.NOTHING
	worst.append(twin.logic_hint())
	twin.free()
	# Носильщик у ящика заказа (ADR-007, этап 2): самое длинное имя, все причины.
	var crate: OrderBox = MachineBase.create("OrderBox") as OrderBox
	var carrier: WorkCarrier = crate.carrier
	worst.append(carrier.logic_hint())
	carrier.worker = longest + 1
	carrier.moved = 9999
	for st in [Workplace.St.WORK, Workplace.St.REST, Workplace.St.SLEEP]:
		carrier.state = int(st)
		worst.append(carrier.logic_hint())
	carrier.state = Workplace.St.IDLE
	for w in [Workplace.Why.NOTHING, Workplace.Why.DONE]:
		carrier.why = int(w)
		worst.append(carrier.logic_hint())
	crate.free()
	var pail: FishPail = World.machines.get(Vector2i(_bx + 2, _row)) as FishPail
	var fish0: int = pail.fish
	for n in [Balance.PAIL_CAP - 1, Balance.PAIL_CAP]:
		pail.fish = int(n)
		worst.append(pail.logic_hint())
	pail.fish = fish0
	# Копилка хозяина, у которого работников нет: «работников нет». (Копилки одного хозяина —
	# общая казна, поэтому «своя» копилка вдали от работников считает их всех — сценарий treasury.)
	var lone: FishPail = MachineBase.create("Pail") as FishPail
	lone.cell = Vector2i(2, 2)
	lone.owner_uid = WormPets.uid_of(player) + 7
	lone.fish = Balance.PAIL_CAP - 1
	worst.append(lone.logic_hint())
	ok("копилка хозяина без работников так и говорит", lone.logic_hint().contains("работников нет")
			and lone.lasts_line(5).contains("Работников в зоне копилок пока нет"), lone.logic_hint())
	lone.free()
	var cut: Array[String] = []
	for h in worst:
		var full: String = h + " · [X] — забрать"
		if UI.hud._fit_text(full, UI.FONT["body"], 584.0) != full:
			cut.append(full)
	ok("подсказки хозяйства (%d) влезают в плашку ПК целиком" % worst.size(), cut.is_empty(), " | ".join(cut))


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket
	var pail: FishPail = World.machines.get(Vector2i(_bx + 2, _row)) as FishPail
	basket.moved = 7
	basket.trip_cells = Vector2i(-5, 1)
	var twin: WorkBasket = MachineBase.create("Basket") as WorkBasket
	var used: int = twin.apply_net_state(basket.net_state())
	ok("запись сети корзины читается обратно", used == basket.net_state().size() and twin.worker == basket.worker
			and twin.state == basket.state and twin.moved == 7 and twin.trip_cells == Vector2i(-5, 1)
			and twin.owner_uid == Chest.owner_tag(basket.owner_uid), "прочитано %d из %d" % [used, basket.net_state().size()])
	twin.free()
	var p2: FishPail = MachineBase.create("Pail") as FishPail
	p2.apply_net_state(pail.net_state())
	ok("запись сети копилки — рыбки и хозяин", p2.fish == pail.fish and p2.owner_uid == Chest.owner_tag(pail.owner_uid),
			"%d" % p2.fish)
	p2.free()
	var b3: WorkBasket = MachineBase.create("Basket") as WorkBasket
	b3.load_state(basket.save_state())
	ok("сохранение помнит работника, хозяина и смену оплаты", b3.worker == basket.worker and b3.owner_uid == basket.owner_uid
			and b3.paid_day == basket.paid_day and b3.moved == 7)
	b3.free()
	var p3: FishPail = MachineBase.create("Pail") as FishPail
	p3.load_state(pail.save_state())
	ok("сохранение помнит рыбки в копилке", p3.fish == pail.fish and p3.owner_uid == pail.owner_uid)
	p3.free()
	var before: int = pail.fish
	ok("слишком большой вклад отклонён целиком", not pail.deposit(player, 250) and pail.fish == before)


func _cleanup() -> void:
	for dx in [2, 4, 5, 11, 12, 15]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(Vector2i(_bx + dx, _row))
	Game.workers_waiting.clear()
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
