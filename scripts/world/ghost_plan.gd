class_name GhostPlan
extends Node2D
## Призрак схемы (docs/logic.md, тетрадь схем): «построить по схеме». Схема из тетради
## встаёт полупрозрачными блоками рядом с котиком — что куда ставить. Поставил нужный
## блок в призрак — он сам поворачивается и настраивается, как на схеме (нота пианино,
## режим заслонки, цвет огонька, задержка…), и призрак в этой клетке гаснет. Все клетки
## готовы — «Схема собрана!» и салют.
##
## Призрак — свой у каждого игрока (рисуется только у него). Настройку блока делает тот,
## кто считает машины: в одиночной и у хоста — сразу, клиент просит хоста командой
## InvOp.SETUP (клетка, направление, режим).
##
## Схема — словарь тетради (SchemeBook): cells — [x, y, предмет, подпись, направление,
## режим]; y вниз, нижний ряд — пол, на котором стоит котик. У нейрона режим — его веса
## и порог (Neuron.pack): схема уносит выученный нейрон.

## Предметы, которые ставятся тайлом (дверь на луче), — и тайлы, которые считаются готовыми.
const TILE_ITEMS: Dictionary = {IDs.I.LIGHT_DOOR: [IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR_OPEN]}
## Постройки логики, которые тетрадь запоминает («Запомнить мою схему»).
const LOGIC_KINDS: Array[String] = ["Ember", "Lever", "Button", "Shutter", "ColorGlass", "Plate", "Sensor",
		"SignalLamp", "Piano", "Launcher", "Latch", "Delay", "Blinker", "Dispenser", "Mirror", "Mixer", "Prism",
		"Chest", "Burner", "Collector", "Neuron"]
## Сколько клеток вокруг котика запоминает «Запомнить мою схему» (влево-вправо, вверх, вниз).
const CAPTURE_HALF_W: int = 12
const CAPTURE_UP: int = 10
const CAPTURE_DOWN: int = 2
const CAPTURE_MAX: int = 64
const CHECK_SEC: float = 0.15
const DONE_LINGER: float = 1.6

## Текущий призрак этого процесса (один на игрока).
static var active: GhostPlan = null
## Сколько схем собрано по призраку (проверки).
static var completed: int = 0

var title: String = ""
## Клетки: {c, item, kind, tiles, dir, mode, done}.
var cells: Array = []
var _check_t: float = 0.0
var _pulse: float = 0.0
var _done_t: float = -1.0


## Поставить призрак схемы s так, чтобы её левый нижний угол был в клетке anchor
## (нижний ряд схемы — ряд anchor). Старый призрак убирается.
static func start(s: Dictionary, anchor: Vector2i) -> GhostPlan:
	stop()
	var g: GhostPlan = GhostPlan.new()
	g.title = String(s.get("title", "Схема"))
	var rows: int = 1
	for c in s.get("cells", []):
		rows = maxi(rows, int(c[1]) + 1)
	for c in s.get("cells", []):
		var item: int = int(c[2])
		var kind: String = kind_of(item)
		if kind == "" and not TILE_ITEMS.has(item):
			continue   # угощение и прочее, что не ставится (яблоко в «Автомате»)
		g.cells.append({"c": anchor + Vector2i(int(c[0]), int(c[1]) - (rows - 1)), "item": item, "kind": kind,
				"dir": int(c[4]) if c.size() > 4 else -1, "mode": int(c[5]) if c.size() > 5 else -1, "done": false})
	g.z_index = 40
	World.add_world_node(g)
	active = g
	g._check()
	return g


## Где встанет призрак: перед котиком, в ту сторону, куда он смотрит, на его полу.
static func anchor_for(p, s: Dictionary) -> Vector2i:
	var cols: int = 1
	for c in s.get("cells", []):
		cols = maxi(cols, int(c[0]) + 1)
	var feet: Vector2i = World.world_to_cell(p.global_position + Vector2(0.0, Player.SIZE.y * 0.5 - 2.0))
	var facing: int = int(p.get("facing")) if p.get("facing") != null else 1
	if facing >= 0:
		return Vector2i(feet.x + 2, feet.y)
	return Vector2i(feet.x - 2 - (cols - 1), feet.y)


