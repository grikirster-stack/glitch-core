extends ScenarioBase
## Хозяйство слушает свет (docs/adr/0036-farm-light.md, docs/workers.md § 3): луч у рабочего места —
## приказ котику. Площадка в небе над лагерем, постройки ставит код.
##  * луч слушают корзина, тележка, верстак, удочка, пенёк, прилавок и ящик заказа; сторож — нет;
##  * красный (и от огонька): место стоит, новую рыбку за смену не берёт, работник уходит туда, где
##    есть дело; погас — работает снова; синий — не приказ; красный главнее зелёного;
##  * зелёный: котик приходит сразу и не уходит, хотя другое место заждалось;
##  * сильный белый ночью: мастер работает за ещё одну рыбку; нет дела — спит и рыбку не берёт;
##    рыбок только на рассвет — спит; погас — ложится, загорелся снова — встаёт без новой платы;
##  * закат и погасший луч ходку прерывают, а груз тележки не пропадает;
##  * красный у прилавка: новые не приходят, пришедшего обслужат; зелёный зовёт продавца и при хозяине;
##    причина и приказ доходят до клиента записью сети;
##  * красный у ящика заказа: носильщик стоит; белый ночью — носит за ещё одну рыбку;
##  * датчик «ПУСТО» и «ЯЩИК» — у каждой ёмкости хозяйства; сохранение помнит приказ и ночь;
##  * «Пруд дышит»: рыбы меньше половины — удочка ждёт, подросла — ловит; трое рыбаков со схемой
##    приносят больше, чем без неё (счёт на бумаге, двадцать смен);
##  * пять схем тетради строятся по призраку и работают; «Заводной подвоз» набирает заказ, встаёт и
##    начинает снова, когда из ящика взяли; ленту игрока призрак схемы не стирает;
##  * горелка: красный луч огонька — «стой», уголь ждёт в топке; погас — горит дальше; сильный красный,
##    зелёный и выключенный рубильник — не о том; приказ помнит сохранение, по сети она не горит.

const FLOOR_W: int = 44
## Клетки площадки: копилка, сундук, верстак; огонёк и рычаг светят на верстак слева.
const EMBER_X: int = 0
const LEVER_X: int = 2
const BENCH_X: int = 4
const CHEST_X: int = 5
const PAIL_X: int = 8
const ROD_X: int = 14
const POND_X: int = 15
const POND_W: int = 12

var _o: Vector2i = Vector2i.ZERO
var _day0: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_day0 = Game.day_number
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(PAIL_X + 2, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	Fishery.ensure()
	await wait(0.3)
	_who_listens()
	_senses()
	await _red()
	await _green()
	await _night()
	await _cargo()
	await _shop()
	await _carrier()
	await _burner_order()
	await _pond()
	_paper()
	await _schemes()
	await _clockwork()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		for y in range(_o.y + 1, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE)


func _put(kind: String, x: int, dir: int = 0, dy: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, dy), dir)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _wipe() -> void:
	for c in World.machines.keys():
		if (c as Vector2i).x >= _o.x - 3 and (c as Vector2i).x < _o.x + FLOOR_W + 3 and (c as Vector2i).y <= _o.y + 4:
			var m = World.machines[c]
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(c)
	Game.workers_waiting.clear()


func _hire(w: Workplace, name_i: int = 0) -> void:
	w.take_worker(name_i, Game.day_number, w.cell)
	w.state = Workplace.St.IDLE
	w._timer = 0.1


## Верстак с припасом на датчики, сундук и копилка с рыбками.
func _bench(fish: int = 20) -> WorkBench:
	var pail: FishPail = _put("Pail", PAIL_X) as FishPail
	pail.fish = fish
	var chest: Chest = _put("Chest", CHEST_X) as Chest
	_stock(chest)
	var bench: WorkBench = _put("Bench", BENCH_X) as WorkBench
	bench._set_queue([IDs.I.SENSOR])
	return bench


func _stock(chest: Chest) -> void:
	for i in chest.slots.size():
		chest.slots[i] = ItemStack.new()
	chest.slots[0] = ItemStack.new(IDs.I.GLASS, 60)
	chest.slots[1] = ItemStack.new(IDs.I.COPPER_INGOT, 60)
	chest.slots[2] = ItemStack.new(IDs.I.STONE, 60)


## Огонёк цвета color и рычаг: светит на верстак, когда рычаг включён.
func _wire(color: int) -> Lever:
	var e: Ember = _put("Ember", EMBER_X) as Ember
	e.add_coal(Balance.EMBER_FUEL_MAX)
	e.set_color(color)
	return _put("Lever", LEVER_X) as Lever


