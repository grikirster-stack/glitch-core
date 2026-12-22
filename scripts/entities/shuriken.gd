class_name Shuriken
extends Node2D
## Звёздочка котика-ниндзя. Летит прямо (Balance.SHURIKEN_SPEED), бьёт первого героя
## на пути (SHURIKEN_DMG, отбрасывает). Взмах героя рядом со звёздочкой отражает её
## обратно — летит в бросившего и расколдовывает его сразу.
## Тени и ниндзя не дружат (ADR-024): тень на пути звёздочки ниндзя получает
## SHURIKEN_SHADE_DMG и идёт разбираться с бросившим (_hit_shade).
## Воткнулась в стену или в землю — остаётся там предметом (ItemEntity.pin): её можно
## забрать и бросить самому (хотелка детей: «звёздочку, которую выкинул ниндзя, можно
## поднять и потом использовать»). Звёздочка героя (thrown_by) — золотая: героев не ранит,
## а врагов — на Balance.STAR_THROW_DMG; промахнулась — снова втыкается и ждёт, а не
## встретила стены — падает предметом (_fall).
## Считает хост; клиент рисует марионетку по строкам Msg.MOBS.

## Номера звёздочек для сети.
static var _next_id: int = 1

var vel: Vector2 = Vector2.ZERO
var life: float = Balance.SHURIKEN_LIFE
var reflected: bool = false
## Воткнулась в стену: сколько ещё видна, с (0 — летит). На хосте всегда 0: воткнувшаяся
## звёздочка сразу становится предметом (_stick). Поле и флаг строки сети остались —
## формат Msg.MOBS прежний.
var stuck: float = 0.0
var thrower: Node2D = null
## Кто отразил (ему — рыбки за расколдованного).
var hitter: Node2D = null
var net_puppet: bool = false
var net_id: int = 0
var _spin: float = 0.0
## Сколько раз звёздочка отскочила от резины.
var bounces: int = 0
## Звёздочку бросил герой: врагов ранит на Balance.STAR_THROW_DMG (тень, птицу, червя),
## ниндзя расколдуют две такие. hitter — кто бросил.
var thrown: bool = false


static func create(at: Vector2, v: Vector2, by: Node2D) -> Shuriken:
	var s: Shuriken = Shuriken.new()
	s.position = at
	s.vel = v
	s.thrower = by
	s.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	return s


## Звёздочка из лап героя hero: из точки at в сторону dir. Золотая, как отбитая, — по ней
## видно, что своя: героев не ранит. В мир её ставит вызывающий.
static func thrown_by(hero: Node2D, at: Vector2, dir: Vector2) -> Shuriken:
	var s: Shuriken = create(at, dir.normalized() * Balance.STAR_THROW_SPEED, null)
	s.thrown = true
	s.reflected = true
	s.hitter = hero
	s.life = Balance.STAR_THROW_LIFE
	return s


func _ready() -> void:
	add_to_group("shuriken")
	z_index = 6
	style = String(BiomeStyle.ninja(World.biome).get("star", "star"))


## Звёздочка клана биома (BiomeStyle.NINJA): стальная, снежинка, спора, камешек, огонёк, песчаная.
var style: String = "star"


## Основной цвет звёздочки стиля (и блеск на лапке ниндзя перед броском).
static func color_of(st: String) -> Color:
	match st:
		"snowflake":
			return Color("#E6FAFF")
		"spore":
			return Color("#B48CFF")
		"rock":
			return Color("#8E929C")
		"fire":
			return Color("#FF8A2A")
		"sand":
			return Color("#E0B868")
		"cone":
			return Color("#9A6A3E")
	return STEEL


func _physics_process(delta: float) -> void:
	_spin += delta * (0.0 if stuck > 0.0 else 18.0)
	if net_puppet:
		global_position += vel * delta
		queue_redraw()
		return
	if stuck > 0.0:
		stuck -= delta
		if stuck <= 0.0:
			queue_free()
		queue_redraw()
		return
	life -= delta
	if life <= 0.0:
		if thrown:
			_fall()
		queue_free()
		return
	var np: Vector2 = global_position + vel * delta
	if World.is_solid_cell(World.world_to_cell(np)):
		if _ricochet(np):
			queue_redraw()
			return
		_stick(np)
		return
	global_position = np
	if thrown:
		if _hit_foe():
			queue_free()
			return
	elif reflected:
		for n in get_tree().get_nodes_in_group("ninja"):
			if bool(n.get("alive")) and (n as Node2D).global_position.distance_to(global_position) < 13.0:
				n.take_damage(Balance.SHURIKEN_REFLECT_DMG, global_position - vel.normalized() * 40.0, hitter)
				queue_free()
				return
	else:
		if _hit_shade():
			queue_free()
			return
		var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
		for h in heroes:
			if h == null or not is_instance_valid(h) or bool(h.get("dead")):
				continue
			if h.has_method("net_targetable") and not h.net_targetable():
				continue
			var box: Rect2 = Player.box_of(h as Node2D).grow(2.0)
			if box.has_point(global_position):
				h.damage(Balance.SHURIKEN_DMG, vel.normalized() * Balance.SHURIKEN_KNOCK, "ninja")
				queue_free()
				return
	queue_redraw()


