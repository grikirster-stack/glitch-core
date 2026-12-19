extends ScenarioBase
## Источник и стоки воды (#1543): стенд для оценки идеи владельца. Источник даёт воду
## со своей производительностью, стоки — один или два — забирают её со своей. Это не
## постройка игры, а испытание на нынешней воде (ADR-001 § 4.10): порты живут только здесь.
##
## Порт — клетка. Источник наливает в неё rate порций в секунду, пока в клетке есть место:
## полная клетка — кран упёрся и не льёт. Сток забирает rate порций в секунду, пока в его
## клетке есть вода. Порция — 1/8 клетки, ведро — 8 порций.
##
## Стенды в небе слева от базы (как у сценария fluid), каждый — закрытая каменная коробка:
##   A — корыто 20 × 4, источник в середине, стоки — в углублениях справа и слева.
##       Заслонка во всю высоту перекрывает правый отвод.
##       Случаи: равновесие (8 = 4 + 4), приток больше (64 против 4 + 4), стоки больше
##       (4 против 8 + 8), заслонка закрыта и открыта.
##   B — канал 48 × 3, сток в дальнем конце: сравниваем подачу в 1 и 4 ведра/с.
##       Меряем пропускную способность и цену симуляции, оцениваем число сетевых дельт.
## В каждом случае вода не берётся из ничего: в стенде ровно налитое минус слитое.
## --water-sample — картинка стенда A при закрытой заслонке (docs/img/shots/water_ports.png).
## Команда: godot --headless --fixed-fps 60 --path . -- --scenario=water_ports --seed=31337

const TOP: int = 4           ## верхний ряд расчистки
const X0: int = 12           ## левый край расчистки
const LEFT: int = X0 + 2     ## первая клетка корыт
const F_A: int = 14          ## дно корыта A
const WIDTH_A: int = 20
const HEIGHT_A: int = 4
const SOURCE: int = 9       ## колонка источника от левого края
const SINK_A: int = 3
const SINK_B: int = 16
const GATE: int = 13         ## столб заслонки между стоками
const F_B: int = 24          ## дно канала B
const WIDTH_B: int = 48
const HEIGHT_B: int = 3
const BOTTOM: int = F_B + 2  ## нижний ряд расчистки


class Port:
	var cell: Vector2i
	var rate: float = 0.0    ## порций в секунду: больше нуля — источник, меньше — сток
	var acc: float = 0.0
	var moved: int = 0       ## сколько налил или забрал
	var idle: int = 0        ## сколько не смог: источнику некуда, стоку нечего
	var first_at: float = -1.0   ## когда впервые сработал, с от начала случая

	func _init(c: Vector2i, r: float) -> void:
		cell = c
		rate = r


var _ports: Array[Port] = []
var _t: float = 0.0
var _net_elapsed: float = 0.0
var _sampling: bool = false
var _rect: Rect2i = Rect2i()
var _prev: PackedByteArray = PackedByteArray()
var _net_cells: int = 0
var _net_max: int = 0
var _net_ticks: int = 0


func run() -> void:
	await wait(0.2)
	_clear(X0, LEFT + WIDTH_B + 2, TOP, BOTTOM)
	_build(LEFT, F_A, WIDTH_A, HEIGHT_A, [SINK_A, SINK_B])
	_build(LEFT, F_B, WIDTH_B, HEIGHT_B, [WIDTH_B - 1])
	await wait(0.2)
	ok("стенды пустые и сухие", _volume(_rect_a()) == 0 and _volume(_rect_b()) == 0)
	await _balance()
	await _flood()
	await _starve()
	await _blocked_source()
	await _gate()
	await _long(8.0)
	await _reset(_rect_b())
	await _long(32.0)
	_ports.clear()
	finish()


func _physics_process(delta: float) -> void:
	_t += delta
	for p in _ports:
		_port_tick(p, delta)
	if _sampling:
		_net_elapsed += delta
		var interval: float = 1.0 / float(Net.TICK_HZ)
		if _net_elapsed >= interval:
			_net_elapsed -= interval
			_net_sample()


