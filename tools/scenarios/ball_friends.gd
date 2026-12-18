extends ScenarioBase
## Большой Мур и жители играют с мячиком (docs/adr/0022-toy-ball.md, § 9).
##  * спокойный Мур отбивает мячик у своих лап: замах (флаг строки сети), удар навесом к
##    герою — пас; герою один раз говорят, что Мур с ним играет;
##  * мячик в стороне — Мур подходит к нему; дальше своей прогулки от дома — не идёт;
##  * мячик, летящий в Мура, отскакивает от пуза;
##  * спящий и сердитый Мур не играют, без героя рядом — тоже; мячик на нажимной плитке Мур не
##    трогает; каждый третий удар серии — сердечки; наигрался — отдыхает;
##  * взмах героя по мячику у лап Мура бьёт по мячику, а не обижает Мура; без мячика — обижает;
##  * гол после удара Мура: «Гол! Удар — Большой Мур»;
##  * житель Мурграда: мячик лёг на его улице — подбегает, встаёт у мячика и отдаёт пас герою;
##    мячик забрали — возвращается без взмаха; из двух жителей бежит ближний; мячик на плитке,
##    за стеной и без героя рядом жители не трогают;
##  * жители пасуют друг другу (§ 10): герой смотрит издалека — пас соседу, мячик останавливается
##    у его места, сосед отвечает; герой подошёл — пас ему; зрителя нет — мячик лежит; улицы
##    соседей сходятся посередине; расчёт «где остановится мячик» сходится с физикой;
##  * горожанин делает то же на своей улице, а ночью он дома; издалека бежит быстрее, но
##    героя не обгоняет;
##  * наград за игру нет.
## Зал вырезан в камне под землёй: ровный пол, ни рельефа, ни деревьев.

const HALL_W: int = 72
const HALL_H: int = 10
## Места в зале, px от левой стены: Мур, два жителя, улица горожанина.
const MUR_X: float = 420.0
const CAT_A: float = 760.0
const CAT_B: float = 840.0
const STREET_FROM: float = 950.0
const STREET_TO: float = 1130.0

var _x0: int = 0
var _floor: int = 0
var _time0: float = 0.3


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 130
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	player.hp = Player.MAX_HP
	var fish0: int = Profile.read_fish()
	var bag0: int = _bag_total()
	GiantCat._ball_told.clear()
	var mur: GiantCat = _mur()
	await _mur_bats(mur)
	await _mur_walks(mur)
	await _mur_belly(mur)
	await _mur_not_now(mur)
	await _mur_series(mur)
	await _mur_and_paw(mur)
	_mur_goal(mur)
	mur.queue_free()
	_clear_balls()
	await wait(0.2)
	var a: VillageCat = _cat(0, CAT_A)
	await _villager(a)
	var b: VillageCat = _cat(1, CAT_B)
	await _villager_rules(a, b)
	await _cats_pass(a, b)
	a.queue_free()
	b.queue_free()
	await _citizen()
	_clear_balls()
	await wait(0.2)
	ok("наград за игру нет: рыбок и вещей в рюкзаке столько же", Profile.read_fish() == fish0 and _bag_total() == bag0,
			"рыбок %d → %d, вещей %d → %d" % [fish0, Profile.read_fish(), bag0, _bag_total()])
	ok("счётчик мячиков мира сходится: мячиков не осталось", ToyBall.live == get_tree().get_nodes_in_group(ToyBall.GROUP).size()
			and ToyBall.live == 0, "счётчик %d" % ToyBall.live)
	_cleanup()
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()
	finish()


func _cleanup() -> void:
	_clear_balls()
	for g in ["giant_cat", "city_cat"]:
		for n in get_tree().get_nodes_in_group(g):
			if _in_hall((n as Node2D).global_position):
				n.queue_free()
	for n in get_tree().get_nodes_in_group("village_cat"):
		if _in_hall((n as Node2D).global_position):
			n.queue_free()
	for c in World.machines.keys():
		if c.x >= _x0 and c.x < _x0 + HALL_W and c.y <= _floor and c.y >= _floor - HALL_H:
			remove_machine(c)


func _in_hall(p: Vector2) -> bool:
	var c: Vector2i = World.world_to_cell(p)
	return c.x >= _x0 and c.x < _x0 + HALL_W and c.y <= _floor and c.y >= _floor - HALL_H