static func stop() -> void:
	if active != null and is_instance_valid(active):
		active.queue_free()
	active = null


## Вид постройки предмета ("" — ставится не постройкой).
static func kind_of(item: int) -> String:
	var place: String = DB.item_place(item)
	return place.substr(8) if place.begins_with("machine:") else ""


## Сколько клеток заняты не тем (порода или другая постройка) — их сначала освободить.
func blocked() -> int:
	var n: int = 0
	for e in cells:
		if not bool(e["done"]) and _blocked(e):
			n += 1
	return n


func _blocked(e: Dictionary) -> bool:
	var c: Vector2i = e["c"]
	if World.machines.has(c):
		return String(World.machines[c].kind) != String(e["kind"])
	return World.get_tile(c.x, c.y) != IDs.T.AIR and not TILE_ITEMS.has(int(e["item"]))


## Сколько клеток ещё ждут блока.
func pending() -> int:
	var n: int = 0
	for e in cells:
		if not bool(e["done"]):
			n += 1
	return n


func _process(delta: float) -> void:
	_pulse += delta
	if _done_t >= 0.0:
		_done_t += delta
		if _done_t > DONE_LINGER:
			if active == self:
				active = null
			queue_free()
		queue_redraw()
		return
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = CHECK_SEC
		_check()
	queue_redraw()


## Клетки, где уже стоит нужное: настроить (один раз) и погасить. Все — праздник.
func _check() -> void:
	for e in cells:
		if bool(e["done"]):
			continue
		var c: Vector2i = e["c"]
		var ok: bool = false
		if TILE_ITEMS.has(int(e["item"])):
			ok = (TILE_ITEMS[int(e["item"])] as Array).has(World.get_tile(c.x, c.y))
		else:
			var m = World.machines.get(c)
			ok = m != null and is_instance_valid(m) and String(m.kind) == String(e["kind"])
			if ok and (int(e["dir"]) >= 0 or int(e["mode"]) >= 0):
				setup_cell(c, int(e["dir"]), int(e["mode"]))
		if ok:
			e["done"] = true
			UI.flash_ring(World.cell_to_world(c), Color(0.6, 1.0, 0.7))
	if pending() == 0 and not cells.is_empty() and _done_t < 0.0:
		_done_t = 0.0
		completed += 1
		Game.notify("Схема «%s» собрана! Включай и пробуй." % title, Color(0.6, 1.0, 0.7))
		Sfx.play("fanfare", -6.0)
		var at: Vector2 = World.cell_to_world(cells[0]["c"]) + Vector2(0.0, -48.0)
		if UI.fireworks != null and is_instance_valid(UI.fireworks):
			UI.fireworks.burst(at, randi() & 0xFF)


## Настроить постройку в клетке c как на схеме: направление dir и режим mode (−1 — не
## трогать). Одиночная и хост — сразу; клиент просит хоста (InvOp.SETUP).
static func setup_cell(c: Vector2i, dir: int, mode: int) -> void:
	if Net.is_authority():
		configure(World.machines.get(c), dir, mode)
		return
	# Выученный нейрон: режим — веса и порог (Neuron.pack), в байт SETUP они не влезают.
	# Направление — командой SETUP, веса и порог — теми же командами, что шлёт окно нейрона.
	var trained: bool = mode >= Neuron.PACKED and World.machines.get(c) is Neuron
	InvOps.send(NetCodec.InvOp.SETUP, {"cell": NetCodec.cell_idx(c), "dir": dir & 0xFF,
			"mode": 0xFF if trained else mode & 0xFF})
	if not trained:
		return
	var got: Array = Neuron.unpacked(mode)
	for side in 4:
		InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(c), "act": Neuron.ACT_WEIGHT,
				"arg": Neuron.weight_arg(side, int(got[0][side]))})
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(c), "act": Neuron.ACT_THRESHOLD,
			"arg": int(got[1]) - Neuron.T_MIN})