func _port_tick(p: Port, delta: float) -> void:
	p.acc += absf(p.rate) * delta
	var n: int = int(p.acc)
	if n <= 0:
		return
	p.acc -= float(n)
	var tile: int = World.get_tile_v(p.cell)
	if tile != IDs.T.AIR and tile != IDs.T.WATER:
		p.idle += n
		return
	var lvl: int = World.fluid_level(p.cell)
	var done: int = mini(n, World.FLUID_MAX - lvl) if p.rate > 0.0 else mini(n, lvl)
	if done > 0:
		World.set_fluid(p.cell, lvl + done if p.rate > 0.0 else lvl - done)
		if p.first_at < 0.0:
			p.first_at = _t
	p.moved += done
	p.idle += n - done


# ------------------------------------------------------------------ СЛУЧАИ

## A: у стоков по одной ветке, меряем реальный расход при одинаковом заданном.
func _balance() -> void:
	var src: Port = _start_a(8.0, 4.0, 4.0)
	var half: Dictionary = await _run(8.0)
	var end: Dictionary = await _run(8.0)
	_report("равные расходы", half, end, 8.0)
	_conserve("равновесие", _rect_a(), src)
	ok("источник питает обе ветки", _ports[1].moved > 0 and _ports[2].moved > 0,
			"левый %d, правый %d" % [_ports[1].moved, _ports[2].moved])
	await _reset(_rect_a())


## A: при большом притоке уровень заметно растёт. Не обещаем заполнение до
## последней клетки: у высокого источника может кончиться место у выхода,
## хотя в дальних углах ещё есть объём. Это тоже результат опыта.
func _flood() -> void:
	var src: Port = _start_a(64.0, 4.0, 4.0)
	var cap: int = (WIDTH_A * HEIGHT_A + 2) * World.FLUID_MAX
	var early: Dictionary = await _run(4.0)
	var end: Dictionary = await _run(32.0)
	var late_volume: int = int(end["vol"])
	print("  ЗАМЕР порты: приток 64 против 4 и 4 — через 4 с %d порций, через 36 с %d из %d, кран не смог выпустить %d" % [
			int(early["vol"]), late_volume, cap, src.idle])
	ok("приток больше: уровень поднялся выше двух полных рядов, подача ограничилась",
			int(early["vol"]) < WIDTH_A * 2 * World.FLUID_MAX and late_volume > WIDTH_A * 2 * World.FLUID_MAX
			and late_volume <= cap and src.idle > 0, "через 4 с %d, через 36 с %d" % [int(early["vol"]), late_volume])
	_conserve("приток больше", _rect_a(), src)
	await _reset(_rect_a())


## A: стоки больше притока — они простаивают, воды из ничего не берут.
func _starve() -> void:
	var src: Port = _start_a(4.0, 8.0, 8.0)
	var half: Dictionary = await _run(6.0)
	var end: Dictionary = await _run(6.0)
	_report("стоки больше 4 против 8 + 8", half, end, 6.0)
	var near: Port = _ports[1]
	var far: Port = _ports[2]
	ok("стоки больше: забрали не больше, чем налито, и простаивают", near.moved + far.moved <= src.moved
			and near.idle > 0 and far.idle > 0, "налито %d, ближний %d, дальний %d" % [src.moved, near.moved, far.moved])
	_conserve("стоки больше", _rect_a(), src)
	await _reset(_rect_a())


## A: блок на выходе источника не производит воду. После снятия вода идёт в корыто.
func _blocked_source() -> void:
	var src: Port = _start_a(8.0, 4.0, 4.0)
	World.set_tile(src.cell.x, src.cell.y, IDs.T.STONE)
	await wait(1.0)
	ok("выход перекрыт блоком: источник не выпустил ни порции", src.moved == 0 and src.idle > 0
			and _volume(_rect_a()) == 0)
	World.set_tile(src.cell.x, src.cell.y, IDs.T.AIR)
	await wait(1.0)
	ok("выход открыт: источник снова наливает", src.moved > 0)
	_conserve("выход источника", _rect_a(), src)
	await _reset(_rect_a())


