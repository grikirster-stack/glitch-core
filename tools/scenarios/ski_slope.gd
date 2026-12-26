extends ScenarioBase
## Горнолыжный курорт (docs/ski.md), пакет «Снежный склон». Площадка в небе над лагерем,
## снег ставится кодом, герой ходит и катается только клавишами:
##  * снег, шейпер, санки, лыжи, сноуборд: рецепты руками, видны со снегом в рюкзаке;
##  * шейпер (ПКМ): блок → горка ◢ → горка ◣ → полублок → блок; камень не берёт;
##    форму, в которой застрял бы герой, не ставит;
##  * пешком: на горку и на полублок — без прыжка, со ступеньки горки вниз — не скачет;
##  * разбежался и жмётся к стенке под горкой — тело остаётся снаружи, котик в ней не вязнет;
##  * санки: с горки сами разгоняются, по ровному катятся и тормозят S;
##  * позы: на санках котик сидит, на доске стоит боком, на лыжах — как обычно; на горке
##    санки и доска наклоняют котика, в прыжке со снега он остаётся на них, а в прыжке
##    с камня с санками в руке — нет;
##  * трюки в полёте: на доске сальто с грэбом, на лыжах «ножницы»; товарищам по сети
##    трюк показывает их же процесс (время трюка по «слетел быстро — сел»);
##  * трамплин: с края горки вверх подбрасывает при любом разбеге; сел на склон по ходу — без
##    урона;
##    склон «лесенкой» из снежных блоков — тоже склон: посадка на ступень по ходу мягкая;
##  * с высоты на ровный снег и с санками больно (элитр нет — внизу не спастись).

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(_pick_x(), 3)
	_clear(Rect2i(_o.x - 2, 0, 112, 37))
	player.inv.slots[0] = ItemStack.new()
	player.inv.selected = 0
	await wait(0.2)
	_recipes()
	await _shaper()
	await _walk_slopes()
	_press_wall()
	await _poses()
	await _slide_and_jump()
	await _landings()
	clear_input()
	player.inv.slots[0] = ItemStack.new()
	finish()


func _recipes() -> void:
	var miss: Array = []
	for id in [IDs.I.SHAPER, IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]:
		if DB.find_recipe_for(id).is_empty():
			miss.append(DB.item_name(id))
	ok("у шейпера, санок, лыж и доски есть рецепт руками", miss.is_empty(), str(miss))
	player.inv.add(IDs.I.SNOW, 1)
	player.inv.mark_seen(IDs.I.SNOW)
	ok("со снегом в рюкзаке рецепты видны", DB.recipe_unlocked(DB.find_recipe_for(IDs.I.SLED))
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.SHAPER)))
	player.inv.remove_id(IDs.I.SNOW, 1)
	ok("снег ставится снежным блоком, блок и горки отдают снег",
			DB.item_place(IDs.I.SNOW) == "tile:%d" % IDs.T.SNOW and DB.tile_drop(IDs.T.SNOW) == IDs.I.SNOW
			and DB.tile_drop(IDs.T.SNOW_RAMP_R) == IDs.I.SNOW and DB.tile_drop(IDs.T.SNOW_HALF) == IDs.I.SNOW)


func _shaper() -> void:
	var f: int = _o.y + 8
	_floor(_o.x, _o.x + 12, f)
	stand_at_cell(Vector2i(_o.x + 2, f - 1))
	_hold(IDs.I.SHAPER)
	var c: Vector2i = Vector2i(_o.x + 5, f - 1)
	World.set_tile(c.x, c.y, IDs.T.SNOW)
	var seen: Array = []
	for i in 4:
		await _rmb(c)
		seen.append(World.get_tile_v(c))
	ok("шейпер: блок → горка вправо → горка влево → полублок → блок",
			seen == [IDs.T.SNOW_RAMP_R, IDs.T.SNOW_RAMP_L, IDs.T.SNOW_HALF, IDs.T.SNOW], str(seen))
	World.set_tile(c.x, c.y, IDs.T.STONE)
	await _rmb(c)
	ok("камень шейпер не берёт", World.get_tile_v(c) == IDs.T.STONE)
	# Полублок под самим героем: блок из него вырос бы в героя — не ставится.
	var under: Vector2i = Vector2i(_o.x + 8, f - 1)
	World.set_tile(under.x, under.y, IDs.T.SNOW_HALF)
	player.global_position = Vector2(under.x * World.TILE + 8.0, float(f * World.TILE) - 8.0 - Player.SIZE.y * 0.5)
	player.vel = Vector2.ZERO
	await wait(0.2)
	ok("герой стоит на полублоке (на полклетки выше пола)",
			absf(player.foot_point().y - (float(f * World.TILE) - 8.0)) < 1.0 and player.on_ground,
			"ступни %.1f, пол %d" % [player.foot_point().y, f * World.TILE])
	await _rmb(under)
	ok("полублок под героем в блок не превращается", World.get_tile_v(under) == IDs.T.SNOW_HALF)
	await _shaper_touch(c, f)
	_clear(Rect2i(_o.x, f - 3, 14, 4))


