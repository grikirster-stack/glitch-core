extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_clockwork: заводной котик по сети (ADR-008, docs/clockwork.md).
##
## Хост строит в небе дорожку: каменный пол, пульт, стена в четырёх клетках от него. Клиент
## стоит у пульта, набирает ленту в окне (команды InvOp.NEURON) и жмёт «пуск»: исполняет хост,
## клиент по net_state видит ленту, котика, выполняемую клетку и «готово». Вторая лента ведёт
## котика в стену: отказ с причиной и клеткой ленты виден клиенту. «На место» — котик у пульта
## у обоих.
##
## Этап 4: хост ставит огонёк и рычаг слева от пульта и плитку в двух шагах справа. Клиент
## включает рычаг (E): луч в пульт — «пуск» у хоста. Клиент свой луч тоже считает, но котика
## не пускает — видит ход и нажатую заводным котиком плитку по net_state.
##
## Этап 3а: второй пульт с сундуком яблок перед котиком и ступенькой за сундуком. Клиент
## набирает «возьми, шаг, вверх» и жмёт «пуск»: берёт и идёт котик у хоста, клиент видит груз
## в его лапах и котика на ступеньке.
##
## Этап 3б: третий пульт, в сундуке перед котиком сверху яблоки, под ними уголь. Клиент в окне
## жмёт «берёт» и показывает котику уголь из своего рюкзака (InvOp.NEURON: ячейка рюкзака):
## образец записывает хост, клиент видит его на кнопке и табличкой у ленты; «возьми» берёт уголь.
##
## Этап 2: четвёртый пульт, перед котиком — пол и стена в шестой клетке. Клиент в окне ставит
## блок «повтори» (он встаёт у хоста двумя клетками), кладёт в него «шаг» и тапом по клетке
## прибавляет круг: «повтори 3, шаг, конец». «Пуск» — клиент видит на клетке, сколько кругов
## осталось. Потом «пока, шаг, конец»: «иначе» вне «если» хост не ставит и отвечает словами;
## котик доходит до стены без отказа. Ответ хоста — русский ключ: клиент, который играет
## по-английски, видит его в окне по-английски (ADR-013, этап Л1б).
##
## Этап 5, перфокарты: клиент записывает ленту на карту и отправляет её «в мир» — у хоста она с
## ником клиента; карта хоста доезжает до клиента, он ставит её в пульт кнопкой «на ленту».
##
## Этап 3, дела: пятый пульт — на нижнем этаже правее, вплотную к нему сундук с камнем. Клиент
## набирает в окне «покрась, поставь» и жмёт «пуск»: красит и ставит котик у хоста, клиент видит
## краску под котиком (она едет в хвосте net_state) и блок, вставший перед ним. Второй пуск —
## отказ «клетка занята»; лента «копай» возвращает блок в сундук у пульта; «на место» стирает
## краску у обоих.
##
## Этап 5, задачки: счёт включён у обоих. Задачку решает тот, кто нажал «пуск»: первая лента
## клиента решает его «Первую программу» — маска едет ему личным событием (Ev.TASKS), строку
## говорит его устройство; у хоста счёт не меняется. Отказ у стены ничего не решает. Пуск лучом —
## задачка хозяина мира. «Три круга» клиент решает лентой «повтори 3», «Перфокарту» — записью
## карты у себя, без хоста.

const STEP: int = ClockworkConsole.Cmd.STEP
const REPEAT: int = ClockworkConsole.Cmd.REPEAT
const WHILE: int = ClockworkConsole.Cmd.WHILE
const ELSE: int = ClockworkConsole.Cmd.ELSE
const PAINT: int = ClockworkConsole.Cmd.PAINT
const PLACE: int = ClockworkConsole.Cmd.PLACE
const DIG: int = ClockworkConsole.Cmd.DIG
## Барьеры клиента после «built» — по порядку: клиент без пульта проходит их все.
const STAGES: Array = ["taped", "ran", "refused", "homed", "wired", "beamed", "hands", "carried", "sample", "wanted",
		"sampled", "loops", "looped", "repeated", "whiled", "cards", "carded", "loaded", "deeds", "placed", "busy", "dug",
		"wiped", "done"]
## Барьеры этапа «дела» и конец: их проходит клиент, до которого не доехал пятый пульт.
const DEED_STAGES: Array = ["placed", "busy", "dug", "wiped", "done"]

var _o: Vector2i = Vector2i.ZERO


