extends "res://tools/video/star3_folk.gd"
## Актёры коротких вертикальных роликов по «Звёздному зёрнышку» (tools/video/star_shorts_director.py).
## Гость, Мудрец, лица на стене и облака — из третьей части (tools/video/star3_folk.gd), здесь к ним
## Зелёнчик с рожицами и свободными лапками, хозяин огромной лапы из воды, лицо, которое не кот,
## и выросшее зёрнышко.
##
## Манера та же: пиксель рисунка = пиксель мира (у великанов — вдвое крупнее, как Большой Мур),
## плоские пятна в 2–3 тона, тёмный контур.

const LOOK_ZEL: int = 8785
const DEEP_OUT: Color = Color("#1E2440")                     ## контур хозяина лапы
const MUZZLE: Array = [Color("#A9BAE8"), Color("#8398D4"), Color("#6478B4")]
const SPECK: Color = Color("#FFE7A0")                        ## звёздочки на шерсти, глаза великана
const GOLD_FUR: Array = [Color("#FFE9A0"), Color("#F6C85A"), Color("#D9983E")]
const GOLD_OUT: Color = Color("#6A3A24")
const CREAM: Array = [Color("#FFFBEA"), Color("#FFF0C4"), Color("#F2D592")]
const SOIL: Array = [Color("#9A6B4A"), Color("#7A5038"), Color("#573626")]
const GREEN: Array = [Color("#8EDB5A"), Color("#4FAE3C"), Color("#2F7A34")]
const GREEN_OUT: Color = Color("#1E4A28")
const DROP: Array = [Color("#C8F0FF"), Color("#6CC0F0")]
const GHOST_INK: Color = Color("#7A62C8")                    ## обводка котика без имени
const GHOST_EYE: Color = Color("#2E2258")
const NO_LINE: Color = Color(0.0, 0.0, 0.0, 0.0)
const FLAME: Array = [[Color("#FFF3B0"), Color("#FF9A3C"), Color("#E8452F")],
		[Color("#EFFFFA"), Color("#7FE6D2"), Color("#3FA8C8")]]

## Значки, что взлетают над героями: сердечко, нотки, «z», «!», «?».
const SIGNS: Dictionary = {
	"heart": [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."],
	"note": ["..###", "..#.#", "..#..", ".##..", "###..", ".#..."],
	"notes": [".#####", ".#...#", ".#...#", "##..##", "##..##"],
	"z": ["####", "..#.", ".#..", "####"],
	"!": ["##", "##", "##", "##", "..", "##"],
	"?": [".###.", "#...#", "...#.", "..#..", ".....", "..#.."],
	"star": ["...#...", "..###..", "#######", ".#####.", ".##.##."],
	"drop": [".#.", ".#.", "###", "###", ".#."],
}

## Лицо, которое не кот: та же голова без кошачьих ушей, нос большой и тёмный (половина строки).
const DOG: Array = [
	".........",
	".........",
	"....ooooo",
	"..ooBBBBB",
	".oBBBBBBB",
	"oBBBBBBBB",
	"oBbbbBBBB",
	"oB...BBBB",
	"oB...BBBB",
	"oBBBBBNNN",
	"oBBBBBBNN",
	"oBBBBBBBB",
	".oBBBBBBB",
	"..oBBBBBB",
	"...oooooo",
]
const DOG_INK: Dictionary = {
	"o": Color("#1E2A4A"), "B": Color("#5B7BC8"), "b": Color("#2E4480"), "N": Color("#1E2A4A"),
}

var _lean: float = 0.0                       ## наклон рисунка, радианы (кресла в гонке)
var _jolt: Array = [0.0, 1.0, 1.0]           ## тряска камеры: сила в px мира, прошло, длится


# ------------------------------------------------------------------ ПРИКАЗЫ

## К приказам третьей части: {"sweep": true, "keep": [начала имён]} — убрать всех, кроме названных;
## {"shake": px, "sec"} — тряхнуть камеру. Россыпь (kind "burst") с занятым именем начинается заново.
func order(o: Dictionary) -> void:
	if o.has("sweep"):
		var keep: Array = o.get("keep", [])
		actors.assign(actors.filter(func(a: Actor) -> bool:
			return keep.any(func(head) -> bool: return a.name.begins_with(String(head)))))
		return
	if o.has("shake"):
		_jolt = [float(o["shake"]), 0.0, maxf(0.001, float(o.get("sec", 0.4)))]
		return
	if String(o.get("kind", "")) == "burst":
		actors.erase(find(String(o.get("name", ""))))
	super(o)


func _process(delta: float) -> void:
	super(delta)
	actors.assign(actors.filter(func(a: Actor) -> bool:
		return a.kind != "burst" or a.age < a.v("life", 1.0)))


func _tick_lens(delta: float) -> void:
	super(delta)
	if _lens.is_empty() or float(_jolt[1]) >= float(_jolt[2]):
		return
	_jolt[1] = float(_jolt[1]) + delta
	var left: float = 1.0 - clampf(float(_jolt[1]) / float(_jolt[2]), 0.0, 1.0)
	var t: float = float(_jolt[1]) * 60.0
	var hero: Node = get_tree().current_scene.get("player")
	var cam: Camera2D = hero.get("camera") if hero != null else null
	if cam == null:
		return
	cam.global_position = (_lens["at"] as Vector2) + Vector2(sin(t * 1.9), cos(t * 2.3)) * float(_jolt[0]) * left
	cam.force_update_scroll()


func head_of(who: String) -> Vector2:
	var a: Actor = find(who)
	if a != null and a.kind == "cat":
		return a.at + Vector2(0.0, -30.0 - a.v("hop"))
	return super(who)


func _place(cv: CanvasItem, at: Vector2, face: int = 1, zoom: float = 1.0) -> void:
	cv.draw_set_transform(at.round(), _lean * float(face), Vector2(float(face), 1.0) * zoom)


## Одинаковое «случайное» число от 0 до 1 для частицы i: рисунок кадра зависит только от времени.
static func _rnd(i: int, salt: float) -> float:
	return fposmod(sin(float(i) * 12.9898 + salt * 78.233) * 43758.5453, 1.0)


# ------------------------------------------------------------------ ЗЕЛЁНЧИК

## Котик с мимикой. Числа: look, sit, walk, gait, work, air, hop (прыжок, px), tilt (наклон от ступней,
## °), spin (кувырок вокруг живота, °), wide и tall (сжатие), wet (мокрый 0…1), hide (не рисовать);
## arms: 1 — передняя лапка поднята, 2 — обе вверх, 3 — гладит или стучит, 4 — лапки на щеках,
## 5 — указывает вниз; mood: 1 — рад, 2 — потрясён (gx, gy — куда смотрит), 3 — «ну-ну»,
## 4 — глаза закрыты, 5 — грустит, 6 — глаза сияют; gape — рот открыт, smile — улыбка.
func _paint_cat(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var look: int = int(a.v("look", LOOK_ZEL))
	var fur: Color = Avatar.cat_coat(look)["base"]
	var wet: float = a.v("wet")
	var style: Dictionary = {"shadow": false}
	if wet > 0.01:
		style["tint"] = Color("#3A6E9A")
		style["tint_k"] = 0.34 * wet
		fur = fur.lerp(style["tint"], 0.34 * wet)
	var sit: bool = a.v("sit") > 0.5
	var turn: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face) * a.v("wide", 1.0), a.v("tall", 1.0)) * a.v("zoom", 1.0), 0.0,
			(a.at - Vector2(0.0, a.v("hop"))).round())
	turn = turn.translated_local(Vector2(0.0, -8.0 if sit else -11.0)).rotated_local(deg_to_rad(a.v("spin")))
	cv.draw_set_transform_matrix(turn)
	var pose: int = Avatar.POSE_SIT if sit else Avatar.POSE_STAND
	var lay: Dictionary = Avatar.layout(look, 1, a.phase * TAU, a.age, a.v("walk"), a.v("air") > 0.5,
			a.v("work") > 0.5, pose)
	var arms: int = int(roundf(a.v("arms")))
	var by: float = (lay["torso"] as Rect2).position.y
	if arms > 0:
		# Свои лапки: нарисованные игрой прячем за тело.
		lay = lay.duplicate()
		lay["arm"] = Rect2(0.0, by + 4.0, 1.0, 1.0)
		lay["glove"] = Rect2(0.0, by + 5.0, 1.0, 1.0)
		lay["arm_over"] = false
		if arms == 2 or arms == 4:
			lay["arm_back"] = Rect2(-2.0, by + 3.0, 1.0, 1.0)
	if arms == 2:
		_limb(cv, [Rect2(-11.0, by + 1.0, 8.0, 3.0), Rect2(-12.0, by - 3.0, 3.0, 6.0)],
				Rect2(-12.0, by - 6.0, 3.0, 4.0), fur.darkened(0.12), true)
	Avatar.draw(cv, lay, look, style)
	_mood(cv, a, lay, fur)
	match arms:
		1, 2:
			_limb(cv, [Rect2(4.0, by + 1.0, 8.0, 3.0), Rect2(9.0, by - 3.0, 3.0, 6.0)],
					Rect2(9.0, by - 6.0, 3.0, 4.0), fur, true)
		3:
			var stroke: float = roundf(sin(a.age * a.v("beat", 11.0)) * a.v("swing", 2.0))
			_limb(cv, [Rect2(4.0, by + 1.0, 7.0, 3.0)], Rect2(11.0, by - 1.0 + stroke, 3.0, 5.0), fur, false)
		4:
			_limb(cv, [Rect2(4.0, by + 1.0, 4.0, 4.0)], Rect2(5.0, by - 4.0, 3.0, 5.0), fur, false)
			_limb(cv, [Rect2(-7.0, by + 1.0, 3.0, 4.0)], Rect2(-6.0, by - 4.0, 3.0, 5.0), fur, false)
		5:
			_limb(cv, [Rect2(4.0, by + 2.0, 5.0, 3.0)], Rect2(8.0, by + 4.0, 3.0, 4.0), fur, false)
	if wet > 0.3:
		for i in 5:
			var k: float = fposmod(a.age * 1.4 + float(i) * 0.23, 1.0)
			_fill(cv, [Rect2(Vector2(-7.0 + float(i) * 3.4, -1.0 + k * k * 13.0).round(), Vector2(1.0, 2.0))], DROP[i % 2])


