extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: ночь с котиками-ниндзя. В каждом крае инструмент перекапывает землю под котиком —
## бугры, ямы, пруды, стены двора, резина — и всю ночь зовёт отряд за отрядом. Котик то отбивает
## звёздочки, то бегает за ниндзя с когтями, то бросает звёздочки сам, то просто стоит. Рядом бродят
## тени: с ниндзя они не дружат. Посреди ночи наступает рассвет, отряд уходит в дым.
## В engine/target/ninja.bin — то же, что в phantom.bin, и сверяет их одна проверка.
##
##     python3 -B tools/ci_tool.py res://tools/ninja_reference.gd --quit-after 2

const NINJA_OUTPUT := "res://engine/target/ninja.bin"
const GROUND: Array[int] = [IDs.T.STONE, IDs.T.DIRT, IDs.T.SAND, IDs.T.RUBBER, IDs.T.GLASS]
## Поле вокруг котика, клеток.
const FIELD := 44

## Чем котик занят.
enum Style { STANDS, PARRIES, HUNTS, THROWS, DIGS }

var _style := Style.STANDS


func _run() -> void:
	_prepare()
	_spend_nights(NINJA_OUTPUT, "Ночь с ниндзя", 6000)


func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_game.day_number = [2, 5, 3, 7, 4, 6, 2, 8][number]
	_game.time_of_day = _rng.randf_range(0.655, 0.8)
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	var middle: int = _world.beacon_cell.x + 60
	if biome == "city":
		middle = int(_house().floor_left.x) / 16 + 4
	else:
		_dig_field(middle)
	_hero.global_position = _world.cell_to_world(Vector2i(middle, _top(middle) - 1))
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.slots[0] = ItemStack.new(IDs.I.CLAW_PICK_IRON, 1)
	_hero.inv.slots[1] = ItemStack.new(IDs.I.NINJA_STAR, 30) if number % 3 > 0 else ItemStack.new()
	_hero.inv.selected = 0
	return _save.encode(_save.gather())


## Дом Города котиков, на который можно забраться.
func _house() -> Node2D:
	var tall: Array = _world.village_houses.filter(func(h: Node2D) -> bool: return h.ledges().size() > 4)
	return tall[_rng.randi_range(0, tall.size() - 1)]


## Земля поля: верх каждого столбца сдвинут, кое-где стена или пруд.
func _dig_field(middle: int) -> void:
	var lift := 0
	for x in range(middle - FIELD, middle + FIELD):
		if _rng.randi_range(0, 4) == 0:
			lift = clampi(lift + _rng.randi_range(-1, 1), -3, 3)
		var ground: int = _world.surface[x]
		for up in range(1, lift + 1):
			_world.set_tile(x, ground - up, GROUND[_rng.randi_range(0, GROUND.size() - 1)])
		for down in range(0, -lift):
			_world.set_tile(x, ground + down, IDs.T.WATER if lift < -2 else IDs.T.AIR)


## Верхняя твёрдая клетка столбца.
func _top(x: int) -> int:
	for y in range(2, _world.H - 1):
		if _world.is_solid_cell(Vector2i(x, y)):
			return y
	return _world.H - 2


## Чаще всего приходит отряд. Ещё рядом меняется земля, котик оказывается на крыше или в пещере,
## выходит тень, а иногда и сама ночь кончается.
func _order() -> Array:
	var c: Vector2i = _world.world_to_cell(_hero.global_position)
	match _rng.randi_range(0, 34):
		0, 1, 2, 3:
			if get_nodes_in_group("ninja").size() < 3:
				var luck := _rng.randi()
				_game.spawn_ninja_squad(luck)
				return ["squad", luck]
		4, 5, 6:
			return super()
		7, 8, 9:
			# Стена, навес, яма или пруд.
			var at := c + Vector2i(_rng.randi_range(-14, 14), _rng.randi_range(-4, 3))
			var size: Vector2i = [Vector2i(1, 5), Vector2i(6, 1), Vector2i(3, 3), Vector2i(2, 4)][_rng.randi_range(0, 3)]
			var id: int = ([IDs.T.AIR, IDs.T.WATER, IDs.T.RUBBER, IDs.T.RUBBER] + GROUND)[_rng.randi_range(0, 8)]
			return _fill(Rect2i(at, size), id)
		10, 11:
			_hero.global_position = _refuge()
			_hero.vel = Vector2.ZERO
			_hero._fall_from = INF
			return ["move", _hero.global_position]
		12, 13:
			if get_nodes_in_group("phantom").size() < 5:
				return _beckon(Vector2i(12, 6))
		14:
			if _rng.randi_range(0, 2) == 0:
				_game.time_of_day = Balance.NIGHT_END - 0.0005 if _game.is_night() else 0.66
				return ["clock", _game.time_of_day]
	return []


