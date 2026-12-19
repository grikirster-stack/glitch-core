class_name Rocket
extends Node2D
## Котолёт на площадке (docs/rocket.md): пиксель-арт в стиле домиков — сопло, рыжий бак с
## заклёпками, кабина с круглым иллюминатором и дверкой, красный нос с ушками и флажком.
## 3 клетки в ширину (стабилизаторы — шире), H_TILES клеток в высоту.
##
## Это фасад, как у домиков: герой проходит мимо. Встал у дверцы и нажал E — ты в кабине
## (RocketCabin, своя карта). Состояние (сборка, отсчёт, полёт) — в Voyage: котолёт его
## только рисует. Сборка — ступени снизу вверх с облачками пара; отсчёт — дрожит и
## пыхтит паром; полёт — огонь из сопла и подъём.

const H_TILES: int = 7
const C: float = 16.0
const DOOR_REACH: float = 22.0

const OUT: Color = Color("#4A3A44")
const BODY: Color = Color("#F2994A")
const BODY_D: Color = Color("#D0763A")
const BODY_HI: Color = Color("#FFC27A")
const RIVET: Color = Color("#B85E2C")
const NOSE: Color = Color("#E8483A")
const NOSE_D: Color = Color("#B8302A")
const STRIPE: Color = Color("#FFF2D6")
const GLASS: Color = Color("#9EDCF2")
const GLASS_HI: Color = Color("#E8FAFF")
const FRAME: Color = Color("#6A5A6A")
const NOZZLE: Color = Color("#5E5A66")
const NOZZLE_D: Color = Color("#3E3A46")
const DOOR: Color = Color("#C25A3A")
const FLAME: Color = Color("#FFD24A")
const FLAME_HOT: Color = Color("#FF7A2A")
const STEAM: Color = Color(1.0, 1.0, 1.0, 0.7)
## Открытый люк трюма у котолёта в ангаре главы 3 и ящики в нём.
const HOLD: Color = Color("#2B2530")
const CARGO: Color = Color("#C9A26B")

var voyage = null
var cell: Vector2i = Vector2i(-1, -1)
## Свой герой в кабине.
var inside: bool = false
var interior: HouseInterior = null
var _t: float = 0.0
## Облачка пара: [позиция (локально), скорость, сколько осталось].
var _puffs: Array = []
var _fall_t: float = 0.0


func _ready() -> void:
	add_to_group("rocket")
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


## Поставить на клетку над серединой площадки (низ корпуса — низ этой клетки).
func place(c: Vector2i) -> void:
	cell = c
	position = Vector2(float(c.x) * C + C * 0.5, float(c.y + 1) * C)
	queue_redraw()


## Дверца в мировых px (центр проёма у пола) — как у домиков.
func door_pos() -> Vector2:
	return global_position + Vector2(0.0, -C)


func door_near(p: Vector2) -> bool:
	return door_pos().distance_to(p) < DOOR_REACH


## Чей «дом»: котолёт ничей (-1), хозяина-котика внутри нет.
func owner_index() -> int:
	return -1


func open_interior() -> HouseInterior:
	if interior == null or not is_instance_valid(interior):
		var cab: RocketCabin = RocketCabin.new()
		add_child(cab)
		cab.build_cabin(self)
		interior = cab
	return interior


func close_interior() -> void:
	if interior != null and is_instance_valid(interior):
		interior.queue_free()
	interior = null


## Посадка: облако пыли.
func dust() -> void:
	for i in 18:
		var a: float = randf_range(PI * 1.05, PI * 1.95)
		_puffs.append([Vector2(randf_range(-20.0, 20.0), -2.0), Vector2(cos(a), sin(a) * 0.4) * randf_range(30.0, 70.0), randf_range(0.6, 1.3)])


func _process(delta: float) -> void:
	_t += delta
	var v = voyage
	var build: float = float(v.rocket_build) if v != null else 1.0
	var cd: float = float(v.countdown) if v != null else -1.0
	var fl: float = float(v.flight) if v != null else -1.0
	# Пар: во время сборки — вдоль ступеней, на отсчёте и в полёте — из сопла.
	if build < 1.0 and randf() < delta * 14.0:
		_puffs.append([Vector2(randf_range(-18.0, 18.0), -build * float(H_TILES) * C), Vector2(randf_range(-12.0, 12.0), -20.0), 0.8])
	if (cd >= 0.0 or fl >= 0.0) and randf() < delta * 24.0:
		_puffs.append([Vector2(randf_range(-8.0, 8.0), -2.0 - _lift()), Vector2(randf_range(-40.0, 40.0), randf_range(-6.0, 10.0)), 0.9])
	for p in _puffs:
		p[0] = (p[0] as Vector2) + (p[1] as Vector2) * delta
		p[1] = (p[1] as Vector2) * 0.96
		p[2] = float(p[2]) - delta
	_puffs = _puffs.filter(func(p: Array) -> bool: return float(p[2]) > 0.0)
	if Net.is_authority() and v != null and fl < 0.0:
		_fall_t -= delta
		if _fall_t <= 0.0:
			_fall_t = 0.5
			_check_ground()
	queue_redraw()