func _dig_pond(x0: int, w: int) -> void:
	for x in range(_o.x + x0, _o.x + x0 + w):
		for y in [_o.y + 1, _o.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)


func _pail() -> FishPail:
	return World.machines.get(_o + Vector2i(PAIL_X, 0)) as FishPail


# ------------------------------------------------------------------ КТО СЛУШАЕТ, ЧТО ВИДИТ ДАТЧИК

func _who_listens() -> void:
	var deaf: Array = []
	for kind in ["Basket", "Cart", "Bench", "Rod", "Lumber", "Stall", "OrderBox", "Burner"]:
		var m: MachineBase = MachineBase.create(kind)
		if not m.beam_passer or not m.beam_logic:
			deaf.append(kind)
		m.free()
	var guard: MachineBase = MachineBase.create("Guard")
	ok("луч слушают корзина, тележка, верстак, удочка, пенёк, прилавок, ящик заказа и горелка; сторож — нет", deaf.is_empty() and not guard.beam_passer, str(deaf))
	guard.free()


func _senses() -> void:
	var bad: Array = []
	var chest: Chest = _put("Chest", 0) as Chest
	if not chest.sense_low() or chest.sense_full():
		bad.append("пустой сундук")
	chest.receive_item(IDs.I.STONE, 1)
	if chest.sense_low():
		bad.append("сундук с камнем")
	var box: OrderBox = _put("OrderBox", 1) as OrderBox
	if box.sense_low():
		bad.append("ящик без заказа")
	box.set_order(0, IDs.I.GLASS)
	if not box.sense_low() or box.sense_full():
		bad.append("заказ не набран")
	box.put(IDs.I.GLASS, box.target(IDs.I.GLASS))
	if box.sense_low() or not box.sense_full():
		bad.append("заказ набран")
	var acc: Accumulator = _put("Accumulator", 2) as Accumulator
	acc.color = Beams.W
	acc.stored = 0.0
	if not acc.sense_low():
		bad.append("пустой накопитель")
	acc.stored = Balance.ACCUMULATOR_CAP
	if acc.sense_low() or not acc.sense_full():
		bad.append("полный накопитель")
	var ember: Ember = _put("Ember", 3) as Ember
	if not ember.sense_low():
		bad.append("огонёк без угля")
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	if ember.sense_low() or not ember.sense_full():
		bad.append("огонёк с углём")
	var burner: Burner = _put("Burner", 4) as Burner
	if not burner.sense_low() or burner.sense_full():
		bad.append("пустая горелка")
	var feeder: WormFeeder = _put("WormFeeder", 5) as WormFeeder
	if feeder == null or not feeder.sense_low() or feeder.sense_full():
		bad.append("пустая кормушка")
	ok("датчик понимает сундук, ящик заказа, накопитель, огонёк, горелку и кормушку", bad.is_empty(), ", ".join(PackedStringArray(bad)))
	_wipe()


# ------------------------------------------------------------------ ГОРЕЛКА

func _burner_order() -> void:
	_wipe()
	_clear_yard()
	var burner: Burner = _put("Burner", BENCH_X, 3) as Burner
	burner.add_fuel(IDs.I.COAL, 3)
	# Сильный красный чужой горелки — не приказ: в старых мирах горелки стоят и под такими лучами.
	var other: Burner = _put("Burner", BENCH_X + 6, 2) as Burner
	other.add_fuel(IDs.I.COAL, 3)
	await wait(0.6)
	var strong: bool = burner.burning() and other.burning() and World.beams.color_at(burner.cell + Vector2i(1, 0)) == Beams.R
	remove_machine(other.cell)
	var lever: Lever = _wire(Beams.G)
	lever.set_on(true)
	await wait(0.4)
	ok("горелке сильный красный и тонкий зелёный — не приказ", strong and burner.burning() and not burner.light_stop)
	(World.machines[_o + Vector2i(EMBER_X, 0)] as Ember).set_color(Beams.R)
	var stopped: bool = await wait_until(func() -> bool: return burner.light_stop, 1.0)
	await _settle()
	var left: float = burner.burn_left
	var units: int = burner.fuel_units()
	await wait(1.0)
	ok("красный луч огонька: горелка стоит, уголь ждёт", stopped and not burner.burning() and burner.enabled
			and is_equal_approx(burner.burn_left, left) and burner.fuel_units() == units and burner.beam_emit().is_empty()
			and World.beams.color_at(burner.cell + Vector2i.UP) == 0 and not burner.paper_ignite(), "осталось %.1f с" % burner.burn_left)
	ok("подсказка говорит, почему горелка стоит", UI.hud.burner_hint(burner).begins_with(HUD.HINT_BURNER_LIGHT)
			and UI.hud._pickup_line(burner).begins_with(HUD.HINT_BURNER_LIGHT), UI.hud.burner_hint(burner))
	var copy: Burner = MachineBase.create("Burner") as Burner
	copy.load_state(burner.save_state())
	var twin: Burner = MachineBase.create("Burner") as Burner
	twin.apply_net_state(burner.net_state())
	ok("сохранение помнит приказ, в сети горелка тоже не горит", copy.light_stop and not copy.burning()
			and copy.fuel_units() == units and not twin.burning() and twin.enabled)
	copy.free()
	twin.free()
	lever.set_on(false)
	var again: bool = await wait_until(func() -> bool: return burner.burning(), 1.0)
	ok("луч погас — горит с того же места", again and burner.burn_left <= left and burner.burn_left > left - 1.0
			and burner.fuel_units() == units, "%.1f из %.1f с" % [burner.burn_left, left])
	_wipe()
	await _settle()


