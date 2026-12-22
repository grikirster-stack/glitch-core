class_name Bird
extends Node2D
## Ночная птица. Прилетает стаей не каждую ночь (Balance.BIRD_NIGHT_CHANCE — бросок
## на ночь в Game._tick_birds), кружит над поверхностью у ближайшего героя и время
## от времени ныряет к нему — тут её и сбивают взмахом (ЛКМ / тап). Не фантом:
## не бьёт, турели, сирена и кот её не трогают, в счёт ночи не идёт. Со сбитой
## птицы падает перо (Balance.BIRD_FEATHERS; взмахнул им — и сам двадцать секунд
## птичка, ADR-025), а иногда и элитры (Balance.BIRD_DROP_ELYTRA). На рассвете стая
## улетает вверх.
##
## Хост считает ИИ на своём ГСЧ птицы: общий randf() не трогаем, иначе сдвинулись
## бы фантомы и балансные сценарии. Клиент рисует марионетку по строкам Msg.BIRDS.

const SIZE: Vector2 = Vector2(10.0, 6.0)
## Дальше от всех героев — птица перелетает к ближайшему, px.
const LEASH: float = 900.0
## Нырок длится не дольше, с; после него — набор высоты.
const SWOOP_MAX: float = 2.2
## На рассвете птица исчезает, поднявшись так высоко над поверхностью, клеток.
const LEAVE_ALT: float = 22.0
## Утром упёрлась в навес дольше этого, с, — дальше летит сквозь него.
const LEAVE_STUCK: float = 0.6
## Подсветка удара, с.
const HURT_TIME: float = 0.25
## Сколько физических кадров хост помнит путь птицы: взмах героя клиента целится в
## марионетку, а она отстаёт от хостовой птицы на пинг и сглаживание (до ~0,4 с).
const TRAIL_N: int = 24
## Сбил птицу — упало перо: как им взмахнуть — словами устройства того, кто сбил.
const FEATHER_DROP: String = "С птицы упало перо! Возьми его в лапу и взмахни правой кнопкой мыши — полетишь."   # i18n: таблица
const FEATHER_DROP_TOUCH: String = "С птицы упало перо! Возьми его в лапу и тапни в режиме «строить» — полетишь."   # i18n: таблица
## Второе и следующие перья: как взмахнуть, герой уже слышал (Player.feather_told).
const FEATHER_DROP_SHORT: String = "С птицы упало перо!"   # i18n: таблица
const ELYTRA_DROP: String = "С птицы упали элитры!"   # i18n: таблица
## Поймал сачком (#1210, ADR-025 § 11): птицу рассмотрели и отпустили — она оставила перо.
const NET_CAUGHT: String = "В сачке — %s! Посмотрели и отпустили: на память осталось перо."   # i18n: таблица
## Первое перо из сачка: как им взмахнуть — словами устройства того, кто поймал.
const NET_FEATHER_HOW: String = "Возьми перо в лапу и взмахни правой кнопкой мыши — полетишь."   # i18n: таблица
const NET_FEATHER_HOW_TOUCH: String = "Возьми перо в лапу и тапни в режиме «строить» — полетишь."   # i18n: таблица

enum St { CIRCLE, SWOOP, CLIMB, FLEE, LEAVE }

## Номера птиц для сети (u16, 0 — не объявлена).
static var _next_id: int = 1

var state: int = St.CIRCLE
var alive: bool = true
## Поймана сачком и отпущена (catch): улетает вверх, как на рассвете; ни поймать, ни сбить её
## больше нельзя. В строках сети она есть, пока не улетела, — клиент видит, как она уходит.
var freed: bool = false
var hp: float = Balance.BIRD_HP
var vel: Vector2 = Vector2.ZERO
var facing: int = 1
## Фаза взмаха крыльев (рисунок).
var flap: float = 0.0
var hurt_t: float = 0.0
var net_puppet: bool = false
var net_id: int = 0
## Птица края (BiomeStyle.BIRDS): снежная сова в Снегу, грибной мотылёк в Грибном лесу…
var look: Dictionary = {}
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _orbit_phase: float = 0.0
var _orbit_r: float = 160.0
var _alt: float = 6.0
var _swoop_in: float = 0.0
var _state_t: float = 0.0
var _anchor: Vector2 = Vector2.ZERO
var _anchor_t: float = 0.0
var _swoop_at: Vector2 = Vector2.ZERO
## Сколько секунд утром птица упирается в навес (LEAVE_STUCK).
var _leave_block: float = 0.0
## Марионетка: куда тянуться (последняя строка сети).
var _net_target: Vector2 = Vector2.ZERO
## Хост: последние TRAIL_N точек пути (старые — в начале).
var _trail: PackedVector2Array = PackedVector2Array()
var _glow: Node2D = null


