extends "res://tools/load_reference.gd"
## Эталон ADR-037: атомные взрывы на настоящей земле. В каждом крае инструмент обживает миры, как для
## load, а у будущих воронок ставит сундуки, заряды, деревья, коровок и могилки, пишет файл и открывает
## его. Потом взрывает на лугу, в пещере, в озере, у лавы и в старой воронке, и после каждого взрыва мир
## живёт ещё полсекунды.
## В engine/target/crater.bin — файлы, где рвануло и что вышло. То же самое повторяет
## engine/examples/verify_crater.rs.
##
##     python3 -B tools/ci_tool.py res://tools/crater_reference.gd --quit-after 2

const CRATER_OUTPUT := "res://engine/target/crater.bin"
const WORLDS := 16
const RADII: Array[int] = [Balance.BOMB_WIDE_RADIUS, Balance.BOMB_WIDE_RADIUS, Balance.BOMB_WIDE_RADIUS,
		Balance.BOMB_NET_RADIUS, Balance.BOMB_RADIUS]
## Числа взрыва по порядку полей `Tally` ядра.
const TALLY: Array[String] = ["plants", "cooled", "bowl", "rim", "bowl_void", "cows_moved", "compacted", "broken", "pressed",
		"melted", "trophy", "glass", "crystals", "obsidian", "mixed", "tidied", "pond", "pond_lost", "sky_columns"]
const NEAR: Array[String] = ["Chest", "Chest", "Barrel", "Rod", "Lever", "Dynamite", "AtomBomb"]
const GREEN: Array[String] = ["sakura", "apple", "bush", "rubber", "wheat", "cow", "cow", "nest"]
const AFTER := 30

var _graves: GDScript


func _run() -> void:
	_prepare()
	_graves = load("res://scripts/world/graves.gd")
	# Экрана здесь нет, а сцену взрыва для него снимает сам WorldFX.
	var fx: Node = load("res://scripts/ui/world_fx.gd").new()
	root.add_child(fx)
	root.get_node("UI").world_fx = fx
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var worlds: Array = []
	for i in WORLDS:
		seed(5000 + i)
		_live(SEEDS[(i + i / biomes.size() * 2) % SEEDS.size()], biomes[i % biomes.size()], -1)
		_world.graves.clear()
		var spots := [_meadow(), _cave(), _beside(IDs.T.WATER), _beside(IDs.T.LAVA)]
		if is_instance_valid(_world.volcano):
			spots[1] = _world.world_to_cell(_world.volcano.rim_at())   # на кромке кратера: взрыв будит вулкан
		for spot: Vector2i in spots:
			_settle(spot)
		var file: PackedByteArray = _save.encode(_save.gather())
		if not _open(file):
			return
		_world._lava_timer = 0.0
		_world.lava_ticks = 0
		for m in _world.machines.values():
			if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
				_world.remove_light_source(m._light)
		var world := {"file": file, "skills": Skills.pack(_hero.skills), "blasts": []}
		for spot: Vector2i in spots:
			world["blasts"].append(_bomb(spot))
		world["blasts"].append(_bomb(_bottom(spots[0] + Vector2i(_rng.randi_range(-12, 12), 0))))
		world["lived"] = var_to_bytes(_save.gather())
		worlds.append(world)
	print("Воронки — %d миров, взрывов %d" % [worlds.size(), _blast.count])
	_finish(CRATER_OUTPUT, {"worlds": worlds})


# ------------------------------------------------------------------ ГДЕ РВАНЁТ

func _is_free(c: Vector2i) -> bool:
	return _world.in_bounds(c.x, c.y) and _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c)


## Над рельефом, иногда у самого края мира.
func _meadow() -> Vector2i:
	while true:
		var x: int = _rng.randi_range(6, _world.W - 7)
		var c := Vector2i(x, _world.surface[x] - _rng.randi_range(1, 2))
		if _is_free(c):
			return c
	return Vector2i.ZERO


func _cave() -> Vector2i:
	while true:
		var x: int = _rng.randi_range(6, _world.W - 7)
		var c := Vector2i(x, _rng.randi_range(_world.surface[x] + 6, _world.H - 12))
		if _is_free(c):
			return c
	return Vector2i.ZERO


## В клетке с таким тайлом или рядом с ней. Нет такого в этом мире — в пещере.
func _beside(tile: int) -> Vector2i:
	var places: Array[int] = []
	for i in _world.tiles.size():
		if _world.tiles[i] == tile:
			places.append(i)
	for i in 200 if not places.is_empty() else 0:
		var at: int = places[_rng.randi_range(0, places.size() - 1)]
		var c := Vector2i(at % _world.W + _rng.randi_range(-2, 2), at / _world.W + _rng.randi_range(-3, 1))
		if _world.in_bounds(c.x, c.y) and not _world.is_solid_cell(c) and not _world.machines.has(c):
			return c
	return _cave()


## Дно столбца: там же лежит бомба, упавшая в воронку соседки.
func _bottom(c: Vector2i) -> Vector2i:
	c.x = clampi(c.x, 1, _world.W - 2)
	while c.y < _world.H - 2 and not _world.is_solid_cell(c + Vector2i.DOWN):
		c.y += 1
	return c


