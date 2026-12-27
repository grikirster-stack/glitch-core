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

const Art = preload("res://scripts/core/rocket_art.gd")
const H_TILES: int = 7
const C: float = 16.0
const DOOR_REACH: float = 22.0

const BODY: Color = Color("#F2994A")
const BODY_D: Color = Color("#D0763A")
const BODY_HI: Color = Color("#FFC27A")
const RIVET: Color = Color("#B85E2C")
const NOSE: Color = Color("#E8483A")
const STRIPE: Color = Color("#FFF2D6")
const DOOR: Color = Color("#C25A3A")
const STEAM: Color = Color(1.0, 1.0, 1.0, 0.7)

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
	# Когда объявили отсчёт, трап уже убран, пилот в иллюминаторе.
	var stage := Art.AIRBORNE if fl >= 0.0 or cd >= 0.0 else Art.LANDED
	var flame := 0.0
	if fl >= 0.0:
		flame = 26.0 + sin(_t * 30.0) * 5.0
	elif cd >= 0.0 and cd < 2.0:
		flame = 8.0 + sin(_t * 40.0) * 3.0
	Art.draw(self, o, Art.PAD_SCALE, stage, build, flame)
	for p in _puffs:
		var a: float = clampf(float(p[2]), 0.0, 1.0)
		var r: float = 3.0 + (1.0 - a) * 4.0
		var c: Color = STEAM
		c.a *= a
		draw_rect(Rect2((p[0] as Vector2) + shake - Vector2(r, r) * 0.5, Vector2(r, r)), c)


## Во время погрузки в ангаре открыт трюм с ящиками. Сходни идут вправо до пола.
static func paint_hold(ci: CanvasItem, feet: Vector2) -> void:
	Art.draw(ci, feet, Art.PAD_SCALE, Art.CARGO)
	var sill := feet + Vector2(10, -20)
	var end := feet + Vector2(40, 0)
	ci.draw_colored_polygon(PackedVector2Array([sill, end, feet + Vector2(10, 0)]), DOOR)
	ci.draw_line(sill, end, STRIPE, 2.0)
