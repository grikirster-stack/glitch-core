extends ScenarioBase
## Ночные птицы у построек (docs/adr/0025-bird-feather.md, § 13; Bird._look). Замер 22.12 на трёх мирах: у
## лагеря стая билась под домиком на Большом дереве 40 секунд из 45 и до котика не долетала. Проверки:
##  * у лагеря каждая птица долетает до котика и ныряет;
##  * в чистом поле круг широкий, как раньше, и птицы ныряют;
##  * под навесом без стен — долетают и ныряют;
##  * котик закрылся в комнате: внутрь не лезут и не ныряют, кружат над крышей; открыл стену — прилетают;
##  * в колодец глубже двух клеток не ныряют, как и раньше;
##  * птица, запертая в каморке, вылетает, когда её откроют;
##  * стая не появляется в пещере под горой: только над поверхностью;
##  * на рассвете улетают и из-под навеса.
## Лагерь — настоящий, остальное — на ровной площадке у верхушки холма.

const FLOCK := 777
## Площадка: столько клеток в каждую сторону от котика и столько рядов неба над ней.
const SIDE := 26
const SKY := 24
## Комната: половина ширины внутри и высота, клеток.
const ROOM_HALF := 6
const ROOM_H := 5
## Птица рядом с котиком, px: нырок целит до 30 px от него и кончается за 10 px до цели, а лапа достаёт
## на 90 px.
const NEAR := 40.0

var _cx: int
var _floor: int


func run() -> void:
	await wait(0.3)
	player.invuln = 1.0e9
	var time0: float = Game.time_of_day
	await _camp()
	_plateau()
	await _open()
	await _awning()
	await _room()
	await _shaft()
	await _cage()
	_spawn()
	await _dawn()
	Game.time_of_day = time0
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРОВЕРКИ

func _camp() -> void:
	var x: int = World.W / 2
	await _stand(Vector2i(x, World.surface[x] - 1))
	var dived: Callable = _dived.bind(2.0)
	var seen: Array = await _watch(Game.spawn_bird_flock(FLOCK), 40.0, dived)
	ok("у лагеря каждая птица ныряет к котику не один раз", dived.call(seen), _brief(seen))


func _open() -> void:
	await _stand(Vector2i(_cx, _floor - 1))
	var wide: Callable = func(seen: Array) -> bool: return _dived(seen, 1.0) and _least(seen, "wide") >= 12.0
	var seen: Array = await _watch(Game.spawn_bird_flock(FLOCK), 25.0, wide)
	ok("в чистом поле круг широкий, и каждая птица ныряет", wide.call(seen), _brief(seen))


func _awning() -> void:
	_build(true, false)
	await _stand(Vector2i(_cx, _floor - 1))
	var dived: Callable = _dived.bind(1.0)
	var seen: Array = await _watch(Game.spawn_bird_flock(FLOCK), 30.0, dived)
	ok("под навесом без стен каждая птица долетает до котика и ныряет", dived.call(seen), _brief(seen))


func _room() -> void:
	_build(true, true)
	await _stand(Vector2i(_cx, _floor - 1))
	var flock: Array = Game.spawn_bird_flock(FLOCK)
	await wait(4.0)
	var roof: float = float((_floor - ROOM_H - 1) * World.TILE)
	var seen: Array = await _watch(flock, 12.0)
	ok("котик в закрытой комнате: птицы не ныряют и кружат над крышей", _most(seen, "dives") <= 0.0
			and _most(seen, "low") < roof and _least(seen, "wide") >= 6.0, _brief(seen))
	for y in range(_floor - 2, _floor):
		World.set_tile(_cx + ROOM_HALF + 1, y, IDs.T.AIR)
	var dived: Callable = _dived.bind(1.0)
	seen = await _watch(flock, 30.0, dived)
	ok("открыл стену — прилетели все", dived.call(seen), _brief(seen))


func _shaft() -> void:
	_build(false, false)
	for y in range(_floor, _floor + 8):
		for x in range(_cx - 2, _cx + 3):
			World.set_tile(x, y, IDs.T.AIR if absi(x - _cx) <= 1 else IDs.T.STONE)
	World.set_tile(_cx, _floor + 8, IDs.T.STONE)
	await _stand(Vector2i(_cx, _floor + 7))
	var seen: Array = await _watch(Game.spawn_bird_flock(FLOCK), 10.0)
	ok("в колодец глубиной 8 клеток не ныряют: кружат наверху", _most(seen, "dives") <= 0.0
			and _most(seen, "low") < float((_floor + 1) * World.TILE) and _least(seen, "wide") >= 6.0, _brief(seen))
	for y in range(_floor, _floor + 8):
		for x in range(_cx - 1, _cx + 2):
			World.set_tile(x, y, IDs.T.STONE)