# ------------------------------------------------------------------ КРАСНЫЙ И ЗЕЛЁНЫЙ

func _red() -> void:
	var bench: WorkBench = _bench()
	var lever: Lever = _wire(Beams.R)
	_hire(bench)
	var works: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 3.0)
	lever.set_on(true)
	var stopped: bool = await wait_until(func() -> bool:
		return bench.state == Workplace.St.IDLE and bench.why == Workplace.Why.STOP, Balance.BENCH_EVERY + 4.0)
	var text: String = bench.status_line()
	ok("красный луч огонька: мастер доделал вещь и стоит, подпись говорит почему", works and stopped and text.contains("красный луч"), text)
	# Новая смена: рыбку за стояние не берут.
	Game.day_number += 1
	var fish: int = _pail().fish
	await wait(Balance.WORKER_PAY_CHECK + 1.5)
	ok("под красным лучом рыбку за новую смену не берут", _pail().fish == fish and bench.paid_day != Game.day_number
			and bench.why == Workplace.Why.STOP, "в копилке %d → %d" % [fish, _pail().fish])
	lever.set_on(false)
	var again: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, Balance.WORKER_PAY_CHECK + 4.0)
	ok("луч погас — взял рыбку и работает", again and _pail().fish == fish - Balance.WORKER_PAY, "в копилке %d" % _pail().fish)
	# Есть другое место с делом: котик уходит туда.
	_dig_pond(POND_X, POND_W)
	var rod: WorkRod = _put("Rod", ROD_X) as WorkRod
	rod._look()
	rod.body()["fish"] = 10.0
	rod._look()
	lever.set_on(true)
	var left: bool = await wait_until(func() -> bool: return rod.worker > 0 and bench.worker == 0, Balance.BENCH_EVERY + 12.0)
	ok("красный луч у верстака, а у удочки дело — котик ушёл рыбачить", left)
	var free: String = bench.status_line()
	ok("пустое место под красным лучом говорит о луче", free.contains("красный луч"), free)
	lever.set_on(false)
	await _settle()
	# Синий — не приказ; красный вместе с зелёным — «стой».
	(World.machines[_o + Vector2i(EMBER_X, 0)] as Ember).set_color(Beams.B)
	lever.set_on(true)
	await _settle()
	var blue: int = bench.light_cmd
	var up: Ember = _put("Ember", BENCH_X, 1, -2) as Ember
	up.add_coal(2)
	up.set_color(Beams.G)
	(World.machines[_o + Vector2i(EMBER_X, 0)] as Ember).set_color(Beams.R)
	await _settle()
	ok("синий луч — не приказ; красный главнее зелёного", blue == 0 and bench.told_stop() and not bench.told_call(),
			"синий %d, оба %d" % [blue, bench.light_cmd])
	remove_machine(_o + Vector2i(BENCH_X, -2))
	lever.set_on(false)
	await _settle()


