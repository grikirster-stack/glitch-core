class_name CatMob
extends Node2D
## Общее котиков-«мобов» (хотелка детей, docs/cats.md «Враги-котики»): котики-ниндзя
## (NinjaCat) и Большой Мур (GiantCat). Ходят по клеткам мира с гравитацией,
## шагают на ступеньку прыжком; рисуются тем же Avatar, что герой и жители Мурграда.
##
## ИИ считает хост (и одиночная игра). Клиент получает строки Msg.MOBS 20 раз в
## секунду (NetPhantoms) и ведёт марионетку: тянется к позиции хоста, флаги —
## поза, злость, сон, сердечки, дымок.

const GRAVITY: float = 900.0
const MAX_FALL: float = 600.0
const ACCEL: float = 900.0

enum Kind { NINJA, GIANT, WORM, KITTEN }

## Флаги строки сети.
const F_LEFT: int = 1
const F_WINDUP: int = 2
const F_HURT: int = 4
const F_ANGRY: int = 8
const F_SLEEP: int = 16
const F_HEARTS: int = 32
const F_FREED: int = 64
const F_SMOKE: int = 128

## Номера мобов для сети (u16, 0 — не объявлен).
static var _next_id: int = 1

var kind: int = Kind.NINJA
var size: Vector2 = Vector2(12.0, 22.0)
var vel: Vector2 = Vector2.ZERO
var facing: int = 1
var on_ground: bool = false
var walk_anim: float = 0.0
var breath: float = 0.0
var hurt_t: float = 0.0
var net_puppet: bool = false
var net_id: int = 0
## Хост: строка флагов последнего кадра (марионетка — пришедшая).
var flags: int = 0
var _net_target: Vector2 = Vector2.ZERO
## Сколько раз котика подбросила резина (сценарии).
var bounces: int = 0
var _smoke_pulse: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Хост: путь за последние кадры — взмах героя клиента целится в марионетку (как у птиц).
var _trail: PackedVector2Array = PackedVector2Array()


func _init_id() -> void:
	net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1


# --- Уступы домов (docs/adr/0026-city-ledges.md, § 9): ниндзя клана Крыш стоит на них,
# как герой.
## Котик знает уступы домов — подоконники, карнизы, скаты, трубы: упал на уступ — встал.
var ledge_walker: bool = false
## Стоит на уступе, а не на клетке мира; уступ наклонный — идёт по нему, не отрываясь.
var on_ledge: bool = false
var on_slope: bool = false
## Куда котику надо: 1 — выше (падая, цепляется за любой уступ и подтягивается), 0 — на
## своей высоте (ловят только уступы не выше места, откуда он пришёл), −1 — ниже.
var ledge_want: int = 0
## Высота, с которой котик пришёл: где он последний раз стоял, а на скате — его конёк.
var _ledge_from: float = -INF
## Спрыгивает с уступа: ещё столько секунд уступ, что был под лапами в точке _ledge_drop_at,
## его не ловит.
var _ledge_drop_t: float = 0.0
var _ledge_drop_at: Vector2 = World.LEDGE_NO_SKIP
const LEDGE_DROP_TIME: float = 0.25
## Сколько раз котик встал на уступ и сколько раз спрыгнул с него сам (сценарии).
var ledge_lands: int = 0
var ledge_drops: int = 0


## Спрыгнуть с уступа на то, что ниже: сквозь него, как герой клавишей «вниз».
func _ledge_drop() -> void:
	if not on_ledge or not on_ground:
		return
	_ledge_drop_t = LEDGE_DROP_TIME
	_ledge_drop_at = global_position + Vector2(0.0, size.y * 0.5 + 1.0)
	on_ground = false
	on_ledge = false
	on_slope = false
	ledge_drops += 1


## Ходьба: скорость к want_vx, гравитация, ступенька — прыжком jump_v.
func _walk(delta: float, want_vx: float, jump_v: float) -> void:
	vel.x = move_toward(vel.x, want_vx, ACCEL * delta)
	vel.y = minf(vel.y + GRAVITY * delta, MAX_FALL)
	var res: Dictionary = World.move_body(global_position, vel * delta, size)
	if ledge_walker:
		res = _ledge_walk(res, delta)
	global_position = res["position"]
	if res["hit_y"]:
		if vel.y >= Balance.RUBBER_THING_MIN and World.rubber_touch(global_position, size, Vector2i(0, 1)):
			# Резина подбрасывает и котика-моба: упал на батут — попрыгал (docs/rubber.md).
			vel.y = -vel.y * Balance.RUBBER_THING_K
			on_ground = false
			bounces += 1
		else:
			if vel.y > 0.0:
				on_ground = true
			vel.y = 0.0
	elif absf(vel.y) > 1.0:
		on_ground = false
	if res["hit_x"]:
		if on_ground and absf(want_vx) > 1.0:
			vel.y = jump_v
			on_ground = false
		else:
			vel.x = 0.0
	var w: float = float(World.W * World.TILE)
	global_position.x = clampf(global_position.x, 8.0, w - 8.0)
	walk_anim += absf(vel.x) * delta * 0.08
	_trail.append(global_position)
	if _trail.size() > 24:
		_trail.remove_at(0)


