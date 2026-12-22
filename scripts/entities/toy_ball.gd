class_name ToyBall
extends Node2D
## Мячик (docs/adr/0022-toy-ball.md, docs/rubber.md): резиновый, прыгучий — первая вещь в
## игре, с которой просто играют.
##
##   * бросить — правой кнопкой мыши с мячиком в лапе (Player._throw_ball): летит по дуге,
##     скачет от земли, стен и потолка, катится и останавливается;
##   * пнуть — набежать на него; удар головой — подпрыгнуть под мячик; наступил сверху —
##     мячик выскальзывает вбок; взмах лапой (kick) бьёт сильнее и туда, куда смотрит прицел;
##   * набивать — касаться мячика, пока он в воздухе: упал — котику говорят счёт;
##   * в воде и лаве мячик плавает; от резины скачет почти без потерь;
##   * забрать — E рядом (take).
##
## Мячик — не предмет на земле: сам в лапы не летит, иначе его было бы не пнуть. В сохранение
## он идёт предметом, который лежит там же (Save._items_state): загрузил мир — подобрал.
##
## С мячиком играют и соседи (ADR-022, § 9): Большой Мур отбивает его лапой (bat), от пуза
## Мура мячик отскакивает; жители Мурграда и горожане подбегают к лежащему мячику и пинают
## (BallChaser). Мячик в постройке — на нажимной плитке, в воротах — они не трогают.
##
## Считает тот, кто считает мир (одиночная игра, хост): физику, касания и счёт. Клиент видит
## марионетку по строкам Msg.MOBS — строка звёздочки с флагом «мячик».
##
## Мячик твоего цвета (#1047): брошенный мячик берёт цвета нашивки бросившего — той, что
## вышита в ателье (Player.dna): тело — главного цвета, бок — второго. Нашивки нет — мячик
## прежний, красный с синим боком. Пинки и пасы цвет не меняют; забрал и бросил другой — цвета
## его. В сохранении мячик — предмет, и цвет он теряет: снова бросили — снова чей-то.

const GROUP: StringName = &"toy_ball"
const RADIUS: float = 5.0
const SIZE: Vector2 = Vector2(RADIUS * 2.0, RADIUS * 2.0)
const GRAVITY: float = 900.0
## В воде: выталкивает вверх и вязко тормозит.
const BUOYANCY: float = 1500.0
const WATER_DRAG: float = 3.2
## Лежит и не шевелится дольше этого — засыпает: кадр физики ему больше не нужен.
const SLEEP_AFTER: float = 1.0
## Медленнее этого на полу — «лежит»: таким его замечают Большой Мур и жители, px/с.
const REST_SPEED: float = 14.0
## После удара чужой лапой (bat) мячик столько секунд не замечает ударившего: пас Мура,
## отбитый «через себя», пролетает сквозь него, а не отскакивает от пуза.
const BAT_CD: float = 0.6
## Уступы домов (ADR-026, § 8): скат, карниз, подоконник ловят мячик сверху, как героя. По скату
## он катится вниз — тяжесть вдоль ската, катящийся шар (5/7), — и тормозит, как на полу: на
## пологом скате лежит, с крутого скатывается и падает с края.
const LEDGE_ROLL: float = 5.0 / 7.0
## Лежащий мячик ещё стоит на уступе, если низ его не дальше стольких px от уступа.
const LEDGE_HOLD: float = 1.5
const C_RED: Color = Color("#F25C54")
const C_BLUE: Color = Color("#3D7BE0")
const C_WHITE: Color = Color("#FFF6E8")
const C_OUT: Color = Color("#2A1E24")
## Полоса светлого мячика (белого, жёлтого, персикового): белая на нём не видна.
const C_STRIPE_DARK: Color = Color("#8C8794")
## Мячик светлее этого (яркость тела или бока) — полоса серая.
const LIGHT_LUMA: float = 0.78

## Номера мячиков для сети.
static var _next_id: int = 1
## Сколько мячиков сейчас в мире (и марионеток тоже): нет ни одного — жителям и Муру незачем
## оглядываться.
static var live: int = 0

