extends ScenarioBase
## Котики-ниндзя видят героя (docs/cats.md, «Враги-котики»; NinjaCat._look, _sight_spot). Замер 22.12 на
## трёх мирах: на лугу бросали звёздочки 35 ниндзя из 54, а у лагеря — 1 из 6: остальные всю ночь
## топтались под обрывом или за бугром. Проверки:
##  * у лагеря бросает каждый;
##  * герой над обрывом, ниндзя внизу — дымовой шаг туда, откуда видно (клиенту — флагом дыма), двое
##    не встают в одну точку;
##  * между ними камень в одну клетку — звёздочка летит в голову и ранит, а отбитая возвращается поверх
##    камня и расколдовывает;
##  * под холмом пещера — отряд появляется на холме, а не в ней;
##  * укрытие: закрытый дом, шахта, двор за стеной в четыре клетки, высокая постройка — не бросают и
##    внутрь не попадают; открыл дверь или стена в три клетки — бросают.
## Лагерь — настоящий, остальное — на ровной площадке в стороне от него.

const SQUAD := 321
## Площадка: столько клеток в каждую сторону от героя и столько рядов неба над ней.
const SIDE := 34
const SKY := 16
## Комната и двор: половина ширины внутри; высота комнаты, клеток.
const HALF := 6
const ROOM_H := 5
## Обрыв: где он начинается, клеток от героя, и на сколько клеток вниз.
const CLIFF_AT := 5
const CLIFF := 6
## Столько секунд смотрим на укрытие: за это время каждый ниндзя дважды искал, откуда видно героя.
const HIDE := 10.0

var _cx: int
var _floor: int
var _surface: PackedInt32Array


func run() -> void:
	await wait(0.3)
	player.invuln = 1.0e9
	Game.mobs_in_scenario = false
	Game.fish_in_scenario = false
	var time0: float = Game.time_of_day
	await _camp()
	_surface = World.surface.duplicate()
	_plateau()
	await _cliff()
	await _stone()
	await _cave()
	await _room()
	await _yard()
	await _shaft()
	await _tower()
	World.surface = _surface
	_clear()
	Game.time_of_day = time0
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРОВЕРКИ

func _camp() -> void:
	var x: int = World.W / 2
	await _stand(Vector2i(x, World.surface[x] - 1))
	var threw: Callable = _threw.bind(2)
	var seen: Array = await _watch(Game.spawn_ninja_squad(SQUAD), 25.0, threw)
	ok("у лагеря бросает каждый ниндзя, и не один раз", threw.call(seen), _brief(seen))


func _cliff() -> void:
	_ground(CLIFF_AT, SIDE, CLIFF)
	await _stand(Vector2i(_cx, _floor - 1))
	var threw: Callable = _threw.bind(1)
	var squad: Array = _squad(CLIFF_AT + 6)
	var seen: Array = await _watch(squad, 14.0, threw)
	ok("герой над обрывом: каждый шагнул дымом туда, откуда видно, и бросил", threw.call(seen)
			and _least(seen, "steps") >= 1, _brief(seen))
	ok("клиенту этот шаг виден как дым, а не как пробежка", _least(seen, "smoke") >= 1, _brief(seen))
	ok("двое не встали в одну точку", absf(squad[0].global_position.x - squad[1].global_position.x) >= NinjaCat.ELBOW,
			"%.0f px" % absf(squad[0].global_position.x - squad[1].global_position.x))
	_ground(CLIFF_AT, SIDE, 0)


func _stone() -> void:
	World.set_tile(_cx + 3, _floor - 1, IDs.T.STONE)
	await _stand(Vector2i(_cx, _floor - 1))
	var ninja: NinjaCat = _squad(9, 1)[0]
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var steps0: int = ninja.sight_steps
	var hit: bool = await wait_until(func() -> bool: return player.hp <= Player.MAX_HP - Balance.SHURIKEN_DMG + 0.01, 10.0)
	player.invuln = 1.0e9
	ok("за камнем в одну клетку видна голова: звёздочка ранит, никуда шагать не нужно", hit
			and ninja.sight_steps == steps0, "%.0f HP" % player.hp)
	var freed: int = Game.ninjas_freed
	var back: bool = await wait_until(func() -> bool:
		for s in get_tree().get_nodes_in_group("shuriken"):
			var star: Shuriken = s as Shuriken
			if not star.reflected and star.stuck <= 0.0 and star.global_position.distance_to(player.global_position) < 24.0:
				star.reflect(player)
		return Game.ninjas_freed > freed, 12.0)
	ok("отбитая вернулась поверх камня — котик расколдован", back)
	World.set_tile(_cx + 3, _floor - 1, IDs.T.AIR)


