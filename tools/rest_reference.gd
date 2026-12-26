extends "res://tools/play_reference.gd"
## Эталон ADR-037: котик устаёт, спит, гибнет и просыпается дома. Комнаты и игрок — как в
## tools/play_reference.gd, но на полу стоят лежанки, а сил и усталости котику то и дело даёт случай,
## чтобы вечер уместился в секунды. Его бьют тени, лава и падения. Погибшего через три секунды будит
## сам scripts/main.gd.
## В engine/target/rest.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_rest.rs.
##
##     python3 -B tools/ci_tool.py res://tools/rest_reference.gd --quit-after 2

const REST_OUTPUT := "res://engine/target/rest.bin"
## Начало того, что игра говорит о котике, по порядку `Plight` ядра. Последние два — гибель
## и возвращение — видно без слов.
const WORDS: Array[String] = ["Котик устал и зевает", "Котик засыпает на ходу", "Котик свалился с ног", "Мур-р… Котик уснул",
	"Котик ещё бодрый", "Котик выспался", "Котик проснулся, но не выспался", "Котик проснулся раньше времени",
	"Котик крепко спит", "Ай! Котика разбудили", "Девять жизней!"]
const FELL := 12
const HOME := 13

var _main: Node2D
## Сколько ещё лежать погибшему. Отсчёт ведёт main.gd, но таймеров сцены в этом инструменте нет.
var _left := 0.0
## Уснувший не трогает клавиш, пока не проснётся сам.
var _still := false


func _run() -> void:
	_prepare()
	_game.fatigue_in_scenario = true
	_main = load("res://scripts/main.gd").new()
	_main.end_screen = load("res://scripts/ui/end_screen.gd").new()
	_game.connect("notification", _hear)   # так же зовут и метод узла, через точку не подключиться
	_play_rooms(REST_OUTPUT, "Усталость, сон и гибель")
	_main.end_screen.free()
	_main.free()


## Ещё — что котик услышал бы на экране передышки девять раз подряд.
func _sum_up() -> Dictionary:
	var lore: Node = root.get_node("Lore")
	return {"comforts": range(9).map(func(_i: int) -> String: return lore.epitaph())}


func _hear(text: String, _color: Color) -> void:
	for i in WORDS.size():
		if text.begins_with(WORDS[i]):
			_told = i + 1


## В комнате ещё лежанки и чьи-то могилки, и проснётся котик тоже в ней: иногда прямо в земле, откуда
## его достанут.
func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	var graves: GDScript = load("res://scripts/world/graves.gd")
	for i in 8:
		_world.add_grave(graves.make(_world.cell_to_world(_inside(room)), NICKS[i % 2], i, i + 1, ""))
	for i in 24:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR:
			_build("CatBed", c)
	var home := _inside(room)
	if _rng.randi_range(0, 1) == 0:
		home.y = room.end.y - 3
	_world.spawn_point = _world.cell_to_world(home)


func _call_shades() -> Array:
	var pack := get_nodes_in_group("phantom").size()
	if _hero.sleeping and pack < 6:
		return _beckon(Vector2i(6, 4))
	if _rng.randi_range(0, 1) > 0 or pack > 3:
		return []
	return _beckon(Vector2i(16, 8))


## Силы и усталость — почти у порога, за которым что-то случится.
func _spare() -> void:
	if _hero.dead:
		return
	if _rng.randi_range(0, 200) == 0:
		_hero.fatigue = ([0.3, 25.2, 60.0] if _hero.sleeping else [7.95, 69.95, 89.95, 99.98, 99.98]).pick_random()
	if _rng.randi_range(0, 120) == 0:
		_hero.hp = [1.0, 2.0, 9.0, 30.0, _hero.max_hp() - 1.0, _hero.max_hp()].pick_random()


func _decide() -> void:
	var asleep: bool = _hero.sleeping
	super()
	for m: Node2D in _world.machines.values():
		if m.kind == "CatBed" and m.global_position.distance_to(_hero.global_position) < 40.0 and _rng.randi_range(0, 12) == 0:
			_aim = m.global_position
			_hero.test_input["mouse"] = _aim
			_held[KEY_E] = true
	_mourn()
	if not asleep:
		_still = _rng.randi_range(0, 9) < 5
	elif _still:
		for key: Key in [KEY_A, KEY_D, KEY_W, KEY_SPACE]:
			_held[key] = false


## У могилки — прочесть надпись, положить цветок или взять её в лапы. Взятую — поставить где придётся.
func _mourn() -> void:
	var held: bool = _world.grave_carried(_hero.grave_nick()) >= 0
	var near: int = _world.grave_near(_hero.global_position, 60.0)
	if _rng.randi_range(0, 60 if held else 20) > 0 or not held and near < 0:
		return
	_aim = _hero.global_position + Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-60.0, 60.0))
	if near >= 0 and _rng.randi_range(0, 1) == 0:
		_aim = _world.grave_node(near).global_position + Vector2(_rng.randf_range(-20.0, 20.0), _rng.randf_range(-40.0, 10.0))
	_hero.test_input["mouse"] = _aim
	_held[KEY_X] = held or _rng.randi_range(0, 1) == 0
	_held[KEY_E] = not _held[KEY_X]
	for i: int in _hero.inv.hotbar_size:
		if _held[KEY_E] and _hero.inv.slots[i].id == IDs.I.FLOWER:
			_hero.inv.selected = i


func _whole_frame() -> Array:
	var alive: bool = not _hero.dead
	var fresh := super()
	if not _hero.dead:
		return fresh
	if alive:
		_told = FELL
		_left = Balance.RESPAWN_DELAY
		_main.player = _hero
		_main._day_at_death = _game.day_number
	_left -= FRAME
	if _left <= 0.0:
		_main._respawn()
		_told = HOME
	return fresh