var vel: Vector2 = Vector2.ZERO
## Лежит или катится по полу (не в воздухе).
var grounded: bool = false
## Плавает: середина в воде или лаве.
var afloat: bool = false
## Лежит или катится по уступу дома, и уклон под ним со знаком (больше нуля — скат опускается вправо).
var on_ledge: bool = false
var _ledge_dy: float = 0.0
## Сколько раз подряд мячика коснулись в воздухе (набивание) и кто коснулся последним.
var juggles: int = 0
var last_toucher: Node2D = null
## Лучший счёт набивания этого мячика и сколько всего было касаний (сценарии).
var best_juggle: int = 0
var touches: int = 0
## Сколько раз мячик отскочил от пуза Большого Мура (сценарии).
var bellies: int = 0
var net_puppet: bool = false
var net_id: int = 0
## Цвета мячика с нашивки бросившего (paint_of): номер главного цвета палитры ателье — в
## младших четырёх битах, второго — в старших. 0 — нашивки нет, мячик прежний. По сети едет
## байтом строки Msg.MOBS.
var paint: int = 0
## Баскетбольный мяч (ADR-022, этап 7, #1533): тот же мячик, только оранжевый и без цветов нашивки;
## в рюкзак возвращается своим предметом (item_id). По сети — флаг строки Msg.MOBS.
var basket: bool = false
var _spin: float = 0.0
var _still: float = 0.0
## Герой (id узла) → сколько секунд он ещё не трогает мячик.
var _cd: Dictionary = {}


## Мячик в точке at со скоростью v. В мир его ставит вызывающий (World.add_world_node).
static func create(at: Vector2, v: Vector2) -> ToyBall:
	var b: ToyBall = ToyBall.new()
	b.position = at
	b.vel = v
	b.net_id = _next_id
	_next_id = _next_id % 0xFFFF + 1
	return b


## Мячик из лап героя hero: из точки at в сторону dir. Бросивший первые мгновения его не
## задевает — мячик успевает отлететь.
static func thrown_by(hero: Node2D, at: Vector2, dir: Vector2) -> ToyBall:
	var b: ToyBall = create(at, dir.normalized() * Balance.BALL_THROW + Vector2(0.0, -Balance.BALL_THROW_UP))
	if hero != null and is_instance_valid(hero):
		b._cd[hero.get_instance_id()] = 0.3
		# Мячик бросившего — его цветов (#1047): ДНК героя — нашивка из ателье.
		b.paint = paint_of(int(hero.get("dna")) if "dna" in hero else Dna.NONE)
	return b


## Скорость броска, с которой мяч из from долетит дугой до to (курсор) — как склянка воды: время
## полёта по дальности (Balance.BASKET_*), скорость не больше BALL_MAX_SPEED. Так бросают
## баскетбольный мяч: куда показал, туда он и упадёт — сверху, если цель не выше семи клеток.
static func aimed(from: Vector2, to: Vector2) -> Vector2:
	var d: Vector2 = to - from
	var g: float = GRAVITY * WorldPack.gravity()
	var t: float = clampf(d.length() / Balance.BASKET_THROW, Balance.BASKET_T_MIN, Balance.BASKET_T_MAX)
	# Мячик считает шагами: сперва скорость, потом место, — и за время t падает на g·t·dt/2 больше,
	# чем по формуле. Поправка на шаг: без неё мяч приходит на несколько пикселей ниже и не долетает.
	var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	return Vector2(d.x / t, d.y / t - 0.5 * g * (t + dt)).limit_length(Balance.BALL_MAX_SPEED)


## Предмет, которым этот мячик лежит в рюкзаке и на земле.
func item_id() -> int:
	return IDs.I.BASKETBALL if basket else IDs.I.BALL


## Цвета мячика с ДНК бросившего: главный и второй цвет нашивки (Dna.color_index). Нашивки
## нет (или ДНК битая) — 0, мячик прежний.
static func paint_of(dna: int) -> int:
	if Dna.clean(dna) == Dna.NONE:
		return 0
	return Dna.color_index(dna, 0) | (Dna.color_index(dna, 1) << 4)


