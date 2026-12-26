class_name Workplace
extends MachineBase
## Рабочее место (docs/workers.md, этап 1): постройка, у которой работает расколдованный
## котик. Общая часть корзины, тележки и удочки: хозяин, работник, зарплата, сон и рисунок
## котика.
##
##   * Свободное место ждёт: расколдуешь котика-ниндзя рядом — он останется (Workers.try_hire).
##   * На рассвете работник берёт рыбку из копилки рядом (FishPail). Нет рыбки — сидит и
##     ждёт, не уходит; положили — сразу за работу. Первая смена — даром.
##   * Ночью работник спит у своего места.
##   * Ходку считает таймер: постройка сама переносит предметы и рисует котика туда и
##     обратно. Моба нет; клиенту — хвост net_state. Идёт котик по дороге (WorkerPath): по
##     полу, по стене, прыжком на уступ, через дверь. Дороги нет — «дымовым шагом».
##   * Работники сами берут работу: у места нет дела — работник уходит на свободное место
##     хозяина, где дело есть (Workers.reassign); место, где дело заждалось, забирает
##     работника у занятого — когда тот отстоял вахту (WORKER_WATCH); срочное место (urgent:
##     покупатель ждёт, а хозяин далеко) зовёт ближнего сразу (Workers.answer_call). Дорога
##     до места в счёт. Сторож в этом не участвует: его работа — ночь.
##   * Место слушает луч (ADR-036): красный — «стой», зелёный — «сюда», сильный белый — ночная
##     смена. Тонкий луч огонька годится для красного и зелёного. Сторож лучей не слушает.
## Считает хост. Снял своё место — работник переходит на свободное, а нет его — ждёт
## (Game.workers_waiting) и переезжает на следующее, которое поставишь.

## COME — работник идёт к этому месту с прежнего (trip_cells — откуда).
enum St { EMPTY, IDLE, WORK, REST, SLEEP, COME }
## Почему работник стоит (для подсказки и значка «?»).
## DONE — заказ выполнен: вещь, которую тут делают или носят, заказана в ящике заказа рядом,
## и её там уже столько, сколько просили (OrderBox). Делать ничего не надо.
## LOCKED — сундук, из которого место берёт, заперт для него: хозяина сундука нет в мире
## выделенного сервера, а место — другого игрока (NetLapse.locked_for).
## STOP — на место светит красный луч: «стой» (ADR-036).
enum Why { NONE, NO_PAY, NO_CHEST, CHEST_FULL, NO_TARGET, NO_SOURCE, NOTHING, DONE, LOCKED, STOP }

## Что место прочло в лучах последнего перестроения (light_cmd, биты): красный — «стой», зелёный —
## «сюда», сильный белый — ночная смена.
const LIGHT_STOP: int = 1
const LIGHT_CALL: int = 2
const LIGHT_NIGHT: int = 4
const C_STOP: Color = Color("#FF5A5A")
const C_CALL: Color = Color("#6BE86B")
const C_NIGHT: Color = Color("#F4F0FF")

const NET_TAIL: int = 8
## Доля простоя (idle_share): раньше стольких секунд смены у места с работником её нет — мало
## данных, первые секунды после рассвета дают 0 % или 100 %.
const IDLE_SHARE_MIN: float = 20.0
## Байт «доли простоя нет» в записи сети.
const NET_IDLE_NONE: int = 255
const C_OUT: Color = Color("#2A1E24")
const C_HEART: Color = Color("#FF6A8A")
## Запас вокруг экрана, px мира: дальше него котика не рисуем (он ростом 30 px с табличкой).
const VIEW_MARGIN: float = 56.0
## Где работник стоит у своего места: ноги, px от середины клетки места.
const HOME: Vector2 = Vector2(-11.0, 8.0)
## Высота таблички с именем и подписью под ней: на столько поднимается табличка соседа.
const LABEL_STEP: float = 22.0
## Выше стольких табличек своя не поднимается: дальше она оторвётся от котика.
const LABEL_STACK: int = 3
## Низ букв имени над спящим работником, px над его лапками.
const SLEEP_RISE: float = 17.0
## Таблички (имя и подпись) — своим слоем над котиками: z места + TAG_Z. Котик, что идёт мимо,
## рисует чужое место, и в одном слое с ним табличка пряталась под ним (плейтест хозяйства,
## декабрь 2026, «Что не сделано»). Над героем (z 5), под эффектами мира (20) и туманом (30).
const TAG_Z: int = 3

## Чьё место: uid профиля (−1 — ничьё, 0 — из одиночной игры), ник для подписи.
var owner_uid: int = -1
var owner_nick: String = ""
## Работник: 0 — место свободно, иначе номер имени + 1.
var worker: int = 0
## Звёзды работника (Workers.teach): 0 — не учён, WORKER_SKILL_PRICE.size() — мастер. Ходят с ним.
var skill: int = 0
## Смена, за которую работник уже получил рыбку.
var paid_day: int = -1
var state: int = St.EMPTY
var why: int = Why.NONE
## Сколько предметов перенёс за эту смену (счёт в подсказке) и в какую смену.
var moved: int = 0
var moved_day: int = -1
## Куда идёт котик в этой ходке: смещение от места, клетки (для рисунка).
var trip_cells: Vector2i = Vector2i.ZERO
var _timer: float = 0.0
var _trip: float = 1.0
## Слой табличек работника (TAG_Z) и что он рисует в этот кадр: [[точка имени, имя, точка
## подписи, подпись], …] — их записывает _draw_worker, слой рисует после места.
var _tag_layer: Node2D = null
var _tags: Array = []
var _pay_t: float = 0.0
## Хост: почему у места нет дела, пока хозяин чего-то не поставит или не принесёт (setup_missing;
## Why.NONE — дело есть или будет само). Тогда рыбку за смену работник не берёт и ждёт дела.
## Проверяется вместе с копилкой — раз в Balance.WORKER_PAY_CHECK.
var _no_work: int = Why.NONE
var _mid: bool = false
var _t: float = 0.0
var _pet_t: float = 0.0
var _said_pay_day: int = -1
## Хост: сколько секунд у места с работником нет дела (потом он уходит туда, где оно есть).
var _idle_t: float = 0.0
## Хост: сколько секунд на свободном месте дело ждёт работника.
var _want_t: float = 0.0
var _want_tick: float = 0.0
## Хост: сколько секунд работник стоит на этом месте — «вахта» (Balance.WORKER_WATCH). Дорога
## сюда не в счёт.
var _watch_t: float = 0.0
## Хост: доля простоя за смену (ADR-007, этап 0, #1285) — в какую смену считаем, сколько
## секунд у места был работник не во сне и сколько из них он стоял без дела (idle_share).
var _shift_day: int = -1
var _awake_s: float = 0.0
var _idle_s: float = 0.0
## Клиент: доля простоя из записи сети (−1 — её нет).
var _idle_net: int = -1
## Дорога текущей ходки (WorkerPath) в px от середины места и для какой цели она считана.
var _path: PackedVector2Array = PackedVector2Array()
var _path_len: float = 0.0
var _path_for: Vector2i = Vector2i(9999, 9999)
var _face: int = 1
## Приказ света (биты LIGHT_*): каждый считает свои лучи сам, по сети не идёт.
var light_cmd: int = 0
var _light_now: int = 0
## Хост: смена, за чью ночь уже уплачено (Balance.WORKER_NIGHT_PAY); −1 — ни за какую.
var night_day: int = -1


## Место слушает луч. Наследник, который его слушать должен, зовёт super() в своём _init.
func _init() -> void:
	beam_passer = true   # луч доходит до beam_pass; насквозь не идёт
	beam_logic = true    # и тонкий луч огонька


func has_time_animation() -> bool:
	return worker > 0


func worker_name() -> String:
	return Workers.worker_name(worker - 1)


## Имя словом для Tr.pack (Workers.worker_word).
func worker_word() -> String:
	return Workers.worker_word(worker - 1)


## Имя для таблички и доски: у учёного — со звёздами («Лапка ★★»).
func tag_name() -> String:
	return "%s %s" % [worker_name(), "★".repeat(skill)] if skill > 0 else worker_name()


## Мастер — выучен до последней звезды: ночью под белым лучом работает без рыбки.
func is_master() -> bool:
	return worker > 0 and skill >= Balance.WORKER_SKILL_PRICE.size()


## Во сколько раз быстрее ходка у учёного (наследник: рыбак спешит, только пока рыбы много).
func _haste() -> float:
	return 1.0 + Balance.WORKER_SKILL_SPEED * float(skill)


## Звёзды из записи: число в пределах; место свободно — ноль.
func _set_skill(n: int) -> void:
	skill = clampi(n, 0, Balance.WORKER_SKILL_PRICE.size()) if worker > 0 else 0


## Байт работника в записи сети: младшие пять бит — worker, старшие два — звёзды.
func _net_worker() -> int:
	return (worker & 0x1F) | (skill << 6)


func _read_net_worker(b: int) -> void:
	worker = clampi(b & 0x1F, 0, Workers.NAMES.size())
	_set_skill(b >> 6)


## «Мурзик спит до рассвета»: работник и что с ним (state_text — без имени). Шаблон — для
## переводчика: по-английски между ними встаёт связка («Sooty is sleeping till dawn»).
static func doing(who: String, what: String) -> String:
	var args: Dictionary = {"кто": who, "что": what}   # i18n: нет — ключи подстановки
	# TRANSLATORS: работник и что с ним: «Мурзик спит до рассвета», «Мурзик ждёт: сундук полон»
	return Tr.f("{кто} {что}", args)


## То же для Tr.pack: who и what — слова (worker_word, _why_word), переведёт получатель.
static func doing_word(who: String, what: String) -> String:
	var args: Dictionary = {"кто": who, "что": what}   # i18n: нет — ключи подстановки
	return Tr.pack("{кто} {что}", args)


## Что делает работник на этом месте — ключ каталога (наследник: «собирает плоды у корзины»);
## "" — ничего. Строка «остался работать: …» и «переехал: теперь …».
func job_key() -> String:
	return ""