func _green() -> void:
	var bench: WorkBench = World.machines.get(_o + Vector2i(BENCH_X, 0)) as WorkBench
	var rod: WorkRod = World.machines.get(_o + Vector2i(ROD_X, 0)) as WorkRod
	var lever: Lever = World.machines.get(_o + Vector2i(LEVER_X, 0)) as Lever
	(World.machines[_o + Vector2i(EMBER_X, 0)] as Ember).set_color(Beams.G)
	rod.body()["fish"] = 11.0
	var fishing: bool = await wait_until(func() -> bool: return rod.worker > 0 and rod.state == Workplace.St.WORK, 8.0)
	lever.set_on(true)
	await _settle()
	var called: bool = fishing and bench.worker == 0 and bench.told_call() and bench.urgent()
	var watch: float = rod.watch_time()
	var came: bool = await wait_until(func() -> bool: return bench.worker > 0, rod._trip + 4.0)
	ok("зелёный луч зовёт сразу: рыбак кончил ходку и пошёл к верстаку, не достояв вахту", called and came
			and watch < Balance.WORKER_WATCH, "вахта %.0f с" % watch)
	# Удочка заждалась, а луч держит мастера.
	await wait(Balance.WORKER_WATCH + Balance.WORKER_FAIR_WAIT + 8.0)
	var held: bool = bench.worker > 0 and rod.worker == 0 and rod.want_time() > Balance.WORKER_FAIR_WAIT
	lever.set_on(false)
	var gone: bool = await wait_until(func() -> bool: return rod.worker > 0, Balance.BENCH_EVERY + 12.0)
	ok("пока горит зелёный, мастер не уходит; погас — ушёл туда, где заждались", held and gone,
			"удочка ждала %.0f с" % rod.want_time())
	_wipe()
	await _settle()


# ------------------------------------------------------------------ НОЧНАЯ СМЕНА

func _night() -> void:
	var bench: WorkBench = _bench(2)
	var acc: Accumulator = _put("Accumulator", EMBER_X) as Accumulator
	acc.color = Beams.W
	acc.stored = Balance.ACCUMULATOR_CAP
	acc.mode = Accumulator.MODE_EMIT
	_hire(bench)
	var chest: Chest = World.machines[_o + Vector2i(CHEST_X, 0)] as Chest
	await wait(1.0)
	ok("днём белый луч ничего не меняет", bench.told_night() and bench.state != Workplace.St.SLEEP and bench.night_day != Game.day_number)
	UI.hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var made: int = chest_count(chest, IDs.I.SENSOR)
	var up: bool = await wait_until(func() -> bool: return bench.night_on() and bench.state == Workplace.St.WORK, Balance.WORKER_PAY_CHECK + 4.0)
	ok("ночь, белый луч — мастер берёт ещё рыбку и работает", up and _pail().fish == 2 - Balance.WORKER_NIGHT_PAY,
			"в копилке %d, %s" % [_pail().fish, bench.status_line()])
	ok("о ночной смене сказано один раз", note_has("ночную смену"), " | ".join(PackedStringArray(note_texts())))
	await wait(Balance.BENCH_EVERY * 2.0 + 4.0)
	ok("ночью вещи делаются", chest_count(chest, IDs.I.SENSOR) > made, "%d → %d" % [made, chest_count(chest, IDs.I.SENSOR)])
	var kept: Dictionary = bench.save_state()
	ok("сохранение помнит приказ света и оплаченную ночь", int(kept.get("light", 0)) == Workplace.LIGHT_NIGHT
			and int((kept["worker"] as Dictionary).get("night", -1)) == Game.day_number, str(kept.get("light", 0)))
	# Погас — спит; зажёгся — встал без новой платы.
	acc.mode = Accumulator.MODE_STORE
	acc.stored = 0.0
	var slept: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.SLEEP, 2.0)
	ok("мастер спит — и по E сказано, что спит", slept and bench.status_line().contains("спит"), bench.status_line())
	acc.color = Beams.W
	acc.stored = Balance.ACCUMULATOR_CAP
	acc.mode = Accumulator.MODE_EMIT
	var woke: bool = await wait_until(func() -> bool: return bench.state == Workplace.St.WORK, 4.0)
	ok("луч погас — мастер лёг спать, загорелся — встал, и вторую рыбку за ночь не взял", slept and woke and _pail().fish == 1,
			"в копилке %d" % _pail().fish)
	# Рыбок только на рассвет — спит.
	Game.day_number += 1
	bench.paid_day = Game.day_number
	await wait(Balance.WORKER_PAY_CHECK + 1.5)
	ok("рыбок только на утро — ночью спит и говорит почему", bench.state == Workplace.St.SLEEP and _pail().fish == 1
			and bench.status_line().contains("мало рыбок"), bench.status_line())
	# Копилка с рыбками есть, но замурована в полу: зона до места не дотянулась.
	remove_machine(_pail().cell)
	var walled: FishPail = _put("Pail", 2, 0, 3) as FishPail
	walled.fish = 10
	await wait(Balance.WORKER_PAY_CHECK + 1.5)
	ok("копилка с рыбками не достаёт до места — ночью сказано про зону, а не «мало рыбок»", bench.linked_pail() == null
			and bench.state == Workplace.St.SLEEP and walled.fish == 10
			and bench.status_line().contains("вне зон копилок"), bench.status_line())
	remove_machine(walled.cell)
	World.set_tile(_o.x + 2, _o.y + 3, IDs.T.STONE)
	# Рыбок вдоволь, а делать нечего.
	(_put("Pail", PAIL_X) as FishPail).fish = 10
	bench._set_queue([])
	await wait(Balance.WORKER_PAY_CHECK + 1.5)
	ok("дела нет — ночью спит и рыбку не берёт", bench.state == Workplace.St.SLEEP and _pail().fish == 10
			and bench.status_line().contains("нет дела"), bench.status_line())
	# Огонёк белым не светит, а луч огонька через стекло — тонкий: смену он не начинает.
	bench._set_queue([IDs.I.SENSOR])
	remove_machine(acc.cell)
	await _settle()
	ok("без сильного белого луча ночной смены нет", not bench.told_night())
	# Горелка белым не светит: на угле её луч верстаку — «стой», на медной руде — «сюда», но не ночная смена.
	var burner: Burner = _put("Burner", EMBER_X, 0) as Burner
	burner.add_fuel(IDs.I.COAL, 5)
	await _settle()
	ok("горелка на угле ночью верстаку — «стой», а не ночная смена", burner.burning() and bench.told_stop() and not bench.told_night())
	remove_machine(burner.cell)
	burner = _put("Burner", EMBER_X, 0) as Burner
	burner.add_fuel(IDs.I.COPPER_ORE, 5)
	await _settle()
	ok("на медной руде — «сюда», но ночью он спит", burner.burning() and bench.told_call() and not bench.told_night())
	remove_machine(burner.cell)
	await _settle()
	Game.time_of_day = 0.3
	await wait(1.5)
	ok("рассвело — работает как обычно", bench.state == Workplace.St.WORK or bench.state == Workplace.St.IDLE, bench.status_line())
	_wipe()
	await _settle()


