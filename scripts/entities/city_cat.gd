class_name CityCat
extends Node2D
## Горожанин Города котиков (docs/city.md): гуляет вдоль своего квартала, стоит у витрин,
## оборачивается к герою и здоровается облачком. Днём он на улице, ночью — дома (в окнах
## свет). Рисуется тем же Avatar, что герой и жители Мурграда, в кепке края (BiomeStyle).
##
## Только картинка: заданий не даёт, в сохранение и в сеть не идёт — у каждого игрока свои
## прохожие, расставленные по сиду мира одинаково.
##
## Мячик на его улице (ADR-022, § 9) — горожанин подбегает и пинает его к герою: BallChaser.

const WALK_SPEED: float = 22.0
## Ближе — горожанин смотрит на героя; ещё ближе — здоровается.
const NOTICE: float = 96.0
const HELLO_DIST: float = 44.0
## Не чаще, чем раз в столько секунд, один горожанин здоровается снова.
const HELLO_REST: float = 45.0
const SAY_TIME: float = 5.0
const SAY_COLS: int = 22
## Дальше от героя горожанин не шевелится и не перерисовывается: он за кадром.
const SLEEP_DIST: float = 1100.0
## Что говорит прохожий, когда герой подошёл (переводит Tr.s в _process).
# i18n: таблица
const HELLOS: Array = [
	"Мяу! Ты с котолёта?",
	"Добрый день! В пекарне пахнет пирогом.",
	"Видел часы на ратуше? Идут как надо!",
	"Мур-р, гость! У нас тут улицы, не луга.",
	"Осторожно на мостовой — скользко после дождя.",
	"За городом растут колоски — на муку.",
	"Привет! Загляни в Мурград, это старый город.",
	"Мяу-мяу! Хорошего дня!",
]

var look: int = 0
var facing: int = 1
var walk_anim: float = 0.0
var breath: float = 0.0
var say_t: float = 0.0
## Где гуляет: от и до, px мира (ровная улица одного квартала).
var walk_from: float = 0.0
var walk_to: float = 0.0

## Игра с мячиком (ADR-022, § 9): подбежать к мячику на своей улице и отдать пас герою.
var chaser: BallChaser = BallChaser.new()

var _target_x: float = 0.0
var _idle_t: float = 0.0
var _hello_rest: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _say_lines: PackedStringArray = PackedStringArray()


## Горожанин номер i на улице от from до to (px), ступни — на y пола feet.
static func create(i: int, seed: int, from: float, to: float, feet: float) -> CityCat:
	var c: CityCat = CityCat.new()
	c._rng.seed = seed ^ (0x43415453 + i * 7919)   # «CATS»
	c.look = Avatar.random_cat_look(c._rng)
	c.walk_from = minf(from, to)
	c.walk_to = maxf(from, to)
	c.position = Vector2(roundf(c._rng.randf_range(c.walk_from, c.walk_to)), feet)
	c._target_x = c.position.x
	c.facing = 1 if c._rng.randf() < 0.5 else -1
	c.breath = float(i) * 1.3
	c._idle_t = c._rng.randf_range(0.0, 3.0)
	# Его место — середина улицы; мячик — его дело на всей улице. feet — середина тела, ступни
	# на 11 px ниже.
	c.chaser.setup((c.walk_from + c.walk_to) * 0.5, c.walk_from, c.walk_to, c.walk_from, c.walk_to,
			feet + 11.0, &"city_cat")
	return c


func _ready() -> void:
	add_to_group("city_cat")
	z_index = 4


func _process(delta: float) -> void:
	# Ночью горожане дома: на улице пусто, в окнах свет.
	var out: bool = not Game.is_night()
	if visible != out:
		visible = out
	if not out:
		chaser.drop()
		return
	# Мячик на его улице — бежит к нему, даже когда свой герой далеко: пинок считает хост, а у
	# мячика может стоять герой клиента.
	if chaser.tick(self, delta):
		breath += delta
		say_t = maxf(0.0, say_t - delta)
		queue_redraw()
		return
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	if not hp.is_finite() or absf(hp.x - global_position.x) > SLEEP_DIST:
		return
	breath += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	_hello_rest = maxf(0.0, _hello_rest - delta)
	var d: float = hp.distance_to(global_position)
	if d < NOTICE:
		# Герой рядом — стоим и смотрим на него; подошёл вплотную — здороваемся.
		facing = 1 if hp.x >= global_position.x else -1
		walk_anim = 0.0
		if d < HELLO_DIST and _hello_rest <= 0.0:
			say(Tr.s(String(HELLOS[_rng.randi_range(0, HELLOS.size() - 1)])))
			_hello_rest = HELLO_REST
	else:
		_stroll(delta)
	queue_redraw()


## Прогулка по кварталу: дойти до места, постоять у витрины, пойти дальше.
func _stroll(delta: float) -> void:
	if _idle_t > 0.0:
		_idle_t -= delta
		walk_anim = 0.0
		return
	var dx: float = _target_x - position.x
	if absf(dx) < 1.0:
		_idle_t = _rng.randf_range(1.5, 5.0)
		_target_x = roundf(_rng.randf_range(walk_from, walk_to))
		return
	facing = 1 if dx > 0.0 else -1
	var step: float = signf(dx) * minf(absf(dx), WALK_SPEED * delta)
	position.x += step
	walk_anim += absf(step) * 0.08


## Реплика облачком над головой.
func say(text: String) -> void:
	say_t = SAY_TIME
	_say_lines = SpeechBubble.wrap(text, SAY_COLS)


func _draw() -> void:
	# Взмах по мячику: лапа вперёд и подскок на два пикселя.
	var swing: bool = chaser.swinging()
	var lay: Dictionary = Avatar.layout(look, facing, walk_anim, breath, 1.0 if walk_anim > 0.0 else 0.0,
			false, swing)
	if swing:
		draw_set_transform(Vector2(0.0, -2.0))
	Avatar.draw(self, lay, look, {"breath": breath, "outfit": BiomeStyle.outfit(World.biome)})
	if swing:
		draw_set_transform(Vector2.ZERO)
	if say_t > 0.0:
		SpeechBubble.draw(self, _say_lines, -28.0, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
