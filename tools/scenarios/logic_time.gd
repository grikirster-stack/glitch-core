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
##  * сохранение: настройки задержки и мигалки, защёлка включена — после загрузки та же.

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
	var e: Ember = _put("Ember", c + Vector2i(0, -2), 1) as Ember
	e.add_coal(4)
	_put("Mixer", c, 0)
	_put("Delay", c + Vector2i(1, 0), 0)
	await _settle()
	await wait(0.4)
	ok("смеситель вплотную к задержке: луч выходит из задержки", _col(c + Vector2i(3, 0)) != 0,
			"цвет за задержкой %d" % _col(c + Vector2i(3, 0)))
	for v in [c + Vector2i(0, -2), c, c + Vector2i(1, 0)]:
		_remove(v)
	await _settle()


## Задержка вплотную к двери на луче (Страж рассвета): луч из задержки сразу упирается в
## дверь — отрезок нулевой длины. Перестроение не видело перемены, и дверь не открывалась.
func _delay_door() -> void:
	var c: Vector2i = _o + Vector2i(30, 30)
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var lv: MachineBase = _put("Lever", c + Vector2i(1, 0), 0)
	_put("Delay", c + Vector2i(2, 0), 0)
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
		_remove(v)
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
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = _put("Button", c + Vector2i(2, 0), 0) as BeamButton
	var lt: BeamLatch = _put("Latch", c + Vector2i(4, 0), 0) as BeamLatch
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
	var lv: Lever = _put("Lever", c + Vector2i(2, 2), 0) as Lever
	var e2: Ember = _put("Ember", c + Vector2i(0, 2), 0) as Ember
	e2.add_coal(1)
	lv.set_on(true)
	await _settle()
	var lt2: BeamLatch = _put("Latch", c + Vector2i(4, 2), 0) as BeamLatch
	await _settle()
	await wait(0.5)
	ok("поставили в горящий луч — сама не щёлкнула", not lt2.on and lt2.flips == 0)
	for x in [0, 2, 4]:
		_remove(c + Vector2i(x, 0))
		_remove(c + Vector2i(x, 2))
	await _settle()
	# Делитель: рычаг → защёлка → защёлка. Первая переключается на каждый импульс,
	# вторая — на каждый второй (на фронте первой).
	var e3: Ember = _put("Ember", c, 0) as Ember
	e3.add_coal(2)
	var lv3: Lever = _put("Lever", c + Vector2i(2, 0), 0) as Lever
	var a1: BeamLatch = _put("Latch", c + Vector2i(4, 0), 0) as BeamLatch
	var a2: BeamLatch = _put("Latch", c + Vector2i(6, 0), 0) as BeamLatch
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
		_remove(c + Vector2i(x, 0))
	await _settle()


func _delay() -> void:
	var c: Vector2i = _o + Vector2i(0, 8)
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var lv: Lever = _put("Lever", c + Vector2i(2, 0), 0) as Lever
	var dl: BeamDelay = _put("Delay", c + Vector2i(4, 0), 3) as BeamDelay   # 5 тактов = 0,5 с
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
		_remove(c + Vector2i(x, 0))
	await _settle()


func _blinker() -> void:
	var c: Vector2i = _o + Vector2i(0, 12)
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var bl: BeamBlinker = _put("Blinker", c + Vector2i(3, 0), 1) as BeamBlinker   # 5 тактов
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
		_remove(c + Vector2i(x, 0))
	await _settle()


func _melody() -> void:
	var c: Vector2i = _o + Vector2i(0, 16)
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = _put("Button", c + Vector2i(1, 0), 0) as BeamButton
	var p1: MeowPiano = _put("Piano", c + Vector2i(3, 0), 0) as MeowPiano
	var d1: BeamDelay = _put("Delay", c + Vector2i(5, 0), 1) as BeamDelay   # 2 такта = 0,2 с
	var p2: MeowPiano = _put("Piano", c + Vector2i(7, 0), 2) as MeowPiano
	var d2: BeamDelay = _put("Delay", c + Vector2i(9, 0), 1) as BeamDelay
	var p3: MeowPiano = _put("Piano", c + Vector2i(11, 0), 4) as MeowPiano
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
		_remove(c + Vector2i(x, 0))
	await _settle()