## Ход по уступам после хода по клеткам (res — ответ World.move_body): как у героя —
## World.ledge_land. Заодно помнит, стоит ли котик на уступе и с какой высоты он пришёл.
func _ledge_walk(res: Dictionary, delta: float) -> Dictionary:
	_ledge_drop_t = maxf(0.0, _ledge_drop_t - delta)
	var was_ledge: bool = on_ledge
	var from: float = -INF if ledge_want > 0 else _ledge_from
	var skip: Vector2 = _ledge_drop_at if _ledge_drop_t > 0.0 else World.LEDGE_NO_SKIP
	res = World.ledge_land(global_position, vel * delta, size, res, on_ground, from, skip, on_slope and on_ground)
	on_ledge = bool(res.get("ledge", false))
	on_slope = on_ledge and bool(res.get("slope", false))
	if bool(res["hit_y"]) and vel.y >= 0.0:
		var feet: float = (res["position"] as Vector2).y + size.y * 0.5
		_ledge_from = minf(feet, float(res.get("ledge_top", INF)))
	if on_ledge and not was_ledge:
		ledge_lands += 1
	return res


## Попал ли взмах в точку p (lagged — взмах героя клиента: и по пути за ~0,4 с).
func hit_test(p: Vector2, r: float, lagged: bool = false) -> bool:
	var box: Rect2 = Rect2(global_position - size * 0.5, size).grow(r * 0.5)
	if box.has_point(p):
		return true
	if lagged:
		for q in _trail:
			if Rect2(q - size * 0.5, size).grow(r * 0.5).has_point(p):
				return true
	return false


## Ближайший живой герой, которого можно задеть (на связи), ближе limit. seen_only — только
## те, кого видно: героя-мышку (мышиное зелье, ADR-029) охотник не замечает.
static func nearest_hero(at: Vector2, limit: float = INF, seen_only: bool = false) -> Node2D:
	var best: Node2D = null
	var best_d: float = limit
	var heroes: Array = Game.players
	if heroes.is_empty() and Game.local_player != null:
		heroes = [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")):
			continue
		if h.has_method("net_targetable") and not h.net_targetable():
			continue
		if seen_only and h.has_method("unseen") and h.unseen():
			continue
		var d: float = (h as Node2D).global_position.distance_to(at)
		if d < best_d:
			best_d = d
			best = h
	return best


## Звук в точке: у хоста — и клиентам.
func _sound(id: String, v: float = 0.0, p: float = 1.0) -> void:
	Sfx.play_at(id, global_position, v, p)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, v, p)


## Сколько клеток вниз от героя ищем землю, чтобы встать: герой на крыше дома в четыре
## этажа или на столбе из своих блоков — котик встаёт под ним, на улице.
const STAND_DOWN: int = 24
## Котик, который знает уступы, встаёт на уступ не дальше стольких px по высоте от героя;
## земля не дальше стольких px от ступней героя — «герой стоит на земле».
const STAND_LEDGE: float = 56.0


## Точка p снаружи, а не в шахте или пещере: не глубже двух клеток под природной землёй (тем же
## правилом ночная птица решает, видно ли героя с неба, — Bird._hero_under_sky).
static func outside(p: Vector2) -> bool:
	var cx: int = int(floor(p.x / float(World.TILE)))
	return cx >= 0 and cx < World.surface.size() and p.y <= float((World.surface[cx] + 2) * World.TILE)


## Куда встать в столбце x возле высоты y0 (середина тела героя): центр тела или
## Vector2.INF — некуда. Обычно — на землю. Котик, который знает уступы, встаёт на уступ,
## когда герой высоко над землёй: на ближний к нему по высоте. open_air — герой снаружи, и
## встать надо снаружи: на вершину холма, а не в пещеру под ней.
func _stand_at(x: float, y0: float, open_air: bool = false) -> Vector2:
	var ground: Vector2 = _ground_at(x, y0, open_air)
	if not ledge_walker:
		return ground
	var feet: float = y0 + size.y * 0.5
	if ground.is_finite() and absf(ground.y + size.y * 0.5 - feet) <= STAND_LEDGE:
		return ground
	var ledge: float = World.ledge_near(feet, x, size.x * 0.5, STAND_LEDGE)
	var on_it: Vector2 = Vector2(x, ledge - size.y * 0.5 - 0.01)
	if ledge != INF and not World.rect_solid(Rect2(on_it - size * 0.5, size)):
		return on_it
	return ground