## Лапка: рукав шерсти и ладошка; up — видна розовая подушечка.
func _limb(cv: CanvasItem, arm: Array, paw: Rect2, fur: Color, up: bool) -> void:
	_part(cv, arm + [paw], fur)
	if up:
		_fill(cv, [Rect2(paw.position.x + 1.0, paw.position.y + 1.0, 1.0, 2.0)], PAD)
	else:
		_fill(cv, [Rect2(paw.end.x - 2.0, paw.end.y - 1.0, 2.0, 1.0)], PAD)


func _mood(cv: CanvasItem, a: Actor, lay: Dictionary, fur: Color) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	var mood: int = int(roundf(a.v("mood")))
	var blink: bool = (mood == 0 or mood == 5) and fmod(a.age + 0.9, 3.4) < 0.12
	if blink or mood in [1, 2, 4]:
		_fill(cv, [lay["eye_b"], lay["eye_f"]], fur)
	if blink or mood == 4:
		_fill(cv, [Rect2(-3.0, hy + 4.0, 1.0, 1.0), Rect2(-2.0, hy + 5.0, 2.0, 1.0), Rect2(0.0, hy + 4.0, 1.0, 1.0),
				Rect2(2.0, hy + 4.0, 1.0, 1.0), Rect2(3.0, hy + 5.0, 2.0, 1.0), Rect2(5.0, hy + 4.0, 1.0, 1.0)], OUT)
	match mood:
		1:
			_fill(cv, [Rect2(-3.0, hy + 5.0, 1.0, 2.0), Rect2(-2.0, hy + 4.0, 2.0, 1.0), Rect2(0.0, hy + 5.0, 1.0, 2.0),
					Rect2(2.0, hy + 5.0, 1.0, 2.0), Rect2(3.0, hy + 4.0, 2.0, 1.0), Rect2(5.0, hy + 5.0, 1.0, 2.0)], OUT)
			_fill(cv, [Rect2(-5.0, hy + 7.0, 2.0, 1.0), Rect2(3.0, hy + 8.0, 2.0, 1.0)], PAD)
		2:
			var g: Vector2 = Vector2(roundf(a.v("gx")), roundf(a.v("gy")))
			_part(cv, [Rect2(-4.0, hy + 2.0, 4.0, 5.0)], Color.WHITE)
			_part(cv, [Rect2(2.0, hy + 2.0, 4.0, 5.0)], Color.WHITE)
			_fill(cv, [Rect2(-2.0 + g.x, hy + 4.0 + g.y, 1.0, 2.0), Rect2(4.0 + g.x, hy + 4.0 + g.y, 1.0, 2.0)], OUT)
		3:
			_fill(cv, [Rect2(-3.0, hy + 3.0, 4.0, 2.0), Rect2(2.0, hy + 3.0, 4.0, 2.0)], fur)
			_fill(cv, [Rect2(-3.0, hy + 4.0, 4.0, 1.0), Rect2(2.0, hy + 4.0, 4.0, 1.0)], OUT)
		5:
			_fill(cv, [Rect2(-3.0, hy + 2.0, 1.0, 1.0), Rect2(-2.0, hy + 1.0, 2.0, 1.0),
					Rect2(2.0, hy + 1.0, 2.0, 1.0), Rect2(4.0, hy + 2.0, 1.0, 1.0)], OUT)
		6:
			for e in [Rect2(-3.0, hy + 2.0, 3.0, 5.0), Rect2(2.0, hy + 2.0, 4.0, 5.0)]:
				_fill(cv, [e], OUT)
				_fill(cv, [Rect2(e.position, Vector2(2.0, 2.0)), Rect2(e.end - Vector2(1.0, 2.0), Vector2(1.0, 1.0))], Color.WHITE)
			_fill(cv, [Rect2(-5.0, hy + 7.0, 2.0, 1.0), Rect2(3.0, hy + 8.0, 2.0, 1.0)], PAD)
	if a.v("gape") > 0.5:
		_fill(cv, [Rect2(4.0, hy + 7.0, 3.0, 4.0)], OUT)
		_fill(cv, [Rect2(4.0, hy + 9.0, 3.0, 1.0)], PAD)
	elif a.says():
		_fill(cv, [Rect2(4.0, hy + 8.0, 3.0, 2.0)], OUT)
		_fill(cv, [Rect2(5.0, hy + 9.0, 1.0, 1.0)], PAD)
	elif a.v("smile") > 0.5:
		_fill(cv, [Rect2(3.0, hy + 8.0, 1.0, 1.0), Rect2(4.0, hy + 9.0, 2.0, 1.0), Rect2(6.0, hy + 8.0, 1.0, 1.0)], OUT)
	elif mood == 5:
		_fill(cv, [Rect2(4.0, hy + 9.0, 1.0, 1.0), Rect2(5.0, hy + 8.0, 1.0, 1.0)], OUT)


# ------------------------------------------------------------------ ХОЗЯИН ЛАПЫ

## Огромная звёздная лапа ладошкой к зрителю (rise 0…1): рисуется за тайлами и водой.
func _paint_hand(cv: CanvasItem, a: Actor) -> void:
	var high: float = a.v("high", 148.0)
	_place(cv, a.at - Vector2(0.0, roundf(a.v("rise") * high)), a.face, 2.0)
	cv.draw_texture(_hand(), Vector2(-22.0, -4.0))


func _hand() -> ImageTexture:
	if not _arts.has("hand"):
		var s: Sketch = Sketch.new(Rect2(-22.0, -4.0, 44.0, 90.0))
		s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(-9.0, 22.0, 18.0, 64.0), Color.WHITE), STAR_FUR, DEEP_OUT)
		for toe in [[-13.0, 11.0, 5.5], [13.0, 11.0, 5.5], [-5.0, 5.0, 6.0], [5.0, 5.0, 6.0]]:
			s.part(func(c: PixelCanvas) -> void: c.draw_circle(Vector2(toe[0], toe[1]), toe[2], Color.WHITE), STAR_FUR, DEEP_OUT)
		s.part(func(c: PixelCanvas) -> void:
			c.draw_circle(Vector2(0.0, 21.0), 13.5, Color.WHITE)
			c.draw_rect(Rect2(-9.0, 26.0, 18.0, 10.0), Color.WHITE), STAR_FUR, DEEP_OUT)
		s.dab(Rect2(-8.0, 33.0, 16.0, 6.0), STAR_FUR[1])
		for bean in [[-13.0, 9.0], [13.0, 9.0], [-5.0, 3.0], [5.0, 3.0]]:
			s.part(func(c: PixelCanvas) -> void:
				c.draw_rect(Rect2(float(bean[0]) - 2.0, float(bean[1]) - 1.0, 4.0, 5.0), Color.WHITE)
				c.draw_rect(Rect2(float(bean[0]) - 1.0, float(bean[1]) - 2.0, 2.0, 7.0), Color.WHITE), [PAD, PAD, PAD_D], NO_LINE)
		s.part(func(c: PixelCanvas) -> void:
			c.draw_circle(Vector2(0.0, 19.0), 5.5, Color.WHITE)
			c.draw_circle(Vector2(-5.0, 24.0), 4.5, Color.WHITE)
			c.draw_circle(Vector2(5.0, 24.0), 4.5, Color.WHITE)
			c.draw_rect(Rect2(-4.0, 22.0, 8.0, 5.0), Color.WHITE), [PAD, PAD, PAD_D], NO_LINE)
		for p in [[-6, 42], [5, 48], [-3, 56], [7, 62], [-7, 68], [2, 74], [-10, 17], [10, 27]]:
			s.dab(Rect2(float(p[0]), float(p[1]), 1.0, 1.0), SPECK)
		_arts["hand"] = ImageTexture.create_from_image(s.img)
	return _arts["hand"]


## Голова хозяина: мудрая и огромная. rise — насколько поднялась; глаза светятся сами:
## open 0…1, happy — дугой, gx и gy — куда смотрит.
func _paint_giant(cv: CanvasItem, a: Actor) -> void:
	_place(cv, _giant_at(a), 1, 2.0)
	cv.draw_texture(_giant(), Vector2(-32.0, -8.0))
	if a.says() or a.v("gape") > 0.5:
		_fill(cv, [Rect2(-4.0, 37.0, 8.0, 4.0), Rect2(-3.0, 41.0, 6.0, 1.0)], DEEP_OUT)
		_fill(cv, [Rect2(-2.0, 40.0, 4.0, 1.0)], PAD_D)


func _giant_at(a: Actor) -> Vector2:
	return a.at - Vector2(0.0, roundf(a.v("rise") * a.v("high", 92.0)))


