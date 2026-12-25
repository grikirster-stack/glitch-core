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
##
## Горожанин на балкончике (#1010, on_balcony): стоит на плите своего дома, ходит от перил до
## перил, смотрит на героя; здоровается, только когда тот залез к нему наверх. Перила — перед ним:
## их прутья он рисует поверх себя. За мячиком с балкона не прыгает.

## Габарит рисунка от лап: имя, метка и реплика над головой (OnScreen).
const REACH: Rect2 = Rect2(-150.0, -130.0, 300.0, 150.0)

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
	"А часы на ратуше? Идут как надо!",
	"Мур-р, гость! У нас тут улицы, не луга.",
	"Осторожно на мостовой — скользко после дождя.",
	"За городом растут колоски — на муку.",
	"Привет! Загляни в Мурград, это старый город.",
	"Мяу-мяу! Хорошего дня!",
]
## Что говорит горожанин на балкончике тому, кто залез к нему наверх.
# i18n: таблица
const BALCONY_HELLOS: Array = [
	"Мур! С балкона весь город видно.",
	"Ого, по карнизам — и на балкон? Ловко!",
	"Тс-с, у меня тут цветы. Не урони горшок!",
	"Мяу! Смотри, канатка едет над крышами.",
]
## Сколько px от перил до середины горожанина на балкончике: тело — 12 px, и ещё пиксель.
const BALCONY_MARGIN: float = 7.0
## Полтела горожанина на улице, px: столько от середины до носа и до хвоста.
const HALF_BODY: float = 6.0
## Целого места на улице нет — горожанин дома и заглядывает на улицу раз в столько секунд.
const FOOTING_RETRY: float = 1.0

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
## Чары склянки зелья (ADR-029, § 25; null — он котик).
var spell: NpcSpell = null
## Балкончик, на котором он стоит (мировые px: перила сверху, плита снизу); пусто — на улице.
var balcony: Rect2 = Rect2()
var rail_color: Color = Color.BLACK

var _target_x: float = 0.0
var _idle_t: float = 0.0
var _hello_rest: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _say_lines: PackedStringArray = PackedStringArray()
## Улицу перекопали или застроили так, что встать негде: горожанин дома (_keep_footing).
var away_from_street: bool = false
var _footing_t: float = 0.0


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


## Горожанин номер i на балкончике br дома house (br — как в VillageHouse.deco "balconies": у
## дома, плита — нижние 3 px): ступни на плите, гуляет от перил до перил.
static func on_balcony(i: int, seed: int, house: VillageHouse, br: Rect2) -> CityCat:
	var at: Vector2 = house.floor_left + br.position
	var feet: float = at.y + br.size.y - 3.0
	var c: CityCat = create(i, seed, at.x + BALCONY_MARGIN, at.x + br.size.x - BALCONY_MARGIN, feet - 11.0)
	c.balcony = Rect2(at, br.size)
	c.rail_color = house.balcony_iron()
	return c


## Стоит на балкончике, а не на улице.
func on_balcony_now() -> bool:
	return balcony.has_area()


func _ready() -> void:
	add_to_group("city_cat")
	z_index = 4


func _process(delta: float) -> void:
	# Ночью горожане дома: на улице пусто, в окнах свет. Днём дома и тот, кому на улице
	# негде встать: её перекопали или застроили (_keep_footing).
	var day: bool = not Game.is_night()
	if day and away_from_street:
		_retry_footing(delta)
	elif day and not on_balcony_now():
		_keep_footing()
	var out: bool = day and not away_from_street
	if visible != out:
		visible = out
	if not out:
		chaser.drop()
		return
	# Мячик на его улице — бежит к нему, даже когда свой герой далеко: пинок считает хост, а у
	# мячика может стоять герой клиента. С балкончика за мячиком не прыгают.
	if not on_balcony_now() and chaser.tick(self, delta):
		breath += delta
		say_t = maxf(0.0, say_t - delta)
		if OnScreen.sees(self, REACH):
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
			var lines: Array = BALCONY_HELLOS if on_balcony_now() else HELLOS
			say(Tr.s(String(lines[_rng.randi_range(0, lines.size() - 1)])))
			_hello_rest = HELLO_REST
	else:
		_stroll(delta)
	if OnScreen.sees(self, REACH):
		queue_redraw()


