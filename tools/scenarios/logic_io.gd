extends ScenarioBase
## Логика на лучах, пакет 2 (docs/logic.md): входы и выходы. Площадка в небе над
## лагерем, блоки ставит код, переключает герой и мир:
##  * нажимная плитка: пусто — луч гаснет; встал котик — проходит; ушёл — снова гаснет;
##  * датчик: «ДЕНЬ» днём пропускает, ночью нет; E — «НОЧЬ» (наоборот), ещё E — «ВРАГ»
##    (фантом ближе SENSOR_RANGE клеток), ещё E — «МЯЧ» (мячик ближе SENSOR_BALL_RANGE клеток,
##    #1278), ещё E — снова «ДЕНЬ»;
##  * цветная лампа: горит цветом луча (красный, зелёный), без луча тёмная, светит слабо;
##  * мяу-пианино: луч зажёгся — одна нота, держится — тишина; E — сыграть самому;
##  * салютница: импульс кнопки — один салют;
##  * сохранение: режим датчика (и «МЯЧ») и нота пианино те же; режим «МЯЧ» идёт по сети.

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
	# Режим «МЯЧ» (#1278): мячик ближе трёх клеток — луч проходит.
	s.interact(player)
	await wait(0.4)
	await _settle()
	ok("E — режим «МЯЧ»: мячика нет — гаснет", s.dir == 3 and not s.on and _col(c + Vector2i(5, 0)) == 0)
	World.set_tile(c.x + 4, c.y + 1, IDs.T.STONE)
	var ball: ToyBall = ToyBall.create(World.cell_to_world(c + Vector2i(4, 0)), Vector2.ZERO)
	World.add_world_node(ball)
	var ball_on: bool = await wait_until(func() -> bool: return s.on, 1.5)
	await _settle()
	ok("мячик рядом — датчик пропускает луч", ball_on and _col(c + Vector2i(5, 0)) == Beams.R,
			"мячик в %.0f px от датчика" % ball.global_position.distance_to(s.global_position))
	ball.global_position = World.cell_to_world(c + Vector2i(3 + int(Balance.SENSOR_BALL_RANGE) + 3, -2))
	var ball_off: bool = await wait_until(func() -> bool: return not s.on, 1.5)
	ok("мячик укатился дальше трёх клеток — гаснет", ball_off)
	ball.queue_free()
	World.set_tile(c.x + 4, c.y + 1, IDs.T.AIR)
	s.interact(player)
	ok("ещё E — по кругу снова «ДЕНЬ»", s.dir == 0, "режим %d" % s.dir)
	for x in [0, 3]:
		remove_machine(c + Vector2i(x, 0))
	await _settle()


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
	var cb: Vector2i = _o + Vector2i(16, 22)
	put_machine("Sensor", cs, 1)
	put_machine("Piano", cp, 5)
	var ball_sensor: BeamSensor = put_machine("Sensor", cb, 3) as BeamSensor
	# Режим по сети — два бита направления: «МЯЧ» (3) в них помещается, протокол прежний.
	var probe: BeamSensor = MachineBase.create("Sensor") as BeamSensor
	probe.apply_net_state(ball_sensor.net_state())
	ok("режим «МЯЧ» идёт по сети в двух битах направления", probe.dir == 3, "режим у клиента %d" % probe.dir)
	probe.free()
	ok("сохранение", Save.save_game("logic_io_test"))
	remove_machine(cs)
	remove_machine(cp)
	remove_machine(cb)
	ok("загрузка", Save.load_game("logic_io_test"))
	var s = World.machines.get(cs)
	var p = World.machines.get(cp)
	var b = World.machines.get(cb)
	ok("после загрузки — датчик «НОЧЬ», нота «ЛЯ» и датчик «МЯЧ»", s is BeamSensor and int(s.dir) == 1 and p is MeowPiano
			and int(p.dir) == 5 and b is BeamSensor and int(b.dir) == 3, "%s %s %s" % [str(s), str(p), str(b)])
	Save.remove("logic_io_test")
	remove_machine(cs)
	remove_machine(cp)
	remove_machine(cb)


# ------------------------------------------------------------------ ПОМОЩНИКИ


func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)
