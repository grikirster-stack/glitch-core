extends "res://tools/rooms_reference.gd"
## Эталон ADR-037: котёнок на крыше (scripts/entities/kitten.gd, ADR-027). В каждом крае чей-то малыш сидит на крыше, а
## котик то дойдёт до него, то нет: берёт на спину, спрыгивает и слезает по уступам, заходит с ним в домик, относит
## хозяину. Кое-где на крышах и у стен стоят блоки, и наверх там не залезть. Бывает, приходит ночь — малыш слезает сам, —
## а за ней новый день и новый малыш.
## В engine/target/kitten.bin — то же, что в rooms.bin, только после каждого кадра — сам котёнок, счёт, жители и что о нём
## сказано. То же самое повторяет engine/examples/verify_kitten.rs.
##
##     python3 -B tools/ci_tool.py res://tools/kitten_reference.gd --quit-after 2

const KITTEN_OUTPUT := "res://engine/target/kitten.bin"
## Что игра говорит о малыше.
const KITTEN_WORDS: Array[String] = ["Мяу-мяу! ", " прыгнул к тебе на спину! ", " дома! Котят спасено: "]
const BLOCKS: Array[int] = [IDs.T.STONE, IDs.T.LOG, IDs.T.GLASS, IDs.T.LEAVES, IDs.T.STEEL_WALL]
## Рассвет вот-вот, день, сумерки и ночь.
const TIMES: Array[float] = [0.0395, 0.0395, 0.0395, 0.3, 0.5, 0.65, 0.9]

## Куда котик идёт, держит ли «вверх» и сколько кадров ещё висит в прыжке.
var _way := 0
var _lifts := false
var _leap := 0


func _run() -> void:
	_visit_homes(KITTEN_OUTPUT, "Котёнок на крыше", 12000)


func _kitten() -> Node2D:
	return _game._kitten if is_instance_valid(_game._kitten) else null


## Хроника запомнит, кто снял малыша, поэтому имя у котика есть всегда.
func _dress(number: int) -> Dictionary:
	var dressed := super(number)
	if _hero.nick == "":
		_hero.nick = "Кира"
		dressed["nick"] = _hero.nick
	return dressed


# ------------------------------------------------------------------ МИР

## Утро смены, в которую на крышу кто-то залез бы.
func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	super(seed_value, biome, number)
	_length = 60
	for house: Node2D in _world.village_houses:
		for i in _rng.randi_range(0, 5):
			_block(house)
	_game.kitten_key = ""
	_game.kittens_saved = _rng.randi_range(0, 2)
	_game.day_number = _rng.randi_range(2, 40)
	while _game.kitten_order(_world.world_seed, _game.day_number).is_empty():
		_game.day_number += 1
	_game.time_of_day = _rng.randf_range(0.05, 0.4)
	_curious = 0
	return _save.encode(_save.gather())


## Блок над уступом дома или у его стены.
func _block(house: Node2D) -> void:
	var span: Vector2 = house.ledge_span()
	var c: Vector2i = _world.world_to_cell(Vector2(_rng.randf_range(span.x - 20.0, span.y + 20.0),
			house.floor_left.y - _rng.randf_range(20.0, 190.0)))
	if _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c):
		_world.set_tile(c.x, c.y, BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)])


# ------------------------------------------------------------------ КОТИК

## Котика относит к малышу, к хозяину, к двери, на крышу или обратно в лагерь, а часы переводят. Когда малыша нет,
## скорее наступит новый день.
func _order() -> Array:
	if _rng.randi_range(0, 7) > 0:
		return []
	var kitten := _kitten()
	if _rng.randi_range(0, 3 if kitten == null else 20) == 0:
		_game.time_of_day = TIMES[_rng.randi_range(0, 2 if kitten == null else TIMES.size() - 1)]
		return ["clock", _game.time_of_day]
	if _hero.house != null:
		return []
	var houses: Array = _world.village_houses
	var house: Node2D = houses[_rng.randi_range(0, houses.size() - 1)]
	if kitten == null:
		return _put(_porch(house) if _rng.randi_range(0, 1) == 0 else _roof(house))
	var host: Node2D = _world.village_npcs[kitten.owner_i]
	if _rng.randi_range(0, 2) > 0:
		house = _world.house_of(kitten.owner_i)
	match _rng.randi_range(0, 9):
		0, 1, 2, 3:
			return _put(kitten.global_position + Vector2(_rng.randf_range(-22.0, 22.0), _rng.randf_range(-34.0, 4.0)))
		4, 5, 6:
			return _put(host.home + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-40.0, 0.0)))
		7:
			return _put(_porch(house) + Vector2(_rng.randf_range(-13.0, 13.0), 0.0))
		8:
			return _put(_roof(house))
	return _put(_world.spawn_point)


func _put(at: Vector2) -> Array:
	if _world.rect_solid_hero(Rect2(at - _hero.body * 0.5, _hero.body)):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_hero._fall_from = -INF
	return ["move", at]


## С высокой крыши падают насмерть, а могилки сверяет rest_reference: этот котик очень крепкий.
func _spare() -> void:
	_hero.hp = 900.0


## На улице он бегает, прыгает и лазает по уступам, а у двери иногда нажмёт E. В домике трогает вещь-другую и выходит.
func _prowl() -> void:
	var at_door: bool = _hero.house == null and _world.house_door_near(_hero.global_position, _houses.DOOR_REACH) != null
	if _hero.house == null:
		_perch = 0
		_curious = 1 if at_door and _rng.randi_range(0, 60) == 0 else 0
	super()
	if _hero.house != null or _tap > 0:
		return
	if _rng.randi_range(0, 45) == 0:
		_way = _rng.randi_range(-1, 1)
		_lifts = _rng.randi_range(0, 2) > 0
	if _rng.randi_range(0, 30) == 0:
		_leap = _rng.randi_range(4, 24)
	_leap -= 1
	_held[KEY_A] = _way < 0
	_held[KEY_D] = _way > 0
	_held[KEY_W] = _lifts
	_held[KEY_S] = not _lifts and _rng.randi_range(0, 40) == 0
	_held[KEY_SPACE] = _leap > 0


# ------------------------------------------------------------------ ОТВЕТ

## Котёнок в числах, как `Kitten::numbers` ядра, счёт спасённых, жители и слова.
func _extra() -> Array:
	var k := _kitten()
	var numbers := PackedFloat64Array()
	var card := ""
	if k != null:
		var rides: bool = k.state == 1
		numbers = PackedFloat64Array([k.owner_i, k.state, k.global_position.x, k.global_position.y, k.vel.x, k.vel.y, k.facing,
				int(k.on_ground and not rides), int(k.on_ledge), k.breath, k._home_t])
		card = "" if k.state == 3 else k.card_line()
	var about := _notes.filter(func(words: String) -> bool:
		return KITTEN_WORDS.any(func(part: String) -> bool: return words.contains(part)))
	_notes.clear()
	_fireworks.rockets.clear()
	return [numbers, card, _game.kittens_saved, _world.village_houses.find(_hero.house), _folk_lines(),
			"\n".join(about)]