## Телефон: шейпер в хотбаре включает стройку, тап по снегу меняет форму клетки.
func _shaper_touch(c: Vector2i, f: int) -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("сенсорный слой есть", false)
		return
	clear_input()
	stand_at_cell(Vector2i(_o.x + 2, f - 1))
	World.set_tile(c.x, c.y, IDs.T.SNOW)
	tc.set_enabled(true)
	tc.build_mode = false
	player.camera.reset_smoothing()
	player.camera.position_smoothing_enabled = false
	player.camera.global_position = player.global_position
	player.camera.position_smoothing_enabled = true
	await wait(0.3)
	await _tap(1, UI.hud.hotbar_slot_rect(player.inv.selected).get_center())
	await wait(0.1)
	ok("тач: шейпер в хотбаре включает стройку", tc.build_mode)
	await _tap(2, get_viewport().get_canvas_transform() * World.cell_to_world(c))
	var shaped: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.SNOW_RAMP_R, 1.5)
	await wait(0.3)
	await _tap(2, get_viewport().get_canvas_transform() * World.cell_to_world(c))
	var again: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.SNOW_RAMP_L, 1.5)
	ok("тач: тап по снегу — горка, ещё тап — горка в другую сторону", shaped and again,
			"клетка %d" % World.get_tile_v(c))
	tc.build_mode = false
	tc.aim_cell = TouchControls.NO_CELL
	tc.set_enabled(false)
	clear_input()


func _walk_slopes() -> void:
	# Пол, горка ◢ вверх на ступень, сверху — полублок и снова блок: ступеньки без прыжка.
	var f: int = _o.y + 20
	var x0: int = _o.x
	_floor(x0, x0 + 30, f)
	World.set_tile(x0 + 8, f - 1, IDs.T.SNOW_RAMP_R)
	for x in range(x0 + 9, x0 + 30):
		World.set_tile(x, f - 1, IDs.T.SNOW)
	World.set_tile(x0 + 14, f - 2, IDs.T.SNOW_HALF)
	for x in range(x0 + 15, x0 + 30):
		World.set_tile(x, f - 2, IDs.T.SNOW)
	stand_at_cell(Vector2i(x0 + 3, f - 1))
	_hold(0)
	await wait(0.3)
	var hopped: Dictionary = {"air": 0}
	hold(KEY_D)
	var up: bool = await wait_until(func() -> bool: return _count_air(hopped) and player.global_position.x > float((x0 + 18) * World.TILE), 4.0)
	release(KEY_D)
	await wait(0.3)
	ok("пешком: на горку и через полублок — наверх без прыжка",
			up and absf(player.foot_point().y - float((f - 2) * World.TILE)) < 1.0,
			"x %.0f, ступни %.1f, верх %d" % [player.global_position.x, player.foot_point().y, (f - 2) * World.TILE])
	ok("по ступенькам и горке шли по земле (в воздухе ≤ 3 кадров)", int(hopped["air"]) <= 3,
			"кадров в воздухе %d" % int(hopped["air"]))
	# Обратно вниз: с полублока и горки — не скачем.
	hopped["air"] = 0
	hold(KEY_A)
	var down: bool = await wait_until(func() -> bool: return _count_air(hopped) and player.global_position.x < float((x0 + 4) * World.TILE), 4.0)
	release(KEY_A)
	ok("пешком вниз по горке — по земле, не прыжками", down and int(hopped["air"]) <= 3,
			"кадров в воздухе %d" % int(hopped["air"]))
	_clear(Rect2i(x0, f - 4, 32, 6))


