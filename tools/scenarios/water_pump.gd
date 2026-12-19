extends ScenarioBase
## Насос из озера и цена постоянных потоков (#1553). Только стенд: никакого
## предмета, сохранения или новой генерации. Работаем с обычной очередью воды.

const WIDTH: int = 48
const SHORT_WIDTH: int = 12
const PITCH: int = 60
const CHANNELS: int = 4
const TICKS_PER_SECOND: int = 20
const WARMUP_TICKS: int = 5 * TICKS_PER_SECOND
const SAMPLE_TICKS: int = 12 * TICKS_PER_SECOND
const DRAIN_RATE: int = 16


class Course:
	var intake_box: Rect2i
	var channel: Rect2i
	var intake: Vector2i
	var outlet: Vector2i
	var drain: Vector2i
	var sent: int = 0
	var drained: int = 0


var _restore_process: bool = false
var _courses: Array[Course] = []


func run() -> void:
	# Сценарий явно задаёт 20 шагов/игровую секунду. Замеряем сам расчёт,
	# а не скорость виртуальных часов --fixed-fps или отрисовку игры.
	await wait(0.2)
	_restore_process = World.is_processing()
	World.set_process(false)
	for i in range(80):
		if World.fluid_pending() == 0:
			break
		World._fluid_tick()
	_lake()
	for i in CHANNELS:
		_courses.append(_build_course(280 + PITCH * i))
	await _measure("без потока", 0, 0, false)
	await _measure("насосы", 1, 4, false)
	await _measure("насосы", 1, 8, false)
	await _measure("насосы", 2, 8, false)
	await _measure("насосы", 4, 8, false)
	await _measure("насосы", 4, 4, false)
	await _measure("входы со стоками", 1, 8, true)
	await _measure("входы со стоками", 4, 8, true)
	# Проверить более короткое русло при тех же входе, запасе и стоке.
	_fixture_reset()
	_courses[0] = _build_course(_courses[0].channel.position.x, SHORT_WIDTH)
	await _measure("короткое русло", 1, 4, false)
	_restore_world()
	finish()


func _exit_tree() -> void:
	_restore_world()


func _restore_world() -> void:
	if _restore_process and is_instance_valid(World):
		World.set_process(true)
	_restore_process = false


func _lake() -> void:
	var lake: Array = []
	for candidate in World.lakes:
		# Генератор создаёт дикие озёра шириной 14–22; у двора у лагеря пять полей.
		if candidate.size() == 4 and int(candidate[1]) >= 14:
			lake = candidate
			break
	ok("на сиде есть озеро из генератора", not lake.is_empty())
	if lake.is_empty():
		return
	var left: int = int(lake[0])
	var width: int = int(lake[1])
	var top: int = int(lake[2])
	var depth: int = int(lake[3])
	var bounds: Rect2i = Rect2i(left - 1, top - 1, width + 2, depth + 2)
	var intake: Vector2i = Vector2i(left + floori(float(width) * 0.5), top + depth - 1)
	var tank: Rect2i = Rect2i(intake.x - 2, top - 8, 5, 3)
	var outlet: Vector2i = tank.position + Vector2i(2, 0)
	_box(tank)
	var before: int = _volume(bounds)
	ok("забор под водой, выход выше озера", World.fluid_level(intake) > 0 and outlet.y < top,
			"озеро %s, забор %s, выход %s" % [str(lake), str(intake), str(outlet)])
	World.set_tile(outlet.x, outlet.y, IDs.T.STONE)
	ok("перекрытый выход: ноль переноса, озеро не теряет воду",
			_transfer(intake, outlet, 8) == 0 and _volume(bounds) == before)
	World.set_tile(outlet.x, outlet.y, IDs.T.AIR)
	World.set_fluid(outlet, World.FLUID_MAX)
	ok("полный выход: забор не расходуется", _transfer(intake, outlet, 8) == 0
			and _volume(bounds) == before and World.fluid_level(outlet) == World.FLUID_MAX)
	World.set_fluid(outlet, 0)
	ok("сухой забор: выход не создаёт воду", _transfer(Vector2i(intake.x, top - 1), outlet, 8) == 0
			and _volume(tank) == 0)
	var moved: int = 0
	for tick in 80:
		var portions: int = _quota(tick, 8)
		if portions > 0:
			moved += _transfer(intake, outlet, portions)
		World._fluid_tick()
	var lost: int = before - _volume(bounds)
	var received: int = _volume(tank)
	ok("насос поднял воду из озера, количество совпало с обеих сторон",
			moved > 0 and lost == moved and received == moved,
			"ушло %d, принято %d, перенесено %d порций" % [lost, received, moved])


## Одна двусторонняя операция. Пока не знаем, сколько помещается на выходе,
## ничего не меняем в заборе. Остаток задания не копим и воду не создаём.
func _transfer(intake: Vector2i, outlet: Vector2i, limit: int) -> int:
	if intake == outlet or not _allows_water(outlet):
		return 0
	var available: int = World.fluid_level(intake)
	var level: int = World.fluid_level(outlet)
	var moved: int = mini(limit, mini(available, World.FLUID_MAX - level))
	if moved > 0:
		World.set_fluid(intake, available - moved)
		World.set_fluid(outlet, level + moved)
	return moved


func _allows_water(cell: Vector2i) -> bool:
	if not World.in_bounds(cell.x, cell.y):
		return false
	var tile: int = World.get_tile_v(cell)
	return tile == IDs.T.AIR or tile == IDs.T.WATER


