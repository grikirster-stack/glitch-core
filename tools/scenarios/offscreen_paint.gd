extends ScenarioBase
## За краем экрана картинку не пересобираем (OnScreen): на базе ребёнка (день 10) половина
## перерисовок уходила на жителей, дома, кусты и великана, которых на экране нет.
##  * житель рядом перерисовывается каждый кадр, далёкий — ни разу, но живёт дальше;
##  * герой пришёл к далёкому — тот снова рисуется: на экране никто не застыл;
##  * тактов физики на кадр три — герой перерисован один раз, а не три;
##  * дерево в покое не перерисовывается и на экране, а потрясли его или сорвали яблоко — рисуется
##    заново; срубили — рисунок пропал;
##  * корзина с работником на экране рисуется каждый кадр, за краем — ни разу, вернулись — снова;
##  * строка ленты гаснет ступенями: ключ слоя HUD меняется раз в 0,1 с, а не каждый кадр.

const FRAMES: int = 30

var _count: Dictionary[int, int] = {}


func run() -> void:
	clear_input()
	var pos0: Vector2 = player.position
	var invuln0: float = player.invuln
	var ticks0: int = Engine.physics_ticks_per_second
	player.invuln = 1.0e9
	var near: VillageCat = null
	var far: VillageCat = null
	for n: Node in World.village_npcs:
		if not n is VillageCat or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		var c: VillageCat = n
		if near == null or c.global_position.x < near.global_position.x:
			near = c
		if far == null or c.global_position.x > far.global_position.x:
			far = c
	if near == null or far == null or near == far:
		ok("в Мурграде есть два жителя", false)
		finish()
		return
	for c: CanvasItem in [near, far, player]:
		_count[c.get_instance_id()] = 0
		c.draw.connect(_drawn.bind(c.get_instance_id()))
	await _go_to(near)
	ok("край улицы и другой край не помещаются в экран",
			OnScreen.sees(near, VillageCat.REACH) and not OnScreen.sees(far, VillageCat.REACH),
			"между жителями %d px" % int(far.global_position.x - near.global_position.x))
	var breath0: float = far.breath
	var n: Array[int] = await _watch(near, far)
	ok("житель рядом рисуется каждый кадр", n[0] >= FRAMES - 2, "перерисовок %d за %d кадров" % [n[0], FRAMES])
	ok("далёкий житель живёт, но не перерисовывается", n[1] == 0 and far.breath > breath0,
			"перерисовок %d, время жителя +%.2f с" % [n[1], far.breath - breath0])
	await _go_to(far)
	n = await _watch(near, far)
	ok("пришли к нему — рисуется каждый кадр", n[1] >= FRAMES - 2, "перерисовок %d" % n[1])
	Engine.physics_ticks_per_second = ticks0 * 3
	await _frames(4)
	var from: int = _count[player.get_instance_id()]
	var ticks: int = Engine.get_physics_frames()
	await _frames(FRAMES)
	var drawn: int = _count[player.get_instance_id()] - from
	ticks = Engine.get_physics_frames() - ticks
	Engine.physics_ticks_per_second = ticks0
	ok("герой перерисован раз в кадр, а не на каждый такт физики", ticks >= FRAMES * 2 and drawn >= FRAMES - 2
			and drawn <= FRAMES + 2, "кадров %d, тактов %d, перерисовок %d" % [FRAMES, ticks, drawn])
	await _farm(near)
	_fade()
	player.position = pos0
	player.vel = Vector2.ZERO
	player.invuln = invuln0
	await _frames(4)
	finish()


## Гаснущая строка ленты: сколько раз за её полторы секунды сменится ключ слоя HUD.
func _fade() -> void:
	var hud: HUD = UI.hud
	if hud == null:
		ok("HUD есть", false)
		return
	var kept: Array = hud.notes
	hud.notes = [{"text": "проба", "color": Color.WHITE, "ttl": HUD.NOTE_FADE + 0.5}]
	var still: bool = hud._notes_fade_key() == 0
	var changes: int = 0
	var frames: int = 0
	var was: int = 0
	while not hud.notes.is_empty() and frames < 300:
		hud._age_notes(1.0 / 60.0)
		frames += 1
		var now: int = hud._notes_fade_key()
		if now != was:
			changes += 1
		was = now
	hud.notes = kept
	ok("строка ленты гаснет ступенями, а не каждый кадр", still and changes >= 10
			and changes <= HUD.NOTE_FADE_STEPS + 1, "смен %d за %d кадров" % [changes, frames])