## Разбег в стенку под горкой ◣ (курорт, стенка с трамплином игрока) и дальше держит «вправо»: игра ищет
## точку касания делением пополам и ставила котика не туда, где проверила, а на 0,0005 px дальше — уже в
## стенку. Так кончался каждый седьмой разбег: не лез, не прыгал и «стоял» в воздухе (курорт, сид 90210).
## Клетки — только в массиве мира и на время проверки: постройки и растения рядом не тронуты.
func _press_wall() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	var row: int = 8
	var tries: int = 0
	var stuck: int = 0
	for column in range(260, 500, 4):
		var was: Dictionary = {}
		for x in range(column - 2, column + 2):
			for y in range(row - 2, row + 5):
				was[y * World.W + x] = World.tiles[y * World.W + x]
				World.tiles[y * World.W + x] = IDs.T.AIR if x != column or y < row else IDs.T.STONE
		World.tiles[row * World.W + column] = IDs.T.SNOW_RAMP_L
		for turn in 5:
			tries += 1
			var p: Vector2 = Vector2(float(column * World.TILE) - player.body.x * 0.5 - rng.randf_range(0.5, 2.7),
					float((row + 1) * World.TILE) + 13.0)
			for frame in 20:
				var pace: Vector2 = Vector2(Player.SPEED if frame == 0 else Player.ACCEL / 60.0, 0.0)
				p = World.move_hero(p, pace * (1.0 / 60.0), player.body)["position"]
				if World._hero_blocked(p, player.body):
					stuck += 1
					break
		for i in was:
			World.tiles[i] = was[i]
	ok("у стенки под горкой котик не вязнет", stuck == 0 and tries == 300, "застрял в %d разбегах из %d" % [stuck, tries])


