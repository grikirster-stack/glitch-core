extends ScenarioBase
## Хозяйство работает, пока игрока нет (docs/adr/0016-come-back.md, этап В4; docs/come-back.md).
##  * сад, корзина, сундук и копилка: вернулся через час — в сундуке яблоки; рыбок в копилке
##    было на десять смен из двенадцати — десять отработано, две котик ждал, и об этом сказано;
##  * ничего сверх игры: ходок за смену не больше, чем при игроке; счёт смен, время суток, счёт
##    «за смену» у места, оплаченная смена и книга хозяйства — прежние; в ленте одна строка;
##  * сундук полон — котик стоит и рыбку не берёт: за простой не платят;
##  * рыбак кормит хозяйство: в копилке одна рыбка — рыбак берёт её первым, а его улов платит
##    сборщику; запас пруда до дна не выбран;
##  * лесоруб рубит и сажает, деревья за смену отрастают: брёвна за все смены, узлы растений те же;
##  * мастер делает вещи из припасов сундука; припасы работы, прерванной выходом, не пропадают;
##    кончились припасы — сказано, чего не хватило; заказ в ящике набран — мастер встал, и об
##    этом сказано: хозяйство не работает вечно, оно доходит до конца и зовёт (ADR-016, § 5.2);
##  * сторож на бумаге не работает и рыбку не берёт;
##  * пауза перед выходом: «рыбок хватит на 10 из 12 смен», с рыбаком — без числа, а с пустой
##    копилкой — «положи рыбок»;
##  * настоящий файл: сохранились, загрузились через два часа — хозяйство отработало.

const SLOT: String = "selftest_away_farm"
## Раскладка у базы, клетки вправо от маяка: копилка, сундук, место работника, сторож.
const PAIL_DX: int = 2
const CHEST_DX: int = 3
const PLACE_DX: int = 4
const GUARD_DX: int = 1
const ORDER_DX: int = 5
const ROD_DX: int = 11
const POND_DX: int = 12
const POND_W: int = 6
const TREES: Array = [6, 8, 10]

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _hidden: Array = []
var _trees: Array = []
var _pit: Dictionary = {}


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.waters_key = ""
	_hide_wild()
	await wait(0.3)
	_setup()
	_garden()
	_full_chest()
	_fisher()
	_lumber()
	_bench_and_guard()
	_pause_line()
	_real_file()
	_cleanup()
	Away.now_override = -1
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m


func _at(dx: int) -> MachineBase:
	return World.machines.get(Vector2i(_bx + dx, _row)) as MachineBase


func _pail() -> FishPail:
	return _at(PAIL_DX) as FishPail


func _chest() -> Chest:
	return _at(CHEST_DX) as Chest


## Дикие растения у площадки в счёт не идут: сад сценария посажен заново.
func _hide_wild() -> void:
	Game._ensure_flora()
	for i in World.plants.size():
		var pl = World.plants[i]
		if is_instance_valid(pl) and bool(pl.alive) and absi(World.world_to_cell(pl.global_position).x - _bx - 8) <= 30:
			pl.alive = false
			_hidden.append(pl)


func _setup() -> void:
	_place("Pail", PAIL_DX)
	_place("Chest", CHEST_DX)
	for dx in TREES:
		var p: Plant = World.add_planted("apple", _bx + int(dx), _base, -1.0)
		Game._ensure_flora()
		Game.flora[p.index] = 0
		_trees.append(p)
	ok("площадка: копилка, сундук и три взрослые яблони без плодов", _pail() != null and _chest() != null
			and _trees.size() == 3 and (_trees[0] as Plant).grown())


## Сад к новому уходу: яблони взрослые, плодов на них n, сундук пуст, в копилке fish рыбок.
func _reset(fruit: int, fish: int) -> void:
	for p in _trees:
		(p as Plant).alive = true
		(p as Plant).born = -1.0
		Game.flora[(p as Plant).index] = fruit
		Game._flora_t[(p as Plant).index] = 0.0
	for s in _chest().slots:
		s.take(s.count)
	_pail().fish = fish