## То же на языке игрока.
func job_text() -> String:
	return tr(job_key()) if job_key() != "" else ""


## То же словом для Tr.pack: строку хозяину переведёт он сам (хост шлёт её и герою клиента).
func job_word() -> String:
	return Tr.word(job_key()) if job_key() != "" else ""


## Название места с маленькой буквы («корзина», «тележка»): ключ каталога — у наследника.
func place_key() -> String:
	return ""


## То же на языке игрока.
func place_name() -> String:
	return tr(place_key()) if place_key() != "" else ""


## То же словом для Tr.pack; capital — с заглавной («Корзина: место свободно»).
func place_word(capital: bool = false) -> String:
	return Tr.word(place_key(), false, capital) if place_key() != "" else ""


## Чего месту не хватает, чтобы работник сразу взялся за дело, — коротко, без точки
## (наследник: «поставь сундук рядом», «сзади нет сундука»). "" — всё на месте. Свободное
## место говорит это заранее: раньше ошибка раскладки открывалась только после того, как
## котика расколдовали и заплатили ему, — он вставал и «ждал сундук» (плейтест, декабрь 2026).
func setup_problem() -> String:
	return Tr.shown(setup_word())


## То же словом для Tr.pack (Tr.word у наследника): строку по E хост шлёт и герою клиента.
func setup_word() -> String:
	return ""


## Есть ли у места дело прямо сейчас (хост): Why.NONE — ходку можно начинать, иначе — почему
## нет. По этому ответу работники сами расходятся по местам (Workers.reassign), и с него же
## начинается ходка (_start_trip наследника).
func work_why() -> int:
	return Why.NONE


## Ходит ли работник этого места туда, где есть дело. Сторож — нет: он работает ночью, когда
## остальные спят, и поста не бросает.
func joins_pool() -> bool:
	return true


## Сколько секунд дело на свободном месте ждёт работника (хост).
func want_time() -> float:
	return _want_t


## Срочное ли тут дело: такое место зовёт ближнего работника сразу, не дожидаясь очереди и не
## глядя на его вахту (Workers.answer_call). Срочно то, что ждать не может: покупатель у
## прилавка (WorkSeller) — его терпение идёт; и место под зелёным лучом (told_call): хозяин сам
## велел звать сюда первым. Спрашивают, только когда дело есть.
func urgent() -> bool:
	return told_call()


## Сколько секунд работник уже стоит на этом месте (хост).
func watch_time() -> float:
	return _watch_t


## Принимает ли место работников сейчас. Место продавца — только у открытого прилавка хозяина
## (WorkSeller): у запасного прилавка стоять незачем.
func open_for_hire() -> bool:
	return true


# ------------------------------------------------------------------ СВЕТ (ADR-036)

## Перед каждым проходом лучей: приказ прошлого прохода — в силу, копим новый.
func beam_reset_inputs() -> void:
	if light_cmd != _light_now:
		light_cmd = _light_now
		queue_redraw()
		# Приказ сменил датчик, а не рычаг, — двор работает сам: очки ярмарки (ADR-036).
		if owner_uid >= 0 and Net.is_authority() and BeamSensor.take_trip(owner_uid):
			Game.fair.note_light(owner_uid)
	_light_now = 0


## Луч у места. Цвет — точный: жёлтый — не «стой» и не «сюда», иначе смесь, что идёт мимо по
## другому делу, командовала бы котиками.
func beam_pass(_in_dir: int, color: int) -> Array:
	match color & 7:
		Beams.R:
			_light_now |= LIGHT_STOP
		Beams.G:
			_light_now |= LIGHT_CALL
		Beams.W:
			if World.beams == null or not World.beams.thin_now():
				_light_now |= LIGHT_NIGHT
	return []


## Светит ли на место красный луч. Приказ это или нет, решает told_stop: у продавца сначала очередь.
func stop_lit() -> bool:
	return (light_cmd & LIGHT_STOP) != 0 and joins_pool()


## Красный луч: место стоит, рыбку за смену не берёт, работник уходит туда, где есть дело.
func told_stop() -> bool:
	return stop_lit()


## Зелёный луч: место зовёт ближнего работника сразу и не отпускает, пока есть дело. Красный главнее.
func told_call() -> bool:
	return (light_cmd & (LIGHT_CALL | LIGHT_STOP)) == LIGHT_CALL and joins_pool()


## Сильный белый луч: ночью тут работают — за рыбку сверх смены.
func told_night() -> bool:
	return (light_cmd & (LIGHT_NIGHT | LIGHT_STOP)) == LIGHT_NIGHT and joins_pool()


## Идёт ли ночная смена (хост): за эту ночь уплачено, и белый луч горит. Погас — работник ложится,
## загорелся снова — встаёт без новой платы.
func night_on() -> bool:
	return night_day == Game.day_number and told_night()


## Есть ли дело с учётом света: красный луч — дела нет, что бы ни лежало рядом. По этому ответу
## работники расходятся по местам (Workers.reassign).
func job_why() -> int:
	return Why.STOP if told_stop() else work_why()


## Счёт на бумаге (AwayFarm): велит ли свет стоять сейчас. Лучей там не считают: свет — каким был,
## когда хозяин ушёл (наследник: удочка с датчиком «ПУСТО» смотрит на свой пруд).
func paper_stop() -> bool:
	return told_stop()


# ------------------------------------------------------------------ ХОЗЯИН

## Своё ли место герою с таким uid (у клиента в owner_uid — метка хоста; ничьё — своё всем).
func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


## Хозяин ли hero — для того, кто считает (хост, одиночная). Место из одиночной игры
## (хозяин 0) — героя этого компьютера.
func is_owner(hero) -> bool:
	var uid: int = WormPets.uid_of(hero)
	if owner_uid == uid:
		return true
	if owner_uid == 0 and WormPets.is_local(hero):
		owner_uid = uid
		return true
	return false


func mine(hero) -> bool:
	if owner_uid < 0:
		return false
	return is_owner(hero) if Net.is_authority() else owned_by(WormPets.uid_of(hero))


## Игрок поставил место: оно помнит, чьё. Работник снятого места переезжает сюда.
func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""
	# Работник снятого места хозяина ждёт в Game.workers_waiting (оно пишется в сохранение).
	if Net.is_authority() and worker <= 0:
		var was: Array = Workers.pop_waiting(owner_uid)
		if not was.is_empty():
			worker = int(was[0]) + 1
			paid_day = int(was[1])
			_set_skill(int(was[2]) if was.size() > 2 else 0)
			_settle()
			_tell_owner(Tr.pack("%s переехал: теперь %s.", [worker_word(), job_word()]), Color(0.75, 1.0, 0.7))
	queue_redraw()


func _owner_hero() -> Node2D:
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h != null and is_instance_valid(h) and is_owner(h):
			return h
	return null


func _tell_owner(text: String, color: Color) -> void:
	var h: Node2D = _owner_hero()
	if h != null and h.has_method("tell"):
		h.tell(text, color)


func _sound(id: String, db: float, pitch: float) -> void:
	if Game.on_paper:
		return   # счёт на бумаге (AwayFarm): игрока тут нет, слушать некому
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


# ------------------------------------------------------------------ РАБОТНИК

## Расколдованный котик остаётся работать (хост): имя — по seed, первая смена — даром.
## Даром — та смена, в которую он впервые выйдет работать. Ниндзя приходят ночью, а смена
## сменяется на рассвете: нанятый ночью спал до утра, а утром уже просил рыбку — обещанной
## смены у него не было (плейтест, декабрь 2026). Сторож ночью работает: его смена — эта.
func hire(hero, seed: int) -> void:
	if owner_uid < 0:
		stamp(hero)
	worker = posmod(seed, Workers.NAMES.size()) + 1
	skill = 0
	paid_day = Game.day_number + (1 if Game.is_night() and _sleeps_now() else 0)
	_pet_t = 1.6
	_watch_t = 0.0
	_settle()
	CatMob.puff(global_position)
	_sound("cat_meow", -8.0, 1.2)


func _settle() -> void:
	progress = 0.0
	_timer = 1.0
	trip_cells = Vector2i.ZERO
	_path_for = Vector2i(9999, 9999)   # следующая ходка считает дорогу заново: мир мог измениться
	_go(St.IDLE, Why.NONE)


## Работник уходит на место to (хост): там дело есть, а тут его нет — или там оно заждалось.
## Смена, за которую он уже получил рыбку, идёт с ним: платят котику, а не месту.
func send_worker(to: Workplace) -> void:
	if worker <= 0 or to == null or to == self or to.worker > 0:
		return
	to.take_worker(worker - 1, paid_day, cell, skill)
	to.night_day = night_day   # и ночь оплачена котику, а не месту
	_release()


## Место осталось без работника (ушёл на другое).
func _release() -> void:
	worker = 0
	skill = 0
	progress = 0.0
	trip_cells = Vector2i.ZERO
	_path_for = Vector2i(9999, 9999)
	_idle_t = 0.0
	_want_t = 0.0
	_watch_t = 0.0
	night_day = -1
	_go(St.EMPTY, Why.NONE)
	queue_redraw()


## Отпустить работника совсем (редактор карты, #1526): место свободно, котик уходит с облачком.
func dismiss() -> void:
	if worker <= 0:
		return
	CatMob.puff(global_position)
	_release()


## Принять работника с места в клетке from (хост): он идёт сюда по дороге, клетка — за
## WORKER_STEP секунд, и берётся за дело, когда дойдёт.
func take_worker(name_i: int, paid: int, from: Vector2i, stars: int = 0) -> void:
	worker = posmod(name_i, Workers.NAMES.size()) + 1
	_set_skill(stars)
	paid_day = paid
	night_day = -1
	_pay_t = 0.0   # рыбку за смену, если её ещё не было, берёт сразу: иначе сел бы ждать на полпути
	_idle_t = 0.0
	_want_t = 0.0
	_watch_t = 0.0
	var d: Vector2i = from - cell
	trip_cells = Vector2i(clampi(d.x, -127, 127), clampi(d.y, -127, 127))
	var cells: int = path_cells()
	if cells <= 0:
		cells = absi(trip_cells.x) + absi(trip_cells.y)
	_trip = maxf(0.8, float(cells) * Balance.WORKER_STEP)
	_timer = _trip
	_mid = false
	progress = 0.0
	_go(St.COME, Why.NONE)
	queue_redraw()


