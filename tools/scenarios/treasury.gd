extends ScenarioBase
## Хозяйство: общая казна (docs/workers.md § 2). Владелец, декабрь 2026: «не нравится, что для
## каждого кота своя копилка: пусть будет общая, а у копилки — своя зона действия; поставлю
## копилки по всей поверхности — и котики берут работу везде».
##  * копилки одного хозяина — одна казна: место стоит в зоне пустой копилки, рыбки лежат в
##    дальней — работник получает рыбку за смену из дальней;
##  * «на сколько смен» у всех копилок хозяина одно; положил рыбки — строка называет казну;
##  * чужая копилка в казну не входит;
##  * место вне зон копилок так и говорит, работники туда за делом не ходят; поставил
##    копилку рядом — ходят; копилок нет вовсе — места их не просят (первая смена даром);
##  * расколдованный котик нанимается на место в зоне, а не на ближнее вне зон; работник,
##    оставшийся на месте вне зон без рыбки, уходит на свободное место в зоне;
##  * за делом работник идёт до WORKER_SWITCH_CELLS клеток (было 40);
##  * выручка — тоже в казну: копилка рядом полна — остаток ложится в другую копилку хозяина;
##    улов рыбака делится без лишней рыбки (прежде при почти полной копилке хозяин получал
##    весь улов сверх положенного в неё);
##  * зона течёт по клеткам («радиус есть, но он идёт по клеткам»): по прямому коридору —
##    ровно reach() шагов; глухая стена зону не пускает, обход стоит шагов, дверь — пускает;
##    пробил стену — зона потекла дальше сразу;
##  * копилку можно вырастить («прокачать, чтоб увеличить радиус»): копилка в лапе и E по
##    стоящей — уровень выше, зона шире; снял — вложенные копилки вернулись; уровень помнят
##    сохранение и запись сети;
##  * зона на экране не висит («видеть не всегда, чтоб не мешала»): она видна с копилкой в
##    лапе, пока курсор на копилке и у только что поставленной;
##  * доска хозяйства: в разделе копилок — вся казна.

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
## Зона новой копилки, шагов.
var _r: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	_r = FishPail.reach_of(1)
	# Зона течёт по клеткам, а за площадкой базы рельеф свой: ряд, где стоят постройки
	# сценария, расчищаем на всю длину — иначе холм посреди ряда решал бы, что в зоне.
	for x in range(_bx + 1, _bx + Balance.WORKER_SWITCH_CELLS + 12):
		World.set_tile(x, _row, IDs.T.AIR)
	Game.farm.clear()
	Game.workers_waiting.clear()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	await wait(0.3)
	await _shared_pay()
	await _zones()
	await _bank()
	_flood_rules()
	await _grow()
	await _reach_and_view()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _basket() -> WorkBasket:
	return World.machines.get(Vector2i(_bx + 4, _row)) as WorkBasket


## Стоит ли место в зоне хоть одной копилки хозяина.
func near_zone(place: Workplace) -> bool:
	return place.linked_pail() != null


## Новая смена: работник заглядывает в копилку раз в WORKER_PAY_CHECK секунд (а пока не
## заглянул — сидит и ждёт рыбку). true — рыбку за смену получил.
func _dawn(place: Workplace) -> bool:
	Game.day_number += 1
	return await wait_until(func() -> bool: return place.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 2.0)


# ------------------------------------------------------------------ ОБЩАЯ КАЗНА

