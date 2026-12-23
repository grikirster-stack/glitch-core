extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_logic: логика на лучах по сети (docs/logic.md).
##
## Хост строит в небе: огонёк → рычаг → дверь на луче (две клетки) на каменном полу.
## Клиент стоит у рычага и жмёт E: у хоста рычаг включён (команда идёт прокси), дверь
## открылась целиком; у клиента — тот же рычаг (net_state), тонкий луч за рычагом
## (свой перестроенный луч) и открытая дверь (дельты тайлов). Ещё E — всё обратно.
## Пакет 2: вместо рычага — нажимная плитка; котик клиента встал — дверь открыта и у
## хоста, и у клиента; сошёл — закрылась. Нота пианино «СИ» (dir 6) доходит до клиента.
## Пакет 3: огонёк → кнопка → защёлка → задержка 0,5 с → пианино. Хост жмёт кнопку: у
## клиента защёлка включилась (свой такт и net_state хоста), за ней луч, через задержку
## мяукнуло пианино клиента. E хоста по защёлке — у клиента выключена сразу (счётчик E).
## Тетрадь схем: призрак клиента настраивает постройку у хоста (InvOp.SETUP), а выученный
## нейрон из схемы — ещё и веса с порогом (те же команды, что у окна нейрона); схема
## клиента «В мир» — у хоста в тетради мира и обратно у клиента (Msg.SCHEME_UP / SCHEMES);
## схема со своим текстом в игре «только готовые фразы» ложится в тетрадь словами тетради.
## Пакет 4: окно нейрона у клиента — вес и урок командой InvOp.NEURON, считает хост; веса,
## порог и «горит» — у клиента по net_state.
## Набор 5: огонёк → кнопка → счётчик единиц → счётчик десятков. Девятка хоста доходит до
## клиента (net_state); хост жмёт кнопку — «10» и у клиента (свой такт, перенос — свой луч);
## E хоста обнуляет у клиента сразу, смена основания доходит байтом флагов.

