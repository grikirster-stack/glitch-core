extends ScenarioBase
## Мастерская: набросок ставят как был и зеркально («⇆», F) — и он работает (#1516).
##  * каждая постройка палитры в каждом положении: набросок возвращает её с тем же состоянием,
##    два зеркала подряд — тоже;
##  * «⇆» поворачивает то, что смотрит в сторону (зеркало «/» ↔ «\», ворота, кольцо, пульт
##    заводного котика, носики), и не трогает настройки, которые лежат в том же поле: ноту
##    пианино, режим датчика, основание счётчика, время задержки и мигалки, груз ящика, прокат;
##  * снежная горка ◢ становится ◣;
##  * нейрон: веса переезжают на другую сторону вместе с гранями;
##  * все схемы каталога (кроме призмы: она делит луч на стороны сама) зеркально светят так же,
##    клетка в клетку — и выключенные, и с включёнными рычагами;
##  * заводной котик из зеркального наброска идёт в другую сторону, краска и место — тоже там;
##  * продавец прилавка и носильщик ящика заказов в копии не раздваиваются;
##  * кормушка из наброска помнит свой сундук, а не тот, что остался в старом домике;
##  * с призмой «⇆» предупреждает: зелёный и синий поменяются сторонами.

const WORKSHOP: int = 3
## Что поворачивать нельзя: в dir у них настройка.
const SETTINGS: Array[String] = ["Sensor", "Piano", "Counter", "Delay", "Blinker", "RequestBox", "SkiRental"]
## Две стороны: 0 — вправо, 1 — влево.
const TWO_SIDES: Array[String] = ["Goal", "Hoop", "Clockwork"]
## Состояние, которое тикает само: в сравнение не идёт.
const LIVE_KEYS: Array[String] = ["cell", "progress", "work_time", "burn_left", "hold_left", "anim"]

var ed: MapEditor = null
var org: Vector2i = Vector2i.ZERO
var _slot0: String = ""
var _title0: String = ""
## Каким редактор был до сценария: следующий сценарий ждёт его нетронутым.
var _kept: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
	if (ed == null or not is_instance_valid(ed)) and MapEditor.instance != null and is_instance_valid(MapEditor.instance):
		ed = MapEditor.instance
	var made: bool = false
	var instance0: MapEditor = MapEditor.instance
	if ed == null or not is_instance_valid(ed):
		ed = MapEditor.new()
		scene.add_child(ed)
		made = true
		await wait(0.1)
	ok("узел редактора есть", ed != null and is_instance_valid(ed))
	if ed == null:
		finish()
		return
	Save.delete_world(Creative.slot(WORKSHOP))
	Sketches.clear()
	_kept = {"strokes": ed.strokes, "painted": ed.painted, "quick": ed.quick.duplicate(true), "quick_sel": ed.quick_sel,
			"tool": ed.tool, "sizes": ed.sizes.duplicate(), "undo": ed._undo.duplicate(true), "redo": ed._redo.duplicate(true)}
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	stand_in_corridor(4)
	await wait(0.3)
	ed.open()
	await wait(0.3)
	_ground()
	_every_machine()
	_settings_and_sides()
	_ramps()
	_neuron()
	await _schemes()
	await _clockwork()
	_feeder()
	_hired()
	_prism()
	_ground()
	ed.area_drop()
	ed.sketch_flip = false
	ed.close()
	ed.strokes = int(_kept["strokes"])
	ed.painted = int(_kept["painted"])
	ed.quick = _kept["quick"]
	ed.quick_sel = int(_kept["quick_sel"])
	ed.tool = int(_kept["tool"])
	ed.sizes.assign(_kept["sizes"])
	ed._undo = _kept["undo"]
	ed._redo = _kept["redo"]
	if made:
		ed.get_parent().remove_child(ed)
		ed.queue_free()
		MapEditor.instance = instance0 if instance0 != null and is_instance_valid(instance0) else null
	Sketches.clear()
	Game.creative = false
	Save.slot = _slot0
	Save.title = _title0
	Save.delete_world(Creative.slot(WORKSHOP))
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Пустая площадка 66 × 20 вдали от лагеря и Мурграда, посередине — каменная стена: лучи левой
## половины в правую не светят.
func _ground() -> void:
	if org == Vector2i.ZERO:
		var x0: int = clampi(World.beacon_cell.x + 70, 24, World.W - 90)
		var vc: Vector2i = World.village_cell
		if vc.x >= 0 and absi(x0 + 33 - vc.x) < World.VILLAGE_HALF + 38:
			x0 = clampi(World.beacon_cell.x - 140, 24, World.W - 90)
		org = Vector2i(x0, maxi(12, World.surface[x0] - 30))
	for m in World.machines.keys():
		if Rect2i(org, Vector2i(66, 20)).has_point(m):
			remove_machine(m)
	clear_box(org, 66, 20)
	for y in 20:
		World.set_tile(org.x + 32, org.y + y, IDs.T.STONE)
		World.set_tile(org.x - 1, org.y + y, IDs.T.STONE)
		World.set_tile(org.x + 66, org.y + y, IDs.T.STONE)


