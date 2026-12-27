class_name FarmGoal
extends RefCounted
## Шаг начатого хозяйства для карточки «Сейчас» (docs/workers.md): место работы стоит, а сундука
## рядом или копилки у хозяина нет — карточка ведёт к ним по шагам: руда → слиток → сделать →
## поставить. Спрашивает Voyage.card, пока доски склада ещё нет: начатое хозяйство раньше склада, до
## которого дело не дошло, но не раньше начатого склада, груза и полёта.
##
## Игра ребёнка 21.12.2026: корзина с работником Шорохом до конца вечера стояла без сундука. Медной
## руды в рюкзаке было 17 — на сундук хватает шести, — а карточка сказала об этом один раз на
## двадцать секунд и весь час звала собирать брёвна для доски склада.
##
## Там же — свой пруд: он выкопан, налит, удочка стоит, рыбак нанят, а рыба в пустой воде сама не
## заводится. Слова об этом у удочки были (WorkRod.STOCK_HOW), дороги — ведро, озеро, удочка у озера —
## ребёнок не нашёл. Карточка ведёт по ней: есть две рыбки — выпустить их у удочки (E), а нет — ведро →
## вода → поймать у озера → выпустить, и так дважды.
##
## Один шаг карточка держит не дольше KEEP_SEC: не заинтересовал — она возвращается к складу. Дело
## сдвинулось (прибавилось руды, сделан слиток) — счёт времени заново.
##
## Там же — игрок равнодушен к складу: «Собери брёвна для склада» провисела час, удочку ребёнок
## нашёл сам на сорок первой минуте, а с ней и прилавком снова бродил под той же карточкой. Склад
## стоит KEEP_SEC — карточка предлагает следующую постройку хозяйства, которой ещё нет: удочка,
## прилавок, корзина, почта (first), а построенному — схему автоматики (SchemeGoal), и на столько же;
## потом снова склад. Прилавок ещё не открыт — первое поручение жителя: оно его и открывает.
##
## В той же очереди — терминалы: по чертежам из них делают смеситель, маяк, аккумулятор и ещё восемь
## вещей, а карточка звала к ним только после сигнала. В записи 23.12.2026 за вечер не прочитан ни
## один, хотя два стоят в лагере. Сначала лагерные, потом руины не глубже червя.
##
## И учёба: в записи 24.12.2026 в копилках лежало 45 рыбок, звезда работнику стоит восемь, а за пятнадцать
## дней игры никто не учён — строка «Научить» ждёт в журнале. Рыбок хватает — карточка зовёт и открывает её.
##
## И ярмарка соседей: в мире, где вступают по желанию, о ней говорила одна строка ленты за всю игру.
## В записи 24.12.2026 двор ребёнка пять дней подряд приносил рыбки, а в ярмарку не вошёл: карточка о
## ней молчала. Вступать или нет — решает он сам: карточка только открывает журнал.
##
## И памятник: в той же записи в кошельке 272 рыбки, а потратил он ноль — дома их девать некуда. Рыбок
## хватает на бронзу — карточка зовёт поставить постамент, а потом отлить каждую ступень, на которую хватает.
## На сервере 25.12.2026 очередь до памятника не дошла: 354 рыбки, потрачено ноль, а груз всё рос. Рыбок вдвое
## больше цены ступени — карточка зовёт к нему, не дожидаясь застоя (early).
##
## Склад начат — то же рядом с грузом и поручениями (beside). Игра ребёнка 23.12.2026: доску склада он
## поставил на первой минуте, и до конца вечера карточка вела только к грузу и к мастерской; копилку,
## сундук у корзины и прилавок (на сорок пятой минуте) он нашёл сам.

## Сколько секунд игры карточка ведёт к одному шагу, если он стоит на месте.
const KEEP_SEC: float = 300.0
## Готовая вещь лежит на земле не дальше стольких клеток от героя — карточка зовёт её забрать.
const GROUND_CELLS: int = 24

## Места, которые складывают в сундук рядом: заголовок карточки и «поставь».
const CHEST_TITLES: Dictionary = {"Basket": "Корзина ждёт сундук", "Lumber": "Пенёк ждёт сундук", "Bench": "Верстак ждёт сундук"}   # i18n: таблица
const CHEST_PUT: Dictionary = {"Basket": "Поставь сундук у корзины", "Lumber": "Поставь сундук у пенька", "Bench": "Поставь сундук у верстака"}   # i18n: таблица
## Слитки, из которых делают сундук и копилку: [руда, «добудь», «сделай»].
const INGOTS: Dictionary = {
	IDs.I.COPPER_INGOT: [IDs.I.COPPER_ORE, "Добудь медную руду", "Сделай медный слиток"],   # i18n: таблица
	IDs.I.IRON_INGOT: [IDs.I.IRON_ORE, "Добудь железную руду", "Сделай железный слиток"],   # i18n: таблица
	IDs.I.GLASS: [IDs.I.SAND, "Добудь песок", "Сделай стекло"],   # i18n: таблица
}

## Вещи, которые карточка зовёт сделать: [«сделай», что из чего].
const MAKE: Dictionary = {
	IDs.I.CHEST: ["Сделай сундук", "Из руды — слитки, из слитков — сундук"],   # i18n: таблица
	IDs.I.FISH_PAIL: ["Сделай копилку", "Из руды — слитки, из слитков — копилка"],   # i18n: таблица
	IDs.I.BUCKET: ["Сделай ведро", "Из руды — слитки, из слитков — ведро"],   # i18n: таблица
	IDs.I.WORK_ROD: ["Сделай удочку", "Удочка — из брёвен и медного слитка"],   # i18n: таблица
	IDs.I.STALL: ["Сделай прилавок", ItemNotes.ABOUT[IDs.I.STALL]],   # i18n: таблица
	IDs.I.WORK_BASKET: ["Сделай корзину", ItemNotes.ABOUT[IDs.I.WORK_BASKET]],   # i18n: таблица
	IDs.I.MAIL_PAD: ["Сделай почтовую площадку", ItemNotes.ABOUT[IDs.I.MAIL_PAD]],   # i18n: таблица
	IDs.I.STATUE: ["Сделай памятник", ItemNotes.ABOUT[IDs.I.STATUE]],   # i18n: таблица
}

