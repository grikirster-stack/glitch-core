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
## Дом, дерево и скала птице не помеха (ADR-025, § 13): раз в LOOK_GAP с она
## осматривается (_look). Под навесом сжимает круг до места, откуда видно котика,
## стену облетает по клеткам (World.astar), ныряет, только когда видит его. Закрылся
## в доме или ушёл в пещеру — стая кружит над крышей и ждёт.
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
## Голова котика от его центра, px: её птица ищет глазами.
const HEAD: Vector2 = Vector2(0.0, -8.0)
## Раз в столько секунд птица осматривается (_look).
const LOOK_GAP: float = 0.2
## Шаг проверки «пролечу ли по прямой», px: тело птицы шире.
const LOOK_STEP: float = 8.0
## Найденная дорога в обход стен служит столько секунд, потом ищется заново.
const WAY_GAP: float = 0.6
## На столько клеток вперёд по дороге птица смотрит, срезая углы.
const WAY_AHEAD: int = 12
## Дорога длиннее прямой больше чем на столько клеток — котик закрыт.
const WAY_EXTRA: int = 48
## Дороги к котику нет — снова искать её через столько секунд. Неудачный поиск из дома
## над большой шахтой стоит до 4,4 мс (замер 22.12).
const SHUT_GAP: float = 4.0
## Крышу над котиком ищем не выше стольких клеток.
const ROOF_LOOK: int = 40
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
## Осмотр (_look): когда следующий, видит ли птица котика, ждёт ли над крышей, заперта ли сама.
var _look_t: float = 0.0
var _sees: bool = false
var _waits: bool = false
var _caged: bool = false
## Столько секунд птица не ищет дорогу к закрытому котику (SHUT_GAP).
var _shut_t: float = 0.0
## Круг (_set_ring): высота, центр и какая доля радиуса свободна (1 — весь).
var _ring_y: float = 0.0
var _hub: Vector2 = Vector2.ZERO
var _reach: float = 1.0
## Облёт стены: точка, к которой лететь сейчас (INF — прямо на круг), и дорога от цели к птице.
var _via: Vector2 = Vector2.INF
var _way: Array[Vector2i] = []
var _way_i: int = -1
var _way_goal: Vector2i = Vector2i(-1, -1)
var _way_t: float = 0.0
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


## Появление и перелёт к герою могут прийтись на склон или небесный остров. Под землёй
## (в пещере склона) птица не появляется: сначала — над поверхность, потом — где свободно.
static func clear_spawn_position(at: Vector2) -> Vector2:
	var half: Vector2 = SIZE * 0.5
	at.x = clampf(at.x, half.x, World.W * World.TILE - half.x)
	if not World.surface.is_empty():
		at.y = minf(at.y, (float(World.surface[_cell(at).x]) - 0.5) * World.TILE)
	while not _fits(at):
		at.y -= World.TILE
	return at


## Помещается ли птица в точке p (твёрдость — как у фантомов: шлюз ей стена и открытым).
static func _fits(p: Vector2) -> bool:
	return not World.rect_solid(Rect2(p - SIZE * 0.5, SIZE), true)


## Какую долю отрезка a → b птица пролетит по прямой, не задев стен (1 — весь).
static func _free_part(a: Vector2, b: Vector2) -> float:
	var steps: int = maxi(1, ceili(a.distance_to(b) / LOOK_STEP))
	for i in range(1, steps + 1):
		if not _fits(a.lerp(b, float(i) / float(steps))):
			return float(i - 1) / float(steps)
	return 1.0


static func _cell(p: Vector2) -> Vector2i:
	return World.world_to_cell(p).clamp(Vector2i.ZERO, Vector2i(World.W - 1, World.H - 1))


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
	_look_t -= delta
	_way_t -= delta
	_shut_t -= delta
	if _look_t <= 0.0 and _circling():
		_look()
	var aim: Vector2 = _aim(delta)
	var speed: float = Balance.BIRD_SPEED
	if state == St.SWOOP or state == St.FLEE:
		speed = Balance.BIRD_SWOOP_SPEED
	var want: Vector2 = (aim - global_position).limit_length(1.0) * speed
	if _circling() and _via != Vector2.INF:
		# Облёт стены: точно по дороге, у поворота медленнее; долетела — смотрит дальше.
		want = ((aim - global_position) * 6.0).limit_length(speed)
		if global_position.distance_to(_via) < 8.0:
			_look_t = 0.0
	else:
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
	if _circling() and not _caged:
		# Дорога известна: задела стену — скользит вдоль неё.
		if res["hit_x"]:
			vel.x = 0.0
		if res["hit_y"]:
			vel.y = 0.0
	elif res["hit_x"] or res["hit_y"]:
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
			return _circle_aim()
	# Круг: ведущая точка бежит по эллипсу над героем.
	_orbit_phase += delta * Balance.BIRD_SPEED / maxf(_orbit_r, 60.0)
	if global_position.distance_to(_anchor) > LEASH:
		global_position = clear_spawn_position(_anchor + Vector2(float(facing) * 420.0, -_alt * World.TILE))
		_look_t = 0.0
	_swoop_in -= delta
	# Пора нырять. Котика не видно (стена между ними) — нырнёт, как увидит; закрылся или
	# ушёл в пещеру — ждёт над крышей до следующего раза.
	if _swoop_in <= 0.0 and (_sees or _waits):
		_swoop_in = Balance.BIRD_SWOOP_GAP * rng.randf_range(0.6, 1.4)
		if _sees:
			var head: Vector2 = _anchor + HEAD
			_swoop_at = _anchor + Vector2(rng.randf_range(-24.0, 24.0), -18.0)
			_swoop_at = head.lerp(_swoop_at, _free_part(head, _swoop_at))
			_set_state(St.SWOOP)
			return _swoop_at
	return _circle_aim()


