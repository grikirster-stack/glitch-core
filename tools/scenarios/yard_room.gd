extends ScenarioBase
## Комната в стволе Большого дерева (#1471, запись прогона ребёнка): ребёнок выстроил дом на
## дереве и комнату внутри ствола — и Пушок-сосед пропал без слова. Дерево узнавалось по трём
## клеткам коры посреди ствола; теперь — по рисунку целиком (World.yard_share).
##  * новый мир поверх прежнего — строк «ушёл» и «вернулся» нет;
##  * комната в стволе (доски, стекло, воздух вместо коры) — Пушок, колокольчик, указатель и
##    лиана на месте, строк «ушёл» нет; так же после записи в файл и загрузки;
##  * пол крыльца выкопан — Пушок стоит ниже, на ветке; клетку заложили — стоит на блоке;
##  * дерево снято почти целиком — одна строка «ушёл», соседа и колокольчика не видно;
##    отстроили — одна строка «вернулся», сосед снова на крыльце;
##  * мир без двора (глава): доски и черепица на месте рисунка двором не становятся.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	World.yard_skip = false
	_make()
	await wait(0.4)
	await _room()
	await _saved_room()
	await _porch()
	await _chopped()
	_no_yard_world()
	World.yard_skip = false
	_make()
	clear_input()
	finish()


func _make() -> void:
	UI.hud.clear_notes()
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


func _home() -> Vector2i:
	return _at(HomeYard.NEIGHBOUR_X, HomeYard.NEIGHBOUR_H)


func _notes_with(part: String) -> int:
	var n: int = 0
	for note in UI.hud.notes:
		if String(note.get("text", "")).contains(part):
			n += 1
	return n


func _yard_liana_len() -> int:
	return World.liana_len(World.lianas.size() - 1)


## Всё, что не клетка, — на месте: сосед, колокольчик, указатель.
func _all_shown() -> bool:
	var nb: YardNeighbour = World.yard_neighbour
	return nb != null and nb.visible and World.yard_bell != null and World.yard_bell.visible \
			and World.yard_signpost != null and World.yard_signpost.visible


# ---------------------------------------------------------------- КОМНАТА В СТВОЛЕ

## Как у ребёнка: ствол от высоты 7 до 11 — комната: стенки из досок, окно, внутри воздух.
func _build_room() -> void:
	for h in range(7, 12):
		for x in range(HomeYard.TRUNK_X.x, HomeYard.TRUNK_X.y + 1):
			var c: Vector2i = _at(x, h)
			var id: int = IDs.T.AIR
			if x == HomeYard.TRUNK_X.x:
				id = IDs.T.PLANKS
			elif x == HomeYard.TRUNK_X.y:
				id = IDs.T.GLASS
			elif h == 11:
				id = IDs.T.ROOF
			World.set_tile(c.x, c.y, id)


func _room() -> void:
	var nb: YardNeighbour = World.yard_neighbour
	ok("новый мир: дерево целое — рисунок весь из клеток двора, Пушок на крыльце", World.yard_stands()
			and World.yard_share() > 0.99 and _all_shown() and nb.global_position == HomeYard.neighbour_pos(World.beacon_cell),
			"доля %.2f" % World.yard_share())
	ok("новый мир и новый мир поверх прежнего: строк «ушёл» и «вернулся» нет", _notes_with("Пушок-сосед") == 0,
			str(UI.hud.notes))
	_build_room()
	await wait(0.7)
	var trunk_gone: bool = World.get_tile_v(_at(0, HomeYard.STAND_H[1])) != IDs.T.BARK
	ok("комната в стволе: коры посреди ствола нет, а дерево узнаётся — доля клеток двора больше четверти",
			trunk_gone and World.yard_stands() and World.yard_share() >= HomeYard.KEEP, "доля %.2f" % World.yard_share())
	ok("комната в стволе: Пушок, колокольчик и указатель на месте, Пушок — на своём крыльце",
			_all_shown() and nb.global_position == HomeYard.neighbour_pos(World.beacon_cell))
	ok("комната в стволе: лиана двора висит, строк «ушёл» и «вернулся» нет", _yard_liana_len() > 0
			and _notes_with("Пушок-сосед ушёл") == 0 and _notes_with("вернулся") == 0,
			"лиана %d клеток" % _yard_liana_len())
	ok("комната в стволе: с Пушком можно поговорить", Game.neighbour_talk(player) != "")


