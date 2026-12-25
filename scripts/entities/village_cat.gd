class_name VillageCat
extends Node2D
## Житель Мурграда (docs/cats.md). Рисуется тем же Avatar, что и герой-котик, —
## в стиле рисунка ребёнка. Гуляет у своего места, поворачивается к герою, над
## головой — имя и метка задания («!» есть задание, «?» хватит, чтобы сдать,
## «…» часть принесена). Разговор — E у жителя (Player, цель ET_CAT): реплика
## висит облачком над головой. Задания и их состояние — Village и Game.village.
##
## Мячик на его улице (ADR-022, § 9) — житель подбегает и пинает его к герою: BallChaser.
## Облили склянкой зелья (ADR-029, § 25) — он какое-то время зверёк: NpcSpell.

## Габарит рисунка от лап: имя, метка и реплика над головой (OnScreen).
const REACH: Rect2 = Rect2(-150.0, -130.0, 300.0, 150.0)

## Насколько далеко житель отходит от своего места, px.
const WANDER: float = 22.0
## Полтела жителя, px: столько от середины до носа и до хвоста.
const HALF_BODY: float = 6.0
const WALK_SPEED: float = 26.0
## Ближе — житель смотрит на героя.
const NOTICE: float = 120.0
## Имя — только у ближайшего жителя и ближе этого: соседние подписи не налезают.
const NAME_DIST: float = 64.0
## Сколько секунд висит облачко реплики.
const SAY_TIME: float = 7.0
## Ширина облачка в символах (перенос по словам).
const SAY_COLS: int = 26
## Базовая линия имени над головой, px от середины жителя; метка задания и облачко — выше.
const NAME_Y: float = -26.0

var index: int = 0
var look: int = 0
var home: Vector2 = Vector2.ZERO
var facing: int = 1
var walk_anim: float = 0.0
var breath: float = 0.0
var say_text: String = ""
var say_t: float = 0.0
var marker: String = ""
var near: bool = false
var show_name: bool = false
var _at_home_inside: bool = false
## Игра с мячиком (ADR-022, § 9): подбежать к мячику у своего места и отдать пас герою.
var chaser: BallChaser = BallChaser.new()
## Чары склянки зелья (null — он котик).
var spell: NpcSpell = null

var _target_x: float = 0.0
var _idle_t: float = 0.0
var _marker_t: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _say_lines: PackedStringArray = PackedStringArray()


static func create(i: int, at: Vector2) -> VillageCat:
	var c: VillageCat = VillageCat.new()
	c.index = i
	c.look = Village.npc_look(i)
	c.home = at
	c.position = at
	c._target_x = at.x
	c._rng.seed = 7919 * (i + 1)
	c.breath = float(i) * 1.7
	# Ступни — на 11 px ниже середины тела: at стоит на полу своей клетки.
	# Улица жителя тянется до середины пути к соседу (BallChaser, § 10).
	c.chaser.setup(at.x, at.x - Balance.NPC_BALL_ZONE, at.x + Balance.NPC_BALL_ZONE, at.x - WANDER, at.x + WANDER,
			at.y + 11.0, &"village_cat", true)
	return c


func _ready() -> void:
	add_to_group("village_cat")
	z_index = 4


## Принимает героя у себя дома.
func indoors() -> bool:
	return _at_home_inside


