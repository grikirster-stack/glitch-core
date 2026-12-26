extends ScenarioBase
## Атомный взрыв по кадрам (docs/adr/0035-blast.md, «Кадр детонации»; Blast.detonate_paced):
##  * на поверхности и в шахте мир после взрыва по кадрам — тот же до клетки, что после
##    взрыва одним кадром: порода, вода, лава и срез неба;
##  * пока взрыв считается, часы игры стоят, вода не течёт, а потом часы идут обычно;
##  * сохранение и второй взрыв посреди расчёта досчитывают начатый; новый мир его забывает;
##  * фитиль бомбы взрывает её по кадрам, а где часы не остановить (ускоренный сценарий, сеть) —
##    одним кадром, как раньше.

const FRAMES_MAX: int = 60

var _seed0: int = 0
var _biome0: String = ""


func run() -> void:
	_seed0 = World.world_seed
	_biome0 = World.biome
	Engine.time_scale = 1.0
	Game.feel_in_scenario = true
	await _same_world("на поверхности", 0)
	await _same_world("в шахте", 18)
	await _interrupted()
	await _fuse()
	_restore()
	make_biome(_biome0, _seed0)
	finish()


func _restore() -> void:
	Blast.finish()
	Game.feel_in_scenario = false
	Engine.time_scale = 1.0


## Свежий мир и клетка, где бомбу взорвать можно. Два кадра под стоящими часами: растения и коровки
## прошлого мира уходят из сцены в конце кадра, а вода нового ещё не двинулась.
func _fresh(deep: int) -> Vector2i:
	make_biome(Biomes.MEADOW, _seed0)
	Engine.time_scale = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	Engine.time_scale = 1.0
	var r: int = Balance.BOMB_WIDE_RADIUS
	for x in range(r + 12, World.W - r - 12, 15):
		var c := Vector2i(x, World.surface[x] - 1 + deep)
		if Blast.refusal_pack(c, r, 0) == "":
			if deep > 0:   # карман, как у игрока в шахте
				clear_cells(c + Vector2i(-2, -2), c + Vector2i(13, 0))
			return c
	return Vector2i(-1, -1)


func _grid() -> Array:
	return [World.tiles.duplicate(), World.fluid.duplicate(), World.lava.duplicate(), World.sky_cut.duplicate()]


## Сколько клеток в двух снимках мира разные: порода, вода, лава, столбцы неба.
func _differs(a: Array, b: Array) -> Array[int]:
	var out: Array[int] = []
	for layer in 3:
		var one: PackedByteArray = a[layer]
		var two: PackedByteArray = b[layer]
		var n: int = 0
		if one != two:
			for i in one.size():
				if one[i] != two[i]:
					n += 1
		out.append(n)
	out.append(0 if a[3] == b[3] else 1)
	return out


func _numbers(res: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in res:
		if not key.ends_with("_us"):
			out[key] = res[key]
	return out


func _same_world(where: String, deep: int) -> void:
	var r: int = Balance.BOMB_WIDE_RADIUS
	var c: Vector2i = await _fresh(deep)
	ok("%s есть место для бомбы" % where, c.x >= 0, str(c))
	if c.x < 0:
		return
	var before: Array = _grid()
	var whole: Dictionary = Blast.detonate(c, r, true)
	var after: Array = _grid()
	var again: Vector2i = await _fresh(deep)
	var same_start: bool = again == c and _differs(_grid(), before) == [0, 0, 0, 0]
	var count0: int = Blast.count
	Blast.detonate_paced(c, r)
	var stopped: bool = Blast.busy() and Engine.time_scale == 0.0 and Blast.count == count0
	var frames: int = 1
	while Blast.busy() and frames < FRAMES_MAX:
		await get_tree().process_frame
		frames += 1
		if Blast.busy():
			stopped = stopped and Engine.time_scale == 0.0
	var diff: Array[int] = _differs(_grid(), after)
	var other: Array[String] = []
	for key: String in _numbers(whole):
		if whole[key] != Blast.last.get(key):
			other.append("%s %s → %s" % [key, str(whole[key]), str(Blast.last.get(key))])
	ok("%s: взрыв по кадрам оставил тот же мир, что взрыв одним кадром" % where,
			same_start and diff == [0, 0, 0, 0] and other.is_empty(),
			"начало то же: %s, разных клеток породы, воды, лавы и неба %s, числа %s" % [str(same_start), str(diff), str(other)])
	# Отлетевшая порода и чаша воронки вместе: на ровной поверхности летит мало, а чаша та же (сид 2026).
	var broken: int = int(Blast.last.get("broken", 0))
	var bowl: int = int(Blast.last.get("bowl", 0))
	ok("%s: взрыв рвёт породу" % where, broken + bowl > 40, "оторвано %d, чаша %d" % [broken, bowl])
	ok("%s: пока взрыв считается, часы стоят, потом идут обычно" % where,
			stopped and Engine.time_scale == 1.0 and Blast.count == count0 + 1 and frames == Blast.AtomJob.STAGES,
			"кадров %d" % frames)
	await wait(0.5)


func _interrupted() -> void:
	var r: int = Balance.BOMB_WIDE_RADIUS
	var c: Vector2i = await _fresh(0)
	var count0: int = Blast.count
	Blast.detonate_paced(c, r)
	await get_tree().process_frame
	var midway: bool = Blast.busy()
	var file: Dictionary = Save.gather()
	ok("сохранение посреди расчёта пишет мир уже после взрыва", midway and not Blast.busy() and not file.is_empty()
			and Blast.count == count0 + 1 and Engine.time_scale == 1.0)
	c = await _fresh(0)
	count0 = Blast.count
	Blast.detonate_paced(c, r)
	Blast.detonate_paced(c + Vector2i(30, 0), r)
	var first_done: bool = Blast.count == count0 + 1 and Blast.busy()
	var second_done: bool = await wait_frames_done()
	ok("второй взрыв досчитывает первый и идёт сам", first_done and second_done and Blast.count == count0 + 2
			and Engine.time_scale == 1.0)
	c = await _fresh(0)
	count0 = Blast.count
	Blast.detonate_paced(c, r)
	var clean: Array = []
	make_biome(Biomes.MEADOW, _seed0)
	clean = _grid()
	var forgot: bool = not Blast.busy() and Engine.time_scale == 1.0 and Blast.count == count0
	await get_tree().process_frame
	ok("новый мир забывает недосчитанный взрыв прошлого", forgot and Blast.count == count0
			and World.tiles == clean[0])


func wait_frames_done() -> bool:
	for i in FRAMES_MAX:
		if not Blast.busy():
			return true
		await get_tree().process_frame
	return false


func _fuse() -> void:
	for paced: bool in [true, false]:
		var c: Vector2i = await _fresh(0)
		Game.feel_in_scenario = paced
		var bomb: AtomBomb = put_machine("AtomBomb", c, 0) as AtomBomb
		await wait(0.2)
		var count0: int = Blast.count
		var why: String = bomb.ignite(0, 0.3)
		var seen: bool = false
		for i in 2000:
			if Blast.count > count0:
				break
			seen = seen or Blast.busy()
			await get_tree().process_frame
		ok("фитиль: бомба взрывается по кадрам" if paced else "где часы не остановить, бомба взрывается одним кадром",
				why == "" and seen == paced and Blast.count == count0 + 1 and Engine.time_scale == 1.0,
				"отказ «%s», взрывов %d" % [why, Blast.count - count0])
	Game.feel_in_scenario = true