func _giant() -> ImageTexture:
	if not _arts.has("giant"):
		var s: Sketch = Sketch.new(Rect2(-32.0, -8.0, 64.0, 62.0))
		s.part(func(c: PixelCanvas) -> void: c.draw_rect(Rect2(-15.0, 40.0, 30.0, 14.0), Color.WHITE), STAR_FUR, DEEP_OUT)
		for side in [-1.0, 1.0]:
			s.part(func(c: PixelCanvas) -> void: _ear(c, side, 24.0, 6.0, -6.0, 18.0), STAR_FUR, DEEP_OUT)
			s.part(func(c: PixelCanvas) -> void: _ear(c, side, 21.0, 10.0, 0.0, 15.0),
					[Color("#C98AB0"), Color("#A86C98"), Color("#865080")], NO_LINE)
		s.part(func(c: PixelCanvas) -> void: _oval(c, Vector2(0.0, 28.0), 26.0, 18.5), STAR_FUR, DEEP_OUT)
		s.part(func(c: PixelCanvas) -> void:
			_oval(c, Vector2(-6.0, 37.0), 7.0, 5.0)
			_oval(c, Vector2(5.0, 37.0), 7.0, 5.0), MUZZLE, NO_LINE)
		s.dab(Rect2(-3.0, 31.0, 6.0, 1.0), PAD)
		s.dab(Rect2(-2.0, 32.0, 4.0, 1.0), PAD)
		s.dab(Rect2(-1.0, 33.0, 2.0, 1.0), PAD_D)
		s.dab(Rect2(-1.0, 34.0, 1.0, 3.0), DEEP_OUT)
		for side in [-1.0, 1.0]:
			s.dab(Rect2(-1.0 + side * 3.0 - 1.0, 37.0, 3.0, 1.0), DEEP_OUT)
			s.dab(Rect2(-1.0 + side * 5.0, 36.0, 1.0, 1.0), DEEP_OUT)
			for row in [34.0, 38.0]:
				s.dab(Rect2(-9.0 + side * 21.0 - (0.0 if side < 0.0 else 3.0), row, 12.0, 1.0), MUZZLE[0])
		# Полоски на лбу и звёздочки в шерсти.
		for bar in [[-6.0, 12.0, 5.0], [-1.0, 11.0, 7.0], [4.0, 12.0, 5.0]]:
			s.dab(Rect2(bar[0], bar[1], 2.0, bar[2]), STAR_FUR[2])
		for p in [[-18, 20], [17, 18], [-22, 31], [21, 28], [-10, 16], [12, 21], [-13, 41], [14, 40]]:
			s.dab(Rect2(float(p[0]), float(p[1]), 1.0, 1.0), SPECK)
		_arts["giant"] = ImageTexture.create_from_image(s.img)
	return _arts["giant"]


## Ушко великана: от щеки (out) до макушки (into), кончик на строке top, основание — на foot.
static func _ear(c: PixelCanvas, side: float, out: float, into: float, top: float, foot: float) -> void:
	for y in range(int(top), int(foot)):
		var k: float = (float(y) - top) / (foot - top)
		var far: float = roundf(lerpf(out - 3.0, out, k))
		var near: float = roundf(lerpf(out - 5.0, into, k))
		c.draw_rect(Rect2(near if side > 0.0 else -far, float(y), far - near, 1.0), Color.WHITE)


static func _oval(c: PixelCanvas, mid: Vector2, rx: float, ry: float) -> void:
	for y in range(floori(mid.y - ry), ceili(mid.y + ry)):
		var dy: float = (float(y) + 0.5 - mid.y) / ry
		if absf(dy) >= 1.0:
			continue
		var w: float = roundf(rx * sqrt(1.0 - dy * dy))
		c.draw_rect(Rect2(mid.x - w, float(y), w * 2.0, 1.0), Color.WHITE)


func _glow_giant(cv: CanvasItem, a: Actor) -> void:
	_place(cv, _giant_at(a), 1, 2.0)
	var open: float = a.v("open")
	for side in [-1.0, 1.0]:
		var mid: Vector2 = Vector2(side * 12.0, 26.0)
		if a.v("happy") > 0.5:
			_arc(cv, mid, 6.0, -1.0, SPECK, 2.0)
			continue
		if open < 0.12:
			_arc(cv, mid, 6.0, 1.0, Color("#B9A878"), 1.0)
			continue
		var tall: float = maxf(1.0, roundf(6.0 * open))
		for y in range(-int(tall), int(tall)):
			var w: float = roundf(7.0 * sqrt(maxf(0.0, 1.0 - pow((float(y) + 0.5) / tall, 2.0))))
			cv.draw_rect(Rect2(mid.x - w, mid.y + float(y), w * 2.0, 1.0), SPECK)
		var pupil: float = roundf(lerpf(1.0, 4.0, a.v("soft")))
		var at_eye: Vector2 = mid + Vector2(roundf(a.v("gx") * 3.0), roundf(a.v("gy") * 2.0))
		cv.draw_rect(Rect2(at_eye.x - pupil, at_eye.y - tall + 1.0, pupil * 2.0, tall * 2.0 - 2.0), DEEP_OUT)
		if tall > 3.0:
			cv.draw_rect(Rect2(at_eye.x - pupil, at_eye.y - tall + 2.0, 2.0, 2.0), Color.WHITE)


## Глаз дугой: way 1 — «‿» (спит), -1 — «⌒» (доволен).
static func _arc(cv: CanvasItem, mid: Vector2, half: float, way: float, col: Color, thick: float) -> void:
	for x in range(-int(half), int(half)):
		var k: float = (float(x) + 0.5) / half
		var y: float = roundf((1.0 - k * k) * half * 0.6) * way
		cv.draw_rect(Rect2(mid.x + float(x), mid.y + y, 1.0, thick), col)


# ------------------------------------------------------------------ РОССЫПИ

## Короткая россыпь: what 0 — брызги, 1 — сердечки, 2 — пыль, 3 — искры, 4 — нотки, 5 — «z»,
## 6 — камешки, что всплывают вверх, 7 — пузыри, 8 — пот, 9 — «!», 10 — «?»; count, life (с),
## wide и high — размах, size — крупность, glow 1 — светится и в темноте (храп в сонных норах).
## Живёт life секунд и исчезает сама.
func _paint_burst(cv: CanvasItem, a: Actor) -> void:
	if not _glows(a):
		_burst(cv, a)


func _glow_burst(cv: CanvasItem, a: Actor) -> void:
	if _glows(a):
		_burst(cv, a)


## Сердечки, искры, нотки и знаки светятся всегда, остальное — если попросили glow.
func _glows(a: Actor) -> bool:
	return int(a.v("what")) in [1, 3, 4, 9, 10] or a.v("glow") > 0.5


func _burst(cv: CanvasItem, a: Actor) -> void:
	var what: int = int(a.v("what"))
	var life: float = a.v("life", 1.0)
	var wide: float = a.v("wide", 16.0)
	var high: float = a.v("high", 24.0)
	var size: float = a.v("size", 1.0)
	var spread: float = a.v("spread", 0.3)
	for i in int(a.v("count", 8.0)):
		var late: float = (float(i) / maxf(1.0, a.v("count", 8.0)) if what in [1, 4, 5] else _rnd(i, 3.0)) * spread * life
		var k: float = (a.age - late) / (life * (1.0 - spread))
		if k < 0.0 or k >= 1.0:
			continue
		var side: float = _rnd(i, 1.0) * 2.0 - 1.0
		var up: float = _rnd(i, 2.0)
		var p: Vector2 = a.at
		match what:
			0:
				p += Vector2(side * wide * (0.35 + 0.65 * k), -4.0 * k * (1.0 - k) * high * (0.45 + 0.55 * up))
				cv.draw_set_transform(p.round(), 0.0, Vector2.ONE * size)
				cv.draw_rect(Rect2(0.0, 0.0, 2.0 if i % 3 == 0 else 1.0, 2.0), DROP[i % 2])
			1:
				p += Vector2(side * wide + sin(k * 7.0 + float(i)) * 2.0, -high * k)
				_sign(cv, "heart", p, Color("#FF6F91"), Color("#7A2440"), size * (1.0 if k < 0.8 else 0.6))
			2:
				p += Vector2(side * wide * sqrt(k), -high * up * k)
				var puff: float = roundf(lerpf(5.0, 1.0, k) * size)
				cv.draw_set_transform(p.round())
				cv.draw_rect(Rect2(-puff * 0.5, -puff * 0.5, puff, puff).abs(), Color("#E8DCD0") if i % 2 == 0 else Color("#C8B8B0"))
			3:
				p += Vector2(side * wide, -high * up)
				var ray: float = roundf(sin(k * PI) * 3.0 * size)
				cv.draw_set_transform(p.round())
				cv.draw_rect(Rect2(-ray, 0.0, ray * 2.0 + 1.0, 1.0), SPECK)
				cv.draw_rect(Rect2(0.0, -ray, 1.0, ray * 2.0 + 1.0), SPECK)
				cv.draw_rect(Rect2(-1.0, -1.0, 3.0, 3.0) if ray > 1.0 else Rect2(0.0, 0.0, 1.0, 1.0), Color.WHITE)
			4:
				p += Vector2(side * wide + sin(k * 5.0 + float(i) * 2.0) * 3.0, -high * k)
				_sign(cv, "note" if i % 2 == 0 else "notes", p, [Color("#FFE7A0"), Color("#8CEBFF"), Color("#FFAEC9")][i % 3], OUT, size)
			5:
				p += Vector2(wide * k + sin(k * 6.0) * 2.0, -high * k)
				_sign(cv, "z", p, Color.WHITE, OUT, size * (1.0 if k < 0.4 else 2.0))
			6:
				p += Vector2(side * wide, -high * k * (0.5 + 0.5 * up))
				var bob: float = 2.0 + float(i % 2)
				cv.draw_set_transform(p.round(), k * 2.0 * side, Vector2.ONE * size)
				_part(cv, [Rect2(-bob * 0.5, -1.0, bob, 2.0)], SOIL[i % 2], SOIL[2])
			7:
				p += Vector2(side * wide + sin(k * 9.0 + float(i)) * 1.5, -high * k)
				var ring: float = 1.0 + float(i % 3)
				cv.draw_set_transform(p.round(), 0.0, Vector2.ONE * size)
				cv.draw_rect(Rect2(-ring, -ring, ring * 2.0, ring * 2.0), DROP[1])
				cv.draw_rect(Rect2(-ring, -ring, 1.0, 1.0), Color.WHITE)
			8:
				p += Vector2(signf(side) * (6.0 + wide * k), -high * k * (0.6 + 0.4 * up))
				_sign(cv, "drop", p, DROP[0], BLUE_OUT, maxf(1.0, roundf(size)))
			9, 10:
				var pop: float = 1.0 + 0.5 * maxf(0.0, 1.0 - k * 8.0)
				_sign(cv, "!" if what == 9 else "?", p + Vector2(0.0, -high), Color("#FFE45C"), OUT, size * pop)


