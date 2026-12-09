extends ScenarioBase
## Логика на лучах, набор 5 (docs/logic.md): счётчик — разряд числа. Площадка в небе над
## лагерем, блоки ставит код:
##  * рецепт руками, раздел «Логика», описание предмета;
##  * импульс луча прибавляет единицу; луч горит дальше — счёт стоит; поставленный в горящий
##    луч сам не считает;
##  * девять плюс один: ноль и перенос — тонкий луч дальше, на COUNTER_CARRY_TICKS тактов;
##  * два счётчика в ряд: «09» + 1 = «10»; три двоичных: семь импульсов — «111», восьмой —
##    «000», и перенос уходит за последний разряд;
##  * самый частый источник — мигалка 0,2 с: перенос не теряется и не двоится;
##  * основание — ПКМ по кругу, счёт с нуля; шестнадцать цифр: после девятки — A … F;
##  * E — обнулить;
##  * сохранение: цифра и основание; после загрузки в горящем луче сам не считает;
##  * по сети: цифра и основание — в хвосте net_state, обнуление клиент берёт сразу;
##  * тетрадь схем запоминает счётчик вместе с основанием.

## Импульс рычагом: столько секунд луч горит и столько же нет. Три такта и запас.
const HALF: float = 0.35

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	for y in range(_o.y - 4, _o.y + 24):
		for x in range(_o.x - 2, _o.x + 30):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	_data()
	await _count()
	await _carry()
	await _chain()
	await _binary()
	await _fast()
	await _bases()
	await _save_load()
	await _net()
	await _scheme()
	clear_input()
	finish()


func _data() -> void:
	ok("у счётчика есть рецепт руками", not DB.find_recipe_for(IDs.I.COUNTER).is_empty())
	ok("счётчик — в разделе «Логика», у предмета есть описание",
			CraftCats.of(IDs.I.COUNTER) == CraftCats.LOGIC and ItemNotes.about(IDs.I.COUNTER) != ""
			and ItemNotes.has_howto(IDs.I.COUNTER))
	ok("предмет ставит постройку «Counter»", MachineBase.machine_item_id("Counter") == IDs.I.COUNTER)


func _count() -> void:
	var c: Vector2i = _o + Vector2i(0, 2)
	var line: Array = await _line(c, 1, 0)
	var lv: Lever = line[0]
	var ct: BeamCounter = line[1]
	ok("новый счётчик: ноль, основание 10, за ним темно", ct.value == 0 and ct.base() == 10 and _col(c + Vector2i(6, 0)) == 0,
			"%d, основание %d" % [ct.value, ct.base()])
	await _pulses(lv, 3)
	ok("три импульса — на счётчике 3", ct.value == 3 and ct.counted == 3, "%d (импульсов %d)" % [ct.value, ct.counted])
	lv.set_on(true)
	await wait(1.0)
	ok("луч горит дальше — прибавилась одна единица, а не много", ct.value == 4, str(ct.value))
	ok("подсказка называет цифру и основание", ct.logic_hint().contains("Счётчик: 4") and ct.logic_hint().contains("основание 10"),
			ct.logic_hint())
	ct.interact(player)
	ok("E — ноль", ct.value == 0, str(ct.value))
	# Поставить счётчик в уже горящий луч: сам не считает.
	remove_machine(c + Vector2i(4, 0))
	await _settle()
	var late: BeamCounter = put_machine("Counter", c + Vector2i(4, 0), 0) as BeamCounter
	await _settle()
	await wait(0.5)
	ok("поставили в горящий луч — сам не считает", late.value == 0 and late.counted == 0, "%d" % late.counted)
	lv.set_on(false)
	await wait(HALF)
	await _pulses(lv, 1)
	ok("следующий импульс считает", late.value == 1, str(late.value))
	_clear(c, 6)
	await _settle()


