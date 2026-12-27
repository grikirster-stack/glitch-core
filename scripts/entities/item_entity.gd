class_name ItemEntity
extends Node2D
## Лежащий на земле предмет: притягивается к игроку, может попасть на конвейер.
##
## Уборка и стоимость (issue #7):
##  * ссылка на игрока одна на все предметы (static) и ищется по группе, только
##    когда протухла, — а не 200 поисков по группе в каждом физическом кадре;
##  * слияние: упавший предмет вливается в такой же предмет, уже лежащий в
##    соседних клетках (MERGE_CELLS), — кучка из 50 камней = один узел со
##    счётчиком. Добыча не теряется: счётчик складывается, «возраст» берётся
##    у младшего — подбрасывая в кучку, игрок продлевает ей жизнь;
##  * срок жизни: несобранный предмет живёт LIFETIME (5 минут). За WARN_TIME
##    до конца он мигает, затем рассыпается облачком частиц. Предмет с
##    despawn = false живёт вечно: мешок с хотбаром после смерти и всё, что ждёт
##    хозяина (keep) — добыча, которая не влезла в полный рюкзак, и содержимое
##    снесённой постройки;
##  * перерисовка — только при смене счётчика (раньше — каждый кадр полёта).
##
## Пол под лежащей вещью выкопали или снесло взрывом — она падает дальше, вместе с кучкой и
## мешком погибшего (_check_floor). Раньше легла — и больше не смотрела под ноги: после динамита
## в воздухе висело до 25 вещей из 32, после атомной бомбы — 16 из 46, а мешок над своей же ямой
## было не достать.

## Срок жизни несобранного предмета, с.
const LIFETIME: float = 300.0
## За сколько секунд до исчезновения предмет начинает мигать.
const WARN_TIME: float = 30.0
## Радиус слияния в клетках (квадрат (2r+1)x(2r+1) вокруг клетки падения).
const MERGE_CELLS: int = 2
const MAGNET_DIST: float = 70.0
const PICKUP_DIST: float = 14.0
## Притяжение разгоняется: предмет трогается с места плавно и влетает в лапы быстро
## (px/с в начале и в конце, секунд разгона). 70 px пути — около 0,3 с (при ровных 340 px/с было 0,2).
const MAGNET_SPEED_FROM: float = 150.0
const MAGNET_SPEED_TO: float = 560.0
const MAGNET_RAMP: float = 0.3
## Пауза перед повторным притягиванием, если инвентарь полон, с.
const FULL_RETRY: float = 1.0
## Кучка, что ждёт хозяина (keep), лежит долго — может быть, всегда. Чтобы сотни таких кучек
## не съедали кадр, лежащая осматривается не каждый кадр физики, а раз в столько кадров:
## вернувшегося героя она замечает на долю секунды позже. Замер (tools, декабрь 2026): кадр
## лежащей кучки у хоста с пятью героями — 25 мкс, спящей — 3,7 мкс.
const KEEP_NAP: int = 10
## И больше стольких ждущих кучек в мире не бывает: сверх того самая старая снова живёт
## обычный срок (уборка, #7). Забытая добыча не копится без конца — тысяча лежащих кучек
## стоила бы серверу миллисекунд в каждом кадре.
const KEEP_MAX: int = 240
const KEEP_GROUP: StringName = &"item_kept"

## Общая ссылка на игрока (см. _get_player).
static var _player: Node2D = null
## Лежащие предметы: Vector3i(клетка.x, клетка.y, item_id) -> ItemEntity.
static var _ground: Dictionary = {}

var item_id: int = IDs.I.NONE
var count: int = 1
## Память вещи (ItemStack.dna, ADR-019 § 4.6): семечко, упавшее с дерева с ДНК, помнит её.
## Такая вещь лежит сама по себе — с обычными и чужими не сливается (_land).
var dna: int = 0
var vel: Vector2 = Vector2.ZERO
var grounded: bool = false
## Текущий пиксель покачивания (0 или ±1): чтобы не копить дробь в позиции.
var _bob: float = 0.0
var age: float = 0.0
var magnet: bool = false
## Сколько секунд предмет уже летит к герою (разгон притяжения).
var _magnet_t: float = 0.0
var pickup_delay: float = 0.45
## false — предмет не исчезает по сроку жизни.
var despawn: bool = true
## Мешок с хотбаром после смерти (ADR-001 § 4.8, #29): [[item_id, count], ...].
## Пустой — обычный предмет. Мешок ни с чем не сливается и подбирается целиком
## (что не влезло в инвентарь — остаётся в мешке).
var bag: Array = []

## Воткнувшийся предмет — звёздочка ниндзя в стене или в земле (docs/cats.md, хотелка
## детей): не падает и ни с чем не сливается, торчит Balance.STAR_STUCK_TIME секунд и
## рассыпается. Забирает её герой, подошедший ближе Balance.STAR_PICK_DIST: издалека она
## не притягивается — за ней надо сходить. Клетку, в которой она сидит (pin_cell),
## выкопали — падает и дальше живёт обычным предметом.
var pinned: bool = false
var pin_cell: Vector2i = Vector2i(-1, -1)
## Воткнувшиеся предметы мира по порядку (хост): их не больше Balance.STAR_STUCK_MAX —
## самый старый рассыпается раньше срока.
static var _pins: Array = []