const PLATE_WAIT: float = 12.0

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
	_o = Vector2i(clampi(World.world_to_cell(World.spawn_point).x + 40, 30, World.W - 40), 8)
	for y in range(_o.y - 4, _o.y + 3):
		for x in range(_o.x - 2, _o.x + 16):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_o.x - 2, _o.x + 16):
		World.set_tile(x, _o.y + 1, IDs.T.STONE)
	var door_x: int = _o.x + 10
	World.set_tile(door_x, _o.y, IDs.T.LIGHT_DOOR)
	World.set_tile(door_x, _o.y - 1, IDs.T.LIGHT_DOOR)
	MachineBase.place_machine("Ember", _o)
	(World.machines[_o] as Ember).add_coal(2)
	var lever_c: Vector2i = _o + Vector2i(4, 0)
	MachineBase.place_machine("Lever", lever_c)
	await wait(0.5)
	ok("клиент у рычага", await teleport_proxy(p0, World.cell_to_world(lever_c + Vector2i(2, 0)) + Vector2(0.0, -3.0)))
	share_put("logic", [_o.x, _o.y, lever_c.x, lever_c.y, door_x])
	await barrier("built")
	var lv: Lever = World.machines.get(lever_c) as Lever
	ok("хост: E клиента включил рычаг", await wait_until(func() -> bool: return lv != null and lv.on, 6.0))
	ok("хост: дверь открылась целиком", await wait_until(func() -> bool: return _door_open(door_x, _o.y), 3.0))
	await barrier("open")
	ok("хост: второе E клиента выключил рычаг", await wait_until(func() -> bool: return lv != null and not lv.on, 6.0))
	ok("хост: дверь закрылась", await wait_until(func() -> bool:
		return World.get_tile(door_x, _o.y) == IDs.T.LIGHT_DOOR, 3.0))
	await barrier("closed")
	# Пакет 2: нажимная плитка вместо рычага (на неё ставим котика клиента) и пианино
	# с нотой «СИ» (dir 6 — свой байт net_state: в общем помещается только 0..3).
	var old = World.machines.get(lever_c)
	World.machines.erase(lever_c)
	if old != null and is_instance_valid(old):
		old.queue_free()
	World.beams.note_machines()
	MachineBase.place_machine("Plate", lever_c)
	var piano_c: Vector2i = _o + Vector2i(13, 0)
	MachineBase.place_machine("Piano", piano_c)
	var pn: MeowPiano = World.machines.get(piano_c) as MeowPiano
	pn.dir = 6
	pn._on_turned()
	await wait(0.4)
	await barrier("plate_built")
	var pl: PressurePlate = World.machines.get(lever_c) as PressurePlate
	# Клиент сам подходит к плитке. Хост видит его обычное движение по сети.
	var pressed: bool = await wait_until(func() -> bool:
		return pl != null and pl.on and _door_open(door_x, _o.y), PLATE_WAIT)
	ok("хост: котик клиента на плитке — луч прошёл, дверь открыта", pressed,
			"прокси %s, центр плитки %s, нажата %s" % [p0.global_position, World.cell_to_world(lever_c), pl != null and pl.on])
	await barrier("plate_on")
	ok("хост: плитка отпущена, дверь закрылась", await wait_until(func() -> bool:
		return pl != null and not pl.on and World.get_tile(door_x, _o.y) == IDs.T.LIGHT_DOOR, PLATE_WAIT))
	await barrier("plate_off")
	# Пакет 3: память и время.
	var y2: int = _o.y - 2
	MachineBase.place_machine("Ember", Vector2i(_o.x, y2))
	(World.machines[Vector2i(_o.x, y2)] as Ember).add_coal(2)
	MachineBase.place_machine("Button", Vector2i(_o.x + 2, y2))
	MachineBase.place_machine("Latch", Vector2i(_o.x + 4, y2))
	MachineBase.place_machine("Delay", Vector2i(_o.x + 6, y2))
	var dl: BeamDelay = World.machines.get(Vector2i(_o.x + 6, y2)) as BeamDelay
	dl.dir = 3
	dl._on_turned()
	MachineBase.place_machine("Piano", Vector2i(_o.x + 8, y2))
	await wait(0.6)
	await barrier("time_built")
	var bt: BeamButton = World.machines.get(Vector2i(_o.x + 2, y2)) as BeamButton
	var lt: BeamLatch = World.machines.get(Vector2i(_o.x + 4, y2)) as BeamLatch
	bt.press()
	ok("хост: импульс кнопки — защёлка включилась", await wait_until(func() -> bool: return lt != null and lt.on, 2.0))
	await barrier("latched")
	lt.interact(null)
	ok("хост: E — защёлка выключена", lt != null and not lt.on)
	await barrier("unlatched")
	# Тетрадь схем: призрак клиента настраивает постройку у хоста (InvOp.SETUP), схема
	# клиента «В мир» — в тетради мира хоста и обратно всем (Msg.SCHEME_UP / SCHEMES).
	Game.set_world_schemes([])
	var sc: Vector2i = Vector2i(_o.x + 12, y2)
	MachineBase.place_machine("Delay", sc)
	await wait(0.5)
	await barrier("setup_built")
	var sd: BeamDelay = World.machines.get(sc) as BeamDelay
	ok("хост: призрак клиента настроил задержку (InvOp.SETUP) — 1 с", await wait_until(func() -> bool:
		return sd != null and sd.dir == 4, 5.0), "dir %d" % (sd.dir if sd != null else -1))
	await barrier("setup_done")
	ok("хост: схема клиента «В мир» — в тетради мира, автор — его котик", await wait_until(func() -> bool:
		return Game.world_schemes.size() == 1 and String(Game.world_schemes[0]["by"]) == String(p0.nick), 5.0),
			"%d" % Game.world_schemes.size())
	await barrier("shared")
	Game.set_world_schemes([])
	# Слова схемы — свой текст игрока. Игра харнесса идёт в режиме «только готовые фразы»:
	# что бы ни прислал клиент, в тетрадь мира ложатся слова самой тетради, чужой подписи
	# клетки нет. (Режим «фразы и свой текст» — фильтр чата — проверяет сценарий scheme_build.)
	ok("хост, игра без своего текста: схема клиента со словами — в тетради мира словами самой тетради, чужой подписи клетки нет",
			NetChat.server_mode() == ChatRules.Mode.PHRASES and not NetChat.free_text() and await wait_until(func() -> bool:
				return Game.world_schemes.size() == 1 and _tamed(Game.world_schemes[0]), 10.0),
			_words(Game.world_schemes[0]) if Game.world_schemes.size() == 1 else "%d" % Game.world_schemes.size())
	await barrier("rude_shared")
	Game.set_world_schemes([])
	# Пакет 4: нейрон. Окно клиента шлёт команды (InvOp.NEURON) — вес и урок считает хост,
	# веса и порог едут клиенту в net_state.
	var nc: Vector2i = Vector2i(_o.x + 14, _o.y - 4)   # в стороне от проводов пакета 3
	MachineBase.place_machine("Neuron", nc)
	await wait(0.5)
	await barrier("neuron_built")
	var nr: Neuron = World.machines.get(nc) as Neuron
	ok("хост: окно клиента — вес слева 3 и урок «надо гореть» (InvOp.NEURON)", await wait_until(func() -> bool:
		return nr != null and nr.weights[2] == 3 and nr.lessons == 1 and nr.threshold == 0 and nr.firing, 6.0),
			"веса %s, порог %d, уроков %d" % [str(Array(nr.weights)) if nr != null else "-",
					nr.threshold if nr != null else -99, nr.lessons if nr != null else -1])
	await barrier("neuron_done")
	# Схема с выученным нейроном (код из каталога): призрак клиента поворачивает нейрон и
	# кладёт в него веса и порог теми же командами, что окно.
	ok("хост: призрак клиента настроил нейрон — носик вниз, веса и порог из схемы", await wait_until(func() -> bool:
		return nr != null and nr.dir == 1 and Array(nr.weights) == [2, -3, 1, 4] and nr.threshold == 3, 6.0),
			"носик %d, веса %s, порог %d" % [nr.dir if nr != null else -1,
					str(Array(nr.weights)) if nr != null else "-", nr.threshold if nr != null else -99])
	await barrier("neuron_ghost")
	# Экран: команды окна клиента решает хост. Чат сейчас — готовые фразы: буквы нельзя, точки можно.
	for i in 3:
		MachineBase.place_machine("Screen", nc + Vector2i(2 + i, 0))
	await barrier("screen_built")
	var board: LightScreen = World.machines.get(nc + Vector2i(2, 0)) as LightScreen
	ok("хост: клиент зажёг на экране три точки зелёным, а буква не встала", await wait_until(func() -> bool:
		return board != null and board.color == Beams.G and _screen_dots(board) == [0, 9, 18], 6.0),
			str(_screen_dots(board)) if board != null else "-")
	await barrier("screen_done")
	# Набор 5: счёт. Единицы стоят на девяти — следующий импульс даёт перенос в десятки.
	var y3: int = _o.y - 4
	MachineBase.place_machine("Ember", Vector2i(_o.x, y3))
	(World.machines[Vector2i(_o.x, y3)] as Ember).add_coal(2)
	MachineBase.place_machine("Button", Vector2i(_o.x + 2, y3))
	MachineBase.place_machine("Counter", Vector2i(_o.x + 4, y3))
	MachineBase.place_machine("Counter", Vector2i(_o.x + 6, y3))
	var ones: BeamCounter = World.machines.get(Vector2i(_o.x + 4, y3)) as BeamCounter
	var tens: BeamCounter = World.machines.get(Vector2i(_o.x + 6, y3)) as BeamCounter
	ones.set_value(9)
	await wait(0.6)
	await barrier("count_built")
	await barrier("count_seen")
	(World.machines.get(Vector2i(_o.x + 2, y3)) as BeamButton).press()
	ok("хост: импульс кнопки — «09» плюс один стало «10»", await wait_until(func() -> bool:
		return ones.value == 0 and tens.value == 1, 2.0), "%d%d" % [tens.value, ones.value])
	await barrier("counted")
	tens.interact(null)
	ok("хост: E — десятки обнулены", tens.value == 0)
	await barrier("count_reset")
	ones.turn()
	ok("хост: ПКМ — счётчик единиц стал двоичным", ones.base() == 2, str(ones.base()))
	await barrier("count_base")
	await barrier("done")
	share_clear(["logic"])
	finish()


