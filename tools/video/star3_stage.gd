extends RefCounted
## Декорации и планы «Звёздного зёрнышка 3» (docs/video_star_seed_3.md).

const INK: GDScript = preload("res://tools/video/star3_ink.gd")
const CAST: GDScript = preload("res://tools/video/star3_cast.gd")

const LAYERS: Array = ["sky", "sky+", "back", "back+", "main", "main+", "front", "front+", "top"]
const LOOK: Dictionary = {"water_tint": Vector3(0.05, 0.06, 0.18), "water_mirror": 0.62, "water_fade": 0.006,
		"ripple": 1.0, "bloom_gain": 0.55, "levels": 30.0, "gain": Vector3.ONE, "lift": Vector3.ZERO, "satur": 1.0,
		"dim": 0.0, "dim_col": Vector3(0.02, 0.01, 0.06)}

var plan: Dictionary = {}
var tall: bool = false
var id: String = ""
var shot: Dictionary = {}
var t: float = 0.0
var clock: float = 0.0
var over_zoom: float = 3.0
var raster: float = 1.0


func setup(new_plan: Dictionary, is_tall: bool) -> void:
	plan = new_plan
	tall = is_tall


func open(name: String) -> bool:
	id = name
	shot = plan.get("shots", {}).get(name, {"dur": 4.0})
	return has_method("_paint_" + name)


func length() -> float:
	return float(shot.get("dur", 4.0))


func at(new_t: float) -> void:
	t = new_t
	clock = float(shot.get("clock", 0.0)) + t


func view() -> Dictionary:
	var v: Dictionary = call("_view_" + id)
	raster = v.get("zoom", 1.0)
	return v


func look() -> Dictionary:
	return call("_look_" + id) if has_method("_look_" + id) else {}


func back() -> Dictionary:
	return call("_back_" + id) if has_method("_back_" + id) else {}


func paint(layer: String, c: CanvasItem) -> void:
	if id == "":
		return
	call("_paint_" + id, layer, INK.Brush.new(c, raster if layer != "over" else over_zoom))


# ------------------------------------------------------------------ ПРОБЫ
func _view_T_FACES() -> Dictionary:
	return {"at": Vector2(0, 0), "zoom": 1.0}


func _paint_T_FACES(layer: String, b: INK.Brush) -> void:
	if layer == "sky":
		INK.shade(b, Rect2(-330, -190, 660, 380), Color("#1B1550"), Color("#3A2A80"))
	if layer != "main":
		return
	var looks: Array = [CAST.GUEST, CAST.SAGE, CAST.INNER, CAST.blue_look(1, 0.5), CAST.blue_look(2, 0.8), CAST.blue_look(0, 0.2)]
	for n in 6:
		var pose: Dictionary = {"yaw": [0.0, -0.5, 0.6, 0.0, 0.3, 0.0][n], "blink": [0.0, 0.15, 0.0, 0.0, 0.5, 1.0][n],
				"mouth": [0.0, 0.0, 0.5, 1.0, 0.3, 0.0][n], "brow": [0.0, -0.8, 0.3, 0.6, 0.0, 0.0][n], "glow": 1.0 if n == 1 else 0.0,
				"third": 1.0 if n == 4 else 0.0}
		b.push(Vector2(-250 + (n % 3) * 170, -85 + (n / 3) * 180), Vector2(72, 72))
		CAST.face(b, looks[n], pose)
		b.pop()
	for n in 6:
		b.push(Vector2(210 + (n % 3) * 40, -120 + (n / 3) * 60), Vector2(17, 17))
		CAST.face(b, looks[n], {"mouth": 0.6 * (n % 2), "yaw": 0.4 * ((n % 3) - 1)})
		b.pop()
		b.push(Vector2(200 + n * 22, 60), Vector2(9, 9))
		CAST.face(b, looks[n], {"mouth": 0.6 * (n % 2)})
		b.pop()