# ------------------------------------------------------------------ ГРУЗ НЕ ПРОПАДАЕТ

func _cargo() -> void:
	var pail: FishPail = _put("Pail", PAIL_X) as FishPail
	pail.fish = 5
	var src: Chest = _put("Chest", 0) as Chest
	src.receive_item(IDs.I.STONE, 20)
	var cart: WorkCart = _put("Cart", 1) as WorkCart
	var dst: Chest = _put("Chest", 7) as Chest
	_hire(cart)
	var loaded: bool = await wait_until(func() -> bool: return cart._carry_n > 0 and cart.state == Workplace.St.WORK, 5.0)
	var kept: Dictionary = cart.save_state()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await wait_until(func() -> bool: return cart.state == Workplace.St.SLEEP, 2.0)
	var total: int = chest_count(src, IDs.I.STONE) + chest_count(dst, IDs.I.STONE)
	ok("закат посреди ходки: груз тележки вернулся в сундук", loaded and total == 20 and cart._carry_n == 0, "камней %d из 20" % total)
	ok("груз в пути есть в сохранении", (kept.get("cargo", []) as Array).size() == 2, str(kept.get("cargo")))
	Game.time_of_day = 0.3
	_wipe()
	await _settle()


# ------------------------------------------------------------------ ПРИЛАВОК И НОСИЛЬЩИК

