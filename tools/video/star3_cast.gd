extends RefCounted
## Герои «Звёздного зёрнышка 3» (docs/video_star_seed_3.md): гость в белом, мудрец с красными глазами, синие
## лица, фигуры в оранжевом и Адеквит. Рисуются кодом: позу целиком задают числа, поэтому один и тот же
## герой одинаков на общем плане и на крупном.

const INK: GDScript = preload("res://tools/video/star3_ink.gd")

const EDGE: Color = Color("#120C22")

# ------------------------------------------------------------------ ОБЛИКИ ЛИЦ
# rows — полуширины лица сверху вниз: темя y=−1, подбородок y=1.
const ROWS_ADULT: Array = [[-1.0, 0.0], [-0.975, 0.2], [-0.88, 0.42], [-0.66, 0.59], [-0.34, 0.645], [-0.05, 0.64],
		[0.2, 0.62], [0.45, 0.57], [0.68, 0.47], [0.86, 0.315], [0.965, 0.16], [0.99, 0.0]]
const ROWS_NOBLE: Array = [[-1.1, 0.0], [-1.075, 0.22], [-0.97, 0.44], [-0.72, 0.6], [-0.38, 0.635], [-0.05, 0.62],
		[0.2, 0.6], [0.46, 0.54], [0.7, 0.43], [0.88, 0.28], [0.98, 0.14], [1.005, 0.0]]
const ROWS_SAGE: Array = [[-1.12, 0.0], [-1.09, 0.24], [-0.96, 0.49], [-0.7, 0.65], [-0.36, 0.66], [-0.08, 0.64],
		[0.16, 0.62], [0.4, 0.535], [0.64, 0.42], [0.86, 0.285], [0.99, 0.145], [1.02, 0.0]]
const ROWS_ROUND: Array = [[-0.96, 0.0], [-0.93, 0.24], [-0.82, 0.48], [-0.58, 0.66], [-0.26, 0.72], [0.04, 0.72],
		[0.3, 0.7], [0.54, 0.63], [0.74, 0.5], [0.88, 0.33], [0.965, 0.16], [0.98, 0.0]]
const ROWS_LONG: Array = [[-1.12, 0.0], [-1.09, 0.17], [-0.98, 0.36], [-0.74, 0.5], [-0.4, 0.555], [-0.05, 0.55],
		[0.24, 0.52], [0.52, 0.45], [0.78, 0.33], [0.97, 0.2], [1.07, 0.09], [1.1, 0.0]]

const GUEST: Dictionary = {"rows": ROWS_NOBLE, "skin": Color("#F2CDAE"), "shade": Color("#C78E7E"),
		"shine": Color("#FFE9D0"), "lip": Color("#AE7468"), "lip_low": Color("#C99384"), "brow": Color("#2B1B1A"),
		"brow_w": 0.098, "iris": Color("#4F7FB4"), "lash": Color("#3A2830"), "white": Color("#F1EDEA"),
		"blush": Color(0.78, 0.45, 0.4, 0.1), "man": 1.0}
const SAGE: Dictionary = {"rows": ROWS_SAGE, "skin": Color("#B9A3B6"), "shade": Color("#6F5682"),
		"shine": Color("#E0CFD6"), "lip": Color("#7E5670"), "lip_low": Color("#94697F"), "brow": Color("#EDE6F2"),
		"brow_w": 0.07, "iris": Color("#FF2A38"), "lash": Color("#1E1024"), "white": Color("#5A1020"),
		"blush": Color(0.4, 0.1, 0.3, 0.1), "age": 1.0, "ember": true}
const INNER: Dictionary = {"rows": ROWS_ADULT, "skin": Color("#EDC3A2"), "shade": Color("#B67D6B"),
		"shine": Color("#FFE0C2"), "lip": Color("#B9655F"), "lip_low": Color("#CF8078"), "brow": Color("#5A3A2C"),
		"brow_w": 0.05, "iris": Color("#6E8C7A"), "lash": Color("#3A2220"), "white": Color("#F4F1EC"),
		"blush": Color(0.9, 0.45, 0.4, 0.14)}


## Синее лицо: тон (0 — почти чёрное, 1 — светлое), форма и пол берутся из номера.
static func blue_look(n: int, tone: float = 0.5) -> Dictionary:
	var forms: Array = [ROWS_ADULT, ROWS_ROUND, ROWS_LONG, ROWS_NOBLE]
	var skin: Color = Color("#1B3FA8").lerp(Color("#5FB2F2"), tone)
	return {"rows": forms[n % forms.size()], "skin": skin, "shade": Color("#101C5E").lerp(Color("#2C5FC0"), tone),
			"shine": Color("#5C93F0").lerp(Color("#C9F2FF"), tone), "lip": Color("#13277C").lerp(Color("#2F63C4"), tone),
			"lip_low": Color("#2B53B8").lerp(Color("#6FB6F0"), tone), "brow": Color("#0C1550").lerp(Color("#1E3E9C"), tone),
			"brow_w": 0.05 + 0.02 * INK.hash1(n * 1.7), "iris": Color("#F4FBFF"), "lash": Color("#0A1040"),
			"white": Color("#BFE6FF"), "blush": Color(0.2, 0.8, 1.0, 0.10), "stone": true}


# ------------------------------------------------------------------ ЛИЦО
## Контур лица при повороте yaw (−1…1): дальняя щека уже, ближняя шире. Возвращает точки справа (сверху
## вниз) и слева (снизу вверх).
static func _outline(rows: Array, yaw: float, open: float) -> Array:
	var right: Array = []
	var left: Array = []
	for r in rows:
		var y: float = r[0]
		var w: float = r[1]
		if y > 0.3:
			y += open * 0.16 * smoothstep(0.3, 1.0, y)
		right.append(Vector2(w * (1.0 - 0.1 * yaw) + yaw * 0.05, y))
		left.append(Vector2(-w * (1.0 + 0.1 * yaw) + yaw * 0.05, y))
	return [INK.spline(right, 4), INK.spline(left, 4)]


static func _closed(right: PackedVector2Array, left: PackedVector2Array) -> PackedVector2Array:
	var pts: PackedVector2Array = right.duplicate()
	for k in range(left.size() - 2, 0, -1):
		pts.append(left[k])
	return pts


## Полоса между краем лица и линией внутри него: тень или свет на щеке. inner(y) — доля ширины.
static func _side(edge: PackedVector2Array, from_y: float, to_y: float, near: float, far: float,
		middle: float) -> PackedVector2Array:
	var outer: PackedVector2Array = PackedVector2Array()
	var inner: PackedVector2Array = PackedVector2Array()
	for p in edge:
		if p.y < from_y or p.y > to_y:
			continue
		var u: float = (p.y - from_y) / maxf(0.001, to_y - from_y)
		var keep: float = lerpf(near, far, u) - 0.12 * sin(u * PI)
		outer.append(p)
		inner.append(Vector2(middle + (p.x - middle) * keep, p.y))
	for k in range(inner.size() - 1, -1, -1):
		outer.append(inner[k])
	return outer


## Лицо анфас и до трёх четвертей. pose: yaw, pitch (+ вниз), blink 0…1, gaze, brow (+ удивлён, − хмур),
## mouth 0…1, wide −1…1, smile −1…1, glow (свет глаз 0…1), third (третий глаз 0…1), light (−1 свет слева).
static func face(b: INK.Brush, look: Dictionary, pose: Dictionary) -> void:
	var px: float = b.px()
	var fine: bool = px < 0.045          # крупный план: видны веки, складки, блики
	var tiny: bool = px > 0.075
	var yaw: float = pose.get("yaw", 0.0)
	var pitch: float = pose.get("pitch", 0.0)
	var open: float = clampf(pose.get("mouth", 0.0), 0.0, 1.0)
	var lit: float = pose.get("light", -1.0)
	var skin: Color = look["skin"]
	var shade: Color = look["shade"]
	var shine: Color = look["shine"]
	var sides: Array = _outline(look["rows"], yaw, open)
	var right: PackedVector2Array = sides[0]
	var left: PackedVector2Array = sides[1]
	var whole: PackedVector2Array = _closed(right, left)
	if pose.get("edge", true):
		b.pen(pose.get("edge_col", EDGE), pose.get("edge_px", 1.1)).poly(whole, look["skin"]).flush()
	INK.fill(b, whole, skin)
	var dark_edge: PackedVector2Array = right if lit < 0.0 else left
	var light_edge: PackedVector2Array = left if lit < 0.0 else right
	var middle: float = yaw * 0.1
	INK.fill(b, _side(dark_edge, -1.02, 1.2, 0.72, 0.42, middle), Color(shade, 0.55))
	if not tiny:
		INK.fill(b, _side(dark_edge, -0.9, 1.2, 0.88, 0.62, middle), Color(shade, 0.6))
		INK.fill(b, _side(light_edge, -0.95, 0.5, 0.86, 0.9, middle), Color(shine, 0.4))
	# Лоб и скулы.
	var up: float = pitch * 0.13
	var fx: float = yaw * 0.24
	if not tiny:
		INK.oval(b, Vector2(fx * 0.7 + lit * 0.12, -0.62 + up), 0.3, 0.2, Color(shine, 0.32))
		for s in [-1.0, 1.0]:
			INK.oval(b, Vector2(fx + s * 0.37, 0.24 + up), 0.15, 0.1, Color(look["blush"].r, look["blush"].g,
					look["blush"].b, look["blush"].a), 0.25 * s)
	_eyes(b, look, pose, fx, up, px, fine, tiny)
	_nose(b, look, yaw, up, lit, shade, shine, px, tiny)
	_mouth(b, look, pose, yaw, up, open, shade, shine, px, fine, tiny)
	if look.get("age", 0.0) > 0.0 and not tiny:
		_age(b, look["age"], fx, up, shade, px)
	if pose.get("third", 0.0) > 0.0:
		_third(b, look, pose["third"], fx, up, px)


