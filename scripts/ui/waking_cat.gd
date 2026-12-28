class_name WakingCat
extends Node2D
## Котик просыпается, пока игра собирается (docs/adr/0040-light-start.md, § 9): спит клубком — приоткрыл
## глаз на огонёк — потянулся и зевнул — прыгает за огоньком. Просьба владельца: вместо стоящей картинки —
## забавный кошачий экран загрузки, на котором видно движение.
##
## Котик тот самый, которого выбрали в меню: вид, рисунок на грудке и шапка из ателье. Сколько он уже
## проснулся, решает aim — доля настоящей работы (Late.done, часть пришедшего мира); wake его догоняет,
## поэтому котик просыпается по порядку, даже если к началу почти всё готово.
##
## Начало координат — земля под лапами, единица — «пиксель» рисунка (крупнее его делает scale).
## Игры здесь упоминать нельзя: экран живёт раньше неё (Late, tools/boot_weight.py).

const Mood = preload("res://scripts/core/cat_mood.gd")

## До какой доли котик спит, приглядывается и потягивается; дальше — играет.
const SLEEP_TILL: float = 0.35
const PEEK_TILL: float = 0.6
const STRETCH_TILL: float = 0.85
## Какую долю пути он просыпается за секунду, не быстрее: короткое ожидание — тоже сценка, а не рывок.
const CATCH_UP: float = 0.55
const GLOW: Color = Color(1.0, 0.86, 0.42)
const Z_COLOR: Color = Color(0.72, 0.78, 0.95)
## Огонёк спит над котиком: сколько от земли, пикселей рисунка.
const HOVER: float = 30.0
## Высота прыжка за огоньком и сколько прыжков в секунду.
const HOP: float = 5.0
const HOPS: float = 1.1

var look: int = Profile.DEFAULT_LOOK
## Рисунок на грудке и шапка из ателье: полоски Atelier.runs и Atelier.hat_runs.
var chest: Array = []
var hat: Array = []
## Сколько сделано на самом деле, 0…1, и сколько котик уже проснулся.
var aim: float = 0.0
var wake: float = 0.0
var t: float = 0.0
## Где огонёк, от земли под котиком.
var spark: Vector2 = Vector2(-20.0, -HOVER)
var _facing: int = 1


## Одеть котика, как игрока: profile — то, что уходит в приветствии (Net.local_profile).
func dress(profile: Dictionary) -> void:
	look = int(profile.get("look", Profile.DEFAULT_LOOK)) & 0xFFFF
	var light: int = Atelier.light_clean(int(profile.get("light", 0)))
	var shine: int = Atelier.shine_clean(int(profile.get("shine", 0)))
	chest = Atelier.runs(Atelier.decode(String(profile.get("chest", ""))), light, shine)
	hat = Atelier.hat_runs(Atelier.decode_hat(String(profile.get("hat", ""))), light, shine)


func _process(delta: float) -> void:
	t += delta
	wake = move_toward(wake, clampf(aim, 0.0, 1.0), CATCH_UP * delta)
	spark = spark.lerp(_spark_goal(), 1.0 - exp(-4.0 * delta))
	# Спит — носом туда же; проснулся — поворачивается за огоньком, но не дёргается, когда тот над головой.
	if wake >= PEEK_TILL and absf(spark.x) > 4.0:
		_facing = 1 if spark.x > 0.0 else -1
	queue_redraw()


## Куда летит огонёк: кружит над спящим, садится к носу, взлетает — и дразнит.
func _spark_goal() -> Vector2:
	var pace: float = 0.5 if GlitchCalm.calm else 1.0
	var s: float = t * pace
	if wake < SLEEP_TILL:
		return Vector2(sin(s * 1.3) * 20.0, -HOVER + sin(s * 2.9) * 4.0)
	if wake < PEEK_TILL:
		return Vector2(16.0 + sin(s * 2.1) * 3.0, -9.0 + sin(s * 3.4) * 3.0)
	if wake < STRETCH_TILL:
		return Vector2(sin(s * 1.7) * 16.0, -HOVER - 4.0)
	return Vector2(sin(s * 1.9) * 15.0, -HOVER - 4.0 + sin(s * 4.3) * 3.0)


func _draw() -> void:
	var lay: Dictionary = pose()
	# Тень лежит на земле и под спящим, и под прыгающим.
	var state: Dictionary = {"breath": t, "hat_stitch": hat, "shadow": false}
	var shade: Rect2 = Rect2(-19.0, 0.0, 27.0, 1.0) if lying() else Rect2(-7.0, 0.0, 14.0, 1.0)
	draw_rect(Avatar.mirror(shade, _facing), Avatar.SHADOW)
	draw_rect(Avatar.mirror(Rect2(shade.position + Vector2(2.0, 1.0), shade.size - Vector2(4.0, 0.0)), _facing), Avatar.SHADOW)
	if not lying():
		state["stitch"] = chest
	draw_set_transform(Vector2(0.0, -Avatar.SIZE.y * 0.5 - roundf(hop())))
	Avatar.draw(self, lay, _dressed(), state)
	if lying():
		_flank(lay)
	Mood.draw(self, lay, Avatar.cat_coat(look)["base"], _facing, _mood())
	draw_set_transform(Vector2.ZERO)
	if wake < SLEEP_TILL:
		_snore()
	_draw_spark()


