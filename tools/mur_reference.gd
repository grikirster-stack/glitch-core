extends "res://tools/toy_reference.gd"
## Эталон ADR-037: Большой Мур (scripts/entities/giant_cat.gd). Каждая комната — луг у его дома в своём крае, а на нём
## стены, ямы, плитки, ворота и кольца. Котик бьёт Мура лапой и импульсом, убегает, прячется за стеной, гладит его,
## угощает фруктами и чем попало и играет с ним в мячик. Стены то встают вплотную, то пропадают, рядом бродят тени, а
## день сменяется ночью.
## В engine/target/mur.bin — то же, что в toy.bin, и после каждого кадра ещё сам Мур и его слова. То же самое повторяет
## engine/examples/verify_mur.rs.
##
##     python3 -B tools/ci_tool.py res://tools/mur_reference.gd --quit-after 2

const MUR_OUTPUT := "res://engine/target/mur.bin"
## Начало того, что говорят о Муре.
const MUR_WORDS: Array[String] = ["ШШШ!", "БАМ!", "Ням-ням!", "Большой Мур", "Мур-р"]
## Из чего стены: от земли, которую он ломает с одного удара, до породы, которую не сломать.
const BRICKS: Array[int] = [IDs.T.DIRT, IDs.T.LOG, IDs.T.GLASS, IDs.T.STONE, IDs.T.STEEL, IDs.T.IRON_ORE, IDs.T.DOOR,
	IDs.T.TERMINAL, IDs.T.BEDROCK]
const SNACKS: Array[int] = [IDs.I.CHERRY, IDs.I.APPLE, IDs.I.COCONUT, IDs.I.MUSHROOM, IDs.I.BALL, IDs.I.BALL, IDs.I.BASKETBALL,
	IDs.I.STONE]

## Чем котик занят.
enum Whim { WALKS, HITS, PETS, FLEES, PLAYS }

var _whim := Whim.WALKS
var _moods: Array[PackedFloat64Array] = []
var _purrs: Array[String] = []
var _purred: Array[String] = []


func _run() -> void:
	_play_toys(MUR_OUTPUT, "Большой Мур")


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for start: String in MUR_WORDS:
		if text.begins_with(start):
			_purred.append(text)


func _dress(number: int) -> Dictionary:
	_purred.clear()
	return super(number)


# ------------------------------------------------------------------ ЛУГ

func _build_room(seed_value: int, biome: String, _garden: bool) -> PackedByteArray:
	super(seed_value, biome, true)
	var home: Vector2 = _game.giant_home()
	var middle: int = _world.world_to_cell(home).x
	for side: int in [-1, 1, -1, 1]:
		_wall(middle + side * _rng.randi_range(4, 13), _rng.randi_range(1, 4))
	for i in 3:
		var x := middle + _rng.randi_range(-14, 14)
		for y in _rng.randi_range(1, 3):
			_world.set_tile(x, _world.surface[x] + y, IDs.T.AIR)
	for i in 6:
		var x := middle + _rng.randi_range(-12, 12)
		var c := Vector2i(x, _world.surface[x] - 1)
		if _stands(c) and not _world.machines.has(c):
			_build(["Plate", "Goal", "Hoop"][_rng.randi_range(0, 2)], c)
	_hero.global_position = home + Vector2(_rng.randf_range(-60.0, 60.0), -30.0)
	var slots: Array = _hero.inv.slots
	for i in slots.size():
		slots[i] = ItemStack.new(SNACKS[i], 20) if i < SNACKS.size() else ItemStack.new()
	_game.time_of_day = _rng.randf()
	return _save.encode(_save.gather())


func _is_street() -> bool:
	return false


## Комната в небе здесь ни к чему.
func _furnish(_room: Rect2i, _circuit: int) -> void:
	pass


## Стена на земле в столбце x. Постройку, котика и самого Мура она не засыплет.
func _wall(x: int, tall: int) -> Array:
	var laid: Array = []
	var tile := BRICKS[_rng.randi_range(0, BRICKS.size() - 1)]
	var mur: Node2D = _game.giant()
	for up in range(1, tall + 1):
		var c := Vector2i(x, _world.surface[x] - up)
		var box: Rect2 = _world.cell_rect(c).grow(12.0)
		var is_free: bool = _world.get_tile_v(c) == IDs.T.AIR and not _world.machines.has(c)
		if is_free and not box.has_point(_hero.global_position) and (mur == null or absf(mur.global_position.x - box.get_center().x) > 24.0):
			_world.set_tile(c.x, c.y, tile)
			laid.append(["tile", c.x, c.y, tile])
	return laid


# ------------------------------------------------------------------ ИГРА

