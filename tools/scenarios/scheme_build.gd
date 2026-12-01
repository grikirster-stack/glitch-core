extends ScenarioBase
## Тетрадь схем: «построить по схеме» и свои схемы (docs/logic.md). Площадка в небе:
##  * призрак «Автодверь»: четыре клетки; огонёк, поставленный «не туда носиком», сам
##    поворачивается и краснеет как на схеме; все клетки — «Схема собрана!», призрак гаснет;
##  * клетка с камнем — «занята»;
##  * призрак «Мелодия»: ноты пианино, задержки, мигалка и синий огонёк — как на схеме;
##  * «Запомнить мою схему»: блоки вокруг котика → «Моя схема 1» в профиле — виды,
##    направления, режимы, подписи; её призрак настраивает новые блоки так же;
##  * «В мир» — в тетради этого мира с автором, переживает сохранение; «Удалить»;
##  * кнопки тетради: «Построить по схеме» ставит призрак перед котиком и закрывает тетрадь.

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Profile.write_schemes([])
	Game.set_world_schemes([])
	GhostPlan.stop()
	_o = Vector2i(World.W / 2 - 70, 6)
	for y in range(_o.y - 4, _o.y + 40):
		for x in range(_o.x - 2, _o.x + 46):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	await _autodoor()
	await _melody()
	await _mine()
	await _book_buttons()
	Profile.write_schemes([])
	Game.set_world_schemes([])
	GhostPlan.stop()
	clear_input()
	finish()


func _autodoor() -> void:
	var a: Vector2i = _o + Vector2i(0, 4)
	var g: GhostPlan = GhostPlan.start(SchemeBook.PAGES[0], a)
	ok("призрак «Автодверь»: четыре клетки ждут блоков", g.cells.size() == 4 and g.pending() == 4, "%d" % g.pending())
	ok("нижний ряд схемы — ряд котика (огонёк в клетке привязки)", (g.cells[0]["c"] as Vector2i) == a)
	World.set_tile(a.x + 2, a.y, IDs.T.STONE)
	await wait(0.2)
	ok("камень в клетке кнопки — клетка «занята»", g.blocked() == 1, "%d" % g.blocked())
	World.set_tile(a.x + 2, a.y, IDs.T.AIR)
	var e: Ember = _put("Ember", a, 2) as Ember
	e.set_color(Beams.B)
	await wait(0.3)
	ok("огонёк поставили носиком влево и синим — повернулся вправо и стал красным, как на схеме",
			e.dir == 0 and e.color == Beams.R and g.pending() == 3, "dir %d, цвет %d" % [e.dir, e.color])
	var done0: int = GhostPlan.completed
	_put("Button", a + Vector2i(2, 0), 0)
	World.set_tile(a.x + 5, a.y, IDs.T.LIGHT_DOOR)
	World.set_tile(a.x + 5, a.y - 1, IDs.T.LIGHT_DOOR)
	var all: bool = await wait_until(func() -> bool: return GhostPlan.completed == done0 + 1, 1.0)
	ok("все клетки готовы — «Схема собрана!»", all and _note_has("Схема «Автодверь» собрана"))
	var gone: bool = await wait_until(func() -> bool: return GhostPlan.active == null or not is_instance_valid(GhostPlan.active), 3.0)
	ok("призрак гаснет сам", gone)
	for v in [Vector2i(0, 0), Vector2i(2, 0)]:
		_remove(a + v)
	World.set_tile(a.x + 5, a.y, IDs.T.AIR)
	World.set_tile(a.x + 5, a.y - 1, IDs.T.AIR)


