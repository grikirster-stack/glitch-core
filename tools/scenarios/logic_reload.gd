extends ScenarioBase
## Схема на лучах переживает загрузку (F9, «Продолжить», возвращение из другого края): что горело —
## горит, что уже сработало — второй раз само не срабатывает. Свет стоит на рычаге и никто ничего не
## трогает, мир три раза сохраняют и загружают:
##  * защёлка за лучом, за задержкой и за нейроном остаётся как была (дверь не закрывается сама);
##  * счётчик за задержкой не прибавляет;
##  * раздатчик не выбрасывает лишнего, салютница молчит, пианино не мяукает;
##  * заряд, который потушили под горящим лучом, снова не загорается;
##  * коллектор светит с первого кадра, даже если загрузили из ночи в день;
##  * импульс, который в миг сохранения шёл по задержке, доходит — и один раз.

const SLOT: String = "logic_reload"
const LOADS: int = 3

var _o: Vector2i = Vector2i.ZERO
var _rows: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var slot0: String = Save.slot
	Save.slot = SLOT
	Save.remove(SLOT)
	_o = Vector2i(_quiet_x(), 6)
	for y in range(_o.y - 4, _o.y + 50):
		for x in range(_o.x - 2, _o.x + 30):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	await _steady()
	await _pulse()
	await _carry()
	Save.remove(SLOT)
	Save.slot = slot0
	clear_input()
	finish()


## Столбец неба, где заряду можно гореть: не над домами и не у Большого дерева.
func _quiet_x() -> int:
	for dx: int in [70, 110, 150, 190, -110, -150, -190, -230]:
		var x: int = World.W / 2 + dx
		var free: bool = true
		for y in range(6, 60, 6):
			free = free and Blast.refusal_pack(Vector2i(x + 8, y), Balance.DYNAMITE_RADIUS, 0) == ""
		if free:
			return x
	return World.W / 2 + 70


## Ряд: огонёк (или коллектор) → рычаг → постройки kinds через клетку. Возвращает клетку последней.
func _row(kinds: Array, sun: bool = false) -> Vector2i:
	var c: Vector2i = _o + Vector2i(0, _rows * 3)
	_rows += 1
	if sun:
		put_machine("Collector", c, 0)
	else:
		(put_machine("Ember", c, 0) as Ember).add_coal(4)
	put_machine("Lever", c + Vector2i(2, 0), 0)
	var at: Vector2i = c + Vector2i(2, 0)
	for kind in kinds:
		at += Vector2i(2, 0)
		var m: MachineBase = put_machine(String(kind), at, 3 if kind == "Delay" else 0)
		if kind == "Neuron":
			m.set_weight(2, 1)
			m.set_threshold(1)
	return at


func _reload(what: String) -> bool:
	var fine: bool = Save.save_game(SLOT)
	Game.time_of_day = 0.9   # загружают ночью, а в файле день
	fine = fine and Save.load_game(SLOT)
	if not fine:
		ok("%s: мир загрузился" % what, false, Save.last_error)
	return fine