## A: заслонка между стоками закрыта — правый сухой, вода копится слева; открыли —
## правый снова принимает воду.
func _gate() -> void:
	for y in range(F_A - HEIGHT_A, F_A):
		World.set_tile(LEFT + GATE, y, IDs.T.STONE)
	var src: Port = _start_a(8.0, 4.0, 4.0)
	var closed: Dictionary = await _run(8.0)
	var far: Port = _ports[2]
	var left_volume: int = _volume(Rect2i(LEFT, F_A - HEIGHT_A, GATE, HEIGHT_A + 1))
	ok("заслонка закрыта: вода копится слева, дальний сток сухой", left_volume > 0
			and left_volume == int(closed["vol"]) and far.moved == 0,
			"слева %d из %d порций, дальний забрал %d" % [left_volume, int(closed["vol"]), far.moved])
	_sample_png(Rect2i(LEFT - 1, F_A - HEIGHT_A - 1, WIDTH_A + 2, HEIGHT_A + 3))
	for y in range(F_A - HEIGHT_A, F_A):
		World.set_tile(LEFT + GATE, y, IDs.T.AIR)
	var opened_at: float = _t
	var flowed: bool = await wait_until(func() -> bool: return far.moved > 0, 8.0)
	var end: Dictionary = await _run(6.0)
	print("  ЗАМЕР порты: заслонка закрыта 8 с — слева %d порций, дальний 0; открыли — дальний пьёт через %.1f с, за 6 с забрал %d" % [
			left_volume, far.first_at - opened_at, int(end["b"]) - int(closed["b"])])
	ok("заслонку открыли — дальний сток снова пьёт", flowed)
	_conserve("заслонка", _rect_a(), src)
	await _reset(_rect_a())


## B: длинный канал — сколько воды проходит 48 клеток и чего это стоит.
func _long(rate: float) -> void:
	var src: Port = Port.new(Vector2i(LEFT, F_B - HEIGHT_B), rate)
	var sink: Port = Port.new(Vector2i(LEFT + WIDTH_B - 1, F_B), -64.0)
	_t = 0.0
	_ports.append_array([src, sink])
	World.fluid_tick_us_max = 0
	var ticks0: int = World.fluid_ticks
	var us0: int = World.fluid_tick_us
	var steps0: int = World.fluid_steps
	var scan0: int = World.fluid_scan_cells
	_start_net(_rect_b())
	var half: Dictionary = await _run(10.0)
	var end: Dictionary = await _run(8.0)
	_sampling = false
	var ticks: int = World.fluid_ticks - ticks0
	var arrival: String = "%.1f с" % sink.first_at if sink.first_at >= 0.0 else "вода не дошла за 18 с"
	print("  ЗАМЕР порты: канал %d клеток, кран %.0f/с — первая вода: %s, сток берёт %.1f/с, в канале %d порций, изменение %.1f/с" % [
			WIDTH_B, rate, arrival, float(int(end["a"]) - int(half["a"])) / 8.0, int(end["vol"]),
			float(int(end["vol"]) - int(half["vol"])) / 8.0])
	print("  ЗАМЕР порты: цена — шагов воды %d за 18 с, пересчётов клеток %d, сканирование %d клеток, шаг ср %.0f мкс / макс %d мкс; оценка сети — клеток с новым уровнем за такт ср %.1f / макс %d (бюджет %d)" % [
			ticks, World.fluid_steps - steps0, World.fluid_scan_cells - scan0,
			float(World.fluid_tick_us - us0) / float(maxi(ticks, 1)), World.fluid_tick_us_max,
			float(_net_cells) / float(maxi(_net_ticks, 1)), _net_max, NetWorld.FLUID_CELLS_PER_TICK])
	ok("длинный канал при подаче %.0f порций/с: вода дошла до стока" % rate,
			sink.moved > 0, "забрал %d" % sink.moved)
	_conserve("длинный канал при подаче %.0f порций/с" % rate, _rect_b(), src)


