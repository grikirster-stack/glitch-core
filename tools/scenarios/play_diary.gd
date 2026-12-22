extends ScenarioBase
## Дневник прогона (#1479): запись говорит, что ребёнок делал и где был, — чтобы понять ход
## его мыслей и что ему интересно. Всё — настоящими путями игры: копка (_break_tile), блок и
## постройка из лапы (_do_place), рецепт (InvOps.do_craft), разговор (Game.village_talk), окно
## рюкзака, спуск в пещеру, гибель.
##  * события строкой сразу: поставил постройку, впервые сделал, поговорил, окно и сколько в нём,
##    «→ пещера (глубина N)»;
##  * строка минуты: где был и что делал;
##  * сводка дневника: на что ушло время, что делал, где был, с кем говорил;
##  * карта пути рядом с записью — картинка с путём, крестиком гибели и точкой постройки;
##  * запись закрыта — дневник больше не слушает события.

var _log: PlaytestLog = null


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_log = playtest_log()
	scene.add_child(_log)
	await wait(0.3)
	var d: PlayDiary = _log.diary
	ok("дневник ведётся: свой герой, слушает события", PlayDiary.listeners.has(d) and d.hero == player)
	await _act()
	await _cave()
	await _minute()
	await _summary(d)
	Engine.time_scale = 1.0
	clear_input()
	finish()


func _text() -> String:
	return FileAccess.get_file_as_string(_log.path) if _log != null else ""


## Клетка рядом с героем, куда можно поставить вещь из лапы.
func _free_cell() -> Vector2i:
	var at: Vector2i = World.world_to_cell(player.global_position)
	for dy in [-1, 0, -2, 1]:
		for dx in [2, -2, 3, -3, 1, -1]:
			var c: Vector2i = at + Vector2i(dx, dy)
			if player.place_denial(c) == "":
				return c
	return Vector2i(-1, -1)


func _built_chests(d: PlayDiary) -> int:
	var n: int = 0
	for name in d.totals.get("build", {}):
		n += int(d.totals["build"][name])
	return n


func _hold(id: int, n: int) -> void:
	player.inv.add(id, n)
	player.inv.selected = slot_of(id)


func _act() -> void:
	var d: PlayDiary = _log.diary
	# Копка: клетка земли подальше от лагеря.
	var x: int = World.beacon_cell.x + 30
	var dirt: Vector2i = Vector2i(x, World.surface[x] + 2)
	var tile_name: String = Tr.lower(DB.tile_name(World.get_tile_v(dirt)))
	player._break_tile(dirt)
	await wait(1.2)   # каждое занятие — в свою секунду: у секунды одно занятие, по старшинству
	ok("копка — в счёт дневника по имени клетки", int(d.totals.get("dig", {}).get(tile_name, 0)) == 1,
			"%s: %s" % [tile_name, str(d.totals.get("dig", {}))])
	# Блок и постройка из лапы.
	_hold(IDs.I.PLANKS, 5)
	var c: Vector2i = _free_cell()
	if c.x >= 0:
		player._do_place(c)
	await wait(1.2)
	ok("блок из лапы — «ставил»", int(d.totals.get("place", {}).get(Tr.lower(DB.item_name(IDs.I.PLANKS)), 0)) == 1,
			str(d.totals.get("place", {})))
	_hold(IDs.I.CHEST, 1)
	c = _free_cell()
	if c.x >= 0:
		player._do_place(c)
	await wait(0.1)
	ok("постройка из лапы — строка «поставил: Сундук» сразу", _text().contains("поставил: %s" % DB.item_name(IDs.I.CHEST)))
	# Серия одного и того же (динамит в мастерской): одна строка, а в счёте — все.
	var chest_line: String = "поставил: %s" % DB.item_name(IDs.I.CHEST)
	var lines0: int = d.out.filter(func(e) -> bool: return String(e[1]) == chest_line).size()
	var built0: int = _built_chests(d)
	for k in 5:
		PlayDiary.act(player, "build", IDs.I.CHEST)
	var run_lines: int = d.out.filter(func(e) -> bool: return String(e[1]) == chest_line).size() - lines0
	d.t += PlayDiary.BUILD_RUN_SEC + 1.0
	PlayDiary.act(player, "build", IDs.I.CHEST)
	var later: int = d.out.filter(func(e) -> bool: return String(e[1]) == chest_line).size() - lines0
	ok("серия построек — без новых строк, после перерыва — снова строка; в счёте все", run_lines == 0 and later == 1
			and _built_chests(d) == built0 + 6, "%d, %d, %d" % [run_lines, later, _built_chests(d) - built0])
	# Рецепт лапками: кора из бревна.
	player.inv.add(IDs.I.LOG, 2)
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.BARK), null)
	await wait(0.1)
	ok("рецепт — «впервые сделал: кора» и в счёт", _text().contains("впервые сделал: %s" % Tr.lower(DB.item_name(IDs.I.BARK)))
			and int(d.totals.get("craft", {}).get(Tr.lower(DB.item_name(IDs.I.BARK)), 0)) == 2, str(d.totals.get("craft", {})))
	# Разговор с Пушком.
	Game.village_talk(player, Village.NEIGHBOUR)
	await wait(0.1)
	ok("разговор — «поговорил: Пушок-сосед»", _text().contains("поговорил: %s" % Village.shown_name(Village.NEIGHBOUR)))
	# Окно рюкзака: открыто четыре секунды игры — строка с временем.
	Engine.time_scale = 4.0
	UI.panel.open(player)
	await wait(4.0)
	UI.panel.close()
	await wait(0.2)
	ok("окно рюкзака — строка «окно «рюкзак» — 0:04» и секунды в счёте", _text().contains("окно «рюкзак» — 0:0")
			and float(d.window_sec.get("рюкзак", 0.0)) >= 3.5, str(d.window_sec))
	# Гибель — метка на карте.
	player.death_cause = "fall"
	player.dead = true
	await wait(0.2)
	player.dead = false
	ok("гибель — метка на карте пути", d.marks.any(func(m) -> bool: return String(m[1]) == "death"))