func _go(s: int, w: int) -> void:
	if s == state and w == why:
		return
	state = s
	why = w
	queue_redraw()


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	_pet_t = maxf(0.0, _pet_t - delta)
	if not Net.is_authority():
		return
	if worker <= 0:
		_tick_free(delta)
		return
	if moved_day != Game.day_number:
		moved_day = Game.day_number
		moved = 0
	if _sleeps_now():
		_try_night(delta)
	if _sleeps_now():
		if state != St.SLEEP:
			progress = 0.0
			trip_cells = Vector2i.ZERO
		_go(St.SLEEP, _night_why if told_night() else Why.NONE)
		return
	_note_shift(delta)
	if paid_day != Game.day_number:
		_pay_t -= delta
		if _pay_t <= 0.0:
			_pay_t = Balance.WORKER_PAY_CHECK
			if _leave_zoneless():
				return
			_no_work = Why.STOP if told_stop() else setup_missing()
			if _no_work == Why.NONE:
				_try_pay()
			elif Workers.reassign(self, 0.0):
				return   # тут делать нечего, а на другом месте дело есть — рыбку возьмёт там
		if paid_day != Game.day_number:
			progress = 0.0
			trip_cells = Vector2i.ZERO
			# Дела нет, пока хозяин не поставит или не принесёт нужное: работник ждёт его и
			# рыбку за смену не берёт — подсказка говорит, чего не хватает, а не «дай рыбку».
			_go(St.IDLE if _no_work != Why.NONE else St.REST, _no_work if _no_work != Why.NONE else Why.NO_PAY)
			return
	if state == St.SLEEP or state == St.REST:
		_settle()
	_timer -= delta
	if state == St.COME:
		# Идёт сюда с прежнего места: дошёл — за дело.
		progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
		if _timer <= 0.0:
			_settle()
			_timer = 0.2
		return
	_watch_t += delta
	if state == St.WORK:
		progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
		if not _mid and progress >= 0.5:
			_mid = true
			_midway()
		if _timer <= 0.0:
			_finish_trip()
			_settle()
			_idle_t = 0.0
			# Ходка сделана: зовёт срочное место — туда; вахта отстояна, а на свободном месте
			# дело заждалось — туда.
			Workers.after_trip(self)
	elif _timer <= 0.0:
		_timer = 1.0
		if told_stop():
			_go(St.IDLE, Why.STOP)
		else:
			_start_trip()
		if state == St.IDLE and why != Why.NONE:
			# Дела тут нет: срочное место зовёт сразу; иначе подождал — и туда, где дело есть.
			_idle_t += 1.0
			if Workers.answer_call(self):
				_idle_t = 0.0
			elif _idle_t >= Balance.WORKER_SWITCH_WAIT and Workers.reassign(self, 0.0):
				_idle_t = 0.0
		else:
			_idle_t = 0.0


## Хост: время смены у места с работником (не во сне) — в счёт доли простоя; стоит без дела —
## и в простой. Без дела — это нечего делать, сундук полон, нет припаса или цели, заказ
## выполнен, ждёт рыбку за смену; ходка и дорога сюда — дело. Счёт на бумаге (AwayFarm) —
## мимо: доля — про смену, которую видно сейчас. Красный луч — воля хозяина, не простой; ночь —
## сверх смены.
func _note_shift(delta: float) -> void:
	if Game.on_paper or not joins_pool() or Game.is_night() or told_stop():
		return
	if _shift_day != Game.day_number:
		_shift_day = Game.day_number
		_awake_s = 0.0
		_idle_s = 0.0
	_awake_s += delta
	if state == St.REST or (state == St.IDLE and why != Why.NONE):
		_idle_s += delta


## Доля простоя этой смены, проценты: сколько времени работник у этого места стоял без дела
## (ADR-007, § 1: «„Заторов нет“ горело, когда работник стоял 79 % смены»). −1 — доли нет:
## смена только началась (меньше IDLE_SHARE_MIN с), работника нет или место не из общих —
## сторож работает ночью, продавец ждёт покупателей по должности. Клиенту — из записи сети.
func idle_share() -> int:
	if not Net.is_authority():
		return _idle_net
	if worker <= 0 or not joins_pool() or _shift_day != Game.day_number or _awake_s < IDLE_SHARE_MIN:
		return -1
	return clampi(roundi(100.0 * _idle_s / _awake_s), 0, 100)


## Свободное место (хост): раз в секунду — ждёт ли тут дело работника. По этому счёту место,
## где дело заждалось, забирает работника у занятого (Workers.reassign).
func _tick_free(delta: float) -> void:
	if owner_uid < 0 or not joins_pool():
		return
	_want_tick -= delta
	if _want_tick > 0.0:
		return
	_want_tick = 1.0
	_want_t = _want_t + 1.0 if job_why() == Why.NONE else 0.0


## Спит ли работник сейчас: все — ночью (кроме ночной смены), сторож — днём (наследник).
func _sleeps_now() -> bool:
	return Game.is_night() and not night_on()


## Хост: почему под белым лучом ночью всё равно спят (NO_PAY — рыбок мало; другое — нет дела).
var _night_why: int = Why.NONE


## Ночь, работник спит, а на место светит сильный белый луч (хост): есть дело и рыбки — встаёт за
## Balance.WORKER_NIGHT_PAY сверх смены (мастер — даром). Рыбки к рассвету — каждому работнику хозяина за новую
## смену — ночь не тратит: иначе утром хозяйство вставало бы из-за одной ночи верстака.
func _try_night(delta: float) -> void:
	if not told_night() or night_day == Game.day_number:
		return
	_pay_t -= delta
	if _pay_t > 0.0:
		return
	_pay_t = Balance.WORKER_PAY_CHECK
	if paid_day < Game.day_number:
		_night_why = Why.NO_PAY
		return
	_night_why = job_why()
	if _night_why != Why.NONE:
		return
	var master: bool = is_master()
	if not master:
		var pail: FishPail = linked_pail()
		var dawn: int = Workers.pool_size(self) * Balance.WORKER_PAY
		if pail == null or FishPail.treasury(owner_uid) < dawn + Balance.WORKER_NIGHT_PAY \
				or not FishPail.pay(pail, owner_uid, Balance.WORKER_NIGHT_PAY):
			_night_why = Why.NO_PAY
			return
	night_day = Game.day_number
	if master:
		_pet_t = 1.0
		_sound("pickup", -12.0, 1.5)
	else:
		_note_pay(Balance.WORKER_NIGHT_PAY)
	var hero: Node2D = _owner_hero()
	if hero != null and hero.has_method("tell") and not hero.has_meta("night_taught"):
		hero.set_meta("night_taught", true)
		var said: String = Tr.pack("%s вышел в ночную смену: белый луч светит на место. Мастер ночью работает даром.", [worker_word()]) if master \
				else Tr.pack("%s вышел в ночную смену: белый луч светит на место. За ночь — ещё рыбка из копилки.", [worker_word()])
		hero.tell(said, Color(0.75, 1.0, 0.7))


## Рыбка уплачена работнику (хост): в счёт хозяйства и соперничества, сердечко и звук.
func _note_pay(n: int) -> void:
	Farm.note(owner_uid, "pay", n)
	if owner_uid >= 0 and Game.rivalry_active() and is_instance_valid(Game.local_player) \
			and owner_uid == WormPets.uid_of(Game.local_player):
		Game.rivalry.note_wage(Game.day_number, worker, self is WorkRod, n)
	_pet_t = 1.0
	_sound("pickup", -12.0, 1.5)


## Котик радуется (праздник двора, YardFeast; хост): сердечко и «мяу», номер turn — своя нота.
func cheer(turn: int) -> void:
	_pet_t = 1.6
	if turn < 3:
		_sound("cat_meow", -10.0, 1.1 + 0.15 * float(turn))
	queue_redraw()


## «спит до рассвета» — и когда проснётся (сторож — «до заката»).
func _sleep_text() -> String:
	return Tr.shown(_sleep_word())


## То же словом для Tr.pack (наследник меняет слово).
func _sleep_word() -> String:
	# Белый луч горит, а котик спит: сказать почему — иначе ночная смена выглядит сломанной.
	if not told_night():
		return Tr.word("спит до рассвета")
	if why == Why.NO_PAY:
		# Рыбки в копилках есть, а до места зона не дотянулась: подкладывать ещё — без толку.
		return Tr.word("спит: место вне зон копилок") if pail_word() != "" else Tr.word("спит: на ночь мало рыбок")
	if why != Why.NONE:
		return Tr.word("спит: ночью тут нет дела")
	return Tr.word("спит до рассвета")


## Взять рыбку за смену из казны хозяина: место должно стоять в зоне его копилки, а рыбка
## берётся из неё или, если она пуста, из любой другой копилки хозяина (FishPail.pay).
func _try_pay() -> void:
	var pail: FishPail = linked_pail()
	if pail != null and FishPail.pay(pail, owner_uid, Balance.WORKER_PAY):
		paid_day = Game.day_number
		_note_pay(Balance.WORKER_PAY)
		Workers.tip_school(self)
		return
	if _said_pay_day != Game.day_number:
		_said_pay_day = Game.day_number
		var ask: String = Tr.word("положи рыбки в копилку")
		if pail == null:
			# Место вне зон копилок: в казне рыбки могут и лежать — до места не дотянулась зона.
			ask = Tr.word("место вне зон копилок — поставь копилку ближе или открой к ней проход") \
					if FishPail.treasury(owner_uid) >= Balance.WORKER_PAY else Tr.word("поставь рядом копилку и положи в неё рыбки")
		_tell_owner(Tr.pack("%s ждёт рыбку за смену: %s.", [worker_word(), ask]), Color(1.0, 0.8, 0.6))


