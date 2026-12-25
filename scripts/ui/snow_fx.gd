class_name SnowFx
extends Control
## Погода биома поверх мира и под HUD (docs/rocket.md): в «Снеге» — снегопад (крупные
## пиксельные снежинки летят наискосок), в «Грибном лесу» — споры медленно плывут вверх,
## а в сумерках и ночью загораются светлячки (мигают и кружат); в «Ёлочном лесу» с елей
## медленно падает хвоя, а в солнечных лучах плавают пылинки. Видно, пока герой у
## поверхности (под землёй погоды нет) и не в гостях. Ввод не забирает, мир не трогает.

const FLAKES: int = 120
const SPORES: int = 70
const FIREFLIES: int = 26

var _flakes: Array = []
var _spores: Array = []
var _flies: Array = []
var _t: float = 0.0
var _fade: float = 0.0
## Погода сейчас: "snow", "flurry" (редкий снежок), "spores", "embers", "needles", "dust" или ""
## (по биому мира).
var mode: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = 4242
	for i in FLAKES:
		# x, y (доли экрана), скорость, размер, фаза покачивания
		_flakes.append([r.randf(), r.randf(), r.randf_range(0.05, 0.16), 1 + int(r.randf() * 2.4), r.randf() * TAU])
	for i in SPORES:
		_spores.append([r.randf(), r.randf(), r.randf_range(0.01, 0.035), 1 + int(r.randf() * 1.6), r.randf() * TAU])
	for i in FIREFLIES:
		# центр кружения x, y, радиус, скорость, фаза, период мигания
		_flies.append([r.randf(), r.randf_range(0.25, 0.95), r.randf_range(0.01, 0.04), r.randf_range(0.6, 1.4),
				r.randf() * TAU, r.randf_range(1.2, 2.6)])


static func mode_of(b: String) -> String:
	match b:
		Biomes.SNOW:
			return "snow"
		Biomes.MUSHROOM:
			return "spores"
		Biomes.HELL:
			return "embers"   # Адский край: искры и пепел поднимаются от лавы
		Biomes.MOUNTAINS:
			return "flurry"   # Горы: редкий снежок с вершин, втрое реже снегопада
		Biomes.FOREST:
			return "needles"   # Ёлочный лес: хвоя падает, пылинки в лучах
		Biomes.BONES:
			return "dust"   # Костяной край: ветер несёт песок с уступов
	return ""


func _wanted() -> bool:
	if mode == "":
		return false
	var p = UI.player
	if p == null or not is_instance_valid(p) or p.get("house") != null:
		return false
	var c: Vector2i = World.world_to_cell(UI.eye())   # герой, а в редакторе карты — середина экрана
	if c.x < 0 or c.x >= World.surface.size():
		return false
	return c.y < World.surface[c.x] + 8


func _process(delta: float) -> void:
	_t += delta
	var m: String = mode_of(World.biome)
	match WorldPack.weather():   # свой мир сервера: погода из файла
		"snow":
			m = "snow"
		"spores":
			m = "spores"
		"none":
			m = ""
	if m != mode:
		mode = m
		_fade = 0.0
	_fade = move_toward(_fade, 1.0 if _wanted() else 0.0, delta * 1.5)
	visible = _fade > 0.0
	if not visible:
		return
	if mode == "dust":
		# Песок летит вбок с ветром, чуть оседая; порывы — то сильнее, то тише.
		var gust: float = 0.6 + 0.4 * sin(_t * 0.7)
		for f in _flakes:
			f[0] = fposmod(float(f[0]) + float(f[2]) * 2.2 * gust * delta, 1.0)
			f[1] = fposmod(float(f[1]) + (0.01 + sin(_t * 1.1 + float(f[4])) * 0.01) * delta, 1.0)
	elif mode == "needles":
		# Хвоя падает вчетверо медленнее снега и кружится; пылинки плывут вверх, как споры.
		for f in _flakes:
			f[1] = fmod(float(f[1]) + float(f[2]) * 0.25 * delta, 1.0)
			f[0] = fposmod(float(f[0]) + sin(_t * 0.9 + float(f[4])) * 0.015 * delta, 1.0)
		for s in _spores:
			s[1] = fposmod(float(s[1]) - float(s[2]) * 0.5 * delta, 1.0)
			s[0] = fposmod(float(s[0]) + sin(_t * 0.5 + float(s[4])) * 0.004 * delta, 1.0)
	elif mode == "snow" or mode == "flurry":
		for f in _flakes:
			f[1] = fmod(float(f[1]) + float(f[2]) * delta, 1.0)
			f[0] = fposmod(float(f[0]) - 0.02 * delta + sin(_t * 1.3 + float(f[4])) * 0.01 * delta, 1.0)
	else:
		# Адский край: пока вулкан извергается, искры летят втрое быстрее.
		var rush: float = 1.0 + 2.0 * Volcano.heat() if mode == "embers" else 1.0
		for s in _spores:
			s[1] = fposmod(float(s[1]) - float(s[2]) * rush * delta, 1.0)
			s[0] = fposmod(float(s[0]) + sin(_t * 0.7 + float(s[4])) * 0.006 * delta, 1.0)
	queue_redraw()