## Птица ещё не в дереве: позицию ставит вызывающий, до add_child.
static func create(at: Vector2, seed: int) -> Bird:
	var b: Bird = Bird.new()
	b.position = at
	b.rng.seed = seed
	b.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	b._orbit_phase = b.rng.randf() * TAU
	b._orbit_r = b.rng.randf_range(110.0, 240.0)
	b._alt = b.rng.randf_range(Balance.BIRD_ALT_MIN, Balance.BIRD_ALT_MAX)
	b._swoop_in = b.rng.randf_range(2.0, Balance.BIRD_SWOOP_GAP)
	b.flap = b.rng.randf() * TAU
	return b


## Появление и перелёт к герою могут прийтись на склон или небесный остров.
static func clear_spawn_position(at: Vector2) -> Vector2:
	var half: Vector2 = SIZE * 0.5
	at.x = clampf(at.x, half.x, World.W * World.TILE - half.x)
	while World.rect_solid(Rect2(at - half, SIZE), true):
		at.y -= World.TILE
	return at


func _ready() -> void:
	add_to_group("bird")
	z_index = 6
	look = BiomeStyle.bird(World.biome)
	_net_target = global_position
	_glow = Node2D.new()
	_glow.name = "Glow"
	_glow.z_as_relative = false
	_glow.z_index = 6
	_glow.draw.connect(_paint_glow)
	add_child(_glow)


func _physics_process(delta: float) -> void:
	if not alive:
		return
	hurt_t = maxf(0.0, hurt_t - delta)
	if net_puppet:
		flap += delta * 10.0
		global_position = global_position.lerp(_net_target, minf(1.0, delta * 12.0))
		return
	_state_t += delta
	_trail.append(global_position)
	if _trail.size() > TRAIL_N:
		_trail.remove_at(0)
	flap += delta * (15.0 if state == St.SWOOP or state == St.FLEE else 9.0)
	if state != St.LEAVE and not Game.is_night():
		_set_state(St.LEAVE)
	_anchor_t -= delta
	if _anchor_t <= 0.0:
		_anchor_t = 1.0
		_anchor = _nearest_hero_pos()
	var aim: Vector2 = _aim(delta)
	var speed: float = Balance.BIRD_SPEED
	if state == St.SWOOP or state == St.FLEE:
		speed = Balance.BIRD_SWOOP_SPEED
	var want: Vector2 = (aim - global_position).limit_length(1.0) * speed
	if (aim - global_position).length() < 6.0:
		want = Vector2.ZERO
	want.y += sin(flap * 0.5) * 14.0
	vel = vel.move_toward(want, 520.0 * delta)
	# Утром, застряв под навесом (днище небесного островка, нависшая скала) дольше
	# LEAVE_STUCK, птица улетает сквозь него: стая обязана покинуть мир до полудня.
	if state == St.LEAVE and _leave_block >= LEAVE_STUCK:
		global_position += vel * delta
		if global_position.y < _surface_y(global_position.x) - LEAVE_ALT * World.TILE:
			alive = false
			queue_free()
		return
	var res: Dictionary = World.move_body(global_position, vel * delta, SIZE, true)
	global_position = res["position"]
	if state == St.LEAVE and (res["hit_x"] or res["hit_y"]):
		_leave_block += delta
	if res["hit_x"] or res["hit_y"]:
		if res["hit_y"] and vel.y < 0.0:
			# Потолок над головой (днище небесного островка, нависшая скала): вверх не
			# пробиться — в сторону, пока не выйдет из-под навеса. Раньше птица билась
			# вверх и висела под островком до утра и после.
			vel = Vector2(float(facing) * Balance.BIRD_SPEED * 1.5, 0.0)
		else:
			# Упёрлась в склон или дерево: вверх, нырок сорван.
			vel.y = -Balance.BIRD_SPEED
		if res["hit_x"]:
			facing = -facing
		if state == St.SWOOP:
			_set_state(St.CLIMB)
	if vel.x < -6.0:
		facing = -1
	elif vel.x > 6.0:
		facing = 1
	if state == St.LEAVE and global_position.y < _surface_y(global_position.x) - LEAVE_ALT * World.TILE:
		alive = false
		queue_free()


