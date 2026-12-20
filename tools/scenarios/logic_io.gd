extends ScenarioBase
## Логика на лучах, пакет 2 (docs/logic.md): входы и выходы. Площадка в небе над
## лагерем, блоки ставит код, переключает герой и мир:
##  * нажимная плитка: пусто — луч гаснет; встал котик — проходит; ушёл — снова гаснет;
##  * датчик: «ДЕНЬ» днём пропускает, ночью нет; E — «НОЧЬ» (наоборот), ещё E — «ВРАГ»
##    (фантом ближе SENSOR_RANGE клеток), ещё E — «ЯЩИК» (#1290): полный сундук вплотную —
##    пропускает; ящик заказа — когда заказ набран, ящик червя — когда груза сколько держать;
##    сундук через клетку — не сосед;
##  * цветная лампа: горит цветом луча (красный, зелёный), без луча тёмная, светит слабо;
##  * мяу-пианино: луч зажёгся — одна нота, держится — тишина; E — сыграть самому;
##  * салютница: импульс кнопки — один салют;
##  * сохранение: режим датчика и нота пианино те же.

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
	await _plate()
	await _sensor()
	await _lamp()
	await _piano()
	await _launcher()
	await _save_load()
	clear_input()
	Game.time_of_day = 0.3
	finish()


func _recipes() -> void:
	var miss: Array = []
	for id in [IDs.I.PLATE, IDs.I.SENSOR, IDs.I.SIGNAL_LAMP, IDs.I.PIANO, IDs.I.LAUNCHER]:
		if DB.find_recipe_for(id).is_empty():
			miss.append(DB.item_name(id))
	ok("у плитки, датчика, лампы, пианино и салютницы есть рецепт руками", miss.is_empty(), str(miss))


func _plate() -> void:
	var c: Vector2i = _o + Vector2i(0, 2)
	for x in range(c.x - 1, c.x + 10):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(2)
	var pl: PressurePlate = put_machine("Plate", c + Vector2i(3, 0), 0) as PressurePlate
	stand_at_cell(c + Vector2i(7, 0))
	await wait(0.3)
	await _settle()
	ok("на плитке никого — луч гаснет в ней", not pl.on and _col(c + Vector2i(5, 0)) == 0)
	stand_at_cell(c + Vector2i(3, 0))
	var on: bool = await wait_until(func() -> bool: return pl.on, 1.0)
	await _settle()
	ok("встал котик — луч проходит", on and _col(c + Vector2i(5, 0)) == Beams.R)
	stand_at_cell(c + Vector2i(8, 0))
	var off: bool = await wait_until(func() -> bool: return not pl.on, 1.0)
	await _settle()
	ok("ушёл — снова гаснет", off and _col(c + Vector2i(5, 0)) == 0)
	pl.interact(player)
	ok("E плитку не переключает", not pl.on)
	for x in [0, 3]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _sensor() -> void:
	var c: Vector2i = _o + Vector2i(0, 6)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(4)
	var s: BeamSensor = put_machine("Sensor", c + Vector2i(3, 0), 0) as BeamSensor
	await wait(0.4)
	await _settle()
	ok("датчик «ДЕНЬ» днём — луч проходит", s.on and _col(c + Vector2i(5, 0)) == Beams.R)
	Game.time_of_day = Balance.NIGHT_START + 0.05
	await wait(0.5)
	await _settle()
	ok("ночью «ДЕНЬ» — луч гаснет", not s.on and _col(c + Vector2i(5, 0)) == 0)
	s.interact(player)
	await wait(0.4)
	await _settle()
	ok("E — режим «НОЧЬ»: ночью проходит", s.dir == 1 and s.on and _col(c + Vector2i(5, 0)) == Beams.R)
	Game.time_of_day = 0.3
	s.interact(player)
	await wait(0.4)
	await _settle()
	ok("E — режим «ВРАГ»: врагов нет — гаснет", s.dir == 2 and not s.on)
	var ph: Node = spawn_phantom_at(World.cell_to_world(c + Vector2i(6, -2)), "echo")
	var seen: bool = await wait_until(func() -> bool: return s.on, 1.5)
	ok("фантом рядом — датчик пропускает луч", ph != null and seen)
	if ph != null and is_instance_valid(ph):
		ph.queue_free()
	var gone: bool = await wait_until(func() -> bool: return not s.on, 1.5)
	ok("фантома нет — снова гаснет", gone)
	await _box_mode(s, c)
	for x in [0, 3]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