## Хост и одиночная: направление и режим постройки (заслонка — «ДА»/«НЕ», огонёк и
## стекло — цвет). Чужие значения не принимаются.
static func configure(m, dir: int, mode: int) -> void:
	if m == null or not is_instance_valid(m) or not (m is MachineBase):
		return
	var mb: MachineBase = m
	if dir >= 0 and dir < 0xFF and mb.can_turn:
		var n: int = mb.turn_steps if mb.turn_steps > 1 else 4
		var d: int = posmod(dir, n)
		if d != mb.dir:
			mb.dir = d
			mb._on_turned()
			mb.queue_redraw()
	if mb is Neuron and mode >= Neuron.PACKED:
		(mb as Neuron).unpack(mode)   # выученный нейрон из схемы: веса и порог
		return
	if mode < 0 or mode >= 0xFF:
		return
	if mb is Shutter:
		(mb as Shutter).set_mode(mode)
	elif mb is Ember and Ember.COLORS.has(mode):
		(mb as Ember).set_color(mode)
	elif mb is ColorGlass and mode >= 1 and mode <= 7:
		(mb as ColorGlass).set_filter(mode)


## «Запомнить мою схему»: постройки логики и двери на луче вокруг клетки center —
## схема тетради (клетки от левого верхнего угла, направления и режимы, лучи).
## {} — рядом ничего нет.
static func capture(center: Vector2i, by: String) -> Dictionary:
	var found: Array = []
	var lo: Vector2i = Vector2i(1 << 20, 1 << 20)
	var hi: Vector2i = Vector2i(-1, -1)
	for y in range(center.y - CAPTURE_UP, center.y + CAPTURE_DOWN + 1):
		for x in range(center.x - CAPTURE_HALF_W, center.x + CAPTURE_HALF_W + 1):
			if not World.in_bounds(x, y) or found.size() >= CAPTURE_MAX:
				continue
			var c: Vector2i = Vector2i(x, y)
			var m = World.machines.get(c)
			var row: Array = []
			if m != null and is_instance_valid(m) and LOGIC_KINDS.has(String(m.kind)):
				var item: int = MachineBase.machine_item_id(String(m.kind))
				if item == IDs.I.NONE:
					continue
				row = [x, y, item, label_of(m), int(m.dir) if m.can_turn else -1, mode_of(m)]
			else:
				var t: int = World.get_tile(x, y)
				if t == IDs.T.LIGHT_DOOR or t == IDs.T.LIGHT_DOOR_OPEN:
					row = [x, y, IDs.I.LIGHT_DOOR, "", -1, -1]
			if row.is_empty():
				continue
			found.append(row)
			lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
			hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if found.is_empty():
		return {}
	for row in found:
		row[0] = int(row[0]) - lo.x
		row[1] = int(row[1]) - lo.y
	var beams: Array = []
	if World.beams != null:
		for sg in World.beams.segments:
			var a: Vector2i = sg["from"]
			var b: Vector2i = sg["to"]
			# Луч, что начинается в схеме и уходит за неё, — до края схемы.
			if not _inside(a, lo, hi):
				continue
			b = Vector2i(clampi(b.x, lo.x, hi.x), clampi(b.y, lo.y, hi.y))
			if a != b:
				beams.append([a.x - lo.x, a.y - lo.y, b.x - lo.x, b.y - lo.y, int(sg["color"]) & 7])
				if beams.size() >= 24:
					break
	return {"title": "", "line": "Схема котика %s: %d блоков." % [by, found.size()], "cells": found,
			"beams": beams, "by": by,
			"steps": ["Поставь блоки в призраки — они сами повернутся и настроятся.",
				"Огоньку нужен уголь или солнце.", "Нажми, включи, наступи — и смотри, что будет."]}