func _shop() -> void:
	Game.farm.clear()
	(_put("Pail", PAIL_X) as FishPail).fish = 10
	var chest: Chest = _put("Chest", CHEST_X) as Chest
	var stall: Stall = _put("Stall", BENCH_X) as Stall
	var lever: Lever = _wire(Beams.R)
	var opened: bool = await wait_until(func() -> bool: return stall.why == Stall.Why.OPEN, 3.0)
	var st: Dictionary = Farm.state(stall.owner_uid)
	stall._next_t = 0.05
	await wait_until(func() -> bool: return stall.queue.size() == 1, 3.0)
	lever.set_on(true)
	var closed: bool = await wait_until(func() -> bool: return stall.why == Stall.Why.CLOSED, 3.0)
	stall._next_t = 0.05
	await wait(2.0)
	ok("красный луч закрывает прилавок: новые покупатели не приходят, пришедший стоит", opened and closed
			and int(st["came"]) == 1 and stall.queue.size() == 1, "пришло %d, в очереди %d" % [int(st["came"]), stall.queue.size()])
	# Клиент узнаёт причину и приказ из записи сети.
	stall.seller.worker = 1
	stall.seller.state = Workplace.St.IDLE
	stall.seller.why = Workplace.Why.STOP
	var copy: Stall = MachineBase.create("Stall") as Stall
	copy.apply_net_state(stall.net_state())
	ok("запись сети несёт «закрыт» и причину продавца", copy.why == Stall.Why.CLOSED and copy.seller.why == Workplace.Why.STOP
			and copy.seller.state == Workplace.St.IDLE, "прилавок %d, продавец %d" % [copy.why, copy.seller.why])
	copy.free()
	# Пришедшего продавец обслужит и под красным.
	var guest: Dictionary = stall.queue[0]
	chest.receive_item(int(guest["id"]), int(guest["n"]))
	_hire(stall.seller)
	var hearts: int = int(st["hearts"])
	var served: bool = await wait_until(func() -> bool: return int(st["hearts"]) > hearts, Balance.STALL_ARRIVE + 12.0)
	var rests: bool = await wait_until(func() -> bool: return stall.seller.why == Workplace.Why.STOP, 4.0)
	ok("под красным лучом пришедшего обслужили, и продавец свободен", served and rests, stall.seller.status_line())
	await wait_until(func() -> bool: return stall.queue.is_empty(), 6.0)
	ok("у пустого закрытого прилавка строка по E говорит о луче", Tr.shown(stall.status_pack()).contains("красный луч"),
			Tr.shown(stall.status_pack()))
	# Остальным покупателям дня товар кладём заранее: хозяин не у прилавка, и без товара никто не придёт.
	for ask in (st["plan"] as Array).slice(int(st["came"])):
		chest.receive_item(int(ask[0]), int(ask[1]))
	lever.set_on(false)
	stall._next_t = 0.05
	var back: bool = await wait_until(func() -> bool: return stall.why == Stall.Why.OPEN and int(st["came"]) > 1, 4.0)
	ok("луч погас — покупатели снова идут", back, "пришло %d" % int(st["came"]))
	(World.machines[_o + Vector2i(EMBER_X, 0)] as Ember).set_color(Beams.G)
	var calm: bool = not stall.seller.urgent()
	lever.set_on(true)
	await _settle()
	ok("зелёный луч зовёт продавца, даже когда хозяин рядом", calm and stall.seller.urgent() and stall.why == Stall.Why.OPEN)
	_wipe()
	Game.farm.clear()
	await _settle()


func _carrier() -> void:
	var pail: FishPail = _put("Pail", PAIL_X) as FishPail
	pail.fish = 10
	var src: Chest = _put("Chest", PAIL_X + 3) as Chest
	src.receive_item(IDs.I.GLASS, 60)
	var box: OrderBox = _put("OrderBox", BENCH_X) as OrderBox
	box.set_order(0, IDs.I.GLASS)
	var lever: Lever = _wire(Beams.R)
	lever.set_on(true)
	await _settle()
	_hire(box.carrier)
	await wait(4.0)
	ok("красный луч у ящика заказа: носильщик стоит", box.have(IDs.I.GLASS) == 0 and box.carrier.why == Workplace.Why.STOP,
			"%d, %s" % [box.have(IDs.I.GLASS), box.carrier.status_line()])
	lever.set_on(false)
	var brought: bool = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) > 0, 20.0)
	ok("погас — несёт", brought)
	# Ночь: накопитель светит белым.
	remove_machine(_o + Vector2i(LEVER_X, 0))
	remove_machine(_o + Vector2i(EMBER_X, 0))
	var acc: Accumulator = _put("Accumulator", EMBER_X) as Accumulator
	acc.color = Beams.W
	acc.stored = Balance.ACCUMULATOR_CAP
	acc.mode = Accumulator.MODE_EMIT
	for k in 4:
		box.step(0, true)
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var had: int = box.have(IDs.I.GLASS)
	var night: bool = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) > had, 25.0)
	ok("ночью под белым лучом носильщик носит дальше", night and box.carrier.night_on(), box.carrier.status_line())
	Game.time_of_day = 0.3
	_wipe()
	await _settle()


# ------------------------------------------------------------------ ПРУД

func _pond() -> void:
	(_put("Pail", PAIL_X) as FishPail).fish = 10
	_dig_pond(POND_X, POND_W)
	var e: Ember = _put("Ember", ROD_X - 3) as Ember
	e.add_coal(Balance.EMBER_FUEL_MAX)
	e.set_color(Beams.R)
	var s: BeamSensor = _put("Sensor", ROD_X - 1, BeamSensor.MODE_LOW) as BeamSensor
	var rod: WorkRod = _put("Rod", ROD_X) as WorkRod
	rod._look()
	var cap: int = rod.fish_cap
	rod.body()["fish"] = float(cap) * 0.3
	rod._look()
	_hire(rod)
	var rests: bool = await wait_until(func() -> bool: return s.on and rod.why == Workplace.Why.STOP, 5.0)
	ok("рыбы меньше половины — датчик «ПУСТО» пускает красный луч, удочка ждёт", rests, "рыб %d из %d" % [rod.fish_n, cap])
	rod.body()["fish"] = float(cap) * 0.8
	var fishes: bool = await wait_until(func() -> bool: return not s.on and rod.state == Workplace.St.WORK, 6.0)
	ok("рыба подросла — рыбак снова ловит", fishes, "рыб %d из %d" % [rod.fish_n, cap])
	_wipe()
	await _settle()