## Позы на снаряжении: снежный пол, горка ◣ вниз вправо и каменный пол рядом.
func _poses() -> void:
	var f: int = _o.y + 20
	var x0: int = _o.x
	_floor(x0, x0 + 8, f)
	World.set_tile(x0 + 8, f, IDs.T.SNOW_RAMP_L)
	_floor(x0 + 8, x0 + 14, f + 1)
	for x in range(x0 + 16, x0 + 24):
		World.set_tile(x, f, IDs.T.STONE)
	stand_at_cell(Vector2i(x0 + 3, f - 1))
	player.facing = 1
	var stances: Array = []
	var lays: Array = []
	for id in [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]:
		_hold(id)
		await wait(0.2)
		stances.append(player.ride_stance(player.ride_gear()))
		lays.append(player.body_layout())
	ok("на санках котик сидит, на лыжах стоит, на доске — стойка боком",
			stances == [Avatar.POSE_SIT, Avatar.POSE_STAND, Avatar.POSE_BOARD], str(stances))
	var sit_leg: Rect2 = lays[0]["leg_front"]
	var ski_leg: Rect2 = lays[1]["leg_front"]
	var gap: float = (lays[2]["leg_front"] as Rect2).position.x - (lays[2]["leg_back"] as Rect2).end.x
	ok("сидя лапки лежат вдоль санок, на лыжах стоят, на доске — врозь",
			sit_leg.size.x > sit_leg.size.y and ski_leg.size.y > ski_leg.size.x and gap >= 4.0,
			"санки %s, лыжи %s, между лапками на доске %.0f px" % [str(sit_leg.size), str(ski_leg.size), gap])
	# Прыжок со снега: в воздухе котик остаётся на санках.
	_hold(IDs.I.SLED)
	await wait(0.2)
	hold(KEY_SPACE)
	var up: bool = await wait_until(func() -> bool: return not player.on_ground and not player.on_snow(), 1.0)
	var air_ride: int = player.ride_gear()
	release(KEY_SPACE)
	ok("прыжок со снега: в воздухе котик сидит на санках", up and air_ride == IDs.I.SLED, "едет на %d" % air_ride)
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	# На горке ◣ (вниз вправо): доска и санки наклоняют котика по ходу, лыжник стоит прямо.
	player.set_physics_process(false)
	player.global_position = Vector2(float((x0 + 8) * World.TILE + 10), float(f * World.TILE + 4) - Player.SIZE.y * 0.5)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.facing = 1
	var leans: Array = []
	for id in [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]:
		_hold(id)
		leans.append(player.ride_xform().get_rotation())
	var board_down: int = player.ride_stance(IDs.I.SNOWBOARD)
	player.facing = -1
	var board_up: int = player.ride_stance(IDs.I.SNOWBOARD)
	player.facing = 1
	var want: float = PI * 0.25 * Player.RIDE_LEAN
	ok("на горке санки и доска наклоняют котика по ходу, лыжник стоит прямо",
			absf(float(leans[0]) - want) < 0.01 and absf(float(leans[1])) < 0.01 and absf(float(leans[2]) - want) < 0.01,
			"наклон, рад: санки %.2f, лыжи %.2f, доска %.2f" % [leans[0], leans[1], leans[2]])
	ok("на доске на горке: вниз по ходу — передняя лапка длиннее, вверх — задняя",
			board_down == Avatar.POSE_BOARD_DOWN and board_up == Avatar.POSE_BOARD_UP, "%d и %d" % [board_down, board_up])
	# Трюк в полёте: на доске грэб, на лыжах «ножницы», на санках котик сидит как сидел.
	player.global_position += Vector2(0.0, -48.0)
	player.on_ground = false
	player.ski_trick = Player.SKI_FLIP_TIME * 0.5
	var tricks: Array = []
	for id in [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]:
		_hold(id)
		tricks.append(player.ride_stance(player.ride_gear()))
	var turned: float = absf(player.ride_xform().get_rotation())
	player.ski_trick = Player.SKI_FLIP_TIME + 0.1
	var after: Array = [player.ride_stance(IDs.I.SKIS), player.ride_stance(IDs.I.SNOWBOARD)]
	ok("трюк в полёте: на доске сальто с грэбом, на лыжах «ножницы», на санках котик сидит",
			tricks == [Avatar.POSE_SIT, Avatar.POSE_SKI_SPLIT, Avatar.POSE_BOARD_GRAB] and turned > 3.0
			and after == [Avatar.POSE_STAND, Avatar.POSE_BOARD],
			"в трюке %s, поворот доски %.2f рад, после трюка %s" % [str(tricks), turned, str(after)])
	# Товарищи по сети считают время трюка сами: слетел быстрее бега — пошёл, сел — кончился.
	player.ski_trick = 0.0
	player.on_ground = true
	player.vel = Vector2(Player.SPEED + 60.0, 0.0)
	player._tick_trick_view(0.1, true)
	var on_snow_t: float = player.ski_trick
	player.on_ground = false
	player._tick_trick_view(0.1, true)
	player._tick_trick_view(0.1, true)
	var in_air_t: float = player.ski_trick
	var shows: bool = player.tricking()
	player.on_ground = true
	player._tick_trick_view(0.1, true)
	ok("товарищ по сети видит трюк: время трюка идёт в полёте после разгона и гаснет на земле",
			on_snow_t == 0.0 and absf(in_air_t - 0.2) < 0.001 and shows and player.ski_trick == 0.0,
			"на снегу %.2f, в полёте %.2f, после посадки %.2f" % [on_snow_t, in_air_t, player.ski_trick])
	player.vel = Vector2.ZERO
	player.set_physics_process(true)
	# Камень: санки в руке, но котик идёт пешком и в прыжке на них не садится.
	stand_at_cell(Vector2i(x0 + 19, f - 1))
	_hold(IDs.I.SLED)
	await wait(0.3)
	var ground_ride: int = player.ride_gear()
	hold(KEY_SPACE)
	var up2: bool = await wait_until(func() -> bool: return not player.on_ground and player.vel.y < -40.0, 1.0)
	var stone_air: int = player.ride_gear()
	release(KEY_SPACE)
	ok("на камне с санками в руке котик идёт пешком и в прыжке на них не садится",
			up2 and ground_ride == 0 and stone_air == 0, "на земле %d, в прыжке %d" % [ground_ride, stone_air])
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	_hold(0)
	_clear(Rect2i(x0, f - 4, 26, 7))


