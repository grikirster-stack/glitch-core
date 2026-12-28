extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: дикие черви. В каждом крае инструмент перекапывает породу глубоко под землёй — мягкую,
## твёрдую, пустоты, воду, лаву, фонари — и ставит рядом дворы ручных червей с ящиками: один без защиты,
## другой с фонарём, со стеной или с сытым сторожем. Червь ползёт на шум, котик то стоит, то бегает, бьёт
## его, угощает, копает, ставит фонари и бьёт импульсом. К ящикам приходят набеги, а порода вокруг
## меняется. В последнем крае котик уходит наверх, и червь, не дождавшись, уползает.
## В engine/target/wild.bin — то же, что в phantom.bin, а в довесок что мир помнит о диких червях и что о
## них говорит игра. Сверяет это engine/examples/verify_wild.rs.
##
##     python3 -B tools/ci_tool.py res://tools/wild_reference.gd --quit-after 2

const WILD_OUTPUT := "res://engine/target/wild.bin"
## Чем перекопана порода вокруг котика и что появляется в ней потом.
const SEAMS: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.AIR, IDs.T.DIRT, IDs.T.DIRT, IDs.T.DIRT, IDs.T.SAND,
	IDs.T.LOG, IDs.T.MOSS, IDs.T.STONE, IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.ICE, IDs.T.LIGHT_CRYSTAL, IDs.T.WATER,
	IDs.T.LAVA]
const PLACED: Array[int] = [IDs.T.AIR, IDs.T.AIR, IDs.T.DIRT, IDs.T.STONE, IDs.T.LIGHT_CRYSTAL, IDs.T.LIGHT_CRYSTAL,
	IDs.T.LAVA]
## Поле вокруг котика, клеток в каждую сторону.
const FIELD := Vector2i(36, 17)
## Что в рюкзаке: кирко-лапка, яблоки, любимое лакомство края, фонари, звёздочки, камень.
enum Pocket { CLAW, APPLE, TREAT, LAMP, STAR, ROCK }
## Чем ящик защищён от набега.
enum Guard { NONE, LIGHT, WALL, FRIEND }
## Чем котик занят.
enum Style { STANDS, WALKS, FIGHTS, TREATS, DIGS, LAMPS, THROWS }

var _pets: GDScript
var _style := Style.STANDS
var _notes: Array[String] = []
## Котик скоро уйдёт наверх и больше не вернётся.
var _leaves := false
## Норы здесь пустые: котик приручает червей, а набегов нет.
var _tames := false


func _run() -> void:
	_length = 50
	_prepare()
	_pets = load("res://scripts/world/worm_pets.gd")
	_spend_nights(WILD_OUTPUT, "Дикие черви", 9000)


func _open(file: PackedByteArray) -> bool:
	# О копателе у норы игра говорит раз в смену и помнит это от мира к миру.
	load("res://scripts/machines/worm_burrow.gd")._scare_told.clear()
	if not super(file):
		return false
	_hero.quiet_finds = true   # о первой находке ядро говорит отдельно
	if _tames:
		_hero.skills[Skills.WORMS] = 3
		_hero.apply_skills(_hero.skills)
	return true


func _hear(text: String, color: Color) -> void:
	super(text, color)
	if text.contains("черв") or text.contains("Черв") or text.begins_with("Ням"):
		_notes.append(text)