## Состояние постройки без клетки, хозяина и того, что тикает само.
func _plain(m) -> Dictionary:
	var st: Dictionary = (m.save_state() as Dictionary).duplicate(true)
	for k in Sketches.DROP_KEYS + LIVE_KEYS:
		st.erase(k)
	return st


## Снять рамку r в альбом и поставить: левый верхний угол копии — в to. Возвращает рамку копии.
func _copy(r: Rect2i, to: Vector2i, flip: bool) -> Rect2i:
	var id: int = Sketches.add(Sketches.capture(r))
	ed.pick(EditorPalette.sketch(id))
	ed.sketch_flip = flip
	var foot: Vector2i = to + Vector2i(r.size.x / 2, r.size.y - 1)
	ed.place_sketch(foot)
	var at: Rect2i = MapEditor.sketch_rect(ed.sketch_now(), foot)
	ed.sketch_flip = false
	return at


## Зеркальная клетка: c из рамки a — в рамке b.
func _across(c: Vector2i, a: Rect2i, b: Rect2i) -> Vector2i:
	var d: Vector2i = c - a.position
	return b.position + Vector2i(a.size.x - 1 - d.x, d.y)


# ------------------------------------------------------------------ КАЖДАЯ ПОСТРОЙКА

func _every_machine() -> void:
	var bad: Array = []
	var lost: Array = []
	var unknown: Array = []
	var kinds: int = 0
	var poses: int = 0
	var a: Vector2i = org + Vector2i(8, 12)
	var home: Rect2i = Rect2i(a - Vector2i(2, 2), Vector2i(5, 3))
	for b in EditorPalette.all():
		if not EditorPalette.is_machine(b):
			continue
		var kind: String = GhostPlan.kind_of(int(b["id"]))
		if kind == "" or kind == "Pylon":
			continue   # канатка — сценарий editor_sketches
		var probe: MachineBase = put_machine(kind, a, 0)
		if probe == null:
			continue
		kinds += 1
		var turns: int = maxi(probe.turn_steps, 1) if probe.can_turn else 1
		if probe.can_turn and turns != 4 and not (SETTINGS + TWO_SIDES).has(kind) and not ["Burner", "Mirror", "Shutter"].has(kind):
			unknown.append(kind)
		for d in turns:
			var m: MachineBase = put_machine(kind, a, d)
			var want: Dictionary = _plain(m)
			var there: Rect2i = _copy(home, org + Vector2i(44, 10), false)
			var twin = World.machines.get(there.position + Vector2i(2, 2))
			if twin == null or _plain(twin) != want:
				bad.append("%s %d: копия другая" % [kind, d])
			ed.undo()
			if World.machines.has(there.position + Vector2i(2, 2)):
				lost.append("%s %d: отмена не убрала" % [kind, d])
			ed.redo()
			twin = World.machines.get(there.position + Vector2i(2, 2))
			if twin == null or _plain(twin) != want:
				lost.append("%s %d: возврат другой" % [kind, d])
			# Альбом с диска — как после перезапуска игры.
			Sketches._cache_path = ""
			var from_file: Dictionary = Sketches.last()
			if from_file.is_empty() or var_to_str(from_file["machines"]) != var_to_str(Sketches.capture(home)["machines"]):
				lost.append("%s %d: в файле альбома другая" % [kind, d])
			remove_machine(there.position + Vector2i(2, 2))   # иначе отмена следующей вернёт эту
			var s: Dictionary = Sketches.capture(home)
			var twice: Dictionary = Sketches.mirrored(Sketches.mirrored(s))
			if var_to_str(twice["machines"]) != var_to_str(s["machines"]):
				bad.append("%s %d: два зеркала — не то же самое" % [kind, d])
			poses += 1
		remove_machine(a)
	ok("каждая постройка палитры во всех положениях: копия такая же, два зеркала возвращают её как была",
			bad.is_empty() and kinds >= 40, "построек %d, положений %d; %s" % [kinds, poses,
			"; ".join(PackedStringArray(bad.slice(0, 6)))])
	ok("…отмена убирает её, возврат ставит такой же, альбом с диска помнит точно", lost.is_empty(),
			"; ".join(PackedStringArray(lost.slice(0, 6))))
	ok("у каждой постройки с особым числом положений известно, поворачивает её зеркало или нет",
			unknown.is_empty(), ", ".join(PackedStringArray(unknown)))
	_ground()