static func _eyes(b: INK.Brush, look: Dictionary, pose: Dictionary, fx: float, up: float, px: float, fine: bool,
		tiny: bool) -> void:
	var yaw: float = pose.get("yaw", 0.0)
	var blink: float = clampf(pose.get("blink", 0.0), 0.0, 1.0)
	var gaze: Vector2 = pose.get("gaze", Vector2.ZERO)
	var brow: float = pose.get("brow", 0.0)
	var glow: float = pose.get("glow", 0.0)
	var shade: Color = look["shade"]
	var lash: Color = look["lash"]
	for s in [-1.0, 1.0]:
		var far: float = maxf(0.0, yaw * s)
		var e: Vector2 = Vector2(fx + s * 0.295 * (1.0 - 0.22 * far), -0.06 + up)
		var w: float = 0.168 * (1.0 - 0.32 * far)
		var h: float = 0.098
		if not tiny:
			INK.oval(b, e + Vector2(-s * 0.02, -0.05), w * 1.32, 0.155, Color(shade, 0.36), 0.08 * s)
			INK.oval(b, e + Vector2(0.0, 0.1), w * 1.02, 0.055, Color(shade, 0.26), -0.1 * s)
		var lift: float = 1.0 - blink
		var top: Array = [e + Vector2(-w, 0.028), e + Vector2(-w * 0.5, lerpf(0.05, -h * 0.8, lift)),
				e + Vector2(w * 0.05, lerpf(0.068, -h * 1.08, lift)), e + Vector2(w * 0.6, lerpf(0.05, -h * 0.66, lift)),
				e + Vector2(w, 0.012)]
		var low: Array = [e + Vector2(w, 0.012), e + Vector2(w * 0.45, 0.075), e + Vector2(-w * 0.1, 0.09),
				e + Vector2(-w * 0.6, 0.068), e + Vector2(-w, 0.028)]
		var top_line: PackedVector2Array = INK.spline(top, 4)
		var low_line: PackedVector2Array = INK.spline(low, 4)
		if lift > 0.08:
			var eye: PackedVector2Array = top_line.duplicate()
			for k in range(1, low_line.size() - 1):
				eye.append(low_line[k])
			var white: Color = look["white"]
			if glow > 0.0:
				white = white.lerp(look["iris"], 0.35 * glow)
			INK.fill(b, eye, white)
			var at: Vector2 = e + Vector2(gaze.x * w * 0.5, gaze.y * h * 0.5 - 0.008)
			var r: float = 0.092 if not look.get("ember", false) else 0.083
			var iris: Color = look["iris"]
			if glow > 0.0:
				iris = iris.lerp(look["iris"].lightened(0.25), glow)
			_clipped(b, INK.ellipse(at, r * (1.0 - 0.2 * far), r, 0.0, 18), eye, iris)
			if look.get("ember", false):
				_clipped(b, INK.ellipse(at, r * 0.55, r * 0.6, 0.0, 14), eye, Color("#FFD2A0").lerp(iris, 0.35))
				_clipped(b, INK.ellipse(at, r * 0.32, r * 0.32, 0.0, 12), eye, Color("#3A0010"))
			elif look.get("stone", false):
				_clipped(b, INK.ellipse(at, r * 0.45, r * 0.45, 0.0, 12), eye, Color("#2B62C8"))
			else:
				_clipped(b, INK.ellipse(at + Vector2(0.0, r * 0.35), r * 0.66, r * 0.42, 0.0, 14), eye,
						iris.lightened(0.28))
				_clipped(b, INK.ellipse(at, r * 0.5, r * 0.5, 0.0, 14), eye, Color("#160E1E"))
			if not tiny and not look.get("stone", false):
				_clipped(b, INK.ellipse(at + Vector2(-0.03, -0.034), 0.024, 0.024, 0.0, 10), eye, Color(1, 1, 1, 0.95))
			if fine:
				# Тень верхнего века на белке.
				var under: PackedVector2Array = top_line.duplicate()
				for k in range(top_line.size() - 1, -1, -1):
					under.append(top_line[k] + Vector2(0.0, 0.026 * lift))
				INK.fill(b, under, Color(lash, 0.35))
		# Верхнее веко закрывает глаз сверху; линия ресниц — по его краю.
		if blink > 0.04 and not tiny:
			var lid: PackedVector2Array = PackedVector2Array()
			for k in range(9):
				var u: float = float(k) / 8.0
				lid.append(e + Vector2(lerpf(-w, w, u), -h * 1.12 * sin(u * PI) + 0.02))
			for k in range(top_line.size() - 1, -1, -1):
				lid.append(top_line[k])
			if absf(INK.area(lid)) > 0.0006:
				INK.fill(b, lid, look["skin"].lerp(shade, 0.22))
		var line_w: float = maxf(0.017, px * 0.62)
		_line(b, top_line, line_w * (1.25 if not tiny else 0.9), lash)
		if fine:
			_line(b, low_line, maxf(0.006, px * 0.4), Color(shade, 0.75))
			var crease: Array = [e + Vector2(-w * 0.95, -0.035), e + Vector2(-w * 0.4, -h * 1.3), e + Vector2(w * 0.3, -h * 1.42),
					e + Vector2(w * 1.0, -0.04)]
			INK.strand(b, crease, px * 0.45, px * 0.45, Color(shade, 0.8), 4)
		# Бровь: внутренний край ниже, когда герой хмурится.
		var bw: float = maxf(look["brow_w"], px * 0.7)
		var by: float = -0.255 + up * 1.1 - maxf(0.0, brow) * 0.075
		var frown: float = maxf(0.0, -brow)
		var bx: float = e.x
		var arch: Array = [Vector2(bx - s * w * 1.05, by + 0.03 + frown * 0.085), Vector2(bx - s * w * 0.35, by - 0.03 + frown * 0.04),
				Vector2(bx + s * w * 0.55, by - 0.05 - frown * 0.01), Vector2(bx + s * w * 1.28, by + 0.035)]
		INK.strand(b, arch, bw * 0.62, bw * 0.22, look["brow"], 5)
		if not tiny:
			INK.strand(b, [arch[0], arch[1], arch[2]], bw * 0.5, bw * 0.55, look["brow"], 4)


static func _clipped(b: INK.Brush, shape: PackedVector2Array, by: PackedVector2Array, col: Color) -> void:
	for piece in Geometry2D.intersect_polygons(shape, by):
		INK.fill(b, piece, col)


static func _line(b: INK.Brush, pts: PackedVector2Array, r: float, col: Color) -> void:
	INK.paint_tube(b, pts, PackedFloat32Array([r]), col)


static func _nose(b: INK.Brush, look: Dictionary, yaw: float, up: float, lit: float, shade: Color, shine: Color,
		px: float, tiny: bool) -> void:
	var n: Vector2 = Vector2(yaw * 0.34, 0.33 + up * 0.85)
	var root: Vector2 = Vector2(yaw * 0.25, -0.12 + up)
	if tiny:
		INK.strand(b, [root + Vector2(-lit * 0.05, 0.0), n + Vector2(-lit * 0.09, 0.0)], px * 0.4, px * 0.55, Color(shade, 0.8), 2)
		return
	var far: float = -lit
	var side: PackedVector2Array = INK.spline([root + Vector2(far * 0.055, -0.05), Vector2(lerpf(root.x, n.x, 0.6) + far * 0.05, 0.1 + up),
			n + Vector2(far * 0.135, 0.0), n + Vector2(far * 0.1, 0.06), n + Vector2(far * 0.01, 0.055),
			n + Vector2(far * 0.03, -0.06), Vector2(lerpf(root.x, n.x, 0.5) + far * 0.01, 0.06 + up)], 4, true)
	INK.fill(b, side, Color(shade, 0.62))
	INK.oval(b, n + Vector2(0.0, 0.066), 0.115, 0.03, Color(shade, 0.8))
	for s in [-1.0, 1.0]:
		INK.oval(b, n + Vector2(s * 0.062 + yaw * 0.012, 0.045), 0.027, 0.018, look["lash"].lerp(shade, 0.35), 0.3 * s)
		INK.strand(b, [n + Vector2(s * 0.105, -0.03), n + Vector2(s * 0.135, 0.02), n + Vector2(s * 0.1, 0.055)],
				px * 0.35, px * 0.45, Color(shade, 0.85), 3)
	INK.strand(b, [root + Vector2(lit * 0.02, 0.04), n + Vector2(lit * 0.022, -0.07)], 0.02, 0.03, Color(shine, 0.55), 3)
	INK.oval(b, n + Vector2(lit * 0.028, -0.012), 0.042, 0.032, Color(shine, 0.8))


static func _mouth(b: INK.Brush, look: Dictionary, pose: Dictionary, yaw: float, up: float, open: float, shade: Color,
		shine: Color, px: float, fine: bool, tiny: bool) -> void:
	var wide: float = pose.get("wide", 0.0)
	var smile: float = pose.get("smile", 0.0)
	var m: Vector2 = Vector2(yaw * 0.265, 0.6 + up * 0.7)
	var w: float = 0.235 * (1.0 + 0.22 * wide - 0.12 * open)
	var gap: float = open * 0.2
	var lip: Color = look["lip"]
	var low: Color = look["lip_low"]
	var turn: float = -smile * 0.05
	var left: Vector2 = m + Vector2(-w, turn + gap * 0.28)
	var right: Vector2 = m + Vector2(w, turn + gap * 0.28)
	if tiny:
		if gap > 0.03:
			INK.oval(b, m + Vector2(0.0, gap * 0.45), w * 0.8, maxf(px * 0.6, gap * 0.6), look["lash"])
		else:
			INK.strand(b, [left, m + Vector2(0.0, 0.012), right], px * 0.4, px * 0.4, Color(lip, 0.95), 2)
		return
	# Тень под нижней губой и ямка над верхней.
	INK.oval(b, m + Vector2(0.0, 0.135 + gap * 0.95), w * 0.62, 0.032, Color(shade, 0.55))
	INK.strand(b, [m + Vector2(0.0, -0.15), m + Vector2(0.0, -0.075)], 0.016, 0.022, Color(shade, 0.3), 2)
	var top_in: PackedVector2Array = INK.spline([left, m + Vector2(-w * 0.45, 0.0), m + Vector2(0.0, 0.014), m + Vector2(w * 0.45, 0.0), right], 4)
	var low_in: PackedVector2Array = INK.spline([left, m + Vector2(-w * 0.5, gap * 0.92 + 0.006), m + Vector2(0.0, gap * 1.12 + 0.012),
			m + Vector2(w * 0.5, gap * 0.92 + 0.006), right], 4)
	if gap > 0.012:
		var hole: PackedVector2Array = top_in.duplicate()
		for k in range(low_in.size() - 2, 0, -1):
			hole.append(low_in[k])
		INK.fill(b, hole, Color("#3A1020").lerp(look["lash"], 0.5))
		var teeth: PackedVector2Array = PackedVector2Array([m + Vector2(-w * 0.7, -0.03), m + Vector2(w * 0.7, -0.03),
				m + Vector2(w * 0.56, 0.055), m + Vector2(-w * 0.56, 0.055)])
		if gap > 0.05:
			_clipped(b, teeth, hole, Color("#F5EFE6"))
			_clipped(b, INK.ellipse(m + Vector2(0.0, gap * 1.15), w * 0.55, gap * 0.42, 0.0, 14), hole, Color("#C9545E"))
	var top_lip: PackedVector2Array = INK.spline([left, m + Vector2(-w * 0.55, -0.042), m + Vector2(-w * 0.18, -0.068),
			m + Vector2(0.0, -0.05), m + Vector2(w * 0.18, -0.068), m + Vector2(w * 0.55, -0.042), right], 3)
	for k in range(top_in.size() - 2, 0, -1):
		top_lip.append(top_in[k])
	INK.fill(b, top_lip, lip)
	var low_lip: PackedVector2Array = low_in.duplicate()
	var brim: PackedVector2Array = INK.spline([right, m + Vector2(w * 0.55, gap * 0.95 + 0.07), m + Vector2(0.0, gap * 1.15 + 0.098),
			m + Vector2(-w * 0.55, gap * 0.95 + 0.07), left], 3)
	for k in range(1, brim.size() - 1):
		low_lip.append(brim[k])
	INK.fill(b, low_lip, low)
	if fine:
		INK.oval(b, m + Vector2(-0.03, gap * 1.13 + 0.05), w * 0.34, 0.013, Color(shine, 0.55))
	if gap <= 0.05:
		_line(b, top_in, maxf(0.008, px * 0.42), look["lash"].lerp(lip, 0.35))
	for s in [-1.0, 1.0]:
		INK.oval(b, m + Vector2(s * w * 1.04, turn + gap * 0.28), 0.02, 0.022, Color(shade, 0.7))