# ------------------------------------------------------------------ ГЛУБИНА

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_generate(seed_value, biome)
	_game.day_number = [3, 4, 6, 8, 2, 5, 7, 9][number]
	# В чётных краях вот-вот стемнеет, и набеги разыграет сама игра, в нечётных день.
	_game.time_of_day = _rng.randf_range(0.1, 0.4) if number % 2 == 1 else 0.652
	_leaves = number == 7
	_tames = number % 3 == 1
	_hero.inv.seen_items.erase(IDs.I.WORM_BURROW)   # с червями котик ещё не знаком
	var x := _rng.randi_range(FIELD.x + 8, _world.W - FIELD.x - 9)
	var y: int = _world.surface[x] + _rng.randi_range(30, 40)
	var c := Vector2i(x, mini(y, _world.H - FIELD.y - 4))
	if number % 4 > 0:
		_dig_field(c)
	_clear(Rect2i(c - Vector2i(4, 3), Vector2i(9, 4)))
	_yard(c + Vector2i(13, 0), Guard.NONE)
	_yard(c + Vector2i(-14, _rng.randi_range(-6, 6)), number % 4)
	_yard(c + Vector2i(30, _rng.randi_range(-8, 8)), _rng.randi_range(0, 3))
	_place_hero(c)
	var bait: int = _pets.favorite(load("res://scripts/world/biome_style.gd").worm(biome))
	for stack: Array in [[Pocket.APPLE, IDs.I.APPLE], [Pocket.TREAT, bait], [Pocket.LAMP, IDs.I.LAMP],
			[Pocket.STAR, IDs.I.NINJA_STAR], [Pocket.ROCK, IDs.I.STONE]]:
		_hero.inv.slots[stack[0]] = ItemStack.new(stack[1], 40)
	return _save.encode(_save.gather())


## Пласты, пещеры, лужи и фонари вперемешку.
func _dig_field(c: Vector2i) -> void:
	for i in 260:
		var at := c + Vector2i(_rng.randi_range(-FIELD.x, FIELD.x), _rng.randi_range(-FIELD.y, FIELD.y))
		var id := SEAMS[_rng.randi_range(0, SEAMS.size() - 1)]
		var small: bool = id in [IDs.T.LIGHT_CRYSTAL, IDs.T.WATER, IDs.T.LAVA]
		_pave(Rect2i(at, Vector2i(_rng.randi_range(1, 2), 1) if small else Vector2i(_rng.randi_range(2, 9), _rng.randi_range(1, 4))), id)


func _pave(area: Rect2i, id: int) -> void:
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			if _world.in_bounds(x, y) and _world.get_tile(x, y) != IDs.T.BEDROCK and not _world.machines.has(Vector2i(x, y)):
				_world.set_tile(x, y, id)


## Пещерка с каменным полом.
func _clear(area: Rect2i) -> void:
	_pave(area, IDs.T.AIR)
	_pave(Rect2i(area.position.x, area.end.y, area.size.x, 1), IDs.T.STONE)


## Двор ручного червя: нора, кормушка, ящик с грузом и то, что его бережёт.
func _yard(at: Vector2i, guard: int) -> void:
	_clear(Rect2i(at - Vector2i(4, 3), Vector2i(9, 4)))
	var home := _put("WormBurrow", at + Vector2i(-3, 0))
	var box := _put("RequestBox", at + Vector2i(2, 0))
	_put("WormFeeder", at + Vector2i(-1, 0))
	if home == null or box == null:
		return
	home.stamp(_hero)
	home.owner_uid = [0, -1][_rng.randi_range(0, 1)] if _tames else 0
	if not _tames:
		home.has_worm = true
		home.name_i = _rng.randi_range(0, 15)
		home.trips = [0, 7, 25][_rng.randi_range(0, 2)]
		home.boost = 3 if guard == Guard.FRIEND else 0
		home.state = home.St.HOME
		home._timer = _rng.randf_range(0.0, 4.0)
	_load_box(box)
	match guard:
		Guard.LIGHT:
			_world.set_tile(box.cell.x + 1, box.cell.y - 1, IDs.T.LIGHT_CRYSTAL)
		Guard.WALL:
			for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
				_world.set_tile(box.cell.x + side.x, box.cell.y + side.y, [IDs.T.STONE, IDs.T.STEEL_WALL][_rng.randi_range(0, 1)])


func _put(kind: String, c: Vector2i) -> Node2D:
	if not _machines.place_machine(kind, c):
		return null
	var m: Node2D = _world.machines[c]
	m.placed_by = 0
	if kind == "RequestBox":
		m.dir = 0
		m.asks = 1
	return m


## Груз в ящике: по нескольку штук, а бывает и ничего.
func _load_box(box: Node2D) -> Array:
	var empty := _rng.randi_range(0, 7) == 0
	for i in box.slots.size():
		var id: int = _pets.CARGO[_rng.randi_range(0, _pets.CARGO.size() - 1)][0]
		box.slots[i] = ItemStack.new(id, _rng.randi_range(1, 30)) if not empty and _rng.randi_range(0, 2) == 0 else ItemStack.new()
	return box.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])


