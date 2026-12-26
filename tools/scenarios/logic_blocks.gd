extends ScenarioBase
## Логика на лучах (docs/logic.md), первый набор: огонёк, цветное стекло, заслонка,
## рычаг, кнопка и дверь на луче. Площадка — в небе над лагерем, всё ставится кодом.
##  * огонёк: тонкий луч (faint) своего цвета; не светит и маяк не кормит; E меняет
##    цвет; днём под небом горит от солнца (уголь цел), ночью жжёт уголь; ниточку вниз
##    укорачивает сундук, убрали его — она снова полная;
##  * цветное стекло: белый коллектора сквозь красное — красный; синий сквозь красное — нет;
##  * рычаг: выключен — луч гаснет, включён — идёт дальше; E героя — одно переключение;
##    навёл на рычаг над нейроном и сразу E — щёлкнул рычаг, а не окно нейрона;
##  * кнопка: E — луч проходит BUTTON_SECONDS, потом сам гаснет;
##  * заслонка: «НЕ» — луч в бок закрывает проход, «ДА» — открывает; две «ДА» — И;
##  * дверь на луче: луч в нижнюю клетку открывает всю створку из двух клеток, погас —
##    закрылась; герой в проёме — ждёт, пока выйдет;
##  * сохранение: рычаг, стекло, заслонка и огонёк — те же после загрузки.

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 6)
	for y in range(_o.y - 4, _o.y + 40):
		for x in range(_o.x - 2, _o.x + 46):
			World.set_tile(x, y, IDs.T.AIR)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	await wait(0.2)
	_recipes()
	await _ember()
	await _glass()
	await _lever_and_button()
	await _shutter()
	await _door()
	await _hero_e()
	await _aim_and_e()
	await _save_load()
	clear_input()
	finish()


func _recipes() -> void:
	var miss: Array = []
	for id in [IDs.I.EMBER, IDs.I.COLOR_GLASS, IDs.I.SHUTTER, IDs.I.LEVER, IDs.I.BUTTON, IDs.I.LIGHT_DOOR]:
		if DB.find_recipe_for(id).is_empty():
			miss.append(DB.item_name(id))
	ok("у всех блоков логики есть рецепт руками", miss.is_empty(), str(miss))


func _ember() -> void:
	var c: Vector2i = _o + Vector2i(0, 2)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(2)
	await _settle()
	var at: Vector2i = c + Vector2i(5, 0)
	ok("огонёк горит красным тонким лучом", _col(at) == Beams.R and _faint_at(at), "цвет %d" % _col(at))
	ok("тонкий луч не светит (нет в strong_cells)", not World.beams.strong_cells.has(at))
	ok("днём под небом — от солнца, уголь цел", e.sunny and e.coal == 2 and e.burn_left == 0.0,
			"солнце %s, угля %d" % [e.sunny, e.coal])
	e.interact(player)
	await _settle()
	ok("E пустой рукой — зелёный", e.color == Beams.G and _col(at) == Beams.G)
	await _thin_down(c + Vector2i(20, 0))
	# Маяк в тонком луче молчит.
	var ph: Pharos = put_machine("Pharos", c + Vector2i(8, 0), 0) as Pharos
	await _settle()
	ok("маяк от тонкого луча не работает", ph != null and not ph.active and ph.color == 0)
	remove_machine(c + Vector2i(8, 0))
	# Ночь: жжёт уголь.
	Game.time_of_day = Balance.NIGHT_START + 0.05
	await wait(1.2)
	ok("ночью жжёт уголь (один горит %d с)" % int(Balance.EMBER_COAL_SECONDS),
			not e.sunny and e.coal == 1 and e.burn_left > Balance.EMBER_COAL_SECONDS - 5.0,
			"угля %d, горит ещё %.0f с" % [e.coal, e.burn_left])
	Game.time_of_day = 0.3
	remove_machine(c)
	await _settle()


## Сундук в ниточке, которая идёт вниз, её укорачивает, убрали — она снова полная. Подпись картины
## лучей (Beams._seg_sig) путала длины вертикального луча: из этого ряда 2 и 16 клеток давали одно
## число, и луч оставался нарисован сквозь сундук.
func _thin_down(c: Vector2i) -> void:
	var e: Ember = put_machine("Ember", c, 1) as Ember
	e.add_coal(1)
	await _settle()
	var far: Vector2i = c + Vector2i(0, Balance.BEAM_LEN_EMBER)
	var long: bool = _col(far) == Beams.R
	put_machine("Chest", c + Vector2i(0, 3), 0)
	await _settle()
	ok("сундук в вертикальной ниточке её укорачивает", long and _col(c + Vector2i(0, 2)) == Beams.R
			and _col(far) == 0, "ряд %d: была до конца %s, за сундуком цвет %d" % [c.y, long, _col(far)])
	remove_machine(c + Vector2i(0, 3))
	await _settle()
	ok("сундук убрали — ниточка снова полная", _col(far) == Beams.R)
	remove_machine(c)
	await _settle()


