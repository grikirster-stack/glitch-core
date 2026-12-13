extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_ball_friends: Большой Мур и житель играют с мячиком по сети (docs/adr/0022-toy-ball.md, § 9).
##
## Всё считает хост. Он ставит Большого Мура в пяти клетках от героя клиента и кладёт мячик
## у его лап: Мур замахивается и отбивает мячик герою клиента. Клиент видит замах у
## марионетки Мура, мячик-марионетку, летящий к его герою, и строку «Мур играет с тобой».
## Потом у обоих появляется житель: жители в сеть не идут, у каждого игрока свой — на том же
## месте. Хост кладёт мячик на его улице: житель подбегает у обоих, пинает хост, клиент видит
## взмах своего жителя и мячик, летящий к герою.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "mur_ready", "mur_done", "cat_ready", "cat_done", "done"]
## Мур стоит в стольких клетках правее героя клиента, житель — в стольких.
const MUR_DX: int = 5
const CAT_DX: int = 4
## Мячик у лап Мура и на улице жителя: px левее него.
const MUR_BALL: float = 18.0
const CAT_BALL: float = 30.0


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _stand(cell: Vector2i, h: float) -> Vector2:
	return Vector2(float(cell.x * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - h * 0.5 - 0.5)


## Большой Мур этого процесса возле точки at (у клиента — марионетка).
func _giant_near(at: Vector2) -> GiantCat:
	for n in get_tree().get_nodes_in_group("giant_cat"):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and (n as Node2D).global_position.distance_to(at) < 96.0:
			return n as GiantCat
	return null


func _balls() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			out.append(n)
	return out


## Летит ли к герою клиента (влево) какой-нибудь мячик этого процесса.
func _ball_flies_left() -> bool:
	for b in _balls():
		if (b as ToyBall).vel.x < -40.0 and not (b as ToyBall).grounded:
			return true
	return false


## Лежащий мячик хоста: x мира, на полу площадки spot.
func _put_ball(x: float, spot: Vector2i) -> ToyBall:
	var at: Vector2 = Vector2(x, float((spot.y + 1) * World.TILE) - ToyBall.RADIUS - 0.5)
	var ball: ToyBall = ToyBall.create(at, Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = at
	return ball


## Житель номер 0 на клетке cell площадки: стоит на своём месте. У хоста и у клиента — свой.
func _cat(cell: Vector2i) -> VillageCat:
	var at: Vector2 = Vector2(float(cell.x * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - 11.0)
	var c: VillageCat = VillageCat.create(0, at)
	World.add_world_node(c)
	c.position = at
	c._idle_t = 600.0
	return c


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	GiantCat._ball_told.clear()
	ok("клиент на площадке", await teleport_proxy(p0, World.cell_to_world(spot)))
	# Большой Мур — в пяти клетках правее героя клиента; на мячики пока не смотрит.
	var mur_at: Vector2 = _stand(spot + Vector2i(MUR_DX, 0), 42.0)
	var g: GiantCat = GiantCat.create(mur_at, 5)
	World.add_world_node(g)
	g.global_position = mur_at
	g.home = mur_at
	g._target_x = mur_at.x
	g._idle_t = 600.0
	g._ball_rest = 600.0
	share_put("plan", {"spot": [spot.x, spot.y]})
	await barrier("plan")

	# --- 1. Мячик у лап Мура: замах и пас герою клиента.
	await barrier("mur_ready", -1, 40.0)
	var ball: ToyBall = _put_ball(mur_at.x - MUR_BALL, spot)
	g._ball_rest = 0.0
	var seen: Dictionary = {"vel": Vector2.ZERO}
	var hit: bool = await wait_until(func() -> bool:
		if g.bats >= 1:
			seen["vel"] = ball.vel
			return true
		return false, 5.0)
	g._ball_rest = 600.0   # один удар: клиент досматривает его без спешки
	var v: Vector2 = seen["vel"]
	ok("хост: мячик у лап Мура — он отбил его навесом к герою клиента", hit and v.x < -40.0 and ball.last_toucher == g, str(v))
	await barrier("mur_done", -1, 40.0)
	for b in _balls():
		b.queue_free()
	g.queue_free()
	await wait(0.3)

	# --- 2. Житель: у каждого игрока свой, мячик один — его считает хост.
	var cat: VillageCat = _cat(spot + Vector2i(CAT_DX, 0))
	await barrier("cat_ready", -1, 40.0)
	var pass_ball: ToyBall = _put_ball(cat.position.x - CAT_BALL, spot)
	var kicked: bool = await wait_until(func() -> bool:
		if cat.chaser.kicks >= 1:
			seen["vel"] = pass_ball.vel
			return true
		return false, 8.0)
	v = seen["vel"]
	ok("хост: житель подбежал к мячику на своей улице и отдал пас герою клиента", kicked and v.x < -40.0
			and pass_ball.last_toucher == cat, str(v))
	await barrier("cat_done", -1, 40.0)
	for b in _balls():
		b.queue_free()
	cat.queue_free()
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("spot"):
		ok("c0: план получен", false)
		await _skip(BARS.slice(1))
		finish()
		return
	var spot: Vector2i = Vector2i(int(plan["spot"][0]), int(plan["spot"][1]))
	var mur_at: Vector2 = _stand(spot + Vector2i(MUR_DX, 0), 42.0)
	UI.hud.clear_notes()

	# --- 1. Мур отбивает мячик герою клиента.
	var mur_seen: bool = await wait_until(func() -> bool: return _giant_near(mur_at) != null, WAIT)
	var mur: GiantCat = _giant_near(mur_at)
	ok("c0: Большой Мур хоста виден клиенту", mur_seen and mur != null and mur.net_puppet)
	await barrier("mur_ready")
	var seen: Dictionary = {"windup": false, "fly": false}
	var watched: bool = await wait_until(func() -> bool:
		var m: GiantCat = _giant_near(mur_at)
		if m != null and (m.flags & CatMob.F_WINDUP) != 0 and m._paw_t > 0.0:
			seen["windup"] = true
		if _ball_flies_left():
			seen["fly"] = true
		return bool(seen["windup"]) and bool(seen["fly"]), WAIT)
	ok("c0: у марионетки Мура замах лапой, мячик летит от него к герою клиента", watched,
			"замах %s, мячик летит %s" % [str(seen["windup"]), str(seen["fly"])])
	ok("c0: клиенту сказано, что Мур с ним играет", await wait_until(func() -> bool:
		return note_has("Большой Мур отбил мячик лапой"), 4.0), _notes())
	await barrier("mur_done")

	# --- 2. Свой житель клиента бежит к мячику хоста.
	var cat: VillageCat = _cat(spot + Vector2i(CAT_DX, 0))
	var home_x: float = cat.position.x
	await barrier("cat_ready")
	var look: Dictionary = {"run": false, "ready": false, "swing": false, "x": 0.0}
	var kicked: bool = await wait_until(func() -> bool:
		if cat.chaser.state == BallChaser.St.RUN:
			look["run"] = true
		if cat.chaser.state == BallChaser.St.READY:
			look["ready"] = true
		if cat.chaser.kicks >= 1:
			look["swing"] = cat.chaser.swinging()
			look["x"] = cat.position.x
			return true
		return false, WAIT)
	var flew: bool = await wait_until(func() -> bool: return _ball_flies_left(), 3.0)
	ok("c0: житель клиента подбежал к мячику хоста и встал у него — там же, где у хоста", kicked and bool(look["run"])
			and bool(look["ready"]) and absf(float(look["x"]) - (home_x - CAT_BALL + BallChaser.STAND_OFF)) < 3.0,
			"бежал %s, ждал %s, встал в %.0f px от места" % [str(look["run"]), str(look["ready"]), float(look["x"]) - home_x])
	ok("c0: хост пнул — житель клиента показал взмах, мячик летит к герою клиента", bool(look["swing"]) and flew)
	await barrier("cat_done")
	cat.queue_free()
	await barrier("done", -1, 40.0)
	finish()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