## Ещё не встал: спит или только приглядывается.
func lying() -> bool:
	return wake < PEEK_TILL


## Раскладка котика сейчас (Avatar.layout).
func pose() -> Dictionary:
	if lying():
		return _lying(_dressed())
	return _reaching(hop() > 0.5) if wake >= STRETCH_TILL else _stretching()


## На сколько пикселей котик сейчас над землёй: прыгает за огоньком. «Меньше глитча» — не скачет.
func hop() -> float:
	return 0.0 if wake < STRETCH_TILL or GlitchCalm.calm else maxf(0.0, sin(t * TAU * HOPS)) * HOP


## Спят без шарфика и рюкзачка: их надевают, когда встали.
func _dressed() -> int:
	if not lying():
		return look
	var body: int = Profile.Look.with_part(look, Profile.Look.PACK, 3)
	return Profile.Look.with_part(body, Profile.Look.ACCESSORY, 2) \
			if Avatar.resolve(look, Profile.Look.ACCESSORY) == 0 else body


## Мордочка: спит — щёлочкой глянул на огонёк — во все глаза, моргая, — зевает — рад.
func _mood() -> int:
	if wake < SLEEP_TILL:
		return Mood.BLINK
	if lying():
		if fmod(t, 1.7) < 0.14:
			return Mood.BLINK
		return Mood.SQUINT if wake < lerpf(SLEEP_TILL, PEEK_TILL, 0.45) else Mood.NONE
	if wake < STRETCH_TILL:
		return Mood.SING if fmod(t, 1.4) < 0.9 else Mood.BLINK
	return Mood.HAPPY if fmod(t, 2.2) < 1.4 else Mood.NONE


# ------------------------------------------------------------------ ПОЗЫ

## Спит калачиком: голова на лапках, спина позади дышит, кончик хвоста вздрагивает. Голова — на своём
## обычном месте по x: узор мордочки Avatar кладёт от середины котика.
func _lying(body: int) -> Dictionary:
	var f: int = _facing
	var ground: float = Avatar.SIZE.y * 0.5
	var drop: float = 14.0
	var lay: Dictionary = Avatar.layout(body, f, 0.0, 0.0, 0.0, false, false).duplicate(true)
	for part in ["body", "helmet", "head_v", "head_h", "snout", "eye_b", "eye_f", "visor", "visor_top",
			"visor_glint", "nose", "mouth", "antenna_tip", "antenna_tip2"]:
		if lay.has(part):
			lay[part] = _moved(lay[part], drop)
	for part in ["ear_back", "ear_front", "antenna"]:
		if lay.has(part):
			lay[part] = (lay[part] as Array).map(_moved.bind(drop))
	# Ушко дёрнулось: огонёк пролетел рядом.
	if fmod(t, 2.7) < 0.16:
		lay["ear_front"] = (lay["ear_front"] as Array).map(_moved.bind(1.0))
	var breath: float = 1.0 if sin(t * 2.2) > 0.0 else 0.0
	lay["torso"] = Avatar.mirror(Rect2(-18.0, ground - 9.0 - breath, 14.0, 9.0 + breath), f)
	lay["chest"] = Rect2()
	lay["chest_led"] = Rect2()
	lay["backpack"] = Rect2()
	lay["tank"] = Rect2()
	lay["arm_back"] = Avatar.mirror(Rect2(-6.0, ground - 3.0, 3.0, 3.0), f)
	lay["leg_back"] = Avatar.mirror(Rect2(-15.0, ground - 2.0, 6.0, 2.0), f)
	lay["boot_back"] = Avatar.mirror(Rect2(-11.0, ground - 2.0, 4.0, 2.0), f)
	lay["leg_front"] = Avatar.mirror(Rect2(-1.0, ground - 2.0, 6.0, 2.0), f)
	lay["boot_front"] = Avatar.mirror(Rect2(5.0, ground - 2.0, 4.0, 2.0), f)
	lay["arm"] = Avatar.mirror(Rect2(-5.0, ground - 2.0, 3.0, 2.0), f)
	lay["glove"] = Avatar.mirror(Rect2(-2.0, ground - 2.0, 3.0, 2.0), f)
	var flick: float = 1.0 if fmod(t, 1.9) < 0.25 or wake >= SLEEP_TILL and sin(t * 7.0) > 0.0 else 0.0
	lay["tail"] = [Avatar.mirror(Rect2(-21.0, ground - 3.0, 4.0, 3.0), f),
			Avatar.mirror(Rect2(-23.0, ground - 6.0, 3.0, 4.0), f),
			Avatar.mirror(Rect2(-23.0, ground - 9.0, 2.0, 3.0), f),
			Avatar.mirror(Rect2(-22.0 - flick, ground - 10.0, 2.0, 1.0), f)]
	return lay