## Выброшенная вещь (InvOps.drop, #948): бросившему она в лапы не идёт, пока он не отошёл от
## неё дальше Balance.DROP_LEAVE_CELLS клеток, — потом он снова обычный прохожий. Товарищ
## берёт её как раньше (бросок — «другу в лапы»). Здесь — номер узла бросившего героя; 0 —
## вещь не выброшена; DROPPED_ANY — кто бросил, неизвестно (вещь из сохранения; у клиента —
## любая выброшенная): ждём, пока рядом не останется никого.
var dropped_by: int = 0
const DROPPED_ANY: int = -1

## Вещь ждёт хозяина (ADR-018, § 3.5, #969): uid игрока, чья постройка положила её на землю,
## пока его не было в мире выделенного сервера, — раздатчик бросил лакомство к кормушке, груз
## тележки не влез обратно в сундук, добыча работника не влезла (NetLapse.hold). Такую вещь
## берёт только хозяин и его кормушка: чужому она в лапы не идёт и по сроку уборки не
## рассыпается — пока не выйдет срок, после которого его хозяйство становится общим
## (NetLapse.keeps). И когда хозяин вернулся — тоже: иначе гость ждал бы у вещи, пока хозяин
## войдёт в мир. 0 — вещь ничья. Клиентам uid не идёт: им — слово хоста (net_kept).
var kept_for: int = 0
## Клиент: хост сказал, что эта вещь ждёт другого игрока и в лапы не пойдёт (NIF_KEPT). Самому
## хозяину вещи хост этого не говорит: у него она летит в лапы, как любая.
var net_kept: bool = false

## Тело предмета для столкновений с миром, px.
const BODY: Vector2 = Vector2(10.0, 10.0)
## Сколько раз предмет отскочил от резины (сценарии).
var bounces: int = 0
## При каком счёте смен твёрдости (World.solid_rev) вещь последний раз смотрела на пол под
## собой; −1 — ещё не смотрела. Мир не менялся — и смотреть незачем: сотни лежащих вещей
## платят за это одним сравнением чисел в кадре.
var _floor_rev: int = -1

var _ground_key: Vector3i = Vector3i(0, 0, -1)
var _registered: bool = false
## Через сколько кадров физики ждущая кучка осмотрится (KEEP_NAP) и сколько секунд она
## проспала с прошлого раза: возраст и пауза подбора идут по этим секундам.
var _nap: int = 0
var _nap_dt: float = 0.0


## Пока больше нуля, всё, что кладёт drop(), ждёт хозяина (keep): так постройка высыпает
## своё содержимое (MachineBase._spill). Счётчик, а не флаг: высыпания бывают вложенными.
static var keep_drops: int = 0


## Положить в мир стопку: n штук предмета id в точке pos (мировые px). Предмет сам
## подпрыгнет (случайный подброс в _ready): свою скорость задают после вызова.
static func drop(id: int, n: int, pos: Vector2, memory: int = 0) -> ItemEntity:
	var e: ItemEntity = ItemEntity.new()
	e.item_id = id
	e.count = n
	e.dna = Plant.seed_memory(id, memory)
	e.global_position = pos
	if keep_drops > 0:
		e.keep()
	World.add_world_node(e)
	return e


## Ближайшая к герою h вещь id на земле не дальше cells клеток, которую он вправе взять, или null.
## Перебор вещей мира — не для каждого кадра.
static func near(h: Node2D, id: int, cells: int) -> ItemEntity:
	return near_any(h, [id], cells)


## То же, но годится любая из вещей ids.
static func near_any(h: Node2D, ids: Array, cells: int) -> ItemEntity:
	var host: Node = World.get_tree().current_scene
	if host == null:
		host = World
	var best: ItemEntity = null
	var best_d: float = pow(float(cells * World.TILE), 2.0)
	for i in host.get_child_count():
		var e: ItemEntity = host.get_child(i) as ItemEntity
		if e == null or not ids.has(e.item_id) or not e.bag.is_empty() or e.is_queued_for_deletion() or e.net_kept or e.kept_from(h):
			continue
		var d: float = h.global_position.distance_squared_to(e.global_position)
		if d <= best_d:
			best_d = d
			best = e
	return best


## Мешок героя h, что лежит ближе всех к точке spot — месту его гибели, — или null: забран, чужой
## или дальше cells клеток. Чей мешок, клиент не знает (bag_owner у него 0) — потому и место.
static func bag_near(h: Node2D, spot: Vector2, cells: int) -> ItemEntity:
	var host: Node = World.get_tree().current_scene
	if host == null:
		host = World
	var best: ItemEntity = null
	var best_d: float = pow(float(cells * World.TILE), 2.0)
	for i in host.get_child_count():
		var e: ItemEntity = host.get_child(i) as ItemEntity
		if e == null or e.bag.is_empty() or e.is_queued_for_deletion() \
				or (e.bag_owner != 0 and e.bag_owner != int(h.get("net_uid"))):
			continue
		var d: float = spot.distance_squared_to(e.global_position)
		if d <= best_d:
			best_d = d
			best = e
	return best