## Работник без рыбки за смену, чьё место стоит вне зон копилок хозяина (хост): взять её тут
## негде, и он уходит на свободное место хозяина в зоне — там и получит. Так места, что
## оказались вне зон, когда те потекли по клеткам, не держат работников зря; так же — когда
## хозяин снял копилку или заложил к ней проход. false — место в зоне (в казне просто пусто)
## или идти некуда: работник ждёт тут и зовёт хозяина (_try_pay).
func _leave_zoneless() -> bool:
	if not joins_pool() or pail_problem() == "":
		return false
	var to: Workplace = Workers.spare_place(self)
	if to == null:
		return false
	var who: String = worker_word()
	var was: String = place_word()
	send_worker(to)
	to._tell_owner(Tr.pack("%s ушёл: %s стоит вне зон копилок. Теперь %s.", [who, was, to.job_word()]), Color(1.0, 0.8, 0.6))
	return true


## Почему у места нет дела, пока хозяин чего-то не поставит или не принесёт (Why.NONE — дело
## есть или появится само): рядом нет источника (воды, деревьев), цели, сундука для добычи, или
## сундук заперт. Тогда рыбку за смену работник не берёт, пока дело не появится (решение агента
## после игры ребёнка 21.12.2026: удочка у пустого пруда и корзина без сундука брали по рыбке за
## смену и не приносили ничего, а ребёнок не понимал, куда уходят рыбки). «Рыбы мало», «сундук
## полон», «заказ выполнен» — дело было и будет само: за смену платят, как раньше. А вот рядом одни
## ящики заказа, и добычи места в них не заказано — это не «полон»: сама она туда не ляжет никогда
## (двор ребёнка 24.12.2026: три корзины у ящиков брали по рыбке и не собрали ни плода). Наследник
## добавляет свои случаи.
func setup_missing() -> int:
	var w: int = work_why()
	if w == Why.CHEST_FULL and only_order_boxes() and _not_ordered():
		return w
	return w if w in [Why.NO_SOURCE, Why.NO_TARGET, Why.NO_CHEST, Why.LOCKED] else Why.NONE


## Рыбка за смену ждёт работника: место в зоне копилки, и в казне есть чем платить. Утром он
## заглядывает в копилку не сразу (Balance.WORKER_PAY_CHECK) — эти секунды он «ждёт рыбку», но
## лапа хозяина не нужна: доска хозяйства не ставит «?», колокольчик не звенит (FarmBoard).
func pay_ready() -> bool:
	return linked_pail() != null and FishPail.treasury(owner_uid) >= Balance.WORKER_PAY


## Место вне зон копилок хозяина, хотя копилки у него есть: рыбку за смену тут взять негде, и
## работники сюда за делом не ходят. "" — место в зоне (или копилок у хозяина ещё нет вовсе:
## первая смена расколдованного — даром, копилку просят потом).
func pail_problem() -> String:
	return Tr.shown(pail_word())


## То же словом для Tr.pack ("" — место в зоне).
func pail_word() -> String:
	if linked_pail() != null or FishPail.of_owner(owner_uid).is_empty():
		return ""
	# Коротко: у тележки к этой строке добавляется « · ПКМ — повернуть» и « · [X] — забрать».
	# Не «нет копилки рядом»: копилка может стоять за стеной в двух клетках — зона течёт по
	# клеткам и сквозь твёрдое не идёт.
	return Tr.word("вне зон копилок")


## Чего свободному месту не хватает, чтобы работник взялся за дело: сначала своё (сундук,
## вода, цель), потом — зона копилки.
func lacks() -> String:
	return Tr.shown(lacks_word())


## То же словом для Tr.pack ("" — всего хватает).
func lacks_word() -> String:
	if told_stop():
		return Tr.word("красный луч — стой")
	var miss: String = setup_word()
	return miss if miss != "" else pail_word()


## Копилка хозяина, в зоне которой стоит место (FishPail.zone: шаги по клеткам): ближняя с
## рыбкой, а если все пусты — ближняя пустая. null — место вне зон копилок.
func linked_pail() -> FishPail:
	return FishPail.zone_of(cell, owner_uid)


## Ближайший сундук не дальше WORK_CHEST_CELLS клеток (не ящик червя: он — червю), с
## которым место работает (chests).
func linked_chest() -> Chest:
	var all: Array = chests()
	return all[0] if not all.is_empty() else null


## Сундуки, с которыми работает это место: все не дальше WORK_CHEST_CELLS клеток, ближние
## первыми, — а пока хозяина места нет в мире выделенного сервера, только его собственные и
## ничьи (NetLapse.stranger_to). Иначе гость ставил бы свой сундук ближе хозяйского — и добыча
## ушедшего шла ему; свой ящик заказа — и мастер делал бы ему вещи из припасов хозяина (#969).
## Тому, чей сундук пропущен, об этом говорится один раз. boxes — и ящики червя.
func chests(boxes: bool = false) -> Array:
	var all: Array = chests_near(cell, boxes)
	# Сундук соседа по миру месту не свой (Chest.neighbour): он закрыт — добычу из него потом не
	# забрать, а припасы из него не берутся. Хозяйство у самой таблички работает со своими сундуками.
	all = all.filter(func(m) -> bool: return (m as Chest).neighbour() == null)
	if not Game.fair.sites.lots.is_empty():
		var own_bot: int = Game.fair.sites.bot_id(owner_uid)
		all = all.filter(func(m) -> bool: return Game.fair.sites.bot_id(m.owner_uid) == own_bot)
	if not NetLapse.gone(owner_uid):
		return all   # одиночная, своя игра по сети, хозяин в мире: как было
	var out: Array = []
	for m in all:
		if NetLapse.stranger_to(self, m):
			NetLapse.tell_skipped(self, m)
		else:
			out.append(m)
	return out


## Есть ли не дальше WORK_CHEST_CELLS клеток от клетки c сундук с замочком (Chest.stash): в
## chests_near его нет, и место без других сундуков говорит не «поставь сундук рядом», а
## «сундук рядом с замочком».
static func stash_near(c: Vector2i) -> bool:
	var r: int = Balance.WORK_CHEST_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(c + Vector2i(dx, dy))
			if m != null and is_instance_valid(m) and m is Chest and (m as Chest).stash:
				return true
	return false


## Чего не хватает месту без сундука рядом — словом для Tr.pack (setup_word наследника).
func no_chest_word() -> String:
	return Tr.word("сундук рядом с замочком") if stash_near(cell) else Tr.word("поставь сундук рядом")


## Месту не хватает сундука рядом — нет ни одного, и с замочком тоже (корзина, пенёк лесоруба,
## верстак: setup_word — no_chest_word). Тогда по E хозяину — где сундук взять (chest_how).
func lacks_chest() -> bool:
	return setup_word() == Tr.word("поставь сундук рядом")


## Где взять сундук — строка герою p (Tr.pack) по его рюкзаку: сундук уже есть — поставить; медных
## слитков хватает — сделать; хватает руды — сначала слитки; нет и её — где её копать. Числа — из
## рецептов. Игра ребёнка 21.12.2026: корзина весь вечер ждала «поставь сундук рядом», ребёнок
## ставил ящики заказа, а сундук не сделал, хотя медной руды в рюкзаке было 17 — на сундук хватало.
static func chest_how(p) -> String:
	var reach: int = Balance.WORK_CHEST_CELLS
	var need: int = int((DB.find_recipe_for(IDs.I.CHEST).get("in", {}) as Dictionary).get(IDs.I.COPPER_INGOT, 3))
	var per: int = maxi(1, int((DB.find_recipe_for(IDs.I.COPPER_INGOT).get("in", {}) as Dictionary).get(IDs.I.COPPER_ORE, 2)))
	var inv = p.get("inv") if p != null and is_instance_valid(p) else null
	var chests: int = inv.count_of(IDs.I.CHEST) if inv != null else 0
	var ingots: int = inv.count_of(IDs.I.COPPER_INGOT) if inv != null else 0
	var ore: int = inv.count_of(IDs.I.COPPER_ORE) if inv != null else 0
	if chests > 0:
		return Tr.pack("Сундук у тебя в рюкзаке: поставь его не дальше %d клеток отсюда.", [reach])
	if ingots >= need:
		return Tr.pack("Сундук делают лапками из медных слитков (нужно %d): рюкзак, раздел «Хозяйство». Поставь его не дальше %d клеток отсюда.",
				[need, reach])
	if ingots + int(float(ore) / float(per)) >= need:
		return Tr.pack("Сундук делают из медных слитков (нужно %d), слиток — из медной руды (по %d), руды хватает. Рюкзак, раздел «Хозяйство»; сундук поставь не дальше %d клеток.",
				[need, per, reach])
	return Tr.pack("Сундук делают из медных слитков (нужно %d), слиток — из медной руды (по %d). Руду копают в жилах под землёй. Сундук поставь не дальше %d клеток.",
			[need, per, reach])


## Ближайший к клетке c сундук не дальше WORK_CHEST_CELLS клеток (и для прилавка).
static func chest_near(c: Vector2i) -> Chest:
	var all: Array = chests_near(c)
	return all[0] if not all.is_empty() else null


## Все сундуки не дальше WORK_CHEST_CELLS клеток от клетки c, ближние первыми (равные — слева
## направо, сверху вниз: порядок один у хоста и клиента). Ящики червя — только с boxes:
## в них лежит груз червя, брать из них можно, а класть в них — нет. Сундуков с замочком
## (Chest.stash) здесь нет: это запас хозяина, хозяйство его не трогает — ни работники, ни
## прилавок, ни ракета, ни гондола, ни печка.
static func chests_near(c: Vector2i, boxes: bool = false) -> Array:
	# Счёт на бумаге (AwayFarm): постройки в это время не ставят и не снимают, а спрашивают о
	# сундуках по нескольку раз на ходку — ответ помнится на весь счёт.
	if Game.on_paper:
		var key: Vector3i = Vector3i(c.x, c.y, 1 if boxes else 0)
		if not paper_chests.has(key):
			paper_chests[key] = _chests_near(c, boxes)
		return (paper_chests[key] as Array).duplicate()
	return _chests_near(c, boxes)


