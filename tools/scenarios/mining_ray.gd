extends ScenarioBase
## Копка по лучу (ADR-005 § 3 п. 1): ЛКМ копает первую твёрдую клетку между героем и
## курсором — сквозь стену нельзя. Заодно проверяет World.first_solid_on_ray — в том числе
## сверяет её с честным перебором клеток на тысячах лучей настоящей пещеры — и меряет
## время вызова (10 000 вызовов на отрезке в 6 клеток).

const NONE: Vector2i = Vector2i(-1, -1)

var _hx: int = 0
var _hy: int = 0


func run() -> void:
	await wait(0.3)
	var base: int = stand_in_corridor(0)
	_hx = int(floor(player.global_position.x / float(World.TILE)))
	_hy = base - 1
	await wait(0.3)

	_check_ray_function()
	_check_against_walk()
	await _check_shaft()
	await _check_wall_and_vein()
	await _check_air_gap()
	await _check_corner()
	await _check_out_of_reach()
	_bench()
	finish()


## Чистый коридор: две строки над полом от героя на 9 клеток вправо, мышь отпущена.
func _clear_room() -> void:
	release_mouse(MOUSE_BUTTON_LEFT)
	for dy in [-1, 0]:
		for dx in range(1, 10):
			World.set_tile(_hx + dx, _hy + dy, IDs.T.AIR)
	player.global_position = Vector2(float(_hx * World.TILE) + 8.0, float(_hy * World.TILE) + 5.0)
	player.vel = Vector2.ZERO
	player.mining_progress = 0.0
	player.mining_cell = NONE


func _c(dx: int, dy: int = 0) -> Vector2i:
	return Vector2i(_hx + dx, _hy + dy)


func _check_ray_function() -> void:
	_clear_room()
	var from: Vector2 = World.cell_to_world(_c(0))
	ok("пустой коридор: луч ничего не находит",
			World.first_solid_on_ray(from, World.cell_to_world(_c(6))) == NONE)
	World.set_tile(_hx + 4, _hy, IDs.T.STONE)
	ok("камень на пути: возвращается он",
			World.first_solid_on_ray(from, World.cell_to_world(_c(6))) == _c(4))
	ok("камень за концом отрезка не считается",
			World.first_solid_on_ray(from, World.cell_to_world(_c(3))) == NONE)
	ok("конечная клетка считается",
			World.first_solid_on_ray(from, World.cell_to_world(_c(4))) == _c(4))
	ok("стартовая клетка не проверяется",
			World.first_solid_on_ray(World.cell_to_world(_c(4)), World.cell_to_world(_c(6))) == NONE)
	ok("в обратную сторону — тот же камень",
			World.first_solid_on_ray(World.cell_to_world(_c(8)), from) == _c(4))
	World.set_tile(_hx + 4, _hy, IDs.T.WATER)
	ok("жидкость — пусто", World.first_solid_on_ray(from, World.cell_to_world(_c(6))) == NONE)
	World.set_tile(_hx + 4, _hy, IDs.T.AIR)
	# Диагональ строго через угол: оба соседа по стороне твёрдые — луч не просачивается.
	# Касание только угла — не попадание, поэтому камень на самой диагонали не преграда.
	World.set_tile(_hx + 1, _hy, IDs.T.STONE)
	World.set_tile(_hx, _hy - 1, IDs.T.STONE)
	ok("через угол между двумя твёрдыми луч не проходит",
			World.first_solid_on_ray(from, World.cell_to_world(_c(3, -3))) != NONE)
	World.set_tile(_hx + 1, _hy, IDs.T.AIR)
	World.set_tile(_hx, _hy - 1, IDs.T.AIR)
	World.set_tile(_hx + 1, _hy - 1, IDs.T.STONE)
	ok("камень на самой диагонали — преграда: луч идёт прямо через него",
			World.first_solid_on_ray(from, World.cell_to_world(_c(3, -3))) == _c(1, -1))
	World.set_tile(_hx + 1, _hy - 1, IDs.T.AIR)
	World.set_tile(_hx + 1, _hy, IDs.T.STONE)
	ok("камня сбоку от угла луч только касается — не преграда",
			World.first_solid_on_ray(from, World.cell_to_world(_c(2, -2))) == NONE,
			str(World.first_solid_on_ray(from, World.cell_to_world(_c(2, -2)))))
	World.set_tile(_hx + 1, _hy, IDs.T.AIR)
	# Наклонный луч к точке над самым полом: пол за целью — не преграда.
	var low: Vector2 = World.cell_to_world(_c(3)) + Vector2(6.0, 6.0)
	ok("пол за концом наклонного луча не считается: за клетку цели луч не уходит",
			World.first_solid_on_ray(World.cell_to_world(_c(0, -1)), low) == NONE,
			str(World.first_solid_on_ray(World.cell_to_world(_c(0, -1)), low)))
	# Машины — твёрдые (клетка в World.machines), для видимости фантомов — нет.
	var fake: Node2D = Node2D.new()
	World.machines[_c(3)] = fake
	ok("машина на пути: луч упирается в неё",
			World.first_solid_on_ray(from, World.cell_to_world(_c(6))) == _c(3))
	ok("машины не мешают трассировке видимости (machines_block = false)",
			World.first_solid_on_ray(from, World.cell_to_world(_c(6)), false) == NONE)
	World.machines.erase(_c(3))
	fake.free()