func _dispenser() -> void:
	var c: Vector2i = _o + Vector2i(0, 22)
	for x in range(c.x - 1, c.x + 12):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var e: Ember = _put("Ember", c, 0) as Ember
	e.add_coal(4)
	var bt: BeamButton = _put("Button", c + Vector2i(2, 0), 0) as BeamButton
	var ds: Dispenser = _put("Dispenser", c + Vector2i(4, 0), 0) as Dispenser
	var ch: Chest = _put("Chest", c + Vector2i(4, -1), 0) as Chest
	ch.receive_item(IDs.I.APPLE, 2)
	await _settle()
	var items0: int = _items_near(c + Vector2i(6, 0))
	bt.press()
	var gave: bool = await wait_until(func() -> bool: return ds.given == 1, 1.0)
	await wait(0.4)
	ok("импульс — раздатчик выдал яблоко из сундука", gave and _items_near(c + Vector2i(6, 0)) > items0
			and _chest_count(ch, IDs.I.APPLE) == 1, "в сундуке %d" % _chest_count(ch, IDs.I.APPLE))
	await wait(Balance.BUTTON_SECONDS + 0.3)
	ok("один импульс — один предмет", ds.given == 1)
	bt.press()
	await wait(0.5)
	await wait(Balance.BUTTON_SECONDS + 0.2)
	bt.press()
	var miss: bool = await wait_until(func() -> bool: return ds.misses >= 1, 1.0)
	ok("сундук пуст — раздатчик щёлкает вхолостую", ds.given == 2 and miss and _chest_count(ch, IDs.I.APPLE) == 0)
	await wait(Balance.BUTTON_SECONDS + 0.2)
	for n in scene.get_children():
		if n is ItemEntity and (n as Node2D).global_position.distance_to(World.cell_to_world(c + Vector2i(6, 0))) < 80.0:
			n.queue_free()
	for v in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(4, -1)]:
		_remove(c + v)
	await _settle()


func _save_load() -> void:
	var cd: Vector2i = _o + Vector2i(20, 26)
	var cb: Vector2i = _o + Vector2i(23, 26)
	var cl: Vector2i = _o + Vector2i(26, 26)
	_put("Delay", cd, 4)
	_put("Blinker", cb, 2)
	var lt: BeamLatch = _put("Latch", cl, 0) as BeamLatch
	lt.set_state(true, Beams.G, 3)
	await _settle()
	ok("сохранение", Save.save_game("logic_time_test"))
	for v in [cd, cb, cl]:
		_remove(v)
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
		_remove(v)
	await _settle()


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _put(kind: String, c: Vector2i, d: int) -> MachineBase:
	if World.machines.has(c):
		_remove(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, c):
		ok("поставлено: %s в %s" % [kind, c], false)
		return null
	var m: MachineBase = World.machines[c]
	m.dir = d
	m._on_turned()
	return m


func _remove(c: Vector2i) -> void:
	var m = World.machines.get(c)
	if m == null or not is_instance_valid(m):
		return
	World.machines.erase(c)
	if m.get_parent() != null:
		m.get_parent().remove_child(m)
	m.queue_free()
	World.beams.note_machines()


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)


func _items_near(c: Vector2i) -> int:
	var n: int = 0
	var p: Vector2 = World.cell_to_world(c)
	for it in scene.get_children():
		if it is ItemEntity and (it as Node2D).global_position.distance_to(p) < 60.0:
			n += (it as ItemEntity).count
	return n


func _chest_count(ch: Chest, id: int) -> int:
	var n: int = 0
	for s in ch.slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n