func _glass() -> void:
	# Белый коллектора сквозь красное стекло — красный.
	var c: Vector2i = _o + Vector2i(0, 5)
	put_machine("Collector", c, 0)
	var g: ColorGlass = put_machine("ColorGlass", c + Vector2i(3, 0), 0) as ColorGlass
	g.set_filter(Beams.R)
	await _settle()
	ok("белый сквозь красное стекло — красный", _col(c + Vector2i(2, 0)) == Beams.W
			and _col(c + Vector2i(5, 0)) == Beams.R, "до %d, после %d" % [_col(c + Vector2i(2, 0)), _col(c + Vector2i(5, 0))])
	g.interact(player)
	await _settle()
	ok("E — зелёное стекло: после него зелёный", g.filter == Beams.G and _col(c + Vector2i(5, 0)) == Beams.G)
	# Синий огонёк сквозь красное стекло не проходит.
	var e: Ember = put_machine("Ember", c + Vector2i(0, 2), 0) as Ember
	e.add_coal(1)
	e.set_color(Beams.B)
	var g2: ColorGlass = put_machine("ColorGlass", c + Vector2i(3, 2), 0) as ColorGlass
	g2.set_filter(Beams.R)
	await _settle()
	ok("синий сквозь красное — не проходит", _col(c + Vector2i(2, 2)) == Beams.B and _col(c + Vector2i(5, 2)) == 0)
	g2.set_filter(Beams.M)
	await _settle()
	ok("синий сквозь пурпурное (красный + синий) — проходит", _col(c + Vector2i(5, 2)) == Beams.B)
	for x in [0, 3]:
		remove_machine(c + Vector2i(x, 0))
		remove_machine(c + Vector2i(x, 2))
	await _settle()


func _lever_and_button() -> void:
	var c: Vector2i = _o + Vector2i(0, 10)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(1)
	var lv: Lever = put_machine("Lever", c + Vector2i(3, 0), 0) as Lever
	await _settle()
	ok("рычаг выключен — луч гаснет в нём", _col(c + Vector2i(2, 0)) == Beams.R and _col(c + Vector2i(4, 0)) == 0)
	lv.interact(player)
	await _settle()
	ok("рычаг включён — луч идёт дальше", lv.on and _col(c + Vector2i(6, 0)) == Beams.R and lv.passed())
	lv.interact(player)
	await _settle()
	ok("и снова выключен", not lv.on and _col(c + Vector2i(6, 0)) == 0)
	remove_machine(c + Vector2i(3, 0))
	var bt: BeamButton = put_machine("Button", c + Vector2i(3, 0), 0) as BeamButton
	await _settle()
	bt.interact(player)
	await _settle()
	ok("кнопка нажата — луч проходит", bt.on and _col(c + Vector2i(6, 0)) == Beams.R)
	await wait(Balance.BUTTON_SECONDS + 0.4)
	ok("через %d с кнопка отпустилась сама" % int(Balance.BUTTON_SECONDS), not bt.on and _col(c + Vector2i(6, 0)) == 0)
	remove_machine(c)
	remove_machine(c + Vector2i(3, 0))
	await _settle()