# ------------------------------------------------------------------ ПОРТЫ И ЗАМЕРЫ

func _start_a(q: float, a: float, b: float) -> Port:
	_ports.clear()
	_t = 0.0
	var src: Port = Port.new(Vector2i(LEFT + SOURCE, F_A - HEIGHT_A), q)
	_ports.append_array([src, Port.new(Vector2i(LEFT + SINK_A, F_A), -a), Port.new(Vector2i(LEFT + SINK_B, F_A), -b)])
	return src


## Подождать secs и вернуть счётчики портов и объём стенда.
func _run(secs: float) -> Dictionary:
	await wait(secs)
	return _snap()


func _snap() -> Dictionary:
	var rect: Rect2i = _rect_a() if _ports.size() == 3 else _rect_b()
	return {
		"src": _ports[0].moved,
		"a": _ports[1].moved,
		"b": _ports[2].moved if _ports.size() > 2 else 0,
		"vol": _volume(rect),
	}


func _report(label: String, half: Dictionary, end: Dictionary, secs: float) -> void:
	var a: float = float(int(end["a"]) - int(half["a"])) / secs
	var b: float = float(int(end["b"]) - int(half["b"])) / secs
	var src: float = float(int(end["src"]) - int(half["src"])) / secs
	var dv: float = float(int(end["vol"]) - int(half["vol"])) / secs
	var near_at: String = _arrival(_ports[1])
	var far_at: String = _arrival(_ports[2])
	print("  ЗАМЕР порты: %s — во второй половине кран %.1f/с, слева %.1f/с, справа %.1f/с, запас меняется на %.1f/с, в корыте %d; первая вода: слева %s, справа %s" % [
			label, src, a, b, dv, int(end["vol"]), near_at, far_at])


func _arrival(p: Port) -> String:
	return "%.1f с" % p.first_at if p.first_at >= 0.0 else "не дошла"


## Вода не берётся из ничего: в стенде ровно налитое минус слитое.
func _conserve(label: String, rect: Rect2i, src: Port) -> void:
	var drained: int = 0
	for i in range(1, _ports.size()):
		drained += _ports[i].moved
	var volume: int = _volume(rect)
	ok(label + ": в стенде ровно налитое минус слитое", volume == src.moved - drained,
			"в стенде %d, налито %d, слито %d" % [volume, src.moved, drained])


## Слить стенд и дождаться, пока вода успокоится.
func _reset(rect: Rect2i) -> void:
	_ports.clear()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if World.fluid_level(Vector2i(x, y)) > 0:
				World.set_fluid(Vector2i(x, y), 0)
	await wait_until(func() -> bool: return World.fluid_pending() == 0, 3.0)


func _start_net(rect: Rect2i) -> void:
	_rect = rect
	_net_elapsed = 0.0
	_prev = PackedByteArray()
	_net_cells = 0
	_net_max = 0
	_net_ticks = 0
	_sampling = true


## Сколько уровней в стенде различается между выборками с частотой сети. Это ориентир,
## а не размер отправки: очередь, остальные клетки мира и пакеты здесь не измеряются.
func _net_sample() -> void:
	var levels: PackedByteArray = PackedByteArray()
	levels.resize(_rect.size.x * _rect.size.y)
	var fluid: PackedByteArray = World.fluid
	var k: int = 0
	for y in range(_rect.position.y, _rect.end.y):
		for x in range(_rect.position.x, _rect.end.x):
			levels[k] = fluid[y * World.W + x]
			k += 1
	if _prev.size() == levels.size():
		var changed: int = 0
		for i in levels.size():
			if levels[i] != _prev[i]:
				changed += 1
		_net_cells += changed
		_net_max = maxi(_net_max, changed)
		_net_ticks += 1
	_prev = levels