static func _age(b: INK.Brush, k: float, fx: float, up: float, shade: Color, px: float) -> void:
	var ink: Color = Color(shade, 0.75 * k)
	for s in [-1.0, 1.0]:
		INK.strand(b, [Vector2(fx + s * 0.16, 0.3 + up), Vector2(fx + s * 0.27, 0.46 + up), Vector2(fx + s * 0.3, 0.63 + up)],
				px * 0.45, px * 0.3, ink, 4)
		INK.strand(b, [Vector2(fx + s * 0.17, 0.09 + up), Vector2(fx + s * 0.3, 0.145 + up), Vector2(fx + s * 0.44, 0.08 + up)],
				px * 0.4, px * 0.3, ink, 4)
		INK.oval(b, Vector2(fx + s * 0.42, 0.42 + up * 0.6), 0.075, 0.2, Color(shade, 0.32 * k), 0.35 * s)
	for row in 3:
		var y: float = -0.52 - row * 0.105 + up
		INK.strand(b, [Vector2(fx * 0.8 - 0.3 + row * 0.03, y + 0.02), Vector2(fx * 0.8, y - 0.018), Vector2(fx * 0.8 + 0.3 - row * 0.03, y + 0.02)],
				px * 0.36, px * 0.36, Color(shade, 0.5 * k), 4)


## Третий глаз: стоячий миндаль во лбу, раскрывается вместе с сиянием.
static func _third(b: INK.Brush, _look: Dictionary, k: float, fx: float, up: float, px: float) -> void:
	var e: Vector2 = Vector2(fx * 0.8, -0.56 + up)
	var h: float = 0.17
	var w: float = 0.035 + 0.075 * k
	var eye: PackedVector2Array = INK.spline([e + Vector2(0.0, -h), e + Vector2(w, 0.0), e + Vector2(0.0, h), e + Vector2(-w, 0.0)], 5, true)
	INK.stroke_closed(b, eye, Color("#0A1040"), maxf(0.02, px * 0.7))
	INK.fill(b, eye, Color("#FFF3C4"))
	_clipped(b, INK.ellipse(e, 0.055, 0.075, 0.0, 14), eye, Color("#FF9A2E"))
	_clipped(b, INK.ellipse(e, 0.024, 0.045, 0.0, 10), eye, Color("#3A1408"))


# ------------------------------------------------------------------ РУКИ
## Локоть руки из двух звеньев: плечо a, кисть h, длины p и q, side — в какую сторону он отставлен.
static func elbow(a: Vector2, h: Vector2, p: float, q: float, side: float) -> Vector2:
	var d: Vector2 = h - a
	var far: float = clampf(d.length(), absf(p - q) + 0.001, p + q - 0.001)
	var dir: Vector2 = d.normalized() if d.length_squared() > 0.000001 else Vector2.DOWN
	var along: float = (p * p - q * q + far * far) / (2.0 * far)
	var off: float = sqrt(maxf(0.0, p * p - along * along))
	return a + dir * along + dir.orthogonal() * off * side


## Кисть: ладонь смотрит вдоль turn (пальцы — «вперёд»). kind: rest — лежит, point — указательный вытянут,
## open — раскрыта, flat — пальцы вместе.
static func hand(b: INK.Brush, at: Vector2, turn: float, size: float, kind: String, side: float, skin: Color,
		shade: Color, edge: Color = EDGE) -> void:
	b.push(at, Vector2(size * side, size), turn)
	var pen: INK.Pen = b.pen(edge, 0.9)
	var folds: Array = []
	match kind:
		"point":
			pen.limb(Vector2(-0.12, -0.2), Vector2(-0.16, -1.12), 0.115, 0.085, skin)
			pen.oval(Vector2(0.02, 0.02), 0.3, 0.33, skin)
			for k in 3:
				pen.oval(Vector2(0.06 + k * 0.13, -0.17 + k * 0.05), 0.105, 0.17, skin, 0.1)
				folds.append([Vector2(-0.005 + k * 0.13, -0.27 + k * 0.05), Vector2(-0.01 + k * 0.13, -0.05 + k * 0.05)])
			pen.limb(Vector2(-0.22, 0.12), Vector2(0.1, -0.02), 0.1, 0.085, skin)
		"open":
			pen.oval(Vector2(0.0, 0.0), 0.3, 0.32, skin)
			for k in 4:
				var a: float = -0.36 + k * 0.24
				var from: Vector2 = Vector2(sin(a) * 0.24, -cos(a) * 0.24)
				pen.limb(from, from + Vector2(sin(a), -cos(a)) * [0.5, 0.6, 0.57, 0.44][k], 0.09, 0.07, skin)
			pen.limb(Vector2(-0.2, 0.08), Vector2(-0.52, -0.2), 0.105, 0.075, skin)
		"flat":
			pen.oval(Vector2(0.0, 0.0), 0.27, 0.32, skin)
			for k in 4:
				var x: float = -0.17 + k * 0.115
				pen.limb(Vector2(x, -0.16), Vector2(x * 0.9, -[0.62, 0.74, 0.7, 0.56][k]), 0.082, 0.066, skin)
				if k > 0:
					folds.append([Vector2(x - 0.057, -0.24), Vector2(x * 0.92 - 0.05, -0.56)])
			pen.limb(Vector2(-0.2, 0.1), Vector2(-0.3, -0.26), 0.095, 0.07, skin)
		_:
			pen.oval(Vector2(0.0, 0.0), 0.27, 0.25, skin)
			for k in 4:
				var x: float = -0.18 + k * 0.12
				pen.limb(Vector2(x, -0.08), Vector2(x * 0.95, -0.36 + absf(k - 1.4) * 0.03), 0.085, 0.078, skin)
				if k > 0:
					folds.append([Vector2(x - 0.06, -0.12), Vector2(x * 0.95 - 0.055, -0.36)])
			pen.limb(Vector2(-0.18, 0.08), Vector2(-0.3, -0.14), 0.085, 0.07, skin)
	pen.flush()
	INK.oval(b, Vector2(0.08, 0.12), 0.2, 0.16, Color(shade, 0.45))
	for f in folds:
		INK.strand(b, f, b.px() * 0.35, b.px() * 0.35, Color(shade, 0.9), 2)
	b.pop()


## Рукав от плеча до кисти: ткань расходится к запястью.
static func sleeve(b: INK.Brush, a: Vector2, h: Vector2, side: float, cloth: Color, dark: Color, trim: Color,
		width: float = 0.42, arm: float = 1.55) -> void:
	var e: Vector2 = elbow(a, h, arm, arm, side)
	var wrist: Vector2 = h - (h - e).normalized() * 0.18
	b.pen().ribbon(PackedVector2Array([a, e]), width * 1.05, width * 0.98, cloth).ribbon(PackedVector2Array([e, wrist]),
			width * 0.98, width * 1.12, cloth).flush()
	INK.strand(b, [a + Vector2(-side * 0.2, 0.3), e + Vector2(-side * 0.12, 0.1)], width * 0.34, width * 0.3, Color(dark, 0.6), 3)
	INK.strand(b, [e + Vector2(0.0, 0.22), wrist + Vector2(0.0, 0.18)], width * 0.36, width * 0.55, Color(dark, 0.65), 3)
	var cuff: Vector2 = (wrist - e).normalized()
	var across: Vector2 = cuff.orthogonal()
	INK.strand(b, [wrist + across * width * 1.02, wrist + cuff * 0.1, wrist - across * width * 1.02], 0.06, 0.06, trim, 3)


