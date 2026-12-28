extends ScenarioBase
## E у доски склада рядом с котолётом (Player.rocket_entry, #1516). Площадку котолёту игра ищет от доски
## (Voyage.find_pad), и он встаёт в двух клетках от неё. Дверца забирала E всегда: в прогоне «Снега» 23.12.2026
## котик с грузом у доски раз за разом садился в котолёт.
##  * ближе к доске — подсказка, E и ПКМ у доски; у самой дверцы — котолёт;
##  * показал курсором на доску — доска, на проём дверцы — котолёт;
##  * карточка зовёт к доске — доске фора; «Садись в котолёт» — котолёт;
##  * сундук склада у дверцы — по тому же правилу, и помятый, когда в лапе камень, — тоже: раньше у
##    дверцы его было не починить; рядом ничего нет — котолёт.

var _v: Voyage = null
var _board: Vector2i = Vector2i.ZERO
var _door: Vector2 = Vector2.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	var row: int = stand_in_corridor(2) - 1
	var x: int = _free_x(row)
	for y in range(row - Rocket.H_TILES, row + 1):
		for dx in range(-3, 5):
			World.set_tile(x + dx, y, IDs.T.AIR)
	for dx in range(-3, 5):
		World.set_tile(x + dx, row + 1, IDs.T.STONE)
	_board = Vector2i(x + 2, row)
	ok("доска склада стоит", MachineBase.place_machine("Storage", _board))
	_v.rocket_cell = Vector2i(x, row)
	_v.rocket_build = 1.0
	_v._sync_rocket_node()
	_v._recount()
	player.inv.selected = empty_slot()
	ok("котолёт в двух клетках от доски", _v.rocket != null and _v.board_cell == _board)
	if _v.rocket == null:
		finish()
		return
	_door = _v.rocket.door_pos()
	_spots()
	await _press_keys()
	_clicks()
	await _chest()
	_v.rocket_cell = Vector2i(-1, -1)
	_v._sync_rocket_node()
	finish()


## Столбец под дверцу, от которого до терминалов базы не дотянуться: E не должна достаться им.
func _free_x(row: int) -> int:
	for x in range(World.beacon_cell.x + 5, World.beacon_cell.x + 60):
		var far: bool = true
		for t in World.terminals:
			far = far and (absi(int(t.x) - x) > 6 or absi(int(t.y) - row) > 6)
		if far:
			return x
	return World.beacon_cell.x + 5


## Котик в px от дверцы к доске; курсор — в клетке aim_cell (по умолчанию ни на чём), карточка — на at.
func _put(px: float, aim_cell: Vector2i = Vector2i(-1, -1), at: Vector2 = Vector2.INF) -> void:
	player.global_position = Vector2(_door.x + px, World.cell_to_world(_board).y)
	player.vel = Vector2.ZERO
	player.building_cell = aim_cell
	UI.hud.card_at = at


func _is_board() -> bool:
	return player.rocket_entry() == null and String(player.interact_target().get("kind", "")) == Player.ET_STORAGE


func _spots() -> void:
	var board_at: Vector2 = World.cell_to_world(_board)
	var free: int = 0
	for px in range(0, 22):
		_put(float(px))
		if _v.rocket_door_near(player.global_position) != null and _is_board():
			free += 1
	print("  ЗАМЕР E у доски: %d px из 22 перед дверцей (раньше 0)" % free)
	_put(0.0)
	ok("у самой дверцы — котолёт", player.rocket_entry() == _v.rocket)
	_put(0.0, Vector2i(-1, -1), board_at)
	ok("у самой дверцы — котолёт, хоть карточка и зовёт к доске", player.rocket_entry() == _v.rocket)
	_put(18.0)
	ok("ближе к доске — доска", _is_board())
	_put(12.0)
	ok("ближе к дверце — котолёт", player.rocket_entry() == _v.rocket)
	_put(12.0, Vector2i(-1, -1), board_at)
	ok("карточка зовёт к доске — доске фора", _is_board())
	_put(18.0, Vector2i(-1, -1), _door)
	ok("карточка «Садись в котолёт» — котолёт", player.rocket_entry() == _v.rocket)
	_put(4.0, _board)
	ok("курсор на доске — доска", _is_board())
	_put(4.0, _board, _door)
	ok("«Садись в котолёт», а курсор остался на доске — котолёт", player.rocket_entry() == _v.rocket)
	ok("щелчок по доске и тогда открывает доску",
			String(player.use_target(board_at).get("kind", "")) == Player.ET_STORAGE)
	_put(18.0, World.world_to_cell(_door), board_at)
	ok("курсор на дверце — котолёт", player.rocket_entry() == _v.rocket)


## Настоящая клавиша и подсказка HUD говорят об одном.
func _press_keys() -> void:
	await _press(18.0, _far())
	ok("E у доски — окно склада, а не кабина", UI.storage.visible and player.house == null)
	if UI.storage.visible:
		UI.storage.close()
	if player.house != null:
		player._leave_house()
	await wait(0.3)
	await _press(0.0, _far())
	ok("E у дверцы — кабина", player.house == _v.rocket and not UI.storage.visible)
	if player.house != null:
		player._leave_house()
	await wait(0.3)


func _far() -> Vector2:
	return _door + Vector2(0.0, -300.0)


func _press(px: float, at: Vector2) -> void:
	_put(px)
	aim(at)
	await wait(0.15)
	var hint: String = UI.hud._hint_for(player.global_position)
	var rocket_first: bool = player.rocket_entry() != null
	ok("подсказка — о том, что сделает E (%.0f px)" % px, (hint == Tr.s(HUD.HINT_ROCKET_IN)) == rocket_first
			and rocket_first == (px < 1.0), hint)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.3)


## ПКМ и тап: по доске — доска, по дверце — котолёт, откуда бы ни стоял котик.
func _clicks() -> void:
	var board_at: Vector2 = World.cell_to_world(_board)
	for px in [4.0, 18.0]:
		_put(px)
		ok("тап по доске — доска (%.0f px)" % px, String(player.use_target(board_at).get("kind", "")) == Player.ET_STORAGE)
		ok("тап по дверце — котолёт (%.0f px)" % px, player.use_target(_door).get("node") == _v.rocket)
		ok("цель под прицелом не сбилась", player.building_cell == Vector2i(-1, -1))


func _chest() -> void:
	var board: Node = World.machines.get(_board)
	drop_machine(board)
	await wait(0.1)
	_put(18.0)
	ok("рядом ничего нет — котолёт", player.rocket_entry() == _v.rocket)
	ok("на месте доски сундук", MachineBase.place_machine("Chest", _board))
	_put(18.0)
	ok("ближе к сундуку — сундук", player.rocket_entry() == null)
	_put(8.0)
	ok("ближе к дверце — котолёт", player.rocket_entry() == _v.rocket)
	World.machines.get(_board).raid_stop()
	player.inv.slots[player.inv.selected] = ItemStack.new(IDs.I.STONE, 2)
	_put(18.0)
	ok("сундук помят, в лапе камень — E чинит", player.rocket_entry() == null
			and String(player.interact_target().get("kind", "")) == Player.ET_REPAIR)
	_put(8.0)
	ok("и тогда ближе к дверце — котолёт", player.rocket_entry() == _v.rocket)
	player.inv.slots[player.inv.selected] = ItemStack.new()
	drop_machine(World.machines.get(_board))