## Предмет ждёт хозяина: срок жизни с него снят, он не мигает и не рассыпается — как мешок
## после смерти. Так ждёт добыча, которую герой хотел взять, а рюкзак был полон: рюкзак
## конечен (18 ячеек без навыка «Большой рюкзак»), игра сама зовёт сложить лишнее в сундук,
## а пока герой ходил к сундуку, оставшееся у ног рассыпалось по сроку уборки — даже когда
## он стоял над добычей (#760, жалоба игроков: «рюкзак переполнен, разгрузились,
## вернулись — части добычи нет»). Тем же путём ждёт всё, что игра кладёт под ноги, когда
## рюкзак полон: награда жителя, крафт, снятая постройка, стопка из руки окна. Кучка, в
## которую такой предмет влился, ждёт целиком (absorb). Уборка (#7) остаётся для добычи,
## к которой герой не подходил.
func keep() -> void:
	if not despawn:
		return
	despawn = false
	modulate.a = 1.0
	add_to_group(KEEP_GROUP)
	if is_inside_tree():
		_keep_limit()


## Вещь ждёт хозяина uid (kept_for): срок уборки с неё снят, берёт её только он.
func wait_for(uid: int) -> void:
	if uid <= 0 or uid == kept_for:
		return
	_set_kept(uid)
	keep()


## Сменить хозяина вещи (0 — ничья). Лежащая кучка переезжает в свой ряд реестра — и может
## влиться в такую же кучку этого ряда.
func _set_kept(uid: int) -> void:
	var lay: bool = _registered or (grounded and not magnet and not pinned)
	_unregister()
	kept_for = uid
	if lay and is_inside_tree() and not is_queued_for_deletion():
		_land()
	queue_redraw()


## Ждёт ли вещь хозяина — другим она в лапы не идёт (хост и одиночная).
func kept() -> bool:
	return kept_for != 0 and NetLapse.keeps(kept_for)


## Чужая ли это вещь герою h: она ждёт другого игрока — h её не возьмёт. Друг хозяйства хозяина
## (NetLapse.may_take, Ф2) её берёт.
func kept_from(h) -> bool:
	return kept_for != 0 and not NetLapse.may_take(kept_for, WormPets.uid_of(h)) and NetLapse.keeps(kept_for)


## Рисовать ли на вещи замочек у этого экрана: она ждёт другого игрока. У клиента — по слову
## хоста, у хоста и в одиночной — про героя этого компьютера.
func kept_here() -> bool:
	if not Net.is_authority():
		return net_kept
	return kept_for != 0 and kept_from(Game.player)


## Отдаёт ли вещь себя постройке taker (кормушка червя): та, что ждёт хозяина, — только его
## постройкам, постройкам его друзей хозяйства (Ф2) и тем, о которых неизвестно, чьи они (как
## запертый сундук, NetLapse.locked_for).
func gives_to(taker) -> bool:
	if not kept():
		return true
	var keeper: int = NetLapse.keeper_of(taker)
	return keeper <= 0 or NetLapse.may_take(kept_for, keeper)


## Хозяйство хозяина uid стало общим (NetLapse.release): его вещи на земле больше никого не ждут.
static func release_owner(uid: int) -> void:
	if uid <= 0:
		return
	for e in Save._item_nodes():
		if e.kept_for == uid:
			e._set_kept(0)


## Ждущих кучек стало больше KEEP_MAX — самая старая снова смертна: обычный срок с начала
## (подойдёт к ней герой с полным рюкзаком — будет ждать опять). Считает хост: у клиента
## предметы — марионетки, их срок приходит записью.
func _keep_limit() -> void:
	if not Net.is_authority():
		return
	var all: Array = get_tree().get_nodes_in_group(KEEP_GROUP)
	if all.size() <= KEEP_MAX:
		return
	var oldest: ItemEntity = null
	for n in all:
		var e: ItemEntity = n as ItemEntity
		if e == null or e == self or e.is_queued_for_deletion():
			continue
		if oldest == null or e.age > oldest.age:
			oldest = e
	if oldest != null:
		oldest.despawn = true
		oldest.age = 0.0
		oldest.remove_from_group(KEEP_GROUP)


## Воткнуть предмет id в твёрдую клетку cell у точки pos (хост): торчит и ждёт, пока его
## заберут. Лишние (сверх Balance.STAR_STUCK_MAX) рассыпаются, начиная с самого старого.
static func pin(id: int, pos: Vector2, cell: Vector2i) -> ItemEntity:
	var e: ItemEntity = drop(id, 1, pos)
	e.vel = Vector2.ZERO
	e.pinned = true
	e.pin_cell = cell
	e.grounded = true
	e.pickup_delay = 0.3
	var live: Array = []
	for q in _pins:
		if is_instance_valid(q) and not q.is_queued_for_deletion() and q.pinned:
			live.append(q)
	while live.size() >= Balance.STAR_STUCK_MAX:
		(live.pop_front() as ItemEntity)._expire()
	live.append(e)
	_pins = live
	e.queue_redraw()
	return e


## Сколько предметов сейчас торчит в стенах (сценарии).
static func pinned_count() -> int:
	var n: int = 0
	for q in _pins:
		if is_instance_valid(q) and not q.is_queued_for_deletion() and q.pinned:
			n += 1
	return n


## Воткнувшийся предмет отпустило: клетку выкопали или его потянул к себе герой.
func _unpin() -> void:
	pinned = false
	grounded = false
	vel = Vector2.ZERO
	queue_redraw()


func _ready() -> void:
	add_to_group("bird_splash_drop")
	z_index = 4
	vel = Vector2(randf_range(-40.0, 40.0), randf_range(-130.0, -70.0))
	# Ждущие кучки просыпаются вразнобой, а не все в один кадр (загрузка сохранения).
	_nap = 1 + int(get_instance_id() % KEEP_NAP)
	# Ждёт хозяина с рождения: из сохранения или высыпана постройкой (keep до входа в сцену).
	if not despawn and bag.is_empty():
		add_to_group(KEEP_GROUP)
		_keep_limit()
	if Net.is_online():   # СЕТЬ (ADR-002): хост рассылает предмет, у клиента — марионетка
		add_to_group(NET_GROUP)


