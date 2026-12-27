class_name NinjaCat
extends CatMob
## Котик-ниндзя клана Тени (хотелка детей): чёрный котик в маске и с красной повязкой.
## Котик заколдован и сам не помнит, зачем бросает звёздочки: злых в истории нет (ADR-039). Ночью
## они приходят отрядом (Game._tick_ninjas).
##
## Как дерётся:
##   * держится на расстоянии NINJA_KEEP_MIN–MAX от героя, пританцовывает, прыгает
##     выше героя;
##   * не видит героя (обрыв, бугор, стена) NINJA_BLIND секунд — «дымовой шаг» туда, откуда видно
##     (_sight_step). Закрытый дом, шахта и двор за стеной выше прыжка — укрытие;
##   * замах NINJA_WINDUP — на лапке блестит звёздочка (видно и слышно), потом бросок;
##     с 5-й смены — веером по три;
##   * подошёл вплотную — «дымовой шаг»: пуф, и ниндзя уже в стороне;
##   * два взмаха или одна отражённая звёздочка — и котик расколдован: маска падает,
##     «Мяу, спасибо!», убегает в дымке. Тому, кто расколдовал, — рыбки.
## Тени и ниндзя не дружат (ADR-024): звёздочка ниндзя ранит тень на пути (Shuriken), а
## если тень подошла вплотную, ниндзя уходит от неё дымовым шагом.
## Чары видно: над головой заколдованного — две искорки глюка. Первый удар гасит одну
## («Чары треснули!»), второй — расколдовывает. У героя есть свободная корзина или
## тележка — котик не убегает, а белеет, надевает фартук и идёт к ней работать
## (Workers.hire, docs/workers.md).
## На рассвете отряд исчезает в дыму.

enum St { RUN, WINDUP, FREED }

## Флаги строки сети, которые у ниндзя значат своё (у Большого Мура — злость и сердечки):
## чары треснули (осталась одна искорка) и «остаётся работать».
const F_CRACKED: int = CatMob.F_ANGRY
const F_HIRED: int = CatMob.F_HEARTS
## Вид ниндзя: окрас «Уголёк» (чёрный с белой грудкой), обычные ушки, без одёжки и рюкзака.
## В других биомах — свой клан (BiomeStyle.NINJA): окрас, повязка, звёздочка, одёжка.
const LOOK_PARTS: Array = [3, 4, 2, 3]
const MASK: Color = Color("#24202C")
const BAND: Color = Color("#D8283A")
const GLINT: Color = Color("#FFFFFF")
## Глаза заколдованного ниндзя (отзыв «глаза у ниндзя»: у чёрного котика тёмные глаза на
## тёмной шерсти пропадали): светлая прорезь и зрачок цвета глюка, ночью светится
## (слой эмиссии, как пятнышки червя). Расколдован — обычные котячьи глаза.
const EYE_SLIT: Color = Color("#F2ECE0")
const EYE_GLOW: Color = Color("#7FE6D2")
## Искорки чар над головой.
const SPELL: Color = Color("#B48CFF")
const SPELL_HI: Color = Color("#F0E6FF")
## «Чары треснули» одному герою — не чаще, с: отряд из пяти не засыпает строками.
const CRACK_TELL_GAP: float = 20.0
## Как часто ниндзя оглядывается на тени, с.
const SHADE_LOOK: float = 0.25
## Дальше этого ниндзя звёздочку не бросает, px.
const SIGHT: float = 300.0
## Как часто ниндзя проверяет, видно ли героя, с.
const SIGHT_LOOK: float = 0.25
## После шага туда, откуда видно, бросает не сразу, с: герой успевает его заметить.
const SIGHT_PAUSE: float = 0.6
## Где встать, чтобы видеть героя, клеток от него: сначала на своём обычном расстоянии, потом дальше.
const SIGHT_BANDS: Array[Vector2i] = [Vector2i(7, 10), Vector2i(11, 17)]
## Стена двора: столько клеток камня подряд от земли — выше прыжка ниндзя (3,8 клетки).
const YARD_WALL: int = 4
## Двор ищем не дальше стольких клеток от героя: крепость у котолёта — 25 клеток в ширину.
const YARD_LOOK: int = 26
## Потолок ниже стольких клеток над землёй — это комната или пещера, а не улица.
const YARD_ROOF: int = 6
## Ближе стольких px к другому ниндзя дымом не встаёт.
const ELBOW: float = 28.0

