extends RefCounted

## Участник известен соседям по номеру двора. Ни uid, ни содержимое кошелька
## не уходят в таблицу. Менять хозяйство и закрывать смены может только хост.
enum Act { JOIN = 1, LEAVE, FOCUS, INVITE, ACCEPT, PEACE, TRADE, RAID, RAID_MODE }
enum RaidMode { SAFE, QUEUED, ON }
enum Phase { FREE, SENT, OFFER, READY, PLAY }
enum Result { NONE, WON, LOST, DRAW, PEACE }
const LANES := ["fish", "stall", "mail", "pay"]
const POND_LANE := 0b001
const STALL_LANE := 0b010
const ALL_LANES := 0b111
const WINDOW := 3
const INCOME_CAP := 6
const POINTS_PER_FISH := 3
const FOCUS_MIN := 3
const FOCUS_POINTS := 6
## Двор на автоматике (ADR-036): столько очков, если за смену свет сам отдал хозяйству хотя бы
## LIGHT_NEED приказов (note_light). Кратно POINTS_PER_FISH: стоит как одна рыбка в зачёт, поэтому
## строить схемы приятно, но не обязательно.
const LIGHT_POINTS := 3
const LIGHT_NEED := 2
const MAX_POINTS := 3 * INCOME_CAP * POINTS_PER_FISH + FOCUS_POINTS + LIGHT_POINTS
const ANGLER := 1
const MERCHANT := 2
const MAX_YARDS := 64
const Barter = preload("res://scripts/world/yard_truce.gd")

var _yards: Dictionary = {}  # номер → двор, включая соседей
var _members: Dictionary = {}  # uid → номер, только на хосте
var _next_id: int = 3
var _day: int = -1
var _traded: Dictionary = {}
var _kitted: Dictionary = {}  # кто за эту смену уже заказал детали схемы за рыбки (SchemeKit)
var _invited: Dictionary = {}
var _dirty: bool = false
var _remote: Dictionary = {}
const Sites = preload("res://scripts/world/fair_yards.gd")
var sites: Sites = Sites.new()
## Лазутчик соседа: раз за ночь вражды с ботом (FairSpy).
const Spy = preload("res://scripts/world/fair_spy.gd")
var spy: Spy = Spy.new()
## Ответ игрока: ночная вылазка к копилке соседа (FairHeist).
const Heist = preload("res://scripts/world/fair_heist.gd")
var heist: Heist = Heist.new()
## Смена, сыгранная после загрузки ещё раз, закрывается первым итогом (FairFirst).
const First = preload("res://scripts/world/fair_first.gd")
var _first: Array = []  # запись о смене, которая идёт сейчас (first_run)
var _first_key: String = ""
var _absent: Dictionary = {}  # номера дворов. Отсутствие не означает отказ от участия.
var _resend: int = 0
const RAID_SECONDS := 7.0
const RAID_RANGE := 3
const RAID_MAX := 3
## …а из копилки под замком — красный луч на ней (FishPail.locked, ADR-036) — не больше стольких.
const RAID_LOCK_MAX := 1
const RAID_RESERVE := 3
## Цвет строк ярмарки в ленте участника (_notify, _tell_raid).
const NOTE_COLOR := Color(1.0, 0.84, 0.46)
var _raiding: Dictionary = {}  # uid → незавершённый налёт, прерывается при уходе
var _raided: Dictionary = {}  # участвовал в успешном налёте с любой стороны, до рассвета
## Ловушка (_spring): uid налётчика → номера дворов, где его накрыла взрывная волна; до рассвета.
var _trapped: Dictionary = {}
## Ловушку не обойти (_watch). Ближе стольких клеток к копилке отсутствующего хозяина участник с
## включёнными налётами «у копилки»: это радиус датчика «ЧУЖОЙ» (BeamSensor).
const TRAP_REACH := 8
## Свои постройки у чужой копилки на выделенном сервере сверяем не каждый такт, а раз в столько секунд.
const CAMP_EVERY := 0.5
enum Trap { RAID, WAVE, CAMP, SEEN }
## Кому за эту смену уже сказали «ты впереди» (_tell_lead): номера дворов, до рассвета.
var _led: Dictionary = {}
var _soft_seen: Dictionary = {}  # uid → остаток мягкой посадки героя на прошлом такте (_blast_left)
var _camp_t: float = 0.0
## Смены, пропущенные в другом краю (catch_up): идёт ли их счёт и какие очки в зачёт, номер двора → список.
var _catching: bool = false
var _missed: Dictionary = {}
## Столько пропущенных смен закрываем по возвращении, не больше: начатую дома и полное окно таблицы.
const AWAY_SHIFTS := WINDOW + 1
## Вместо очков в catch_up: смена двора не в счёт — ни в таблицу, ни во вражду.
const PAUSED := -1
## Соперник растёт (_grow_rivals): столько закрытых смен подряд двор игрока впереди Снежка по
## среднему — и Снежок достраивает пруд.
const GROW_AFTER := 2
## Сосед вызывает сам (_bot_calls): бот зовёт на вражду игрока, чей средний счёт отличается от его
## не больше чем на BOT_CALL_GAP очков, и не чаще раза в BOT_CALL_EVERY смен.
const BOT_CALL_GAP := 3
const BOT_CALL_EVERY := 3
## Таблица созвездия: столько лучших дворов мир пишет в свою карточку (Links.card), ник — не длиннее.
const REALM_TOP := 3
const REALM_NICK := 16
## Флажки в мире (ADR-034): флажки побед хозяев копилок, которые видят все игроки мира. У хоста
## — из книг ярмарки, у клиента — что прислал хост (метка хозяина → флажки, show_flags).
const FLAGS_RESEND_MS := 8000
var _seen_flags: Dictionary = {}
var _flags_sent: Dictionary = {}
var _flags_t: int = 0


## Правило мира (Game.fair_rule, ADR-034 «Ярмарка — правило мира»). Выбирают один раз, когда мир
## создают; потом его не меняет ничто. Раньше участие включали и выключали кнопкой журнала: можно
## было подготовиться без счёта, вступить, а проигрывая — выйти и сбросить (сын хозяина, 23.12.2026).
##  * OPEN — мир до этого правила или сервер без флага: каждый решает за себя, один раз и насовсем;
##  * FAIR — двор входит в ярмарку сам, когда впервые за смену принёс три рыбки (invite_line);
##  * NONE — ярмарки нет: ни соседей, ни строк, ни кнопок.
enum Rule { OPEN, FAIR, NONE }


## Правило нового мира из сессии меню (Net.session) или флагов сервера --fair и --no-fair.
static func rule_from(session: Dictionary, args: PackedStringArray) -> int:
	if args.has("--no-fair"):
		return Rule.NONE
	if args.has("--fair"):
		return Rule.FAIR
	if session.has("load") or not session.get("fair") is bool:
		return Rule.OPEN
	return Rule.FAIR if session["fair"] else Rule.NONE


## Правило из файла мира: в старых файлах его нет.
static func clean_rule(raw: Variant) -> int:
	return raw if raw is int and raw in [Rule.OPEN, Rule.FAIR, Rule.NONE] else Rule.OPEN


## Для журнала сервера.
static func rule_text(rule: int) -> String:
	match rule:
		Rule.FAIR:
			return "есть, дворы входят сами"   # i18n: нет
		Rule.NONE:
			return "нет"   # i18n: нет
	return "по желанию каждого, один раз и насовсем"   # i18n: нет


func available() -> bool:
	return Game.fair_rule != Rule.NONE and not Game.creative and not Game.in_mission() and not Game.on_paper \
			and not Game.rivalry_available()


static func _yard(id: int, nick: String, focus: int = 0) -> Dictionary:
	return {"id": id, "nick": nick.left(16), "focus": focus, "next": focus, "ready": false,
			"last_focus": 3, "cash": [0, 0, 0, 0], "history": [], "phase": Phase.FREE, "target": 0,
			"rounds": 0, "wins": 0, "losses": 0, "result": Result.NONE, "flags": 0,
			"raider": "", "taken": 0, "raid_day": 0, "raid_rest": false, "raid_mode": RaidMode.SAFE}


## Сколько раз за смену автоматика сработала сама: необязательное пятое число книги смены. Его нет —
## ни разу (и в книгах старых сохранений).
static func light_runs(cash: Array) -> int:
	return int(cash[4]) if cash.size() > 4 else 0


## Очки за автоматику по книге смены, если смена вышла в плюс.
static func light_points(cash: Array) -> int:
	return LIGHT_POINTS if light_runs(cash) >= LIGHT_NEED else 0


## Одна смета для закрытия смены и прогноза в журнале. Цены и реальные выплаты не меняются.
static func tally(cash: Array, focus: int) -> Dictionary:
	var gross: int = 0
	var counted: int = 0
	for lane in 3:
		gross += int(cash[lane])
		counted += mini(INCOME_CAP, int(cash[lane]))
	var wages: int = int(cash[3])
	var counted_net: int = counted - wages
	var focus_cash: int = int(cash[focus])
	var bonus: int = FOCUS_POINTS if counted_net > 0 and focus_cash >= FOCUS_MIN else 0
	var light: int = light_points(cash) if counted_net > 0 else 0
	# Сколько не хватает именно по выбранному делу при нынешних зарплатах.
	# Если упёрлись в его потолок, заработок можно добавить в другом деле.
	var more: int = maxi(0, maxi(FOCUS_MIN - focus_cash, 1 - counted_net))
	if more > maxi(0, INCOME_CAP - focus_cash):
		more = -1
	return {"gross": gross, "net": gross - wages, "counted": counted, "bonus": bonus, "light": light,
			"score": maxi(0, counted_net) * POINTS_PER_FISH + bonus + light, "more": more}


static func points(cash: Array, focus: int) -> int:
	return int(tally(cash, focus)["score"])


static func rating(history: Array) -> int:
	return roundi(float(_total(history)) / float(maxi(1, history.size())))


static func _total(history: Array) -> int:
	var total: int = 0
	for score in history:
		total += int(score)
	return total


static func with_shift(history: Array, score: int) -> Array:
	var window: Array = history.slice(maxi(0, history.size() + 1 - WINDOW))
	window.append(score)
	return window


## Очки этой смены для строгого обгона при неизменном счёте соперника.
## Округление то же, что в таблице: равенство среднего места не повышает.
static func shift_goal(history: Array, rival_rating: int) -> int:
	var window: Array = with_shift(history, 0)
	var count: int = window.size()
	return maxi(0, (rival_rating + 1) * count - floori(float(count) * 0.5) - _total(window))


## Минимальный план дополнительных выплат по трём делам при уже известных зарплатах.
## Маска ограничивает только будущие выплаты. Уже полученные деньги остаются в зачёте.
## Пустой список — не хватит выплат в рамках маски; три нуля — выплаты уже достаточны.
static func catchup_plan(cash: Array, focus: int, shift_points: int, lane_mask: int = ALL_LANES) -> Array:
	if points(cash, focus) >= shift_points:
		return [0, 0, 0]
	var capacity: Array = []
	var counted_surplus: int = -int(cash[3])
	for lane in 3:
		var counted: int = mini(INCOME_CAP, int(cash[lane]))
		counted_surplus += counted
		capacity.append(INCOME_CAP - counted if lane_mask & (1 << lane) else 0)
	# Очки за автоматику уже заработаны, но дают их, как и бонус дела, только при плюсе.
	var need: int = shift_points - light_points(cash)
	var plain: int = maxi(1, ceili(float(need) / POINTS_PER_FISH)) - counted_surplus
	var focus_fish: int = maxi(0, FOCUS_MIN - int(cash[focus]))
	var with_bonus: int = maxi(1, ceili(float(need - FOCUS_POINTS) / POINTS_PER_FISH)) - counted_surplus
	with_bonus = maxi(focus_fish, with_bonus)
	var use_bonus: bool = focus_fish <= int(capacity[focus]) and with_bonus <= plain
	var best: int = with_bonus if use_bonus else plain
	if best > _total(capacity):
		return []
	var plan := [0, 0, 0]
	if use_bonus:
		plan[focus] = focus_fish
	var left: int = best - int(plan[focus])
	# Сначала выбранное дело, затем уже приносящее больше. Не расширяем все цепочки сразу.
	var secondary: Array = [(focus + 1) % 3, (focus + 2) % 3]
	if int(cash[secondary[1]]) > int(cash[secondary[0]]):
		secondary.reverse()
	for lane in [focus] + secondary:
		var take: int = mini(left, int(capacity[lane]) - int(plan[lane]))
		plan[lane] += take
		left -= take
	return plan


## Наименьшая прибавка, чтобы выиграть у очков и выполненного дела прошлой смены.
## Если ничьей хватит для победы во вражде, не требуем лишней выручки ради очков.
## Если прибавки равны, лучше выиграть по очкам и не зависеть от выбора соперника.
static func round_plan(cash: Array, focus: int, rival_points: int, rival_focus: int,
		lane_mask: int = ALL_LANES, draw_enough: bool = false) -> Dictionary:
	if draw_enough:
		var hold: Array = catchup_plan(cash, focus, rival_points, lane_mask)
		if hold.is_empty():
			return {"added": hold, "tie": false}
		var after: Array = cash.duplicate()
		for lane in 3:
			after[lane] += hold[lane]
		var scored: Dictionary = tally(after, focus)
		var ours: int = scored["score"]
		var result: int = compare(ours, rival_points, focus if int(scored["bonus"]) > 0 else 3, rival_focus)
		if result >= 0:
			return {"added": hold, "tie": result > 0 and ours == rival_points}
		# Прибавка дала равенство с проигрышем по бонусу. Без бонуса та же сумма дала бы
		# меньше очков, а следующая зачётная рыбка с бонусом уже выигрывает по очкам.
	var strict: Array = catchup_plan(cash, focus, rival_points + 1, lane_mask)
	if compare(rival_points, rival_points, focus, rival_focus) != 1:
		return {"added": strict, "tie": false}
	var missing_bonus: int = maxi(0, FOCUS_MIN - int(cash[focus]))
	if missing_bonus > 0 and not (lane_mask & (1 << focus)):
		return {"added": strict, "tie": false}
	var with_bonus: Array = cash.duplicate()
	with_bonus[focus] += missing_bonus
	# Для тай-брейка нужны и выручка выбранного дела, и положительная прибыль в зачёте.
	var tie: Array = catchup_plan(with_bonus, focus, maxi(rival_points, FOCUS_POINTS + POINTS_PER_FISH), lane_mask)
	if not tie.is_empty():
		tie[focus] += missing_bonus
		if strict.is_empty() or _total(tie) < _total(strict):
			return {"added": tie, "tie": true}
	return {"added": strict, "tie": false}


