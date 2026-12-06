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
##     обратно. Ни поиска пути, ни моба; клиенту — хвост net_state.
## Считает хост. Снял своё место — работник ждёт (Game.workers_waiting) и переезжает на
## следующее, которое поставишь.

enum St { EMPTY, IDLE, WORK, REST, SLEEP }
## Почему работник стоит (для подсказки и значка «?»).
enum Why { NONE, NO_PAY, NO_CHEST, CHEST_FULL, NO_TARGET, NO_SOURCE, NOTHING }

const NET_TAIL: int = 7
const C_OUT: Color = Color("#2A1E24")
const C_HEART: Color = Color("#FF6A8A")
## Запас вокруг экрана, px мира: дальше него котика не рисуем (он ростом 30 px с табличкой).
const VIEW_MARGIN: float = 56.0

## Чьё место: uid профиля (−1 — ничьё, 0 — из одиночной игры), ник для подписи.
var owner_uid: int = -1
var owner_nick: String = ""
## Работник: 0 — место свободно, иначе номер имени + 1.
var worker: int = 0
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
var _pay_t: float = 0.0
var _mid: bool = false
var _t: float = 0.0
var _pet_t: float = 0.0
var _said_pay_day: int = -1


func has_time_animation() -> bool:
	return worker > 0


func worker_name() -> String:
	return Workers.worker_name(worker - 1)


## Что делает работник на этом месте (для строки «остался работать: …»).
func job_text() -> String:
	return ""


## Название места с маленькой буквы («корзина», «тележка»).
func place_name() -> String:
	return ""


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
	if Net.is_authority() and Game.workers_waiting.has(owner_uid) and worker <= 0:
		var was: Array = Game.workers_waiting[owner_uid]
		Game.workers_waiting.erase(owner_uid)
		worker = int(was[0]) + 1
		paid_day = int(was[1])
		_settle()
		_tell_owner("%s переехал: теперь %s." % [worker_name(), job_text()], Color(0.75, 1.0, 0.7))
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
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


# ------------------------------------------------------------------ РАБОТНИК

## Расколдованный котик остаётся работать (хост): имя — по seed, первая смена — даром.
func hire(hero, seed: int) -> void:
	if owner_uid < 0:
		stamp(hero)
	worker = posmod(seed, Workers.NAMES.size()) + 1
	paid_day = Game.day_number
	_pet_t = 1.6
	_settle()
	CatMob.puff(global_position)
	_sound("cat_meow", -8.0, 1.2)


func _settle() -> void:
	progress = 0.0
	_timer = 1.0
	trip_cells = Vector2i.ZERO
	_go(St.IDLE, Why.NONE)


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
	if worker <= 0 or not Net.is_authority():
		return
	if moved_day != Game.day_number:
		moved_day = Game.day_number
		moved = 0
	if _sleeps_now():
		if state != St.SLEEP:
			progress = 0.0
			trip_cells = Vector2i.ZERO
			_go(St.SLEEP, Why.NONE)
		return
	if paid_day != Game.day_number:
		_pay_t -= delta
		if _pay_t <= 0.0:
			_pay_t = Balance.WORKER_PAY_CHECK
			_try_pay()
		if paid_day != Game.day_number:
			progress = 0.0
			trip_cells = Vector2i.ZERO
			_go(St.REST, Why.NO_PAY)
			return
	if state == St.SLEEP or state == St.REST:
		_settle()
	_timer -= delta
	if state == St.WORK:
		progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
		if not _mid and progress >= 0.5:
			_mid = true
			_midway()
		if _timer <= 0.0:
			_finish_trip()
			_settle()
	elif _timer <= 0.0:
		_timer = 1.0
		_start_trip()


## Спит ли работник сейчас: все — ночью, сторож — днём (наследник).
func _sleeps_now() -> bool:
	return Game.is_night()


