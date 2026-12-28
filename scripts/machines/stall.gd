class_name Stall
extends MachineBase
## Прилавок (docs/workers.md § 8, этап 2 хозяйства): днём к нему приходят покупатели — по
## одному, до STALL_QUEUE в очереди. Над котиком — что он просит и полоска терпения.
##
##   * Товар лежит в сундуках рядом — покупатель берёт сам и платит. Сундуки считаются
##     вместе, как у ракеты: три яблока в одном и два в другом — это пять. Нет — ждёт: герой
##     успевает принести (E у прилавка отдаёт из рюкзака).
##   * Полоска зелёная — рыбки, сердечко и серия; жёлтая — только рыбки; ушёл — серия
##     обрывается. Три довольных подряд — рыбок в полтора раза больше, шесть — вдвое при личной продаже.
##   * Сердечки копятся в звёзды хозяйства (Farm): заказы дороже, с каждой звездой — ещё работник.
##   * Вечером над прилавком — прогноз: что спросят завтра.
##   * Покупатели приходят, только пока хозяин не дальше STALL_REACH клеток: ушёл далеко —
##     прилавок закрыт, очередь ждёт и никто не обижен. Ночью новых нет.
##   * Хозяин рядом, но не у прилавка (дальше STALL_AT_CELLS клеток): приходит только тот, чей
##     заказ уже лежит в сундуках, — и не обязательно первый по плану дня. Остальные придут,
##     когда хозяин подойдёт к прилавку: встречать их без товара некому.
##   * Продавец (WorkSeller): пришёл покупатель — свободный работник хозяина встаёт за прилавок
##     и отдаёт заказ из сундука рядом. С ним прилавок работает и без хозяина поблизости: тогда
##     приходят только те, чей заказ уже лежит в сундуке, — никто не уходит обиженным.
##
## Покупателей рисует сам прилавок (как нора рисует червя): мобов нет, а идут они по полу
## сбоку от прилавка — по дорожке очереди (lane_of). Считает хост; клиенту — хвост net_state.
## Сердечки, серия и план дня — в Game.farm (Farm).

## Покупатель в очереди: подходит, ждёт, уходит довольным (сердечко), просто с покупкой
## или ни с чем.
enum Cs { NONE, ARRIVE, WAIT, HAPPY, OK, SAD }
## Почему новых покупателей сейчас нет.
enum Why { OPEN, NIGHT, DONE, FAR, SPARE, NOBODY, CLOSED }

const SLOTS: int = Balance.STALL_QUEUE
const NET_HEAD: int = 12
const NET_SLOT: int = 8
## Запись продавца после очереди (WorkSeller.seller_net; равенство сторожит сценарий stall_seller).
const NET_SELLER: int = 6
const NET_QUEUE: int = NET_HEAD + NET_SLOT * SLOTS
const NET_TAIL: int = NET_QUEUE + NET_SELLER
## Терпение по сети — в долях 1/PATIENCE_STEPS (клиент между пакетами считает сам).
const PATIENCE_STEPS: int = 32
## Бит состояния покупателя в записи сети: его заказ лежит в сундуке рядом (PROTO 101).
const NET_GOODS: int = 0x40
## Очередь: первый стоит в FIRST_PX от прилавка, следующие — через GAP_PX (шире облачка).
const FIRST_PX: float = 24.0
const GAP_PX: float = 32.0
## Облачко заказа сдвинуто от прилавка на столько px: не закрывает звёзды и флажок серии.
const BUBBLE_SHIFT: float = 8.0
const WALK_PX: float = 44.0          ## скорость шага покупателя, px/с
const ENTER_PX: float = 56.0         ## подходит с такого расстояния за своим местом
const VIEW_MARGIN: float = 72.0
## Дорожка очереди (аудит декабря 2026, § 13). Раньше покупатели шли по прямой на высоте
## прилавка: стена в пятой клетке от него — третий стоял в камне, ступенька — шёл по воздуху
## или по пояс в земле, яма — шагал над ней. Теперь они идут по полу сбоку от прилавка:
## ступенька на клетку вверх или вниз — шагом; стена, обрыв, вода, лава — конец дорожки. Дальше
## конца покупателя не видно: оттуда он выходит и туда уходит дымком, как работник без дороги.
## Дальше стольких клеток дорожку не ищут: дальше покупатели не ходят (третий подходит со
## 144 px, уходит до 168 px; 11 клеток — 184 px).
const LANE_CELLS: int = 11
## Клеток дорожки хватает на всю очередь: третье место в 88 px, котик шириной 12 px.
const LANE_NEED: int = 6
## На короткой дорожке очередь теснее, но не теснее стольких px: котик шириной 12 px.
const GAP_MIN_PX: float = 14.0
## Тесная очередь: облачко каждого второго выше на столько px — заказы не закрывают друг друга.
const BUBBLE_LIFT: float = 22.0
## Покупатель скрылся за концом дорожки: дымок виден, пока он не отошёл на столько px.
const SMOKE_PX: float = 24.0
## На ступеньку вверх котик поднимается за столько px до того, как упрётся в неё носом, и
## на столько же px отходит от неё, сходя вниз: шагом, а не сквозь угол.
const STEP_PX: float = 8.0

const C_WOOD: Color = Color("#B07A48")
const C_WOOD_D: Color = Color("#7A5230")
const C_WOOD_HI: Color = Color("#D8A66C")
const C_CLOTH: Color = Color("#F4EAD8")
const C_CLOTH_R: Color = Color("#E0483E")
const C_GOLD: Color = Color("#FFD24A")
const C_STAR_OFF: Color = Color(0.16, 0.13, 0.17, 0.85)
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_GREEN: Color = Color("#5CC870")
const C_YELLOW: Color = Color("#F2C84A")
const C_LATE: Color = Color("#E8704A")
const C_HEART: Color = Color("#FF6A8A")
const C_FISH: Color = Color("#6FB8E8")
const C_OUT: Color = Color("#2A1E24")

## Хозяину, когда оставшихся покупателей встречать некому: иначе тишина у прилавка читается
## как «покупатели кончились». Первый раз за игру — что с этим делать, дальше — коротко, что
## просят: по строке на покупателя, как прежнее «У прилавка Сметанка: просит…».
const NOTE_WAIT_FIRST: String = "Покупатели ждут тебя у прилавка: просят %s. Положи товар в сундук рядом — придут и без тебя."   # i18n: таблица
const NOTE_WAIT: String = "У прилавка ждут тебя: просят %s."   # i18n: таблица
## Первый прилавок: ребёнок поставил его ночью, за 17 секунд до рассвета, игра промолчала, а
## первый покупатель попросил то, чего у него не было, — ушёл и не продал ничего (запись
## 21.12.2026). Теперь сказано, когда ждать, а до первой продажи просят то, что уже в рюкзаке.
const NOTE_FIRST_DAY: String = "Прилавок открыт! Первый покупатель уже идёт — подожди его рядом."   # i18n: таблица
const NOTE_FIRST_NIGHT: String = "Ночью покупатели спят. Утром придёт первый — подожди его у прилавка."   # i18n: таблица

## Урожай, до которого прилавок не достаёт (far_harvest): сколько плодов — уже потеря, сколько своих под
## боком — потери нет, и раз в сколько секунд игры считать.
const FAR_HARVEST: int = 60
const FAR_NEAR: int = 10
const FAR_SEC: float = 2.0
## С этой звезды среди покупателей есть те, кто платит за двойную порцию урожая (Farm.make_plan).
const FAR_STARS: int = 3
const FAR_WORD: String = "урожай лежит далеко, прилавок его не видит. Сними прилавок и поставь рядом с ящиком урожая"   # i18n: таблица

## Чей прилавок: uid профиля (−1 — ничей, 0 — из одиночной игры), ник для подписи.
var owner_uid: int = -1
var owner_nick: String = ""
## С какой стороны очередь: −1 — слева, 1 — справа (решает первый покупатель).
var side: int = -1
var why: int = Why.NOBODY
## Очередь: словари {st, who, id, n, price, left, full, t, pay, x}.
var queue: Array = []
## Зеркало Farm для рисунка и подсказок (клиенту приходит по сети).
var hearts: int = 0
var streak: int = 0
var came: int = 0
var plan_size: int = 0
var forecast: Array = []
var has_chest: bool = false
## Место продавца: работник хозяина встаёт за прилавок, когда пришли покупатели (WorkSeller).
var seller: WorkSeller = null
## Хозяин далеко, прилавок держит продавец (хост): покупатели приходят только за тем, что
## лежит в сундуке, и берут товар только из его лап.
var remote: bool = false
## Хозяин не у прилавка (хост): далеко или просто дальше STALL_AT_CELLS клеток. Покупатель,
## чьего заказа нет в сундуках, не приходит.
var owner_away: bool = false
## Очередь пуста, а оставшихся покупателей дня встречать некому: товара в сундуках нет,
## хозяин не у прилавка. Для доски хозяйства и подсказок; клиенту — битом записи сети.
var waits_owner: bool = false
## О каком покупателе дня хозяину уже сказано «ждут тебя» (день × 16 + номер; _tell_wait).
var _wait_told: int = -1
var _far: Chest = null
var _far_at: float = -1.0
## Пол дорожки очереди: px от середины прилавка вниз до ног в клетках 0…n по стороне side
## (0 — клетка самого прилавка). Пересчёт — раз в полсекунды, пока есть очередь.
var _lane: PackedFloat32Array = PackedFloat32Array([8.0])
## Дорожка упёрлась в стену, обрыв, воду или лаву раньше LANE_CELLS клеток.
var _lane_cut: bool = false
var _lane_side: int = 0
var _lane_t: float = 0.0
var _next_t: float = 0.0
var _slow_t: float = 0.0
var _serve_t: float = 0.0
var _t: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	kind = "Stall"
	z_index = 3
	beam_passer = true   # луч доходит до beam_pass: это приказ прилавку и продавцу
	beam_logic = true
	seller = WorkSeller.new()
	seller.stall = self
	add_child(seller)