func _melody() -> void:
	var a: Vector2i = _o + Vector2i(0, 9)
	var mel: int = -1
	for i in SchemeBook.PAGES.size():
		if String(SchemeBook.PAGES[i]["title"]) == "Мелодия":
			mel = i
	var g: GhostPlan = GhostPlan.start(SchemeBook.PAGES[mel], a)
	_put("Ember", a, 1)
	_put("Blinker", a + Vector2i(1, 0), 0)
	var pianos: Array = []
	var delays: Array = []
	for x in [3, 5, 7, 9]:
		pianos.append(_put("Piano", a + Vector2i(x, 0), 1))
	for x in [4, 6, 8]:
		delays.append(_put("Delay", a + Vector2i(x, 0), 0))
	var done: bool = await wait_until(func() -> bool: return g.pending() == 0, 1.0)
	var notes: Array = []
	for pn in pianos:
		notes.append(int(pn.dir))
	var dl: Array = []
	for d in delays:
		dl.append(int(d.dir))
	var em: Ember = World.machines.get(a) as Ember
	var bl: BeamBlinker = World.machines.get(a + Vector2i(1, 0)) as BeamBlinker
	ok("«Мелодия»: ноты ДО, МИ, СОЛЬ, ДО — как на схеме", done and notes == [0, 2, 4, 7], str(notes))
	ok("задержки по 0,5 с, мигалка 2 с, огонёк синий вправо", dl == [3, 3, 3] and bl.dir == 3 and em.dir == 0
			and em.color == Beams.B, "%s, мигалка %d, огонёк %d/%d" % [str(dl), bl.dir, em.dir, em.color])
	await wait(2.0)
	for x in range(0, 10):
		_remove(a + Vector2i(x, 0))


