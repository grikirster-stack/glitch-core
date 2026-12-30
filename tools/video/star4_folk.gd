extends "res://tools/video/star4_props.gd"
## Герои четвёртой части «Звёздного зёрнышка» (docs/video_star_seed_4.md) — котики игры в костюмах:
## Бриндл, Голова Подлужья с хромовыми лапами, Первый и Второй из воды, Морской кот, Многоустый с
## хором на кольце, слушатели и двое в оранжевом, котик со звёздным нимбом.
##
## Тело и голова котика рисуются порознь (Avatar.draw по половинке раскладки): между ними встают
## платье и воротник, поверх — борода, капюшон и шлем, а голова поворачивается на шее (число nod).
## at — ступни; у Головы — низ шеи, у Морского кота — середина головы. Общие числа: walk, gait, work,
## hush, arms (1 — лапка вверх, 2 — раскинуты), nod, tilt, spin, hop, zoom, mood, gape, smile, mouth.

const BARE: int = (4 << 4) | (2 << 8) | (3 << 12)              ## просто ушки: без одёжки и ноши
const LOOK_BRINDLE: int = 2 | BARE
const LOOK_FIRST: int = 13 | BARE
const LOOK_HEAD: int = 7 | BARE
const LOOK_SEACAT: int = 14 | BARE
const LOOK_LADY: int = 4 | BARE

const RED_FUR: Color = Color("#D8452F")
const CRIMSON: Color = Color("#CE3428")
const BRINDLE_BAR: Color = Color("#7E2629")                     ## тигровые полоски
const ROSE: Array = [Color("#FFC4D8"), Color("#EE8AAE"), Color("#B9587F")]
const VIOLET: Array = [Color("#CDBFFF"), Color("#9A86E6"), Color("#6551B0")]
const BEARD: Array = [Color("#FFCB7A"), Color("#DB9340"), Color("#9C5A22")]
const CAPE: Array = [Color("#FFB0AC"), Color("#EC7078"), Color("#B0455A")]
const DRESS: Array = [Color("#9A98FF"), Color("#5B59D6"), Color("#38359A")]
const CLOAK: Array = [Color("#C2B6FA"), Color("#8E80DC"), Color("#5E50A8")]
const SHIRT: Array = [Color("#FFB4C6"), Color("#F0849E"), Color("#BC5472")]
const CAP_PINK: Array = [Color("#FFD0E4"), Color("#F294BE"), Color("#C0608F")]
const LIPS: Color = Color("#D83A4C")
const DOTS: Array = [[Color("#FFB8CC"), Color("#F287A6"), Color("#B9577A"), Color("#FFB24A")],
		[Color("#5A62AE"), Color("#363C80"), Color("#22265A"), Color("#FFC4A0")]]      ## платья слушателей: свет, ткань, тень, горох
const SCARF: Array = [[Color("#FFC4DA"), Color("#EE82AC"), Color("#B4547E")], [Color("#8C96E0"), Color("#4C56A4"), Color("#2E3470")]]

const HEAD_PARTS: Array = ["helmet", "head_v", "head_h", "snout", "eye_b", "eye_f", "visor", "visor_top", "visor_glint",
		"nose", "mouth", "ear_back", "ear_front", "antenna", "antenna_tip", "antenna_tip2"]
const FAR_OFF: Vector2 = Vector2(0.0, 9000.0)


## Точка над головой для облачка реплики.
func head_of(who: String) -> Vector2:
	var a: Actor = find(who)
	if a == null:
		return super(who)
	var tall: float = {"brindle": 32.0, "first": 34.0, "second": 32.0, "head": 45.0, "seacat": 24.0, "mouths": 90.0,
			"dweller": 32.0, "ward": 32.0, "lady": 52.0, "horn": 40.0}.get(a.kind, 0.0)
	if tall <= 0.0:
		return super(who)
	if a.v("swim") > 0.5:
		tall = 18.0
	return a.at + Vector2(0.0, -tall * a.v("zoom", 1.0) - a.v("hop"))


# ------------------------------------------------------------------ КАК ОДЕТЬ КОТИКА

## Оси котика: ступни в at, наклон, прыжок, размер; рисунок игры меряется от середины тела.
func _axes(a: Actor) -> Transform2D:
	var turn: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face) * a.v("wide", 1.0), a.v("tall", 1.0)) * a.v("zoom", 1.0), 0.0,
			(a.at - Vector2(0.0, a.v("hop"))).round())
	return turn.translated_local(Vector2(0.0, -8.0 if a.v("sit") > 0.5 else -11.0)).rotated_local(deg_to_rad(a.v("spin")))


## Оси головы: она кивает и задирается вокруг шеи (nod, °: больше нуля — вниз).
func _head_axes(a: Actor, body: Transform2D, lay: Dictionary) -> Transform2D:
	var neck: Vector2 = Vector2(0.0, (lay["torso"] as Rect2).position.y)
	return body.translated_local(neck + Vector2(a.v("hx"), a.v("hy"))).rotated_local(deg_to_rad(a.v("nod"))).translated_local(-neck)


## Половинка раскладки: только голова или только тело, остальное уезжает далеко за кадр.
static func _half(lay: Dictionary, head: bool) -> Dictionary:
	var out: Dictionary = lay.duplicate(true)
	for key in out:
		if HEAD_PARTS.has(key) == head:
			continue
		if out[key] is Rect2:
			out[key] = Rect2((out[key] as Rect2).position + FAR_OFF, (out[key] as Rect2).size)
		elif out[key] is Array:
			out[key] = (out[key] as Array).map(func(r: Rect2) -> Rect2: return Rect2(r.position + FAR_OFF, r.size))
	return out


## Котик в костюме: under — что за спиной, robe — платье поверх тела, over — что поверх головы.
## style — перекраска шерсти для Avatar.draw (tint, tint_k), fur — какой она вышла.
func _dress(cv: CanvasItem, a: Actor, look: int, style: Dictionary, fur: Color, under: Callable, robe: Callable, over: Callable) -> void:
	var paint: Dictionary = {"shadow": false}
	paint.merge(style)
	var lay: Dictionary = Avatar.layout(look, 1, a.phase * TAU, a.age, a.v("walk"), a.v("air") > 0.5, a.v("work") > 0.5,
			Avatar.POSE_SIT if a.v("sit") > 0.5 else Avatar.POSE_STAND)
	var body: Transform2D = _axes(a)
	cv.draw_set_transform_matrix(body)
	if under.is_valid():
		under.call(lay)
	Avatar.draw(cv, _half(lay, false), look, paint)
	robe.call(lay)
	cv.draw_set_transform_matrix(_head_axes(a, body, lay))
	Avatar.draw(cv, _half(lay, true), look, paint)
	_mood(cv, a, lay, fur)
	if over.is_valid():
		over.call(lay)