## x мира для точки в x px от левой стены зала; y верхней кромки пола.
func _wx(x: float) -> float:
	return float(_x0 * World.TILE) + x


func _floor_y() -> float:
	return float(_floor * World.TILE)


## Точка на полу зала в x px от левой стены, для тела высотой h.
func _at(x: float, h: float = Player.SIZE.y) -> Vector2:
	return Vector2(_wx(x), _floor_y() - h * 0.5 - 0.5)


## Клетка над полом зала, в которую попадает точка x px от левой стены.
func _cell(x: float) -> Vector2i:
	return Vector2i(_x0 + int(floor(x / float(World.TILE))), _floor - 1)


func _stand_hero(x: float) -> void:
	clear_input()
	player.global_position = _at(x)
	player.vel = Vector2.ZERO


## Мячик в x px от левой стены: на полу (lift — выше пола), со скоростью v.
func _ball(x: float, v: Vector2 = Vector2.ZERO, lift: float = 0.0) -> ToyBall:
	var at: Vector2 = Vector2(_wx(x), _floor_y() - ToyBall.RADIUS - 0.5 - lift)
	var ball: ToyBall = ToyBall.create(at, v)
	World.add_world_node(ball)
	ball.global_position = at
	ball.vel = v
	return ball


func _clear_balls() -> void:
	for b in get_tree().get_nodes_in_group(ToyBall.GROUP):
		b.queue_free()


func _bag_total() -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


# ------------------------------------------------------------------ БОЛЬШОЙ МУР

## Мур в зале: стоит у своего дома и никуда не идёт, пока не увидит мячик.
func _mur() -> GiantCat:
	var at: Vector2 = _at(MUR_X, 42.0)
	var g: GiantCat = GiantCat.create(at, 5)
	World.add_world_node(g)
	g.global_position = at
	g.home = at
	g._target_x = at.x
	g._idle_t = 600.0
	return g


## Вернуть Мура домой спокойным и готовым играть.
func _mur_home(g: GiantCat, x: float = MUR_X) -> void:
	g.global_position = _at(x, 42.0)
	g.vel = Vector2.ZERO
	g.state = GiantCat.St.WANDER
	g.anger = 0.0
	g.offender = null
	g._target_x = g.global_position.x
	g._idle_t = 600.0
	g._bat_t = 0.0
	g._bat_cd = 0.0
	g._ball_rest = 0.0
	g._ball = null
	g._ball_look_t = 0.0


## Ждать удара Мура по мячику ball: true — отбил. В seen — был ли замах в строке сети и
## скорость мячика сразу после удара.
func _await_bat(g: GiantCat, ball: ToyBall, seen: Dictionary, timeout: float) -> bool:
	var n0: int = g.bats
	seen["windup"] = false
	seen["vel"] = Vector2.ZERO
	seen["min_x"] = g.global_position.x
	return await wait_until(func() -> bool:
		if (int(g.net_row()["flags"]) & CatMob.F_WINDUP) != 0:
			seen["windup"] = true
		seen["min_x"] = minf(float(seen["min_x"]), g.global_position.x)
		if g.bats > n0:
			seen["vel"] = ball.vel if is_instance_valid(ball) else Vector2.ZERO
			return true
		return false, timeout)


func _mur_bats(g: GiantCat) -> void:
	_stand_hero(MUR_X + 110.0)
	UI.hud.clear_notes()
	await wait(0.4)
	ok("мячиков нет — спокойный Мур стоит и лапой не машет", g.bats == 0 and not g.angry()
			and (int(g.net_row()["flags"]) & CatMob.F_WINDUP) == 0)
	var ball: ToyBall = _ball(MUR_X - 18.0)
	var seen: Dictionary = {}
	var hit: bool = await _await_bat(g, ball, seen, 3.0)
	ok("мячик у лап — Мур замахивается (флаг строки сети) и отбивает его", hit and bool(seen["windup"]) and g.bats == 1,
			"ударов %d, замах %s" % [g.bats, str(seen["windup"])])
	var v: Vector2 = seen["vel"]
	ok("удар — навесом в сторону героя", v.x > 60.0 and v.y < -120.0 and ball.last_toucher == g, str(v))
	var reached: bool = await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.global_position.x > player.global_position.x - 30.0, 3.0)
	ok("мячик долетел до героя: это пас", reached, "мячик %.0f, герой %.0f" % [ball.global_position.x, player.global_position.x])
	ok("герою сказано, что Мур играет с ним", note_has("Большой Мур отбил мячик лапой"), _notes())
	_clear_balls()
	await wait(0.2)