## Значок из SIGNS: середина в at, контур кругом.
func _sign(cv: CanvasItem, key: String, at: Vector2, col: Color, out: Color, zoom: float) -> void:
	var tag: String = "sign_%s_%s" % [key, col.to_html()]
	if not _arts.has(tag):
		var rows: Array = SIGNS[key]
		var img: Image = Image.create(String(rows[0]).length() + 2, rows.size() + 2, false, Image.FORMAT_RGBA8)
		for step in 2:
			for y in rows.size():
				for x in String(rows[y]).length():
					if String(rows[y])[x] != "#":
						continue
					if step == 0:
						img.fill_rect(Rect2i(x, y + 1, 3, 1), out)
						img.fill_rect(Rect2i(x + 1, y, 1, 3), out)
					else:
						img.set_pixel(x + 1, y + 1, col)
		_arts[tag] = ImageTexture.create_from_image(img)
	var tex: ImageTexture = _arts[tag]
	cv.draw_set_transform(at.round(), 0.0, Vector2.ONE * zoom)
	cv.draw_texture(tex, -(tex.get_size() * 0.5).floor())


# ------------------------------------------------------------------ СИНИЕ ЛИЦА

## Лицо стены поёт и подпрыгивает: hop — на сколько px, sing — рот раскрыт, stare — зрачки
## (gx, gy — куда смотрят). Ниша при этом стоит на месте.
func _paint_face(cv: CanvasItem, a: Actor) -> void:
	_niche(cv, a)
	_place(cv, a.at - Vector2(0.0, roundf(a.v("hop"))), 1, maxf(1.0, a.v("zoom", 1.0)))
	_face(cv, a, Color.WHITE)
	if a.v("lit") < 0.5:
		_lids(cv)


func _niche(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, 1, maxf(1.0, a.v("zoom", 1.0)))
	_fill(cv, [Rect2(-13.0, -20.0, 27.0, 24.0)], NICHE[0])
	_fill(cv, [Rect2(-13.0, -20.0, 27.0, 2.0), Rect2(-13.0, -20.0, 2.0, 24.0)], NICHE[1])
	_fill(cv, [Rect2(-13.0, 3.0, 27.0, 1.0), Rect2(13.0, -20.0, 1.0, 24.0)], NICHE[2])


func _lids(cv: CanvasItem) -> void:
	_fill(cv, [Rect2(-6.0, -8.0, 3.0, 2.0), Rect2(4.0, -8.0, 3.0, 2.0)], BLUE[2])
	_fill(cv, [Rect2(-6.0, -7.0, 3.0, 1.0), Rect2(4.0, -7.0, 3.0, 1.0)], BLUE_OUT)


func _face(cv: CanvasItem, a: Actor, tint: Color) -> void:
	super(cv, a, tint)
	if a.v("sing") > 0.5:
		cv.draw_rect(Rect2(-2.0, -5.0, 5.0, 4.0), Color(BLUE_OUT, tint.a))
		cv.draw_rect(Rect2(-1.0, -2.0, 3.0, 1.0), Color(PAD_D, tint.a))


