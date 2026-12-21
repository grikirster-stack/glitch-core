extends ScenarioBase
## Плюх в погоне (#1516): птичка отбивает рыбки у тени-воровки, которая от неё убегает. Тень по-настоящему
## таскает рыбки из копилки и уходит с добычей; герой взмахивает пером в стороне и летит к ней.
## Два пилота на одних стартах:
##  * «как ребёнок» — летит прямо над тенью и жмёт Q, когда она под ним;
##  * «с упреждением» — решает падение капли и бросает её туда, где тень будет.
## Раньше тень под птичкой разворачивалась раз в секунду (убегала от героя по X, а птичка над ней почти
## там же), а капля брала только половину скорости полёта и падала позади бегущей тени: на сиде 31337
## «как ребёнок» тратил до 15 с из 20 секунд пера и 32 капли на четыре старта, с упреждением — 13–15 с.
## Теперь тень под героем держит направление (Phantom.THIEF_COMMIT), капля сохраняет скорость полёта
## (BirdSplash.DRIFT), а брызги задевают тень рядом с каплей (BirdSplash.SPLAT_REACH). Проверки: оба пилота
## попадают на каждом старте за полсрока пера; тень под птичкой не мечется.

const ARENA_W := 170
const ARENA_H := 14
## Старт птички: сторона относительно тени, клеток до неё по горизонтали, высота над полом.
const STARTS: Array = [[1, 12, 6], [-1, 24, 8], [1, 36, 6], [-1, 36, 10]]
## Над макушкой тени птичка держится на столько px.
const ALTITUDE := 56.0
## Разворотов тени под птичкой за одну погоню не больше (до правки — около одного в секунду).
const MAX_FLIPS := 1
## Попасть успевают за столько секунд — половину срока пера (до правки «как ребёнок» — до 15 с).
const HIT_TIME := 10.0

var _left: int
var _floor: int


func run() -> void:
	player.invuln = 1.0e9
	var time0: float = Game.time_of_day
	Game.farm.clear()
	_carve()
	for naive in [true, false]:
		var hits: int = 0
		var calm: int = 0
		var times: Array = []
		var drops: int = 0
		for start in STARTS:
			var got: Dictionary = await _trial(naive, int(start[0]), int(start[1]), int(start[2]))
			if got["hit"]:
				hits += 1
				times.append(snappedf(float(got["time"]), 0.1))
			if int(got["flips"]) <= MAX_FLIPS:
				calm += 1
			drops += int(got["drops"])
		var pilot: String = "как ребёнок" if naive else "с упреждением"
		print("ЗАМЕР плюх в погоне (%s): попаданий %d из %d, время %s, капель всего %d" % [pilot, hits, STARTS.size(), str(times), drops])
		ok("%s: птичка отбила рыбки у тени на каждом из %d стартов быстрее %d с — за полсрока пера" % [pilot, STARTS.size(), int(HIT_TIME)],
				hits == STARTS.size() and times.all(func(t: float) -> bool: return t <= HIT_TIME), "время %s, капель %d" % [str(times), drops])
		ok("%s: тень с рыбками под птичкой не мечется — не больше %d разворота за погоню" % [pilot, MAX_FLIPS],
				calm == STARTS.size())
	Game.time_of_day = time0
	clear_input()
	# Узел капель — как до сценария: bird_splash проверяет, что котиком Q капли не создаёт вовсе.
	var fx: BirdSplash = BirdSplash.current()
	if fx != null:
		fx.queue_free()
	await wait(0.1)
	finish()


## Подземный зал: длинный ровный пол, потолок высоко, стены по краям.
func _carve() -> void:
	_left = World.W / 2 + 60
	var top: int = 0
	for x in range(_left, _left + ARENA_W):
		top = maxi(top, World.surface[x])
	_floor = top + 40
	for x in range(_left - 1, _left + ARENA_W + 1):
		for y in range(_floor - ARENA_H - 1, _floor + 2):
			var wall: bool = x == _left - 1 or x == _left + ARENA_W or y >= _floor or y == _floor - ARENA_H - 1
			World.set_tile(x, y, IDs.T.STONE if wall else IDs.T.AIR)