# ------------------------------------------------------------------ ГОСТЬ В БЕЛОМ
## Начало координат — середина лица; единица — половина высоты лица. Сидит: макушка −1.2, сиденье 4.6,
## край одежды 7.3. pose — как у face(), плюс: hand ("rest", "hush", "offer"), breath, wind, seat (кресло).
static func guest(b: INK.Brush, pose: Dictionary) -> void:
	var yaw: float = pose.get("yaw", 0.0)
	var breath: float = pose.get("breath", 0.0)
	var wind: float = pose.get("wind", 0.0)
	var px: float = b.px()
	var robe: Color = Color("#F4F1FB")
	var fold: Color = Color("#A9A3D6")
	var deep: Color = Color("#7F78B8")
	var gold: Color = Color("#F0C25C")
	var seat: bool = pose.get("seat", true)
	var lean: float = yaw * 0.12
	if seat:
		guest_chair_back(b, pose)
	_guest_hair_back(b, yaw, wind)
	var up: float = -breath * 0.05
	# Подол и колени.
	var skirt: PackedVector2Array = INK.spline([Vector2(-1.15, 3.6), Vector2(1.15, 3.6), Vector2(1.55, 4.7), Vector2(1.5, 6.0),
			Vector2(1.72, 7.15), Vector2(0.9, 7.42), Vector2(0.0, 7.32), Vector2(-0.9, 7.42), Vector2(-1.72, 7.15), Vector2(-1.5, 6.0),
			Vector2(-1.55, 4.7)], 4, true)
	b.pen().oval(Vector2(-0.62, 7.45), 0.42, 0.22, Color("#D9B98C")).oval(Vector2(0.62, 7.45), 0.42, 0.22, Color("#D9B98C")).flush()
	b.pen().poly(skirt, robe).flush()
	INK.fill(b, INK.spline([Vector2(-0.34, 4.6), Vector2(0.34, 4.6), Vector2(0.5, 6.2), Vector2(0.42, 7.28), Vector2(-0.42, 7.28), Vector2(-0.5, 6.2)], 4, true), Color(fold, 0.75))
	for s in [-1.0, 1.0]:
		INK.strand(b, [Vector2(s * 0.95, 4.9), Vector2(s * 1.08, 6.0), Vector2(s * 1.12, 7.1)], 0.05, 0.12, Color(fold, 0.8))
		INK.oval(b, Vector2(s * 0.72, 4.75), 0.42, 0.3, Color(1, 1, 1, 0.65))
		INK.strand(b, [Vector2(s * 1.38, 4.6), Vector2(s * 1.44, 6.0), Vector2(s * 1.56, 7.0)], 0.1, 0.16, Color(deep, 0.45))
	INK.strand(b, [Vector2(-1.62, 7.1), Vector2(-0.9, 7.33), Vector2(0.0, 7.24), Vector2(0.9, 7.33), Vector2(1.62, 7.1)], 0.055, 0.055, gold)
	# Грудь и плечи.
	var torso: PackedVector2Array = INK.spline([Vector2(-0.42 + lean, 1.12 + up), Vector2(0.42 + lean, 1.12 + up), Vector2(1.06 + lean, 1.5 + up),
			Vector2(1.36 + lean, 2.0 + up), Vector2(1.22, 3.1), Vector2(1.3, 4.35), Vector2(0.0, 4.6), Vector2(-1.3, 4.35), Vector2(-1.22, 3.1),
			Vector2(-1.36 + lean, 2.0 + up), Vector2(-1.06 + lean, 1.5 + up)], 4, true)
	b.pen().poly(torso, robe).flush()
	INK.fill(b, INK.spline([Vector2(0.5 + lean, 1.4), Vector2(1.2 + lean, 1.75), Vector2(1.22, 3.1), Vector2(1.25, 4.3), Vector2(0.55, 4.45), Vector2(0.62, 3.0)], 4, true), Color(fold, 0.5))
	INK.strand(b, [Vector2(-0.8 + lean, 1.75), Vector2(-0.62, 3.0), Vector2(-0.7, 4.3)], 0.05, 0.1, Color(fold, 0.75))
	INK.strand(b, [Vector2(0.15 + lean, 2.4), Vector2(0.24, 3.3), Vector2(0.16, 4.4)], 0.04, 0.09, Color(fold, 0.8))
	# Шея и ворот.
	b.pen(EDGE, 0.8).poly(INK.spline([Vector2(-0.33 + yaw * 0.08, 0.62), Vector2(0.33 + yaw * 0.08, 0.62), Vector2(0.38 + lean, 1.25 + up), Vector2(0.0 + lean, 1.95 + up),
			Vector2(-0.38 + lean, 1.25 + up)], 4, true), GUEST["skin"]).flush()
	INK.fill(b, INK.spline([Vector2(-0.33 + yaw * 0.08, 0.7), Vector2(0.33 + yaw * 0.08, 0.7), Vector2(0.36 + lean, 1.2 + up), Vector2(0.05 + lean, 1.42 + up), Vector2(-0.3 + lean, 1.2 + up)], 4, true), Color(GUEST["shade"], 0.8))
	for s in [-1.0, 1.0]:
		b.pen(EDGE, 0.7).poly(INK.spline([Vector2(s * 0.4 + lean, 0.98 + up), Vector2(s * 0.72 + lean, 1.22 + up), Vector2(s * 0.5 + lean, 1.8 + up), Vector2(0.02 * s + lean, 2.35 + up),
				Vector2(s * 0.2 + lean, 1.62 + up)], 4, true), robe if s < 0.0 else robe.lerp(fold, 0.45)).flush()
		INK.strand(b, [Vector2(s * 0.42 + lean, 1.02 + up), Vector2(s * 0.24 + lean, 1.62 + up), Vector2(0.03 * s + lean, 2.28 + up)], 0.045, 0.045, gold, 4)
	INK.strand(b, [Vector2(0.02 + lean, 2.35 + up), Vector2(0.02, 4.45)], 0.03, 0.03, gold, 2)
	b.pen(EDGE, 0.7).oval(Vector2(0.02 + lean, 2.42 + up), 0.13, 0.13, Color("#7FE3FF")).flush()
	# Голова и волосы.
	face(b, GUEST, pose)
	_guest_hair_front(b, yaw, wind, px)
	# Руки: сперва дальняя, потом та, что говорит.
	var skin: Color = GUEST["skin"]
	var shade: Color = GUEST["shade"]
	for s in [-1.0, 1.0]:
		var kind: String = "rest"
		var at: Vector2 = Vector2(s * 1.72, 4.0)
		var turn: float = PI + 0.12 * s
		var k: float = pose.get("lift", 1.0)
		if s > 0.0 and pose.get("hand", "rest") == "hush":
			at = at.lerp(Vector2(0.36 + yaw * 0.26, 1.42), k)
			kind = "point" if k > 0.35 else "flat"
			turn = lerp_angle(PI * 0.5, -0.12, k)
		elif s > 0.0 and pose.get("hand", "rest") == "offer":
			at = at.lerp(Vector2(1.95, 2.75), k)
			kind = "open" if k > 0.3 else "flat"
			turn = lerpf(PI, PI * 0.28, k)
		sleeve(b, Vector2(s * 1.02 + lean, 1.95 + up), at, s, robe, fold, gold)
		hand(b, at, turn, 0.78, kind, s, skin, shade)
	if seat:
		guest_chair_front(b, pose)


static func _guest_hair_back(b: INK.Brush, yaw: float, wind: float) -> void:
	var hair: Color = Color("#D9BE86")
	var w: float = wind * 0.35
	var back: PackedVector2Array = INK.spline([Vector2(0.0, -1.2), Vector2(0.52, -1.1), Vector2(0.8, -0.66), Vector2(0.84, 0.0), Vector2(0.94, 0.8),
			Vector2(1.1 + w * 0.4, 1.7), Vector2(1.02 + w, 2.7), Vector2(0.5 + w, 3.05), Vector2(-0.5 + w, 3.05), Vector2(-1.02 + w, 2.7),
			Vector2(-1.1 + w * 0.4, 1.7), Vector2(-0.94, 0.8), Vector2(-0.84, 0.0), Vector2(-0.8, -0.66), Vector2(-0.52, -1.1)], 4, true)
	b.pen().poly(INK.moved(back, Vector2(-yaw * 0.06, 0.0)), hair).flush()
	INK.fill(b, INK.moved(back, Vector2(-yaw * 0.06, 0.12), Vector2(0.86, 0.95)), Color("#A8895A"))


static func _guest_hair_front(b: INK.Brush, yaw: float, wind: float, px: float) -> void:
	var hair: Color = Color("#F0DDAA")
	var dark: Color = Color("#BF9F68")
	var shine: Color = Color("#FFF8DE")
	var w: float = wind * 0.35
	var shift: float = yaw * 0.12
	for s in [-1.0, 1.0]:
		var near: float = 1.0 + 0.1 * -yaw * s
		var lock: PackedVector2Array = INK.spline([Vector2(shift * 0.8 + 0.02 * s, -1.2), Vector2(s * 0.46 * near, -1.14), Vector2(s * 0.79 * near, -0.72),
				Vector2(s * 0.85 * near, 0.0), Vector2(s * 0.93 * near, 0.9), Vector2(s * 1.12 + w * 0.5, 1.9), Vector2(s * 1.0 + w, 2.75), Vector2(s * 0.66 + w * 1.2, 3.25),
				Vector2(s * 0.52 + w * 0.8, 2.4), Vector2(s * 0.58 + w * 0.3, 1.5), Vector2(s * 0.6 * near + shift * 0.3, 0.75), Vector2(s * 0.585 * near + shift * 0.5, 0.0),
				Vector2(s * 0.53 * near + shift * 0.7, -0.46), Vector2(s * 0.34 * near + shift * 0.9, -0.8), Vector2(shift + 0.03 * s, -0.98)], 4, true)
		b.pen().poly(lock, hair).flush()
		# Пряди: тёмные у лица, светлые снаружи.
		INK.strand(b, [Vector2(shift + s * 0.08, -1.02), Vector2(s * 0.44 * near + shift * 0.6, -0.78), Vector2(s * 0.62 * near + shift * 0.4, -0.3), Vector2(s * 0.655 * near, 0.6),
				Vector2(s * 0.68 + w * 0.3, 1.5), Vector2(s * 0.62 + w * 0.9, 2.6)], px * 0.7, 0.05, Color(dark, 0.9))
		INK.strand(b, [Vector2(shift * 0.8 + s * 0.1, -1.12), Vector2(s * 0.56 * near, -0.9), Vector2(s * 0.74 * near, -0.35), Vector2(s * 0.77 * near, 0.5), Vector2(s * 0.88 + w * 0.4, 1.6),
				Vector2(s * 0.84 + w, 2.6)], 0.02, 0.045, Color(dark, 0.7))
		INK.strand(b, [Vector2(s * 0.3 * near, -1.08), Vector2(s * 0.66 * near, -0.72), Vector2(s * 0.735 * near, -0.1), Vector2(s * 0.78 * near, 0.7)], 0.045, 0.025, Color(shine, 0.85))
		INK.strand(b, [Vector2(s * 0.92 + w * 0.3, 1.3), Vector2(s * 1.0 + w * 0.6, 2.0), Vector2(s * 0.88 + w, 2.7)], 0.05, 0.02, Color(shine, 0.75))


# ------------------------------------------------------------------ КРЕСЛО ГОСТЯ
## Жемчужная раковина с золотым краем; под ней — круг света, на котором она держится.
static func guest_chair_back(b: INK.Brush, pose: Dictionary) -> void:
	var yaw: float = pose.get("yaw", 0.0)
	var glow: float = pose.get("lift_glow", 1.0)
	b.push(Vector2(-yaw * 0.3, 0.0))
	var shell: PackedVector2Array = INK.profile([[-2.1, 0.0], [-2.02, 0.75], [-1.6, 1.55], [-0.6, 2.25], [0.8, 2.55], [2.4, 2.62], [4.0, 2.5], [5.2, 2.05],
			[6.0, 1.2], [6.3, 0.0]])
	b.pen(EDGE, 1.2).poly(shell, Color("#EFE7F4")).flush()
	INK.fill(b, INK.moved(shell, Vector2(0.0, 0.28), Vector2(0.93, 0.93)), Color("#F0C25C"))
	INK.fill(b, INK.moved(shell, Vector2(0.0, 0.36), Vector2(0.885, 0.905)), Color("#8C82C4"))
	INK.fill(b, INK.moved(shell, Vector2(0.12, 0.62), Vector2(0.8, 0.86)), Color("#6A5FAE"))
	for k in 7:
		var a: float = -0.9 + k * 0.3
		INK.strand(b, [Vector2(sin(a) * 0.5, 4.2), Vector2(sin(a) * 1.35, 1.2), Vector2(sin(a) * 1.95, 0.2 - cos(a) * 1.75)], 0.05, 0.1, Color("#A79CDC", 0.7), 3)
	INK.strand(b, [Vector2(-0.6, -1.98), Vector2(-1.5, -1.45), Vector2(-2.2, -0.4), Vector2(-2.48, 1.0), Vector2(-2.5, 2.6)], 0.05, 0.09, Color(1, 1, 1, 0.9))
	b.pop()
	if glow > 0.0:
		pass