## Файл с комнатой в стволе: мир того же сида встаёт с целым деревом, клетки — из файла.
func _saved_room() -> void:
	var saved: Dictionary = World.save_state()
	_make()
	World.load_state(saved)
	await wait(0.4)
	ok("файл с комнатой в стволе: после загрузки Пушок на месте и молчит — строк «ушёл» и «вернулся» нет",
			World.get_tile_v(_at(0, HomeYard.STAND_H[1])) != IDs.T.BARK and _all_shown()
			and _notes_with("ушёл") == 0 and _notes_with("вернулся") == 0)


# ---------------------------------------------------------------- КРЫЛЬЦО

func _porch() -> void:
	var nb: YardNeighbour = World.yard_neighbour
	var home: Vector2i = _home()
	var floor_c: Vector2i = home + Vector2i(0, 1)
	World.set_tile(floor_c.x, floor_c.y, IDs.T.AIR)
	await wait(0.7)
	var at: Vector2i = World.world_to_cell(nb.global_position)
	ok("пол крыльца выкопан: Пушок не висит в воздухе — стоит ниже по тому же столбцу, на полу",
			nb.visible and at.x == home.x and at.y > home.y and World.is_solid_cell(at + Vector2i(0, 1))
			and nb.global_position == HomeYard.stand_pos(at), "клетка %s, крыльцо %s" % [at, home])
	World.set_tile(floor_c.x, floor_c.y, IDs.T.PLANKS)
	World.set_tile(home.x, home.y, IDs.T.PLANKS)
	await wait(0.7)
	at = World.world_to_cell(nb.global_position)
	ok("клетку Пушка заложили: он стоит на блоке, а не в стене", nb.visible and at == home + Vector2i(0, -1)
			and nb.global_position == HomeYard.stand_pos(at), "клетка %s" % at)
	World.set_tile(home.x, home.y, IDs.T.AIR)
	await wait(0.7)
	ok("блок убрали: Пушок снова на крыльце", nb.global_position == HomeYard.neighbour_pos(World.beacon_cell))


# ---------------------------------------------------------------- ДЕРЕВО СНЯЛИ

func _chopped() -> void:
	UI.hud.clear_notes()
	var rect: Rect2i = HomeYard.rect(World.beacon_cell)
	var cells: Dictionary = {}
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var ch: String = HomeYard.char_at(World.beacon_cell, Vector2i(x, y))
			var id: int = HomeYard.tile_of(ch)
			if id >= 0:
				cells[Vector2i(x, y)] = id
				World.set_tile(x, y, IDs.T.AIR)
	await wait(0.4)
	ok("дерево сняли почти целиком: одна строка — Пушок ушёл и вернётся, если отстроить",
			_notes_with("Пушок-сосед ушёл") == 1 and note_has("Отстрой"), str(UI.hud.notes.size()))
	ok("дерево сняли: соседа и колокольчика не видно, говорить не с кем", not World.yard_stands()
			and not World.yard_neighbour.visible and not World.yard_bell.visible and Game.neighbour_talk(player) == "")
	for c in cells:
		World.set_tile(c.x, c.y, int(cells[c]))
	await wait(0.7)
	ok("дерево отстроили: одна строка «вернулся», Пушок снова на крыльце", _notes_with("вернулся") == 1
			and _notes_with("Пушок-сосед ушёл") == 1 and _all_shown()
			and World.yard_neighbour.global_position == HomeYard.neighbour_pos(World.beacon_cell))


# ---------------------------------------------------------------- МИР БЕЗ ДВОРА

func _no_yard_world() -> void:
	World.yard_skip = true
	_make()
	var rect: Rect2i = HomeYard.rect(World.beacon_cell)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var id: int = HomeYard.tile_of(HomeYard.char_at(World.beacon_cell, Vector2i(x, y)))
			if id >= 0 and id != IDs.T.BARK:
				World.set_tile_raw(x, y, IDs.T.PLANKS)
	World.yard_recount()
	ok("мир без двора (глава): доски на месте рисунка двором не становятся", not World.yard_stands()
			and World.yard_area() == Rect2i(), "доля %.2f" % World.yard_share())
