extends ScenarioBase
## Хозяйство: работники сами берут работу, сундук — любой рядом, ходят по дороге
## (docs/workers.md § 2; плейтест владельца, декабрь 2026: «два кота стоят и ничего не
## делают, хотя я рядом поставил удочку», «ходит сквозь стену», «непонятно, какой котик что
## делает»).
##  * у места нет дела — работник сам уходит на свободное место хозяина, где оно есть; смена,
##    за которую он получил рыбку, идёт с ним; свободное место говорит «ждёт работника», а не
##    «ждёт котика-ниндзя»;
##  * место, где дело заждалось, забирает работника у занятого после ходки — когда тот отстоял
##    вахту (WORKER_WATCH): один котик на два места ходит между ними, а не после каждой ходки;
##  * дорога в счёт: из двух свободных мест работник берёт ближнее, если дальнее ждёт ненамного
##    дольше;
##  * сторож поста не бросает и на дневную работу не ходит;
##  * сняли место с работником — он переходит на свободное; некуда — ждёт, и ждать могут двое;
##  * сундук — любой не дальше WORK_CHEST_CELLS клеток: ближний полон — плоды идут в следующий;
##    верстак берёт припасы из нескольких сундуков и ящика запроса;
##  * дорога (WorkerPath): по полу, на уступ, через дверь; котик на дороге не стоит в стене;
##    замуровано — «дымовой шаг», как раньше;
##  * курсор на стоящем работнике — это его рабочее место; над работником подпись, чего он ждёт;
##  * список рабочих мест помнится: постройки мира не перебираются на каждый вопрос.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _tree: Plant = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	await wait(0.3)
	await _any_job()
	await _fair()
	await _near_first()
	_guard_stays()
	await _pickup_moves()
	await _chests()
	await _paths()
	_aim_and_labels()
	await _places_list()
	_cleanup()
	finish()


