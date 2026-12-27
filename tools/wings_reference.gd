extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: котик на элитрах. В каждом крае его то и дело уносит в небо, к крыше дома или в пещеру. Там он
## раскрывает крылья, пикирует и набирает высоту, пускает ракеты с земли, в полёте и под потолком, складывает
## крылья, падает в воду, врезается в склоны, а иногда его ловят тени. В одном крае элитр у него нет, и ракеты
## уходят в салют.
## В engine/target/wings.bin — то же, что в phantom.bin, и после каждого кадра ещё крылья, ракеты и слова игры.
## То же самое повторяет engine/examples/verify_wings.rs.
##
##     python3 -B tools/ci_tool.py res://tools/wings_reference.gd --quit-after 2

const WINGS_OUTPUT := "res://engine/target/wings.bin"
## Край без элитр.
const WINGLESS := 4
const HOURS: Array[float] = [0.2, 0.45, 0.62, 0.7, 0.9]
## Чем заняты лапы: в снегу котик и на санках прыгнет, и крылья раскроет.
const HELD: Array[int] = [IDs.I.FIREWORK, IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD, IDs.I.STONE, IDs.I.FIREWORK]

var _notes: Array[String] = []
var _fireworks: Node2D
## Сколько кадров котик ещё держит те же клавиши.
var _course := 0


func _run() -> void:
	# Табло помнит, когда поставили рекорд. Секундомер у каждого запуска свой, а часы мира — одни. Канатка
	# уже стоит, и на другой код она переходит только заново.
	var world := root.get_node("World")
	world.cableway.free()
	world.cableway = _rewrite("res://scripts/world/cableway.gd",
			[["Time.get_ticks_msec()", "int(Game.game_time * 1000.0)"]]).new()
	world.add_child(world.cableway)
	_prepare()
	_fireworks = load("res://scripts/ui/firework_fx.gd").new()
	root.get_node("UI").fireworks = _fireworks
	_spend_nights(WINGS_OUTPUT, "На элитрах", 13000)
	_fireworks.free()


func _hear(text: String, color: Color) -> void:
	super(text, color)
	if text.begins_with("Фейерверков нет"):
		_notes.append(text)


# ------------------------------------------------------------------ МИР

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_length = 60
	_game.day_number = 2 + number
	_game.time_of_day = HOURS[_rng.randi_range(0, HOURS.size() - 1)]
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	_course = 0
	_hero.gliding = false
	_hero.vel = Vector2.ZERO
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	for i in HELD.size():
		_hero.inv.slots[i] = ItemStack.new(HELD[i], 1 if HELD[i] in [IDs.I.SLED, IDs.I.SKIS, IDs.I.SNOWBOARD] else 7)
	_hero.inv.slots[_hero.inv.hotbar_size + 1] = ItemStack.new(IDs.I.FIREWORK, 9)   # к концу ракеты кончаются
	if number != WINGLESS:
		_hero.inv.slots[_hero.inv.hotbar_size + 4] = ItemStack.new(IDs.I.ELYTRA, 1)
	_hero.inv.selected = 0
	_hero.global_position = _whisked()
	return _save.encode(_save.gather())


func _dress(number: int) -> Dictionary:
	_hero.quiet_finds = true   # «что это и зачем» клиент говорит сам, по `bag.seen`
	return super(number)


## Куда уносит котика: чаще в небо, а ещё к крыше дома и в пещеру.
func _whisked() -> Vector2:
	var pick := _rng.randi_range(0, 7)
	if pick == 0:
		return _world.cell_to_world(_cave())
	if pick <= 2:
		var house: Node2D = _world.village_houses[_rng.randi_range(0, _world.village_houses.size() - 1)]
		var over: Vector2 = house.door_pos() + Vector2(_rng.randf_range(-80.0, 80.0), -_rng.randf_range(90.0, 220.0))
		if _world.get_tile_v(_world.world_to_cell(over)) == IDs.T.AIR:
			return over
	while true:
		var x := _rng.randi_range(8, _world.W - 9)
		var c := Vector2i(x, maxi(3, _world.surface[x] - _rng.randi_range(4, 60)))
		if _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(x, c.y - 1) == IDs.T.AIR:
			return _world.cell_to_world(c)
	return Vector2.ZERO


## Сел — скоро опять окажется в небе. Полёт иногда обрывается на полпути.
func _order() -> Array:
	if _rng.randi_range(0, 60 if _hero.gliding else 5) == 0:
		var at := _whisked()
		_hero.global_position = at
		_hero.vel = Vector2.ZERO
		_hero._fall_from = INF
		return ["move", at]
	if _rng.randi_range(0, 30) == 0 and get_nodes_in_group("phantom").size() < 4:
		return _beckon(Vector2i(16, 9))
	return []


# ------------------------------------------------------------------ КОТИК

## Сил много: с любой высоты он только ушибётся.
func _spare() -> void:
	if _hero.hp < 500.0:
		_hero.hp = 1000.0


func _prowl() -> void:
	_buttons[MOUSE_BUTTON_LEFT] = false
	_aim = _hero.global_position + Vector2(_rng.randf_range(-40.0, 40.0), -70.0)
	_hero.test_input["mouse"] = _aim
	_course -= 1
	if _course <= 0:
		_course = _rng.randi_range(15, 100)
		var way := _rng.randi_range(-1, 1)
		_held[KEY_A] = way < 0
		_held[KEY_D] = way > 0
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
		var nose := _rng.randi_range(0, 6)
		_held[KEY_W] = nose < 2
		_held[KEY_S] = nose == 2 or nose == 3
		if _rng.randi_range(0, 3) == 0:
			_hero.inv.selected = _rng.randi_range(0, HELD.size() - 1)
	# Без крыльев в воздухе он скоро их раскроет, а в полёте складывает редко.
	var falls: bool = not _hero.gliding and not _hero.on_ground
	_held[KEY_SPACE] = _rng.randi_range(0, 14 if falls else 260) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 3) > 0)
	_held[KEY_F] = _rng.randi_range(0, 130) == 0 or (_held[KEY_F] and _rng.randi_range(0, 9) > 0)
	# Правая кнопка у двери или сундука — это E, а не ракета.
	_buttons[MOUSE_BUTTON_RIGHT] = _rng.randi_range(0, 90) == 0 and _hero.inv.selected_stack().id == IDs.I.FIREWORK \
			and _hero.use_target(_aim, true).is_empty()


## Крылья, ракеты и то, что о них сказала игра. Наклон, скорость и тягу считают косинус и арктангенс, и
## последние биты у них свои.
func _extra() -> Array:
	var wings: Array = [0, 0, 0]
	if _hero.gliding:
		wings = [_hero.glide_pitch, _hero._glide_speed, _hero.boost_t].map(func(x: float) -> int: return int(roundf(x * 1.0e6)))
	var out: Array = [_hero.gliding, _hero.facing, _hero.on_ground, _hero.climbing, _hero.inv.count_of(IDs.I.FIREWORK),
			_world.explored.count(1), "\n".join(_notes),
			"\n".join(_fireworks.rockets.map(func(r: Dictionary) -> String: return _point(r["p"])))]
	_notes.clear()
	_fireworks.rockets.clear()
	_fireworks.sparks.clear()
	return wings + out