func _shutter() -> void:
	# НЕ: красный насквозь слева направо, зелёный рычагом в бок сверху.
	var c: Vector2i = _o + Vector2i(0, 16)
	var a: Ember = put_machine("Ember", c, 0) as Ember
	a.add_coal(1)
	var sh: Shutter = put_machine("Shutter", c + Vector2i(4, 0), 0) as Shutter
	var ctl: Ember = put_machine("Ember", c + Vector2i(4, -4), 1) as Ember
	ctl.add_coal(1)
	ctl.set_color(Beams.G)
	var lv: Lever = put_machine("Lever", c + Vector2i(4, -2), 0) as Lever
	var out: Vector2i = c + Vector2i(7, 0)
	await _settle()
	ok("НЕ: в бок темно — проход открыт", _col(out) == Beams.R and sh.is_open())
	lv.set_on(true)
	await _settle()
	ok("НЕ: в бок светят — проход закрыт", _col(out) == 0 and sh.controlled())
	sh.interact(player)
	await _settle()
	ok("ДА (E): в бок светят — проход открыт", sh.mode == Shutter.MODE_YES and _col(out) == Beams.R)
	lv.set_on(false)
	await _settle()
	ok("ДА: в бок темно — закрыт", _col(out) == 0)
	# И: вторая заслонка «ДА» дальше по линии, своё управление рычагом.
	var sh2: Shutter = put_machine("Shutter", c + Vector2i(9, 0), 0) as Shutter
	sh2.set_mode(Shutter.MODE_YES)
	var ctl2: Ember = put_machine("Ember", c + Vector2i(9, -4), 1) as Ember
	ctl2.add_coal(1)
	ctl2.set_color(Beams.B)
	var lv2: Lever = put_machine("Lever", c + Vector2i(9, -2), 0) as Lever
	var out2: Vector2i = c + Vector2i(12, 0)
	var table: Array = []
	var good: bool = true
	for bits in 4:
		lv.set_on((bits & 1) != 0)
		lv2.set_on((bits & 2) != 0)
		await _settle()
		var got: bool = _col(out2) == Beams.R
		var want: bool = bits == 3
		table.append("%d%d→%d" % [bits & 1, (bits >> 1) & 1, int(got)])
		good = good and got == want
	ok("две заслонки «ДА» подряд — И", good, " ".join(table))
	for d in [Vector2i(0, 0), Vector2i(4, 0), Vector2i(4, -4), Vector2i(4, -2), Vector2i(9, 0), Vector2i(9, -4), Vector2i(9, -2)]:
		remove_machine(c + d)
	await _settle()