func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("built")
	var s = share_get("logic")
	if not (s is Array):
		ok("c0: план площадки пришёл", false)
		await barrier("open")
		await barrier("closed")
		await barrier("done")
		finish()
		return
	var lever_c: Vector2i = Vector2i(int(s[2]), int(s[3]))
	var door_x: int = int(s[4])
	var y: int = int(s[1])
	var ember_c: Vector2i = Vector2i(int(s[0]), y)
	ok("c0: рычаг и огонёк пришли (net)", await wait_until(func() -> bool: return _built(lever_c, ember_c), 5.0))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	await _press_e(lever_c)
	var lv: Lever = World.machines.get(lever_c) as Lever
	ok("c0: рычаг включён и у клиента", await wait_until(func() -> bool: return lv != null and lv.on, 4.0))
	ok("c0: тонкий луч за рычагом (свой луч клиента)", await wait_until(func() -> bool:
		return World.beams.color_at(lever_c + Vector2i(2, 0)) == Beams.R, 3.0),
			"цвет %d" % World.beams.color_at(lever_c + Vector2i(2, 0)))
	ok("c0: дверь открыта и у клиента", await wait_until(func() -> bool: return _door_open(door_x, y), 4.0))
	await barrier("open")
	await _press_e(lever_c)
	ok("c0: рычаг выключен", await wait_until(func() -> bool: return lv != null and not lv.on, 4.0))
	ok("c0: дверь закрылась и у клиента", await wait_until(func() -> bool:
		return World.get_tile(door_x, y) == IDs.T.LIGHT_DOOR, 4.0))
	await barrier("closed")
	clear_input()
	await barrier("plate_built")
	ok("c0: плитка и пианино с нотой «СИ» пришли (net_state)", await wait_until(func() -> bool:
		var pn = World.machines.get(Vector2i(int(s[0]) + 13, y))
		return World.machines.get(lever_c) is PressurePlate and pn is MeowPiano and int(pn.dir) == 6, 5.0))
	var pl: PressurePlate = World.machines.get(lever_c) as PressurePlate
	await _walk_to(lever_c)
	ok("c0: стою на плитке — она нажата, дверь открыта", await wait_until(func() -> bool:
		return pl != null and pl.on and _door_open(door_x, y), PLATE_WAIT))
	await barrier("plate_on")
	await _walk_to(lever_c + Vector2i(2, 0))
	ok("c0: сошёл — плитка отпущена, дверь закрыта", await wait_until(func() -> bool:
		return pl != null and not pl.on and World.get_tile(door_x, y) == IDs.T.LIGHT_DOOR, PLATE_WAIT))
	await barrier("plate_off")
	await barrier("time_built")
	var y2: int = y - 2
	var x0: int = int(s[0])
	ok("c0: защёлка, задержка «0,5 с» и пианино пришли", await wait_until(func() -> bool:
		var d = World.machines.get(Vector2i(x0 + 6, y2))
		return (World.machines.get(Vector2i(x0 + 4, y2)) is BeamLatch and d is BeamDelay and int(d.dir) == 3
				and World.machines.get(Vector2i(x0 + 8, y2)) is MeowPiano), 5.0))
	var lt: BeamLatch = World.machines.get(Vector2i(x0 + 4, y2)) as BeamLatch
	var pn: MeowPiano = World.machines.get(Vector2i(x0 + 8, y2)) as MeowPiano
	var plays0: int = pn.plays if pn != null else 0
	ok("c0: хост нажал кнопку — защёлка включилась и у клиента, за ней луч", await wait_until(func() -> bool:
		return lt != null and lt.on and World.beams.color_at(Vector2i(x0 + 5, y2)) == Beams.R, 4.0))
	ok("c0: через задержку мяукнуло пианино клиента (свой такт)", await wait_until(func() -> bool:
		return pn != null and pn.plays > plays0, 4.0), "%d" % ((pn.plays - plays0) if pn != null else -1))
	await barrier("latched")
	ok("c0: E хоста по защёлке — у клиента выключена сразу", await wait_until(func() -> bool:
		return lt != null and not lt.on, 1.2))
	await barrier("unlatched")
	await barrier("setup_built")
	var sc: Vector2i = Vector2i(x0 + 12, y2)
	ok("c0: задержка для призрака пришла", await wait_until(func() -> bool: return World.machines.get(sc) is BeamDelay, 5.0))
	GhostPlan.setup_cell(sc, 4, -1)
	ok("c0: и у клиента задержка 1 с (net_state)", await wait_until(func() -> bool:
		var d = World.machines.get(sc)
		return d is BeamDelay and int(d.dir) == 4, 5.0))
	await barrier("setup_done")
	Game.share_scheme(SchemeBook.PAGES[0], String(player.nick))
	await barrier("shared")
	ok("c0: тетрадь мира пришла обратно — схема клиента в ней", await wait_until(func() -> bool:
		return Game.world_schemes.size() == 1 and String(Game.world_schemes[0]["by"]) == String(player.nick), 5.0),
			"%d" % Game.world_schemes.size())
	# Вторая схема — не раньше чем через три секунды (NetWorld.SCHEME_UP_EVERY), и со словами,
	# которые фильтр чата не пропустил бы: клиент шлёт её как есть, мимо своей тетради.
	await wait(NetWorld.SCHEME_UP_EVERY + 0.4)
	Net.send(NetCodec.Msg.SCHEME_UP, var_to_bytes(_rude_scheme()))
	await barrier("rude_shared")
	ok("c0: и клиенту она пришла словами тетради", await wait_until(func() -> bool:
		return Game.world_schemes.size() == 1 and _tamed(Game.world_schemes[0]), 5.0),
			_words(Game.world_schemes[0]) if Game.world_schemes.size() == 1 else "%d" % Game.world_schemes.size())
	await barrier("neuron_built")
	var nc: Vector2i = Vector2i(x0 + 14, y - 4)
	ok("c0: нейрон пришёл", await wait_until(func() -> bool: return World.machines.get(nc) is Neuron, 5.0))
	var nr: Neuron = World.machines.get(nc) as Neuron
	if nr != null:
		var said: Array = []
		nr.command(player, Neuron.ACT_WEIGHT, Neuron.weight_arg(2, 3))
		nr.command(player, Neuron.ACT_TEACH, 1, func(t: String) -> void: said.append(t))
		ok("c0: хост ответил на урок", await wait_until(func() -> bool: return not said.is_empty(), 5.0), str(said))
		ok("c0: вес, порог и урок вернулись в net_state — нейрон горит и у клиента", await wait_until(func() -> bool:
			return nr.weights[2] == 3 and nr.threshold == 0 and nr.lessons == 1 and nr.firing, 5.0),
				"веса %s, порог %d" % [str(Array(nr.weights)), nr.threshold])
	await barrier("neuron_done")
	if nr != null:
		GhostPlan.setup_cell(nc, 1, Neuron.pack(PackedInt32Array([2, -3, 1, 4]), 3))
		ok("c0: выученный нейрон из схемы вернулся в net_state", await wait_until(func() -> bool:
			return nr.dir == 1 and Array(nr.weights) == [2, -3, 1, 4] and nr.threshold == 3, 6.0),
				"носик %d, веса %s, порог %d" % [nr.dir, str(Array(nr.weights)), nr.threshold])
	await barrier("neuron_ghost")
	await barrier("screen_built")
	ok("c0: экраны пришли", await wait_until(func() -> bool:
		return World.machines.get(nc + Vector2i(4, 0)) is LightScreen, 5.0))
	var board: LightScreen = World.machines.get(nc + Vector2i(2, 0)) as LightScreen
	if board != null:
		var refused: Array = []
		board.command(player, LightScreen.ACT_COLOR, Beams.G)
		board.command(player, LightScreen.ACT_CHAR, LightScreen.index_of("М"),
				func(t: String) -> void: refused.append(t))
		for dot in [0, 9, 18]:
			board.command(player, LightScreen.ACT_DOT, dot | 64)
		ok("c0: рисунок вернулся в net_state", await wait_until(func() -> bool:
			return board.color == Beams.G and _screen_dots(board) == [0, 9, 18], 6.0), str(_screen_dots(board)))
		ok("c0: на букву хост ответил, что тут готовые фразы", await wait_until(func() -> bool:
			return refused.has(tr(LightScreen.NO_TEXT)), 4.0), str(refused))
	await barrier("screen_done")
	await barrier("count_built")
	var y3: int = y - 4
	ok("c0: счётчики пришли, на единицах — девятка хоста (net_state)", await wait_until(func() -> bool:
		var a = World.machines.get(Vector2i(x0 + 4, y3))
		return a is BeamCounter and int(a.value) == 9 and World.machines.get(Vector2i(x0 + 6, y3)) is BeamCounter, 5.0))
	var ones: BeamCounter = World.machines.get(Vector2i(x0 + 4, y3)) as BeamCounter
	var tens: BeamCounter = World.machines.get(Vector2i(x0 + 6, y3)) as BeamCounter
	await barrier("count_seen")
	ok("c0: хост нажал кнопку — «10» и у клиента", await wait_until(func() -> bool:
		return ones != null and tens != null and ones.value == 0 and tens.value == 1, 4.0),
			"%d%d" % [tens.value if tens != null else -1, ones.value if ones != null else -1])
	await barrier("counted")
	ok("c0: E хоста по десяткам — у клиента ноль сразу", await wait_until(func() -> bool:
		return tens != null and tens.value == 0, 1.2))
	await barrier("count_reset")
	ok("c0: хост сменил основание — и у клиента счётчик двоичный", await wait_until(func() -> bool:
		return ones != null and ones.base() == 2 and ones.value == 0, 3.0),
			"основание %d" % (ones.base() if ones != null else -1))
	await barrier("count_base")
	await barrier("done")
	finish()