func has_time_animation() -> bool:
	return not queue.is_empty()


## Луч у прилавка (ADR-036): красный — закрыт для новых покупателей, пришедших обслужат; зелёный —
## продавец встаёт за прилавок сразу.
func beam_reset_inputs() -> void:
	seller.beam_reset_inputs()


func beam_pass(in_dir: int, color: int) -> Array:
	return seller.beam_pass(in_dir, color)


# ------------------------------------------------------------------ ХОЗЯИН

func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


## Хозяин ли hero — для того, кто считает. Прилавок из одиночной игры (хозяин 0) — героя
## этого компьютера: его хозяйство переезжает на uid профиля.
func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		if Game.farm.has(0) and not Game.farm.has(uid):
			Game.farm[uid] = Game.farm[0]
			Game.farm.erase(0)
		owner_uid = uid
		return true
	return false


func mine(hero) -> bool:
	if owner_uid < 0:
		return false
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


## Игрок поставил прилавок: он помнит, чей.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	# Первый покупатель — не сразу: иначе прилавок переставляли бы, чтобы не ждать.
	_rng.seed = hash([cell, Game.day_number, World.world_seed])
	_next_t = _rng.randf_range(float(Balance.STALL_FIRST[0]), float(Balance.STALL_FIRST[1]))
	_slow_t = 0.0
	# Работник снятого места, которому некуда было перейти, встаёт за прилавок — если этот
	# прилавок работает (у запасного стоять незачем).
	seller.follow_stall()
	if Net.is_authority() and _is_primary(Farm.state(owner_uid)):
		seller.stamp(hero)
		_tell_first(hero)
	queue_redraw()


## Строка тому, кто поставил свой первый прилавок: когда придёт покупатель. Один раз за игру:
## переставил — не повторяем.
func _tell_first(hero) -> void:
	if int(Farm.state(owner_uid)["sold"]) > 0 or hero == null or not hero.has_method("tell") or hero.has_meta("stall_first_taught"):
		return
	hero.set_meta("stall_first_taught", true)
	hero.tell(NOTE_FIRST_NIGHT if Game.is_night() else NOTE_FIRST_DAY, Color(0.85, 0.9, 1.0))


func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color = Color(1.0, 0.9, 0.6)) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## Хозяин в игре и не дальше STALL_REACH клеток.
func _owner_near() -> bool:
	var h: Node2D = _owner_hero()
	if h == null:
		return false
	var d: Vector2 = (h.global_position - global_position).abs()
	var reach: float = float(Balance.STALL_REACH * World.TILE)
	return d.x <= reach and d.y <= reach


## Хозяин у прилавка: ближе STALL_AT_CELLS клеток — он сам встречает покупателей. Есть кому
## встать за прилавок (продавец тут или придёт сам) — «у прилавка» значит у самого прилавка,
## ближе STALL_SELF_CELLS клеток: хозяин, который работает по соседству, торговлю не ведёт, и
## за товаром, которого в сундуках нет, никто не приходит.
func _owner_at() -> bool:
	var h: Node2D = _owner_hero()
	if h == null:
		return false
	var d: Vector2 = (h.global_position - global_position).abs()
	var cells: int = Balance.STALL_SELF_CELLS if _seller_ready() else Balance.STALL_AT_CELLS
	var reach: float = float(cells * World.TILE)
	return d.x <= reach and d.y <= reach


## Номер первого из оставшихся покупателей плана (с k-го), чей заказ уже лежит в сундуках
## рядом. −1 — такого нет. Товар, за которым в очереди уже стоят, в счёт не идёт: два
## покупателя на пять углей вдвоём не придут.
func _stocked_from(plan: Array, k: int) -> int:
	var promised: Dictionary = {}
	for c in queue:
		if int(c["st"]) == Cs.WAIT or int(c["st"]) == Cs.ARRIVE:
			promised[int(c["id"])] = int(promised.get(int(c["id"]), 0)) + int(c["n"])
	for j in range(k, plan.size()):
		var id: int = int(plan[j][0])
		if goods(id) >= int(plan[j][1]) + int(promised.get(id, 0)):
			return j
	return -1


## Товары «с полки», которые этому хозяину уже под силу: их спрашивают и без запаса (Farm.make_plan).
## Каучук — когда у хозяина растёт роща: RUBBER_GROVE взрослых деревьев, посаженных им самим (где
## угодно) или другим котиком не дальше RUBBER_NEAR клеток от прилавка. Ребёнок вырастил два дерева, а сок
## не спросили ни разу (запись прогона, 23.12.2026). Дикие деревья у лагеря не в счёт: новичок ещё не
## знает, что с ними делать.
const RUBBER_GROVE: int = 2
const RUBBER_NEAR: int = 40


func open_goods() -> Array:
	if not Biomes.rubber_grows(World.biome):
		return []
	var hero = _owner_hero()
	var nick: String = String(hero.nick) if hero != null and hero.get("nick") != null else ""
	var trees: int = 0
	for p in World.plants:
		if not is_instance_valid(p) or (p as Plant).kind != "rubber" or not (p as Plant).alive or not (p as Plant).grown():
			continue
		var mine: bool = nick != "" and (p as Plant).by == nick
		var off: Vector2i = World.world_to_cell((p as Plant).global_position) - cell
		if mine or ((p as Plant).by != "" and maxi(absi(off.x), absi(off.y)) <= RUBBER_NEAR):
			trees += 1
			if trees >= RUBBER_GROVE:
				return [IDs.I.LATEX]
	return []


## Продавец за прилавком или идёт сюда: не спит и получил рыбку за смену.
func seller_active() -> bool:
	return seller != null and seller.worker > 0 and (seller.state == Workplace.St.IDLE
			or seller.state == Workplace.St.WORK or seller.state == Workplace.St.COME)


## Может ли прилавок работать, пока хозяин далеко: хозяин в игре, а за прилавком продавец —
## или у хозяина есть работник, который придёт сюда сам, когда появится покупатель.
func _seller_ready() -> bool:
	return (_owner_hero() != null or Game.fair.sites.bot_id(owner_uid) != 0 or Game.fair.runs_shop(owner_uid)) \
			and (seller_active() or Workers.pool_ready(seller))


## Работает один прилавок хозяина: тот, что поставлен первым (Farm помнит его клетку).
func _is_primary(st: Dictionary) -> bool:
	var c = st.get("cell", Vector2i(-1, -1))
	if c is Vector2i and c != cell:
		var other = World.machines.get(c)
		if other is Stall and is_instance_valid(other) and not other.is_queued_for_deletion() \
				and (other as Stall).owner_uid == owner_uid:
			return false
	st["cell"] = cell
	return true


# ------------------------------------------------------------------ СЧЁТ (ХОСТ)

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	_walk(delta)
	if not Net.is_authority():
		_client_tick(delta)
		return
	# Снятый прилавок живёт до конца кадра: покупателей он уже не зовёт.
	if _destroyed:
		return
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 0.5
		_refresh()
	if why == Why.FAR or why == Why.SPARE or why == Why.NOBODY:
		return
	_tick_queue(delta)
	_tick_arrivals(delta)


## Раз в полсекунды: открыт ли прилавок, новый ли день, что показать клиенту.
func _refresh() -> void:
	var was: Array = [why, hearts, streak, forecast.size(), has_chest]
	has_chest = Workplace.chest_near(cell) != null
	if owner_uid < 0:
		why = Why.NOBODY
		return
	var st: Dictionary = Farm.state(owner_uid)
	seller.follow_stall()
	remote = not _owner_near()
	owner_away = remote or not _owner_at()
	if not _is_primary(st):
		why = Why.SPARE
	elif remote and not _seller_ready():
		why = Why.FAR
	else:
		if int(st["day"]) != Game.day_number:
			Farm.roll_day(owner_uid, Game.day_number, stock(), open_goods())
			_rng.seed = hash([cell, Game.day_number, World.world_seed])
			_next_t = _rng.randf_range(float(Balance.STALL_FIRST[0]), float(Balance.STALL_FIRST[1]))
		if Game.is_night():
			why = Why.NIGHT
		elif int(st["came"]) >= (st["plan"] as Array).size():
			why = Why.DONE
		else:
			why = Why.CLOSED if seller.stop_lit() else Why.OPEN
	hearts = int(st["hearts"])
	streak = int(st["streak"])
	came = int(st["came"])
	plan_size = (st["plan"] as Array).size()
	var waits: bool = why == Why.OPEN and owner_away and queue.is_empty() and came < plan_size \
			and _stocked_from(st["plan"], came) < 0
	if waits != waits_owner:
		waits_owner = waits
		queue_redraw()
	# Хозяин в двух шагах — зовём словами; ушёл далеко (прилавок держит продавец) — не дёргаем.
	if waits and not remote:
		_tell_wait(st)
	# Прогноз — когда сегодняшние покупатели кончились: вечером и ночью.
	var show: bool = why == Why.NIGHT or why == Why.DONE or ((why == Why.OPEN or why == Why.CLOSED) and Game.is_dusk())
	forecast = [] if not show else (Farm.forecast(owner_uid) if Farm.has_next(owner_uid) \
			else Farm.forecast(owner_uid, stock(), open_goods()))
	# Есть ли заказ покупателя в сундуках рядом: без хозяина тот, кому нечего продать, ждёт
	# без обид (_tick_queue), а клиенту это уходит записью сети.
	for c in queue:
		var st_c: int = int(c["st"])
		c["goods"] = (st_c != Cs.WAIT and st_c != Cs.ARRIVE) or goods(int(c["id"])) >= int(c["n"])
	if was != [why, hearts, streak, forecast.size(), has_chest]:
		queue_redraw()