## Что карточка предлагает построить, пока склад стоит без дела, — от простого к дорогому.
## Учёба и ярмарка — первыми: новичок их не увидит (обе ждут двора, который уже зарабатывает сам), а по
## пять минут на каждую постройку до них ребёнок не доигрывал.
const START: Array[int] = [SCHOOL, FAIR, IDs.I.WORK_ROD, CAMP_TERMINAL, IDs.I.STALL, IDs.I.STATUE, IDs.I.WORK_BASKET, IDs.I.MAIL_PAD, RUIN_TERMINAL, SCHEME]
## Не вещь, а страница тетради: схема, которая поможет тому, что уже построено (SchemeGoal).
const SCHEME: int = -7
## И не вещь, а строка «Научить» на доске хозяйства: первая звезда работника (Workers.teach). Она первая в
## очереди: дело на один тап, а рыбки на него уже лежат.
const SCHOOL: int = -9
## Места очереди, которые не строят, а читают (E у терминала): в лагере и в неглубоких руинах.
const CAMP_TERMINAL: int = -101
const RUIN_TERMINAL: int = -102
## И приглашение на ярмарку: раз в день и не больше FAIR_TIMES раз за игру.
const FAIR: int = -103
## И прилавок, который не видит урожая (Stall.far_harvest): перенести его к ящику. Зовёт только early,
## раз в день: в очередь построек это не входит — прилавок уже есть.
const MOVE_SHOP: int = -8
## И история (Knock): ответить на стук, подарок под колокольчиком, росток света, «спроси, кто стучит», а
## раскрылся цветок — к лапе в озере, запела роща — к остальным голосам, а запел котёнок — вечером к телескопу, в
## новый мир. Зовёт early, раз в день и к каждой части не больше KNOCK_TIMES раз с загрузки мира; шаг сделан —
## следующий сразу за ним, началась новая часть — зовёт в тот же день.
const KNOCK: int = -10
const KNOCK_TIMES: int = 5
## И сигнал (RollCall.call_card): ядро горит, а отзовётся кто-то новый. Зовёт тоже early и по тем же правилам,
## но день зова свой: история его не задерживает, и он её тоже.
const SIGNAL: int = -11
## И письмо края (LetterGoal): день зова тоже свой. Идёшь к кусочку — карточка ведёт дальше минуты, до самого
## терминала. Котолёт готов, а письмо не сложено — зовём и тогда: вернуться за ним — целый рейс.
const LETTER: int = -12
## И помятое тенями (FarmBoard.dented): пока не починишь, постройка может стоять, а сундук ребёнка простоял
## так двадцать три дня. Зовёт тоже early: раз в день и не больше MEND_TIMES раз, починил всё — счёт заново.
const MEND: int = -13
const MEND_TIMES: int = 3
const FAIR_TIMES: int = 3
## К памятнику вне очереди (early) — раз в день и не больше стольких раз с загрузки мира, и только когда рыбок
## во столько раз больше цены ступени: последние на неё не просим.
const STATUE_TIMES: int = 3
const STATUE_SPARE: int = 2
## К первому работнику (hire): вечером зовём не больше стольких раз с загрузки мира, ночью — пока ниндзя
## не дальше стольких клеток.
const HIRE_TIMES: int = 3
const HIRE_NEAR: int = 60
## Ярмарка и учёба ждать пяти минут застоя не могут: у занятого ребёнка его не бывает (early). Сколько
## секунд игры копить и сколько держать приглашение на карточке; глубже EARLY_DEEP клеток — не звать.
const EARLY_WAIT: float = 60.0
const EARLY_SEC: float = 60.0
const EARLY_DEEP: int = 6
const PUT: Dictionary = {
	IDs.I.WORK_ROD: "Поставь удочку у озера",   # i18n: таблица
	IDs.I.STALL: "Поставь прилавок у базы",   # i18n: таблица
	IDs.I.WORK_BASKET: "Поставь корзину у деревьев",   # i18n: таблица
	IDs.I.MAIL_PAD: "Поставь почтовую площадку у базы",   # i18n: таблица
	IDs.I.STATUE: "Поставь памятник у базы",   # i18n: таблица
}
## Памятник стоит, рыбок на следующую ступень хватает (CatStatue): что сказать про каждую.
const CAST: Array[String] = ["Отлей памятник", "Перелей памятник в серебро", "Перелей памятник в золото", "Сделай памятник радужным"]   # i18n: таблица
## Ступени дороги к малькам для счёта «дело сдвинулось»: сырья на вещь всегда меньше ROD_READY.
const ROD_READY: int = 500
## Вещь лежит в своём сундуке: дальше любого сырья, но ещё не в рюкзаке.
const IN_CHEST: int = 400
## Вещь уже сделана — для того же счёта у первой удочки и доски склада.
const GOT: int = 1000
const ROD_STANDS: int = 600
const BUCKET_READY: int = 1000
const WATER_READY: int = 2000
const FRY_READY: int = 3000
const FRY_IN_POND: int = 10000

## Что карточка уже показывала: "клетка|вещь" → [с какого времени игры шаг стоит, сколько сделано].
static var _shown: Dictionary = {}
## Склад и предложенная постройка: [с какого времени игры шаг стоит, сколько было собрано самое
## большее]; что предложено сейчас (NONE — ничего) и с какого места START искать в следующий раз.
static var _store_wait: Array = []
static var _offer_wait: Array = []
static var _offer: int = IDs.I.NONE
static var _offer_turn: int = 0
## Груз или поручения, рядом с которыми карточка ведёт хозяйство (beside): что это за дело, с какого
## времени игры оно стоит, идёт ли очередь хозяйства и какой его шаг показан ("" — постройка _offer).
static var _side_what: String = ""
static var _side_wait: Array = []
static var _side: bool = false
static var _side_key: String = ""
## Приглашение вне очереди (early): что зовёт, с какого времени игры ждёт или стоит, день прошлого зова
## на учёбу.
static var _early: int = IDs.I.NONE
static var _early_from: float = -1.0
## Сколько сделано в позванном деле: сдвинулось — минута карточки заново.
static var _early_done: int = 0
static var _school_day: int = -1
## День прошлого зова перенести прилавок, где ящик с урожаем, и снят ли прилавок по этому зову.
static var _shop_day: int = -1
static var _shop_at: Vector2 = Vector2.INF
static var _shop_taken: bool = false
## День прошлого зова к памятнику и сколько раз звали.
static var _statue_day: int = -1
static var _statue_calls: int = 0
## Вечер прошлого зова встретить ниндзя у рабочего места и сколько вечеров звали.
static var _hire_day: int = -1
static var _hire_calls: int = 0
## День прошлого зова к истории и к сигналу и сколько раз звали к каждой части (story_part). _tired — части
## истории, к которым звали уже KNOCK_TIMES раз: назавтра очередь за теми, что после них.
static var _knock_day: int = -1
static var _signal_day: int = -1
static var _letter_day: int = -1
## День прошлого зова чинить и сколько раз звали.
static var _mend_day: int = -1
static var _mend_calls: int = 0
static var _knock_calls: Dictionary = {}
static var _tired: Array = []


## Мир сменился (загрузка, новый забег): счёт времени заново.
static func reset() -> void:
	_shown.clear()
	_store_wait.clear()
	_offer_wait.clear()
	_offer = IDs.I.NONE
	_offer_turn = 0
	_side_what = ""
	_side_reset()
	_early = IDs.I.NONE
	_early_from = -1.0
	_early_done = 0
	_school_day = -1
	_shop_day = -1
	_shop_at = Vector2.INF
	_shop_taken = false
	_statue_day = -1
	_statue_calls = 0
	_hire_day = -1
	_hire_calls = 0
	_knock_day = -1
	_signal_day = -1
	_letter_day = -1
	_mend_day = -1
	_mend_calls = 0
	_knock_calls.clear()
	_tired.clear()
	SchemeGoal.reset()


static func _side_reset() -> void:
	_side_wait.clear()
	_side = false
	_side_key = ""


