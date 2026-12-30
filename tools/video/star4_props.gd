extends "res://tools/video/star4_ink.gd"
## Реквизит четвёртой части «Звёздного зёрнышка» (docs/video_star_seed_4.md) — только то, чего нет в
## движке: кошачий глаз башни, рупор из стены, дыхание Морского кота, красные цветы-звёзды, брызги и
## пузыри, пелена воспоминания и вспышка. Стены, полы, вода, башня и сад — из блоков игры; здесь только
## приказ wall: он ставит те же блоки задней стеной, за героями.

const EYE_BALL: Array = [Color("#4C6CEC"), Color("#1A34A0"), Color("#0C1A5C")]
const EYE_FIRE: Array = [Color("#FFB05A"), Color("#F23E1E"), Color("#8E1A14"), Color("#4A0C12")]
const LEAF: Array = [Color("#4E8A4A"), Color("#2C5A34"), Color("#173622")]
const FOAM: Array = [Color("#F4FCFF"), Color("#BFE4F4"), Color("#7FC0E0")]
const NIGHT_SKY: Array = [Color("#0B1030"), Color("#101A46"), Color("#17255A"), Color("#1F326E")]
const SUNSET_SKY: Array = [Color("#7A1E1C"), Color("#B8341E"), Color("#E85A26"), Color("#FF9A3E")]

## Задние стены: имя → {"map", "halo", "cells": {клетка: тайл}, "lights": [[x, y, радиус]…], "glow", "tone", "lit"}.
var _walls: Dictionary = {}
## Свет на блоки, как у героев {"light"}: доля ночи, которую с них снимают фонари, — [была, станет, прошло, длится].
var _shine: Array = [0.0, 0.0, 1.0, 1.0]


# ------------------------------------------------------------------ СТЕНА ИЗ БЛОКОВ ИГРЫ

## К приказам выпуска: {"wall": {"layer": имя, "tone": цвет, "lit": горит сам, "fill": [[x0, y0, x1, y1, тайл]…],
## "set": [[x, y, тайл]…], "lights": [[x, y, радиус, лампочка]…] в клетках, "glow": цвет ореола}} — стена из
## блоков за всеми героями, без столкновений. Слои встают друг перед другом по порядку, тайл 0 — проём; false —
## снести всё. "size": [ширина, высота] клетки и "from": [x, y] её угла — та же стена мельче: даль в перспективе.
## {"lamp": доля, "sec": за сколько} — фонари снимают с блоков эту долю ночи: и с мира, и с задних стен.
func order(o: Dictionary) -> void:
	if o.has("wall"):
		_raise_wall(o["wall"])
		return
	if o.has("lamp"):
		var sec: float = float(o.get("sec", 0.0))
		var part: float = clampf(float(o["lamp"]), 0.0, 1.0)
		_shine = [_lit_part() if sec > 0.0 else part, part, 0.0, maxf(0.001, sec)]
		return
	if String(o.get("kind", "")) == "splash":
		actors.erase(find(String(o.get("name", ""))))
	super(o)


func _process(delta: float) -> void:
	super(delta)
	actors.assign(actors.filter(func(a: Actor) -> bool:
		return a.kind != "splash" or a.age < a.v("life", 1.1)))
	_shine[2] = float(_shine[2]) + delta
	var amb: Color = SkyBackdrop.ambient(Game.daylight())
	var part: float = _lit_part()
	var by: Color = Color(lerpf(1.0, 1.0 / amb.r, part), lerpf(1.0, 1.0 / amb.g, part), lerpf(1.0, 1.0 / amb.b, part))
	World.tilemap.modulate = by
	for wall in _walls.values():
		(wall["map"] as CanvasItem).modulate = wall["tone"] if wall["lit"] else (wall["tone"] as Color) * by


func _lit_part() -> float:
	return lerpf(float(_shine[0]), float(_shine[1]), _ease(clampf(float(_shine[2]) / float(_shine[3]), 0.0, 1.0)))