func _exit_tree() -> void:
	_unregister()


## Игрок — один на сцену; ищем его по группе, только если ссылки ещё нет
## или узел уже удалён (перезапуск сцены). В сети (ADR-002, MP-D #89) героев
## несколько — подбирает ближайший живой герой, которого считает этот процесс.
func _get_player() -> Node2D:
	if Game.players.size() > 1:
		return _nearest_hero()
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		_player = get_tree().get_first_node_in_group("player") as Node2D
	return _player


## Герой в гостях — в домике Мурграда или в каюте котолёта (Player.indoors): на улице его
## нет, предметы к нему не летят.
static func _indoors(h) -> bool:
	return h.has_method("indoors") and h.indoors()


## Вещь выбросил герой h: ему она в лапы не пойдёт, пока он не отойдёт.
func mark_dropped(h: Node) -> void:
	dropped_by = h.get_instance_id() if h != null and is_instance_valid(h) else 0


## Выброшенная вещь не идёт в лапы герою h: он её бросил и ещё не отходил.
func held_from(h) -> bool:
	return dropped_by != 0 and (dropped_by == DROPPED_ANY or dropped_by == h.get_instance_id())


## Бросивший отошёл дальше Balance.DROP_LEAVE_CELLS клеток, погиб или вышел из игры — вещь
## снова берёт любой. Считает тот, кто считает подбор (одиночная, хост).
func _tick_dropped() -> void:
	var far: float = float(Balance.DROP_LEAVE_CELLS * World.TILE)
	if dropped_by == DROPPED_ANY:
		var heroes: Array = Game.players if not Game.players.is_empty() else [_get_player()]
		for h in heroes:
			if h != null and is_instance_valid(h) and not bool(h.get("dead")) \
					and global_position.distance_to((h as Node2D).global_position) <= far:
				return
		dropped_by = 0
		return
	var who = instance_from_id(dropped_by)
	if who == null or not is_instance_valid(who) or not (who is Node2D) or bool(who.get("dead")) \
			or global_position.distance_to((who as Node2D).global_position) > far:
		dropped_by = 0


## Срок жизни несобранного предмета и сколько секунд перед концом он мигает: воткнувшаяся
## звёздочка торчит недолго.
func life_time() -> float:
	return Balance.STAR_STUCK_TIME if pinned else LIFETIME


func warn_time() -> float:
	return Balance.STAR_STUCK_WARN if pinned else WARN_TIME


## Сколько секунд осталось до исчезновения (INF — не исчезает).
func time_left() -> float:
	return life_time() - age if despawn else INF


## Предмет мигает: скоро исчезнет.
func is_warning() -> bool:
	return despawn and time_left() <= warn_time()


## Покачивание лежащего предмета: целый пиксель туда-сюда по sin(age*3).
## Двигает position, не global_position: физика и подбор его не видят.
func _bob_tick() -> void:
	var bob: float = round(sin(age * 3.0))
	if bob != _bob:
		position.y += bob - _bob
		_bob = bob


## Снять покачивание: предмет снова летит, позиция — физическая.
func _drop_bob() -> void:
	if _bob != 0.0:
		position.y -= _bob
		_bob = 0.0


## Где вещь лежит по физике, без покачивания: так она пишется в файл мира и уходит клиентам.
## Записанная вместе с покачиванием, она сползала на пиксель с каждой загрузкой.
func rest_pos() -> Vector2:
	return Vector2(global_position.x, global_position.y - _bob)