func _settings_and_sides() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	var home: Rect2i = Rect2i(a - Vector2i(2, 2), Vector2i(5, 3))
	var moved: Array = []
	for kind in SETTINGS:
		var steps: int = put_machine(kind, a, 0).turn_steps
		for d in steps:
			put_machine(kind, a, d)
			var there: Rect2i = _copy(home, org + Vector2i(44, 10), true)
			var twin = World.machines.get(there.position + Vector2i(2, 2))
			if twin == null or int(twin.dir) != d:
				moved.append("%s: %d → %s" % [kind, d, str(twin.dir) if twin != null else "нет"])
	ok("«⇆» не трогает настройки: ноту, режим датчика, счёт, задержку, мигалку, груз, прокат", moved.is_empty(),
			"; ".join(PackedStringArray(moved.slice(0, 8))))
	var stuck: Array = []
	for kind in TWO_SIDES:
		for d in 2:
			put_machine(kind, a, d)
			var there: Rect2i = _copy(home, org + Vector2i(44, 10), true)
			var twin = World.machines.get(there.position + Vector2i(2, 2))
			if twin == null or int(twin.dir) != 1 - d:
				stuck.append("%s: %d → %s" % [kind, d, str(twin.dir) if twin != null else "нет"])
	ok("«⇆» разворачивает ворота, баскетбольное кольцо и пульт заводного котика", stuck.is_empty(),
			"; ".join(PackedStringArray(stuck)))
	# Зеркало: луч, отражённый зеркальным зеркалом, — отражение луча.
	var bent: Array = []
	for d in 8:
		var plain: Mirror = put_machine("Mirror", a, d) as Mirror
		var there: Rect2i = _copy(home, org + Vector2i(44, 10), true)
		var twin: Mirror = World.machines.get(there.position + Vector2i(2, 2)) as Mirror
		for way in 8:
			var out: int = int(plain.beam_pass(way, Beams.R)[0][0])
			if twin == null or int(twin.beam_pass(Sketches.MIRROR_DIR[way], Beams.R)[0][0]) != Sketches.MIRROR_DIR[out]:
				bent.append("%d/%d" % [d, way])
	ok("«⇆» и зеркало: «/» становится «\\», пологое — пологим; луч уходит отражённо с любой стороны", bent.is_empty(),
			"не туда: %d из 64" % bent.size())
	# Рамка вставки: стрелка у копии — отражение стрелки, черта стекла наклонена в другую сторону.
	var wrong: Array = []
	for kind in Sketches.LOOKS_ASIDE + ["Press", "Goal", "Hoop", "Clockwork"]:
		var known: MachineBase = put_machine(kind, a, 0)
		if known == null:
			wrong.append("%s — такой постройки нет" % kind)
			continue
		for d in known.turn_steps:
			var here: Vector2 = Sketches.look({"kind": kind, "dir": d})
			var there: Vector2 = Sketches.look({"kind": kind, "dir": Sketches.mirror_dir(kind, d)})
			if here == Vector2.ZERO or not there.is_equal_approx(Vector2(-here.x, here.y)):
				wrong.append("%s %d" % [kind, d])
	for d in 8:
		if signf(Sketches.glass_of(d).y) == signf(Sketches.glass_of(Sketches.mirror_dir("Mirror", d)).y):
			wrong.append("Mirror %d" % d)
	ok("у наброска под курсором видно, куда встанет постройка: стрелка с «⇆» смотрит в другую сторону", wrong.is_empty()
			and Sketches.look({"kind": "Piano", "dir": 1}) == Vector2.ZERO, ", ".join(PackedStringArray(wrong)))
	_ground()