func _at(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _at(dx), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Снять постройки в клетках коридора (без разбора: работники никуда не переходят).
func _wipe(dxs: Array) -> void:
	for dx in dxs:
		var m = World.machines.get(_at(int(dx)))
		if m is Workplace:
			(m as Workplace).worker = 0
		remove_machine(_at(int(dx)))


func _fruit(n: int) -> void:
	Game._ensure_flora()
	for i in World.plants.size():
		Game.flora[i] = n if World.plants[i] == _tree else 0


# ------------------------------------------------------------------ ЛЮБАЯ РАБОТА

func _any_job() -> void:
	var idle: WorkBasket = _place("Basket", 2) as WorkBasket
	idle.hire(player, 5)
	var who: String = idle.worker_name()
	var paid: int = idle.paid_day
	await wait(1.6)
	ok("у корзины без сундука дела нет — работник ждёт", idle.state == Workplace.St.IDLE
			and idle.why == Workplace.Why.NO_CHEST and idle.work_why() == Workplace.Why.NO_CHEST, idle.status_line())
	ok("над ждущим работником подпись — чего он ждёт", idle.why_short() == "нет сундука", idle.why_short())
	# Рядом появилось место с делом: корзина с сундуком и яблоней.
	var busy: WorkBasket = _place("Basket", 12) as WorkBasket
	var chest: Chest = _place("Chest", 13) as Chest
	_tree = World.add_planted("apple", _bx + 15, _base, -1.0)
	_fruit(4)
	ok("у свободной корзины с сундуком и яблоней дело есть", busy.worker == 0 and busy.work_why() == Workplace.Why.NONE)
	ok("свободное место хозяина с работниками ждёт работника, а не нового ниндзя",
			busy.logic_hint() == "Корзина ждёт работника" and busy.status_line().contains("придёт сам"), busy.logic_hint())
	var moved: bool = await wait_until(func() -> bool: return busy.worker > 0, Balance.WORKER_SWITCH_WAIT + 4.0)
	ok("работник сам ушёл туда, где есть дело: прежнее место свободно", moved and idle.worker == 0
			and idle.state == Workplace.St.EMPTY and busy.worker_name() == who, "%s → %s" % [who, busy.worker_name()])
	ok("смена, за которую он получил рыбку, идёт с ним", busy.paid_day == paid, "%d / %d" % [busy.paid_day, paid])
	ok("к новому месту он идёт по дороге — клетка за %.2f с" % Balance.WORKER_STEP, busy.state == Workplace.St.COME
			and busy.trip_cells == Vector2i(-10, 0) and is_equal_approx(busy._trip, 10.0 * Balance.WORKER_STEP)
			and busy.why_short() == "иду работать", "%s, %.2f с" % [str(busy.trip_cells), busy._trip])
	ok("пока идёт — он уже на полпути, а не у места", busy.worker_spot()["at"].x < Workplace.HOME.x - 16.0
			and bool(busy.worker_spot()["walk"]) and not bool(busy.worker_spot()["smoke"]), str(busy.worker_spot()))
	var got: bool = await wait_until(func() -> bool: return chest_count(chest, IDs.I.APPLE) >= 2,
			10.0 * Balance.WORKER_STEP + Balance.BASKET_EVERY + 4.0)
	ok("дошёл и взялся за дело: плоды в сундуке", got and busy.moved >= 2, "яблок %d" % chest_count(chest, IDs.I.APPLE))
	ok("оставленное место говорит, чего ему не хватает", idle.logic_hint() == "Корзина: поставь сундук рядом", idle.logic_hint())
	# Дело кончилось и тут: плодов нет — работник остаётся (идти некуда), и так и говорит.
	_fruit(0)
	await wait_until(func() -> bool: return busy.state == Workplace.St.IDLE and busy.why == Workplace.Why.NOTHING,
			Balance.BASKET_EVERY + 3.0)
	await wait(Balance.WORKER_SWITCH_WAIT + 1.5)
	ok("дела нет нигде — работник ждёт на месте: «плоды зреют»", busy.worker > 0 and idle.worker == 0
			and busy.why_short() == "плоды зреют", busy.why_short())
	_wipe([2, 12, 13])


# ------------------------------------------------------------------ ОДИН КОТИК НА ДВА МЕСТА

func _fair() -> void:
	var src1: Chest = _place("Chest", 2) as Chest
	var cart1: WorkCart = _place("Cart", 3, 0) as WorkCart
	var dst1: Chest = _place("Chest", 6) as Chest
	var src2: Chest = _place("Chest", 9) as Chest
	var cart2: WorkCart = _place("Cart", 10, 0) as WorkCart
	var dst2: Chest = _place("Chest", 13) as Chest
	Workplace.stow(src1, IDs.I.STONE, 60)
	Workplace.stow(src2, IDs.I.COAL, 60)
	cart1.hire(player, 7)
	var who: String = cart1.worker_name()
	var first: bool = await wait_until(func() -> bool: return chest_count(dst1, IDs.I.STONE) >= Balance.CART_LOAD, 8.0)
	ok("работник один, дело есть у обеих тележек: начал с первой", first and cart2.worker == 0)
	await wait(2.2)
	ok("у свободной тележки дело ждёт — счёт идёт", cart2.want_time() >= 2.0 and cart2.work_why() == Workplace.Why.NONE,
			"%.1f с" % cart2.want_time())
	ok("пока дело ждёт меньше %d с, работник не уходит" % int(Balance.WORKER_FAIR_WAIT), cart1.worker > 0)
	# Дело у второй заждалось, но вахту у первой работник не отстоял: ещё ходка — и он тут же.
	cart2._want_t = Balance.WORKER_FAIR_WAIT
	var moved0: int = cart1.moved
	await wait_until(func() -> bool: return cart1.moved > moved0, 9.0)
	await wait(0.3)
	ok("вахта не отстояна — работник остаётся, хотя у второй дело заждалось", cart1.worker > 0 and cart2.worker == 0
			and cart1.moved > moved0 and cart1.watch_time() < Balance.WORKER_WATCH,
			"на месте %.1f с из %d, у второй ждут %.1f с" % [cart1.watch_time(), int(Balance.WORKER_WATCH), cart2.want_time()])
	# Вахта отстояна: после ходки работник идёт ко второй.
	cart1._watch_t = Balance.WORKER_WATCH
	var went: bool = await wait_until(func() -> bool: return cart2.worker > 0, 9.0)
	ok("вахта отстояна, дело заждалось — после ходки работник перешёл ко второй тележке", went and cart1.worker == 0
			and cart2.worker_name() == who and cart1.moved >= Balance.CART_LOAD, "%s, у первой %d" % [cart2.worker_name(), cart1.moved])
	ok("вахта на новом месте — с нуля: дорога не в счёт", cart2.watch_time() < 1.0, "%.1f с" % cart2.watch_time())
	var second: bool = await wait_until(func() -> bool: return chest_count(dst2, IDs.I.COAL) >= Balance.CART_LOAD, 12.0)
	ok("и возит у второй; первая теперь ждёт своей очереди", second and cart1.want_time() > 0.0,
			"угля %d, первая ждёт %.1f с" % [chest_count(dst2, IDs.I.COAL), cart1.want_time()])
	ok("свободная тележка зовёт: «ждёт работника» и как её повернуть — в плашку влезает",
			cart1.logic_hint() == "Тележка ждёт работника · ПКМ — повернуть", cart1.logic_hint())
	_wipe([2, 3, 6, 9, 10, 13])


# ------------------------------------------------------------------ ДОРОГА В СЧЁТ

## Два свободных места с делом: ближнее ждёт пять секунд, дальнее — десять. Раньше работник шёл
## к тому, что ждёт дольше, через весь двор; теперь секунда ходу стоит WORKER_WALK_WEIGHT секунд
## ожидания, и он берёт ближнее.
func _near_first() -> void:
	var idle: WorkBasket = _place("Basket", 2) as WorkBasket
	idle.hire(player, 9)
	var who: String = idle.worker_name()
	await wait(1.4)
	var src_n: Chest = _place("Chest", 4) as Chest
	var near: WorkCart = _place("Cart", 5, 0) as WorkCart
	_place("Chest", 7)
	var src_f: Chest = _place("Chest", 13) as Chest
	var far: WorkCart = _place("Cart", 14, 0) as WorkCart
	_place("Chest", 16)
	Workplace.stow(src_n, IDs.I.STONE, 30)
	Workplace.stow(src_f, IDs.I.COAL, 30)
	near._want_t = 5.0
	far._want_t = 10.0
	var near_score: float = near.want_time() - Balance.WORKER_WALK_WEIGHT * Workers.walk_secs(idle, near)
	var far_score: float = far.want_time() - Balance.WORKER_WALK_WEIGHT * Workers.walk_secs(idle, far)
	ok("дорога в счёт: дальнее место ждёт дольше, но ближнее выгоднее", far.want_time() > near.want_time()
			and near_score > far_score, "ближнее %.1f, дальнее %.1f" % [near_score, far_score])
	var went: bool = await wait_until(func() -> bool: return near.worker > 0 or far.worker > 0,
			Balance.WORKER_SWITCH_WAIT + 3.0)
	ok("работник без дела ушёл к ближнему месту, а не через весь двор", went and near.worker > 0 and far.worker == 0
			and near.worker_name() == who, "ближнее %d, дальнее %d" % [near.worker, far.worker])
	_wipe([2, 4, 5, 7, 13, 14, 16])


# ------------------------------------------------------------------ СТОРОЖ

func _guard_stays() -> void:
	var guard: WorkGuard = _place("Guard", 16) as WorkGuard
	var basket: WorkBasket = _place("Basket", 4) as WorkBasket
	basket.hire(player, 2)
	ok("сторожевой пост в общую работу не входит: работник на него не уходит",
			not guard.joins_pool() and not Workers._open_places(basket).has(guard) and not Workers.reassign(basket, 0.0))
	guard.hire(player, 3)
	var cart: WorkCart = _place("Cart", 10, 0) as WorkCart
	var src: Chest = _place("Chest", 9) as Chest
	_place("Chest", 13)
	Workplace.stow(src, IDs.I.COAL, 8)
	ok("и сторож поста не бросает, даже когда рядом есть дело", cart.work_why() == Workplace.Why.NONE
			and not Workers.reassign(guard, 0.0) and guard.worker > 0)
	ok("свободный пост ждёт именно котика-ниндзя", Workers.pool_size(guard) >= 1 and not guard.joins_pool())
	_wipe([16, 4, 10, 9, 13])


# ------------------------------------------------------------------ СНЯЛИ МЕСТО

func _pickup_moves() -> void:
	var a: WorkBasket = _place("Basket", 4) as WorkBasket
	var b: WorkBasket = _place("Basket", 8) as WorkBasket
	a.hire(player, 1)
	var who: String = a.worker_name()
	var paid: int = a.paid_day
	a.dismantle()
	await wait(0.2)
	ok("сняли место с работником — он перешёл на свободное место хозяина", b.worker > 0 and b.worker_name() == who
			and b.paid_day == paid and b.state == Workplace.St.COME and note_has("перешёл")
			and Workers.waiting_of(WormPets.uid_of(player)).is_empty(), b.worker_name())
	var c: WorkCart = _place("Cart", 12, 0) as WorkCart
	c.hire(player, 9)
	var who2: String = c.worker_name()
	ok("имена у двоих разные", who2 != who, "%s и %s" % [who, who2])
	b.dismantle()
	c.dismantle()
	await wait(0.2)
	ok("свободных мест нет — оба ждут: очередь из двоих", Workers.waiting_of(WormPets.uid_of(player)).size() == 2
			and note_has("подождёт"), str(Game.workers_waiting))
	ok("ждущие в счёт предела: нанять сверх него нельзя", Workers.count_of(player) == 0
			and Workers.waiting_of(WormPets.uid_of(player)).size() == 2)
	var n1: WorkBasket = _place("Basket", 4) as WorkBasket
	var n2: WorkBasket = _place("Basket", 8) as WorkBasket
	ok("поставил два места — вернулись оба, каждый со своим именем", n1.worker_name() == who and n2.worker_name() == who2
			and Game.workers_waiting.is_empty(), "%s, %s" % [n1.worker_name(), n2.worker_name()])
	_wipe([4, 8, 12])


# ------------------------------------------------------------------ СУНДУКИ

func _chests() -> void:
	var reach: int = Balance.WORK_CHEST_CELLS
	var basket: WorkBasket = _place("Basket", 9) as WorkBasket
	var far: Chest = _place("Chest", 9 - reach - 1) as Chest
	ok("сундук дальше %d клеток корзина не видит" % reach, basket.linked_chest() == null
			and basket.work_why() == Workplace.Why.NO_CHEST and basket.setup_problem() == "поставь сундук рядом")
	remove_machine(far.cell)
	var near: Chest = _place("Chest", 9 - reach + 1) as Chest
	var edge: Chest = _place("Chest", 9 - reach) as Chest
	_fruit(4)
	ok("сундук в %d клетках — рядом (раньше хватало только двух)" % (reach - 1), basket.linked_chest() == near
			and basket.work_why() == Workplace.Why.NONE)
	basket.hire(player, 4)
	var got: bool = await wait_until(func() -> bool: return chest_count(near, IDs.I.APPLE) >= 2, Balance.BASKET_EVERY + 4.0)
	ok("плоды — в ближний сундук", got and chest_count(edge, IDs.I.APPLE) == 0, "ближний %d" % chest_count(near, IDs.I.APPLE))
	# Набить ближний под крышку: и начатую стопку яблок, и пустые ячейки.
	Workplace.stow(near, IDs.I.APPLE, 100000)
	Workplace.stow(near, IDs.I.STONE, 100000)
	_fruit(4)
	ok("ближний полон — место есть в следующем", not Workplace.chest_room(near, IDs.I.APPLE) and basket.chest_for(IDs.I.APPLE) == edge
			and basket.work_why() == Workplace.Why.NONE)
	var next: bool = await wait_until(func() -> bool: return chest_count(edge, IDs.I.APPLE) >= 2, Balance.BASKET_EVERY * 2.0 + 4.0)
	ok("плоды идут в следующий сундук, а не на землю", next, "в дальнем %d" % chest_count(edge, IDs.I.APPLE))
	Workplace.stow(edge, IDs.I.APPLE, 100000)
	Workplace.stow(edge, IDs.I.STONE, 100000)
	_fruit(4)
	await wait_until(func() -> bool: return basket.state == Workplace.St.IDLE and basket.why != Workplace.Why.NONE,
			Balance.BASKET_EVERY + 3.0)
	_fruit(4)
	await wait(1.5)
	ok("оба полны — ждёт и говорит: сундук полон", basket.why == Workplace.Why.CHEST_FULL
			and basket.why_short() == "сундук полон", basket.status_line())
	_fruit(0)
	_wipe([9, 9 - reach + 1, 9 - reach])
	# Верстак: припасы из двух хранилищ, одно из них — ящик запроса; готовое — в сундук.
	var bench: WorkBench = _place("Bench", 9) as WorkBench
	var store: Chest = _place("Chest", 5) as Chest
	var box: RequestBox = _place("RequestBox", 12) as RequestBox
	bench.sample = IDs.I.GLASS
	store.receive_item(IDs.I.SAND, 1)
	ok("в одном сундуке припасов мало — мастеру не хватает", bench.work_why() == Workplace.Why.NOTHING
			and bench.missing == IDs.I.SAND)
	Workplace.stow(box, IDs.I.SAND, 1)
	ok("недостающее лежит в ящике запроса рядом — дело есть", bench.work_why() == Workplace.Why.NONE
			and bench.stores().has(box) and bench.stores().has(store))
	bench.hire(player, 6)
	var made: bool = await wait_until(func() -> bool: return chest_count(store, IDs.I.GLASS) >= 1, Balance.BENCH_EVERY + 4.0)
	ok("мастер собрал припасы из сундука и ящика, готовое — в сундук (не в ящик червя)", made
			and chest_count(store, IDs.I.SAND) == 0 and chest_count(box, IDs.I.SAND) == 0 and chest_count(box, IDs.I.GLASS) == 0,
			"стекла %d" % chest_count(store, IDs.I.GLASS))
	_wipe([9, 5, 12])


# ------------------------------------------------------------------ ДОРОГА

func _paths() -> void:
	# Навес с глухой стеной: крыша над клетками 5…13 на высоте четырёх клеток, стена в клетке 9.
	for dx in range(5, 14):
		World.set_tile(_bx + dx, _row - 4, IDs.T.STONE)
	for k in 4:
		World.set_tile(_bx + 9, _row - k, IDs.T.STONE)
	var from: Vector2i = _at(8)
	var to: Vector2i = _at(15)
	ok("стена от пола до крыши: дороги нет", WorkerPath.find(from, to).is_empty())
	World.set_tile(_bx + 9, _row, IDs.T.DOOR)
	var road: Array[Vector2i] = WorkerPath.find(from, to)
	ok("в стене дверь — дорога идёт через неё, по полу", road.size() == 8 and road.has(_at(9)) and road[0] == from
			and road[road.size() - 1] == to, str(road))
	# Корзина слева от стены, яблоня справа: котик идёт через дверь, а не сквозь камень.
	var basket: WorkBasket = _place("Basket", 8) as WorkBasket
	_place("Chest", 7)
	basket.hire(player, 3)
	_fruit(4)
	var went: bool = await wait_until(func() -> bool: return basket.state == Workplace.St.WORK, 4.0)
	ok("ходка к яблоне за стеной началась: дорога — 7 клеток, время прежнее", went and basket.path_cells() == 7
			and is_equal_approx(basket._trip, Balance.BASKET_EVERY), "%d клеток, %.1f с" % [basket.path_cells(), basket._trip])
	var in_stone: int = 0
	var smoke: int = 0
	var door_seen: bool = false
	var keep: float = basket.progress
	for i in 41:
		basket.progress = float(i) / 40.0
		var spot: Dictionary = basket.worker_spot()
		var feet: Vector2 = basket.to_global(spot["at"]) + Vector2(0.0, -6.0)
		if World.is_solid_cell(World.world_to_cell(feet)) and World.world_to_cell(feet) != _at(9):
			in_stone += 1
		if bool(spot["smoke"]) or basket.in_wall(spot["at"]):
			smoke += 1
		door_seen = door_seen or World.world_to_cell(feet) == _at(9)
	basket.progress = keep
	ok("на всей ходке котик не в камне и без «дымового шага»; через дверь проходит", in_stone == 0 and smoke == 0 and door_seen,
			"в камне %d, дым %d" % [in_stone, smoke])
	var far_x: float = basket.to_global(basket._trip_path()[basket._trip_path().size() - 1]).x
	ok("дорога кончается у яблони", absf(far_x - World.cell_to_world(to).x) < 1.0, "%.0f" % far_x)
	# Дверь заложили: дороги нет — «дымовой шаг», как раньше; ходка той же длины.
	await wait_until(func() -> bool: return basket.state == Workplace.St.IDLE, Balance.BASKET_EVERY + 3.0)
	World.set_tile(_bx + 9, _row, IDs.T.STONE)
	_fruit(4)
	var again: bool = await wait_until(func() -> bool: return basket.state == Workplace.St.WORK, 4.0)
	basket.progress = 0.11
	var blind: Dictionary = basket.worker_spot()
	ok("замуровано — работник идёт напрямик «дымовым шагом»: в камне его не видно", again and basket.path_cells() == 0
			and bool(blind["smoke"]) and basket.in_wall(blind["at"]) and is_equal_approx(basket._trip, Balance.BASKET_EVERY),
			str(blind))
	_wipe([8, 7])
	_fruit(0)
	for dx in range(5, 14):
		World.set_tile(_bx + dx, _row - 4, IDs.T.AIR)
	for k in 4:
		World.set_tile(_bx + 9, _row - k, IDs.T.AIR)
	# Уступ в две клетки: работник запрыгивает и спрыгивает; в обход ходка тележки не короче.
	World.set_tile(_bx + 6, _row, IDs.T.STONE)
	World.set_tile(_bx + 6, _row - 1, IDs.T.STONE)
	var over: Array[Vector2i] = WorkerPath.find(_at(4), _at(8))
	ok("уступ в две клетки — через верх: запрыгнул и спрыгнул", over.has(Vector2i(_bx + 6, _row - 2)) and not over.is_empty(), str(over))
	World.set_tile(_bx + 6, _row - 2, IDs.T.STONE)
	World.set_tile(_bx + 6, _row - 3, IDs.T.STONE)
	var wall: Array[Vector2i] = WorkerPath.find(_at(4), _at(8))
	ok("стена в четыре клетки под открытым небом — по ней лезут: коты лазают", wall.has(Vector2i(_bx + 6, _row - 4))
			and wall.has(Vector2i(_bx + 5, _row - 2)), str(wall))
	var cart: WorkCart = _place("Cart", 4, 0) as WorkCart
	var src: Chest = _place("Chest", 3) as Chest
	_place("Chest", 8)
	Workplace.stow(src, IDs.I.COAL, 4)
	cart.hire(player, 8)
	var hauled: bool = await wait_until(func() -> bool: return cart.state == Workplace.St.WORK, 4.0)
	ok("тележка везёт в обход стены: ходка считается по дороге, она длиннее прямой", hauled and cart.trip_cells == Vector2i(4, 0)
			and cart.path_cells() > 4 and is_equal_approx(cart._trip, Balance.CART_BASE + Balance.CART_PER_CELL * float(cart.path_cells())),
			"%d клеток, %.1f с" % [cart.path_cells(), cart._trip])
	_wipe([4, 3, 8])
	for k in 4:
		World.set_tile(_bx + 6, _row - k, IDs.T.AIR)


# ------------------------------------------------------------------ ПРИЦЕЛ И ПОДПИСИ

func _aim_and_labels() -> void:
	var basket: WorkBasket = _place("Basket", 5) as WorkBasket
	var body: Vector2 = basket.global_position + Workplace.HOME + Vector2(0.0, -14.0)
	ok("у свободного места под «котиком» никого нет", Workers.place_by_worker(body) == null
			and player._aim_cell(body) == World.world_to_cell(body))
	basket.hire(player, 2)
	ok("курсор на работнике, что стоит у места, — это его место", Workers.place_by_worker(body) == basket
			and player._aim_cell(body) == basket.cell and World.world_to_cell(body) != basket.cell)
	ok("выше головы котика — уже не он", Workers.place_by_worker(body + Vector2(0.0, -24.0)) == null)
	basket.state = Workplace.St.COME
	ok("работник в пути — под курсором у места его нет", Workers.place_by_worker(body) == null)
	var said: Array = []
	for pair in [[Workplace.St.REST, Workplace.Why.NO_PAY], [Workplace.St.IDLE, Workplace.Why.NO_CHEST],
			[Workplace.St.IDLE, Workplace.Why.CHEST_FULL], [Workplace.St.IDLE, Workplace.Why.NOTHING],
			[Workplace.St.WORK, Workplace.Why.NONE], [Workplace.St.SLEEP, Workplace.Why.NONE]]:
		basket.state = int(pair[0])
		basket.why = int(pair[1])
		said.append(basket.why_short())
	ok("подпись над работником: чего ждёт; за работой и во сне — пусто",
			said == ["жду рыбку", "нет сундука", "сундук полон", "плоды зреют", "", ""], str(said))
	var twin: WorkBasket = WorkBasket.new()
	basket.state = Workplace.St.COME
	basket.trip_cells = Vector2i(-6, 0)
	var used: int = twin.apply_net_state(basket.net_state())
	ok("«идёт к месту» доходит до клиента записью сети", used == basket.net_state().size() and twin.state == Workplace.St.COME
			and twin.trip_cells == Vector2i(-6, 0) and twin.worker == basket.worker)
	twin.free()
	_wipe([5])


# ------------------------------------------------------------------ СПИСОК МЕСТ

## Список рабочих мест помнится: постройки мира не перебираются на каждый вопрос
## (на большом мире перебор стоил больше миллисекунды, а спрашивают каждый кадр).
func _places_list() -> void:
	var basket: WorkBasket = _place("Basket", 2) as WorkBasket
	var known: bool = Workers.places().has(basket)
	var scans: int = Workers.places_scans
	for i in 50:
		Workers.places()
	ok("список мест помнится: пятьдесят вопросов подряд — ни одного перебора построек", known
			and Workers.places_scans == scans, "переборов %d" % (Workers.places_scans - scans))
	var cart: WorkCart = _place("Cart", 5, 0) as WorkCart
	ok("новое место в списке сразу", Workers.places().has(cart) and Workers.places().has(basket))
	remove_machine(_at(2))
	ok("снятого места в списке нет сразу", not Workers.places().has(basket) and Workers.places().has(cart))
	# Сняли сундук и тут же поставили удочку: построек столько же, а место новое.
	_place("Chest", 2)
	Workers.places()
	remove_machine(_at(2))
	var rod: MachineBase = _place("Rod", 7)
	ok("сундук сняли, место поставили в том же кадре — место в списке", Workers.places().has(rod))
	# Продавец — не постройка: его держит прилавок, и уходит он из списка вместе с прилавком.
	# Построек при этом столько же: сундук вернули в мир мимо MachineBase, как это делают
	# инструменты, — список обязан сам заметить, что место больше не стоит.
	var stall: Stall = _place("Stall", 9) as Stall
	var spare: MachineBase = _place("Chest", 11)
	World.machines.erase(spare.cell)
	var with_seller: bool = Workers.places().has(stall.seller)
	scans = Workers.places_scans
	remove_machine(_at(9))
	World.machines[spare.cell] = spare
	ok("прилавок сняли — его продавца в списке нет", with_seller and not Workers.places().has(stall.seller)
			and Workers.places_scans == scans + 1, "переборов %d" % (Workers.places_scans - scans))
	# Возраст списка задаём сами, а не ждём кадры: за время ожидания о местах спрашивают и
	# другие (простаивающий работник, подсказка свободного места) — их вопрос освежал список
	# раньше нашего, и проверка изредка падала на CI («переборов 0»).
	Workers.places()
	scans = Workers.places_scans
	Workers._places_frame = Engine.get_physics_frames() - Workers.PLACES_KEEP + 1
	Workers.places()
	var young: bool = Workers.places_scans == scans
	Workers._places_frame = Engine.get_physics_frames() - Workers.PLACES_KEEP
	Workers.places()
	ok("список моложе %d кадров берётся из памяти, старше — пересчитывается" % Workers.PLACES_KEEP,
			young and Workers.places_scans == scans + 1, "моложе — без перебора: %s, переборов %d" % [str(young),
			Workers.places_scans - scans])
	_wipe([5, 7, 11])


func _cleanup() -> void:
	for dx in range(1, 18):
		var m = World.machines.get(_at(dx))
		if m != null and is_instance_valid(m):
			if m is Workplace:
				(m as Workplace).worker = 0
			remove_machine(_at(dx))
	Game.workers_waiting.clear()
	_fruit(0)
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