var state: int = St.RUN
var alive: bool = true
var hp: float = Balance.NINJA_HP
var look: int = 0
## Остаётся работать: номер имени работника (−1 — нет) и куда он идёт, x.
var hired: int = -1
var _hire_x: float = 0.0
## Наряд хозяйства того, к чьему месту он идёт (Workers.crew_of): по дороге он уже в нём —
## таким и встанет у корзины (ADR-010, § 7в). Марионетке места не приходит — фартук простой.
var _hire_crew: Array = []
## Клан биома (BiomeStyle.NINJA): Тени на лугу, Метели в снегу, Спор в грибном лесу…
var clan: Dictionary = {}
## Зрачки на слое эмиссии: ночью светятся.
var _eyes: Node2D = null
var _eye_rects: Array = []
var _t: float = 0.0
var _throw_t: float = 1.5
var _smoke_cd: float = 1.0
var _freed_t: float = 0.0
var _shade_t: float = 0.0
## Сколько раз ниндзя ушёл дымовым шагом от тени (сценарии).
var shade_steps: int = 0
## Видно ли героя (_look), сколько секунд подряд его не видно и где ниндзя был в прошлую проверку, x.
var _seen: bool = false
var _look_t: float = 0.0
var _blind_t: float = 0.0
var _look_x: float = -INF
## Нашёл место, откуда видно: стоит на нём, пока видит героя.
var _perch: bool = false
## Сколько раз ниндзя шагнул туда, откуда видно (сценарии).
var sight_steps: int = 0
## Когда герою (по id узла) последний раз сказали «Чары треснули», Game.game_time.
static var _crack_told: Dictionary = {}


static func create(at: Vector2, seed: int) -> NinjaCat:
	var n: NinjaCat = NinjaCat.new()
	n.kind = CatMob.Kind.NINJA
	n.position = at
	n.rng.seed = seed
	n.clan = BiomeStyle.ninja(World.biome)
	n.ledge_walker = bool(n.clan.get("roofs", false))
	var parts: PackedInt32Array = PackedInt32Array(LOOK_PARTS)
	parts[Profile.Look.COLOR] = int(n.clan.get("coat", LOOK_PARTS[0]))
	n.look = Profile.Look.pack(parts)
	n._throw_t = n.rng.randf_range(1.0, 2.2)
	n._init_id()
	return n


func _ready() -> void:
	add_to_group("ninja")
	add_to_group("cat_mob")
	z_index = 5
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_net_target = global_position
	_eyes = Node2D.new()
	_eyes.name = "Eyes"
	_eyes.draw.connect(_draw_eyes)
	add_child(_eyes)
	CatMob.puff(global_position)   # появился в дыму


func _physics_process(delta: float) -> void:
	if net_puppet:
		_puppet_tick(delta)
		return
	breath += delta
	hurt_t = maxf(0.0, hurt_t - delta)
	_smoke_pulse = maxf(0.0, _smoke_pulse - delta)
	_smoke_cd -= delta
	_throw_t -= delta
	if state == St.FREED:
		_freed_tick(delta)
		return
	if not Game.is_night():
		# Рассвет: отряд уходит в дым.
		CatMob.puff(global_position)
		queue_free()
		return
	# Тени и ниндзя не дружат (ADR-024): тень подошла вплотную — дымовой шаг от неё.
	_shade_t -= delta
	if _shade_t <= 0.0:
		_shade_t = SHADE_LOOK
		if _smoke_cd <= 0.0 and state == St.RUN:
			var shade: Node2D = _shade_near()
			if shade != null:
				var was_at: Vector2 = global_position
				_smoke_step(shade)
				if global_position != was_at:
					shade_steps += 1
	var hero: Node2D = CatMob.nearest_hero(global_position, 1100.0, true)   # мышку ниндзя не замечает
	var want: float = 0.0
	if hero != null:
		var to: Vector2 = hero.global_position - global_position
		var dist: float = absf(to.x)
		facing = 1 if to.x >= 0.0 else -1
		if state == St.WINDUP:
			_t += delta
			if _t >= Balance.NINJA_WINDUP:
				_throw(hero)
				state = St.RUN
				_throw_t = Balance.NINJA_THROW_GAP + rng.randf_range(-0.4, 0.4)
		elif _look(hero, delta) and _sight_step(hero):
			want = 0.0
		else:
			if dist < Balance.NINJA_KEEP_MIN:
				want = -signf(to.x) * Balance.NINJA_SPEED
				if dist < 48.0 and _smoke_cd <= 0.0:
					_smoke_step(hero)
			elif _perch:
				want = 0.0
			elif dist > Balance.NINJA_KEEP_MAX or (not _seen and dist > Balance.NINJA_KEEP_MIN + 20.0):
				want = signf(to.x) * Balance.NINJA_SPEED
			else:
				want = sin(breath * 1.7 + float(net_id)) * Balance.NINJA_SPEED * 0.35
			if _throw_t <= 0.0 and on_ground and _seen and _aim_at(global_position, hero).is_finite():
				state = St.WINDUP
				_t = 0.0
				_sound("turret_zap", -12.0, 2.4)
			if ledge_walker and state == St.RUN:
				want = _roof_chase(to, want)
			# Герой выше — ниндзя подпрыгивает. Клан Крыш прыгает сам — под уступом (_roof_chase).
			if not ledge_walker and on_ground and to.y < -40.0 and rng.randf() < delta * 2.0:
				vel.y = -Balance.NINJA_JUMP
				on_ground = false
	else:
		ledge_want = 0
	_walk(delta, want, -Balance.NINJA_JUMP)
	_update_flags()
	OnScreen.redraw_once(self)