func _process(delta: float) -> void:
	breath += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	# Герой зашёл в гости — хозяин дома, в своей комнате.
	var h = World.house_of(index)
	if h != null and h.inside and h.interior != null:
		global_position = h.interior.host_pos()
		z_index = HouseInterior.Z_ACTOR
		_at_home_inside = true
	elif _at_home_inside:
		_at_home_inside = false
		z_index = 4
		position = home
		_target_x = home.x
	if not _at_home_inside:
		_keep_footing()
	near = hp.is_finite() and hp.distance_to(global_position) < NOTICE
	show_name = near and hp.distance_to(global_position) < NAME_DIST and _nearest_to(hp)
	if _at_home_inside:
		chaser.drop()
	if not _at_home_inside and _mouse_play(hero, hp, delta):
		chaser.drop()   # мышка важнее мячика
	elif not _at_home_inside and chaser.tick(self, delta):
		pass   # бежит к мячику или бьёт по нему: на героя не оглядывается
	elif near or _at_home_inside:
		# Герой рядом — стоим и смотрим на него.
		facing = 1 if hp.x >= global_position.x else -1
		walk_anim = 0.0
	else:
		_wander(delta)
	_marker_t -= delta
	if _marker_t <= 0.0:
		_marker_t = 0.25
		var inv: Inventory = hero.inv if hero != null and is_instance_valid(hero) else null
		marker = Village.marker(Game.village, index, inv)
		_kitten_talk()
		_outfit_notice(hero, hp)
	if OnScreen.sees(self, REACH):
		queue_redraw()


## Показ в Мурграде (ADR-010, А5, § 7г; #1361): герой в наряде рядом — житель замечает наряд,
## хвалит его облачком и говорит «спасибо» (раз в смену, FashionShow). Все жители Мурграда
## увидели наряд за смену — наряд мира: схема этого края открывается в ателье. В мастерской
## показа нет: там до любого жителя долететь — не показ.
func _outfit_notice(hero, hp: Vector2) -> void:
	if hero == null or not is_instance_valid(hero) or _at_home_inside or Game.creative or not hp.is_finite():
		return
	if hp.distance_to(global_position) > FashionShow.SEE:
		return
	if not FashionShow.notice(index, hero.get("chest"), Game.day_number):
		return
	say(FashionShow.praise(index))
	FashionShow.add_thanks(1)
	var all: int = FashionShow.audience(World.village_npcs)
	var n: int = FashionShow.seen_on(Game.day_number)
	Game.notify(FashionShow.thanks_note(Village.shown_name(index), n, all), Color(1.0, 0.85, 0.95))
	if n >= all:
		var fresh: bool = Atelier.unlock_world_guide(Village.biome)
		Game.notify(FashionShow.world_note(Village.biome, fresh), Color(1.0, 0.9, 0.6))
		if fresh:
			Sfx.play("fanfare", -6.0)


## Мышка рядом (герой выпил мышиное зелье, ADR-029, § 11): житель её замечает — он же котик.
## Говорит «Ой, мышка!» и подбегает посмотреть: по своей улице и только по ровному (зона и
## проверка дороги — те же, что у игры с мячиком, BallChaser). Догнал — узнаёт котика по
## бубенчику. Мышке от этого ничего не бывает: это игра, не охота. Жители у каждого игрока
## свои и бегут за его героем — по сети ничего не идёт.
const MOUSE_RUN: float = 80.0
## Ближе этого житель мышку «догнал», px.
const MOUSE_TOUCH: float = 12.0
## «Ой, мышка!» — не чаще раза в столько секунд.
const MOUSE_SAY_GAP: float = 9.0
## Мышка выше или ниже жителя больше чем на столько px — она не на его улице.
const MOUSE_LEVEL: float = 28.0
## Сколько раз житель побежал к мышке и сколько раз догнал (сценарии).
var mouse_runs: int = 0
var mouse_caught: int = 0
var _mouse_on: bool = false
var _mouse_met: bool = false
var _mouse_said: float = -1.0e9
var _mouse_lines: int = 0


