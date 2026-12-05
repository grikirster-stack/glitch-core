extends ScenarioBase
## Готовый горнолыжный курорт снежного края (docs/ski.md, World._place_ski_resort):
##  * в снежном мире курорт стоит — с другой стороны лагеря от Мурграда, мимо деревни;
##  * площадка старта, склон ◣, трамплин ◢◢, посадочный склон ◣, табло и прокат;
##  * одна линия канатки из четырёх опор и гондола; рычаг включён — огонёк светит в
##    верхнюю станцию, гондола ходит сама и стоит у площадки старта;
##  * с площадки: лыжи и сноуборд садятся на посадочный склон мягко, санки — живым;
##  * сохранение: опоры, канат и гондола те же;
##  * мир Мурграда, построенный следом, не хранит ни клетки снежного (тайлмап общий).

var _seed0: int = 0
var _x0: int = 0
var _gy: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	World.biome = Biomes.SNOW
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.time_of_day = 0.3
	await wait(0.3)
	var sr: Dictionary = World.ski_resort
	ok("в снежном мире есть курорт", not sr.is_empty(), str(sr))
	if sr.is_empty():
		finish()
		return
	_x0 = int(sr["x0"])
	_gy = int(sr["gy"])
	var vx: int = World.village_cell.x
	ok("курорт не в Мурграде и не у лагеря", absi(_x0 + 30 - vx) > World.VILLAGE_HALF + 30
			and (_x0 > World.W / 2 + 30 or _x0 + World.SKI_WIDTH < World.W / 2 - 30), "x0 %d, Мурград %d" % [_x0, vx])
	_shape()
	_machines()
	await _automation()
	await _jumps()
	_save_load()
	# Следующим сценариям — обычный мир Мурграда. Без очистки тайлмапа руками — как меню
	# «Загрузить» после игры в «Снегу»: от прошлого мира не должно остаться ни клетки.
	var slope: Vector2i = Vector2i(_x0 + 12, _top() + 4)
	World.biome = Biomes.MEADOW
	World.generate(_seed0)
	var ghosts: int = 0
	if World.tilemap:
		for c in World.tilemap.get_used_cells():
			if World.get_tile_v(c) == IDs.T.AIR:
				ghosts += 1
	ok("новый мир поверх старого: в воздухе не нарисовано ни клетки прошлого мира", ghosts == 0
			and (World.get_tile_v(slope) != IDs.T.AIR or World.tilemap == null
			or World.tilemap.get_cell_source_id(slope) == -1), "призрачных клеток %d" % ghosts)
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	finish()


func _top() -> int:
	return _gy - World.SKI_TOP


func _shape() -> void:
	var top: int = _top()
	var miss: Array = []
	for x in range(_x0 + 1, _x0 + 8):
		if World.get_tile(x, top) != IDs.T.STONE:
			miss.append(["площадка", x])
	for k in 10:
		if World.get_tile(_x0 + 8 + k, top + k) != IDs.T.SNOW_RAMP_L:
			miss.append(["склон", k])
	if World.get_tile(_x0 + 24, _gy - 7) != IDs.T.SNOW_RAMP_R or World.get_tile(_x0 + 25, _gy - 8) != IDs.T.SNOW_RAMP_R:
		miss.append("трамплин")
	for k in 5:
		if World.get_tile(_x0 + 45 + k, _gy - 5 + k) != IDs.T.SNOW_RAMP_L:
			miss.append(["посадка", k])
	ok("площадка, склон ◣, трамплин ◢◢ и посадочный склон на месте", miss.is_empty(), str(miss))
	ok("пол курорта — снег (едут санки)", World.get_tile(_x0 + 40, _gy) == IDs.T.SNOW)


