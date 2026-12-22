extends ScenarioBase
## За краем экрана картинку не пересобираем (OnScreen): на базе ребёнка (день 10) половина
## перерисовок уходила на жителей, дома, кусты и великана, которых на экране нет.
##  * житель рядом перерисовывается каждый кадр, далёкий — ни разу, но живёт дальше;
##  * герой пришёл к далёкому — тот снова рисуется: на экране никто не застыл;
##  * тактов физики на кадр три — герой перерисован один раз, а не три.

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
	player.position = pos0
	player.vel = Vector2.ZERO
	player.invuln = invuln0
	await _frames(4)
	finish()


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


## Встать к жителю и дождаться камеры: она едет за героем плавно.
func _go_to(c: VillageCat) -> void:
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