## Сравниваем два плана: с уже заработанной почтой и без неё. Улов и продажи —
## новые выплаты, а почта здесь только оплата завершённых рейсов. cash не меняем.
static func round_plan_with_mail(cash: Array, focus: int, rival_points: int, rival_focus: int,
		lane_mask: int, draw_enough: bool, waiting: int) -> Dictionary:
	var plan: Dictionary = round_plan(cash, focus, rival_points, rival_focus, lane_mask, draw_enough)
	var queued: int = mini(waiting, maxi(0, INCOME_CAP - int(cash[2])))
	if queued <= 0 or plan["added"] == [0, 0, 0]:
		return plan
	var after_mail: Array = cash.duplicate()
	after_mail[2] += queued
	var with_mail: Dictionary = round_plan(after_mail, focus, rival_points, rival_focus, lane_mask, draw_enough)
	if not with_mail["added"].is_empty() and (plan["added"].is_empty() \
			or _total(with_mail["added"]) < _total(plan["added"])):
		with_mail["mail"] = queued
		return with_mail
	return plan


func record(uid: int, lane: String, amount: int) -> void:
	if amount <= 0 or _members.is_empty() or not Net.is_authority() or not available():
		return
	var id: int = _members.get(uid, Sites.bot_id(uid))
	if id == 0:
		return
	var i: int = LANES.find(lane)
	if i < 0:
		return
	var cash: Array = _yards[id]["cash"]
	cash[i] = mini(9999, int(cash[i]) + amount)
	_dirty = true
	_tell_lead(id)


## Чья постройка с отметкой owner. 0 — одиночная игра; мир потом открыли по сети — это постройки
## самого хозяина мира, а не ничьи.
static func keeper(owner: int) -> int:
	return owner if owner != 0 else WormPets.uid_of(Game.local_player)


## Автоматика двора owner сработала сама (хост): датчик у хозяйства переключил приказ рабочему месту
## (Workplace.beam_reset_inputs) или заводной котик, пущенный лучом, довёз груз
## (ClockworkConsole._put). Рычаг и лента, пущенная рукой, не считаются. Не участник ярмарки ничего
## не заметит.
func note_light(owner: int) -> void:
	var uid: int = keeper(owner)
	# Датчик на дворе Снежка (FairYards.grow_light) засчитывается так же, как у игрока.
	var id: int = _members.get(uid, Sites.bot_id(uid))
	if id == 0 or not Net.is_authority() or _members.is_empty() or not available():
		return
	var cash: Array = _yards[id]["cash"]
	var runs: int = light_runs(cash)
	if runs >= LIGHT_NEED:
		return
	if cash.size() < 5:
		cash.append(0)
	cash[4] = runs + 1
	_dirty = true
	if light_points(cash) > 0 and _yards[id]["ready"] and _members.has(uid):
		_notify(id, Tr.pack("Ярмарка · двор работает сам! Автоматика: +%d очка, если смена выйдет в плюс.", [LIGHT_POINTS]))
	_tell_lead(id)


## Кузнец шлёт детали двору uid (хост): на ярмарке — раз в смену, false — сегодня уже слал. Не участнику —
## сколько угодно. Отметка — в файле мира: загрузка её не снимает.
func take_kit(uid: int) -> bool:
	if not available() or not _members.has(uid):
		return true
	if _kitted.has(uid):
		return false
	_kitted[uid] = true
	return true


## Участвует ли хозяин постройки в ярмарке: хост знает всех, клиент — только себя. В творческом
## мире ярмарки нет, а схемы для неё там собирают.
func takes_part(owner: int) -> bool:
	if Game.creative:
		return true
	return not _remote.is_empty() if Net.is_client() else _members.has(keeper(owner))


## Датчик «ГОНКА» (хост, BeamSensor, ADR-036): двор owner сейчас отстаёт. Во вражде — пока эта смена
## не обошла прошлую смену соперника: сегодняшних очков соседа не знает никто, и датчик их не выдаёт.
## Без вражды — пока смены не хватает, чтобы обойти ближайший двор выше в таблице. Первый в таблице,
## разминка до первого рассвета и не участник — не отстают.
func behind(owner: int) -> bool:
	if not Net.is_authority() or _members.is_empty() or not available():
		return false
	var id: int = _members.get(keeper(owner), 0)
	if id == 0 or not _yards[id]["ready"]:
		return false
	var y: Dictionary = _yards[id]
	if int(y["phase"]) == Phase.PLAY:
		return _lead(y) < 1
	var mine: int = rating(y["history"])
	var above: int = -1
	for other in _yards.values():
		var theirs: int = rating(other["history"])
		if theirs > mine and (above < 0 or theirs < above):
			above = theirs
	return above >= 0 and points(y["cash"], y["focus"]) < shift_goal(y["history"], above)


## Раунд вражды, если бы смена кончилась сейчас, а соперник повторил прошлую: 1 — впереди, 0 —
## вровень, −1 — позади. Правило то же, что у раунда (compare).
func _lead(y: Dictionary) -> int:
	var rival: Dictionary = _yards.get(int(y["target"]), {})
	var shifts: Array = rival.get("history", [])
	if shifts.is_empty():
		return 0
	var now: Dictionary = tally(y["cash"], y["focus"])
	return compare(now["score"], shifts.back(), y["focus"] if int(now["bonus"]) > 0 else 3, rival["last_focus"])


## Живой момент вражды: смена впервые обошла прошлую смену соперника — строка в ленте, одна за
## смену. Раньше весь день вражды лента молчала, и гонка была видна только в журнале. Хозяина нет
## в мире — скажем, когда он вернётся и двор заработает ещё.
func _tell_lead(id: int) -> void:
	var y: Dictionary = _yards[id]
	if id <= MERCHANT or _led.has(id) or _absent.has(id) or not y["ready"] or int(y["phase"]) != Phase.PLAY or _lead(y) < 1:
		return
	if first_run() != First.NONE:   # раунд решит первый итог, а не сегодняшняя книга
		return
	_led[id] = true
	var theirs: int = _yards[int(y["target"])]["history"].back()
	var ours: int = points(y["cash"], y["focus"])
	if ours == theirs:   # «впереди» при равных очках без причины читается как ошибка
		# TRANSLATORS: у тебя и у соперника за смену поровну, по {n} очков; {why} — что решило спор: «пруд побеждает прилавок»
		_notify(id, Tr.pack("Вражда · ты впереди! Очков поровну, по {n}, но {why}. Удержи до рассвета.",
				{"n": ours, "why": Tr.word(BEATS[y["focus"]])}))
		return
	_notify(id, Tr.pack("Вражда · ты впереди! %s в прошлой смене — %d очк., у тебя уже %d. Удержи до рассвета.",
			[_rival_name(int(y["target"])), theirs, ours]))


## Старт, возврат и изменение места в ящике могут изменить совет без новых очков.
## Размер и формат FAIR не фиксированы: личный снимок — прежний словарь, поле необязательное.
func mail_view_changed(uid: int) -> void:
	if Net.is_host() and _members.has(uid):
		_dirty = true


func runs_shop(uid: int) -> bool:
	return _members.has(uid) and _absent.has(_members[uid])


func _join(hero, uid: int) -> void:
	if _members.is_empty():
		_yards[ANGLER] = _yard(ANGLER, "")
		_yards[MERCHANT] = _yard(MERCHANT, "", 1)
		_day = Game.day_number
	_members[uid] = _next_id
	_yards[_next_id] = _yard(_next_id, String(hero.nick), working_lane(uid))
	_next_id += 1


## Первое дело участника — то, что у хозяина uid уже работает: удочка с рыбаком (0), иначе прилавок (1;
## продавец не нужен: покупатель берёт из сундука сам), иначе почтовая площадка (2); ничего нет — пруд. Раньше всем ставили пруд, и игрок с
## одним прилавком смену за сменой не брал бонус: журнал звал его «ещё 3 по делу «Пруд»» и «начни с
## удочки» (зонд вражды по сети, #1516).
static func working_lane(uid: int) -> int:
	var lanes: Dictionary = {}
	for m in World.machines.values():
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var owner = m.get("owner_uid")
		if owner == null or int(owner) != uid:
			continue
		if m is WorkRod and int(m.worker) > 0:
			lanes[0] = true
		elif m is Stall:
			lanes[1] = true
		elif m is MailPad:
			lanes[2] = true
	for lane in 3:
		if lanes.has(lane):
			return lane
	return 0


## Можно ли в этом краю налить свой пруд: копит дождевая бочка. В Адском краю нет ни озера, ни лужи, а
## бочка не копит (RainBarrel.rate; ярмарка по краям, ADR-034) — пруд там нальёт только привезённая
## вода, и журнал не зовёт к удочке тех, у кого её ещё нет (FarmBoard._rivalry_route).
static func pond_world() -> bool:
	return RainBarrel.rate(World.biome) > 0.0


## Переподключение к тому же миру. Имя и номер сетевого соединения могут поменяться.
func reconnect(hero) -> void:
	var id: int = _members.get(WormPets.uid_of(hero), 0)
	if id == 0:
		return
	_absent.erase(id)
	_cancel_raids(id)
	_yards[id]["nick"] = String(hero.nick).left(16)
	# Строки — в порядке событий. Вражда идёт — её начал налёт, а мир был со старым соперником:
	# сначала о мире. Вражды нет — налёт её начал, мир закончил: сначала о налёте.
	if int(_yards[id]["phase"]) >= Phase.READY:
		_tell_over(hero, _yards[id])
		_tell_peace(hero, _yards[id])
		_tell_raid(hero, _yards[id])
	else:
		_tell_raid(hero, _yards[id])
		_tell_over(hero, _yards[id])
		_tell_peace(hero, _yards[id])
	_tell_rounds(hero, _yards[id])
	_tell_trap(hero, _yards[id])
	_dirty = true
	publish()


## Налёт был, пока хозяина не было (ADR-034, «Двор без хозяина»). Налёт бывает только на того, кого
## нет в сети, и сам хозяин о нём не слышит. Раньше вернувшийся не получал ни строки: о потере и
## начавшейся вражде говорил только журнал хозяйства, если его открыть (зонд ярмарки на выделенном
## сервере, #1516). Теперь — строка в ленте, один раз: отметка raid_news в книге двора, в файле мира.
## Пока двор в паре, соперник — тот, кто унёс: в отсутствие хозяина пару складывает только налёт.
func _tell_raid(hero, y: Dictionary) -> void:
	if not y.get("raid_news", false):
		return
	y.erase("raid_news")
	var args: Array = [String(y.get("raider", "")), int(y.get("taken", 0))]
	if int(y["phase"]) >= Phase.READY:
		hero.tell(Tr.pack("Пока тебя не было — налёт · %s · из копилки унесено %d. Идёт вражда — выбери дело на завтра в журнале хозяйства.",
				args), NOTE_COLOR)
	else:
		hero.tell(Tr.pack("Пока тебя не было — налёт · %s · из копилки унесено %d. Подробности — в журнале хозяйства.", args),
				NOTE_COLOR)


func disconnect_hero(hero) -> void:
	var id: int = _members.get(WormPets.uid_of(hero), 0)
	if id == 0:
		return
	_cancel_raids(id)
	_absent[id] = true
	_yards[id]["gone"] = Game.day_number
	_yards[id]["gone_rounds"] = int(_yards[id]["rounds"]) if int(_yards[id]["phase"]) == Phase.PLAY else 0
	_dirty = true
	publish()


## Убрать двор с ярмарки: счёт сброшен, пара расторгнута. Кнопки выхода у игрока нет (Rule): так
## уходят только сценарии и место давно не заходившего двора (_make_room).
func depart(hero) -> void:
	var uid: int = WormPets.uid_of(hero)
	if not _members.has(uid):
		return
	_drop(uid)
	if Net.is_host() and int(hero.net_role) == 1:
		Net.send(NetCodec.Msg.FAIR, NetCodec.encode_fair({"id": 0}), int(hero.peer_id))
	_dirty = true
	publish()


## Мест на ярмарке MAX_YARDS, а выйти с неё нельзя: полна — место уступает двор, хозяина которого
## нет дольше всех. Двор во вражде и те, кто в игре, остаются. false — места нет.
func _make_room() -> bool:
	if _yards.size() < MAX_YARDS:
		return true
	var oldest: int = 0
	for uid in _members:
		var id: int = _members[uid]
		if _absent.has(id) and _free(_yards[id]) \
				and (oldest == 0 or int(_yards[id].get("gone", 0)) < int(_yards[_members[oldest]].get("gone", 0))):
			oldest = uid
	if oldest == 0:
		return false
	_drop(oldest)
	return true


func _drop(uid: int) -> void:
	var id: int = _members[uid]
	var y: Dictionary = _yards[id]
	if forfeits(y):
		_forfeit(y, true)
	else:
		_tell_parted(y, true)
		# Вражды ещё не было (вызов без ответа) — у второго не остаётся «Мир · победы 0–0».
		_end_pair(y, Result.PEACE if int(y["phase"]) >= Phase.READY else Result.NONE)
	_absent.erase(id)
	_cancel_raids(id)
	_yards.erase(id)
	_members.erase(uid)
	if _members.is_empty():
		_yards.clear()