func _mur_walks(g: GiantCat) -> void:
	_mur_home(g)
	_stand_hero(MUR_X + 110.0)
	var x0: float = g.global_position.x
	var ball: ToyBall = _ball(MUR_X - 84.0)
	var seen: Dictionary = {}
	var hit: bool = await _await_bat(g, ball, seen, 7.0)
	ok("мячик в пяти клетках — Мур подходит к нему и отбивает", hit and float(seen["min_x"]) < x0 - 30.0,
			"подошёл на %.0f px" % (x0 - float(seen["min_x"])))
	_clear_balls()
	# Поводок: Мур у края своей прогулки, мячик — за ней.
	_mur_home(g, MUR_X - 150.0)
	await wait(0.2)
	var n0: int = g.bats
	var x1: float = g.global_position.x
	var far: ToyBall = _ball(MUR_X - Balance.GIANT_WANDER - Balance.GIANT_PAW_REACH - 24.0)
	await wait(1.6)
	ok("мячик дальше прогулки от дома — Мур за ним не идёт: увести его мячиком нельзя", g.bats == n0
			and absf(g.global_position.x - x1) < 4.0 and far.global_position.distance_to(g.global_position) < Balance.GIANT_BALL_SEE,
			"сдвинулся на %.0f px, до мячика %.0f px" % [absf(g.global_position.x - x1), far.global_position.distance_to(g.global_position)])
	_clear_balls()
	await wait(0.1)


func _mur_belly(g: GiantCat) -> void:
	_mur_home(g)
	g._ball_rest = 60.0   # не отбивает: смотрим только на отскок
	_stand_hero(MUR_X - 130.0)
	await wait(0.2)
	var ball: ToyBall = _ball(MUR_X - 70.0, Vector2(230.0, -30.0), 22.0)
	var seen: Dictionary = {"vx": 0.0}
	var bounced: bool = await wait_until(func() -> bool:
		if ball.bellies >= 1:
			seen["vx"] = ball.vel.x
			return true
		return false, 2.0)
	ok("мячик летит в Мура — отскакивает от пуза и падает у лап", bounced and float(seen["vx"]) < 0.0
			and float(seen["vx"]) > -230.0 * 0.5, "скорость после отскока %.0f px/с" % float(seen["vx"]))
	_clear_balls()
	await wait(0.1)


func _mur_not_now(g: GiantCat) -> void:
	# Спит: мячик у лап лежит. Днём Мур сам просыпается — сценарий держит его спящим.
	_mur_home(g)
	_stand_hero(MUR_X + 110.0)
	var n0: int = g.bats
	_ball(MUR_X - 18.0)
	for i in 30:
		g.state = GiantCat.St.NAP
		await wait(0.05)
	ok("спящий Мур не играет: мячик лежит у лап", g.bats == n0 and g.sleeping())
	_clear_balls()
	# Сердится: идёт за обидчиком мимо мячика.
	_mur_home(g)
	await wait(0.1)
	n0 = g.bats
	_ball(MUR_X + 18.0)
	g.provoke(player)
	await wait(1.2)
	ok("сердитый Мур не играет: идёт за обидчиком мимо мячика", g.bats == n0 and g.angry())
	_clear_balls()
	# Героя рядом нет — играть не с кем; подошёл — отбил.
	_mur_home(g)
	_stand_hero(MUR_X + Balance.GIANT_BALL_PASS + 100.0)
	await wait(0.1)
	n0 = g.bats
	var ball: ToyBall = _ball(MUR_X - 18.0)
	await wait(1.5)
	var alone_bats: int = g.bats - n0
	_stand_hero(MUR_X + 110.0)
	var seen: Dictionary = {}
	var hit: bool = await _await_bat(g, ball, seen, 3.0)
	ok("без героя рядом Мур не играет; герой подошёл — отбил", alone_bats == 0 and hit, "без героя ударов %d" % alone_bats)
	_clear_balls()
	# Мячик на нажимной плитке — в схеме: Мур его не трогает.
	_mur_home(g)
	await wait(0.1)
	var c: Vector2i = _cell(MUR_X - 18.0)
	var plate: PressurePlate = put_machine("Plate", c, 0) as PressurePlate
	var on_plate: ToyBall = _ball(World.cell_to_world(c).x - _wx(0.0))
	n0 = g.bats
	await wait(1.6)
	var plate_bats: int = g.bats - n0
	var pressed: bool = plate != null and plate.on and on_plate.in_scheme()
	remove_machine(c)
	hit = await _await_bat(g, on_plate, seen, 3.0)
	ok("мячик на нажимной плитке Мур не трогает; плитку убрали — отбил", plate_bats == 0 and pressed and hit,
			"на плитке ударов %d, плитка нажата: %s" % [plate_bats, str(pressed)])
	_clear_balls()
	await wait(0.1)