func _build_course(x: int, width: int = WIDTH) -> Course:
	var course: Course = Course.new()
	course.channel = Rect2i(x, 3, width, 3)
	course.intake_box = Rect2i(x, 10, 12, 4)
	_box(course.channel)
	_box(course.intake_box)
	course.outlet = course.channel.position
	course.drain = course.channel.end - Vector2i(1, 0)
	course.intake = course.intake_box.end - Vector2i(6, 1)
	World.set_tile(course.drain.x, course.drain.y, IDs.T.AIR)
	World.set_tile(course.drain.x, course.drain.y + 1, IDs.T.STONE)
	# У углубления стока боковая стенка тоже должна уходить на клетку вниз.
	World.set_tile(course.drain.x + 1, course.drain.y, IDs.T.STONE)
	return course


func _box(rect: Rect2i) -> void:
	for y in range(rect.position.y, rect.end.y + 1):
		for x in range(rect.position.x - 1, rect.end.x + 1):
			var edge: bool = x < rect.position.x or x == rect.end.x or y == rect.end.y
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _volume(rect: Rect2i) -> int:
	var total: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			total += World.fluid_level(Vector2i(x, y))
	return total


func _fixture_reset() -> void:
	for c in _courses:
		c.sent = 0
		c.drained = 0
		for y in range(c.channel.position.y, c.channel.end.y):
			for x in range(c.channel.position.x, c.channel.end.x):
				var cell: Vector2i = Vector2i(x, y)
				if World.fluid_level(cell) > 0:
					World.set_fluid(cell, 0)
		World.set_fluid(c.drain, 0)
		for y in range(c.intake_box.position.y, c.intake_box.end.y):
			for x in range(c.intake_box.position.x, c.intake_box.end.x):
				var cell: Vector2i = Vector2i(x, y)
				if World.fluid_level(cell) != World.FLUID_MAX:
					World.set_fluid(cell, World.FLUID_MAX)


func _measure(label: String, active: int, flow: int, renewable: bool) -> void:
	_fixture_reset()
	var timings: Array[int] = []
	var scan_before: int = 0
	var steps_before: int = 0
	var peak_queue: int = 0
	var sent_before: int = 0
	var drained_before: int = 0
	var sum_us: int = 0
	for tick in WARMUP_TICKS + SAMPLE_TICKS:
		if tick == WARMUP_TICKS:
			scan_before = World.fluid_scan_cells
			steps_before = World.fluid_steps
			for c in _courses:
				sent_before += c.sent
				drained_before += c.drained
		var portions: int = _quota(tick, flow)
		var drain_limit: int = _quota(tick, DRAIN_RATE)
		var start_us: int = Time.get_ticks_usec()
		for i in active:
			var course: Course = _courses[i]
			if portions > 0:
				if renewable:
					var level: int = World.fluid_level(course.outlet)
					var made: int = mini(portions, World.FLUID_MAX - level)
					if made > 0:
						World.set_fluid(course.outlet, level + made)
						course.sent += made
				else:
					course.sent += _transfer(course.intake, course.outlet, portions)
			if drain_limit > 0:
				var available: int = World.fluid_level(course.drain)
				var removed: int = mini(drain_limit, available)
				if removed > 0:
					World.set_fluid(course.drain, available - removed)
					course.drained += removed
		World._fluid_tick()
		var duration: int = Time.get_ticks_usec() - start_us
		if tick >= WARMUP_TICKS:
			timings.append(duration)
			sum_us += duration
			peak_queue = maxi(peak_queue, World.fluid_pending())
		if tick % TICKS_PER_SECOND == TICKS_PER_SECOND - 1:
			# Дать сцене дышать; пауза не входит ни в один замер.
			await await_frame()
	var sent: int = 0
	var drained: int = 0
	var tank_volume: int = 0
	var channel_volume: int = 0
	var every_active: bool = true
	for i in CHANNELS:
		var c: Course = _courses[i]
		sent += c.sent
		drained += c.drained
		tank_volume += _volume(c.intake_box)
		channel_volume += _volume(c.channel) + World.fluid_level(c.drain)
		if i < active:
			every_active = every_active and c.sent > 0 and c.drained > 0
	var fill: int = CHANNELS * _courses[0].intake_box.get_area() * World.FLUID_MAX
	var expected: int = fill + (sent if renewable else 0) - drained
	var case_name: String = label if active == 0 else "%s, %d × %d порций/с" % [label, active, flow]
	var result: String = "каналы сухие, запас не изменился" if active == 0 else "объём сходится, все включённые стоки получили воду"
	ok(case_name + ": " + result,
			tank_volume + channel_volume == expected and every_active and (active > 0 or channel_volume == 0),
			"осталось %d, ожидалось %d, подача %d, слито %d" % [tank_volume + channel_volume, expected, sent, drained])
	timings.sort()
	var index95: int = ceili(float(timings.size()) * 0.95) - 1
	print("  ЗАМЕР насос: %s; среднее %.3f мс, p95 %.3f мс, макс %.3f мс; скан %d, пересчёты %d, пик очереди %d; за 12 с вход %d, выход %d" % [
			case_name, float(sum_us) / float(timings.size()) / 1000.0, float(timings[index95]) / 1000.0,
			float(timings.back()) / 1000.0, World.fluid_scan_cells - scan_before, World.fluid_steps - steps_before,
			peak_queue, sent - sent_before, drained - drained_before])


## Распределить целые порции по тактам без накопления долга при блокировке.
func _quota(tick: int, rate: int) -> int:
	var phase: int = tick % TICKS_PER_SECOND
	return floori(float((phase + 1) * rate) / TICKS_PER_SECOND) - floori(float(phase * rate) / TICKS_PER_SECOND)