## Позвать на ярмарку, на учёбу работника, к прилавку, который не видит урожая, или к памятнику, на который
## рыбок с запасом, не дожидаясь застоя: раз в день каждое, на минуту (дело сдвинулось — ещё на минуту). Игра
## ребёнка 25.12.2026: двор девятнадцать дней приносил рыбки, в копилках лежало 58, а карточка не позвала
## ни разу — он всё время что-нибудь собирал, и пять минут без прибавки груза не набирались. Ночью и под
## землёй молчит. bound — котолёт готов и ждёт героя: дома дел больше нет, зовём только к стуку, который
## слышно этим вечером, к сигналу и к письму, которое ещё не сложено. {} — звать не с чем.
static func early(p, bound: bool = false) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or Game.creative:
		return {}
	# Вечер, снизу стучат: до рассвета карточка зовёт домой, к колокольчику, а ответил — к дневнику.
	var knock: Dictionary = Game.knock.call_card(p)
	if not knock.is_empty():
		return knock
	var now: float = Game.game_time
	if _early != IDs.I.NONE:
		if now >= _early_from and now - _early_from < EARLY_SEC and not _has_early(p, _early):
			if bound and _early != SIGNAL and _early != LETTER:
				return {}
			var step: Dictionary = _first_step(p, _early)
			if not step.is_empty():
				if int(step.get("done", 0)) > _early_done:
					_early_done = int(step["done"])
					_early_from = now
				return step
		_early = IDs.I.NONE
		_early_from = -1.0
		return {}
	var what: int = _early_pick(p, bound)
	if what == IDs.I.NONE:
		_early_from = -1.0
		return {}
	if _early_from < 0.0 or now < _early_from:
		_early_from = now
	if now - _early_from < EARLY_WAIT or Game.is_night() \
			or _depth(World.world_to_cell(p.global_position)) > EARLY_DEEP:
		return {}
	_early = what
	_early_from = now
	if what == FAIR:
		_fair_called(p)
	elif what == KNOCK:
		_knock_day = Game.day_number
		_part_called(Game.knock.step(p, _tired))
	elif what == SIGNAL:
		_signal_day = Game.day_number
		_part_called(RollCall.call_card())
	elif what == LETTER:
		_letter_day = Game.day_number
		_part_called(LetterGoal.step(p))
	elif what == MEND:
		_mend_day = Game.day_number
		_mend_calls += 1
	elif what == MOVE_SHOP:
		_shop_day = Game.day_number
	elif what == IDs.I.STATUE:
		_statue_day = Game.day_number
		_statue_calls += 1
	else:
		_school_day = Game.day_number
	var called: Dictionary = _first_step(p, what)
	_early_done = int(called.get("done", 0))
	return called


## Куда позвать вне очереди (NONE — некуда). Сигнал — первым: отзовётся кто-то новый, а ядро горит не всегда.
## Письмо — следом: ради него и летели.
static func _early_pick(p, bound: bool) -> int:
	if _part_turn(RollCall.call_card(), _signal_day):
		return SIGNAL
	if _part_turn(LetterGoal.step(p), _letter_day):
		return LETTER
	if bound:
		return IDs.I.NONE
	if _knock_day != Game.day_number:   # посреди дня список не меняем: карточка не перескочит во время зова
		_tired = _knock_calls.keys().filter(func(part: String) -> bool: return int(_knock_calls[part]) >= KNOCK_TIMES)
	if _part_turn(Game.knock.step(p, _tired), _knock_day):
		return KNOCK
	if _mend_turn(p):
		return MEND
	if _shop_day != Game.day_number and not _shop_step(p).is_empty():
		return MOVE_SHOP
	if _fair_turn(p):
		return FAIR
	if _school_day != Game.day_number and not _school_step(p).is_empty():
		return SCHOOL
	return IDs.I.STATUE if _statue_turn(p) else IDs.I.NONE


## Пора ли звать к шагу истории step (к сигналу — так же); day — когда звали в прошлый раз. Свой счёт у
## каждой части: на пролог все зовы могли уйти раньше, чем раскрылся первый цветок, — и к лапе в озере вести
## было бы некому.
static func _part_turn(step: Dictionary, day: int) -> bool:
	if step.is_empty():
		return false
	var calls: int = int(_knock_calls.get(story_part(step), 0))
	return calls == 0 or (day != Game.day_number and calls < KNOCK_TIMES)


static func _part_called(step: Dictionary) -> void:
	var part: String = story_part(step)
	_knock_calls[part] = int(_knock_calls.get(part, 0)) + 1


## К какой части истории ведёт шаг: названа ("part") или по заголовку карточки.
static func story_part(step: Dictionary) -> String:
	return String(step.get("part", step.get("title", "")))


static func _mend_turn(p) -> bool:
	if FarmBoard.dented(p).is_empty():
		_mend_calls = 0
		return false
	return _mend_day != Game.day_number and _mend_calls < MEND_TIMES


## Помятое тенями: к ближней к дому постройке. Их несколько — починил одну, минута карточки идёт заново и
## ведёт к следующей. {} — всё цело.
static func _mend_step(p) -> Dictionary:
	var broken: Array = FarmBoard.dented(p)
	if broken.is_empty():
		return {}
	var home: Vector2i = Game.base_mark_cell()
	var near = broken[0]
	for m in broken:
		if _steps(m.cell, home) < _steps(near.cell, home):
			near = m
	var item: int = MachineBase.machine_item_id(String(near.kind))
	return {"item": IDs.I.NONE, "text": "Почини после налёта", "title": "Налёт теней", "icon": item,   # i18n: таблица
			"at": World.cell_to_world(near.cell), "done": -broken.size(),
			"detail": "%s · %s" % [Tr.s(DB.item_name(item)), Tr.s(HUD.MEND_WITH)]}