## «спит до рассвета» — и когда проснётся (сторож — «до заката»).
func _sleep_text() -> String:
	return "спит до рассвета"


## Взять рыбку за смену из копилки хозяина рядом.
func _try_pay() -> void:
	var pail: FishPail = linked_pail()
	if pail != null and pail.take(Balance.WORKER_PAY):
		paid_day = Game.day_number
		Farm.note(owner_uid, "pay", Balance.WORKER_PAY)
		_pet_t = 1.0
		_sound("pickup", -12.0, 1.5)
		return
	if _said_pay_day != Game.day_number:
		_said_pay_day = Game.day_number
		_tell_owner("%s ждёт рыбку за смену: %s." % [worker_name(), "положи рыбки в копилку" if pail != null
				else "поставь рядом копилку и положи в неё рыбки"], Color(1.0, 0.8, 0.6))


## Ближайшая копилка хозяина с рыбкой (или хоть какая — для подсказки), не дальше PAIL_REACH.
func linked_pail() -> FishPail:
	var best: FishPail = null
	var best_d: int = 1 << 30
	var r: int = Balance.PAIL_REACH
	for m in World.machines.values():
		if not (m is FishPail) or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var p: FishPail = m
		if p.owner_uid >= 0 and owner_uid >= 0 and p.owner_uid != owner_uid:
			continue
		var dc: Vector2i = p.cell - cell
		if absi(dc.x) > r or absi(dc.y) > r:
			continue
		# С рыбкой — лучше пустого; среди равных — ближнее.
		var d: int = dc.x * dc.x + dc.y * dc.y + (0 if p.fish >= Balance.WORKER_PAY else 100000)
		if d < best_d:
			best_d = d
			best = p
	return best


## Ближайший сундук не дальше WORK_CHEST_CELLS клеток (не ящик запроса: он — червю).
func linked_chest() -> Chest:
	return chest_near(cell)