## Рисунок мячика: [тело, бок, полоса]. Без нашивки — прежний красный мячик с синим боком. У
## нашивки в один цвет бок того же цвета, только темнее (у тёмного мячика — светлее); у светлого
## мячика полоса серая — белую на нём не видно.
func colors() -> Array:
	var main: int = paint & 15
	if main == 0:
		return [C_RED, C_BLUE, C_WHITE]
	var body: Color = Atelier.PALETTE[main]
	var second: int = (paint >> 4) & 15
	var side: Color = Atelier.PALETTE[second]
	if second == 0 or second == main:
		var tones: PackedColorArray = Dna.tones(body)
		side = tones[1] if body.get_luminance() < 0.25 else tones[4]
	var light: bool = maxf(body.get_luminance(), side.get_luminance()) >= LIGHT_LUMA
	return [body, side, C_STRIPE_DARK if light else C_WHITE]


## Марионетка клиента: мячик номер id, которого считает хост.
static func puppet(at: Vector2, id: int) -> ToyBall:
	var b: ToyBall = ToyBall.new()
	b.position = at
	b.net_puppet = true
	b.net_id = id
	return b


## Мячик, до которого от точки pos ближе reach px (ближайший), или null.
static func near(tree: SceneTree, pos: Vector2, reach: float) -> ToyBall:
	var best: ToyBall = null
	var best_d: float = reach
	for n in tree.get_nodes_in_group(GROUP):
		var b: ToyBall = n as ToyBall
		if b == null or b.is_queued_for_deletion():
			continue
		var d: float = b.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func _enter_tree() -> void:
	live += 1


func _exit_tree() -> void:
	live = maxi(0, live - 1)


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 6
	if not net_puppet:
		_keep_limit()


## Мячиков стало больше Balance.BALL_MAX — самый давний ложится предметом: подберут, как
## любую вещь. Считает тот, кто считает мир.
func _keep_limit() -> void:
	var live: Array = []
	for n in get_tree().get_nodes_in_group(GROUP):
		var b: ToyBall = n as ToyBall
		if b != null and b != self and not b.net_puppet and not b.is_queued_for_deletion():
			live.append(b)
	while live.size() >= Balance.BALL_MAX:
		(live.pop_front() as ToyBall).to_item()


func _physics_process(delta: float) -> void:
	if net_puppet:
		_puppet_tick(delta)
		return
	for key in _cd.keys():
		_cd[key] = float(_cd[key]) - delta
		if float(_cd[key]) <= 0.0:
			_cd.erase(key)
	# Лежит и никто не рядом — спит: будит касание героя (проверка дешёвая, раз в кадр).
	if _still >= SLEEP_AFTER:
		_touch_heroes()
		if _still >= SLEEP_AFTER:
			if not _has_floor():
				_wake()   # клетку под мячиком выкопали — падает
			return
	var here: int = World.get_tile_v(World.world_to_cell(global_position))
	afloat = here == IDs.T.WATER or here == IDs.T.LAVA
	if afloat:
		vel.y += (GRAVITY - BUOYANCY) * delta
		vel -= vel * minf(1.0, WATER_DRAG * delta)
	else:
		vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, Balance.BALL_MAX_SPEED)
	vel = vel.limit_length(Balance.BALL_MAX_SPEED)
	var fell: float = vel.y
	var from: Vector2 = global_position
	var res: Dictionary = World.move_body(global_position, vel * delta, SIZE)
	global_position = res["position"]
	# Уступ дома ловит мячик сверху: падал сквозь него — лёг на него (или отскочил).
	var ledge: bool = false
	if bool(res["hit_y"]):
		on_ledge = false
	elif fell > 0.0 and not afloat:
		var hit: Dictionary = _ledge_catch(from, global_position)
		if not hit.is_empty():
			global_position.y = float(hit["y"]) - RADIUS
			on_ledge = true
			_ledge_dy = float(hit["dy"])
			ledge = true
	if bool(res["hit_y"]) or ledge:
		if fell > 0.0:
			_floor(fell)
		else:
			vel.y = -vel.y * Balance.BALL_WALL
			_thud(absf(fell))
	elif absf(vel.y) > 1.0:
		grounded = false
		on_ledge = false
	if bool(res["hit_x"]):
		var side: int = 1 if vel.x > 0.0 else -1
		var bounce: float = Balance.BALL_BOUNCE_RUBBER if World.rubber_touch(global_position, SIZE, Vector2i(side, 0)) \
				else Balance.BALL_WALL
		_thud(absf(vel.x))
		vel.x = -vel.x * bounce
	if grounded:
		if on_ledge and absf(_ledge_dy) > 0.001:
			# Скат: тяжесть вдоль него катит мячик туда, куда он опускается.
			var along: float = _ledge_dy / sqrt(1.0 + _ledge_dy * _ledge_dy)
			vel.x += GRAVITY * WorldPack.gravity() * along * LEDGE_ROLL * delta
		vel.x = move_toward(vel.x, 0.0, Balance.BALL_ROLL * delta)
	_spin += vel.x * delta / RADIUS
	_touch_heroes()
	_touch_giants()
	_still = _still + delta if grounded and vel.length() < 2.0 else 0.0
	OnScreen.redraw_once(self)


