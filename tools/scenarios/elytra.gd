extends ScenarioBase
## Элитры (как в Minecraft) и ночные птицы. Только шов ввода, как у человека.
##  * без элитр второй прыжок в воздухе крыльев не раскрывает;
##  * первые элитры в рюкзаке — уведомление, как лететь; в падении — подсказка
##    «раскрыть элитры»;
##  * с элитрами второй прыжок раскрывает крылья: снижение медленное, полёт далеко
##    вбок (качество планирования больше 2.5), в полёте — подсказка «вверх / пике»;
##  * S — пике (скорость растёт), W — нос вверх (герой набирает высоту), пробел
##    складывает крылья, посадка — тоже;
##  * ночь: стая 3–5 птиц над поверхностью, взмах сбивает птицу, с неё падают
##    элитры (ГСЧ птицы подобран на выпадение), днём стая улетает;
##  * директор: птицы прилетают ровно в те ночи, где Game.bird_night_roll = true.

## Старт полёта — столько клеток над самой высокой поверхностью трассы.
const SKY_TILES: int = 40
## Пике с горкой съедает столько клеток высоты: меньше неба на трассах у героя — ищем трассу
## по всему миру, а нет такой и там — пике короче (на сиде 777 неба везде не больше 33 клеток,
## и котик врезался в землю в пике).
const SKY_ROOM: int = 36
const DIVE_T: float = 0.55
const DIVE_SHORT_T: float = 0.35
## Трасса полёта вправо, клеток.
const RUN_TILES: int = 110

var _start: Vector2 = Vector2.ZERO
## Неба над трассой старта, клеток (_sky_start).
var _room: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	_start = _sky_start()
	ok("есть открытое небо для полёта", _start != Vector2.ZERO, str(_start))
	if _start == Vector2.ZERO:
		finish()
		return
	await _no_elytra()
	await _glide()
	await _dive_climb_fold()
	await _landing()
	await _birds()
	await _director()
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОЛЁТ

func _no_elytra() -> void:
	while player.inv.count_of(IDs.I.ELYTRA) > 0:
		player.inv.remove_id(IDs.I.ELYTRA, 1)
	await _drop_from_sky()
	await _tap(KEY_SPACE)
	await wait(0.15)
	ok("без элитр прыжок в воздухе крыльев не раскрывает", not player.gliding)
	clear_input()


func _glide() -> void:
	player.inv.seen_items.erase(IDs.I.ELYTRA)
	player.inv.add(IDs.I.ELYTRA, 1)
	await wait(0.1)
	ok("первые элитры — уведомление, как лететь", note_has("Элитры!"), _last_note())
	await _drop_from_sky()
	ok("в падении с элитрами подсказка — раскрыть", UI.hud.hint_text == HUD.HINT_ELYTRA,
			"«%s»" % UI.hud.hint_text)
	var fall_vy: float = player.vel.y
	await _tap(KEY_SPACE)
	await wait(0.15)
	ok("второй прыжок в воздухе раскрыл элитры", player.gliding)
	var p0: Vector2 = player.global_position
	await wait(2.5)
	var p1: Vector2 = player.global_position
	var dx: float = p1.x - p0.x
	var dy: float = maxf(p1.y - p0.y, 1.0)
	print("  [замер] планирование 2.5 с: вбок %.0f px, вниз %.0f px, качество %.1f, скорость %.0f px/с" % [
			dx, dy, dx / dy, player.vel.length()])
	ok("герой всё ещё планирует", player.gliding)
	ok("планирует далеко вбок: качество > 2.5, вбок > 200 px", dx / dy > 2.5 and dx > 200.0,
			"вбок %.0f, вниз %.0f" % [dx, dy])
	ok("снижение медленнее падения", player.vel.y < fall_vy * 0.5 + 60.0,
			"%.0f против %.0f" % [player.vel.y, fall_vy])
	ok("в полёте подсказка — вверх / пике", UI.hud.hint_text == HUD.HINT_GLIDE,
			"«%s»" % UI.hud.hint_text)
	clear_input()