## Кадр игры с мышкой. true — житель занят ею: на прогулку и к мячику не идёт.
func _mouse_play(hero, hp: Vector2, delta: float) -> bool:
	var seen: bool = near and hero != null and is_instance_valid(hero) and hero.has_method("is_mouse") \
			and bool(hero.is_mouse()) and absf(hp.y - global_position.y) <= MOUSE_LEVEL
	if not seen:
		if _mouse_on:
			# Мышка убежала или снова котик: постоять — и обратно к своему месту.
			_mouse_on = false
			_mouse_met = false
			_idle_t = 0.6
			_target_x = home.x + _rng.randf_range(-WANDER, WANDER)
		return false
	if not _mouse_on:
		_mouse_on = true
		mouse_runs += 1
	facing = 1 if hp.x >= global_position.x else -1
	if absf(hp.x - position.x) <= MOUSE_TOUCH:
		walk_anim = 0.0
		if not _mouse_met:
			_mouse_met = true
			say(Tr.s(String(Village.MOUSE_CAUGHT[mouse_caught % Village.MOUSE_CAUGHT.size()])))
			mouse_caught += 1
		return true
	if breath - _mouse_said >= MOUSE_SAY_GAP and say_t <= 0.0:
		_mouse_said = breath
		say(Tr.s(String(Village.MOUSE_SEEN[(index + _mouse_lines) % Village.MOUSE_SEEN.size()])))
		_mouse_lines += 1
	var want: float = clampf(hp.x, chaser.zone_lo, chaser.zone_hi)
	var dx: float = want - position.x
	if absf(dx) < 1.0 or not chaser._span_clear(position.x, want):
		walk_anim = 0.0
		return true
	var step: float = signf(dx) * minf(absf(dx), MOUSE_RUN * delta)
	position.x += step
	walk_anim += absf(step) * 0.08
	return true


## Малыш этого жителя сидит на крыше (Kitten, ADR-027) — хозяин просит героя помочь, когда
## тот рядом; малыша принесли — благодарит. Слова — у каждого игрока свои: житель смотрит на
## котёнка в своём мире, а не ждёт строки по сети.
var _kitten_state: int = -1
var _kitten_ask_t: float = -1.0e9
## Просит помочь не чаще раза в столько секунд.
const KITTEN_ASK_GAP: float = 25.0


func _kitten_talk() -> void:
	var k: Kitten = Kitten.of_owner(index)
	if k == null:
		_kitten_state = -1
		return
	var was: int = _kitten_state
	_kitten_state = k.state
	if k.state == Kitten.St.HOME:
		if was != Kitten.St.HOME:
			say(Tr.s(String(Village.KITTEN_THANKS.get(index, ""))))
		return
	# Просит, пока малыш сидит на крыше: с чужой спины и с дороги домой его снимать не надо.
	if k.state != Kitten.St.STUCK or not near or _at_home_inside or say_t > 0.0:
		return
	if breath - _kitten_ask_t < KITTEN_ASK_GAP:
		return
	_kitten_ask_t = breath
	say(Tr.s(String(Village.KITTEN_HELP.get(index, ""))))


## Этот житель ближе всех к точке p.
func _nearest_to(p: Vector2) -> bool:
	var mine: float = global_position.distance_squared_to(p)
	for n in World.village_npcs:
		if n != self and is_instance_valid(n) and (n as Node2D).global_position.distance_squared_to(p) < mine:
			return false
	return true


## Прогулка у своего места: постоять, пройти пару шагов, снова постоять. Впереди яма или блок
## (их сделал герой) — дальше не идёт: постоит и пойдёт обратно.
func _wander(delta: float) -> void:
	if _idle_t > 0.0:
		_idle_t -= delta
		walk_anim = 0.0
		return
	var dx: float = _target_x - position.x
	if absf(dx) < 1.0:
		_idle_t = _rng.randf_range(1.5, 4.0)
		_target_x = home.x + _rng.randf_range(-WANDER, WANDER)
		return
	facing = 1 if dx > 0.0 else -1
	var step: float = signf(dx) * minf(absf(dx), WALK_SPEED * delta)
	if stands_ok(position.x) and not stands_ok(position.x + step):
		walk_anim = 0.0
		_idle_t = _rng.randf_range(1.5, 4.0)
		_target_x = position.x
		return
	position.x += step
	walk_anim += absf(step) * 0.08