## Сменить рабочее место в клетке PLACE_DX: прежнее снимается вместе с работником.
func _swap_place(kind: String) -> Workplace:
	var old = _at(PLACE_DX)
	if old is Workplace:
		(old as Workplace).worker = 0
	Game.workers_waiting.clear()
	var w: Workplace = _place(kind, PLACE_DX) as Workplace
	if w != null:
		w.hire(player, 4)
	return w


## Уйти на час (двенадцать смен) и вернуться. Возвращает строки итога одной строкой.
func _away_hour() -> String:
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + 3600
	UI.hud.clear_notes()
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	return said


func _farm() -> Dictionary:
	return Away.got.get("farm", {})


# ------------------------------------------------------------------ САД И КОРЗИНА

func _garden() -> void:
	var basket: WorkBasket = _swap_place("Basket") as WorkBasket
	_reset(0, 10)
	var day0: int = Game.day_number
	var time0: float = Game.time_of_day
	var clock0: float = Game.game_time
	var moved0: int = basket.moved
	var paid0: int = basket.paid_day
	var pay0: int = int(Farm.ledger(_uid, Game.day_number)["now"][Farm.LED_PAY])
	var line: String = Away.preview()
	ok("пауза перед выходом: рыбок в копилке десять, работник один — «хватит на 10 из 12 смен»",
			line.contains("котики поработают (рыбок хватит на 10 из 12 смен)"), "«%s»" % line)
	var t0: int = Time.get_ticks_msec()
	var said: String = _away_hour()
	var ms: int = Time.get_ticks_msec() - t0
	var farm: Dictionary = _farm()
	var apples: int = chest_count(_chest(), IDs.I.APPLE)
	# Яблоня даёт плод раз в 60 с и держит четыре: три дерева за двенадцать смен — не больше 144.
	ok("вернулся через час: в сундуке яблоки — урожай десяти смен трёх яблонь", apples >= 90 and apples <= 144
			and int(farm.get("goods", {}).get(IDs.I.APPLE, 0)) == apples, "яблок %d, итог %s" % [apples, str(farm)])
	ok("рыбок было на десять смен из двенадцати: десять отработано, две котик ждал", int(farm.get("shifts", 0)) == 10
			and int(farm.get("idle", 0)) == 2 and int(farm.get("pay", 0)) == 10 and _pail().fish == 0
			and int(farm.get("crew", 0)) == 1, "смен %d, ждал %d, рыбок %d, в копилке %d" % [int(farm.get("shifts", 0)),
			int(farm.get("idle", 0)), int(farm.get("pay", 0)), _pail().fish])
	ok("ходок за смену не больше, чем успел бы при игроке", int(farm.get("trips", 0)) > 0
			and int(farm.get("trips", 0)) <= 22 * int(farm.get("shifts", 0)), "ходок %d" % int(farm.get("trips", 0)))
	ok("итог говорит, что прибавилось, сколько смен отработано из возможных, сколько ушло рыбок — и что сделать",
			said.contains("В сундуках прибавилось: яблоко × %d." % apples) and said.contains("Котики (1) отработали смен: 10 из 12.")
			and said.contains("На зарплату из копилки ушло рыбок: 10.")
			and said.contains("В копилке кончились рыбки — положи ещё, и котики продолжат."), said)
	# «Созрело» считает плоды по всем разведанным растениям мира (Away.apply): дикая яблоня за
	# площадкой, но в разведанном месте (сид 4096: «× 16»), — тоже в счёт. Свои три — по четыре.
	var ripe_m: RegExMatch = RegEx.create_from_string("Созрело: яблоко × (\\d+)").search(said)
	var ripe_n: int = int(ripe_m.get_string(1)) if ripe_m != null else 0
	var own_full: bool = true
	for p in _trees:
		own_full = own_full and Game.flora_at((p as Plant).index) == 4
	ok("две последние смены плоды никто не собирал — они ждут на деревьях, и об этом сказано",
			own_full and ripe_n >= 3 * 4, said)
	ok("в ленте — одна строка, остальное покажет карточка; строк в итоге не больше %d" % Away.ROWS_MAX,
			note_has("С возвращением") and not note_has("В сундуках") and said.split(" | ").size() - 2 <= Away.ROWS_MAX)
	ok("игра не тронута: смена, время суток и часы мира прежние, счёт на бумаге выключен", Game.day_number == day0
			and is_equal_approx(Game.time_of_day, time0) and is_equal_approx(Game.game_time, clock0) and not Game.on_paper)
	ok("место — как было: счёт «за смену», оплаченная смена и книга хозяйства прежние, котик свободен",
			basket.moved == moved0 and basket.paid_day == paid0 and basket.state == Workplace.St.IDLE
			and int(Farm.ledger(_uid, Game.day_number)["now"][Farm.LED_PAY]) == pay0,
			"за смену %d, оплачена %d" % [basket.moved, basket.paid_day])
	ok("счёт двенадцати смен хозяйства — быстрее трёх секунд", ms < 3000, "%d мс" % ms)