static func _finish(y: Dictionary, result: int) -> void:
	y["result"] = result
	if result == Result.WON and not y.get("drill", false):   # тренировка флажка не даёт (drill_with)
		y["flags"] = mini(9999, int(y["flags"]) + 1)
	y.erase("drill")
	# Реванш (_bot_calls): помним бота, у которого игрок выиграл последнюю вражду.
	var rival: int = y["target"]
	if rival != 0 and rival <= MERCHANT and result in [Result.WON, Result.LOST, Result.DRAW]:
		y["beat"] = rival if result == Result.WON else 0
	# Сразу после вражды или отказа соседи не зовут: передышка BOT_CALL_EVERY смен.
	y["calm"] = Game.day_number
	y["called"] = false
	y["phase"] = Phase.FREE
	y["target"] = 0
	if y.has("gone_rounds"):   # хозяина нет: раунды следующей вражды он не застал ни одного (_tell_rounds)
		y["gone_rounds"] = 0


func _end_pair(y: Dictionary, result: int) -> void:
	var target: int = y["target"]
	if target > MERCHANT and _yards.has(target):
		var other: Dictionary = _yards[target]
		if int(other["target"]) == int(y["id"]):
			_finish(other, _opposite(result))
	elif target != 0 and result == Result.LOST and _yards.has(target) and not y.get("drill", false):
		# Бот выиграл вражду — флажок ему: он висит на вывеске его двора (FairYards.draw_sign).
		_yards[target]["flags"] = mini(9999, int(_yards[target]["flags"]) + 1)
	elif target != 0 and result == Result.WON and _yards.has(target):
		# Бот проиграл вражду — растёт на этом же рассвете (_grow_rivals), не дожидаясь двух смен позади.
		_yards[target]["beaten"] = true
	if target != 0:
		_finish(y, result)


static func _opposite(result: int) -> int:
	return Result.LOST if result == Result.WON else Result.WON if result == Result.LOST else result


## Пару закрыл другой игрок (ADR-034, «Вражда и мир»): второму — строка в ленте. У остальных
## событий вражды она есть (вызов, «принят», начало, раунд, итог, налёт), а тут не было: после
## «Помириться» или выхода соперника вражда у второго просто пропадала, в журнале оставалось
## «Мир · победы 1–0» без имени; после «Отклонить» и «Отменить» молча исчезало «Ждём ответ до
## рассвета». Вызывать до _end_pair: пара ещё цела. left — соперник вышел из ярмарки. Второго
## нет в сети — о конце вражды он узнает, когда вернётся (_tell_peace); о вызове — не пишем.
func _tell_parted(y: Dictionary, left: bool) -> void:
	var target: int = y["target"]
	if target <= MERCHANT or not _yards.has(target) or int(_yards[target]["target"]) != int(y["id"]):
		return
	var nick: String = String(y["nick"]).left(16)
	if int(y["phase"]) >= Phase.READY:
		if _absent.has(target):
			_yards[target]["peace_news"] = nick
			_yards[target]["peace_left"] = left
		else:
			_notify(target, _parted_line(nick, left))
	elif _absent.has(target):
		return
	elif int(y["phase"]) == Phase.SENT:   # звал сам — значит, отменил
		_notify(target, Tr.pack("Вызов отменён · %s.", [nick]))
	else:
		_notify(target, Tr.pack("Вызов отклонён · %s.", [nick]))


func _parted_line(nick: String, left: bool) -> String:
	if left:
		return Tr.pack("Вражда окончена · %s больше не на ярмарке. Флажок никому.", [nick])
	return Tr.pack("Вражда окончена миром · %s. Флажок никому.", [nick])


## Мир, когда соперник ведёт, — это сдача (ADR-034, «Вражда и мир»). Раньше «Помириться» и «Выйти
## и сбросить» закрывали вражду без флажка при любом счёте: кто проигрывал 0–1, тот выходил, и
## поражения у него не было, а флажка у соперника — тоже. Вражду нельзя было проиграть, если не
## хочешь, и флажок соседа доставался ему, только когда игрок сам досиживал до конца. Теперь
## позади после сыгранного раунда — поражение и флажок сопернику, игроку или соседу. При равном счёте
## после раунда — тоже: при 1–1 видно, что сегодняшняя смена идёт хуже, и «мир» спасал от
## поражения. Без флажка мирятся до первого раунда и тот, кто впереди. Закончить вражду
## по-прежнему можно в любой момент. Правило выключается здесь.
const FORFEIT := true


## Закрыть пару сейчас — значит сдаться: раунд уже сыгран, и двор не впереди. y — книга двора
## или личная таблица (view): журнал по ней называет кнопку «Сдаться».
static func forfeits(y: Dictionary) -> bool:
	# В тренировке (drill_with) флажка нет — сдавать нечего: мир остаётся миром.
	return FORFEIT and int(y.get("phase", Phase.FREE)) == Phase.PLAY and int(y.get("rounds", 0)) > 0 \
			and int(y.get("wins", 0)) <= int(y.get("losses", 0)) and not bool(y.get("drill", false))


## Вражда с соседом, который намного слабее, — тренировка (ADR-034, «Тренировка»). Потолок двора
## на ярмарке — 51 очко за смену, а выросшие Снежок и Ириска дают 22,5 и 17,5: двор, который их
## перерос, выигрывал каждую вражду, и флажок приходил раз в три смены без борьбы (ревизия
## экономики, #1516). Теперь, если двор перерос одно дело (средний счёт больше DRILL_FROM) и даже
## лучшая из трёх последних смен соседа меньше DRILL_NUM / DRILL_DEN этого счёта, вражда с ним
## идёт как обычно — раунды, итог, — но флажка не получает никто. Сравниваем с лучшей сменой, а не
## со средним, и только у выросшего двора: у Ириски смены скачут (0, 9, 18), и по среднему она в
## двух окнах из десяти выходила «намного слабее» новичка с одним рыбаком, хотя берёт у него 42 %
## раундов (замер neighbor_economy, сиды 4242 и 12345). Решается в момент вызова и не меняется до
## конца; журнал говорит об этом до «Вызвать» и «Принять». Нужны полные окна смен у обоих: по
## одной-двум сменам о силе не судим. Сосед зовёт сам (_bot_calls) только ровню — такой вызов под
## правило не попадает; между игроками оно не действует. Выключается здесь.
const DRILL := true
const DRILL_NUM := 3
const DRILL_DEN := 4
## Одно дело на потолке с бонусом и без зарплат: двор со счётом выше — уже не новичок.
const DRILL_FROM := INCOME_CAP * POINTS_PER_FISH + FOCUS_POINTS


## Вражда двора с такими сменами (mine) с соседом была бы тренировкой: у соседа shifts закрытых
## смен, лучшая из них — best очков. Считают хост (при вызове) и журнал (по таблице) — одной функцией.
static func drill_with(mine: Array, shifts: int, best: int) -> bool:
	if not DRILL or mine.size() < WINDOW or shifts < WINDOW:
		return false
	var score: int = rating(mine)
	return score > DRILL_FROM and best * DRILL_DEN < score * DRILL_NUM


## Лучшая смена в окне (0 — смен ещё не было).
static func best_shift(history: Array) -> int:
	var best: int = 0
	for score in history:
		best = maxi(best, int(score))
	return best


## Сдача: поражение тому, кто закрыл пару, победа и флажок сопернику. left — он вышел из ярмарки
## (ему самому строка не нужна). Соперника-игрока нет в сети — узнает, когда вернётся (_tell_peace).
func _forfeit(y: Dictionary, left: bool) -> void:
	var target: int = y["target"]
	if not left:
		_notify(y["id"], Tr.pack("Вражда проиграна: сдача при победах %d–%d. Флажок — сопернику.", [y["wins"], y["losses"]]))
	if target > MERCHANT and _yards.has(target) and int(_yards[target]["target"]) == int(y["id"]):
		var nick: String = String(y["nick"]).left(16)
		if _absent.has(target):
			_yards[target]["peace_news"] = nick
			_yards[target]["peace_left"] = left
			_yards[target]["peace_won"] = true
		else:
			_notify(target, _forfeit_line(nick, left))
	_end_pair(y, Result.LOST)


func _forfeit_line(nick: String, left: bool) -> String:
	if left:
		return Tr.pack("Вражда выиграна · %s больше не на ярмарке. Флажок — тебе.", [nick])
	return Tr.pack("Вражда выиграна · %s сдаётся. Флажок — тебе.", [nick])


## Вражду закончил соперник, пока хозяина не было: вернулся — строка в ленте, один раз (как
## _tell_raid). Отметка peace_news (ник соперника), peace_left (вышел из ярмарки) и peace_won
## (сдался: флажок уже у хозяина) — в книге двора, в файле мира.
func _tell_peace(hero, y: Dictionary) -> void:
	var nick: String = String(y.get("peace_news", ""))
	if nick == "":
		return
	var left: bool = bool(y.get("peace_left", false))
	var line: String = _forfeit_line(nick, left) if bool(y.get("peace_won", false)) else _parted_line(nick, left)
	hero.tell(line, NOTE_COLOR)
	y.erase("peace_news")
	y.erase("peace_left")
	y.erase("peace_won")


## Вражду доиграли на рассветах, пока хозяина не было: на сервере смены идут и без него (ADR-034, «Двор без
## хозяина»). Раньше она для него просто пропадала — о мире, сдаче и налёте вернувшийся узнавал, а о победе и
## поражении нет. Вернулся — строка один раз. Отметки over (итог, победы, поражения, сумма очков, сосед) и over_by
## (ник соперника-игрока) — в книге двора, в файле мира.
func _tell_over(hero, y: Dictionary) -> void:
	var over: Array = y.get("over", [])
	var who: String = String(y.get("over_by", ""))
	y.erase("over")
	y.erase("over_by")
	if over.is_empty():
		return
	if int(over[5]) != 0:
		who = _rival_name(int(over[5]))
	var score: String = Tr.pack("победы %d–%d", over.slice(1, 3))
	if int(over[3]) + int(over[4]) > 0:
		# TRANSLATORS: побед поровну, и вражду решила сумма очков: «победы 1–1, по сумме очков 63–54»
		score = Tr.pack("победы %d–%d, по сумме очков %d–%d", over.slice(1, 5))
	# TRANSLATORS: вражда кончилась, пока игрока не было в сети; {who} — соперник, {score} — «победы 0–2»
	var line: String = "Пока тебя не было — вражда вничью · {who} · {score}. Флажок никому."   # i18n: таблица
	if int(over[0]) == Result.WON:
		line = "Пока тебя не было — вражда выиграна · {who} · {score}. Флажок — тебе!"   # i18n: таблица
	elif int(over[0]) == Result.LOST:
		line = "Пока тебя не было — вражда проиграна · {who} · {score}. Флажок — сопернику."   # i18n: таблица
	hero.tell(Tr.pack(line, {"who": who, "score": score}), NOTE_COLOR)


## Вражда ещё идёт, а раунды без хозяина сыграны — та же строка, что после другого края (catch_up). gone_rounds —
## сколько раундов он застал сам; отметки нет — он и не уходил.
func _tell_rounds(hero, y: Dictionary) -> void:
	if int(y["phase"]) == Phase.PLAY and int(y["rounds"]) > int(y.get("gone_rounds", y["rounds"])):
		hero.tell(Tr.pack("Вражда · пока тебя не было: победы %d–%d. Выбери дело на завтра в журнале.", [y["wins"], y["losses"]]),
				NOTE_COLOR)
	y.erase("gone_rounds")


## Вызов игроку остался без ответа до рассвета: тому, кто звал, — строка.
func _tell_unanswered(y: Dictionary) -> void:
	var target: int = y["target"]
	if target <= MERCHANT or not _yards.has(target):
		return
	var other: Dictionary = _yards[target]
	var caller: Dictionary = y if int(y["phase"]) == Phase.SENT else other
	var asked: Dictionary = other if int(y["phase"]) == Phase.SENT else y
	if int(caller["phase"]) != Phase.SENT or int(caller["target"]) != int(asked["id"]):
		return
	_notify(caller["id"], Tr.pack("Вызов остался без ответа · %s.", [String(asked["nick"]).left(16)]))


static func _offer(y: Dictionary, target: int, phase: int) -> void:
	y["phase"] = phase
	y["target"] = target
	y["rounds"] = 0
	y["wins"] = 0
	y["losses"] = 0
	y["result"] = Result.NONE
	y["called"] = false
	y.erase("drill")
	y.erase("sum")
	y.erase("spies")
	y.erase("heists")
	y.erase("heist_told")