func _mine() -> void:
	# Своя схема: огонёк вниз зелёный, под ним заслонка «ДА», рядом пианино ЛЯ, задержка 1 с, дверь.
	var c: Vector2i = _o + Vector2i(20, 14)
	for x in range(c.x - 2, c.x + 8):
		World.set_tile(x, c.y + 1, IDs.T.STONE)
	var e: Ember = _put("Ember", c + Vector2i(0, -2), 1) as Ember
	e.set_color(Beams.G)
	var sh: Shutter = _put("Shutter", c, 0) as Shutter
	sh.set_mode(Shutter.MODE_YES)
	_put("Piano", c + Vector2i(2, 0), 5)
	_put("Delay", c + Vector2i(3, 0), 4)
	World.set_tile(c.x + 5, c.y, IDs.T.LIGHT_DOOR)
	stand_at_cell(c + Vector2i(1, 0))
	await wait(0.3)
	UI.schemes.capture()
	var mine: Array = Profile.read_schemes()
	ok("«Запомнить мою схему» — «Моя схема 1» в профиле", mine.size() == 1 and String(mine[0]["title"]) == "Моя схема 1"
			and UI.schemes.last_note.begins_with("Запомнила"), UI.schemes.last_note)
	var s: Dictionary = SchemeBook.clean(mine[0]) if not mine.is_empty() else {}
	var got: Dictionary = {}
	for cell in s.get("cells", []):
		got[int(cell[2])] = cell
	ok("в схеме пять блоков: огонёк, заслонка, пианино, задержка, дверь", got.size() == 5, str(got.keys()))
	ok("запомнила направления и режимы: огонёк вниз зелёный, «ДА», нота ЛЯ, задержка 1 с",
			got.has(IDs.I.EMBER) and int(got[IDs.I.EMBER][4]) == 1 and int(got[IDs.I.EMBER][5]) == Beams.G
			and got.has(IDs.I.SHUTTER) and int(got[IDs.I.SHUTTER][5]) == Shutter.MODE_YES
			and String(got[IDs.I.SHUTTER][3]) == "ДА" and got.has(IDs.I.PIANO) and int(got[IDs.I.PIANO][4]) == 5
			and got.has(IDs.I.DELAY) and int(got[IDs.I.DELAY][4]) == 4, str(got))
	ok("клетки — от левого верхнего угла, огонёк над заслонкой", got.has(IDs.I.EMBER)
			and int(got[IDs.I.EMBER][0]) == int(got[IDs.I.SHUTTER][0]) and int(got[IDs.I.EMBER][1]) == 0
			and int(got[IDs.I.SHUTTER][1]) == 2)
	# Построить свою схему в другом месте: новые блоки как попало — настроятся по схеме.
	var b: Vector2i = _o + Vector2i(2, 24)
	var g: GhostPlan = GhostPlan.start(s, b)
	for cell in g.cells:
		var cc: Vector2i = cell["c"]
		if String(cell["kind"]) != "":
			_put(String(cell["kind"]), cc, 0)
		else:
			World.set_tile(cc.x, cc.y, IDs.T.LIGHT_DOOR)
	var done: bool = await wait_until(func() -> bool: return g.pending() == 0, 1.0)
	var ok_cfg: bool = true
	for cell in g.cells:
		var m = World.machines.get(cell["c"])
		if m is Ember:
			ok_cfg = ok_cfg and m.dir == 1 and m.color == Beams.G
		elif m is Shutter:
			ok_cfg = ok_cfg and m.mode == Shutter.MODE_YES
		elif m is MeowPiano:
			ok_cfg = ok_cfg and m.dir == 5
		elif m is BeamDelay:
			ok_cfg = ok_cfg and m.dir == 4
	ok("своя схема в другом месте: блоки настроились как в оригинале", done and ok_cfg)
	# В мир и сохранение.
	UI.schemes.open(SchemeBook.PAGES.size())
	UI.schemes.press("share")
	ok("«В мир» — схема в тетради этого мира, автор — котик", Game.world_schemes.size() == 1
			and String(Game.world_schemes[0]["by"]) == String(player.nick)
			and SchemeBook.pages().size() == SchemeBook.PAGES.size() + 2, str(Game.world_schemes.size()))
	ok("сохранение", Save.save_game("scheme_build_test"))
	Game.set_world_schemes([])
	ok("загрузка", Save.load_game("scheme_build_test"))
	ok("после загрузки схема мира на месте", Game.world_schemes.size() == 1
			and String(Game.world_schemes[0]["title"]) == "Моя схема 1")
	Save.remove("scheme_build_test")
	UI.schemes.open(SchemeBook.PAGES.size())
	UI.schemes.press("del")
	ok("«Удалить» — своей схемы больше нет, схема мира осталась", Profile.read_schemes().is_empty()
			and Game.world_schemes.size() == 1)
	UI.schemes.close()
	GhostPlan.stop()
	for y in range(c.y - 3, c.y + 1):
		for x in range(c.x - 1, c.x + 7):
			_remove(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.AIR)
	for cell in g.cells:
		_remove(cell["c"])
		World.set_tile((cell["c"] as Vector2i).x, (cell["c"] as Vector2i).y, IDs.T.AIR)


func _book_buttons() -> void:
	stand_at_cell(_o + Vector2i(10, 34))
	for x in range(_o.x, _o.x + 30):
		World.set_tile(x, _o.y + 35, IDs.T.STONE)
	await wait(0.4)
	UI.toggle_schemes(1)
	await wait(0.1)
	ok("тетрадь открыта на «Подошёл — открылось»", UI.schemes.visible and UI.schemes.page == 1)
	UI.schemes.press("build")
	ok("«Построить по схеме» — призрак перед котиком, тетрадь закрыта", GhostPlan.active != null
			and is_instance_valid(GhostPlan.active) and not UI.schemes.visible and GhostPlan.active.title == "Подошёл — открылось")
	var feet: Vector2i = World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 - 2.0))
	var first: Vector2i = GhostPlan.active.cells[0]["c"]
	ok("призрак на полу котика, рядом с ним", first.y == feet.y and absi(first.x - feet.x) <= 10, "%s / %s" % [first, feet])
	UI.toggle_schemes()
	UI.schemes.press("stop")
	ok("«Убрать призрак»", GhostPlan.active == null)
	UI.schemes.close()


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
	if m is Ember:
		(m as Ember).add_coal(2)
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


func _note_has(s: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(s):
			return true
	return false
