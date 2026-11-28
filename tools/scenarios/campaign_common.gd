extends ScenarioBase
## Общая часть сценариев кампании (ADR-004): мир сида Campaign.SEED на время сценария,
## глава в сцене, директор угрозы — вручную (в --scenario он молчит, а волны глав
## телеграфируют через Threat.tick).

var mission: Mission = null
## Вести Threat.tick из сценария (телеграфы волн главы).
var drive_threat: bool = false
var _seed0: int = 0


func _process(delta: float) -> void:
	if drive_threat and Game.state == Game.State.PLAYING:
		Threat.tick(delta)


## Свежий мир кампании и глава id (как main.gd: база, время, первый этап, набор).
func start_chapter(id: String) -> Mission:
	end_chapter()
	if _seed0 == 0:
		_seed0 = int(scene.get("seed_value"))
	scene.set("seed_value", Campaign.SEED)
	runner._reset_world()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.invuln = 1.0e9
	mission = Campaign.start(scene, id)
	if mission != null:
		mission.give_kit(player)
	return mission


## Убрать главу из сцены (до следующей или в конце сценария).
func end_chapter() -> void:
	drive_threat = false
	if mission != null and is_instance_valid(mission):
		mission.get_parent().remove_child(mission)
		mission.free()
	mission = null
	Game.mission = null
	var es = scene.get("end_screen")
	if es != null:
		es.hide_end()


## Конец сценария: глава прочь, сид сцены назад (следующий сценарий — на своём мире).
func finish() -> void:
	end_chapter()
	release_all()
	if _seed0 != 0:
		scene.set("seed_value", _seed0)
	super()


## Ждать, пока глава не перейдёт на этап st (или не кончится).
func wait_stage(st: int, timeout: float) -> bool:
	return await wait_until(func() -> bool:
		return mission.stage >= st or mission.result != Mission.Result.RUNNING, timeout)


## Поставить постройку в клетку рядом с базой (как игрок — в пустую клетку).
func build_at(kind: String, c: Vector2i, opts: Dictionary = {}) -> MachineBase:
	return CampaignBase.put(kind, c, opts)

# ------------------------------------------------------------------ НОЧЬ: БОЙ
## Бой бота на ночи главы (ADR-005 § 9.1): общий для campaign_nights и прохождений.

## Живые враги: фантомы, которые бьют (безвредное эхо глав 1–2 не в счёт).
func night_foes() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(n) or not (n is Phantom):
			continue
		var p: Phantom = n
		if p.alive and not p.harmless:
			out.append(p)
	return out


## Удар по ближайшему врагу. Жук или копатель у машины — встать на пол под ней
## (в свете, как ребёнок у горелки) и бить; эхо рядом с героем — бить, не сходя.
func swing_at_foes(foes: Array) -> bool:
	var best: Phantom = null
	var bd: float = INF
	var at_machine: Node2D = null
	for f in foes:
		if not is_instance_valid(f):
			continue
		var p: Phantom = f
		var tm: Node2D = null
		if p.siege_target != null and is_instance_valid(p.siege_target):
			tm = p.siege_target
		elif p.target_machine != null and is_instance_valid(p.target_machine):
			tm = p.target_machine
		var biting: bool = tm != null and p.global_position.distance_to(tm.global_position) < 40.0
		var d: float = p.global_position.distance_to(player.global_position)
		if not biting and (d > Player.REACH * 0.9 or p.state == Phantom.St.FLEE):
			continue
		# Жуки у машины важнее эха: эхо держит свет, горелку — только рука.
		var score: float = d - (1000.0 if biting else 0.0)
		if score < bd:
			bd = score
			best = p
			at_machine = tm if biting else null
	if best == null:
		return false
	if at_machine != null and best.global_position.distance_to(player.global_position) > Player.REACH * 0.8:
		stand_at_cell(floor_under(World.world_to_cell(at_machine.global_position)))
		await wait(0.05)
		if not is_instance_valid(best):
			return false
	aim(best.global_position)
	press_mouse(MOUSE_BUTTON_LEFT)
	await get_tree().physics_frame
	await get_tree().physics_frame
	release_mouse(MOUSE_BUTTON_LEFT)
	return true


## Пол под клеткой c или рядом: оттуда до машины на полке дотягиваются рукой.
func floor_under(c: Vector2i) -> Vector2i:
	for dy in range(0, 6):
		for dx in [1, -1, 2, -2, 0]:
			var s: Vector2i = c + Vector2i(int(dx), dy)
			if not World.in_bounds(s.x, s.y) or World.machines.has(s) or World.is_solid_cell(s):
				continue
			if World.is_solid_cell(s + Vector2i(0, -1)):
				continue
			if World.is_solid_cell(s + Vector2i(0, 1)) or World.machines.has(s + Vector2i(0, 1)):
				return s
	return stand_near(c)


## Клетка, где можно стоять рядом с c: воздух, под ногами твёрдое.
func stand_near(c: Vector2i) -> Vector2i:
	for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(1, 1),
			Vector2i(-1, 1), Vector2i(2, 1), Vector2i(-2, 1), Vector2i(0, 1), Vector2i(0, -1)]:
		var s: Vector2i = c + o
		if not World.in_bounds(s.x, s.y) or World.machines.has(s) or World.is_solid_cell(s):
			continue
		if World.is_solid_cell(s + Vector2i(0, -1)):
			continue
		if World.is_solid_cell(s + Vector2i(0, 1)) or World.machines.has(s + Vector2i(0, 1)):
			return s
	return c + Vector2i(1, 0)


## Отбиваться ЛКМ secs секунд игрового времени (или до итога главы): ближайший
## враг у героя или у машины. Возвращает число ударов.
func defend(secs: float) -> int:
	var t0: float = Game.game_time
	var swings: int = 0
	var cd: float = 0.0
	var last: float = Game.game_time
	while Game.game_time - t0 < secs and mission != null and mission.result == Mission.Result.RUNNING:
		cd -= Game.game_time - last
		last = Game.game_time
		if cd <= 0.0 and await swing_at_foes(night_foes()):
			swings += 1
			cd = 0.3
		await get_tree().process_frame
	clear_input()
	return swings