## Улов трёх рыбаков за двадцать смен на бумаге: без схемы и со схемой у двух удочек из трёх.
func _paper() -> void:
	var plain: int = _paper_catch(false)
	var breathing: int = _paper_catch(true)
	ok("трое рыбаков за двадцать смен со схемой «Пруд дышит» ловят больше", breathing > plain and plain > 0,
			"без схемы %d, со схемой %d" % [plain, breathing])


func _paper_catch(scheme: bool) -> int:
	_wipe()
	for k in 3:
		(_put("Pail", k * 2) as FishPail).fish = 5
	_dig_pond(POND_X, POND_W)
	var rods: Array = []
	for at in [[ROD_X, 0], [ROD_X - 2, 0], [POND_X + POND_W, 0]]:
		var rod: WorkRod = _put("Rod", int(at[0])) as WorkRod
		rod._look()
		rods.append(rod)
		_hire(rod, rods.size())
	if scheme:
		# Датчик над удочкой смотрит на её пруд; луч уже считан — приказ ставим как в игре.
		for k in 2:
			var rod: WorkRod = rods[k]
			(_put("Sensor", rod.cell.x - _o.x, BeamSensor.MODE_LOW, -1) as BeamSensor).on = false
	(rods[0] as WorkRod).body()["fish"] = 8.0
	var out: Dictionary = Away.apply(Balance.DAY_LENGTH * 20.0)
	var farm: Dictionary = out.get("farm", {})
	return int(farm.get("caught", 0))


# ------------------------------------------------------------------ ТЕТРАДЬ СХЕМ

func _schemes() -> void:
	_wipe()
	_clear_yard()
	await _settle()
	var was: bool = Game.creative
	Game.creative = true
	var broken: Array = []
	for title in ["Пруд дышит", "Заказ зовёт", "Ночная смена", "Сначала заказ"]:
		var page: Dictionary = {}
		for p in SchemeBook.PAGES:
			if String(p["title"]) == title:
				page = p
		if page.is_empty() or SchemeBook.clean(page).is_empty():
			broken.append("%s: нет страницы" % title)
			continue
		if title == "Пруд дышит":
			_dig_pond(9, 6)
		var g: GhostPlan = GhostPlan.start(page, _o + Vector2i(5, 0))
		if g == null:
			broken.append("%s: призрака нет" % title)
			continue
		g.build_all()
		await wait(1.0)
		var place: Workplace = null
		for m in World.machines.values():
			if m is Workplace and is_instance_valid(m) and absi((m as Workplace).cell.x - _o.x) < FLOOR_W and absi((m as Workplace).cell.y - _o.y) < 6:
				place = m
		var fine: bool = place != null and g_done(g)
		if title == "Сначала заказ":
			fine = g_done(g)
		if fine:
			match title:
				"Пруд дышит":
					var rod: WorkRod = place as WorkRod
					rod._look()
					rod.body()["fish"] = float(rod.fish_cap) * 0.3
					fine = await wait_until(func() -> bool: return place.told_stop(), 4.0)
				"Заказ зовёт":
					var box: OrderBox = null
					for m in World.machines.values():
						if m is OrderBox and absi((m as OrderBox).cell.x - _o.x) < FLOOR_W:
							box = m
					fine = box != null and not place.told_call()
					if fine:
						box.set_order(0, IDs.I.GLASS)
						fine = await wait_until(func() -> bool: return place.told_call(), 2.0)
				"Сначала заказ":
					var shop: Stall = null
					var need: OrderBox = null
					for m in World.machines.values():
						if m is Stall and absi((m as Stall).cell.x - _o.x) < FLOOR_W:
							shop = m
						elif m is OrderBox and absi((m as OrderBox).cell.x - _o.x) < FLOOR_W:
							need = m
					fine = shop != null and need != null
					if fine:
						shop.stamp(player)
						need.set_order(0, IDs.I.GLASS)
						fine = await wait_until(func() -> bool: return shop.why == Stall.Why.CLOSED, 3.0)
						need.put(IDs.I.GLASS, need.target(IDs.I.GLASS))
						fine = fine and await wait_until(func() -> bool: return shop.why == Stall.Why.OPEN, 3.0)
				_:
					for m in World.machines.values():
						if m is Accumulator:
							(m as Accumulator).stored = 60.0
							(m as Accumulator).color = Beams.W
					Game.time_of_day = Balance.NIGHT_START + 0.03
					fine = await wait_until(func() -> bool: return place.told_night(), 3.0)
					Game.time_of_day = 0.3
		if not fine:
			broken.append("%s: приказ %d" % [title, place.light_cmd if place != null else -1])
		if is_instance_valid(g):
			g.queue_free()
		GhostPlan.active = null
		_wipe()
		_clear_yard()
		await _settle()
	Game.creative = was
	ok("«Пруд дышит», «Заказ зовёт», «Ночная смена» и «Сначала заказ» строятся по призраку и командуют местом", broken.is_empty(), " | ".join(PackedStringArray(broken)))