func _shared_pay() -> void:
	var basket: WorkBasket = _place("Basket", 4) as WorkBasket
	_place("Chest", 5)
	var near: FishPail = _place("Pail", 2) as FishPail
	var far: FishPail = _place("Pail", 4 + _r * 3) as FishPail
	basket.hire(player, 3)
	far.fish = 5
	await wait(0.3)
	ok("корзина стоит в зоне ближней копилки, дальняя её не накрывает", near.covers(basket.cell) and not far.covers(basket.cell)
			and basket.linked_pail() == near and FishPail.treasury(_uid) == 5 and FishPail.of_owner(_uid).size() == 2,
			"казна %d" % FishPail.treasury(_uid))
	var from_far: bool = await _dawn(basket)
	await wait(0.2)
	ok("ближняя копилка пуста, рыбки — в дальней: работник получил рыбку из общей казны", from_far
			and basket.state != Workplace.St.REST and near.fish == 0 and far.fish == 4, "в дальней %d" % far.fish)
	ok("«на сколько смен» у копилок хозяина одно — по всей казне", near.logic_hint().ends_with("на %s" % FishPail.shifts(4))
			and far.logic_hint().ends_with("на %s" % FishPail.shifts(4)) and near.shifts_left(near.fish) == 4,
			"%s | %s" % [near.logic_hint(), far.logic_hint()])
	ok("положил рыбки — строка называет казну: копилки общие", near.lasts_line(near.fish + 5).contains("В казне %s: копилки общие" % FishPail.fishes(9))
			and near.lasts_line(near.fish + 5).contains("на %s" % FishPail.shifts(9)), near.lasts_line(near.fish + 5))
	var board: Dictionary = FarmBoard._pails([near, far], 1)
	ok("доска хозяйства: в разделе копилок — вся казна, «?» нет", String(board["note"]) == "общая казна: %s" % FishPail.fishes(4)
			and int((board["rows"] as Array)[0]["mark"]) == FarmBoard.Mark.OK, str(board["note"]))
	# Рыбки из ближней — раньше, чем из дальней.
	near.fish = 2
	var from_near: bool = await _dawn(basket)
	ok("в ближней копилке рыбки есть — работник берёт из неё", from_near and near.fish == 1 and far.fish == 4,
			"ближняя %d, дальняя %d" % [near.fish, far.fish])
	# Чужая копилка в казну не входит.
	near.fish = 0
	far.owner_uid = _uid + 7
	UI.hud.clear_notes()
	var from_alien: bool = await _dawn(basket)
	ok("чужая копилка — не казна: работник ждёт рыбку и зовёт хозяина", not from_alien and basket.state == Workplace.St.REST
			and far.fish == 4 and FishPail.treasury(_uid) == 0 and note_has("ждёт рыбку"), "казна %d, в чужой %d" % [
			FishPail.treasury(_uid), far.fish])
	far.owner_uid = _uid
	var paid: bool = await wait_until(func() -> bool: return basket.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 2.0)
	ok("копилка снова своя — рыбка нашлась", paid and far.fish == 3)


# ------------------------------------------------------------------ ЗОНЫ