func _update_flags() -> void:
	flags = 0
	if state == St.WINDUP:
		flags |= F_WINDUP
	if hurt_t > 0.0:
		flags |= F_HURT
	if state == St.FREED:
		flags |= F_FREED
		if hired >= 0:
			flags |= F_HIRED
	elif cracked():
		flags |= F_CRACKED
	if _smoke_pulse > 0.0:
		flags |= F_SMOKE


## Герой на столько px выше или ниже — ниндзя клана Крыш лезет за ним или спрыгивает.
const ROOF_NEAR: float = 30.0
## Над ниндзя нет уступа ближе стольких px — лезть здесь не по чему: идёт к герою.
const ROOF_REACH: float = 62.0
## Под уступом ниндзя прыгает на него в среднем столько раз в секунду.
const ROOF_HOPS: float = 3.0


## Клан Крыш (ADR-026, § 9): герой выше — ниндзя лезет с уступа на уступ (прыжок ловит любой
## уступ), ниже — спрыгивает сквозь свой. to — от ниндзя к герою, want — куда он шёл бы по
## земле. Возвращает, куда идти: если над головой уступов нет, а герой выше, — под него.
func _roof_chase(to: Vector2, want: float) -> float:
	if not on_ground:
		# В полёте решение не меняется: прыгнул на уступ — из-под него не уходит и цепляется за
		# него, даже когда в прыжке поравнялся с героем.
		return 0.0 if ledge_want > 0 else want
	ledge_want = 1 if to.y < -ROOF_NEAR else (-1 if to.y > ROOF_NEAR else 0)
	if ledge_want < 0:
		_ledge_drop()
		return want
	if ledge_want == 0:
		return want
	var feet: float = global_position.y + size.y * 0.5
	if World.ledge_above(feet, global_position.x - size.x * 0.5, global_position.x + size.x * 0.5, ROOF_REACH):
		# Над головой уступ: стоим под ним и прыгаем, пока не запрыгнули.
		if rng.randf() < get_physics_process_delta_time() * ROOF_HOPS:
			vel.y = -Balance.NINJA_JUMP
			on_ground = false
		return 0.0
	return signf(to.x) * Balance.NINJA_SPEED if absf(to.x) > 12.0 else want


## Чары треснули: первый удар прошёл, осталась одна искорка (у марионетки — флаг хоста).
func cracked() -> bool:
	if net_puppet:
		return (flags & F_CRACKED) != 0
	return hp < Balance.NINJA_HP


## Живая тень ближе Balance.NINJA_SHADE_SHY, или null.
func _shade_near() -> Node2D:
	for p in get_tree().get_nodes_in_group("phantom"):
		if bool(p.get("alive")) and (p as Node2D).global_position.distance_to(global_position) < Balance.NINJA_SHADE_SHY:
			return p
	return null


