extends ScenarioBase
## Ручные черви: несколько нор у одного ящика червя (docs/worms.md; стенд farm_factory,
## декабрь 2026: «все пять червей ушли за одним грузом — угля на три ящика, песка ни горсти»).
##  * один червь носит выбранные грузы по очереди, как раньше;
##  * второй червь идёт за другим грузом из выбранных, а не за тем же;
##  * груз в пути — в счёт числа «держать»: сосед уже несёт, сколько просили, — второй ждёт
##    («груза хватает»), а не идёт за тем же;
##  * очередь идёт по кругу: вернувшийся берёт груз, за которым никто не ушёл; этикетку ящика
##    двигает тот, чей груз на ней;
##  * новый червь — не тёзка ни второму, ни работнику, ни сопернице (ADR-039, правило 10);
##    приручённый раньше Пончик остаётся Пончиком.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _feeder: WormFeeder = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	await wait(0.3)
	var home1: WormBurrow = _place("WormBurrow", 3) as WormBurrow
	var home2: WormBurrow = _place("WormBurrow", 4) as WormBurrow
	var feeder: WormFeeder = _place("WormFeeder", 5) as WormFeeder
	var box: RequestBox = _place("RequestBox", 6) as RequestBox
	ok("две норы, кормушка и ящик червя стоят рядом", home1 != null and home2 != null and feeder != null and box != null)
	if home1 == null or home2 == null or feeder == null or box == null:
		finish()
		return
	_feeder = feeder
	home1.adopt(player, 3)
	home2.adopt(player, 8)
	# Черви уходят в рейс сами раз в секунду: в сценарии зовём шаг руками и держим их дома.
	home1._timer = 999.0
	home2._timer = 999.0
	_names(home1, home2)
	ok("обе норы носят в один ящик", home1.linked_box() == box and home2.linked_box() == box
			and home1.linked_feeder() == feeder and home2.linked_feeder() == feeder)
	_alone(home1, home2, box)
	_two_cargos(home1, home2, box)
	_keep(home1, home2, box)
	_round(home1, home2, box)
	for dx in [3, 4, 5, 6]:
		remove_machine(Vector2i(_bx + dx, _row))
	player.invuln = 0.0
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _bit(id: int) -> int:
	for i in WormPets.CARGO.size():
		if int(WormPets.CARGO[i][0]) == id:
			return 1 << i
	return 0


## Выбрать в ящике грузы ids; этикетка — первый из них. Ящик пуст, кормушка полна: рейс стоит
## лакомства.
func _ask(box: RequestBox, ids: Array) -> void:
	_feeder.receive_item(IDs.I.APPLE, Balance.PET_FEEDER_CAP)
	box.asks = 0
	for id in ids:
		box.asks |= _bit(int(id))
	box.set_current(int(ids[0]))
	for s in box.slots:
		s.take(s.count)


## Червь вернулся из рейса сразу.
func _back(home: WormBurrow) -> void:
	if home.state == WormBurrow.St.AWAY:
		home._come_back()
	home._timer = 999.0


func _name(id: int) -> String:
	return DB.item_name(id).to_lower()


# ------------------------------------------------------------------ ИМЕНА

func _names(home1: WormBurrow, home2: WormBurrow) -> void:
	var given: Array = range(WormPets.NAMES.size()).map(func(seed) -> int: return WormPets.free_name(player, seed))
	var busy: Array = given.filter(func(i) -> bool:
		return i == home1.name_i or i == home2.name_i or WormPets.name_known(i))
	ok("новый червь не тёзка ни второму, ни работнику, ни сопернице", busy.is_empty() and home1.name_i != home2.name_i
			and not WormPets.name_known(home1.name_i), "%s и %s, занятых %s" % [home1.worm_name(), home2.worm_name(), str(busy)])
	var name0: int = home1.name_i
	home1.name_i = WormPets.NAMES.find("Пончик")
	var loaded: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	loaded.load_state(home1.save_state())
	ok("приручённый раньше остаётся при своём имени", loaded.worm_name() == "Пончик", loaded.worm_name())
	loaded.free()
	home1.name_i = name0


# ------------------------------------------------------------------ ОДИН ЧЕРВЬ — ПО ОЧЕРЕДИ