func _tick_queue(delta: float) -> void:
	var done: Array = []
	for c in queue:
		match int(c["st"]):
			Cs.ARRIVE:
				c["t"] = float(c["t"]) - delta
				if float(c["t"]) <= 0.0:
					c["st"] = Cs.WAIT
					c["t"] = 0.0
			Cs.WAIT:
				c["t"] = float(c["t"]) + delta
				# Хозяина у прилавка нет, а заказа в сундуках нет: покупатель ждёт без обид,
				# как у закрытого прилавка, — отдать ему нечего. К ночи идёт домой, тоже без обид.
				if _held(c):
					if Game.is_night():
						_go_home(c)
					continue
				c["left"] = float(c["left"]) - delta
				if float(c["left"]) <= 0.0:
					_walk_away(c)
			_:
				c["t"] = float(c["t"]) - delta
				if float(c["t"]) <= 0.0:
					done.append(c)
	for c in done:
		queue.erase(c)
	if not done.is_empty():
		queue_redraw()
	_serve_t -= delta
	if _serve_t <= 0.0:
		_serve_t = 0.5
		_serve_from_chest()


## Строка хозяину: покупатели ждут его у прилавка. По разу на покупателя дня: хозяин, который
## ходит туда-сюда через границу «у прилавка», одну и ту же строку дважды не получит.
func _tell_wait(st: Dictionary) -> void:
	var key: int = int(st["day"]) * 16 + int(st["came"])
	if key == _wait_told:
		return
	var boss: Node2D = _owner_hero()
	if boss == null or not boss.has_method("tell"):
		return
	_wait_told = key
	var asks: String = Farm.rest_word(owner_uid)
	if boss.has_meta("stall_wait_taught"):
		boss.tell(Tr.pack(NOTE_WAIT, [asks]), Color(0.85, 0.9, 1.0))
		return
	boss.set_meta("stall_wait_taught", true)
	boss.tell(Tr.pack(NOTE_WAIT_FIRST, [asks]), Color(0.85, 0.9, 1.0))


## Терпение покупателя стоит: его заказа в сундуках рядом нет, а хозяин далеко — или
## покупатель пришёл сам, когда хозяина у прилавка не было (solo): он шёл за товаром из
## сундука, и не его вина, что товар успели забрать.
func _held(c: Dictionary) -> bool:
	return (remote or bool(c.get("solo", false))) and not bool(c.get("goods", true))


func _tick_arrivals(delta: float) -> void:
	if why != Why.OPEN or queue.size() >= SLOTS:
		return
	_next_t -= delta
	if _next_t > 0.0:
		return
	var st: Dictionary = Farm.state(owner_uid)
	var plan: Array = st["plan"]
	var k: int = int(st["came"])
	if k >= plan.size():
		return
	# Хозяин не у прилавка: приходит только тот, чей заказ уже лежит в сундуках, — возьмёт сам
	# или из лап продавца. Первым зовём такого, даже если по плану он дальше: раньше покупатель
	# без товара в начале плана держал за собой всех, и без хозяина прилавок простаивал.
	if owner_away:
		var j: int = _stocked_from(plan, k)
		if j < 0:
			_next_t = 1.0
			return
		if j != k:
			# Остальные сохраняют свой порядок: позванный просто встаёт вперёд.
			var first: Array = plan[j]
			plan.remove_at(j)
			plan.insert(k, first)
	elif int(st["sold"]) == 0:
		_ask_for_carried(plan, k)
	st["came"] = k + 1
	came = k + 1
	_next_t = _rng.randf_range(float(Balance.STALL_EVERY[0]), float(Balance.STALL_EVERY[1]))
	_arrive(int(plan[k][0]), int(plan[k][1]), int(plan[k][2]))


## Хозяин у прилавка ещё ничего не продал: k-й покупатель плана просит то, что у хозяина уже
## есть в рюкзаке, — так первая продажа удаётся сразу. Заказ и так лежит в сундуке или в
## рюкзаке — не трогаем. Цена прежняя, поэтому доход дня не меняется.
func _ask_for_carried(plan: Array, k: int) -> void:
	var hero: Node2D = _owner_hero()
	if hero == null or hero.get("inv") == null:
		return
	var promised: Dictionary = {}
	for c in queue:
		if int(c["st"]) == Cs.WAIT or int(c["st"]) == Cs.ARRIVE:
			promised[int(c["id"])] = int(promised.get(int(c["id"]), 0)) + int(c["n"])
	var spare: Callable = func(id: int) -> int:
		return int(hero.inv.count_of(id)) - int(promised.get(id, 0))
	var id0: int = int(plan[k][0])
	if int(spare.call(id0)) >= int(plan[k][1]) or _stocked_from([plan[k]], 0) == 0:
		return
	var order: Array = Farm.carried_order(World.biome, Farm.stars(int(Farm.state(owner_uid)["hearts"])),
			int(plan[k][2]), spare, open_goods())
	if not order.is_empty():
		plan[k] = order


## Пришёл покупатель: встаёт в конец очереди. Товара в сундуке нет — хозяину строка.
func _arrive(id: int, n: int, price: int) -> Dictionary:
	if queue.is_empty():
		side = _free_side()
	var who: int = _rng.randi() % Farm.NAMES.size()
	while _in_queue(who):
		who = (who + 1) % Farm.NAMES.size()
	var full: float = _rng.randf_range(float(Balance.STALL_PATIENCE[0]), float(Balance.STALL_PATIENCE[1]))
	var c: Dictionary = {"st": Cs.ARRIVE, "who": who, "id": id, "n": n, "price": price, "left": full, "full": full,
			"t": Balance.STALL_ARRIVE, "pay": 0, "x": -1.0, "solo": owner_away}
	queue.append(c)
	_sound("cat_meow", -13.0, _rng.randf_range(1.15, 1.45))
	c["goods"] = goods(id) >= n
	if not bool(c["goods"]):
		var boss: Node2D = _owner_hero()
		var asks: Array = [Farm.customer_word(who), Farm.order_word(id, n)]
		# До первой продажи — и что делать: заказ у хозяина уже в рюкзаке.
		if int(Farm.state(owner_uid)["sold"]) == 0 and boss != null and boss.get("inv") != null \
				and int(boss.inv.count_of(id)) >= n:
			_tell_owner(Tr.pack("У прилавка %s: просит %s. У тебя это есть — подойди и отдай!", asks))
		else:
			_tell_owner(Tr.pack("У прилавка %s: просит %s.", asks))
	queue_redraw()
	return c


## Что лежит в сундуках рядом: {предмет: сколько}. По этому половина завтрашних покупателей
## просит то, что в лавке есть (Farm.make_plan).
func stock() -> Dictionary:
	var out: Dictionary = {}
	for m in _stores():
		for s in (m as Chest).slots:
			if not s.is_empty():
				out[int(s.id)] = int(out.get(int(s.id), 0)) + int(s.count)
	return out


## Сколько товара id во всех сундуках рядом (не дальше WORK_CHEST_CELLS клеток) — вместе, как
## у ракеты (Mail.ready) и в плане дня (stock). Раньше заказ брался из одного сундука, где
## товара хватало целиком: три яблока в одном и два в другом план считал пятью, покупатель
## «Яблоко × 5» приходил — и взять их не мог (#1281). А ещё раньше прилавок смотрел только в
## один ближайший сундук.
func goods(id: int) -> int:
	var n: int = 0
	for m in _stores():
		n += chest_count(m, id)
	return n


## Забрать n товара id из сундуков рядом, ближние первыми (хост). По сети едет новое содержимое
## каждого сундука. Возвращает число подтверждённых плодов (если verify), −1 если заказа нет.
func _take_goods(id: int, n: int, verify: bool = false) -> int:
	if n <= 0:
		return -1
	var stores: Array = _stores()
	var have: int = 0
	for m in stores:
		have += chest_count(m, id)
	if have < n:
		return -1
	var left: int = n
	var crop: int = 0
	for m in stores:
		if left <= 0:
			break
		var here: int = mini(left, chest_count(m, id))
		if here <= 0:
			continue
		crop += chest_take(m, id, here, verify and (m as Chest).stores_garden_crop(owner_uid))
		InvOps.chest_changed(m)
		left -= here
	return crop


## Сундуки рядом, из которых прилавок берёт товар, ближние первыми. Сундук ушедшего хозяина
## чужому прилавку товар не отдаёт (Chest.gives_to): иначе его вещи продавал бы сосед.
func _stores() -> Array:
	var out: Array = []
	for m in Workplace.chests_near(cell):
		if (m as Chest).gives_to(self):
			out.append(m)
	return out


## Урожай лежит там, куда прилавок не достаёт: ближний ящик своих корзин, где плодов хотя бы половина
## FAR_HARVEST, — если во всех таких вместе их не меньше FAR_HARVEST, а в сундуках самого прилавка почти
## нет (null — всё в порядке). Игра ребёнка 25.12.2026: пять корзин сложили пятьсот плодов в ящики за
## девять клеток и дальше, прилавок их не видел, просил камень — и выручка дня упала с восьми рыбок до
## трёх, а сказать об этом было некому. Почта рядом с ящиком или плод нужен котолёту — это запас, не затор.
func far_harvest() -> Chest:
	if _far_at >= 0.0 and Game.game_time >= _far_at and Game.game_time - _far_at < FAR_SEC \
			and (_far == null or (is_instance_valid(_far) and not _far.is_queued_for_deletion())):
		return _far
	_far_at = Game.game_time
	_far = _find_far()
	return _far