func command(hero, act: int, target: int = 0) -> Dictionary:
	var denied := {"ok": false, "text": Tr.word("Ярмарка изменилась. Загляни в журнал."), "chest": null}
	if not Net.is_authority() or not available() or not is_instance_valid(hero) or hero.dead or hero.server_ghost:
		return denied
	var uid: int = WormPets.uid_of(hero)
	var id: int = _members.get(uid, 0)
	if Sites.bot_id(uid) != 0 or _absent.has(id):
		return denied
	if act == Act.JOIN:
		if id != 0 or not _make_room():
			return denied
		if not sites.establish():
			return {"ok": false, "text": Tr.word("Для двух дворов нет свободного места над землёй."), "chest": null}
		_join(hero, uid)
	elif id == 0:
		return denied
	else:
		var y: Dictionary = _yards[id]
		var phase: int = y["phase"]
		match act:
			Act.LEAVE:   # кнопки нет; команду ещё шлёт старый клиент
				return {"ok": false, "text": Tr.word("Ярмарка — насовсем: выйти и начать счёт заново нельзя."), "chest": null}
			Act.FOCUS:
				if target < 0 or target >= 3 or target == int(y["next"]):
					return denied
				y["next"] = target
			Act.RAID_MODE:
				if not Net.is_host() or target < 0 or target > 1:
					return denied
				var mode: int = y["raid_mode"]
				if target == 1 and mode == RaidMode.SAFE:
					y["raid_mode"] = RaidMode.QUEUED
				elif target == 0 and mode != RaidMode.SAFE:
					if raid_bound(y):
						return {"ok": false, "text": Tr.word("Был налёт — теперь очередь соседа. Запретить налёты можно через рассвет."), "chest": null}
					y["raid_mode"] = RaidMode.SAFE
					_cancel_raids(id)
				else:
					return denied
			Act.TRADE:
				if phase >= Phase.READY or _traded.has(uid):
					return denied
				var booth := Barter.new()
				booth.enrolled = true
				if not booth.trade(hero.inv):
					return {"ok": false, "text": Tr.word("Нужны две пшеницы и место для яблока."), "chest": null}
				_traded[uid] = true
			Act.INVITE:
				if not _free(y) or target == id or not _yards.has(target) or _invited.has(uid) or _absent.has(target):
					return denied
				var other: Dictionary = _yards[target]
				if not _free(other):
					return denied
				_invited[uid] = true
				# Бот согласен сразу. Игрок ещё раз подтверждает начало вражды.
				if target <= MERCHANT:
					_offer(y, target, Phase.OFFER)
					# Сосед намного слабее — тренировка без флажка: решаем сейчас, журнал скажет до «Принять».
					if drill_with(y["history"], other["history"].size(), best_shift(other["history"])):
						y["drill"] = true
				else:
					_offer(y, target, Phase.SENT)
					_offer(other, id, Phase.OFFER)
					_notify(target, Tr.pack("%s вызывает тебя на вражду! Ответь в журнале хозяйства до рассвета.", [_rival_name(id)]))
			Act.ACCEPT:
				if phase != Phase.OFFER or int(y["target"]) != target or not _yards.has(target):
					return denied
				if target > MERCHANT:
					var other: Dictionary = _yards[target]
					if int(other["phase"]) != Phase.SENT or int(other["target"]) != id:
						return denied
					other["phase"] = Phase.READY
					_notify(target, Tr.word("Вызов принят! Первая смена вражды начнётся на рассвете."))
				y["phase"] = Phase.READY
				y["called"] = false
			Act.RAID:
				if _trap_hit(uid, target):
					return {"ok": false, "text": Tr.word("Ловушка тебя спугнула: к этому двору до рассвета не подойти."), "chest": null}
				if _raiding.has(uid) or not _can_raid(uid, y, target):
					return denied
				if not Game.is_night():
					return {"ok": false, "text": Tr.word("Для налёта дождись ночи."), "chest": null}
				var owner: int = _members.find_key(target)
				var bank: FishPail = _nearest_raid_bank(owner, hero)
				if bank == null:
					var closest: FishPail = _nearest(owner, hero)
					if closest != null and _in_range(hero, closest):
						if _guarded(closest):
							return {"ok": false, "text": Tr.word("Копилку охраняет сторож."), "chest": null}
						return {"ok": false, "text": Tr.word("Свободных рыбок нет. Запас на зарплаты защищён."), "chest": null}
				if bank == null or not _in_range(hero, bank):
					return {"ok": false, "text": Tr.word("Подойди к чужой копилке на три клетки."), "chest": null}
				if _nearest(uid, hero, true) == null:
					return {"ok": false, "text": Tr.word("Нужна своя копилка со свободным местом."), "chest": null}
				# Свои постройки у чужой копилки глушили бы заряд хозяина (_camped): ждать сверки не будем.
				if _camped(uid, bank):
					_spring(uid, y, target, Trap.CAMP)
					return {"ok": false, "text": "", "chest": null}
				_raiding[uid] = {"hero": hero, "bank": bank, "target": target, "left": RAID_SECONDS}
				if bank.locked:
					return {"ok": true, "text": Tr.word("Копилка под замком: унесёшь не больше одной рыбки. Оставайся рядом 7 секунд."), "chest": null}
				return {"ok": true, "text": Tr.word("Налёт! Оставайся у копилки 7 секунд."), "chest": null}
			Act.PEACE:
				if phase == Phase.FREE or int(y["target"]) != target:
					return denied
				_cancel_raids(id)
				if forfeits(y):
					_forfeit(y, false)
				else:
					_tell_parted(y, false)
					_end_pair(y, Result.PEACE if phase >= Phase.READY else Result.NONE)
			_:
				return denied
	_dirty = true
	publish()
	return {"ok": true, "text": "", "chest": null}


func has_members() -> bool:
	return not _members.is_empty()


## Сходил в налёт — ответь за него: запретить налёты можно только через рассвет, чтобы у ограбленного
## была ночь на ответ. Раньше запрет действовал сразу: унёс рыбок, выключил — и двор недосягаем.
static func raid_bound(y: Dictionary) -> bool:
	var own: int = int(y.get("raid_own", 0))
	return own > 0 and Game.day_number <= own + 1


## Ярмарку видно новичку (ADR-034, «Если хочется просто строить»). Раньше о ярмарке говорила только
## кнопка «Включить ярмарку» в журнале, без слова, что это, — и на наших серверах её не нашёл никто
## (обзор соперничества, #1516). Теперь один раз в мире, на рассвете после первой смены, когда двор
## сам принёс три рыбки (рыбак, прилавок или почта — Farm.close_day), хозяину — строка о ярмарке.
## Отметка — в состоянии его хозяйства (Farm, «fair_told»), в файле мира. Участнику ярмарки, в
## мастерской, в главах и в отдельной пробе строки нет. "" — сказать нечего.
## В мире с ярмаркой (Rule.FAIR) двор на этом же рассвете входит в неё сам, и начавшаяся смена уже
## идёт в счёт: готовиться без счёта не выйдет, а кто просто строит, тот до трёх рыбок в таблицу
## не попадает. Для двух соседних дворов нет места над землёй — попробуем на следующем рассвете.
func invite_line(hero, shift: Dictionary) -> String:
	if not Net.is_authority() or not available() or not is_instance_valid(hero) or hero.server_ghost:
		return ""
	var uid: int = WormPets.uid_of(hero)
	if uid < 0 or _members.has(uid) or Sites.bot_id(uid) != 0 or not Game.farm.has(uid):
		return ""
	var st: Dictionary = Farm.state(uid)
	var was: Array = shift.get("was", [])
	if st.get("fair_told", false) or was.size() < Farm.LED_KEYS.size():
		return ""
	if int(was[Farm.LED_STALL]) + int(was[Farm.LED_MAIL]) + int(was[Farm.LED_FISH]) < FOCUS_MIN:
		return ""
	if Game.fair_rule == Rule.FAIR:
		if not _make_room() or not sites.establish():
			return ""
		_join(hero, uid)
		for y in _yards.values():   # рассвет: смена полная и у новичка, и у соседей, если он первый
			y["ready"] = true
		st["fair_told"] = true
		_dirty = true
		publish()
		return Tr.word("Твой двор зарабатывает сам и вошёл в ярмарку! Соседи и очки — в журнале (J → «Хозяйство»).")
	st["fair_told"] = true
	return Tr.word("Твой двор зарабатывает сам! Посоревнуйся с соседями (J → «Хозяйство» → «Включить ярмарку»).")


func _cancel_raids(id: int) -> void:
	for uid in _raiding.keys():
		if _members.get(uid) == id or _raiding[uid]["target"] == id:
			_raiding.erase(uid)


func _can_raid(uid: int, y: Dictionary, target: int) -> bool:
	if not Net.is_host() or not _absent.has(target) or _raided.has(uid) or _absent.has(y["id"]) \
			or y["raid_mode"] != RaidMode.ON:
		return false
	var other: Dictionary = _yards[target]
	var owner: int = _members.find_key(target)
	if other["raid_mode"] != RaidMode.ON or other.get("raid_rest", false) \
			or _raided.has(owner) or NetLapse.may_take(owner, uid) or _trap_hit(uid, target):
		return false
	if _free(y):
		return _free(other) and not _invited.has(uid)
	return y["target"] == target


## Сколько секунд назад героя накрыла взрывная волна — остаток мягкой посадки (Player.blast_soft:
## её заводит хост каждому, кто в зоне волны, на BLAST_SOFT_TIME секунд). 0 — волны не было.
static func _blast_left(hero) -> float:
	var left: Variant = hero.get("blast_soft")
	return float(left) if left is float else 0.0


## Ловушка уже спугнула этого налётчика у этого двора: до рассвета налёт на него закрыт.
func _trap_hit(uid: int, target: int) -> bool:
	return (_trapped.get(uid, []) as Array).has(target)


## Ловушка срывает налёт до рассвета (ADR-034, «Ловушка»; разбор зарядов, #1516). Хозяин ставит у
## копилки заряд и датчик «ЧУЖОЙ» (logic.md): луч поджигает фитиль, волна отбрасывает налётчика.
## Раньше это ничего не давало: отброшенный возвращался и уносил рыбки, а заряд — 2,5 минуты
## работы — был потрачен зря. Теперь тот, кого волна накрыла у копилки отсутствующего хозяина,
## до рассвета этот двор не тронет (why — RAID: шёл налёт, WAVE: налёт ещё не начат). Вражда от
## этого не начинается. Хозяину — запись в книге двора: кого спугнула ловушка, и строка при
## возвращении. CAMP — свои постройки у чужой копилки (_camped): двор закрыт так же, хозяину
## записи нет — ловушка не срабатывала.
func _spring(uid: int, y: Dictionary, target: int, why: int = Trap.RAID) -> void:
	_raiding.erase(uid)
	var yards: Array = _trapped.get(uid, [])
	if not yards.has(target):
		yards.append(target)
	_trapped[uid] = yards
	if why == Trap.CAMP:
		_notify(y["id"], Tr.word("Свои постройки у чужой копилки мешают её защите. До рассвета этот двор для тебя закрыт."))
	else:
		var victim: Dictionary = _yards[target]
		victim["trapped"] = String(y["nick"]).left(16)
		victim["trap_day"] = Game.day_number
		victim["trap_news"] = true
		var line: String = Tr.word("Ловушка! Тебя накрыла взрывная волна у чужой копилки. До рассвета этот двор для тебя закрыт.")
		if why == Trap.RAID:
			line = Tr.word("Ловушка! Взрывная волна сорвала налёт. До рассвета этот двор для тебя закрыт.")
		elif why == Trap.SEEN:
			line = Tr.word("Ловушка! Тебя заметил датчик у чужой копилки, и заряд сработал. До рассвета этот двор для тебя закрыт.")
		_notify(y["id"], line)
	_dirty = true
	publish()


## Ловушку не спугнуть (вторая поправка к ловушке, #1516). Самый простой обход оставался: услышать
## шипение и отбежать. Датчик «ЧУЖОЙ» видит на 8 клеток, фитиль горит 3 с, а волна динамита
## достаёт на 5,6 клетки от заряда — заряд взрывался впустую, и двор до утра был открыт. Теперь
## заряд, зажжённый лучом (Dynamite.by_beam), при взрыве называет тех, кого датчики «ЧУЖОЙ» его
## хозяина видели, пока горел фитиль (BeamSensor.seen_since): owner — хозяин заряда, cell — где он
## стоял, seen — их uid. Заряд у копилки отсутствующего хозяина (не дальше TRAP_REACH) закрывает
## двор до рассвета каждому из них с включёнными налётами. Строка другая (SEEN): волна его не
## накрывала. Правило волны (_watch) остаётся — для зарядов, зажжённых иначе.
func trap_fired(owner: int, cell: Vector2i, seen: Array) -> void:
	if not Net.is_host() or seen.is_empty() or not available():
		return
	var target: int = _members.get(owner, 0)
	if target == 0 or not _absent.has(target) or _yards[target]["raid_mode"] != RaidMode.ON:
		return
	var near: bool = false
	for bank in _raid_pails(owner):
		if absi(bank.cell.x - cell.x) <= TRAP_REACH and absi(bank.cell.y - cell.y) <= TRAP_REACH:
			near = true
			break
	if not near:
		return
	for uid in seen:
		var id: int = _members.get(uid, 0)
		if id == 0 or id == target or _trap_hit(uid, target) or NetLapse.may_take(owner, uid):
			continue
		var y: Dictionary = _yards[id]
		if y["raid_mode"] == RaidMode.ON:
			_spring(uid, y, target, Trap.RAID if _raiding.has(uid) else Trap.SEEN)


## Ловушку не обойти (поправка к ловушке, #1516). Три простых обхода оставляли хозяина без рыбок с
## потраченным зарядом: переждать — дать волне себя отбросить, выждать и начать налёт; потушить
## фитиль хозяина лапой (это закрывает Dynamite.interact); на выделенном сервере — поставить рядом
## свою постройку: у чужих построек взрыв запрещён (Blast.refusal_pack), и заряд не загорался.
## Поэтому хост следит за каждым участником с включёнными налётами, пока он в мире:
##  * волна накрыла его (остаток мягкой посадки вырос) ближе TRAP_REACH клеток к копилке
##    отсутствующего хозяина — до рассвета двор закрыт, шёл налёт или нет;
##  * на выделенном сервере у той же копилки стоят его постройки (_camped) — двор закрыт так же.
## Друзей хозяйства (NetLapse.may_take) ловушка не касается: они у копилки свои.
func _watch(delta: float) -> void:
	if not Net.is_host() or _absent.is_empty() or _members.size() < 2 or not available():
		_soft_seen.clear()   # следить не за кем: первая сверка после перерыва волной не считается
		return
	var camp: bool = false
	if NetLapse.active():
		_camp_t -= delta
		if _camp_t <= 0.0:
			_camp_t = CAMP_EVERY
			camp = true
	for hero in Game.players:
		if not is_instance_valid(hero) or hero.dead or hero.server_ghost:
			continue
		var uid: int = WormPets.uid_of(hero)
		var id: int = _members.get(uid, 0)
		if id == 0 or _absent.has(id):
			continue
		var soft: float = _blast_left(hero)
		var hit: bool = _soft_seen.has(uid) and soft > float(_soft_seen[uid]) + 0.01
		_soft_seen[uid] = soft
		var y: Dictionary = _yards[id]
		if y["raid_mode"] != RaidMode.ON or (not hit and not camp):
			continue
		for target in _absent:
			var owner: int = _members.find_key(target)
			if _yards[target]["raid_mode"] != RaidMode.ON or _trap_hit(uid, target) or NetLapse.may_take(owner, uid):
				continue
			for bank in _raid_pails(owner):
				if hero.global_position.distance_to(bank.global_position) > TRAP_REACH * World.TILE:
					continue
				if hit:
					_spring(uid, y, target, Trap.RAID if _raiding.has(uid) else Trap.WAVE)
					break
				if _camped(uid, bank):
					_spring(uid, y, target, Trap.CAMP)
					break