## Режим «ЯЩИК» (#1290, ADR-007, этап 4): полный ящик вплотную к датчику — луч идёт.
func _box_mode(s: BeamSensor, c: Vector2i) -> void:
	var e: Ember = World.machines.get(c) as Ember
	if e != null:
		e.add_coal(2)   # огонёк светит дальше: луч сквозь датчик проверяем и здесь
	s.interact(player)
	var top: Vector2i = c + Vector2i(3, -1)
	var box: Chest = put_machine("Chest", top, 0) as Chest
	await wait(0.4)
	await _settle()
	ok("E — режим «ЯЩИК»: в сундуке рядом есть пустые ячейки — луч гаснет", s.dir == BeamSensor.MODE_BOX
			and not s.on and s.logic_hint().contains("«ЯЩИК»"), s.logic_hint())
	for i in box.slots.size():
		box.slots[i] = ItemStack.new(IDs.I.STONE, 1)
	var full: bool = await wait_until(func() -> bool: return s.on, 1.0)
	await _settle()
	ok("в сундуке не осталось пустой ячейки — луч проходит", full and _col(c + Vector2i(5, 0)) == Beams.R)
	box.slots[0] = ItemStack.new()
	var freed: bool = await wait_until(func() -> bool: return not s.on, 1.0)
	ok("ячейка освободилась — гаснет", freed)
	remove_machine(top)
	# Ящик заказа: полон, когда заказ набран.
	var ob: OrderBox = put_machine("OrderBox", top, 0) as OrderBox
	ob.set_order(0, IDs.I.GLASS)
	var want: int = ob.target(IDs.I.GLASS)
	ob.put(IDs.I.GLASS, want - 1)
	await wait(0.4)
	ok("ящик заказа не набран — не полон", want > 1 and not BeamSensor.full_box(ob) and not s.on, "заказ %d" % want)
	ob.put(IDs.I.GLASS, 1)
	var met: bool = await wait_until(func() -> bool: return s.on, 1.0)
	ok("заказ набран — луч проходит", ob.done() and met)
	remove_machine(top)
	# Ящик червя с числом «сколько держать»: полон, когда груза столько.
	var rb: RequestBox = put_machine("RequestBox", top, 0) as RequestBox
	rb.keep = 10
	var cargo: int = int(rb.ask_ids()[0])
	rb.receive_item(cargo, 9)
	ok("ящик червя: груза меньше, чем держать, — не полон", not BeamSensor.full_box(rb))
	rb.receive_item(cargo, 1)
	ok("груза столько, сколько держать, — полон", BeamSensor.full_box(rb))
	remove_machine(top)
	# Полный сундук через клетку — датчику не сосед.
	var far_c: Vector2i = c + Vector2i(3, -2)
	var far: Chest = put_machine("Chest", far_c, 0) as Chest
	for i in far.slots.size():
		far.slots[i] = ItemStack.new(IDs.I.STONE, 1)
	await wait(0.4)
	ok("полный сундук через клетку от датчика не считается", not s.box_full() and not s.on)
	remove_machine(far_c)
	s.interact(player)
	await wait(0.35)
	ok("в одиночной игре датчик «ЧУЖОЙ» не пропускает свет", s.dir == BeamSensor.MODE_STRANGER and not s.on)
	put_machine("Dynamite", c + Vector2i(5, 0), 0)
	put_machine("AtomBomb", c + Vector2i(6, 0), 0)
	var stored: Dictionary = SchemeCode.decode(SchemeCode.encode(GhostPlan.capture(c, "")))
	var items := {}
	for row in stored.get("cells", []):
		items[row[2]] = row
	ok("тетрадь и код схемы помнят оба заряда и режим датчика", items.has(IDs.I.DYNAMITE)
			and items.has(IDs.I.ATOM_BOMB) and items.has(IDs.I.SENSOR) and items[IDs.I.SENSOR][3] == "ЧУЖОЙ"
			and items[IDs.I.SENSOR][4] == BeamSensor.MODE_STRANGER)
	remove_machine(c + Vector2i(5, 0))
	remove_machine(c + Vector2i(6, 0))


