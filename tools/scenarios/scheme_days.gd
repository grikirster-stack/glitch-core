extends "res://tools/scenarios/scheme_worth.gd"
## Насколько схемы полезны за несколько суток двора (docs/logic.md, «Схемы в хозяйстве и добыче»):
## две горелки и две норы, у одной из каждой пары схема тетради — «Горелка на ночь» и «Червь сыт».
## Сколько угля сгорело и сколько руды принёс червь.

const DAYS: int = 3
## Во столько раз быстрее идёт время замера: такты логики (LOGIC_CATCHUP за кадр) ещё успевают.
const FAST: float = 6.0
const COAL: int = 60
const FRUIT: int = 40


func run() -> void:
	await _yard()
	await _long_days()
	Engine.time_scale = 1.0
	_cleanup()
	finish()


func _long_days() -> void:
	_wipe()
	_clear_yard()
	Game.time_of_day = 0.3
	var guided: Burner = _burner(4)
	var ember: Ember = _put("Ember", 0) as Ember
	ember.set_color(Beams.R)
	_put("Sensor", 2, 0)
	var plain: Burner = _burner(10)
	var fed: WormBurrow = _home(19)
	var fire: Ember = _put("Ember", 14) as Ember
	fire.add_coal(Balance.EMBER_FUEL_MAX)
	_put("Blinker", 15, 2)
	_put("Dispenser", 16)
	(_put("Chest", 16, 0, -1) as Chest).receive_item(IDs.I.CHERRY, FRUIT)
	var hungry: WormBurrow = _home(32)
	await _settle()
	var night_lit: bool = false
	var day_dark: bool = true
	var from: float = Game.game_time
	Engine.time_scale = FAST
	while Game.game_time - from < float(DAYS) * Balance.DAY_LENGTH:
		await await_frame()
		var t: float = Game.time_of_day
		if t > Balance.NIGHT_START + 0.05 and t < 0.95:
			night_lit = night_lit or guided.burning()
		elif t > 0.35 and t < Balance.NIGHT_START - 0.05 and guided.burning():
			day_dark = false
	Engine.time_scale = 1.0
	var saved: int = _burnt(guided)
	var spent: int = _burnt(plain)
	var line: String = "%d суток: горелка со схемой сожгла %d углей, без схемы %d" % [DAYS, saved, spent]
	print("ЗАМЕР СХЕМ: ", line)
	ok("«Горелка на ночь»: ночью светит, днём стоит, угля уходит вдвое меньше", night_lit and day_dark and saved > 0
			and saved * 2 < spent, line)
	var ate: int = FRUIT + Balance.PET_FEEDER_CAP - chest_count(World.machines[_o + Vector2i(16, -1)], IDs.I.CHERRY) \
			- fed.linked_feeder().food()
	line = "%d суток: червь со схемой — рейсов %d, руды %d, лакомств %d; без схемы — рейсов %d, руды %d" % [DAYS, fed.trips,
			_ore(fed), ate, hungry.trips, _ore(hungry)]
	print("ЗАМЕР СХЕМ: ", line)
	ok("«Червь сыт»: червь носит и на третьи сутки, без схемы — уснул", fed.trips > hungry.trips and _ore(fed) > _ore(hungry)
			and hungry.state == WormBurrow.St.SLEEP and fed.state != WormBurrow.St.SLEEP, line)
	_wipe()
	await _settle()


## Горелка с сундуком угля над ней: топку пополняет сама.
func _burner(x: int) -> Burner:
	var b: Burner = _put("Burner", x) as Burner
	(_put("Chest", x, 0, -1) as Chest).receive_item(IDs.I.COAL, COAL)
	return b


func _burnt(b: Burner) -> int:
	return COAL - chest_count(World.machines[b.cell + Vector2i.UP], IDs.I.COAL) - b.fuel_units()


## Нора с червём, полной кормушкой слева и ящиком под медную руду справа.
func _home(x: int) -> WormBurrow:
	var bowl: WormFeeder = _put("WormFeeder", x - 2) as WormFeeder
	bowl.receive_item(IDs.I.CHERRY, Balance.PET_FEEDER_CAP)
	var box: RequestBox = _put("RequestBox", x + 2) as RequestBox
	box.asks = 1 << RequestBox.cargo_index(IDs.I.COPPER_ORE)
	var home: WormBurrow = _put("WormBurrow", x) as WormBurrow
	home.adopt(player, x)
	home.gear = 2
	return home


func _ore(home: WormBurrow) -> int:
	return home.linked_box().count_of(IDs.I.COPPER_ORE)