## Кружит (или набирает высоту после нырка) — только тогда птица осматривается.
func _circling() -> bool:
	return state == St.CIRCLE or state == St.CLIMB


## Ведущая точка круга — или место, откуда к ней открыта дорога.
func _circle_aim() -> Vector2:
	return _circle_point() if _via == Vector2.INF else _via


func _circle_point() -> Vector2:
	return _ring_point() if _reach >= 1.0 else _hub.lerp(_ring_point(), _reach)


## Ведущая точка полного круга, без стен.
func _ring_point() -> Vector2:
	return Vector2(_anchor.x + cos(_orbit_phase) * _orbit_r,
			_ring_y + sin(_orbit_phase * 2.0) * 18.0)


# ------------------------------------------------------------ СТЕНЫ И НАВЕСЫ

## Осмотреться: видно ли котика, где кружить и как туда долететь. В чистом поле круг —
## высоко над котиком, полёт — по прямой.
func _look() -> void:
	# У каждой птицы свой шаг: осмотры стаи не приходятся на один кадр.
	_look_t = LOOK_GAP * (0.75 + 0.5 * fposmod(_orbit_r, 1.0))
	var head: Vector2 = _anchor + HEAD
	var outside: bool = _hero_under_sky(_anchor) and _fits(head)
	_sees = outside and _free_part(global_position, head) >= 1.0
	if _caged and not _sees and _shut_t > 0.0:
		return
	if _sees or (outside and _shut_t <= 0.0):
		_set_ring(head, minf(_surface_y(_anchor.x), _anchor.y) - _alt * World.TILE)
		if _find_way(head, _caged):
			_waits = false
			_caged = false
			return
		_shut_t = SHUT_GAP
	# В пещеру и в закрытый дом птица не полезет: кружит над крышей.
	_waits = true
	var roof: float = _roof_y(_anchor)
	var over: Vector2 = clear_spawn_position(Vector2(_anchor.x, roof - 0.5 * World.TILE))
	_set_ring(over, roof - _alt * World.TILE)
	_caged = not _find_way(over, true)
	if _caged:
		_shut_t = SHUT_GAP


## Круг над точкой focus на высоте ring_y. Низкий потолок — центр прижат к нему, стена
## сбоку — круг уже: ведущая точка всегда видна из центра.
func _set_ring(focus: Vector2, ring_y: float) -> void:
	_ring_y = ring_y
	var over: Vector2 = Vector2(focus.x, ring_y)
	_hub = focus.lerp(over, _free_part(focus, over))
	var ring: Vector2 = _ring_point()
	_reach = _free_part(_hub, ring)
	if _reach < 1.0:
		# Из-под навеса дальше видно от самого котика: проём сбоку, край карниза.
		var low: float = _free_part(focus, ring)
		if low * focus.distance_to(ring) > _reach * _hub.distance_to(ring):
			_hub = focus
			_reach = low


## Куда лететь, чтобы попасть на круг у точки focus: прямо (_via пуст), к его центру, к самой
## focus или в обход стен. from_bird — с какой стороны искать обход (_search_way).
## false — дороги нет.
func _find_way(focus: Vector2, from_bird: bool) -> bool:
	_via = Vector2.INF
	if _free_part(global_position, _circle_point()) >= 1.0:
		return true
	for stop: Vector2 in [_hub, focus]:
		if _free_part(global_position, stop) >= 1.0:
			_via = stop
			return true
	var goal: Vector2i = _cell(focus)
	if _way_t > 0.0 and _way_goal == goal:
		_via = _way_ahead()
	if _via == Vector2.INF:
		_search_way(goal, from_bird)
		_via = _way_ahead()
	return _via != Vector2.INF


## Дорога в обход стен, от цели goal к птице. Поиск идёт с той стороны, которая может быть
## закрыта (котик в доме, птица в ловушке): тогда «дороги нет» — это обход комнаты, а не
## всего неба.
func _search_way(goal: Vector2i, from_bird: bool) -> void:
	_way_t = WAY_GAP
	_way_goal = goal
	_way = []
	if World.astar != null:
		var me: Vector2i = _cell(global_position)
		if from_bird:
			_way = World.astar.get_id_path(me, goal)
			_way.reverse()
		else:
			_way = World.astar.get_id_path(goal, me)
		if _way.size() > maxi(absi(goal.x - me.x), absi(goal.y - me.y)) + WAY_EXTRA:
			_way = []
	_way_i = _way.size() - 1


## Самая близкая к цели клетка дороги, до которой открыта прямая, px (INF — такой нет).
func _way_ahead() -> Vector2:
	for i in range(maxi(0, _way_i - WAY_AHEAD), _way_i + 1):
		var at: Vector2 = World.cell_to_world(_way[i])
		if _free_part(global_position, at) >= 1.0:
			_way_i = i
			return at
	return Vector2.INF


## Верх крыши над точкой p, px: дом, скала или крона, пока над ними не откроется небо, где
## стае есть место кружить. Крыши нет — сама точка (или поверхность над пещерой).
func _roof_y(p: Vector2) -> float:
	var base: float = minf(p.y, _surface_y(p.x))
	var from: Vector2i = _cell(Vector2(p.x, base))
	var top: int = -1
	for y in range(from.y, maxi(-1, from.y - ROOF_LOOK), -1):
		if World.is_phantom_solid_cell(Vector2i(from.x, y)):
			top = y
		elif top >= 0 and float(top - y) > Balance.BIRD_ALT_MAX + 2.0:
			break
	return base if top < 0 else float(top * World.TILE)


func _set_state(s: int) -> void:
	state = s
	_state_t = 0.0
	_look_t = 0.0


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