func _dive_climb_fold() -> void:
	await _launch()
	# Раскрылись в падении носом вниз — даём выровняться на ровное планирование.
	await wait(1.2)
	var v0: float = player.vel.length()
	hold(KEY_S)
	await wait(DIVE_T if _room >= SKY_ROOM else DIVE_SHORT_T)
	var v_dive: float = player.vel.length()
	release(KEY_S)
	ok("S — пике: скорость растёт", player.gliding and v_dive > v0 + 60.0,
			"%.0f → %.0f px/с" % [v0, v_dive])
	# Горка: нос выходит из пике (ещё снижаемся), потом герой идёт вверх. Мерим
	# подъём от нижней точки выхода.
	var bottom: float = player.global_position.y
	var top: float = INF
	hold(KEY_W)
	for i in 20:
		await wait(0.05)
		var y: float = player.global_position.y
		if y > bottom:
			bottom = y
			top = INF
		else:
			top = minf(top, y)
	release(KEY_W)
	var gain: float = bottom - top if top < INF else 0.0
	print("  [замер] пике %.0f → %.0f px/с, горка вверх на %.0f px" % [v0, v_dive, gain])
	ok("W после пике — герой набирает высоту", gain > 24.0, "%.0f px" % gain)
	ok("в горке крылья не сложились", player.gliding)
	await _tap(KEY_SPACE)
	await wait(0.15)
	ok("пробел в полёте складывает крылья", not player.gliding)
	clear_input()
	# Без зажатой W пробел — ещё и новое нажатие прыжка: раньше крылья складывались и тут же
	# раскрывались снова.
	await _launch()
	await wait(0.3)
	await _tap(KEY_SPACE)
	await wait(0.15)
	ok("пробел складывает крылья и без W", not player.gliding)
	clear_input()


func _landing() -> void:
	await _launch()
	ok("крылья раскрыты перед посадкой", player.gliding)
	# Садится на землю или в воду: на сиде 31415 спуск кончается в озере — там котик не «на
	# земле», а плывёт, но крылья так же сложены.
	var landed: bool = await wait_until(func() -> bool: return player.on_ground or player.in_water(), 14.0)
	await wait(0.1)
	ok("посадка: герой на земле или в воде, крылья сложены", landed and not player.gliding,
			"на земле %s, в воде %s, полёт %s" % [str(player.on_ground), str(player.in_water()), str(player.gliding)])
	clear_input()


# ------------------------------------------------------------------ ПТИЦЫ

func _birds() -> void:
	var t0: float = Game.time_of_day
	Game.time_of_day = Balance.NIGHT_START + 0.02
	stand_at_cell(Vector2i(World.world_to_cell(_start).x, World.surface[World.world_to_cell(_start).x] - 1))
	player.vel = Vector2.ZERO
	await wait(0.3)
	var flock: Array = Game.spawn_bird_flock(777)
	ok("ночью прилетает стая 3–5 птиц", flock.size() >= Balance.BIRD_FLOCK_MIN
			and flock.size() <= Balance.BIRD_FLOCK_MAX, "%d" % flock.size())
	await wait(1.5)
	var stuck: int = 0
	for b in flock:
		if is_instance_valid(b) and World.rect_solid(Rect2(b.global_position - Bird.SIZE * 0.5, Bird.SIZE), true):
			stuck += 1
	ok("птицы летают и не сидят в породе", _alive_birds() == flock.size() and stuck == 0,
			"живых %d, в породе %d" % [_alive_birds(), stuck])
	# Сбить птицу взмахом. ГСЧ птицы — на выпадение элитр (шанс BIRD_DROP_ELYTRA).
	var have0: int = player.inv.count_of(IDs.I.ELYTRA)
	var target: Bird = flock[0]
	target.set_physics_process(false)
	target.rng.seed = _seed_where(func(x: float) -> bool: return x < Balance.BIRD_DROP_ELYTRA)
	target.global_position = player.global_position + Vector2(30.0, -14.0)
	select_empty_slot()
	aim(target.global_position)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("взмах сбил птицу", not is_instance_valid(target) or not target.alive)
	var got: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.ELYTRA) > have0, 4.0)
	ok("с птицы выпали элитры и попали в рюкзак", got,
			"%d → %d" % [have0, player.inv.count_of(IDs.I.ELYTRA)])
	# Вторая птица — ГСЧ мимо шанса: элитр нет.
	var other: Bird = flock[1]
	other.set_physics_process(false)
	other.rng.seed = _seed_where(func(x: float) -> bool: return x >= Balance.BIRD_DROP_ELYTRA)
	other.global_position = player.global_position + Vector2(-30.0, -14.0)
	var have1: int = player.inv.count_of(IDs.I.ELYTRA)
	aim(other.global_position)
	await wait(0.6)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(1.2)
	ok("птица без удачи элитр не роняет", (not is_instance_valid(other) or not other.alive)
			and player.inv.count_of(IDs.I.ELYTRA) == have1)
	clear_input()
	# Рассвет: стая улетает вверх и исчезает.
	Game.time_of_day = 0.3
	var gone: bool = await wait_until(func() -> bool: return _alive_birds() == 0, 15.0)
	ok("днём птицы улетают", gone, "осталось %d" % _alive_birds())
	Game.time_of_day = t0