func _ramps() -> void:
	var a: Vector2i = org + Vector2i(6, 12)
	World.set_tile(a.x, a.y, IDs.T.SNOW_RAMP_R)
	World.set_tile(a.x + 1, a.y, IDs.T.SNOW)
	World.set_tile(a.x + 2, a.y, IDs.T.SNOW)
	World.set_tile(a.x + 3, a.y, IDs.T.SNOW_RAMP_L)
	World.set_tile(a.x + 1, a.y - 1, IDs.T.SNOW_RAMP_R)
	var there: Rect2i = _copy(Rect2i(a - Vector2i(0, 1), Vector2i(4, 2)), org + Vector2i(44, 10), true)
	var p: Vector2i = there.position
	ok("«⇆» и снежная горка: склоны смотрят в другую сторону", World.get_tile_v(p + Vector2i(0, 1)) == IDs.T.SNOW_RAMP_R
			and World.get_tile_v(p + Vector2i(3, 1)) == IDs.T.SNOW_RAMP_L
			and World.get_tile_v(p + Vector2i(2, 0)) == IDs.T.SNOW_RAMP_L)
	_ground()


func _neuron() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	var m: Neuron = put_machine("Neuron", a, 0) as Neuron
	for side in 4:
		m.weights[side] = [0, 1, 2, 3][side]
	var there: Rect2i = _copy(Rect2i(a - Vector2i(2, 2), Vector2i(5, 3)), org + Vector2i(44, 10), true)
	var twin: Neuron = World.machines.get(there.position + Vector2i(2, 2)) as Neuron
	ok("«⇆» и нейрон: носик влево, вес левой грани стал весом правой, верх и низ прежние", twin != null and twin.dir == 2
			and Array(twin.weights) == [2, 1, 0, 3], str(Array(twin.weights)) if twin != null else "нет")
	_ground()


# ------------------------------------------------------------------ СХЕМЫ КАТАЛОГА

## Клетки рамки a, где луч не такой, как в зеркальной клетке рамки b.
func _light_diff(a: Rect2i, b: Rect2i) -> int:
	var n: int = 0
	for y in a.size.y:
		for x in a.size.x:
			var c: Vector2i = a.position + Vector2i(x, y)
			if World.beams.color_at(c) != World.beams.color_at(_across(c, a, b)):
				n += 1
	return n


## Сколько клеток рамки a освещено лучом.
func _lit(a: Rect2i) -> int:
	var n: int = 0
	for y in a.size.y:
		for x in a.size.x:
			n += 1 if World.beams.color_at(a.position + Vector2i(x, y)) != 0 else 0
	return n