func _physics_process(delta: float) -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002): подбор и слияние — на хосте
		_net_puppet(delta)
		return
	if not despawn and grounded and not magnet and not pinned and bag.is_empty():
		# Ждёт хозяина и лежит: осматривается раз в KEEP_NAP кадров. Мешок погибшего не
		# спит — у него счёт времени до «поднимет любой» (MP_BAG_OWNER_LOCK).
		_nap -= 1
		if _nap > 0:
			_nap_dt += delta
			return
		_nap = KEEP_NAP
	# Возраст и пауза подбора — и за проспанные кадры; полёт и падение — по одному кадру.
	var passed: float = delta + _nap_dt
	_nap_dt = 0.0
	age += passed
	pickup_delay = maxf(0.0, pickup_delay - passed)
	if despawn:
		var life: float = life_time()
		var warn: float = warn_time()
		if age >= life:
			_expire()
			return
		if age >= life - warn:
			# Мигание ускоряется к концу: от 2 до 6 Гц.
			var f: float = lerpf(2.0, 6.0, (age - (life - warn)) / warn)
			modulate.a = 0.35 + 0.65 * absf(cos(age * PI * f))
		elif modulate.a != 1.0:
			modulate.a = 1.0
	elif modulate.a != 1.0:
		modulate.a = 1.0   # ждёт хозяина (keep): мигал — перестал
	if dropped_by != 0:
		_tick_dropped()
	_check_floor()
	# В сети взять вещь бывает некому (null): хозяин мешка погиб, а рядом чужие; друг в гостях, а
	# тот, кто вещь выбросил, ещё не отошёл. Она всё равно падает и лежит: раньше так падал один
	# мешок, а брошенная вещь застывала в воздухе прямо у лап.
	var player: Node2D = _get_player()
	# Погибший герой ничего не подбирает: мешок ждёт его на месте смерти. И герой в гостях
	# (#949): он на карте домика, а раньше добыча с улицы летела к нему сквозь крышу.
	# И тот, кто эту вещь выбросил, пока не отошёл от неё (#948).
	var alive: bool = player != null and not bool(player.get("dead")) and not _indoors(player) and not held_from(player)
	var d: float = global_position.distance_to(player.global_position) if player != null else INF
	# Воткнувшаяся звёздочка издалека не летит в лапы: к ней подходят.
	var reach: float = Balance.STAR_PICK_DIST if pinned else magnet_dist(player)
	# Вещь, что ждёт хозяина (kept_for, #969), в лапы идёт только ему.
	if kept_for != 0 and alive and kept_from(player):
		alive = false
		if d < reach:
			NetLapse.tell_waiting(player, kept_for)   # подошёл — а вещь лежит: сказать почему, один раз
	if magnet and not alive:
		magnet = false
		grounded = false
	if d < reach and pickup_delay <= 0.0 and not magnet and alive:
		magnet = true
		_magnet_t = 0.0
		_unregister()
		_drop_bob()
		if pinned:
			_unpin()
	if magnet:
		var dir: Vector2 = (player.global_position - global_position).normalized()
		global_position += dir * _magnet_step(delta, d)
		if d < PICKUP_DIST and not bag.is_empty():
			_collect_bag(player)
		elif d < PICKUP_DIST:
			var left: int = player.collect(item_id, count, dna)
			if left <= 0:
				queue_free()
			else:
				# Инвентарь полон: падаем обратно и ждём, а не дёргаем collect каждый кадр.
				# Ждём без срока: герой хотел взять — заберёт, когда разгрузится (keep).
				_set_count(left)
				keep()
				magnet = false
				grounded = false
				vel = Vector2.ZERO
				pickup_delay = FULL_RETRY
		return
	if pinned:
		# Клетку под звёздочкой выкопали — держаться не за что: падает, как любой предмет.
		if not World.is_solid_cell(pin_cell):
			_unpin()
		return
	if grounded:
		_bob_tick()
		return
	if _fall(delta):
		_land()


## Мир сменился — держит ли пол лежащую вещь. Выкопали или снесло взрывом — падает дальше и
## сливается с кучками там, где ляжет. Спящая кучка (KEEP_NAP) смотрит, когда проснётся.
## Считает тот, кто считает подбор; у клиента вещь отпускает запись хоста.
func _check_floor() -> void:
	if not grounded or magnet or pinned or _floor_rev == World.solid_rev:
		return
	_floor_rev = World.solid_rev
	if _has_floor():
		return
	_unregister()
	_drop_bob()
	grounded = false
	vel = Vector2.ZERO
	# Соседнюю клетку застроили по самый край вещи: зажатая сбоку, она бы не упала — «ложилась»
	# бы в воздухе снова и снова. Подвинуть внутрь своей клетки.
	if World.rect_solid(Rect2(global_position - BODY * 0.5, BODY)):
		var room: float = (float(World.TILE) - BODY.x) * 0.5
		var mid: float = World.cell_to_world(World.world_to_cell(global_position)).x
		global_position.x = clampf(global_position.x, mid - room, mid + room)


## Лежит ли вещь на полу: под ней хоть краем твёрдая клетка — или порода вокруг неё самой
## (засыпало взрывом, застроили), тогда держит порода.
func _has_floor() -> bool:
	var at: Vector2 = rest_pos()
	return World.rect_solid(Rect2(at.x - BODY.x * 0.5, at.y + BODY.y * 0.5 + 0.5, BODY.x, 1.0)) \
			or World.is_solid_cell(World.world_to_cell(at))


## Мешок: переложить в инвентарь всё, что влезет; остаток ждёт в мешке.
func _collect_bag(player: Node2D) -> void:
	var rest: Array = []
	for e in bag:
		var memory: int = int(e[2]) if (e as Array).size() > 2 else 0   # семечко с памятью (#955)
		var left: int = player.collect(int(e[0]), int(e[1]), Plant.seed_memory(int(e[0]), memory))
		if left > 0:
			rest.append([int(e[0]), left] if memory == 0 else [int(e[0]), left, memory])
	bag = rest
	if bag.is_empty():
		queue_free()
		return
	item_id = int(bag[0][0])
	queue_redraw()
	magnet = false
	grounded = false
	vel = Vector2.ZERO
	pickup_delay = FULL_RETRY


## С какого расстояния вещь летит в лапы герою h, px. С подарком «Магнитный хвост» (Perks) —
## дальше, но ближе, чем надо отойти от выброшенной вещи (Balance.DROP_LEAVE_CELLS): выбросил,
## отошёл — она осталась лежать.
static func magnet_dist(h) -> float:
	var hero: Player = h as Player
	if hero == null or hero.perks == 0:
		return MAGNET_DIST   # так у всех, кроме героя с подарком: расчёт идёт у каждой вещи каждый кадр
	return MAGNET_DIST * Perks.magnet_k(hero.perks)