## «Заводной подвоз»: котик без платы набирает заказ, встаёт и начинает снова, когда из ящика взяли.
func _clockwork() -> void:
	var was: bool = Game.creative
	Game.creative = true
	var page: Dictionary = {}
	for p in SchemeBook.PAGES:
		if String(p["title"]) == "Заводной подвоз":
			page = p
	var g: GhostPlan = GhostPlan.start(page, _o + Vector2i(5, 0))
	g.build_all()
	await wait(0.6)
	Game.creative = was
	var at: Vector2i = _o + Vector2i(5, 0)
	var con: ClockworkConsole = World.machines.get(at + Vector2i(3, 0)) as ClockworkConsole
	var box: OrderBox = World.machines.get(at + Vector2i(2, 0)) as OrderBox
	var src: Chest = World.machines.get(at + Vector2i(5, 0)) as Chest
	var built: bool = con != null and box != null and src != null
	ok("«Заводной подвоз» встал, на пульте готовая лента", built and con.tape_text() == ClockworkConsole.STARTERS[0]
			and con.starter() == 0, con.tape_text() if con != null else "нет пульта")
	if not built:
		return
	await wait(1.5)
	var quiet: bool = con.runs == 0
	# Заказ есть, а сундук пуст: котик ждёт у сундука и с места не уходит.
	box.set_order(0, IDs.I.GLASS)
	var need: int = box.target(IDs.I.GLASS)
	await wait(5.0)
	ok("ящик заказа знает, кто ему везёт", FarmBoard.order_trouble(box, IDs.I.GLASS) == "", Tr.shown(FarmBoard.order_trouble(box, IDs.I.GLASS)))
	ok("заказа нет — котик стоит; сундук пуст — ждёт у сундука", quiet and con.state == ClockworkConsole.St.FAIL
			and con.why == ClockworkConsole.Why.EMPTY and con.where() == con.home(), "пусков %d, причина %d" % [con.runs, con.why])
	src.receive_item(IDs.I.GLASS, need + 6)
	var filled: bool = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) >= need, 8.0 * ceilf(float(need) / float(Balance.CLOCKWORK_CARRY)) + 8.0)
	var total: int = box.have(IDs.I.GLASS) + chest_count(src, IDs.I.GLASS) + con.hold_n
	ok("датчик, мигалка и пульт набирают заказ без работника, ничего не теряя", filled and total == need + 6,
			"в ящике %d из %d, всего %d" % [box.have(IDs.I.GLASS), need, total])
	await wait_until(func() -> bool: return con.state != ClockworkConsole.St.RUN, 5.0)
	var runs: int = con.runs
	await wait(3.0)
	ok("заказ набран — котик стоит у пульта", con.runs == runs and con.where() == con.home(), "пусков %d → %d" % [runs, con.runs])
	box.take_any(IDs.I.GLASS)
	var again: bool = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) >= need, 10.0)
	ok("взяли из ящика — котик довёз", again, "в ящике %d" % box.have(IDs.I.GLASS))
	con.set_tape("шаг, кругом")
	GhostPlan.configure(con, 0, 0)
	ok("свою ленту призрак схемы не стирает", con.tape_text() == "шаг, кругом" and GhostPlan.mode_of(con) == -1, con.tape_text())
	if is_instance_valid(g):
		g.queue_free()
	GhostPlan.active = null
	_wipe()
	await _settle()


static func g_done(g: GhostPlan) -> bool:
	return not is_instance_valid(g) or g.pending() == 0


## Лучи пересчитаны, и приказ прошлого прохода вступил в силу.
func _settle() -> void:
	for k in 2:
		World.beams.mark_dirty()
		await await_frame()
		await await_frame()


func _cleanup() -> void:
	_wipe()
	clear_cells(_o + Vector2i(-3, -6), _o + Vector2i(FLOOR_W + 2, 4))
	Game.waters_key = ""
	Game.waters = []
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