## Пол под мячиком: скорость падения fell px/с. Быстро — отскок, медленно — лёг и катится.
func _floor(fell: float) -> void:
	var bounce: float = Balance.BALL_BOUNCE_RUBBER if World.rubber_touch(global_position, SIZE, Vector2i(0, 1)) \
			else Balance.BALL_BOUNCE
	if fell * bounce < Balance.BALL_REST:
		vel.y = 0.0
		if not grounded:
			_landed()
		grounded = true
		return
	vel.y = -fell * bounce
	vel.x *= Balance.BALL_FLOOR_KEEP
	grounded = false
	_thud(fell)
	_landed()


## Мячик коснулся пола: набивание кончилось — счёт называют тому, кто коснулся последним.
func _landed() -> void:
	_end_juggle()


## Серия набивания кончилась (пол или чужая лапа): счёт — тому, кто коснулся последним.
func _end_juggle() -> void:
	var n: int = juggles
	juggles = 0
	if n < Balance.BALL_JUGGLE_SAY or last_toucher == null or not is_instance_valid(last_toucher):
		return
	if last_toucher.has_method("tell"):
		last_toucher.tell(Tr.pack("Мячик подлетел {n} {times} подряд!", {"n": n, "times": Tr.plural(n, ["раз", "раза", "раз"])}),
				Color(1.0, 0.86, 0.5))


## Под мячиком есть на чём лежать: клетка мира или уступ дома.
func _has_floor() -> bool:
	if World.rect_solid(Rect2(global_position - SIZE * 0.5 + Vector2(0.0, 2.0), SIZE)):
		return true
	return on_ledge and World.ledge_near(global_position.y + RADIUS, global_position.x, RADIUS, LEDGE_HOLD) != INF


## Уступ дома, сквозь который мячик прошёл сверху за этот ход: с from до to ({} — такого нет).
func _ledge_catch(from: Vector2, to: Vector2) -> Dictionary:
	if World.village_houses.is_empty():
		return {}
	return World.ledge_between(from.y + RADIUS, to.y + RADIUS, from.x, to.x, RADIUS)


func _wake() -> void:
	_still = 0.0
	grounded = false
	on_ledge = false


## Герои, чьих касаний мячик слушается: живые, на улице, не «сервер» и не в редакторе.
func _heroes() -> Array:
	var out: Array = []
	for h in (Game.players if not Game.players.is_empty() else [Game.local_player]):
		if h == null or not is_instance_valid(h) or bool(h.get("dead")) or bool(h.get("server_ghost")) \
				or bool(h.get("editing")):
			continue
		if h.has_method("indoors") and h.indoors():
			continue
		out.append(h)
	return out