## Шаг притяжения за кадр, px: скорость растёт от MAGNET_SPEED_FROM к MAGNET_SPEED_TO;
## дальше героя (dist) предмет не перелетает.
func _magnet_step(delta: float, dist: float) -> float:
	_magnet_t += delta
	var speed: float = lerpf(MAGNET_SPEED_FROM, MAGNET_SPEED_TO, Motion.ease_in(_magnet_t / MAGNET_RAMP))
	return minf(speed * delta, dist)


## Кадр падения: тяжесть и столкновение с миром. true — в этом кадре лёг на пол.
func _fall(delta: float) -> bool:
	_drop_bob()
	vel.y += 900.0 * delta
	var res: Dictionary = World.move_body(global_position, vel * delta, BODY)
	global_position = res["position"]
	if res["hit_x"]:
		# Резиновая стена отбрасывает и предмет (docs/rubber.md).
		if absf(vel.x) >= Balance.RUBBER_THING_MIN \
				and World.rubber_touch(global_position, BODY, Vector2i(1 if vel.x > 0.0 else -1, 0)):
			vel.x = -vel.x * Balance.RUBBER_THING_K
		else:
			vel.x = 0.0
	if not res["hit_y"]:
		return false
	# На резине предмет подпрыгивает, пока удар не ослабнет; от резинового потолка — вниз.
	if absf(vel.y) >= Balance.RUBBER_THING_MIN \
			and World.rubber_touch(global_position, BODY, Vector2i(0, 1 if vel.y > 0.0 else -1)):
		vel.y = -vel.y * Balance.RUBBER_THING_K
		bounces += 1
		return false
	if vel.y < 0.0:
		# Стукнулся о потолок — падает дальше. Раньше такой предмет «ложился» под потолком и
		# висел в воздухе на пару пикселей выше пола.
		vel.y = 0.0
		return false
	vel.y = 0.0
	vel.x *= 0.7
	grounded = true
	return true


## Ключ лежащей кучки в реестре: клетка и вид предмета. Кучки, что ждут хозяина (kept_for), —
## в своём ряду ключей: с ничьими они не сливаются (иначе вещь хозяина стала бы ничьей, стоило
## бросить рядом такую же, — или своя кучка гостя заперлась бы от него) и из реестра их не
## выталкивают. Раздатчик и кормушка смотрят оба ряда (lying).
const KEPT_KEY: int = 1 << 16
static func ground_key(c: Vector2i, id: int, waits: bool) -> Vector3i:
	return Vector3i(c.x, c.y, id + (KEPT_KEY if waits else 0))


## Кучки предмета id, что лежат в клетке c: ничья и та, что ждёт хозяина (если есть).
static func lying(c: Vector2i, id: int) -> Array:
	var out: Array = []
	for waits in [false, true]:
		var e = _ground.get(ground_key(c, id, waits))
		if e != null and is_instance_valid(e) and not e.is_queued_for_deletion():
			out.append(e)
	return out


## Приземлились: влиться в такой же предмет рядом или занять свою клетку.
func _land() -> void:
	if not bag.is_empty() or dna != 0:
		return   # мешок и семечко с памятью ни с чем не сливаются
	var c: Vector2i = World.world_to_cell(global_position)
	var waits: bool = kept_for != 0
	for dy in range(-MERGE_CELLS, MERGE_CELLS + 1):
		for dx in range(-MERGE_CELLS, MERGE_CELLS + 1):
			var k: Vector3i = ground_key(Vector2i(c.x + dx, c.y + dy), item_id, waits)
			var other = _ground.get(k)
			if other == null or other == self:
				continue
			if not is_instance_valid(other) or other.is_queued_for_deletion():
				_ground.erase(k)
				continue
			if other.kept_for != kept_for:
				continue   # кучка ждёт другого хозяина: у каждой свой
			other.absorb(self)
			return
	var key: Vector3i = ground_key(c, item_id, waits)
	var held = _ground.get(key)
	if held != null and held != self and is_instance_valid(held) and not held.is_queued_for_deletion():
		return   # в клетке уже лежит кучка другого хозяина: эта лежит рядом без записи в реестре
	_ground_key = key
	_ground[_ground_key] = self
	_registered = true


## Забрать предмет other в свою кучку (other удаляется).
func absorb(other: ItemEntity) -> void:
	_set_count(count + other.count)
	age = minf(age, other.age)
	despawn = despawn and other.despawn
	if not despawn and bag.is_empty():
		add_to_group(KEEP_GROUP)   # влилась ждущая — кучка ждёт целиком
	if other.dropped_by != 0:
		dropped_by = other.dropped_by   # влилась выброшенная — кучка не идёт в лапы бросившему
	other.count = 0
	other._unregister()
	other.queue_free()


func _unregister() -> void:
	if _registered and _ground.get(_ground_key) == self:
		_ground.erase(_ground_key)
	_registered = false


func _set_count(n: int) -> void:
	if n != count:
		count = n
		queue_redraw()


## Срок вышел: рассыпаемся облачком частиц.
func _expire() -> void:
	UI.spawn_chip(World.world_to_cell(global_position), Color(0.8, 0.8, 0.85))
	_unregister()
	queue_free()