func _doors_diff(a: Rect2i, b: Rect2i) -> int:
	var n: int = 0
	for y in a.size.y:
		for x in a.size.x:
			var c: Vector2i = a.position + Vector2i(x, y)
			if World.get_tile_v(c) != World.get_tile_v(_across(c, a, b)):
				n += 1
	return n


func _schemes() -> void:
	var bad: Array = []
	var checked: int = 0
	var lit: int = 0
	var dark: Array = []
	for s in SchemeLibrary.all():
		var has_prism: bool = false
		for c in s["cells"]:
			has_prism = has_prism or String(c[2]) == "Prism"
		var size: Vector2i = SchemeLibrary.size_of(s)
		if has_prism or size.x > 28 or size.y > 16:
			continue
		_ground()
		var a: Rect2i = Rect2i(org + Vector2i(2, 2), size)
		SchemeLibrary.build(s, a.position)
		var b: Rect2i = _copy(a, org + Vector2i(35, 2), true)
		await wait(0.5)
		checked += 1
		var why: Array = []
		var glow: int = _lit(a)
		if _light_diff(a, b) > 0 or _doors_diff(a, b) > 0:
			why.append("сразу: лучей %d, дверей %d" % [_light_diff(a, b), _doors_diff(a, b)])
		# Все рычаги включены у обеих.
		for m in World.machines.values():
			if m is Lever and (a.has_point(m.cell) or b.has_point(m.cell)):
				(m as Lever).set_on(true)
		World.beams.mark_dirty()
		await wait(0.6)
		glow += _lit(a)
		lit += 1 if glow > 0 else 0
		if glow == 0:
			dark.append(String(s["title"]))
		if _light_diff(a, b) > 0 or _doors_diff(a, b) > 0:
			why.append("рычаги: лучей %d, дверей %d" % [_light_diff(a, b), _doors_diff(a, b)])
		if not why.is_empty():
			bad.append("«%s» %s" % [String(s["title"]), ", ".join(PackedStringArray(why))])
	ok("схемы каталога зеркально («⇆») светят и открывают двери так же", bad.is_empty() and checked >= 15 and lit >= 12,
			"схем %d, со светом %d (без него: %s); %s" % [checked, lit, ", ".join(PackedStringArray(dark)),
			"; ".join(PackedStringArray(bad))])
	_ground()


# ------------------------------------------------------------------ ЗАВОДНОЙ КОТИК, КОРМУШКА, ПРИЗМА

func _clockwork() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	for x in 28:
		World.set_tile(org.x + 2 + x, a.y + 1, IDs.T.STONE)
		World.set_tile(org.x + 36 + x, a.y + 1, IDs.T.STONE)
	var m: ClockworkConsole = put_machine("Clockwork", a, 0) as ClockworkConsole
	m.set_tape([ClockworkConsole.Cmd.STEP, ClockworkConsole.Cmd.PAINT, ClockworkConsole.Cmd.STEP])
	m.run()
	await wait_until(func() -> bool: return m.state == ClockworkConsole.St.DONE, 12.0)
	var b: Rect2i = _copy(Rect2i(a - Vector2i(4, 2), Vector2i(9, 4)), org + Vector2i(44, 10), true)
	var twin: ClockworkConsole = World.machines.get(b.position + Vector2i(4, 2)) as ClockworkConsole
	var stood: Vector2i = twin.cat if twin != null else Vector2i.ZERO
	var paint: Array = Array(twin.paint) if twin != null else []
	var face: int = twin.face if twin != null else 0
	ok("«⇆» и заводной котик: стоит с другой стороны пульта, смотрит влево, краска — под ним же",
			m.cat.x > 0 and stood == Vector2i(-m.cat.x, m.cat.y) and face == -1 and paint.size() == m.paint.size()
			and not paint.is_empty() and paint[0] == Vector2i(-m.paint[0].x, m.paint[0].y),
			"было %s, стало %s, смотрит %d, краска %s" % [str(m.cat), str(stood), face, str(paint)])
	if twin != null:
		twin.stop()
		twin.run()
		await wait_until(func() -> bool: return twin.state == ClockworkConsole.St.DONE, 12.0)
		ok("…и ту же ленту проходит влево", twin.state == ClockworkConsole.St.DONE and twin.cat.x < 0, "котик в %s" % str(twin.cat))
	_ground()