## Гора: плато, спуск ◣ на N клеток, ровный выкат, трамплин ◢ из двух клеток и длинный
## склон ◣ для посадки за пропастью.
func _slide_and_jump() -> void:
	var top: int = _o.y + 4
	var x0: int = _o.x
	var n: int = 6
	_floor(x0, x0 + 5, top)
	for i in n:
		World.set_tile(x0 + 5 + i, top + i, IDs.T.SNOW_RAMP_L)
	var run_row: int = top + n
	var jx: int = x0 + 5 + n + 6
	_floor(x0 + 5 + n, jx, run_row)
	World.set_tile(jx, run_row - 1, IDs.T.SNOW_RAMP_R)
	World.set_tile(jx, run_row, IDs.T.SNOW)
	World.set_tile(jx + 1, run_row - 2, IDs.T.SNOW_RAMP_R)
	World.set_tile(jx + 1, run_row - 1, IDs.T.SNOW)
	World.set_tile(jx + 1, run_row, IDs.T.SNOW)
	# Посадочный склон за пропастью: начинается на уровне края трамплина.
	var lx0: int = jx + 4
	var land_n: int = 22
	for i in land_n:
		World.set_tile(lx0 + i, run_row - 2 + i, IDs.T.SNOW_RAMP_L)
	_floor(lx0 + land_n, lx0 + land_n + 20, run_row - 2 + land_n)
	_every_run(x0, top, float((jx + 2) * World.TILE))
	stand_at_cell(Vector2i(x0 + 3, top - 1))
	_hold(IDs.I.SLED)
	player.hp = player.max_hp()
	player.invuln = 0.0
	await wait(0.3)
	ok("санки на снегу — котик едет (не шагает)", player.ski_pose() and player.on_snow())
	# Толкнулся к спуску — дальше санки едут сами.
	hold(KEY_D)
	await wait(0.8)
	release(KEY_D)
	var st: Dictionary = {"max": 0.0}
	var bottom: bool = await wait_until(func() -> bool: return _track_speed(st) and player.global_position.x > float((x0 + 5 + n) * World.TILE), 6.0)
	ok("с горки санки разгоняются сами (быстрее бега)", bottom and float(st["max"]) > Player.SPRINT_SPEED,
			"скорость %.0f px/с" % float(st["max"]))
	var jumps0: int = player.ski_jumps
	var hp0: float = player.hp
	var launched: bool = await wait_until(func() -> bool: return player.ski_jumps > jumps0, 4.0)
	var trick_on: bool = player.tricking()
	ok("трамплин: с края горки вверх — подбросило", launched and player.last_ski_launch > 150.0,
			"прыжков %d, подброс %.0f px/с" % [player.ski_jumps - jumps0, player.last_ski_launch])
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.1)
	ok("с отрыва идёт трюк, после посадки — нет", trick_on and not player.tricking())
	ok("перелетел пропасть и сел на склон по ходу — без урона",
			landed and player.global_position.x > float(lx0 * World.TILE) and player.hp >= hp0 - 0.01
			and player.ski_soft_landings >= 1 and not player.dead,
			"x %.0f (склон с %d), здоровье %.0f → %.0f, мягких %d, падение %.1f клеток" % [player.global_position.x,
			lx0 * World.TILE, hp0, player.hp, player.ski_soft_landings, player.last_fall_tiles])
	# Тормоз: S на ровном у подножия.
	await wait_until(func() -> bool: return player.global_position.x > float((lx0 + land_n + 1) * World.TILE), 6.0)
	hold(KEY_S)
	var stopped: bool = await wait_until(func() -> bool: return absf(player.vel.x) < 5.0, 2.0)
	release(KEY_S)
	ok("S — санки тормозят", stopped, "скорость %.0f" % player.vel.x)
	player.invuln = 1.0e9
	if player.dead:
		player.respawn_at(World.cell_to_world(Vector2i(x0 + 3, top - 1)))
	_clear(Rect2i(x0 - 1, 0, 108, 37))


## Разбег с сорока мест плато через 0,4 px: котик подъезжает к краю трамплина (lip, px) в любой фазе
## шага. Кадры считаем сами, без ожидания.
func _every_run(x0: int, top: int, lip: float) -> void:
	player.set_physics_process(false)
	hold(KEY_D)
	var missed: Array = []
	for id in [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD]:
		_hold(id)
		for start in 40:
			stand_at_cell(Vector2i(x0 + 2, top - 1))
			player.global_position.x += float(start) * 0.4
			player.on_ground = true
			var jumps: int = player.ski_jumps
			for frame in 240:
				player._integrate(1.0 / 60.0, false)
				if player.global_position.x > lip + 16.0:
					break
			if player.ski_jumps == jumps:
				missed.append("%s с %.1f px" % [DB.item_name(id), float(start) * 0.4])
	release(KEY_D)
	player.set_physics_process(true)
	ok("трамплин подбрасывает при любом разбеге", missed.is_empty(), "не подбросил %d раз из 120: %s"
			% [missed.size(), ", ".join(missed.slice(0, 5))])