func _mur_series(g: GiantCat) -> void:
	_mur_home(g)
	_stand_hero(MUR_X + 110.0)
	g._bat_run = 0
	g._bat_last = -1.0e9
	g._hearts_t = 0.0
	var early: bool = false
	var all_hit: bool = true
	var seen: Dictionary = {}
	for k in Balance.GIANT_BALL_HAPPY:
		_clear_balls()
		var ball: ToyBall = _ball(MUR_X - 18.0)
		all_hit = await _await_bat(g, ball, seen, 4.0) and all_hit
		if k < Balance.GIANT_BALL_HAPPY - 1 and g._hearts_t > 0.0:
			early = true
	ok("три удара подряд — Мур доволен: сердечки (и флаг строки сети)", all_hit and not early and g._bat_run == Balance.GIANT_BALL_HAPPY
			and g._hearts_t > 0.0 and (int(g.net_row()["flags"]) & CatMob.F_HEARTS) != 0,
			"серия %d, сердечки %.1f с" % [g._bat_run, g._hearts_t])
	# Наигрался: после GIANT_BALL_TIRED ударов серии на мячик не смотрит.
	_clear_balls()
	g._bat_run = Balance.GIANT_BALL_TIRED - 1
	g._bat_last = Game.game_time
	var last: ToyBall = _ball(MUR_X - 18.0)
	var hit: bool = await _await_bat(g, last, seen, 4.0)
	_clear_balls()
	var n0: int = g.bats
	_ball(MUR_X - 18.0)
	await wait(1.6)
	ok("наигрался — отдыхает: на мячик у лап не смотрит", hit and g._ball_rest > 0.0 and g.bats == n0,
			"отдыхать ещё %.0f с" % g._ball_rest)
	_clear_balls()
	await wait(0.1)


func _mur_and_paw(g: GiantCat) -> void:
	_mur_home(g)
	g._ball_rest = 60.0   # Мур отдыхает: бить по мячику будет герой
	_stand_hero(MUR_X + 46.0)
	await wait(0.3)
	var ball: ToyBall = _ball(MUR_X + 14.0)
	await wait(0.4)
	var kicks0: int = player.balls_kicked
	player.inv.selected = empty_slot()
	aim(ball.global_position)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	ok("взмах героя по мячику у лап Мура бьёт по мячику — Мур не обижен", player.balls_kicked == kicks0 + 1 and not g.angry(),
			"ударов по мячику %d" % (player.balls_kicked - kicks0))
	_clear_balls()
	await wait(0.4)
	# Мячика под курсором нет — взмах по Муру его обижает, как и раньше.
	aim(g.global_position)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.2)
	ok("а без мячика взмах по Муру его обижает, как раньше", g.angry())
	clear_input()
	_mur_home(g)
	await wait(0.1)


func _mur_goal(g: GiantCat) -> void:
	var c: Vector2i = _cell(MUR_X + 160.0)
	var goal: ToyGoal = put_machine("Goal", c, 0) as ToyGoal
	UI.hud.clear_notes()
	if goal != null:
		goal._tell_goal(g)
	ok("гол после удара Мура: героям говорят, что забил Большой Мур", goal != null and note_has("Гол! Удар — Большой Мур"), _notes())
	remove_machine(c)


# ------------------------------------------------------------------ ЖИТЕЛИ МУРГРАДА

## Житель номер index в x px от левой стены зала: стоит на своём месте.
func _cat(index: int, x: float) -> VillageCat:
	var at: Vector2 = Vector2(_wx(x), _floor_y() - 11.0)
	var c: VillageCat = VillageCat.create(index, at)
	World.add_world_node(c)
	c.position = at
	c._idle_t = 600.0
	return c


