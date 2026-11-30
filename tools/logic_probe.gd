extends SceneTree
## Логика на лучах (вопрос «игра тьюринг-полная?»): собирает в небе вентили НЕ и И
## из того, что уже есть в игре, — горелок (постоянные цвета), смесителей (ИЛИ цветов)
## и призм (делят только чистый белый) — и печатает таблицы истинности.
##
##   godot --headless --path . --script res://tools/logic_probe.gd -- --seed=31337
##
## НЕ: A (красный) + постоянные зелёный и синий → смеситель → призма. A есть — белый,
## призма отдаёт прямо только красный; A нет — прямо идёт голубой. Второй смеситель
## добавляет красный: белый получается только без A, и вторая призма даёт зелёный
## налево. И: постоянный красный + A (зелёный) + B (синий) → белый только при обоих →
## призма даёт зелёный налево. ИЛИ — сам смеситель.

var _scene: Node = null
var _world: Node = null
var _frame: int = 0
var _mb: GDScript = null
var _fails: int = 0
## Класс лучей грузим уже после автозагрузок: в режиме --script ссылка на Beams при
## разборе ломает его компиляцию (он сам ссылается на World).
var _bm: GDScript = null
## Маска зелёного (Beams.G).
const GREEN: int = 2


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_scene = load("res://scenes/main.tscn").instantiate()
		root.add_child(_scene)
		current_scene = _scene
		return false
	if _frame < 5:
		return false
	_world = root.get_node("World")
	_mb = load("res://scripts/machines/machine_base.gd")
	_bm = load("res://scripts/world/beams.gd")
	_run()
	print("ИТОГ: провалов %d" % _fails)
	quit(1 if _fails > 0 else 0)
	return true


func _run() -> void:
	var o: Vector2i = Vector2i(_world.W / 2 - 60, 4)
	for y in range(o.y, o.y + 34):
		for x in range(o.x, o.x + 40):
			_world.set_tile(x, y, IDs.T.AIR)
	# --- НЕ: вход A — красная горелка слева от смесителя M1.
	var a: Node = _burner(o + Vector2i(6, 10), 0, IDs.I.COAL)
	_burner(o + Vector2i(10, 6), 1, IDs.I.COPPER_ORE)     # зелёный сверху
	_burner(o + Vector2i(10, 14), 3, IDs.I.CRYSTAL)       # синий снизу
	_machine("Mixer", o + Vector2i(10, 10), 0)
	_machine("Prism", o + Vector2i(14, 10), 0)
	_burner(o + Vector2i(18, 6), 1, IDs.I.COAL)           # постоянный красный
	_machine("Mixer", o + Vector2i(18, 10), 0)
	_machine("Prism", o + Vector2i(22, 10), 0)
	var not_out: Vector2i = o + Vector2i(22, 8)           # налево от луча вправо — вверх
	# --- И: постоянный красный слева, A — зелёный сверху, B — синий снизу.
	_burner(o + Vector2i(6, 24), 0, IDs.I.COAL)
	var ga: Node = _burner(o + Vector2i(10, 20), 1, IDs.I.COPPER_ORE)
	var gb: Node = _burner(o + Vector2i(10, 28), 3, IDs.I.CRYSTAL)
	_machine("Mixer", o + Vector2i(10, 24), 0)
	_machine("Prism", o + Vector2i(14, 24), 0)
	var and_out: Vector2i = o + Vector2i(14, 22)
	# --- ИЛИ: смеситель, выход вправо.
	var or_out: Vector2i = o + Vector2i(12, 24)           # между смесителем и призмой

	print("== НЕ (выход — зелёный луч над второй призмой) ==")
	for on in [false, true]:
		a.set_enabled(on)
		_world.beams.rebuild()
		var got: bool = (_world.beams.color_at(not_out) & GREEN) != 0
		_check("A=%d → НЕ A=%d" % [int(on), int(got)], got == (not on))
	print("== И (выход — зелёный луч над призмой) ==")
	for bits in 4:
		var va: bool = (bits & 1) != 0
		var vb: bool = (bits & 2) != 0
		ga.set_enabled(va)
		gb.set_enabled(vb)
		_world.beams.rebuild()
		var got2: bool = (_world.beams.color_at(and_out) & GREEN) != 0
		var mix: int = _world.beams.color_at(or_out)
		_check("A=%d B=%d → И=%d (смесь %s: ИЛИ по каналам)" % [int(va), int(vb), int(got2), (String(_bm.NAME[mix]) if mix > 0 else "нет")],
				got2 == (va and vb))
	# --- Петля: выход НЕ заведён обратно на вход — генератор? Проход ищет покой и
	# сдаётся через MAX_PASSES: часов из этого не выходит.
	print("== Обратная связь ==")
	print("  проходов на перестроение не больше %d — луч ищет покой, тактов и памяти нет" % int(_bm.MAX_PASSES))


func _burner(c: Vector2i, d: int, fuel: int) -> Node:
	var m: Node = _machine("Burner", c, d)
	m.add_fuel(fuel, 12)
	return m


func _machine(kind: String, c: Vector2i, d: int) -> Node:
	if not _mb.place_machine(kind, c):
		push_error("не встало: %s %s" % [kind, c])
		return null
	var m: Node = _world.machines[c]
	m.dir = d
	if m.has_method("_on_turned"):
		m._on_turned()
	return m


func _check(label: String, good: bool) -> void:
	print("  %s %s" % ["OK  " if good else "FAIL", label])
	if not good:
		_fails += 1