## Ближайший к точке at герой, с которым играют (живой, на улице), ближе limit px, или null:
## кому Большой Мур и жители отдают пас.
func playmate(at: Vector2, limit: float) -> Node2D:
	var best: Node2D = null
	var best_d: float = limit
	for h in _heroes():
		var d: float = (h as Node2D).global_position.distance_to(at)
		if d < best_d:
			best_d = d
			best = h
	return best


## Котик задел мячик телом: пинок на ходу, удар головой или «наступил».
func _touch_heroes() -> void:
	for h in _heroes():
		var hero: Node2D = h
		if _cd.has(hero.get_instance_id()):
			continue
		var box: Rect2 = Player.box_of(hero).grow(RADIUS - 1.0)
		if box.has_point(global_position):
			_bump(hero)


func _bump(hero: Node2D) -> void:
	var hv: Vector2 = hero.get("vel")
	var rel: Vector2 = global_position - hero.global_position
	var side: float = signf(rel.x) if absf(rel.x) > 0.5 else float(int(hero.get("facing")))
	var half: float = Player.box_of(hero).size.y * 0.5
	var airborne: bool = not grounded and not afloat
	if rel.y < -half + 4.0 and hv.y < 60.0:
		# Мячик над головой: удар головой — вверх, и немного туда, куда идёт котик.
		vel.y = -maxf(Balance.BALL_HEADER, Balance.BALL_HEADER - hv.y * 0.5)
		vel.x = hv.x * 0.7 + side * 25.0
	elif rel.y > half - 4.0 and hv.y > 40.0:
		# Наступил сверху: мячик выскальзывает вбок.
		vel.x = side * 170.0 + hv.x * 0.5
		vel.y = -90.0
	elif absf(hv.x) < 20.0:
		# Котик стоит: мячик отскакивает от него, как от стенки, только мягче.
		if absf(vel.x) < 30.0 and absf(vel.y) < 30.0:
			return   # оба стоят — нечего считать касанием
		vel.x = side * maxf(absf(vel.x) * 0.5, 40.0)
	else:
		# Набежал: мячик берёт скорость котика с прибавкой и подлетает.
		vel.x = hv.x * Balance.BALL_DRIBBLE + signf(hv.x) * 35.0
		vel.y = minf(vel.y, -(95.0 + absf(hv.x) * 0.35))
	_touched(hero, airborne)
	_sound("step", -9.0, 1.7)


## Взмах лапой героя by: мячик летит в сторону dir (Player._kick_ball).
func kick(by: Node2D, dir: Vector2) -> void:
	if net_puppet:
		return
	var airborne: bool = not grounded and not afloat
	var d: Vector2 = dir.normalized() if dir.length() > 0.01 else Vector2(float(int(by.get("facing"))), 0.0)
	vel = d * Balance.BALL_KICK + Vector2(0.0, -110.0)
	_touched(by, airborne)
	_sound("hit", -9.0, 1.5)


## Лапа не героя — Большой Мур, житель (ADR-022, § 9): мячик летит со скоростью v. Серия
## набивания героя на этом кончается (счёт ему называют сразу): чужое касание в неё не идёт.
func bat(by: Node2D, v: Vector2) -> void:
	if net_puppet:
		return
	_end_juggle()
	vel = v.limit_length(Balance.BALL_MAX_SPEED)
	touches += 1
	last_toucher = by
	if by != null and is_instance_valid(by):
		_cd[by.get_instance_id()] = BAT_CD
	_wake()
	_sound("hit", -10.0, 1.3)


## Скорость навеса: мячик, пущенный вверх со скоростью up, упадёт на ту же высоту в dx px по
## горизонтали. Тяжесть — как у мячика в этом мире.
static func lob(dx: float, up: float) -> Vector2:
	var g: float = GRAVITY * WorldPack.gravity()
	return Vector2(dx * g / (2.0 * maxf(up, 1.0)), -up)