## Куда ниндзя из точки from бросит звёздочку в героя: в середину, а закрыта она — в голову (её
## видно и над камнем в одну клетку). Не видно ни того ни другого или герой дальше SIGHT —
## Vector2.INF. Смотрим от героя к лапе — путём самой звёздочки, и клетка у лапы тоже в счёт.
static func _aim_at(from: Vector2, hero: Node2D) -> Vector2:
	if from.distance_to(hero.global_position) >= SIGHT:
		return Vector2.INF
	var hand: Vector2 = from + Vector2(7.0 if hero.global_position.x >= from.x else -7.0, -5.0)
	var box: Rect2 = Player.box_of(hero)
	var middle: Vector2 = box.get_center()
	for aim: Vector2 in [middle, Vector2(middle.x, box.position.y + 3.0)]:
		if World.first_solid_on_ray(aim, hand, false).x < 0:
			return aim
	return Vector2.INF


## Видно ли героя — раз в SIGHT_LOOK секунд. Не видно, а ниндзя никуда не продвинулся (упёрся в
## обрыв, топчется за бугром) — копится _blind_t. true — пора шагнуть туда, откуда видно.
func _look(hero: Node2D, delta: float) -> bool:
	_look_t -= delta
	if _look_t > 0.0:
		return false
	_look_t = SIGHT_LOOK
	_seen = _aim_at(global_position, hero).is_finite()
	if not _seen:
		_perch = false
	if _seen and on_ground:
		_blind_t = 0.0
	elif absf(global_position.x - _look_x) < Balance.NINJA_SPEED * SIGHT_LOOK * 0.5:
		_blind_t += SIGHT_LOOK
	_look_x = global_position.x
	return _blind_t >= Balance.NINJA_BLIND and _smoke_cd <= 0.0


## Дымовой шаг туда, откуда видно героя. false — такого места нет: он в укрытии.
func _sight_step(hero: Node2D) -> bool:
	_blind_t = 0.0
	var p: Vector2 = _sight_spot(hero)
	if not p.is_finite():
		return false
	_smoke_cd = Balance.NINJA_SMOKE_CD
	_smoke_to(p)
	_throw_t = maxf(_throw_t, SIGHT_PAUSE)
	_seen = true
	_perch = true
	sight_steps += 1
	return true


## Место, откуда видно героя: на улице, на суше, со своей стороны, а нет там — с другой. Герой в
## шахте или в закрытом доме, двор за высокой стеной, высокая постройка — укрытие: Vector2.INF.
func _sight_spot(hero: Node2D) -> Vector2:
	var at: Vector2 = hero.global_position
	if not CatMob.outside(at):
		return Vector2.INF
	var hx: int = World.world_to_cell(at).x
	var own: int = 1 if global_position.x >= at.x else -1
	var sides: Array[int] = []
	for side in [own, -own]:
		if not _yard_wall(hx, side):
			sides.append(side)
	for band in SIGHT_BANDS:
		var n: int = band.y - band.x + 1
		for side in sides:
			var first: int = rng.randi_range(0, n - 1)
			for k in n:
				var cx: int = hx + side * (band.x + (first + k) % n)
				if cx < 2 or cx > World.W - 3:
					continue
				var p: Vector2 = _stand_at((float(cx) + 0.5) * float(World.TILE), at.y, true)
				if p.is_finite() and _street(p) and not _taken(p) and _aim_at(p, hero).is_finite():
					return p
	return Vector2.INF


## Место занято: там уже стоит другой ниндзя. К котолёту дымом тоже не шагает: щит точат те, кто
## дошёл сам (Voyage.RAID_NEAR).
func _taken(p: Vector2) -> bool:
	for other in get_tree().get_nodes_in_group("ninja"):
		if other != self and (other as Node2D).global_position.distance_to(p) < ELBOW:
			return true
	var flight = Game.voyage
	return flight != null and flight.rocket_cell.x >= 0 \
			and p.distance_to(World.cell_to_world(flight.rocket_cell)) <= float((flight.RAID_NEAR + 1) * World.TILE)


## С этой стороны героя стоит стена двора: через неё ниндзя не перепрыгнет — не ходит и дымом.
static func _yard_wall(hx: int, side: int) -> bool:
	for d in range(1, YARD_LOOK + 1):
		var x: int = hx + side * d
		if x < 0 or x >= World.surface.size():
			return false
		var rows: int = 0
		while rows < YARD_WALL and World.is_solid_cell(Vector2i(x, World.surface[x] - 1 - rows)):
			rows += 1
		if rows == YARD_WALL:
			return true
	return false