## Свои постройки у чужой копилки (выделенный сервер). Там взрыв не трогает клетки у чужих построек,
## и сундук налётчика в запасе взрыва от заряда хозяина не давал фитилю загореться. Запас берём
## по бомбе — как она взрывается здесь, Blast.bomb_radius(): на сервере BOMB_NET_RADIUS, 18 клеток
## запаса (#1718; по старой мерке BOMB_RADIUS было 14, и сундук в 18–21 клетке глушил бомбу ловушки,
## не закрывая двора), — и добавляем радиус налёта: заряд стоит не дальше него от копилки. CAMP_REACH.
static func _camped(uid: int, bank: FishPail) -> bool:
	if not NetLapse.active():
		return false
	var reach: int = camp_reach()
	for c in World.machines:
		if absi(c.x - bank.cell.x) <= reach and absi(c.y - bank.cell.y) <= reach \
				and NetLapse.builder_of(World.machines[c]) == uid:
			return true
	return false


## Ближе стольких клеток к чужой копилке свои постройки закрывают её двор (_camped): запас взрыва
## бомбы, как она взрывается здесь, плюс радиус налёта. На выделенном сервере — 21.
static func camp_reach() -> int:
	return Blast.keep_out(maxi(Balance.BOMB_RADIUS, Blast.bomb_radius())) + RAID_RANGE


## Ловушка сработала, пока хозяина не было: вернулся — строка в ленте, один раз (как _tell_raid).
func _tell_trap(hero, y: Dictionary) -> void:
	if not y.get("trap_news", false):
		return
	y.erase("trap_news")
	hero.tell(Tr.pack("Пока тебя не было — ловушка сработала · %s · налёт сорван.", [String(y.get("trapped", ""))]), NOTE_COLOR)


## Свободен для вызова и налёта. Вызов соседа (_bot_calls) — только предложение и ничего не
## запирает: вызов игрока, налёт или свой вызов заменяют его.
static func _free(y: Dictionary) -> bool:
	return int(y["phase"]) == Phase.FREE or (int(y["phase"]) == Phase.OFFER and y.get("called", false))


## Общие копилки не считаем ни добычей, ни гарантией зарплаты чужого двора.
static func _raid_pails(uid: int) -> Array:
	return FishPail.of_owner(uid).filter(func(p: FishPail) -> bool: return p.owner_uid == uid)


static func _nearest(uid: int, hero, need_room: bool = false) -> FishPail:
	var nearest: FishPail
	var best: float = INF
	for p in _raid_pails(uid):
		if need_room and p.room() <= 0:
			continue
		var dist: float = hero.global_position.distance_squared_to(p.global_position)
		if dist < best:
			best = dist
			nearest = p
	return nearest


## Зарплаты платятся из общей казны двора, а не из каждой отдельной копилки.
## Число работников у каждой копилки хозяина уже учитывает все его зоны.
static func _raid_surplus(banks: Array) -> int:
	var total: int = 0
	for p in banks:
		total += p.fish
	if total <= RAID_RESERVE:
		return 0
	var reserve: int = maxi(RAID_RESERVE, banks[0].workers_near() * Balance.WORKER_PAY)
	return maxi(0, total - reserve)


static func _nearest_raid_bank(owner: int, hero) -> FishPail:
	var banks: Array = _raid_pails(owner)
	if _raid_surplus(banks) <= 0:
		return null
	var nearest: FishPail
	var best: float = INF
	for bank in banks:
		if bank.fish <= 0:
			continue
		var dist: float = hero.global_position.distance_squared_to(bank.global_position)
		if dist < best and not _guarded(bank):
			best = dist
			nearest = bank
	return nearest


static func _guarded(bank: FishPail) -> bool:
	for g in Workers.places():
		if g is WorkGuard and g.owner_uid == bank.owner_uid and g.paid_day == Game.day_number and g.on_duty() \
				and g.global_position.distance_to(bank.global_position) <= Balance.GUARD_RADIUS * World.TILE:
			return true
	return false


static func _in_range(hero, bank: FishPail) -> bool:
	return hero.global_position.distance_to(bank.global_position) <= RAID_RANGE * World.TILE


## Схема у копилки действует как в остальном мире. Уход из радиуса
## (в том числе после толчка волной) прерывает попытку до перевода денег.
func tick(delta: float) -> void:
	_watch(delta)
	spy.tick(delta)
	heist.tick(delta)
	if _raiding.is_empty():
		return
	for uid in _raiding.keys():
		var job: Dictionary = _raiding[uid]
		var target: int = job["target"]
		var h = job["hero"]
		var bank = job["bank"]
		var y: Dictionary = _yards[_members[uid]]
		if not is_instance_valid(h) or h.dead or h.server_ghost or not available() or not Game.is_night() \
				or not is_instance_valid(bank) or bank.is_queued_for_deletion() or not _in_range(h, bank) \
				or _members.get(bank.owner_uid) != target or not _can_raid(uid, y, target):
			_raiding.erase(uid)
			_notify(y["id"], Tr.word("Налёт сорвался."))
			continue
		job["left"] -= delta
		if job["left"] > 0.0:
			continue
		_raiding.erase(uid)
		var dest: FishPail = _nearest(uid, h, true)
		var amount: int = mini(RAID_LOCK_MAX if bank.locked else RAID_MAX, mini(bank.fish, _raid_surplus(_raid_pails(bank.owner_uid))))
		if dest != null:
			amount = mini(amount, dest.room())
		if dest == null or _guarded(bank) or not bank.take(amount):
			_notify(y["id"], Tr.word("Налёт сорвался."))
			continue
		dest.put(amount)
		Farm.note_raid(bank.owner_uid, amount)
		_raided[uid] = true
		_raided[bank.owner_uid] = true
		var victim: Dictionary = _yards[target]
		victim["taken"] = amount
		victim["raider"] = y["nick"]
		victim["raid_day"] = Game.day_number
		y["raid_own"] = Game.day_number
		victim["raid_rest"] = true
		victim["raid_news"] = true
		if y["phase"] < Phase.READY:
			_invited[uid] = true
			_offer(y, target, Phase.READY)
			_offer(victim, y["id"], Phase.READY)
		_notify(y["id"], Tr.pack("Налёт удался! В твоей копилке +%d.", [amount]))
		_dirty = true
		publish()


func _notify(id: int, message: String) -> void:
	for hero in Game.players:
		if is_instance_valid(hero) and int(_members.get(WormPets.uid_of(hero), 0)) == id:
			hero.tell(message, NOTE_COLOR)


## Только в личном споре при равных очках работают встречные ставки.
## Значение 3 — ставка не выполнена, в том числе при нулевой прибыли.
static func compare(ours: int, theirs: int, focus: int, rival: int) -> int:
	if ours != theirs:
		return signi(ours - theirs)
	if ours == 0 or focus == rival or focus == 3 or rival == 3:
		return 0
	return 1 if (focus + 1) % 3 == rival else -1


## Чем решён спор при равных очках (compare) — по делу победителя: пруд, прилавок, почта.
# i18n: таблица
const BEATS: Array[String] = ["пруд побеждает прилавок", "прилавок побеждает почту", "почта побеждает пруд"]


func _round(y: Dictionary) -> void:
	var other: Dictionary = _yards[y["target"]]
	var ours: int = y["history"].back()
	var theirs: int = other["history"].back()
	var human: bool = int(other["id"]) > MERCHANT
	# Сумма очков за вражду (by_sum): копится с первого раунда. Вражда из старого файла, начатая без
	# неё, суммы не заводит и при равных победах кончается ничьей, как раньше.
	if int(y["rounds"]) == 0:
		y["sum"] = [0, 0]
	if y.get("sum") is Array:
		y["sum"] = [mini(int(y["sum"][0]) + ours, WINDOW * MAX_POINTS), mini(int(y["sum"][1]) + theirs, WINDOW * MAX_POINTS)]
	y["rounds"] += 1
	var result: int = compare(ours, theirs, y["last_focus"], other["last_focus"])
	if result > 0:
		y["wins"] += 1
	elif result < 0:
		y["losses"] += 1
	if human:
		other["rounds"] = y["rounds"]
		other["wins"] = y["losses"]
		other["losses"] = y["wins"]
		if y.get("sum") is Array:
			other["sum"] = [y["sum"][1], y["sum"][0]]
		else:
			other.erase("sum")
	if int(y["rounds"]) < WINDOW and maxi(y["wins"], y["losses"]) < 2:
		if _catching:   # одна строка за все пропущенные смены (catch_up)
			return
		var lane: int = 3 if ours != theirs or result == 0 else int((y if result > 0 else other)["last_focus"])
		_round_note(y, ours, theirs, lane)
		if human:
			_round_note(other, theirs, ours, lane)
		return
	var diff: int = int(y["wins"]) - int(y["losses"])
	var by_sum: bool = diff == 0 and by_sum_wins(y) != 0
	if by_sum:
		diff = by_sum_wins(y)
	var outcome: int = Result.WON if diff > 0 else Result.LOST if diff < 0 else Result.DRAW
	_end_note(y, outcome, ours, theirs, by_sum)
	if human:
		_end_note(other, _opposite(outcome), theirs, ours, by_sum)
	_end_pair(y, outcome)


## Ничья по победам решается суммой очков за вражду (ADR-034, «Вражда и мир»). Замер
## fair_yard_balance (#1516): между равными дворами вражда чаще кончалась ничьей — у пруда с прилавком
## три из четырёх, у трёх дел три-четыре из четырёх: раунд с равными очками решает бонус дела, а у
## похожих дворов он одинаковый. Теперь при равенстве побед после последнего раунда флажок у того,
## кто набрал больше очков за все раунды; равна и сумма — ничья. 1 — y впереди по сумме, −1 — позади,
## 0 — суммы нет (вражда из старого файла) или она равна. Выключается здесь.
const BY_SUM := true


static func by_sum_wins(y: Dictionary) -> int:
	var total: Variant = y.get("sum")
	if not BY_SUM or not total is Array or total.size() != 2:
		return 0
	return signi(int(total[0]) - int(total[1]))


## lane — дело, которое взяло раунд при равных очках (BEATS); 3 — решили очки или ничья.
func _round_note(y: Dictionary, ours: int, theirs: int, lane: int) -> void:
	if lane < 3:
		# TRANSLATORS: раунд вражды: очки поровну, и решило дело; {why} — «пруд побеждает прилавок»
		_notify(y["id"], Tr.pack("Вражда · очки {ours}–{theirs}, но {why} · победы {wins}–{losses}. Выбери дело на завтра в журнале.",
				{"ours": ours, "theirs": theirs, "why": Tr.word(BEATS[lane]), "wins": y["wins"], "losses": y["losses"]}))
		return
	_notify(y["id"], Tr.pack("Вражда · очки %d–%d · победы %d–%d. Выбери дело на завтра в журнале.",
			[ours, theirs, y["wins"], y["losses"]]))


## Последний раунд: вместо «выбери дело на завтра» — чем кончилась вражда и у кого флажок.
func _end_note(y: Dictionary, outcome: int, ours: int, theirs: int, by_sum: bool = false) -> void:
	if _absent.has(int(y["id"])):   # хозяина нет: узнает, когда вернётся (_tell_over); тренировка флажка не даёт
		if not y.get("drill", false):
			var target: int = y["target"]
			var sums: Array = y["sum"] if by_sum else [0, 0]
			y["over"] = [outcome, int(y["wins"]), int(y["losses"]), int(sums[0]), int(sums[1]), target if target <= MERCHANT else 0]
			y["over_by"] = String(_yards[target]["nick"]).left(16)
		return
	var score: Array = [ours, theirs, y["wins"], y["losses"]]
	if by_sum and not y.get("drill", false):
		var totals: Array = [int(y["sum"][0]), int(y["sum"][1]), y["wins"], y["losses"]]
		if outcome == Result.WON:
			_notify(y["id"], Tr.pack("Вражда выиграна по сумме очков: %d–%d при победах %d–%d. Флажок — тебе.", totals))
		else:
			_notify(y["id"], Tr.pack("Вражда проиграна по сумме очков: %d–%d при победах %d–%d. Флажок — сопернику.", totals))
		return
	if y.get("drill", false) and outcome != Result.DRAW:
		if outcome == Result.WON:
			_notify(y["id"], Tr.pack("Тренировка выиграна: очки %d–%d, победы %d–%d. Флажка нет: соперник намного слабее.", score))
		else:
			_notify(y["id"], Tr.pack("Тренировка проиграна: очки %d–%d, победы %d–%d. Флажок никому.", score))
		return
	match outcome:
		Result.WON:
			_notify(y["id"], Tr.pack("Вражда выиграна! Очки %d–%d, победы %d–%d. Флажок — тебе.", score))
		Result.LOST:
			_notify(y["id"], Tr.pack("Вражда проиграна: очки %d–%d, победы %d–%d. Флажок — сопернику.", score))
		_:
			_notify(y["id"], Tr.pack("Вражда вничью: очки %d–%d, победы %d–%d. Флажок никому.", score))