## Подол качается на шаге, а у стоящего чуть дышит.
static func _sway(a: Actor) -> float:
	return roundf(sin(a.phase * TAU) * 1.4) if a.v("walk") > 0.1 else roundf(sin(a.age * 1.5 + a.at.x * 0.3) * 0.55)


## Платье до пят: грудь, пояс, подол колоколом; trim — кайма.
func _gown(cv: CanvasItem, a: Actor, lay: Dictionary, tones: Array, trim: Color) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	var s: float = _sway(a)
	var low: Rect2 = Rect2(-7.0 + minf(s, 0.0), by + 11.0, 14.0 + absf(s), 4.0)
	_part(cv, [Rect2(-5.0, by + 1.0, 10.0, 7.0), Rect2(-6.0, by + 7.0, 12.0, 5.0), low], tones[1])
	_fill(cv, [Rect2(-5.0, by + 1.0, 2.0, 6.0), Rect2(-6.0, by + 7.0, 2.0, 4.0), Rect2(low.position, Vector2(2.0, 4.0)),
			Rect2(-1.0, by + 9.0, 1.0, 5.0)], tones[2])
	_fill(cv, [Rect2(4.0, by + 8.0, 1.0, 3.0), Rect2(5.0, by + 11.0, 1.0, 3.0), Rect2(3.0, by + 2.0, 1.0, 4.0)], tones[0])
	_fill(cv, [Rect2(low.position.x, by + 14.0, low.size.x, 1.0)], trim)


func _belt(cv: CanvasItem, lay: Dictionary, col: Color, top: Color, buckle: Color, pin: Color, drop: float = 0.0) -> void:
	var by: float = (lay["torso"] as Rect2).position.y + drop
	_fill(cv, [Rect2(-5.0, by + 6.0, 10.0, 2.0)], col)
	_fill(cv, [Rect2(-5.0, by + 6.0, 10.0, 1.0)], top)
	_fill(cv, [Rect2(0.0, by + 5.0, 4.0, 4.0)], buckle)
	_fill(cv, [Rect2(1.0, by + 6.0, 2.0, 2.0)], pin)


## Рукав и лапка: висит, тянется вперёд (work), подносит лапку к губам (hush), поднята (arms 1)
## или раскинута (arms 2, дальняя — _far_sleeve). mitt — перчатка.
func _cuff(cv: CanvasItem, a: Actor, lay: Dictionary, tones: Array, mitt: Array) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	var arms: int = int(roundf(a.v("arms")))
	var cloth: Array = [lay["arm"]]
	var paw: Rect2 = lay["glove"]
	if arms == 1:
		cloth = [Rect2(4.0, by + 1.0, 6.0, 4.0), Rect2(8.0, by - 3.0, 4.0, 5.0)]
		paw = Rect2(8.0, by - 7.0, 4.0, 4.0)
	elif arms == 2:
		cloth = [Rect2(4.0, by + 1.0, 9.0, 4.0), Rect2(10.0, by + 4.0, 3.0, 2.0)]
		paw = Rect2(13.0, by, 4.0, 4.0)
	elif a.v("hush") > 0.5:
		cloth = [Rect2(4.0, by + 2.0, 4.0, 4.0), Rect2(8.0, by + 1.0, 2.0, 3.0)]
		paw = Rect2(8.0, by - 3.0, 3.0, 4.0)
	elif a.v("work") > 0.5:
		cloth = [Rect2(3.0, by + 2.0, 6.0, 4.0)]
		paw = Rect2(9.0, by + 1.0, 4.0, 4.0)
	_part(cv, cloth, tones[1])
	for r in cloth:
		_fill(cv, [Rect2((r as Rect2).position, Vector2(1.0, (r as Rect2).size.y))], tones[2])
		_fill(cv, [Rect2((r as Rect2).position + Vector2(1.0, 0.0), Vector2((r as Rect2).size.x - 1.0, 1.0))], tones[0])
	_part(cv, [paw], mitt[1])
	_fill(cv, [Rect2(paw.position, Vector2(1.0, paw.size.y - 1.0))], mitt[0])
	_fill(cv, [Rect2(paw.end.x - 2.0, paw.end.y - 1.0, 2.0, 1.0)], mitt[2])


## Дальний рукав: виден, только когда лапки раскинуты.
func _far_sleeve(lay: Dictionary, cv: CanvasItem, a: Actor, tones: Array, mitt: Array) -> void:
	if int(roundf(a.v("arms"))) != 2:
		return
	var by: float = (lay["torso"] as Rect2).position.y
	_part(cv, [Rect2(-13.0, by + 1.0, 9.0, 4.0), Rect2(-13.0, by + 4.0, 3.0, 2.0)], tones[1])
	_fill(cv, [Rect2(-13.0, by + 4.0, 3.0, 2.0), Rect2(-13.0, by + 1.0, 1.0, 4.0)], tones[2])
	_part(cv, [Rect2(-17.0, by, 4.0, 4.0)], mitt[1])
	_fill(cv, [Rect2(-17.0, by, 1.0, 3.0)], mitt[0])


## Тени на веках: col над каждым глазом, wing — стрелкой наружу.
func _lids_of(cv: CanvasItem, lay: Dictionary, col: Color, wing: bool = false) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	_fill(cv, [Rect2(-3.0, hy + 2.0, 3.0, 1.0), Rect2(2.0, hy + 2.0, 4.0, 1.0)], col)
	if wing:
		_fill(cv, [Rect2(-4.0, hy + 1.0, 2.0, 1.0), Rect2(5.0, hy + 1.0, 2.0, 1.0)], col)


## Чёрные усы колечками под носом: drop — на сколько строк ниже обычного.
func _whisk(cv: CanvasItem, lay: Dictionary, col: Color, drop: float = 0.0) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y + drop
	_fill(cv, [Rect2(1.0, hy + 8.0, 4.0, 1.0), Rect2(6.0, hy + 8.0, 3.0, 1.0), Rect2(0.0, hy + 7.0, 1.0, 1.0), Rect2(9.0, hy + 7.0, 1.0, 1.0)], col)


# ------------------------------------------------------------------ БРИНДЛ

## Рыжий тигровый котик с бородой: розовая мантия, острый лиловый воротник в блёстках, пояс с чёрной
## пряжкой, лиловые перчатки. Числа сверх общих: swim — плывёт (at — середина тела), lit — глаза горят.
func _paint_brindle(cv: CanvasItem, a: Actor) -> void:
	var fur: Color = (Avatar.cat_coat(LOOK_BRINDLE)["base"] as Color).lerp(RED_FUR, 0.5)
	var b: Actor = _swims(a)
	_dress(cv, b, LOOK_BRINDLE, {"tint": RED_FUR, "tint_k": 0.5}, fur, _far_sleeve.bind(cv, b, ROSE, VIOLET),
			_brindle_robe.bind(cv, b), _brindle_face.bind(cv, a))