## Центр тела p — на улице: не под низким потолком, не в воде и не на высокой постройке (на
## уступы домов клан Крыш забирается и так).
func _street(p: Vector2) -> bool:
	var c: Vector2i = World.world_to_cell(p)
	if DB.is_liquid(World.get_tile_v(c)):
		return false
	if not ledge_walker and c.y + 1 <= World.surface[c.x] - YARD_WALL:
		return false
	for up in range(2, YARD_ROOF):
		if World.is_solid_cell(Vector2i(c.x, c.y - up)):
			return false
	return true


## Бросок: одна звёздочка в героя; с 5-й смены — веером по три.
func _throw(hero: Node2D) -> void:
	var hand: Vector2 = global_position + Vector2(float(facing) * 7.0, -5.0)
	var aim: Vector2 = _aim_at(global_position, hero)
	var dir: Vector2 = ((aim if aim.is_finite() else hero.global_position) - hand).normalized()
	var angles: Array = [0.0]
	if Game.day_number >= 5:
		angles = [-0.18, 0.0, 0.18]
	for a in angles:
		var s: Shuriken = Shuriken.create(hand, dir.rotated(float(a)) * Balance.SHURIKEN_SPEED, self)
		World.add_world_node(s)
		s.global_position = hand
	_sound("hit", -10.0, 2.6)


## «Дымовой шаг»: пуф — и ниндзя в стороне от героя (или от тени, что подошла вплотную), на
## земле.
func _smoke_step(hero: Node2D) -> void:
	_smoke_cd = Balance.NINJA_SMOKE_CD
	var side: float = -signf(hero.global_position.x - global_position.x)
	if side == 0.0:
		side = 1.0
	for k in 2:
		var x: float = hero.global_position.x + side * rng.randf_range(Balance.NINJA_KEEP_MIN + 20.0, Balance.NINJA_KEEP_MAX)
		var p: Vector2 = _stand_at(x, hero.global_position.y, CatMob.outside(hero.global_position))
		if p.is_finite():
			_smoke_to(p)
			return
		side = -side


## Пуф — и ниндзя в точке p.
func _smoke_to(p: Vector2) -> void:
	_perch = false
	CatMob.puff(global_position)
	global_position = p
	vel = Vector2.ZERO
	_trail.clear()
	CatMob.puff(global_position)
	_smoke_pulse = 0.3
	_sound("power", -14.0, 1.8)


## Удар героя (взмах 38, импульс, отражённая звёздочка). from — откуда били.
func take_damage(amount: float, from: Vector2, by: Node2D = null) -> void:
	if not alive or net_puppet or state == St.FREED:
		return
	hp -= amount
	hurt_t = 0.25
	if hp > 0.0:
		_tell_cracked(by)
		var hero: Node2D = CatMob.nearest_hero(from, 200.0)
		if hero != null:
			_smoke_step(hero)
		return
	_free_cat(by if by != null else CatMob.nearest_hero(from, 300.0))


## Первый удар: одна искорка чар погасла — герою говорим, что осталось.
func _tell_cracked(by: Node2D) -> void:
	if by == null or not is_instance_valid(by) or not by.has_method("tell"):
		return
	var key: int = by.get_instance_id()
	# Отметка из будущего — часы забега начались заново (новый мир): она не в счёт. Иначе
	# в новом забеге строка молчала бы, пока его время не догонит прежнее.
	var since: float = Game.game_time - float(_crack_told.get(key, -1.0e9))
	if since >= 0.0 and since < CRACK_TELL_GAP:
		return
	if _crack_told.size() > 64:
		_crack_told.clear()
	_crack_told[key] = Game.game_time
	by.tell("Чары треснули! Ещё один удар — и котик-ниндзя расколдован.", Color(0.85, 0.78, 1.0))