## Подкопали — котолёт съезжает вниз до земли (а не висит в воздухе). Котолёт порта стоит на
## своей площадке: её вернёт хранитель, а съехавший котолёт он обратно не поднимет.
func _check_ground() -> void:
	if bool(voyage.port_here()):
		return
	var y: int = cell.y + 1
	if y >= World.H - 1:
		return
	for dx in [-1, 0, 1]:
		if World.is_solid_cell(Vector2i(cell.x + dx, y)):
			return
	voyage.rocket_cell = Vector2i(cell.x, cell.y + 1)
	place(voyage.rocket_cell)


## Подъём в полёте, px (виден первые секунды, дальше — экран звёзд). На облёте сервера
## одного края котолёт возвращается: кто остался на земле, видит и взлёт, и посадку.
func _lift() -> float:
	var fl: float = float(voyage.flight) if voyage != null else -1.0
	if fl <= 0.0:
		return 0.0
	# Облёт и рейс из порта созвездия: котолёт возвращается на свою площадку.
	if bool(voyage.planet_locked()) or bool(voyage.port_mode()):
		fl = maxf(0.0, minf(fl, Voyage.FLIGHT_TIME - fl))
	return fl * fl * 60.0


func _draw() -> void:
	var v = voyage
	var build: float = float(v.rocket_build) if v != null else 1.0
	var cd: float = float(v.countdown) if v != null else -1.0
	var fl: float = float(v.flight) if v != null else -1.0
	var shake: Vector2 = Vector2.ZERO
	if cd >= 0.0:
		var k: float = 1.0 if cd < 3.0 else 0.5
		shake = Vector2(roundf(sin(_t * 47.0) * k), 0.0)
	var o: Vector2 = shake + Vector2(0.0, -_lift())
	var top: float = -float(H_TILES) * C
	var cut: float = lerpf(0.0, top - 14.0, clampf(build, 0.0, 1.0))
	# Пламя из сопла — отсчёт пыхтит, полёт ревёт.
	if fl >= 0.0 or (cd >= 0.0 and cd < 2.0):
		var len: float = 26.0 + sin(_t * 30.0) * 5.0 if fl >= 0.0 else 8.0 + sin(_t * 40.0) * 3.0
		draw_rect(Rect2(o.x - 7.0, o.y, 14.0, len * 0.6), FLAME_HOT)
		draw_rect(Rect2(o.x - 4.0, o.y, 8.0, len), FLAME)
		draw_rect(Rect2(o.x - 2.0, o.y, 4.0, len * 0.4), Color.WHITE)
	_rocket(o, cut)
	for p in _puffs:
		var a: float = clampf(float(p[2]), 0.0, 1.0)
		var r: float = 3.0 + (1.0 - a) * 4.0
		var c: Color = STEAM
		c.a *= a
		draw_rect(Rect2((p[0] as Vector2) + shake - Vector2(r, r) * 0.5, Vector2(r, r)), c)


## Корпус, обрезанный сверху на высоте cut (сборка снизу вверх).
func _rocket(o: Vector2, cut: float) -> void:
	paint_hull(self, o, cut)