func _trial(naive: bool, side: int, gap: int, up: int) -> Dictionary:
	var out: Dictionary = {"hit": false, "time": 0.0, "drops": 0, "flips": 0}
	Game.time_of_day = minf(0.99, Balance.NIGHT_START + 0.05)
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p):
			p.queue_free()
	await wait(0.2)
	BirdSplash.clear_world()
	var pail_c := Vector2i(_left + ARENA_W / 2, _floor - 1)
	var pail: FishPail = put_machine("Pail", pail_c, 0) as FishPail
	pail.stamp(player)
	pail.put(10)
	# Котик далеко: тень его не боится, пока таскает рыбки.
	player.global_position = World.cell_to_world(Vector2i(_left + 4, _floor - 1))
	player.vel = Vector2.ZERO
	var shade: Phantom = spawn_phantom_at(pail.global_position + Vector2(10.0, -4.0), "shade") as Phantom
	var loaded: bool = shade != null and await _loaded(shade, pail)
	if not loaded:
		ok("тень набрала рыбок", false)
		remove_machine(pail_c)
		return out
	var sx: float = clampf(shade.global_position.x + float(side * gap * World.TILE),
			float((_left + 2) * World.TILE), float((_left + ARENA_W - 2) * World.TILE))
	player.global_position = Vector2(sx, float((_floor - up) * World.TILE))
	player.vel = Vector2.ZERO
	player.bird_begin()
	var t0: float = now()
	var cool: float = 0.0
	var last_sign: int = 0
	while player.is_bird():
		await await_frame()
		if not is_instance_valid(shade) or shade.loot_fish == 0:
			out["hit"] = is_instance_valid(shade) and shade.loot_fish == 0
			break
		# Разворот считаем, только когда тень бежит от птички, а та над ней (ближе THIEF_COMMIT по X):
		# блуждание до погони и разворот, когда птичка её обогнала, — не метание.
		var sign_now: int = signi(int(shade.vel.x))
		var above: bool = absf(player.global_position.x - shade.global_position.x) < Phantom.THIEF_COMMIT
		if sign_now != 0 and last_sign != 0 and sign_now != last_sign and above and int(shade.state) == Phantom.St.FLEE:
			out["flips"] = int(out["flips"]) + 1
		if sign_now != 0:
			last_sign = sign_now
		cool -= get_physics_process_delta_time()
		var aim: Dictionary = _aim(shade, naive)
		_steer(float(aim["x"]), float(aim["y"]))
		if cool <= 0.0 and absf(float(aim["miss"])) < float(aim["tolerance"]):
			hold(KEY_Q)
			await await_frame()
			release(KEY_Q)
			out["drops"] = int(out["drops"]) + 1
			cool = Balance.BIRD_SPLASH_COOLDOWN + 0.02
	release_all()
	out["time"] = now() - t0
	print("ЗАМЕР %s, старт %+d·%d клеток, высота %d: %s за %.1f с, капель %d, разворотов тени %d" % [
		"как ребёнок" if naive else "с упреждением", side, gap, up, "ПОПАЛ" if out["hit"] else "мимо",
		float(out["time"]), int(out["drops"]), int(out["flips"])])
	if player.is_bird():
		player.bird_end()
	await wait(0.3)
	if is_instance_valid(shade):
		shade.queue_free()
	remove_machine(pail_c)
	Game.farm.clear()
	return out


## Тень вытащила две рыбки и ушла от копилки (таймер кражи ускорен, как в pail_raid).
func _loaded(shade: Phantom, pail: FishPail) -> bool:
	await wait_until(func() -> bool: return shade.target_machine == pail, 3.0)
	shade._drain_t = 0.1
	await wait_until(func() -> bool: return shade.loot_fish == 1, 3.0)
	shade._drain_t = 0.1
	return await wait_until(func() -> bool:
		return shade.loot_fish == Balance.SHADE_FISH_CARRY and shade.target_machine == null, 4.0)


## Куда лететь и когда бросать. «Как ребёнок» — прямо над тенью, бросает, когда она под птичкой.
## «С упреждением» — решает падение капли до макушки тени с начальной скоростью, как BirdSplash.launch,
## сдвигает тень на её скорость за это время и бросает, когда расчётный промах меньше 4 px.
func _aim(shade: Phantom, naive: bool) -> Dictionary:
	var head: float = shade.global_position.y - shade.body.y * 0.5
	if naive:
		return {"x": shade.global_position.x, "y": head - ALTITUDE,
				"miss": player.global_position.x - shade.global_position.x, "tolerance": 10.0}
	var at: Vector2 = player.global_position + Vector2(-float(player.facing) * 5.0, 5.0)
	var v0 := Vector2(clampf(player.vel.x * BirdSplash.DRIFT, -BirdSplash.DRIFT_MAX, BirdSplash.DRIFT_MAX),
			maxf(26.0, 61.0 + player.vel.y * 0.18))
	var h: float = head - at.y
	if h <= 0.0:
		return {"x": shade.global_position.x, "y": head - ALTITUDE, "miss": INF, "tolerance": 4.0}
	var t: float = (-v0.y + sqrt(v0.y * v0.y + 2.0 * BirdSplash.GRAVITY * h)) / BirdSplash.GRAVITY
	var shade_x: float = shade.global_position.x + shade.vel.x * t
	return {"x": shade_x - v0.x * t + float(player.facing) * 5.0, "y": head - ALTITUDE,
			"miss": at.x + v0.x * t - shade_x, "tolerance": 4.0}


func _steer(x: float, y: float) -> void:
	var p: Vector2 = player.global_position
	for code in [KEY_A, KEY_D, KEY_W, KEY_S]:
		release(code)
	if x > p.x + 3.0:
		hold(KEY_D)
	elif x < p.x - 3.0:
		hold(KEY_A)
	if y < p.y - 4.0:
		hold(KEY_W)
	elif y > p.y + 4.0:
		hold(KEY_S)