## Сверка с честным перебором: на лучах длиной до 12 клеток в пещере с колоннами и уступами
## World.first_solid_on_ray находит ровно ту клетку, в которую отрезок заходит первой.
func _check_against_walk() -> void:
	_clear_room()
	var rays: RandomNumberGenerator = RandomNumberGenerator.new()
	rays.seed = 5151
	# Своя пещера: каждая третья клетка — камень, вокруг героя пусто.
	var saved: Dictionary = {}
	for dy in range(-13, 14):
		for dx in range(-13, 14):
			var cell: Vector2i = _c(dx, dy)
			if not World.in_bounds(cell.x, cell.y):
				continue
			saved[cell] = World.get_tile_v(cell)
			World.set_tile(cell.x, cell.y, IDs.T.STONE if rays.randf() < 0.3 and maxi(absi(dx), absi(dy)) > 1 else IDs.T.AIR)
	var wrong: int = 0
	var beyond: int = 0
	var hits: int = 0
	var first: String = ""
	var origin: Vector2 = World.cell_to_world(_c(0))
	for i in 4000:
		var from: Vector2 = origin + Vector2(rays.randf_range(-7.9, 7.9), rays.randf_range(-7.9, 7.9))
		var to: Vector2 = from + Vector2.from_angle(rays.randf() * TAU) * rays.randf_range(8.0, 190.0)
		var found: Vector2i = World.first_solid_on_ray(from, to, false)
		var walked: Array = _walk_ray(from, to)
		if found != NONE:
			hits += 1
		if not walked.has(found):
			wrong += 1
			if walked.has(NONE):
				beyond += 1
			if first == "":
				first = "%s → %s: луч %s, перебор %s" % [str(from), str(to), str(found), str(walked)]
	for cell in saved:
		World.set_tile(cell.x, cell.y, int(saved[cell]))
	ok("луч находит ту же клетку, что честный перебор: 4000 лучей в пещере с колоннами", wrong == 0 and hits > 1000,
			"мимо %d, из них за целью %d, попаданий %d; %s" % [wrong, beyond, hits, first])


## Честный перебор: что луч from → to должен найти. Обычно ответ один; клетку, в которую отрезок
## зашёл меньше чем на 0,02 px (чиркнул по углу), можно и назвать, и пропустить.
func _walk_ray(from: Vector2, to: Vector2) -> Array:
	var tile: float = float(World.TILE)
	var a: Vector2i = World.world_to_cell(from)
	var b: Vector2i = World.world_to_cell(to)
	var length: float = from.distance_to(to)
	var visits: Array = []
	for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
			var cell: Vector2i = Vector2i(x, y)
			if cell == a or not World.is_solid_cell(cell):
				continue
			var span: Vector2 = Vector2(0.0, 1.0)
			for axis in 2:
				var step: float = to[axis] - from[axis]
				var near: float = float(cell[axis]) * tile - from[axis]
				if is_zero_approx(step):
					if near > 0.0 or near + tile < 0.0:
						span = Vector2(1.0, 0.0)
					continue
				span.x = maxf(span.x, minf(near / step, (near + tile) / step))
				span.y = minf(span.y, maxf(near / step, (near + tile) / step))
			if span.y > span.x:
				visits.append([span.x, (span.y - span.x) * length, cell])
	visits.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var out: Array = []
	for visit in visits:
		out.append(visit[2])
		if float(visit[1]) >= 0.02:
			return out
	out.append(NONE)
	return out


## Колодец в две клетки шириной: курсор в любом месте открытой клетки стены — копается она, а не
## соседняя. До починки луча здесь промахивался почти каждый второй прицел.
func _check_shaft() -> void:
	_clear_room()
	var saved: Dictionary = {}
	for dy in range(-6, 2):
		for dx in range(-2, 4):
			var cell: Vector2i = _c(dx, dy)
			saved[cell] = World.get_tile_v(cell)
			World.set_tile(cell.x, cell.y, IDs.T.AIR if dy <= 0 and (dx == 0 or dx == 1) else IDs.T.STONE)
	var origin: Vector2 = World.cell_to_world(_c(0))
	var open: int = 0
	var missed: Array = []
	for dx in [-1, 2]:
		for dy in range(-4, 1):
			var cell: Vector2i = _c(dx, dy)
			for ix in 5:
				for iy in 5:
					var cursor: Vector2 = Vector2(cell * World.TILE) + Vector2(1.6 + 3.2 * float(ix), 1.6 + 3.2 * float(iy))
					if cursor.distance_to(origin) > Player.REACH - 8.0 or _walk_ray(origin, cursor)[0] != cell:
						continue
					open += 1
					if player.dig_target(cursor) != cell:
						missed.append([dx, dy, ix, iy])
	ok("колодец: курсор на открытой клетке стены копает её, а не соседнюю", open >= 40 and missed.is_empty(),
			"прицелов %d, мимо %d: %s" % [open, missed.size(), str(missed.slice(0, 4))])
	# То же живой кнопкой: курсор у нижнего края клетки стены тремя рядами выше.
	var target: Vector2i = _c(2, -3)
	var spot: Vector2 = Vector2(target * World.TILE) + Vector2(1.6, 11.2)
	aim(spot)
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(target) == IDs.T.AIR, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("колодец: ЛКМ ломает клетку под курсором, соседи целы", broke
			and World.get_tile_v(target + Vector2i(0, -1)) == IDs.T.STONE and World.get_tile_v(target + Vector2i(0, 1)) == IDs.T.STONE,
			"копается %s, под курсором %s" % [str(player.mining_cell), str(target)])
	for cell in saved:
		World.set_tile(cell.x, cell.y, int(saved[cell]))
	await wait(0.1)