## Точка, к которой птица летит в этом кадре.
func _aim(delta: float) -> Vector2:
	match state:
		St.LEAVE:
			return global_position + Vector2(float(facing) * 60.0, -200.0)
		St.FLEE:
			if _state_t > 1.4:
				_set_state(St.CIRCLE)
			return global_position + Vector2(float(facing) * 80.0, -120.0)
		St.SWOOP:
			if _state_t > SWOOP_MAX or global_position.distance_to(_swoop_at) < 10.0:
				_set_state(St.CLIMB)
			return _swoop_at
		St.CLIMB:
			if _state_t > 1.6:
				_set_state(St.CIRCLE)
			return _circle_point()
	# Круг: ведущая точка бежит по эллипсу над героем.
	_orbit_phase += delta * Balance.BIRD_SPEED / maxf(_orbit_r, 60.0)
	if global_position.distance_to(_anchor) > LEASH:
		global_position = clear_spawn_position(_anchor + Vector2(float(facing) * 420.0, -_alt * World.TILE))
	_swoop_in -= delta
	if _swoop_in <= 0.0:
		_swoop_in = Balance.BIRD_SWOOP_GAP * rng.randf_range(0.6, 1.4)
		# Ныряет, только если герой под открытым небом — в пещеру птица не полезет.
		if _hero_under_sky(_anchor):
			_swoop_at = _anchor + Vector2(rng.randf_range(-24.0, 24.0), -18.0)
			_set_state(St.SWOOP)
			return _swoop_at
	return _circle_point()


func _circle_point() -> Vector2:
	var sy: float = _surface_y(_anchor.x)
	var base_y: float = minf(sy, _anchor.y) - _alt * World.TILE
	return Vector2(_anchor.x + cos(_orbit_phase) * _orbit_r,
			base_y + sin(_orbit_phase * 2.0) * 18.0)


func _set_state(s: int) -> void:
	state = s
	_state_t = 0.0


## Верх поверхности в столбце x, мировые px (нет данных — сам герой).
func _surface_y(x: float) -> float:
	var cx: int = clampi(int(floor(x / World.TILE)), 0, maxi(0, World.surface.size() - 1))
	if World.surface.is_empty():
		return _anchor.y
	return float(World.surface[cx] * World.TILE)


func _hero_under_sky(p: Vector2) -> bool:
	return p.y <= _surface_y(p.x) + 2.0 * World.TILE