func _cage() -> void:
	await _stand(Vector2i(_cx, _floor - 1))
	var mid := Vector2i(_cx + 12, _floor - 9)
	for y in range(mid.y - 2, mid.y + 3):
		for x in range(mid.x - 2, mid.x + 3):
			World.set_tile(x, y, IDs.T.STONE if maxi(absi(x - mid.x), absi(y - mid.y)) == 2 else IDs.T.AIR)
	var bird: Bird = Bird.create(World.cell_to_world(mid), 5)
	World.add_world_node(bird)
	var seen: Array = await _watch([bird], 5.0)
	var shut: bool = maxi(absi(World.world_to_cell(bird.global_position).x - mid.x),
			absi(World.world_to_cell(bird.global_position).y - mid.y)) <= 1
	World.set_tile(mid.x - 2, mid.y, IDs.T.AIR)
	var dived: Callable = _dived.bind(1.0)
	seen = await _watch([bird], 30.0, dived)
	ok("запертая птица ждёт в каморке, а открыли — прилетает к котику", shut and dived.call(seen), _brief(seen))
	for y in range(mid.y - 2, mid.y + 3):
		for x in range(mid.x - 2, mid.x + 3):
			World.set_tile(x, y, IDs.T.AIR)


func _spawn() -> void:
	for y in range(_floor + 3, _floor + 6):
		for x in range(_cx - 3, _cx + 4):
			World.set_tile(x, y, IDs.T.AIR)
	var at: Vector2 = Bird.clear_spawn_position(World.cell_to_world(Vector2i(_cx, _floor + 4)))
	ok("над пещерой птица появляется в небе, а не в ней", at.y < float(_floor * World.TILE)
			and not World.rect_solid(Rect2(at - Bird.SIZE * 0.5, Bird.SIZE), true), str(World.world_to_cell(at) - Vector2i(_cx, _floor)))


func _dawn() -> void:
	_build(true, false)
	await _stand(Vector2i(_cx, _floor - 1))
	await _watch(Game.spawn_bird_flock(FLOCK), 8.0)
	Game.time_of_day = 0.3
	var gone: bool = await wait_until(func() -> bool: return get_tree().get_nodes_in_group("bird").is_empty(), 15.0)
	ok("на рассвете улетают и из-под навеса", gone)
	_build(false, false)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Ровная площадка у самой высокой точки холма в стороне от лагеря и от деревни: у котика под ногами —
## поверхность мира, вокруг — чистое небо.
func _plateau() -> void:
	var dir: int = -1 if World.village_cell.x > World.W / 2 else 1
	_cx = World.W / 2 + dir * 80
	for step in range(80, 140):
		var x: int = World.W / 2 + dir * step
		if World.surface[x] < World.surface[_cx]:
			_cx = x
	_floor = World.surface[_cx]
	for x in range(_cx - SIDE, _cx + SIDE + 1):
		for y in range(maxi(1, _floor - SKY), _floor):
			World.set_tile(x, y, IDs.T.AIR)
		for y in range(_floor, maxi(_floor, World.surface[x]) + 1):
			World.set_tile(x, y, IDs.T.STONE)


## Навес над котиком и стены под ним. Нет — убрать.
func _build(roof: bool, walls: bool) -> void:
	var edge: int = ROOM_HALF + 1
	for x in range(_cx - edge, _cx + edge + 1):
		for y in range(_floor - ROOM_H - 1, _floor):
			var solid: bool = roof if y == _floor - ROOM_H - 1 else walls and absi(x - _cx) == edge
			World.set_tile(x, y, IDs.T.STONE if solid else IDs.T.AIR)


## Котик в клетке cell, новая ночь, прежняя стая убрана.
func _stand(cell: Vector2i) -> void:
	for b in get_tree().get_nodes_in_group("bird"):
		b.queue_free()
	Game.time_of_day = Balance.NIGHT_START + 0.02
	stand_at_cell(cell)
	player.vel = Vector2.ZERO
	await wait(0.5)


## Смотреть за стаей не дольше secs секунд; enough(seen) — увидели, что хотели, дальше не ждём. На птицу:
## near — ближе всего к котику, px; dives — нырков; low — самая низкая точка, px; wide — ширина полёта, клеток.
func _watch(flock: Array, secs: float, enough: Callable = Callable()) -> Array:
	var seen: Array = []
	for b in flock:
		seen.append({"near": INF, "dives": 0.0, "low": -INF, "wide": 0.0, "from": INF, "to": -INF, "state": -1})
	var till: float = now() + secs
	while now() < till:
		await await_frame()
		for i in flock.size():
			if not is_instance_valid(flock[i]):
				continue
			var bird: Bird = flock[i]
			var at: Vector2 = bird.global_position
			var row: Dictionary = seen[i]
			row["near"] = minf(row["near"], at.distance_to(player.global_position))
			row["low"] = maxf(row["low"], at.y)
			row["from"] = minf(row["from"], at.x)
			row["to"] = maxf(row["to"], at.x)
			row["wide"] = (float(row["to"]) - float(row["from"])) / float(World.TILE)
			if bird.state == Bird.St.SWOOP and int(row["state"]) != Bird.St.SWOOP:
				row["dives"] = float(row["dives"]) + 1.0
			row["state"] = bird.state
		if enough.is_valid() and enough.call(seen):
			break
	return seen


## Каждая птица нырнула не меньше times раз и побывала рядом с котиком.
func _dived(seen: Array, times: float) -> bool:
	return _least(seen, "dives") >= times and _most(seen, "near") <= NEAR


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
		parts.append("%.0f px, нырков %d, круг %.0f кл, низ %+.1f кл" % [row["near"], int(row["dives"]), row["wide"],
				float(row["low"]) / float(World.TILE) - float(_floor)])
	return " | ".join(parts)