func _alone(home1: WormBurrow, home2: WormBurrow, box: RequestBox) -> void:
	_ask(box, [IDs.I.COAL, IDs.I.COPPER_ORE])
	box.keep = 0
	ok("соседей в рейсе нет — в пути ничего", WormPets.inbound(box, home1).is_empty() and home2.coming() == 0)
	home1._try_leave()
	var first: int = home1.cargo_id
	ok("один червь: ушёл за грузом с этикетки", home1.state == WormBurrow.St.AWAY and first == IDs.I.COAL
			and box.wanted() == IDs.I.COAL, _name(first))
	_back(home1)
	ok("вернулся — этикетка на следующем грузе", box.wanted() == IDs.I.COPPER_ORE and box.count_of(IDs.I.COAL) > 0,
			_name(box.wanted()))
	home1._try_leave()
	ok("второй рейс — за вторым грузом: по очереди, как раньше", home1.cargo_id == IDs.I.COPPER_ORE, _name(home1.cargo_id))
	_back(home1)


# ------------------------------------------------------------------ ДВА ЧЕРВЯ — ЗА РАЗНЫМ

func _two_cargos(home1: WormBurrow, home2: WormBurrow, box: RequestBox) -> void:
	_ask(box, [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.STONE])
	box.keep = 0
	home1._try_leave()
	var load1: int = home1.coming()
	var inbound: Dictionary = WormPets.inbound(box, home2)
	ok("первый ушёл за углём: сосед видит груз в пути", home1.cargo_id == IDs.I.COAL and load1 > 0
			and int(inbound.get(IDs.I.COAL, 0)) == load1 and inbound.size() == 1, str(inbound))
	home2._try_leave()
	ok("второй червь идёт за другим грузом, а не за тем же", home2.state == WormBurrow.St.AWAY
			and home2.cargo_id == IDs.I.COPPER_ORE, _name(home2.cargo_id))
	ok("на этикетке — груз того, кто ушёл последним", box.wanted() == IDs.I.COPPER_ORE, _name(box.wanted()))
	_back(home1)
	ok("первый вернулся: этикетку не трогает — на ней груз соседа", box.wanted() == IDs.I.COPPER_ORE
			and box.count_of(IDs.I.COAL) == load1, _name(box.wanted()))
	home1._try_leave()
	ok("и идёт за третьим грузом: за медью уже ушёл сосед", home1.cargo_id == IDs.I.STONE, _name(home1.cargo_id))
	_back(home2)
	_back(home1)


# ------------------------------------------------------------------ ГРУЗ В ПУТИ — В СЧЁТ «ДЕРЖАТЬ»

func _keep(home1: WormBurrow, home2: WormBurrow, box: RequestBox) -> void:
	_ask(box, [IDs.I.COAL])
	var load: int = home1.load_of(IDs.I.COAL, false)
	# Держать 10, в ящике лежит столько, что под числом место ровно на один груз.
	box.keep = RequestBox.KEEP_STEPS[1]
	box.put(IDs.I.COAL, box.keep - load)
	home1._try_leave()
	ok("под числом «держать %d» место на один груз: первый червь ушёл за углём" % box.keep,
			home1.cargo_id == IDs.I.COAL and home1.state == WormBurrow.St.AWAY and home1.coming() == load,
			"в ящике %d, несёт %d" % [box.count_of(IDs.I.COAL), home1.coming()])
	ok("груз в пути — в счёт: под числом места больше нет", box.load_under_keep(IDs.I.COAL, load) == load
			and box.load_under_keep(IDs.I.COAL, load, home1.coming()) == 0)
	home2._try_leave()
	ok("сосед уже несёт, сколько просили, — второй червь ждёт: «груза хватает»", home2.state == WormBurrow.St.WAIT
			and home2.why == WormBurrow.Why.ENOUGH and home2.cargo_id == IDs.I.NONE,
			"состояние %d, причина %d" % [home2.state, home2.why])
	_back(home1)
	ok("в ящике ровно столько, сколько просили держать", box.count_of(IDs.I.COAL) == box.keep,
			"%d из %d" % [box.count_of(IDs.I.COAL), box.keep])
	home2._timer = 999.0
	box.keep = 0


# ------------------------------------------------------------------ ОЧЕРЕДЬ ИДЁТ ПО КРУГУ

func _round(home1: WormBurrow, home2: WormBurrow, box: RequestBox) -> void:
	var asked: Array = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.STONE]
	_ask(box, asked)
	box.keep = 0
	var got: Dictionary = {}
	# Шесть рейсов двух червей: уходят по очереди, возвращается тот, кто ушёл раньше.
	home1._try_leave()
	home2._try_leave()
	for k in 6:
		var home: WormBurrow = home1 if k % 2 == 0 else home2
		got[home.cargo_id] = int(got.get(home.cargo_id, 0)) + 1
		_back(home)
		home._try_leave()
	_back(home1)
	_back(home2)
	var even: bool = true
	for id in asked:
		even = even and int(got.get(int(id), 0)) == 2
	ok("шесть рейсов двух червей за три груза — по два рейса за каждым", even, str(got))