static var paper_chests: Dictionary = {}
## Счёт на бумаге: номера растений, до которых дотянется место (ключ — номер узла места). Корзина
## и пенёк ищут своё дерево среди них, а не среди всех растений мира: поисков за двенадцать смен
## — тысячи. Список ведёт AwayFarm (после рассвета на бумаге дописывает ростки).
static var paper_reach: Dictionary = {}


## Среди каких растений место ищет своё: в игре — все растения мира (число: for идёт от нуля),
## на бумаге — только те, что в досягаемости (список номеров).
func plant_scan() -> Variant:
	if Game.on_paper and paper_reach.has(get_instance_id()):
		return paper_reach[get_instance_id()]
	return World.plants.size()


## Счёт на бумаге: дела нет, потому что не пришло время (плоды зреют, деревья растут), — через
## сколько секунд оно может появиться, не раньше. До тех пор место не спрашивают. 0 — неизвестно
## (спросят на следующем шаге), INF — ждать нечего.
func paper_wait() -> float:
	return 0.0


static func _chests_near(c: Vector2i, boxes: bool) -> Array:
	var found: Array = []
	var r: int = Balance.WORK_CHEST_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(c + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not (m is Chest):
				continue
			if m is RequestBox and not boxes:
				continue
			if (m as Chest).stash:
				continue
			found.append([dx * dx + dy * dy, m])
	found.sort_custom(func(a, b) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		var ca: Vector2i = a[1].cell
		var cb: Vector2i = b[1].cell
		return ca.x < cb.x or (ca.x == cb.x and ca.y < cb.y))
	var out: Array = []
	for e in found:
		out.append(e[1])
	return out


## Сундуки рядом в том порядке, в каком в них кладут: сначала ящики заказа (в них идёт только
## заказанное), потом обычные сундуки; и те и другие — ближние первыми.
func _stow_order() -> Array:
	var boxes: Array = []
	var plain: Array = []
	for m in chests():
		if m is OrderBox:
			boxes.append(m)
		else:
			plain.append(m)
	return boxes + plain


## Ближний сундук, куда влезет предмет id (null — сундуков рядом нет или все полны). Ящик
## заказа, где эту вещь ждут, — раньше обычного сундука.
func chest_for(id: int) -> Chest:
	for m in _stow_order():
		if chest_room(m, id):
			return m
	return null


## Положить n предметов id в сундуки рядом: сначала в ящики заказа, где эту вещь ждут (не
## больше, чем заказано), остальное — в обычные сундуки; ближние первыми. Возвращает, сколько
## не влезло. garden — подтверждённый урожай сборщика, только в своём обычном сундуке.
func stow_near(id: int, n: int, garden: bool = false) -> int:
	var left: int = n
	for m in _stow_order():
		if left <= 0:
			break
		var was: int = left
		left = stow(m, id, left, false, garden and (m as Chest).stores_garden_crop(owner_uid))
		if left != was:
			InvOps.chest_changed(m)
	return left


## Из хранилищ рядом — одни ящики заказа: то, что в них не заказано, положить некуда. Мастер и
## сборщик тогда говорят не «сундук полон», а «ящик не берёт — поставь сундук рядом».
func only_order_boxes() -> bool:
	var near: Array = chests()
	for m in near:
		if not (m is OrderBox):
			return false
	return not near.is_empty()


## Добычу места, которой после work_why некуда лечь, рядом никто не заказывал (наследник).
func _not_ordered() -> bool:
	return false


## Ящики заказа рядом (не дальше WORK_CHEST_CELLS клеток), где заказана вещь id, ближние первыми.
func order_boxes(id: int) -> Array:
	var out: Array = []
	for m in chests():
		if m is OrderBox and (m as OrderBox).ordered(id):
			out.append(m)
	return out


## Сколько вещи id ещё ждут ящики заказа рядом. −1 — её рядом никто не заказывал: работник
## делает её про запас, как раньше. 0 — заказана и набрана: заказ выполнен.
func order_left(id: int) -> int:
	var boxes: Array = order_boxes(id)
	if boxes.is_empty():
		return -1
	var n: int = 0
	for b in boxes:
		n += (b as OrderBox).wants(id)
	return n


## Начать ходку (наследник): задать trip_cells, вызвать _leave(секунды) или _go(IDLE, причина).
func _start_trip() -> void:
	pass


## Котик дошёл до цели (наследник): взять или отдать.
func _midway() -> void:
	pass


## Ходка закончилась (наследник): положить принесённое.
func _finish_trip() -> void:
	pass


func _leave(seconds: float) -> void:
	_trip = maxf(0.5, seconds / _haste())
	_timer = _trip
	_mid = false
	progress = 0.0
	_go(St.WORK, Why.NONE)


## Есть ли в сундуке место под предмет id. Ящик заказа берёт только заказанное и только пока
## его меньше, чем просили.
static func chest_room(chest: Chest, id: int) -> bool:
	if chest is OrderBox and (chest as OrderBox).wants(id) <= 0:
		return false
	for s in chest.slots:
		if s.is_empty() or (s.id == id and s.count < DB.item_max_stack(id)):
			return true
	return false


## Положить n предметов id в сундук, как в рюкзак: сначала в начатые стопки до предела,
## потом в пустые ячейки. Возвращает, сколько не влезло. (Chest.receive_item рассчитан на
## луч и раздатчик — по одному предмету: стопку он кладёт в первую пустую ячейку целиком.)
## В ящик заказа идёт только заказанное и не больше числа (OrderBox.put). back — вещь
## возвращают туда, откуда взяли (остаток тележки, припасы прерванной работы): кладётся как
## в обычный сундук.
static func stow(chest: Chest, id: int, n: int, back: bool = false, garden: bool = false) -> int:
	if chest is OrderBox and not back:
		return (chest as OrderBox).put(id, n)
	var left: int = Inventory.stack_into(chest.slots, id, n, 0, -1, 0, garden)
	if left != n:
		chest.queue_redraw()
	return left


func _count(n: int) -> void:
	moved = mini(moved + n, 9999)
	if n > 0 and is_instance_valid(Game.star_echo):
		Game.star_echo.worked(self)


# ------------------------------------------------------------------ ОБРАЗЕЦ ИЗ ОКНА
## Окно образца (SamplePanel, ADR-007, этап 0): у верстака и тележки образец выбирают из
## списка, без вещи в лапе. Герой клиента шлёт хосту InvOp.NEURON, а номер вещи байтом не
## влезает: act = ACT_SAMPLE + старшие биты номера, arg — младшие (вещей до
## ACT_SAMPLE_SPAN × 256).
const ACT_SAMPLE: int = 1
const ACT_SAMPLE_SPAN: int = 4
## Учёба работника (Workers.teach): команда хозяйства, а не места — клетка в ней не смотрится.
const ACT_TEACH: int = 0xF0
## Окно образца открылось — погладить своего работника, как это делала E у места.
const ACT_PET: int = 0


## Команда «образец id» для InvOp.NEURON: {act, arg}.
static func sample_cmd(id: int) -> Dictionary:
	var v: int = clampi(id, 0, ACT_SAMPLE_SPAN * 256 - 1)
	return {"act": ACT_SAMPLE + (v >> 8), "arg": v & 0xFF}


## Вещь из команды окна образца (−1 — команда не про образец).
static func sample_from(act: int, arg: int) -> int:
	if act < ACT_SAMPLE or act >= ACT_SAMPLE + ACT_SAMPLE_SPAN:
		return -1
	return ((act - ACT_SAMPLE) << 8) | (arg & 0xFF)


## Выбирают ли месту образец в окне (верстак, тележка).
func takes_sample() -> bool:
	return false


## Нынешний образец (IDs.I.NONE — нет: мастер ждёт, тележка возит всё подряд).
func sample_now() -> int:
	return IDs.I.NONE


## Что показать в окне образца: номера вещей, IDs.I.NONE — первым («без образца», «всё подряд»).
func sample_choices(_hero) -> Array:
	return []


## Ставит ли E с вещью в лапе образец сразу (тогда окно по E не открывается).
func quick_sample(_hero) -> bool:
	return false


## Хост и одиночная: поставить образец id (IDs.I.NONE — снять). Ответ — ключ или Tr.pack:
## переведёт тот, кто прочтёт.
func set_sample_by(_p, _id: int) -> String:
	return ""


## Выбор в окне образца: хост и одиночная — сразу, клиент — командой хосту. cb(строка на
## языке игрока).
func pick_sample(p, id: int, cb: Callable = Callable()) -> void:
	if Net.is_authority():
		var said: String = Tr.shown(set_sample_by(p, id))
		if cb.is_valid():
			cb.call(said)
		return
	var c: Dictionary = sample_cmd(id)
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": int(c["act"]), "arg": int(c["arg"])},
			func(_ok: bool, reason: String) -> void:
				if cb.is_valid():
					cb.call(reason))


## Хост: команда окна образца героя клиента (InvOp.NEURON). Ответ — ключ или Tr.pack.
func net_cmd(p, act: int, arg: int) -> String:
	if act == ACT_PET:
		pet_by(p)
		return ""
	var id: int = sample_from(act, arg)
	if id < 0 or not takes_sample():
		return ""
	return set_sample_by(p, id)


## Хост и одиночная: погладить своего работника — сердечко над ним (бит в net_state) и «мяу».
func pet_by(p) -> void:
	if worker > 0 and mine(p):
		_pet_t = 1.4
		_sound("cat_meow", -12.0, 1.4)


## Окно образца открылось у своего героя: E у места гладила работника — гладит и теперь.
## Клиент просит хоста (ACT_PET); строка «чем занят» стоит наверху окна.
func greet(p) -> void:
	if Net.is_authority():
		pet_by(p)
		return
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": ACT_PET, "arg": 0})


# ------------------------------------------------------------------ ИГРОК

## E у места (хост и одиночная): что тут происходит; своего работника — погладить. Месту без
## сундука рядом — ещё строка хозяину, где сундук взять (chest_how).
func interact(p) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	pet_by(p)
	p.tell(status_pack(), Color(0.85, 0.9, 1.0))
	if (owner_uid < 0 or mine(p)) and lacks_chest():
		p.tell(chest_how(p), Color(1.0, 0.85, 0.6))
	elif worker > 0 and mine(p):
		var tip: String = advice()
		if tip != "":
			p.tell(Tr.pack("Совет: %s.", [tip]), Color(1.0, 0.85, 0.6))