## Расколдован: маска слетела, «Мяу, спасибо!»; рыбки — тому, кто помог. Есть у него
## свободное рабочее место — котик идёт к нему работать, нет — убегает в дымке, а герою
## говорят, чего не хватило.
func _free_cat(by: Node2D) -> void:
	alive = false
	state = St.FREED
	ledge_want = 0
	_freed_t = 0.0
	remove_from_group("ninja")
	CatMob.puff(global_position)
	_sound("cat_meow", -6.0, 1.3)
	Game.ninjas_freed += 1
	if by != null and is_instance_valid(by):
		# Хозяйство (docs/workers.md): у героя есть свободное рабочее место — котик остаётся.
		# С первым расколдованным открываются рецепты корзины, тележки и копилки.
		var res: Dictionary = Workers.hire(by, global_position)
		var place: Workplace = res["place"]
		var why: String = String(res["text"])
		if place != null:
			hired = place.worker - 1
			_hire_x = place.global_position.x
			_hire_crew = Workers.crew_of(place)
			facing = 1 if _hire_x >= global_position.x else -1
		var inv = by.get("inv")
		var first: bool = inv != null and not inv.has_seen(IDs.I.WORK_BASKET)
		if first:
			inv.mark_seen(IDs.I.WORK_BASKET)
		# Спасибо — до 45 букв: столько вмещает ряд ленты в клиенте на Rust, фраза видна сразу.
		if by.has_method("tell"):
			if place != null:
				by.tell(Tr.pack("Котик-ниндзя вспомнил своё имя! %s", [why]), Color(0.75, 1.0, 0.7))
			elif first:
				by.tell("Ниндзя: «Мяу, спасибо! Я вспомнил своё имя!» В рецептах появились корзина и тележка: поставь — и следующий котик останется работать.",
						Color(1.0, 0.92, 0.75))
			elif why != "":
				by.tell(Tr.pack("Ниндзя: «Мяу, спасибо! Я вспомнил своё имя!» %s", [why]), Color(1.0, 0.92, 0.75))
			else:
				by.tell("Ниндзя: «Мяу, спасибо! Я вспомнил своё имя!»", Color(1.0, 0.92, 0.75))
		Game.give_fish(by, Balance.NINJA_FISH, "", 0, "ninja")


func _freed_tick(delta: float) -> void:
	_freed_t += delta
	if hired >= 0:
		# Идёт к своему рабочему месту (там его уже рисует постройка) и тает в дымке.
		var dx: float = _hire_x - global_position.x
		facing = 1 if dx >= 0.0 else -1
		_walk(delta, signf(dx) * 110.0 if absf(dx) > 6.0 else 0.0, -Balance.NINJA_JUMP)
	else:
		_walk(delta, float(facing) * -110.0, -Balance.NINJA_JUMP)
	_update_flags()
	OnScreen.redraw_once(self)
	if _freed_t > 1.6:
		CatMob.puff(global_position)
		queue_free()


func _puppet_tick(delta: float) -> void:
	super._puppet_tick(delta)
	state = St.FREED if (flags & F_FREED) != 0 else (St.WINDUP if (flags & F_WINDUP) != 0 else St.RUN)
	# Имя работника марионетке не приходит: фартук — первого цвета, пока он идёт к месту.
	hired = 0 if state == St.FREED and (flags & F_HIRED) != 0 else -1
	if state == St.FREED:
		_freed_t += delta


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	var freed: bool = state == St.FREED
	var lay: Dictionary = Avatar.layout(look, facing, walk_anim, breath, clampf(absf(vel.x) / 150.0, 0.0, 1.0),
			not on_ground and not net_puppet, state == St.WINDUP)
	_eye_rects.clear()
	if freed and hired >= 0:
		# Остаётся работать: шубка побелела, на нём уже фартук — таким он встанет у корзины.
		# Раскладка та же: голова, одёжка и «за спиной» у работника — как у ниндзя.
		Workers.draw_cat(self, lay, hired, breath, 0.0, _hire_crew)
		draw_band(self, lay, clan.get("band", BAND), breath)
		_heart(Vector2(-2.0, -26.0 - _freed_t * 10.0).round())
		_sync_eyes()
		return
	# Ниндзя прыгает на ступеньки и с уступов: тень остаётся на земле (GroundShadow). У
	# марионетки сети флага «на земле» нет — смотрим по клеткам мира.
	var feet: Vector2 = global_position + Vector2(0.0, size.y * 0.5)
	GroundShadow.draw(self, feet, GroundShadow.stands(feet) if net_puppet else on_ground)
	var st: Dictionary = {"breath": breath, "outfit": clan.get("outfit", {}), "shadow": false}
	if hurt_t > 0.0:
		st["flash"] = 1.0
	Avatar.draw(self, lay, look, st)
	if freed:
		# Маски больше нет — над головой сердечко.
		var hp0: Vector2 = Vector2(-2.0, -26.0 - _freed_t * 10.0).round()
		_heart(hp0)
		_sync_eyes()
		return
	# Глаза в прорези маски: светлый белок, зрачок цвета глюка — его рисует слой эмиссии.
	for key in ["eye_b", "eye_f"]:
		var e: Rect2 = lay.get(key, Rect2())
		if e.size == Vector2.ZERO:
			continue
		draw_rect(Rect2(e.position.x, e.position.y + 1.0, e.size.x, e.size.y - 1.0), EYE_SLIT)
		var px: float = e.end.x - 1.0 if facing > 0 else e.position.x
		_eye_rects.append(Rect2(px, e.position.y + 1.0, 1.0, 2.0))
	_sync_eyes()
	var head: Rect2 = lay["head_h"]
	# Маска на мордочке под глазами и повязка на лбу с хвостиками за спиной.
	var face_wear: bool = (clan.get("outfit", {}) as Dictionary).has("face")
	if not face_wear:   # в респираторе маска не нужна
		draw_rect(Rect2(head.position.x, head.position.y + 6.0, head.size.x, 3.0), MASK)
	draw_band(self, lay, clan.get("band", BAND), breath)
	_draw_spell(head)
	if state == St.WINDUP:
		var g: Rect2 = lay.get("glove", Rect2(7.0, -4.0, 2.0, 2.0))
		var c: Vector2 = g.get_center().round()
		draw_rect(Rect2(c + Vector2(-1.0, -1.0), Vector2(3.0, 3.0)), Shuriken.color_of(String(clan.get("star", "star"))))
		if int(breath * 12.0) % 2 == 0:
			draw_rect(Rect2(c + Vector2(0.0, -3.0), Vector2(1.0, 7.0)), GLINT)
			draw_rect(Rect2(c + Vector2(-3.0, 0.0), Vector2(7.0, 1.0)), GLINT)


