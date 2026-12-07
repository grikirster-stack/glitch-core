extends ScenarioBase
## Логика на лучах, пакет 3 (docs/logic.md): память и время, раздатчик. Площадка в
## небе над лагерем, блоки ставит код:
##  * такт логики: LOGIC_HZ раз в секунду, номер — от часов забега;
##  * защёлка: импульс кнопки включает её — она светит дальше и после импульса; второй
##    импульс выключает; E — руками; поставленная в горящий луч сама не щёлкает;
##    две подряд — делитель на два;
##  * задержка: рычаг включили — выход зажёгся через 0,5 с, выключили — погас через 0,5 с;
##  * мигалка: луч то есть, то нет, полпериода как в настройке;
##  * мелодия: кнопка → пианино ДО → задержка → пианино МИ → задержка → пианино СОЛЬ —
##    ноты по очереди с паузой задержки (луч идёт сквозь пианино);
##  * раздатчик: импульс — предмет из сундука рядом вылетает вперёд; пусто — вхолостую;
##    прежний такой же предмет не забрали — ждёт (другой вид выдаёт), забрали — выдаёт; с
##    мигалкой у кормушки лишнее остаётся в сундуке; герой ловит у носика — выдаёт на каждый
##    импульс; «ждёт» и «пусто» едут клиенту в состоянии машины;
##  * сохранение: настройки задержки и мигалки, защёлка включена — после загрузки та же.

## Сколько секунд герой ловит яблоки у раздатчика с мигалкой.
const CATCH_SEC: float = 4.0

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	for y in range(_o.y - 4, _o.y + 40):
		for x in range(_o.x - 2, _o.x + 46):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	_recipes()
	if OS.get_cmdline_user_args().has("--only-save"):
		await _save_load()
		finish()
		return
	await _clock()
	await _latch()
	await _delay()
	await _blinker()
	await _melody()
	await _dispenser()
	await _mixer_delay()
	await _delay_door()
	await _save_load()
	clear_input()
	finish()


## Смеситель вплотную к задержке (пульт перцептрона в ролике): вход в соседнюю постройку —
## сегмент нулевой длины; проходы луча кончались раньше, чем задержка видела вход.
func _mixer_delay() -> void:
	var c: Vector2i = _o + Vector2i(20, 30)
	var e: Ember = put_machine("Ember", c + Vector2i(0, -2), 1) as Ember
	e.add_coal(4)
	put_machine("Mixer", c, 0)
	put_machine("Delay", c + Vector2i(1, 0), 0)
	await _settle()
	await wait(0.4)
	ok("смеситель вплотную к задержке: луч выходит из задержки", _col(c + Vector2i(3, 0)) != 0,
			"цвет за задержкой %d" % _col(c + Vector2i(3, 0)))
	for v in [c + Vector2i(0, -2), c, c + Vector2i(1, 0)]:
		remove_machine(v)
	await _settle()


## Задержка вплотную к двери на луче (Страж рассвета): луч из задержки сразу упирается в
## дверь — отрезок нулевой длины. Перестроение не видело перемены, и дверь не открывалась.
func _delay_door() -> void:
	var c: Vector2i = _o + Vector2i(30, 30)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var lv: MachineBase = put_machine("Lever", c + Vector2i(1, 0), 0)
	put_machine("Delay", c + Vector2i(2, 0), 0)
	var door: Vector2i = c + Vector2i(3, 0)
	World.set_tile(door.x, door.y, IDs.T.LIGHT_DOOR)
	await _settle()
	lv.call("set_on", true)
	await wait(0.6)
	ok("задержка вплотную к двери на луче: дверь открывается",
			World.get_tile_v(door) == IDs.T.LIGHT_DOOR_OPEN, "тайл двери %d" % World.get_tile_v(door))
	lv.call("set_on", false)
	await wait(0.6)
	ok("луч погас — дверь у задержки закрылась", World.get_tile_v(door) == IDs.T.LIGHT_DOOR,
			"тайл двери %d" % World.get_tile_v(door))
	for v in [c, c + Vector2i(1, 0), c + Vector2i(2, 0)]:
		remove_machine(v)
	World.set_tile(door.x, door.y, IDs.T.AIR)
	await _settle()