func _find_far() -> Chest:
	if owner_uid < 0 or why == Why.SPARE or why == Why.NOBODY or Game.fair.sites.bot_id(owner_uid) != 0:
		return null
	var sells: Dictionary = {}
	for row in Farm.goods(World.biome, Farm.stars(hearts)):
		var id: int = int(row[0])
		if _is_harvest(id):
			sells[id] = 0
	var near: int = 0
	var mine_boxes: Array = _stores()
	for m in mine_boxes:
		for id in sells:
			near += chest_count(m, id)
	if near >= FAR_NEAR:
		return null
	# У новичка покупатели платят по рыбке, а камень и уголь на полке уже есть: урожай выручки не прибавит.
	if Farm.stars(hearts) < FAR_STARS and _covers_plain(mine_boxes):
		return null
	var pads: Array = World.machines.values().filter(func(m) -> bool:
		return is_instance_valid(m) and m is MailPad and (m as MailPad).owner_uid == owner_uid)
	var seen: Dictionary = {}
	var total: int = 0
	var best: Chest = null
	for w in Workers.places():
		if not (w is WorkBasket) or w.owner_uid != owner_uid or w.worker <= 0:
			continue
		for m in Workplace.chests_near(w.cell):
			var box: Chest = m
			if seen.has(box) or mine_boxes.has(box) or not box.gives_to(self):
				continue
			seen[box] = true
			if pads.any(func(p) -> bool: return cells_to(p.cell, box.cell) <= Balance.WORK_CHEST_CELLS):
				continue
			var n: int = 0
			for id in sells:
				var here: int = chest_count(box, id)
				sells[id] = int(sells[id]) + here
				n += here
			if n * 2 >= FAR_HARVEST and (best == null or cells_to(cell, box.cell) < cells_to(cell, best.cell)):
				best = box
	# Чего ещё ждёт котолёт — это груз, а не товар.
	for id in sells:
		total += maxi(0, int(sells[id]) - (Game.voyage._kept(id) if Game.voyage != null else 0))
	return best if total >= FAR_HARVEST else null


