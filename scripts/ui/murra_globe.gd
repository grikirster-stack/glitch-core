class_name MurraGlobe
extends RefCounted
## Мурра издалека — в телескопе Звёздочки и на карте в кабине котолёта (TelescopeView): одна мохнатая
## планета, а края — пятна на ней, кольцом вокруг серединки, по порядку котолёта. Раньше каждый край
## рисовали отдельной планетой, а глобус в той же комнате говорил: «вот горы, вот снег, вот грибной лес».
##
## Рисунок меняют письма Первой семёрки (ADR-039, «Телескоп показывает то, что уже узнали»): с Гор — Мурра
## дышит, из Адского края — в серединке мигает огонёк, из Костяного — видны ушки и хвост: это кошка спит
## клубком. Здесь — только картинка (paint) и места краёв; дыхание, огонёк и метки рисует TelescopeView.
##
## Шерсть закручена вокруг серединки с самого начала: разгадка на виду, но узнать её можно только потом.

## Кольцо краёв, в долях радиуса планеты: удаление середины пятна и его радиус.
const RING: float = 0.61
const LAND_R: float = 0.235
## Угол первого края (Мурград — слева повыше), дальше по часовой стрелке.
const FIRST_ANGLE: float = -PI * 0.875
## Точек картинки на радиус планеты: рисунок крупный, как всё в игре.
const DOTS: float = 38.0
## Картинка шире планеты во столько раз: место ушкам и хвосту.
const ROOM: float = 1.42

const FUR: Array[Color] = [Color("#2F6E66"), Color("#3F8A7C"), Color("#4FA08C"), Color("#6BB89C")]
const STRIPE: Color = Color("#1F4F4E")
const TIP: Color = Color("#DDEFE2")
const EAR: Color = Color("#E79AA8")
const OUT: Color = Color("#2A1E24")
## Край, которого ещё не разглядеть.
const FOG: Color = Color("#23263C")
const FOG_MARK: Color = Color("#8E93C4")
const UNKNOWN: Array[String] = ["..###..", ".#...#.", ".....#.", "...##..", "...#...", ".......", "...#..."]
## Свет — сверху слева. Ступени: [ярче этого порога, во сколько раз светлее].
const LIGHT: Vector3 = Vector3(-0.45, -0.6, 0.66)
const STEPS: Array = [[0.86, 1.12], [0.52, 1.0], [0.2, 0.84], [-0.12, 0.66], [-9.0, 0.5]]
## Ушки: середина, полширины у основания (рад) и кончик (доля радиуса); внутри — розовое.
const EARS: Array[float] = [-2.2, -0.94]
const EAR_HALF: float = 0.3
const EAR_TOP: float = 1.36
## Хвост: лежит вдоль нижнего края, от правого бока почти до левого (рад от оси x вниз).
const TAIL_FROM: float = -0.1
const TAIL_TO: float = 2.8


## Середина пятна края i — в долях радиуса от центра планеты.
static func land_at(i: int) -> Vector2:
	return Vector2.from_angle(FIRST_ANGLE + TAU * float(i) / float(Biomes.ORDER.size())) * RING


## Сторона точки картинки, px экрана, у планеты радиуса r.
static func dot(r: float) -> int:
	return maxi(2, int(r / DOTS))


## Картинка планеты радиуса r px (точка — dot(r) px). seen — какие края видны, open — куда можно лететь (бит —
## номер края в Biomes.ORDER), cat — видны ли ушки и хвост.
static func paint(r: float, seen: int, open: int, cat: bool) -> Image:
	var size: float = float(dot(r)) / r
	var half: int = ceili(ROOM / size)
	var img: Image = Image.create_empty(half * 2, half * 2, false, Image.FORMAT_RGBA8)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_VALUE
	noise.seed = 4242
	noise.frequency = 1.0
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	for y in range(-half, half):
		for x in range(-half, half):
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) * size
			var d: float = p.length()
			if d > 1.04:
				continue
			var a: float = p.angle()
			# Край планеты мохнатый: ворсинки то длиннее, то короче.
			var rim: float = 0.988 + 0.035 * _grain(int((a + PI) * DOTS), 3)
			if d > rim:
				continue
			img.set_pixel(x + half, y + half, _ground(p, d, a, x, y, seen, open, noise, d > rim - 0.03))
	for i in Biomes.ORDER.size():
		_stamp(img, i, half, size, (seen >> i) & 1 == 1)
	if cat:
		_draw_cat(img, half, size)
	return img