func _recipes() -> void:
	var miss: Array = []
	for id in [IDs.I.LATCH, IDs.I.DELAY, IDs.I.BLINKER, IDs.I.DISPENSER]:
		if DB.find_recipe_for(id).is_empty():
			miss.append(DB.item_name(id))
	ok("у защёлки, задержки, мигалки и раздатчика есть рецепт руками", miss.is_empty(), str(miss))


func _clock() -> void:
	var s0: int = World.beams.logic_steps
	var t0: float = Game.game_time
	await wait(1.0)
	var n: int = World.beams.logic_steps - s0
	var want: float = (Game.game_time - t0) * float(Balance.LOGIC_HZ)
	ok("такт логики — %d раз в секунду" % Balance.LOGIC_HZ, absf(float(n) - want) <= 2.0, "%d тактов за %.2f с" % [n,
			Game.game_time - t0])
	ok("номер такта — от часов забега", absi(World.beams.logic_tick - floori(Game.game_time * float(Balance.LOGIC_HZ))) <= 1,
			"%d / %.1f" % [World.beams.logic_tick, Game.game_time])


func _latch() -> void:
	var c: Vector2i = _o + Vector2i(0, 2)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = put_machine("Button", c + Vector2i(2, 0), 0) as BeamButton
	var lt: BeamLatch = put_machine("Latch", c + Vector2i(4, 0), 0) as BeamLatch
	await _settle()
	await wait(0.3)
	ok("защёлка выключена — за ней темно", not lt.on and _col(c + Vector2i(6, 0)) == 0)
	bt.press()
	var on: bool = await wait_until(func() -> bool: return lt.on, 1.0)
	await _settle()
	ok("импульс кнопки — защёлка включилась и светит дальше", on and _col(c + Vector2i(6, 0)) == Beams.R)
	await wait(Balance.BUTTON_SECONDS + 0.5)
	await _settle()
	ok("кнопка отпустила — защёлка всё ещё светит (память)", lt.on and not bt.on and _col(c + Vector2i(6, 0)) == Beams.R)
	bt.press()
	var off: bool = await wait_until(func() -> bool: return not lt.on, 1.0)
	await _settle()
	ok("второй импульс — выключилась", off and _col(c + Vector2i(6, 0)) == 0)
	await wait(Balance.BUTTON_SECONDS + 0.4)
	lt.interact(player)
	await _settle()
	ok("E — включить руками", lt.on and _col(c + Vector2i(6, 0)) == Beams.R)
	lt.interact(player)
	await _settle()
	ok("E ещё — выключить", not lt.on)
	# Поставить защёлку в уже горящий луч: сама не щёлкает.
	var lv: Lever = put_machine("Lever", c + Vector2i(2, 2), 0) as Lever
	var e2: Ember = put_machine("Ember", c + Vector2i(0, 2), 0) as Ember
	e2.add_coal(1)
	lv.set_on(true)
	await _settle()
	var lt2: BeamLatch = put_machine("Latch", c + Vector2i(4, 2), 0) as BeamLatch
	await _settle()
	await wait(0.5)
	ok("поставили в горящий луч — сама не щёлкнула", not lt2.on and lt2.flips == 0)
	for x in [0, 2, 4]:
		remove_machine(c + Vector2i(x, 0))
		remove_machine(c + Vector2i(x, 2))
	await _settle()
	# Делитель: рычаг → защёлка → защёлка. Первая переключается на каждый импульс,
	# вторая — на каждый второй (на фронте первой).
	var e3: Ember = put_machine("Ember", c, 0) as Ember
	e3.add_coal(2)
	var lv3: Lever = put_machine("Lever", c + Vector2i(2, 0), 0) as Lever
	var a1: BeamLatch = put_machine("Latch", c + Vector2i(4, 0), 0) as BeamLatch
	var a2: BeamLatch = put_machine("Latch", c + Vector2i(6, 0), 0) as BeamLatch
	await _settle()
	await wait(0.3)
	for k in 4:
		lv3.set_on(true)
		await wait(0.35)
		lv3.set_on(false)
		await wait(0.35)
	ok("две защёлки подряд — делитель: 4 импульса, первая щёлкнула 4 раза, вторая — 2",
			a1.flips == 4 and a2.flips == 2 and not a1.on and not a2.on, "%d и %d" % [a1.flips, a2.flips])
	for x in [0, 2, 4, 6]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _delay() -> void:
	var c: Vector2i = _o + Vector2i(0, 8)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var lv: Lever = put_machine("Lever", c + Vector2i(2, 0), 0) as Lever
	var dl: BeamDelay = put_machine("Delay", c + Vector2i(4, 0), 3) as BeamDelay   # 5 тактов = 0,5 с
	await _settle()
	await wait(0.3)
	ok("задержка %s" % dl.seconds_text(), dl.ticks() == 5)
	lv.set_on(true)
	var t0: float = Game.game_time
	await wait(0.25)
	ok("рычаг включили — выход ещё тёмный", _col(c + Vector2i(6, 0)) == 0)
	var lit: bool = await wait_until(func() -> bool: return _col(c + Vector2i(6, 0)) == Beams.R, 1.5)
	var dt: float = Game.game_time - t0
	ok("через %s выход зажёгся" % dl.seconds_text(), lit and dt > 0.3 and dt < 0.8, "%.2f с" % dt)
	ok("выход — дальше по лучу, той же стороной", _col(c + Vector2i(10, 0)) == Beams.R)
	lv.set_on(false)
	t0 = Game.game_time
	await wait(0.25)
	ok("выключили — выход ещё горит", _col(c + Vector2i(6, 0)) == Beams.R)
	var dark: bool = await wait_until(func() -> bool: return _col(c + Vector2i(6, 0)) == 0, 1.5)
	dt = Game.game_time - t0
	ok("и гаснет через %s" % dl.seconds_text(), dark and dt > 0.3 and dt < 0.8, "%.2f с" % dt)
	dl.interact(player)
	ok("E — следующая задержка (%s)" % dl.seconds_text(), dl.ticks() == 10)
	for x in [0, 2, 4]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _blinker() -> void:
	var c: Vector2i = _o + Vector2i(0, 12)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var bl: BeamBlinker = put_machine("Blinker", c + Vector2i(3, 0), 1) as BeamBlinker   # 5 тактов
	await _settle()
	var flips: int = 0
	var was: bool = _col(c + Vector2i(5, 0)) != 0
	var t0: float = Game.game_time
	while Game.game_time - t0 < 3.0:
		await wait(0.03)
		var now_on: bool = _col(c + Vector2i(5, 0)) != 0
		if now_on != was:
			flips += 1
			was = now_on
	ok("мигалка %s — за 3 с луч мигнул ~6 раз" % bl.seconds_text(), flips >= 5 and flips <= 7, "%d" % flips)
	bl.turn()
	ok("ПКМ — реже (%s)" % bl.seconds_text(), bl.half_ticks() == 10)
	for x in [0, 3]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _melody() -> void:
	var c: Vector2i = _o + Vector2i(0, 16)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = put_machine("Button", c + Vector2i(1, 0), 0) as BeamButton
	var p1: MeowPiano = put_machine("Piano", c + Vector2i(3, 0), 0) as MeowPiano
	var d1: BeamDelay = put_machine("Delay", c + Vector2i(5, 0), 1) as BeamDelay   # 2 такта = 0,2 с
	var p2: MeowPiano = put_machine("Piano", c + Vector2i(7, 0), 2) as MeowPiano
	var d2: BeamDelay = put_machine("Delay", c + Vector2i(9, 0), 1) as BeamDelay
	var p3: MeowPiano = put_machine("Piano", c + Vector2i(11, 0), 4) as MeowPiano
	await _settle()
	await wait(0.3)
	var at: Array = [-1.0, -1.0, -1.0]
	var n0: Array = [p1.plays, p2.plays, p3.plays]
	bt.press()
	var t0: float = Game.game_time
	while Game.game_time - t0 < 1.5:
		await wait(0.02)
		var ps: Array = [p1, p2, p3]
		for k in 3:
			if at[k] < 0.0 and ps[k].plays > n0[k]:
				at[k] = Game.game_time - t0
	ok("одна кнопка — три ноты по очереди: ДО, МИ, СОЛЬ", at[0] >= 0.0 and at[1] > at[0] and at[2] > at[1],
			"%.2f %.2f %.2f" % at)
	var g1: float = at[1] - at[0]
	var g2: float = at[2] - at[1]
	ok("между нотами — задержка %s" % d1.seconds_text(), g1 > 0.1 and g1 < 0.35 and g2 > 0.1 and g2 < 0.35,
			"%.2f и %.2f с" % [g1, g2])
	ok("луч идёт сквозь пианино дальше", _col(c + Vector2i(12, 0)) != 0 or not bt.on)
	await wait(Balance.BUTTON_SECONDS)
	ok("каждая нота — один раз за нажатие", p1.plays == n0[0] + 1 and p2.plays == n0[1] + 1 and p3.plays == n0[2] + 1,
			"%d %d %d" % [p1.plays - n0[0], p2.plays - n0[1], p3.plays - n0[2]])
	ok("задержка не путает ноту: у каждой своё", d2 != null and p3.dir == 4)
	for x in [0, 1, 3, 5, 7, 9, 11]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _dispenser() -> void:
	var c: Vector2i = _o + Vector2i(0, 22)
	for x in range(c.x - 1, c.x + 12):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = put_machine("Button", c + Vector2i(2, 0), 0) as BeamButton
	var ds: Dispenser = put_machine("Dispenser", c + Vector2i(4, 0), 0) as Dispenser
	var ch: Chest = put_machine("Chest", c + Vector2i(4, -1), 0) as Chest
	ch.receive_item(IDs.I.APPLE, 2)
	await _settle()
	var items0: int = _items_near(c + Vector2i(6, 0))
	bt.press()
	var gave: bool = await wait_until(func() -> bool: return ds.given == 1, 1.0)
	await wait(0.4)
	ok("импульс — раздатчик выдал яблоко из сундука", gave and _items_near(c + Vector2i(6, 0)) > items0
			and chest_count(ch, IDs.I.APPLE) == 1, "в сундуке %d" % chest_count(ch, IDs.I.APPLE))
	await wait(Balance.BUTTON_SECONDS + 0.3)
	ok("один импульс — один предмет", ds.given == 1)
	# Яблоко лежит перед носиком: второй импульс ничего не выдаёт — раздатчик ждёт, пока его
	# заберут (с мигалкой он выбрасывал весь сундук за секунды, лишнее пропадало на полу).
	bt.press()
	var held: bool = await wait_until(func() -> bool: return ds.waits >= 1, 1.0)
	ok("прежнее яблоко не забрали — раздатчик ждёт и второе не выдаёт", held and ds.given == 1 and ds.misses == 0
			and chest_count(ch, IDs.I.APPLE) == 1 and ds.waiting() and ds.logic_hint().contains("ждёт"),
			"выдано %d, ждал %d, «%s»" % [ds.given, ds.waits, ds.logic_hint()])
	# По сети «ждёт» и «сундук пуст» едут клиенту в свободном байте состояния машины.
	var flags: Array = _net_flags(ds)
	ok("сеть: клиент узнаёт, что раздатчик ждёт (длина состояния прежняя)", flags == [MachineBase.NET_BASE_BYTES, false, true],
			str(flags))
	await wait(Balance.BUTTON_SECONDS + 0.2)
	# Другой вид в сундуке яблоко не задерживает: вишня летит следом.
	ch.receive_item(IDs.I.CHERRY, 1)
	bt.press()
	var cherry: bool = await wait_until(func() -> bool: return ds.given == 2, 1.0)
	ok("другой вид выдаётся: перед носиком по одной штуке каждого", cherry and chest_count(ch, IDs.I.APPLE) == 1
			and chest_count(ch, IDs.I.CHERRY) == 0)
	await wait(Balance.BUTTON_SECONDS + 0.4)
	# Яблоко забрали — следующий импульс выдаёт второе.
	_take_items(c + Vector2i(6, 0))
	await wait(0.1)
	ok("забрали — раздатчик больше не ждёт", not ds.waiting())
	await wait(Dispenser.WAIT_CHECK + 0.2)
	flags = _net_flags(ds)
	ok("забрали — лампа «ждёт» гаснет сама, без нового импульса", flags == [MachineBase.NET_BASE_BYTES, false, false],
			str(flags))
	bt.press()
	var second: bool = await wait_until(func() -> bool: return ds.given == 3, 1.0)
	ok("предмет забрали — раздатчик выдаёт следующий", second and chest_count(ch, IDs.I.APPLE) == 0)
	await wait(Balance.BUTTON_SECONDS + 0.4)
	_take_items(c + Vector2i(6, 0))
	await wait(0.1)
	bt.press()
	var miss: bool = await wait_until(func() -> bool: return ds.misses >= 1, 1.0)
	ok("сундук пуст — раздатчик щёлкает вхолостую", ds.given == 3 and miss and chest_count(ch, IDs.I.APPLE) == 0)
	flags = _net_flags(ds)
	ok("сеть: клиент узнаёт, что сундук пуст", flags == [MachineBase.NET_BASE_BYTES, true, false], str(flags))
	await wait(Balance.BUTTON_SECONDS + 0.2)
	await _feeder_line(c, ds, ch)
	await _catcher(c, ds, ch)
	for n in scene.get_children():
		if n is ItemEntity and (n as Node2D).global_position.distance_to(World.cell_to_world(c + Vector2i(6, 0))) < 80.0:
			n.queue_free()
	for v in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(4, -1)]:
		remove_machine(c + v)
	await _settle()