# ------------------------------------------------------------------ СМЕНА

func _order() -> Array:
	var worms := get_nodes_in_group("worm")
	if _leaves:
		return _leave() if not worms.is_empty() and _rng.randi_range(0, 9) == 0 else []
	var boxes: Array = _world.machines.values().filter(func(m: Node2D) -> bool: return m.kind == "RequestBox")
	var box: Node2D = boxes[_rng.randi_range(0, boxes.size() - 1)] if not boxes.is_empty() else null
	var worm: Node2D = worms[_rng.randi_range(0, worms.size() - 1)] if not worms.is_empty() else null
	match _rng.randi_range(0, 43):
		0, 1, 2, 3, 4:
			if _game.worm() == null:
				var luck := _rng.randi()
				_game.spawn_worm_near(_hero, luck)
				return ["wild", luck]
		5, 6, 7:
			if box != null and worms.size() < 5:
				var wait: float = [0.0, _rng.randf_range(0.0, 3.0)][_rng.randi_range(0, 1)]
				_game.raids().raid_box(box.cell, wait)
				return ["raid", box.cell, wait]
		8, 9, 10:
			if worm != null and worm.alive:
				worm.hp = [5.0, 40.0, 120.0, 280.0][_rng.randi_range(0, 3)]
				worm.hearts = _rng.randi_range(0, 2)
				return ["wound", worms.find(worm), worm.hp, worm.hearts]
		11, 12, 13, 14, 15, 16, 17, 18:
			var near: Vector2 = _hero.global_position
			if worm != null and _rng.randi_range(0, 2) > 0:
				near = worm.global_position
			elif box != null and _rng.randi_range(0, 2) == 0:
				near = box.global_position
			var c: Vector2i = _world.world_to_cell(near) + Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-3, 3))
			if _world.in_bounds(c.x, c.y) and not _world.machines.has(c) and _world.get_tile_v(c) != IDs.T.BEDROCK \
					and not _world.cell_rect(c).grow(12.0).has_point(_hero.global_position):
				var id := PLACED[_rng.randi_range(0, PLACED.size() - 1)]
				_world.set_tile(c.x, c.y, id)
				return ["tile", c.x, c.y, id]
		19, 20, 21:
			if worm != null:
				return _go_to(_world.world_to_cell(worm.global_position))
		22, 23:
			if box != null:
				return _go_to(box.cell)
		24:
			if _rng.randi_range(0, 2) == 0:
				_game.time_of_day = [0.6595, 0.9995, 0.0395, 0.3][_rng.randi_range(0, 3)]
				return ["clock", _game.time_of_day]
		25, 26:
			if box != null:
				return ["chest", _world.machines.values().find(box), _load_box(box)]
		27:
			if get_nodes_in_group("phantom").size() < 3:
				return _beckon(Vector2i(16, 8))
		28:
			if box != null and _rng.randi_range(0, 2) == 0:
				var number: int = _world.machines.values().find(box)
				return ["break", number, _break(box)]
	return []


## Ящик разбит, а груз рассыпался: так подпрыгнула каждая вещь. Набегу на него больше нечего есть.
func _break(box: Node2D) -> PackedFloat64Array:
	var before: Array = _save._item_nodes()
	box.destroy()
	box.free()
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if before.has(e):
			continue
		if String(root.get_node("DB").item_place(e.item_id)).begins_with("machine:"):
			e.free()   # останется ли от него предмет, решает случай
		else:
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	return tosses


## Котик поднимается наверх: червь подождёт его и уползёт.
func _leave() -> Array:
	var x: int = clampi(_world.world_to_cell(_hero.global_position).x, 4, _world.W - 5)
	return _go(_world.cell_to_world(Vector2i(x, _world.surface[x] - 1)))