func _full_chest() -> void:
	_reset(4, 10)
	for s in _chest().slots:
		s.id = IDs.I.STONE
		s.count = DB.item_max_stack(IDs.I.STONE)
	var said: String = _away_hour()
	var farm: Dictionary = _farm()
	ok("сундук полон — котик стоит и рыбку не берёт: за простой не платят", int(farm.get("shifts", -1)) == 0
			and int(farm.get("pay", -1)) == 0 and int(farm.get("idle", -1)) == 0 and _pail().fish == 10
			and chest_count(_chest(), IDs.I.APPLE) == 0, str(farm))
	ok("и сказано, что с этим сделать", bool(farm.get("full", false)) and said.contains("Сундуки полны — поставь ещё сундук.")
			and not said.contains("отработали"), said)
	ok("сундук полон и чужих ходок нет — котика зря не спрашивали", int(farm.get("asks", 99)) <= Balance.AWAY_MAX_DAYS,
			"вопросов %d" % int(farm.get("asks", -1)))


# ------------------------------------------------------------------ РЫБАК

func _dig_pond() -> void:
	for x in range(_bx + POND_DX - 1, _bx + POND_DX + POND_W + 1):
		for y in [_base, _base + 1, _base + 2]:
			_pit[Vector2i(x, y)] = World.get_tile(x, y)
	for x in range(_bx + POND_DX, _bx + POND_DX + POND_W):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + POND_DX - 1, y, IDs.T.STONE)
		World.set_tile(_bx + POND_DX + POND_W, y, IDs.T.STONE)


func _fisher() -> void:
	_dig_pond()
	_reset(0, 1)
	var rod: WorkRod = _place("Rod", ROD_DX) as WorkRod
	rod.hire(player, 5)
	rod._look()
	var body: Dictionary = rod.body()
	var cap: int = int(body.get("cap", 0))
	body["fish"] = float(cap) - 1.0
	var said: String = _away_hour()
	var farm: Dictionary = _farm()
	var caught: int = int(farm.get("caught", 0))
	var pay: int = int(farm.get("pay", 0))
	ok("пруд на %d рыб, в копилке одна рыбка: рыбак берёт её первым — и его улов платит сборщику" % cap, cap == 6
			and int(farm.get("crew", 0)) == 2 and caught >= 6 and int(farm.get("shifts", 0)) >= 12 and pay == int(farm.get("shifts", 0))
			and chest_count(_chest(), IDs.I.APPLE) >= 30, "улов %d, смен %d, яблок %d" % [caught, int(farm.get("shifts", 0)),
			chest_count(_chest(), IDs.I.APPLE)])
	ok("с рыбаком пауза числа смен не называла бы: улов тоже идёт в копилку",
			Away.crew_promise(AwayFarm.crew_of_world()) == "котики поработают за рыбки из копилки",
			Away.crew_promise(AwayFarm.crew_of_world()))
	ok("копилка сходится: была рыбка, плюс улов, минус зарплата", _pail().fish == 1 + caught - pay and _pail().fish >= 0
			and said.contains("Копилка: улов рыбаков +%d, зарплата −%d." % [caught, pay]), "в копилке %d, %s" % [_pail().fish, said])
	ok("пруд до дна не выбран: последним надо размножиться", float(body["fish"]) >= Balance.FISH_MIN - 1.0
			and float(body["fish"]) <= float(cap), "рыб %.1f из %d" % [float(body["fish"]), cap])
	rod.worker = 0