# ------------------------------------------------------------------ КТО ЖИВЁТ РЯДОМ

func _settle(spot: Vector2i) -> void:
	for i in 7:
		var c := _bottom(spot + Vector2i(_rng.randi_range(-34, 34), -_rng.randi_range(0, 12)))
		if _is_free(c):
			_build(NEAR[_rng.randi_range(0, NEAR.size() - 1)], c)
	for i in 8:
		var c := _bottom(spot + Vector2i(_rng.randi_range(-60, 60), -_rng.randi_range(0, 9)))
		if _is_free(c) and _world.get_tile(c.x, c.y + 1) in [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS, IDs.T.STONE]:
			_world.set_tile(c.x, c.y + 1, IDs.T.GRASS)
			_world.add_planted(GREEN[_rng.randi_range(0, GREEN.size() - 1)], c.x, c.y + 1, -2.0)
	_game._ensure_flora()
	for i in 2:
		var at: Vector2 = _world.cell_to_world(spot + Vector2i(_rng.randi_range(-30, 30), 0))
		var rec: Dictionary = _graves.make(at, NICKS[i], _rng.randi_range(0, 3), i + 1, "fall")
		if not rec.is_empty():
			_world.add_grave(rec)
	for i in 3:
		var at: Vector2 = _world.cell_to_world(spot + Vector2i(_rng.randi_range(-20, 20), -_rng.randi_range(0, 4)))
		var e: Node2D = _items.drop(FUEL[i], i + 1, at)
		e.vel = Vector2.ZERO


# ------------------------------------------------------------------ ВЗРЫВ

func _bomb(spot: Vector2i) -> Dictionary:
	var radius := RADII[_rng.randi_range(0, RADII.size() - 1)]
	var near: Vector2i = spot + Vector2i(_rng.randi_range(-24, 24), -_rng.randi_range(0, 8))
	_hero.global_position = _world.cell_to_world(near) + Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0))
	_hero.vel = Vector2.ZERO
	_sweep()
	var out: Dictionary = _blast.detonate(spot, radius, true, 0)
	_unveil()
	var blast := {
		"cell": spot,
		"radius": radius,
		"hero": _hero.global_position,
		"tally": PackedInt32Array(TALLY.map(func(key: String) -> int: return int(out.get(key, 0)))),
		"toss": PackedFloat64Array([_hero.vel.x, _hero.vel.y]),
	}
	blast.merge(_scenery())
	blast.merge(_ground())
	var tosses := PackedFloat64Array()
	for frame in AFTER:
		var count := current_scene.get_child_count()
		_frame()
		for e: Node2D in _fallen(count):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	blast["tosses"] = tosses
	blast["after"] = _ground()
	return blast


## Что взрыв отдал экрану: старую кромку земли и воды, она же по столбцам, и летящие блоки.
func _scenery() -> Dictionary:
	var shown: Dictionary = root.get_node("UI").world_fx.blasts.back()
	var shores := PackedFloat64Array()
	for s: Dictionary in shown["ground"]:
		shores.append_array([s["pos"].x, s["pos"].y, s["arc"], float(s["wet"]), float(s["changed"]), s["seed"]])
	var profile := PackedFloat64Array()
	for s: Dictionary in shown["profile"]:
		profile.append_array([-1.0, -1.0] if s.is_empty() else [s["pos"].x, s["pos"].y])
	var rocks := PackedFloat64Array()
	for r: Dictionary in shown["rocks"]:
		rocks.append_array([r["from"].x, r["from"].y, r["to"].x, r["to"].y, r["arc"], r["seed"],
				_world._atlas_var.find(r["atlas"])])
	return {"shores": shores, "profile": profile, "rocks": rocks, "open": shown["sky"]}


## Подобранные вещи и коровки прошлых миров в игре исчезли бы к концу кадра, а кадров здесь нет.
func _sweep() -> void:
	for node in current_scene.get_children():
		if node.is_queued_for_deletion():
			current_scene.remove_child(node)
	for cow in get_nodes_in_group("bird_splash_cow"):
		if cow.is_queued_for_deletion():
			cow.remove_from_group("bird_splash_cow")


## Земля, вода и всё, что взрыв мог сдвинуть.
func _ground() -> Dictionary:
	var walls := PackedByteArray()
	for x in _world.W:
		walls.append(_world.wall_top(x))
	return {
		"tiles": _world.tiles.duplicate(),
		"fluid": _world.fluid.duplicate(),
		"lava": _world.lava.duplicate(),
		"explored": _world.explored.duplicate(),
		"walls": walls,
		"buildings": "\n".join(_world.machines.values().map(_building)),
		"plants": _all_plants(),
		"graves": _all_graves(),
		"loot": _things(),
		"waters": _all_waters(),
		"critters": _all_critters(),
		"volcano": _eruption(),
	}


## Разбудил ли взрыв вулкан: номер извержения, его время и фаза.
func _eruption() -> PackedFloat64Array:
	var volcano: Node = _world.volcano
	if not is_instance_valid(volcano):
		return PackedFloat64Array([0.0, 0.0, 0.0])
	return PackedFloat64Array([volcano.key, volcano.age, volcano.phase])
