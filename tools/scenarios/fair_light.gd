extends ScenarioBase
## Очки ярмарки за двор, который работает сам (docs/adr/0036-farm-light.md, ADR-034). Площадка в небе:
## огонёк → рычаг → датчик → верстак, над датчиком сундук.
##  * датчик «ПУСТО» сам дважды сменил приказ верстаку — +3 очка смены в плюсе, строка в ленте одна;
##  * рычаг, смена режима рукой и первая проверка нового датчика — не в счёт; чужой датчик — тоже;
##  * смена не в плюсе очков за автоматику не даёт, и журнал говорит об этом;
##  * заводной котик, пущенный лучом, дважды довёз груз в ящик заказа — тоже +3; пущенный рукой — нет;
##  * сохранение и личный снимок помнят счёт, старая книга из четырёх чисел читается, кривая — нет;
##  * рассвет считает очки и начинает счёт заново; не участнику двор не говорит ничего;
##  * строки переведены и влезают на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const FLOOR_W: int = 30
const NOTE: String = "двор работает сам"

var _o: Vector2i = Vector2i.ZERO
var _uid: int = 0
var _day0: int = 0
var _lever: Lever = null
var _sensor: BeamSensor = null
var _chest: Chest = null
var _bench: WorkBench = null


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(14, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	await wait(0.3)
	await _wire()
	await _quiet()
	ok("двор в ярмарке", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	_dawn()
	await _sensor_runs()
	_saved()
	await _shift()
	await _clockwork()
	_fits()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		World.set_tile(x, _o.y + 1, IDs.T.STONE)


func _put(kind: String, x: int, dir: int = 0, dy: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, dy), dir)
	if m == null:
		return null
	m.placed_by = _uid
	if m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _wire() -> void:
	var ember: Ember = _put("Ember", 0) as Ember
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	ember.set_color(Beams.R)
	_lever = _put("Lever", 1) as Lever
	_chest = _put("Chest", 2, 0, -1) as Chest
	_chest.receive_item(IDs.I.STONE, 1)
	_sensor = _put("Sensor", 2, BeamSensor.MODE_LOW) as BeamSensor
	_bench = _put("Bench", 4) as WorkBench
	_lever.set_on(true)
	await wait(0.6)
	ok("в сундуке есть камень — датчик «ПУСТО» молчит, верстаку не светит", not _sensor.on and _bench.light_cmd == 0)


func _fill(full: bool) -> bool:
	_chest.slots[0] = ItemStack.new(IDs.I.STONE, 1) if full else ItemStack.new()
	return await wait_until(func() -> bool: return _bench.stop_lit() != full, 2.0)


func _runs() -> int:
	return Fair.light_runs(Game.fair.view(player).get("cash", []))


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, false)
	Game.time_of_day = 0.3