func _cave() -> void:
	for side in [-1, 1]:
		for d in range(15, SIDE):
			var x: int = _cx + side * d
			for up in range(1, 10):
				World.set_tile(x, _floor - up, IDs.T.AIR if up <= 3 and d > 16 and d < SIDE - 2 else IDs.T.STONE)
			World.surface[x] = _floor - 9
	await _stand(Vector2i(_cx, _floor - 1))
	var squad: Array = Game.spawn_ninja_squad(SQUAD)
	var above: bool = squad.size() >= Balance.NINJA_SQUAD
	for n in squad:
		above = above and n.global_position.y < float((_floor - 9) * World.TILE)
	ok("под холмом пещера — отряд появился на холме", above, str(squad.map(func(n) -> Vector2i:
		return World.world_to_cell(n.global_position) - Vector2i(_cx, _floor))))
	for side in [-1, 1]:
		for d in range(15, SIDE):
			for up in range(1, 10):
				World.set_tile(_cx + side * d, _floor - up, IDs.T.AIR)
			World.surface[_cx + side * d] = _floor


func _room() -> void:
	_build(ROOM_H, true)
	await _stand(Vector2i(_cx, _floor - 1))
	var squad: Array = _squad(HALF + 5)
	var seen: Array = await _watch(squad, HIDE)
	ok("в закрытом доме не достанут: не бросают и внутрь не попадают", _safe(seen), _brief(seen))
	for y in range(_floor - 2, _floor):
		World.set_tile(_cx + HALF + 1, y, IDs.T.AIR)
	var threw: Callable = func(rows: Array) -> bool: return _most(rows, "throws") >= 1
	seen = await _watch(squad, 14.0, threw)
	ok("открыл дверь — видят и бросают", threw.call(seen), _brief(seen))
	_build(0, false)


func _yard() -> void:
	_build(4, false)
	await _stand(Vector2i(_cx, _floor - 1))
	var seen: Array = await _watch(_squad(HALF + 5), HIDE)
	ok("двор за стеной в четыре клетки — укрытие и без крыши", _safe(seen), _brief(seen))
	_build(0, false)
	_build(3, false)
	await _stand(Vector2i(_cx, _floor - 1))
	var threw: Callable = _threw.bind(1)
	seen = await _watch(_squad(HALF + 5), 16.0, threw)
	ok("стена в три клетки не спасает: бросают оба", threw.call(seen), _brief(seen))
	_build(0, false)


func _shaft() -> void:
	for y in range(_floor, _floor + 8):
		for x in range(_cx - 2, _cx + 3):
			World.set_tile(x, y, IDs.T.AIR if absi(x - _cx) <= 1 else IDs.T.STONE)
	for x in range(_cx - 1, _cx + 2):
		World.set_tile(x, _floor + 8, IDs.T.STONE)
	await _stand(Vector2i(_cx, _floor + 7))
	var seen: Array = await _watch(_squad(9), HIDE)
	ok("в шахте не достанут", _most(seen, "throws") <= 0 and _most(seen, "steps") <= 0, _brief(seen))
	for y in range(_floor, _floor + 8):
		for x in range(_cx - 1, _cx + 2):
			World.set_tile(x, y, IDs.T.STONE)


func _tower() -> void:
	for x in range(_cx - 12, _cx + 13):
		World.set_tile(x, _floor - 7, IDs.T.STONE)
	await _stand(Vector2i(_cx, _floor - 8))
	var seen: Array = await _watch(_squad(14), HIDE)
	ok("на высокую постройку дымом не встают", _most(seen, "throws") <= 0 and _most(seen, "steps") <= 0
			and _least(seen, "top") > float((_floor - 7) * World.TILE), _brief(seen))
	for x in range(_cx - 12, _cx + 13):
		World.set_tile(x, _floor - 7, IDs.T.AIR)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Ровная площадка из камня в стороне от лагеря и от деревни: природная земля под ней — вровень с полом.
## Рядом бывает озеро, а в воду ниндзя дымом не шагает: по краям — плотины, и камень кладём не в
## воду, а в вычерпанную клетку, иначе он вытеснит её на площадку.
func _plateau() -> void:
	var dir: int = -1 if World.village_cell.x > World.W / 2 else 1
	_cx = World.W / 2 + dir * 110
	_floor = World.surface[_cx]
	for x in range(_cx - SIDE, _cx + SIDE + 1):
		for y in range(maxi(1, mini(_floor, World.surface[x]) - SKY), _floor):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(_floor, maxi(_floor + 9, World.surface[x]) + 1):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_tile(x, y, IDs.T.STONE)
		World.surface[x] = _floor
	for x in [_cx - SIDE - 1, _cx + SIDE + 1]:
		for y in range(_floor - SKY, _floor + 9):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_tile(x, y, IDs.T.STONE)