## Ёлочный лес (#1245): каждая четвёртая «снежинка» — хвоинка (рыжая или зелёная чёрточка
## 3×1, клонится то так, то эдак); днём в лучах плавают светлые пылинки, ночью их не видно.
func _draw_needles(sz: Vector2) -> void:
	for i in range(0, _flakes.size(), 4):
		var f: Array = _flakes[i]
		var c: Color = Color("#C08A4A") if i % 8 == 0 else Color("#5E9A5E")
		c.a = 0.75 * _fade
		var p: Vector2 = Vector2(float(f[0]) * sz.x, float(f[1]) * sz.y).round()
		var tilt: bool = sin(_t * 1.7 + float(f[4])) > 0.0
		draw_rect(Rect2(p, Vector2(3.0, 1.0) if tilt else Vector2(1.0, 3.0)), c)
	var day: float = 1.0 - _night()
	if day <= 0.0:
		return
	for s in _spores:
		var sc: Color = Color(1.0, 0.97, 0.8, (0.18 + 0.2 * day) * _fade)
		draw_rect(Rect2(Vector2(float(s[0]) * sz.x, float(s[1]) * sz.y).round(), Vector2(2.0, 2.0)), sc)


## Ночь для светлячков: 0 днём, 1 глубокой ночью (по свету суток).
func _night() -> float:
	return clampf((0.6 - Game.daylight()) / 0.4, 0.0, 1.0)


func _draw() -> void:
	var sz: Vector2 = size
	if mode == "needles":
		_draw_needles(sz)
		return
	if mode == "dust":
		# Костяной край (#1263): песчинки — короткие охристые чёрточки по ветру, через одну бледнее.
		for i in range(0, _flakes.size(), 2):
			var f: Array = _flakes[i]
			var c: Color = Color("#E8C890") if i % 4 == 0 else Color("#C8A070")
			c.a = (0.35 + 0.15 * float(f[3])) * _fade
			draw_rect(Rect2(Vector2(float(f[0]) * sz.x, float(f[1]) * sz.y).round(), Vector2(2.0 + float(f[3]), 1.0)), c)
		return
	if mode == "snow" or mode == "flurry":
		for i in range(0, _flakes.size(), 3 if mode == "flurry" else 1):
			var f: Array = _flakes[i]
			var s: float = float(f[3]) * 2.0
			var c: Color = Color(1.0, 1.0, 1.0, (0.55 + 0.15 * float(f[3])) * _fade)
			var p: Vector2 = Vector2(float(f[0]) * sz.x, float(f[1]) * sz.y).round()
			draw_rect(Rect2(p, Vector2(s, s)), c)
			if f[3] >= 3:
				draw_rect(Rect2(p + Vector2(-2.0, s * 0.5 - 1.0), Vector2(s + 4.0, 2.0)), Color(c, c.a * 0.5))
		return
	var night: float = _night()
	if mode == "embers":
		var heat: float = Volcano.heat()
		for e in _spores:
			var es: float = float(e[3]) * 2.0 + (2.0 if heat > float(e[4]) / TAU else 0.0)
			var flick: float = 0.55 + 0.45 * sin(_t * 7.0 + float(e[4]) * 5.0)
			var ec: Color = Color("#FFB040") if int(float(e[4]) * 3.0) % 3 != 0 else Color("#FF6A2A")
			if int(float(e[4]) * 7.0) % 5 == 0:
				ec = Color("#8A7E7A")   # пепел
			ec.a = (0.45 + 0.4 * flick) * _fade
			draw_rect(Rect2(Vector2(float(e[0]) * sz.x, float(e[1]) * sz.y).round(), Vector2(es, es)), ec)
		return
	for s2 in _spores:
		var ss: float = float(s2[3]) * 2.0
		var sc: Color = Color("#E6D6FF") if int(float(s2[4]) * 3.0) % 3 != 0 else Color("#7FE6D2")
		sc.a = (0.35 + 0.35 * night) * _fade
		draw_rect(Rect2(Vector2(float(s2[0]) * sz.x, float(s2[1]) * sz.y).round(), Vector2(ss, ss)), sc)
	if night <= 0.0:
		return
	for f2 in _flies:
		var ph: float = _t * float(f2[3]) + float(f2[4])
		var p2: Vector2 = Vector2(float(f2[0]) + cos(ph) * float(f2[2]) * 1.6, float(f2[1]) + sin(ph * 1.3) * float(f2[2]))
		var blink: float = clampf(sin(_t * TAU / float(f2[5]) + float(f2[4])) * 1.5 + 0.5, 0.0, 1.0)
		var a: float = blink * night * _fade
		if a <= 0.02:
			continue
		var at: Vector2 = (p2 * sz).round()
		draw_rect(Rect2(at - Vector2(3.0, 3.0), Vector2(8.0, 8.0)), Color(0.85, 1.0, 0.45, 0.18 * a))
		draw_rect(Rect2(at, Vector2(2.0, 2.0)), Color(0.95, 1.0, 0.6, a))