static func _steps(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


## Приглашение уже ни к чему: на ярмарку вступили, на следующую ступень памятника рыбок нет.
static func _has_early(p, what: int) -> bool:
	return (what == FAIR or what == IDs.I.STATUE) and _has_place(p, what)


## Пора ли звать героя p к памятнику вне очереди: рыбок в STATUE_SPARE раз больше цены следующей ступени.
static func _statue_turn(p) -> bool:
	if _statue_day == Game.day_number or _statue_calls >= STATUE_TIMES or _has_place(p, IDs.I.STATUE) \
			or not DB.recipe_unlocked(DB.find_recipe_for(IDs.I.STATUE), p):
		return false
	var figure: CatStatue = _statue_of(p)
	var price: int = figure.next_price() if figure != null else CatStatue.price_of(1)
	return Game.wallet() >= price * STATUE_SPARE and not _first_step(p, IDs.I.STATUE).is_empty()


## Первый работник: место стоит, а не нанят никто. Игра ребёнка 25.12.2026: десять рабочих мест и семь
## копилок пусты четвёртый день — как нанять, знали только подсказки самих построек. Вечером, если ночью
## придут ниндзя, карточка зовёт к месту; ночью ведёт к ближайшему ниндзя, а расколдованный так далеко
## не остался бы — сначала к месту: ниндзя идёт за героем. {} — работник есть, места нет, ниндзя не ждём.
static func hire(p) -> Dictionary:
	if p == null or not is_instance_valid(p) or Game.creative or not (Game.is_night() or Game.is_dusk()) \
			or not Workers.waits_first(p):
		return {}
	var out: Dictionary = {"title": "Место ждёт работника", "icon": IDs.I.NINJA_STAR}   # i18n: таблица
	if Game.is_dusk():
		if not Game.ninjas_tonight():
			return {}
		if _hire_day != Game.day_number:
			if _hire_calls >= HIRE_TIMES:
				return {}
			_hire_day = Game.day_number
			_hire_calls += 1
		return out.merged({"text": "Жди ниндзя у рабочего места", "at": _open_place(p, p.global_position).global_position,   # i18n: таблица
				"detail": Tr.s("Ночью придут котики-ниндзя. Расколдуешь — котик останется работать")})
	var cat: NinjaCat = null
	var best: float = float(HIRE_NEAR * World.TILE)
	for n in p.get_tree().get_nodes_in_group("ninja"):
		var d: float = (n as Node2D).global_position.distance_to(p.global_position)
		if n is NinjaCat and (n as NinjaCat).alive and d < best:
			best = d
			cat = n
	if cat == null:
		return {}
	var place: Workplace = _open_place(p, cat.global_position)
	if place.global_position.distance_to(cat.global_position) > float(Balance.WORKER_HIRE_CELLS * World.TILE):
		return out.merged({"text": "Веди ниндзя к рабочему месту", "at": place.global_position,   # i18n: таблица
				"detail": Tr.s("Он идёт за тобой. Расколдуй его не дальше %d клеток от места") % Balance.WORKER_HIRE_CELLS})
	return out.merged({"text": "Расколдуй котика-ниндзя", "at": cat.global_position,   # i18n: таблица
			"detail": Tr.s("Отбей звёздочку или ударь дважды — котик останется работать")})


## Ближайшее к точке at свободное рабочее место героя (Workers.waits_first — оно есть).
static func _open_place(p, at: Vector2) -> Workplace:
	var best: Workplace = null
	for m in Workers.places():
		var w: Workplace = m
		if w.worker <= 0 and w.mine(p) and w.open_for_hire() and (best == null
				or w.global_position.distance_to(at) < best.global_position.distance_to(at)):
			best = w
	return best


static func _fair_called(p) -> void:
	var st: Dictionary = Farm.state(WormPets.uid_of(p))
	st["fair_cards"] = int(st["fair_cards"]) + 1
	st["fair_card_day"] = Game.day_number


## Шаг к доске склада стоит на месте KEEP_SEC секунд: предложить герою p следующую постройку
## хозяйства, которой у него ещё нет (START). Как card; {} — карточка остаётся складу.
static func first(p) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or Game.creative:
		return {}
	# Доска склада уже сделана — остаётся поставить.
	if p.inv.count_of(IDs.I.STORAGE) > 0:
		_offer = IDs.I.NONE
		return {}
	# Брёвна и медь нужны и удочке, и складу: пока карточка ведёт к удочке, их прибавка — её шаг,
	# а не повод звать назад.
	if _offer == IDs.I.NONE:
		if not _stands(_store_wait, _gathered(p, IDs.I.STORAGE)):
			return {}
		_offer = _pick(p)
		_offer_wait.clear()
	var step: Dictionary = _offer_step(p)
	if step.is_empty():
		_store_wait.clear()
		_stands(_store_wait, _gathered(p, IDs.I.STORAGE))
	return step


## Шаг к предложенной постройке. {} — поставил или не заинтересовало: карточка возвращается к своему
## делу, а в следующий раз предложит другую.
static func _offer_step(p) -> Dictionary:
	var step: Dictionary = {}
	if _offer != IDs.I.NONE and not _has_place(p, _offer):
		step = _first_step(p, _offer)
	if step.is_empty() or _stands(_offer_wait, int(step["done"])):
		if _offer != IDs.I.NONE:
			_offer_turn = START.find(_offer) + 1
		_offer = IDs.I.NONE
		return {}
	return step


## Склад начат, карточка ведёт к делу what (груз такого-то рейса, поручения), сделано в нём done.
## Нанятый работник стоит без сундука или копилки — хозяйство сразу: его только что позвали. Остальное
## — когда дело стоит KEEP_SEC секунд: один шаг начатого хозяйства или следующая постройка, на столько
## же, и снова дело. {} — карточка остаётся делу.
static func beside(p, what: String, done: int) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or Game.creative:
		return {}
	if what != _side_what:
		_side_what = what
		_side_reset()
	var hired: Dictionary = card(p, "", true)
	if not hired.is_empty():
		return hired
	if not _side:
		if not _stands(_side_wait, done):
			return {}
		_side = true
		_side_key = ""
		_offer = IDs.I.NONE
	var step: Dictionary = {}
	if _offer == IDs.I.NONE:
		step = card(p, _side_key)
		if not step.is_empty():
			_side_key = String(step["need_key"])
		elif _side_key == "":
			_offer = _pick(p)
			_offer_wait.clear()
	if _offer != IDs.I.NONE:
		step = _offer_step(p)
	if step.is_empty():
		_side_reset()
		_stands(_side_wait, done)
	return step


## Что предложить: по кругу START с места _offer_turn — первое, чего у героя нет, что он уже умеет
## делать и для чего есть дорога (NONE — нечего). Рецепт удочки открывает медный слиток, а к нему
## карточка ведёт сама; рецепт прилавка — первое поручение жителя, и карточка ведёт к нему (_meet).
static func _pick(p) -> int:
	for i in START.size():
		var item: int = START[(_offer_turn + i) % START.size()]
		if item == SCHEME:
			if SchemeGoal.pick(p):
				return item
			continue
		if item >= 0 and item != IDs.I.WORK_ROD and item != IDs.I.STALL \
				and not DB.recipe_unlocked(DB.find_recipe_for(item), p):
			continue
		if item == FAIR and not _fair_turn(p):
			continue
		if not _has_place(p, item) and not _first_step(p, item).is_empty():
			if item == FAIR:
				_fair_called(p)
			return item
	return IDs.I.NONE


## Стоит ли у героя p такая постройка (сколько угодно — хватит одной).
static func _has_place(p, item: int) -> bool:
	match item:
		CAMP_TERMINAL, RUIN_TERMINAL:
			return _terminal(item).x < 0
		FAIR:
			return not _fair_calls(p)
		IDs.I.STALL:
			return not (FarmBoard.own(p)["stalls"] as Array).is_empty()
		IDs.I.MAIL_PAD:
			return not (FarmBoard.own(p)["mails"] as Array).is_empty()
		IDs.I.STATUE:
			# Кошелёк — в профиле, поэтому зовём только героя этого экрана. Не хватает рыбок — и не зовём.
			var figure: CatStatue = _statue_of(p)
			if not WormPets.is_local(p) or (figure != null and figure.level >= CatStatue.max_level()):
				return true
			return Game.wallet() < (figure.next_price() if figure != null else CatStatue.price_of(1))
	return Workers.places().any(func(m) -> bool:
		return int(FarmBoard.KIND_ITEMS.get(m.kind, IDs.I.NONE)) == item and m.mine(p))


## Свой памятник, который ещё можно перелить; все радужные — радужный (null — своего нет).
static func _statue_of(p) -> CatStatue:
	var best: CatStatue = null
	for m in p.get_tree().get_nodes_in_group(CatStatue.GROUP):
		var figure: CatStatue = m as CatStatue
		if figure == null or not figure.mine(p):
			continue
		if best == null or best.level >= CatStatue.max_level():
			best = figure
	return best


## Постройка item по шагам: сырьё → сделать → поставить на место.
static func _first_step(p, item: int) -> Dictionary:
	if item == SCHEME:
		return SchemeGoal.offer(p)
	if item == CAMP_TERMINAL or item == RUIN_TERMINAL:
		return _read_step(item)
	if item == SCHOOL:
		return _school_step(p)
	if item == MEND:
		return _mend_step(p)
	if item == MOVE_SHOP:
		return _shop_step(p)
	if item == KNOCK:
		return Game.knock.step(p, _tired)
	if item == SIGNAL:
		return RollCall.call_card()
	if item == LETTER:
		return LetterGoal.step(p)
	if item == FAIR:
		return {"item": IDs.I.NONE, "text": "Соседи зовут на ярмарку", "title": "Ярмарка соседей", "icon": IDs.I.FISH_PAIL,   # i18n: таблица
				"at": Vector2.INF, "done": 0, "board": "fair",
				"detail": "%s · %s" % [Tr.s("Нажми на карточку"), Tr.s("Кто больше рыбок за смену — ты или соседи? Вступают насовсем.")]}
	if item == IDs.I.STALL and not DB.recipe_unlocked(DB.find_recipe_for(item), p):
		return _meet()
	var figure: CatStatue = _statue_of(p) if item == IDs.I.STATUE else null
	if figure != null:
		return {"item": IDs.I.NONE, "text": CAST[mini(figure.level, CAST.size() - 1)], "title": "Памятник тебе", "icon": item,   # i18n: таблица
				"at": figure.global_position, "done": GOT + 1 + figure.level,
				"detail": Tr.s("Стоит %d, а в кошельке у тебя %d. Снимешь — рыбки вернутся") % [figure.next_price(), Game.wallet()]}
	var out: Dictionary = {"item": item, "icon": item, "title": "Хозяйство"}   # i18n: таблица
	if item == IDs.I.STATUE:
		out["title"] = "Рыбок хватает на памятник"   # i18n: таблица
	var at: Vector2 = World.cell_to_world(Game.base_mark_cell())
	if item == IDs.I.WORK_ROD:
		# Озёра знает хост: клиенту удочку не предлагаем.
		var lake: Vector2i = _fish_lake(Game.base_mark_cell()) if Net.is_authority() else Vector2i(-1, -1)
		if lake.x < 0:
			return {}
		at = World.cell_to_world(lake)
	elif item == IDs.I.WORK_BASKET:
		var tree: Plant = _fruit_tree()
		if tree == null:
			return {}
		at = tree.reach_point()
	if p.inv.count_of(item) > 0:
		return out.merged({"text": PUT[item], "at": at, "done": GOT, "detail": ItemNotes.about(item)})
	var lost: Dictionary = _lost(p, item)
	if not lost.is_empty():
		return out.merged(lost).merged({"done": GOT})
	var step: Dictionary = _make(p, item)
	return out.merged(step, true) if not step.is_empty() else {}


## Рыбок в копилках хватает на первую звезду и на рассвет — «Научи работника»: тап по карточке открывает
## доску на этой строке. {} — рыбок мало, учить некого или кто-то уже учён: дорогу хозяин знает.
static func _school_step(p) -> Dictionary:
	var mine: Array = FarmBoard.own(p)["places"]
	var w: Workplace = Workers.pupil(mine)
	if w == null or mine.any(func(m) -> bool: return (m as Workplace).skill > 0):
		return {}
	var price: int = Workers.school_price(w)
	if FishPail.treasury(w.owner_uid) < price + Workers.wages(w.owner_uid):
		return {}
	# TRANSLATORS: «Лапка станет быстрее: 8 рыбок из копилок»
	var gain: String = Tr.s("%s станет быстрее: %d %s из копилок") % [w.worker_name(), price, Tr.n(price, ["рыбка", "рыбки", "рыбок"])]
	return {"item": IDs.I.NONE, "text": "Научи работника", "title": "Рыбок хватает на учёбу", "icon": IDs.I.FISH_PAIL,   # i18n: таблица
			"at": Vector2.INF, "done": 0, "board": "teach", "detail": "%s · %s" % [Tr.s("Нажми на карточку"), gain]}


## Прилавок далеко от урожая: снять его и поставить у ящика. Снял — минута начинается заново: карточка
## ведёт поставить. {} — прилавок урожай видит или его нет.
static func _shop_step(p) -> Dictionary:
	var out: Dictionary = {"item": IDs.I.NONE, "title": "Прилавок не видит урожай", "icon": IDs.I.STALL, "done": 0}   # i18n: таблица
	var shops: Array = (FarmBoard.own(p)["stalls"] as Array).filter(func(m) -> bool: return m.why != Stall.Why.SPARE)
	if not shops.is_empty():
		var shop: Stall = shops[0]
		var box: Chest = shop.far_harvest()
		_shop_taken = false
		if box == null:
			_shop_at = Vector2.INF
			return {}
		_shop_at = box.global_position
		var away: int = Stall.cells_to(shop.cell, box.cell)
		return out.merged({"text": "Сними прилавок", "at": shop.global_position,   # i18n: таблица
				"detail": Tr.s("До урожая %d %s, а прилавок достаёт на %d. Перенеси его к ящику") % [
						away, Tr.n(away, ["клетка", "клетки", "клеток"]), Balance.WORK_CHEST_CELLS]})
	if _early != MOVE_SHOP or _shop_at == Vector2.INF or p.inv.count_of(IDs.I.STALL) <= 0:
		return {}
	if not _shop_taken:
		_shop_taken = true
		_early_from = Game.game_time
	return out.merged({"text": "Поставь прилавок у урожая", "at": _shop_at, "done": 1,   # i18n: таблица
			"detail": Tr.s("Не дальше %d клеток от ящика — и покупатели спросят плоды") % Balance.WORK_CHEST_CELLS})


## Можно ли звать героя p на ярмарку: в неё вступают по желанию (Rule.OPEN), двор за прошлую смену сам
## принёс, сколько нужно (как у строки NeighborFair.invite_line), а хозяин ещё не вошёл. Дворы и книгу
## рыбок знает хост: у клиента сети карточка молчит.
static func _fair_calls(p) -> bool:
	if not Net.is_authority() or not Game.fair.available() or Game.fair_rule != Game.NeighborFair.Rule.OPEN:
		return false
	var uid: int = WormPets.uid_of(p)
	return uid >= 0 and Game.farm.has(uid) and not Game.fair.takes_part(uid) \
			and Farm.led_income(Farm.ledger_of(p), "was") >= Game.NeighborFair.FOCUS_MIN


static func _fair_turn(p) -> bool:
	if not _fair_calls(p):
		return false
	var st: Dictionary = Farm.state(WormPets.uid_of(p))
	return int(st["fair_cards"]) < FAIR_TIMES and int(st["fair_card_day"]) != Game.day_number


## Журнал с карточки открыли: приглашение прочитано, больше не зовём — решение за хозяином.
static func fair_opened(p) -> void:
	if not Net.is_authority():
		return
	Farm.state(WormPets.uid_of(p))["fair_cards"] = FAIR_TIMES
	if _offer == FAIR:
		_offer_turn = START.find(FAIR) + 1
		_offer = IDs.I.NONE
	if _early == FAIR:
		_early = IDs.I.NONE
		_early_from = -1.0


## Рецепт прилавка закрыт, пока жителям никто не помог, а сказать об этом было некому: в записи игры
## ребёнка 23.12.2026 первый разговор с жителем — на сорок третьей минуте, прилавок — на сорок
## четвёртой. {} — карточка и так о поручениях (маршрут в новый мир) или жителей нет.
static func _meet() -> Dictionary:
	if _side_what.begins_with("village|") or Game.voyage == null:
		return {}
	var step: Dictionary = Game.voyage.meet_card()
	return step if step.is_empty() else {"item": IDs.I.NONE}.merged(step)


## Непрочитанный терминал для места очереди item, ближайший к базе: из лагеря или из руины не глубже
## WORM_DEPTH — ниже ждёт червь, туда новичка не зовём. Руины — когда лагерные прочитаны. (-1, -1) —
## такого нет, или все чертежи уже выданы.
static func _terminal(item: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	if Game.next_blueprint_name() == "":
		return best
	var base: Vector2i = Game.base_mark_cell()
	for cell: Vector2i in World.terminals:
		var camp: bool = int(World.terminal_chapters.get(cell, Lore.BASE_TERMINALS)) < Lore.BASE_TERMINALS
		if camp and item == RUIN_TERMINAL:
			return Vector2i(-1, -1)
		if camp != (item == CAMP_TERMINAL) or (not camp and _depth(cell) > Balance.WORM_DEPTH):
			continue
		if best.x < 0 or cell.distance_squared_to(base) < best.distance_squared_to(base):
			best = cell
	return best


static func _depth(cell: Vector2i) -> int:
	return cell.y - int(World.surface[clampi(cell.x, 0, World.surface.size() - 1)])


## «Прочитай терминал»: какой чертёж он даст — их выдают по порядку, какой терминал ни найди.
## Прочитал — "done" вырос, у следующего терминала свои пять минут.
static func _read_step(item: int) -> Dictionary:
	var cell: Vector2i = _terminal(item)
	if cell.x < 0:
		return {}
	var id: int = IDs.I.id_of(Game.next_blueprint_name())
	var detail: String = Tr.s("Чертёж «%s» и подарок") % Tr.s(DB.item_name(id))
	if item == RUIN_TERMINAL:
		detail = "%s · %s" % [Tr.s("Руина, глубина %d") % _depth(cell), detail]
	return {"item": IDs.I.NONE, "text": "Прочитай терминал", "title": "Терминал хранит чертёж", "icon": id,   # i18n: таблица
			"at": World.cell_to_world(cell), "done": Game.tasks_done, "detail": detail}


## Ближайшее к базе плодовое дерево: у него корзине и место (null — плодов в краю нет).
static func _fruit_tree() -> Plant:
	var base: Vector2 = World.cell_to_world(Game.base_mark_cell())
	var best: Plant = null
	for plant: Plant in World.plants:
		if not is_instance_valid(plant) or not plant.grown():
			continue
		var kind: Dictionary = Plant.info(plant.kind)
		if int(kind["logs"]) == 0 or int(kind["item"]) <= 0:
			continue
		if best == null or plant.global_position.distance_squared_to(base) < best.global_position.distance_squared_to(base):
			best = plant
	return best


## Стоит ли дело на месте уже KEEP_SEC секунд игры. wait помнит лучший счёт, а не последний: строитель
## то рубит, то тратит те же брёвна — это не шаг вперёд.
static func _stands(wait: Array, done: int) -> bool:
	if wait.is_empty() or done > int(wait[1]) or Game.game_time < float(wait[0]):
		wait.assign([Game.game_time, done])
		return false
	return Game.game_time - float(wait[0]) >= KEEP_SEC


## Сколько собрано на вещь item: сама вещь в рюкзаке — GOT, иначе брёвна, слитки и руда рецепта.
static func _gathered(p, item: int) -> int:
	if p.inv.count_of(item) > 0:
		return GOT
	var inputs: Dictionary = DB.find_recipe_for(item).get("in", {})
	var done: int = 0
	for id in inputs:
		var want: int = int(inputs[id])
		var have: int = mini(p.inv.count_of(int(id)), want)
		if not INGOTS.has(id):
			done += have
			continue
		# Слиток дороже своей руды на единицу: переплавил — тоже шаг вперёд.
		var ore_id: int = INGOTS[id][0]
		var per: int = _ore_per(int(id), ore_id)
		done += have * (per + 1) + mini(p.inv.count_of(ore_id), (want - have) * per)
	return done


static func _ore_per(ingot: int, ore_id: int) -> int:
	return maxi(1, int((DB.find_recipe_for(ingot).get("in", {}) as Dictionary).get(ore_id, 2)))


## Карточка героя p — как у Voyage.card, и ещё "item": какую вещь копим (сундук, копилка, ведро или
## удочка; IDs.I.NONE — шаг не о вещи). {} — хозяйству хватает всего, или карточка уже показывала
## этот шаг KEEP_SEC секунд. only — спросить лишь об этом шаге ("need_key" прошлой карточки), hired —
## лишь о том, без чего стоит нанятый работник.
static func card(p, only: String = "", hired: bool = false) -> Dictionary:
	if p == null or not is_instance_valid(p) or p.get("inv") == null or Game.creative:
		return {}
	var needs: Array = _needs(p)
	# Сундук поставлен (или место снято): понадобится снова — это новый шаг, со своим временем.
	var keys: Array = needs.map(_key)
	for key in _shown.keys():
		if not keys.has(key):
			_shown.erase(key)
	# Просьба, которая уже простояла своё время, не возвращается ради другой вещи: и на сундук, и на
	# копилку нужна одна и та же медная руда.
	var stale: Array = []
	for need in needs:
		if (only != "" and _key(need) != only) or (hired and not need["hired"]):
			continue
		var c: Dictionary = _step(p, need)
		if c.is_empty() or stale.has(c["text"]):
			continue
		if _fresh(need, int(c["done"])):
			c["need_key"] = _key(need)
			return c
		stale.append(c["text"])
	return {}


## Чего не хватает хозяйству героя: [{"item", "kind", "cell", "hired"}] — сначала места с работником (он
## стоит без дела), потом копилка (платить нечем), потом места, которые работника ещё ждут. Пустому
## пруду у удочки не хватает мальков: "item" — ведро с рыбкой, ещё "rod" — сама удочка.
static func _needs(p) -> Array:
	var busy: Array = []
	var free: Array = []
	var hired: Workplace = null
	var ponds: Dictionary = {}
	for m in Workers.places():
		var w: Workplace = m
		if not w.mine(p):
			continue
		if hired == null and w.worker > 0:
			hired = w
		# Сундук с замочком рядом — другое дело: его надо открыть, а не ставить второй.
		if CHEST_PUT.has(w.kind) and w.linked_chest() == null and not Workplace.stash_near(w.cell):
			(busy if w.worker > 0 else free).append({"item": IDs.I.CHEST, "kind": w.kind, "cell": w.cell})
		elif w is WorkRod and _empty_pond(p, w as WorkRod) and not ponds.has((w as WorkRod).pond_anchor):
			ponds[(w as WorkRod).pond_anchor] = true   # две удочки у одного пруда — дело одно
			(busy if w.worker > 0 else free).append({"item": IDs.I.BUCKET_FISH, "kind": w.kind, "cell": w.cell, "rod": w})
	if hired != null and not Workers.pails().any(func(pail) -> bool: return pail.mine(p)):
		busy.append({"item": IDs.I.FISH_PAIL, "kind": hired.kind, "cell": hired.cell})
	for need in busy:
		need["hired"] = true
	for need in free:
		need["hired"] = false
	return busy + free


## Пруд у удочки r ждёт мальков: воды хватает, а рыбы нет. Дикое озеро не в счёт — его не заселяют.
## Одна рыбка: если карточка уже вела к этому пруду, ведёт и ко второй; просто выловленный до
## последней пруд она не трогает. Запас водоёмов знает хост — клиенту карточка о пруде молчит.
static func _empty_pond(p, r: WorkRod) -> bool:
	if not Net.is_authority() or r.water == Vector2i.ZERO or r.fish_cap <= 0 or r.fish_n >= int(Balance.FISH_MIN):
		return false
	if r.fish_n >= 1 and not _shown.has(_key({"cell": r.cell, "item": IDs.I.BUCKET_FISH})):
		return false
	if Fishery.lake_index(r.cell + r.water) >= 0:
		return false
	return not NetLapse.pond_locked(_record(r.pond_anchor), WormPets.uid_of(p))


## Запись водоёма с якорем anchor как есть, без заливки по клеткам ({} — нет: пустой пруд).
static func _record(anchor: Vector2i) -> Dictionary:
	for e in Game.waters:
		if e["cell"] == anchor:
			return e
	return {}


## Следующее действие ради вещи need["item"] по рюкзаку героя. "done" — сколько уже сделано: растёт —
## дело идёт.
static func _step(p, need: Dictionary) -> Dictionary:
	var item: int = need["item"]
	if item == IDs.I.BUCKET_FISH:
		return _pond_step(p, need["rod"])
	var chest: bool = item == IDs.I.CHEST
	var out: Dictionary = {"item": item, "icon": item,
			"title": CHEST_TITLES[need["kind"]] if chest else "Работники ждут копилку"}   # i18n: таблица
	if p.inv.count_of(item) > 0:
		return out.merged({"text": CHEST_PUT[need["kind"]] if chest else "Поставь копилку у работника",   # i18n: таблица
				"at": World.cell_to_world(need["cell"]), "done": 1000,
				"detail": Tr.s("Сундук — не дальше %d клеток от места работы") % Balance.WORK_CHEST_CELLS if chest
				else Tr.s("Поставь копилку рядом с местом работы и положи рыбки")})
	var lost: Dictionary = _lost(p, item)
	if not lost.is_empty():
		return out.merged(lost).merged({"done": 900})
	var step: Dictionary = _make(p, item)
	return out.merged(step, true) if not step.is_empty() else {}


## Дорога к малькам для пруда у удочки r: ведро → вода из озера → свободная удочка у озера → рыбка в
## ведре → выпустить; двух мальков хватит (Balance.FISH_MIN). {} — рыбы взять негде.
static func _pond_step(p, r: WorkRod) -> Dictionary:
	var pond: Vector2i = r.cell + r.water
	var out: Dictionary = {"item": IDs.I.NONE, "icon": IDs.I.BUCKET_FISH, "title": "Пруд ждёт мальков"}   # i18n: таблица
	var done: int = r.fish_n * FRY_IN_POND
	var fry: Dictionary = {"have": r.fish_n, "need": int(Balance.FISH_MIN)}
	if p.inv.count_of(IDs.I.BUCKET_FISH) > 0:
		return out.merged(fry).merged({"text": "Выпусти рыбку в пруд", "at": World.cell_to_world(pond),   # i18n: таблица
				"done": done + FRY_READY, "detail": Tr.s("Двух хватит — дальше рыба разведётся сама")})
	# Рыбки в копилке или в кошельке — ведро и озеро ни к чему: E у удочки выпускает двух.
	if r.fish_n < 1 and r.stock_from(p) != "":
		return out.merged(fry).merged({"text": "Выпусти двух рыбок у удочки", "at": World.cell_to_world(r.cell),   # i18n: таблица
				"done": done + FRY_READY, "detail": Tr.s("Двух хватит — дальше рыба разведётся сама")})
	var rod: WorkRod = _free_rod(p, r)
	var lake: Vector2i = _fish_lake(pond)
	if rod == null and lake.x < 0:
		return {}
	var shore: Vector2 = World.cell_to_world(rod.cell if rod != null else lake)
	# Полный рюкзак: ведро или удочка упали под ноги.
	for id: int in [IDs.I.BUCKET_FISH, IDs.I.BUCKET_WATER, IDs.I.BUCKET, IDs.I.WORK_ROD]:
		var known: bool = id == IDs.I.WORK_ROD and rod != null
		if known or p.inv.count_of(id) > 0:
			continue
		var lost: Dictionary = _lost(p, id)
		if not lost.is_empty():
			return out.merged(lost).merged({"icon": id, "done": done}, true)
	if p.inv.count_of(IDs.I.BUCKET_WATER) > 0:
		if rod != null:
			return out.merged(fry).merged({"text": "Поймай рыбку в ведро", "at": shore,   # i18n: таблица
					"done": done + WATER_READY + ROD_STANDS, "detail": Tr.s("Ведро воды — в лапу, потом закинь удочку")})
		if p.inv.count_of(IDs.I.WORK_ROD) > 0:
			return out.merged({"text": "Поставь удочку у озера", "icon": IDs.I.WORK_ROD, "at": shore,   # i18n: таблица
					"done": done + WATER_READY + ROD_READY, "detail": Tr.s("Там есть рыба — поймай двух для своего пруда")}, true)
		return _pond_make(p, IDs.I.WORK_ROD, out, done + WATER_READY)
	if p.inv.count_of(IDs.I.BUCKET) > 0:
		return out.merged({"text": "Зачерпни ведро воды", "icon": IDs.I.BUCKET_WATER, "at": shore,   # i18n: таблица
				"done": done + BUCKET_READY, "detail": Tr.s("В ведре с водой рыбка доедет до пруда")}, true)
	return _pond_make(p, IDs.I.BUCKET, out, done)


## Шаг к ведру или удочке для пруда: сделанного раньше — done.
static func _pond_make(p, item: int, out: Dictionary, done: int) -> Dictionary:
	var step: Dictionary = _make(p, item)
	if step.is_empty():
		return {}
	step["done"] = int(step["done"]) + done
	return out.merged({"item": item, "icon": item}, true).merged(step, true)


## Своя свободная удочка у другой воды, где клюёт, — ближайшая к пруду (null — нет).
static func _free_rod(p, pond_rod: WorkRod) -> WorkRod:
	var best: WorkRod = null
	for m in Workers.places():
		var r: WorkRod = m as WorkRod
		if r == null or r.worker > 0 or not r.mine(p) or r.pond_anchor == pond_rod.pond_anchor \
				or r.fish_n < int(Balance.FISH_MIN) or NetLapse.pond_locked(_record(r.pond_anchor), WormPets.uid_of(p)):
			continue
		if best == null or r.cell.distance_squared_to(pond_rod.cell) < best.cell.distance_squared_to(pond_rod.cell):
			best = r
	return best


## Ближайшее к клетке from дикое озеро, где клюёт (лужа двора — тоже): клетка у его воды; (−1, −1) — нет.
static func _fish_lake(from: Vector2i) -> Vector2i:
	Fishery.ensure()
	var best: Vector2i = Vector2i(-1, -1)
	for e in Game.waters:
		var c: Vector2i = e["cell"]
		if int(e["wild"]) < 0 or not Fishery.bites(e):
			continue
		if best.x < 0 or c.distance_squared_to(from) < best.distance_squared_to(from):
			best = c
	return best


## Рюкзак полон — сделанное падает под ноги: забрать его, а не плавить на второе ({} — не лежит).
static func _lost(p, item: int) -> Dictionary:
	return pick_up(p, ItemEntity.near(p, item, GROUND_CELLS))


## Вещь lost лежит на земле: подобрать её, а рюкзак полон — сначала освободить место. why — зачем она,
## если это не «готовое» из печи или верстака.
static func pick_up(p, lost: ItemEntity, why: String = "") -> Dictionary:
	if lost == null:
		return {}
	if not p.inv.is_full():
		return {"text": "Подбери вещь с земли", "at": lost.global_position,   # i18n: таблица
				"detail": why if why != "" else Tr.s("Готовое лежит на земле — забери его")}
	# Сундука у новичка в рейсе ещё нет, складывать некуда — сказать, как бросить лишнее.
	return {"text": "Освободи место в рюкзаке", "at": lost.global_position,   # i18n: таблица
			"detail": Tr.s("Нужное лежит на земле · лишнее возьми в рюкзаке и жми «бросить»") if UI.touch_on
			else Tr.s("Нужное лежит на земле · лишнее возьми в рюкзаке и жми Q")}


## Карточка card зовёт добывать, а добытое в рюкзак не влезло и лежит рядом: сказать о нём. «Снег»,
## сид 777 (#1516): кристалл для последнего поручения лежал под лапами, а карточка звала дальше —
## «Жила уже видна — иди по стрелке»; поручение стояло на 0/3.
static func gather_or_free(p, card: Dictionary) -> Dictionary:
	var item: int = int(card.get("icon", IDs.I.NONE))
	if p == null or not is_instance_valid(p) or not p.inv.is_full():
		return card
	for i in p.inv.open:
		var s: ItemStack = p.inv.get_slot(i)
		if s.id == item and s.count < DB.item_max_stack(item):
			return card   # влезет в начатую стопку
	return card.merged(_lost(p, item), true)


## Предмет item (не хватает left штук) лежит в своём сундуке — взять его, а не добывать заново.
## {} — не лежит. Счёт have/need дописывает тот, кто спросил.
static func from_chest(item: int, left: int) -> Dictionary:
	var box: Chest = Game.voyage.own_chest(item, left)
	if box == null:
		return {}
	return {"text": "%s · %s" % [Tr.s("Возьми из сундука"), Tr.s(DB.item_name(item))], "icon": item,
			"at": World.cell_to_world(box.cell), "detail": Tr.s("Лежит в твоём сундуке: %d") % Voyage._in_box(box, item)}


## Шаг к вещи item, которой в рюкзаке нет: она или её сырьё в своём сундуке — взять; иначе брёвна →
## руда → слиток → «сделай». {} — рецепт закрыт или сменился. "done" — сколько сырья уже собрано.
static func _make(p, item: int) -> Dictionary:
	var stored: Dictionary = from_chest(item, 1)
	if not stored.is_empty():
		return stored.merged({"done": IN_CHEST})
	var inputs: Dictionary = DB.find_recipe_for(item).get("in", {})
	var step: Dictionary = {}
	for id in inputs:
		var want: int = int(inputs[id])
		var have: int = p.inv.count_of(int(id))
		if have < want and step.is_empty():
			step = from_chest(int(id), want - have)
			if not step.is_empty():
				step.merge({"have": have, "need": want})
				continue
		if int(id) == IDs.I.LOG:
			if have < want and step.is_empty():
				var tree: Plant = Game.voyage._nearest_log_plant(p.global_position)
				step = {"text": "Собери брёвна", "have": have, "need": want, "icon": IDs.I.LOG,   # i18n: таблица
						"at": tree.reach_point() if tree != null else Vector2.INF, "detail": ItemNotes.said(String(MAKE[item][1]))}
			continue
		if int(id) == IDs.I.STONE:
			if have < want and step.is_empty():
				step = {"text": "Накопай камня", "have": have, "need": want, "icon": IDs.I.STONE,   # i18n: таблица
						"at": Vector2.INF, "detail": ItemNotes.said(String(MAKE[item][1]))}
			continue
		if int(id) == IDs.I.FLOWER:
			if have < want and step.is_empty():
				var bush: Plant = Game.voyage._nearest_source_plant(IDs.I.FLOWER)
				if bush == null:
					return {}   # цветов в краю сейчас нет — и звать некуда
				step = {"text": "Собери цветы", "have": have, "need": want, "icon": IDs.I.FLOWER,   # i18n: таблица
						"at": bush.reach_point(), "detail": ItemNotes.said(String(MAKE[item][1]))}
			continue
		if not INGOTS.has(id):
			return {}   # рецепт сменился: шаги к новому сырью ещё не описаны
		var ore_id: int = INGOTS[id][0]
		var per: int = _ore_per(int(id), ore_id)
		var ore: int = p.inv.count_of(ore_id)
		var ore_need: int = maxi(0, want - have) * per
		if have >= want or not step.is_empty():
			continue
		if ore < per:
			step = from_chest(ore_id, ore_need - ore)
			if not step.is_empty():
				step.merge({"have": ore, "need": ore_need})
				continue
			step = {"text": INGOTS[id][1], "have": ore, "need": ore_need, "icon": ore_id,
					"at": OreGoal.aim_at(p, ore_id),
					"detail": ItemNotes.said(String(MAKE[item][1]))}
			# Жилу ещё не видели — важнее, на какой она глубине.
			if OreGoal.seen_at(p, ore_id) == Vector2.INF:
				step["detail"] = Tr.cap(OreGoal.words(p, ore_id))
		else:
			step = {"text": INGOTS[id][2], "have": have, "need": want, "icon": int(id),
					"detail": Tr.s("Открой рецепт на карточке")}
	if step.is_empty():
		if not DB.recipe_unlocked(DB.find_recipe_for(item), p):
			return {}
		step = {"text": MAKE[item][0], "detail": Tr.s("Открой рецепт на карточке")}
	step["done"] = _gathered(p, item)
	return step


static func _key(need: Dictionary) -> String:
	return "%s|%d" % [need["cell"], need["item"]]


## Держать ли шаг на карточке: он стоит на месте меньше KEEP_SEC секунд игры.
static func _fresh(need: Dictionary, done: int) -> bool:
	var key: String = _key(need)
	var was: Array = _shown.get(key, [])
	if was.is_empty() or done > int(was[1]) or Game.game_time < float(was[0]):
		_shown[key] = [Game.game_time, done]
		return true
	was[1] = done   # слитки ушли на другое: новая руда после этого — снова шаг вперёд
	return Game.game_time - float(was[0]) < KEEP_SEC