func _save_load() -> void:
	var cd: Vector2i = _o + Vector2i(20, 26)
	var cb: Vector2i = _o + Vector2i(23, 26)
	var cl: Vector2i = _o + Vector2i(26, 26)
	put_machine("Delay", cd, 4)
	put_machine("Blinker", cb, 2)
	var lt: BeamLatch = put_machine("Latch", cl, 0) as BeamLatch
	lt.set_state(true, Beams.G, 3)
	await _settle()
	ok("сохранение", Save.save_game("logic_time_test"))
	for v in [cd, cb, cl]:
		remove_machine(v)
	ok("загрузка", Save.load_game("logic_time_test"))
	await wait(0.6)
	var d = World.machines.get(cd)
	var b = World.machines.get(cb)
	var l = World.machines.get(cl)
	ok("после загрузки — задержка 1 с, мигалка 1 с", d is BeamDelay and d.ticks() == 10 and b is BeamBlinker
			and b.half_ticks() == 10, "%s %s" % [str(d), str(b)])
	ok("защёлка включена, зелёная, светит вверх — и сама не щёлкнула", l is BeamLatch and l.on and l.color == Beams.G
			and l.out_dir == 3 and _col(cl + Vector2i(0, -2)) == Beams.G,
			"%s: вкл %s, цвет %d, выход %d, луч над ней %d" % [str(l), str(l.on) if l is BeamLatch else "-",
			int(l.color) if l is BeamLatch else -1, int(l.out_dir) if l is BeamLatch else -1, _col(cl + Vector2i(0, -2))])
	Save.remove("logic_time_test")
	for v in [cd, cb, cl]:
		remove_machine(v)
	await _settle()