## Пловец: тело лежит, голова смотрит вперёд, лапка тянется вперёд, подол — волной.
func _swims(a: Actor) -> Actor:
	if a.v("swim") < 0.5:
		return a
	var b: Actor = Actor.new()
	b.name = a.name
	b.at = a.at + Vector2(0.0, 6.0 + roundf(sin(a.age * 2.2) * 1.5))
	b.face = a.face
	b.age = a.age
	b.talk = a.talk
	b.phase = a.age * 1.6
	b.now = a.now.duplicate()
	b.now.merge({"spin": 74.0 + sin(a.age * 2.2) * 4.0, "nod": -64.0, "arms": 1.0, "walk": 1.0, "hx": 0.0, "hy": -1.0}, true)
	return b


func _brindle_robe(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_gown(cv, a, lay, ROSE, ROSE[2])
	_fill(cv, [Rect2(1.0, by + 11.0, 3.0, 3.0)], VIOLET[1])
	_fill(cv, [Rect2(1.0, by + 11.0, 1.0, 3.0)], VIOLET[0])
	_belt(cv, lay, VIOLET[1], VIOLET[0], DARK, Color("#4A4258"), 3.0)
	_cuff(cv, a, lay, ROSE, VIOLET)
	# Воротник: острые плечи и широкий клин на груди, весь в блёстках.
	_part(cv, [Rect2(-9.0, by + 1.0, 18.0, 3.0), Rect2(-12.0, by, 5.0, 2.0), Rect2(7.0, by, 5.0, 2.0), Rect2(-7.0, by + 4.0, 14.0, 2.0),
			Rect2(-4.0, by + 6.0, 8.0, 1.0)], VIOLET[1])
	_fill(cv, [Rect2(-9.0, by + 3.0, 2.0, 1.0), Rect2(-7.0, by + 5.0, 3.0, 1.0), Rect2(-4.0, by + 6.0, 3.0, 1.0)], VIOLET[2])
	_fill(cv, [Rect2(-12.0, by, 4.0, 1.0), Rect2(8.0, by, 4.0, 1.0), Rect2(5.0, by + 4.0, 2.0, 1.0)], VIOLET[0])
	for i in 9:
		if sin(a.age * 3.1 + float(i) * 1.9) > -0.2:
			_fill(cv, [Rect2([-11.0, -8.0, -6.0, -5.0, -2.0, 2.0, 5.0, 7.0, 10.0][i], by + [1.0, 2.0, 4.0, 2.0, 5.0, 6.0, 5.0, 2.0, 1.0][i], 1.0, 1.0)], GLITTER)


func _brindle_face(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	_fill(cv, [Rect2(-3.0, hy, 1.0, 2.0), Rect2(-1.0, hy, 1.0, 2.0), Rect2(1.0, hy, 1.0, 2.0), Rect2(3.0, hy, 1.0, 1.0),
			Rect2(-7.0, hy + 5.0, 2.0, 1.0), Rect2(-7.0, hy + 7.0, 2.0, 1.0)], BRINDLE_BAR)
	_lids_of(cv, lay, SHADOW_BLUE)
	# Борода лопатой от щеки, рот остаётся над ней.
	_part(cv, [Rect2(-6.0, hy + 7.0, 3.0, 3.0), Rect2(-5.0, hy + 9.0, 13.0, 3.0), Rect2(-3.0, hy + 12.0, 10.0, 1.0),
			Rect2(-1.0, hy + 13.0, 6.0, 1.0)], BEARD[1])
	_fill(cv, [Rect2(-3.0, hy + 8.0, 10.0, 1.0)], BEARD[1])
	_fill(cv, [Rect2(-6.0, hy + 7.0, 1.0, 3.0), Rect2(-5.0, hy + 10.0, 1.0, 2.0), Rect2(-1.0, hy + 11.0, 1.0, 2.0), Rect2(3.0, hy + 11.0, 1.0, 3.0),
			Rect2(6.0, hy + 10.0, 1.0, 2.0)], BEARD[2])
	_fill(cv, [Rect2(-3.0, hy + 9.0, 1.0, 3.0), Rect2(1.0, hy + 10.0, 1.0, 4.0), Rect2(5.0, hy + 10.0, 1.0, 3.0)], BEARD[0])
	_fill(cv, [Rect2(1.0, hy + 7.0, 4.0, 1.0), Rect2(6.0, hy + 7.0, 3.0, 1.0)], BEARD[0])
	if a.says() or a.v("gape") > 0.5:
		_fill(cv, [Rect2(4.0, hy + 8.0, 4.0, 3.0)], OUT)
		_fill(cv, [Rect2(5.0, hy + 10.0, 2.0, 1.0)], PAD)
	else:
		_fill(cv, [Rect2(4.0, hy + 8.0, 4.0, 1.0)], Color("#A8323A"))


func _glow_brindle(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit")
	if lit <= 0.01:
		return
	var b: Actor = _swims(a)
	var lay: Dictionary = Avatar.layout(LOOK_BRINDLE, 1, b.phase * TAU, b.age, b.v("walk"), b.v("air") > 0.5, b.v("work") > 0.5)
	cv.draw_set_transform_matrix(_head_axes(b, _axes(b), lay))
	var hy: float = (lay["head_v"] as Rect2).position.y
	for x in [-1.0, 3.5]:
		_beam(cv, Vector2(x, hy + 5.0), Vector2(1.5, 2.0), lit, Color("#FFE9C8"))


# ------------------------------------------------------------------ ПЕРВЫЙ И ВТОРОЙ

## Первый: розовый котик в коралловом плаще с капюшоном поверх синего платья, усы, синие тени.
func _paint_first(cv: CanvasItem, a: Actor) -> void:
	_dress(cv, a, LOOK_FIRST, {}, Avatar.cat_coat(LOOK_FIRST)["base"], _cloak_back.bind(cv, a, CAPE, DRESS, CAP_PINK),
			_first_robe.bind(cv, a), _hood.bind(cv, CAPE))


## Изнанка плаща за спиной.
func _cloak_back(lay: Dictionary, cv: CanvasItem, a: Actor, tones: Array, sleeve: Array, mitt: Array) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_part(cv, [Rect2(-10.0, by - 1.0, 20.0, 15.0)], tones[2])
	_far_sleeve(lay, cv, a, sleeve, mitt)


## Полы плаща: задняя широкая, передняя узкая.
func _cloak_front(lay: Dictionary, cv: CanvasItem, tones: Array) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_part(cv, [Rect2(-10.0, by + 1.0, 6.0, 13.0), Rect2(6.0, by + 1.0, 4.0, 13.0)], tones[1])
	_fill(cv, [Rect2(-10.0, by + 1.0, 2.0, 13.0), Rect2(6.0, by + 2.0, 1.0, 12.0)], tones[2])
	_fill(cv, [Rect2(-5.0, by + 3.0, 1.0, 11.0), Rect2(9.0, by + 2.0, 1.0, 11.0)], tones[0])


## Лапка из-под плаща видна, только когда занята делом.
static func _busy(a: Actor) -> bool:
	return a.v("work") > 0.5 or a.v("hush") > 0.5 or a.v("arms") > 0.5


func _first_robe(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	_gown(cv, a, lay, DRESS, DRESS[2])
	_belt(cv, lay, DARK, Color("#3A3448"), DARK, GOLD)
	_cloak_front(lay, cv, CAPE)
	if _busy(a):
		_cuff(cv, a, lay, DRESS, CAP_PINK)


## Капюшон с бугорками ушей: лицо открыто, под подбородком — складка.
func _hood(lay: Dictionary, cv: CanvasItem, tones: Array) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	_lids_of(cv, lay, SHADOW_BLUE, true)
	_whisk(cv, lay, DARK)
	_part(cv, [Rect2(-7.0, hy - 6.0, 4.0, 4.0), Rect2(3.0, hy - 6.0, 4.0, 4.0), Rect2(-7.0, hy - 3.0, 15.0, 3.0), Rect2(-9.0, hy - 1.0, 5.0, 14.0),
			Rect2(-5.0, hy - 1.0, 14.0, 2.0), Rect2(8.0, hy, 2.0, 11.0), Rect2(-6.0, hy + 11.0, 15.0, 3.0)], tones[1])
	_fill(cv, [Rect2(-9.0, hy + 1.0, 2.0, 12.0), Rect2(-6.0, hy + 13.0, 15.0, 1.0), Rect2(-4.0, hy, 12.0, 1.0)], tones[2])
	_fill(cv, [Rect2(-6.0, hy - 6.0, 2.0, 1.0), Rect2(4.0, hy - 6.0, 2.0, 1.0), Rect2(-3.0, hy - 3.0, 9.0, 1.0), Rect2(-7.0, hy - 2.0, 1.0, 6.0),
			Rect2(9.0, hy + 1.0, 1.0, 8.0)], tones[0])


## Второй: красный котик в сиреневой накидке, розовой рубахе и с чёрным поясом; голос он проглотил.
func _paint_second(cv: CanvasItem, a: Actor) -> void:
	var fur: Color = (Avatar.cat_coat(LOOK_BRINDLE)["base"] as Color).lerp(CRIMSON, 0.72)
	_dress(cv, a, LOOK_BRINDLE, {"tint": CRIMSON, "tint_k": 0.72}, fur, _cloak_back.bind(cv, a, CLOAK, SHIRT, CLOAK),
			_second_robe.bind(cv, a), _second_face.bind(cv, a))


func _second_robe(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_gown(cv, a, lay, SHIRT, SHIRT[2])
	_belt(cv, lay, DARK, Color("#3A3448"), DARK, GOLD)
	_cloak_front(lay, cv, CLOAK)
	_part(cv, [Rect2(-8.0, by, 5.0, 3.0), Rect2(5.0, by, 4.0, 3.0)], CLOAK[1])
	_part(cv, [Rect2(-1.0, by + 1.0, 3.0, 2.0)], GOLD)
	if _busy(a):
		_cuff(cv, a, lay, SHIRT, CLOAK)


func _second_face(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	_whisk(cv, lay, DARK, 1.0)
	if not a.says() and a.v("gape") < 0.5:
		_fill(cv, [Rect2(4.0, (lay["head_v"] as Rect2).position.y + 10.0, 3.0, 1.0)], LIPS)


# ------------------------------------------------------------------ ГОЛОВА ПОДЛУЖЬЯ

const HELM: Rect2 = Rect2(-26.0, -46.0, 52.0, 48.0)

## Парящая голова кремового котика в розовом шлеме с двумя шлангами-«ушами»: at — низ шеи, float — размах.
func _paint_head(cv: CanvasItem, a: Actor) -> void:
	var lay: Dictionary = Avatar.layout(LOOK_HEAD, 1, 0.0, 0.0, 0.0, false, false)
	var at: Transform2D = _head_at(a)
	cv.draw_set_transform_matrix(at)
	cv.draw_texture(_bake("helm_back", HELM, _helm_back), HELM.position)
	Avatar.draw(cv, _half(lay, true), LOOK_HEAD, {"shadow": false})
	_mood(cv, a, lay, Avatar.cat_coat(LOOK_HEAD)["base"])
	cv.draw_texture(_bake("helm_front", HELM, _helm_front), HELM.position)


func _head_at(a: Actor) -> Transform2D:
	var bob: float = roundf(sin(a.age * 1.5) * a.v("float", 1.6))
	return Transform2D(deg_to_rad(a.v("tilt") + a.v("nod")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0), 0.0,
			(a.at + Vector2(0.0, bob - a.v("hop"))).round())


## Шланги, шея и розовое кольцо под ней.
func _helm_back(s: Sketch) -> void:
	for side in [-1.0, 1.0]:
		_tube(s, _pts([side * 5, -19, side * 6, -28, side * 10, -36, side * 17, -37, side * 21, -29, side * 20, -18, side * 15, -11, side * 9, -9]),
				2.4, CAP_PINK, OUT, 3.0)
	_form(s, func(m: PixelCanvas) -> void: m.draw_circle(Vector2(9.0, -10.0), 3.4, Color.WHITE), CHROME, OUT, 2, 1)
	_body(s, _pts([-4, -6, 5, -6, 5, 0, -4, 0]), [Color("#FFF4DC"), Color("#F2E6CC"), Color("#C8B48E")], OUT, 1, 1)
	_body(s, _pts([-7, -2, 8, -2, 8, 1, -7, 1]), CAP_PINK, OUT, 1, 1)


## Шлем облегает голову: сверху бугорки ушей с раструбами шлангов, по бокам — хромовые наушники.
func _helm_front(s: Sketch) -> void:
	var c: PixelCanvas = _raw(s)
	var cap: Array = [Rect2(-8, -20, 6, 5), Rect2(2, -20, 6, 5), Rect2(-6, -18, 13, 4), Rect2(-9, -17, 3, 13), Rect2(-8, -5, 5, 2), Rect2(7, -16, 2, 3)]
	for r in cap:
		c.draw_rect((r as Rect2).grow(1.0), OUT)
	for r in cap:
		c.draw_rect(r, CAP_PINK[1])
	for r in [Rect2(-9, -14, 1, 10), Rect2(-8, -4, 5, 1), Rect2(-6, -15, 14, 1)]:
		c.draw_rect(r, CAP_PINK[2])
	for r in [Rect2(-7, -20, 3, 1), Rect2(3, -20, 3, 1), Rect2(-4, -18, 6, 1), Rect2(-7, -17, 1, 3)]:
		c.draw_rect(r, CAP_PINK[0])
	for side in [-1.0, 1.0]:
		c.draw_rect(Rect2(side * 5.0 - 3.0, -22, 6, 3), OUT)
		c.draw_rect(Rect2(side * 5.0 - 2.0, -21, 4, 1), CHROME[0])
	_form(s, func(m: PixelCanvas) -> void: m.draw_circle(Vector2(-9.0, -9.0), 3.4, Color.WHITE), CHROME, OUT, 2, 1)
	s.dab(Rect2(-10, -10, 2, 2), CAP_PINK[1])


const PALM: Rect2 = Rect2(-12.0, -26.0, 24.0, 28.0)

## Хромовая кошачья лапа из ямы: at — запястье. pose: 0 — ладонью к нам, 1 — свесилась, 2 — указывает.
func _paint_palm(cv: CanvasItem, a: Actor) -> void:
	var pose: int = int(roundf(a.v("pose")))
	var bob: float = roundf(sin(a.age * 1.3 + a.at.x) * a.v("float", 1.2))
	cv.draw_set_transform((a.at + Vector2(0.0, bob)).round(), deg_to_rad(a.v("tilt")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	cv.draw_texture(_bake("palm_%d" % pose, PALM, _palm_art.bind(pose)), PALM.position)


func _palm_art(s: Sketch, pose: int) -> void:
	# Рукав-гофра и запястье.
	_body(s, _pts([-3, -8, 4, -8, 4, 1, -3, 1]), CHROME, OUT, 2, 1)
	for y in [-5.0, -2.0]:
		s.dab(Rect2(-3, y, 7, 1), CHROME[2])
	if pose == 1:
		# Свесилась: видна тыльная сторона, пальцы вниз.
		_form(s, func(c: PixelCanvas) -> void:
			c.draw_circle(Vector2(1.0, -11.0), 4.6, Color.WHITE)
			c.draw_rect(Rect2(3.0, -13.0, 6.0, 7.0), Color.WHITE), CHROME, OUT, 2, 1)
		for x in [4.0, 6.0]:
			s.dab(Rect2(x, -8, 1, 2), CHROME[2])
		return
	var toes: Array = [[-6.5, -14.5, 2.3], [-2.5, -18.5, 2.6], [3.0, -18.5, 2.6], [7.0, -14.5, 2.3]]
	if pose == 2:
		toes = [[-5.0, -14.0, 2.2], [-2.0, -17.0, 2.3], [3.0, -17.0, 2.3], [8.0, -12.0, 2.4], [10.0, -12.0, 1.8]]
	for toe in toes:
		_form(s, func(c: PixelCanvas) -> void: c.draw_circle(Vector2(toe[0], toe[1]), toe[2], Color.WHITE), CHROME, OUT, 1, 1)
	_form(s, func(c: PixelCanvas) -> void: c.draw_circle(Vector2(0.5, -11.0), 5.4, Color.WHITE), CHROME, OUT, 2, 1)
	for toe in toes.slice(0, 4):
		s.dab(Rect2(roundf(toe[0]) - 1.0, roundf(toe[1]) - 1.0, 2, 2), PAD)
	_form(s, func(c: PixelCanvas) -> void:
		c.draw_circle(Vector2(0.5, -11.5), 2.0, Color.WHITE)
		c.draw_rect(Rect2(-2.0, -11.0, 5.0, 2.0), Color.WHITE), [PAD, PAD, PAD_D], NO_LINE, 1, 1)


# ------------------------------------------------------------------ МОРСКОЙ КОТ

const LINKS: int = 16
const FAN: Rect2 = Rect2(-27.0, -27.0, 54.0, 54.0)

## Рыжий котик в воротнике-солнце с длинным членистым хвостом. at — середина головы. curl 1 — висит в
## нише, 0 — плывёт (хвост волной назад); ride — за хвост держится Бриндл; lit — глаза горят.
func _paint_seacat(cv: CanvasItem, a: Actor) -> void:
	var zoom: float = a.v("zoom", 1.0)
	var path: PackedVector2Array = _tail_path(a)
	for i in range(LINKS, 0, -1):
		var step: int = int(a.age * 8.0 + float(i)) % 2
		cv.draw_set_transform((a.at + path[i] * zoom).round(), (path[i - 1] - path[i]).angle(), Vector2.ONE * zoom * lerpf(1.0, 0.7, float(i) / float(LINKS)))
		cv.draw_texture(_bake("tail_link_%d" % step, Rect2(-6, -9, 12, 18), _link.bind(step)), Vector2(-6.0, -9.0))
	cv.draw_set_transform((a.at + path[LINKS] * zoom).round(), 0.0, Vector2.ONE * zoom)
	cv.draw_texture(_bake("tail_ball", Rect2(-7, -7, 14, 14), _ball_art), Vector2(-7.0, -7.0))
	if a.v("ride") > 0.5:
		_paint_brindle(cv, _rider(a, path, zoom))
	_seacat_head(cv, a)


## Бриндл летит следом, лапкой за хвост.
func _rider(a: Actor, path: PackedVector2Array, zoom: float) -> Actor:
	var b: Actor = Actor.new()
	b.name = "rider"
	b.age = a.age
	b.face = a.face
	b.at = a.at + (path[LINKS - 5] + Vector2(-19.0 * float(a.face), 2.0)) * zoom
	b.now = {"swim": 1.0, "zoom": zoom, "mood": a.v("rider_mood"), "lit": a.v("rider_lit")}
	return b


func _seacat_head(cv: CanvasItem, a: Actor) -> void:
	var axes: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0), 0.0, a.at.round())
	cv.draw_set_transform_matrix(axes)
	cv.draw_texture(_bake("sun_fan", FAN, _fan), FAN.position)
	cv.draw_set_transform_matrix(axes.translated_local(Vector2(0.0, 10.0)))
	var lay: Dictionary = Avatar.layout(LOOK_SEACAT, 1, 0.0, 0.0, 0.0, false, false)
	var tint: Dictionary = {"shadow": false, "tint": Color("#F07A3C"), "tint_k": 0.6}
	Avatar.draw(cv, _half(lay, true), LOOK_SEACAT, tint)
	_mood(cv, a, lay, (Avatar.cat_coat(LOOK_SEACAT)["base"] as Color).lerp(Color("#F07A3C"), 0.6))
	var hy: float = (lay["head_v"] as Rect2).position.y
	_fill(cv, [Rect2(-3.0, hy + 1.0, 3.0, 1.0), Rect2(2.0, hy + 1.0, 4.0, 1.0)], SILVER)
	_fill(cv, [Rect2(0.0, hy, 1.0, 1.0), Rect2(1.0, hy - 1.0, 1.0, 1.0)], SILVER)


func _glow_seacat(cv: CanvasItem, a: Actor) -> void:
	if a.v("ride") > 0.5 and a.v("rider_lit") > 0.01:
		_glow_brindle(cv, _rider(a, _tail_path(a), a.v("zoom", 1.0)))
	if a.v("lit") <= 0.01:
		return
	var axes: Transform2D = Transform2D(deg_to_rad(a.v("tilt")) * float(a.face), Vector2(float(a.face), 1.0) * a.v("zoom", 1.0), 0.0, a.at.round())
	cv.draw_set_transform_matrix(axes)
	for x in [-1.0, 3.5]:
		_beam(cv, Vector2(x, 0.0), Vector2(1.5, 2.0), a.v("lit"), Color("#FFE9C8"))


## Хвост: точки от головы к шарику.
func _tail_path(a: Actor) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array([Vector2.ZERO])
	var curl: float = a.v("curl")
	var hang: Vector2 = Vector2(0.0, 8.0)
	var trail: Vector2 = Vector2(-8.0 * float(a.face), 4.0)
	for i in range(1, LINKS + 1):
		var k: float = float(i) / float(LINKS)
		var down: float = PI * 0.5 + (0.08 + 1.3 * smoothstep(0.35, 0.95, k)) * float(a.face) + sin(a.age * 1.4 + k * 5.0) * 0.10
		hang += Vector2.from_angle(down) * 4.6
		var back: float = PI if a.face > 0 else 0.0
		var wave: float = sin(a.age * a.v("beat", 5.0) - k * 6.0) * a.v("wave", 0.6) * smoothstep(0.0, 0.4, k)
		trail += Vector2.from_angle(back - wave - deg_to_rad(a.v("rise")) * float(a.face)) * 4.6
		out.append(trail.lerp(hang, curl))
	return out


func _link(s: Sketch, step: int) -> void:
	for side in [-1.0, 1.0]:
		var lean: float = 2.0 if (step == 0) == (side > 0.0) else -1.0
		_form(s, func(c: PixelCanvas) -> void: c.draw_line(Vector2(0, side * 3), Vector2(lean, side * 7), Color.WHITE, 1.6), CORAL, CORAL_OUT, 1, 1)
	_body(s, _pts([-3, -4, 2, -4, 4, -2, 4, 2, 2, 4, -3, 4]), CORAL, CORAL_OUT, 2, 1)
	s.dab(Rect2(-1, -3, 2, 1), Color("#FFE6D4"))


func _ball_art(s: Sketch) -> void:
	_form(s, func(c: PixelCanvas) -> void: c.draw_circle(Vector2.ZERO, 5.0, Color.WHITE), GLASS, CORAL_OUT, 3, 2)
	s.dab(Rect2(-3, -3, 2, 2), Color.WHITE)
	s.dab(Rect2(1, 2, 2, 1), GLASS[0])


## Воротник-солнце: шипы, диск с лучами, стеклянные трубочки вокруг мордочки.
func _fan(s: Sketch) -> void:
	for i in 16:
		var way: Vector2 = Vector2.from_angle(TAU * float(i) / 16.0)
		_body(s, PackedVector2Array([way * 17.0 + way.orthogonal() * 3.4, way * 25.5, way * 17.0 - way.orthogonal() * 3.4]), CORAL, CORAL_OUT, 1, 1)
	_form(s, func(c: PixelCanvas) -> void: c.draw_circle(Vector2.ZERO, 19.0, Color.WHITE), CORAL, CORAL_OUT, 3, 2)
	for i in 16:
		var ray: Vector2 = Vector2.from_angle(TAU * (float(i) + 0.5) / 16.0)
		_stroke(s, PackedVector2Array([ray * 9.0, ray * 18.5]), CORAL[2], 1.0, [CORAL[0], CORAL[1]])
	for i in 12:
		var way: Vector2 = Vector2.from_angle(TAU * (float(i) + 0.5) / 12.0 - PI * 0.5)
		_form(s, func(c: PixelCanvas) -> void: c.draw_line(way * 10.0, way * 15.0, Color.WHITE, 3.0), GLASS, CORAL_OUT, 1, 1)
		s.dab(Rect2((way * 14.0).round() - Vector2(1, 1), Vector2(1, 1)), Color.WHITE)


# ------------------------------------------------------------------ МНОГОУСТЫЙ

const RING: Rect2 = Rect2(-46.0, -98.0, 92.0, 102.0)
const HUB: Vector2 = Vector2(0.0, -48.0)
const CHOIR: Array = [-90.0, -38.0, 12.0, 60.0, 120.0, 168.0, 218.0]     ## где на кольце сидят мордочки, °

## Кольцо на колёсиках: голова котика на шее-вазе, две лапки держат обод, на ободе — семь мордочек хора.
## turn — поворот, ° (0 — лицом к нам, 90 — ребром); many — сколько мордочек поёт, 0…1; mouth — свой рот.
func _paint_mouths(cv: CanvasItem, a: Actor) -> void:
	var angle: float = deg_to_rad(a.v("turn"))
	var wide: float = cos(angle)
	var zoom: float = a.v("zoom", 1.0)
	if absf(wide) < 0.26:
		_place(cv, a.at, a.face * (1 if sin(angle) >= 0.0 else -1), zoom)
		cv.draw_texture(_bake("ring_side", RING, _ring_side), RING.position)
		return
	var axes: Transform2D = Transform2D(0.0, Vector2(wide * float(a.face), 1.0) * zoom, 0.0, a.at.round())
	cv.draw_set_transform_matrix(axes)
	cv.draw_texture(_bake("ring_%d" % int(wide > 0.0), RING, _ring.bind(wide > 0.0)), RING.position)
	if wide > 0.0:
		_choir(cv, a)
	var lay: Dictionary = Avatar.layout(LOOK_BRINDLE, 1, 0.0, 0.0, 0.0, false, false)
	cv.draw_set_transform_matrix(axes.translated_local(HUB + Vector2(0.0, 6.0)).rotated_local(deg_to_rad(a.v("nod"))).translated_local(Vector2(0.0, 3.0)))
	Avatar.draw(cv, _half(lay, true), LOOK_BRINDLE, {"shadow": false, "tint": HOOP[1], "tint_k": 0.35})
	var fur: Color = (Avatar.cat_coat(LOOK_BRINDLE)["base"] as Color).lerp(HOOP[1], 0.35)
	if wide > 0.0:
		_mood(cv, a, lay, fur)
	else:
		_fill(cv, [Rect2(-3.0, -13.0, 9.0, 8.0), Rect2(5.0, -10.0, 3.0, 5.0)], fur)


## Мордочки на ободе: глаза-точки, рот открывается вразнобой, пока поёт хор.
func _choir(cv: CanvasItem, a: Actor) -> void:
	var many: float = a.v("many")
	for i in CHOIR.size():
		var spot: Vector2 = (HUB + Vector2.from_angle(deg_to_rad(CHOIR[i])) * 28.5).round()
		var sings: bool = many * float(CHOIR.size()) > float(i) + 0.01
		var loud: bool = sings and int(a.age * 7.0 + float(i) * 1.7) % 3 != 0
		_fill(cv, [Rect2(spot + Vector2(-3.0, -1.0), Vector2(2.0, 2.0)), Rect2(spot + Vector2(1.0, -1.0), Vector2(2.0, 2.0))], HOOP_OUT)
		_fill(cv, [Rect2(spot + Vector2(-3.0, -1.0), Vector2(1.0, 1.0)), Rect2(spot + Vector2(1.0, -1.0), Vector2(1.0, 1.0))],
				Color.WHITE if sings else Color("#FFD9A0"))
		if loud:
			_fill(cv, [Rect2(spot + Vector2(-2.0, 2.0), Vector2(4.0, 3.0))], HOOP_OUT)
			_fill(cv, [Rect2(spot + Vector2(-1.0, 4.0), Vector2(2.0, 1.0))], PAD_D)
		else:
			_fill(cv, [Rect2(spot + Vector2(-1.0, 2.0), Vector2(2.0, 1.0))], HOOP_OUT)


func _legs(s: Sketch, spread: float) -> void:
	for x in [-spread, 0.0, spread]:
		_body(s, _pts([x * 0.6 - 2, -20, x * 0.6 + 3, -20, x + 2, -4, x - 1, -4]), HOOP, HOOP_OUT, 1, 1)
		_form(s, func(c: PixelCanvas) -> void: c.draw_circle(Vector2(x + 0.5, -2.5), 2.6, Color.WHITE), CHROME, HOOP_OUT, 1, 1)


func _ring(s: Sketch, front: bool) -> void:
	_legs(s, 20.0)
	for way in [Vector2(0, -1), Vector2(-0.87, -0.5), Vector2(0.87, -0.5)]:
		_body(s, PackedVector2Array([HUB + way * 33.0 + way.orthogonal() * 4.5, HUB + way * 46.0, HUB + way * 33.0 - way.orthogonal() * 4.5]), HOOP, HOOP_OUT, 1, 1)
	_form(s, func(c: PixelCanvas) -> void: c.draw_arc(HUB, 28.5, 0.0, TAU, 72, Color.WHITE, 13.0), HOOP, HOOP_OUT, 3, 2)
	_stroke(s, _arc_pts(HUB, 32.5, PI * 1.1, PI * 1.4), Color("#FFE0AE"), 1.0, HOOP)
	# Шея-ваза из нижней дуги.
	_body(s, _bend(_twin([0, -44, 3, -44, 3, -38, 5, -31, 10, -26, 9, -22, 0, -21])), HOOP, HOOP_OUT, 2, 1)
	s.dab(Rect2(-3, -40, 1, 9), Color("#FFE0AE"))
	if not front:
		return
	for deg in CHOIR:
		var spot: Vector2 = (HUB + Vector2.from_angle(deg_to_rad(deg)) * 28.5).round()
		_muzzle(s, spot)
	# Лапки держатся за обод.
	for side in [-1.0, 1.0]:
		var hold: Vector2 = (HUB + Vector2(side * 17.0, -9.0)).round()
		_body(s, _pts([hold.x - side * 9.0, hold.y + 8.0, hold.x - side * 9.0, hold.y + 4.0, hold.x, hold.y - 1.0, hold.x, hold.y + 3.0]), HOOP, HOOP_OUT, 1, 1)
		_form(s, func(c: PixelCanvas) -> void: c.draw_circle(hold + Vector2(side * 2.0, 0.0), 3.2, Color.WHITE), HOOP, HOOP_OUT, 1, 1)
		for y in [-2.0, 0.0, 2.0]:
			s.dab(Rect2(hold.x + side * 4.0 - 1.0, hold.y + y, 2, 1), HOOP_DEEP)


## Мордочка хора 11 × 9 с ушками.
func _muzzle(s: Sketch, spot: Vector2) -> void:
	var tones: Array = [Color("#FFD79A"), Color("#FFB868"), Color("#D87A2A")]
	for side in [-1.0, 1.0]:
		_body(s, PackedVector2Array([spot + Vector2(side * 5.0, -2.0), spot + Vector2(side * 5.0, -6.5), spot + Vector2(side * 1.0, -3.0)]), tones, HOOP_OUT, 1, 1)
	_form(s, func(c: PixelCanvas) -> void:
		c.draw_rect(Rect2(spot + Vector2(-5.0, -3.0), Vector2(10.0, 8.0)), Color.WHITE)
		c.draw_rect(Rect2(spot + Vector2(-4.0, -4.0), Vector2(8.0, 10.0)), Color.WHITE), tones, HOOP_OUT, 1, 1)
	s.dab(Rect2(spot + Vector2(-0.5, 1.0), Vector2(1, 1)), PAD_D)


## Ребром: узкий обод на колёсиках, с одной стороны выглядывает мордочка.
func _ring_side(s: Sketch) -> void:
	_legs(s, 8.0)
	_body(s, _pts([-3, -80, 0, -94, 3, -80]), HOOP, HOOP_OUT, 1, 1)
	_body(s, _bend(_pts([0, -83, 5, -76, 6, -48, 5, -20, 0, -14, -5, -20, -6, -48, -5, -76])), HOOP, HOOP_OUT, 3, 2)
	_stroke(s, _pts([-3, -74, -4, -48, -3, -24]), Color("#FFE0AE"), 1.0, HOOP)
	_body(s, _bend(_pts([5, -56, 9, -58, 13, -54, 14, -49, 11, -44, 5, -42])), [Color("#FFD79A"), Color("#FFB868"), Color("#D87A2A")], HOOP_OUT, 1, 1)
	_body(s, _pts([6, -57, 8, -63, 11, -57]), [Color("#FFD79A"), Color("#FFB868"), Color("#D87A2A")], HOOP_OUT, 1, 1)
	s.dab(Rect2(9, -53, 2, 2), HOOP_OUT)
	s.dab(Rect2(11, -47, 2, 1), HOOP_OUT)


static func _arc_pts(mid: Vector2, r: float, from: float, to: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for k in 13:
		out.append(mid + Vector2.from_angle(lerpf(from, to, float(k) / 12.0)) * r)
	return out


# ------------------------------------------------------------------ СЛУШАТЕЛИ И ДВОЕ В ОРАНЖЕВОМ

## Синие котики с третьим глазом (монахи третьей части) в домашнем: платье в горох и платок. who 0 — розовое,
## 1 — тёмно-синее.
func _paint_dweller(cv: CanvasItem, a: Actor) -> void:
	var who: int = clampi(int(a.v("who")), 0, 1)
	_dress(cv, a, LOOK_MONK, {"tint": BLUE[1], "tint_k": 1.0}, BLUE[1], Callable(), _dotted.bind(cv, a, DOTS[who]), _kerchief.bind(cv, SCARF[who]))


## Платье в горох: горошины через два пикселя, ряды вразбежку.
func _dotted(lay: Dictionary, cv: CanvasItem, a: Actor, tones: Array) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_gown(cv, a, lay, tones, tones[2])
	for row in 4:
		for col in 4:
			var spot: Vector2 = Vector2(-5.0 + float(col) * 3.0 + float(row % 2), by + 4.0 + float(row) * 3.0)
			if spot.x < 6.0:
				_fill(cv, [Rect2(spot, Vector2(1.0, 1.0))], tones[3])
	_cuff(cv, a, lay, tones, [BLUE[0], BLUE[1], PAD])


## Платок: уши под тканью, узел под подбородком.
func _kerchief(lay: Dictionary, cv: CanvasItem, tones: Array) -> void:
	var hy: float = (lay["head_v"] as Rect2).position.y
	_part(cv, [Rect2(-7.0, hy - 4.0, 3.0, 3.0), Rect2(4.0, hy - 4.0, 3.0, 3.0), Rect2(-7.0, hy - 2.0, 14.0, 2.0), Rect2(-8.0, hy, 4.0, 11.0),
			Rect2(-4.0, hy + 11.0, 9.0, 2.0)], tones[1])
	_fill(cv, [Rect2(-8.0, hy + 1.0, 1.0, 10.0), Rect2(-4.0, hy + 12.0, 9.0, 1.0)], tones[2])
	_fill(cv, [Rect2(-6.0, hy - 4.0, 1.0, 1.0), Rect2(5.0, hy - 4.0, 1.0, 1.0), Rect2(-4.0, hy - 2.0, 8.0, 1.0), Rect2(-5.0, hy, 1.0, 9.0)], tones[0])
	_part(cv, [Rect2(2.0, hy + 12.0, 3.0, 2.0)], tones[0])


## Третий глаз слушателя светится, как у монахов.
func _glow_dweller(cv: CanvasItem, a: Actor) -> void:
	var lay: Dictionary = Avatar.layout(LOOK_MONK, 1, a.phase * TAU, a.age, a.v("walk"), false, false)
	cv.draw_set_transform_matrix(_head_axes(a, _axes(a), lay))
	var hy: float = (lay["head_v"] as Rect2).position.y
	var pulse: float = 0.7 + 0.3 * sin(a.age * 4.0 + a.at.x)
	cv.draw_rect(Rect2(-1.0, hy - 1.0, 4.0, 4.0), Color(MINT, 0.25 * pulse))
	cv.draw_rect(Rect2(0.0, hy, 2.0, 2.0), Color(MINT, pulse))


## Старый знакомый (Тим, Кир) в оранжевой накидке паломника: число look — чей он.
func _paint_ward(cv: CanvasItem, a: Actor) -> void:
	var look: int = int(a.v("look", 73.0))
	var fur: Color = Avatar.cat_coat(look)["base"]
	var lay: Dictionary = Avatar.layout(look, 1, a.phase * TAU, a.age, a.v("walk"), a.v("air") > 0.5, a.v("work") > 0.5,
			Avatar.POSE_SIT if a.v("sit") > 0.5 else Avatar.POSE_STAND)
	cv.draw_set_transform_matrix(_axes(a))
	Avatar.draw(cv, lay, look, {"shadow": false})
	_robe(cv, a, lay, MONK_ROBE, GOLD)
	_sleeve(cv, a, lay, MONK_ROBE, fur)
	_mood(cv, a, lay, fur)


# ------------------------------------------------------------------ КОТИК СО ЗВЁЗДНЫМ НИМБОМ

const HALO: Rect2 = Rect2(-26.0, -66.0, 52.0, 58.0)
const STAR: Vector2 = Vector2(0.0, -45.0)                      ## большая звезда нимба: число star 0…1 — разгорается

## Серый котик в розовом платке и накидке; за головой — заострённое окно, полное звёзд. Кто это — неизвестно.
func _paint_lady(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	cv.draw_texture(_bake("halo", HALO, _halo_art), HALO.position)
	_dress(cv, a, LOOK_LADY, {}, Avatar.cat_coat(LOOK_LADY)["base"], Callable(), _shawl.bind(cv, a), _kerchief.bind(cv, ROSE))


## Накидка на плечах поверх платья.
func _shawl(lay: Dictionary, cv: CanvasItem, a: Actor) -> void:
	var by: float = (lay["torso"] as Rect2).position.y
	_gown(cv, a, lay, ROSE, VIOLET[1])
	_part(cv, [Rect2(-8.0, by + 1.0, 16.0, 4.0), Rect2(-9.0, by + 4.0, 6.0, 8.0), Rect2(6.0, by + 4.0, 3.0, 8.0)], ROSE[1])
	_fill(cv, [Rect2(-9.0, by + 4.0, 2.0, 8.0), Rect2(-8.0, by + 4.0, 16.0, 1.0)], ROSE[2])
	_fill(cv, [Rect2(-6.0, by + 1.0, 12.0, 1.0), Rect2(-4.0, by + 5.0, 1.0, 7.0), Rect2(8.0, by + 5.0, 1.0, 6.0)], ROSE[0])


func _glow_lady(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	for i in 54:
		var spot: Vector2 = Vector2(roundf((_rnd(i, 1.7) - 0.5) * 32.0), roundf(-56.0 + _rnd(i, 5.3) * 40.0))
		var room: float = 13.0 if spot.y > -38.0 else remap(spot.y, -58.0, -38.0, 0.0, 13.0)
		if absf(spot.x) > room or (absf(spot.x) < 10.0 and spot.y > -35.0) or spot.distance_to(STAR) < 5.0:
			continue
		_twinkle(cv, spot, 1.0 if i % 3 == 0 else 0.0, 0.6 + 0.4 * sin(a.age * (2.0 + _rnd(i, 3.0) * 3.0) + float(i)))
	_twinkle(cv, STAR, roundf(2.0 + 5.0 * a.v("star") + 0.6 * sin(a.age * 4.0)), 0.85 + 0.15 * sin(a.age * 6.0))


## Звёздочка: точка и лучи длиной arm.
static func _twinkle(cv: CanvasItem, spot: Vector2, arm: float, lit: float) -> void:
	if arm > 0.0:
		cv.draw_rect(Rect2(spot - Vector2(arm, 0.0), Vector2(arm * 2.0 + 1.0, 1.0)), Color(Color("#C8D4FF"), lit * 0.6))
		cv.draw_rect(Rect2(spot - Vector2(0.0, arm), Vector2(1.0, arm * 2.0 + 1.0)), Color(Color("#C8D4FF"), lit * 0.6))
	if arm > 2.0:
		cv.draw_rect(Rect2(spot - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), Color(Color("#E8EEFF"), lit * 0.8))
	cv.draw_rect(Rect2(spot, Vector2.ONE), Color(Color.WHITE, lit))


func _halo_art(s: Sketch) -> void:
	_body(s, _bend(_twin([0, -64, 12, -52, 20, -40, 21, -24, 18, -12, 0, -10])), VIOLET, OUT, 2, 2)
	_body(s, _bend(_twin([0, -58, 9, -49, 16, -38, 17, -24, 15, -13, 0, -12])), [Color("#2A2A6E"), Color("#16164A"), Color("#0C0C30")], Color("#3A2E7A"), 3, 2)