## Цвет точки поверхности: шерсть, на ней — пятно края; потом свет.
static func _ground(p: Vector2, d: float, a: float, x: int, y: int, seen: int, open: int, noise: FastNoiseLite, edge: bool) -> Color:
	var fur: float = noise.get_noise_2d(a * 7.0 + d * 9.0, d * 13.0) * 0.375 + 0.375 + 0.25 * _grain(x, y)
	var col: Color = FUR[clampi(int(fur * 4.0), 0, 3)]
	var n: int = Biomes.ORDER.size()
	var i: int = posmod(roundi((a - FIRST_ANGLE) / TAU * float(n)), n)
	var far: float = p.distance_to(land_at(i)) / LAND_R + noise.get_noise_2d(p.x * 9.0 + float(i) * 7.0, p.y * 9.0) * 0.18
	if far < 1.0:
		var speck: bool = _grain(x + i * 31, y) > 0.65
		if (seen >> i) & 1 == 0:
			col = FOG.lightened(0.1) if speck else FOG
		else:
			var own: Color = Biomes.COLORS[Biomes.ORDER[i]]
			# Земля края — его цвет вполголоса: значок на ней ярче. Белый снег так стал бы серым.
			col = own.lerp(Color("#9CB8D0"), 0.7) if Biomes.ORDER[i] == Biomes.SNOW else own.darkened(0.38).lerp(FUR[0], 0.18)
			if speck:
				col = col.lightened(0.08)
			if (open >> i) & 1 == 0:
				col = col.darkened(0.3)
		if far > 0.86:
			col = col.darkened(0.25)
	var shine: float = p.x * LIGHT.x + p.y * LIGHT.y + sqrt(maxf(0.0, 1.0 - d * d)) * LIGHT.z + 0.07 * float((x + y) & 1)
	for s in STEPS:
		if shine > float(s[0]):
			var k: float = float(s[1])
			col = Color(minf(col.r * k, 1.0), minf(col.g * k, 1.0), minf(col.b * k, 1.0))
			break
	return col.lerp(OUT, 0.45) if edge else col


## Значок края посередине пятна (Biomes.MARKS — тот же, что на доске почты); у неизвестного — «?».
static func _stamp(img: Image, i: int, half: int, size: float, known: bool) -> void:
	var b: String = Biomes.ORDER[i]
	var rows: Array = Biomes.MARKS[b] if known else UNKNOWN
	var own: Color = Biomes.COLORS[b] if known else FOG_MARK
	var at: Vector2i = Vector2i((land_at(i) / size).round()) + Vector2i(half - 3, half - 3)
	for pass_i in ([0, 1] if known else [1]):   # сперва контур, потом сам значок
		for y in rows.size():
			for x in String(rows[y]).length():
				var ink: String = String(rows[y])[x]
				if ink == ".":
					continue
				if pass_i == 0:
					img.fill_rect(Rect2i(at + Vector2i(x - 1, y - 1), Vector2i(3, 3)), OUT)
				else:
					img.set_pixelv(at + Vector2i(x, y), Color.WHITE if ink == "*" else (own.darkened(0.32) if ink == "+" else own))


## Письмо из Костяного края: Мурра — кошка. Ушки над верхним краем и хвост вдоль нижнего, с тёмным контуром.
static func _draw_cat(img: Image, half: int, size: float) -> void:
	var fresh: Dictionary = {}
	for y in range(-half, half):
		for x in range(-half, half):
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) * size
			var d: float = p.length()
			if d < 0.8:
				continue
			var col: Color = _ear(p, d, x, y)
			if col.a == 0.0:
				col = _tail(p, d, x, y)
			if col.a > 0.0:
				img.set_pixel(x + half, y + half, col)
				fresh[Vector2i(x + half, y + half)] = d > 1.0
	for c in fresh:
		for side in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next: Vector2i = c + side
			var away: float = (Vector2(next - Vector2i(half, half)) + Vector2(0.5, 0.5)).length() * size
			# Ушко растёт из головы: черты между ними нет. Хвост лежит поверх бока — у него черта есть.
			if not fresh.has(next) and (away > 0.99 or next.y > half - 6):
				img.set_pixelv(next, OUT)


static func _ear(p: Vector2, d: float, x: int, y: int) -> Color:
	if d < 0.93 or p.y > 0.0:
		return Color.TRANSPARENT
	for middle in EARS:
		var up: Vector2 = Vector2.from_angle(middle)
		var high: float = (p.dot(up) - 0.93) / (EAR_TOP - 0.93)   # 0 — у головы, 1 — кончик
		var wide: float = absf(p.dot(up.orthogonal())) / EAR_HALF
		if high < 0.0 or high + wide > 1.0:
			continue
		if high > 0.12 and high + wide * 1.7 < 0.72:
			return EAR.darkened(0.12 * _grain(x, y))
		return FUR[1 + int(_grain(x, y) * 2.99)]
	return Color.TRANSPARENT


static func _tail(p: Vector2, d: float, x: int, y: int) -> Color:
	var a: float = p.angle()
	if a < TAIL_FROM or a > TAIL_TO:
		return Color.TRANSPARENT
	var k: float = (a - TAIL_FROM) / (TAIL_TO - TAIL_FROM)   # 0 — у бока, 1 — кончик
	var line: float = lerpf(0.86, 1.03, smoothstep(0.0, 0.22, k)) - 0.03 * k
	var wide: float = (0.1 - 0.02 * k) * smoothstep(-0.02, 0.1, k)   # растёт из бока
	if k > 0.94:
		wide *= sqrt(maxf(0.0, 1.0 - pow((k - 0.94) / 0.06, 2.0)))   # кончик круглый
	if absf(d - line) > wide:
		return Color.TRANSPARENT
	if k > 0.88:
		return TIP.darkened(0.1 * _grain(x, y))
	var col: Color = STRIPE if int(k * 13.0) % 2 == 0 else FUR[1 + int(_grain(x, y) * 1.99)]
	return col.lightened(0.08) if d > line + wide * 0.2 else col


## Зерно точки, 0…1: одно и то же у одной и той же точки.
static func _grain(x: int, y: int) -> float:
	var n: int = (x * 374761393 + y * 668265263) & 0xFFFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0