## Сколько px по ровному полу прокатится мячик, пущенный со скоростью vx вбок и up вверх: полёт,
## отскоки (каждый — с долей BALL_BOUNCE высоты и BALL_FLOOR_KEEP хода) и качение до остановки.
## Расчёт, а не прогон физики: по нему жители отдают пас так, чтобы мячик лёг у соседа.
static func flat_reach(vx: float, up: float) -> float:
	var g: float = GRAVITY * WorldPack.gravity()
	var v: float = absf(vx)
	var u: float = maxf(up, 1.0)
	var d: float = 0.0
	for _k in 16:
		d += v * 2.0 * u / g
		if u * Balance.BALL_BOUNCE < Balance.BALL_REST:
			break
		u *= Balance.BALL_BOUNCE
		v *= Balance.BALL_FLOOR_KEEP
	return d + v * v / (2.0 * Balance.BALL_ROLL)


## Скорость удара, после которого мячик остановится в dx px по ровному полу: вверх — up, вбок —
## подбором (flat_reach растёт вместе со скоростью). Дальше, чем долетает мячик на предельной
## скорости, не бьёт.
static func lob_to_rest(dx: float, up: float) -> Vector2:
	var want: float = absf(dx)
	var low: float = 0.0
	var high: float = Balance.BALL_MAX_SPEED
	for _k in 24:
		var mid: float = (low + high) * 0.5
		if flat_reach(mid, up) < want:
			low = mid
		else:
			high = mid
	return Vector2(signf(dx) * (low + high) * 0.5, -up)


## Лежит на полу и почти не катится, не в воде: таким его замечают Большой Мур и жители.
## У марионетки клиента — то же самое по строке хоста.
func resting() -> bool:
	return grounded and not afloat and vel.length() < REST_SPEED


## Мячик лежит в постройке — на нажимной плитке, в воротах: его положили в схему или забили,
## и чужие лапы его оттуда не выбивают.
func in_scheme() -> bool:
	return World.machines.has(World.world_to_cell(global_position))


## Большой Мур — мягкая стенка: мячик, который в него летит, отскакивает от пуза с долей
## скорости GIANT_BELLY и падает у лап — оттуда Мур его отобьёт. Лежащий и катящийся прочь
## мячик он не толкает.
func _touch_giants() -> void:
	for g in get_tree().get_nodes_in_group("giant_cat"):
		var cat: CatMob = g as CatMob
		if cat == null or _cd.has(cat.get_instance_id()):
			continue
		var rel: Vector2 = global_position - cat.global_position
		if absf(rel.x) > cat.size.x * 0.5 + RADIUS - 1.0 or absf(rel.y) > cat.size.y * 0.5 + RADIUS - 1.0:
			continue
		var side: float = signf(rel.x) if absf(rel.x) > 0.5 else -signf(vel.x)
		if vel.x * side >= -30.0:
			continue
		vel.x = side * maxf(absf(vel.x) * Balance.GIANT_BELLY, 30.0)
		_cd[cat.get_instance_id()] = 0.35
		bellies += 1
		_sound("step", -12.0, 1.1)


## Ворота выкатывают мячик на поле (ToyGoal): скорость v, мячик просыпается. Касанием героя
## это не считается — счёт набивания не растёт.
func kick_out(v: Vector2) -> void:
	if net_puppet:
		return
	vel = v
	_wake()


func _touched(hero: Node2D, airborne: bool) -> void:
	_cd[hero.get_instance_id()] = Balance.BALL_TOUCH_CD
	touches += 1
	last_toucher = hero
	if airborne:
		juggles += 1
		best_juggle = maxi(best_juggle, juggles)
	_wake()


## Забрать мячик в рюкзак героя hero (E рядом). false — рюкзак полон: мячик остаётся.
func take(hero: Node) -> bool:
	if net_puppet or is_queued_for_deletion() or hero == null:
		return false
	var inv: Inventory = hero.get("inv")
	if inv == null or inv.add(item_id(), 1) > 0:
		return false
	queue_free()
	return true


## Мячик становится предметом на земле (лишний мячик мира).
func to_item() -> void:
	if net_puppet or is_queued_for_deletion():
		return
	var e: ItemEntity = ItemEntity.drop(item_id(), 1, global_position)
	e.vel = Vector2.ZERO
	queue_free()