func _lamp() -> void:
	var c: Vector2i = _o + Vector2i(0, 10)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(1)
	var lv: Lever = put_machine("Lever", c + Vector2i(2, 0), 0) as Lever
	var lamp: SignalLamp = put_machine("SignalLamp", c + Vector2i(5, 0), 0) as SignalLamp
	await _settle()
	await _settle()
	ok("рычаг выключен — лампа тёмная", lamp.lit_color == 0)
	var l0: float = World.light_at(c + Vector2i(5, 0))
	lv.set_on(true)
	await _settle()
	await _settle()
	ok("рычаг включён — лампа горит красным", lamp.lit_color == Beams.R)
	var l1: float = World.light_at(c + Vector2i(5, 0))
	ok("лампа светит, но слабо (фантомов не гонит)", l1 - l0 > 0.1 and l1 - l0 <= Balance.SIGNAL_LAMP_LIGHT + 0.01,
			"свет %.2f → %.2f" % [l0, l1])
	e.set_color(Beams.G)
	await _settle()
	await _settle()
	ok("огонёк зелёный — лампа зелёная", lamp.lit_color == Beams.G)
	lv.set_on(false)
	await _settle()
	await _settle()
	ok("снова выключили — погасла", lamp.lit_color == 0)
	for x in [0, 2, 5]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _piano() -> void:
	var c: Vector2i = _o + Vector2i(0, 14)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(1)
	var bt: BeamButton = put_machine("Button", c + Vector2i(2, 0), 0) as BeamButton
	var pn: MeowPiano = put_machine("Piano", c + Vector2i(5, 0), 2) as MeowPiano
	await _settle()
	var p0: int = pn.plays
	bt.press()
	var played: bool = await wait_until(func() -> bool: return pn.plays == p0 + 1, 1.0)
	ok("кнопка — пианино мяукнуло нотой «%s»" % MeowPiano.NOTES[pn.dir], played and pn.dir == 2)
	await wait(0.8)
	ok("луч держится — больше не звучит", pn.plays == p0 + 1, "%d" % (pn.plays - p0))
	await wait(Balance.BUTTON_SECONDS + 0.4)
	bt.press()
	var again: bool = await wait_until(func() -> bool: return pn.plays == p0 + 2, 1.0)
	ok("отпустили и нажали снова — ещё нота", again)
	pn.turn()
	ok("ПКМ — следующая нота «%s»" % MeowPiano.NOTES[pn.dir], pn.dir == 3)
	pn.interact(player)
	ok("E — сыграть самому", pn.plays == p0 + 3)
	await wait(Balance.BUTTON_SECONDS + 0.3)
	for x in [0, 2]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _launcher() -> void:
	var c: Vector2i = _o + Vector2i(0, 18)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(1)
	var bt: BeamButton = put_machine("Button", c + Vector2i(2, 0), 0) as BeamButton
	var ln: FireworkLauncher = put_machine("Launcher", c + Vector2i(5, 0), 0) as FireworkLauncher
	await _settle()
	ok("без луча салютница молчит", ln.shots == 0)
	bt.press()
	var fired: bool = await wait_until(func() -> bool: return ln.shots == 1, 1.0)
	ok("кнопка — салют", fired)
	await wait(Balance.BUTTON_SECONDS + 0.5)
	ok("один импульс — один салют", ln.shots == 1)
	for x in [0, 2, 5]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


func _save_load() -> void:
	var cs: Vector2i = _o + Vector2i(10, 22)
	var cp: Vector2i = _o + Vector2i(13, 22)
	put_machine("Sensor", cs, 1)
	put_machine("Piano", cp, 5)
	ok("сохранение", Save.save_game("logic_io_test"))
	remove_machine(cs)
	remove_machine(cp)
	ok("загрузка", Save.load_game("logic_io_test"))
	var s = World.machines.get(cs)
	var p = World.machines.get(cp)
	ok("после загрузки — датчик «НОЧЬ» и нота «ЛЯ»", s is BeamSensor and int(s.dir) == 1 and p is MeowPiano
			and int(p.dir) == 5, "%s %s" % [str(s), str(p)])
	Save.remove("logic_io_test")
	remove_machine(cs)
	remove_machine(cp)


# ------------------------------------------------------------------ ПОМОЩНИКИ


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)