static func guest_chair_front(b: INK.Brush, pose: Dictionary) -> void:
	var yaw: float = pose.get("yaw", 0.0)
	b.push(Vector2(-yaw * 0.2, 0.0))
	# Подлокотники: два валика по бокам, кисти лежат сверху.
	for s in [-1.0, 1.0]:
		var arm: PackedVector2Array = INK.spline([Vector2(s * 1.35, 4.35), Vector2(s * 1.8, 4.2), Vector2(s * 2.35, 4.35), Vector2(s * 2.42, 4.75), Vector2(s * 2.0, 5.3), Vector2(s * 1.55, 5.1)], 4, true)
		b.pen(EDGE, 1.1).poly(arm, Color("#E9E0F2")).flush()
		INK.strand(b, [Vector2(s * 1.45, 4.42), Vector2(s * 1.85, 4.3), Vector2(s * 2.28, 4.42)], 0.06, 0.06, Color("#F0C25C"), 4)
	b.pop()


## Свет под креслом (слой с наложением): круг и мягкий столб вниз.
static func guest_chair_light(b: INK.Brush, k: float, t: float) -> void:
	b.lamp = true
	for n in 3:
		var u: float = fposmod(t * 0.7 + n / 3.0, 1.0)
		INK.oval(b, Vector2(0.0, 6.5 + u * 1.5), 1.5 - u * 0.75, 0.3 - u * 0.12, Color(0.35, 0.85, 1.0, 0.5 * k * (1.0 - u)))
	INK.glow(b, Vector2(0.0, 6.6), 2.4, Color(0.3, 0.75, 1.0, 0.6 * k), 6, 0.42)
	b.lamp = false


# ------------------------------------------------------------------ МУДРЕЦ С КРАСНЫМИ ГЛАЗАМИ
## Кресло мудреца повёрнуто на turn: 0 — лицом к нам, PI — спинкой. Единица та же, что у гостя.
static func sage(b: INK.Brush, pose: Dictionary) -> void:
	var turn: float = pose.get("turn", 0.0)
	var front: float = cos(turn)
	var aside: float = sin(turn)
	var wide: float = sqrt(front * front * 6.76 + aside * aside * 3.4)
	_throne_foot(b)
	var shell: Array = [[-3.0, 0.0], [-2.9, 0.34], [-2.4, 0.62], [-1.2, 0.88], [0.6, 1.0], [2.6, 0.98], [4.4, 0.86], [5.6, 0.62], [6.2, 0.0]]
	var rows: Array = []
	for r in shell:
		rows.append([r[0], r[1] * wide])
	var body: PackedVector2Array = INK.profile(rows)
	var rim: Color = Color("#D9A441")
	var dark: Color = Color("#241239")
	if front < 0.0:
		# Спинка: тёмный лак, золотой обод и звезда — она разворачивается вместе с креслом.
		b.pen(EDGE, 1.3).poly(body, dark).flush()
		INK.fill(b, INK.moved(body, Vector2(-aside * 0.25, 0.14), Vector2(0.94, 0.95)), rim)
		INK.fill(b, INK.moved(body, Vector2(-aside * 0.32, 0.2), Vector2(0.885, 0.915)), Color("#33184F"))
		INK.fill(b, INK.moved(body, Vector2(-aside * 0.32 + wide * 0.12, 0.34), Vector2(0.7, 0.84)), Color("#29123F"))
		var mid: float = -aside * wide * 0.62
		var squeeze: float = maxf(0.06, -front)
		b.push(Vector2(mid, 1.2), Vector2(squeeze, 1.0))
		_star(b, 1.35, rim)
		INK.oval(b, Vector2.ZERO, 0.52, 0.52, Color("#33184F"))
		INK.oval(b, Vector2.ZERO, 0.4, 0.4, Color("#FF3B4A"))
		INK.oval(b, Vector2(-0.08, -0.1), 0.16, 0.13, Color("#FFC0A8"))
		b.pop()
		for s in [-1.0, 1.0]:
			INK.strand(b, [Vector2(mid + s * 0.5 * squeeze * wide, 5.0), Vector2(mid + s * 0.66 * squeeze * wide, 3.0), Vector2(mid + s * 0.62 * squeeze * wide, -0.4),
					Vector2(mid + s * 0.3 * squeeze * wide, -2.0)], 0.07, 0.05, Color(rim, 0.8))
		return
	b.pen(EDGE, 1.3).poly(body, dark).flush()
	INK.fill(b, INK.moved(body, Vector2(aside * 0.25, 0.14), Vector2(0.95, 0.955)), rim)
	INK.fill(b, INK.moved(body, Vector2(aside * 0.45, 0.2), Vector2(0.9, 0.925)), Color("#4A1838"))
	var hole: float = maxf(0.12, front)
	INK.fill(b, INK.moved(body, Vector2(aside * wide * 0.32, 0.32), Vector2(0.8 * hole, 0.87)), Color("#2B0E26"))
	for k in 5:
		var u: float = (k - 2) * 0.32
		INK.strand(b, [Vector2(aside * wide * 0.32 + u * wide * hole * 0.8, 3.6), Vector2(aside * wide * 0.32 + u * wide * hole * 1.0, 0.4), Vector2(aside * wide * 0.32 + u * wide * hole * 0.72, -1.7)],
				0.06, 0.05, Color("#5E2346", 0.8), 3)
	if front > 0.12:
		b.push(Vector2(aside * wide * 0.3, 0.0), Vector2(lerpf(0.55, 1.0, INK.ramp(front, 0.1, 0.8)), 1.0))
		var sit: Dictionary = pose.duplicate()
		sit["yaw"] = clampf(pose.get("yaw", 0.0) + aside * 0.8, -0.9, 0.9)
		_sage_body(b, sit)
		b.pop()