## Ближайший к клетке c сундук не дальше WORK_CHEST_CELLS клеток (и для прилавка).
static func chest_near(c: Vector2i) -> Chest:
	var best: Chest = null
	var best_d: int = 1 << 30
	var r: int = Balance.WORK_CHEST_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(c + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not (m is Chest) or m is RequestBox:
				continue
			var d: int = dx * dx + dy * dy
			if d < best_d:
				best_d = d
				best = m
	return best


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
	_trip = maxf(0.5, seconds)
	_timer = _trip
	_mid = false
	progress = 0.0
	_go(St.WORK, Why.NONE)


## Есть ли в сундуке место под предмет id.
static func chest_room(chest: Chest, id: int) -> bool:
	for s in chest.slots:
		if s.is_empty() or (s.id == id and s.count < DB.item_max_stack(id)):
			return true
	return false


## Положить n предметов id в сундук, как в рюкзак: сначала в начатые стопки до предела,
## потом в пустые ячейки. Возвращает, сколько не влезло. (Chest.receive_item рассчитан на
## луч и раздатчик — по одному предмету: стопку он кладёт в первую пустую ячейку целиком.)
static func stow(chest: Chest, id: int, n: int) -> int:
	var left: int = Inventory.stack_into(chest.slots, id, n)
	if left != n:
		chest.queue_redraw()
	return left


func _count(n: int) -> void:
	moved = mini(moved + n, 9999)


# ------------------------------------------------------------------ ИГРОК

## E у места (хост и одиночная): что тут происходит; своего работника — погладить.
func interact(p) -> void:
	if p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if worker > 0 and mine(p):
		_pet_t = 1.4
		_sound("cat_meow", -12.0, 1.4)
	p.tell(status_line(), Color(0.85, 0.9, 1.0))


## Что сейчас с местом — полной строкой (её говорит E).
func status_line() -> String:
	if worker <= 0:
		return "%s: место свободно. Ночью отбей звёздочку котика-ниндзя или ударь его дважды — расколдуешь, и он останется работать." \
				% place_name().capitalize()
	var who: String = worker_name()
	match state:
		St.SLEEP:
			return "%s %s." % [who, _sleep_text()]
		St.REST:
			return "%s ждёт рыбку за смену: положи рыбки в копилку рядом." % who
	# Секунда между ходками — тоже работа: причины стоять нет.
	if state == St.WORK or why == Why.NONE:
		return "%s работает. За смену: %d." % [who, moved]
	return "%s %s. За смену: %d." % [who, _why_text(), moved]


## Что с работником — без имени, для доски хозяйства (FarmBoard): «работает», «спит до
## рассвета», «ждёт: сундук полон».
func state_text() -> String:
	match state:
		St.SLEEP:
			return _sleep_text()
		St.REST:
			return "ждёт рыбку: наполни копилку"
	if state == St.WORK or why == Why.NONE:
		return _work_text()
	return _why_text()


## Чем занят работающий — для доски (наследник: «делает: стекло»).
func _work_text() -> String:
	return "работает"


## Счёт работника для доски: «за смену 12» ("" — считать пока нечего).
func count_text() -> String:
	return "за смену %d" % moved if moved > 0 else ""


## То же коротко — для подсказки над хотбаром (без « · »: телефон режет плашку по нему).
func short_line() -> String:
	var who: String = worker_name()
	match state:
		St.SLEEP:
			return "%s %s" % [who, _sleep_text()]
		St.REST:
			return "%s ждёт рыбку: наполни копилку" % who
	if state == St.WORK or why == Why.NONE:
		return "%s работает, за смену %d" % [who, moved]
	return "%s %s" % [who, _why_text()]


## Почему работник стоит (без точки: и в подсказку, и в строку по E).
func _why_text() -> String:
	match why:
		Why.NO_CHEST:
			return "ждёт: поставь сундук рядом"
		Why.CHEST_FULL:
			return "ждёт: сундук полон"
		Why.NO_TARGET:
			return "ждёт: некуда везти"
		Why.NO_SOURCE:
			return "ждёт: нет сундука за спиной"
		Why.NOTHING:
			return "ждёт: пока нечего нести"
	return "работает"


## Подсказка: у свободного места — кого оно ждёт, у занятого — что с работником (E гладит
## его и говорит то же подробнее). Плашка ПК вмещает около 60 знаков вместе с
## « · [X] — забрать» — длину сторожит сценарий workers.
func logic_hint() -> String:
	if worker <= 0:
		return "%s ждёт котика-ниндзя" % place_name().capitalize()
	return "[E] — %s" % short_line()


## Чужое место с работником не забрать; своё — можно: работник переедет.
func pickup_denied() -> String:
	return pickup_denied_for(Game.player)


## То же для героя hero: у хоста постройку снимает и прокси клиента, а не только свой герой
## (раньше хост спрашивал про своего — и клиент не мог снять собственную тележку).
func pickup_denied_for(hero) -> String:
	if worker > 0 and owner_uid >= 0 and hero != null and is_instance_valid(hero) and not mine(hero):
		return "Это рабочее место котика %s" % (owner_nick if owner_nick != "" else "другого игрока")
	return ""


func _on_destroyed() -> void:
	if worker > 0 and Net.is_authority() and owner_uid >= 0:
		Game.workers_waiting[owner_uid] = [worker - 1, paid_day]
		_tell_owner("%s подождёт: поставь корзину, тележку, удочку или верстак — он переедет." % worker_name(), Color(1.0, 0.85, 0.6))
	worker = 0
	super()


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


## Идёт ли работник сейчас сквозь твёрдую клетку: at — его ноги (локально). Пути он не ищет —
## место ведёт его по прямой, — поэтому стена на дороге ему не помеха, а зрителю её видно.
func in_wall(at: Vector2) -> bool:
	if state != St.WORK or not is_inside_tree():
		return false
	return World.is_solid_cell(World.world_to_cell(to_global(at + Vector2(0.0, -6.0))))


## «Дымовой шаг»: три клубка дыма там, где котик идёт сквозь стену.
func _draw_smoke(at: Vector2) -> void:
	var rise: float = fmod(_t * 2.5, 1.0)
	for i in 3:
		var o: Vector2 = Vector2(float(i - 1) * 4.0, -5.0 - float(i) * 4.0 - rise * 3.0)
		var a: float = (0.6 - 0.15 * float(i)) * (1.0 - rise * 0.5)
		draw_rect(Rect2((at + o - Vector2(3.0, 3.0)).round(), Vector2(6.0, 6.0)), Color(0.82, 0.84, 0.92, a))
		draw_rect(Rect2((at + o - Vector2(2.0, 4.0)).round(), Vector2(4.0, 1.0)), Color(0.95, 0.96, 1.0, a))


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
		Workers.draw_name(self, Vector2(at.x, at.y - 17.0), worker_name())
		return
	var walking: bool = state == St.WORK and not still
	var carry: bool = cargo.a > 0.0
	var lay: Dictionary = Avatar.layout(Workers.look(), int(f), _t * 12.0 if walking else 0.0, _t,
			1.0 if walking else 0.0, false, carry or (push and walking))
	# Avatar рисует вокруг середины тела: ступни на полроста ниже начала координат.
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Workers.draw_cat(self, lay, idx, _t)
	NinjaCat.draw_band(self, lay, BiomeStyle.ninja(World.biome).get("band", NinjaCat.BAND), _t)
	if carry:
		# Ноша в вытянутых лапках.
		var g: Rect2 = lay["glove"]
		var c: Vector2 = Vector2(g.get_center().x + 2.0 * f - 2.0, g.position.y - 1.0).round()
		draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(6.0, 6.0)), C_OUT)
		draw_rect(Rect2(c, Vector2(4.0, 4.0)), cargo)
		draw_rect(Rect2(c, Vector2(4.0, 1.0)), cargo.lightened(0.3))
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	Workers.draw_name(self, Vector2(at.x, at.y - 35.0), worker_name())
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
	elif state == St.IDLE and why != Why.NONE and fmod(_t, 1.6) < 1.2:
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
		d["worker"] = {"name": worker - 1, "paid": paid_day, "moved": moved, "day": moved_day}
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
		state = St.IDLE
	else:
		worker = 0
		state = St.EMPTY
	why = Why.NONE
	queue_redraw()