## Стук о пол или стену: чем быстрее, тем громче; совсем тихий удар молчит.
func _thud(speed: float) -> void:
	if speed < 90.0:
		return
	_sound("boing", lerpf(-22.0, -10.0, clampf(speed / 400.0, 0.0, 1.0)), 1.9)


func _sound(id: String, volume: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, volume, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, volume, pitch)


# ------------------------------------------------------------------ СЕТЬ

## Строка Msg.MOBS: мячик идёт строкой звёздочки с флагом «мячик»; «воткнулась» у него значит
## «лежит» — марионетке тогда не нужна тяжесть.
func net_row() -> Dictionary:
	return {"id": net_id, "pos": global_position, "vel": vel, "reflected": afloat, "stuck": grounded and vel.length() < 2.0,
			"ball": true, "paint": paint, "basket": basket}


func net_apply(row: Dictionary) -> void:
	var to: Vector2 = row["pos"]
	global_position = to if global_position.distance_to(to) > 48.0 else global_position.lerp(to, 0.6)
	vel = row["vel"]
	afloat = bool(row.get("reflected", false))
	grounded = bool(row.get("stuck", false))
	paint = int(row.get("paint", paint))
	basket = bool(row.get("basket", basket))
	queue_redraw()


## Марионетка между строками сети летит сама: тяжесть — как у хоста, столкновений нет
## (следующая строка поправит).
func _puppet_tick(delta: float) -> void:
	if grounded or afloat:
		return
	vel.y = minf(vel.y + GRAVITY * WorldPack.gravity() * delta, Balance.BALL_MAX_SPEED)
	global_position += vel * delta
	_spin += vel.x * delta / RADIUS
	queue_redraw()


# ------------------------------------------------------------------ РИСУНОК

## Мячик 10 × 10: тело, полоса и бок другого цвета (colors: без нашивки — красный с белой
## полосой и синим боком); полоса крутится, когда он катится.
func _draw() -> void:
	if basket:
		_draw_basket()
		return
	var look: Array = colors()
	draw_circle(Vector2.ZERO, RADIUS + 1.0, C_OUT)
	draw_circle(Vector2.ZERO, RADIUS, look[0])
	var a: float = _spin
	var across: Vector2 = Vector2(cos(a), sin(a))
	var along: Vector2 = Vector2(-across.y, across.x)
	# Синий бок — половина круга по одну сторону от полосы.
	var arc: PackedVector2Array = PackedVector2Array()
	for k in 9:
		var t: float = a - PI * 0.5 + PI * float(k) / 8.0
		arc.append(Vector2(cos(t), sin(t)) * RADIUS)
	draw_colored_polygon(arc, look[1])
	draw_line(along * -RADIUS, along * RADIUS, look[2], 2.0)
	draw_rect(Rect2(-3.0, -4.0, 2.0, 2.0), Color(1.0, 1.0, 1.0, 0.85))

const C_BASKET: Color = Color("#E8762C")
const C_SEAM: Color = Color("#3A2420")


## Баскетбольный мяч 10 × 10: оранжевый, тёмные швы — крест и две дуги по бокам — крутятся вместе с ним.
func _draw_basket() -> void:
	draw_circle(Vector2.ZERO, RADIUS + 1.0, C_OUT)
	draw_circle(Vector2.ZERO, RADIUS, C_BASKET)
	var across: Vector2 = Vector2(cos(_spin), sin(_spin))
	var along: Vector2 = Vector2(-across.y, across.x)
	draw_line(along * -RADIUS, along * RADIUS, C_SEAM, 1.0)
	draw_line(across * -RADIUS, across * RADIUS, C_SEAM, 1.0)
	for side in [-1.0, 1.0]:
		var arc: PackedVector2Array = PackedVector2Array()
		for k in 7:
			var t: float = -0.9 + 1.8 * float(k) / 6.0
			arc.append(across * side * (RADIUS * 1.55 - cos(t) * RADIUS * 1.05) + along * sin(t) * RADIUS * 1.05)
		draw_polyline(arc, C_SEAM, 1.0)
	draw_rect(Rect2(-3.0, -4.0, 2.0, 2.0), Color(1.0, 0.92, 0.8, 0.85))