func _carry() -> void:
	var c: Vector2i = _o + Vector2i(0, 5)
	var line: Array = await _line(c, 1, 0)
	var lv: Lever = line[0]
	var ct: BeamCounter = line[1]
	ct.set_value(9)
	var behind: Vector2i = c + Vector2i(6, 0)
	lv.set_on(true)
	var lit: bool = await wait_until(func() -> bool: return _col(behind) == Beams.R, 1.0)
	ok("девять плюс один — ноль, и дальше ушёл перенос", lit and ct.value == 0 and ct.carries == 1,
			"цифра %d, переносов %d, луч за счётчиком %d" % [ct.value, ct.carries, _col(behind)])
	var t0: float = Game.game_time
	var dark: bool = await wait_until(func() -> bool: return _col(behind) == 0, 1.0)
	var want: float = float(Balance.COUNTER_CARRY_TICKS) / float(Balance.LOGIC_HZ)
	ok("перенос — короткий импульс: гаснет сам, хотя вход ещё горит", dark and lv.on and Game.game_time - t0 < want + 0.25,
			"погас через %.2f с" % (Game.game_time - t0))
	lv.set_on(false)
	_clear(c, 6)
	await _settle()


func _chain() -> void:
	var c: Vector2i = _o + Vector2i(0, 8)
	var line: Array = await _line(c, 2, 0)
	var lv: Lever = line[0]
	var ones: BeamCounter = line[1]
	var tens: BeamCounter = line[2]
	ones.set_value(9)
	await _pulses(lv, 1)
	ok("два счётчика в ряд: «09» плюс один — «10»", ones.value == 0 and tens.value == 1, "%d%d" % [tens.value, ones.value])
	await _pulses(lv, 3)
	ok("ещё три импульса — «13»: десятки стоят", ones.value == 3 and tens.value == 1, "%d%d" % [tens.value, ones.value])
	_clear(c, 8)
	await _settle()


## Три двоичных разряда: восьмой импульс — и снова ноль (серия I07).
func _binary() -> void:
	var c: Vector2i = _o + Vector2i(0, 11)
	var line: Array = await _line(c, 3, 1)
	var lv: Lever = line[0]
	var b: Array = [line[1], line[2], line[3]]
	ok("три двоичных счётчика", b[0].base() == 2 and b[2].base() == 2)
	await _pulses(lv, 5)
	ok("пять импульсов — «101»", _digits(b) == "101", _digits(b))
	await _pulses(lv, 2)
	ok("семь импульсов — «111»", _digits(b) == "111", _digits(b))
	await _pulses(lv, 1)
	await wait(0.4)
	ok("восьмой импульс — «000», перенос ушёл за старший разряд", _digits(b) == "000" and b[2].carries == 1,
			"%s, переносов у старшего %d" % [_digits(b), b[2].carries])
	_clear(c, 10)
	await _settle()


## Мигалка 0,2 с — самый частый импульс в игре: двоичный разряд под ней переполняется раз в
## восемь тактов, перенос горит два из них.
func _fast() -> void:
	var c: Vector2i = _o + Vector2i(0, 23)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var b: Array = []
	for i in 3:
		b.append(put_machine("Counter", c + Vector2i(4 + 2 * i, 0), 1))
	await _settle()
	await wait(0.3)
	put_machine("Blinker", c + Vector2i(2, 0), 0)
	await wait(5.0)
	remove_machine(c + Vector2i(2, 0))
	await _settle()
	await wait(0.6)
	var n: int = b[0].counted
	var shown: int = b[0].value + 2 * b[1].value + 4 * b[2].value
	ok("мигалка 0,2 с и три двоичных разряда: на табло — число импульсов, перенос не потерян и не задвоен",
			n >= 10 and shown == n % 8 and b[1].counted == n / 2 and b[2].counted == n / 4,
			"импульсов %d, на табло %s, переносов %d и %d" % [n, _digits(b), b[1].counted, b[2].counted])
	_clear(c, 8)
	await _settle()


func _bases() -> void:
	var c: Vector2i = _o + Vector2i(0, 14)
	var line: Array = await _line(c, 1, 0)
	var lv: Lever = line[0]
	var ct: BeamCounter = line[1]
	await _pulses(lv, 2)
	var seen: Array = []
	for i in Balance.COUNTER_BASES.size():
		ct.turn()
		seen.append(ct.base())
		if ct.value != 0:
			seen.append("цифра %d" % ct.value)
		ct.set_value(1)
	ok("ПКМ — основание по кругу, счёт с нуля", seen == [2, 8, 16, 10], str(seen))
	ct.dir = 3
	ct.set_value(9)
	await _pulses(lv, 1)
	ok("шестнадцать цифр: после девятки — A", ct.value == 10 and ct.digit_text() == "A" and ct.carries == 0,
			"%s (%d)" % [ct.digit_text(), ct.value])
	ct.set_value(15)
	ok("пятнадцать — это F", ct.digit_text() == "F", ct.digit_text())
	await _pulses(lv, 1)
	ok("после F — ноль и перенос", ct.value == 0 and ct.carries == 1, "%d, переносов %d" % [ct.value, ct.carries])
	_clear(c, 6)
	await _settle()