# ------------------------------------------------------------------ ПОМОЩНИКИ


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)


## Кормушка червя с раздатчиком и мигалкой (плейтест башни): в сундуке двенадцать яблок, в
## кормушку влезает восемь. Раньше раздатчик выбрасывал все двенадцать за шесть секунд, и
## лишнее через пять минут пропадало на полу. Теперь лишнее остаётся в сундуке.
func _feeder_line(c: Vector2i, ds: Dispenser, ch: Chest) -> void:
	_take_items(c + Vector2i(6, 0))
	remove_machine(c + Vector2i(2, 0))
	var feeder: WormFeeder = put_machine("WormFeeder", c + Vector2i(5, 0), 0) as WormFeeder
	ch.receive_item(IDs.I.APPLE, 12)
	var given0: int = ds.given
	put_machine("Blinker", c + Vector2i(2, 0), 0)
	var full: bool = await wait_until(func() -> bool:
		return feeder.food() == Balance.PET_FEEDER_CAP and ds.waiting(), 20.0)
	await wait(1.5)
	var lying: int = _items_near(c + Vector2i(6, 0))
	ok("мигалка и раздатчик у кормушки: кормушка полна, одно яблоко лежит рядом, остальные — в сундуке",
			full and feeder.food() == Balance.PET_FEEDER_CAP and lying == 1 and chest_count(ch, IDs.I.APPLE) == 3
			and ds.given - given0 == 9, "в кормушке %d, на полу %d, в сундуке %d, выдано %d" % [feeder.food(), lying,
			chest_count(ch, IDs.I.APPLE), ds.given - given0])
	# Червь съел лакомство: кормушка подбирает лежащее, раздатчик выдаёт следующее.
	feeder.eat_one()
	var again: bool = await wait_until(func() -> bool:
		return feeder.food() == Balance.PET_FEEDER_CAP and chest_count(ch, IDs.I.APPLE) == 2, 6.0)
	await wait(1.0)
	ok("червь съел одно — кормушка добрала, раздатчик выдал следующее, на полу снова одно", again
			and _items_near(c + Vector2i(6, 0)) == 1, "в кормушке %d, на полу %d, в сундуке %d" % [feeder.food(),
			_items_near(c + Vector2i(6, 0)), chest_count(ch, IDs.I.APPLE)])
	_take_items(c + Vector2i(6, 0))
	remove_machine(c + Vector2i(5, 0))


