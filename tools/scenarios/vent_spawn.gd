extends ScenarioBase
## Спавн из вентиляций (ADR-001, § 4.5): фантом выходит из одной из трёх
## ближайших к игроку незапечатанных вентиляций, с телеграфом
## (сигнал vent_warning + гул) за VENT_TELEGRAPH секунд до появления.
##
## Вентиляций в мире мало (генератор мира ставит их редко), поэтому сценарий
## добавляет свои на поверхности на разных расстояниях от игрока.
## Вентиляция в закрытой пещере эху не годится: пар из неё, а эхо — у чужого
## устья, без телеграфа (сид 2025). Проверка — карман под землёй рядом с героем.

const REQUESTS: int = 12
const EXTRA_DX: Array = [14, 22, -24, 32, -36, 48, 60]
const POCKET_DX: int = 11      ## карман — ближе вентиляций кольца, но под землёй
const POCKET_DEPTH: int = 6

var _warned: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = Balance.START_TIME   # днём директор сам не спавнит
	Threat.reset()
	var pc: Vector2i = World.world_to_cell(player.global_position)
	for dx in EXTRA_DX:
		var x: int = clampi(pc.x + int(dx), 2, World.W - 3)
		var c: Vector2i = Vector2i(x, int(World.surface[x]) - 1)
		if World.get_tile_v(c) == IDs.T.AIR and not World.vents.has(c):
			World.vents.append(c)
	var exp0: Array = _expected()
	ok("есть три кандидата в вентиляции", exp0.size() == Balance.VENT_SPAWN_COUNT, str(exp0))
	if exp0.size() < 2:
		finish()
		return
	# Ближайшую запечатываем решёткой — из неё спавна быть не должно.
	var sealed: Vector2i = exp0[0]
	World.set_tile(sealed.x, sealed.y, IDs.T.VENT_GRATE)
	var expected: Array = _expected()
	ok("запечатанная вентиляция выбыла", not expected.has(sealed), str(expected))

	Threat.vent_warning.connect(_on_warning)
	var loops0: int = Sfx.loop_count()
	var before: int = _alive()
	for i in REQUESTS:
		Threat.request_spawn("echo")
	ok("телеграф: сигнал vent_warning на каждый спавн", _warned.size() == REQUESTS,
			"%d из %d" % [_warned.size(), REQUESTS])
	var all_in: bool = true
	var distinct: Dictionary = {}
	for c in _warned:
		distinct[c] = true
		if not expected.has(c):
			all_in = false
	ok("все спавны — из трёх ближайших вентиляций", all_in, str(distinct.keys()))
	ok("вентиляции выбираются взвешенно, а не одна и та же", distinct.size() >= 2,
			"разных %d" % distinct.size())
	ok("из запечатанной — ни одного", not _warned.has(sealed))
	ok("вентиляции гудят на телеграфе", Sfx.loop_count() >= loops0 + REQUESTS,
			"эмиттеров %d → %d" % [loops0, Sfx.loop_count()])

	# До конца телеграфа фантомов нет, после — появляются у вентиляций.
	Threat.tick(Balance.VENT_TELEGRAPH * 0.5)
	await await_frame()
	ok("до конца телеграфа фантомов нет", _alive() == before, "живых %d" % _alive())
	Threat.tick(Balance.VENT_TELEGRAPH * 0.5 + 0.05)
	await await_frame()
	var spawned: Array = []
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and p.alive:
			spawned.append(p)
	ok("после телеграфа фантомы вышли", spawned.size() - before == REQUESTS,
			"вышло %d" % (spawned.size() - before))
	var at_vents: bool = true
	for p in spawned:
		var near: bool = false
		for v in expected:
			if p.global_position.distance_to(World.cell_to_world(v)) < 24.0:
				near = true
		if not near:
			at_vents = false
	ok("фантомы стоят у вентиляций", at_vents)
	ok("гул телеграфа стих", Sfx.loop_count() == loops0, "эмиттеров %d" % Sfx.loop_count())
	Threat.vent_warning.disconnect(_on_warning)
	await _closed_vent()
	finish()


