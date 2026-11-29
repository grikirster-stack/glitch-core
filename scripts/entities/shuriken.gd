class_name Shuriken
extends Node2D
## Звёздочка котика-ниндзя. Летит прямо (Balance.SHURIKEN_SPEED), бьёт первого героя
## на пути (SHURIKEN_DMG, отбрасывает), втыкается в стену и гаснет. Взмах героя рядом
## со звёздочкой отражает её обратно — летит в бросившего и расколдовывает его сразу.
## Считает хост; клиент рисует марионетку по строкам Msg.MOBS.

## Номера звёздочек для сети.
static var _next_id: int = 1

var vel: Vector2 = Vector2.ZERO
var life: float = Balance.SHURIKEN_LIFE
var reflected: bool = false
## Воткнулась в стену: сколько ещё видна, с (0 — летит).
var stuck: float = 0.0
var thrower: Node2D = null
## Кто отразил (ему — рыбки за расколдованного).
var hitter: Node2D = null
var net_puppet: bool = false
var net_id: int = 0
var _spin: float = 0.0


static func create(at: Vector2, v: Vector2, by: Node2D) -> Shuriken:
	var s: Shuriken = Shuriken.new()
	s.position = at
	s.vel = v
	s.thrower = by
	s.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	return s


func _ready() -> void:
	add_to_group("shuriken")
	z_index = 6


func _physics_process(delta: float) -> void:
	_spin += delta * (0.0 if stuck > 0.0 else 18.0)
	if net_puppet:
		global_position += vel * delta
		queue_redraw()
		return
	if stuck > 0.0:
		stuck -= delta
		if stuck <= 0.0:
			queue_free()
		queue_redraw()
		return
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	var np: Vector2 = global_position + vel * delta
	if World.is_solid_cell(World.world_to_cell(np)):
		stuck = 0.8
		vel = Vector2.ZERO
		Sfx.play_at("place", global_position, -14.0, 2.2)
		queue_redraw()
		return
	global_position = np
	if reflected:
		for n in get_tree().get_nodes_in_group("ninja"):
			if bool(n.get("alive")) and (n as Node2D).global_position.distance_to(global_position) < 13.0:
				n.take_damage(Balance.SHURIKEN_REFLECT_DMG, global_position - vel.normalized() * 40.0, hitter)
				queue_free()
				return
	else:
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		for h in heroes:
			if h == null or not is_instance_valid(h) or bool(h.get("dead")):
				continue
			if h.has_method("net_targetable") and not h.net_targetable():
				continue
			var box: Rect2 = Rect2((h as Node2D).global_position - Player.SIZE * 0.5, Player.SIZE).grow(2.0)
			if box.has_point(global_position):
				h.damage(Balance.SHURIKEN_DMG, vel.normalized() * Balance.SHURIKEN_KNOCK, "ninja")
				queue_free()
				return
	queue_redraw()


## Взмах героя by отразил звёздочку: обратно в бросившего, быстрее.
func reflect(by: Node2D) -> void:
	if reflected or stuck > 0.0:
		return
	reflected = true
	hitter = by
	life = 2.0
	var speed: float = Balance.SHURIKEN_SPEED * 1.4
	if thrower != null and is_instance_valid(thrower) and bool(thrower.get("alive")):
		vel = (thrower.global_position - global_position).normalized() * speed
	else:
		vel = -vel.normalized() * speed


func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "vel": vel, "reflected": reflected, "stuck": stuck > 0.0}


func net_apply(row: Dictionary) -> void:
	global_position = global_position.lerp(row["pos"], 0.6)
	vel = row["vel"]
	reflected = bool(row.get("reflected", false))
	stuck = 1.0 if bool(row.get("stuck", false)) else 0.0


# ------------------------------------------------------------------ РИСУНОК

const STEEL: Color = Color("#C8CED8")
const STEEL_D: Color = Color("#7A8290")
const OUT: Color = Color("#2A1E24")
const GOLD: Color = Color("#FFD84A")


## Звёздочка 7×7: «плюс» и «крестик» по очереди — крутится.
func _draw() -> void:
	var c: Color = GOLD if reflected else STEEL
	var x_shape: bool = int(_spin) % 2 == 1
	var pts: Array = [Vector2(0, -3), Vector2(0, 3), Vector2(-3, 0), Vector2(3, 0)]
	if x_shape:
		pts = [Vector2(-2, -2), Vector2(2, 2), Vector2(-2, 2), Vector2(2, -2)]
	for p in pts:
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(3, 3)), OUT)
	draw_rect(Rect2(-2, -2, 5, 5), OUT)
	for p in pts:
		draw_rect(Rect2(p, Vector2(1, 1)), c)
	draw_rect(Rect2(-1, -1, 3, 3), c)
	draw_rect(Rect2(0, 0, 1, 1), STEEL_D)
