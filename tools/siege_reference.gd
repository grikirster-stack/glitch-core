extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: последняя ночь у котолёта. На базе из tools/phantom_reference.gd стоит загруженный
## котолёт, поодаль — Радужное ядро, вокруг — стены разной крепости. Заправка начинается то днём, то
## ночью, с пустого бака и с почти полного. Пока волны теней и ниндзя идут к котолёту, инструмент гасит
## и зажигает дуги, точит щит, подливает топлива, строит и ломает стены, передвигает котолёт и торопит
## рассвет, а котик отбивается.
## В engine/target/siege.bin — то же, что в phantom.bin, и после каждого кадра ещё бак, щит, крепость и
## слова игры. То же самое повторяет engine/examples/verify_siege.rs.
##
##     python3 -B tools/ci_tool.py res://tools/siege_reference.gd --quit-after 2

const SIEGE_OUTPUT := "res://engine/target/siege.bin"
## Начало того, что говорит сам котолёт. Остальное скажут другие системы.
const SAID: Array[String] = ["Последняя ночь!", "Заправка ", "Последняя волна!", "Тени снова бегут", "Бак полон!"]
const TANKS: Array[float] = [0.0, 0.3, 0.68, 0.0, 0.9, 0.33, 0.0, 0.71]
const ARCS: Array[int] = [0x3F, 0x3F, 0x3F, 0x3F, 0x1F, 0x07, 0x01, 0]
const WALLS: Array[int] = [IDs.T.STONE, IDs.T.LOG, IDs.T.ROOM_PANEL, IDs.T.GLASS, IDs.T.STEEL_WALL, IDs.T.LIGHT_CRYSTAL,
	IDs.T.ICE, IDs.T.DOOR]

var _voyage: Node
var _notes: Array[String] = []


func _run() -> void:
	_prepare()
	_voyage = _game.voyage
	_game.add_child(_voyage)   # сама игра повесит его на себя только в конце кадра
	_spend_nights(SIEGE_OUTPUT, "Последняя ночь", 8000)
	_game.remove_child(_voyage)


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for head in SAID:
		if text.begins_with(head):
			_notes.append(text)
			return


# ------------------------------------------------------------------ ДВОР КОТОЛЁТА

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	super(seed_value, biome, number)
	var left: int = _world.beacon_cell.x + 6
	var floor_y: int = _world.surface[left + 16]
	var pad := Vector2i(left + _rng.randi_range(8, 26), floor_y - 1)
	for i in number * 5:
		_raise_wall(pad)
	# Ядро в двух дворах из восьми стоит слишком далеко: его подвинут, когда подвинут котолёт.
	for attempt in 40:
		if not _game.core_placed():
			var far := _rng.randi_range(17, 24) if number % 4 == 2 else _rng.randi_range(2, 15)
			_build("RainbowCore", pad + Vector2i(far * [-1, 1][attempt % 2], -_rng.randi_range(0, 6)))
	_game.core_arcs = ARCS[number]
	_game.objective_stage = 6   # цели свободной игры в ядро не перенесены, и говорить о них незачем
	_game.relay_active = false
	if number % 2 == 0:
		_game.time_of_day = _rng.randf_range(0.2, 0.6)
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	_voyage.visited = PackedStringArray(biomes.slice(0, _rng.randi_range(1, 8)) if number % 3 > 0 else [biome])
	if not _voyage.visited.has(biome):
		_voyage.visited.append(biome)
	_voyage.rocket_cell = pad
	_voyage.rocket_build = 0.8 if number == 3 else 1.0
	_voyage.rocket_hp = _rng.randf_range(20.0, 100.0)
	_voyage.fuel = TANKS[number]
	_voyage.flights = number
	_voyage.loaded_for = _voyage.target_biome()
	return _save.encode(_save.gather())


## Столбец крепости или одинокий блок у котолёта. Ответ — что поставлено, как у `_order`.
func _raise_wall(pad: Vector2i) -> Array:
	var x := pad.x + _rng.randi_range(-14, 14)
	var id: int = WALLS[_rng.randi_range(0, WALLS.size() - 1)]
	var tall: int = [1, 1, 2, 5, 7][_rng.randi_range(0, 4)]
	var foot := pad.y - _rng.randi_range(0, 9)
	return _fill(Rect2i(x, foot - tall + 1, _rng.randi_range(1, 3), tall), id)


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


# ------------------------------------------------------------------ НОЧЬ

func _order() -> Array:
	var pad: Vector2i = _voyage.rocket_cell
	match _rng.randi_range(0, 23):
		0, 1:
			_game.core_arcs = [0x3F, 0x3F, 0x3F, 0x1F, 0x07, 0][_rng.randi_range(0, 5)]
			return ["arcs", _game.core_arcs]
		2:
			_voyage.fuel = minf(0.999, _voyage.fuel + _rng.randf_range(0.0, 0.3))
			return ["fuel", _voyage.fuel]
		3:
			_voyage.rocket_hp = [0.5, 39.0, _rng.randf_range(0.0, 100.0)][_rng.randi_range(0, 2)]
			return ["shield", _voyage.rocket_hp]
		4, 5:
			return _raise_wall(pad)
		6, 7:
			return _fill(Rect2i(pad + Vector2i(_rng.randi_range(-13, 12), _rng.randi_range(-12, -1)), Vector2i(3, 5)), IDs.T.AIR)
		8, 9:
			_hero.global_position = _world.cell_to_world(pad) + Vector2(_rng.randf_range(-60.0, 60.0), -4.0)
			_hero.vel = Vector2.ZERO
			_hero._fall_from = INF
			return ["move", _hero.global_position]
		10:
			_voyage.rocket_cell = pad + Vector2i(_rng.randi_range(-6, 6), 0)
			_voyage._sync_rocket_node()
			return ["rocket", _voyage.rocket_cell]
		11:
			if _rng.randi_range(0, 3) == 0:
				_game.time_of_day = Balance.NIGHT_END - 0.0005 if _game.is_night() else 0.5
				return ["clock", _game.time_of_day]
		12, 13:
			return super()
	return []


## Бак, щит, крепость, что котолёт сказал и что о нём говорит карточка «Сейчас».
func _extra() -> Array:
	var out: Array = [_voyage.rocket_cell, _voyage.fuel, _voyage.fueling, _voyage.fuel_paused, _voyage.rocket_hp,
			_voyage.core_near, _voyage.arcs_have, _voyage.arcs_need, _voyage.raiders_near, _voyage.fort, _voyage.fort_level,
			_game.time_of_day, "\n".join(_notes)]
	_notes.clear()
	if not _voyage.fueling or not _voyage.is_loaded():
		return out
	# Погасли дуги, и гнать некого — карточка о том, как их зажечь, а она в ядро не перенесена.
	var foe: Node2D = _voyage._raider_to_chase()
	if foe == null and _voyage.fuel_paused and (not _voyage.core_near or _voyage.arcs_have < _voyage.arcs_need):
		return out
	var card: Dictionary = _voyage.card()
	return out + [card["text"], card["detail"], card["have"], card["need"], card["at"]]
