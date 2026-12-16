class_name WaterFlask
extends Node2D
## Склянка воды в полёте (#1058, #967 п. 4: «склянка воды, которую бросают: остудить лаву
## издалека и пройти по камню»). Котик бросает её из лапы (Player._throw_flask): летит дугой,
## как мячик, и разбивается о первое, что встретит, — твёрдую клетку, лаву или воду. Вода из неё
## (Balance.FLASK_WATER порций) выливается в клетку перед преградой: рядом лава — застывает
## камнем (World.pour_fluid → _quench_poured), иначе вода растекается. Полетела слишком далеко —
## разбивается сама через Balance.FLASK_LIFE секунд.
##
## Считает хост: склянку героя клиента бросает его прокси. Клиенту склянка идёт строкой
## звёздочки Msg.MOBS с флагом «склянка» (NetCodec.encode_mobs); вода и камень — дельтами мира.
## Марионетка летит сама между строками, а когда строка пропала, звенит стеклом и брызгает там,
## где её видно, — склянка всегда кончается тем, что разбилась.

const GROUP: StringName = &"water_flask"
## Склянка — точка с запасом: столько px от середины до стекла.
const RADIUS: float = 3.0
const GRAVITY: float = 900.0
## Шаг проверки пути, px: быстрая склянка не проскакивает тонкую стенку.
const STEP: float = 4.0
## Падает не быстрее, px/с.
const MAX_FALL: float = 520.0

## Номера склянок для сети — свои, не как у звёздочек и мячиков.
static var _next_id: int = 1
## Сколько склянок разбилось, сколько воды из них вылито (порций) и где разбилась последняя
## (сценарии).
static var shattered: int = 0
static var poured: int = 0
static var last_at: Vector2 = Vector2.INF

var vel: Vector2 = Vector2.ZERO
var life: float = Balance.FLASK_LIFE
var net_id: int = 0
var net_puppet: bool = false
var thrower: Node2D = null
var _spin: float = 0.0


## Склянка из лап героя hero: из точки at в точку to (курсор) — дугой (lob). В мир её ставит
## вызывающий.
static func thrown_by(hero: Node2D, at: Vector2, to: Vector2) -> WaterFlask:
	var f: WaterFlask = WaterFlask.new()
	f.position = at
	f.vel = lob(at, to)
	f.thrower = hero
	f.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	return f


## Скорость броска, с которой склянка из from долетит дугой до to: время полёта — по дальности
## (Balance.FLASK_THROW px/с, от FLASK_T_MIN до FLASK_T_MAX секунд), скорость — не больше
## FLASK_THROW_MAX: дальше силы броска не хватит, склянка упадёт раньше.
static func lob(from: Vector2, to: Vector2) -> Vector2:
	var d: Vector2 = to - from
	var g: float = GRAVITY * WorldPack.gravity()
	var t: float = clampf(d.length() / Balance.FLASK_THROW, Balance.FLASK_T_MIN, Balance.FLASK_T_MAX)
	var v: Vector2 = Vector2(d.x / t, d.y / t - 0.5 * g * t)
	return v.limit_length(Balance.FLASK_THROW_MAX)


## Марионетка клиента: склянка номер id, которую считает хост.
static func puppet(at: Vector2, id: int) -> WaterFlask:
	var f: WaterFlask = WaterFlask.new()
	f.position = at
	f.net_puppet = true
	f.net_id = id
	return f


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 6


func _physics_process(delta: float) -> void:
	_spin += delta * 12.0
	if net_puppet:
		# Марионетка летит сама между строками хоста, но в стену и в лаву не залетает: ждёт у
		# преграды — там её и разобьёт пропавшая строка.
		vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, MAX_FALL)
		var ahead: Vector2 = global_position + vel * delta
		if not _blocks(World.world_to_cell(ahead)):
			global_position = ahead
		queue_redraw()
		return
	life -= delta
	if life <= 0.0:
		shatter(global_position)
		return
	vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, MAX_FALL)
	var move: Vector2 = vel * delta
	var steps: int = maxi(1, ceili(move.length() / STEP))
	var at: Vector2 = global_position
	for k in steps:
		var next: Vector2 = at + move / float(steps)
		if _blocks(World.world_to_cell(next)):
			shatter(at)
			return
		at = next
	global_position = at
	queue_redraw()


## Клетка c останавливает склянку: твёрдая, лава или вода.
static func _blocks(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return true
	var t: int = World.get_tile_v(c)
	return t == IDs.T.LAVA or t == IDs.T.WATER or World.is_solid_cell(c)


## Разбилась в точке at (последняя свободная точка пути): вода — в клетку под ней, а если туда
## не налить (постройка, край мира), — в соседнюю свободную. Звон стекла и брызги видят все.
func shatter(at: Vector2) -> void:
	if is_queued_for_deletion():
		return
	var c: Vector2i = World.world_to_cell(at)
	var got: int = 0
	for d in [Vector2i.ZERO, Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		got = World.pour_fluid(c + d, Balance.FLASK_WATER)
		if got > 0:
			break
	shattered += 1
	poured += got
	last_at = at
	burst(at)
	queue_free()


## Звон и брызги в точке at — у каждого свои: у хоста — когда разбилась, у клиента — когда
## пропала её марионетка (строки склянки в Msg.MOBS больше нет).
static func burst(at: Vector2) -> void:
	Sfx.play_at("glass", at, -4.0, randf_range(0.92, 1.08))
	UI.spawn_burst(at, Color("#8FD0E0"), Vector2(0.0, -60.0))
	UI.spawn_burst(at, Color("#E6F6FA"), Vector2(0.0, -30.0))


func _draw() -> void:
	# Склянка 6 × 8: круглое донце, горлышко с пробкой; крутится в полёте.
	draw_set_transform(Vector2.ZERO, sin(_spin) * 0.6, Vector2.ONE)
	var rim: Color = Color("#3F6E7E")
	draw_rect(Rect2(-3.0, -1.0, 6.0, 5.0), rim)
	draw_rect(Rect2(-2.0, 0.0, 4.0, 3.0), Color("#4FA3D9"))
	draw_rect(Rect2(-2.0, 0.0, 1.0, 1.0), Color.WHITE)
	draw_rect(Rect2(-1.0, -4.0, 2.0, 3.0), rim)
	draw_rect(Rect2(-1.0, -5.0, 2.0, 1.0), Color("#B07A4A"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ------------------------------------------------------------------ СЕТЬ

## Строка Msg.MOBS: склянка идёт строкой звёздочки с флагом «склянка».
func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "vel": vel, "flask": true}


func net_apply(row: Dictionary) -> void:
	var to: Vector2 = row["pos"]
	global_position = to if global_position.distance_to(to) > 48.0 else global_position.lerp(to, 0.6)
	vel = row["vel"]
	queue_redraw()