## Звёздочка героя пролетела мимо всего и стены не встретила (на поверхности — почти каждый
## бросок): падает обычным предметом, её можно подобрать. Раньше она просто исчезала, и дети
## спрашивали, почему брошенную звёздочку нельзя поднять. Звёздочка ниндзя, долетевшая до
## конца, гаснет, как раньше: иначе ниндзя засыпали бы мир даровыми звёздочками.
func _fall() -> void:
	var cell: Vector2i = World.world_to_cell(global_position)
	if cell.x < 0 or cell.y < 0 or cell.x >= World.W or cell.y >= World.H:
		return
	ItemEntity.drop(IDs.I.NINJA_STAR, 1, global_position)


## Воткнулась в клетку под точкой np: в стене остаётся звёздочка-предмет — её забирают и
## бросают сами (ItemEntity.pin; торчит Balance.STAR_STUCK_TIME секунд).
func _stick(np: Vector2) -> void:
	Sfx.play_at("place", global_position, -14.0, 2.2)
	ItemEntity.pin(IDs.I.NINJA_STAR, global_position + vel.normalized() * 3.0, World.world_to_cell(np))
	_tell_pick()
	queue_free()


## Кому уже сказали, что воткнувшуюся звёздочку можно забрать: id узла героя → когда
## (Game.game_time). Отметка из будущего — забег начался заново: говорим снова.
static var _pick_told: Dictionary = {}
## Героя ближе этого к воткнувшейся звёздочке зовём её забрать, px.
const PICK_TELL_DIST: float = 160.0
## Звёздочка ниндзя задевает тень ближе этого, px (звёздочка героя — 14: он целится сам).
const SHADE_HIT: float = 12.0
## Голова ниндзя выше его середины на столько px: отбитая, летя в неё, задевает его (13 px).
const HEAD_UP: float = 8.0


## Звёздочка воткнулась рядом с героем, у которого их ещё не было: одна строка, что её
## можно забрать и бросить самому. Один раз на героя — дальше он знает.
func _tell_pick() -> void:
	var hero: Node2D = CatMob.nearest_hero(global_position, PICK_TELL_DIST)
	if hero == null or not hero.has_method("tell"):
		return
	var inv = hero.get("inv")
	var key: int = hero.get_instance_id()
	if inv == null or inv.has_seen(IDs.I.NINJA_STAR):
		return
	if _pick_told.has(key) and Game.game_time >= float(_pick_told[key]):
		return
	if _pick_told.size() > 64:
		_pick_told.clear()
	_pick_told[key] = Game.game_time
	hero.tell("Звёздочка воткнулась рядом! Подойди — заберёшь её и бросишь снова.", Color(0.85, 0.78, 1.0))


## Звёздочка героя попала во врага: котик-ниндзя (чары трескаются, со второй — расколдован),
## тень, ночная птица, Большой червь. Большого Мура не трогает: он добрый, и обижать его
## издалека незачем. true — попала (звёздочка потрачена).
func _hit_foe() -> bool:
	var from: Vector2 = global_position - vel.normalized() * 40.0
	if hitter != null and is_instance_valid(hitter):
		from = hitter.global_position
	for n in get_tree().get_nodes_in_group("ninja"):
		if bool(n.get("alive")) and n.hit_test(global_position, 8.0):
			n.take_damage(Balance.STAR_THROW_DMG, from, hitter)
			return true
	for p in get_tree().get_nodes_in_group("phantom"):
		if bool(p.get("alive")) and (p as Node2D).global_position.distance_to(global_position) < 14.0:
			p.take_damage(Balance.STAR_THROW_DMG, from)
			return true
	for b in get_tree().get_nodes_in_group("bird"):
		if bool(b.get("alive")) and b.hit_test(global_position, 12.0):
			b.take_damage(Balance.STAR_THROW_DMG, from)
			return true
	for w in get_tree().get_nodes_in_group("worm"):
		if bool(w.get("alive")) and w.hit_test(global_position, 12.0):
			w.take_damage(Balance.STAR_THROW_DMG, from, hitter)
			return true
	return false


