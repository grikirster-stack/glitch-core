extends ScenarioBase
## Кого гонят — тот убегает (#1516): тень от сирены, сторожа, Мура, взрыва и плюха бежит прочь, а не
## мечется на месте. Замер на трёх мирах: на настоящей поверхности сирена уводила её на 7–8 клеток
## вместо 50–60 — цель она искала в своём ряду клеток и застревала у первой ступеньки; у двух фонарей
## не отходила вовсе — тёмную клетку искала и та, что света не боится; а тень с рыбками пряталась от
## погони на дне пруда, где капля плюха гаснет. Зал вырублен в камне и от мира не зависит. Проверки:
##  * два фонаря впереди её не держат;
##  * ступеньки в одну и две клетки перепрыгивает, с обрыва сбегает;
##  * стена рядом — разворачивается один раз и пробегает мимо сирены; далеко от сирены — ждёт у стены;
##  * в кармане без выхода стоит, а не мечется;
##  * в пруд глубже одной клетки и в яму, из которой не выпрыгнуть, не лезет: разворачивается у края;
##  * тень с рыбками не лезет в пруд ни от героя, ни гуляя сама по себе.

const HALL_W := 130
const HALL_H := 14
const DEEP := 7
## Столько клеток убегает по ровному за секунду, самое меньшее (ход 132 px/с — 8,2 клетки).
const PACE := 6.5
const SIREN_DX := -3
const HERO_SPEED := 160.0

var _left: int
var _floor: int


func run() -> void:
	player.invuln = 1.0e9
	var time0: float = Game.time_of_day
	Game.farm.clear()
	_left = World.W / 2 + 60
	var top: int = 0
	for x in range(_left, _left + HALL_W):
		top = maxi(top, World.surface[x])
	_floor = top + 40
	await _runs()
	await _turns()
	await _thief()
	await _clear()
	Game.time_of_day = time0
	clear_input()
	finish()


## Ничто не держит: темно, фонари, холмы — уходит далеко и без разворотов.
func _runs() -> void:
	_shape([], [8, 10])
	var got: Dictionary = await _flee(5.0)
	ok("два фонаря впереди тень не держат: за 5 секунд ушла на %d клеток" % got["dx"],
			got["dx"] >= int(5.0 * PACE) and got["flips"] <= 1, str(got))
	_shape([[6, 10, 1], [10, 16, 3], [22, 28, 2], [28, 32, 1]])
	got = await _flee(5.0)
	ok("холмы: ступеньки в одну и две клетки перепрыгивает, с обрыва сбегает — ушла на %d клеток" % got["dx"],
			got["dx"] >= int(5.0 * PACE) and got["flips"] <= 1, str(got))


## Бежать некуда: рядом с сиреной разворачивается и пробегает мимо, далеко — ждёт.
func _turns() -> void:
	_shape([[6, 8, 7]])
	var got: Dictionary = await _flee(5.0)
	ok("стена рядом: разворачивается один раз и пробегает мимо сирены на другую сторону",
			got["dx"] <= -15 and got["flips"] <= 2, str(got))
	_shape([[22, 24, 7]])
	got = await _flee(5.0)
	ok("стена далеко от сирены: ждёт у стены, обратно не бежит", got["dx"] >= 18 and got["flips"] <= 1, str(got))
	_shape([[-4, -2, 7], [3, 5, 7]])
	got = await _flee(4.0, SIREN_DX - 4)
	ok("карман в пять клеток: стоит, а не мечется от стены к стене", got["flips"] <= 2, str(got))
	_shape([[6, 14, -3, true]])
	got = await _flee(5.0)
	ok("пруд глубиной три клетки: в воду не лезет, пробегает мимо сирены",
			got["wet"] <= 0.0 and got["dx"] <= -15, str(got))
	_shape([[6, 10, -6]])
	got = await _flee(5.0)
	ok("яма, из которой не выпрыгнуть: разворачивается у края", got["low"] <= 0 and got["dx"] <= -15, str(got))


