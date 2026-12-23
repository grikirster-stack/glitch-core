extends ScenarioBase
## Тесный сад и грядки в несколько ярусов под землёй (docs/workers.md § 3; жалоба ребёнка 23.12.2026:
## «растения нельзя сажать рядом друг с другом», «интересно сажать под землёй многоуровневые грядки»).
##  * колоски и куст — вплотную, и одного ряда над ними хватает: ярусы через два ряда воздуха;
##  * дерево — через клетку от другого дерева; вплотную — нет, и причина названа; колосок у ствола — можно;
##  * рассвет и редактор карты сажают по-прежнему просторно (World.plant_denial);
##  * под землёй всё вырастает и даёт урожай; корзина со среднего яруса собирает и верхний, и нижний;
##  * три яруса переживают сохранение и загрузку.

const TIERS: int = 3
const COLS: int = 5
const TIER_H: int = 3

var _x0: int = 0
var _y0: int = 0
var _was: Dictionary = {}
var _mine: Array[Plant] = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	Game.fish_in_scenario = false
	Game._ensure_flora()
	_x0 = World.beacon_cell.x + 30
	_y0 = World.surface[_x0] + 40
	_dig()
	player.global_position = World.cell_to_world(Vector2i(_x0 + COLS, _y0 + 1))
	player.vel = Vector2.ZERO
	await wait(0.2)
	_tiers()
	_trees()
	await _harvest()
	_saved()
	_fill()
	player.invuln = 0.0
	finish()


## Земля под грядкой яруса k (сверху вниз).
func _soil(k: int) -> int:
	return _y0 + 2 + k * TIER_H


## Камера в камне: TIERS полок земли, справа — общий ход в две клетки, ниже — зал под деревья.
func _dig() -> void:
	for x in range(_x0 - 2, _x0 + COLS + 4):
		for y in range(_y0 - 2, _soil(TIERS - 1) + 9):
			var c: Vector2i = Vector2i(x, y)
			if World.machines.has(c):
				remove_machine(c)
			_was[c] = World.get_tile_v(c)
			var inside: bool = x >= _x0 and x < _x0 + COLS + 2 and y >= _y0 and y < _soil(TIERS - 1) + 7
			World.set_tile(x, y, IDs.T.AIR if inside else IDs.T.STONE)
	for k in TIERS:
		for x in range(_x0, _x0 + COLS):
			World.set_tile(x, _soil(k), IDs.T.DIRT)
	for x in range(_x0, _x0 + COLS + 2):
		World.set_tile(x, _soil(TIERS - 1) + 6, IDs.T.DIRT)


func _fill() -> void:
	for p in _mine:
		if is_instance_valid(p):
			p.alive = false
	for c: Vector2i in _was:
		if World.machines.has(c):
			remove_machine(c)
		World.set_tile(c.x, c.y, int(_was[c]))
	Game.workers_waiting.clear()


func _plant(seed_id: int, cell: Vector2i) -> String:
	var n0: int = World.plants.size()
	var why: String = Game.plant_seed(player, seed_id, cell)
	if World.plants.size() > n0:
		_mine.append(World.plants[n0])
	return why


func _tiers() -> void:
	var bad: PackedStringArray = []
	for k in TIERS:
		for i in COLS:
			var why: String = _plant(IDs.I.SEED_BUSH if i == COLS - 1 else IDs.I.WHEAT, Vector2i(_x0 + i, _soil(k) - 1))
			if why != "":
				bad.append("ярус %d, клетка %d: %s" % [k, i, why])
	ok("колоски и куст встали вплотную в %d яруса под землёй" % TIERS, bad.is_empty() and _mine.size() == TIERS * COLS,
			" | ".join(bad))
	ok("в занятую клетку второй раз не посадить", _plant(IDs.I.WHEAT, Vector2i(_x0, _soil(1) - 1)) == "Тут уже растёт — посади рядом")
	ok("рассвет и редактор сажают просторно, как раньше",
			World.plant_denial("wheat", Vector2i(_x0 + COLS - 1, _soil(0) - 1)) != "")