## Тени и ниндзя не дружат (ADR-024): звёздочка ниндзя встретила тень на пути. Тень ранена
## (рой рассыпается) и SHADE_GRUDGE секунд идёт к бросившему, а не к герою. Рассеялась —
## это не заслуга героя: ни счёта, ни рыбок. true — попала (звёздочка потрачена).
func _hit_shade() -> bool:
	for p in get_tree().get_nodes_in_group("phantom"):
		if not bool(p.get("alive")) or (p as Node2D).global_position.distance_to(global_position) >= SHADE_HIT:
			continue
		var from: Vector2 = global_position - vel.normalized() * 40.0
		if thrower != null and is_instance_valid(thrower):
			from = thrower.global_position
		p.take_damage(Balance.SHURIKEN_SHADE_DMG, from, true)
		if bool(p.get("alive")):
			p.grudge(Balance.SHADE_GRUDGE, from)
		Sfx.play_at("hit", global_position, -12.0, 1.8)
		if Net.is_host():
			NetPlayers.send_sound(global_position, "hit", -12.0, 1.8)
		return true
	return false


## Резина звёздочку не держит: та отскакивает зеркально и летит дальше золотой — героев уже
## не ранит, а попав в ниндзя, расколдовывает его (docs/rubber.md). np — куда летела; false —
## не резина или отскоков уже RUBBER_STAR_BOUNCES.
func _ricochet(np: Vector2) -> bool:
	if bounces >= Balance.RUBBER_STAR_BOUNCES or not DB.tile_rubber(World.get_tile_v(World.world_to_cell(np))):
		return false
	var side_x: bool = World.is_solid_cell(World.world_to_cell(Vector2(np.x, global_position.y)))
	var side_y: bool = World.is_solid_cell(World.world_to_cell(Vector2(global_position.x, np.y)))
	if side_x or not side_y:
		vel.x = -vel.x
	if side_y or not side_x:
		vel.y = -vel.y
	bounces += 1
	reflected = true
	life = maxf(life, 1.5)
	Sfx.play_at("boing", global_position, -10.0, 1.5)
	if Net.is_host():
		NetPlayers.send_sound(global_position, "boing", -10.0, 1.5)
	return true


## Взмах героя by отразил звёздочку: обратно в бросившего, быстрее.
func reflect(by: Node2D) -> void:
	if reflected or stuck > 0.0:
		return
	reflected = true
	hitter = by
	life = 2.0
	var speed: float = Balance.SHURIKEN_SPEED * 1.4
	if thrower != null and is_instance_valid(thrower) and bool(thrower.get("alive")):
		vel = (_way_back(thrower.global_position) - global_position).normalized() * speed
	else:
		vel = -vel.normalized() * speed


## Куда летит отбитая: в середину бросившего at, а закрыта она бугром — ему в голову. Поверх бугра
## он и бросил: без этого отбитая втыкалась в бугор каждый раз, а герой оставался без ответа.
func _way_back(at: Vector2) -> Vector2:
	var head: Vector2 = at - Vector2(0.0, HEAD_UP)
	if World.first_solid_on_ray(global_position, at, false).x >= 0 \
			and World.first_solid_on_ray(global_position, head, false).x < 0:
		return head
	return at


func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "vel": vel, "reflected": reflected, "stuck": stuck > 0.0}


func net_apply(row: Dictionary) -> void:
	global_position = global_position.lerp(row["pos"], 0.6)
	vel = row["vel"]
	reflected = bool(row.get("reflected", false))
	stuck = 1.0 if bool(row.get("stuck", false)) else 0.0


# ------------------------------------------------------------------ РИСУНОК

const STEEL: Color = Color("#C8CED8")
const STEEL_D: Color = Color("#7A8290")
const OUT: Color = Color("#2A1E24")
const GOLD: Color = Color("#FFD84A")


## Звёздочка 7×7: «плюс» и «крестик» по очереди — крутится.
func _draw() -> void:
	_draw_parry_hint()
	var c: Color = GOLD if reflected else color_of(style)
	if not reflected and style != "star" and style != "sand":
		_draw_style(c)
		return
	var x_shape: bool = int(_spin) % 2 == 1
	var pts: Array = [Vector2(0, -3), Vector2(0, 3), Vector2(-3, 0), Vector2(3, 0)]
	if x_shape:
		pts = [Vector2(-2, -2), Vector2(2, 2), Vector2(-2, 2), Vector2(2, -2)]
	for p in pts:
		draw_rect(Rect2(p - Vector2(1, 1), Vector2(3, 3)), OUT)
	draw_rect(Rect2(-2, -2, 5, 5), OUT)
	for p in pts:
		draw_rect(Rect2(p, Vector2(1, 1)), c)
	draw_rect(Rect2(-1, -1, 3, 3), c)
	draw_rect(Rect2(0, 0, 1, 1), STEEL_D)