## Ждать пинка жителя: в seen — бежал ли, стоял ли у мячика, взмах, скорость мячика и место
## жителя в миг удара.
func _await_kick(chaser: BallChaser, cat: Node2D, ball: ToyBall, seen: Dictionary, timeout: float) -> bool:
	var n0: int = chaser.kicks
	seen["run"] = false
	seen["ready"] = false
	seen["swing"] = false
	seen["vel"] = Vector2.ZERO
	seen["x"] = 0.0
	return await wait_until(func() -> bool:
		if chaser.state == BallChaser.St.RUN:
			seen["run"] = true
		if chaser.state == BallChaser.St.READY:
			seen["ready"] = true
		if chaser.kicks > n0:
			seen["swing"] = chaser.swinging()
			seen["vel"] = ball.vel if is_instance_valid(ball) else Vector2.ZERO
			seen["x"] = cat.position.x
			return true
		return false, timeout)


func _villager(a: VillageCat) -> void:
	_stand_hero(CAT_A + 150.0)
	await wait(0.5)
	ok("мячика нет — житель стоит на своём месте", not a.chaser.busy() and a.chaser.kicks == 0
			and absf(a.position.x - _wx(CAT_A)) < 1.0)
	var ball: ToyBall = _ball(CAT_A + 30.0)
	var seen: Dictionary = {}
	var kicked: bool = await _await_kick(a.chaser, a, ball, seen, 5.0)
	ok("мячик лёг на его улице — житель подбегает и встаёт у мячика", kicked and bool(seen["run"]) and bool(seen["ready"])
			and absf(float(seen["x"]) - (_wx(CAT_A + 30.0) - BallChaser.STAND_OFF)) < 2.0,
			"бежал %s, ждал %s, встал в %.0f px от места" % [str(seen["run"]), str(seen["ready"]), float(seen["x"]) - _wx(CAT_A)])
	var v: Vector2 = seen["vel"]
	ok("и отдаёт пас герою: взмах лапой, мячик летит навесом", bool(seen["swing"]) and v.x > 50.0 and v.y < -80.0
			and ball.last_toucher == a, str(v))
	var reached: bool = await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.global_position.x > player.global_position.x - 30.0, 3.0)
	ok("мячик долетел до героя", reached, "мячик %.0f, герой %.0f" % [ball.global_position.x, player.global_position.x])
	_clear_balls()
	await wait(0.2)
	# Мячик забрали, пока житель бежал: без взмаха возвращается к своим делам.
	a.chaser._rest_t = 0.0
	var n0: int = a.chaser.kicks
	var taken: ToyBall = _ball(CAT_A - 40.0)
	var ran: bool = await wait_until(func() -> bool: return a.chaser.state == BallChaser.St.RUN, 2.0)
	taken.queue_free()
	await wait(0.3)
	ok("мячик забрали, пока житель бежал, — он без взмаха возвращается к прогулке", ran and not a.chaser.busy()
			and a.chaser.kicks == n0)