static func _inside(c: Vector2i, lo: Vector2i, hi: Vector2i) -> bool:
	return c.x >= lo.x and c.y >= lo.y and c.x <= hi.x and c.y <= hi.y


## Подпись клетки в тетради: режим заслонки, нота, задержка, режим датчика.
static func label_of(m) -> String:
	if m is Shutter:
		return "ДА" if (m as Shutter).mode == Shutter.MODE_YES else "НЕ"
	if m is MeowPiano:
		return MeowPiano.NOTES[posmod(int(m.dir), MeowPiano.NOTES.size())]
	if m is BeamDelay:
		return (m as BeamDelay).seconds_text()
	if m is BeamBlinker:
		return (m as BeamBlinker).seconds_text()
	if m is BeamSensor:
		return ["ДЕНЬ", "НОЧЬ", "ВРАГ"][posmod(int(m.dir), 3)]
	if m is Neuron:
		return "≥%d" % (m as Neuron).threshold   # порог: сколько «за» нужно, чтобы загореться
	return ""


static func mode_of(m) -> int:
	if m is Shutter:
		return (m as Shutter).mode
	if m is Ember:
		return (m as Ember).color
	if m is ColorGlass:
		return (m as ColorGlass).filter
	if m is Neuron:
		return (m as Neuron).packed()
	return -1


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var a: float = 0.45 + 0.15 * sin(_pulse * 4.0)
	var fade: float = 1.0 if _done_t < 0.0 else clampf(1.0 - _done_t / DONE_LINGER, 0.0, 1.0)
	for e in cells:
		if bool(e["done"]):
			continue
		var c: Vector2i = e["c"]
		var at: Vector2 = World.cell_to_world(c)
		var r: Rect2 = Rect2(at - Vector2(8.0, 8.0), Vector2(16.0, 16.0))
		var blocked: bool = _blocked(e)
		var edge: Color = Color(1.0, 0.45, 0.4, 0.9) if blocked else Color(0.7, 0.95, 1.0, a + 0.25)
		draw_rect(r, Color(0.6, 0.85, 1.0, 0.12 * fade))
		var tex: Texture2D = DB.item_texture(int(e["item"]))
		if tex != null:
			draw_texture_rect(tex, r.grow(-2.0), false, Color(1, 1, 1, a * fade))
		# Пунктирная рамка: по 3 px через 2.
		for k in 4:
			var x0: float = r.position.x + float(k) * 4.0
			draw_rect(Rect2(x0, r.position.y, 2.0, 1.0), edge)
			draw_rect(Rect2(x0, r.end.y - 1.0, 2.0, 1.0), edge)
			var y0: float = r.position.y + float(k) * 4.0
			draw_rect(Rect2(r.position.x, y0, 1.0, 2.0), edge)
			draw_rect(Rect2(r.end.x - 1.0, y0, 1.0, 2.0), edge)
		# Стрелка направления для тех, у кого оно — сторона света (огонёк, раздатчик).
		if int(e["dir"]) >= 0 and (e["kind"] == "Ember" or e["kind"] == "Dispenser" or e["kind"] == "Neuron"):
			var dv: Vector2 = Vector2(Beams.DIR[int(e["dir"]) & 3])
			draw_rect(Rect2(at + dv * 6.0 - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color(1.0, 0.86, 0.45, a + 0.3))
	if _done_t < 0.0 and not cells.is_empty():
		var top: Vector2 = World.cell_to_world(cells[0]["c"])
		for e in cells:
			top.y = minf(top.y, World.cell_to_world(e["c"]).y)
		draw_string(font, Vector2(top.x - 8.0, top.y - 14.0), "%s · осталось %d" % [title, pending()],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.8, 0.95, 1.0, 0.9))