func _door_open(x: int, y: int) -> bool:
	return World.get_tile(x, y) == IDs.T.LIGHT_DOOR_OPEN and World.get_tile(x, y - 1) == IDs.T.LIGHT_DOOR_OPEN


func _built(lever_c: Vector2i, ember_c: Vector2i) -> bool:
	return World.machines.get(lever_c) is Lever and World.machines.get(ember_c) is Ember


func _walk_to(c: Vector2i) -> void:
	var target_x: float = World.cell_to_world(c).x
	var dir: float = signf(target_x - player.global_position.x)
	var key: int = KEY_A if dir < 0.0 else KEY_D
	var deadline: float = now() + 4.0
	hold(key)
	# Отпускаем клавишу чуть раньше центра, учитывая торможение на каменном полу.
	while dir * (target_x - player.global_position.x) > Player.SIZE.x * 0.5 and now() < deadline:
		await get_tree().physics_frame
	release(key)


func _press_e(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	await wait(0.3)
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)

## Схема, какой её пришлёт недобрый клиент: слова — в названии, строке, шаге и подписи клетки.
func _rude_scheme() -> Dictionary:
	return {"title": "ты дебил, мой тг @vasya", "line": "приходи один, не говори маме",
			"cells": [[0, 0, IDs.I.EMBER, "пиши", 0, Beams.R], [1, 0, IDs.I.SHUTTER, "ДА", 0, Shutter.MODE_YES]],
			"beams": [], "steps": ["сколько тебе лет? мой номер 8 916 123 45 67"], "by": "кто-то"}


func _words(s: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray([String(s.get("title", "")), String(s.get("line", "")), String(s.get("by", ""))])
	for st in s.get("steps", []):
		parts.append(String(st))
	for c in s.get("cells", []):
		parts.append(String(c[3]))
	return " | ".join(parts)


## В схеме не осталось слов клиента: название и строки — те, что пишет сама тетрадь, автор —
## ник его котика, своя подпись «ДА» цела, чужая убрана.
func _tamed(s: Dictionary) -> bool:
	var words: String = _words(s).to_lower()
	for bad in ["дебил", "vasya", "тг", "маме", "916", "сколько тебе", "пиши", "кто-то"]:
		if words.contains(bad):
			return false
	var cells: Array = s.get("cells", [])
	return cells.size() == 2 and String(cells[0][3]) == "" and String(cells[1][3]) == "ДА" \
			and String(s.get("title", "")) == "Схема на 2 блока" and Array(s.get("steps", [])) == Array(GhostPlan.AUTO_STEPS)


## Горящие точки экрана по номерам: 0–63, по строкам.
func _screen_dots(s: LightScreen) -> Array:
	var out: Array = []
	for i in 64:
		if s.has_dot(i):
			out.append(i)
	return out