func _volume(rect: Rect2i) -> int:
	var s: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			s += World.fluid_level(Vector2i(x, y))
	return s


## Внутренность корыта A вместе с ямками стоков.
func _rect_a() -> Rect2i:
	return Rect2i(LEFT, F_A - HEIGHT_A, WIDTH_A, HEIGHT_A + 1)


func _rect_b() -> Rect2i:
	return Rect2i(LEFT, F_B - HEIGHT_B, WIDTH_B, HEIGHT_B + 1)


# ------------------------------------------------------------------ ПОСТРОЙКА

func _clear(x0: int, x1: int, y0: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if World.get_tile(x, y) != IDs.T.AIR or World.fluid_level(Vector2i(x, y)) > 0:
				World.set_tile(x, y, IDs.T.AIR)


## Каменное корыто: дно на ряду floor_row, стенки высотой height, ямки стоков в дне.
func _build(left: int, floor_row: int, width: int, height: int, sinks: Array) -> void:
	for x in range(left - 1, left + width + 1):
		World.set_tile(x, floor_row, IDs.T.STONE)
		World.set_tile(x, floor_row + 1, IDs.T.STONE)
	for y in range(floor_row - height, floor_row):
		World.set_tile(left - 1, y, IDs.T.STONE)
		World.set_tile(left + width, y, IDs.T.STONE)
	for dx in sinks:
		World.set_tile(left + int(dx), floor_row, IDs.T.AIR)


## Не скриншот: вырезка прямо из тайлмапа, без освещения и интерфейса (как у сценария fluid).
func _sample_png(rect: Rect2i) -> void:
	if not OS.get_cmdline_user_args().has("--water-sample"):
		return
	var atlas: Image = DB.atlas_texture.get_image()
	var size: int = World.TILE
	var sample: Image = Image.create_empty(rect.size.x * size, rect.size.y * size, false, Image.FORMAT_RGBA8)
	sample.fill(Color("#F0D8C0"))
	for y in rect.size.y:
		for x in rect.size.x:
			var ac: Vector2i = World.tilemap.get_cell_atlas_coords(rect.position + Vector2i(x, y))
			if ac.x >= 0:
				sample.blend_rect(atlas, Rect2i(ac * size, Vector2i.ONE * size), Vector2i(x, y) * size)
	# Условные знаки на вырезке, не новые блоки игры. Треугольник источника
	# отмечает выход, решётки — точки удаления воды, жёлтая ручка — заслонку.
	var source_px: Vector2i = (_ports[0].cell - rect.position) * size
	var blue: Color = Color("#285B86")
	var metal: Color = Color("#3A4B55")
	var gold: Color = Color("#C18B42")
	sample.fill_rect(Rect2i(source_px + Vector2i(3, 1), Vector2i(10, 4)), blue)
	for row in 4:
		sample.fill_rect(Rect2i(source_px + Vector2i(4 + row, 5 + row), Vector2i(8 - row * 2, 1)), blue)
	for i in range(1, _ports.size()):
		var p: Vector2i = (_ports[i].cell - rect.position) * size + Vector2i(1, 9)
		sample.fill_rect(Rect2i(p, Vector2i(14, 6)), metal)
		for slit in [2, 5, 8, 11]:
			sample.fill_rect(Rect2i(p + Vector2i(slit, 1), Vector2i(1, 4)), Color("#88ACB5"))
	var handle: Vector2i = (Vector2i(LEFT + GATE, F_A - HEIGHT_A) - rect.position) * size + Vector2i(3, 3)
	sample.fill_rect(Rect2i(handle, Vector2i(10, 4)), metal)
	sample.fill_rect(Rect2i(handle + Vector2i(1, 1), Vector2i(8, 2)), gold)
	sample.resize(rect.size.x * size * 3, rect.size.y * size * 3, Image.INTERPOLATE_NEAREST)
	ok("картинка стенда записана", sample.save_png("res://docs/img/shots/water_ports.png") == OK)