func _steady() -> void:
	var latches: Dictionary = {
		"за лучом": _row(["Latch"]),
		"за задержкой": _row(["Delay", "Latch"]),
		"за двумя задержками": _row(["Delay", "Delay", "Latch"]),
		"за нейроном": _row(["Neuron", "Latch"]),
		"за коллектором": _row(["Latch"], true),
		"за коллектором и задержкой": _row(["Delay", "Latch"], true),
	}
	var count_at: Vector2i = _row(["Delay", "Counter"])
	var once: Dictionary = {}
	for kind in ["Dispenser", "Launcher", "Piano"]:
		once[kind] = [_row([kind]), _row(["Delay", kind])]
	for c: Vector2i in once["Dispenser"]:
		var box: Chest = put_machine("Chest", c + Vector2i(0, 1), 0) as Chest
		box.receive_item(IDs.I.APPLE, 20)
	var bombs: Array = [_row(["Dynamite"]), _row(["Delay", "Dynamite"])]
	await wait(0.5)
	for c in World.machines.keys():
		if World.machines[c] is Lever and World.machines[c].kind == "Lever" and c.x == _o.x + 2:
			(World.machines[c] as Lever).set_on(true)
	await wait(1.2)
	for at: Vector2i in bombs:
		var bomb: Dynamite = World.machines[at] as Dynamite
		ok("луч зажёг фитиль", bomb.lit(), "луч %s, отказ «%s», клетка %s из %s" % [str(bomb.beam_on),
				Tr.shown(Blast.refusal_pack(at, bomb.radius(), 0)), str(at), str(_o)])
		bomb.snuff()
	await wait(1.5)
	var before: Dictionary = {}
	for name in latches:
		before[name] = (World.machines[latches[name]] as BeamLatch).on
	ok("свет дошёл: защёлки включились", not before.values().has(false), str(before))
	var counted: int = World.machines[count_at].value
	ok("счётчик за задержкой посчитал вспышку", counted == 1, str(counted))
	ok("потушенный заряд в горящем луче лежит тихо", bombs.all(_bomb_quiet))
	for turn in LOADS:
		if not _reload("загрузка %d" % (turn + 1)):
			return
		await wait(2.0)
		var title: String = "загрузка %d: " % (turn + 1)
		for name in latches:
			var latch: BeamLatch = World.machines.get(latches[name]) as BeamLatch
			ok(title + "защёлка %s не щёлкнула" % name, latch != null and latch.on and latch.flips == 0,
					"включена %s, щелчков %d" % [str(latch.on), latch.flips] if latch != null else "нет")
		ok(title + "счётчик не прибавил", World.machines[count_at].value == counted, str(World.machines[count_at].value))
		for i in 2:
			var where: String = " за задержкой" if i == 1 else ""
			var box: Dispenser = World.machines.get(once["Dispenser"][i]) as Dispenser
			ok(title + "раздатчик%s не выдаёт сам" % where, box.given + box.waits + box.misses == 0,
					"выдал %d, ждал %d" % [box.given, box.waits])
			var salute: FireworkLauncher = World.machines.get(once["Launcher"][i]) as FireworkLauncher
			ok(title + "салютница%s молчит" % where, salute.shots == 0, str(salute.shots))
			var piano: MeowPiano = World.machines.get(once["Piano"][i]) as MeowPiano
			ok(title + "пианино%s молчит" % where, piano.plays == 0, str(piano.plays))
		ok(title + "потушенный заряд не загорелся", bombs.all(_bomb_quiet))
		for at: Vector2i in bombs:
			if World.machines.get(at) is Dynamite:
				(World.machines[at] as Dynamite).snuff()


func _bomb_quiet(at: Vector2i) -> bool:
	var bomb: Dynamite = World.machines.get(at) as Dynamite
	return bomb != null and not bomb.lit()


## Импульс внутри задержки: мир сохранили, пока он шёл.
func _pulse() -> void:
	var c: Vector2i = _o + Vector2i(18, 0)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var button: BeamButton = put_machine("Button", c + Vector2i(2, 0), 0) as BeamButton
	put_machine("Delay", c + Vector2i(4, 0), Balance.DELAY_TICKS.size() - 1)
	put_machine("Latch", c + Vector2i(6, 0), 0)
	await wait(2.5)
	button.press()
	await wait(0.8)
	ok("импульс ещё в задержке", not (World.machines[c + Vector2i(6, 0)] as BeamLatch).on)
	if not _reload("импульс в пути"):
		return
	await wait(3.5)
	var latch: BeamLatch = World.machines.get(c + Vector2i(6, 0)) as BeamLatch
	ok("импульс дошёл после загрузки, один раз", latch.on and latch.flips == 1, "щелчков %d" % latch.flips)


## Перенос счётчика: сохранили в тот самый такт, когда девятка стала нулём, а следующий разряд
## этого ещё не прочитал.
func _carry() -> void:
	var c: Vector2i = _o + Vector2i(18, 6)
	var low: BeamCounter = put_machine("Counter", c, 0) as BeamCounter
	put_machine("Counter", c + Vector2i(2, 0), 0)
	await wait(0.5)
	low.set_value(low.base() - 1)
	low.count_one(Beams.R, 0, World.beams.logic_tick)
	if not _reload("перенос"):
		return
	await wait(1.0)
	low = World.machines.get(c) as BeamCounter
	var high: BeamCounter = World.machines.get(c + Vector2i(2, 0)) as BeamCounter
	ok("перенос дошёл до следующего разряда, один раз, и погас",
			low.value == 0 and high.value == 1 and not low.carry, "%d%d" % [high.value, low.value])