## Корпус котолёта на холсте ci: низ сопла в точке o, выше cut не рисуется. Тем же рисунком
## стоит котолёт в ангаре главы 3 с открытым люком трюма (hatch), пока его грузят (#1497).
static func paint_hull(ci: CanvasItem, o: Vector2, cut: float, hatch: bool = false) -> void:
	var top: float = -float(H_TILES) * C
	# Сопло.
	_pbox(ci, Rect2(o.x - 10.0, o.y - 8.0, 20.0, 8.0), NOZZLE, cut)
	_pbox(ci, Rect2(o.x - 8.0, o.y - 3.0, 16.0, 3.0), NOZZLE_D, cut)
	# Стабилизаторы ступеньками.
	for i in 4:
		var h: float = 28.0 - float(i) * 6.0
		_pbox(ci, Rect2(o.x - 16.0 - float(i) * 2.0 - 2.0, o.y - 8.0 - h, 3.0, h), NOSE, cut)
		_pbox(ci, Rect2(o.x + 15.0 + float(i) * 2.0, o.y - 8.0 - h, 3.0, h), NOSE, cut)
	# Бак: контур, рыжий корпус, блик и тень, заклёпки, белая полоса.
	var body: Rect2 = Rect2(o.x - 15.0, top + 18.0 + o.y, 30.0, -top - 26.0)
	_pbox(ci, body, OUT, cut)
	_pbox(ci, body.grow(-1.0), BODY, cut)
	_pbox(ci, Rect2(body.position.x + 2.0, body.position.y + 2.0, 3.0, body.size.y - 4.0), BODY_HI, cut)
	_pbox(ci, Rect2(body.end.x - 5.0, body.position.y + 2.0, 3.0, body.size.y - 4.0), BODY_D, cut)
	_pbox(ci, Rect2(body.position.x + 1.0, o.y - 50.0, 28.0, 3.0), STRIPE, cut)
	var y: float = body.position.y + 6.0
	while y < body.end.y - 4.0:
		_pbox(ci, Rect2(body.position.x + 3.0, y, 1.0, 1.0), RIVET, cut)
		_pbox(ci, Rect2(body.end.x - 4.0, y, 1.0, 1.0), RIVET, cut)
		y += 8.0
	# Иллюминатор: рамка, стекло, блик.
	var pc: Vector2 = Vector2(o.x, o.y - 74.0)
	_pdisc(ci, pc, 8.0, FRAME, cut)
	_pdisc(ci, pc, 6.0, GLASS, cut)
	_pbox(ci, Rect2(pc.x - 3.0, pc.y - 4.0, 2.0, 2.0), GLASS_HI, cut)
	# Дверца с ручкой; у котолёта в ангаре (hatch) — открытый люк трюма и сходни до пола.
	var dr: Rect2 = Rect2(o.x - 7.0, o.y - 40.0, 14.0, 32.0)
	_pbox(ci, dr, OUT, cut)
	if hatch:
		_pbox(ci, dr.grow(-1.0), HOLD, cut)
		_pbox(ci, Rect2(dr.position.x + 2.0, dr.end.y - 9.0, 5.0, 7.0), CARGO, cut)
		_pbox(ci, Rect2(dr.end.x - 16.0 + 9.0, dr.end.y - 6.0, 3.0, 4.0), CARGO, cut)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(dr.end.x, dr.end.y), Vector2(dr.end.x + 18.0, o.y),
				Vector2(dr.end.x, o.y)]), DOOR)
		ci.draw_line(Vector2(dr.end.x, dr.end.y), Vector2(dr.end.x + 18.0, o.y), OUT, 1.0)
	else:
		_pbox(ci, dr.grow(-1.0), DOOR, cut)
		_pbox(ci, Rect2(dr.end.x - 4.0, dr.position.y + 16.0, 2.0, 2.0), STRIPE, cut)
		_pbox(ci, Rect2(dr.position.x + 2.0, dr.position.y + 2.0, 10.0, 1.0), BODY_HI, cut)
	# Нос: ступенчатый конус, ушки котика и флажок.
	for i in 6:
		var w: float = 30.0 - float(i) * 5.0
		_pbox(ci, Rect2(o.x - w * 0.5, top + 18.0 - float(i + 1) * 3.0 + o.y, w, 3.0), NOSE if i % 2 == 0 else NOSE_D, cut)
	# Ушки котика на кончике носа.
	for sx in [-1.0, 1.0]:
		var ex: float = o.x + (4.0 if sx > 0.0 else -8.0)
		_pbox(ci, Rect2(ex, top + o.y - 2.0, 4.0, 2.0), NOSE_D, cut)
		_pbox(ci, Rect2(ex + (1.0 if sx > 0.0 else 1.0), top + o.y - 4.0, 2.0, 2.0), NOSE_D, cut)
		_pbox(ci, Rect2(ex + 1.0, top + o.y - 2.0, 2.0, 1.0), Color("#FFAEC9"), cut)
	_pbox(ci, Rect2(o.x, top + o.y - 10.0, 1.0, 10.0), OUT, cut)
	_pbox(ci, Rect2(o.x + 1.0, top + o.y - 10.0, 6.0, 4.0), Color("#7ED957"), cut)


## Прямоугольник, видимый только ниже высоты сборки cut.
static func _pbox(ci: CanvasItem, r: Rect2, col: Color, cut: float) -> void:
	if r.size.y < 0.0:
		r = Rect2(r.position.x, r.position.y + r.size.y, r.size.x, -r.size.y)
	var y0: float = maxf(r.position.y, cut)
	if y0 >= r.end.y:
		return
	ci.draw_rect(Rect2(r.position.x, y0, r.size.x, r.end.y - y0), col)


static func _pdisc(ci: CanvasItem, c: Vector2, r: float, col: Color, cut: float) -> void:
	for dy in range(-int(r), int(r) + 1):
		var half: float = floorf(sqrt(maxf(0.0, r * r - float(dy * dy))))
		_pbox(ci, Rect2(c.x - half, c.y + float(dy), half * 2.0 + 1.0, 1.0), col, cut)