func _view_T_FOLK() -> Dictionary:
	return {"at": Vector2(0, 0), "zoom": 1.0}


func _paint_T_FOLK(layer: String, b: INK.Brush) -> void:
	if layer == "sky":
		INK.shade(b, Rect2(-330, -190, 660, 380), Color("#120E38"), Color("#2A2068"))
	b.light(Color(0.86, 0.86, 1.0))
	var guest: Dictionary = {"yaw": 0.35, "breath": 0.5, "hand": "offer", "lift": 1.0}
	var hush: Dictionary = {"yaw": 0.2, "hand": "hush", "lift": 1.0, "blink": 0.2, "seat": false}
	var sage: Dictionary = {"turn": 0.0, "glow": 1.0, "yaw": -0.3, "hand": "call"}
	b.push(Vector2(-215, -92), Vector2(30, 30))
	if layer == "main":
		CAST.guest(b, guest)
	if layer == "main+":
		CAST.guest_chair_light(b, 1.0, t)
	b.pop()
	b.push(Vector2(-10, -92), Vector2(30, 30))
	if layer == "main":
		CAST.sage(b, sage)
	if layer == "main+":
		CAST.sage_light(b, sage, 1.0)
	b.pop()
	if layer == "main":
		b.push(Vector2(210, -60), Vector2(62, 62))
		CAST.guest(b, hush)
		b.pop()


func _view_T_TURN() -> Dictionary:
	return {"at": Vector2(0, 0), "zoom": 1.0}


func _paint_T_TURN(layer: String, b: INK.Brush) -> void:
	if layer == "sky":
		INK.shade(b, Rect2(-330, -190, 660, 380), Color("#120E38"), Color("#2A2068"))
	if layer != "main":
		return
	b.light(Color(0.86, 0.86, 1.0))
	for n in 6:
		b.push(Vector2(-265 + n * 106, -50), Vector2(16, 16))
		CAST.sage(b, {"turn": [PI, 2.6, 2.0, 1.35, 0.7, 0.0][n], "glow": 1.0})
		b.pop()


func _view_T_ADEKVIT() -> Dictionary:
	return {"at": Vector2(0, 0), "zoom": 1.0}


func _paint_T_ADEKVIT(layer: String, b: INK.Brush) -> void:
	if layer == "sky":
		INK.shade(b, Rect2(-330, -190, 660, 380), Color("#120E38"), Color("#2A2068"))
	b.light(Color(0.9, 0.88, 1.0))
	var poses: Array = [{"yaw": 1.0, "walk": 0.1, "gait": 1.0}, {"yaw": 0.0, "walk": 0.4, "gait": 1.0}, {"yaw": 0.0, "bow": 1.0}]
	for n in 3:
		b.push(Vector2(-200 + n * 200, 160), Vector2(72, 72) if n > 0 else Vector2(66, 66))
		if layer == "main":
			CAST.adekvit_body(b, poses[n])
			for quad in CAST.adekvit_screens(poses[n]):
				b.lamp = true
				INK.fill(b, quad, Color("#2C9BD8"))
				b.lamp = false
			CAST.adekvit_front(b, poses[n])
		b.pop()


func _view_T_HEAD() -> Dictionary:
	return {"at": Vector2(0, 0), "zoom": 1.0}


func _paint_T_HEAD(layer: String, b: INK.Brush) -> void:
	if layer == "sky":
		INK.shade(b, Rect2(-330, -190, 660, 380), Color("#120E38"), Color("#2A2068"))
	if layer != "main":
		return
	b.light(Color(0.92, 0.9, 1.0))
	b.push(Vector2(-150, 0), Vector2(150, 150))
	CAST.adekvit_head(b, {"inner": {"mouth": 0.5}})
	b.pop()
	b.push(Vector2(150, 0), Vector2(110, 110))
	CAST.adekvit_head(b, {"yaw": 0.9, "inner": {"mouth": 0.0, "blink": 0.2}})
	b.pop()