## Узор окраса на спине лежащего котика: Avatar кладёт его на грудку, а она под головой.
func _flank(lay: Dictionary) -> void:
	var coat: Dictionary = Avatar.cat_coat(look)
	var back: Rect2 = Avatar.mirror(lay["torso"], _facing)
	var spots: Array[Rect2] = []
	var tint: Color = coat["p1"]
	match String(coat["pat"]):
		"spots":
			spots = [Rect2(3.0, 0.0, 6.0, 3.0), Rect2(5.0, 3.0, 3.0, 1.0)]
		"stripes":
			spots = [Rect2(2.0, 0.0, 1.0, 5.0), Rect2(5.0, 0.0, 1.0, 6.0), Rect2(8.0, 0.0, 1.0, 5.0)]
		"tuxedo":
			tint = coat["p2"]
			spots = [Rect2(4.0, 6.0, 8.0, 3.0)]
		"stars":
			tint = coat["p2"]
			spots = [Rect2(3.0, 2.0, 1.0, 1.0), Rect2(7.0, 4.0, 1.0, 1.0), Rect2(10.0, 1.0, 1.0, 1.0)]
	for spot in spots:
		spot.position += back.position
		draw_rect(Avatar.mirror(spot, _facing), tint)


## Потягивается: лапки над головой, на вдохе — на носочки.
func _stretching() -> Dictionary:
	var lay: Dictionary = Avatar.layout(look, _facing, 0.0, 0.0, 0.0, false, false).duplicate(true)
	_raise_arms(lay, 1.0 if fmod(t, 1.4) < 0.9 else 0.0)
	return lay


## Ловит огонёк: лапки к нему, в прыжке — поза прыжка.
func _reaching(air: bool) -> Dictionary:
	var lay: Dictionary = Avatar.layout(look, _facing, 0.0, 0.0, 0.0, air, false).duplicate(true)
	_raise_arms(lay, 1.0 if air else 0.0)
	return lay


func _raise_arms(lay: Dictionary, reach: float) -> void:
	var top: float = (lay["torso"] as Rect2).position.y
	lay["arm"] = Avatar.mirror(Rect2(9.0, top - 6.0 - reach, 3.0, 8.0 + reach), _facing)
	lay["glove"] = Avatar.mirror(Rect2(9.0, top - 8.0 - reach, 3.0, 2.0), _facing)
	lay["arm_over"] = true
	lay["arm_back"] = Avatar.mirror(Rect2(-11.0, top - 7.0 - reach, 3.0, 9.0 + reach), _facing)


static func _moved(r: Rect2, down: float) -> Rect2:
	return Rect2(r.position + Vector2(0.0, down), r.size)


# ------------------------------------------------------------------ СОН И ОГОНЁК

## «Z» над спящим: буквы одна за другой всплывают, растут и тают.
func _snore() -> void:
	for i in 2:
		var k: float = fposmod(t * 0.4 + float(i) * 0.5, 1.0)
		var side: int = 4 if k < 0.45 else 5
		var at: Vector2 = Vector2((8.0 + k * 10.0) * float(_facing), -17.0 - k * 17.0).round()
		var tint: Color = Color(Z_COLOR, minf(1.0, (1.0 - k) * 2.5) * minf(1.0, k * 6.0))
		draw_rect(Rect2(at, Vector2(side, 1.0)), tint)
		for step in range(1, side - 1):
			draw_rect(Rect2(at + Vector2(side - 1 - step, step), Vector2.ONE), tint)
		draw_rect(Rect2(at + Vector2(0.0, side - 1), Vector2(side, 1.0)), tint)


func _draw_spark() -> void:
	var at: Vector2 = spark.round()
	var beat: float = 0.75 if GlitchCalm.calm else 0.7 + 0.3 * sin(t * 5.0)
	draw_rect(Rect2(at - Vector2(4.0, 2.0), Vector2(8.0, 4.0)), Color(GLOW, 0.16 * beat))
	draw_rect(Rect2(at - Vector2(2.0, 4.0), Vector2(4.0, 8.0)), Color(GLOW, 0.16 * beat))
	draw_rect(Rect2(at - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(GLOW, 0.6))
	draw_rect(Rect2(at - Vector2.ONE, Vector2(2.0, 2.0)), Color(1.0, 0.98, 0.85))