## (а) стена из 2 клеток и жила за ней: курсор на жиле — копается ближняя клетка стены.
func _check_wall_and_vein() -> void:
	_clear_room()
	World.set_tile(_hx + 2, _hy, IDs.T.STONE)
	World.set_tile(_hx + 3, _hy, IDs.T.STONE)
	World.set_tile(_hx + 4, _hy, IDs.T.IRON_ORE)
	aim(World.cell_to_world(_c(4)))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	ok("(а) курсор на жиле за стеной: копается ближняя клетка стены",
			player.mining_cell == _c(2), str(player.mining_cell))
	ok("(а) цель копки подсвечена рамкой (dig_cell)", player.dig_cell == _c(2), str(player.dig_cell))
	ok("(а) жила под курсором помечена красным крестом", player.dig_denied_cell == _c(4),
			str(player.dig_denied_cell))
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(_c(2)) == IDs.T.AIR, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("(а) ближняя клетка сломана", broke)
	ok("(а) вторая клетка стены и жила не тронуты",
			World.get_tile_v(_c(3)) == IDs.T.STONE and World.get_tile_v(_c(4)) == IDs.T.IRON_ORE)


## (б) курсор на клетке через 5 клеток воздуха — копается она.
func _check_air_gap() -> void:
	_clear_room()
	World.set_tile(_hx + 5, _hy, IDs.T.STONE)
	aim(World.cell_to_world(_c(5)))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(_c(5)) == IDs.T.AIR, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("(б) через воздух копается клетка под курсором (5 клеток)", broke)


## (в) курсор «за углом»: выступ на пути луча копается первым.
func _check_corner() -> void:
	_clear_room()
	World.set_tile(_hx + 3, _hy - 1, IDs.T.STONE)
	World.set_tile(_hx + 4, _hy - 1, IDs.T.IRON_ORE)
	aim(World.cell_to_world(_c(4, -1)))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	ok("(в) за углом: цель — выступ, а не клетка под курсором",
			player.mining_cell == _c(3, -1), str(player.mining_cell))
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(_c(3, -1)) == IDs.T.AIR, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("(в) выступ сломан, клетка под курсором цела",
			broke and World.get_tile_v(_c(4, -1)) == IDs.T.IRON_ORE)


## (г) клетка на 7 клеток — за REACH, не копается.
func _check_out_of_reach() -> void:
	_clear_room()
	World.set_tile(_hx + 7, _hy, IDs.T.STONE)
	aim(World.cell_to_world(_c(7)))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.8)
	ok("(г) за радиусом (7 клеток) копка не начинается",
			player.mining_progress == 0.0 and player.dig_cell == NONE, "%.2f %s" % [player.mining_progress, str(player.dig_cell)])
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("(г) клетка цела", World.get_tile_v(_c(7)) == IDs.T.STONE)
	ok("(г) на ней красный крест", player.dig_denied_cell == _c(7))
	var origin := World.cell_to_world(_c(0))
	var far := origin + Vector2.RIGHT * 65000000.0
	ok("курсор за картой не находит недоступный камень", player.dig_target(far) == NONE)
	World.set_tile(_hx + 2, _hy, IDs.T.STONE)
	ok("тот же дальний курсор находит ближнюю стену", player.dig_target(far) == _c(2))


## Замер: 10 000 вызовов на отрезке в 6 клеток (мкс на вызов).
func _bench() -> void:
	_clear_room()
	var from: Vector2 = World.cell_to_world(_c(0))
	var to: Vector2 = World.cell_to_world(_c(6, -1))
	var n: int = 10000
	var t0: int = Time.get_ticks_usec()
	for _i in range(n):
		World.first_solid_on_ray(from, to)
	var us: float = float(Time.get_ticks_usec() - t0) / float(n)
	print("  [замер] first_solid_on_ray: %.2f мкс на вызов (%d вызовов, отрезок 6 клеток)" % [us, n])
	ok("замер: вызов быстрее 200 мкс (запас под нагруженный CI)", us < 200.0, "%.2f мкс" % us)