## Повязка клана на лбу с хвостиками за спиной. Её носит и ниндзя, и расколдованный
## работник у корзины (Workplace): по ней видно, что это тот самый котик.
static func draw_band(canvas: CanvasItem, lay: Dictionary, band: Color, breath: float) -> void:
	var head: Rect2 = lay["head_h"]
	var f: int = int(lay.get("facing", 1))
	var band_d: Color = band.darkened(0.3)
	canvas.draw_rect(Rect2(head.position.x, head.position.y, head.size.x, 2.0), band)
	canvas.draw_rect(Rect2(head.position.x, head.position.y + 1.0, head.size.x, 1.0), band_d)
	var back_x: float = head.position.x - 2.0 if f > 0 else head.end.x
	var flutter: float = roundf(sin(breath * 9.0))
	canvas.draw_rect(Rect2(back_x, head.position.y + 1.0 + flutter, 2.0, 1.0), band)
	canvas.draw_rect(Rect2(back_x - float(f) * 2.0, head.position.y + 2.0 - flutter, 2.0, 1.0), band)


## Чары над головой: две искорки глюка, после первого удара — одна. Покачиваются.
func _draw_spell(head: Rect2) -> void:
	var n: int = 1 if cracked() else 2
	var cx: float = roundf(head.get_center().x)
	var y: float = head.position.y - 11.0 + roundf(sin(breath * 4.0))
	for i in n:
		var x: float = cx - 1.0 + (float(i) * 8.0 - 4.0 if n == 2 else 0.0)
		# Ромбик 5×5 с тёмной каймой: видно и на небе, и ночью.
		draw_rect(Rect2(x - 1.0, y, 3.0, 5.0), MASK)
		draw_rect(Rect2(x - 2.0, y + 1.0, 5.0, 3.0), MASK)
		draw_rect(Rect2(x, y + 1.0, 1.0, 3.0), SPELL)
		draw_rect(Rect2(x - 1.0, y + 2.0, 3.0, 1.0), SPELL)
		draw_rect(Rect2(x, y + 2.0, 1.0, 1.0), SPELL_HI)


## Слой зрачков: материал эмиссии, как только он есть в мире; перерисовка вместе с телом.
func _sync_eyes() -> void:
	if _eyes == null:
		return
	if _eyes.material == null and is_inside_tree():
		var em: Node = get_tree().get_first_node_in_group("emission")
		if em != null:
			_eyes.material = em.get("glow_material")
	_eyes.queue_redraw()


func _draw_eyes() -> void:
	for r in _eye_rects:
		_eyes.draw_rect(r, EYE_GLOW)