func _raise_wall(w) -> void:
	if w is bool:
		for one in _walls.values():
			(one["map"] as Node).queue_free()
			(one["halo"] as Node).queue_free()
		_walls.clear()
		return
	var key: String = String(w.get("layer", "стена"))
	if not _walls.has(key):
		_walls[key] = _new_wall(key)
	var wall: Dictionary = _walls[key]
	var map: TileMapLayer = wall["map"]
	wall["lit"] = bool(w.get("lit", wall["lit"]))
	var em: Node = get_tree().get_first_node_in_group("emission")
	if em != null:
		map.material = em.get("glow_material" if wall["lit"] else "tile_material")
		(wall["halo"] as CanvasItem).material = em.get("glow_material")
	wall["tone"] = Color(String(w["tone"])) if w.has("tone") else wall["tone"]
	wall["glow"] = Color(String(w["glow"])) if w.has("glow") else wall["glow"]
	wall["lights"] = w.get("lights", wall["lights"])
	if w.has("size"):
		var corner: Vector2 = Vector2(float(w["from"][0]), float(w["from"][1]))
		map.scale = Vector2(float(w["size"][0]), float(w["size"][1]))
		map.position = corner * 16.0
		wall["from"] = Vector2i(corner)
	var cells: Dictionary = wall["cells"]
	var fresh: Dictionary = {}
	for f in w.get("fill", []):
		for y in range(int(f[1]), int(f[3]) + 1):
			for x in range(int(f[0]), int(f[2]) + 1):
				cells[Vector2i(x, y)] = int(f[4])
				fresh[Vector2i(x, y)] = true
	for s in w.get("set", []):
		cells[Vector2i(int(s[0]), int(s[1]))] = int(s[2])
		fresh[Vector2i(int(s[0]), int(s[1]))] = true
	for spot in fresh.keys():
		for side in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			fresh[spot + side] = true
	for spot in fresh:
		_put_block(map, cells, spot, wall["from"])
	(wall["halo"] as CanvasItem).queue_redraw()


func _new_wall(key: String) -> Dictionary:
	var map: TileMapLayer = TileMapLayer.new()
	map.tile_set = World.tilemap.tile_set
	map.collision_enabled = false
	var halo: Node2D = Node2D.new()
	halo.draw.connect(_paint_halo.bind(key))
	var place: int = _walls.size() * 2
	for node: CanvasItem in [map, halo]:
		node.z_as_relative = false
		node.z_index = -1
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(node)
		move_child(node, place)
		place += 1
	return {"map": map, "halo": halo, "cells": {}, "lights": [], "glow": Color("#FFB060"), "tone": Color.WHITE, "lit": false,
			"from": Vector2i.ZERO}


## Клетка стены: тот же вариант тайла, что поставил бы мир, — кромки у проёмов, фактура по месту.
func _put_block(map: TileMapLayer, cells: Dictionary, spot: Vector2i, from: Vector2i) -> void:
	var id: int = int(cells.get(spot, IDs.T.AIR))
	if id == IDs.T.AIR:
		map.erase_cell(spot)
		return
	var mask: int = 0
	var bit: int = 1
	for side in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		if int(cells.get(spot + side, IDs.T.AIR)) == IDs.T.AIR:
			mask |= bit
		bit <<= 1
	var alt: int = ((spot.x * 374761393 + spot.y * 668265263) >> 15) & (DB.TEX_ALTS - 1)
	map.set_cell(spot, 0, DB.atlas_var[id * DB.VARIANTS + DB.variant_index(World.biome_at(from.x + spot.x, from.y + spot.y), alt, mask)])


## Свет вокруг окон задней стены: ступени от краёв к середине; у лампочки — ещё и сама она.
func _paint_halo(key: String) -> void:
	if not PixelCanvas.can_draw() or not _walls.has(key):
		return
	var wall: Dictionary = _walls[key]
	for one in wall["lights"]:
		for k in 5:
			var r: float = float(one[2]) * 16.0 * (1.0 - float(k) * 0.17)
			_disc(wall["halo"], Vector2(float(one[0]), float(one[1])) * 16.0, r, r, Color(wall["glow"], 0.055))
		if (one as Array).size() > 3:
			var bulb: float = float(one[3]) * 16.0
			_disc(wall["halo"], Vector2(float(one[0]), float(one[1])) * 16.0, bulb, bulb * 0.6, wall["glow"])
			_disc(wall["halo"], Vector2(float(one[0]), float(one[1])) * 16.0, bulb * 0.6, bulb * 0.34, (wall["glow"] as Color).lightened(0.55))


# ------------------------------------------------------------------ НОЧЬ В ОКНЕ

