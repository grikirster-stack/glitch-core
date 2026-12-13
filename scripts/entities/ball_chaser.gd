class_name BallChaser
extends RefCounted
## Житель играет с мячиком (ADR-022, § 9): общее для жителя Мурграда (VillageCat) и
## горожанина (CityCat). Мячик лёг на его улице, а герой рядом — житель подбегает, встаёт у
## мячика и пинает его навесом к герою: пас.
##
## Жители в сеть не идут — у каждого игрока свои. Но мячик у всех один (его считает хост), и
## правило у всех одно: к лежащему мячику бежит житель, чьё место к нему ближе. Поэтому у
## каждого игрока у мячика оказывается один и тот же житель. Пинает тот, кто считает мир — и
## не раньше, чем житель добежал бы с любого места своей прогулки: к удару он стоит у мячика
## у всех. Клиент показывает взмах, когда мячик улетел из-под лап.
##
## Герой отошёл, но мячик у него на экране, — жители пасуют друг другу (§ 10): пас соседу, чьё
## место ближе, с таким расчётом, чтобы мячик остановился у него. Подошёл герой — пас ему.
## Улица жителя Мурграда тянется до середины пути к соседу: мячик между двумя жителями ничьим
## не остаётся.
##
## Мячик в постройке (нажимная плитка, ворота) жители не трогают; через стену и яму за ним не
## бегут; без зрителя не играют. Наград за игру нет.

enum St { IDLE, RUN, READY, SWING }

## Как часто житель оглядывается на мячики, с.
const LOOK: float = 0.25
## Встаёт в стольких px от мячика.
const STAND_OFF: float = 9.0
## Взмах лапой длится столько, с.
const SWING_TIME: float = 0.35
## Мячик «на полу жителя»: низ мячика не дальше стольких px от ступней.
const FLOOR_SLOP: float = 6.0
## Клиент: житель ещё бежит, но уже ближе стольких px к мячику — взмах показываем.
const SWING_NEAR: float = 20.0
## Что житель говорит, отдавая пас (переводит Tr.s); облачко висит SAY_TIME секунд.
# i18n: таблица
const CALLS: Array = ["Лови!", "Пас!", "Держи мячик!", "Давай ещё!"]
const SAY_TIME: float = 1.6

var state: int = St.IDLE
var ball: ToyBall = null
## Сколько раз житель пнул мячик (у клиента — сколько раз показал взмах).
var kicks: int = 0
## Место жителя (ближе к мячику — его мячик), улица, где мячик — его дело, где он гуляет сам,
## y ступней, группа таких же жителей.
var post: float = 0.0
var zone_lo: float = 0.0
var zone_hi: float = 0.0
var walk_lo: float = 0.0
var walk_hi: float = 0.0
var feet: float = 0.0
var group: StringName = &""
## Улица растёт до середины пути к соседу (жители Мурграда). У горожанина улица — его квартал.
var shared: bool = false
## Для скольких жителей группы улица уже посчитана (−1 — ещё нет).
var _zone_for: int = -1
var _look_t: float = 0.0
var _lain: float = 0.0
var _swing_t: float = 0.0
var _rest_t: float = 0.0
var _stand_x: float = 0.0
var _speed: float = 0.0
var _calls: int = 0


## Житель с местом at_post гуляет от w_lo до w_hi, мячики подбирает от z_lo до z_hi (px мира),
## ступни на y = feet_y; спорит за мячик с жителями группы cats. share — его улица тянется до
## середины пути к соседу (z_lo и z_hi тогда — улица жителя без соседей).
func setup(at_post: float, z_lo: float, z_hi: float, w_lo: float, w_hi: float, feet_y: float, cats: StringName,
		share: bool = false) -> void:
	post = at_post
	zone_lo = minf(z_lo, z_hi)
	zone_hi = maxf(z_lo, z_hi)
	walk_lo = minf(w_lo, w_hi)
	walk_hi = maxf(w_lo, w_hi)
	feet = feet_y
	group = cats
	shared = share
	_zone_for = -1


## Идёт взмах лапой (поза для рисунка).
func swinging() -> bool:
	return state == St.SWING


## Житель занят мячиком: бежит к нему, ждёт у него или бьёт.
func busy() -> bool:
	return state != St.IDLE


## Бросить мячик (ночь, житель ушёл домой): в покой, без взмаха.
func drop() -> void:
	state = St.IDLE
	ball = null
	_lain = 0.0