## Совет хозяину у места с работником: дело идёт, а толку мало — и что с этим сделать. Не
## затор и не «?»; "" — советовать нечего. Ключ или Tr.pack, без точки (наследник).
func advice() -> String:
	return ""


## Что сейчас с местом — полной строкой на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки герою (E у места): ключ или Tr.pack — переведёт тот, кто прочтёт. E жмёт и
## герой клиента, а хост говорит на своём языке (ADR-013, Л3).
func status_pack() -> String:
	if worker <= 0:
		var miss: String = lacks_word()
		var tail: String = Tr.pack(" А пока: %s.", [miss]) if miss != "" else ""
		if joins_pool() and Workers.pool_size(self) > 0:
			return Tr.pack("%s: место свободно. Работник придёт сам, когда тут появится дело, а у него самого дела не будет.%s",
					[place_word(true), tail])
		if Workers.come_alone():
			return Tr.pack("%s: место свободно. На рассвете придёт котик и останется работать.%s", [place_word(true), tail])
		return Tr.pack("%s: место свободно. Ночью отбей звёздочку котика-ниндзя или ударь его дважды — расколдуешь, и он останется работать.%s",
				[place_word(true), tail])
	var who: String = worker_word()
	match state:
		St.SLEEP:
			return Tr.join([doing_word(who, _sleep_word()), "."], "")
		St.REST:
			if pail_word() != "":
				return Tr.pack("%s ждёт рыбку за смену: место вне зон копилок. Поставь копилку ближе или открой к ней проход.", [who])
			return Tr.pack("%s ждёт рыбку за смену: положи рыбки в копилку рядом.", [who])
		St.COME:
			return Tr.pack("%s идёт сюда работать: на прежнем месте дела не было.", [who])
	# Секунда между ходками — тоже работа: причины стоять нет.
	if state == St.WORK or why == Why.NONE:
		return Tr.pack("%s работает. За смену: %d.", [who, moved])
	return Tr.pack("%s. За смену: %d.", [doing_word(who, _why_word()), moved])


## Что с работником — без имени, для доски хозяйства (FarmBoard): «работает», «спит до
## рассвета», «ждёт: сундук полон».
func state_text() -> String:
	return Tr.shown(state_word())


## То же словом для Tr.pack (строка прилавка с продавцом).
func state_word() -> String:
	match state:
		St.SLEEP:
			return _sleep_word()
		St.REST:
			return Tr.word("берёт рыбку за смену") if pay_ready() else Tr.pack("ждёт рыбку: %s", [_rest_ask_word()])
		St.COME:
			return Tr.word("идёт сюда работать")
	if state == St.WORK or why == Why.NONE:
		return _work_word()
	return _why_word()


## Что сделать хозяину, чтобы работник получил рыбку за смену: место вне зон копилок — до
## него должна дотянуться зона (в казне рыбки могут и быть), иначе — в казне пусто.
func _rest_ask() -> String:
	return Tr.shown(_rest_ask_word())


## То же словом для Tr.pack.
func _rest_ask_word() -> String:
	var far: String = pail_word()
	return far if far != "" else Tr.word("наполни копилку")


## Чем занят работающий — для доски (наследник: «делает: стекло»).
func _work_text() -> String:
	return Tr.shown(_work_word())


## То же словом для Tr.pack (наследник меняет слово).
func _work_word() -> String:
	return Tr.word("работает")


## Счёт работника для доски: «за смену 12» ("" — считать пока нечего).
func count_text() -> String:
	return tr("за смену %d") % moved if moved > 0 else ""


## То же коротко — для подсказки над хотбаром (без « · »: телефон режет плашку по нему).
func short_line() -> String:
	var who: String = worker_name()
	match state:
		St.SLEEP:
			return doing(who, _sleep_text())
		St.REST:
			return tr("%s ждёт рыбку: %s") % [who, _rest_ask()]
		St.COME:
			return tr("%s идёт сюда работать") % who
	if state == St.WORK or why == Why.NONE:
		return tr("%s работает, за смену %d") % [who, moved]
	return doing(who, _why_text())


## Почему работник стоит (без точки: и в подсказку, и в строку по E).
func _why_text() -> String:
	return Tr.shown(_why_word())


## То же словом для Tr.pack (наследник добавляет свои причины и зовёт super()).
func _why_word() -> String:
	match why:
		Why.NO_CHEST:
			# Сундук рядом есть, но с замочком (Chest.stash): так и сказать — иначе «поставь сундук»
			# у стоящего рядом сундука выглядит поломкой.
			if stash_near(cell):
				return Tr.word("ждёт: сундук рядом с замочком")
			return Tr.word("ждёт: поставь сундук рядом")
		Why.CHEST_FULL:
			return Tr.word("ждёт: сундук полон")
		Why.NO_TARGET:
			return Tr.word("ждёт: некуда везти")
		Why.NO_SOURCE:
			return Tr.word("ждёт: нет сундука за спиной")
		Why.NOTHING:
			return Tr.word("ждёт: пока нечего нести")
		Why.DONE:
			return Tr.word("ждёт: заказ выполнен")
		Why.LOCKED:
			return Tr.word("ждёт: сундук заперт")
		Why.STOP:
			return Tr.word("стоит: красный луч")
	return Tr.word("работает")


## Подсказка: у свободного места — кого оно ждёт, у занятого — что с работником (E гладит
## его и говорит то же подробнее). Плашка ПК вмещает около 60 знаков вместе с
## « · [X] — забрать» — длину сторожит сценарий workers.
func logic_hint() -> String:
	if worker <= 0:
		var miss: String = lacks()
		if miss != "":
			return "%s: %s" % [Tr.cap(place_name()), miss]
		# Работники у хозяина уже есть — свободный придёт сам; нет — нужен котик-ниндзя. В мире без ниндзя
		# котик придёт на рассвете (Workers.dawn_guests).
		if (joins_pool() and Workers.pool_size(self) > 0) or Workers.come_alone():
			return tr("%s ждёт работника") % Tr.cap(place_name())
		return tr("%s ждёт котика-ниндзя") % Tr.cap(place_name())
	return "[E] — %s" % short_line()


## Почему работник стоит — двумя-тремя словами над его головой ("" — работает или спит).
## На телефоне плашка у места — кнопка «Забрать», а не подсказка: без этой подписи было не
## узнать, чего ждёт котик, пока не нажмёшь E («непонятно, какой котик что делает» —
## плейтест, декабрь 2026).
func why_short() -> String:
	match state:
		St.REST:
			return tr("жду рыбку")
		St.COME:
			return tr("иду работать")
	if state != St.IDLE:
		return ""
	match why:
		Why.NO_CHEST:
			return tr("сундук с замочком") if stash_near(cell) else tr("нет сундука")
		Why.CHEST_FULL:
			return tr("сундук полон")
		Why.NO_TARGET:
			return tr("некуда везти")
		Why.NO_SOURCE:
			return tr("нет сундука сзади")
		Why.NOTHING:
			return tr("нечего нести")
		Why.DONE:
			return tr("заказ выполнен")
		Why.LOCKED:
			return tr("сундук заперт")
		Why.STOP:
			return tr("красный: стой")
	return ""


## Чужое место с работником не забрать; своё — можно: работник переедет. У хоста постройку
## снимает и прокси клиента, а не только свой герой (раньше хост спрашивал про своего — и
## клиент не мог снять собственную тележку).
func pickup_denied_for(hero) -> String:
	if worker > 0 and owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return Tr.pack("Это рабочее место котика %s", [owner_nick if owner_nick != "" else Tr.word("другого игрока")])
	return super(hero)


func _on_destroyed() -> void:
	rehome_worker()
	super()


## Хозяин не вернулся в срок (NetLapse, ADR-018, этап С2): место станет ничьим. Ноша остаётся
## у места, а работник уходит ждать хозяина — вернётся и поставит новое место, котик придёт.
func lapse() -> void:
	if worker <= 0:
		return
	_finish_trip()
	Workers.push_waiting(owner_uid, worker - 1, paid_day, skill)
	_release()


## Место снимают (хост): его работник идёт на свободное место хозяина; нет такого — ждёт новое.
func rehome_worker() -> void:
	if worker > 0 and Net.is_authority() and owner_uid >= 0:
		var who: String = worker_word()
		var to: Workplace = Workers.spare_place(self)
		if to != null:
			to.take_worker(worker - 1, paid_day, cell, skill)
			_tell_owner(Tr.pack("%s перешёл: теперь %s.", [who, to.job_word()]), Color(0.75, 1.0, 0.7))
		else:
			Workers.push_waiting(owner_uid, worker - 1, paid_day, skill)
			_tell_owner(Tr.pack("%s подождёт: поставь корзину, тележку, удочку или верстак — он переедет.", [who]), Color(1.0, 0.85, 0.6))
	worker = 0
	skill = 0


# ------------------------------------------------------------------ РИСУНОК

## Доля пути котика от места: 0 — у места, 1 — у цели (туда и обратно за ходку).
func _away() -> float:
	if state != St.WORK:
		return 0.0
	return 1.0 - absf(progress * 2.0 - 1.0)


## Идёт ли котик обратно (несёт груз).
func _returning() -> bool:
	return state == St.WORK and progress >= 0.5


## Виден ли котик в точке at (локальной) на экране — с запасом на его рост и табличку.
func _in_view(at: Vector2) -> bool:
	if not is_inside_tree():
		return false
	var xf: Transform2D = get_global_transform_with_canvas()
	return get_viewport_rect().grow(VIEW_MARGIN * absf(xf.get_scale().x)).has_point(xf * at)


## Видно ли место или его работника: он в ходке уходит от места далеко. Удочки, корзины и
## носильщик на другом конце хозяйства работают, но картинку не пересобирают.
func paint_seen() -> bool:
	if OnScreen.sees(self, paint_box()):
		return true
	return worker > 0 and is_inside_tree() \
			and OnScreen.view(self).has_point(global_position + draw_offset() + Vector2(worker_spot()["at"]))


