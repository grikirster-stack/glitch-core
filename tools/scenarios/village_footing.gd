extends ScenarioBase
## Жители Мурграда у своего места (#1092; как горожане в city_phone): ходят без физики, но только по
## целой земле — правило мячика (BallChaser._span_clear):
##  * на свежем мире место каждого жителя целое;
##  * блок, поставленный у крыльца, житель не проходит насквозь — у края поворачивает;
##  * через яму у крыльца не идёт по воздуху;
##  * под жителем выкопали землю или поставили на него блок — он на ближайшем целом месте у крыльца;
##  * встать негде (у крыльца выкопано всё) — остаётся, где стоял, и виден: он даёт задания.

## Полтела жителя, px (VillageCat.HALF_BODY): здесь своё число, чтобы замер шёл и по прежнему коду.
const HALF: float = 6.0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	var cats: Array = World.village_npcs
	var whole: int = 0
	for n in cats:
		var c: VillageCat = n
		if _ok_at(c, c.home.x):
			whole += 1
	ok("на свежем мире место каждого жителя Мурграда целое", cats.size() >= 3 and whole == cats.size(),
			"%d из %d" % [whole, cats.size()])
	var cat: VillageCat = _wanderer(cats)
	ok("есть житель, у крыльца которого целая земля на всю прогулку", cat != null)
	if cat == null:
		finish()
		return
	# Герой в стороне: житель гуляет, а не стоит и смотрит на него.
	player.global_position = cat.home + Vector2(300.0, -40.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var row: int = int(round(cat.chaser.feet / float(World.TILE)))
	var goal: float = cat.home.x + VillageCat.WANDER
	var col: int = int(floor((cat.home.x + 16.0) / World.TILE))
	# Блок у крыльца в два ряда — в соседней клетке справа.
	World.set_tile(col, row - 1, IDs.T.STONE)
	World.set_tile(col, row - 2, IDs.T.STONE)
	var at_wall: Dictionary = await _push(cat, goal, col, 40)
	ok("блок у крыльца житель не проходит насквозь: стоит перед ним",
			int(at_wall["wrong"]) == 0 and not bool(at_wall["crossed"]),
			"в блоке %d раз из 40, прошёл: %s" % [at_wall["wrong"], at_wall["crossed"]])
	World.set_tile(col, row - 1, IDs.T.AIR)
	World.set_tile(col, row - 2, IDs.T.AIR)
	# Яма у крыльца — там же.
	var ground: int = World.get_tile_v(Vector2i(col, row))
	World.set_tile(col, row, IDs.T.AIR)
	var at_hole: Dictionary = await _push(cat, goal, col, 40)
	ok("через яму у крыльца житель не идёт по воздуху: поворачивает у края",
			int(at_hole["wrong"]) == 0 and not bool(at_hole["crossed"]),
			"над ямой %d раз из 40, перешёл: %s" % [at_hole["wrong"], at_hole["crossed"]])
	World.set_tile(col, row, ground)
	# Выкопали прямо под ним — и поставили блок прямо на него.
	for case in [["под жителем выкопали землю", 0, IDs.T.AIR], ["на жителя поставили блок", -1, IDs.T.STONE]]:
		_place(cat, cat.home.x)
		await wait(0.2)
		var spot: Vector2i = Vector2i(int(floor(cat.position.x / World.TILE)), row + int(case[1]))
		var before: int = World.get_tile_v(spot)
		var was: float = cat.position.x
		World.set_tile(spot.x, spot.y, int(case[2]))
		await wait(0.2)
		ok("%s — он на ближайшем целом месте у своего крыльца" % String(case[0]),
				_ok_at(cat, cat.position.x) and absf(cat.position.x - cat.home.x) <= VillageCat.WANDER + 0.5 and cat.visible,
				"был %.0f, стал %.0f (крыльцо %.0f)" % [was, cat.position.x, cat.home.x])
		World.set_tile(spot.x, spot.y, before)
	# У крыльца выкопано всё: встать негде — житель остаётся и виден.
	_place(cat, cat.home.x)
	await wait(0.2)
	var dug: Array = []
	for cx in range(int(floor((cat.home.x - VillageCat.WANDER - HALF) / World.TILE)),
			int(floor((cat.home.x + VillageCat.WANDER + HALF) / World.TILE)) + 1):
		var c: Vector2i = Vector2i(cx, row)
		dug.append([c, World.get_tile_v(c)])
		World.set_tile(c.x, c.y, IDs.T.AIR)
	await wait(0.5)
	ok("встать негде — житель остаётся у крыльца и виден: он даёт задания",
			cat.visible and absf(cat.position.x - cat.home.x) <= VillageCat.WANDER + 0.5,
			"клеток %d, x %.0f, крыльцо %.0f" % [dug.size(), cat.position.x, cat.home.x])
	for pair in dug:
		var c: Vector2i = pair[0]
		World.set_tile(c.x, c.y, int(pair[1]))
	player.invuln = 0.0
	finish()


## Житель стоит в x на целой земле: под ногами твёрдо, на высоте тела пусто.
func _ok_at(cat: VillageCat, x: float) -> bool:
	return cat.chaser._span_clear(x - HALF, x + HALF)


## Житель, у которого вся прогулка — на целой земле, и правее крыльца есть куда поставить блок.
func _wanderer(cats: Array) -> VillageCat:
	for n in cats:
		var c: VillageCat = n
		if _ok_at(c, c.home.x - VillageCat.WANDER) and _ok_at(c, c.home.x + VillageCat.WANDER) \
				and c.chaser._span_clear(c.home.x - VillageCat.WANDER, c.home.x + VillageCat.WANDER):
			return c
	return null


## Поставить жителя в x: каждая проверка начинается у крыльца.
func _place(cat: VillageCat, x: float) -> void:
	cat.position.x = x
	cat._target_x = x
	cat._idle_t = 0.0


## Ведём жителя к x через препятствие: цель держим, стоять не даём. Ответ — сколько раз из n он
## оказался не на целом месте и перешёл ли за середину клетки col.
func _push(cat: VillageCat, goal: float, col: int, n: int) -> Dictionary:
	_place(cat, cat.home.x)
	var dir: float = signf(goal - cat.position.x)
	var wrong: int = 0
	var crossed: bool = false
	for i in n:
		cat._idle_t = 0.0
		cat._target_x = goal
		await wait(0.1)
		if not _ok_at(cat, cat.position.x):
			wrong += 1
		if (cat.position.x - (float(col) + 0.5) * World.TILE) * dir > 0.0:
			crossed = true
	return {"wrong": wrong, "crossed": crossed}
