extends ScenarioBase
## Большой Мур ломает преграду (отзыв: «Мура можно перегородить, и он застрянет»).
##  * гуляющий спокойный Мур в чужую стену не ломится — разворачивается, стена цела;
##  * запертый с обеих сторон — «БАМ!», выходит;
##  * сердитый Мур упёрся в стену выше прыжка — замах и «БАМ!»: стена во весь рост
##    рассыпается, блоки выпадают предметами, он идёт дальше за обидчиком; обидчику —
##    «ломает стену — от него не спрячешься»;
##  * стальная стена — с двух ударов (трещина после первого);
##  * терминал, коренную породу и домики Мурграда не ломает.

var _ax: int = 0
var _fy: int = 0
var _g: GiantCat = null


func run() -> void:
	Game.mobs_in_scenario = true
	Game.fish_in_scenario = false
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	await wait(0.3)
	for old in get_tree().get_nodes_in_group("giant_cat"):
		old.free()
	Game._giant = null
	Game._giant_seed = -1
	Game._tick_giant()
	_g = Game.giant() as GiantCat
	ok("Большой Мур есть", _g != null)
	if _g == null:
		_cleanup()
		return
	_arena()
	await wait(0.6)
	ok("Мур стоит в загоне на земле", _g.on_ground, str(_g.global_position))
	await _calm_turns()
	await _caged()
	await _angry()
	_steel()
	_unbreakable()
	_cleanup()


## Загон: ровный каменный пол, воздух над ним, Мур — в середине, дом — там же.
func _arena() -> void:
	_ax = clampi(World.world_to_cell(_g.global_position).x + 40, 30, World.W - 30)
	_fy = World.surface[_ax]
	for x in range(_ax - 18, _ax + 19):
		for y in range(_fy - 8, _fy):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _fy, IDs.T.STONE)
		World.set_tile(x, _fy + 1, IDs.T.STONE)
	_g.global_position = Vector2(float(_ax * World.TILE) + 8.0, float(_fy * World.TILE) - _g.size.y * 0.5 - 0.5)
	_g.vel = Vector2.ZERO
	_g.home = _g.global_position
	_g.state = GiantCat.St.WANDER
	_g._idle_t = 0.0
	player.global_position = World.cell_to_world(Vector2i(_ax + 12, _fy - 1))
	player.vel = Vector2.ZERO


## Стена в столбце x высотой h клеток над полом.
func _wall(x: int, h: int, tid: int = IDs.T.STONE) -> void:
	for y in range(_fy - h, _fy):
		World.set_tile(x, y, tid)


func _wall_left(x: int, h: int) -> int:
	var n: int = 0
	for y in range(_fy - h, _fy):
		if World.is_solid_cell(Vector2i(x, y)):
			n += 1
	return n


func _calm_turns() -> void:
	var wx: int = _ax + 4
	_wall(wx, 4)
	_g._blocked_l = -1.0e9
	_g._blocked_r = -1.0e9
	_g._target_x = float((wx + 6) * World.TILE)
	_g._idle_t = 0.0
	var wall_px: float = float(wx * World.TILE)
	await wait_until(func() -> bool: return _g._target_x < wall_px, 7.0)
	ok("гуляющий Мур в чужую стену не ломится — разворачивается, стена цела",
			_wall_left(wx, 4) == 4 and _g._target_x < float(wx * World.TILE), "цель %.0f, стена x %d" % [_g._target_x, wx * World.TILE])


func _caged() -> void:
	var lx: int = _ax - 4
	var rx: int = _ax + 4
	_wall(lx, 4)
	_wall(rx, 4)
	_g.state = GiantCat.St.WANDER
	_g._blocked_l = Game.game_time   # только что упирался слева
	_g._target_x = float((rx + 6) * World.TILE)
	_g._idle_t = 0.0
	var out: bool = await wait_until(func() -> bool: return _wall_left(rx, 4) < 4, 5.0)
	ok("запертый с обеих сторон — «БАМ!» и выходит", out, "клеток стены %d" % _wall_left(rx, 4))
	_wall(rx, 4, IDs.T.AIR)
	_wall(lx, 4, IDs.T.AIR)


func _angry() -> void:
	_g.global_position = Vector2(float(_ax * World.TILE) + 8.0, float(_fy * World.TILE) - _g.size.y * 0.5 - 0.5)
	_g.vel = Vector2.ZERO
	await wait(0.3)
	var wx: int = _ax + 5
	_wall(wx, 5)
	_wall(wx + 1, 5, IDs.T.PANEL)
	player.global_position = World.cell_to_world(Vector2i(_ax + 13, _fy - 1))
	player.vel = Vector2.ZERO
	var items0: int = _items_near(World.cell_to_world(Vector2i(wx, _fy - 2)))
	_g.provoke(player)
	ok("сердитый Мур идёт за обидчиком", _g.angry())
	var broke: bool = await wait_until(func() -> bool: return _wall_left(wx, 3) == 0, 6.0)
	ok("упёрся в стену выше прыжка — «БАМ!»: камень рассыпался во весь рост", broke,
			"осталось %d клеток" % _wall_left(wx, 3))
	ok("блоки выпали предметами", _items_near(World.cell_to_world(Vector2i(wx, _fy - 2))) > items0)
	ok("обидчику — «ломает стену»", _note_has("ломает стену"))
	var through: bool = await wait_until(func() -> bool:
		return _g.global_position.x > float((wx + 2) * World.TILE), 8.0)
	ok("и прошёл сквозь — следом и стена из обшивки", through and _wall_left(wx + 1, 3) == 0,
			"Мур x %.0f, обшивки %d" % [_g.global_position.x, _wall_left(wx + 1, 3)])
	_g._calm(false)
	_g.state = GiantCat.St.WANDER


func _steel() -> void:
	_g.global_position = Vector2(float(_ax * World.TILE) + 8.0, float(_fy * World.TILE) - _g.size.y * 0.5 - 0.5)
	_g.facing = 1
	var cx: int = int(floor((_g.global_position.x + _g.size.x * 0.5 + 4.0) / float(World.TILE)))
	_wall(cx, 4, IDs.T.STEEL_WALL)
	_g._smash()
	var after1: int = _wall_left(cx, 3)
	_g._smash()
	var after2: int = _wall_left(cx, 3)
	ok("стальная стена — с двух ударов (после первого — трещина)", after1 == 3 and after2 == 0,
			"%d → %d" % [after1, after2])
	_wall(cx, 4, IDs.T.AIR)


func _unbreakable() -> void:
	var c: Vector2i = Vector2i(_ax + 2, _fy - 1)
	World.set_tile(c.x, c.y, IDs.T.TERMINAL)
	var term: bool = not GiantCat.smashable(c)
	World.set_tile(c.x, c.y, IDs.T.BEDROCK)
	var bed: bool = not GiantCat.smashable(c)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var house: bool = true
	if not World.protected_rects.is_empty():
		var r: Rect2i = World.protected_rects[0]
		house = not GiantCat.smashable(r.position)
	ok("терминал, коренную породу и домики Мурграда не ломает", term and bed and house)


func _cleanup() -> void:
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game._giant = null
	Game._giant_seed = -1
	Game.mobs_in_scenario = false
	player.invuln = 0.0
	finish()


func _items_near(p: Vector2) -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and (c as Node2D).global_position.distance_to(p) < 90.0:
			n += 1
	return n


func _note_has(s: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(s):
			return true
	return false