func _landings() -> void:
	# С 14 клеток на ровный снег — с санками всё равно больно.
	var f: int = _o.y + 30
	var x0: int = _o.x
	_floor(x0, x0 + 40, f)
	_hold(IDs.I.SLED)
	player.invuln = 0.0
	player.hp = player.max_hp()
	stand_at_cell(Vector2i(x0 + 4, f - 15))
	var landing_speed: float = 200.0
	player.vel.x = landing_speed
	player.on_ground = false
	player.set("_ski_air", true)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.1)
	ok("на ровный снег с 14 клеток — больно и с санками", player.hp < player.max_hp() - 10.0,
			"здоровье %.0f, падение %.1f клеток" % [player.hp, player.last_fall_tiles])
	ok("после жёсткой посадки санки продолжают катиться", player.vel.x > landing_speed - 20.0,
			"скорость %.0f → %.0f px/с" % [landing_speed, player.vel.x])
	# Тот же прыжок на горку вниз по ходу — мягко.
	for i in 16:
		World.set_tile(x0 + 15 + i, f - 16 + i, IDs.T.SNOW_RAMP_L)
	player.hp = player.max_hp()
	var soft0: int = player.ski_soft_landings
	stand_at_cell(Vector2i(x0 + 16, f - 31))
	player.vel = Vector2(120.0, 0.0)
	player.on_ground = false
	player.set("_ski_air", true)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.1)
	ok("на горку по ходу с ещё большей высоты — мягко", player.hp >= player.max_hp() - 0.01
			and player.ski_soft_landings == soft0 + 1,
			"здоровье %.0f, падение %.1f клеток" % [player.hp, player.last_fall_tiles])
	# Склон «лесенкой» из снежных блоков (как длинный спуск Космосклона): ступени по 3 клетки,
	# вниз по одной. С той же высоты на ступень по ходу — мягко (раньше было −48).
	_clear(Rect2i(x0 - 1, 0, 50, f + 2))
	for s in 8:
		for k in 3:
			World.set_tile(x0 + 20 + s * 3 + k, f - 8 + s, IDs.T.SNOW)
	_hold(IDs.I.SKIS)
	player.hp = player.max_hp()
	soft0 = player.ski_soft_landings
	stand_at_cell(Vector2i(x0 + 21, f - 23))
	player.vel = Vector2(120.0, 0.0)
	player.on_ground = false
	player.set("_ski_air", true)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.1)
	ok("на склон-лесенку по ходу — мягко", player.hp >= player.max_hp() - 0.01
			and player.ski_soft_landings == soft0 + 1 and player.last_fall_tiles > 8.0,
			"здоровье %.0f, падение %.1f клеток" % [player.hp, player.last_fall_tiles])
	player.invuln = 1.0e9
	_clear(Rect2i(x0 - 1, 0, 50, f + 2))


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Площадка в небе: 110 клеток, где земля ниже всего (до неё ≥ 37 рядов воздуха).
func _pick_x() -> int:
	var best: int = 20
	var best_row: int = -1
	for x0 in range(10, World.W - 120, 8):
		var top: int = World.H
		for x in range(x0, x0 + 110):
			top = mini(top, int(World.surface[x]))
		if top > best_row:
			best_row = top
			best = x0
	return best + 2

func _clear(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			World.set_tile(x, y, IDs.T.AIR)


func _floor(x0: int, x1: int, row: int) -> void:
	for x in range(x0, x1):
		World.set_tile(x, row, IDs.T.SNOW)


func _hold(id: int) -> void:
	player.inv.slots[0] = ItemStack.new(id, 1) if id != 0 else ItemStack.new()
	player.inv.selected = 0


## Одно нажатие ПКМ по клетке c.
func _rmb(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)


## Счёт кадров в воздухе (для wait_until: всегда true, только копит).
func _count_air(d: Dictionary) -> bool:
	if not player.on_ground:
		d["air"] = int(d["air"]) + 1
	return true


func _tap(index: int, pos: Vector2) -> void:
	touch_event(index, pos, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	touch_event(index, pos, false)
	await get_tree().physics_frame


func _track_speed(d: Dictionary) -> bool:
	d["max"] = maxf(float(d["max"]), absf(player.vel.x))
	return true