## Рассвет: закрыть смену. skipped — ночь промотали (все погибли) или игроков нет. played_on —
## игроки были: смена засчитана и тогда. Раньше гибель ночью отменяла смену ярмарки, и проигранный раунд
## можно было «переиграть», прыгнув к теням (ADR-034, «Ярмарка — правило мира»). Защита после
## налёта и включение налётов по-прежнему ждут ночи, прожитой целиком. gone — только для смен,
## пропущенных в другом краю (catch_up): номер двора → очки вместо книги или PAUSED.
func dawn(day: int, skipped: bool = false, played_on: bool = false, gone: Dictionary = {}) -> void:
	if not Net.is_authority() or Game.on_paper or day <= _day:
		return
	_traded.clear()
	_kitted.clear()
	_invited.clear()
	_raided.clear()
	_raiding.clear()
	_trapped.clear()
	_led.clear()
	_soft_seen.clear()
	var next_day: bool = day == _day + 1 and available()
	var complete: bool = next_day and (not skipped or played_on)
	var first: Array = First.recall(day) if complete and not _members.is_empty() else []
	_day = day
	# Обслуживание реальных построек идёт и между турнирами.
	sites.upkeep()
	if _members.is_empty():
		return
	# Решение на новую смену принимаем до возврата ракеты и первых продаж.
	# Закрываемую смену всё равно считаем по вчерашней ставке.
	_yards[MERCHANT]["next"] = 2 if sites.expects_mail(FOCUS_MIN) else 1
	var finished := {}
	var records := {}  # номер двора → прежний рекорд, если эта смена его побила
	var empty := {}  # номер двора игрока → книга смены, за которую вышло ноль очков
	for y in _yards.values():
		var present: bool = available()
		var at: int = _first_at(y["id"])
		var again: bool = at < first.size() and int(first[at]) != First.NONE
		if complete and present and y["ready"] and (again or int(gone.get(y["id"], 0)) != PAUSED):
			finished[y["id"]] = true
			var scored: Dictionary = tally(y["cash"], y["focus"])
			if again:
				scored["score"] = first[at]
				y["last_focus"] = first[at + 1]
			elif gone.has(y["id"]):
				scored["score"] = gone[y["id"]]
			else:
				y["last_focus"] = y["focus"] if int(scored["bonus"]) > 0 else 3
			y["history"] = with_shift(y["history"], scored["score"])
			if _catching:
				_missed.get_or_add(y["id"], []).append(scored["score"])
			if int(scored["score"]) == 0 and int(y["id"]) > MERCHANT:
				empty[y["id"]] = y["cash"]
			var was: int = _new_record(y)
			if was > 0:
				records[y["id"]] = was
			# Смена налёта уже шла. Защищаем следующую полную; промотка её не закрывает.
			if not skipped and y.get("raid_rest", false) and day > int(y["raid_day"]) + 1:
				y["raid_rest"] = false
		if complete and not skipped and y["raid_mode"] == RaidMode.QUEUED:
			y["raid_mode"] = RaidMode.ON
		y["ready"] = present
		y["cash"] = [0, 0, 0, 0]
		y["focus"] = y["next"]
	if first.is_empty():
		_keep_first(day, finished)
	# Результат сравнивается только после закрытия обеих книг.
	var played := {}
	var started := {}  # номер двора → соперник: вражда началась на этом рассвете
	for id in _members.values():
		var y: Dictionary = _yards[id]
		var target: int = y["target"]
		if target == 0 or (target > MERCHANT and id > target):
			continue
		match int(y["phase"]):
			Phase.SENT, Phase.OFFER:
				_tell_unanswered(y)
				_end_pair(y, Result.NONE)
			Phase.READY:
				y["phase"] = Phase.PLAY
				started[id] = target
				if target > MERCHANT:
					_yards[target]["phase"] = Phase.PLAY
					started[target] = id
			Phase.PLAY:
				if finished.has(id) and finished.has(target):
					played[id] = true
					played[target] = true
					_round(y)
	for id in _members.values():
		var y: Dictionary = _yards[id]
		# Побит рекорд — строка о нём вместо обычной строки о смене: на рассвете и так много строк.
		if not first.is_empty() and finished.has(id) and not _catching:
			_notify(id, Tr.pack("Ярмарка · эта смена уже была сыграна. В счёт — первый итог: %d очк.", [y["history"].back()]))
		elif records.has(id):
			_notify(id, Tr.pack("Ярмарка · новый рекорд двора: %d очк. в среднем за три смены. Было %d.", [y["best"], records[id]]))
		elif _catching:
			pass
		elif empty.has(id) and not played.has(id):
			_notify(id, zero_line(_members.find_key(id), empty[id]))
		elif finished.has(id) and not played.has(id):
			_notify(id, Tr.pack("Ярмарка · за смену %d очк. Итоги и вызовы в журнале хозяйства.", [y["history"].back()]))
		# Вызов принят вчера, а налёт начинает вражду ночью: без этой строки о первом раунде
		# говорил только журнал (зонд вражды в одиночной игре, #1516).
		if started.has(id):
			_notify(id, Tr.pack("Вражда началась · %s. Первый раунд — сегодняшняя смена: сравним очки на рассвете.",
					[_rival_name(started[id])]))
	_grow_rivals(finished)
	for id in _members.values():
		if int(_yards[id]["phase"]) == Phase.PLAY and int(_yards[id]["target"]) in [ANGLER, MERCHANT]:
			sites.build_lock(_yards[id]["target"])
	if day == Game.day_number:   # вызов на давно прошедшую смену сгорел бы без ответа (catch_up)
		_bot_calls(day, finished)
	_dirty = true
	publish()


## Место двора в записи FairFirst: свой — первым, за ним соседи. Память бывает только в одиночной игре.
static func _first_at(id: int) -> int:
	return id * 2 if id <= MERCHANT else 0


func _keep_first(day: int, finished: Dictionary) -> void:
	var row: Array = []
	for i in First.YARDS:
		row.append_array([First.NONE, 3])
	for id in finished:
		var at: int = _first_at(id)
		row[at] = int(_yards[id]["history"].back())
		row[at + 1] = int(_yards[id]["last_focus"])
	First.keep(day, row)


## Очки, с которыми смена, идущая сейчас, уже закрывалась: игрок загрузил прошлый рассвет. −1 — ещё не
## закрывалась. Файл читаем раз за смену: журнал спрашивает на каждой перерисовке.
func first_run() -> int:
	if _members.is_empty() or not available() or not First.on():
		return First.NONE
	var key: String = "%s_%d" % [First.world_key(), _day + 1]
	if key != _first_key:
		_first_key = key
		_first = First.recall(_day + 1)
	return int(_first[0]) if not _first.is_empty() else First.NONE


## Мир загружен (F9, меню): сегодняшнюю смену здесь уже доигрывали — скажем сразу, а не на рассвете.
func tell_first_run() -> void:
	var score: int = first_run()
	for id in _members.values():
		if score != First.NONE and _yards[id]["ready"]:
			_notify(id, Tr.pack("Ярмарка · эта смена уже была сыграна. В счёт пойдёт первый итог: %d очк.", [score]))


## Хозяева вернулись в край котолётом (Voyage.travel), а рассветы прошли без них (ADR-034, «Ярмарка и
## котолёт»). Раньше такие рассветы стирали книгу начатой смены — от проигранного раунда можно было
## улететь, — а сама книга ярмарки оставалась со старым днём: сохранился до следующего рассвета, загрузил —
## и ни двора, ни рекорда, ни флажков, ни вражды.
## Смена, начатая дома, закрывается всегда: во вражде — и с нулём. Следующие закрывает двор, который
## заработал без хозяина (farm — итог AwayFarm.end, dawns — смен на бумаге); не заработал — эти смены не в
## счёт, и вражда ждёт. Соседи приносят столько, сколько обычно.
func catch_up(farm: Dictionary, dawns: int) -> void:
	if not Net.is_authority() or Game.day_number <= _day:
		return
	if _members.is_empty() or not available():
		_day = Game.day_number
		return
	var flow := {}   # uid → [улов, зарплата] за одну смену на бумаге
	var by: Dictionary = farm.get("by", {})
	for owner in by:
		var sum: Array = flow.get_or_add(keeper(owner), [0.0, 0.0])
		sum[0] += float(by[owner]["caught"]) / maxi(1, dawns)
		sum[1] += float(by[owner]["pay"]) / maxi(1, dawns)
	var rounds := {}
	for id in _members.values():
		rounds[id] = int(_yards[id]["rounds"]) if int(_yards[id]["phase"]) == Phase.PLAY else 0
	var shifts: int = mini(Game.day_number - _day, AWAY_SHIFTS)
	_catching = true
	_missed.clear()
	_day = Game.day_number - shifts
	for k in shifts:
		var gone := {}
		for bot_id in [ANGLER, MERCHANT]:
			var bot: Dictionary = _yards[bot_id]
			var usual: int = maxi(rating(bot["history"]), points(bot["cash"], bot["focus"]))
			gone[bot_id] = PAUSED if usual == 0 and bot["history"].is_empty() else usual
		for uid in _members:
			var y: Dictionary = _yards[_members[uid]]
			var paper: Array = flow.get(uid, [0.0, 0.0])
			# Смену, начатую дома, не удваиваем: берём большее из книги и смены на бумаге.
			y["cash"][0] = maxi(int(y["cash"][0]), roundi(paper[0]))
			y["cash"][3] = maxi(int(y["cash"][3]), roundi(paper[1]))
			var due: bool = k == 0 and int(y["phase"]) == Phase.PLAY
			if not due and points(y["cash"], y["focus"]) == 0:
				gone[y["id"]] = PAUSED
		dawn(_day + 1, true, true, gone)
	_catching = false
	for id in _members.values():
		var y: Dictionary = _yards[id]
		var scores: Array = _missed.get(id, [])
		if not scores.is_empty():
			_notify(id, Tr.pack("Ярмарка · пока тебя не было: смен в зачёт — %d, очки — %s.", [scores.size(), ", ".join(scores)]))
		if int(y["phase"]) == Phase.PLAY and int(y["rounds"]) > int(rounds[id]):
			_notify(id, Tr.pack("Вражда · пока тебя не было: победы %d–%d. Выбери дело на завтра в журнале.", [y["wins"], y["losses"]]))
	_missed.clear()


## Строка рассвета за смену с нулём очков: почему ноль и с чего начать (хост, для Tr.pack). Раньше
## она говорила только «за смену 0 очк.»: ребёнок три смены подряд держал рыбака у пустого пруда и
## троих работников без дела и не знал, что не так (сохранение 21.12.2026, день 10). Причина — одна,
## первая по порядку: зарплаты, прилавок продавал только из лап, пустой пруд, прилавок ничего не
## продал, удочка без рыбака, дел ещё нет; остальное — в журнале.
static func zero_line(uid: int, cash: Array) -> String:
	var counted: int = int(tally(cash, 0)["counted"])
	if counted > 0:
		return Tr.pack("Ярмарка · 0 очк. за смену: рыбок в зачёт — %d, а зарплат — %d. Очки дают за то, что осталось.", [counted, cash[3]])
	var rods: int = 0
	var fishers: int = 0
	var dry: int = 0   # рыбаки у воды, где рыбы нет
	var trade: bool = false
	var shop: Stall = null
	for m in World.machines.values():
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var owner = m.get("owner_uid")
		if owner == null or int(owner) != uid:
			continue
		if m is WorkRod:
			rods += 1
			if int(m.worker) > 0:
				fishers += 1
				if m.water != Vector2i.ZERO and int(m.fish_cap) > 0 and int(m.fish_n) < 1:
					dry += 1
		elif m is Stall or m is MailPad:
			trade = true
			if m is Stall:
				shop = m
	var sold: int = Farm.stall_on(uid, Game.day_number - 1) if shop != null else 0
	if sold > 0:
		return Tr.pack("Ярмарка · 0 очк. за смену: рыбок с прилавка — %d, но проданы из лап. Клади товар в сундук рядом.", [sold])
	if fishers > 0 and dry == fishers:
		return Tr.pack("Ярмарка · 0 очк. за смену: в воде нет рыбы. Подойди к удочке и выпусти двух рыбок из копилки.", [])
	if shop != null and fishers == 0:
		return Tr.pack("Ярмарка · 0 очк. за смену: прилавок ничего не продал. Положи заказ в сундук рядом с ним.", [])
	if not trade and rods > 0 and fishers == 0:
		return Tr.pack("Ярмарка · 0 очк. за смену: у удочки нет рыбака. Расколдуй ночью котика — он будет ловить сам.", [])
	if not trade and rods == 0:
		if not pond_world():
			return Tr.pack("Ярмарка · 0 очк. за смену: зачёт дают рыбки с прилавка и почты. Начни с них.", [])
		return Tr.pack("Ярмарка · 0 очк. за смену: зачёт дают рыбки с пруда, прилавка и почты. Начни с удочки у пруда и копилки рядом.", [])
	return Tr.pack("Ярмарка · 0 очк. за смену: рыбок не пришло. Что мешает — строки с «?» в журнале хозяйства.", [])


## Рекорд двора (ADR-034, «Рекорд двора»): лучший средний счёт игрока за полное окно смен — тот
## же, что в таблице (rating). Раньше двор, обогнавший обоих выросших соседей, оставался первым
## навсегда, и гнаться было не за кем (зонд вражды в одиночной игре, #1516). Одна смена рекорд не
## ставит: всплеск в день возврата ракеты три ровные смены не обгоняет. Возвращает прежний рекорд,
## если эта смена его побила; 0 — рекорд прежний или поставлен впервые (о первом не объявляем).
## Поле книги двора «best» необязательное: старые файлы и старые клиенты его не знают.
static func _new_record(y: Dictionary) -> int:
	if int(y["id"]) <= MERCHANT or y["history"].size() < WINDOW:
		return 0
	var now: int = rating(y["history"])
	var best: int = y.get("best", 0)
	if now <= best:
		return 0
	y["best"] = now
	return best