## Кадр жителя cat (Node2D с полями facing и walk_anim). true — житель занят мячиком: гулять и
## оглядываться на героя ему некогда.
func tick(cat: Node2D, delta: float) -> bool:
	_rest_t = maxf(0.0, _rest_t - delta)
	if state == St.SWING:
		_swing_t -= delta
		if _swing_t <= 0.0:
			drop()
			_rest_t = Balance.NPC_BALL_REST
		return true
	_look_t -= delta
	if state == St.IDLE:
		if ToyBall.live <= 0 or _look_t > 0.0 or _rest_t > 0.0:
			return false
		_look_t = LOOK
		ball = _find(cat)
		if ball == null:
			return false
		state = St.RUN
		_lain = 0.0
		_stand_x = _stand_point(ball, cat)
		_speed = run_speed(absf(_stand_x - cat.position.x))
	if ball == null or not is_instance_valid(ball) or ball.is_queued_for_deletion():
		drop()   # мячик забрали
		return false
	if not ball.resting():
		# Мячик улетел из-под лап: его пнули — взмах. Житель ещё далеко — просто отстаёт.
		if state == St.READY or absf(cat.position.x - _stand_x) <= SWING_NEAR:
			_swing(cat, signf(ball.vel.x), ball.playmate(ball.global_position, Balance.NPC_BALL_PASS) != null)
			return true
		drop()
		return false
	if _look_t <= 0.0:
		_look_t = LOOK
		if not _wanted(ball, cat) or not _mine(ball, cat):
			drop()
			return false
	_lain += delta
	var dx: float = _stand_x - cat.position.x
	if absf(dx) > 1.0:
		state = St.RUN
		cat.set("facing", 1 if dx > 0.0 else -1)
		var step: float = signf(dx) * minf(absf(dx), _speed * delta)
		cat.position.x += step
		cat.set("walk_anim", float(cat.get("walk_anim")) + absf(step) * 0.08)
		return true
	state = St.READY
	cat.set("walk_anim", 0.0)
	cat.set("facing", 1 if ball.global_position.x >= cat.position.x else -1)
	if Net.is_authority() and _lain >= _kick_wait(ball):
		_kick(cat)
	return true


## С какой скоростью житель бежит к мячику за d px: NPC_BALL_RUN, издалека — быстрее, чтобы
## уложиться в NPC_BALL_RUN_TIME, но не быстрее NPC_BALL_SPRINT.
static func run_speed(d: float) -> float:
	return clampf(d / Balance.NPC_BALL_RUN_TIME, Balance.NPC_BALL_RUN, Balance.NPC_BALL_SPRINT)


## Сколько мячик должен пролежать до удара: столько житель бежит к нему с дальнего края своей
## прогулки, и запас NPC_BALL_WAIT — на взгляд и на сеть.
func _kick_wait(b: ToyBall) -> float:
	var x: float = b.global_position.x
	var far: float = maxf(absf(x - walk_lo), absf(walk_hi - x)) + STAND_OFF
	return far / run_speed(far) + Balance.NPC_BALL_WAIT


## Мячик, за которым житель побежит, или null.
func _find(cat: Node2D) -> ToyBall:
	for n in cat.get_tree().get_nodes_in_group(ToyBall.GROUP):
		var b: ToyBall = n as ToyBall
		if b == null or b.is_queued_for_deletion() or not b.resting():
			continue
		if _wanted(b, cat) and _mine(b, cat):
			return b
	return null


## Мячик лежит на улице жителя, на его полу, не в постройке, дорога к нему свободна, и есть
## кому отдать пас: герою рядом или соседу, пока герой смотрит.
func _wanted(b: ToyBall, cat: Node2D) -> bool:
	if not _covers(b, cat.get_tree()) or b.in_scheme():
		return false
	if _target(b, cat).is_empty():
		return false
	return _path_clear(b.global_position.x)


## Мячик на улице жителя и на его полу.
func _covers(b: ToyBall, tree: SceneTree) -> bool:
	_refresh_zone(tree)
	var at: Vector2 = b.global_position
	return at.x >= zone_lo and at.x <= zone_hi and absf(at.y + ToyBall.RADIUS - feet) <= FLOOR_SLOP


## Улица жителя Мурграда: до середины пути к соседу слева и справа (на том же полу), но не
## дальше NPC_BALL_FAR от места; с той стороны, где соседа нет, — NPC_BALL_ZONE. Места жителей
## не меняются: считаем заново, только когда жителей в группе стало больше или меньше.
func _refresh_zone(tree: SceneTree) -> void:
	if not shared:
		return
	var cats: Array = tree.get_nodes_in_group(group)
	if cats.size() == _zone_for:
		return
	_zone_for = cats.size()
	var left: float = INF
	var right: float = INF
	for n in cats:
		var other: BallChaser = n.get("chaser") as BallChaser
		if other == null or other == self or absf(other.feet - feet) > FLOOR_SLOP:
			continue
		var gap: float = other.post - post
		if gap < 0.0:
			left = minf(left, -gap)
		elif gap > 0.0:
			right = minf(right, gap)
	zone_lo = post - (minf(left * 0.5, Balance.NPC_BALL_FAR) if is_finite(left) else Balance.NPC_BALL_ZONE)
	zone_hi = post + (minf(right * 0.5, Balance.NPC_BALL_FAR) if is_finite(right) else Balance.NPC_BALL_ZONE)