## Габарит рисунка места с работником у него, px от середины клетки (без ходки).
func paint_box() -> Rect2:
	return Rect2(-24.0, -48.0, 48.0, 64.0)


## Идёт ли работник сейчас сквозь твёрдую клетку: at — его ноги (локально). Так бывает,
## только когда дороги к цели нет и место ведёт его напрямик (worker_spot): стена ему не
## помеха, а зрителю её видно. Дверь домика — не стена: её он открывает.
func in_wall(at: Vector2) -> bool:
	if (state != St.WORK and state != St.COME) or not is_inside_tree():
		return false
	return not WorkerPath.passable(World.world_to_cell(to_global(at + Vector2(0.0, -6.0))))


## Где работник стоит у этого места, когда не в ходке (ноги, px от середины клетки).
func stand_at() -> Vector2:
	return HOME


## На сколько px поднять табличку работника, чтобы она не легла на чужую. У мест, что стоят
## в одной-двух клетках друг от друга, работники стоят почти вплотную, и их имена с подписями
## сливались в одно пятно («непонятно, какой котик что делает»). Высоту выбирает общий учёт
## табличек (Workers.label_lift): он видит и соседа этажом выше, и того, кто идёт мимо.
## at — ноги работника (локально), rise — низ букв имени над ногами, note — подпись над
## именем, walking — идёт ли он.
func label_lift(at: Vector2, rise: float, note: String, walking: bool) -> float:
	var base: Vector2 = global_position + draw_offset() + at - Vector2(0.0, rise)
	return Workers.label_lift(get_instance_id(), Workers.label_box(base, tag_name(), note), walking,
			float(LABEL_STACK) * LABEL_STEP * Workers.label_scale())


## Табличка работника, как она встанет сейчас: рамка в px мира (пустая — работника не видно).
## То же, что делает рисунок (_draw_worker), — для проверок и сервера без экрана.
func claim_label() -> Rect2:
	Workers.label_drop(get_instance_id())
	if worker <= 0:
		return Rect2()
	var spot: Dictionary = worker_spot()
	var walking: bool = bool(spot["walk"])
	var at: Vector2 = spot["at"] if walking else stand_at()
	if in_wall(at):
		return Rect2()
	if state == St.SLEEP:
		label_lift(at, SLEEP_RISE, "", false)
	else:
		label_lift(at, 30.0 + roundf(5.0 * Workers.label_scale()), why_short(), walking)
	return Workers.label_rect(get_instance_id())


## Перед каждой перерисовкой табличка снимается с учёта: нарисуется — встанет заново
## (_draw_worker). Так место без работника, за кадром или в стене чужим табличкам не мешает.
## Слой табличек рисует то, что записала перерисовка места, — он перерисовывается следом.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW or what == NOTIFICATION_EXIT_TREE:
		Workers.label_drop(get_instance_id())
	if what == NOTIFICATION_DRAW:
		_tags.clear()
		if _tag_layer != null:
			_tag_layer.queue_redraw()
	elif what == NOTIFICATION_ENTER_TREE and _tag_layer == null:
		_tag_layer = Node2D.new()
		_tag_layer.name = "Tags"
		_tag_layer.z_index = TAG_Z
		_tag_layer.draw.connect(_draw_tags)
		add_child.call_deferred(_tag_layer)


## Таблички работника слоем над котиками: то, что записал _draw_worker в этот кадр.
func _draw_tags() -> void:
	if light_cmd == 0 and _tags.is_empty():
		return
	_tag_layer.draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	_draw_order(_tag_layer)
	for t in _tags:
		Workers.draw_name(_tag_layer, t[0], String(t[1]))
		if String(t[3]) != "":
			Workers.draw_note(_tag_layer, t[2], String(t[3]))


## Приказ света — знаком в углу клетки: красный квадрат «стой», зелёная стрелка «сюда», белый
## полумесяц «ночная смена». Форма у каждого своя — цвет различают не все (ADR-030).
func _draw_order(ci: CanvasItem) -> void:
	if not (stop_lit() or told_call() or told_night()):
		return
	var o: Vector2 = order_at()
	ci.draw_rect(Rect2(o - Vector2(1.0, 1.0), Vector2(8.0, 8.0)), C_OUT)
	if stop_lit():
		ci.draw_rect(Rect2(o + Vector2(1.0, 1.0), Vector2(4.0, 4.0)), C_STOP)
	elif told_call():
		ci.draw_rect(Rect2(o + Vector2(2.0, 0.0), Vector2(2.0, 6.0)), C_CALL)
		ci.draw_rect(Rect2(o + Vector2(1.0, 1.0), Vector2(4.0, 1.0)), C_CALL)
		ci.draw_rect(Rect2(o + Vector2(0.0, 2.0), Vector2(6.0, 1.0)), C_CALL)
	else:
		ci.draw_rect(Rect2(o + Vector2(1.0, 0.0), Vector2(3.0, 1.0)), C_NIGHT)
		ci.draw_rect(Rect2(o + Vector2(0.0, 1.0), Vector2(2.0, 4.0)), C_NIGHT)
		ci.draw_rect(Rect2(o + Vector2(1.0, 5.0), Vector2(3.0, 1.0)), C_NIGHT)


## Где знак приказа, px от середины места (наследник — там, где его ничего не закрывает).
func order_at() -> Vector2:
	return Vector2(4.0, -11.0)


## Рамка работника, что стоит у своего места (ждёт, отдыхает, спит), в px мира; пустая —
## работника нет или он в пути. По ней курсор и палец «на котике» считаются наведёнными на
## его место (Workers.place_by_worker).
func worker_box() -> Rect2:
	if worker <= 0 or state == St.COME or (state == St.WORK and trip_cells != Vector2i.ZERO and not _still()):
		return Rect2()
	var at: Vector2 = global_position + stand_at()
	return Rect2(at.x - 8.0, at.y - 30.0, 16.0, 30.0)


## Работает ли работник не сходя с места (рыбак у удочки, мастер у верстака).
func _still() -> bool:
	return false


## Дорога ходки в px от середины места: от стоянки работника до цели trip_cells (WorkerPath).
## Считается один раз на ходку — и хостом (по её длине идёт счёт времени), и тем, кто
## рисует. Пусто — дороги нет.
func _trip_path() -> PackedVector2Array:
	if _path_for == trip_cells:
		return _path
	_path_for = trip_cells
	_path = PackedVector2Array()
	_path_len = 0.0
	if trip_cells == Vector2i.ZERO or not is_inside_tree():
		return _path
	var cells: Array[Vector2i] = WorkerPath.find(cell, cell + trip_cells)
	if cells.size() < 2:
		return _path
	_path.append(HOME)
	for i in range(1, cells.size()):
		var d: Vector2i = cells[i] - cell
		var p: Vector2 = Vector2(float(d.x * World.TILE), float(d.y * World.TILE) + HOME.y)
		_path_len += p.distance_to(_path[_path.size() - 1])
		_path.append(p)
	return _path


## Счёт на бумаге (AwayFarm): длины дорог помнятся на весь счёт — мир в это время не меняется,
## а ходок за двенадцать смен сотни. Ключ — место и цель (Vector4i), значение — клеток.
static var paper_roads: Dictionary = {}


## Сколько клеток в дороге до цели trip_cells (0 — дороги нет).
func path_cells() -> int:
	if Game.on_paper:
		var key: Vector4i = Vector4i(cell.x, cell.y, trip_cells.x, trip_cells.y)
		if not paper_roads.has(key):
			paper_roads[key] = 0 if trip_cells == Vector2i.ZERO \
					else maxi(0, WorkerPath.find(cell, cell + trip_cells).size() - 1)
		return int(paper_roads[key])
	return maxi(0, _trip_path().size() - 1)


## Где сейчас работник: {"at": ноги, px от середины места; "face": куда смотрит; "walk":
## идёт ли; "smoke": дороги нет — идёт напрямик «дымовым шагом»; "climb": лезет по стене}.
## У места — стоянка HOME; в ходке — точка дороги к цели и обратно; в пути с прежнего
## места — точка дороги оттуда.
func worker_spot() -> Dictionary:
	var f: float = 0.0
	var back: bool = false
	if state == St.WORK and trip_cells != Vector2i.ZERO:
		f = _away()
		back = _returning()
	elif state == St.COME:
		f = 1.0 - progress
		back = true
	else:
		return {"at": HOME, "face": 1, "walk": false, "smoke": false, "climb": false}
	var path: PackedVector2Array = _trip_path()
	if path.size() < 2 or _path_len <= 0.0:
		var side: int = signi(trip_cells.x) if trip_cells.x != 0 else 1
		return {"at": (HOME + Vector2(trip_cells) * float(World.TILE) * f).round(),
				"face": side * (-1 if back else 1), "walk": true, "smoke": true, "climb": false}
	var want: float = _path_len * clampf(f, 0.0, 1.0)
	var at: Vector2 = path[path.size() - 1]
	var run: float = 0.0
	var climb: bool = false
	for i in range(1, path.size()):
		var seg: float = path[i].distance_to(path[i - 1])
		if run + seg >= want or i == path.size() - 1:
			at = path[i - 1].lerp(path[i], clampf((want - run) / maxf(0.001, seg), 0.0, 1.0))
			var dx: float = path[i].x - path[i - 1].x
			# По стене вверх и вниз — лицом туда же, куда шёл; по полу — по ходу.
			climb = absf(dx) <= 0.5
			if not climb:
				_face = (1 if dx > 0.0 else -1) * (-1 if back else 1)
			break
		run += seg
	return {"at": at.round(), "face": _face, "walk": true, "smoke": false, "climb": climb}


## «Дымовой шаг»: три клубка дыма там, где котик идёт сквозь стену.
func _draw_smoke(at: Vector2) -> void:
	draw_smoke(self, at, _t)