func _door() -> void:
	# Дверь из двух клеток на каменном полу; огонёк бьёт в нижнюю через рычаг.
	var c: Vector2i = _o + Vector2i(0, 24)
	for x in range(c.x - 1, c.x + 12):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var dx: int = c.x + 8
	World.set_tile(dx, c.y, IDs.T.LIGHT_DOOR)
	World.set_tile(dx, c.y - 1, IDs.T.LIGHT_DOOR)
	var e: Ember = put_machine("Ember", c, 0) as Ember
	e.add_coal(1)
	var lv: Lever = put_machine("Lever", c + Vector2i(3, 0), 0) as Lever
	await _settle()
	ok("дверь заперта, пока луча нет", World.get_tile(dx, c.y) == IDs.T.LIGHT_DOOR
			and World.get_tile(dx, c.y - 1) == IDs.T.LIGHT_DOOR)
	lv.set_on(true)
	await _settle()
	ok("луч в нижнюю клетку открыл всю створку", World.get_tile(dx, c.y) == IDs.T.LIGHT_DOOR_OPEN
			and World.get_tile(dx, c.y - 1) == IDs.T.LIGHT_DOOR_OPEN,
			"%d / %d" % [World.get_tile(dx, c.y), World.get_tile(dx, c.y - 1)])
	ok("открытая дверь — проход", not World.is_solid_cell(Vector2i(dx, c.y)))
	ok("луч идёт сквозь открытую дверь дальше", _col(Vector2i(dx + 1, c.y)) == Beams.R)
	# Герой в проёме: луч погас — дверь ждёт.
	player.global_position = World.cell_to_world(Vector2i(dx, c.y)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	lv.set_on(false)
	await _settle()
	ok("герой в проёме — дверь не захлопнулась", World.get_tile(dx, c.y) == IDs.T.LIGHT_DOOR_OPEN)
	player.global_position = World.cell_to_world(Vector2i(c.x + 2, c.y)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	ok("герой вышел — закрылась", await wait_until(func() -> bool:
		return World.get_tile(dx, c.y) == IDs.T.LIGHT_DOOR and World.get_tile(dx, c.y - 1) == IDs.T.LIGHT_DOOR, 2.0))
	remove_machine(c)
	remove_machine(c + Vector2i(3, 0))
	World.set_tile(dx, c.y, IDs.T.AIR)
	World.set_tile(dx, c.y - 1, IDs.T.AIR)
	await _settle()


## Герой у рычага жмёт E: одно нажатие — одно переключение, подсказка говорит, что будет.
func _hero_e() -> void:
	var c: Vector2i = _o + Vector2i(20, 24)
	for x in range(c.x - 3, c.x + 4):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var lv: Lever = put_machine("Lever", c, 0) as Lever
	player.global_position = World.cell_to_world(c + Vector2i(1, 0)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(c))
	await wait(0.3)
	ok("подсказка у рычага — «[E] — рычаг»", UI.hud.hint_text.contains("рычаг"), "«%s»" % UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.4)
	release(KEY_E)
	await wait(0.15)
	ok("E героя включил рычаг (держал E — одно переключение)", lv.on)
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)
	ok("ещё E — выключил", not lv.on)
	remove_machine(c)


## Навёл и в том же кадре нажал E (ролик «Страж рассвета»): цель — клетка под курсором
## этого кадра. Рычаг над нейроном, герой под нейроном: раньше E брала клетку прошлого
## кадра — нейрон — и открывала его окно, а рычаг не щёлкал.
func _aim_and_e() -> void:
	var c: Vector2i = _o + Vector2i(30, 20)
	for x in range(c.x - 3, c.x + 4):
		World.set_tile(x, c.y + 3, IDs.T.STONE)
	put_machine("Neuron", c + Vector2i(0, 1), 2)
	var lv: Lever = put_machine("Lever", c, 0) as Lever
	player.global_position = World.cell_to_world(c + Vector2i(0, 2)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	aim(World.cell_to_world(c + Vector2i(0, 1)))
	await wait(0.3)
	aim(World.cell_to_world(c))
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	await wait(0.15)
	var window: bool = UI.neuron != null and UI.neuron.visible
	ok("навёл на рычаг над нейроном и сразу E — щёлкнул рычаг, окно нейрона не открылось",
			lv.on and not window, "рычаг %s, окно нейрона %s" % [lv.on, window])
	if window:
		UI.neuron.close()
	remove_machine(c)
	remove_machine(c + Vector2i(0, 1))


func _save_load() -> void:
	var c: Vector2i = _o + Vector2i(0, 32)
	var lv: Lever = put_machine("Lever", c, 0) as Lever
	lv.set_on(true)
	var g: ColorGlass = put_machine("ColorGlass", c + Vector2i(2, 0), 0) as ColorGlass
	g.set_filter(Beams.C)
	var sh: Shutter = put_machine("Shutter", c + Vector2i(4, 0), 1) as Shutter
	sh.set_mode(Shutter.MODE_YES)
	var e: Ember = put_machine("Ember", c + Vector2i(6, 0), 2) as Ember
	e.set_color(Beams.B)
	e.add_coal(5)
	ok("сохранение записано", Save.save_game("logic_test"))
	lv.set_on(false)
	g.set_filter(Beams.R)
	sh.set_mode(Shutter.MODE_NOT)
	e.set_color(Beams.R)
	ok("загрузка", Save.load_game("logic_test"))
	await _settle()
	var lv2 = World.machines.get(c)
	var g2 = World.machines.get(c + Vector2i(2, 0))
	var sh2 = World.machines.get(c + Vector2i(4, 0))
	var e2 = World.machines.get(c + Vector2i(6, 0))
	ok("после загрузки: рычаг вкл, стекло голубое, заслонка «ДА» по вертикали, огонёк синий с углём (под крышей жжёт)",
			lv2 is Lever and lv2.on and g2 is ColorGlass and g2.filter == Beams.C
			and sh2 is Shutter and sh2.mode == Shutter.MODE_YES and sh2.dir == 1
			and e2 is Ember and e2.color == Beams.B and e2.coal + (1 if e2.burn_left > 0.0 else 0) == 5 and e2.dir == 2,
			"рычаг %s, стекло %s, заслонка %s/%s, огонёк %s/%s/%s" % [
				lv2.on if lv2 is Lever else "нет", g2.filter if g2 is ColorGlass else "нет",
				sh2.mode if sh2 is Shutter else "нет", sh2.dir if sh2 is Shutter else -1,
				e2.color if e2 is Ember else "нет", e2.coal if e2 is Ember else -1, e2.dir if e2 is Ember else -1])
	Save.remove("logic_test")


# ------------------------------------------------------------------ ПОМОЩНИКИ


## Дать миру перестроить луч и двери (кадр-два) и машинам отработать.
func _settle() -> void:
	World.beams.mark_dirty()
	await wait(0.12)


func _col(c: Vector2i) -> int:
	return World.beams.color_at(c)


func _faint_at(c: Vector2i) -> bool:
	for s in World.beams.segments:
		if not bool(s.get("faint", false)):
			continue
		var step: Vector2i = Beams.DIR[int(s["dir"]) & 7]
		var p: Vector2i = s["from"]
		for i in int(s["air"]):
			p += step
			if p == c:
				return true
	return false