static func cells_to(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Хватит ли товара по рыбке из сундуков mine на целый день.
static func _covers_plain(mine_boxes: Array) -> bool:
	var orders: int = 0
	for row in Farm.goods(World.biome, 1):
		for m in mine_boxes:
			orders += chest_count(m, int(row[0])) / int(row[1])
	return orders >= (Farm.PLANS[0] as Array).size()


## Совет хозяину: что сделать, чтобы урожай пошёл в продажу ("" — советовать нечего). Говорят прилавок
## и корзина, чей ящик он не видит.
func far_word() -> String:
	return Tr.word(FAR_WORD) if far_harvest() != null else ""


## Прилавок хозяина uid, который торгует (null — такого нет).
static func open_of(uid: int) -> Stall:
	for m in World.machines.values():
		if is_instance_valid(m) and m is Stall and (m as Stall).owner_uid == uid and (m as Stall).why != Why.SPARE \
				and not m.is_queued_for_deletion():
			return m
	return null


func _in_queue(who: int) -> bool:
	for c in queue:
		if int(c["who"]) == who:
			return true
	return false


## Где встать очереди: где дорожка длиннее (хватает на всю очередь — дальше не важно), а при
## равной — где у прилавка нет построек: котик не стоит перед сундуком. Раньше сторону решали
## три клетки у прилавка, и очередь уходила в стену в четырёх клетках от него.
func _free_side() -> int:
	var score: Array = [0, 0]
	for i in 2:
		var s: int = -1 if i == 0 else 1
		var room: int = lane_cells(lane_of(cell, s))
		var free: int = 0
		for k in range(1, mini(room, 3) + 1):
			if World.machines.has(cell + Vector2i(s * k, 0)):
				break
			free += 1
		score[i] = mini(room, LANE_NEED) * 4 + free
	return 1 if int(score[1]) > int(score[0]) else -1


static func chest_count(chest: Chest, id: int) -> int:
	var n: int = 0
	for s in chest.slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


static func chest_take(chest: Chest, id: int, n: int, verify: bool = false) -> int:
	var left: int = n
	var crop: int = 0
	for s in chest.slots:
		if left <= 0:
			break
		if not s.is_empty() and s.id == id:
			if verify:
				# Смешанную стопку не выдаём за чистый урожай: считаем только то,
				# что точно не могло быть ручным товаром. Обычный порядок выдачи сохраняется.
				crop += maxi(0, mini(left, s.count) - (s.count - s.garden_crop))
			left -= s.take(left)
	chest.queue_redraw()
	return crop


## Кому можно отдать заказ из сундука рядом: первый в очереди, кто ждёт у прилавка (arriving —
## и тот, кто ещё подходит) и чей товар в сундуках есть. {} — некому.
func servable(arriving: bool) -> Dictionary:
	for c in queue:
		var st: int = int(c["st"])
		if (st == Cs.WAIT or (arriving and st == Cs.ARRIVE)) and goods(int(c["id"])) >= int(c["n"]):
			return c
	return {}


## Продавец отдаёт заказ покупателю c из сундука рядом (хост). false — покупатель уже ушёл
## или товар из сундука забрали, либо выручку некуда положить.
func seller_sell(c: Dictionary) -> bool:
	if c.is_empty() or int(c["st"]) != Cs.WAIT or not queue.has(c):
		return false
	var hero: Node2D = _owner_hero()
	# Без хозяина остаток в кошелёк не отправить. Проверяем всю сумму
	# перед выдачей товара, включая надбавку за серию. Покупатель уйдёт без штрафа.
	if hero == null:
		var payout: int = Farm.sale_halves(Farm.state(owner_uid), int(c["price"]), true) / 2
		if seller.linked_pail() == null or FishPail.room_of(owner_uid) < payout:
			_go_home(c)
			return false
	var item: int = int(c["id"])
	var measured: bool = seller.worker > 0 and seller.paid_day == Game.day_number \
			and Game.rivalry_tracks(owner_uid) and _is_harvest(item)
	var crop: int = _take_goods(item, int(c["n"]), measured)
	if crop < 0:
		return false
	_sell(c, hero, false, true, crop if measured else -1)
	return true


## Продажа камня или товара мастера — нормальная работа, но не повод советовать разделить урожай.
static func _is_harvest(id: int) -> bool:
	return Farm.is_harvest(id)


## Покупатели берут товар из сундуков рядом сами — по одному за раз, первый в очереди первым.
## За прилавком продавец (или идёт сюда) — заказ отдаёт он; хозяин далеко — тоже только он.
func _serve_from_chest() -> void:
	if remote or seller_active():
		return
	for c in queue:
		if int(c["st"]) != Cs.WAIT or float(c["t"]) < Balance.STALL_SERVE:
			continue
		if _take_goods(int(c["id"]), int(c["n"])) < 0:
			continue
		_sell(c, _owner_hero(), false)
		return


## Покупка: рыбки — hero (хозяину или тому, кто отдал товар из лап), сердечко и серия —
## хозяйству. Продал продавец (by_seller) — выручка ложится в казну: в копилку хозяина рядом,
## а полна — в другую его копилку (FishPail.bank). Из казны работники берут рыбку за смену, и
## хозяйство платит им само. Раньше рыбки шли только в кошелёк, копилка пустела, и работники
## садились ждать, пока хозяин её наполнит (плейтест, декабрь 2026: прилавок +4, зарплата −5,
## копилка — ноль). Копилки полны или прилавок вне их зон — рыбки хозяину, как у рыбака и почты.
func _sell(c: Dictionary, hero, by_hand: bool, by_seller: bool = false, crop: int = -1) -> void:
	var green: bool = float(c["left"]) / maxf(1.0, float(c["full"])) > Balance.STALL_GREEN
	var first: bool = int(Farm.state(owner_uid)["sold"]) == 0
	var res: Dictionary = Farm.sale(owner_uid, int(c["price"]), green, by_seller)
	# Книга товаров (#1371): этот товар продан впервые — отметка, и хозяину об этом строка.
	var new_good: bool = Farm.book_note(owner_uid, int(c["id"]))
	c["st"] = Cs.HAPPY if green else Cs.OK
	c["t"] = Balance.STALL_LEAVE
	c["pay"] = int(res["pay"])
	hearts = int(Farm.state(owner_uid)["hearts"])
	streak = int(res["streak"])
	var to_hero: int = int(res["pay"])
	if by_seller:
		var banked: int = FishPail.bank(seller.linked_pail(), owner_uid, to_hero)
		to_hero -= banked
		if banked > 0 and hero != null and is_instance_valid(hero) and not hero.has_meta("till_taught") \
				and hero.has_method("tell"):
			hero.set_meta("till_taught", true)
			hero.tell("Выручку продавец кладёт в копилку: из неё работники берут рыбку за смену. Копилки полны — рыбки идут тебе.",
					Color(0.75, 1.0, 0.7))
	var moved_to_wallet: bool = Game.give_fish(hero, to_hero, "", 0, "stall")
	var arrival: int = int(res["pay"]) - (0 if moved_to_wallet else to_hero)
	# В зачёт ярмарки (ADR-034) — всё, что прилавок продал из сундука: продавец или покупатель сам.
	# Раньше без продавца смена давала ноль, хотя хозяйство стояло и рыбки шли (запись прогона ребёнка,
	# 23.12.2026: прилавок 6, ярмарка 0). Продажа из лап — труд хозяина, её не считаем.
	if not by_hand:
		Game.fair.record(owner_uid, "stall", arrival)
		if is_instance_valid(Game.star_echo):
			Game.star_echo.worked(self)
	if crop >= 0:
		Game.rivalry.note_market_sale(Game.day_number, arrival, crop == int(c["n"]))
	# В книгу хозяйства — то, что получил хозяин (товарищу, отдавшему товар из лап, — мимо).
	if not by_hand or hero == null or not is_instance_valid(hero) or is_owner(hero):
		Farm.note(owner_uid, "stall", int(res["pay"]))
	_sound("coin", -9.0, 1.0 + 0.06 * float(mini(streak, 8)))
	var said: String = ""   # ключ или Tr.pack: хозяин прилавка бывает героем клиента
	if int(res["star"]) > 0:
		said = Tr.pack("Прилавок получил звезду %d из %d! Открылось: %s.", [int(res["star"]), Farm.STARS_MAX,
				Tr.word(String(Farm.STAR_GIFTS[int(res["star"]) - 1]))])
	elif green and streak == int(Balance.STALL_STREAK[0]):
		said = Tr.pack("Серия %d! Рыбок теперь в полтора раза больше — не упусти покупателя.", [streak])
	elif green and streak == int(Balance.STALL_STREAK[1]):
		said = _series_pack()
	elif first:
		# Целая строка — ключ: её переводит тот, кто покажет (p.tell, _tell_owner).
		said = "Первая покупка! Успевай, пока полоска зелёная: сердечки ведут к звезде, а три довольных подряд — рыбок в полтора раза больше."   # i18n: таблица
	elif not green:
		said = "Покупатель заждался: рыбки есть, а сердечка нет."   # i18n: таблица
		if new_good:
			said = Tr.join([Tr.word(said), book_line(int(c["id"]))], " ")
	elif new_good:
		said = book_line(int(c["id"]))
	elif by_hand and hero != null and not is_owner(hero):
		said = Tr.pack("%s: спасибо! Рыбки — тебе, сердечко — прилавку.", [Farm.customer_word(int(c["who"]))])
	if said != "":
		if by_hand and hero != null and is_instance_valid(hero) and hero.has_method("tell"):
			hero.tell(said, Color(0.75, 1.0, 0.7))
		else:
			_tell_owner(said, Color(0.75, 1.0, 0.7))
	queue_redraw()


## «Новая отметка в книге товаров: Стекло (8 из 21).» — строка хозяину о первой продаже товара
## id (#1371). Tr.pack: хозяин прилавка бывает героем клиента, и переводит строку он сам.
func book_line(id: int) -> String:
	var count: Array = Farm.book_count(Farm.book_of(owner_uid))
	return Tr.pack("Новая отметка в книге товаров: %s (%d из %d).", [Tr.word(DB.item_name(id)), int(count[0]),
			int(count[1])])


## Ждал без хозяина до ночи: идёт домой ни с чем, но без обид — серия и сердечки целы.
func _go_home(c: Dictionary) -> void:
	c["st"] = Cs.SAD
	c["t"] = Balance.STALL_LEAVE
	queue_redraw()


## Не дождался: уходит ни с чем, серия обрывается.
func _walk_away(c: Dictionary) -> void:
	var res: Dictionary = Farm.walked_away(owner_uid, int(c["id"]), int(c["n"]), int(c["price"]))
	c["st"] = Cs.SAD
	c["t"] = Balance.STALL_LEAVE
	c["left"] = 0.0
	hearts = int(Farm.state(owner_uid)["hearts"])
	streak = 0
	_sound("cat_meow", -12.0, 0.75)
	var said: Array = [Tr.pack("%s ушёл без покупки: не дождался %s.", [Farm.customer_word(int(c["who"])),
			Farm.order_word(int(c["id"]), int(c["n"]))])]
	if int(res["streak"]) >= int(Balance.STALL_STREAK[0]):
		said.append(Tr.word(" Серия оборвалась."))
	if bool(res["heart"]):
		said.append(Tr.word(" За день ушли трое — минус сердечко."))
	_tell_owner(Tr.join(said, ""), Color(1.0, 0.75, 0.55))
	queue_redraw()


# ------------------------------------------------------------------ ИГРОК

## Первый покупатель, который ещё ждёт (или подходит).
func waiting() -> Dictionary:
	for c in queue:
		if int(c["st"]) == Cs.WAIT or int(c["st"]) == Cs.ARRIVE:
			return c
	return {}


## «ПУСТО» для датчика вплотную (ADR-036): покупатель ждёт, а его товара в сундуках нет.
func sense_low() -> bool:
	return not waiting().is_empty() and servable(true).is_empty()


## Телефон: пока покупатель ждёт, плашка над хотбаром показывает заказ, а не «Забрать» (HUD).
func touch_busy() -> bool:
	return not waiting().is_empty()


## Кому из очереди hero может отдать товар из рюкзака прямо сейчас ({} — никому).
func can_serve(hero) -> Dictionary:
	if hero == null or not is_instance_valid(hero) or hero.get("inv") == null:
		return {}
	for c in queue:
		if (int(c["st"]) == Cs.WAIT or int(c["st"]) == Cs.ARRIVE) \
				and int(hero.inv.count_of(int(c["id"]))) >= int(c["n"]):
			return c
	return {}


## E у прилавка (хост и одиночная): отдать товар из рюкзака тому, кто его ждёт; нечего
## отдать — сказать, что просят и что будет завтра.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if Game.fair.sites.bot_id(owner_uid) == 0 and why != Why.SPARE and why != Why.NOBODY:
		var c: Dictionary = can_serve(p)
		if not c.is_empty():
			p.inv.remove_id(int(c["id"]), int(c["n"]))
			_sell(c, p, true)
			return
	if mine(p):
		seller.pet()
	p.tell(status_pack(), Color(0.85, 0.9, 1.0))
	if mine(p) and far_word() != "":
		p.tell(Tr.pack("Совет: %s.", [far_word()]), Color(1.0, 0.85, 0.6))


## Что сейчас с прилавком — полной строкой на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки герою (E у прилавка): ключ или Tr.pack — переведёт тот, кто прочтёт. E жмёт и
## герой клиента, а хост говорит на своём языке (ADR-013, Л3).
func status_pack() -> String:
	match why:
		Why.NOBODY:
			return "Прилавок ничей. Сними его и поставь заново — тогда к тебе придут покупатели."   # i18n: таблица — переводит сток p.tell
		Why.SPARE:
			return "Работает только один твой прилавок — тот, что поставлен первым. Этот закрыт."   # i18n: таблица
	var c: Dictionary = waiting()
	if not c.is_empty():
		if seller.worker > 0:
			return Tr.pack("%s просит %s. Положи товар в сундук рядом — %s отдаст, или принеси в рюкзаке и отдай здесь.", [
					Farm.customer_word(int(c["who"])), Farm.order_word(int(c["id"]), int(c["n"])), seller.worker_word()])
		return Tr.pack("%s просит %s. Положи товар в сундук рядом — возьмёт сам, или принеси в рюкзаке и отдай здесь.", [
				Farm.customer_word(int(c["who"])), Farm.order_word(int(c["id"]), int(c["n"]))])
	var tail: String = stars_pack()
	match why:
		Why.FAR:
			return "Прилавок закрыт: хозяин далеко. Покупатели приходят, пока он рядом — или пока за прилавок может встать работник."   # i18n: таблица
		Why.NIGHT:
			return Tr.pack("Прилавок спит до утра. %s %s", [forecast_pack(), tail])
		Why.DONE:
			return Tr.pack("На сегодня покупатели кончились. %s %s", [forecast_pack(), tail])
		Why.CLOSED:
			return Tr.pack("Прилавок закрыт: на него светит красный луч. Погаснет — покупатели придут. %s", [tail])
	if waits_owner:
		return Tr.pack("Покупатели ждут хозяина у прилавка: их товара в сундуках рядом нет. Товар в сундуке — придут и без хозяина. %s", [tail])
	if not has_chest:
		return Tr.pack("Прилавок открыт. Поставь рядом сундук с товаром — покупатели будут брать сами. %s", [tail])
	if seller.worker > 0:
		return Tr.pack("Прилавок открыт, за ним %s: %s. %s", [seller.worker_word(), seller.state_word(), tail])
	return Tr.pack("Прилавок открыт: покупатель скоро придёт. Свободный работник сам встанет за прилавок. %s", [tail])


## «Завтра спросят: Яблоко, Уголь и Стекло.»
func forecast_line() -> String:
	return Tr.shown(forecast_pack())


## То же для Tr.pack ("" — прогноза нет).
func forecast_pack() -> String:
	return Tr.pack("Завтра спросят: %s.", [Farm.names_word(forecast)]) if not forecast.is_empty() else ""


## У покупателя всегда можно принять заказ самому, даже с работником за прилавком.
func _series_pack() -> String:
	return Tr.pack("Серия %d! Твои продажи ×2, у продавца ×1,5.", [streak])


## «Звёзд 2 из 5, до следующей — 3 сердечка.» и серия, если она есть.
func stars_line() -> String:
	return Tr.shown(stars_pack())


## То же для Tr.pack: куски строки через Tr.join без разделителя.
func stars_pack() -> String:
	var parts: Array = [Tr.pack("Звёзд %d из %d", [Farm.stars(hearts), Farm.STARS_MAX])]
	var need: int = Farm.hearts_to_next(hearts)
	if need > 0:
		parts.append(Tr.pack(", до следующей — %d %s", [need, Tr.plural(need, ["сердечко", "сердечка", "сердечек"])]))
	parts.append(".")
	if Farm.mult_halves(streak) == 4:
		parts.append(" ")
		parts.append(_series_pack())
	elif Farm.mult_halves(streak) == 3:
		parts.append(Tr.pack(" Серия %d: рыбок %s.", [streak, Tr.word("в полтора раза больше")]))
	return Tr.join(parts, "")


## Подсказка над хотбаром (плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать»).
func logic_hint() -> String:
	match why:
		Why.NOBODY:
			return tr("Прилавок ничей: сними и поставь заново")
		Why.SPARE:
			return tr("Прилавок закрыт: работает другой твой")
	var c: Dictionary = can_serve(Game.player)
	if not c.is_empty():
		return tr("[E] — отдать: %s") % Farm.order_text(int(c["id"]), int(c["n"]))
	c = waiting()
	if not c.is_empty():
		return tr("[E] — просят: %s") % Farm.order_text(int(c["id"]), int(c["n"]))
	match why:
		Why.FAR:
			return tr("Прилавок закрыт: хозяин далеко")
		Why.NIGHT, Why.DONE:
			return tr("[E] — что спросят завтра")
		Why.CLOSED:
			return tr("Прилавок закрыт: красный луч")
	if waits_owner:
		return tr("Покупатели ждут хозяина у прилавка")
	if not has_chest:
		return tr("Поставь рядом сундук с товаром")
	var box: Chest = far_harvest() if mine(Game.player) else null
	if box != null:
		return tr("[E] — урожай далеко: %d %s, а надо до %d") % [cells_to(cell, box.cell),
				Tr.n(cells_to(cell, box.cell), ["клетка", "клетки", "клеток"]), Balance.WORK_CHEST_CELLS]
	if seller.worker > 0 and seller.state != Workplace.St.COME:
		return tr("[E] — за прилавком %s, ждём покупателя") % seller.worker_name()
	return tr("[E] — прилавок открыт, ждём покупателя")


## Чужой прилавок не забрать (у хоста спрашивают про героя, который снимает, — и про прокси).
func pickup_denied_for(hero) -> String:
	if owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return Tr.pack("Это прилавок котика %s", [owner_nick if owner_nick != "" else Tr.word("другого игрока")])
	return super(hero)


## Хозяин не вернулся в срок (NetLapse, ADR-018, этап С2): прилавок станет ничьим. Покупатели
## расходятся, продавец уходит ждать хозяина.
func lapse() -> void:
	queue.clear()
	seller.follow_stall()
	seller.lapse()


## Сняли прилавок с очередью — покупатели расходятся, серия начинается заново (иначе
## прилавок снимали бы, чтобы никто не «ушёл»).
func _on_destroyed() -> void:
	if Net.is_authority() and owner_uid >= 0 and not waiting().is_empty():
		var st: Dictionary = Farm.state(owner_uid)
		st["streak"] = 0
		st["half"] = 0
	queue.clear()
	# Продавец снятого прилавка идёт на свободное место хозяина или ждёт новое.
	seller.follow_stall()
	seller.rehome_worker()
	super()


# ------------------------------------------------------------------ РИСУНОК

## Место покупателя номер rank в очереди на просторе, px от прилавка.
static func place_px(rank: int) -> float:
	return FIRST_PX + GAP_PX * float(rank)


## Шаг очереди, px: на короткой дорожке теснее (не теснее GAP_MIN_PX), чтобы последний
## стоял на полу, а не в стене.
func queue_gap() -> float:
	var room: float = lane_room()
	if place_px(SLOTS - 1) <= room:
		return GAP_PX
	return clampf((room - FIRST_PX) / float(SLOTS - 1), GAP_MIN_PX, GAP_PX)


## Место покупателя номер rank в очереди, px от прилавка вдоль дорожки.
func place_at(rank: int) -> float:
	return FIRST_PX + queue_gap() * float(rank)


## Дорожка очереди от клетки at в сторону s: {"feet": высота ног, px от середины клетки at
## вниз, в клетках 0…n (0 — сама at); "cut": упёрлась раньше LANE_CELLS клеток}. Покупатель
## идёт по полу: прямо, на ступеньку вверх (над головой свободно) или вниз на клетку. Стена,
## обрыв глубже клетки, вода, лава, потолок ниже котика — конец. Постройки не мешают: котик
## проходит перед сундуком. Считают и хост, и клиент — мир у них один.
static func lane_of(at: Vector2i, s: int) -> Dictionary:
	var half: float = float(World.TILE) * 0.5
	var feet: PackedFloat32Array = PackedFloat32Array([half])
	var row: int = at.y
	for k in range(1, LANE_CELLS + 1):
		var x: int = at.x + s * k
		if _lane_stands(Vector2i(x, row)):
			pass
		elif _lane_stands(Vector2i(x, row - 1)) and _lane_free(Vector2i(x - s, row - 2)):
			row -= 1
		elif _lane_free(Vector2i(x, row - 1)) and _lane_stands(Vector2i(x, row + 1)):
			row += 1
		else:
			return {"feet": feet, "cut": true}
		feet.append(float((row - at.y) * World.TILE) + half)
	return {"feet": feet, "cut": false}


## Сколько клеток дорожки за прилавком (LANE_CELLS — не упёрлась).
static func lane_cells(lane: Dictionary) -> int:
	return LANE_CELLS if not bool(lane["cut"]) else (lane["feet"] as PackedFloat32Array).size() - 1


## Клетка, где покупатель проходит: не твёрдая, не вода и не лава (дверь домика — можно).
static func _lane_free(c: Vector2i) -> bool:
	return WorkerPath.passable(c) and not DB.is_liquid(World.get_tile_v(c))


## Покупатель стоит в клетке c: она и клетка над ней свободны (котик выше клетки), под ней пол.
static func _lane_stands(c: Vector2i) -> bool:
	return _lane_free(c) and _lane_free(c + Vector2i(0, -1)) and DB.tile_solid(World.get_tile(c.x, c.y + 1))


## Пересчитать дорожку очереди: сменилась сторона или прошло полсекунды (герой копает рядом).
func _lane_update(delta: float) -> void:
	_lane_t -= delta
	if _lane_t > 0.0 and _lane_side == side:
		return
	_lane_t = 0.5
	_lane_side = side
	var lane: Dictionary = lane_of(cell, side)
	_lane = lane["feet"]
	_lane_cut = bool(lane["cut"])


## Докуда (px от прилавка) покупатель на дорожке виден целиком; дорожка не упёрлась — INF.
func lane_room() -> float:
	if not _lane_cut:
		return INF
	return float(_lane.size() - 1) * float(World.TILE) + float(World.TILE) * 0.5 - Avatar.SIZE.x * 0.5


## Ноги покупателя в x px от прилавка вдоль дорожки (локально). Котик стоит на самом высоком
## полу под собой (шириной он почти в клетку): к ступеньке вверх он поднимается за STEP_PX до
## неё, со ступеньки вниз сходит, когда весь над нижним полом. За концом дорожки — её
## последний пол.
func lane_point(x: float) -> Vector2:
	var t: float = float(World.TILE)
	var u: float = maxf(0.0, x)
	var n: int = _lane.size() - 1
	var y: float = _lane[mini(int(u / t + 0.5), n)]
	var w: float = Avatar.SIZE.x * 0.5
	for j in n:
		var a: float = _lane[j]
		var b: float = _lane[j + 1]
		if a == b:
			continue
		# Сколько px от границы клеток j и j + 1 до середины котика в сторону нижнего пола.
		# Над верхним полом или дальше подъёма от ступеньки — она котика не держит.
		var into: float = (float(j) + 0.5) * t - u if a > b else u - (float(j) + 0.5) * t
		if into < 0.0 or into >= w + STEP_PX:
			continue
		y = minf(y, lerpf(minf(a, b), maxf(a, b), smoothstep(w, w + STEP_PX, into)))
	return Vector2(float(side) * u, y)


## Где покупатель c: {"at": ноги (локально); "shown": стоит на дорожке и виден; "smoke":
## идёт и только что скрылся за её концом (или выходит оттуда) — там дымок; "edge": ноги у
## конца дорожки — там дымок и заказ того, кто ждёт за концом}.
func customer_spot(c: Dictionary) -> Dictionary:
	var x: float = maxf(0.0, float(c["x"]))
	var room: float = lane_room()
	var at: Vector2 = lane_point(x)
	if x <= room:
		return {"at": at, "shown": true, "smoke": false, "edge": at}
	return {"at": at, "shown": false, "smoke": x <= room + SMOKE_PX and int(c["st"]) != Cs.WAIT,
			"edge": lane_point(room)}


## Шаги покупателей (и у хоста, и у клиента): к своему месту в очереди, уходящие — прочь.
## Подходят по дорожке очереди; короткая дорожка — встают теснее, лишние ждут за её концом.
func _walk(delta: float) -> void:
	if queue.is_empty():
		return
	_lane_update(delta)
	var rank: int = 0
	for c in queue:
		var st: int = int(c["st"])
		if st == Cs.ARRIVE or st == Cs.WAIT:
			var goal: float = place_at(rank)
			rank += 1
			if float(c["x"]) < 0.0:
				c["x"] = goal + (ENTER_PX if st == Cs.ARRIVE else 0.0)
			c["x"] = move_toward(float(c["x"]), goal, WALK_PX * delta)
		else:
			if float(c["x"]) < 0.0:
				c["x"] = place_at(rank)
			c["x"] = float(c["x"]) + WALK_PX * delta


## Прилавок с очередью: покупатели стоят и ходят по дорожке, а она спускается и поднимается
## ступеньками (LANE_CELLS).
func paint_seen() -> bool:
	var reach: float = float((LANE_CELLS + 5) * World.TILE)
	return OnScreen.sees(self, Rect2(-reach, -reach, 2.0 * reach, 2.0 * reach))


func _in_view(at: Vector2) -> bool:
	if not is_inside_tree():
		return false
	var xf: Transform2D = get_global_transform_with_canvas()
	return get_viewport_rect().grow(VIEW_MARGIN * absf(xf.get_scale().x)).has_point(xf * at)


func _draw() -> void:
	var icon: bool = has_meta("icon")
	var s: int = 2 if icon else Farm.stars(hearts)
	_draw_stand(s)
	if icon or not PixelCanvas.can_draw():
		return
	_draw_stars(s)
	var shown: bool = false
	# Тесная очередь (короткая дорожка): облачко каждого второго выше — заказы видны все.
	var tight: bool = queue_gap() < GAP_PX
	var rank: int = 0
	for c in queue:
		var st: int = int(c["st"])
		var mine: int = rank
		if st == Cs.ARRIVE or st == Cs.WAIT:
			rank += 1
		var spot: Dictionary = customer_spot(c)
		if bool(spot["shown"]):
			if _in_view(spot["at"]):
				_draw_customer(c, spot["at"], BUBBLE_LIFT if tight and mine % 2 == 1 else 0.0)
				shown = true
			continue
		# За концом дорожки (за стеной, за обрывом) котика не видно. Только что скрылся или
		# выходит оттуда — дымок у края; ждёт там своей очереди (дорожка коротка на всех) —
		# его заказ над краем, выше заказов тех, кто стоит на дорожке.
		var edge: Vector2 = spot["edge"]
		if not _in_view(edge):
			continue
		if bool(spot["smoke"]):
			Workplace.draw_smoke(self, edge, _t)
			shown = true
		if st == Cs.WAIT:
			_draw_bubble(c, edge, BUBBLE_LIFT * float(mine))
			shown = true
	if not shown and not forecast.is_empty():
		_draw_forecast()


## Прилавок: стойка с товаром, столбики и навес. Звёзды украшают его: навес в полоску,
## вывеска с рыбкой, фонарики, золотая кайма.
func _draw_stand(s: int) -> void:
	draw_rect(Rect2(-7.0, -6.0, 1.0, 7.0), C_WOOD_D)
	draw_rect(Rect2(6.0, -6.0, 1.0, 7.0), C_WOOD_D)
	draw_rect(Rect2(-8.0, 1.0, 16.0, 7.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 2.0, 14.0, 5.0), C_WOOD)
	for k in 3:
		draw_rect(Rect2(-3.0 + float(k) * 4.0, 2.0, 1.0, 5.0), C_WOOD_D)
	draw_rect(Rect2(-8.0, 0.0, 16.0, 2.0), C_WOOD_HI)
	# Товар на стойке: яблоко, рыбка, фонарик.
	draw_rect(Rect2(-5.0, -2.0, 2.0, 2.0), Color("#E03A3A"))
	draw_rect(Rect2(-1.0, -2.0, 3.0, 2.0), C_FISH)
	draw_rect(Rect2(2.0, -3.0, 1.0, 3.0), Color("#4E8FC0"))
	draw_rect(Rect2(4.0, -3.0, 2.0, 3.0), C_GOLD)
	# Навес: у новичка — холщовый, со второй звезды — в красную полоску.
	draw_rect(Rect2(-8.0, -8.0, 16.0, 3.0), C_CLOTH)
	draw_rect(Rect2(-8.0, -6.0, 16.0, 1.0), C_CLOTH.darkened(0.18))
	if s >= 2:
		for k in 4:
			draw_rect(Rect2(-8.0 + float(k) * 4.0, -8.0, 2.0, 3.0), C_CLOTH_R)
			draw_rect(Rect2(-8.0 + float(k) * 4.0, -5.0, 2.0, 1.0), C_CLOTH_R.darkened(0.2))
	if s >= 5:
		draw_rect(Rect2(-8.0, -8.0, 16.0, 1.0), C_GOLD)
	if has_meta("icon"):
		return
	if s >= 3:
		# Вывеска с рыбкой над навесом.
		draw_rect(Rect2(-5.0, -14.0, 10.0, 6.0), C_WOOD_D)
		draw_rect(Rect2(-4.0, -13.0, 8.0, 4.0), C_GOLD if s >= 5 else C_WOOD_HI)
		draw_rect(Rect2(-2.0, -12.0, 3.0, 2.0), C_FISH)
		draw_rect(Rect2(1.0, -13.0, 1.0, 4.0), Color("#4E8FC0"))
	if s >= 4:
		# Фонарики под навесом: ночью горят ярче.
		var glow: float = 1.0 if Game.is_night() else 0.75
		var cols: Array = [C_GOLD, C_HEART, C_FISH]
		for k in 3:
			var lc: Color = cols[k]
			draw_rect(Rect2(-5.0 + float(k) * 4.0, -5.0, 2.0, 2.0), Color(lc.r, lc.g, lc.b, glow))


## Пять звёзд хозяйства и флажок серии над прилавком.
func _draw_stars(s: int) -> void:
	var y: float = _stars_y(s)
	for k in Farm.STARS_MAX:
		var x: float = -14.0 + float(k) * 6.0
		var col: Color = C_GOLD if k < s else C_STAR_OFF
		draw_rect(Rect2(x + 2.0, y, 1.0, 1.0), col)
		draw_rect(Rect2(x + 1.0, y + 1.0, 3.0, 1.0), col)
		draw_rect(Rect2(x, y + 2.0, 5.0, 1.0), col)
		draw_rect(Rect2(x + 1.0, y + 3.0, 3.0, 1.0), col)
		draw_rect(Rect2(x + 1.0, y + 4.0, 1.0, 1.0), col)
		draw_rect(Rect2(x + 3.0, y + 4.0, 1.0, 1.0), col)
	var mult: String = Farm.mult_text(streak, seller_active())
	if mult != "":
		var w: float = PixelCanvas.glyphs_width(mult, 2.0)
		draw_rect(Rect2(-w * 0.5 - 2.0, y - 16.0, w + 4.0, 14.0), C_PLATE)
		PixelCanvas.draw_glyphs(self, Vector2(-w * 0.5, y - 14.0), mult, C_GOLD, 2.0)


## Верх строки звёзд: над навесом, а с вывеской — над ней.
func _stars_y(s: int) -> float:
	return -21.0 if s >= 3 else -15.0


## На сколько px подписи прилавка (звёзды, флажок серии, прогноз) выше его клетки: клавиша
## «E» рисуется над ними, а не поверх (HUD).
func mark_lift() -> float:
	var top: float = _stars_y(Farm.stars(hearts))
	if Farm.mult_text(streak) != "":
		top -= 16.0
	if queue.is_empty() and not forecast.is_empty():
		top -= 24.0
	return -8.0 - top


## Прогноз на завтра: до трёх значков на табличке над прилавком (над звёздами и флажком серии).
func _draw_forecast() -> void:
	var n: int = forecast.size()
	var w: float = float(n) * 18.0 + 15.0
	var y: float = _stars_y(Farm.stars(hearts)) - 23.0
	if Farm.mult_text(streak) != "":
		y -= 16.0
	var x0: float = -roundf(w * 0.5)
	draw_rect(Rect2(x0 - 1.0, y - 1.0, w + 2.0, 22.0), C_OUT)
	draw_rect(Rect2(x0, y, w, 20.0), C_CLOTH)
	# Слева — восходящее солнце: это спросят завтра утром.
	var sx: float = x0 + 2.0
	var sy: float = y + 6.0
	draw_rect(Rect2(sx + 4.0, sy, 1.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx + 1.0, sy + 1.0, 1.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx + 7.0, sy + 1.0, 1.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx + 3.0, sy + 2.0, 3.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx + 2.0, sy + 3.0, 5.0, 2.0), C_GOLD)
	draw_rect(Rect2(sx, sy + 4.0, 1.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx + 8.0, sy + 4.0, 1.0, 1.0), C_GOLD)
	draw_rect(Rect2(sx, sy + 6.0, 9.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(x0 + 12.0, y + 2.0, 1.0, 16.0), C_CLOTH.darkened(0.2))
	for k in n:
		var tex: Texture2D = DB.item_texture(int(forecast[k]))
		if tex != null:
			draw_texture_rect(tex, Rect2(x0 + 15.0 + float(k) * 18.0, y + 2.0, 16.0, 16.0), false)


## Покупатель: котик лицом к прилавку, над ним — облачко с товаром и полоска терпения
## (lift — на сколько px облачко выше обычного); уходящий — с рыбкой и сердечком или ни с чем.
func _draw_customer(c: Dictionary, at: Vector2, lift: float = 0.0) -> void:
	var st: int = int(c["st"])
	var leaving: bool = st == Cs.HAPPY or st == Cs.OK or st == Cs.SAD
	var walking: bool = leaving or st == Cs.ARRIVE
	var face: int = side if leaving else -side
	var look: int = Farm.look_of(int(c["who"]))
	var lay: Dictionary = Avatar.layout(look, face, _t * 12.0 if walking else 0.0, _t + float(int(c["who"])),
			1.0 if walking else 0.0, false, false)
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Avatar.draw(self, lay, look, {"breath": _t + float(int(c["who"])), "outfit": BiomeStyle.outfit(World.biome)})
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	var top: float = at.y - 31.0
	if leaving:
		# Довольный: сердечко; с покупкой: «+N» и рыбка; ни с чем: серое «…».
		var y: float = roundf(top - (Balance.STALL_LEAVE - float(c["t"])) * 5.0)
		if st == Cs.SAD:
			for k in 3:
				draw_rect(Rect2(at.x - 5.0 + float(k) * 4.0, y - 2.0, 2.0, 2.0), Color(0.78, 0.78, 0.84, 0.95))
			return
		var text: String = "+%d" % int(c["pay"])
		var w: float = PixelCanvas.glyphs_width(text, 2.0)
		var x0: float = roundf(at.x - (w + 11.0) * 0.5)
		draw_rect(Rect2(x0 - 2.0, y - 12.0, w + 15.0, 14.0), C_PLATE)
		PixelCanvas.draw_glyphs(self, Vector2(x0, y - 10.0), text, C_GOLD, 2.0)
		draw_rect(Rect2(x0 + w + 3.0, y - 7.0, 5.0, 4.0), C_FISH)
		draw_rect(Rect2(x0 + w + 8.0, y - 9.0, 2.0, 8.0), Color("#4E8FC0"))
		if st == Cs.HAPPY:
			var hx: float = at.x - 3.0
			var hy: float = y - 20.0
			draw_rect(Rect2(hx, hy, 2.0, 2.0), C_HEART)
			draw_rect(Rect2(hx + 4.0, hy, 2.0, 2.0), C_HEART)
			draw_rect(Rect2(hx, hy + 2.0, 6.0, 1.0), C_HEART)
			draw_rect(Rect2(hx + 1.0, hy + 3.0, 4.0, 1.0), C_HEART)
			draw_rect(Rect2(hx + 2.0, hy + 4.0, 2.0, 1.0), C_HEART)
		return
	_draw_bubble(c, at, lift)


## Облачко заказа над ногами at: значок товара и число; над ним — полоска терпения. Облачко
## сдвинуто от прилавка, чтобы не закрывать его звёзды и флажок серии; lift — ещё выше на
## столько px (тесная очередь), хвостик тогда длиннее и всё так же смотрит на котика.
func _draw_bubble(c: Dictionary, at: Vector2, lift: float) -> void:
	var num: String = "%d" % int(c["n"])
	var bw: float = 16.0 + 2.0 + PixelCanvas.glyphs_width(num, 2.0) + 3.0
	var bx: float = roundf(at.x + float(side) * BUBBLE_SHIFT - bw * 0.5)
	var by: float = roundf(at.y - 31.0 - 20.0 - lift)
	draw_rect(Rect2(bx - 1.0, by - 1.0, bw + 2.0, 20.0), C_OUT)
	draw_rect(Rect2(bx, by, bw, 18.0), C_CLOTH)
	draw_rect(Rect2(at.x - 1.0, by + 19.0, 3.0, 1.0), C_OUT)
	draw_rect(Rect2(at.x, by + 20.0, 1.0, 1.0 + lift), C_OUT)
	var tex: Texture2D = DB.item_texture(int(c["id"]))
	if tex != null:
		draw_texture_rect(tex, Rect2(bx + 1.0, by + 1.0, 16.0, 16.0), false)
	PixelCanvas.draw_glyphs(self, Vector2(bx + 18.0, by + 4.0), num, C_OUT, 2.0)
	var k: float = clampf(float(c["left"]) / maxf(1.0, float(c["full"])), 0.0, 1.0)
	var col: Color = C_GREEN if k > Balance.STALL_GREEN else (C_YELLOW if k > 0.2 else C_LATE)
	draw_rect(Rect2(bx - 1.0, by - 5.0, bw + 2.0, 4.0), C_OUT)
	draw_rect(Rect2(bx, by - 4.0, maxf(1.0, roundf(bw * k)), 2.0), col)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	d["side"] = side
	d["next_t"] = _next_t
	var rows: Array = []
	for c in queue:
		rows.append([int(c["st"]), int(c["who"]), int(c["id"]), int(c["n"]), int(c["price"]), float(c["left"]),
				float(c["full"]), float(c["t"]), int(c["pay"]), 1 if bool(c.get("solo", false)) else 0])
	d["queue"] = rows
	var who: Dictionary = seller.seller_save()
	if not who.is_empty():
		d["seller"] = who
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	side = 1 if int(d.get("side", -1)) > 0 else -1
	_next_t = maxf(0.0, float(d.get("next_t", 0.0)))
	queue.clear()
	var rows = d.get("queue", [])
	if rows is Array:
		for r in rows:
			if r is Array and (r as Array).size() >= 9 and queue.size() < SLOTS and DB.item_defs.has(int(r[2])):
				queue.append({"st": clampi(int(r[0]), Cs.ARRIVE, Cs.SAD), "who": posmod(int(r[1]), Farm.NAMES.size()),
						"id": int(r[2]), "n": clampi(int(r[3]), 1, 99), "price": clampi(int(r[4]), 1, 9),
						"left": maxf(0.0, float(r[5])), "full": maxf(1.0, float(r[6])), "t": maxf(0.0, float(r[7])),
						"pay": clampi(int(r[8]), 0, 255), "x": -1.0,
						"solo": (r as Array).size() >= 10 and int(r[9]) != 0})
	seller.follow_stall()
	seller.seller_load(d.get("seller"))
	_slow_t = 0.0
	queue_redraw()


## Хвост после базы: метка хозяина u16 · сердечки u8 · серия u8 · флаги u8 (причина — биты
## 0–2, очередь справа — 8, сундук рядом — 16, покупатели ждут хозяина у прилавка — 32) ·
## пришло и план u8 (по 4 бита) · прогноз
## 3 × u16 · SLOTS покупателей по NET_SLOT: состояние u8 (бит 7 — терпение стоит: заказа в
## сундуках нет, а хозяин не у прилавка, _held; бит 6 — заказ лежит в сундуке рядом: покупатель
## возьмёт сам, и доска хозяйства клиента не зовёт хозяина зря) · кто u8 · предмет u16 · сколько u8 · терпение u8 (в
## 1/PATIENCE_STEPS) · рыбок u8 · всего терпения, с u8 · продавец NET_SELLER (WorkSeller).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	for i in NET_TAIL:
		b[o + i] = 0
	b.encode_u16(o, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b[o + 2] = clampi(hearts, 0, 255)
	b[o + 3] = clampi(streak, 0, 255)
	b[o + 4] = (why & 7) | (8 if side > 0 else 0) | (16 if has_chest else 0) | (32 if waits_owner else 0)
	b[o + 5] = clampi(came, 0, 15) | (clampi(plan_size, 0, 15) << 4)
	for k in mini(3, forecast.size()):
		b.encode_u16(o + 6 + k * 2, int(forecast[k]))
	for k in mini(SLOTS, queue.size()):
		var c: Dictionary = queue[k]
		var p: int = o + NET_HEAD + k * NET_SLOT
		b[p] = int(c["st"]) | (0x80 if int(c["st"]) == Cs.WAIT and _held(c) else 0) \
				| (NET_GOODS if bool(c.get("goods", false)) else 0)
		b[p + 1] = int(c["who"])
		b.encode_u16(p + 2, int(c["id"]))
		b[p + 4] = clampi(int(c["n"]), 0, 255)
		b[p + 5] = clampi(roundi(float(c["left"]) / maxf(1.0, float(c["full"])) * float(PATIENCE_STEPS)), 0, PATIENCE_STEPS)
		b[p + 6] = clampi(int(c["pay"]), 0, 255)
		b[p + 7] = clampi(roundi(float(c["full"])), 1, 255)
	seller.seller_net(b, o + NET_QUEUE)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var u: int = b.decode_u16(o)
	owner_uid = -1 if u == 0xFFFF else u
	hearts = int(b[o + 2])
	streak = int(b[o + 3])
	why = int(b[o + 4]) & 7
	side = 1 if (int(b[o + 4]) & 8) != 0 else -1
	has_chest = (int(b[o + 4]) & 16) != 0
	waits_owner = (int(b[o + 4]) & 32) != 0
	came = int(b[o + 5]) & 15
	plan_size = int(b[o + 5]) >> 4
	forecast = []
	for k in 3:
		var fid: int = b.decode_u16(o + 6 + k * 2)
		if fid != 0:
			forecast.append(fid)
	# Очередь: тот же покупатель (по номеру) сохраняет своё место на экране — он идёт, а
	# не прыгает; терпение между пакетами клиент считает сам.
	var fresh: Array = []
	for k in SLOTS:
		var p: int = o + NET_HEAD + k * NET_SLOT
		var st: int = int(b[p]) & 0x3F
		if st == Cs.NONE:
			continue
		var full: float = maxf(1.0, float(b[p + 7]))
		var c: Dictionary = {"st": st, "who": int(b[p + 1]), "id": b.decode_u16(p + 2), "n": int(b[p + 4]),
				"price": 0, "left": float(b[p + 5]) / float(PATIENCE_STEPS) * full, "full": full,
				"t": Balance.STALL_LEAVE, "pay": int(b[p + 6]), "x": -1.0, "hold": (int(b[p]) & 0x80) != 0,
				"goods": (int(b[p]) & NET_GOODS) != 0}
		for old in queue:
			if int(old["who"]) == int(c["who"]):
				c["x"] = old["x"]
				if int(old["st"]) == st:
					c["t"] = old["t"]
					# Тот же шаг терпения — оставляем свой плавный счёт.
					if st == Cs.WAIT and absf(float(old["left"]) - float(c["left"])) < full / float(PATIENCE_STEPS):
						c["left"] = old["left"]
				break
		fresh.append(c)
	queue = fresh
	seller.seller_apply(b, o + NET_QUEUE)
	queue_redraw()
	return o + NET_TAIL


## Клиент: терпение и уход покупателей между пакетами хоста.
func _client_tick(delta: float) -> void:
	var frozen: bool = why == Why.FAR or why == Why.SPARE or why == Why.NOBODY
	for c in queue:
		var st: int = int(c["st"])
		if st == Cs.WAIT and not frozen and not bool(c.get("hold", false)):
			c["left"] = maxf(0.0, float(c["left"]) - delta)
		elif st == Cs.HAPPY or st == Cs.OK or st == Cs.SAD:
			c["t"] = maxf(0.0, float(c["t"]) - delta)