## Залить область. Постройки, породу и клетки вплотную к котику инструмент не трогает.
func _fill(area: Rect2i, id: int) -> Array:
	var cells := PackedInt32Array()
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			var c := Vector2i(x, y)
			if _world.in_bounds(x, y) and not _world.machines.has(c) and _world.get_tile_v(c) != IDs.T.BEDROCK \
					and not _world.cell_rect(c).grow(12.0).has_point(_hero.global_position):
				_world.set_tile(x, y, id)
				cells.append_array([x, y])
	return ["fill", id, cells]


## Где ещё побывать котику: на земле, на уступе дома, в пещере, в воздухе.
func _refuge() -> Vector2:
	match _rng.randi_range(0, 5):
		0:
			return _world.cell_to_world(_cave())
		1, 2:
			if not _world.village_houses.is_empty():
				var lines: Array = _house().ledges() if _world.biome == "city" else _world.village_houses[0].ledges()
				var line: PackedVector2Array = lines[_rng.randi_range(0, lines.size() - 1)]
				return line[0].lerp(line[line.size() - 1], _rng.randf()) - Vector2(0.0, 24.0)
	var x := clampi(_world.world_to_cell(_hero.global_position).x + _rng.randi_range(-30, 30), 4, _world.W - 5)
	return _world.cell_to_world(Vector2i(x, _top(x) - _rng.randi_range(1, 6)))


## Здесь котик не гибнет, даже когда его сбили с крыши.
func _spare() -> void:
	if _hero.hp < 90.0:
		_hero.hp = _hero.max_hp()


func _nearest(group: String) -> Node2D:
	var best: Node2D = null
	for node: Node2D in get_nodes_in_group(group):
		if best == null or node.global_position.distance_to(_hero.global_position) \
				< best.global_position.distance_to(_hero.global_position):
			best = node
	return best


func _prowl() -> void:
	super()
	if _rng.randi_range(0, 150) == 0:
		_style = [Style.STANDS, Style.PARRIES, Style.PARRIES, Style.HUNTS, Style.THROWS, Style.DIGS][_rng.randi_range(0, 5)]
	_buttons[MOUSE_BUTTON_RIGHT] = false
	_hero.inv.selected = 1 if _style == Style.THROWS else 0
	var ninja := _nearest("ninja")
	match _style:
		Style.STANDS:
			_buttons[MOUSE_BUTTON_LEFT] = false
		Style.PARRIES:
			var star := _nearest("shuriken")
			if star != null:
				_aim = star.global_position + Vector2(_rng.randf_range(-12.0, 12.0), _rng.randf_range(-12.0, 12.0))
				_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 2) > 0
		Style.HUNTS:
			if ninja != null:
				_held[KEY_A] = ninja.global_position.x < _hero.global_position.x
				_held[KEY_D] = not _held[KEY_A]
				_aim = ninja.global_position + Vector2(_rng.randf_range(-16.0, 16.0), _rng.randf_range(-22.0, 22.0))
				_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 3) > 0
		Style.THROWS:
			_buttons[MOUSE_BUTTON_LEFT] = false
			var foe := _nearest("phantom") if ninja == null or _rng.randi_range(0, 4) == 0 else ninja
			if foe != null:
				_aim = foe.global_position + Vector2(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-20.0, 20.0))
			_buttons[MOUSE_BUTTON_RIGHT] = not _hero.inv.slots[1].is_empty() and _rng.randi_range(0, 5) == 0
	_hero.test_input["mouse"] = _aim