## Тень с рыбками: от героя бежит посуху, а оставшись одна, с островка в воду не сходит.
func _thief() -> void:
	_shape([[6, 14, -3, true]])
	var got: Dictionary = await _flee(5.0, SIREN_DX, true)
	ok("тень с рыбками убегает от героя посуху: в пруду её не спрятать", got["wet"] <= 0.0 and absi(got["dx"]) >= 15, str(got))
	_shape([[-10, -4, -3, true], [5, 11, -3, true]])
	got = await _flee(8.0, -40, true)
	ok("тень с рыбками гуляет между прудами и в воду не сходит", got["wet"] <= 0.0 and got["walk"] >= 1.0, str(got))


func _clear() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	await wait(0.1)


## Зал заново: ровный пол, на нём участки [от, до, высота, вода?] в клетках от места тени. Высота меньше
## нуля — яма или пруд. lamps — светящиеся кристаллы в трёх клетках над полом.
func _shape(parts: Array, lamps: Array = []) -> void:
	for x in range(_left - 1, _left + HALL_W + 1):
		var rise: int = 0
		var wet: bool = false
		for part in parts:
			var dx: int = x - _left - HALL_W / 2
			if dx >= int(part[0]) and dx < int(part[1]):
				rise = int(part[2])
				wet = part.size() > 3
		for y in range(_floor - HALL_H - 1, _floor + DEEP):
			var wall: bool = x < _left or x >= _left + HALL_W or y < _floor - HALL_H or y >= _floor - rise
			if DB.is_liquid(World.get_tile(x, y)):
				World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.STONE if wall else IDs.T.AIR)
			if wet and not wall and y >= _floor:
				World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	for dx in lamps:
		World.set_tile(_left + HALL_W / 2 + int(dx), _floor - 4, IDs.T.LIGHT_CRYSTAL)


## Тень на середине зала, гонят её с from_dx: сирена (force_flee) или, если у неё рыбки, сам герой — он
## летит за ней поверху, как птичка. Отдаёт, на сколько клеток она ушла (dx) и сколько прошла (walk),
## сколько раз развернулась, сколько секунд была в воде и на сколько клеток опускалась ниже пола.
func _flee(secs: float, from_dx: int = SIREN_DX, fish: bool = false) -> Dictionary:
	await _clear()
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	var mid := Vector2i(_left + HALL_W / 2, _floor - 1)
	var from: Vector2 = World.cell_to_world(mid + Vector2i(from_dx, 0))
	player.global_position = from if fish else World.cell_to_world(Vector2i(_left + 3, _floor - 1))
	player.vel = Vector2.ZERO
	var shade: Phantom = spawn_phantom_at(World.cell_to_world(mid), "shade") as Phantom
	var out: Dictionary = {"dx": 0, "flips": 0, "wet": 0.0, "low": 0, "walk": 0.0}
	if shade == null:
		return out
	if fish:
		shade.loot_fish = Balance.SHADE_FISH_CARRY
	else:
		await wait(0.2)
		shade.force_flee(secs, from)
	var t0: float = now()
	var side: int = 0
	while now() - t0 < secs:
		await await_frame()
		if not is_instance_valid(shade):
			out["gone"] = true
			return out
		if fish and from_dx == SIREN_DX:
			player.global_position = Vector2(move_toward(player.global_position.x, shade.global_position.x,
					HERO_SPEED * get_physics_process_delta_time()), from.y - 48.0)
			player.vel = Vector2.ZERO
		var c: Vector2i = World.world_to_cell(shade.global_position)
		if DB.is_liquid(World.get_tile_v(c)):
			out["wet"] = float(out["wet"]) + get_physics_process_delta_time()
		out["low"] = maxi(int(out["low"]), c.y - mid.y)
		out["dx"] = c.x - mid.x
		out["walk"] = float(out["walk"]) + absf(shade.vel.x) * get_physics_process_delta_time() / float(World.TILE)
		var side_now: int = signi(int(shade.vel.x))
		if side_now != 0 and side != 0 and side_now != side:
			out["flips"] = int(out["flips"]) + 1
		if side_now != 0:
			side = side_now
	return out