## Закрытый карман с вентиляцией ближе той, от которой к герою есть путь.
## Эхо из кармана не дойдёт: телеграф — только из открытой вентиляции,
## и эхо выходит там же, где был пар.
func _closed_vent() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		p.get_parent().remove_child(p)
		p.queue_free()
	await await_frame()
	Threat.reset()
	var hero: Vector2i = World.world_to_cell(player.global_position)
	var flee: float = float(Balance.PHANTOMS["echo"]["light_flee"])
	var open: Vector2i = Vector2i(-1, -1)
	for v in _expected():
		if World.light_at(v) <= flee and Threat._echo_stands(v, hero):
			open = v
			break
	ok("есть вентиляция с путём к герою", open.x >= 0, str(open))
	if open.x < 0:
		return
	var x: int = clampi(hero.x + POCKET_DX, 2, World.W - 3)
	var pocket: Vector2i = Vector2i(x, int(World.surface[x]) + POCKET_DEPTH)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			World.set_tile(pocket.x + dx, pocket.y + dy, IDs.T.STONE)
	World.set_tile(pocket.x, pocket.y, IDs.T.AIR)
	var d: float = World.cell_to_world(pocket).distance_to(player.global_position)
	ok("карман: тёмный, в кольце спавна, пути к герою нет",
			World.light_at(pocket) <= flee and d >= Balance.VENT_SPAWN_MIN_PX
			and d <= Balance.VENT_SPAWN_MAX_PX and not Threat._echo_stands(pocket, hero),
			"%s, %.0f px, свет %.2f" % [str(pocket), d, World.light_at(pocket)])
	var saved: Array[Vector2i] = World.vents.duplicate()
	World.vents.clear()
	World.vents.append(pocket)
	World.vents.append(open)
	_warned.clear()
	Threat.vent_warning.connect(_on_warning)
	for i in REQUESTS:
		Threat.request_spawn("echo")
	Threat.vent_warning.disconnect(_on_warning)
	var from_pocket: int = _warned.count(pocket)
	ok("из закрытого кармана — ни одного телеграфа", from_pocket == 0 and _warned.size() == REQUESTS,
			"из кармана %d, всего %d" % [from_pocket, _warned.size()])
	Threat.tick(Balance.VENT_TELEGRAPH + 0.05)
	await await_frame()
	var out: int = 0
	var off_steam: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not p.alive:
			continue
		out += 1
		if p.spawn_point.distance_to(World.cell_to_world(open)) >= 24.0:
			off_steam += 1
	ok("эхо вышли там же, где был пар", out == REQUESTS and off_steam == 0,
			"вышло %d, вдали от пара %d" % [out, off_steam])
	# Герой над верхним краем мира (взлетел на элитрах): пути до него A* не считает. Эхо
	# телеграфирует из тёмной вентиляции, как раньше, а не выходит без пара в пещере за полмира.
	var pos0: Vector2 = player.global_position
	player.global_position = Vector2(pos0.x, -4.0 * World.TILE)
	_warned.clear()
	Threat.vent_warning.connect(_on_warning)
	for i in 3:
		Threat.request_spawn("echo")
	Threat.vent_warning.disconnect(_on_warning)
	player.global_position = pos0
	ok("герой над краем мира: эхо всё равно телеграфирует из вентиляции", _warned.size() == 3,
			"телеграфов %d из 3" % _warned.size())
	Threat.reset()
	World.vents.clear()
	World.vents.append_array(saved)


func _on_warning(cell: Vector2i) -> void:
	_warned.append(cell)


## Три ближайшие незапечатанные вентиляции в допустимом кольце — считаем
## сами, независимо от директора.
func _expected() -> Array:
	var cand: Array = []
	for v in World.vents:
		if World.get_tile_v(v) == IDs.T.VENT_GRATE:
			continue
		var d: float = World.cell_to_world(v).distance_to(player.global_position)
		if d < Balance.VENT_SPAWN_MIN_PX or d > Balance.VENT_SPAWN_MAX_PX:
			continue
		cand.append([d, v])
	cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	for i in mini(Balance.VENT_SPAWN_COUNT, cand.size()):
		out.append(cand[i][1])
	return out


func _alive() -> int:
	var n: int = 0
	for p in get_tree().get_nodes_in_group("phantom"):
		if is_instance_valid(p) and p.alive:
			n += 1
	return n
