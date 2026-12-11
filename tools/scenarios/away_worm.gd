extends ScenarioBase
## Фармилка работает без хозяина на запасе (docs/adr/0016-come-back.md, § 5.2, этап В9б).
##  * в кормушке пять лакомств — пять рейсов: груз в ящике запроса, кормушка пуста, червь уснул
##    голодным и зовёт — на карточке, а вернувшемуся хозяину и сам; на бумаге нора молчала;
##  * кормушку пополняет тот, кто пополнял её при хозяине: заводной котик или раздатчик — счётом
##    по их сундуку; клали давно — запас только кормушка; съедено столько, сколько рейсов;
##  * ящик дошёл до числа «держать» — рейсы кончились раньше лакомств, лишние на месте, зова нет;
##  * двенадцать смен и вдоволь лакомств — сорок пять рейсов, не больше; червь подрос и принёс
##    чешуйки; рейс, не законченный к возвращению, продолжается в игре;
##  * рейс, начатый до выхода, доходит;
##  * тележка с работником возит лакомства на бумаге — за рыбку из копилки: цепочка «сундук →
##    кормушка → червь → ящик» работает без хозяина;
##  * пять минут отсутствия ничего не меняют;
##  * пауза перед выходом: «Буся сходит в рейсы (лакомств: 5)»; кормушка пуста — «положи лакомства»;
##  * кормушка запоминает сундук: котик положил, раздатчик бросил; память — в сохранении;
##  * настоящий файл: сохранились, загрузились через два часа — рейсы сделаны.

