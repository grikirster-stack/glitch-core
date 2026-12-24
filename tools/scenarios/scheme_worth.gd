extends "res://tools/scenarios/farm_light.gd"
## Насколько схемы полезны хозяйству — в секундах (docs/logic.md, «Схемы в хозяйстве и добыче»).
## Площадка и помощники — из farm_light.
##  * «Заказ зовёт»: один работник на верстак и удочку, заказ — GOAL датчиков. Со схемой он набран раньше;
##  * «Заводной подвоз»: котик из пульта против носильщика у ящика заказа — та же дорога, тот же груз.
## Угли горелки и рейсы червя за несколько суток — scheme_days.

const GOAL: int = 8
const LOAD: int = 24
const LIMIT: float = 900.0


func run() -> void:
	await _yard()
	await _order_time()
	await _haul_time()
	_cleanup()
	finish()


func _yard() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_day0 = Game.day_number
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(PAIL_X + 2, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	Fishery.ensure()
	await wait(0.3)


## Секунды до done; утро не кончается: ночь и новая смена замеру не нужны. −1 — не дождались.
func _clock(done: Callable) -> float:
	var t: float = 0.0
	while t < LIMIT:
		if done.call():
			return t
		Game.time_of_day = 0.3
		await wait(0.5)
		t += 0.5
	return -1.0


# ------------------------------------------------------------------ ЗАКАЗ ЗОВЁТ

func _order_time() -> void:
	var plain: float = await _order_once(false)
	var green: float = await _order_once(true)
	var line: String = "заказ %d шт., один работник на верстак и удочку: без схемы %.0f с, со схемой %.0f с" % [GOAL, plain, green]
	print("ЗАМЕР СХЕМ: ", line)
	ok("«Заказ зовёт»: заказ набран заметно раньше", green > 0.0 and plain > green * 1.2, line)


func _order_once(scheme: bool) -> float:
	_wipe()
	_clear_yard()
	_dig_pond(POND_X, POND_W)
	var bench: WorkBench = _bench()
	var box: OrderBox = _put("OrderBox", LEVER_X) as OrderBox
	box.owner_uid = WormPets.uid_of(player)
	box.set_order(0, IDs.I.SENSOR)
	box.want_n[0] = GOAL
	var rod: WorkRod = _put("Rod", ROD_X) as WorkRod
	rod._look()
	if scheme:
		# Луч идёт над двором: датчик стоит на ящике заказа, зеркало над верстаком сводит луч в него.
		var e: Ember = _put("Ember", EMBER_X, 0, -1) as Ember
		e.add_coal(Balance.EMBER_FUEL_MAX)
		e.set_color(Beams.G)
		_put("Sensor", LEVER_X, BeamSensor.MODE_LOW, -1)
		_put("Mirror", BENCH_X, 1, -1)
	await _settle()
	_hire(bench)
	var spent: float = await _clock(func() -> bool:
		rod.body()["fish"] = 10.0
		return box.done())
	_wipe()
	await _settle()
	return spent


# ------------------------------------------------------------------ ЗАВОДНОЙ ПОДВОЗ

func _haul_time() -> void:
	var cat: float = await _haul_once(true)
	var worker: float = await _haul_once(false)
	var line: String = "%d стёкол в ящик заказа: заводной котик %.0f с даром, носильщик %.0f с за рыбку в день" % [LOAD, cat, worker]
	print("ЗАМЕР СХЕМ: ", line)
	ok("«Заводной подвоз» и носильщик набирают заказ", cat > 0.0 and worker > 0.0, line)


func _haul_once(clockwork: bool) -> float:
	_wipe()
	_clear_yard()
	var at: Vector2i = _o + Vector2i(5, 0)
	var page: Dictionary = SchemeBook.PAGES[SchemeAdvice.page_of("Заводной подвоз")]
	var box: OrderBox = null
	var src: Chest = null
	if clockwork:
		Game.creative = true
		var g: GhostPlan = GhostPlan.start(page, at)
		g.build_all()
		await wait(0.6)
		Game.creative = false
		if is_instance_valid(g):
			g.queue_free()
		GhostPlan.active = null
		box = World.machines.get(at + Vector2i(2, 0)) as OrderBox
		src = World.machines.get(at + Vector2i(5, 0)) as Chest
	else:
		box = _put("OrderBox", 7) as OrderBox
		src = _put("Chest", 10) as Chest
		(_put("Pail", 13) as FishPail).fish = 20
	if box == null or src == null:
		return -1.0
	box.owner_uid = WormPets.uid_of(player)
	src.owner_uid = WormPets.uid_of(player)
	src.receive_item(IDs.I.GLASS, LOAD + 4)
	box.set_order(0, IDs.I.GLASS)
	box.want_n[0] = LOAD
	if not clockwork:
		_hire(box.carrier)
	var spent: float = await _clock(func() -> bool: return box.done())
	_wipe()
	await _settle()
	return spent