static func _star(b: INK.Brush, r: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for k in 16:
		var a: float = TAU * k / 16.0 - PI * 0.5
		var d: float = r if k % 4 == 0 else (r * 0.62 if k % 2 == 0 else r * 0.36)
		pts.append(Vector2(cos(a), sin(a)) * d)
	INK.fill(b, pts, col)


static func _throne_foot(b: INK.Brush) -> void:
	b.pen(EDGE, 1.2).poly(PackedVector2Array([Vector2(-0.55, 5.9), Vector2(0.55, 5.9), Vector2(0.75, 7.6), Vector2(-0.75, 7.6)]), Color("#3A2150")).flush()
	INK.fill(b, PackedVector2Array([Vector2(0.15, 6.0), Vector2(0.52, 6.0), Vector2(0.7, 7.6), Vector2(0.2, 7.6)]), Color("#1E0F30"))
	b.pen(EDGE, 1.2).oval(Vector2(0.0, 7.8), 2.0, 0.42, Color("#3A2150")).flush()
	INK.oval(b, Vector2(0.0, 7.72), 1.8, 0.3, Color("#5B3B78"))
	INK.strand(b, [Vector2(-1.9, 7.85), Vector2(0.0, 8.18), Vector2(1.9, 7.85)], 0.05, 0.05, Color("#D9A441"))


static func _sage_body(b: INK.Brush, pose: Dictionary) -> void:
	var yaw: float = pose.get("yaw", 0.0)
	var up: float = -float(pose.get("breath", 0.0)) * 0.05
	var robe: Color = Color("#7A1F43")
	var fold: Color = Color("#4A0F31")
	var warm: Color = Color("#A8375A")
	var gold: Color = Color("#E9B650")
	var lean: float = yaw * 0.1
	# Подол до самых ступней.
	var skirt: PackedVector2Array = INK.spline([Vector2(-1.2, 3.5), Vector2(1.2, 3.5), Vector2(1.72, 4.6), Vector2(1.62, 5.8), Vector2(1.8, 6.7), Vector2(0.9, 7.0), Vector2(0.0, 6.9),
			Vector2(-0.9, 7.0), Vector2(-1.8, 6.7), Vector2(-1.62, 5.8), Vector2(-1.72, 4.6)], 4, true)
	b.pen().poly(skirt, robe).flush()
	INK.fill(b, INK.spline([Vector2(-0.36, 4.4), Vector2(0.36, 4.4), Vector2(0.52, 5.8), Vector2(0.4, 6.86), Vector2(-0.4, 6.86), Vector2(-0.52, 5.8)], 4, true), Color(fold, 0.85))
	for s in [-1.0, 1.0]:
		INK.oval(b, Vector2(s * 0.8, 4.55), 0.44, 0.26, Color(warm, 0.8))
		INK.strand(b, [Vector2(s * 1.1, 4.7), Vector2(s * 1.2, 5.8), Vector2(s * 1.25, 6.7)], 0.05, 0.12, Color(fold, 0.8))
	INK.strand(b, [Vector2(-1.7, 6.62), Vector2(-0.9, 6.88), Vector2(0.0, 6.78), Vector2(0.9, 6.88), Vector2(1.7, 6.62)], 0.07, 0.07, gold)
	# Грудь, оплечье, высокий ворот.
	var torso: PackedVector2Array = INK.spline([Vector2(-0.5 + lean, 1.05 + up), Vector2(0.5 + lean, 1.05 + up), Vector2(1.2 + lean, 1.45 + up), Vector2(1.6 + lean, 1.95 + up),
			Vector2(1.36, 3.1), Vector2(1.42, 4.2), Vector2(0.0, 4.5), Vector2(-1.42, 4.2), Vector2(-1.36, 3.1), Vector2(-1.6 + lean, 1.95 + up), Vector2(-1.2 + lean, 1.45 + up)], 4, true)
	b.pen().poly(torso, robe).flush()
	INK.fill(b, INK.spline([Vector2(0.62 + lean, 1.5), Vector2(1.45 + lean, 1.85), Vector2(1.34, 3.1), Vector2(1.36, 4.15), Vector2(0.6, 4.32), Vector2(0.7, 3.0)], 4, true), Color(fold, 0.65))
	var collar_back: PackedVector2Array = INK.spline([Vector2(-1.0 + lean, 1.5), Vector2(-1.12 + lean, 0.2), Vector2(-0.86 + lean, -0.35), Vector2(-0.55, 0.6), Vector2(0.55, 0.6),
			Vector2(0.86 + lean, -0.35), Vector2(1.12 + lean, 0.2), Vector2(1.0 + lean, 1.5)], 4, true)
	b.pen().poly(collar_back, fold).flush()
	INK.strand(b, [Vector2(-0.96 + lean, 1.4), Vector2(-1.06 + lean, 0.2), Vector2(-0.86 + lean, -0.28)], 0.06, 0.05, gold)
	INK.strand(b, [Vector2(0.96 + lean, 1.4), Vector2(1.06 + lean, 0.2), Vector2(0.86 + lean, -0.28)], 0.06, 0.05, gold)
	b.pen(EDGE, 0.8).poly(INK.spline([Vector2(-0.34 + yaw * 0.08, 0.6), Vector2(0.34 + yaw * 0.08, 0.6), Vector2(0.42 + lean, 1.35), Vector2(0.0 + lean, 1.7), Vector2(-0.42 + lean, 1.35)], 4, true), SAGE["shade"]).flush()
	for s in [-1.0, 1.0]:
		b.pen(EDGE, 0.7).poly(INK.spline([Vector2(s * 0.42 + lean, 1.0 + up), Vector2(s * 0.95 + lean, 1.3 + up), Vector2(s * 0.7 + lean, 2.1 + up), Vector2(0.02 * s + lean, 2.75 + up),
				Vector2(s * 0.22 + lean, 1.75 + up)], 4, true), warm if s < 0.0 else robe).flush()
		INK.strand(b, [Vector2(s * 0.42 + lean, 1.05 + up), Vector2(s * 0.25 + lean, 1.75 + up), Vector2(0.03 * s + lean, 2.66 + up)], 0.06, 0.06, gold, 4)
	b.pen(EDGE, 0.8).oval(Vector2(lean, 2.72 + up), 0.24, 0.24, gold).flush()
	INK.oval(b, Vector2(lean, 2.72 + up), 0.14, 0.14, Color("#FF3B4A"))
	INK.strand(b, [Vector2(lean, 2.98), Vector2(0.0, 4.4)], 0.05, 0.05, gold, 2)
	# Уши — под лицом, обруч — поверх.
	for s in [-1.0, 1.0]:
		var ear: Vector2 = Vector2(s * 0.68 - yaw * 0.12, 0.08)
		b.pen(EDGE, 0.9).oval(ear, 0.12, 0.24, SAGE["skin"], 0.12 * s).flush()
		INK.oval(b, ear, 0.06, 0.15, SAGE["shade"], 0.12 * s)
	face(b, SAGE, pose)
	var band: float = yaw * 0.2
	INK.strand(b, [Vector2(-0.655 + yaw * 0.05, -0.62), Vector2(-0.35 + band * 0.6, -0.74), Vector2(band, -0.775), Vector2(0.35 + band * 0.6, -0.74), Vector2(0.655 + yaw * 0.05, -0.62)], 0.045, 0.045, gold, 5)
	b.pen(EDGE, 0.6).oval(Vector2(band, -0.8), 0.11, 0.15, Color("#FF3B4A")).flush()
	INK.oval(b, Vector2(band - 0.03, -0.85), 0.035, 0.04, Color("#FFD2C0"))
	for s in [-1.0, 1.0]:
		var k: float = pose.get("lift", 1.0)
		var at: Vector2 = Vector2(s * 1.85, 4.1)
		var kind: String = "rest"
		var turn: float = PI + 0.1 * s
		if s < 0.0 and pose.get("hand", "rest") == "call":
			at = at.lerp(Vector2(-2.35, 1.6), k)
			kind = "open" if k > 0.4 else "flat"
			turn = lerpf(PI, -0.35, k)
		elif s > 0.0 and pose.get("hand", "rest") == "ask":
			at = at.lerp(Vector2(2.0, 3.0), k)
			kind = "open" if k > 0.4 else "flat"
			turn = lerpf(PI, PI * 0.3, k)
		sleeve(b, Vector2(s * 1.2 + lean, 2.0 + up), at, s, robe, fold, gold, 0.46, 1.6)
		hand(b, at, turn, 0.8, kind, s, SAGE["skin"], SAGE["shade"])
	for s in [-1.0, 1.0]:
		var arm: PackedVector2Array = INK.spline([Vector2(s * 1.4, 4.42), Vector2(s * 1.9, 4.28), Vector2(s * 2.4, 4.45), Vector2(s * 2.42, 4.9), Vector2(s * 2.0, 5.4), Vector2(s * 1.6, 5.2)], 4, true)
		b.pen(EDGE, 1.1).poly(arm, Color("#2B143F")).flush()
		INK.strand(b, [Vector2(s * 1.5, 4.5), Vector2(s * 1.92, 4.38), Vector2(s * 2.32, 4.52)], 0.06, 0.06, gold, 4)


## Сияние глаз мудреца (слой с наложением): вспышка, когда он узнаёт гостя, и ровный жар потом.
static func sage_light(b: INK.Brush, pose: Dictionary, k: float) -> void:
	if k <= 0.0:
		return
	var yaw: float = pose.get("yaw", 0.0)
	b.lamp = true
	for s in [-1.0, 1.0]:
		INK.glow(b, Vector2(yaw * 0.24 + s * 0.295, -0.06 + pose.get("pitch", 0.0) * 0.13), 0.55, Color(1.0, 0.12, 0.16, 0.8 * k), 6, 0.7)
	b.lamp = false


# ------------------------------------------------------------------ АДЕКВИТ
## Точки его тела — в трёх измерениях (x — вбок, y — вверх, z — вперёд), поэтому один скелет годится и для
## выхода в три четверти, и для вида анфас, и для поклона. Единица — примерно четверть роста.
class Rig3:
	var yaw: float = 0.0
	var tilt: float = 0.1
	var dist: float = 11.0

	func _init(new_yaw: float) -> void:
		yaw = new_yaw

	func turned(v: Vector3) -> Vector3:
		var x: float = v.x * cos(yaw) + v.z * sin(yaw)
		var z: float = -v.x * sin(yaw) + v.z * cos(yaw)
		return Vector3(x, v.y * cos(tilt) - z * sin(tilt), z * cos(tilt) + v.y * sin(tilt))

	func at(v: Vector3) -> Vector2:
		var p: Vector3 = turned(v)
		var s: float = dist / (dist - p.z)
		return Vector2(p.x * s, -p.y * s)

	func size(v: Vector3) -> float:
		return dist / (dist - turned(v).z)

	func depth(v: Vector3) -> float:
		return turned(v).z


const PINK: Color = Color("#F59CC4")
const PINK_DARK: Color = Color("#B9527F")
const PINK_DEEP: Color = Color("#7E2E5A")
const PINK_LIGHT: Color = Color("#FFD0E4")
const HOOF: Color = Color("#2B1A2E")
const STRIDE: float = 0.62
const STANCE: float = 0.64


## Сколько единиц проходит Адеквит за один полный шаг четырьмя ногами.
static func adekvit_step() -> float:
	return STRIDE / STANCE


## Стопа в шаге: доля phase полного круга → вперёд-назад и вверх.
static func _hoof(phase: float, gait: float) -> Vector2:
	var u: float = fposmod(phase, 1.0)
	if u < STANCE:
		return Vector2(lerpf(0.5, -0.5, u / STANCE) * STRIDE * gait, 0.0)
	var k: float = (u - STANCE) / (1.0 - STANCE)
	return Vector2(lerpf(-0.5, 0.5, INK.soft(k)) * STRIDE * gait, sin(k * PI) * 0.34 * gait)


static func _leg(rig: Rig3, side: float, z: float, phase: float, gait: float, lift: float) -> Array:
	var hoof: Vector2 = _hoof(phase, gait)
	var hip: Vector3 = Vector3(side * 0.25, 1.46 + lift, z)
	var ankle: Vector3 = Vector3(side * 0.27, 0.2 + hoof.y, z + hoof.x)
	# Колено — в плоскости «вперёд-вверх»: у передних ног вперёд, у задних назад.
	var bend: float = 1.0 if z > 0.0 else -1.0
	var knee: Vector2 = elbow(Vector2(hip.z, hip.y), Vector2(ankle.z, ankle.y), 0.7, 0.68, bend)
	return [hip, Vector3(side * 0.28, knee.y, knee.x), ankle, Vector3(side * 0.27, 0.0 + hoof.y, z + hoof.x + 0.03 * (1.0 if hoof.y < 0.01 else -1.0))]


static func _paint_leg(b: INK.Brush, rig: Rig3, leg: Array, far: bool) -> void:
	var skin: Color = PINK.lerp(PINK_DARK, 0.45) if far else PINK
	var hip: Vector2 = rig.at(leg[0])
	var knee: Vector2 = rig.at(leg[1])
	var ankle: Vector2 = rig.at(leg[2])
	var toe: Vector2 = rig.at(leg[3])
	var s: float = rig.size(leg[1])
	var down: Vector2 = (toe - ankle).normalized() if toe.distance_to(ankle) > 0.01 else Vector2.DOWN
	var across: Vector2 = down.orthogonal()
	b.pen().limb(hip, knee, 0.12 * s, 0.07 * s, skin).limb(knee, ankle, 0.066 * s, 0.05 * s, skin).flush()
	INK.strand(b, [hip + Vector2(0.045, 0.1), knee + Vector2(0.03, 0.0)], 0.04 * s, 0.03 * s, Color(PINK_DARK, 0.7), 2)
	INK.strand(b, [knee + Vector2(0.025, 0.0), ankle + Vector2(0.02, 0.0)], 0.028 * s, 0.022 * s, Color(PINK_DARK, 0.7), 2)
	b.pen().poly(PackedVector2Array([ankle - across * 0.075 * s, ankle + across * 0.075 * s, toe + across * 0.135 * s, toe - across * 0.135 * s]), HOOF).flush()
	INK.strand(b, [ankle - across * 0.05 * s, toe - across * 0.09 * s], 0.02 * s, 0.024 * s, Color("#6E5274"), 2)
	for joint in [knee, ankle]:
		var r: float = (0.105 if joint == knee else 0.075) * s
		b.pen(EDGE, 0.8).oval(joint, r, r, PINK_DARK).flush()
		INK.oval(b, joint + Vector2(-0.02, -0.02) * s, r * 0.55, r * 0.55, PINK_LIGHT)
		INK.oval(b, joint, r * 0.24, r * 0.24, PINK_DEEP)


static func _adekvit_frame(pose: Dictionary) -> Dictionary:
	var rig: Rig3 = Rig3.new(pose.get("yaw", 0.0))
	var walk: float = pose.get("walk", 0.0)
	var gait: float = pose.get("gait", 0.0)
	var bow: float = pose.get("bow", 0.0)
	var bob: float = 0.045 * gait * sin(walk * TAU * 2.0) + 0.015 * float(pose.get("breath", 0.0))
	var sway: float = pose.get("sway", 0.075 * gait * sin(walk * TAU + 0.5))
	return {"rig": rig, "walk": walk, "gait": gait, "bow": bow, "bob": bob, "sway": sway}


## Углы корпуса монитора side (−1 — слева для зрителя, 1 — справа) в мире скелета.
static func _case(frame: Dictionary, side: float, half: Vector2, z: float) -> Array:
	var hinge: Vector3 = Vector3(side * 0.6, 2.34 + frame["bob"], -0.02)
	var turn: float = frame["sway"] + side * 0.02
	var mid: Vector3 = Vector3(side * 1.16, 2.72 + frame["bob"], 0.1)
	var out: Array = []
	for corner in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var flat: Vector2 = Vector2(mid.x - hinge.x + corner.x * half.x, mid.y - hinge.y + corner.y * half.y).rotated(turn)
		out.append(Vector3(hinge.x + flat.x, hinge.y + flat.y, mid.z + z + side * 0.0))
	return out


const SCREEN_HALF: Vector2 = Vector2(0.608, 0.342)


## Четыре угла каждого экрана (слева и справа для зрителя) в местных координатах фигуры.
static func adekvit_screens(pose: Dictionary) -> Array:
	var frame: Dictionary = _adekvit_frame(pose)
	var out: Array = []
	for side in [-1.0, 1.0]:
		var quad: PackedVector2Array = PackedVector2Array()
		for v in _case(frame, side, SCREEN_HALF, 0.01):
			quad.append(frame["rig"].at(v))
		out.append(quad)
	return out


static func _monitor(b: INK.Brush, frame: Dictionary, side: float) -> void:
	var rig: Rig3 = frame["rig"]
	var body: Vector3 = Vector3(side * 0.14, 1.98 + frame["bob"], -0.05)
	var hinge: Vector3 = Vector3(side * 0.6, 2.34 + frame["bob"], -0.02)
	var half: Vector2 = SCREEN_HALF + Vector2(0.075, 0.075)
	var front: Array = _case(frame, side, half, 0.0)
	var back: Array = _case(frame, side, half * 0.82, -0.36)
	var mid: Vector3 = (back[0] + back[2]) * 0.5
	# Кронштейн: стойка от спины, шарнир, штанга к корпусу; рядом провод.
	b.pen().limb(rig.at(body), rig.at(hinge), 0.075, 0.065, Color("#8E88A8")).limb(rig.at(hinge), rig.at(mid), 0.065, 0.07, Color("#8E88A8")).flush()
	INK.strand(b, [rig.at(body + Vector3(side * 0.05, 0.02, -0.2)), rig.at(hinge + Vector3(side * 0.05, -0.32, -0.15)), rig.at(mid + Vector3(0, -0.2, 0))], 0.026, 0.026, Color("#241B3A"), 5)
	b.pen(EDGE, 0.9).oval(rig.at(hinge), 0.1, 0.1, Color("#5F5880")).flush()
	INK.oval(b, rig.at(hinge), 0.04, 0.04, Color("#D7D2EA"))
	# Корпус: задняя стенка, видимые бока, передняя рамка.
	var f: Array = []
	var r: Array = []
	for v in front:
		f.append(rig.at(v))
	for v in back:
		r.append(rig.at(v))
	var pen: INK.Pen = b.pen(EDGE, 1.1)
	pen.poly(PackedVector2Array(r), Color("#2E2747"))
	for k in 4:
		var next: int = (k + 1) % 4
		pen.poly(PackedVector2Array([f[k], f[next], r[next], r[k]]), [Color("#6B6390"), Color("#3B3358"), Color("#241D3A"), Color("#4A4270")][k])
	pen.poly(PackedVector2Array(f), Color("#4B4470"))
	pen.flush()
	var inset: PackedVector2Array = PackedVector2Array()
	for v in _case(frame, side, SCREEN_HALF + Vector2(0.03, 0.03), 0.005):
		inset.append(rig.at(v))
	INK.fill(b, inset, Color("#130E24"))
	INK.strand(b, [f[3], f[0], f[1]], 0.02, 0.02, Color("#9A92C4"), 1)
	var lamp_at: Array = _case(frame, side, Vector2(SCREEN_HALF.x, SCREEN_HALF.y + 0.053), 0.012)
	b.lamp = true
	INK.oval(b, rig.at(lamp_at[2]) + Vector2(-0.06, 0.0), 0.026, 0.026, Color("#7CFF9A"))
	b.lamp = false


## Всё, что за шеей: ноги, спина, кронштейны и корпуса мониторов (сами экраны — adekvit_screens()).
static func adekvit_body(b: INK.Brush, pose: Dictionary) -> void:
	var frame: Dictionary = _adekvit_frame(pose)
	var rig: Rig3 = frame["rig"]
	var walk: float = frame["walk"]
	var gait: float = frame["gait"]
	var bob: float = frame["bob"]
	# Порядок копыт в шаге: задняя левая, передняя левая, задняя правая, передняя правая.
	var legs: Array = []
	for spec in [[-1.0, -0.62, 0.0], [-1.0, 0.56, 0.25], [1.0, -0.62, 0.5], [1.0, 0.56, 0.75]]:
		legs.append(_leg(rig, spec[0], spec[1], walk + spec[2], gait, bob))
	legs.sort_custom(func(p: Array, q: Array) -> bool: return rig.depth(p[0]) < rig.depth(q[0]))
	var chest: Vector3 = Vector3(0.0, 1.66 + bob, 0.5)
	var belly: Vector3 = Vector3(0.0, 1.58 + bob, -0.02)
	var rump: Vector3 = Vector3(0.0, 1.66 + bob, -0.56)
	var middle: float = rig.depth(belly)
	for leg in legs:
		if rig.depth(leg[0]) < middle - 0.05:
			_paint_leg(b, rig, leg, true)
	for side in [-1.0, 1.0]:
		if rig.depth(Vector3(side, 2.0, 0.0)) <= rig.depth(Vector3(0.0, 2.0, 0.0)) + 0.3:
			_monitor(b, frame, side)
	# Туловище: грудь, живот, круп — одна гладкая бочка.
	var near_first: bool = rig.depth(chest) > rig.depth(rump)
	var line: Array = [rump, belly, chest] if near_first else [chest, belly, rump]
	var pts: PackedVector2Array = PackedVector2Array()
	var radii: PackedFloat32Array = PackedFloat32Array()
	for k in 9:
		var u: float = k / 8.0
		var v: Vector3 = (line[0] as Vector3).lerp(line[1], u * 2.0) if u < 0.5 else (line[1] as Vector3).lerp(line[2], u * 2.0 - 1.0)
		pts.append(rig.at(v))
		radii.append(lerpf(0.41, 0.385, sin(u * PI)) * rig.size(v))
	b.pen().tube(pts, radii, PINK).flush()
	var under: PackedVector2Array = PackedVector2Array()
	var thin: PackedFloat32Array = PackedFloat32Array()
	for k in 9:
		under.append(pts[k] + Vector2(0.05, 0.17) * (radii[k] / 0.4))
		thin.append(radii[k] * 0.56)
	INK.paint_tube(b, under, thin, PINK.lerp(PINK_DARK, 0.4))
	INK.strand(b, [pts[0] + Vector2(-0.08, -0.26), pts[4] + Vector2(-0.06, -0.25), pts[8] + Vector2(-0.1, -0.26)], 0.05, 0.07, Color(PINK_LIGHT, 0.85), 3)
	for leg in legs:
		if rig.depth(leg[0]) >= middle - 0.05:
			_paint_leg(b, rig, leg, false)
	# Сбруя с площадкой, к которой прикручены кронштейны.
	var strap: Array = []
	for a in [-1.25, -0.6, 0.0, 0.6, 1.25]:
		strap.append(rig.at(Vector3(sin(a) * 0.43, 1.58 + bob + cos(a) * 0.43, 0.02)))
	INK.strand(b, strap, 0.075, 0.075, Color("#3E3560"), 4)
	INK.strand(b, strap, 0.03, 0.03, Color("#8A80B4"), 4)
	for side in [-1.0, 1.0]:
		if rig.depth(Vector3(side, 2.0, 0.0)) > rig.depth(Vector3(0.0, 2.0, 0.0)) + 0.3:
			_monitor(b, frame, side)


## Где голова: стоя — над экранами, в поклоне — ниже них и ближе к зрителю.
static func adekvit_head_at(pose: Dictionary) -> Dictionary:
	var frame: Dictionary = _adekvit_frame(pose)
	var rig: Rig3 = frame["rig"]
	var bow: float = frame["bow"]
	var nod: float = 0.05 * frame["gait"] * sin(frame["walk"] * TAU * 2.0 + 1.1)
	var a: Vector3 = Vector3(0.0, 3.58, 1.18 + nod * 0.6)
	var mid: Vector3 = Vector3(0.0, 2.7, 2.9)
	var z: Vector3 = Vector3(0.0, 1.02, 2.15)
	var head: Vector3 = a.lerp(mid, bow).lerp(mid.lerp(z, bow), bow) + Vector3(0.0, frame["bob"] + nod * 0.4, 0.0)
	return {"at": rig.at(head), "size": 0.66 * rig.size(head), "world": head, "frame": frame}


## Шея и голова поверх экранов.
static func adekvit_front(b: INK.Brush, pose: Dictionary) -> void:
	var spot: Dictionary = adekvit_head_at(pose)
	var frame: Dictionary = spot["frame"]
	var rig: Rig3 = frame["rig"]
	var bow: float = frame["bow"]
	var bob: float = frame["bob"]
	var head: Vector3 = spot["world"]
	var root: Vector3 = Vector3(0.0, 1.78 + bob, 0.62)
	var low: Vector3 = Vector3(0.0, 2.3 + bob, 0.98).lerp(Vector3(0.0, 2.0 + bob, 1.2), bow)
	var high: Vector3 = head + Vector3(0.0, -0.6, -0.2).lerp(Vector3(0.0, 0.42, -0.5), bow)
	var keys: Array = [rig.at(root), rig.at(low), rig.at(high), rig.at(head + Vector3(0.0, -0.05, -0.18))]
	var neck: PackedVector2Array = INK.spline(keys, 6)
	b.pen().ribbon(neck, 0.29, 0.2, PINK).flush()
	var shadow: PackedVector2Array = PackedVector2Array()
	var shine: PackedVector2Array = PackedVector2Array()
	for p in neck:
		shadow.append(p + Vector2(0.09, 0.02))
		shine.append(p + Vector2(-0.1, 0.0))
	INK.paint_tube(b, shadow, PackedFloat32Array([0.12]), Color(PINK_DARK, 0.55))
	INK.paint_tube(b, shine, PackedFloat32Array([0.045]), Color(PINK_LIGHT, 0.8))
	# Складки шеи — кольца, как у гофры: шея гнётся.
	for k in range(4, neck.size() - 6, 3):
		var d: Vector2 = (neck[k + 1] - neck[k - 1]).normalized()
		var r: float = lerpf(0.29, 0.2, float(k) / neck.size()) * 0.86
		INK.strand(b, [neck[k] - d.orthogonal() * r, neck[k] + d * 0.05, neck[k] + d.orthogonal() * r], 0.018, 0.018, Color(PINK_DARK, 0.75), 3)
	b.push(spot["at"], Vector2(spot["size"], spot["size"]), pose.get("tilt", 0.0))
	adekvit_head(b, pose)
	b.pop()


## Голова: сверху свои красные глаза под чёлкой, ниже раскрытая пасть-рамка, в ней человеческое лицо.
## Единица — половина высоты головы. inner — поза внутреннего лица (как у face()).
static func adekvit_head(b: INK.Brush, pose: Dictionary) -> void:
	var yaw: float = clampf(sin(pose.get("yaw", 0.0) + pose.get("turn_head", 0.0)), -0.95, 0.95)
	var pitch: float = pose.get("pitch", 0.0) + float(pose.get("bow", 0.0)) * 0.55
	var px: float = b.px()
	var narrow: float = 1.0 - 0.24 * absf(yaw)
	var ring: Vector2 = Vector2(yaw * 0.4, 0.24 + pitch * 0.08)
	var outer: Vector2 = Vector2(0.68 * narrow, 0.82 * (1.0 - 0.14 * absf(pitch)))
	var hole: Vector2 = Vector2(0.5 * narrow, 0.655 * (1.0 - 0.16 * absf(pitch)))
	var top: Vector2 = Vector2(yaw * 0.06, -0.54 + pitch * 0.06)
	# Череп и вытянутая морда: овалы от затылка к рамке сливаются в одну мягкую форму.
	var pen: INK.Pen = b.pen(EDGE, 1.1)
	pen.oval(top, 0.6, 0.5, PINK)
	for k in 4:
		var u: float = k / 3.0
		pen.oval(Vector2(yaw * 0.06, 0.0).lerp(ring, u), lerpf(0.6, outer.x, u), lerpf(0.62, outer.y, u), PINK)
	pen.flush()
	INK.oval(b, ring + Vector2(0.09, 0.06), outer.x * 0.94, outer.y * 0.95, Color(PINK_DARK, 0.42))
	INK.oval(b, ring + Vector2(-0.03, -0.02), outer.x * 0.95, outer.y * 0.95, PINK)
	INK.strand(b, [ring + Vector2(-outer.x * 0.84, -outer.y * 0.2), ring + Vector2(-outer.x * 0.8, outer.y * 0.3), ring + Vector2(-outer.x * 0.5, outer.y * 0.74)], 0.05, 0.035, Color(PINK_LIGHT, 0.9), 5)
	INK.oval(b, top + Vector2(-0.24, -0.16), 0.2, 0.14, Color(PINK_LIGHT, 0.7), -0.4)
	INK.oval(b, top + Vector2(0.34, 0.02), 0.2, 0.36, Color(PINK_DARK, 0.3))
	# Ноздри на верхней губе — между своими глазами и лицом внутри.
	for s in [-1.0, 1.0]:
		INK.oval(b, Vector2(ring.x + s * 0.1 * narrow, ring.y - outer.y + 0.1), 0.036, 0.026, PINK_DEEP, 0.4 * s)
	# Пасть и лицо внутри неё.
	INK.oval(b, ring, hole.x + 0.055, hole.y + 0.055, PINK_DEEP, 0.0, 34)
	INK.oval(b, ring, hole.x, hole.y, Color("#2A0A1E"), 0.0, 34)
	INK.oval(b, ring + Vector2(0.0, 0.05), hole.x * 0.93, hole.y * 0.9, Color("#5A1838"), 0.0, 30)
	var inner: Dictionary = pose.get("inner", {}).duplicate()
	inner["yaw"] = clampf(yaw * 0.75 + float(inner.get("yaw", 0.0)), -0.8, 0.8)
	inner["pitch"] = pitch * 0.6 + float(inner.get("pitch", 0.0))
	inner["edge_col"] = Color("#5A1838")
	b.push(ring + Vector2(yaw * 0.03, 0.015), Vector2(0.585 * narrow, 0.6 * (hole.y / 0.655)))
	face(b, INNER, inner)
	b.pop()
	# Мягкая губа рамки чуть прикрывает край лица.
	var lip: PackedVector2Array = INK.ellipse(ring, hole.x + 0.01, hole.y + 0.01, 0.0, 34)
	lip.append(lip[0])
	INK.paint_tube(b, lip, PackedFloat32Array([0.05]), Color("#E06C9E"))
	INK.strand(b, [ring + Vector2(-hole.x * 0.72, -hole.y * 0.72), ring + Vector2(-hole.x * 1.02, 0.0), ring + Vector2(-hole.x * 0.72, hole.y * 0.72)], 0.018, 0.018, Color(PINK_LIGHT, 0.95), 6)
	INK.strand(b, [ring + Vector2(-hole.x * 0.6, hole.y * 0.84), ring + Vector2(0.0, hole.y * 1.03), ring + Vector2(hole.x * 0.6, hole.y * 0.84)], 0.022, 0.022, Color(PINK_LIGHT, 0.85), 6)
	# Собственные глаза: красные, спокойные, под тяжёлыми веками.
	var own: float = clampf(pose.get("own_blink", 0.0), 0.0, 1.0)
	var gaze: Vector2 = pose.get("own_gaze", Vector2.ZERO)
	for s in [-1.0, 1.0]:
		var far: float = maxf(0.0, yaw * s)
		var e: Vector2 = Vector2(yaw * 0.24 + s * 0.29 * (1.0 - 0.25 * far), -0.66 + pitch * 0.12)
		var r: float = 0.142 * (1.0 - 0.16 * far)
		b.pen(EDGE, 0.8).oval(e, r * 1.12, r * 1.08, PINK_DARK).flush()
		INK.oval(b, e, r, r, Color("#FFE9E4"))
		INK.oval(b, e + gaze * r * 0.35, r * 0.78, r * 0.8, Color("#E4182E"))
		INK.oval(b, e + gaze * r * 0.35 + Vector2(0.0, r * 0.26), r * 0.5, r * 0.36, Color("#FF6A5A"))
		INK.oval(b, e + gaze * r * 0.4, r * 0.34, r * 0.38, Color("#23040E"))
		INK.oval(b, e + Vector2(-r * 0.3, -r * 0.3), r * 0.17, r * 0.17, Color("#FFFFFF"))
		var cover: float = lerpf(0.36, 1.02, own)
		var lid: PackedVector2Array = PackedVector2Array()
		for k in 13:
			var a: float = PI + PI * k / 12.0
			lid.append(e + Vector2(cos(a) * r * 1.1, sin(a) * r * 1.08))
		var line_y: float = lerpf(-1.0, 1.0, cover) * r
		lid.append(e + Vector2(r * 1.1, line_y))
		lid.append(e + Vector2(0.0, line_y + r * 0.1))
		lid.append(e + Vector2(-r * 1.1, line_y))
		var ball: PackedVector2Array = INK.ellipse(e, r * 1.1, r * 1.08, 0.0, 26)
		for piece in Geometry2D.intersect_polygons(PackedVector2Array([e + Vector2(-r * 1.3, -r * 1.3), e + Vector2(r * 1.3, -r * 1.3), e + Vector2(r * 1.3, line_y),
				e + Vector2(0.0, line_y + r * 0.12), e + Vector2(-r * 1.3, line_y)]), ball):
			INK.fill(b, piece, PINK.lerp(PINK_DARK, 0.25))
		INK.strand(b, [e + Vector2(-r * 1.05, line_y), e + Vector2(0.0, line_y + r * 0.12), e + Vector2(r * 1.05, line_y)], maxf(0.018, px * 0.5), maxf(0.018, px * 0.5), Color("#3A1026"), 4)
	# Короткая чёрная чёлка.
	var shift: float = yaw * 0.16
	var fringe: PackedVector2Array = PackedVector2Array()
	for k in 9:
		var a: float = lerpf(-2.72, -0.42, k / 8.0)
		fringe.append(top + Vector2(cos(a) * 0.62 + shift * 0.2, sin(a) * 0.56 - 0.02))
	var tips: int = 8
	for k in range(tips, -1, -1):
		var u: float = float(k) / tips
		var x: float = lerpf(-0.47, 0.47, u) + shift
		var y: float = -0.845 + pitch * 0.1 + 0.06 * absf(u - 0.5) * 2.0
		fringe.append(Vector2(x + 0.02, y + (0.075 if k % 2 == 0 else -0.045)))
	b.pen(EDGE, 0.8).poly(fringe, Color("#17111F")).flush()
	for k in 5:
		var x: float = lerpf(-0.36, 0.36, k / 4.0)
		INK.strand(b, [top + Vector2(x * 0.75 + shift * 0.4, -0.5 + absf(x) * 0.25), Vector2(x + shift, -0.87 + pitch * 0.1)], px * 0.4, px * 0.4, Color("#5B4C78", 0.9), 2)


## Красный отблеск его глаз (слой с наложением).
static func adekvit_light(b: INK.Brush, pose: Dictionary, k: float) -> void:
	var spot: Dictionary = adekvit_head_at(pose)
	var yaw: float = clampf(sin(pose.get("yaw", 0.0)), -0.95, 0.95)
	b.lamp = true
	b.push(spot["at"], Vector2(spot["size"], spot["size"]))
	for s in [-1.0, 1.0]:
		INK.glow(b, Vector2(yaw * 0.24 + s * 0.29, -0.66 + float(pose.get("bow", 0.0)) * 0.07), 0.3, Color(1.0, 0.1, 0.14, 0.45 * k), 5)
	b.pop()
	b.lamp = false