func _draw() -> void:
	if not bag.is_empty():
		_draw_bag()
		return
	var tex: ImageTexture = DB.item_texture(item_id)
	if tex == null:
		return
	if pinned:
		# Воткнулась: меньше, чем лежащий предмет, и под углом — видно, что торчит из стены.
		draw_set_transform(Vector2.ZERO, 0.5 if (pin_cell.x + pin_cell.y) % 2 == 0 else -0.5, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-5.0, -5.0, 10.0, 10.0), false, Color(1, 1, 1, 0.95))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	draw_texture_rect(tex, Rect2(-7.0, -7.0, 14.0, 14.0), false, Color(1, 1, 1, 0.95))
	if count > 1:
		draw_rect(Rect2(-7.0, -9.0, 14.0, 8.0), Color(0, 0, 0, 0.45))
		draw_string(ThemeDB.fallback_font, Vector2(-7.0, -2.5), str(count),
				HORIZONTAL_ALIGNMENT_CENTER, 14.0, 7, Color(1, 1, 1, 0.95))
	if kept_here():
		_draw_padlock(Vector2(4.0, 3.0))


## Стальной замочек в углу вещи: она ждёт хозяина — другому игроку в лапы не идёт. Тот же знак,
## что на запертом сундуке (Chest._draw_padlock), только меньше. at — середина замка.
func _draw_padlock(at: Vector2) -> void:
	draw_rect(Rect2(at.x - 3.0, at.y - 4.0, 6.0, 8.0), Color(0.05, 0.06, 0.09, 0.8))
	draw_rect(Rect2(at.x - 1.0, at.y - 3.0, 2.0, 1.0), Chest.C_LOCKED)
	draw_rect(Rect2(at.x - 2.0, at.y - 2.0, 1.0, 2.0), Chest.C_LOCKED)
	draw_rect(Rect2(at.x + 1.0, at.y - 2.0, 1.0, 2.0), Chest.C_LOCKED)
	draw_rect(Rect2(at.x - 2.0, at.y, 4.0, 3.0), Chest.C_LOCKED)


## Мешок: тёмный куль с завязкой и иконкой первого предмета.
func _draw_bag() -> void:
	draw_circle(Vector2(0.0, 1.0), 7.0, Color(0.30, 0.24, 0.18))
	draw_rect(Rect2(-3.0, -8.0, 6.0, 4.0), Color(0.30, 0.24, 0.18))
	draw_rect(Rect2(-4.0, -5.0, 8.0, 1.5), Color(0.85, 0.30, 0.28))
	var tex: ImageTexture = DB.item_texture(item_id)
	if tex != null:
		draw_texture_rect(tex, Rect2(-4.0, -2.0, 8.0, 8.0), false, Color(1, 1, 1, 0.9))


# ------------------------------------------------------------- СЕТЬ (ADR-002, MP-E #90)
## Предметы по сети (scripts/net/net_machines.gd, § 4.2.1): физику, подбор и слияние
## считает хост. Клиенту — события: появление/обновление (SPAWN: net_record() + мешок)
## и исчезновение (DESPAWN). У клиента предмет — марионетка: летит той же баллистикой
## до приземления (World.move_body по тем же тайлам), к ближайшему герою тянется
## «на глаз» и прячется у него, пока хост не скажет, подобран ли он.
##
## Запись (NET_RECORD_BYTES): предмет u8 · число u16 · позиция 2×u16 (NetCodec.pos_u16) ·
## скорость 2×s16 (px/с) · флаги u8 (NIF_*) · возраст u16 (×10) · пауза подбора u8 (×100).

const NET_GROUP: StringName = &"net_item"
const NET_RECORD_BYTES: int = 15
const NIF_GROUNDED: int = 1
const NIF_DESPAWN: int = 2
const NIF_MAGNET: int = 4
## Воткнут в стену (звёздочка ниндзя): клетку марионетка не знает — отпускает её хост.
const NIF_PINNED: int = 8
## Выброшена и ждёт, пока бросивший отойдёт (dropped_by): кто именно бросил, клиент не знает —
## такую вещь он «на глаз» ни к кому не притягивает, ждёт слова хоста (PROTO 102).
const NIF_HELD: int = 16
## Ждёт другого игрока (kept_for): клиент такую вещь ни к кому не притягивает и рисует на ней
## замочек. Чья она, клиент не знает; хозяину вещи запись идёт без этого бита (net_record(true)).
## Бит был свободен: длина записи та же.
const NIF_KEPT: int = 32

## Номер предмета в сессии (хост выдаёт 1..65535; 0 — не разослан / не от хоста).
var net_id: int = 0

static var _net_heroes: Array = []
static var _net_heroes_frame: int = -1


## Запись предмета для клиента. mine — клиент и есть хозяин вещи, что ждёт хозяина: ему она
## обычная, без замка.
func net_record(mine: bool = false) -> PackedByteArray:
	var b: PackedByteArray = PackedByteArray()
	b.resize(NET_RECORD_BYTES)
	b[0] = item_id & 0xFF
	b.encode_u16(1, clampi(count, 0, 0xFFFF))
	var at: Vector2 = rest_pos()
	b.encode_u16(3, NetCodec.pos_u16(at.x))
	b.encode_u16(5, NetCodec.pos_u16(at.y))
	b.encode_s16(7, clampi(roundi(vel.x), -32768, 32767))
	b.encode_s16(9, clampi(roundi(vel.y), -32768, 32767))
	b[11] = (NIF_GROUNDED if grounded else 0) | (NIF_DESPAWN if despawn else 0) \
			| (NIF_MAGNET if magnet else 0) | (NIF_PINNED if pinned else 0) | (NIF_HELD if dropped_by != 0 else 0) \
			| (NIF_KEPT if not mine and kept() else 0)
	b.encode_u16(12, clampi(roundi(age * 10.0), 0, 0xFFFF))
	b[14] = clampi(roundi(pickup_delay * 100.0), 0, 255)
	return b