func _zones() -> void:
	var basket: WorkBasket = _basket()
	# Свободная тележка между зонами двух копилок: сундук сзади, сундук впереди — всё на месте,
	# кроме копилки.
	var gap: int = 4 + _r * 3 - _r - 4
	_place("Chest", gap - 1)
	var lost: WorkCart = _place("Cart", gap) as WorkCart
	_place("Chest", gap + 1)
	await wait(0.3)
	var hint: String = lost.logic_hint() + HUD.HINT_PICKUP_TAIL
	ok("место вне зон копилок так и говорит — и подсказка влезает в плашку", lost.linked_pail() == null and lost.setup_problem() == ""
			and lost.pail_problem() == "вне зон копилок" and lost.logic_hint().begins_with("Тележка: вне зон копилок")
			and lost.status_line().contains("вне зон копилок")
			and UI.hud._fit_text(hint, UI.FONT["body"], 584.0) == hint, lost.logic_hint())
	var row: Dictionary = {}
	for r in FarmBoard._workers([lost], 1, 4)["rows"]:
		row = r
	ok("доска хозяйства говорит то же и зовёт хозяина: «?»", String(row.get("text", "")).begins_with("вне зон копилок: поставь копилку ближе или открой к ней проход")
			and int(row.get("mark", -1)) == FarmBoard.Mark.ASK, str(row.get("text", "")))
	ok("работники за делом туда не ходят", not Workers._open_places(basket).has(lost))
	# Наём: свободных мест два — тележка вне зон (под боком) и корзина в зоне (дальше). Котик,
	# расколдованный у тележки, идёт в зону: там есть чем платить.
	var spare: WorkBasket = _place("Basket", 7) as WorkBasket
	await wait(0.2)
	ok("расколдованный котик нанимается на место в зоне, даже если место вне зон ближе", near_zone(spare)
			and Workers.free_place(player, World.cell_to_world(lost.cell)) == spare)
	# Работник оказался на месте вне зон (после обновления или когда сняли копилку) и рыбку за
	# смену не получил: уходит на свободное место в зоне и получает её там.
	UI.hud.clear_notes()
	lost.hire(player, 6)
	var who: String = lost.worker_name()
	lost.paid_day = Game.day_number - 1
	var left: bool = await wait_until(func() -> bool: return lost.worker <= 0 and spare.worker > 0, Balance.WORKER_PAY_CHECK + 2.0)
	var paid_there: bool = await wait_until(func() -> bool: return spare.paid_day == Game.day_number, Balance.WORKER_PAY_CHECK + 2.0)
	ok("работник с места вне зон уходит на свободное место в зоне и получает рыбку там", left and paid_there
			and spare.worker_name() == who and note_has("%s ушёл: тележка стоит вне зон копилок" % who),
			"ушёл %s, получил %s" % [str(left), str(paid_there)])
	spare.worker = 0
	remove_machine(spare.cell)
	await wait(0.2)
	var pail: FishPail = _place("Pail", gap - 3) as FishPail
	await wait(0.3)
	ok("поставил копилку рядом — место в хозяйстве: работник может прийти", lost.pail_problem() == ""
			and Workers._open_places(basket).has(lost) and lost.logic_hint().begins_with("Тележка ждёт работника"), lost.logic_hint())
	remove_machine(pail.cell)
	# Копилок нет вовсе: места их не просят — первая смена расколдованного даром.
	var kept: Array = []
	for p in FishPail.of_owner(_uid):
		kept.append([(p as FishPail).cell, (p as FishPail).fish])
		remove_machine((p as FishPail).cell)
	await wait(0.2)
	ok("копилок у хозяина нет — свободное место их не просит", FishPail.of_owner(_uid).is_empty() and lost.pail_problem() == ""
			and Workers._open_places(basket).has(lost), lost.logic_hint())
	for k in kept:
		var back: FishPail = put_machine("Pail", k[0], 0) as FishPail
		back.stamp(player)
		back.fish = int(k[1])
	for dx in [gap - 1, gap, gap + 1]:
		remove_machine(Vector2i(_bx + dx, _row))
	await wait(0.2)


# ------------------------------------------------------------------ ВЫРУЧКА В КАЗНУ

func _bank() -> void:
	var near: FishPail = World.machines.get(Vector2i(_bx + 2, _row)) as FishPail
	var far: FishPail = World.machines.get(Vector2i(_bx + 4 + _r * 3, _row)) as FishPail
	var cap: int = Balance.PAIL_CAP
	near.fish = cap - 1
	far.fish = 0
	var banked: int = FishPail.bank(near, _uid, 3)
	ok("выручка — в казну: копилка рядом полна — остаток ложится в другую копилку хозяина", banked == 3 and near.fish == cap
			and far.fish == 2 and FishPail.room_of(_uid) == cap - 2, "легло %d: ближняя %d, дальняя %d" % [banked, near.fish, far.fish])
	ok("место вне зон копилок в казну не кладёт", FishPail.bank(null, _uid, 3) == 0 and far.fish == 2
			and FishPail.zone_of(near.cell + Vector2i(_r + 1, 0), _uid) == null
			and FishPail.zone_of(near.cell + Vector2i(_r, 0), _uid) == near)
	# Рыбак с уловом в две рыбки, а в казне места на одну: одна легла, вторая — хозяину.
	far.fish = cap - 1
	var rod: WorkRod = _place("Rod", 6) as WorkRod
	await wait(0.2)
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	rod._carry = 2
	rod._finish_trip()
	var got: int = Profile.read_fish() - f0
	Game.fish_in_scenario = false
	ok("улов рыбака: что влезло — в казну, остаток — хозяину, без лишней рыбки", rod.linked_pail() == near and near.fish == cap
			and far.fish == cap and got == 1, "ближняя %d, дальняя %d, хозяину %d" % [near.fish, far.fish, got])
	ok("казна полна — у нескольких копилок это «копилки полны»", FishPail.room_of(_uid) == 0
			and FishPail.full_text(_uid) == "копилки полны" and FishPail.full_text(_uid + 7) == "копилка полна",
			FishPail.full_text(_uid))
	remove_machine(rod.cell)
	near.fish = 0
	far.fish = 3
	await wait(0.2)