## Три клубка дыма над точкой at холста ci (t — часы рисунка, с): работник идёт сквозь
## стену, покупатель прилавка скрылся за концом дорожки очереди (Stall).
static func draw_smoke(ci: CanvasItem, at: Vector2, t: float) -> void:
	var rise: float = fmod(t * 2.5, 1.0)
	for i in 3:
		var o: Vector2 = Vector2(float(i - 1) * 4.0, -5.0 - float(i) * 4.0 - rise * 3.0)
		var a: float = (0.6 - 0.15 * float(i)) * (1.0 - rise * 0.5)
		ci.draw_rect(Rect2((at + o - Vector2(3.0, 3.0)).round(), Vector2(6.0, 6.0)), Color(0.82, 0.84, 0.92, a))
		ci.draw_rect(Rect2((at + o - Vector2(2.0, 4.0)).round(), Vector2(4.0, 1.0)), Color(0.95, 0.96, 1.0, a))


## Котик-работник в точке at (ноги): стоит, идёт, спит. cargo — цвет ноши в лапках
## (прозрачный — нет), push — лапки вперёд (толкает тележку), still — стоит на месте и
## за работой (рыбак у удочки).
## Это тот же котик, что был ниндзя (Avatar, та же голова и повязка клана), только
## шубка белая, маски нет и на нём фартук; над головой — табличка с именем.
func _draw_worker(at: Vector2, face: int, cargo: Color = Color(0, 0, 0, 0), push: bool = false,
		still: bool = false) -> void:
	if worker <= 0:
		return
	# Сервер без экрана и котик за кадром: рисовать некому.
	if not PixelCanvas.can_draw() or not _in_view(at):
		return
	# Сквозь стену котик проходит «дымовым шагом» ниндзя: в камне его не видно, только дымок.
	if in_wall(at):
		_draw_smoke(at)
		return
	var idx: int = worker - 1
	var coat: Color = Avatar.CAT_COATS[int(Workers.LOOK_PARTS[0])]["base"]
	var f: float = -1.0 if face < 0 else 1.0
	if state == St.SLEEP:
		# Спит клубочком в фартуке, над ним «z» и табличка с именем.
		draw_rect(Rect2(at.x - 6.0, at.y - 5.0, 12.0, 5.0), C_OUT)
		draw_rect(Rect2(at.x + 3.0 * f - 2.0, at.y - 7.0, 5.0, 3.0), C_OUT)
		draw_rect(Rect2(at.x - 5.0, at.y - 4.0, 10.0, 4.0), coat)
		draw_rect(Rect2(at.x + 3.0 * f - 1.0, at.y - 6.0, 3.0, 2.0), coat)
		draw_rect(Rect2(at.x - 2.0, at.y - 4.0, 4.0, 4.0), Workers.apron(idx))
		var zy: float = at.y - 9.0 - fmod(_t * 2.0, 4.0)
		draw_rect(Rect2(at.x + 5.0, zy, 3.0, 1.0), Color(0.8, 0.9, 1.0, 0.8))
		draw_rect(Rect2(at.x + 6.0, zy + 1.0, 1.0, 1.0), Color(0.8, 0.9, 1.0, 0.8))
		draw_rect(Rect2(at.x + 5.0, zy + 2.0, 3.0, 1.0), Color(0.8, 0.9, 1.0, 0.8))
		_tags.append([Vector2(at.x, at.y - SLEEP_RISE - label_lift(at, SLEEP_RISE, "", false)), tag_name(), Vector2.ZERO, ""])
		return
	var walking: bool = (state == St.WORK or state == St.COME) and not still
	var carry: bool = cargo.a > 0.0
	var lay: Dictionary = Avatar.layout(Workers.look(), int(f), _t * 12.0 if walking else 0.0, _t,
			1.0 if walking else 0.0, false, carry or (push and walking))
	# Avatar рисует вокруг середины тела: ступни на полроста ниже начала координат.
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Workers.draw_cat(self, lay, idx, _t, 0.0, Workers.crew_of(self))   # на фартуке — наряд хозяина (ADR-010, А4)
	NinjaCat.draw_band(self, lay, BiomeStyle.ninja(World.biome).get("band", NinjaCat.BAND), _t)
	if carry:
		# Ноша в вытянутых лапках.
		var g: Rect2 = lay["glove"]
		var c: Vector2 = Vector2(g.get_center().x + 2.0 * f - 2.0, g.position.y - 1.0).round()
		draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(6.0, 6.0)), C_OUT)
		draw_rect(Rect2(c, Vector2(4.0, 4.0)), cargo)
		draw_rect(Rect2(c, Vector2(4.0, 1.0)), cargo.lightened(0.3))
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	# Таблички не ложатся друг на друга: занятую высоту табличка обходит сверху (label_lift).
	# На телефоне таблички крупнее (Workers.label_scale) — и шаг между ними тоже.
	var k: float = Workers.label_scale()
	# Чего ждёт — словами над именем: видно без E и без плашки.
	var note: String = why_short()
	var lift: float = label_lift(at, 30.0 + roundf(5.0 * k), note, walking)
	# Рисует слой табличек (_draw_tags): поверх котиков соседних мест.
	_tags.append([Vector2(at.x, at.y - 30.0 - roundf(5.0 * k) - lift), tag_name(),
			Vector2(at.x, at.y - 30.0 - roundf(16.0 * k) - lift), note])
	# Значки состояния — перед мордочкой, за краем головы (она шириной 14).
	var ix: float = at.x + (13.0 if f > 0.0 else -19.0)
	if state == St.REST:
		# Ждёт рыбку: рыбка и «?».
		var by: float = at.y - 22.0 + roundf(sin(_t * 3.0))
		draw_rect(Rect2(ix - 3.0, by, 6.0, 3.0), Color("#6FB8E8"))
		draw_rect(Rect2(ix + 3.0, by - 1.0, 2.0, 5.0), Color("#4E8FC0"))
		draw_rect(Rect2(ix + 7.0, by - 1.0, 2.0, 1.0), Color(1, 1, 1, 0.9))
		draw_rect(Rect2(ix + 8.0, by, 1.0, 2.0), Color(1, 1, 1, 0.9))
		draw_rect(Rect2(ix + 7.0, by + 3.0, 1.0, 1.0), Color(1, 1, 1, 0.9))
	elif state == St.IDLE and why != Why.NONE and why != Why.STOP and fmod(_t, 1.6) < 1.2:
		draw_rect(Rect2(ix + 3.0, at.y - 24.0, 2.0, 1.0), Color(1.0, 0.86, 0.4))
		draw_rect(Rect2(ix + 4.0, at.y - 23.0, 1.0, 2.0), Color(1.0, 0.86, 0.4))
		draw_rect(Rect2(ix + 3.0, at.y - 20.0, 1.0, 1.0), Color(1.0, 0.86, 0.4))
	if _pet_t > 0.0:
		var hy: float = at.y - 49.0 - (1.6 - _pet_t) * 5.0
		draw_rect(Rect2(at.x - 2.0, hy, 2.0, 2.0), C_HEART)
		draw_rect(Rect2(at.x + 1.0, hy, 2.0, 2.0), C_HEART)
		draw_rect(Rect2(at.x - 1.0, hy + 2.0, 3.0, 1.0), C_HEART)
		draw_rect(Rect2(at.x, hy + 3.0, 1.0, 1.0), C_HEART)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	if worker > 0:
		d["worker"] = {"name": worker - 1, "paid": paid_day, "moved": moved, "day": moved_day, "skill": skill}
		if night_day == Game.day_number:
			(d["worker"] as Dictionary)["night"] = night_day
	# Лучи после загрузки считаются в первом кадре, а счёт «пока тебя не было» — раньше них.
	if light_cmd != 0:
		d["light"] = light_cmd
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	var w = d.get("worker")
	if w is Dictionary:
		worker = posmod(int(w.get("name", 0)), Workers.NAMES.size()) + 1
		paid_day = int(w.get("paid", -1))
		moved = clampi(int(w.get("moved", 0)), 0, 9999)
		moved_day = int(w.get("day", -1))
		night_day = int(w.get("night", -1))
		_set_skill(int(w.get("skill", 0)))
		state = St.IDLE
	else:
		worker = 0
		skill = 0
		state = St.EMPTY
	why = Why.NONE
	light_cmd = int(d.get("light", 0)) & (LIGHT_STOP | LIGHT_CALL | LIGHT_NIGHT)
	_light_now = light_cmd
	queue_redraw()


## Хвост после базы (NET_TAIL): состояние u8 (биты 0–2 — St, включая COME; 3–6 — Why, 7 — сердечко) ·
## работник u8 (биты 0–4 — номер, 0 — свободно; 6–7 — звёзды) · метка хозяина u16 (0xFFFF — ничьё) · цель ходки dx, dy i8 ·
## перенесено за смену u8 (не больше 255) · доля простоя u8 (проценты, NET_IDLE_NONE — нет).
## Доля ходки — в progress базы. Бит 6 раньше был свободен: сборка, которая читает Why тремя
## битами, причины LOCKED и STOP видит как «работает».
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = (state & 7) | ((why & 15) << 3) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = _net_worker()
	b.encode_u16(o + 2, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b.encode_s8(o + 4, clampi(trip_cells.x, -127, 127))
	b.encode_s8(o + 5, clampi(trip_cells.y, -127, 127))
	b[o + 6] = mini(moved, 255)
	var idle: int = idle_share()
	b[o + 7] = NET_IDLE_NONE if idle < 0 else idle
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var st: int = clampi(b[o] & 7, St.EMPTY, St.COME)
	if st != state:
		_path_for = Vector2i(9999, 9999)   # новая ходка — дорога считается заново
	state = st
	why = clampi((b[o] >> 3) & 15, Why.NONE, Why.STOP)
	_read_net_worker(int(b[o + 1]))
	var u: int = b.decode_u16(o + 2)
	owner_uid = -1 if u == 0xFFFF else u
	trip_cells = Vector2i(b.decode_s8(o + 4), b.decode_s8(o + 5))
	moved = int(b[o + 6])
	_idle_net = -1 if int(b[o + 7]) == NET_IDLE_NONE else mini(int(b[o + 7]), 100)
	if (b[o] & 0x80) != 0 and _pet_t <= 0.0:
		_pet_t = 1.2
	queue_redraw()
	return o + NET_TAIL