func _save_load() -> void:
	var c: Vector2i = _o + Vector2i(0, 17)
	var line: Array = await _line(c, 1, 3)
	var lv: Lever = line[0]
	var ct: BeamCounter = line[1]
	ct.set_value(11)
	lv.set_on(true)
	await _settle()
	await wait(0.4)
	var had: int = ct.value
	ok("сохранение", Save.save_game("logic_count_test"))
	_clear(c, 6)
	ok("загрузка", Save.load_game("logic_count_test"))
	await wait(0.8)
	var m = World.machines.get(c + Vector2i(4, 0))
	ok("после загрузки — та же цифра и основание 16, в горящем луче сам не считает", m is BeamCounter and m.value == had
			and m.base() == 16 and m.digit_text() == "C" and m.counted == 0,
			"%s: цифра %s, основание %d" % [str(m), m.digit_text() if m is BeamCounter else "-", m.base() if m is BeamCounter else -1])
	Save.remove("logic_count_test")
	_clear(c, 6)
	await _settle()


## Что узнаёт о счётчике клиент: цифра и основание из пакета; обнуление — сразу.
func _net() -> void:
	var c: Vector2i = _o + Vector2i(10, 20)
	var host: BeamCounter = put_machine("Counter", c, 3) as BeamCounter
	host.set_value(12)
	var twin: BeamCounter = BeamCounter.new()
	var used: int = twin.apply_net_state(host.net_state())
	ok("клиент читает хвост счётчика: цифра и основание", used == host.net_state().size() and twin.value == 12 and twin.base() == 16,
			"прочитано %d из %d, цифра %d, основание %d" % [used, host.net_state().size(), twin.value, twin.base()])
	twin.value = 13
	twin.apply_net_state(host.net_state())
	ok("та же цифра хоста без нажатий — клиент своё сразу не меняет (ждёт LATCH_SYNC_GRACE)", twin.value == 13, str(twin.value))
	host.interact(player)
	twin.apply_net_state(host.net_state())
	ok("хост обнулил — клиент берёт сразу", host.value == 0 and twin.value == 0, "%d и %d" % [host.value, twin.value])
	host.turn()
	twin.apply_net_state(host.net_state())
	ok("хост сменил основание — у клиента то же", twin.base() == host.base() and host.base() == 10, "%d и %d" % [twin.base(), host.base()])
	twin.free()
	remove_machine(c)
	await _settle()


func _scheme() -> void:
	var c: Vector2i = _o + Vector2i(0, 20)
	put_machine("Counter", c, 1)
	await _settle()
	var plan: Dictionary = GhostPlan.capture(c, "проверка")
	var rows: Array = plan.get("cells", [])
	ok("тетрадь запоминает счётчик с основанием", rows.size() == 1 and int(rows[0][2]) == IDs.I.COUNTER and int(rows[0][4]) == 1
			and String(rows[0][3]) == "осн. 2", str(rows))
	remove_machine(c)
	await _settle()


# ------------------------------------------------------------------ ПОМОЩНИКИ


## Огонёк → рычаг → n счётчиков через клетку, все с настройкой dir. Итог — [рычаг, счётчик, …].
func _line(c: Vector2i, n: int, dir: int) -> Array:
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var out: Array = [put_machine("Lever", c + Vector2i(2, 0), 0)]
	for i in n:
		out.append(put_machine("Counter", c + Vector2i(4 + 2 * i, 0), dir))
	# Счётчик ловит фронт только после первого перестроения луча и такта.
	await _settle()
	await wait(0.3)
	return out


## n импульсов рычагом.
func _pulses(lv: Lever, n: int) -> void:
	for i in n:
		lv.set_on(true)
		await wait(HALF)
		lv.set_on(false)
		await wait(HALF)


## Цифры счётчиков записью числа: старший разряд — последний в ряду.
func _digits(list: Array) -> String:
	var s: String = ""
	for i in range(list.size() - 1, -1, -1):
		s += (list[i] as BeamCounter).digit_text()
	return s


func _clear(c: Vector2i, last: int) -> void:
	for x in range(0, last + 1, 2):
		remove_machine(c + Vector2i(x, 0))


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)