## Дерево в покое и рабочее место: away — житель, у которого их не видно.
func _farm(away: Node2D) -> void:
	var tree: Plant = null
	for p: Plant in World.plants:
		if p.kind == "apple" and p.alive and p.grown() and p.dna == 0 and p.variant() == "apple" \
				and p.global_position.distance_to(away.global_position) > 1200.0:
			tree = p
			break
	if tree == null:
		ok("в мире есть яблоня вдали от улицы", false)
		return
	var full: int = int(Plant.info("apple")["max"])
	Game.flora[tree.index] = full
	await _go_to(tree)
	await _frames(60)
	_hear(tree)
	var drawn: int = await _paints(tree)
	ok("дерево в покое на экране не перерисовывается", OnScreen.sees(tree, Plant.DRAWN) and drawn == 0,
			"перерисовок %d за %d кадров" % [drawn, FRAMES])
	tree.shake()
	drawn = await _paints(tree)
	ok("потрясли — крона качается", drawn >= FRAMES - 2, "перерисовок %d" % drawn)
	await wait(0.8)
	drawn = await _paints(tree)
	ok("докачалась — снова стоит", drawn == 0 and tree._shake <= 0.0, "перерисовок %d" % drawn)
	Game.flora[tree.index] = full - 1
	await _frames(3)
	ok("яблоко сорвали — на рисунке его нет", tree.fruit == full - 1 and tree._look_drawn == tree._look()
			or tree._shake > 0.0, "плодов %d" % tree.fruit)
	await wait(0.8)
	Game.flora[tree.index] = full
	drawn = await _paints(tree)
	ok("яблоко созрело — дерево нарисовано один раз", drawn == 1, "перерисовок %d" % drawn)

	var cell: Vector2i = World.world_to_cell(tree.global_position) + Vector2i(3, -1)
	clear_box(cell - Vector2i(1, 2), 3, 3)
	var basket: Workplace = put_machine("Basket", cell, 0) as Workplace
	ok("корзина стоит", basket != null)
	if basket == null:
		return
	basket.stamp(player)
	basket.worker = 1
	basket.paid_day = Game.day_number
	_hear(basket)
	drawn = await _paints(basket)
	ok("корзина с работником рядом рисуется каждый кадр", drawn >= FRAMES - 2, "перерисовок %d" % drawn)
	await _go_to(away)
	drawn = await _paints(basket)
	ok("за краем экрана — ни разу, а работник на месте", drawn == 0 and basket.worker > 0
			and not basket.paint_seen(), "перерисовок %d" % drawn)
	ok("таблички ушедшего за край нет в учёте", Workers.label_rect(basket.get_instance_id()) == Rect2())
	await _go_to(tree)
	drawn = await _paints(basket)
	ok("вернулись — рисуется снова", drawn >= FRAMES - 2, "перерисовок %d" % drawn)
	# Срубили за один кадр: рисунок сменился — значит перерисован.
	var before: int = _count[tree.get_instance_id()]
	tree.alive = false
	await _frames(3)
	ok("срубили — рисунок сменился сразу", _count[tree.get_instance_id()] > before)
	tree.alive = true
	drop_machine(basket)
	await _frames(2)


## Считать перерисовки узла c.
func _hear(c: CanvasItem) -> void:
	_count[c.get_instance_id()] = 0
	c.draw.connect(_drawn.bind(c.get_instance_id()))


## Сколько раз узел c перерисован за FRAMES кадров.
func _paints(c: CanvasItem) -> int:
	var from: int = _count[c.get_instance_id()]
	await _frames(FRAMES)
	return _count[c.get_instance_id()] - from


func _exit_tree() -> void:
	for id in _count:
		var c: Object = instance_from_id(id)
		if c is CanvasItem and (c as CanvasItem).draw.is_connected(_drawn.bind(id)):
			(c as CanvasItem).draw.disconnect(_drawn.bind(id))


func _drawn(id: int) -> void:
	_count[id] += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Встать к узлу c и дождаться камеры: она едет за героем плавно.
func _go_to(c: Node2D) -> void:
	player.position = c.global_position
	player.vel = Vector2.ZERO
	for i in 240:
		await get_tree().process_frame
		if OnScreen.view(self).grow(-2.0 * OnScreen.MARGIN).has_point(c.global_position):
			break
	await _frames(10)


## Сколько раз за FRAMES кадров перерисованы ближний и далёкий.
func _watch(near: VillageCat, far: VillageCat) -> Array[int]:
	var a: int = _count[near.get_instance_id()]
	var b: int = _count[far.get_instance_id()]
	await _frames(FRAMES)
	return [_count[near.get_instance_id()] - a, _count[far.get_instance_id()] - b]