## Спуск в пещеру: карман на глубине двадцати клеток.
func _cave() -> void:
	var x: int = World.beacon_cell.x + 44
	var floor_y: int = World.surface[x] + 21
	for yy in range(floor_y - 3, floor_y):
		for xx in range(x - 2, x + 3):
			World.set_tile(xx, yy, IDs.T.AIR)
	World.set_tile(x, floor_y, IDs.T.STONE)
	player.global_position = World.cell_to_world(Vector2i(x, floor_y - 1))
	player.vel = Vector2.ZERO
	await wait(7.0)
	ok("ушёл в пещеру — строка «→ пещера (глубина …)» после пяти секунд там", _text().contains("→ пещера (глубина"),
			PlayDiary.area_of(player))


func _minute() -> void:
	Engine.time_scale = 8.0
	var got: bool = await wait_until(func() -> bool: return _text().contains("минута 1 ·"), 90.0)
	ok("строка минуты: где был и что делал", got and _text().contains("копал 1") and _text().contains("ставил 1"),
			_line_with("минута 1"))
	Engine.time_scale = 1.0


func _line_with(part: String) -> String:
	for l in _text().split("\n"):
		if l.contains(part):
			return l
	return ""


func _summary(d: PlayDiary) -> void:
	var path: String = _log.path
	var map_path: String = path.get_basename() + "_map.png"
	_log.queue_free()
	_log = null
	await wait(0.3)
	var text: String = FileAccess.get_file_as_string(path)
	ok("сводка: на что ушло время, что делал, где был, с кем говорил", text.contains("## Дневник: что ребёнок делал")
			and text.contains("### На что ушло время") and text.contains("| копал |") and text.contains("### Где был")
			and text.contains("двор у Большого дерева") and text.contains("| пещера |") and text.contains("### С кем говорил")
			and text.contains("Глубже всего — "), text.substr(text.find("## Дневник"), 400))
	var img: Image = Image.load_from_file(ProjectSettings.globalize_path(map_path))
	ok("карта пути рядом с записью: картинка и ссылка на неё", img != null and img.get_width() >= 160
			and text.contains("](%s)" % map_path.get_file()), "%s" % (str(img.get_size()) if img != null else "нет"))
	ok("запись закрыта — дневник больше не слушает события", not PlayDiary.listeners.has(d))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(map_path)