func _machines() -> void:
	var cw: Cableway = World.cableway
	var pyl: Array = World.ski_resort["pylons"]
	var all: bool = true
	for c in pyl:
		all = all and cw.is_pylon(c)
	ok("четыре опоры канатки", all, str(pyl))
	var line: Array = cw.line_of(pyl[0])
	ok("одна линия: перрон — старт — над трамплином — дно", line.size() == 4
			and (line == pyl or line == [pyl[3], pyl[2], pyl[1], pyl[0]]), str(line))
	ok("на линии гондола", not cw.cabin_on_line(pyl[0]).is_empty())
	var blocked: Array = []
	for i in 3:
		var why: String = cw.path_blocked(pyl[i], pyl[i + 1])
		if why != "":
			blocked.append([i, why])
	ok("под канатом кабинке свободно", blocked.is_empty(), str(blocked))
	ok("прокат и табло", World.machines.get(Vector2i(_x0 + 3, _gy - 1)) is SkiRental
			and World.machines.get(Vector2i(_x0 + 53, _gy - 1)) is Scoreboard)
	var lv = World.machines.get(Vector2i(_x0 + 2, _top() - 1))
	var em = World.machines.get(Vector2i(_x0 + 4, _top() - 1))
	ok("рычаг включён, огонёк светит влево", lv is Lever and (lv as Lever).on and em is Ember and int(em.dir) == 2)
	ok("на площадке старта гондола остановится", Cableway.halt_ok(pyl[1]) and not Cableway.halt_ok(pyl[2]))


func _automation() -> void:
	var cw: Cableway = World.cableway
	var pyl: Array = World.ski_resort["pylons"]
	World.beams.mark_dirty()
	var lit: bool = await wait_until(func() -> bool: return (World.machines.get(pyl[1]) as Pylon).lit, 3.0)
	ok("луч огонька через рычаг — в верхнюю станцию", lit)
	var d0: int = cw.departures
	var went: bool = await wait_until(func() -> bool: return cw.departures > d0, 6.0)
	ok("автоматика: гондола поехала сама", went)
	var halted: bool = await wait_until(func() -> bool:
		var cab: Dictionary = cw.cabin_on_line(pyl[0])
		return cw.cabin_stop(cab) == pyl[1] and int(cab["st"]) == Cableway.ST_STOP, 40.0)
	ok("гондола стоит у площадки старта", halted, str(cw.cabin_on_line(pyl[0])))


func _jumps() -> void:
	player.invuln = 0.0
	for e in [[IDs.I.SKIS, true], [IDs.I.SNOWBOARD, true], [IDs.I.SLED, false]]:
		var gear: int = int(e[0])
		player.hp = player.max_hp()
		player.dead = false
		for i in player.inv.slots.size():
			player.inv.slots[i] = ItemStack.new()
		player.inv.slots[0] = ItemStack.new(gear, 1)
		player.inv.selected = 0
		stand_at_cell(Vector2i(_x0 + 4, _top() - 1))
		player.vel = Vector2.ZERO
		await wait(0.3)
		var soft0: int = player.ski_soft_landings
		var jumps0: int = player.ski_jumps
		hold(KEY_D)
		var landed: bool = await wait_until(func() -> bool:
			return player.ski_jumps > jumps0 and player.on_ground and player.global_position.x > float((_x0 + 30) * World.TILE), 9.0)
		release(KEY_D)
		await wait(0.6)
		var x: float = player.global_position.x / float(World.TILE) - float(_x0)
		var name: String = DB.item_name(gear)
		ok("%s: трамплин и посадка за пропастью" % name, landed, "x0+%.1f" % x)
		if bool(e[1]):
			ok("%s: сел на посадочный склон мягко, без урона" % name,
					player.ski_soft_landings > soft0 and player.hp >= player.max_hp() - 0.01,
					"x0+%.1f, здоровье %.0f" % [x, player.hp])
		else:
			ok("%s: короче — на ровное, больно, но живой" % name, not player.dead and player.hp > 0.0,
					"x0+%.1f, здоровье %.0f" % [x, player.hp])
	player.invuln = 1.0e9
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()


func _save_load() -> void:
	var cw: Cableway = World.cableway
	var before: String = str(cw.state_dict()["l"])
	ok("сохранение", Save.save_game("ski_resort_test"))
	cw.reset()
	ok("загрузка", Save.load_game("ski_resort_test"))
	var pyl: Array = World.ski_resort["pylons"]
	ok("после загрузки — та же линия и гондола", str(World.cableway.state_dict()["l"]) == before
			and World.cableway.line_of(pyl[0]).size() == 4 and not World.cableway.cabin_on_line(pyl[0]).is_empty())
	Save.remove("ski_resort_test")