## Прогулка по кварталу: дойти до места, постоять у витрины, пойти дальше. Впереди яма или
## блок (их сделал палец или лапа героя) — дальше не идёт: постоит и повернёт назад.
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
	if not on_balcony_now() and not stands_ok(position.x + step):
		walk_anim = 0.0
		_idle_t = _rng.randf_range(1.0, 3.0)
		_target_x = roundf(_rng.randf_range(walk_from, position.x) if dx > 0.0 else _rng.randf_range(position.x, walk_to))
		return
	position.x += step
	walk_anim += absf(step) * 0.08


## Горожанин ходит без физики, поэтому стоит только на целой мостовой: под ногами твёрдо, на
## высоте тела пусто — то же правило, что у игры с мячиком (BallChaser._span_clear).
func stands_ok(x: float) -> bool:
	return chaser._span_clear(x - HALF_BODY, x + HALF_BODY)


## Под горожанином выкопали мостовую или поставили на него блок — он перебирается на ближайшее
## целое место своей улицы, а если такого нет, уходит домой, пока улицу не починят.
func _keep_footing() -> void:
	if stands_ok(position.x):
		return
	var x: float = _nearest_footing()
	if not is_finite(x):
		away_from_street = true
		_footing_t = FOOTING_RETRY
		return
	_settle_at(x)


## Горожанин дома, потому что встать негде: раз в FOOTING_RETRY с смотрит, не починили ли улицу.
func _retry_footing(delta: float) -> void:
	_footing_t -= delta
	if _footing_t > 0.0:
		return
	_footing_t = FOOTING_RETRY
	var x: float = position.x if stands_ok(position.x) else _nearest_footing()
	if is_finite(x):
		away_from_street = false
		_settle_at(x)


## Встать в x и постоять: прежняя цель прогулки могла остаться за ямой.
func _settle_at(x: float) -> void:
	position.x = x
	_target_x = x
	_idle_t = _rng.randf_range(0.5, 1.5)
	walk_anim = 0.0


## Середина ближайшей к горожанину целой клетки его улицы; INF — целых клеток нет.
func _nearest_footing() -> float:
	var tile: float = float(World.TILE)
	var here: int = int(floor(position.x / tile))
	var lo: int = int(floor(walk_from / tile))
	var hi: int = int(floor(walk_to / tile))
	for d in range(0, maxi(here - lo, hi - here) + 1):
		for c in ([here] if d == 0 else [here - d, here + d]):
			if c < lo or c > hi:
				continue
			var x: float = clampf((float(c) + 0.5) * tile, walk_from, walk_to)
			if stands_ok(x):
				return x
	return INF


## Перила балкончика поверх горожанина: верхняя перекладина и прутья через три пикселя, как
## у дома (VillageHouse._town_balcony) — лапки видно сквозь них.
func _draw_rail() -> void:
	var o: Vector2 = (balcony.position - global_position).round()
	var w: float = balcony.size.x
	var h: float = balcony.size.y - 3.0
	draw_rect(Rect2(o.x, o.y, w, 1.0), rail_color)
	var x: float = 0.0
	while x < w:
		draw_rect(Rect2(o.x + x, o.y, 1.0, h), rail_color)
		x += 3.0
	draw_rect(Rect2(o.x + w - 1.0, o.y, 1.0, h), rail_color)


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
	if spell == null:   # заколдованного рисует NpcSpell
		Avatar.draw(self, lay, look, {"breath": breath, "outfit": BiomeStyle.outfit(World.biome)})
	if swing:
		draw_set_transform(Vector2.ZERO)
	if on_balcony_now():
		_draw_rail()
	if say_t > 0.0:
		SpeechBubble.draw(self, _say_lines, -28.0, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