## Имя соперника для строки в ленте: бот — по-своему на каждом языке, игрок — ником.
func _rival_name(id: int) -> String:
	if id == ANGLER:
		return Tr.word("Снежок")
	if id == MERCHANT:
		return Tr.word("Ириска")
	return String(_yards[id]["nick"]) if _yards.has(id) else ""


## Соперник растёт. Прогон ярмарки (#1516, декабрь 2026): Снежок держался на 15–18 очках за смену,
## Ириска — около 11, и двор игрока с удочкой и прилавком обгонял обоих навсегда — гнаться больше
## было не за кем. Теперь если чей-то двор две закрытые смены подряд впереди бота по среднему, бот
## достраивается: Снежок углубляет пруд и сажает вторую яблоню (FairYards.grow_pond), Ириска сажает
## у корзины дерево и цветочный куст (FairYards.grow_shop). Те же постройки и растения, что у игрока,
## те же цены и зарплаты, без прибавок к улову и выручке. Выросший рыбак приносит 18–21 очко за
## смену, а потолок одного дела — 21: одной удочкой его обгоняет только полный улов каждую смену.
## Двор игрока с прудом, прилавком и почтой обгонял и выросшего Снежка — поэтому ещё через две смены
## позади Снежок ставит почту с урожаем, который носит сам (FairYards.grow_mail): 22,5 очка за смену
## вместо 19,5. Третий шаг — вторая удочка под схемой «Пруд дышит» (FairYards.grow_light): 23,8, а
## схему игрок подсматривает и повторяет у себя. Отстающим бот не растёт. Ириска растёт дважды: после
## сада собирает «Заводную пекарню» (FairYards.grow_bakery) — лишние плоды становятся пирогами.
## Построить негде — пробует на следующем рассвете.
## Растёт и тот, кто проиграл игроку вражду (отметка beaten из _end_pair), — на том же рассвете.
## Замер fair_yard_balance (#1516): у двора с одним рыбаком и кормом улов чередуется, 4 и 5 рыбок,
## как у Снежка, и средний счёт тот же — 16,3 против 16,5. Три раунда вражды попадали то на свои
## сильные смены, то на чужие: вызвал сразу — четыре поражения из четырёх, вызвал на смену позже —
## три победы из трёх. По среднему двор Снежка не обгонял, Снежок не рос, и флажок приходил каждые
## пять смен одним выбором дня. Теперь после первой же проигранной вражды сосед достраивается.
func _grow_rivals(finished: Dictionary) -> void:
	for bot_id in [ANGLER, MERCHANT]:
		if not finished.has(bot_id) or _grown(bot_id):
			continue
		var bot: Dictionary = _yards[bot_id]
		var bot_rating: int = rating(bot["history"])
		var ahead: bool = false
		for id in _members.values():
			var history: Array = _yards[id]["history"]
			if finished.has(id) and not history.is_empty() and rating(history) > bot_rating:
				ahead = true
		bot["behind"] = int(bot.get("behind", 0)) + 1 if ahead else 0
		if int(bot["behind"]) < GROW_AFTER and not bot.get("beaten", false):
			continue
		var step: int = sites.fisher_level() if bot_id == ANGLER else sites.shop_level()
		var steps: Array = [sites.grow_pond, sites.grow_mail, sites.grow_light] if bot_id == ANGLER \
				else [sites.grow_shop, sites.grow_bakery]
		if steps[step].call():
			bot["behind"] = 0
			bot.erase("beaten")
			for id in _members.values():
				_notify(id, Tr.word((FISHER_GROWS if bot_id == ANGLER else TRADER_GROWS)[step]))


## Строки роста Снежка по шагам (FairYards.fisher_level до роста): пруд, почта, вторая удочка под
## световой схемой.
# i18n: таблица
const FISHER_GROWS: Array = [
	"Снежок не сдаётся: углубил пруд и посадил вторую яблоню — теперь его рыбак ловит больше.",
	"Снежок не сдаётся: поставил почту — сам носит урожай в сундук, а ракета возит его по заказам.",
	"Снежок не сдаётся: нанял второго рыбака и собрал схему «Пруд дышит» — сходи подсмотри!",
]
## То же у Ириски (FairYards.shop_level до роста): сад, заводная пекарня.
# i18n: таблица
const TRADER_GROWS: Array = [
	"Ириска не сдаётся: посадила у корзины дерево и цветочный куст — теперь в её лавке больше товаров.",
	"Ириска не сдаётся: завела пекарню с заводным котиком — сходи подсмотри!",
]


## Бот вырос до конца (_grow_rivals): Снежок — до световой схемы, Ириска — до пекарни. Видно по миру — и хосту, и клиенту.
func _grown(bot_id: int) -> bool:
	return sites.fisher_level() >= 3 if bot_id == ANGLER else sites.shop_level() >= 2


## Сосед вызывает сам (ADR-034, «Вражда и мир»). Раньше вражда начиналась только кнопкой игрока, и в
## одиночной игре её могло не случиться вовсе: боты ждали, пока их вызовут (обзор соперничества,
## #1516, декабрь 2026). Теперь на рассвете бот зовёт на вражду игрока, если оба сыграли полное окно
## и средние вровень — разница не больше BOT_CALL_GAP: зовёт тот, чей счёт ближе, при равенстве —
## сильнейший. Игрок свободен, в сети и только что закрыл смену. Не чаще раза в BOT_CALL_EVERY смен
## и не сразу после вражды или отказа (calm). Согласие — как всегда: игрок принимает вызов в журнале
## или отклоняет; отказ ничего не стоит, без ответа вызов сгорает на рассвете. Выиграл последнюю
## вражду у этого бота — бот зовёт на реванш.
func _bot_calls(day: int, finished: Dictionary) -> void:
	for uid in _members:
		var id: int = _members[uid]
		var y: Dictionary = _yards[id]
		if _absent.has(id) or not finished.has(id) or int(y["phase"]) != Phase.FREE \
				or y["history"].size() < WINDOW or day < int(y.get("calm", -BOT_CALL_EVERY)) + BOT_CALL_EVERY:
			continue
		var mine: int = rating(y["history"])
		var caller: int = 0
		var best_gap: int = BOT_CALL_GAP + 1
		var best_rating: int = -1
		for bot_id in [ANGLER, MERCHANT]:
			var history: Array = _yards[bot_id]["history"]
			if history.size() < WINDOW:
				continue
			var theirs: int = rating(history)
			var gap: int = absi(theirs - mine)
			if gap < best_gap or (gap == best_gap and caller != 0 and theirs > best_rating):
				caller = bot_id
				best_gap = gap
				best_rating = theirs
		if caller == 0:
			continue
		var revenge: bool = int(y.get("beat", 0)) == caller
		_offer(y, caller, Phase.OFFER)
		y["called"] = true
		y["calm"] = day
		var name: String = Tr.word("Снежок" if caller == ANGLER else "Ириска")
		if revenge:
			_notify(id, Tr.pack("Реванш! %s снова вызывает тебя на вражду. Ответь в журнале хозяйства до рассвета.", [name]))
		else:
			_notify(id, Tr.pack("%s вызывает тебя на вражду! Ответь в журнале хозяйства до рассвета.", [name]))


## Соседям видны только очки закрытых смен. Свои поступления видны сразу.
func view(hero) -> Dictionary:
	if Net.is_client():
		return _remote
	var uid: int = WormPets.uid_of(hero)
	if not _members.has(uid):
		return {}
	var id: int = _members[uid]
	var me: Dictionary = _yards[id].duplicate(true)
	me.erase("raid_news")   # отметка хоста (_tell_raid): клиенту не нужна
	me.erase("trap_news")
	me.erase("peace_news")   # отметки хоста (_tell_peace)
	me.erase("peace_left")
	me.erase("peace_won")
	for mark in ["over", "over_by", "gone", "gone_rounds"]:   # и об итоге вражды без хозяина (_tell_over)
		me.erase(mark)
	me["traded"] = _traded.has(uid)
	me["invited"] = _invited.has(uid)
	# Только в личной таблице. Ни ожидающая оплата, ни рейс в пути не меняют книгу двора.
	var mail: Dictionary = Game.farm.get(uid, {}).get("mail", {})
	var waiting: int = clampi(int(mail.get("waiting", 0)), 0, INCOME_CAP)
	if waiting > 0:
		me["mail_waiting"] = waiting
	var arrival: Vector2i = Mail.scheduled_return(mail, Game.day_number)
	if arrival.x > 0:
		me["mail_return"] = arrival
	if first_run() != First.NONE:
		me["first_run"] = first_run()
	var rows: Array = []
	var has_room: bool = Net.is_host() and me["raid_mode"] == RaidMode.ON and _nearest(uid, hero, true) != null
	for y in _yards.values():
		var raid: bool = has_room and _can_raid(uid, me, y["id"])
		var bank: FishPail = _nearest_raid_bank(_members.find_key(y["id"]), hero) if raid else null
		rows.append({"bank": bank.cell if bank != null else Vector2i(-1, -1), "id": y["id"], "nick": y["nick"], "history": y["history"].duplicate(),
				"last_focus": y["last_focus"], "away": _absent.has(y["id"]), "busy": not _free(y)})
	me["rows"] = rows
	var realm: Array = realm_rows()
	if not realm.is_empty():
		me["realm"] = realm
	return me


## Лучшие дворы игроков этого мира для карточки созвездия (Links.card): [[ник, средний счёт,
## флажки], …], сильнейшие первыми, не больше REALM_TOP. Только сыгравшие хотя бы смену; боты
## у каждого мира свои и в таблицу созвездия не идут.
func realm_top() -> Array:
	var out: Array = []
	if not Net.is_authority():
		return out
	for id in _members.values():
		var history: Array = _yards[id]["history"]
		if not history.is_empty():
			out.append([String(_yards[id]["nick"]).left(REALM_NICK), rating(history), int(_yards[id]["flags"])])
	out.sort_custom(func(a: Array, b: Array) -> bool:
		return int(a[1]) > int(b[1]) or (int(a[1]) == int(b[1]) and int(a[2]) > int(b[2])))
	return out.slice(0, REALM_TOP)


## Таблица созвездия (ADR-034): лучшие дворы других миров из их карточек — [{"world", "rows"}].
## Пусто — созвездия нет или там ещё никто не сыграл смену. Миры на наших серверах редко бывают
## полны одновременно (прогон ярмарки, #1516): так соревнуются и те, кто играет в разное время.
static func realm_rows() -> Array:
	var out: Array = []
	if not Links.active():
		return out
	for c in Links.neighbors():
		var rows: Array = c.get("fair", [])
		if not rows.is_empty():
			out.append({"world": String(c["name"]), "rows": rows.duplicate(true)})
	return out


func publish() -> void:
	if not Net.is_host():
		return
	_publish_flags()
	if _members.is_empty():
		return
	# Без новых выплат тоже обновляем адреса ближайших доступных копилок.
	var now: int = Time.get_ticks_msec()
	if not _dirty and now < _resend:
		return
	_resend = now + 8000
	_dirty = false
	for hero in Game.players:
		# До снимка таблица на клиенте всё равно сбросится при загрузке мира.
		if _recipient(hero) and Game.net_world != null and Game.net_world.synced.has(hero.peer_id):
			Net.send(NetCodec.Msg.FAIR, NetCodec.encode_fair(view(hero)), int(hero.peer_id))


func _recipient(hero) -> bool:
	if not is_instance_valid(hero) or int(hero.net_role) != 1 or hero.server_ghost:
		return false
	var id: int = _members.get(WormPets.uid_of(hero), 0)
	return id != 0 and not _absent.has(id)


## Флажки побед хозяина копилки (ADR-034, «Флажки в мире»): owner — FishPail.owner_uid, у хоста
## это uid игрока или бота, у клиента — метка хозяина (Chest.owner_tag). 0 — флажков нет или
## хозяин в ярмарке не участвует.
func flags_of(owner: int) -> int:
	if owner < 0:
		return 0
	if Net.is_client():
		return int(_seen_flags.get(owner, 0))
	var id: int = Sites.bot_id(owner)
	if id == 0:
		id = _members.get(owner, 0)
	return int(_yards[id]["flags"]) if _yards.has(id) else 0


## Флажки всех дворов для игроков мира: метка хозяина → флажки, только у кого они есть. Метка, а
## не uid: uid игроков клиентам не ходит (Chest.owner_tag).
func world_flags() -> Dictionary:
	var out: Dictionary = {}
	if not Net.is_authority():
		return out
	for id in [ANGLER, MERCHANT]:
		if _yards.has(id) and int(_yards[id]["flags"]) > 0:
			out[Chest.owner_tag(Sites.FISHER_UID if id == ANGLER else Sites.TRADER_UID)] = int(_yards[id]["flags"])
	for uid in _members:
		var n: int = int(_yards[_members[uid]]["flags"])
		if n > 0:
			out[Chest.owner_tag(uid)] = n
	return out


## Хост: флажки — всем, кто уже получил мир, и участникам, и нет: копилки и вывески видят все.
## Изменились — сразу; пока они есть — повтор раз в FLAGS_RESEND_MS: кадр, обогнавший снимок
## входа (он идёт другим каналом), пропал бы при загрузке мира. Первые флажки едут и в снимке.
func _publish_flags() -> void:
	var flags: Dictionary = world_flags()
	var now: int = Time.get_ticks_msec()
	if flags == _flags_sent and (flags.is_empty() or now < _flags_t):
		return
	_flags_sent = flags
	_flags_t = now + FLAGS_RESEND_MS
	if Game.net_world == null:
		return
	var payload: PackedByteArray = NetCodec.encode_fair({"world_flags": flags})
	for hero in Game.players:
		if is_instance_valid(hero) and int(hero.net_role) == 1 and not hero.server_ghost \
				and Game.net_world.synced.has(hero.peer_id):
			Net.send(NetCodec.Msg.FAIR, payload, int(hero.peer_id))