# ------------------------------------------------------------------ ЛЕСОРУБ

func _lumber() -> void:
	var stump: WorkLumber = _swap_place("Lumber") as WorkLumber
	_reset(0, 12)
	var plants0: int = World.plants.size()
	var said: String = _away_hour()
	var farm: Dictionary = _farm()
	var per_tree: int = int(Plant.info("apple")["logs"])
	var logs: int = chest_count(_chest(), IDs.I.LOG)
	# Срубленное дерево — росток в том же узле; время его посадки остаётся записью посаженного
	# (ноль и больше или «посажено взрослым»): такая запись переживает сохранение.
	var alive: bool = true
	for p in _trees:
		var tree: Plant = p
		alive = alive and is_instance_valid(tree) and tree.alive and World.plants[tree.index] == tree \
				and (tree.born >= 0.0 or is_equal_approx(tree.born, Plant.BORN_GROWN))
	# Яблоня отрастает за 200 с — к утру следующей смены: дерево в смену с каждого места.
	ok("лесоруб рубит и сажает, деревья за смену отрастают: брёвна за все смены", stump != null
			and logs >= 3 * 8 * per_tree and logs <= 3 * 12 * per_tree and logs % per_tree == 0
			and int(farm.get("shifts", 0)) >= 8, "брёвен %d, смен %d" % [logs, int(farm.get("shifts", 0))])
	ok("деревья те же: узлы растений на местах, запись о посадке останется в сохранении; в итоге — брёвна", alive
			and World.plants.size() - plants0 <= Balance.AWAY_MAX_DAYS * (Balance.TREE_REGROW_PER_DAWN + 1)
			and said.contains("бревно × %d" % logs), "растений %d → %d, %s" % [plants0, World.plants.size(), said])


# ------------------------------------------------------------------ МАСТЕР И СТОРОЖ

func _bench_and_guard() -> void:
	var bench: WorkBench = _swap_place("Bench") as WorkBench
	_reset(0, 12)
	var guard: Workplace = _place("Guard", GUARD_DX) as Workplace
	guard.hire(player, 6)
	bench.sample = IDs.I.GLASS
	var r: Dictionary = WorkBench.recipe_for(IDs.I.GLASS, null)
	var sand: int = int(r["in"].get(IDs.I.SAND, 0))
	var made: int = int(r["amount"])
	_chest().slots[0].id = IDs.I.SAND
	_chest().slots[0].count = sand * 10
	# Работа, прерванная выходом из игры: припасы числятся за мастером (WorkBench.load_state).
	bench._making = 0
	bench._taken = {IDs.I.SAND: sand}
	ok("на бумаге работает мастер, сторож — нет", AwayFarm.crew_of_world().size() == 1 and AwayFarm.works(bench)
			and not AwayFarm.works(guard) and guard.worker > 0)
	var said: String = _away_hour()
	var farm: Dictionary = _farm()
	ok("мастер сделал стекло из всего песка — и из припасов прерванной работы: они не пропали",
			chest_count(_chest(), IDs.I.GLASS) == 11 * made and chest_count(_chest(), IDs.I.SAND) == 0
			and bench._taken.is_empty() and said.contains("стекло × %d" % (11 * made)),
			"стекла %d, песка %d, %s" % [chest_count(_chest(), IDs.I.GLASS), chest_count(_chest(), IDs.I.SAND), said])
	ok("песок кончился в первую смену: оплачена одна смена, сторож рыбку не брал", int(farm.get("shifts", 0)) == 1
			and int(farm.get("pay", 0)) == 1 and _pail().fish == 11 and int(farm.get("idle", 0)) == 0, str(farm))
	ok("хозяйство встало — и зовёт: сказано, чего не хватило мастеру", int(farm.get("short", 0)) == IDs.I.SAND
			and said.contains("Мастеру не хватило: песок.") and said.contains("Котики (1) отработали смен: 1 из 12."), said)
	guard.worker = 0
	remove_machine(Vector2i(_bx + GUARD_DX, _row))
	# Заказ: ящик заказа рядом просит десять стёкол — мастер делает ровно столько и встаёт.
	_reset(0, 12)
	var box: OrderBox = _place("OrderBox", ORDER_DX) as OrderBox
	box.set_order(0, IDs.I.GLASS)
	_chest().slots[0].id = IDs.I.SAND
	_chest().slots[0].count = sand * 40
	var want: int = box.target(IDs.I.GLASS)
	said = _away_hour()
	farm = _farm()
	ok("заказ на %d стёкол набран — мастер встал, песок цел, и сказано: заказ набран" % want, want == OrderBox.DEFAULT_COUNT
			and box.have(IDs.I.GLASS) == want and chest_count(_chest(), IDs.I.GLASS) == 0
			and chest_count(_chest(), IDs.I.SAND) == sand * 40 - sand * int(ceil(float(want) / float(made)))
			and bool(farm.get("done", false)) and said.contains("Заказы в ящиках набраны — котики ждут новых."),
			"в ящике %d, песка %d, %s" % [box.have(IDs.I.GLASS), chest_count(_chest(), IDs.I.SAND), said])
	for s in box.slots:
		s.take(s.count)
	remove_machine(Vector2i(_bx + ORDER_DX, _row))