func _villager_rules(a: VillageCat, b: VillageCat) -> void:
	# Двое жителей, мячик между ними — ближе ко второму.
	_stand_hero(CAT_B + 130.0)
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	await wait(0.3)
	var ka: int = a.chaser.kicks
	var ball: ToyBall = _ball(CAT_A + 50.0)
	var seen: Dictionary = {}
	var kicked: bool = await _await_kick(b.chaser, b, ball, seen, 5.0)
	ok("из двух жителей к мячику бежит тот, чьё место ближе", kicked and bool(seen["run"]) and a.chaser.kicks == ka
			and not a.chaser.busy(), "первый пнул %d раз" % (a.chaser.kicks - ka))
	_clear_balls()
	# Мячик на нажимной плитке — в схеме: его не трогают.
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	ka = a.chaser.kicks
	var kb: int = b.chaser.kicks
	var c: Vector2i = _cell(CAT_A + 30.0)
	var plate: PressurePlate = put_machine("Plate", c, 0) as PressurePlate
	var on_plate: ToyBall = _ball(World.cell_to_world(c).x - _wx(0.0))
	await wait(2.6)
	ok("мячик на нажимной плитке жители не трогают: плитка остаётся нажатой", a.chaser.kicks == ka and b.chaser.kicks == kb
			and not a.chaser.busy() and plate != null and plate.on and on_plate.in_scheme())
	remove_machine(c)
	_clear_balls()
	await wait(0.2)
	# Стена на пути: жители ходят без физики и сквозь стену за мячиком не бегут.
	var wall: Vector2i = _cell(CAT_A + 14.0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	ka = a.chaser.kicks
	var behind: ToyBall = _ball(CAT_A + 34.0)
	await wait(2.6)
	var stayed: bool = a.chaser.kicks == ka and b.chaser.kicks == kb and not a.chaser.busy() and not b.chaser.busy()
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	kicked = await _await_kick(a.chaser, a, behind, seen, 5.0)
	ok("за стену жители не бегут; стену убрали — подбежал и пнул", stayed and kicked,
			"за стеной: первый пнул %d, второй %d" % [a.chaser.kicks - ka - (1 if kicked else 0), b.chaser.kicks - kb])
	_clear_balls()
	await wait(0.2)
	# Героя рядом нет — играть не с кем.
	_stand_hero(CAT_A - 400.0)
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	ka = a.chaser.kicks
	kb = b.chaser.kicks
	_ball(CAT_A + 30.0)
	await wait(2.6)
	ok("без героя рядом жители мячик не трогают", a.chaser.kicks == ka and b.chaser.kicks == kb and not a.chaser.busy()
			and not b.chaser.busy())
	_clear_balls()
	await wait(0.2)


# ------------------------------------------------------------------ ЖИТЕЛИ ПАСУЮТ ДРУГ ДРУГУ

func _cats_pass(a: VillageCat, b: VillageCat) -> void:
	# Расчёт «где остановится мячик» против настоящей физики: удар на двенадцать клеток.
	_stand_hero(CAT_A - 500.0)
	var want: float = 192.0
	var v0: Vector2 = ToyBall.lob_to_rest(want, Balance.NPC_BALL_UP)
	var probe: ToyBall = _ball(300.0)
	await wait(0.3)
	probe.bat(null, v0)
	await wait(0.5)
	var stopped: bool = await wait_until(func() -> bool: return probe.resting(), 8.0)
	var rolled: float = probe.global_position.x - _wx(300.0)
	ok("пас соседу считается заранее: мячик останавливается там, куда метили, — с точностью до полутора клеток", stopped
			and absf(rolled - want) < 24.0 and absf(ToyBall.flat_reach(v0.x, Balance.NPC_BALL_UP) - want) < 1.0
			and ToyBall.lob_to_rest(-want, Balance.NPC_BALL_UP).x < 0.0, "метили на %.0f px, вышло %.0f" % [want, rolled])
	_clear_balls()
	await wait(0.2)
	# Улицы соседей сходятся посередине: ничьей земли между ними нет.
	a.chaser._refresh_zone(get_tree())
	b.chaser._refresh_zone(get_tree())
	var mid: float = _wx((CAT_A + CAT_B) * 0.5)
	ok("улицы двух соседей сходятся посередине, а с краёв — как у жителя без соседей", is_equal_approx(a.chaser.zone_hi, mid)
			and is_equal_approx(b.chaser.zone_lo, mid) and is_equal_approx(a.chaser.zone_lo, _wx(CAT_A) - Balance.NPC_BALL_ZONE)
			and is_equal_approx(b.chaser.zone_hi, _wx(CAT_B) + Balance.NPC_BALL_ZONE),
			"первый %.0f…%.0f, второй %.0f…%.0f" % [a.chaser.zone_lo, a.chaser.zone_hi, b.chaser.zone_lo, b.chaser.zone_hi])
	# Герой смотрит издалека: мячик у него на экране, но пас ему не отдать — жители пасуют друг другу.
	_stand_hero(CAT_A - 280.0)
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	a.say_t = 0.0
	b.say_t = 0.0
	var kb: int = b.chaser.kicks
	var ball: ToyBall = _ball(CAT_A + 10.0)
	var seen: Dictionary = {}
	var kicked: bool = await _await_kick(a.chaser, a, ball, seen, 6.0)
	var v: Vector2 = seen["vel"]
	ok("герой смотрит издалека — житель отдаёт пас соседу, без слов", kicked and v.x > 40.0 and a.say_t <= 0.0
			and b.chaser.kicks == kb, "%s" % str(v))
	var at_mate: bool = await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.resting() and absf(ball.global_position.x - _wx(CAT_B)) < 28.0, 6.0)
	ok("мячик останавливается у места соседа", at_mate, "мячик в %.0f px от его места" % (ball.global_position.x - _wx(CAT_B)))
	var back: bool = await _await_kick(b.chaser, b, ball, seen, 6.0)
	v = seen["vel"]
	var home: bool = await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.resting() and absf(ball.global_position.x - _wx(CAT_A)) < 28.0, 6.0)
	ok("сосед отвечает: мячик летит обратно и останавливается у первого жителя", back and v.x < -40.0 and home,
			"%s, мячик в %.0f px от места первого" % [str(v), ball.global_position.x - _wx(CAT_A)])
	# Герой подошёл: следующий пас — ему.
	_stand_hero(CAT_A + 150.0)
	a.chaser._rest_t = 0.0
	kicked = await _await_kick(a.chaser, a, ball, seen, 6.0)
	v = seen["vel"]
	var reached: bool = await wait_until(func() -> bool:
		return is_instance_valid(ball) and ball.global_position.x > player.global_position.x - 30.0, 3.0)
	ok("герой подошёл — пас ему, а не соседу", kicked and v.x > 50.0 and reached,
			"%s, мячик %.0f, герой %.0f" % [str(v), ball.global_position.x, player.global_position.x])
	_clear_balls()
	await wait(0.2)
	# Зрителя нет: мячик у жителей не на экране героя — лежит.
	_stand_hero(CAT_A - Balance.NPC_BALL_WATCH - 60.0)
	a.chaser._rest_t = 0.0
	b.chaser._rest_t = 0.0
	var ka: int = a.chaser.kicks
	kb = b.chaser.kicks
	_ball(CAT_A + 10.0)
	await wait(3.0)
	ok("зрителя нет — жители друг другу не пасуют: мячик лежит", a.chaser.kicks == ka and b.chaser.kicks == kb
			and not a.chaser.busy() and not b.chaser.busy())
	_clear_balls()
	await wait(0.2)