## Раз в секунду у Мура встаёт или пропадает стена, меняется время суток, выходит тень или котик оказывается рядом.
func _call_shades() -> Array:
	_pick = 0
	_hero.mix_pick = 0
	var mur: Node2D = _game.giant()
	if mur == null or _hero.dead or _hero.sleeping:
		return []
	var c: Vector2i = _world.world_to_cell(mur.global_position)
	match _rng.randi_range(0, 13):
		0, 1:
			_acts.append_array(_wall(c.x + [-1, 1][_rng.randi_range(0, 1)] * _rng.randi_range(2, 5), _rng.randi_range(1, 4)))
		2:
			for side: int in [-1, 1]:
				_acts.append_array(_wall(c.x + side * 2, 3))
		3:
			for x in range(c.x - 6, c.x + 7):
				for y in range(_world.surface[x] - 5, _world.surface[x]):
					if _world.is_solid_cell(Vector2i(x, y)) and _world.get_tile(x, y) != IDs.T.BEDROCK:
						_world.set_tile(x, y, IDs.T.AIR)
						_acts.append(["tile", x, y, IDs.T.AIR])
		4:
			_game.time_of_day = [0.3, 0.5, 0.7, 0.9][_rng.randi_range(0, 3)]
			_acts.append(["clock", _game.time_of_day])
		5, 6:
			if get_nodes_in_group("phantom").size() < 3:
				return _beckon(Vector2i(9, 5))
		7, 8, 9, 10:
			return _carry()
	return []


func _carry() -> Array:
	var at: Vector2 = _game.giant().global_position + Vector2(_rng.randf_range(-130.0, 130.0), _rng.randf_range(-70.0, 9.0))
	if _world.rect_solid_hero(Rect2(at - _hero.body * 0.5, _hero.body)):
		return []
	_hero.global_position = at
	_hero.vel = Vector2.ZERO
	return ["stand", at]


## Лапа Мура ранит, но не каждый раз до могилки.
func _spare() -> void:
	super()
	if not _hero.dead and _rng.randi_range(0, 900) == 0:
		_hero.hp = 9.0


func _decide() -> void:
	super()
	var mur: Node2D = _game.giant()
	if mur == null:
		return
	if _rng.randi_range(0, 110) == 0:
		_whim = _rng.randi_range(0, 4) as Whim
	_held[KEY_Q] = _rng.randi_range(0, 700) == 0 or _held[KEY_Q] and _rng.randi_range(0, 12) > 0
	var to: Vector2 = mur.global_position - _hero.global_position
	match _whim:
		Whim.HITS:
			_aim = mur.global_position + Vector2(_rng.randf_range(-22.0, 22.0), _rng.randf_range(-32.0, 32.0))
			_buttons[MOUSE_BUTTON_LEFT] = _rng.randi_range(0, 6) > 0
			_buttons[MOUSE_BUTTON_RIGHT] = false
		Whim.PETS:
			_aim = mur.global_position + Vector2(_rng.randf_range(-30.0, 30.0), _rng.randf_range(-50.0, 30.0))
			_buttons[MOUSE_BUTTON_LEFT] = false
			_buttons[MOUSE_BUTTON_RIGHT] = false
			_held[KEY_D] = to.x > 20.0
			_held[KEY_A] = to.x < -20.0
		Whim.FLEES:
			_held[KEY_D] = to.x < 0.0
			_held[KEY_A] = to.x > 0.0
	if _rng.randi_range(0, 90) == 0:
		_hero.inv.selected = _rng.randi_range(0, SNACKS.size() - 1)
	_held[KEY_E] = _held[KEY_E] or to.length() < 60.0 and _rng.randi_range(0, 9) == 0 and _may_touch()
	_hero.test_input["mouse"] = _aim


# ------------------------------------------------------------------ ОТВЕТ

## Мур в числах, как `Giant::numbers` ядра, и младшие биты его случая.
func _note_frame() -> void:
	super()
	var m: Node2D = _game.giant()
	_moods.append(PackedFloat64Array([m.state, m.global_position.x, m.global_position.y, m.vel.x, m.vel.y, m.facing,
			int(m.on_ground), m.walk_anim, m.breath, m.hurt_t, m._hearts_t, m._hiss_t, m.anger, m._target_x, m._idle_t, m._paw_t,
			m._paw_cd, m._smash_t, m._bam_t, m._bat_t, m._ball_rest, m._bat_run, m.rng.state & 0xFFFFFF]))
	_purrs.append("\n".join(_purred))
	_purred.clear()


func _noted() -> Dictionary:
	var out := super()
	out.merge({"moods": _moods.duplicate(), "purrs": _purrs.duplicate()})
	_moods.clear()
	_purrs.clear()
	return out