## Звёздное небо в проёме задней стены: plan — клетки проёма [[x0, y0, x1, y1]…], at — где оно (для порядка),
## many — звёзд на клетку, warm 1 — не ночь, а закат.
func _paint_night(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var frame: Rect2 = _plan_frame(a)
	var tones: Array = NIGHT_SKY if a.v("warm") < 0.5 else SUNSET_SKY
	for r in a.plan:
		for y in range(int(r[1]) * 4, (int(r[3]) + 1) * 4):
			var part: float = (float(y) * 4.0 - frame.position.y) / frame.size.y * float(tones.size())
			cv.draw_rect(Rect2(float(r[0]) * 16.0, float(y) * 4.0, float(int(r[2]) - int(r[0]) + 1) * 16.0, 4.0),
					tones[clampi(int(part), 0, tones.size() - 1)])


func _glow_night(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var frame: Rect2 = _plan_frame(a)
	var cells: float = frame.size.x * frame.size.y / 256.0
	for i in int(cells * a.v("many", 0.9)):
		var spot: Vector2 = (frame.position + frame.size * Vector2(_rnd(i, 3.7), _rnd(i, 8.1))).round()
		var cell: Vector2 = (spot / 16.0).floor()
		if not a.plan.any(func(r) -> bool: return cell.x >= r[0] and cell.x <= r[2] and cell.y >= r[1] and cell.y <= r[3]):
			continue
		var fade: float = (0.45 + 0.55 * _rnd(i, 5.9)) * (0.72 + 0.28 * sin(a.age * (0.8 + _rnd(i, 1.3) * 2.2) + float(i)))
		cv.draw_rect(Rect2(spot, Vector2(1.0, 1.0)), Color(Color("#F4F0FF"), fade))
		if i % 7 == 0:
			_fill(cv, [Rect2(spot + Vector2(-1.0, 0.0), Vector2(3.0, 1.0)), Rect2(spot + Vector2(0.0, -1.0), Vector2(1.0, 3.0))],
					Color(Color("#C8D8FF"), fade * 0.8))


static func _plan_frame(a: Actor) -> Rect2:
	var frame: Rect2 = Rect2()
	for r in a.plan:
		var one: Rect2 = Rect2(float(r[0]) * 16.0, float(r[1]) * 16.0, float(int(r[2]) - int(r[0]) + 1) * 16.0, float(int(r[3]) - int(r[1]) + 1) * 16.0)
		frame = one if not frame.has_area() else frame.merge(one)
	return frame


# ------------------------------------------------------------------ ГЛАЗ БАШНИ

## Кошачий глаз в круглом проёме, башня вокруг — из блоков: at — середина; big 1 — рисунок для наезда.
## gx, gy (−1…1) — куда глядит, lid 0…1 — веко, awake 1 — не моргает.
func _paint_eye(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	if a.v("big") > 0.5:
		cv.draw_texture(_bake("eye_big", Rect2(-76, -66, 152, 134), _eye_big_art), Vector2(-76.0, -66.0))
		_live_eye(cv, a, Vector2.ZERO, 56.0, 50.0, Vector2(34.0, 20.0))
	else:
		cv.draw_texture(_bake("eye", Rect2(-28, -28, 56, 56), _eye_art), Vector2(-28.0, -28.0))
		_live_eye(cv, a, Vector2.ZERO, 20.0, 20.0, Vector2(12.0, 7.0))


func _glow_eye(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	if a.v("big") > 0.5:
		for k in 3:
			_disc(cv, Vector2(a.v("gx") * 23.0, a.v("gy") * 26.0), 24.0 + float(k) * 9.0, 14.0 + float(k) * 7.0,
					Color(Color("#FF4A22"), 0.10 + 0.02 * sin(a.age * 2.0)))
	else:
		_disc(cv, Vector2(a.v("gx") * 7.0, a.v("gy") * 8.0), 11.0, 7.0, Color(Color("#FF5A2A"), 0.26 + 0.04 * sin(a.age * 1.7)))


func _eye_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	c.draw_circle(Vector2.ZERO, 26.0, LILAC[2])
	c.draw_circle(Vector2.ZERO, 24.0, NIGHT_INK)
	_form(s, func(m: PixelCanvas) -> void: m.draw_circle(Vector2.ZERO, 20.0, Color.WHITE), EYE_BALL, NIGHT_INK, 6, 2)


func _eye_big_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	_egg(c, Vector2(0.0, 1.0), 74.0, 64.0, LILAC[2])
	_egg(c, Vector2(1.0, 3.0), 71.0, 61.0, Color("#A48EC8"))
	_egg(c, Vector2.ZERO, 66.0, 57.0, NIGHT_INK)
	_form(s, func(m: PixelCanvas) -> void: _egg(m, Vector2.ZERO, 57.0, 51.0, Color.WHITE), EYE_BALL, NIGHT_INK, 12, 3)
	_patch(s, _bend(_pts([-44, -22, -34, -36, -20, -44, -24, -38, -34, -28, -41, -14])), Color("#7C96FF"), EYE_BALL)


## Живой кошачий глаз на шаре: миндалина уходит за край проёма, когда он закатывается; зрачок — щёлкой.
func _live_eye(cv: CanvasItem, a: Actor, mid: Vector2, rx: float, ry: float, almond: Vector2) -> void:
	var gx: float = clampf(a.v("gx"), -1.0, 1.0)
	var gy: float = clampf(a.v("gy"), -1.0, 1.0)
	var hub: Vector2 = mid + Vector2(gx * rx * 0.42, gy * ry * 0.52)
	var squash: float = 1.0 - 0.45 * absf(gy)
	var lid: float = maxf(a.v("lid"), _blink(a) * 0.9 * (1.0 - a.v("awake")))
	var half: Vector2 = Vector2(almond.x * (1.0 - 0.3 * absf(gx)), maxf(1.0, almond.y * squash * (1.0 - lid)))
	for y in range(int(hub.y - half.y) - 2, int(hub.y + half.y) + 3):
		var ball: float = (float(y) + 0.5 - mid.y) / ry
		if absf(ball) >= 1.0:
			continue
		var edge: float = rx * sqrt(1.0 - ball * ball) - 1.0
		for ring in 3:
			var grow: float = [2.0, 0.0, -half.x * 0.34][ring]
			var t: float = (float(y) + 0.5 - hub.y) / (half.y + minf(grow, 0.0) * half.y / half.x + maxf(grow, 0.0))
			if absf(t) >= 1.0:
				continue
			var wide: float = (half.x + grow) * sqrt(1.0 - absf(t))
			var left: float = roundf(maxf(hub.x - wide, mid.x - edge))
			var right: float = roundf(minf(hub.x + wide, mid.x + edge))
			if right > left:
				cv.draw_rect(Rect2(left, float(y), right - left, 1.0), [EYE_FIRE[2], EYE_FIRE[1], EYE_FIRE[0]][ring])
		var slit: float = roundf(half.x * 0.17 * (1.0 - absf((float(y) + 0.5 - hub.y) / half.y)) + 0.4)
		if slit > 0.0 and absf(float(y) + 0.5 - hub.y) < half.y - 0.5 and hub.x + slit < mid.x + edge and hub.x - slit > mid.x - edge:
			cv.draw_rect(Rect2(roundf(hub.x) - slit, float(y), slit * 2.0, 1.0), EYE_FIRE[3])
	# Блик на шаре: он выпуклый.
	_fill(cv, [Rect2((mid + Vector2(-rx * 0.55, -ry * 0.62)).round(), Vector2(maxf(2.0, roundf(rx * 0.16)), maxf(1.0, roundf(ry * 0.08))))], Color("#C8D8FF"))
	_fill(cv, [Rect2((mid + Vector2(-rx * 0.66, -ry * 0.46)).round(), Vector2(maxf(1.0, roundf(rx * 0.07)), maxf(1.0, roundf(ry * 0.12))))], Color("#8CA8FF"))


# ------------------------------------------------------------------ РУПОР

## Рупор в стене: at — середина. out 0…1 — выехал; turn — поворот белого раструба, ° ; wave — звук.
func _paint_horn(cv: CanvasItem, a: Actor) -> void:
	var out: float = clampf(a.v("out"), 0.0, 1.0)
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	# Пока он в стене, виден только контур плитки.
	if out <= 0.02:
		for line in [Rect2(-24.0, -24.0, 48.0, 2.0), Rect2(-24.0, 22.0, 48.0, 2.0), Rect2(-24.0, -24.0, 2.0, 48.0), Rect2(22.0, -24.0, 2.0, 48.0)]:
			cv.draw_rect(line, Color("#1C1E1C"))
		return
	var by: Vector2 = (Vector2(-12.0, 9.0) * out).round()
	cv.draw_rect(Rect2(-25.0, -25.0, 50.0, 50.0), Color("#141614"))
	cv.draw_colored_polygon(_pts([-20, 26, 26, 26, 30 + by.x * 0.2, 44 * out + 26 * (1.0 - out), -30 + by.x, 44 * out + 26 * (1.0 - out)]), Color(0.0, 0.0, 0.0, 0.35 * out))
	for k in int(absf(by.x)):
		var step: Vector2 = by * float(k) / absf(by.x)
		cv.draw_rect(Rect2((Vector2(-24.0, -24.0) + step).round(), Vector2(48.0, 48.0)), Color("#8E3E14") if k % 4 != 3 else Color("#6A2C0E"))
	cv.draw_texture(_bake("horn", Rect2(-26, -26, 52, 52), _horn_art), Vector2(-26.0, -26.0) + by)
	# Белый раструб: поворачивается, пока говорит.
	var way: Vector2 = Vector2.from_angle(deg_to_rad(a.v("turn"))) * Vector2(5.0, 3.0)
	for k in 5:
		var spot: Vector2 = (by + way * float(k) * 0.32).round()
		var r: float = 2.0 + float(k) * 0.8
		cv.draw_rect(Rect2(spot - Vector2(r, r - 1.0), Vector2(r * 2.0, r * 2.0 - 2.0)), Color("#B8B0B4") if k < 4 else Color("#FFFFFF"))
		cv.draw_rect(Rect2(spot - Vector2(r - 1.0, r), Vector2(r * 2.0 - 2.0, r * 2.0)), Color("#B8B0B4") if k < 4 else Color("#FFFFFF"))
	cv.draw_rect(Rect2((by + way * 1.5).round() - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color("#3A1A10"))


func _glow_horn(cv: CanvasItem, a: Actor) -> void:
	if a.v("wave") <= 0.01:
		return
	_place(cv, a.at + Vector2(-12.0, 9.0) * clampf(a.v("out"), 0.0, 1.0), a.face, a.v("zoom", 1.0))
	for k in 4:
		var life: float = fposmod(a.age * 0.9 + float(k) * 0.25, 1.0)
		_loop(cv, Vector2.ZERO, 26.0 + life * 56.0, 26.0 + life * 56.0, Color(Color("#FFE2B0"), a.v("wave") * 0.55 * (1.0 - life)), 0.0, TAU, 2.0)


func _horn_art(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	c.draw_rect(Rect2(-25, -25, 50, 50), Color("#33120A"))
	# Рамка: оранжевые и белые куски, как у спасательного круга.
	for y in range(-24, 24):
		for x in range(-24, 24):
			var side: int = maxi(absi(x * 2 + 1), absi(y * 2 + 1)) / 2
			if side < 15:
				continue
			var along: int = x if absi(y * 2 + 1) >= absi(x * 2 + 1) else y
			var white: bool = absi(along) > 6 and absi(along) < 15
			var ink: Color = Color("#F4EDE4") if white else Color("#F2742A")
			if side >= 23 or side == 15:
				ink = ink.darkened(0.28)
			elif x + y < -20:
				ink = ink.lightened(0.18)
			c._span(y, x, x, ink)
	# Раструб внутрь: четыре грани к чёрной дырке.
	for ring in 10:
		var r: float = 15.0 - float(ring)
		var fade: float = float(ring) * 0.055
		c.draw_rect(Rect2(-r, -r, r * 2.0, 1.0), Color("#8E3A12").darkened(fade))
		c.draw_rect(Rect2(-r, r - 1.0, r * 2.0, 1.0), Color("#FFA050").darkened(fade))
		c.draw_rect(Rect2(-r, -r, 1.0, r * 2.0), Color("#C8581C").darkened(fade))
		c.draw_rect(Rect2(r - 1.0, -r, 1.0, r * 2.0), Color("#E06A24").darkened(fade))
	c.draw_rect(Rect2(-5, -5, 10, 10), Color("#1A0A08"))


# ------------------------------------------------------------------ ЦВЕТЫ

## Красные цветы-звёзды: at — низ; kindof 0–2 — какой куст.
func _paint_bloom(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at + Vector2(roundf(sin(a.age * 1.1 + a.at.x * 0.2) * 0.8), 0.0), a.face, a.v("zoom", 1.0))
	var n: int = int(a.v("kindof"))
	cv.draw_texture(_bake("bloom_%d" % n, Rect2(-22, -44, 44, 46), _bloom_art.bind(n)), Vector2(-22.0, -44.0))


func _bloom_art(s: Sketch, n: int) -> void:
	var heads: Array = [[[-9, -20, 8], [7, -30, 9], [12, -13, 6]], [[-4, -32, 9], [9, -20, 8], [-13, -14, 6]], [[0, -26, 10], [-12, -18, 7], [13, -22, 7]]][n]
	for one in heads:
		_stroke_free(s, _bend(_pts([one[0] * 0.2, 0, one[0] * 0.5, one[1] * 0.4, one[0], one[1]]), false, 6), LEAF[1], 2.0)
	for i in 7:
		var x: float = (_rnd(i, 3.0 + float(n)) - 0.5) * 30.0
		_body(s, _bend(_pts([x * 0.3, 0, x * 0.7 - 3.0, -7 - _rnd(i, 5.0) * 8.0, x, -12 - _rnd(i, 5.0) * 10.0, x * 0.8 + 3.0, -6])), LEAF, NIGHT_INK, 1, 1)
	for one in heads:
		var mid: Vector2 = Vector2(one[0], one[1])
		var r: float = float(one[2])
		for k in 7:
			var way: Vector2 = Vector2.from_angle(TAU * float(k) / 7.0 + float(one[2]))
			_body(s, PackedVector2Array([mid + way.orthogonal() * r * 0.34, mid + way * r, mid - way.orthogonal() * r * 0.34]),
					[Color("#FF8A5A"), Color("#E83A24"), Color("#A01E1C")], Color("#3A0E14"), 1, 1)
		_form(s, func(c: PixelCanvas) -> void: c.draw_circle(mid, r * 0.42, Color.WHITE), [Color("#FF8A5A"), Color("#E83A24"), Color("#A01E1C")], NO_LINE, 1, 1)
		s.dab(Rect2(mid - Vector2(2, 2), Vector2(3, 3)), Color("#FFD060"))


## Линия по пустому месту: стебли и стволы рисуются раньше тела, _stroke их бы не увидел.
func _stroke_free(s: Sketch, pts: PackedVector2Array, col: Color, thick: float) -> void:
	_raw(s).draw_polyline(pts, col, thick)


# ------------------------------------------------------------------ ГОЛОС К ЗВЁЗДАМ

## Кольца голоса уходят вверх от at, и звёзды, до которых они дошли, загораются. grow 0…1 — как далеко ушёл,
## long — на сколько пикселей, many — сколько звёзд, fade — погасить всё разом; mx, my, mr — планета (доли кадра):
## перед ней звёзд нет.
func _glow_echo(cv: CanvasItem, a: Actor) -> void:
	var grow: float = a.v("grow")
	var long: float = a.v("long", 320.0)
	var fade: float = 1.0 - a.v("fade")
	if grow <= 0.0 or fade <= 0.0:
		return
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var view: Rect2 = _frame()
	var moon: Vector2 = view.position + view.size * Vector2(a.v("mx"), a.v("my")) - a.at
	var front: float = grow * long * 1.3
	for k in 5:
		var r: float = front - float(k) * long * 0.11
		if r > 40.0 and r < long * 1.25:
			_loop(cv, Vector2.ZERO, r, r, Color(Color("#FFD9A0"), 0.42 * fade * (1.0 - r / (long * 1.25))), PI * 1.14, PI * 1.86, 2.0)
	for i in int(a.v("many", 30.0)):
		var far: float = lerpf(0.34, 1.0, _rnd(i, 7.7)) * long
		var since: float = (front - far) / (long * 0.4)
		if since <= 0.0:
			continue
		var spot: Vector2 = (Vector2.from_angle(lerpf(PI * 1.12, PI * 1.88, _rnd(i, 3.3))) * far).round()
		if spot.distance_to(moon) < view.size.y * a.v("mr") + 7.0:
			continue
		var lit: float = fade * (0.55 + 0.45 * maxf(0.0, 1.0 - since)) * (0.8 + 0.2 * sin(a.age * 5.0 + float(i)))
		var arm: float = roundf(2.0 + 4.0 * maxf(0.0, 1.0 - since) + _rnd(i, 1.9) * 2.0)
		_disc(cv, spot + Vector2(0.5, 0.5), arm + 2.0, arm + 2.0, Color(Color("#FFE8B8"), 0.14 * lit))
		_fill(cv, [Rect2(spot - Vector2(arm, 0.0), Vector2(arm * 2.0 + 1.0, 1.0)), Rect2(spot - Vector2(0.0, arm), Vector2(1.0, arm * 2.0 + 1.0))],
				Color(Color("#FFE8B8"), 0.7 * lit))
		_fill(cv, [Rect2(spot - Vector2(1.0, 1.0), Vector2(3.0, 3.0))], Color(Color("#FFFFFF"), lit))


# ------------------------------------------------------------------ ДЫХАНИЕ

## Лилово-розовое облачко: at — откуда выдыхают, aim — куда, °; long — как далеко, grow 0…1.
func _paint_breath(cv: CanvasItem, a: Actor) -> void:
	var grow: float = clampf(a.v("grow"), 0.0, 1.0)
	if grow <= 0.0:
		return
	var way: Vector2 = Vector2.from_angle(deg_to_rad(a.v("aim", 180.0)))
	var long: float = a.v("long", 80.0)
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	for i in 44:
		var t: float = float(i) / 43.0
		if t > grow:
			break
		var far: float = pow(t, 0.8) * long
		var off: float = (_rnd(i, 2.4) - 0.5) * far * 0.62 + sin(a.age * 2.2 + float(i)) * 1.5
		var p: Vector2 = (way * far + way.orthogonal() * off).round()
		var r: float = roundf(2.0 + far * 0.13 + _rnd(i, 7.1) * 3.0)
		var fade: float = a.v("lit", 1.0) * (0.72 - 0.35 * t)
		_disc(cv, p, r, r * 0.86, Color([Color("#C89AF0"), Color("#F0A8D8"), Color("#9A78E0"), Color("#F6D4F0")][i % 4], fade))
		_disc(cv, p + Vector2(-r * 0.3, -r * 0.3).round(), r * 0.45, r * 0.4, Color(Color("#FBEAFF"), fade * 0.7))


# ------------------------------------------------------------------ ВОДА

## Брызги: at — где вода расступилась; wide, tall — размах, life — сколько летят. То же имя — заново.
func _paint_splash(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var k: float = a.age / a.v("life", 1.1)
	var wide: float = a.v("wide", 26.0)
	var tall: float = a.v("tall", 34.0)
	for ring in 3:
		var far: float = k * 1.5 - float(ring) * 0.22
		if far > 0.0 and far < 1.0:
			_loop(cv, Vector2(0.0, 1.0), wide * (0.35 + 0.9 * far), 1.0 + 3.0 * far, Color(FOAM[ring], 0.8 * (1.0 - far)))
	for i in int(a.v("many", 26.0)):
		var side: float = (_rnd(i, 1.7) - 0.5) * 2.0
		var t: float = k * (1.05 + 0.5 * _rnd(i, 6.6))
		if t >= 1.0:
			continue
		var high: float = tall * (0.4 + 0.6 * _rnd(i, 4.2)) * (1.0 - 0.5 * absf(side))
		var p: Vector2 = Vector2(side * wide * (0.25 + 0.75 * t), -high * 4.0 * t * (1.0 - t)).round()
		var big: float = 3.0 if i % 5 == 0 else 2.0
		cv.draw_rect(Rect2(p, Vector2(big, big if t > 0.5 else big + 2.0)), FOAM[i % 3])


## Пузыри: at — откуда, many — сколько, wide — разброс, tall — докуда всплывают, drift — как их сносит, px.
func _paint_bubbles(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var wide: float = a.v("wide", 14.0)
	for i in int(a.v("many", 14.0)):
		var life: float = fposmod(a.age * (0.32 + 0.3 * _rnd(i, 3.1)) + _rnd(i, 7.7), 1.0)
		var x: float = (_rnd(i, 2.2) - 0.5) * wide * (0.4 + 0.9 * life) + sin(a.age * 3.0 + float(i) * 1.7) * 1.6
		var p: Vector2 = Vector2(x + a.v("drift") * life, -a.v("tall", 46.0) * life).round()
		var r: float = roundf(1.0 + 3.0 * _rnd(i, 5.2) * minf(1.0, 0.4 + life))
		var fade: float = a.v("lit", 1.0) * minf(1.0, (1.0 - life) * 4.0)
		if r < 2.0:
			cv.draw_rect(Rect2(p, Vector2(2.0, 2.0)), Color(FOAM[1], 0.8 * fade))
			continue
		_disc(cv, p, r, r, Color(FOAM[2], 0.28 * fade))
		_loop(cv, p, r, r, Color(FOAM[1], 0.85 * fade))
		cv.draw_rect(Rect2(p + Vector2(-r * 0.5, -r * 0.6).round(), Vector2(1.0, 1.0)), Color(FOAM[0], fade))


## Волны поверх воды: at — левый край и средний уровень, wide — длина, tall — размах, run — бег, px/с,
## shift — сдвиг, чтобы два ряда не шли в ногу.
func _paint_waves(cv: CanvasItem, a: Actor) -> void:
	var f: Rect2 = _frame()
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var from: float = maxf(a.at.x, floorf(f.position.x / 2.0) * 2.0 - 2.0)
	var to: float = minf(a.at.x + a.v("wide", 640.0), f.end.x + 2.0)
	var tall: float = a.v("tall", 7.0)
	var x: float = from
	while x < to:
		var s: float = x + a.v("shift") + a.age * a.v("run", 40.0)
		var h: float = roundf((sin(s * 0.045) * 0.6 + sin(s * 0.11 + a.age * 2.0) * 0.3 + sin(s * 0.023 - a.age) * 0.5 + 0.7) * tall)
		if h > 0.0:
			cv.draw_rect(Rect2(x, a.at.y - h, 2.0, h), Color(a.v("deep", 0.0) * 0.1 + 0.20, 0.42, 0.66, 0.82))
			cv.draw_rect(Rect2(x, a.at.y - h, 2.0, 2.0), FOAM[0] if h > tall * 1.15 else FOAM[2])
			cv.draw_rect(Rect2(x, a.at.y - h + 2.0, 2.0, 1.0), Color(FOAM[2], 0.7))
		x += 2.0


## Толща воды поверх кадра: lit — густота; косые лучи сверху, края темнее, взвесь; net — солнечные
## зайчики, что бегут по стенам и дну.
func _paint_murk(cv: CanvasItem, a: Actor) -> void:
	var f: Rect2 = _frame()
	var lit: float = a.v("lit", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	cv.draw_rect(f.grow(8.0), Color(Color("#1E6A8E"), 0.20 * lit))
	var edge: float = minf(f.size.x, f.size.y) * 0.24
	for k in 5:
		var by: float = edge * float(k + 1) / 5.0
		var tint: Color = Color(Color("#04142C"), 0.11 * lit)
		cv.draw_rect(Rect2(f.position, Vector2(f.size.x, by * 0.7)), tint)
		cv.draw_rect(Rect2(f.position.x, f.end.y - by, f.size.x, by), tint)
		cv.draw_rect(Rect2(f.position, Vector2(by, f.size.y)), tint)
		cv.draw_rect(Rect2(f.end.x - by, f.position.y, by, f.size.y), tint)
	var ray: float = a.v("ray", 1.0)
	for i in (5 if ray > 0.0 else 0):
		var x: float = f.position.x + f.size.x * (0.06 + 0.2 * float(i) + 0.03 * sin(a.age * 0.6 + float(i) * 2.0))
		var w: float = f.size.x * (0.02 + 0.03 * _rnd(i, 3.3))
		var y: float = 0.0
		while y < f.size.y * 0.8:
			var fade: float = (1.0 - y / (f.size.y * 0.8)) * (0.10 + 0.04 * sin(a.age * 1.3 + float(i)))
			cv.draw_rect(Rect2(roundf(x + y * 0.36), f.position.y + y, roundf(w + y * 0.05), 4.0), Color(Color("#BFF4F0"), fade * lit * ray))
			y += 4.0
	var net: float = a.v("net", 1.0) * lit
	for row in (int(f.size.y / 26.0) + 2 if net > 0.0 else 0):
		var base: float = (floorf(f.position.y / 26.0) + float(row)) * 26.0
		var spot_x: float = floorf(f.position.x / 4.0) * 4.0
		while spot_x < f.end.x:
			var s: float = spot_x * 0.045 + base * 0.09
			var shine: float = sin(s * 1.7 - a.age * 0.7) * sin(s * 0.6 + a.age * 0.5)
			if shine > 0.08:
				cv.draw_rect(Rect2(spot_x, roundf(base + sin(s + a.age * 0.9) * 7.0 + sin(s * 2.3 - a.age * 1.3) * 3.0), 4.0, 1.0),
						Color(Color("#C8FFF4"), 0.30 * shine * net))
			spot_x += 4.0
	for i in 26:
		var spot: Vector2 = Vector2(fposmod(_rnd(i, 8.2) + a.age * a.v("run", 0.0) * 0.01, 1.0), fposmod(_rnd(i, 4.4) - a.age * 0.012, 1.0))
		cv.draw_rect(Rect2((f.position + f.size * spot).round(), Vector2(1.0, 1.0)), Color(FOAM[1], 0.5 * lit))


# ------------------------------------------------------------------ ПОВЕРХ КАДРА

## Звезда вспыхивает крестом и заливает кадр: at — где она, grow 0…1.
func _paint_flash(cv: CanvasItem, a: Actor) -> void:
	var grow: float = a.v("grow")
	if grow <= 0.0:
		return
	var f: Rect2 = _frame()
	var px: float = maxf(1.0, roundf(f.size.x / 320.0))
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE * px)
	var ray: float = roundf(6.0 + 190.0 * grow * grow)
	for k in 5:
		var w: float = roundf((5.0 - float(k)) * (0.6 + 2.6 * grow))
		var long: float = roundf(ray * (0.4 + 0.15 * float(k)))
		_fill(cv, [Rect2(-long, -w * 0.5, long * 2.0, w), Rect2(-w * 0.5, -long, w, long * 2.0)], Color(Color("#C8D4FF"), 0.25 + 0.15 * float(k)))
	for k in 6:
		var r: float = roundf((4.0 + 44.0 * grow) * (1.0 - float(k) * 0.14))
		_disc(cv, Vector2.ZERO, r, r, Color(Color("#DCE4FF"), 0.24))
	_disc(cv, Vector2.ZERO, roundf(1.0 + 12.0 * grow), roundf(1.0 + 12.0 * grow), Color.WHITE)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if grow > 0.55:
		cv.draw_rect(f.grow(8.0), Color(1.0, 1.0, 1.0, clampf((grow - 0.55) / 0.4, 0.0, 1.0)))


## Воспоминание: тёплая пелена, светлые края ступенями и пылинки света.
func _paint_veil(cv: CanvasItem, a: Actor) -> void:
	var f: Rect2 = _frame()
	var lit: float = a.v("lit", 1.0)
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	cv.draw_rect(f.grow(8.0), Color(Color("#FFD9A0"), 0.16 * lit))
	var edge: float = minf(f.size.x, f.size.y) * 0.16
	for k in 6:
		var by: float = edge * float(k + 1) / 6.0
		var tint: Color = Color(Color("#FFF2DC"), 0.17 * lit)
		cv.draw_rect(Rect2(f.position, Vector2(f.size.x, by)), tint)
		cv.draw_rect(Rect2(f.position.x, f.end.y - by, f.size.x, by), tint)
		cv.draw_rect(Rect2(f.position, Vector2(by, f.size.y)), tint)
		cv.draw_rect(Rect2(f.end.x - by, f.position.y, by, f.size.y), tint)
	for i in 24:
		var life: float = fposmod(a.age * (0.06 + 0.05 * _rnd(i, 2.4)) + _rnd(i, 5.5), 1.0)
		var p: Vector2 = Vector2(f.position.x + f.size.x * _rnd(i, 8.2), lerpf(f.end.y, f.position.y, life)).round()
		cv.draw_rect(Rect2(p, Vector2(2.0, 2.0)), Color(Color("#FFF6E0"), 0.8 * lit * sin(life * PI)))
	if lit > 1.0:
		cv.draw_rect(f.grow(8.0), Color(Color("#FFF6E8"), clampf(lit - 1.0, 0.0, 1.0)))