func _director() -> void:
	var day0: int = Game.day_number
	var t0: float = Game.time_of_day
	var yes: int = -1
	var no: int = -1
	for d in range(2, 80):
		var roll: bool = Game.bird_night_roll(World.world_seed, d)
		if roll and yes < 0:
			yes = d
		elif not roll and no < 0:
			no = d
	ok("у мира есть ночи с птицами и без", yes > 0 and no > 0, "да %d, нет %d" % [yes, no])
	Game.birds_in_scenario = true
	# День: броска нет.
	Game.day_number = yes
	Game._bird_night = -1
	Game.time_of_day = 0.3
	await wait(0.3)
	ok("днём птицы не прилетают", _alive_birds() == 0 and Game._bird_night == -1)
	# Ночь без удачи: бросок сделан, птиц нет.
	Game.day_number = no
	Game.time_of_day = Balance.NIGHT_START + 0.01
	await wait(0.3)
	ok("ночь без удачи — птиц нет", _alive_birds() == 0 and Game._bird_night == no,
			"птиц %d" % _alive_birds())
	# Ночь с удачей: стая.
	Game.day_number = yes
	await wait(0.3)
	ok("ночь с удачей — прилетела стая", _alive_birds() >= Balance.BIRD_FLOCK_MIN,
			"птиц %d" % _alive_birds())
	Game.birds_in_scenario = false
	for b in get_tree().get_nodes_in_group("bird"):
		b.queue_free()
	Game.day_number = day0
	Game.time_of_day = t0
	await wait(0.1)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Точка старта полёта: над столбцом героя, на SKY_TILES выше самой высокой
## поверхности трассы вправо. Ноль — неба нет.
func _sky_start() -> Vector2:
	# Из нескольких трасс рядом с героем — та, где над землёй, кронами и обломками
	# больше всего неба: кроны деревьев твёрдые, в них крылья складываются.
	var hx: int = World.world_to_cell(player.global_position).x
	var best: Vector2 = Vector2.ZERO
	var best_room: int = -1
	var starts: Array = []
	for shift in [0, -60, 60, -120, 120, -180, 180]:
		starts.append(clampi(hx + int(shift), 4, World.W - RUN_TILES - 4))
	for round_i in 2:
		if round_i == 1:
			if best_room >= SKY_ROOM:
				break
			# Неба у героя мало — трассы по всему миру.
			starts = range(4, World.W - RUN_TILES - 4, 30)
		for s in starts:
			var x0: int = int(s)
			var top: int = World.H
			for x in range(x0, x0 + RUN_TILES):
				top = mini(top, _first_solid_y(x))
			var y: int = maxi(3, top - SKY_TILES)
			var room: int = top - y
			var p: Vector2 = Vector2(float(x0 * World.TILE) + 8.0, float(y * World.TILE))
			if room > best_room and not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
				best_room = room
				best = p
	print("  [замер] старт полёта %s, неба до первой преграды %d клеток" % [str(best), best_room])
	_room = best_room
	return best if best_room >= 24 else Vector2.ZERO


func _first_solid_y(x: int) -> int:
	for y in World.H:
		if World.is_solid_cell(Vector2i(x, y)):
			return y
	return World.H


## Герой в небе, бежит вправо и уже падает.
func _drop_from_sky() -> void:
	clear_input()
	player.gliding = false
	player.global_position = _start
	player.vel = Vector2.ZERO
	player.on_ground = false
	hold(KEY_D)
	await wait(0.4)


## Падение и раскрытые крылья.
func _launch() -> void:
	await _drop_from_sky()
	await _tap(KEY_SPACE)
	await wait(0.15)


## Короткое нажатие: два кадра физики — герой видит фронт.
func _tap(code: int) -> void:
	hold(code)
	await wait(0.06)
	release(code)


func _alive_birds() -> int:
	var n: int = 0
	for b in get_tree().get_nodes_in_group("bird"):
		if is_instance_valid(b) and bool(b.get("alive")) and not b.is_queued_for_deletion():
			n += 1
	return n


## Сид ГСЧ, у которого первое randf() удовлетворяет условию.
func _seed_where(cond: Callable) -> int:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in range(1, 5000):
		r.seed = s
		if cond.call(r.randf()):
			return s
	return 1


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