# ------------------------------------------------------------------ ЗОНА ТЕЧЁТ ПО КЛЕТКАМ

func _flood_rules() -> void:
	var near: FishPail = World.machines.get(Vector2i(_bx + 2, _row)) as FishPail
	ok("по прямому коридору зона — ровно %s от копилки" % FishPail.steps_text(_r), near.reach() == _r
			and near.covers(near.cell + Vector2i(_r, 0)) and not near.covers(near.cell + Vector2i(_r + 1, 0))
			and int(near.zone()[near.cell + Vector2i(_r, 0)]) == _r and int(near.zone()[near.cell]) == 0)
	# Глухой карман в породе под площадкой: коридор в одну клетку высотой, посреди — стена.
	var o: Vector2i = Vector2i(_bx + 4, _row + 14)
	for y in range(o.y - 3, o.y + 4):
		for x in range(o.x - 2, o.x + 14):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(o.x, o.x + 11):
		if x != o.x + 5:
			World.set_tile(x, o.y, IDs.T.AIR)
	var behind: Vector2i = Vector2i(o.x + 6, o.y)
	var dead_end: Dictionary = FishPail.flood(o, _r)
	ok("стена зону не пускает: в тупике она — пять клеток до стены", dead_end.size() == 5 and dead_end.has(Vector2i(o.x + 4, o.y))
			and not dead_end.has(behind), "клеток %d" % dead_end.size())
	# Обход над стеной: зона течёт по нему, и обход стоит шагов.
	for x in range(o.x + 4, o.x + 7):
		World.set_tile(x, o.y - 1, IDs.T.AIR)
	ok("зона обходит стену по проходу, и обход стоит шагов", int(FishPail.flood(o, 8).get(behind, -1)) == 8
			and not FishPail.flood(o, 7).has(behind), "шагов %d" % int(FishPail.flood(o, _r).get(behind, -1)))
	for x in range(o.x + 4, o.x + 7):
		World.set_tile(x, o.y - 1, IDs.T.STONE)
	# Дверь в стене зону пускает, закрыта она или открыта.
	World.set_tile(o.x + 5, o.y, IDs.T.DOOR)
	var shut: int = int(FishPail.flood(o, _r).get(behind, -1))
	World.set_tile(o.x + 5, o.y, IDs.T.DOOR_OPEN)
	var open: int = int(FishPail.flood(o, _r).get(behind, -1))
	ok("дверь зону пускает — и закрытая, и открытая", shut == 6 and open == 6, "закрытая %d, открытая %d" % [shut, open])
	# Копилка в кармане: пробил стену — зона потекла дальше в ту же секунду.
	World.set_tile(o.x + 5, o.y, IDs.T.STONE)
	var deep: FishPail = put_machine("Pail", o, 0) as FishPail
	deep.stamp(player)
	var walled: bool = deep.covers(behind)
	World.set_tile(o.x + 5, o.y, IDs.T.AIR)
	ok("копилка за стеной место не накрывает; пробил стену — накрыла сразу", not walled and deep.covers(behind)
			and FishPail.zone_of(behind, _uid) == deep)
	remove_machine(o)


# ------------------------------------------------------------------ КОПИЛКА РАСТЁТ