## Герой стоит в двух клетках от носика и ловит (ролик «Сила тока»: мигалка 0,4 с, яблоки —
## заряды). Пока предмет забирают, раздатчик не простаивает: выдаёт на каждый импульс.
func _catcher(c: Vector2i, ds: Dispenser, ch: Chest) -> void:
	remove_machine(c + Vector2i(2, 0))
	await _settle()
	_take_items(c + Vector2i(6, 0))
	ch.receive_item(IDs.I.APPLE, 30)
	(World.machines.get(c) as Ember).add_coal(2)
	var home: Vector2 = player.global_position
	stand_at_cell(c + Vector2i(6, 0))
	await wait(0.4)
	var had: int = player.inv.count_of(IDs.I.APPLE)
	var given0: int = ds.given
	var waits0: int = ds.waits
	put_machine("Blinker", c + Vector2i(2, 0), 0)
	await wait(CATCH_SEC)
	remove_machine(c + Vector2i(2, 0))
	await wait(1.2)
	var out: int = ds.given - given0
	var got: int = player.inv.count_of(IDs.I.APPLE) - had
	# Импульс мигалки — раз в 0,4 с; первый и последний могут не попасть в окно.
	var want: int = int(CATCH_SEC / 0.4) - 2
	ok("герой ловит у носика — раздатчик выдаёт на каждый импульс мигалки, ничего не лежит", out >= want
			and got == out and _items_near(c + Vector2i(6, 0)) == 0,
			"выдано %d (ждали от %d), поймано %d, ждал %d раз, лежит %d" % [out, want, got, ds.waits - waits0,
			_items_near(c + Vector2i(6, 0))])
	player.global_position = home
	player.vel = Vector2.ZERO


## Что узнаёт о раздатчике клиент: [прочитано байт, сундук пуст, ждёт].
func _net_flags(ds: Dispenser) -> Array:
	var twin: Dispenser = Dispenser.new()
	var used: int = twin.apply_net_state(ds.net_state())
	var out: Array = [used, twin._empty, twin._net_wait]
	twin.free()
	return out


## Забрать всё, что лежит у клетки c (как герой, который подошёл и подобрал).
func _take_items(c: Vector2i) -> void:
	var p: Vector2 = World.cell_to_world(c)
	for it in scene.get_children():
		if it is ItemEntity and (it as Node2D).global_position.distance_to(p) < 80.0:
			(it as ItemEntity)._unregister()
			it.queue_free()


func _items_near(c: Vector2i) -> int:
	var n: int = 0
	var p: Vector2 = World.cell_to_world(c)
	for it in scene.get_children():
		if it is ItemEntity and (it as Node2D).global_position.distance_to(p) < 60.0:
			n += (it as ItemEntity).count
	return n