## Клиент: флажки с хоста (кадр FAIR {"world_flags"} или поле fair_flags снимка входа). Кривое не
## берём. Ключ кадра свой: в личной таблице (view) уже есть "flags" — число своих флажков.
func show_flags(raw: Variant) -> void:
	if not Net.is_client() or not raw is Dictionary or raw.size() > MAX_YARDS + 2:
		return
	for tag in raw:
		var n: Variant = raw[tag]
		if not tag is int or tag < 0 or tag > 0xFFFF or not n is int or n < 1 or n > 9999:
			return
	_seen_flags = raw.duplicate()


## Первая таблица идёт только внутри личного снимка мира (Save.gather_join).
func view_for_peer(peer: int) -> Dictionary:
	if peer <= 0 or not Net.is_host() or _members.is_empty():
		return {}
	for hero in Game.players:
		if _recipient(hero) and int(hero.peer_id) == peer:
			return view(hero)
	return {}


static func _numbers(raw: Variant, n: int, limit: int) -> bool:
	if not raw is Array or raw.size() > n:
		return false
	for value in raw:
		if not value is int or value < 0 or value > limit:
			return false
	return true


static func _valid(y: Variant) -> bool:
	if not y is Dictionary or not y.get("nick") is String or y["nick"].length() > 16:
		return false
	if not y.get("id") is int or y["id"] <= 0 or not _numbers(y.get("history"), WINDOW, MAX_POINTS):
		return false
	if not y.get("ready") is bool or not _numbers(y.get("cash"), 5, 9999) or y["cash"].size() < 4:
		return false
	if light_runs(y["cash"]) > LIGHT_NEED:
		return false
	if not y.get("raider", "") is String or y.get("raider", "").length() > 16 \
			or not y.get("taken", 0) is int or y.get("taken", 0) < 0 or y.get("taken", 0) > RAID_MAX \
			or not y.get("raid_day", 0) is int or not y.get("raid_rest", false) is bool \
			or not y.get("raid_news", false) is bool:
		return false
	if y.get("raid_rest", false) and (not y.has("raid_day") or y.get("taken", 0) == 0):
		return false
	var raid_mode: Variant = y.get("raid_mode", RaidMode.SAFE)
	if not raid_mode is int or raid_mode < RaidMode.SAFE or raid_mode > RaidMode.ON:
		return false
	# Когда хозяин ушёл (_make_room) и когда сам ходил в налёт (raid_bound): необязательные поля.
	if not y.get("gone", 0) is int or not y.get("raid_own", 0) is int:
		return false
	# Ловушка (_spring): кого и когда спугнула — необязательные поля.
	if not y.get("trapped", "") is String or y.get("trapped", "").length() > 16 or not y.get("trap_day", 0) is int \
			or not y.get("trap_news", false) is bool:
		return false
	# Вражду закончил соперник, пока хозяина не было (_tell_parted): необязательные поля.
	if not y.get("peace_news", "") is String or y.get("peace_news", "").length() > 16 \
			or not y.get("peace_left", false) is bool or not y.get("peace_won", false) is bool:
		return false
	# Вражду доиграли без хозяина (_tell_over) и сколько раундов он застал (_tell_rounds): необязательные поля.
	if not y.get("over_by", "") is String or y.get("over_by", "").length() > 16 \
			or (y.has("over") and (not _numbers(y["over"], 6, WINDOW * MAX_POINTS) or y["over"].size() != 6)):
		return false
	if not y.get("gone_rounds", 0) is int or y.get("gone_rounds", 0) < 0 or y.get("gone_rounds", 0) > WINDOW:
		return false
	# Тренировка (drill_with): необязательная отметка, только у вражды с соседом.
	if not y.get("drill", false) is bool or (y.get("drill", false) and (y.get("target", 0) > MERCHANT or y.get("target", 0) == 0)):
		return false
	# Сумма очков за вражду (by_sum_wins): необязательное поле, две неотрицательные суммы.
	if y.has("sum") and (not _numbers(y["sum"], 2, WINDOW * MAX_POINTS) or y["sum"].size() != 2):
		return false
	# Лазутчик соседа (FairSpy): в какую ночь приходил и счёт вылазок «поймал, упустил».
	if not y.get("spy_day", 0) is int or y.get("spy_day", 0) < 0:
		return false
	if y.has("spies") and (not _numbers(y["spies"], 2, 9999) or y["spies"].size() != 2):
		return false
	# Ночная вылазка игрока (FairHeist): в какую ночь была, звали ли уже и счёт «удалась, попался».
	if not y.get("heist_day", 0) is int or y.get("heist_day", 0) < 0 or not y.get("heist_told", false) is bool:
		return false
	if y.has("heists") and (not _numbers(y["heists"], 2, 9999) or y["heists"].size() != 2):
		return false
	# Сколько раз заводной котик спугнул замок (FairHeist.toy): «день, раз», необязательное поле.
	if y.has("toy_reds") and (not _numbers(y["toy_reds"], 2, 0x7fffffff) or y["toy_reds"].size() != 2):
		return false
	# Чему сосед научился на вылазках (FairHeist.hooks) и значки вражды (FairMarks): необязательные.
	if not y.get("wise", 0) is int or y.get("wise", 0) < 0 or y.get("wise", 0) > Balance.HEIST_WISE \
			or not y.get("marks", 0) is int or y.get("marks", 0) < 0 or y.get("marks", 0) > Heist.Marks.ALL:
		return false
	# Сосед проиграл вражду и ждёт места для роста (_grow_rivals): необязательная отметка.
	if not y.get("beaten", false) is bool:
		return false
	# Сосед вызывает сам (_bot_calls): необязательные поля, в старых файлах их нет.
	var beat: Variant = y.get("beat", 0)
	if not y.get("calm", 0) is int or not y.get("called", false) is bool or not beat is int or beat < 0 or beat > MERCHANT:
		return false
	# Рекорд двора (_new_record): необязательное поле, выше потолка смены не бывает.
	var best: Variant = y.get("best", 0)
	if not best is int or best < 0 or best > MAX_POINTS:
		return false
	var limits := {"last_focus": 3, "focus": 2, "next": 2, "phase": Phase.PLAY, "target": 0xffffffff,
			"rounds": WINDOW, "wins": 2, "losses": 2, "result": Result.PEACE, "flags": 9999}
	for key in limits:
		if not y.get(key) is int or y[key] < 0 or y[key] > limits[key]:
			return false
	return true


func apply_view(data: Dictionary) -> void:
	if data.has("sites"):
		sites.restore(data["sites"])
		return
	if data.has("world_flags"):
		show_flags(data["world_flags"])
		return
	if data.get("id") == 0:
		_remote.clear()
		return
	if not _valid(data) or not data.get("rows") is Array or data["rows"].size() > MAX_YARDS:
		return
	if not data.get("invited") is bool or not data.get("traded") is bool:
		return
	var waiting: Variant = data.get("mail_waiting", 0)
	if not waiting is int or waiting < 0 or waiting > INCOME_CAP:
		return
	if data.has("mail_return"):
		var arrival: Variant = data["mail_return"]
		if not arrival is Vector2i or arrival.x < 1 or arrival.x > 999 \
				or arrival.y < 0 or arrival.y > mini(arrival.x, Balance.MAIL_TILL):
			return
	for row in data["rows"]:
		if not row is Dictionary or not row.get("id") is int or not row.get("nick") is String \
				or not row.get("last_focus") is int or row["last_focus"] < 0 or row["last_focus"] > 3 \
				or not row.get("bank") is Vector2i or not row.get("away") is bool or not row.get("busy") is bool or not _numbers(row.get("history"), WINDOW, MAX_POINTS):
			return
	_remote = data
	_remote["raid_mode"] = data.get("raid_mode", RaidMode.SAFE)


## Полные данные турнира остаются в файле мира хоста. Клиенту отправляем
## адреса дворов и его личную таблицу. Отметки присутствия строятся заново.
func save_state() -> Dictionary:
	if not Net.is_authority() or (_members.is_empty() and _traded.is_empty() and _invited.is_empty() and _raided.is_empty()):
		return {}
	var out: Dictionary = {"day": _day, "yards": _yards.values().duplicate(true), "members": _members.duplicate(),
			"raided": _raided.keys(), "traded": _traded.keys(), "invited": _invited.keys(), "next": _next_id}
	if not _trapped.is_empty():
		out["trapped"] = _trapped.duplicate(true)
	if not _kitted.is_empty():
		out["kitted"] = _kitted.keys()
	var held: Array = spy.held()
	if not held.is_empty():
		out["spy_held"] = held
	return out


func restore(raw: Variant) -> void:
	if not Net.is_authority() or not raw is Dictionary or not raw.get("day") is int or raw["day"] > Game.day_number:
		return
	# Книга старше мира — его записали между возвращением из другого края и рассветом, до catch_up. Раньше её
	# отвергали целиком. Дворы, счёт и вражду берём; отметки давно прошедшей смены — нет.
	var stale: bool = raw["day"] < Game.day_number
	var yards: Variant = raw.get("yards", [])
	var members: Variant = raw.get("members", {})
	if not yards is Array or not members is Dictionary or yards.size() > MAX_YARDS:
		return
	var loaded := {}
	for y in yards:
		if not _valid(y) or loaded.has(y["id"]) or y["id"] >= 0xffffffff:
			return
		var yard: Dictionary = y.duplicate(true)
		yard["raid_mode"] = y.get("raid_mode", RaidMode.SAFE)
		# Вызов соседа — только пока открыт: принят или отклонён — это обычная вражда или ничего.
		if yard.get("called", false) and (int(yard["phase"]) != Phase.OFFER or int(yard["target"]) > MERCHANT):
			yard["called"] = false
		loaded[y["id"]] = yard
	# Первые одиночные файлы записывали ровно три двора в порядке 1, 2, игрок.
	var legacy: bool = not raw.has("members") and not Net.is_online()
	if legacy and yards.size() == 3:
		members = {0: yards[2]["id"]}
	if not loaded.is_empty() and (not loaded.has(ANGLER) or not loaded.has(MERCHANT) \
			or members.is_empty() or loaded.size() != members.size() + 2):
		return
	var used := {}
	var next: int = 3
	for uid in members:
		var id: Variant = members[uid]
		if not uid is int or Sites.bot_id(uid) != 0 or not id is int or id <= MERCHANT or not loaded.has(id) or used.has(id):
			return
		if not Net.is_online() and uid != 0:
			return
		used[id] = true
		next = maxi(next, int(id) + 1)
	for id in loaded:
		var y: Dictionary = loaded[id]
		var target: int = y["target"]
		if (y["phase"] == Phase.FREE) != (target == 0):
			return
		if target == 0:
			continue
		if id <= MERCHANT or id == target or not loaded.has(target):
			return
		if target > MERCHANT:
			var other: Dictionary = loaded[target]
			var expected: int = Phase.OFFER if y["phase"] == Phase.SENT else Phase.SENT if y["phase"] == Phase.OFFER else y["phase"]
			if other["target"] != id or other["phase"] != expected or other["rounds"] != y["rounds"] \
					or other["wins"] != y["losses"] or other["losses"] != y["wins"]:
				return
	_day = Game.day_number
	_yards = loaded
	_members = members.duplicate()
	_next_id = clampi(raw["next"], next, 0xffffffff) if raw.get("next") is int else next
	_traded = {} if stale else _flags(raw.get("traded"), legacy)
	_kitted = {} if stale else _flags(raw.get("kitted"), false)
	_invited = {} if stale else _flags(raw.get("invited"), legacy)
	_raided = {} if stale else _flags(raw.get("raided"), false)
	_trapped = {} if stale else _traps(raw.get("trapped"), loaded)
	spy.restore(raw.get("spy_held"), _members)
	heist.runs.clear()
	_raiding.clear()
	_absent.clear()
	# Кто был впереди до сохранения, тому уже сказали (_tell_lead).
	_led.clear()
	for id in _members.values():
		if int(_yards[id]["phase"]) == Phase.PLAY and _lead(_yards[id]) > 0:
			_led[id] = true
	if Net.is_host():
		_absent = used
		for h in Game.players:
			if is_instance_valid(h) and not h.server_ghost:
				var id: int = _members.get(WormPets.uid_of(h), 0)
				if id != 0:
					_absent.erase(id)
					_yards[id]["nick"] = String(h.nick).left(16)
		# Игру закрыли при нём: он не уходил, а смены до его возвращения пойдут без него (_tell_rounds).
		for id in _absent:
			if not _yards[id].has("gone_rounds"):
				_yards[id]["gone_rounds"] = int(_yards[id]["rounds"]) if int(_yards[id]["phase"]) == Phase.PLAY else 0
	_dirty = true


## Ловушки этой ночи из файла: uid → номера дворов. Кривое и чужие номера не берём.
static func _traps(raw: Variant, yards: Dictionary) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	for uid in raw:
		var list: Variant = raw[uid]
		if not uid is int or not list is Array or list.size() > MAX_YARDS:
			continue
		var kept: Array = []
		for id in list:
			if id is int and yards.has(id) and not kept.has(id):
				kept.append(id)
		if not kept.is_empty():
			out[uid] = kept
	return out


static func _flags(raw: Variant, legacy: bool) -> Dictionary:
	var out := {}
	if legacy and raw is bool and raw:
		out[0] = true
	elif raw is Array:
		for uid in raw:
			if uid is int:
				out[uid] = true
	return out