func _glow_face(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit")
	if lit < 0.05:
		return
	_place(cv, a.at - Vector2(0.0, roundf(a.v("hop"))), 1, maxf(1.0, a.v("zoom", 1.0)))
	_face(cv, a, Color(1.0, 1.0, 1.0, lit))
	_bright_eyes(cv, a, lit)


func _bright_eyes(cv: CanvasItem, a: Actor, lit: float) -> void:
	for ex in [-6.0, 4.0]:
		cv.draw_rect(Rect2(ex - 1.0, -9.0, 5.0, 4.0), Color(Color("#8CEBFF"), 0.22 * lit))
		if a.v("stare") > 0.5:
			cv.draw_rect(Rect2(ex, -9.0, 3.0, 3.0), Color(Color("#EFFFFF"), lit))
			cv.draw_rect(Rect2(ex + 1.0 + roundf(a.v("gx")), -8.0 + roundf(a.v("gy")), 1.0, 2.0), Color(BLUE_OUT, lit))
		else:
			cv.draw_rect(Rect2(ex, -8.0, 3.0, 2.0), Color(Color("#D8F8FF"), lit))


## Лицо, которое не кот: mask 1 — ободок с кошачьими ушками на месте, 0 — съехал набок;
## tongue — язык наружу; остальное — как у прочих лиц.
func _paint_dog(cv: CanvasItem, a: Actor) -> void:
	_niche(cv, a)
	_dog(cv, a, 1.0)
	if a.v("lit") < 0.5:
		_lids(cv)


func _glow_dog(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit")
	if lit < 0.05:
		return
	_dog(cv, a, lit)
	_bright_eyes(cv, a, lit)


func _dog(cv: CanvasItem, a: Actor, lit: float) -> void:
	var mask: float = a.v("mask", 1.0)
	var base: Vector2 = a.at - Vector2(0.0, roundf(a.v("hop")))
	_place(cv, base, 1, maxf(1.0, a.v("zoom", 1.0)))
	cv.draw_texture(_art("dog", DOG, DOG_INK, "B", BLUE), Vector2(-8.0, -15.0), Color(1.0, 1.0, 1.0, lit))
	var mouth: float = 4.0 if a.v("sing") > 0.5 else (2.0 if a.says(8.0) else 1.0)
	cv.draw_rect(Rect2(-2.0, -4.0, 5.0, mouth - (1.0 if mouth > 2.0 else 0.0)), Color(BLUE_OUT, lit))
	if a.v("tongue") > 0.5:
		var pant: float = float(int(a.age * 7.0) % 2)
		cv.draw_rect(Rect2(0.0, -3.0, 4.0, 5.0 + pant), Color(BLUE_OUT, lit))
		cv.draw_rect(Rect2(1.0, -3.0, 2.0, 4.0 + pant), Color(PAD, lit))
	# Висячие уши: под ободком прижаты, без него — болтаются по бокам.
	if mask < 0.5:
		var flap: float = roundf(sin(a.age * 9.0) * a.v("flap"))
		for side in [-1.0, 1.0]:
			var x: float = -11.0 if side < 0.0 else 8.0
			for r in [[Rect2(x - 1.0, -13.0, 6.0, 12.0 + flap), BLUE_OUT], [Rect2(x, -12.0, 4.0, 10.0 + flap), BLUE[2]],
					[Rect2(x, -12.0, 4.0, 1.0), BLUE[1]]]:
				cv.draw_rect(r[0], Color(r[1], lit))
	# Ободок с ушками: на месте или повис на одном ухе.
	var slip: Vector2 = Vector2(roundf((1.0 - mask) * 7.0), roundf((1.0 - mask) * 6.0))
	cv.draw_set_transform((base + slip).round(), (1.0 - mask) * 0.9, Vector2.ONE)
	for side in [-1.0, 1.0]:
		var cx: float = -6.0 if side < 0.0 else 7.0
		for r in [[Rect2(cx - 3.0, -13.0, 6.0, 2.0), BLUE_OUT], [Rect2(cx - 2.0, -15.0, 4.0, 3.0), BLUE_OUT],
				[Rect2(cx - 1.0, -16.0, 2.0, 2.0), BLUE_OUT], [Rect2(cx - 2.0, -13.0, 4.0, 2.0), BLUE[1]],
				[Rect2(cx - 1.0, -14.0, 2.0, 2.0), Color("#8A7AD0")]]:
			cv.draw_rect(r[0], Color(r[1], lit))
	cv.draw_rect(Rect2(-8.0, -12.0, 17.0, 1.0), Color(Color("#E3B341"), lit))


# ------------------------------------------------------------------ МУДРЕЦ И ГОСТЬ

## Мудрец занят: wash 1 — умывается, задняя лапка кверху; freeze — застыл с высунутым языком
## и смотрит. mess — растрёпан, tilt — кресло накренилось, flame — реактивная тяга.
func _paint_sage(cv: CanvasItem, a: Actor) -> void:
	_lean = deg_to_rad(a.v("tilt"))
	if a.v("wash") > 0.5 and a.v("turn", 1.0) >= 0.75:
		_washing(cv, a)
	else:
		super(cv, a)
		if a.v("mess") > 0.5 and a.v("turn", 1.0) >= 0.55:
			_place(cv, a.at + Vector2(0.0, -14.0), a.face)
			_tufts(cv, (_lay(a, LOOK_SAGE)["head_v"] as Rect2).position.y, Color("#3A3238"))
	_lean = 0.0


func _washing(cv: CanvasItem, a: Actor) -> void:
	var frozen: bool = a.v("freeze") > 0.5
	var lick: float = fposmod(a.age * 1.9, 1.0)
	var out: bool = frozen or lick < 0.62
	var nod: float = 0.0 if frozen else (-1.0 if lick > 0.2 and lick < 0.62 else 0.0)
	_place(cv, a.at + Vector2(0.0, -14.0), a.face)
	_part(cv, [Rect2(-2.0, 9.0, 3.0, 5.0), Rect2(-7.0, 12.0, 13.0, 2.0)], GOLD_D)
	_fill(cv, [Rect2(-7.0, 12.0, 13.0, 1.0)], GOLD)
	# Спинка кресла лицом к зрителю — как в третьей части.
	_part(cv, [Rect2(-14.0, -23.0, 19.0, 32.0), Rect2(-12.0, -25.0, 15.0, 2.0)], WINE[2])
	_fill(cv, [Rect2(-14.0, -23.0, 1.0, 32.0), Rect2(-12.0, -25.0, 15.0, 1.0)], GOLD)
	_fill(cv, [Rect2(-12.0, -21.0, 15.0, 28.0)], WINE[1])
	_fill(cv, [Rect2(-12.0, -21.0, 15.0, 1.0), Rect2(-12.0, -21.0, 1.0, 28.0)], WINE[0])
	_place(cv, a.at + Vector2(-2.0 * float(a.face), -14.0 + nod), a.face)
	var fur: Color = Color("#3A3238")
	var sock: Color = Color("#F4ECF0")
	var lay: Dictionary = Avatar.layout(LOOK_SAGE, 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_SIT).duplicate()
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	for key in ["arm", "glove", "leg_front", "boot_front"]:
		lay[key] = Rect2(0.0, by + 4.0, 1.0, 1.0)
	Avatar.draw(cv, lay, LOOK_SAGE, {"shadow": false})
	_robe(cv, a, lay, SAGE_ROBE, GOLD)
	# Задняя лапка кверху: бедро из-под накидки, голень прямо, белый носочек с подушечками.
	_place(cv, a.at + Vector2(-2.0 * float(a.face), -14.0), a.face)
	_part(cv, [Rect2(3.0, 2.0, 11.0, 5.0), Rect2(11.0, -15.0, 4.0, 19.0)], fur)
	_fill(cv, [Rect2(11.0, -15.0, 1.0, 17.0), Rect2(3.0, 2.0, 8.0, 1.0)], Color("#54495A"))
	_part(cv, [Rect2(11.0, -19.0, 4.0, 6.0), Rect2(10.0, -21.0, 6.0, 4.0)], sock)
	_fill(cv, [Rect2(10.0, -21.0, 1.0, 1.0), Rect2(12.0, -22.0, 1.0, 1.0), Rect2(14.0, -21.0, 1.0, 1.0),
			Rect2(12.0, -19.0, 2.0, 2.0)], PAD)
	# Передняя лапка в рукаве держит голень.
	_part(cv, [Rect2(4.0, by + 2.0, 6.0, 3.0)], SAGE_ROBE[1])
	_part(cv, [Rect2(10.0, by + 1.0, 5.0, 3.0)], fur)
	_fill(cv, [Rect2(4.0, by + 2.0, 6.0, 1.0)], SAGE_ROBE[0])
	# Глаза и язык.
	if not frozen:
		_fill(cv, [lay["eye_b"], lay["eye_f"]], fur)
		_fill(cv, [Rect2(-3.0, hy + 4.0 + nod, 1.0, 1.0), Rect2(-2.0, hy + 5.0 + nod, 2.0, 1.0), Rect2(0.0, hy + 4.0 + nod, 1.0, 1.0),
				Rect2(2.0, hy + 4.0 + nod, 1.0, 1.0), Rect2(3.0, hy + 5.0 + nod, 2.0, 1.0), Rect2(5.0, hy + 4.0 + nod, 1.0, 1.0)],
				Color("#B8A4B4"))
	if a.says():
		_fill(cv, [Rect2(4.0, hy + 8.0, 3.0, 2.0)], OUT)
		_fill(cv, [Rect2(5.0, hy + 9.0, 1.0, 1.0)], PAD)
	elif out:
		var way: float = 0.0 if frozen else roundf(lerpf(1.0, -3.0, clampf(lick / 0.62, 0.0, 1.0)))
		_part(cv, [Rect2(7.0, hy + 8.0 + way, 4.0, 2.0)], Color("#FF8FB4"), Color("#7A2440"))
		_fill(cv, [Rect2(7.0, hy + 8.0 + way, 3.0, 1.0)], Color("#FFC2D6"))
	# Сиденье — перед котиком.
	_place(cv, a.at + Vector2(0.0, -14.0), a.face)
	_part(cv, [Rect2(-14.0, 7.0, 22.0, 4.0)], WINE[1])
	_fill(cv, [Rect2(-14.0, 7.0, 22.0, 1.0)], WINE[0])
	_fill(cv, [Rect2(-14.0, 10.0, 22.0, 1.0)], WINE[2])
	_fill(cv, [Rect2(7.0, 8.0, 1.0, 2.0)], GOLD)


func _glow_sage(cv: CanvasItem, a: Actor) -> void:
	_lean = deg_to_rad(a.v("tilt"))
	if a.v("wash") > 0.5:
		if a.v("freeze") > 0.5 and a.v("turn", 1.0) >= 0.75 and a.v("shut") < 0.5:
			_place(cv, a.at + Vector2(-2.0 * float(a.face), -14.0), a.face)
			var hy: float = -12.0
			for e in [Rect2(-2.0, hy + 3.0, 2.0, 4.0), Rect2(2.0, hy + 3.0, 3.0, 4.0)]:
				cv.draw_rect(e.grow(1.0), Color(EYE_RED, 0.24))
				cv.draw_rect(e, EYE_RED)
				cv.draw_rect(Rect2(e.end.x - 1.0, e.position.y + 1.0, 1.0, 2.0), Color("#FFD8A0"))
	else:
		super(cv, a)
	if a.v("flame") > 0.02:
		_place(cv, a.at, a.face)
		_jets(cv, a, [Vector2(-5.0, 1.0), Vector2(4.0, 1.0)], FLAME[0])
	_lean = 0.0


## Гость умеет ещё и быть чертежом самого себя: ghost 1 — пунктир бежит по контуру.
func _paint_guest(cv: CanvasItem, a: Actor) -> void:
	if a.v("ghost") > 0.5:
		_ghost_ink(cv, a)
		return
	_lean = deg_to_rad(a.v("tilt"))
	super(cv, a)
	if a.v("mess") > 0.5:
		_place(cv, _guest_at(a), a.face)
		_tufts(cv, (_lay(a, LOOK_GUEST)["head_v"] as Rect2).position.y, HAIR[1])
	_lean = 0.0


func _glow_guest(cv: CanvasItem, a: Actor) -> void:
	if a.v("ghost") > 0.5:
		_glow_ghost(cv, a)
		return
	_lean = deg_to_rad(a.v("tilt"))
	super(cv, a)
	if a.v("flame") > 0.02:
		_place(cv, _guest_at(a), a.face)
		_jets(cv, a, [Vector2(-9.0, 16.0), Vector2(3.0, 16.0)], FLAME[1])
	_lean = 0.0


## Растрёпанная макушка после аварии.
func _tufts(cv: CanvasItem, hy: float, fur: Color) -> void:
	_part(cv, [Rect2(-5.0, hy - 3.0, 1.0, 4.0), Rect2(-3.0, hy - 5.0, 1.0, 6.0), Rect2(-1.0, hy - 3.0, 1.0, 4.0),
			Rect2(1.0, hy - 5.0, 1.0, 6.0), Rect2(3.0, hy - 2.0, 1.0, 3.0)], fur)


## Реактивные струи вниз: язычки пламени в три тона, длина дрожит.
func _jets(cv: CanvasItem, a: Actor, roots: Array, tones: Array) -> void:
	var power: float = a.v("flame")
	for n in roots.size():
		var o: Vector2 = roots[n]
		var flick: float = float(int(a.age * 30.0 + float(n) * 3.0) % 4)
		var tall: float = roundf((11.0 + flick * 2.0) * power)
		for t in [[tones[2], 3.0, 1.0], [tones[1], 2.0, 0.72], [tones[0], 1.0, 0.42]]:
			var half: float = float(t[1])
			var deep: float = roundf(tall * float(t[2]))
			cv.draw_rect(Rect2(o.x - half, o.y, half * 2.0, deep * 0.6), t[0])
			cv.draw_rect(Rect2(o.x - maxf(1.0, half - 1.0), o.y + deep * 0.6, maxf(1.0, half - 1.0) * 2.0, deep * 0.4), t[0])


# ------------------------------------------------------------------ МИР БЕЗ ИМЁН

## Котик, у которого ещё нет имени: только пунктир по контуру. guest 1 — силуэт Гостя (накидка,
## волосы), open — глаза открыты, lit — яркость.
func _glow_ghost(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit", 1.0)
	if lit <= 0.01:
		return
	_place(cv, a.at + Vector2(0.0, -11.0), a.face)
	var cells: Dictionary = _ghost_cells(a)
	var run: float = floorf(a.age * 8.0)
	for c in cells:
		if cells[c] and fposmod(float(c.x + c.y) - run, 6.0) < 4.0:
			cv.draw_rect(Rect2(Vector2(c), Vector2.ONE), Color(PLAN, lit))


## Под пунктиром — лиловая обводка и чуть заметная заливка: на светлых облаках силуэт иначе
## пропадает. Глаза и рот тоже тёмные, чтобы было видно, как контур открывает глаза.
func _ghost_ink(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit", 1.0)
	if lit <= 0.01:
		return
	_place(cv, a.at + Vector2(0.0, -11.0), a.face)
	var cells: Dictionary = _ghost_cells(a)
	for c in cells:
		cv.draw_rect(Rect2(Vector2(c), Vector2.ONE), Color(GHOST_INK, (1.0 if cells[c] else 0.26) * lit))
	var lay: Dictionary = _lay(a, LOOK_GUEST)
	var hy: float = (lay["head_v"] as Rect2).position.y
	var eyes: Color = Color(GHOST_EYE, lit)
	if a.v("open") > 0.5 and fmod(a.age, 2.6) > 0.12:
		_fill(cv, [lay["eye_b"], lay["eye_f"]], eyes)
	elif a.v("open") > 0.1:
		_fill(cv, [Rect2(-2.0, hy + 5.0, 2.0, 1.0), Rect2(2.0, hy + 5.0, 3.0, 1.0)], eyes)
	if a.says():
		_fill(cv, [Rect2(4.0, hy + 8.0, 3.0, 2.0)], eyes)


## Отдельный котик без имени (не Гость): та же обводка под пунктиром.
func _paint_ghost(cv: CanvasItem, a: Actor) -> void:
	_ghost_ink(cv, a)


## Клетки силуэта Гостя: true — край (по нему бежит пунктир), false — внутри.
func _ghost_cells(a: Actor) -> Dictionary:
	var lay: Dictionary = _lay(a, LOOK_GUEST)
	var hy: float = (lay["head_v"] as Rect2).position.y
	var by: float = (lay["torso"] as Rect2).position.y
	var rects: Array = [Rect2(-5.0, by + 2.0, 10.0, 7.0), Rect2(-6.0, by + 8.0, 12.0, 5.0),
			Rect2(-9.0, hy + 1.0, 4.0, 14.0), Rect2(-10.0, hy + 12.0, 4.0, 6.0)]
	for key in ["torso", "head_v", "head_h", "snout", "leg_back", "boot_back", "leg_front", "boot_front", "arm", "glove"]:
		rects.append(lay[key])
	for key in ["tail", "ear_back", "ear_front"]:
		rects.append_array(lay[key])
	var inside: Dictionary = {}
	for r in rects:
		for y in range(int((r as Rect2).position.y), int((r as Rect2).end.y)):
			for x in range(int((r as Rect2).position.x), int((r as Rect2).end.x)):
				inside[Vector2i(x, y)] = true
	var cells: Dictionary = {}
	for c in inside:
		var edge: bool = false
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if not inside.has(c + d):
				edge = true
		cells[c] = edge
	return cells


# ------------------------------------------------------------------ ЗЁРНЫШКО

## Само зёрнышко: горсть белого света с золотым краешком. Светится, поэтому рисуется дважды.
func _paint_seed(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE * a.v("zoom", 1.0))
	_seed(cv)


func _glow_seed(cv: CanvasItem, a: Actor) -> void:
	var pulse: float = 0.75 + 0.25 * sin(a.age * 5.0)
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE * a.v("zoom", 1.0))
	for ring in [[11.0, 0.10], [8.0, 0.16], [5.0, 0.26]]:
		var r: float = float(ring[0])
		cv.draw_rect(Rect2(-r, -r + 2.0, r * 2.0, r * 2.0 - 4.0), Color(SPECK, float(ring[1]) * pulse))
		cv.draw_rect(Rect2(-r + 2.0, -r, r * 2.0 - 4.0, r * 2.0), Color(SPECK, float(ring[1]) * pulse))
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE * a.v("zoom", 1.0))
	_seed(cv)


func _seed(cv: CanvasItem) -> void:
	_part(cv, [Rect2(-1.0, -4.0, 2.0, 8.0), Rect2(-3.0, -2.0, 6.0, 5.0)], GOLD_FUR[1], GOLD_OUT)
	_fill(cv, [Rect2(-1.0, -3.0, 2.0, 5.0), Rect2(-2.0, -1.0, 3.0, 3.0)], Color("#FFFBE6"))


## Лунка: горстка земли поверх травы; stir — земля шевелится.
func _paint_mound(cv: CanvasItem, a: Actor) -> void:
	var jig: float = roundf(sin(a.age * 40.0)) if a.v("stir") > 0.5 else 0.0
	_place(cv, a.at + Vector2(jig, 0.0), 1)
	_part(cv, [Rect2(-8.0, -1.0, 16.0, 3.0), Rect2(-6.0, -3.0, 4.0, 2.0), Rect2(3.0, -3.0, 3.0, 2.0)], SOIL[1], SOIL[2])
	_fill(cv, [Rect2(-7.0, -1.0, 14.0, 1.0), Rect2(-6.0, -3.0, 3.0, 1.0)], SOIL[0])
	if a.v("filled") < 0.5:
		_fill(cv, [Rect2(-3.0, -1.0, 6.0, 2.0)], Color("#2E1A16"))


## Росток за холмом: rise 0…1 — насколько вылез (земля прячет остальное). bud 0 — два листика,
## 1 — бутон с кошачьими ушками; mood бутона: 0 — глаза открыты, 1 — рад, 4 — закрыты.
func _paint_sprout(cv: CanvasItem, a: Actor) -> void:
	var bud: bool = a.v("bud") > 0.5
	var high: float = 27.0 if bud else 17.0
	var sway: float = roundf(sin(a.age * 3.0) * 0.8)
	_place(cv, a.at + Vector2(0.0, roundf((1.0 - a.v("rise")) * high)), a.face)
	_part(cv, [Rect2(-1.0, -high + 6.0, 2.0, high)], GREEN[1], GREEN_OUT)
	_part(cv, [Rect2(-7.0, -12.0, 6.0, 2.0), Rect2(-6.0, -13.0, 4.0, 4.0)], GREEN[1], GREEN_OUT)
	_part(cv, [Rect2(1.0, -14.0, 6.0, 2.0), Rect2(2.0, -15.0, 4.0, 4.0)], GREEN[1], GREEN_OUT)
	_fill(cv, [Rect2(-6.0, -13.0, 4.0, 1.0), Rect2(2.0, -15.0, 4.0, 1.0)], GREEN[0])
	if not bud:
		return
	var top: float = -high + sway * 0.0
	_part(cv, [Rect2(-6.0, top - 1.0, 3.0, 4.0), Rect2(-5.0, top - 3.0, 1.0, 2.0),
			Rect2(3.0, top - 1.0, 3.0, 4.0), Rect2(4.0, top - 3.0, 1.0, 2.0)], GOLD_FUR[1], GOLD_OUT)
	_part(cv, [Rect2(-6.0, top + 2.0, 12.0, 7.0), Rect2(-5.0, top + 1.0, 10.0, 9.0)], GOLD_FUR[1], GOLD_OUT)
	_fill(cv, [Rect2(-5.0, top + 1.0, 10.0, 1.0)], GOLD_FUR[0])
	_fill(cv, [Rect2(-1.0, top + 1.0, 2.0, 2.0), Rect2(-4.0, top + 1.0, 1.0, 1.0), Rect2(3.0, top + 1.0, 1.0, 1.0)], GOLD_FUR[2])
	var mood: int = int(roundf(a.v("mood")))
	for x in [-4.0, 2.0]:
		if mood == 1:
			_fill(cv, [Rect2(x, top + 5.0, 1.0, 1.0), Rect2(x + 1.0, top + 4.0, 1.0, 1.0), Rect2(x + 2.0, top + 5.0, 1.0, 1.0)], GOLD_OUT)
		elif mood == 4:
			_fill(cv, [Rect2(x, top + 5.0, 3.0, 1.0)], GOLD_OUT)
		else:
			_fill(cv, [Rect2(x, top + 3.0, 2.0, 3.0)], OUT)
			_fill(cv, [Rect2(x, top + 3.0, 1.0, 1.0)], Color.WHITE)
	_fill(cv, [Rect2(-1.0, top + 6.0, 2.0, 1.0)], PAD)
	_fill(cv, [Rect2(-2.0, top + 7.0, 1.0, 1.0), Rect2(1.0, top + 7.0, 1.0, 1.0)], GOLD_OUT)


## Выросшее зёрнышко: планета-котик. at — низ шара, r — радиус (в крупных пикселях, рисунок вдвое
## крупнее мира), eye_l и eye_r: 0 — спит, 1 — смотрит, 2 — доволен; gx, gy — взгляд; tall, wide —
## сжатие; lie — насколько шар утоплен в землю (доля радиуса).
func _paint_star(cv: CanvasItem, a: Actor) -> void:
	var r: int = int(roundf(a.v("r", 40.0)))
	if r < 4:
		return
	var zoom: float = a.v("zoom", 2.0)
	var mid: Vector2 = a.at - Vector2(0.0, float(r) * zoom * a.v("tall", 1.0) * (1.0 - a.v("lie")))
	cv.draw_set_transform(mid.round(), deg_to_rad(a.v("tilt")), Vector2(a.v("wide", 1.0), a.v("tall", 1.0)) * zoom)
	var pic: Array = _globe(r)
	cv.draw_texture(pic[0], pic[1])
	var f: float = float(r)
	var half: float = maxf(2.0, roundf(f * 0.17))
	for side in [-1.0, 1.0]:
		var eye: Vector2 = Vector2(roundf(side * f * 0.42), roundf(-f * 0.02))
		var state: int = int(roundf(a.v("eye_l" if side < 0.0 else "eye_r")))
		match state:
			0:
				_arc(cv, eye, half, 1.0, GOLD_OUT, maxf(1.0, roundf(f * 0.045)))
			2:
				_arc(cv, eye + Vector2(0.0, 2.0), half, -1.0, GOLD_OUT, maxf(1.0, roundf(f * 0.05)))
			_:
				var pupil: Vector2 = eye + Vector2(roundf(a.v("gx") * half * 0.3), roundf(a.v("gy") * half * 0.3))
				_disc(cv, eye, half + 1.0, half * 1.25 + 1.0, GOLD_OUT)
				_disc(cv, eye, half, half * 1.25, Color("#FFFDF2"))
				_disc(cv, pupil, half * 0.72, half * 0.95, OUT)
				cv.draw_rect(Rect2(pupil + Vector2(-half * 0.5, -half * 0.7).round(), Vector2.ONE * maxf(1.0, roundf(half * 0.4))), Color.WHITE)
	if a.says() or a.v("gape") > 0.5:
		var jaw: Vector2 = Vector2(0.0, roundf(f * 0.42))
		_disc(cv, jaw, roundf(f * 0.12), roundf(f * 0.1), GOLD_OUT)
		_disc(cv, jaw + Vector2(0.0, roundf(f * 0.04)), roundf(f * 0.07), roundf(f * 0.04), PAD_D)


static func _disc(cv: CanvasItem, mid: Vector2, rx: float, ry: float, col: Color) -> void:
	for y in range(-ceili(ry), ceili(ry)):
		var k: float = (float(y) + 0.5) / maxf(0.5, ry)
		if absf(k) >= 1.0:
			continue
		var w: float = maxf(1.0, roundf(rx * sqrt(1.0 - k * k)))
		cv.draw_rect(Rect2(mid.x - w, mid.y + float(y), w * 2.0, 1.0), col)


## Шар с ушками радиуса r: [текстура, угол]. Без глаз — их рисует _paint_star.
func _globe(r: int) -> Array:
	var key: String = "globe%d" % r
	if _arts.has(key):
		return _arts[key]
	var f: float = float(r)
	var box: Rect2 = Rect2(-f - 4.0, -ceilf(f * 1.45) - 3.0, f * 2.0 + 8.0, ceilf(f * 2.45) + 8.0)
	var s: Sketch = Sketch.new(box)
	for side in [-1.0, 1.0]:
		s.part(func(c: PixelCanvas) -> void: _ear(c, side, roundf(f * 0.9), roundf(f * 0.12), roundf(-f * 1.4), roundf(-f * 0.4)),
				GOLD_FUR, GOLD_OUT)
		s.part(func(c: PixelCanvas) -> void: _ear(c, side, roundf(f * 0.8), roundf(f * 0.3), roundf(-f * 1.2), roundf(-f * 0.5)),
				[Color("#FFC2A8"), Color("#F2A088"), Color("#D07E6C")], NO_LINE)
	_orb(s, f)
	# Полоски: три на лбу, по две на щеках.
	var bar: float = maxf(1.0, roundf(f * 0.1))
	for one in [[-0.3, 0.27], [0.0, 0.4], [0.3, 0.27]]:
		var x: float = roundf(float(one[0]) * f)
		var top: float = roundf(-f * sqrt(1.0 - float(one[0]) * float(one[0]))) + 1.0
		s.dab(Rect2(x - roundf(bar * 0.5), top, bar, roundf(f * float(one[1]))), GOLD_FUR[2])
	for side in [-1.0, 1.0]:
		for one in [[0.08, 0.26], [0.3, 0.2]]:
			var y: float = roundf(f * float(one[0]))
			var edge: float = floorf(sqrt(f * f - y * y)) - 1.0
			var long: float = roundf(f * float(one[1]))
			s.dab(Rect2(edge - long if side > 0.0 else -edge, y, long, bar), GOLD_FUR[2])
	s.part(func(c: PixelCanvas) -> void:
		_oval(c, Vector2(roundf(-f * 0.13), roundf(f * 0.36)), roundf(f * 0.2), roundf(f * 0.16))
		_oval(c, Vector2(roundf(f * 0.13), roundf(f * 0.36)), roundf(f * 0.2), roundf(f * 0.16)), CREAM, NO_LINE)
	# Румянец, носик, рот.
	for side in [-1.0, 1.0]:
		s.part(func(c: PixelCanvas) -> void: _oval(c, Vector2(roundf(side * f * 0.62), roundf(f * 0.3)), maxf(1.0, roundf(f * 0.11)), maxf(1.0, roundf(f * 0.07))),
				[Color("#FFB08C"), Color("#FFB08C"), Color("#F29A78")], NO_LINE)
	var nose: float = maxf(1.0, roundf(f * 0.07))
	for k in range(0, int(nose) + 1):
		s.dab(Rect2(-nose + float(k), roundf(f * 0.2) + float(k), (nose - float(k)) * 2.0, 1.0), Color("#F07A8C"))
	var line: float = maxf(1.0, roundf(f * 0.035))
	s.dab(Rect2(-roundf(line * 0.5), roundf(f * 0.2) + nose, line, roundf(f * 0.1)), GOLD_OUT)
	for side in [-1.0, 1.0]:
		var w: float = maxf(2.0, roundf(f * 0.13))
		for x in range(0, int(w)):
			var sag: float = roundf(sin(float(x) / w * PI) * f * 0.045)
			s.dab(Rect2(side * float(x) - (0.0 if side > 0.0 else line), roundf(f * 0.3) + nose * 0.5 + sag, line, line), GOLD_OUT)
	_arts[key] = [ImageTexture.create_from_image(s.img), box.position]
	return _arts[key]


## Сам шар: свет сверху слева, тень полумесяцем снизу справа, контур в пиксель.
static func _orb(s: Sketch, f: float) -> void:
	var size: Vector2i = s.img.get_size()
	for y in size.y:
		for x in size.x:
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) + s.box.position
			var d: float = p.length()
			if d >= f + 1.0:
				continue
			if d >= f:
				s.img.set_pixel(x, y, GOLD_OUT)
				continue
			var c: Color = GOLD_FUR[1]
			if p.distance_to(Vector2(-f * 0.16, -f * 0.18)) > f * 1.02:
				c = GOLD_FUR[2]
			elif p.distance_to(Vector2(f * 0.1, f * 0.12)) > f * 1.03:
				c = GOLD_FUR[0]
			s.img.set_pixel(x, y, c)


# ------------------------------------------------------------------ ПОДЪЁМ В КОСМОС

## Небо гонки кресел во весь кадр: at — середина, alt 0 — ночь над залом, 1 — космос; gait —
## скорость, экранов в секунду. Звёзды вытягиваются в штрихи, облака остаются внизу.
func _paint_climb(cv: CanvasItem, a: Actor) -> void:
	var half: Vector2 = Vector2(a.v("wide", 150.0), a.v("tall", 230.0))
	var alt: float = clampf(a.v("alt"), 0.0, 1.0)
	var top: Color = Color("#1E1638").lerp(Color("#0B0A20"), alt)
	var low: Color = Color("#5A2E56").lerp(Color("#241A4C"), alt)
	cv.draw_set_transform(a.at.round())
	var bands: int = 24
	var step: float = half.y * 2.0 / float(bands)
	for i in bands:
		cv.draw_rect(Rect2(-half.x, -half.y + step * float(i), half.x * 2.0, step + 1.0), top.lerp(low, float(i) / float(bands - 1)))
	var tall: float = half.y * 2.0
	for i in 90:
		var deep: float = 0.25 + 0.75 * _rnd(i, 5.0)
		var x: float = roundf((_rnd(i, 1.0) * 2.0 - 1.0) * half.x)
		var y: float = roundf(fposmod(_rnd(i, 2.0) * tall + a.phase * tall * deep, tall) - half.y)
		var long: float = 1.0 + roundf(a.v("gait") * deep * 9.0)
		var tone: Color = [Color.WHITE, SPECK, Color("#9CBCF4"), Color("#FFC2D6")][i % 4]
		cv.draw_rect(Rect2(x, y - long, 2.0 if deep > 0.8 else 1.0, long + (1.0 if deep > 0.8 else 0.0)), Color(tone, 0.35 + 0.65 * deep))
	for i in 7:
		if _rnd(i, 8.0) < alt * 1.15:
			continue
		var tex: ImageTexture = _cloud(i % 3, 2)
		var y: float = fposmod(_rnd(i, 6.0) * tall * 1.5 + a.phase * tall * 1.1, tall * 1.5) - half.y * 1.5
		cv.draw_texture(tex, Vector2((_rnd(i, 7.0) * 2.0 - 1.0) * half.x - tex.get_width() * 0.5, y).round(), Color(0.62, 0.5, 0.78))


# ------------------------------------------------------------------ ПЕРВАЯ И ВТОРАЯ ЧАСТИ

const FISH: Array = [Color("#E4F2FB"), Color("#8DB8D8"), Color("#5A80A8")]     ## рыбка: брюшко, бока, плавники
const LASER: Array = [Color("#FFF4F0"), Color("#FF3B3B"), Color("#7A1426")]    ## красная точка и осколок
const SCOPE_DARK: Color = Color("#0B0810")
const SCOPE_RIM: Array = [Color("#E0A070"), Color("#B4683F"), Color("#5A3020")]  ## медь трубы Смотрителя

var _crew: Array = []                        ## лица работников колеса: по актёру-подставке на котика


## Рыбка — жалованье работников хозяйства (как в игре: «Нет рыбки — работник отдыхает»).
## spin — поворот, °; wag — хвост бьётся; hide — не рисовать.
func _paint_fish(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	var flap: float = roundf(sin(a.age * 22.0)) if a.v("wag") > 0.5 else 0.0
	_part(cv, [Rect2(-4.0, -2.0, 9.0, 5.0), Rect2(-2.0, -3.0, 5.0, 7.0), Rect2(5.0, -1.0, 1.0, 3.0),
			Rect2(-6.0, -1.0 + flap, 2.0, 3.0), Rect2(-8.0, -3.0 + flap, 2.0, 3.0), Rect2(-8.0, 1.0 + flap, 2.0, 3.0)], FISH[1])
	_fill(cv, [Rect2(-3.0, 1.0, 7.0, 2.0), Rect2(-1.0, 3.0, 3.0, 1.0)], FISH[0])
	_fill(cv, [Rect2(-1.0, -3.0, 3.0, 1.0), Rect2(-8.0, -3.0 + flap, 1.0, 2.0), Rect2(-8.0, 2.0 + flap, 1.0, 2.0)], FISH[2])
	_fill(cv, [Rect2(3.0, -1.0, 1.0, 1.0)], OUT)


## Красная точка от осколка красного кристалла (свет того же луча, что под сводом нор): светится
## сама. gem — осколок в лапке в точке (fx, fy) px мира; beam — бледный луч от осколка к точке;
## lit — яркость точки (0 — погасла).
func _glow_laser(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var lit: float = a.v("lit", 1.0)
	var gem: Vector2 = Vector2(a.v("fx"), a.v("fy")).round()
	if lit > 0.05:
		var p: float = 0.85 + 0.15 * sin(a.age * 11.0)
		if a.v("gem") > 0.5 and a.v("beam") > 0.01:
			cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			cv.draw_line(gem, a.at.round(), Color(LASER[1], 0.3 * a.v("beam") * lit), 1.0)
		cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
		cv.draw_rect(Rect2(-5.0, -1.0, 10.0, 2.0), Color(LASER[1], 0.18 * p * lit))
		cv.draw_rect(Rect2(-3.0, -2.0, 6.0, 4.0), Color(LASER[1], 0.3 * p * lit))
		cv.draw_rect(Rect2(-2.0, -1.0, 4.0, 2.0), Color(LASER[1], lit))
		cv.draw_rect(Rect2(-1.0, -1.0, 2.0, 1.0), Color(LASER[0], lit))
	if a.v("gem") > 0.5:
		cv.draw_set_transform(gem, 0.0, Vector2.ONE)
		cv.draw_rect(Rect2(-3.0, -3.0, 6.0, 6.0), Color(LASER[1], 0.18))
		_part(cv, [Rect2(-1.0, -2.0, 2.0, 4.0), Rect2(-2.0, -1.0, 4.0, 2.0)], LASER[1], LASER[2])
		_fill(cv, [Rect2(-1.0, -2.0, 1.0, 2.0)], LASER[0])


## Колесо воды второй части (рисунок StrangeFolk): обод с лопастями, на каждой лопасти — белый
## котик-работник в фартуке (Workers). Колесо игры крутится само и останавливается не там, где
## нужно кадру, поэтому здесь его копия: turn — поворот, ° (котик 0 наверху при turn = 0, 360…).
## crowd — лица работников (как mood котика), sing — все поют; boss — лицо старшего (котик 0),
## gape — он раскрыл рот, smile — улыбка; губы старшего — по голосу (mouth).
func _paint_wheel(cv: CanvasItem, a: Actor) -> void:
	var turn: float = deg_to_rad(a.v("turn"))
	var hub: Vector2 = a.at.round()
	var rim: float = StrangeFolk.WHEEL_RIM
	var tooth: float = StrangeFolk.WHEEL_TOOTH
	for k in StrangeFolk.WHEEL_BLADES:
		cv.draw_set_transform(hub, turn + TAU * float(k) / float(StrangeFolk.WHEEL_BLADES), Vector2.ONE)
		cv.draw_rect(Rect2(-5.0, -(rim + tooth) - 1.0, 10.0, tooth + 3.0), StrangeFolk.C_WHEEL_D)
		cv.draw_rect(Rect2(-4.0, -(rim + tooth), 8.0, tooth + 2.0), StrangeFolk.C_WHEEL)
	cv.draw_set_transform(hub, turn, Vector2.ONE)
	cv.draw_arc(Vector2.ZERO, rim - 5.0, 0.0, TAU, 64, StrangeFolk.C_WHEEL_D, 13.0)
	cv.draw_arc(Vector2.ZERO, rim - 5.0, 0.0, TAU, 64, StrangeFolk.C_WHEEL, 10.0)
	cv.draw_set_transform(hub, 0.0, Vector2.ONE)
	cv.draw_arc(Vector2.ZERO, rim - 2.0, -0.6, 0.9, 16, Color("#F4ECFA"), 2.0)
	cv.draw_set_transform(hub, turn, Vector2.ONE)
	for k in 4:
		var spoke: float = PI * 0.25 + PI * 0.5 * float(k)
		cv.draw_line(Vector2.ZERO, Vector2(rim - 10.0, 0.0).rotated(spoke), StrangeFolk.C_WHEEL_D, 3.0)
	cv.draw_circle(Vector2.ZERO, 8.0, StrangeFolk.C_WHEEL_D)
	cv.draw_circle(Vector2.ZERO, 6.0, StrangeFolk.C_HUB)
	var fur: Color = Avatar.cat_coat(Workers.look())["base"]
	for k in StrangeFolk.WHEEL_BLADES:
		var ang: float = turn + TAU * float(k) / float(StrangeFolk.WHEEL_BLADES)
		var spot: Vector2 = hub + Vector2(0.0, -(rim + tooth + 11.0)).rotated(ang)
		cv.draw_set_transform(spot, ang, Vector2(1.0 if k % 2 == 0 else -1.0, 1.0))
		var breath: float = a.age + float(k) * 0.7
		var lay: Dictionary = Avatar.layout(Workers.look(), 1, 0.0, breath, 0.0, false, false)
		Workers.draw_cat(cv, lay, k, breath)
		_mood(cv, _worker(a, k), lay, fur)


## Подставка для лица котика k: _mood рисует по ней, как по котику-актёру.
func _worker(a: Actor, k: int) -> Actor:
	while _crew.size() <= k:
		_crew.append(Actor.new())
	var w: Actor = _crew[k]
	w.age = a.age + float(k) * 1.3
	w.now = {"mood": a.v("boss" if k == 0 else "crowd")}
	if k == 0:
		w.now["gape"] = a.v("gape")
		w.now["smile"] = a.v("smile")
		if a.now.has("mouth"):
			w.now["mouth"] = a.v("mouth")
	elif a.v("sing") > 0.5:
		w.now["mouth"] = 1.0 if int(a.age * 8.0 + float(k) * 0.5) % 2 == 0 else 0.0
	return w


## Подзорная труба Смотрителя изнутри: темнота вокруг круглого окна и медный ободок, поверх кадра.
## r — радиус окна (доля ширины кадра), open 0…1 — окно раскрывается из точки.
func _paint_scope(cv: CanvasItem, a: Actor) -> void:
	if _lens.is_empty():
		return
	var zoom: float = float(_lens.get("zoom", 1.0))
	var c: Vector2 = _lens["at"]
	var half: Vector2 = Vector2(544.0, 964.0) / zoom
	var r: float = a.v("r", 0.45) * 1080.0 / zoom * a.v("open", 1.0)
	var bands: Array = [[18.0 / zoom, SCOPE_RIM[1]], [6.0 / zoom, SCOPE_RIM[2]]]
	var step: float = 2.0 / zoom
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var y: float = c.y - half.y
	while y < c.y + half.y:
		var dy: float = y + step * 0.5 - c.y
		if absf(dy) >= r:
			cv.draw_rect(Rect2(c.x - half.x, y, half.x * 2.0, step), SCOPE_DARK)
		else:
			var w: float = sqrt(r * r - dy * dy)
			cv.draw_rect(Rect2(c.x - half.x, y, half.x - w, step), SCOPE_DARK)
			cv.draw_rect(Rect2(c.x + w, y, half.x - w, step), SCOPE_DARK)
			var outer: float = w
			var inner: float = r
			for band in bands:
				inner -= float(band[0])
				var wi: float = sqrt(inner * inner - dy * dy) if absf(dy) < inner else 0.0
				# Блик на верхней левой дуге ободка.
				var tone: Color = SCOPE_RIM[0] if band[1] == SCOPE_RIM[1] and dy < -0.7 * r else band[1]
				cv.draw_rect(Rect2(c.x - outer, y, outer - wi, step), tone)
				cv.draw_rect(Rect2(c.x + wi, y, outer - wi, step), band[1])
				outer = wi
		y += step