# ------------------------------------------------------------------ ПАУЗА

func _pause_line() -> void:
	_swap_place("Basket")
	_reset(0, 0)
	var line: String = Away.preview()
	ok("копилка пуста — пауза не обещает работу, а говорит, что сделать", not line.contains("котики поработают")
			and line.contains("Копилка пуста: положи рыбок — и котики будут работать без тебя."), "«%s»" % line)
	var w: Workplace = _at(PLACE_DX) as Workplace
	w.worker = 0
	ok("работников нет — про котиков пауза молчит", not Away.preview().contains("оти"), "«%s»" % Away.preview())
	w.hire(player, 4)


# ------------------------------------------------------------ НАСТОЯЩИЙ ФАЙЛ

func _real_file() -> void:
	_reset(0, 6)
	var slot0: String = Save.slot
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var stamp: int = Away.stamp_of(Save.path_for(SLOT))
	# Загрузка, как из меню «Загрузить»: мир из файла — и сразу отдых, в том же кадре.
	Away.now_override = stamp + 7200
	UI.hud.clear_notes()
	var loaded: bool = Save.load_game(SLOT)
	var basket: WorkBasket = _at(PLACE_DX) as WorkBasket
	var report: Array = Away.welcome(stamp)
	var farm: Dictionary = _farm()
	var apples: int = chest_count(_chest(), IDs.I.APPLE) if _chest() != null else -1
	ok("сохранились, загрузились через два часа: работник на месте, шесть смен отработано, яблоки в сундуке",
			saved and loaded and basket != null and basket.worker > 0 and not report.is_empty()
			and int(farm.get("shifts", 0)) == 6 and int(farm.get("idle", 0)) == 6 and apples >= 50
			and _pail() != null and _pail().fish == 0, "смен %d, яблок %d, итог %s" % [int(farm.get("shifts", 0)), apples, str(farm)])
	Save.remove(SLOT)
	Save.slot = slot0
	# Растения после загрузки — новые узлы: сад сценария ищем заново.
	_trees = []
	for pl in World.plants:
		if is_instance_valid(pl) and bool(pl.alive) and TREES.has(World.world_to_cell(pl.global_position).x - _bx):
			_trees.append(pl)


# ------------------------------------------------------------------ УБОРКА

func _cleanup() -> void:
	for dx in [GUARD_DX, PAIL_DX, CHEST_DX, PLACE_DX, ORDER_DX, ROD_DX]:
		var m = _at(dx)
		if m == null or not is_instance_valid(m):
			continue
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is FishPail:
			(m as FishPail).fish = 0
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(Vector2i(_bx + dx, _row))
	for c in _pit.keys():
		World.set_fluid(c, 0)
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, int(_pit[c]))
	for pl in World.plants:
		if is_instance_valid(pl) and bool(pl.alive) and absi(World.world_to_cell(pl.global_position).x - _bx - 8) <= 12:
			pl.alive = false
	for pl in _hidden:
		if is_instance_valid(pl):
			pl.alive = true
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.waters_key = ""
	Game.waters = []
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