func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	_clear_tasks()
	ClockworkTasks.in_scenario = true
	_o = Vector2i(clampi(World.world_to_cell(World.spawn_point).x + 40, 30, World.W - 40), 8)
	for y in range(_o.y - 4, _o.y + 3):
		for x in range(_o.x - 2, _o.x + 16):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_o.x - 2, _o.x + 16):
		World.set_tile(x, _o.y + 1, IDs.T.STONE)
	var cc: Vector2i = _o + Vector2i(2, 0)
	MachineBase.place_machine("Clockwork", cc)
	World.set_tile(cc.x + 4, cc.y, IDs.T.STONE)
	await wait(0.5)
	ok("клиент у пульта", await teleport_proxy(p0, World.cell_to_world(cc + Vector2i(-1, 0)) + Vector2(0.0, -3.0)))
	share_put("clockwork", [cc.x, cc.y])
	await barrier("built")
	var m: ClockworkConsole = World.machines.get(cc) as ClockworkConsole
	ok("хост: лента клиента пришла командами окна — шаг, шаг, кругом, шаг", await wait_until(func() -> bool:
		return m != null and m.tape_text() == "шаг, шаг, кругом, шаг", 6.0), m.tape_text() if m != null else "-")
	await barrier("taped")
	ok("хост: «пуск» клиента — лента выполнена: котик в двух клетках от пульта, смотрит влево", await wait_until(func() -> bool:
		return m != null and m.state == ClockworkConsole.St.DONE and m.where() == Vector2i(2, 0) and m.facing() == -1, 8.0),
			"состояние %d, котик %s" % [m.state if m != null else -1, m.where() if m != null else Vector2i.ZERO])
	ok("хост: пускал клиент — задачка его: хозяину мира «Первая программа» не засчитана", ClockworkTasks.count() == 0
			and not note_has("Задачка котика"), "решено %d" % ClockworkTasks.count())
	await barrier("ran")
	ok("хост: вторая лента клиента — котик упёрся в стену на третьем шаге", await wait_until(func() -> bool:
		return (m != null and m.state == ClockworkConsole.St.FAIL and m.why == ClockworkConsole.Why.WALL and m.cur == 2
				and m.where() == Vector2i(3, 0)), 10.0),
			"состояние %d, причина %d, клетка ленты %d, котик %s" % [m.state if m != null else -1,
			m.why if m != null else -1, m.cur if m != null else -1, m.where() if m != null else Vector2i.ZERO])
	await barrier("refused")
	ok("хост: «на место» клиента — котик у пульта", await wait_until(func() -> bool:
		return m != null and m.at_home and m.state == ClockworkConsole.St.IDLE and m.where() == Vector2i(1, 0), 6.0))
	await barrier("homed")
	# Этап 4: луч в пульт — «пуск»; котик приезжает на плитку.
	var ember_c: Vector2i = cc + Vector2i(-4, 0)
	var lever_c: Vector2i = cc + Vector2i(-2, 0)
	var plate_c: Vector2i = cc + Vector2i(3, 0)
	MachineBase.place_machine("Ember", ember_c)
	(World.machines[ember_c] as Ember).add_coal(4)
	MachineBase.place_machine("Lever", lever_c)
	MachineBase.place_machine("Plate", plate_c)
	if m != null:
		m.set_tape([STEP, STEP])
	var pl: PressurePlate = World.machines.get(plate_c) as PressurePlate
	share_put("clockwork_beam", [lever_c.x, lever_c.y, plate_c.x, plate_c.y])
	await wait(0.5)
	await barrier("wired")
	ok("хост: рычаг клиента зажёг луч — пульт сам дал «пуск»", await wait_until(func() -> bool:
		return m != null and m.beam_runs == 1, 8.0), "пусков по лучу %d" % (m.beam_runs if m != null else -1))
	ok("хост: котик приехал на плитку и нажал её", await wait_until(func() -> bool:
		return (m != null and m.state == ClockworkConsole.St.DONE and m.where() == Vector2i(3, 0)
				and pl != null and pl.on), 6.0),
			"состояние %d, котик %s, плитка %s" % [m.state if m != null else -1,
			m.where() if m != null else Vector2i.ZERO, pl != null and pl.on])
	ok("хост: пуск лучом — задачка хозяина мира: «По сигналу» решена у хоста, котик говорит об этом ему",
			ClockworkTasks.has("beam") and ClockworkTasks.count() == 1
			and note_has("Задачка котика решена: «По сигналу». Решено 1 из 13."), "решено %d" % ClockworkTasks.count())
	await barrier("beamed")
	# Этап 3а: второй пульт, перед котиком сундук с яблоками, за сундуком — ступенька.
	var hc: Vector2i = cc + Vector2i(7, 0)
	MachineBase.place_machine("Clockwork", hc)
	MachineBase.place_machine("Chest", hc + Vector2i(2, 0))
	World.set_tile(hc.x + 3, hc.y, IDs.T.STONE)
	var hm: ClockworkConsole = World.machines.get(hc) as ClockworkConsole
	var box: Chest = World.machines.get(hc + Vector2i(2, 0)) as Chest
	if box != null:
		Workplace.stow(box, IDs.I.APPLE, 3)
	share_put("clockwork_hands", [hc.x, hc.y])
	await wait(0.5)
	await barrier("hands")
	ok("хост: лента клиента «возьми, шаг, вверх» выполнена — яблоки в лапах, котик на ступеньке", await wait_until(func() -> bool:
		return (hm != null and hm.state == ClockworkConsole.St.DONE and hm.hold_id == IDs.I.APPLE and hm.hold_n == 3
				and hm.where() == Vector2i(3, -1)), 10.0),
			"состояние %d, причина %d, в лапах %d, котик %s" % [hm.state if hm != null else -1, hm.why if hm != null else -1,
			hm.hold_n if hm != null else -1, hm.where() if hm != null else Vector2i.ZERO])
	await barrier("carried")
	# Этап 3б: образец груза. Третий пульт этажом ниже; в сундуке перед котиком сверху яблоки,
	# под ними уголь. Клиент стоит у пульта и показывает котику уголь из своего рюкзака.
	var sc: Vector2i = _o + Vector2i(2, 4)
	for x in range(_o.x - 2, _o.x + 10):
		for y in range(_o.y + 2, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _o.y + 5, IDs.T.STONE)
	MachineBase.place_machine("Clockwork", sc)
	MachineBase.place_machine("Chest", sc + Vector2i(2, 0))
	var sm: ClockworkConsole = World.machines.get(sc) as ClockworkConsole
	var sbox: Chest = World.machines.get(sc + Vector2i(2, 0)) as Chest
	if sbox != null:
		Workplace.stow(sbox, IDs.I.APPLE, 2)
		Workplace.stow(sbox, IDs.I.COAL, 5)
	ok("клиент у третьего пульта", await teleport_proxy(p0, World.cell_to_world(sc + Vector2i(-1, 0)) + Vector2(0.0, -3.0)))
	var coal0: int = p0.inv.count_of(IDs.I.COAL)
	share_put("clockwork_sample", [sc.x, sc.y])
	await wait(0.5)
	await barrier("sample")
	ok("хост: клиент показал котику уголь из своего рюкзака — образец записан, уголь остался у клиента", await wait_until(func() -> bool:
		return sm != null and sm.want_id == IDs.I.COAL, 6.0) and p0.inv.count_of(IDs.I.COAL) == coal0 and coal0 > 0,
			"образец %d, угля у клиента %d → %d" % [sm.want_id if sm != null else -1, coal0, p0.inv.count_of(IDs.I.COAL)])
	await barrier("wanted")
	ok("хост: «возьми» клиента — в лапах уголь, хотя первыми в сундуке лежат яблоки", await wait_until(func() -> bool:
		return (sm != null and sm.state == ClockworkConsole.St.DONE and sm.hold_id == IDs.I.COAL
				and sm.hold_n == Balance.CLOCKWORK_CARRY), 8.0) and sbox != null and Stall.chest_count(sbox, IDs.I.APPLE) == 2,
			"состояние %d, причина %d, в лапах %d × %d" % [sm.state if sm != null else -1, sm.why if sm != null else -1,
			sm.hold_id if sm != null else -1, sm.hold_n if sm != null else -1])
	await barrier("sampled")
	# Этап 2: блоки. Четвёртый пульт — на нижнем этаже правее; перед котиком пол и стена в
	# шестой клетке от пульта.
	var lc: Vector2i = _o + Vector2i(8, 4)
	for x in range(_o.x + 10, _o.x + 17):
		for y in range(_o.y + 2, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _o.y + 5, IDs.T.STONE)
	MachineBase.place_machine("Clockwork", lc)
	World.set_tile(lc.x + 6, lc.y, IDs.T.STONE)
	var lm: ClockworkConsole = World.machines.get(lc) as ClockworkConsole
	ok("клиент у четвёртого пульта", await teleport_proxy(p0, World.cell_to_world(lc + Vector2i(-1, 0)) + Vector2(0.0, -3.0)))
	share_put("clockwork_loops", [lc.x, lc.y])
	await wait(0.5)
	await barrier("loops")
	ok("хост: клиент поставил в окне блок и прибавил круг — на ленте «повтори 3, шаг, конец»", await wait_until(func() -> bool:
		return lm != null and lm.tape_text() == "повтори 3, шаг, конец", 8.0), lm.tape_text() if lm != null else "-")
	await barrier("looped")
	ok("хост: «пуск» клиента — блок пройден: три шага, «готово»", await wait_until(func() -> bool:
		return lm != null and lm.state == ClockworkConsole.St.DONE and lm.where() == Vector2i(4, 0) and lm.steps == 3, 8.0),
			"состояние %d, причина %d, котик %s" % [lm.state if lm != null else -1, lm.why if lm != null else -1,
			lm.where() if lm != null else Vector2i.ZERO])
	await barrier("repeated")
	ok("хост: лента клиента «пока, шаг, конец» — котик дошёл до стены и встал без отказа", await wait_until(func() -> bool:
		return (lm != null and lm.tape_text() == "пока, шаг, конец" and lm.state == ClockworkConsole.St.DONE
				and lm.where() == Vector2i(5, 0)), 10.0),
			"лента «%s», состояние %d, причина %d, котик %s" % [lm.tape_text() if lm != null else "-",
			lm.state if lm != null else -1, lm.why if lm != null else -1, lm.where() if lm != null else Vector2i.ZERO])
	await barrier("whiled")
	# Этап 5: перфокарты этого мира.
	Game.set_world_cards([])
	await barrier("cards")
	ok("хост: карта клиента «в мир» пришла — лента «пока, шаг, конец», автор — ник клиента", await wait_until(func() -> bool:
		return (Game.world_cards.size() == 1 and ClockworkCards.text(Game.world_cards[0]) == "пока, шаг, конец"
				and String(Game.world_cards[0]["by"]) == String(p0.nick)), 8.0), str(Game.world_cards))
	Game.add_world_card({"tape": "повтори 2 кругом конец", "by": "Хозяин", "name": "Имя не от хозяина мира"})
	await barrier("carded")
	ok("хост: клиент поставил карту хоста в пульт кнопкой «на ленту»", await wait_until(func() -> bool:
		return lm != null and lm.tape_text() == "повтори 2, кругом, конец", 8.0), lm.tape_text() if lm != null else "-")
	await barrier("loaded")
	# Этап 3, дела: пятый пульт — на нижнем этаже ещё правее, за стеной четвёртого; вплотную к
	# нему, с той стороны, где котика нет, — сундук с тремя камнями. Клиент стоит за сундуком:
	# клетка перед котиком свободна. Ниже этажей не строим: под ними островок звездочёта.
	var dc: Vector2i = _o + Vector2i(20, 4)
	for x in range(_o.x + 17, _o.x + 28):
		for y in range(_o.y + 2, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _o.y + 5, IDs.T.STONE)
	MachineBase.place_machine("Clockwork", dc)
	MachineBase.place_machine("Chest", dc + Vector2i(-1, 0))
	var dm: ClockworkConsole = World.machines.get(dc) as ClockworkConsole
	var dbox: Chest = World.machines.get(dc + Vector2i(-1, 0)) as Chest
	if dbox != null:
		Workplace.stow(dbox, IDs.I.STONE, 3)
	var front: Vector2i = dc + Vector2i(2, 0)
	ok("клиент у пятого пульта", await teleport_proxy(p0, World.cell_to_world(dc + Vector2i(-2, 0)) + Vector2(0.0, -3.0)))
	share_put("clockwork_deeds", [dc.x, dc.y])
	await wait(0.5)
	await barrier("deeds")
	ok("хост: лента клиента «покрась, поставь» выполнена — пол под котиком покрашен, блок из сундука у пульта встал перед котиком",
			await wait_until(func() -> bool:
				return (dm != null and dm.state == ClockworkConsole.St.DONE and dm.paint == [Vector2i(1, 0)]
						and World.get_tile_v(front) == IDs.T.STONE), 10.0)
			and dbox != null and Stall.chest_count(dbox, IDs.I.STONE) == 2,
			"лента «%s», состояние %d, причина %d, краска %s, тайл %d, камня в сундуке %d" % [dm.tape_text() if dm != null else "-",
			dm.state if dm != null else -1, dm.why if dm != null else -1, str(dm.paint) if dm != null else "-",
			World.get_tile_v(front), Stall.chest_count(dbox, IDs.I.STONE) if dbox != null else -1])
	await barrier("placed")
	ok("хост: второй пуск клиента — клетка занята: котик встал на «поставь», второй камень из сундука не взят",
			await wait_until(func() -> bool:
				return (dm != null and dm.state == ClockworkConsole.St.FAIL and dm.why == ClockworkConsole.Why.BUSY
						and dm.cur == 1), 8.0)
			and dbox != null and Stall.chest_count(dbox, IDs.I.STONE) == 2 and dm.paint.size() == 1,
			"состояние %d, причина %d, клетка ленты %d, камня в сундуке %d" % [dm.state if dm != null else -1,
			dm.why if dm != null else -1, dm.cur if dm != null else -1, Stall.chest_count(dbox, IDs.I.STONE) if dbox != null else -1])
	await barrier("busy")
	ok("хост: лента клиента «копай» — блок перед котиком выкопан и вернулся в сундук у пульта", await wait_until(func() -> bool:
		return (dm != null and dm.state == ClockworkConsole.St.DONE and World.get_tile_v(front) == IDs.T.AIR
				and dbox != null and Stall.chest_count(dbox, IDs.I.STONE) == 3), 8.0),
			"лента «%s», состояние %d, причина %d, тайл %d, камня в сундуке %d" % [dm.tape_text() if dm != null else "-",
			dm.state if dm != null else -1, dm.why if dm != null else -1, World.get_tile_v(front),
			Stall.chest_count(dbox, IDs.I.STONE) if dbox != null else -1])
	await barrier("dug")
	ok("хост: «на место» клиента — котик у пульта, краска стёрта", await wait_until(func() -> bool:
		return dm != null and dm.at_home and dm.paint.is_empty(), 6.0), str(dm.paint) if dm != null else "-")
	await barrier("wiped")
	await barrier("done")
	share_clear(["clockwork", "clockwork_beam", "clockwork_hands", "clockwork_sample", "clockwork_loops", "clockwork_deeds"])
	_clear_tasks()
	ClockworkTasks.in_scenario = false
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	_clear_tasks()
	ClockworkTasks.in_scenario = true
	await barrier("built")
	var s = share_get("clockwork")
	if not (s is Array) or (s as Array).size() < 2:
		ok("c0: хост передал клетку пульта", false, str(s))
		for name in STAGES:
			await barrier(name)
		finish()
		return
	var cc: Vector2i = Vector2i(int(s[0]), int(s[1]))
	ok("c0: пульт пришёл", await wait_until(func() -> bool: return World.machines.get(cc) is ClockworkConsole, 5.0))
	var m: ClockworkConsole = World.machines.get(cc) as ClockworkConsole
	if m == null:
		for name in STAGES:
			await barrier(name)
		finish()
		return
	ok("c0: котик у пульта, лента пуста", await wait_until(func() -> bool:
		return m.where() == Vector2i(1, 0) and m.tape_len() == 0 and m.at_home, 4.0), "котик %s" % m.where())
	UI.open_clockwork(m)
	var w: ClockworkPanel = UI.clockwork
	ok("c0: окно пульта открылось", w.visible)
	for name in ["cmd:1", "cmd:1", "cmd:2", "cmd:1"]:
		w.press(name)
	ok("c0: набранная лента вернулась в net_state", await wait_until(func() -> bool:
		return m.tape_text() == "шаг, шаг, кругом, шаг", 5.0), m.tape_text())
	ok("c0: курсор окна — за последней командой", w.caret == 4, str(w.caret))
	await barrier("taped")
	w.press("run")
	ok("c0: хост ответил на «пуск» — окно закрылось", await wait_until(func() -> bool: return not w.visible, 5.0))
	ok("c0: клиент видит, что программа идёт: состояние и клетка ленты", await wait_until(func() -> bool:
		return m.state == ClockworkConsole.St.RUN and m.cur >= 0, 4.0), "состояние %d, клетка %d" % [m.state, m.cur])
	ok("c0: котик дошёл и у клиента: в двух клетках от пульта, смотрит влево, «готово»", await wait_until(func() -> bool:
		return m.state == ClockworkConsole.St.DONE and m.where() == Vector2i(2, 0) and m.facing() == -1, 8.0),
			"состояние %d, котик %s" % [m.state, m.where()])
	ok("c0: пускал клиент — задачка его: хост прислал маску (Ev.TASKS), «Первая программа» записана в профиль клиента",
			await wait_until(func() -> bool: return ClockworkTasks.has("first"), 5.0) and ClockworkTasks.count() == 1
			and _task_events() == [ClockworkTasks.mask_of(["first"])], "решено %d, события %s" % [ClockworkTasks.count(), str(_task_events())])
	ok("c0: о задачке клиенту говорит его устройство: строка со своим счётом и где лежат остальные",
			note_has("Задачка котика решена: «Первая программа». Решено 1 из 13.")
			and note_has("Остальные задачки — в журнале: «Находки», карточка пульта."))
	await barrier("ran")
	m.command(player, ClockworkConsole.ACT_HOME, 0)
	m.command(player, ClockworkConsole.ACT_CLEAR, 0)
	for i in 4:
		m.command(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(i, STEP))
	m.command(player, ClockworkConsole.ACT_RUN, 0)
	ok("c0: отказ у стены виден клиенту: причина, клетка ленты, котик у стены", await wait_until(func() -> bool:
		return (m.state == ClockworkConsole.St.FAIL and m.why == ClockworkConsole.Why.WALL and m.cur == 2
				and m.where() == Vector2i(3, 0)), 10.0),
			"состояние %d, причина %d, клетка ленты %d, котик %s" % [m.state, m.why, m.cur, m.where()])
	ok("c0: облачко и плашка говорят «не могу: стена»", m.refusal_text() == "Не могу: стена"
			and m.logic_hint().contains("не могу — стена"), m.logic_hint())
	# Журнал событий клиента — последние 64: старое событие могло из него уйти, новое — нет.
	ok("c0: отказ у стены задачек не решает: событий о задачках больше не приходило", ClockworkTasks.count() == 1
			and _task_events().size() <= 1, "решено %d, события %s" % [ClockworkTasks.count(), str(_task_events())])
	await barrier("refused")
	m.command(player, ClockworkConsole.ACT_HOME, 0)
	ok("c0: «на место» — котик у пульта и у клиента", await wait_until(func() -> bool:
		return m.at_home and m.state == ClockworkConsole.St.IDLE and m.where() == Vector2i(1, 0), 6.0),
			"котик %s" % m.where())
	# «Пни» (этап 7) — команда второго ряда: окно клиента ставит её своим действием ACT_INSERT_X.
	m.command(player, ClockworkConsole.ACT_CLEAR, 0)
	var kick: Array = ClockworkConsole.insert_op(0, ClockworkConsole.Cmd.KICK)
	m.command(player, int(kick[0]), int(kick[1]))
	ok("c0: «пни» из окна клиента (ACT_INSERT_X) встала на ленту хоста и вернулась клиенту", await wait_until(func() -> bool:
		return m.tape_text() == "пни", 5.0), m.tape_text())
	m.command(player, ClockworkConsole.ACT_CLEAR, 0)
	await wait_until(func() -> bool: return m.tape_len() == 0, 5.0)
	await barrier("homed")
	await barrier("wired")
	var wired = share_get("clockwork_beam")
	if wired is Array and (wired as Array).size() >= 4:
		var lever_c: Vector2i = Vector2i(int(wired[0]), int(wired[1]))
		var plate_c: Vector2i = Vector2i(int(wired[2]), int(wired[3]))
		ok("c0: рычаг и плитка пришли, лента — два шага", await wait_until(func() -> bool:
			return (World.machines.get(lever_c) is Lever and World.machines.get(plate_c) is PressurePlate
					and m.tape_text() == "шаг, шаг"), 5.0), m.tape_text())
		var runs0: int = m.runs
		await _press_e(lever_c)
		ok("c0: луч завёл котика у хоста — клиент видит два шага и «готово»", await wait_until(func() -> bool:
			return m.runs != runs0 and m.state == ClockworkConsole.St.DONE and m.where() == Vector2i(3, 0), 8.0),
				"пусков %d → %d, состояние %d, котик %s" % [runs0, m.runs, m.state, m.where()])
		ok("c0: пускал хост: свой луч клиент видит, а своих пусков по лучу у него нет", m.beam_lit() and m.beam_runs == 0,
				"луч %s, пусков по лучу %d" % [m.beam_lit(), m.beam_runs])
		var pl: PressurePlate = World.machines.get(plate_c) as PressurePlate
		ok("c0: плитка под заводным котиком нажата и у клиента", await wait_until(func() -> bool:
			return pl != null and pl.on, 4.0))
	else:
		ok("c0: хост передал клетки рычага и плитки", false, str(wired))
	ok("c0: пуск лучом — задачка хозяина мира: клиенту о ней ничего не пришло", ClockworkTasks.count() == 1
			and not ClockworkTasks.has("beam") and _task_events().size() <= 1,
			"решено %d, события %s" % [ClockworkTasks.count(), str(_task_events())])
	await barrier("beamed")
	await barrier("hands")
	var hs = share_get("clockwork_hands")
	if hs is Array and (hs as Array).size() >= 2:
		var hc: Vector2i = Vector2i(int(hs[0]), int(hs[1]))
		ok("c0: второй пульт и сундук перед его котиком пришли", await wait_until(func() -> bool:
			return World.machines.get(hc) is ClockworkConsole and World.machines.get(hc + Vector2i(2, 0)) is Chest, 5.0))
		var hm: ClockworkConsole = World.machines.get(hc) as ClockworkConsole
		if hm != null:
			var tape: Array = [ClockworkConsole.Cmd.TAKE, STEP, ClockworkConsole.Cmd.UP]
			for i in tape.size():
				hm.command(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(i, int(tape[i])))
			hm.command(player, ClockworkConsole.ACT_RUN, 0)
			ok("c0: клиент видит ленту из новых команд, груз в лапах и котика на ступеньке", await wait_until(func() -> bool:
				return (hm.tape_text() == "возьми, шаг, вверх" and hm.state == ClockworkConsole.St.DONE
						and hm.hold_id == IDs.I.APPLE and hm.hold_n == 3 and hm.where() == Vector2i(3, -1)), 10.0),
					"лента «%s», состояние %d, причина %d, в лапах %d × %d, котик %s" % [hm.tape_text(), hm.state, hm.why,
					hm.hold_id, hm.hold_n, hm.where()])
			ok("c0: «в лапах» словами — и у клиента", hm.hold_text() == "%s × 3" % DB.item_name(IDs.I.APPLE).to_lower(),
					hm.hold_text())
	else:
		ok("c0: хост передал клетку второго пульта", false, str(hs))
	await barrier("carried")
	await barrier("sample")
	var ss = share_get("clockwork_sample")
	if ss is Array and (ss as Array).size() >= 2:
		var sc: Vector2i = Vector2i(int(ss[0]), int(ss[1]))
		ok("c0: третий пульт и сундук перед его котиком пришли", await wait_until(func() -> bool:
			return World.machines.get(sc) is ClockworkConsole and World.machines.get(sc + Vector2i(2, 0)) is Chest, 5.0))
		var sm: ClockworkConsole = World.machines.get(sc) as ClockworkConsole
		if sm != null:
			var coal_name: String = DB.item_name(IDs.I.COAL).to_lower()
			var coal0: int = player.inv.count_of(IDs.I.COAL)
			var slot: int = -1
			for i in player.inv.slots.size():
				if slot < 0 and not player.inv.slots[i].is_empty() and player.inv.slots[i].id == IDs.I.COAL:
					slot = i
			UI.open_clockwork(sm)
			var w2: ClockworkPanel = UI.clockwork
			w2.press("want")
			ok("c0: «берёт» открывает выбор из своего рюкзака: в нём уголь стартового набора", w2.visible and w2.picking
					and slot >= 0 and w2.buttons().has("pick:%d" % slot) and w2.want_label() == "БЕРЁТ: ЛЮБОЕ",
					"ячейка %d, угля %d" % [slot, coal0])
			w2.press("pick:%d" % slot)
			ok("c0: образец вернулся в net_state: на кнопке «берёт: уголь», хост ответил словами, уголь остался в рюкзаке",
					await wait_until(func() -> bool:
						return sm.want_id == IDs.I.COAL and w2.note == "Котик берёт только: %s." % coal_name, 5.0)
					and w2.want_label() == "БЕРЁТ: %s" % coal_name and not w2.picking and player.inv.count_of(IDs.I.COAL) == coal0,
					"образец %d, «%s», «%s»" % [sm.want_id, w2.want_label(), w2.note])
			await barrier("wanted")
			w2.press("cmd:%d" % ClockworkConsole.Cmd.TAKE)
			w2.press("run")
			ok("c0: клиент видит уголь в лапах котика и табличку образца у ленты", await wait_until(func() -> bool:
				return (sm.state == ClockworkConsole.St.DONE and sm.hold_id == IDs.I.COAL
						and sm.hold_n == Balance.CLOCKWORK_CARRY), 8.0) and sm.want_rect().size.x > 0.0,
					"состояние %d, причина %d, в лапах %d × %d" % [sm.state, sm.why, sm.hold_id, sm.hold_n])
		else:
			await barrier("wanted")
	else:
		ok("c0: хост передал клетку третьего пульта", false, str(ss))
		await barrier("wanted")
	await barrier("sampled")
	await barrier("loops")
	var ls = share_get("clockwork_loops")
	var lm: ClockworkConsole = null
	if ls is Array and (ls as Array).size() >= 2:
		var lc: Vector2i = Vector2i(int(ls[0]), int(ls[1]))
		ok("c0: четвёртый пульт пришёл", await wait_until(func() -> bool: return World.machines.get(lc) is ClockworkConsole, 5.0))
		lm = World.machines.get(lc) as ClockworkConsole
	else:
		ok("c0: хост передал клетку четвёртого пульта", false, str(ls))
	if lm == null:
		for name in ["looped", "repeated", "whiled", "cards", "carded", "loaded", "deeds"] + DEED_STAGES:
			await barrier(name)
		finish()
		return
	UI.open_clockwork(lm)
	var w3: ClockworkPanel = UI.clockwork
	w3.press("cmd:%d" % REPEAT)
	w3.press("cmd:%d" % STEP)
	ok("c0: блок встал на ленту хоста двумя клетками, «шаг» — между ними; курсор — за шагом", await wait_until(func() -> bool:
		return lm.tape_text() == "повтори 2, шаг, конец", 5.0) and w3.caret == 2, "«%s», курсор %d" % [lm.tape_text(), w3.caret])
	w3.press("slot:0")
	w3.press("slot:0")
	ok("c0: тап по клетке «повтори» прибавил круг: число вернулось в net_state", await wait_until(func() -> bool:
		return lm.reps_at(0) == 3, 5.0) and w3.note.contains("Повторов — 3") and w3.caret == 1,
			"кругов %d, «%s», курсор %d" % [lm.reps_at(0), w3.note, w3.caret])
	await barrier("looped")
	w3.press("run")
	ok("c0: пока котик идёт по блоку, клиент видит на клетке «повтори», сколько кругов осталось", await wait_until(func() -> bool:
		return lm.state == ClockworkConsole.St.RUN and lm.cur == 1 and lm.reps_shown(0) < 3, 6.0),
			"состояние %d, клетка %d, кругов %d" % [lm.state, lm.cur, lm.reps_shown(0)])
	ok("c0: три шага и «готово» — и у клиента; на клетке снова число блока", await wait_until(func() -> bool:
		return lm.state == ClockworkConsole.St.DONE and lm.where() == Vector2i(4, 0), 8.0) and lm.reps_shown(0) == 3,
			"состояние %d, котик %s, кругов %d" % [lm.state, lm.where(), lm.reps_shown(0)])
	ok("c0: «повтори 3, шаг» — «Три круга» клиента: в маске хоста и решённая раньше «Первая программа», о ней котик молчит",
			await wait_until(func() -> bool: return ClockworkTasks.has("repeat"), 5.0) and ClockworkTasks.count() == 2
			and not _task_events().is_empty() and int(_task_events().back()) == ClockworkTasks.mask_of(["first", "repeat"])
			and note_has("Задачка котика решена: «Три круга». Решено 2 из 13."),
			"решено %d, события %s" % [ClockworkTasks.count(), str(_task_events())])
	await barrier("repeated")
	UI.open_clockwork(lm)
	w3.press("clear")
	w3.press("cmd:%d" % WHILE)
	w3.press("cmd:%d" % STEP)
	w3.press("cmd:%d" % ELSE)
	ok("c0: «иначе» вне «если» хост не ставит и отвечает словами; лента и курсор — как до него", await wait_until(func() -> bool:
		return w3.note == ClockworkConsole.WHY_FIX[ClockworkConsole.Why.STRAY_ELSE] and lm.tape_text() == "пока, шаг, конец", 6.0)
			and w3.caret == 2, "«%s», «%s», курсор %d" % [lm.tape_text(), w3.note, w3.caret])
	# Язык у каждого свой (ADR-013): хост отвечает окну русским ключом, а переводит его окно
	# клиента. Клиент на минуту играет по-английски и спрашивает то, на что отвечает только хост.
	Tr.set_language("en", false)
	var shown: String = Tr.s(ClockworkConsole.SAY_WANT_ANY)
	w3.press("pick:any")
	var translated: bool = await wait_until(func() -> bool: return w3.note == shown, 6.0)
	Tr.set_language(Tr.SOURCE, false)
	ok("c0: клиент играет по-английски — ответ хоста его окно показывает по-английски: хост шлёт ключ",
			translated and shown != ClockworkConsole.SAY_WANT_ANY and not has_cyrillic(shown), "«%s», ждали «%s»" % [w3.note, shown])
	w3.press("run")
	ok("c0: «пока» по сети: котик дошёл до стены и встал без отказа", await wait_until(func() -> bool:
		return lm.state == ClockworkConsole.St.DONE and lm.where() == Vector2i(5, 0), 10.0) and lm.why == ClockworkConsole.Why.NONE,
			"состояние %d, причина %d, котик %s" % [lm.state, lm.why, lm.where()])
	await barrier("whiled")
	# Этап 5: перфокарты. Лента пульта — «пока, шаг, конец».
	ClockworkCards.save_mine([])
	await barrier("cards")
	UI.open_clockwork(lm)
	w3.press("cards")
	w3.press("cards:save")
	w3.press("cards:share")
	ok("c0: лента записана на карту и ушла «в мир»: вернулась в карты этого мира с ником клиента", await wait_until(func() -> bool:
		return Game.world_cards.size() >= 1 and String(Game.world_cards[0]["by"]) == String(player.nick), 8.0)
			and ClockworkCards.mine().size() == 1 and ClockworkCards.text(Game.world_cards[0]) == "пока, шаг, конец",
			"%s | своих %d" % [str(Game.world_cards), ClockworkCards.mine().size()])
	ok("c0: «Перфокарту» клиент решает сам: карту он записывает у себя, хост тут ни при чём", ClockworkTasks.has("card")
			and ClockworkTasks.count() == 3 and note_has("Задачка котика решена: «Перфокарта». Решено 3 из 13."),
			"решено %d" % ClockworkTasks.count())
	await barrier("carded")
	ok("c0: карта хоста доехала до клиента; название от игрока к другим не идёт", await wait_until(func() -> bool:
		return Game.world_cards.size() == 2, 8.0) and String(Game.world_cards[1]["name"]) == ""
			and String(Game.world_cards[1]["by"]) == "Хозяин", str(Game.world_cards))
	w3.press("cards:world")
	w3.press("card:1")
	w3.press("cards:load")
	ok("c0: «на ленту» — карта хоста встала в пульт: лента вернулась в net_state, список закрылся", await wait_until(func() -> bool:
		return lm.tape_text() == "повтори 2, кругом, конец", 8.0) and not w3.carding, lm.tape_text())
	ClockworkCards.save_mine([])
	await barrier("loaded")
	# Этап 3, дела: пятый пульт с сундуком камня вплотную.
	await barrier("deeds")
	var ds = share_get("clockwork_deeds")
	var dm: ClockworkConsole = null
	if ds is Array and (ds as Array).size() >= 2:
		var dc: Vector2i = Vector2i(int(ds[0]), int(ds[1]))
		ok("c0: пятый пульт и сундук вплотную к нему пришли", await wait_until(func() -> bool:
			return World.machines.get(dc) is ClockworkConsole and World.machines.get(dc + Vector2i(-1, 0)) is Chest, 5.0))
		dm = World.machines.get(dc) as ClockworkConsole
	else:
		ok("c0: хост передал клетку пятого пульта", false, str(ds))
	if dm == null:
		for name in DEED_STAGES:
			await barrier(name)
		finish()
		return
	var front: Vector2i = dm.cell + Vector2i(2, 0)
	ok("c0: клиент сам видит сундук у пульта и пустую клетку перед котиком", dm.supply() == World.machines.get(dm.cell + Vector2i(-1, 0))
			and dm.front_cell() == front and World.get_tile_v(front) == IDs.T.AIR and dm.paint.is_empty(),
			"клетка перед котиком %s, тайл %d" % [dm.front_cell(), World.get_tile_v(front)])
	UI.open_clockwork(dm)
	var w4: ClockworkPanel = UI.clockwork
	w4.press("cmd:%d" % PAINT)
	w4.press("cmd:%d" % PLACE)
	ok("c0: новые команды окна встали на ленту хоста: «покрась, поставь»", await wait_until(func() -> bool:
		return dm.tape_text() == "покрась, поставь", 5.0) and w4.visible and w4.caret == 2,
			"«%s», курсор %d" % [dm.tape_text(), w4.caret])
	w4.press("run")
	ok("c0: красил и ставил котик у хоста — клиент видит краску под котиком и блок, вставший перед ним", await wait_until(func() -> bool:
		return (dm.state == ClockworkConsole.St.DONE and dm.paint == [Vector2i(1, 0)]
				and World.get_tile_v(front) == IDs.T.STONE), 10.0),
			"состояние %d, причина %d, краска %s, тайл %d" % [dm.state, dm.why, str(dm.paint), World.get_tile_v(front)])
	ok("c0: краска — в цвет пульта, клетка покрашена и у клиента", dm.painted(dm.cell + Vector2i(1, 0))
			and not dm.painted(front) and ClockworkConsole.PAINT_COLORS.has(dm.paint_color()), str(dm.paint_color()))
	await barrier("placed")
	dm.command(player, ClockworkConsole.ACT_RUN, 0)
	ok("c0: второй пуск — отказ «клетка занята» виден клиенту: причина, клетка ленты и слова", await wait_until(func() -> bool:
		return dm.state == ClockworkConsole.St.FAIL and dm.why == ClockworkConsole.Why.BUSY and dm.cur == 1, 8.0)
			and dm.refusal_text() == "Не могу: клетка занята" and dm.logic_hint().contains("не могу — клетка занята"),
			"состояние %d, причина %d, клетка ленты %d, «%s»" % [dm.state, dm.why, dm.cur, dm.logic_hint()])
	await barrier("busy")
	dm.command(player, ClockworkConsole.ACT_CLEAR, 0)
	dm.command(player, ClockworkConsole.ACT_INSERT, ClockworkConsole.insert_arg(0, DIG))
	dm.command(player, ClockworkConsole.ACT_RUN, 0)
	ok("c0: лента «копай» — блок перед котиком пропал и у клиента; краску правка ленты не стирает", await wait_until(func() -> bool:
		return (dm.tape_text() == "копай" and dm.state == ClockworkConsole.St.DONE
				and World.get_tile_v(front) == IDs.T.AIR), 8.0) and dm.paint.size() == 1,
			"лента «%s», состояние %d, причина %d, тайл %d, краска %s" % [dm.tape_text(), dm.state, dm.why,
			World.get_tile_v(front), str(dm.paint)])
	await barrier("dug")
	dm.command(player, ClockworkConsole.ACT_HOME, 0)
	ok("c0: «на место» — котик у пульта, краска стёрта и у клиента", await wait_until(func() -> bool:
		return dm.at_home and dm.paint.is_empty(), 6.0), str(dm.paint))
	await barrier("wiped")
	await barrier("done")
	_clear_tasks()
	ClockworkTasks.in_scenario = false
	finish()


## Маски задачек из личных событий хоста (Ev.TASKS), по порядку прихода.
func _task_events() -> Array:
	var out: Array = []
	for e in UI.net_events:
		if int(e["type"]) == NetCodec.Ev.TASKS:
			out.append(int(e.get("tasks", 0)))
	return out


## Стереть решённые задачки из профиля проверок (у хоста и у клиента он свой).
func _clear_tasks() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(ClockworkTasks.SECTION):
		cfg.erase_section(ClockworkTasks.SECTION)
		Profile.store(cfg, path)
	ClockworkTasks.forget()


func _press_e(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	await wait(0.3)
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