## Куда полетит мячик: {"x": куда, "hero": герою ли}; {} — отдавать некому. Герой ближе
## NPC_BALL_PASS — пас ему (стоит над мячиком — в сторону своего места). Герой дальше, но мячик
## у него на экране (NPC_BALL_WATCH), — пас соседу.
func _target(b: ToyBall, cat: Node2D) -> Dictionary:
	var at: Vector2 = b.global_position
	var hero: Node2D = b.playmate(at, Balance.NPC_BALL_PASS)
	if hero != null:
		var hx: float = hero.global_position.x
		if absf(hx - at.x) > 20.0:
			return {"x": hx, "hero": true}
		return {"x": at.x + (64.0 if post >= at.x else -64.0), "hero": true}
	if b.playmate(at, Balance.NPC_BALL_WATCH) == null:
		return {}
	var mate: BallChaser = _mate(b, cat)
	if mate == null:
		return {}
	return {"x": mate.post, "hero": false}


## Сосед, которому отдать пас: житель той же группы на том же полу, чьё место ближе всех к
## мячику (но не дальше NPC_BALL_MATE) и до которого пол ровный. null — некому.
func _mate(b: ToyBall, cat: Node2D) -> BallChaser:
	var x: float = b.global_position.x
	var best: BallChaser = null
	var best_d: float = Balance.NPC_BALL_MATE
	for n in cat.get_tree().get_nodes_in_group(group):
		if n == cat:
			continue
		var other: BallChaser = n.get("chaser") as BallChaser
		if other == null or absf(other.feet - feet) > FLOOR_SLOP:
			continue
		var d: float = absf(other.post - x)
		if d < best_d and d > STAND_OFF * 2.0 and _span_clear(x, other.post):
			best_d = d
			best = other
	return best


## Этот житель — ближний к мячику из тех, чья улица его накрыла (при равенстве — первый в
## списке группы). У всех игроков список и места одни и те же, поэтому и ответ один.
func _mine(b: ToyBall, cat: Node2D) -> bool:
	var mine: float = absf(post - b.global_position.x)
	var before_me: bool = true
	for n in cat.get_tree().get_nodes_in_group(group):
		if n == cat:
			before_me = false
			continue
		var other: BallChaser = n.get("chaser") as BallChaser
		if other == null or not other._covers(b, cat.get_tree()):
			continue
		var theirs: float = absf(other.post - b.global_position.x)
		if theirs < mine or (before_me and is_equal_approx(theirs, mine)):
			return false
	return true


## Дорога ровная от любого места прогулки жителя до мячика: под ногами пол, на пути нет стены.
## Жители ходят без физики — через яму и сквозь стену за мячиком не бегут.
func _path_clear(x: float) -> bool:
	return _span_clear(minf(walk_lo, x), maxf(walk_hi, x))


## От x0 до x1 пол жителя ровный: под ногами твёрдо, на высоте тела пусто.
func _span_clear(x0: float, x1: float) -> bool:
	var tile: float = float(World.TILE)
	var row: int = int(round(feet / tile))   # ряд пола: ступни стоят на его верхней кромке
	var from_c: int = int(floor(minf(x0, x1) / tile))
	var to_c: int = int(floor(maxf(x0, x1) / tile))
	for cx in range(from_c, to_c + 1):
		if not World.in_bounds(cx, row) or not World.is_solid_cell(Vector2i(cx, row)):
			return false
		if World.is_solid_cell(Vector2i(cx, row - 1)) or World.is_solid_cell(Vector2i(cx, row - 2)):
			return false
	return true


## Где встать: за мячиком, с той стороны, откуда бить туда, куда он полетит.
func _stand_point(b: ToyBall, cat: Node2D) -> float:
	var at: float = b.global_position.x
	var to: Dictionary = _target(b, cat)
	var dir: float = (1.0 if post >= at else -1.0) if to.is_empty() else signf(float(to["x"]) - at)
	return at - dir * STAND_OFF


## Удар (считает тот, кто считает мир). Герою — навесом, чтобы мячик прилетел к нему; соседу —
## так, чтобы мячик после отскоков остановился у его места. Отдавать стало некому — отбой.
func _kick(cat: Node2D) -> void:
	var to: Dictionary = _target(ball, cat)
	if to.is_empty():
		drop()
		return
	var dx: float = float(to["x"]) - ball.global_position.x
	var dir: float = 1.0 if dx >= 0.0 else -1.0
	var v: Vector2
	if bool(to["hero"]):
		v = ToyBall.lob(dx, Balance.NPC_BALL_UP)
		v.x = dir * clampf(absf(v.x), 70.0, 240.0)
	else:
		v = ToyBall.lob_to_rest(dx, Balance.NPC_BALL_UP)
	ball.bat(cat, v)
	_swing(cat, dir, bool(to["hero"]))


## Взмах лапой: поза на SWING_TIME секунд; пас герою — иногда со словом.
func _swing(cat: Node2D, dir: float, to_hero: bool) -> void:
	state = St.SWING
	_swing_t = SWING_TIME
	kicks += 1
	if dir != 0.0:
		cat.set("facing", 1 if dir > 0.0 else -1)
	cat.set("walk_anim", 0.0)
	if to_hero and cat.has_method("say") and float(cat.get("say_t")) <= 0.0 and kicks % 2 == 1:
		cat.say(Tr.s(String(CALLS[_calls % CALLS.size()])))
		cat.set("say_t", SAY_TIME)
		_calls += 1