func _grow() -> void:
	var grown: FishPail = _place("Pail", 9) as FishPail
	var cell: Vector2i = grown.cell
	var top: int = FishPail.max_level()
	var r2: int = FishPail.reach_of(2)
	grown.fish = 17
	await wait(0.2)
	# Копилка в лапе: подсказка зовёт вложить её и говорит, на сколько вырастет зона.
	player.inv.slots[0] = ItemStack.new(IDs.I.FISH_PAIL, 2)
	player.inv.selected = 0
	var hint: String = grown.logic_hint()
	ok("копилка в лапе — подсказка: вложить её, зона станет шире", grown.level == 1
			and hint == "[E] — вложить копилку: зона %d → %s" % [_r, FishPail.steps_text(r2)]
			and UI.hud._fit_text(hint + HUD.HINT_PICKUP_TAIL, UI.FONT["body"], 584.0) == hint + HUD.HINT_PICKUP_TAIL, hint)
	UI.hud.clear_notes()
	player._pail_grow(grown)
	ok("вложил копилку — уровень выше, зона шире, копилка из рюкзака ушла", grown.level == 2 and grown.reach() == r2
			and r2 > _r and grown.covers(cell + Vector2i(r2, 0)) and not grown.covers(cell + Vector2i(r2 + 1, 0))
			and player.inv.count_of(IDs.I.FISH_PAIL) == 1 and grown.fish == 17 and note_has("Копилка выросла: уровень 2"),
			"уровень %d, зона %d, в рюкзаке %d" % [grown.level, grown.reach(), player.inv.count_of(IDs.I.FISH_PAIL)])
	for i in range(grown.level, top):
		player.inv.slots[0] = ItemStack.new(IDs.I.FISH_PAIL, 1)
		player._pail_grow(grown)
	# Больше расти некуда: копилка в лапе остаётся, подсказка и строка говорят почему.
	player.inv.slots[0] = ItemStack.new(IDs.I.FISH_PAIL, 1)
	UI.hud.clear_notes()
	player._pail_grow(grown)
	ok("выше последнего уровня копилка не растёт, и лишняя остаётся в лапе", grown.level == top
			and grown.reach() == FishPail.reach_of(top) and player.inv.count_of(IDs.I.FISH_PAIL) == 1
			and note_has("Копилка уже самая большая") and grown.logic_hint().begins_with("Копилка самая большая")
			and grown.zone_label() == "зона: %s · уровень %d" % [FishPail.steps_text(grown.reach()), top], grown.zone_label())
	# Уровень помнят запись сети (в одном байте с рыбками) и сохранение.
	var twin: FishPail = MachineBase.create("Pail") as FishPail
	var used: int = twin.apply_net_state(grown.net_state())
	var saved: FishPail = MachineBase.create("Pail") as FishPail
	saved.load_state(grown.save_state())
	ok("уровень копилки помнят запись сети и сохранение, рыбки — тоже", used == grown.net_state().size()
			and twin.level == top and twin.fish == 17 and saved.level == top and saved.fish == 17,
			"сеть: уровень %d, рыбок %d" % [twin.level, twin.fish])
	twin.free()
	saved.free()
	# Снял выросшую копилку — вернулись и вложенные.
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	UI.hud.clear_notes()
	player._try_pickup(cell)
	await wait(0.2)
	ok("снял выросшую копилку — в рюкзаке она и все вложенные", not World.machines.has(cell)
			and player.inv.count_of(IDs.I.FISH_PAIL) == top and note_has("Забрано: Копилка × %d" % top),
			"в рюкзаке %d" % player.inv.count_of(IDs.I.FISH_PAIL))
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()


# ------------------------------------------------------------------ ДАЛЬНОСТЬ И РАМКА