## Зал под грядками: деревья через клетку, вплотную — нет.
func _trees() -> void:
	var y: int = _soil(TIERS - 1) + 5
	ok("яблоня под землёй", _plant(IDs.I.SEED_APPLE, Vector2i(_x0, y)) == "", World.seed_denial("apple", Vector2i(_x0, y)))
	var tight: String = _plant(IDs.I.SEED_APPLE, Vector2i(_x0 + 1, y))
	ok("вплотную дереву тесно, и причина названа", tight == "Дереву тесно: оставь клетку до соседнего дерева", tight)
	ok("через клетку — можно", _plant(IDs.I.SEED_APPLE, Vector2i(_x0 + 2, y)) == "", World.seed_denial("apple", Vector2i(_x0 + 2, y)))
	ok("колосок между стволами — можно", _plant(IDs.I.WHEAT, Vector2i(_x0 + 1, y)) == "")
	World.set_tile(_x0 + 4, y - 2, IDs.T.STONE)
	ok("низкий потолок: дереву нужно место, кусту — нет", World.seed_denial("apple", Vector2i(_x0 + 4, y)) == "Над ростком нужно место"
			and World.seed_denial("bush", Vector2i(_x0 + 4, y)) == "")
	World.set_tile(_x0 + 4, y - 2, IDs.T.AIR)


func _harvest() -> void:
	var longest: float = 0.0
	for p in _mine:
		longest = maxf(longest, float(Plant.info(p.kind)["grow"]))
	Game.game_time += longest + 1.0
	for i in 12:
		Game._tick_flora(15.0)
	var empty: PackedStringArray = []
	for p in _mine:
		if not p.grown() or Game.flora_at(p.index) <= 0:
			empty.append("%s %s" % [p.kind, str(World.world_to_cell(p.global_position))])
	ok("под землёй всё выросло и дало урожай", empty.is_empty(), " | ".join(empty))
	# Корзина в общем ходу у среднего яруса.
	var at: Vector2i = Vector2i(_x0 + COLS, _soil(1) - 1)
	World.set_tile(at.x, at.y + 1, IDs.T.STONE)
	var chest: Chest = put_machine("Chest", at + Vector2i.RIGHT, 0) as Chest
	World.set_tile(at.x + 1, at.y + 1, IDs.T.STONE)
	var basket: WorkBasket = put_machine("Basket", at, 0) as WorkBasket
	if basket == null or chest == null:
		ok("корзина и сундук поставлены", false)
		return
	basket.stamp(player)
	chest.owner_uid = WormPets.uid_of(player)
	var tiers: Dictionary = {}
	for i in 60:
		var n: int = basket._ripe_plant()
		if n < 0:
			break
		var p: Plant = World.plants[n]
		var dy: int = World.world_to_cell(p.global_position).y
		if _mine.has(p) and p.kind != "apple":
			tiers[dy] = int(tiers.get(dy, 0)) + 1
		Game.flora[n] = 0
	var full: bool = true
	for k in TIERS:
		full = full and int(tiers.get(_soil(k), 0)) == COLS
	ok("корзина среднего яруса достаёт до всех трёх", full, str(tiers))
	for i in 12:
		Game._tick_flora(15.0)
	basket.worker = 4
	basket.paid_day = Game.day_number
	var brought: bool = await wait_until(func() -> bool:
		return Stall.chest_count(chest, IDs.I.WHEAT) + Stall.chest_count(chest, IDs.I.FLOWER) > 0, 40.0)
	ok("работник принёс урожай с грядок в сундук", brought, basket.status_line())
	basket.worker = 0


func _saved() -> void:
	var saved: Dictionary = Game.save_state()
	for p in _mine:
		p.alive = false
	Game.load_state(saved)
	var back: int = 0
	for p in _mine:
		if is_instance_valid(p) and p.alive and p.grown():
			back += 1
	ok("ярусы пережили сохранение и загрузку", back == _mine.size(), "%d из %d" % [back, _mine.size()])