const SLOT: String = "selftest_away_worm"
const PAIL_DX: int = 2
const CHEST_DX: int = 3
const CART_DX: int = 4
const FEEDER_DX: int = 6
const BURROW_DX: int = 8
const BOX_DX: int = 9
## Стенд поставщиков: сундук, раздатчик носиком вправо, кормушка; пульт котика — правее.
const SIDE_CHEST_DX: int = 11
const DISPENSER_DX: int = 12
const SIDE_FEEDER_DX: int = 14
const CONSOLE_DX: int = 16

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _who: String = ""


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	Game.workers_waiting.clear()
	await wait(0.3)
	_setup()
	await _five_treats()
	_supplier()
	_keep()
	_twelve_shifts()
	_started_before()
	_cart()
	_pause_line()
	await _who_feeds()
	_real_file()
	_cleanup()
	Away.now_override = -1
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _place(kind: String, dx: int, d: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _at(dx: int) -> MachineBase:
	return World.machines.get(Vector2i(_bx + dx, _row)) as MachineBase


func _burrow() -> WormBurrow:
	return _at(BURROW_DX) as WormBurrow


func _feeder() -> WormFeeder:
	return _at(FEEDER_DX) as WormFeeder


## Ящик запроса — на полке над площадкой: на прямой тележки он был бы первым сундуком за
## кормушкой, и лишние яблоки ехали бы в него.
func _box() -> RequestBox:
	return World.machines.get(Vector2i(_bx + BOX_DX, _row - 1)) as RequestBox


func _chest() -> Chest:
	return _at(CHEST_DX) as Chest


func _setup() -> void:
	_place("Chest", CHEST_DX)
	_place("WormFeeder", FEEDER_DX)
	_place("WormBurrow", BURROW_DX)
	put_machine("RequestBox", Vector2i(_bx + BOX_DX, _row - 1), 0)
	_burrow().adopt(player, 0)
	_who = _burrow().worm_name()
	ok("площадка: нора с червём, кормушка, ящик запроса на уголь и сундук", _burrow().has_worm and _feeder() != null
			and _box() != null and _box().wanted() == IDs.I.COAL and _burrow().linked_feeder() == _feeder()
			and _burrow().linked_box() == _box() and AwayFarm.pets_of_world().size() == 1, _who)


## Стенд к новому уходу: червь дома и свеж (рейсов trips), в кормушке treats яблок, ящик и
## сундук пусты, поставщика у кормушки нет, число «держать» — keep.
func _reset(treats: int, trips: int = 0, keep: int = 0) -> void:
	var home: WormBurrow = _burrow()
	home.trips = trips
	home.boost = 0
	home.cargo_id = IDs.I.NONE
	home._settle()
	var feeder: WormFeeder = _feeder()
	feeder.stock.clear()
	for k in treats:
		feeder.receive_item(IDs.I.APPLE, 1)
	feeder.supplier = Vector2i.ZERO
	feeder.supplied_day = -1
	for s in _box().slots:
		s.take(s.count)
	_box().keep = keep
	for s in _chest().slots:
		s.take(s.count)


func _fill(chest: Chest, id: int, n: int) -> void:
	var left: int = n
	for s in chest.slots:
		if left <= 0:
			break
		var put: int = mini(left, DB.item_max_stack(id))
		s.id = id
		s.count = put
		left -= put


## Уйти на secs секунд и вернуться. Возвращает строки итога одной строкой.
func _away(secs: int = 3600) -> String:
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + secs
	UI.hud.clear_notes()
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	return said


func _farm() -> Dictionary:
	return Away.got.get("farm", {})


# ------------------------------------------------------------------ ЗАПАС КОРМУШКИ

func _five_treats() -> void:
	_reset(5)
	var load: int = WormPets.cargo_count(IDs.I.COAL, 1)
	var line: String = Away.preview()
	ok("пауза перед выходом: «%s сходит в рейсы (лакомств: 5)»" % _who, line.contains("%s сходит в рейсы (лакомств: 5)" % _who),
			"«%s»" % line)
	var said: String = _away()
	var farm: Dictionary = _farm()
	var home: WormBurrow = _burrow()
	ok("в кормушке пять лакомств — пять рейсов: уголь в ящике, кормушка пуста", int(farm.get("worm_trips", 0)) == 5
			and home.trips == 5 and chest_count(_box(), IDs.I.COAL) == 5 * load and _feeder().stock.is_empty(),
			"рейсов %d, угля %d, в кормушке %d" % [home.trips, chest_count(_box(), IDs.I.COAL), _feeder().stock.size()])
	ok("червь уснул голодным — карточка называет рейсы, груз и зов", home.state == WormBurrow.St.SLEEP
			and home.why == WormBurrow.Why.HUNGRY and said.contains("%s сходил в рейсы: 5." % _who)
			and said.contains("В сундуках прибавилось: уголь × %d." % (5 * load))
			and said.contains("%s проголодался и уснул — положи лакомства в кормушку." % _who), said)
	ok("на бумаге нора молчала: в ленте одна строка приветствия", note_has("С возвращением") and not note_has("проголодался")
			and not note_has("вернулся из первого рейса") and not Game.on_paper)
	# Хозяин вернулся — червь зовёт сам, как при игроке.
	var called: bool = await wait_until(func() -> bool: return note_has("проголодался и уснул"), 4.0)
	ok("хозяин вернулся — голодный червь говорит ему об этом сам", called)


func _supplier() -> void:
	_reset(2)
	_fill(_chest(), IDs.I.APPLE, 10)
	_feeder().fed_from(_chest().cell)
	ok("кормушку кормит котик из сундука: запас — кормушка и сундук, двенадцать лакомств",
			_feeder().supply_chest() == _chest() and _feeder().stock_ahead() == 12
			and Away.preview().contains("(лакомств: 12)"), Away.preview())
	_away()
	ok("рейсов столько, на сколько хватило кормушки и сундука вместе; съедено столько же", _burrow().trips == 12
			and chest_count(_chest(), IDs.I.APPLE) == 0 and _feeder().stock.is_empty()
			and _burrow().why == WormBurrow.Why.HUNGRY, "рейсов %d, яблок в сундуке %d" % [_burrow().trips,
			chest_count(_chest(), IDs.I.APPLE)])
	# Клали давно — две смены назад: при хозяине кормушку уже никто не кормил.
	_reset(2)
	_fill(_chest(), IDs.I.APPLE, 10)
	_feeder().fed_from(_chest().cell)
	_feeder().supplied_day = Game.day_number - 2
	_away()
	ok("котик клал давно — запас только кормушка: два рейса, сундук цел", _feeder().supply_chest() == null
			and _burrow().trips == 2 and chest_count(_chest(), IDs.I.APPLE) == 10,
			"рейсов %d, яблок в сундуке %d" % [_burrow().trips, chest_count(_chest(), IDs.I.APPLE)])


func _keep() -> void:
	_reset(8, 0, 10)
	var said: String = _away()
	var home: WormBurrow = _burrow()
	# Груз — по четыре: два рейса, восемь; за горсткой до десяти червь не ходит (рейс стоит
	# лакомства) — дальше он отдыхает молча.
	ok("ящик дошёл до числа «держать» — рейсы кончились раньше лакомств, лишние на месте", home.trips == 2
			and chest_count(_box(), IDs.I.COAL) == 8 and _feeder().stock.size() == 6
			and home.why == WormBurrow.Why.ENOUGH, "рейсов %d, угля %d, лакомств %d" % [home.trips,
			chest_count(_box(), IDs.I.COAL), _feeder().stock.size()])
	ok("груза столько, сколько просили, — червь не зовёт", not said.contains("проголодался") and not said.contains("полон")
			and said.contains("сходил в рейсы: 2."), said)


func _twelve_shifts() -> void:
	_reset(8)
	_fill(_chest(), IDs.I.APPLE, 60)
	_feeder().fed_from(_chest().cell)
	var said: String = _away(86400)
	var home: WormBurrow = _burrow()
	var coal: int = 20 * WormPets.cargo_count(IDs.I.COAL, 1) + 25 * WormPets.cargo_count(IDs.I.COAL, 2)
	var left: int = _feeder().stock.size() + chest_count(_chest(), IDs.I.APPLE)
	# Рейс — 60 с и 4 с отдыха: за 2 880 с — сорок пять, сорок шестой начат.
	ok("сутки отсутствия — двенадцать смен: сорок пять рейсов, не больше", home.trips == 45
			and int(_farm().get("worm_trips", 0)) == 45 and chest_count(_box(), IDs.I.COAL) == coal,
			"рейсов %d, угля %d из %d" % [home.trips, chest_count(_box(), IDs.I.COAL), coal])
	ok("сорок шестой рейс идёт: червь в пути, ему осталось меньше рейса; съедено сорок шесть лакомств",
			home.state == WormBurrow.St.AWAY and home._timer > 0.0 and home._timer <= home._trip and left == 68 - 46,
			"осталось %.1f с из %.1f, лакомств %d" % [home._timer, home._trip, left])
	ok("червь подрос и принёс чешуйки — об этом сказано", home.level() == 2
			and chest_count(_box(), IDs.I.WORM_SCALE) == 3 and said.contains("%s подрос — теперь носит больше!" % _who), said)


func _started_before() -> void:
	_reset(1)
	var home: WormBurrow = _burrow()
	home._try_leave()
	home._timer = 20.0
	var away_before: bool = home.state == WormBurrow.St.AWAY and _feeder().stock.is_empty()
	_away()
	ok("рейс, начатый до выхода, дошёл: груз в ящике, рейс в счёте", away_before and home.trips == 1
			and chest_count(_box(), IDs.I.COAL) == WormPets.cargo_count(IDs.I.COAL, 1)
			and home.why == WormBurrow.Why.HUNGRY, "рейсов %d, угля %d" % [home.trips, chest_count(_box(), IDs.I.COAL)])


# ------------------------------------------------------------------ ТЕЛЕЖКА

func _cart() -> void:
	_reset(0)
	_fill(_chest(), IDs.I.APPLE, 30)
	var pail: FishPail = _place("Pail", PAIL_DX) as FishPail
	pail.fish = 12
	var cart: WorkCart = _place("Cart", CART_DX) as WorkCart
	cart.hire(player, 4)
	ok("тележка стоит между сундуком и кормушкой: есть что везти", cart.source() == _chest()
			and cart.work_why() == Workplace.Why.NONE and _feeder().supply_chest() == null)
	var said: String = _away()
	var farm: Dictionary = _farm()
	var home: WormBurrow = _burrow()
	ok("тележка возит лакомства и на бумаге: тридцать яблок — тридцать рейсов червя", home.trips == 30
			and chest_count(_chest(), IDs.I.APPLE) == 0 and _feeder().stock.is_empty()
			and home.why == WormBurrow.Why.HUNGRY, "рейсов %d, яблок %d, в кормушке %d" % [home.trips,
			chest_count(_chest(), IDs.I.APPLE), _feeder().stock.size()])
	ok("возчик работал за рыбку из копилки — только те смены, когда было что везти", int(farm.get("shifts", 0)) >= 1
			and int(farm.get("shifts", 0)) < Balance.AWAY_MAX_DAYS and int(farm.get("pay", 0)) == int(farm.get("shifts", 0))
			and pail.fish == 12 - int(farm.get("pay", 0)) and said.contains("Котики (1) отработали смен"),
			"смен %d, в копилке %d, %s" % [int(farm.get("shifts", 0)), pail.fish, said])
	cart.worker = 0
	remove_machine(Vector2i(_bx + CART_DX, _row))
	pail.fish = 0
	remove_machine(Vector2i(_bx + PAIL_DX, _row))
	Game.workers_waiting.clear()


# ------------------------------------------------------------------ ПАУЗА

func _pause_line() -> void:
	_reset(0)
	_burrow()._try_leave()
	var line: String = Away.preview()
	ok("кормушка пуста — пауза рейсов не обещает и говорит, что сделать", not line.contains("сходит в рейсы")
			and line.contains("Кормушка пуста: положи лакомства — и %s будет ходить в рейсы без тебя." % _who), "«%s»" % line)
	_reset(4, 0, 10)
	_fill(_box(), IDs.I.COAL, 8)
	_burrow()._try_leave()
	ok("груза в ящике хватает — про червя пауза молчит: лакомства ему сейчас не нужны",
			_burrow().why == WormBurrow.Why.ENOUGH and not Away.preview().contains(_who), "«%s»" % Away.preview())
	# Пять минут — игрок не уходил.
	_reset(5)
	var said: String = _away(300)
	ok("пять минут отсутствия ничего не меняют", said == "" and _burrow().trips == 0 and _feeder().stock.size() == 5)


# ------------------------------------------------------------------ КТО КОРМИТ

func _who_feeds() -> void:
	var chest: Chest = _place("Chest", SIDE_CHEST_DX) as Chest
	var feeder: WormFeeder = _place("WormFeeder", SIDE_FEEDER_DX) as WormFeeder
	# Заводной котик стоит перед кормушкой с яблоками из сундука в лапах — «положи».
	var console: ClockworkConsole = _place("Clockwork", CONSOLE_DX) as ClockworkConsole
	console.at_home = false
	console.cat = Vector2i(SIDE_FEEDER_DX - 1 - CONSOLE_DX, 0)
	console.face = 1
	console.hold_id = IDs.I.APPLE
	console.hold_n = 2
	console.hold_from = chest.cell
	var put: int = console._put()
	ok("котик положил лакомства в кормушку — она запомнила его сундук и смену", put == ClockworkConsole.Why.NONE
			and feeder.stock.size() == 2 and feeder.supplier == chest.cell and feeder.supplied_day == Game.day_number
			and feeder.supply_chest() == chest, "поставщик %s, смена %d" % [str(feeder.supplier), feeder.supplied_day])
	var copy: WormFeeder = WormFeeder.new()
	copy.load_state(feeder.save_state())
	ok("память о поставщике пишется в сохранение; старый файл — без неё", copy.supplier == chest.cell
			and copy.supplied_day == Game.day_number and copy.stock.size() == 2 and WormFeeder.new().supplied_day == -1)
	copy.free()
	remove_machine(Vector2i(_bx + CONSOLE_DX, _row))
	# Раздатчик у сундука бросает яблоко к кормушке — она подбирает и запоминает сундук.
	feeder.stock.clear()
	feeder.supplied_day = -1
	_fill(chest, IDs.I.APPLE, 3)
	var dispenser: Dispenser = _place("Dispenser", DISPENSER_DX) as Dispenser
	var given: int = dispenser.dispense()
	var picked: bool = await wait_until(func() -> bool: return feeder.stock.size() >= 1, 5.0)
	ok("раздатчик бросил яблоко к кормушке — она подобрала его и запомнила сундук раздатчика", given == IDs.I.APPLE
			and picked and feeder.supply_chest() == chest and feeder.stock_ahead() == 3,
			"подобрала %s, в запасе %d" % [picked, feeder.stock_ahead()])
	for dx in [SIDE_CHEST_DX, DISPENSER_DX, SIDE_FEEDER_DX]:
		var m = _at(dx)
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		if m is WormFeeder:
			(m as WormFeeder).stock.clear()
		remove_machine(Vector2i(_bx + dx, _row))


# ------------------------------------------------------------ НАСТОЯЩИЙ ФАЙЛ

func _real_file() -> void:
	_reset(3)
	var slot0: String = Save.slot
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var stamp: int = Away.stamp_of(Save.path_for(SLOT))
	Away.now_override = stamp + 7200
	UI.hud.clear_notes()
	var loaded: bool = Save.load_game(SLOT)
	var report: Array = Away.welcome(stamp)
	var home: WormBurrow = _burrow()
	ok("сохранились, загрузились через два часа: три лакомства — три рейса, уголь в ящике", saved and loaded
			and home != null and home.has_worm and not report.is_empty() and home.trips == 3
			and chest_count(_box(), IDs.I.COAL) == 3 * WormPets.cargo_count(IDs.I.COAL, 1) and _feeder().stock.is_empty(),
			"рейсов %d, угля %d" % [home.trips if home != null else -1, chest_count(_box(), IDs.I.COAL) if _box() != null else -1])
	Save.remove(SLOT)
	Save.slot = slot0


# ------------------------------------------------------------------ УБОРКА

func _cleanup() -> void:
	var box: RequestBox = _box()
	if box != null:
		for s in box.slots:
			s.take(s.count)
		remove_machine(box.cell)
	for dx in [PAIL_DX, CHEST_DX, CART_DX, FEEDER_DX, BURROW_DX, SIDE_CHEST_DX, DISPENSER_DX, SIDE_FEEDER_DX, CONSOLE_DX]:
		var m = _at(dx)
		if m == null or not is_instance_valid(m):
			continue
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is FishPail:
			(m as FishPail).fish = 0
		if m is WormBurrow:
			(m as WormBurrow).clear()
		if m is WormFeeder:
			(m as WormFeeder).stock.clear()
		if m is Chest:
			for s in (m as Chest).slots:
				s.take(s.count)
		remove_machine(Vector2i(_bx + dx, _row))
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