## Клиент: запись хоста (появление или обновление). false — запись битая.
func net_apply(b: PackedByteArray, p_bag: Array) -> bool:
	if b.size() != NET_RECORD_BYTES:
		return false
	item_id = b[0]
	count = b.decode_u16(1)
	global_position = Vector2(NetCodec.u16_pos(b.decode_u16(3)), NetCodec.u16_pos(b.decode_u16(5)))
	_bob = 0.0
	vel = Vector2(b.decode_s16(7), b.decode_s16(9))
	grounded = (b[11] & NIF_GROUNDED) != 0
	despawn = (b[11] & NIF_DESPAWN) != 0
	pinned = (b[11] & NIF_PINNED) != 0
	dropped_by = DROPPED_ANY if (b[11] & NIF_HELD) != 0 else 0
	net_kept = (b[11] & NIF_KEPT) != 0
	magnet = false
	age = b.decode_u16(12) / 10.0
	pickup_delay = b[14] / 100.0
	bag = p_bag
	visible = true
	queue_redraw()
	return true


## Клиент: кадр марионетки (вместо подбора и слияния — только вид).
func _net_puppet(delta: float) -> void:
	age += delta
	pickup_delay = maxf(0.0, pickup_delay - delta)
	if is_warning():
		modulate.a = 0.35 + 0.65 * absf(cos(age * PI * 4.0))
	elif modulate.a != 1.0:
		modulate.a = 1.0
	var hero: Node2D = _net_nearest_hero()
	var d: float = global_position.distance_to(hero.global_position) if hero != null else INF
	# Мешок погибшего (MP-I, #94) поднимает только владелец, а владельца клиент не знает:
	# мешок не притягиваем «на глаз», ждём ответа хоста (DESPAWN).
	var reach: float = Balance.STAR_PICK_DIST if pinned else magnet_dist(hero)
	# Выброшенную вещь тоже не тянем: ближайший герой — скорее всего тот, кто её бросил.
	# И ту, что ждёт другого игрока: хост её этому герою не отдаст.
	if not magnet and d < reach and pickup_delay <= 0.0 and bag.is_empty() and dropped_by == 0 and not net_kept:
		magnet = true
		_magnet_t = 0.0
	if magnet:
		if hero == null:
			magnet = false
			return
		if d < PICKUP_DIST:
			visible = false              # «подобран» — до ответа хоста (DESPAWN или обновление)
			return
		global_position += (hero.global_position - global_position).normalized() * _magnet_step(delta, d)
		return
	if pinned:
		return   # торчит в стене, пока хост не скажет иное
	if grounded:
		_bob_tick()
		return
	_fall(delta)


## Ближайший живой герой (список героев — раз в физический кадр на все предметы).
func _net_nearest_hero() -> Node2D:
	var f: int = Engine.get_physics_frames()
	if f != _net_heroes_frame:
		_net_heroes_frame = f
		_net_heroes = get_tree().get_nodes_in_group("player")
	var best: Node2D = null
	var best_d: float = INF
	for h in _net_heroes:
		if not is_instance_valid(h) or bool(h.get("dead")) or _indoors(h):
			continue
		var dd: float = global_position.distance_squared_to(h.global_position)
		if dd < best_d:
			best_d = dd
			best = h
	return best


# ------------------------------------------------- СЕТЬ (ADR-002, MP-D #89)
## Ближайший живой герой на связи из Game.players, чьи действия считает этот процесс
## (свой герой хоста, прокси). У клиента таких нет: предметы подбирает хост.
func _nearest_hero() -> Node2D:
	var best: Node2D = null
	var best_d: float = INF
	# Вещь ждёт хозяина (kept_for): ближайший, кому она в лапы не пойдёт. Нужен, когда хозяина
	# рядом нет: вещь всё равно падает и лежит, а подошедшему говорит, почему её не взять.
	var other: Node2D = null
	var other_d: float = INF
	for h in Game.players:
		if not is_instance_valid(h) or not h.is_inside_tree() or bool(h.get("dead")):
			continue
		var role: int = int(h.get("net_role"))
		if role != Player.NetRole.LOCAL and role != Player.NetRole.PROXY:
			continue
		if not bool(h.get("net_linked")) or _indoors(h):
			continue
		if not net_may_take(h) or held_from(h):   # MP-I (#94): мешок — сначала владельцу
			continue
		var d: float = global_position.distance_squared_to(h.global_position)
		if kept_for != 0 and kept_from(h):
			if d < other_d:
				other_d = d
				other = h
			continue
		if d < best_d:
			best_d = d
			best = h
	return best if best != null else other


# ------------------------------------------------- СЕТЬ (ADR-002 § 4.7, MP-I #94)
## Мешок погибшего: первые Balance.MP_BAG_OWNER_LOCK с (по возрасту мешка — он
## пишется в сохранение и в запись предмета) поднимает только владелец, потом — любой
## (отнести в сундук). Владелец — uid профиля (переживает обрыв и сохранение);
## 0 — одиночная игра, ограничения нет.
var bag_owner: int = 0


## Может ли герой h подобрать этот предмет.
func net_may_take(h: Node2D) -> bool:
	if bag.is_empty() or bag_owner == 0 or age >= Balance.MP_BAG_OWNER_LOCK:
		return true
	return int(h.get("net_uid")) == bag_owner