## Хвост после базы (NET_TAIL): состояние u8 (биты 0–2 — St, 3–5 — Why, 7 — сердечко) ·
## работник u8 (0 — свободно) · метка хозяина u16 (0xFFFF — ничьё) · цель ходки dx, dy i8 ·
## перенесено за смену u8 (не больше 255). Доля ходки — в progress базы.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = (state & 7) | ((why & 7) << 3) | (0x80 if _pet_t > 0.4 else 0)
	b[o + 1] = worker & 0xFF
	b.encode_u16(o + 2, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	b.encode_s8(o + 4, clampi(trip_cells.x, -127, 127))
	b.encode_s8(o + 5, clampi(trip_cells.y, -127, 127))
	b[o + 6] = mini(moved, 255)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	state = clampi(b[o] & 7, St.EMPTY, St.SLEEP)
	why = clampi((b[o] >> 3) & 7, Why.NONE, Why.NOTHING)
	worker = clampi(int(b[o + 1]), 0, Workers.NAMES.size())
	var u: int = b.decode_u16(o + 2)
	owner_uid = -1 if u == 0xFFFF else u
	trip_cells = Vector2i(b.decode_s8(o + 4), b.decode_s8(o + 5))
	moved = int(b[o + 6])
	if (b[o] & 0x80) != 0 and _pet_t <= 0.0:
		_pet_t = 1.2
	queue_redraw()
	return o + NET_TAIL
