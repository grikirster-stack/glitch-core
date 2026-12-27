extends SceneTree
## Склянки на крыльце. Единственная цель — настоящий YardNeighbour.
## python -B tools/engine_check.py yard_spell
##
## Непрерывная серия действий и снимков после них. tick — несколько кадров
## по 1/60 с, splash — точка, вид зелья PotionMix и номер склянки, say —
## реплика Пушка при первом знакомстве. Состав spell тот же, что у Spell::numbers.

const OUTPUT := "res://engine/target/yard_spell.bin"
const CAMP := Vector2i(180, 80)
const FRAME := 1.0 / 60.0

var _world: Node
var _yard: GDScript
var _magic: GDScript
var _mix: GDScript
var _hero: Node2D
var _cat: Node2D
var _flask := 0
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_world = root.get_node("World")
	_world.beacon_cell = CAMP
	_world.tiles.resize(_world.W * _world.H)
	_world.tiles.fill(IDs.T.AIR)
	_yard = load("res://scripts/world/home_yard.gd")
	_magic = load("res://scripts/entities/npc_spell.gd")
	_mix = load("res://scripts/entities/potion_mix.gd")
	var home: Vector2i = _yard.at(CAMP, _yard.NEIGHBOUR_X, _yard.NEIGHBOUR_H)
	_world.set_tile_raw(home.x, home.y + 1, IDs.T.PLANKS)
	_hero = load("res://scripts/entities/player.gd").new()
	_cat = load("res://scripts/entities/yard_neighbour.gd").create(_yard.neighbour_pos(CAMP))
	for node: Node2D in [_hero, _cat]:
		root.add_child(node)
		node.set_process(false)
		node.set_physics_process(false)
	var ui := root.get_node("UI")
	ui.player = _hero
	_world.yard_neighbour = _cat
	_hits()
	_talk()
	_hidden()
	# Видимое окончание без разговора. Выбор последней реплики зависит
	# от общего числа попаданий, включая чары, которые прошли за кадром.
	_splash(_mix.TREX)
	_tick(2401)
	ui.player = null
	_world.yard_neighbour = null
	_cat.free()
	_hero.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Чары на Пушке — %d действий, %d попаданий, %d смесей" % [_steps.size(), _magic.turns, _magic.mixes])
	quit(0 if ok else 1)


func _hits() -> void:
	_tick(1)
	# Верх и левый край входят в прямоугольник, низ и правый край — нет.
	# Расширенный прямоугольник брызг достаёт дальше прямого попадания.
	for offset in [Vector2(-26.125, 0), Vector2(26, 0), Vector2(0, -31.125), Vector2(0, 31)]:
		_splash(_mix.MOUSE, offset)
	_splash(_mix.MOUSE, Vector2(-26, -31))
	_tick(96, true, -24)
	_tick(1, true, 24)
	_splash(_mix.MOUSE, Vector2(25.875, 30.875))
	# У простого зверя та же склянка продлевает срок, у смеси меняет половины местами.
	_splash(_mix.ICE, Vector2(-6, -11))
	_splash(_mix.ICE, Vector2(6, 0))
	_splash(_mix.TREX, Vector2(0, 11))
	_splash(_mix.SQUIRREL, Vector2(5.875, 10.875))
	for kind in [_mix.FIRE, _mix.MOLE, _mix.SNAIL]:
		_splash(kind)


func _talk() -> void:
	_tick(2397)
	_tick(1, true, -20)
	# Пушок успел заговорить с героем, пока ещё был зверем.
	var line: String = root.get_node("Game").neighbour_talk(_hero)
	_cat.say(line)
	_record(["say", _cat.say_text])
	for i in 3:
		_tick(1, true, -20)
	assert(_cat.spell == null)


func _hidden() -> void:
	_splash(_mix.BALL)
	# Подскоки куклы и течение срока при исчезновении дерева.
	for n in [1, 2, 7, 9, 16, 60]:
		_tick(n, true, 30)
	_tick(30, false)
	_splash(_mix.MOUSE)
	_tick(30)
	_splash(_mix.BALL)
	_tick(1, false)
	_tick(2398, false)
	_tick(1, false)
	_tick(1, false)
	assert(_cat.spell == null)
	_tick(1)


func _tick(frames: int, stands := true, dx := 160.0) -> void:
	for h: int in _yard.STAND_H:
		var c: Vector2i = _yard.at(CAMP, 0, h)
		_world.set_tile_raw(c.x, c.y, IDs.T.BARK if stands else IDs.T.AIR)
	_world.yard_recount()
	_hero.global_position = _cat.global_position + Vector2(dx, 0)
	for i in frames:
		_cat._process(FRAME)
		# Чары — дочерний узел. Скрытие родителя не останавливает его _process.
		if _cat.spell != null:
			_cat.spell._process(FRAME)
	_record(["tick", frames, stands, _hero.global_position])


func _splash(kind: int, offset := Vector2.ZERO) -> void:
	_flask += 1
	var at := _cat.global_position + offset
	var aimed: bool = _magic.cat_at(at) == _cat
	var hit: int = _magic.splash(at, _mix.potion_of(kind), _flask)
	_record(["splash", at, kind, _flask], aimed, hit)


func _record(op: Array, aimed := false, hit := 0) -> void:
	var spell: Node2D = _cat.spell
	var numbers := PackedFloat64Array()
	var doll := Vector2.ZERO
	if spell != null:
		numbers = PackedFloat64Array([spell.body_kind, spell.head_kind, spell.left, spell.doll.roar_t,
				_wait(spell._laugh_t), _wait(spell._answer_t), spell._lines])
		doll = spell.doll.position
	_steps.append({"op": op, "camp": CAMP, "pos": _cat.global_position, "visible": _cat.visible,
			"awake": _cat.awake, "facing": _cat.facing, "show_name": _cat.show_name, "breath": _cat.breath,
			"say": _cat.say_text, "say_t": _cat.say_t, "aimed": aimed, "hit": hit, "spell": numbers, "doll": doll})


func _wait(left: float) -> float:
	return left if left >= 0.0 else -1.0