## Место на полу недалеко от клетки.
func _go_to(c: Vector2i) -> Array:
	for attempt in 60:
		var at := c + Vector2i(_rng.randi_range(-5, 5), _rng.randi_range(-3, 3))
		if _stands(at):
			return _go(_world.cell_to_world(at))
	return []


func _go(at: Vector2) -> Array:
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	_hero._fall_from = INF
	return ["move", at]


# ------------------------------------------------------------------ КОТИК

## Сил много: здесь котик не гибнет, сколько бы его ни кусали.
func _spare() -> void:
	if _hero.hp < 500.0:
		_hero.hp = 1000.0


func _nearest_worm() -> Node2D:
	var best: Node2D = null
	for worm: Node2D in get_nodes_in_group("worm"):
		if worm.alive and (best == null or worm.global_position.distance_to(_hero.global_position)
				< best.global_position.distance_to(_hero.global_position)):
			best = worm
	return best


func _prowl() -> void:
	super()
	_notes.clear()   # сказанное между кадрами здесь не сверяют
	if _tames and _rng.randi_range(0, 60) == 0:
		_style = Style.TREATS
	if _rng.randi_range(0, 170) == 0:
		_style = [Style.STANDS, Style.WALKS, Style.FIGHTS, Style.FIGHTS, Style.TREATS, Style.TREATS, Style.DIGS, Style.LAMPS,
				Style.THROWS][_rng.randi_range(0, 8)]
	_buttons[MOUSE_BUTTON_RIGHT] = false
	_held[KEY_E] = false
	_hero._void_e_prev = true   # E мимо червя открыла бы рюкзак
	_hero.inv.selected = Pocket.CLAW
	var worm := _nearest_worm()
	var far := worm.global_position.distance_to(_hero.global_position) if worm != null else INF
	match _style:
		Style.STANDS:
			_held[KEY_A] = false
			_held[KEY_D] = false
			_buttons[MOUSE_BUTTON_LEFT] = false
		Style.FIGHTS:
			if far < 200.0:
				_walk_to(worm)
				_aim = worm.global_position + Vector2(_rng.randf_range(-14.0, 14.0), _rng.randf_range(-14.0, 14.0))
				_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 3) > 0
		Style.TREATS:
			_hero.inv.selected = Pocket.APPLE if _aim_left & 32 else Pocket.TREAT
			if far < 200.0:
				_walk_to(worm)
				_hero.building_cell = _hero._aim_cell(_aim)
				_held[KEY_E] = _rng.randi_range(0, 14) == 0 and _hero.interact_target().get("kind", "") == "worm"
		Style.DIGS:
			_buttons[MOUSE_BUTTON_LEFT] = true
		Style.LAMPS:
			_buttons[MOUSE_BUTTON_LEFT] = false
			_hero.inv.selected = Pocket.LAMP if _aim_left & 32 else Pocket.ROCK
			_buttons[MOUSE_BUTTON_RIGHT] = _aim_left % 40 < 2
		Style.THROWS:
			_buttons[MOUSE_BUTTON_LEFT] = false
			if far < 240.0:
				_hero.inv.selected = Pocket.STAR
				_aim = worm.global_position + Vector2(_rng.randf_range(-16.0, 16.0), _rng.randf_range(-16.0, 16.0))
				_buttons[MOUSE_BUTTON_RIGHT] = _rng.randi_range(0, 9) == 0
	_hero.test_input["mouse"] = _aim


func _walk_to(worm: Node2D) -> void:
	var gap := worm.global_position.x - _hero.global_position.x
	_held[KEY_A] = gap < -16.0
	_held[KEY_D] = gap > 16.0


## Что мир помнит о диких червях, как `GameWorld::den_numbers` ядра, и что игра о них сказала.
func _extra() -> Array:
	var raids: RefCounted = _game.raids()
	var out := PackedFloat64Array([_game._worm_check_t, _game._worm_alone_t, _game._worm_rest_day, int(_game._worm_met != null),
			_game._worm_tries, raids.night, raids.plan.size()])
	for raid: Dictionary in raids.plan:
		out.append_array([raid["cell"].x, raid["cell"].y, raid["t"], int(raid["warned"]), raid["rumble"]])
	return [out, "\n".join(_notes)]