func _reach_and_view() -> void:
	var basket: WorkBasket = _basket()
	var near: FishPail = World.machines.get(Vector2i(_bx + 2, _row)) as FishPail
	var far: FishPail = World.machines.get(Vector2i(_bx + 4 + _r * 3, _row)) as FishPail
	# За делом — до WORKER_SWITCH_CELLS клеток (и только в зону копилки).
	var reach: int = Balance.WORKER_SWITCH_CELLS
	var at_edge: WorkBasket = _place("Basket", 4 + reach) as WorkBasket
	_place("Pail", 4 + reach + 2)
	var beyond: WorkBasket = _place("Basket", 4 + reach + 3) as WorkBasket
	await wait(0.2)
	var open: Array = Workers._open_places(basket)
	ok("за делом работник идёт до %d клеток, дальше — нет" % reach, reach >= 80 and open.has(at_edge) and not open.has(beyond)
			and beyond.pail_problem() == "", "мест %d" % open.size())
	for dx in [4 + reach, 4 + reach + 2, 4 + reach + 3]:
		remove_machine(Vector2i(_bx + dx, _row))
	# Зона на экране — только когда игрок хочет её видеть. Герой стоит у самой копилки, курсор
	# в стороне: зоны нет (зоны только что поставленных копилок к этому времени погасли).
	clear_input()
	player.global_position = World.cell_to_world(near.cell + Vector2i(1, 0))
	player.vel = Vector2.ZERO
	var aside: Vector2 = World.cell_to_world(near.cell + Vector2i(3, -2))
	aim(aside)
	await wait(FishPail.ZONE_FLASH + 0.5)
	var idle: Array = [near._zone_on, far._zone_on]
	# Курсор на копилке — её зона; не сразу: курсор, проведённый мимо, её не зажигает.
	aim(World.cell_to_world(near.cell))
	await wait(FishPail.ZONE_DWELL + 0.3)
	var hovered: Array = [near._zone_on, far._zone_on]
	aim(aside)
	await wait(0.4)
	var lingers: bool = near._zone_on
	await wait(FishPail.ZONE_LINGER + 0.3)
	var gone: Array = [near._zone_on, far._zone_on]
	ok("зона копилки на экране не висит: она видна, пока курсор на копилке и чуть после", idle == [false, false]
			and hovered == [true, false] and lingers and gone == [false, false],
			"%s %s %s %s" % [str(idle), str(hovered), str(lingers), str(gone)])
	# Копилка в лапе — зоны у всех своих копилок (видно, куда ставить следующую); у чужой — нет.
	player.inv.slots[0] = ItemStack.new(IDs.I.FISH_PAIL, 1)
	player.inv.selected = 0
	await wait(0.3)
	var in_paw: Array = [near._zone_on, far._zone_on]
	far.owner_uid = _uid + 7
	await wait(0.3)
	var alien: Array = [near._zone_on, far._zone_on]
	far.owner_uid = _uid
	player.inv.slots[0] = ItemStack.new()
	await wait(0.3)
	ok("с копилкой в лапе горят зоны всех своих копилок, убрал её — гаснут", in_paw == [true, true]
			and alien == [true, false] and not near._zone_on and not far._zone_on, "%s %s" % [str(in_paw), str(alien)])
	# Поставил копилку — её зона видна несколько секунд и гаснет сама.
	var fresh: FishPail = _place("Pail", 8) as FishPail
	await wait(0.2)
	var flashed: bool = fresh._zone_on
	await wait(FishPail.ZONE_FLASH + 0.3)
	ok("только что поставленная копилка показывает свою зону и сама её гасит", flashed and not fresh._zone_on)
	remove_machine(fresh.cell)
	clear_input()
	var howto: String = " ".join(ItemNotes.howto(IDs.I.FISH_PAIL))
	ok("в подсказке предмета — зона по клеткам, общая казна, как зону увидеть и как вырастить", ItemNotes.howto(IDs.I.FISH_PAIL).size() == 4
			and howto.contains("общая казна") and howto.contains("Зона копилки — %d шагов по клеткам" % _r)
			and howto.contains("курсор на копилке или тап") and howto.contains("зона шире"), howto)


func _cleanup() -> void:
	for m in World.machines.values().duplicate():
		if m == null or not is_instance_valid(m):
			continue
		if m is FishPail or m is Workplace or (m is Chest and (m as Chest).cell.y == _row and (m as Chest).cell.x > _bx):
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(m.cell)
	Game.workers_waiting.erase(_uid)
	Game.farm.clear()
	Game.fish_in_scenario = true
	player.invuln = 0.0
	clear_input()