## Уголки «отбей сейчас»: звёздочка летит и уже в досягаемости своего героя — нажатие
## по ней (на телефоне — тап куда угодно по миру, TouchControls.star_target) отобьёт её
## в ниндзя. Мигают золотым и белым: видно и на небе, и ночью.
func _draw_parry_hint() -> void:
	if reflected or stuck > 0.0:
		return
	var me = Game.local_player
	if me == null or not is_instance_valid(me) or bool(me.get("dead")):
		return
	if (me as Node2D).global_position.distance_to(global_position) > Player.REACH:
		return
	var c: Color = GOLD if int(_spin * 0.5) % 2 == 0 else Color.WHITE
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var cx: float = sx * 6.0
			var cy: float = sy * 6.0
			draw_rect(Rect2(cx if sx < 0.0 else cx - 2.0, cy, 3.0, 1.0), c)
			draw_rect(Rect2(cx, cy if sy < 0.0 else cy - 2.0, 1.0, 3.0), c)


## Звёздочки других кланов: снежинка (шесть лучиков), спора (шарик с шипами и светом),
## камешек (неровный), огонёк (язычок с жёлтой серединкой). Вращение — сменой граней.
func _draw_style(c: Color) -> void:
	var turn: bool = int(_spin) % 2 == 1
	match style:
		"snowflake":
			# Снежинка: крестик и косой крестик — вращаясь, меняются местами.
			var line: Array = []
			var dots: Array = []
			for k in range(-3, 4):
				if turn:
					line.append(Vector2(k, k))
					line.append(Vector2(k, -k))
				else:
					line.append(Vector2(0, k))
					line.append(Vector2(k, 0))
			dots = [Vector2(-2, -2), Vector2(2, 2), Vector2(-2, 2), Vector2(2, -2)] if not turn \
					else [Vector2(0, -2), Vector2(0, 2), Vector2(-2, 0), Vector2(2, 0)]
			for p in line + dots:
				draw_rect(Rect2((p as Vector2) - Vector2(1, 1), Vector2(3, 3)), Color("#4A90E8"))
			for p in line + dots:
				draw_rect(Rect2(p, Vector2(1, 1)), c)
			draw_rect(Rect2(0, 0, 1, 1), Color.WHITE)
		"spore":
			draw_rect(Rect2(-2, -2, 5, 5), OUT)
			draw_rect(Rect2(-1, -1, 3, 3), c)
			var tips: Array = [Vector2(0, -3), Vector2(0, 3), Vector2(-3, 0), Vector2(3, 0)] if not turn \
					else [Vector2(-2, -2), Vector2(2, 2), Vector2(-2, 2), Vector2(2, -2)]
			for p in tips:
				draw_rect(Rect2(p, Vector2(1, 1)), Color("#B5FF6A"))
		"rock":
			draw_rect(Rect2(-2, -2, 5, 4), OUT)
			draw_rect(Rect2(-1, -3, 3, 1), OUT)
			draw_rect(Rect2(-1, -1, 3, 2), c)
			draw_rect(Rect2(-1, -2, 2, 1), c.lightened(0.25))
			draw_rect(Rect2(1, 0, 1, 1), c.darkened(0.3))
		"cone":
			# Шишка клана Хвои (Ёлочный лес, #1245): бурый овал с чешуйками, вращаясь — то стоя,
			# то лёжа.
			var sz: Vector2 = Vector2(3, 5) if not turn else Vector2(5, 3)
			draw_rect(Rect2(-sz * 0.5 - Vector2(1, 1), sz + Vector2(2, 2)).abs(), OUT)
			draw_rect(Rect2(-sz * 0.5, sz).abs(), c)
			for p in ([Vector2(-1, -1), Vector2(0, 1)] if not turn else [Vector2(-1, -1), Vector2(1, 0)]):
				draw_rect(Rect2(p, Vector2(1, 1)), c.lightened(0.35))
		"fire":
			var lick: float = -1.0 if turn else 0.0
			draw_rect(Rect2(-2, -2, 5, 5), Color("#7A2418"))
			draw_rect(Rect2(-1 + lick, -3, 1, 1), c)
			draw_rect(Rect2(-1, -1, 3, 3), c)
			draw_rect(Rect2(0, 0, 1, 1), Color("#FFE27A"))