## Житель ходит без физики, поэтому стоит только на целой земле: под ногами твёрдо, на высоте
## тела пусто — то же правило, что у игры с мячиком (BallChaser._span_clear) и у горожан.
func stands_ok(x: float) -> bool:
	return chaser._span_clear(x - HALF_BODY, x + HALF_BODY)


## Под жителем выкопали землю или поставили на него блок — он переходит на ближайшее целое место
## у своего крыльца (в пределах WANDER). Такого нет — остаётся, где стоит: он даёт задания и
## пропадать с улицы не должен.
func _keep_footing() -> void:
	if stands_ok(position.x):
		return
	var tile: float = float(World.TILE)
	var here: int = int(floor(position.x / tile))
	var lo: int = int(floor((home.x - WANDER) / tile))
	var hi: int = int(floor((home.x + WANDER) / tile))
	for d in range(0, maxi(here - lo, hi - here) + 1):
		for c in ([here] if d == 0 else [here - d, here + d]):
			if c < lo or c > hi:
				continue
			var x: float = clampf((float(c) + 0.5) * tile, home.x - WANDER, home.x + WANDER)
			if stands_ok(x):
				position.x = x
				_target_x = x
				_idle_t = _rng.randf_range(0.5, 1.5)
				walk_anim = 0.0
				return


## Надписи над головой — имя, метка задания и облачко реплики — одним прямоугольником в
## координатах жителя, как их рисует _draw; пустой — над головой ничего. По нему стрелка
## станции кампании встаёт выше и не закрывает имя (FlightMarkers, #1378).
func labels_rect() -> Rect2:
	var font: Font = ThemeDB.fallback_font
	var box := Rect2()
	var top: float = NAME_Y
	if show_name:
		var w: float = font.get_string_size(Village.shown_name(index), HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		box = Rect2(-w * 0.5 - 2.0, top - 7.0, w + 4.0, 9.0)
		top -= 10.0
	if marker != "" and say_t <= 0.0:
		# Буква в обводку на пиксель и качается на пиксель вверх-вниз.
		var mw: float = font.get_string_size(marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var ascent: float = font.get_ascent(12)
		var mark := Rect2(-mw * 0.5 - 1.0, top - ascent - 2.0, mw + 2.0, ascent + font.get_descent(12) + 4.0)
		box = box.merge(mark) if box.has_area() else mark
	if say_t > 0.0 and not _say_lines.is_empty():
		var bubble: Rect2 = SpeechBubble.rect(_say_lines, top - 2.0).grow(1.0)
		box = box.merge(bubble) if box.has_area() else bubble
	return box


## Реплика облачком над головой. Слова клавиш в ней — как в ленте: на телефоне их нет. Реплика
## жителя — ключ или Tr.pack (Game.village_talk): переводит облачко.
func say(text: String) -> void:
	text = HUD.device_words(Tr.shown(text))
	say_text = text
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
	var font: Font = ThemeDB.fallback_font
	var top: float = NAME_Y
	if show_name:
		var nm: String = Village.shown_name(index)
		var w: float = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_rect(Rect2(-w * 0.5 - 2.0, top - 7.0, w + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))
		draw_string(font, Vector2(-w * 0.5, top), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 7,
				Color(1.0, 0.95, 0.8))
		top -= 10.0
	if marker != "" and say_t <= 0.0:
		var mc: Color = Color("#8CF08C") if marker == "?" else Color("#FFE27A")
		var bob: float = roundf(sin(breath * 3.0))
		var mw: float = font.get_string_size(marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var mp: Vector2 = Vector2(-mw * 0.5, top + bob)
		# Тёмная обводка: метку видно и на светлом небе, и ночью.
		for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
			draw_string(font, mp + o, marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.13, 0.10, 0.13))
		draw_string(font, mp, marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, mc)
	if say_t > 0.0:
		SpeechBubble.draw(self, _say_lines, top - 2.0, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