func _board_has(part: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if (String(row["name"]) + " " + String(row["text"])).contains(part):
				return true
	return false


# ------------------------------------------------------------------ ДАТЧИК

## Мирный строитель: схема работает, а ярмарка не вмешивается ни строкой, ни книгой.
func _quiet() -> void:
	UI.hud.clear_notes()
	var moved: bool = true
	for full in [false, true, false, true]:
		moved = await _fill(full) and moved
	ok("не участник ярмарки: схема работает, ни книги, ни строки", moved and Game.fair.view(player).is_empty()
			and not note_has(NOTE) and not _board_has("Автоматика"))


func _sensor_runs() -> void:
	# Последнее переключение было до вступления: устарело.
	await wait(float(BeamSensor.TRIP_TICKS) / 60.0 + 0.5)
	UI.hud.clear_notes()
	await _fill(false)
	var one: int = _runs()
	ok("датчик сам остановил верстак — один раз из двух, журнал это показывает", one == 1
			and _board_has("Автоматика сработала 1 из 2") and not note_has(NOTE), "раз: %d" % one)
	await wait(1.0)
	_lever.interact(player)
	var dark: bool = await wait_until(func() -> bool: return _bench.light_cmd == 0, 2.0)
	_lever.interact(player)
	var lit: bool = await wait_until(func() -> bool: return _bench.stop_lit(), 2.0)
	ok("рычаг меняет приказ, но в счёт не идёт", dark and lit and _runs() == 1, "раз: %d" % _runs())
	# Режим по кругу рукой: свет моргает, а двор тут ни при чём.
	for k in BeamSensor.MODES.size():
		_sensor.interact(player)
		await wait(0.3)
	ok("смена режима рукой — не автоматика", _sensor.dir == BeamSensor.MODE_LOW and _runs() == 1, "раз: %d" % _runs())
	await _fill(false)
	_sensor.placed_by = _uid + 1
	await _fill(true)
	ok("чужой датчик хозяину места очков не даёт", _runs() == 1, "раз: %d" % _runs())
	_sensor.placed_by = _uid
	await _fill(false)
	ok("второй раз — автоматика засчитана, строка в ленте", _runs() == 2 and note_has(NOTE), "раз: %d" % _runs())
	UI.hud.clear_notes()
	await _fill(true)
	await _fill(false)
	ok("дальше счёт не растёт и лента молчит", _runs() == 2 and not note_has(NOTE), "раз: %d" % _runs())
	ok("рыбок в зачёте нет — журнал говорит, когда дадут очки", _board_has("только если смена выйдет в плюс"))


func _saved() -> void:
	var state: Dictionary = Game.fair.save_state()
	Game.fair.restore(state.duplicate(true))
	var kept: int = _runs()
	var client: Fair = Fair.new()
	client.apply_view(Game.fair.view(player).duplicate(true))
	var seen: int = Fair.light_runs(client._remote.get("cash", []))
	var old: Dictionary = state.duplicate(true)
	for yard in old["yards"]:
		yard["cash"] = [4, 0, 0, 1]
	Game.fair.restore(old)
	var legacy: Array = Game.fair.view(player).get("cash", [])
	ok("сохранение и снимок клиента помнят счёт, старая книга читается", kept == 2 and seen == 2 and legacy == [4, 0, 0, 1],
			"%d, %d, %s" % [kept, seen, legacy])
	var bad: Dictionary = Game.fair.view(player).duplicate(true)
	bad["cash"] = [0, 0, 0, 0, Fair.LIGHT_NEED + 1]
	var strict: Fair = Fair.new()
	strict.apply_view(bad)
	ok("кривой счёт от сервера не принимаем", strict._remote.is_empty())
	Game.fair.restore(state)


func _shift() -> void:
	Game.fair.record(_uid, "fish", 4)
	ok("смена в плюсе: три очка за автоматику видны в журнале", _board_has("автоматика +3 очка") and _board_has("Прогноз: 21 очк."))
	_dawn()
	var me: Dictionary = Game.fair.view(player)
	ok("рассвет: 12 за рыбок, 6 за дело, 3 за автоматику; счёт начат заново", me["history"].back() == 21
			and me["cash"] == [0, 0, 0, 0], str(me["history"]))
	await wait(0.1)


# ------------------------------------------------------------------ ЗАВОДНОЙ КОТИК

func _clockwork() -> void:
	for c in [0, 1, 2, 4]:
		remove_machine(_o + Vector2i(c, 0))
	remove_machine(_o + Vector2i(2, -1))
	var box: OrderBox = _put("OrderBox", 6) as OrderBox
	var con: ClockworkConsole = _put("Clockwork", 7) as ClockworkConsole
	var src: Chest = _put("Chest", 9) as Chest
	if box == null or con == null or src == null:
		ok("пульт, ящик заказа и сундук стоят", false)
		return
	con.set_tape(ClockworkConsole.STARTERS[0])
	box.set_order(0, IDs.I.GLASS)
	src.receive_item(IDs.I.GLASS, 60)
	await wait(0.2)
	var before: int = box.have(IDs.I.GLASS)
	con.run()
	await wait_until(func() -> bool: return con.state != ClockworkConsole.St.RUN, 12.0)
	var by_hand: int = box.have(IDs.I.GLASS)
	ok("пуск рукой: котик довёз, но это не автоматика", by_hand > before and _runs() == 0, "довёз %d, раз: %d" % [by_hand - before, _runs()])
	for k in 2:
		# Ящик освобождаем: в полный котик не положит.
		while box.have(IDs.I.GLASS) > 0:
			box.take_any(IDs.I.GLASS)
		con.run(true)
		await wait_until(func() -> bool: return con.state != ClockworkConsole.St.RUN, 12.0)
	ok("пуск лучом дважды довёз груз в заказ — двор работает сам", _runs() == 2, "раз: %d" % _runs())


# ------------------------------------------------------------------ СЛОВА

func _fits() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	var said: String = Tr.pack("Ярмарка · двор работает сам! Автоматика: +%d очка, если смена выйдет в плюс.", [Fair.LIGHT_POINTS])
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var shown: String = Tr.shown(said)
		if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
			wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строка переведена и влезает в ленту на шести языках", wide.is_empty(), " | ".join(wide))


func _cleanup() -> void:
	for c in World.machines.keys():
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6:
			remove_machine(c)
	clear_cells(_o + Vector2i(-3, -6), _o + Vector2i(FLOOR_W + 2, 4))
	Game.farm.clear()
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
