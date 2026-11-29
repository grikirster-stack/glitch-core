class_name FireworkFx
extends Node2D
## Фейерверки в мире: салют (ракета вверх и разноцветный взрыв) и след искр за героем,
## который летит на фейерверке (элитры). Только рисунок — логику ведёт Player.
##
##  * салют — launch(pos, seed): ракета с шипением уходит вверх, через ROCKET_FUSE
##    секунд хлопок и шар искр двух цветов по сиду (у всех в сети один и тот же
##    рисунок: сид едет в Fx.FIREWORK). Искры падают и гаснут, ночью — светятся;
##  * след — trail(pos, dir): искры и дымок за спиной героя в рывке. Свой герой,
##    прокси хоста и марионетки (бит PF2_BOOST) зовут его сами;
##  * пиксель-арт: искра — квадрат 1–2 px, ореол — квадрат побольше на материале
##    эмиссии (Emission.glow_material): CanvasModulate ночи салют не гасит.
## Жёсткие лимиты: MAX_SPARKS искр, MAX_ROCKETS ракет — старые вытесняются.

const MAX_SPARKS: int = 420
const MAX_ROCKETS: int = 12
## Ракета салюта: скорость вверх, px/с, и время до хлопка, с.
const ROCKET_SPEED: float = 330.0
const ROCKET_FUSE: float = 0.95
## Взрыв: искр в шаре и их скорость, px/с.
const BURST_SPARKS: int = 46
const BURST_SPEED: float = 150.0
## Искры тянет вниз (px/с²) и тормозит воздух (доля скорости в секунду).
const SPARK_GRAVITY: float = 120.0
const SPARK_DRAG: float = 1.4
## Цвета салюта: пары «основной — второй». Сид выбирает пару.
const PALETTES: Array = [
	[Color("#FF5A6E"), Color("#FFD34D")],
	[Color("#5AD8FF"), Color("#FFFFFF")],
	[Color("#B48CFF"), Color("#FF8AD8")],
	[Color("#7CFF7A"), Color("#FFE680")],
	[Color("#FFA13D"), Color("#FF5A6E")],
	[Color("#FFFFFF"), Color("#7FD4FF")],
]
const C_TRAIL: Color = Color("#FFD080")
const C_TRAIL_HOT: Color = Color("#FFFFFF")
const C_SMOKE: Color = Color(0.85, 0.82, 0.9, 0.35)

## {p, v, t, life, c, s, glow}
var sparks: Array = []
## {p, v, t, seed}
var rockets: Array = []
## Сколько салютов и хлопков было (сценарии).
var stat_launches: int = 0
var stat_bursts: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _glow_set: bool = false


func _ready() -> void:
	z_index = 25   # над WorldFX (20), под туманом войны (30)
	_rng.randomize()


## Салют из точки pos: ракета вверх, хлопок, шар искр. seed — пара цветов и узор.
func launch(pos: Vector2, seed: int) -> void:
	if rockets.size() >= MAX_ROCKETS:
		rockets.remove_at(0)
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = seed
	var drift: float = r.randf_range(-40.0, 40.0)
	rockets.append({"p": pos + Vector2(0.0, -6.0), "v": Vector2(drift, -ROCKET_SPEED),
			"t": 0.0, "seed": seed})
	stat_launches += 1
	_wake()


## Хлопок в точке: шар искр двух цветов (сид — тот же у всех в сети).
func burst(pos: Vector2, seed: int) -> void:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = seed
	var pal: Array = PALETTES[r.randi() % PALETTES.size()]
	var ring: bool = r.randf() < 0.4   # кольцо или шар
	for i in BURST_SPARKS:
		var a: float = TAU * float(i) / float(BURST_SPARKS) + r.randf_range(-0.08, 0.08)
		var sp: float = BURST_SPEED * (1.0 if ring else r.randf_range(0.35, 1.0))
		var c: Color = pal[0] if i % 3 != 0 else pal[1]
		_add_spark(pos, Vector2(cos(a), sin(a)) * sp, r.randf_range(0.9, 1.5), c,
				2.0 if i % 4 == 0 else 1.0, true)
	# Вспышка в центре: один большой яркий ореол на миг.
	_add_spark(pos, Vector2.ZERO, 0.18, Color(1.0, 1.0, 0.9), 6.0, true)
	stat_bursts += 1
	_wake()