## Первая твёрдая клетка (с воздухом над ней) в столбце x: от пяти клеток выше y0 до
## STAND_DOWN ниже. Центр тела на ней или Vector2.INF — земли нет. open_air — смотрим с верха
## столбца: от природной земли, а стоит на ней постройка — от её верха.
func _ground_at(x: float, y0: float, open_air: bool = false) -> Vector2:
	var cx: int = clampi(int(floor(x / float(World.TILE))), 1, World.W - 2)
	var cy0: int = int(floor(y0 / float(World.TILE)))
	var top: int = cy0 - 5
	if open_air and cx < World.surface.size():
		top = mini(top, World.surface[cx])
		for _up in STAND_DOWN:
			if not World.is_solid_cell(Vector2i(cx, top)):
				break
			top -= 1
	for cy in range(top, cy0 + STAND_DOWN + 1):
		if cy < 2 or cy >= World.H - 1:
			continue
		if World.is_solid_cell(Vector2i(cx, cy)) and not World.is_solid_cell(Vector2i(cx, cy - 1)) \
				and not World.is_solid_cell(Vector2i(cx, cy - 2)) and (size.y < 30.0 or not World.is_solid_cell(Vector2i(cx, cy - 3))):
			return Vector2(float(cx * World.TILE) + 8.0, float(cy * World.TILE) - size.y * 0.5 - 0.5)
	return Vector2.INF


# ------------------------------------------------------------------ СЕТЬ

func net_row() -> Dictionary:
	return {"kind": kind, "id": net_id, "pos": global_position, "flags": flags | (F_LEFT if facing < 0 else 0)}


## Марионетка: строка хоста. Дымок (телепорт) — сразу на место, иначе тянемся.
func net_apply(row: Dictionary) -> void:
	var f: int = int(row["flags"])
	var smoke_up: bool = (f & F_SMOKE) != 0 and (flags & F_SMOKE) == 0
	flags = f
	facing = -1 if (f & F_LEFT) != 0 else 1
	_net_target = row["pos"]
	if smoke_up:
		CatMob.puff(global_position)
		global_position = _net_target
		CatMob.puff(global_position)
	if (f & F_HURT) != 0:
		hurt_t = 0.25


func _puppet_tick(delta: float) -> void:
	var before: Vector2 = global_position
	global_position = global_position.lerp(_net_target, minf(1.0, delta * 12.0))
	walk_anim += absf(global_position.x - before.x) * 0.08
	breath += delta
	hurt_t = maxf(0.0, hurt_t - delta)
	OnScreen.redraw_once(self)


# ------------------------------------------------------------------ ДЫМОК

## Облачко дыма (телепорт ниндзя, расколдовал, рассвет): серые квадратики расходятся.
static func puff(at: Vector2) -> void:
	if not PixelCanvas.can_draw():
		return
	var p: Puff = Puff.new()
	p.position = at
	World.add_world_node(p)


## Сердечко 7×6 px над котиком (подружился, доволен): общее для ниндзя и Большого Мура.
func _heart(p: Vector2) -> void:
	var c: Color = Color("#FF6A8A")
	draw_rect(Rect2(p + Vector2(0, 0), Vector2(2, 1)), c)
	draw_rect(Rect2(p + Vector2(3, 0), Vector2(2, 1)), c)
	draw_rect(Rect2(p + Vector2(-1, 1), Vector2(7, 2)), c)
	draw_rect(Rect2(p + Vector2(0, 3), Vector2(5, 1)), c)
	draw_rect(Rect2(p + Vector2(1, 4), Vector2(3, 1)), c)
	draw_rect(Rect2(p + Vector2(2, 5), Vector2(1, 1)), c)


class Puff extends Node2D:
	var t: float = 0.0

	func _ready() -> void:
		z_index = 7

	func _process(delta: float) -> void:
		t += delta
		if t > 0.55:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var k: float = t / 0.55
		var a: float = 1.0 - k
		for i in 8:
			var ang: float = TAU * float(i) / 8.0
			var r: float = 4.0 + 16.0 * k
			var s: float = roundf(5.0 - 3.0 * k)
			var p: Vector2 = (Vector2(cos(ang), sin(ang) * 0.7) * r).round()
			draw_rect(Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s)), Color(0.82, 0.80, 0.86, a))
		draw_rect(Rect2(-4.0, -4.0, 8.0, 8.0), Color(0.92, 0.90, 0.95, a * 0.8))