func _feeder() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	put_machine("Chest", a, 0)
	var f: WormFeeder = put_machine("WormFeeder", a + Vector2i(2, 0), 0) as WormFeeder
	f.fed_from(a)
	var plain: Rect2i = _copy(Rect2i(a, Vector2i(3, 1)), org + Vector2i(40, 12), false)
	var t1: WormFeeder = World.machines.get(plain.position + Vector2i(2, 0)) as WormFeeder
	var flip: Rect2i = _copy(Rect2i(a, Vector2i(3, 1)), org + Vector2i(50, 12), true)
	var t2: WormFeeder = World.machines.get(flip.position) as WormFeeder
	var alone: Rect2i = _copy(Rect2i(a + Vector2i(1, 0), Vector2i(2, 1)), org + Vector2i(56, 12), false)
	var t3: WormFeeder = World.machines.get(alone.position + Vector2i(1, 0)) as WormFeeder
	ok("кормушка из наброска берёт из сундука наброска, а без него — ни из какого", f.supply_chest() == World.machines[a]
			and t1 != null and t1.supply_chest() == World.machines.get(plain.position)
			and t2 != null and t2.supply_chest() == World.machines.get(flip.position + Vector2i(2, 0))
			and t3 != null and t3.supply_chest() == null)
	_ground()


## Продавец и носильщик — живые котики: в наброске их нет, у копии место свободно.
func _hired() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	var stall: Stall = put_machine("Stall", a, 0) as Stall
	stall.seller.worker = 3
	stall.side = 1
	var box: OrderBox = put_machine("OrderBox", a + Vector2i(3, 0), 0) as OrderBox
	box.carrier.worker = 4
	box.want_id[0] = IDs.I.GLASS
	box.want_n[0] = 5
	var r: Rect2i = Rect2i(a - Vector2i(1, 2), Vector2i(6, 3))
	var plain: Rect2i = _copy(r, org + Vector2i(40, 10), false)
	var stall2: Stall = World.machines.get(plain.position + Vector2i(1, 2)) as Stall
	var box2: OrderBox = World.machines.get(plain.position + Vector2i(4, 2)) as OrderBox
	ok("продавец и носильщик в наброске не раздваиваются: у копии место свободно, список заказов — тот же",
			stall2 != null and stall2.seller.worker == 0 and box2 != null and box2.carrier.worker == 0
			and box2.want_id[0] == IDs.I.GLASS and box2.want_n[0] == 5
			and stall.seller.worker == 3 and box.carrier.worker == 4)
	var flip: Rect2i = _copy(r, org + Vector2i(50, 10), true)
	var stall3: Stall = World.machines.get(flip.position + Vector2i(4, 2)) as Stall
	ok("«⇆» и прилавок: очередь стоит с другой стороны", stall2 != null and stall2.side == 1
			and stall3 != null and stall3.side == -1)
	_ground()


func _prism() -> void:
	var a: Vector2i = org + Vector2i(8, 12)
	put_machine("Lever", a, 0)
	ed.pick(EditorPalette.sketch(Sketches.add(Sketches.capture(Rect2i(a, Vector2i(3, 1))))))
	ed.flip_sketch()
	var quiet: bool = not note_has("Призма")
	ed.flip_sketch()
	put_machine("Prism", a + Vector2i(1, 0), 0)
	ed.pick(EditorPalette.sketch(Sketches.add(Sketches.capture(Rect2i(a, Vector2i(3, 1))))))
	ed.flip_sketch()
	ok("«⇆» у наброска с призмой предупреждает про зелёный и синий; без призмы молчит", quiet and note_has("Призма"))
	ed.flip_sketch()
	_ground()