## След искр героя в рывке: pos — откуда сыплются (за спиной), dir — куда летит герой.
func trail(pos: Vector2, dir: Vector2) -> void:
	var back: Vector2 = -dir.normalized() if dir.length() > 1.0 else Vector2.DOWN
	for i in 2:
		var side: Vector2 = Vector2(-back.y, back.x) * _rng.randf_range(-30.0, 30.0)
		var c: Color = C_TRAIL_HOT if _rng.randf() < 0.3 else C_TRAIL
		_add_spark(pos, back * _rng.randf_range(60.0, 140.0) + side, _rng.randf_range(0.25, 0.5),
				c, 1.0, true)
	if _rng.randf() < 0.5:
		_add_spark(pos, back * 20.0 + Vector2(0.0, -10.0), _rng.randf_range(0.5, 0.8), C_SMOKE, 2.0, false)
	_wake()


## Искры рывка разом (старт ракеты на спине): пучок назад и вниз.
func puff(pos: Vector2, dir: Vector2) -> void:
	for i in 10:
		trail(pos, dir)


func _add_spark(p: Vector2, v: Vector2, life: float, c: Color, s: float, glow: bool) -> void:
	if sparks.size() >= MAX_SPARKS:
		sparks.remove_at(0)
	sparks.append({"p": p, "v": v, "t": 0.0, "life": life, "c": c, "s": s, "glow": glow})


func _wake() -> void:
	set_process(true)
	if not _glow_set:
		var em: Node = get_tree().get_first_node_in_group("emission") if is_inside_tree() else null
		if em != null and em.get("glow_material") != null:
			material = em.get("glow_material")
			_glow_set = true


func _process(delta: float) -> void:
	if sparks.is_empty() and rockets.is_empty():
		set_process(false)
		queue_redraw()
		return
	var i: int = rockets.size() - 1
	while i >= 0:
		var r: Dictionary = rockets[i]
		r["t"] = float(r["t"]) + delta
		r["v"] = Vector2(r["v"]) * (1.0 - 0.6 * delta)
		r["p"] = Vector2(r["p"]) + Vector2(r["v"]) * delta
		# Хвост ракеты — те же искры, что у героя.
		if _rng.randf() < 0.8:
			_add_spark(r["p"], Vector2(_rng.randf_range(-20.0, 20.0), 50.0), 0.3, C_TRAIL, 1.0, true)
		if float(r["t"]) >= ROCKET_FUSE:
			burst(r["p"], int(r["seed"]))
			Sfx.play_at("firework_pop", r["p"], -4.0, 0.9 + 0.2 * float(int(r["seed"]) % 5) / 4.0)
			rockets.remove_at(i)
		i -= 1
	var k: float = maxf(0.0, 1.0 - SPARK_DRAG * delta)
	i = sparks.size() - 1
	while i >= 0:
		var s: Dictionary = sparks[i]
		s["t"] = float(s["t"]) + delta
		if float(s["t"]) >= float(s["life"]):
			sparks.remove_at(i)
		else:
			var v: Vector2 = Vector2(s["v"]) * k + Vector2(0.0, SPARK_GRAVITY * delta)
			s["v"] = v
			s["p"] = Vector2(s["p"]) + v * delta
		i -= 1
	queue_redraw()


func _draw() -> void:
	for r in rockets:
		var p: Vector2 = Vector2(r["p"]).round()
		draw_rect(Rect2(p + Vector2(-1.0, -3.0), Vector2(2.0, 5.0)), Color("#E8503A"))
		draw_rect(Rect2(p + Vector2(-1.0, -4.0), Vector2(2.0, 1.0)), Color("#FFE680"))
	for s in sparks:
		var f: float = 1.0 - float(s["t"]) / float(s["life"])
		var c: Color = s["c"]
		var sz: float = float(s["s"])
		var p2: Vector2 = Vector2(s["p"]).round()
		if bool(s["glow"]):
			# Мерцание в конце жизни: пиксель-искра то гаснет, то вспыхивает.
			if f < 0.35 and (int(float(s["t"]) * 30.0) % 2) == 0:
				continue
			var halo: Color = c
			halo.a = 0.22 * f
			var hs: float = sz + 2.0
			draw_rect(Rect2(p2 - Vector2(hs, hs) * 0.5, Vector2(hs, hs)), halo)
			c.a = minf(1.0, 0.4 + f)
		else:
			c.a *= f
			sz = sz + (1.0 - f) * 2.0
		draw_rect(Rect2(p2 - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), c)
