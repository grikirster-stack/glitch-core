extends ScenarioBase
## Маяк вплотную (ролик «Страж рассвета 2», docs/video_dawn_guard_2.md).
##
## Приёмник луча, стоящий прямо у источника или у постройки на пути, раньше не загорался:
## вход в соседнюю клетку — отрезок нулевой длины, его нет в списке отрезков, и Beams не
## сообщал маяку цвет. Проверяем три случая вплотную:
##   горелка (уголь) → маяк: красный;
##   горелка (уголь) → смеситель ← горелка (медь), смеситель → маяк: жёлтый, свет прожектора;
##   то же через заслонку «ДА»: без луча в бок маяк тёмный, с лучом огонька — жёлтый.


func run() -> void:
	player.invuln = 1.0e9
	var floor_y: int = stand_in_corridor(2)
	await wait(0.4)
	var o: Vector2i = Vector2i(World.beacon_cell.x + 6, floor_y - 3)
	for x in range(o.x - 2, o.x + 14):
		for y in range(o.y - 4, o.y + 3):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)

	# 1. Горелка → маяк вплотную.
	var b1: Vector2i = o
	var p1: Vector2i = o + Vector2i(1, 0)
	ok("горелка и маяк поставлены", MachineBase.place_machine("Burner", b1) and MachineBase.place_machine("Pharos", p1))
	var burner: Burner = World.machines.get(b1) as Burner
	var ph1: Pharos = World.machines.get(p1) as Pharos
	if burner == null or ph1 == null:
		finish()
		return
	burner.dir = 0
	burner.add_fuel(IDs.I.COAL, 4)
	await wait(0.1)
	_flush()
	ok("маяк вплотную к горелке загорелся красным", ph1.active and ph1.color == Beams.R,
			"цвет %d, горит %s" % [ph1.color, str(ph1.active)])

	# 2. Две горелки → смеситель → маяк вплотную: жёлтый прожектор.
	var mx: Vector2i = o + Vector2i(6, 0)
	var br: Vector2i = mx + Vector2i(1, 0)
	var bg: Vector2i = mx + Vector2i(0, -1)
	var p2: Vector2i = mx + Vector2i(-1, 0)
	ok("смеситель, две горелки и маяк", MachineBase.place_machine("Mixer", mx) and MachineBase.place_machine("Burner", br)
			and MachineBase.place_machine("Burner", bg) and MachineBase.place_machine("Pharos", p2))
	var mixer = World.machines.get(mx)
	var red: Burner = World.machines.get(br) as Burner
	var green: Burner = World.machines.get(bg) as Burner
	var ph2: Pharos = World.machines.get(p2) as Pharos
	mixer.dir = 2
	red.dir = 2
	green.dir = 1
	red.add_fuel(IDs.I.COAL, 4)
	green.add_fuel(IDs.I.COPPER_ORE, 4)
	await wait(0.1)
	_flush()
	ok("маяк вплотную к смесителю — жёлтый", ph2.active and ph2.color == Beams.Y,
			"цвет %d, горит %s" % [ph2.color, str(ph2.active)])
	var lit: float = World.light_at(p2 + Vector2i(-3, 0))
	ok("прожектор светит (≥ 2.0 в 3 клетках)", lit >= 2.0, "%.2f" % lit)

	# 3. Заслонка «ДА» между смесителем и маяком: открывает только луч в бок.
	World.machines.erase(p2)
	ph2.queue_free()
	var sh: Vector2i = p2
	var p3: Vector2i = p2 + Vector2i(-1, 0)
	await await_frame()
	ok("заслонка и маяк", MachineBase.place_machine("Shutter", sh) and MachineBase.place_machine("Pharos", p3))
	var shutter = World.machines.get(sh)
	var ph3: Pharos = World.machines.get(p3) as Pharos
	shutter.mode = shutter.MODE_YES
	World.beams.note_machines()
	_flush()
	_flush()
	ok("без луча в бок заслонка «ДА» закрыта — маяк тёмный", not ph3.active, "цвет %d" % ph3.color)
	var ember_cell: Vector2i = sh + Vector2i(0, -2)
	ok("огонёк над заслонкой", MachineBase.place_machine("Ember", ember_cell))
	var ember = World.machines.get(ember_cell)
	ember.dir = 1
	ember.set("coal", 4)
	await wait(0.2)
	_flush()
	_flush()
	ok("тонкий луч в бок открыл толстый — маяк жёлтый", ph3.active and ph3.color == Beams.Y,
			"цвет %d, горит %s" % [ph3.color, str(ph3.active)])
	finish()


func _flush() -> void:
	if World.beams != null:
		World.beams.note_machines()
		World.beams.rebuild()
		World._apply_beam_lights()