## Герой, который ударил (ближайший к точке удара).
func _nearest_hero_node(at: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d: float = INF
	var heroes: Array = Game.players
	if heroes.is_empty() and Game.local_player != null:
		heroes = [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h):
			continue
		var d: float = (h as Node2D).global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = h
	return best


func _nearest_hero_pos() -> Vector2:
	var best: Vector2 = _anchor if _anchor != Vector2.ZERO else global_position
	var best_d: float = INF
	var heroes: Array = Game.players
	if heroes.is_empty() and Game.local_player != null:
		heroes = [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or bool(h.get("dead")):
			continue
		var d: float = global_position.distance_squared_to(h.global_position)
		if d < best_d:
			best_d = d
			best = h.global_position
	return best


## Попал ли взмах в точку p: ближе r к птице. lagged — взмах героя клиента: годится и
## точка пути за последние TRAIL_N кадров (он видел птицу там).
func hit_test(p: Vector2, r: float, lagged: bool = false) -> bool:
	if freed:
		return false
	if global_position.distance_to(p) < r:
		return true
	if lagged:
		for q in _trail:
			if q.distance_to(p) < r:
				return true
	return false


## Удар героя. Со сбитой птицы падает перо, а с шансом — ещё и элитры (свой ГСЧ птицы).
func take_damage(amount: float, from: Vector2) -> void:
	if not alive or net_puppet or freed:
		return
	hp -= amount
	hurt_t = HURT_TIME
	if hp > 0.0:
		facing = 1 if global_position.x >= from.x else -1
		_set_state(St.FLEE)
		return
	alive = false
	Sfx.play_at("hit", global_position, -4.0, 1.7)
	var hero: Node2D = _nearest_hero_node(from)
	Game.give_fish(hero, Game.FISH_BIRD, "", 0, "bird")
	var player: Player = hero as Player
	var said: String = FEATHER_DROP_SHORT
	if player != null and not player.feather_told:
		said = FEATHER_DROP_TOUCH if player.uses_touch() else FEATHER_DROP
	if rng.randf() < Balance.BIRD_DROP_ELYTRA:
		ItemEntity.drop(IDs.I.ELYTRA, 1, global_position)
		said = ELYTRA_DROP
	# Перо — с каждой птицы (ADR-025): сбивать её есть зачем и тому, у кого элитры уже есть.
	if Balance.BIRD_FEATHERS > 0:
		ItemEntity.drop(IDs.I.FEATHER, Balance.BIRD_FEATHERS, global_position)
		if player != null and said != ELYTRA_DROP:
			player.feather_told = true
	elif said != ELYTRA_DROP:
		said = ""
	# Тому, кто сбил: у героя клиента тост приходит ему, а не хосту.
	if said != "":
		if hero != null and is_instance_valid(hero) and hero.has_method("tell"):
			hero.tell(said, Color(0.85, 0.78, 1.0))   # ключ: переводит сток у того, кто видит
		else:
			Game.notify(said, Color(0.85, 0.78, 1.0))
	queue_free()


## Поймана сачком героя hero (#1210, ADR-025 § 11): её рассмотрели и отпустили. Награда — как
## у сбитой (рыбка и перо, Balance.BIRD_FEATHERS), только без элитр: их приносит удача сбитой
## птицы или рецепт из перьев. Птица улетает вверх (St.LEAVE) и больше не ловится. Запись в
## птичий альбом — у героя (Player.bird_caught): альбом лежит в профиле того, кто поймал.
## true — поймана (считает хост).
func catch(hero: Node2D) -> bool:
	if not alive or net_puppet or freed:
		return false
	freed = true
	hurt_t = 0.0
	_set_state(St.LEAVE)
	_leave_block = LEAVE_STUCK   # летит сквозь навес: отпущенная не застревает
	Sfx.play_at("pickup", global_position, -4.0, 1.5)
	Game.give_fish(hero, Game.FISH_BIRD, "", 0, "bird")
	if Balance.BIRD_FEATHERS > 0:
		ItemEntity.drop(IDs.I.FEATHER, Balance.BIRD_FEATHERS, global_position)
	var name: String = String(BirdAlbum.NAMES.get(World.biome, BirdAlbum.NAMES["meadow"]))
	var said: String = Tr.pack(NET_CAUGHT, [Tr.word(name)])
	var player: Player = hero as Player
	if player != null and not player.feather_told and Balance.BIRD_FEATHERS > 0:
		# Первое перо: как им взмахнуть — словами устройства того, кто поймал.
		said = Tr.join([said, Tr.word(NET_FEATHER_HOW_TOUCH if player.uses_touch() else NET_FEATHER_HOW)], " ")
		player.feather_told = true
	if hero != null and is_instance_valid(hero) and hero.has_method("tell"):
		hero.tell(said, Color(0.85, 0.78, 1.0))
	else:
		Game.notify(said, Color(0.85, 0.78, 1.0))
	if player != null:
		player.bird_caught()
	return true


# ------------------------------------------------------------------ СЕТЬ

## Строка Msg.BIRDS.
func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "facing_left": facing < 0,
			"swoop": state == St.SWOOP, "hurt": hurt_t > 0.0}


## Марионетка: строка с хоста.
func net_apply(row: Dictionary) -> void:
	_net_target = row["pos"]
	facing = -1 if bool(row.get("facing_left", false)) else 1
	if bool(row.get("hurt", false)):
		hurt_t = HURT_TIME
	state = St.SWOOP if bool(row.get("swoop", false)) else St.CIRCLE


# ------------------------------------------------------------------ РИСУНОК

const BODY: Color = Color(0.86, 0.84, 0.96)
const WING_TIP: Color = Color(0.55, 0.95, 0.92)
const EDGE: Color = Color(0.20, 0.16, 0.30)
const EYE: Color = Color(1.0, 0.85, 0.40)


func _process(_delta: float) -> void:
	_sync_glow()
	queue_redraw()
	if _glow != null:
		_glow.queue_redraw()


## Ночью мир темнеет (CanvasModulate): птица на материале эмиссии, как кот.
func _sync_glow() -> void:
	if _glow == null or _glow.material != null:
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var em: Node = tree.get_first_node_in_group("emission")
	if em != null and em.get("glow_material") != null:
		_glow.material = em.glow_material


func _paint_glow() -> void:
	_paint(_glow)


func _draw() -> void:
	if _glow != null and _glow.material != null:
		return
	_paint(self)


func _paint(c: CanvasItem) -> void:
	paint(c, look, flap, facing, hurt_t > 0.0, state == St.SWOOP)


## Птица лицом вправо: тельце 6×3, крылья — «галочка», машут вверх-вниз. style — цвета
## и приметы птицы края (BiomeStyle.BIRDS); swoop — крылья прижаты, нырок. zoom и at —
## для героя-птички (перо ночной птицы, ADR-025): она вдвое крупнее и рисуется чуть выше
## середины котика. Пиксели остаются пикселями: zoom — целое число.
static func paint(c: CanvasItem, style: Dictionary, wing: float, dir: int, hurt: bool, swoop: bool,
		zoom: float = 1.0, at: Vector2 = Vector2.ZERO) -> void:
	var flip: float = -1.0 if dir < 0 else 1.0
	c.draw_set_transform(at, 0.0, Vector2(flip * zoom, zoom))
	var body0: Color = style.get("body", BODY)
	var edge: Color = style.get("edge", EDGE)
	var tip: Color = style.get("tip", WING_TIP)
	var body: Color = Color(1.0, 0.55, 0.55) if hurt else body0
	var w: float = roundf(sin(wing) * 4.0)
	if swoop:
		w = 3.0   # крылья прижаты — нырок
	var tip_l: Vector2 = Vector2(-7.0, -1.0 - w)
	var tip_r: Vector2 = Vector2(5.0, -1.0 - w)
	c.draw_line(Vector2(-1.0, 0.0), tip_l, edge, 3.0)
	c.draw_line(Vector2(1.0, 0.0), tip_r, edge, 3.0)
	c.draw_line(Vector2(-1.0, 0.0), tip_l, body, 1.0)
	c.draw_line(Vector2(1.0, 0.0), tip_r, body, 1.0)
	c.draw_rect(Rect2(tip_l - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), tip)
	c.draw_rect(Rect2(tip_r - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), tip)
	c.draw_rect(Rect2(-3.0, -1.0, 7.0, 3.0).grow(1.0), edge)
	c.draw_rect(Rect2(-3.0, -1.0, 7.0, 3.0), body)
	c.draw_rect(Rect2(4.0, -1.0, 2.0, 2.0), body)
	c.draw_rect(Rect2(5.0, -1.0, 1.0, 1.0), style.get("eye", EYE))
	c.draw_rect(Rect2(6.0, 0.0, 1.0, 1.0), style.get("beak", Color(1.0, 0.7, 0.3)))
	if style.get("tufts", false):   # сова: ушки-пёрышки
		c.draw_rect(Rect2(4.0, -3.0, 1.0, 2.0), edge)
		c.draw_rect(Rect2(3.0, -2.0, 1.0, 1.0), body)
	if style.get("horns", false):   # огнептица: хохолок-пламя
		c.draw_rect(Rect2(4.0, -3.0, 1.0, 2.0), tip)
		c.draw_rect(Rect2(3.0, -4.0, 1.0, 2.0), body)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