## Опустить землю справа от героя на deep клеток: от клетки from до клетки to. 0 — вернуть.
func _ground(from: int, to: int, deep: int) -> void:
	for x in range(_cx + from, _cx + to + 1):
		for y in range(_floor, _floor + CLIFF):
			World.set_tile(x, y, IDs.T.AIR if y < _floor + deep else IDs.T.STONE)
		World.surface[x] = _floor + deep


## Стены в high клеток по обе стороны от героя и крыша над ними. 0 — убрать.
func _build(high: int, roof: bool) -> void:
	for x in range(_cx - HALF - 1, _cx + HALF + 2):
		for up in range(1, ROOM_H + 2):
			var wall: bool = absi(x - _cx) == HALF + 1 and up <= high
			World.set_tile(x, _floor - up, IDs.T.STONE if wall or (roof and up == high + 1) else IDs.T.AIR)


## Отряд из n ниндзя справа от героя: первый — в dx клетках.
func _squad(dx: int, n: int = 2) -> Array:
	var out: Array = []
	for i in n:
		var ninja: NinjaCat = NinjaCat.create(Vector2.ZERO, SQUAD + i)
		ninja.position = ninja._stand_at(player.global_position.x + float((dx + i * 2) * World.TILE), player.global_position.y, true)
		World.add_world_node(ninja)
		out.append(ninja)
	return out


func _clear() -> void:
	for group in ["cat_mob", "shuriken"]:
		for node in get_tree().get_nodes_in_group(group):
			node.free()


## Герой в клетке cell, новая ночь, прежний отряд убран.
func _stand(cell: Vector2i) -> void:
	_clear()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	stand_at_cell(cell)
	player.vel = Vector2.ZERO
	await wait(0.4)


## Смотреть за отрядом не дольше secs секунд; enough(seen) — увидели, что хотели, дальше не ждём. На ниндзя:
## throws — бросков; steps — шагов туда, откуда видно; smoke — из них с флагом дыма; inside — кадров
## между стенами комнаты; top — как высоко побывал, px.
func _watch(squad: Array, secs: float, enough: Callable = Callable()) -> Array:
	var seen: Array = []
	for n in squad:
		seen.append({"throws": 0, "steps": 0, "smoke": 0, "inside": 0, "top": INF, "state": n.state, "was": n.sight_steps})
	var till: float = now() + secs
	while now() < till:
		await await_frame()
		for i in squad.size():
			if not is_instance_valid(squad[i]):
				continue
			var ninja: NinjaCat = squad[i]
			var row: Dictionary = seen[i]
			if ninja.state == NinjaCat.St.RUN and int(row["state"]) == NinjaCat.St.WINDUP:
				row["throws"] += 1
			row["state"] = ninja.state
			if ninja.sight_steps != int(row["was"]):
				row["was"] = ninja.sight_steps
				row["steps"] += 1
				row["smoke"] += 1 if (ninja.flags & CatMob.F_SMOKE) != 0 else 0
			var cell: Vector2i = World.world_to_cell(ninja.global_position)
			if absi(cell.x - _cx) <= HALF and cell.y < _floor:
				row["inside"] += 1
			row["top"] = minf(row["top"], ninja.global_position.y)
		if enough.is_valid() and enough.call(seen):
			break
	return seen


## Каждый бросил не меньше times раз.
func _threw(seen: Array, times: int) -> bool:
	return seen.size() >= Balance.NINJA_SQUAD and _least(seen, "throws") >= times


## Герой в укрытии: никто не бросил, не шагнул и не оказался внутри.
func _safe(seen: Array) -> bool:
	return _most(seen, "throws") <= 0 and _most(seen, "steps") <= 0 and _most(seen, "inside") <= 0


func _least(seen: Array, key: String) -> float:
	var out: float = INF
	for row in seen:
		out = minf(out, float(row[key]))
	return out


func _most(seen: Array, key: String) -> float:
	var out: float = -INF
	for row in seen:
		out = maxf(out, float(row[key]))
	return out


func _brief(seen: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for row in seen:
		parts.append("бросков %d, шагов %d (дым %d), внутри %d" % [row["throws"], row["steps"], row["smoke"], row["inside"]])
	return " | ".join(parts)