# ------------------------------------------------------------------ ГОРОЖАНИН

func _citizen() -> void:
	var mid_y: float = _floor_y() - 11.0
	var cit: CityCat = CityCat.create(7, 4242, _wx(STREET_FROM), _wx(STREET_TO), mid_y)
	World.add_world_node(cit)
	cit.position = Vector2(_wx(STREET_FROM + 20.0), mid_y)
	cit._target_x = cit.position.x
	cit._idle_t = 600.0
	_stand_hero(STREET_FROM - 40.0)
	await wait(0.4)
	var ball: ToyBall = _ball(STREET_FROM + 90.0)
	var seen: Dictionary = {}
	var kicked: bool = await _await_kick(cit.chaser, cit, ball, seen, 7.0)
	var v: Vector2 = seen["vel"]
	ok("горожанин на своей улице делает то же: подбегает к мячику и отдаёт пас герою", kicked and bool(seen["run"])
			and bool(seen["swing"]) and v.x < -50.0 and absf(float(seen["x"]) - (_wx(STREET_FROM + 90.0) + BallChaser.STAND_OFF)) < 2.0,
			"%s, встал в %.0f px от мячика" % [str(v), float(seen["x"]) - _wx(STREET_FROM + 90.0)])
	# Улицы в городе длинные: издалека горожанин бежит быстрее, но героя не обгоняет.
	ok("к далёкому мячику житель бежит быстрее, но не быстрее героя", is_equal_approx(BallChaser.run_speed(40.0), Balance.NPC_BALL_RUN)
			and BallChaser.run_speed(240.0) > Balance.NPC_BALL_RUN and is_equal_approx(BallChaser.run_speed(900.0), Balance.NPC_BALL_SPRINT)
			and Balance.NPC_BALL_SPRINT < Player.SPEED, "40 px — %.0f, 240 px — %.0f, 900 px — %.0f px/с" % [
			BallChaser.run_speed(40.0), BallChaser.run_speed(240.0), BallChaser.run_speed(900.0)])
	_clear_balls()
	await wait(0.2)
	# Ночью горожане дома: на улице пусто, мячик лежит.
	Game.time_of_day = Balance.NIGHT_START + 0.02
	cit.chaser._rest_t = 0.0
	var n0: int = cit.chaser.kicks
	_ball(STREET_FROM + 90.0)
	await wait(3.0)
	ok("ночью горожанин дома: мячик на улице никто не трогает", not cit.visible and cit.chaser.kicks == n0 and not cit.chaser.busy())
	Game.time_of_day = 0.3
	cit.queue_free()
	_clear_balls()
	await wait(0.1)


func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)
