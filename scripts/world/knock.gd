class_name Knock
extends RefCounted
## «Кто стучит?» — пролог сквозной истории (docs/home-yard.md, «Кто стучит?»; ADR-039).
##
## В первые сумерки колокольчик двора (YardBell) звонит сам: два раза коротко, один длинно. Это
## позывной «Я здесь, отзовись!» из дневника Первой семёрки (Lore, глава «Звоночки»). Ответил —
## снизу повторяют твой ритм, какой бы он ни был: там слушают и учатся, а своё пока говорить не умеют
## (так будет до переклички — ADR-039, глава 4). У каждого жителя Мурграда своя версия, кто это. Утром
## под колокольчиком ждёт росток света: подарок снизу и дорога к первому цветку (LightBud), а за ним — к
## лапе из озера (ADR-038). Кто стучит, пролог не говорит: игрок узнает сам, по следам Семёрки.
##
## Здесь — правила, слова и шаги карточки «Сейчас» (их спрашивает FarmGoal.early). Звон, огни
## гирлянд и свет под землёй — KnockFx, росток под колокольчиком рисует YardBell. Состояние одно на
## мир: Game.knock, в сохранении раздел "knock"; файла без него пролог просто ещё не начинался.
##
## Никто не торопит: ответить можно в любой день и час, три вечера колокольчик зовёт словами, а
## дальше только звенит; вернулся в мир на другой день — позовёт словами ещё раз. Награда одна — сам
## росток (по рецепту он стоит двух цветков и фонаря).
##
## Но и мимо зов не проходит. В записях ребёнка 26.12.2026 стук прозвучал в двух мирах, и ни разу никто не
## ответил: два вечера из трёх он отходил от компьютера, а в другом мире жил в сотне клеток от двора и
## вечером чинил забор от ниндзя. Поэтому стук ждёт до рассвета, пока котик не поднимется из шахты, а игрок
## не вернётся к игре; днём, когда ходить не страшно, карточка раз в день зовёт к колокольчику (step); а
## далеко от двора зов видно и слышно прямо под лапами (KnockFx).
##
## Что значит «две короткие, одна длинная», написала в дневнике Первая семёрка, и терминал с этой главой
## стоит у лагеря (diary_cell). В тех же записях ни один такой терминал не прочитан: пролог к дневнику не
## вёл. Поэтому с первого стука над терминалом прыгает конверт — в том же ритме, — а когда снизу ответили,
## Пушок и карточка зовут прочитать. Глава раскрывается прямо над терминалом (LetterMarks).
##
## По сети пролог один на всех: считает хост, а каждый видит и слышит его у себя (show). Отвечает и
## берёт подарок любой котик, росток достаётся каждому, кто сейчас в игре. Состояние вошедшему приносит
## снимок мира, дальше — событие NetCodec.Fx.KNOCK: протокол и сохранение прежние.

## QUIET — ещё не стучали; CALLED — стучат и ждут ответа; ANSWERED — ответил, ждём утра;
## GIFT — росток под колокольчиком; DONE — росток у котика.
enum St { QUIET, CALLED, ANSWERED, GIFT, DONE }
## Что показать каждому (show). STATE — только состояние; FIRST и AGAIN — колокольчик звонит сам и зовёт
## словами, RING — молча, SOFT — тихо; ANSWER — первый ответ, PHRASE — новая фраза, TAP — ещё удар в ту
## же; DAY — днём внизу спят; WAITS — утром под колокольчиком что-то светится; ROLL — сигнал ушёл, идёт
## перекличка (RollCall, глава 4), SING — и в конце её котёнок поёт сам: имя едет в точке события; LAMP —
## снизу отвечают лампе в точке события (lamp_called). Только дописывать в конец.
enum Show { STATE, FIRST, AGAIN, RING, SOFT, ANSWER, PHRASE, TAP, DAY, WAITS, ROLL, SING, LAMP }
## Байт события: биты 0–2 — состояние, 3–6 — Show, 7 — свою версию уже рассказала Бабушка (для карточки).
const SHOW_SHIFT: int = 3
const ELDER_BIT: int = 128

## Столько вечеров зовём словами и карточкой.
const CALLS: int = 3
## Котик глубже стольких клеток под травой колокольчика не слышит: стук подождёт.
const DEEP: int = 6
## Глава дневника про этот стук — «Звоночки» (Lore.CHAPTERS); её терминал стоит в лагере.
const DIARY: int = 1
## Горелка дальше стольких клеток от ростка — чужая этому делу (как у ядра, ArcGoal.NEAR).
const NEAR: int = 8
## Сколько угля просим для начала. Всё, чего не хватает до цветка, — когда росток уже потянулся к лучу.
const FIRST_COAL: int = 3
const TICK: float = 0.5
## Лампу, которая позвала (lamp_called), снизу видят не дальше стольких клеток от котика: он тоже должен
## увидеть ответ. Замолчала она дольше чем на LAMP_GAP секунд — следующему зову ответят сразу.
const LAMP_NEAR: int = 34
const LAMP_GAP: float = 5.0
## К телескопу (_meet_step) зовём под вечер: огоньки семёрки видно только ночью. За столько секунд до неё, чтобы
## после минуты ожидания (FarmGoal.EARLY_WAIT) осталось время дойти.
const MEET_SOON: float = 80.0
const COLOR: Color = Color(1.0, 0.86, 0.55)
const COLOR_CAT: Color = Color(1.0, 0.92, 0.75)

# Реплика — не длиннее 140 знаков: её читают в ленте и в облачке (сценарий knock_prologue).
const FIRST: String = "Колокольчик у Большого дерева зазвонил сам: два раза коротко, один длинно. Снизу кто-то стучит!"   # i18n: таблица
const AGAIN: String = "Снизу опять стучат: два раза коротко, один длинно. Ответь — позвони в колокольчик у Большого дерева!"   # i18n: таблица
const REPLIED: String = "Снизу повторили твой стук, а потом постучали по-своему. Тебя услышали!"   # i18n: таблица
const PUSHOK_CALL: String = "Это не я звонил, честно! Снизу кто-то стучит. Позвони ему в ответ!"   # i18n: таблица
const PUSHOK_REPLY: String = "Он тебя услышал! Спроси в Мурграде, кто это: котики давно гадают."   # i18n: таблица
# TRANSLATORS: над терминалом с дневником прыгает конверт — по нему терминал и узнают
const PUSHOK_DIARY: String = "Он тебя услышал! Про этот стук написано в дневнике Первой семёрки. Ищи конверт над терминалом у лагеря!"   # i18n: таблица
const PUSHOK_DAY: String = "Днём внизу спят. Позвони вечером — отзовутся!"   # i18n: таблица
const WAITS: String = "Под колокольчиком у Большого дерева что-то светится. Загляни!"   # i18n: таблица
const TAKEN: String = "Подарок снизу — росток света! Кому-то там понравилось, как ты стучишь."   # i18n: таблица
# TRANSLATORS: игра по сети: подарок взял товарищ, росток получил каждый; %s — имя котика
const SHARED: String = "%s раздаёт подарки снизу: росток света каждому!"   # i18n: таблица
# TRANSLATORS: лампа игрока мигнула две короткие и одну длинную — тот же стук, что и снизу
const LAMP_SEEN: String = "Лампа мигнула — и снизу ответили: тук, тук, ту-у-ук. Там видят твой свет!"   # i18n: таблица
## Версии жителей по номерам Village.NPCS. В каждой — одна правдивая примета, а ответа нет ни в одной.
# i18n: таблица
# TRANSLATORS: житель гадает, кто стучит снизу; кто это на самом деле, говорить нельзя — это загадка всей игры
const THEORIES: Array[String] = [
	"Две короткие, одна длинная — «Я здесь, отзовись!» Первая семёрка тоже его слышала. Улетели искать — и до сих пор ищут.",
	"Клац! Это трубы в кузне остывают, говорю тебе как мастер. Хотя… трубы ведь не мурчат.",
	"Тс-с! Я спускался так глубоко, что усы нагрелись. А стучит ещё глубже. Ровно, как сердце.",
	"Там кто-то маленький. По вечерам все мои цветы наклоняются к земле, будто слушают.",
	"В телескопе есть пустое место, и звёзды вокруг него ждут. Думаю, это стучится новый мир.",
	"Бип! Когда я летел один, я стучал так же: вдруг кто-нибудь отзовётся. Ему просто нужен друг.",
]
## Уголёк — тому, кто нашёл его в последней главе кампании: там он мигал тем же сигналом. Примета та же.
# TRANSLATORS: Уголёк говорит это игроку, который в кампании спас его в Снегу; «Снег» — край, название
const SCOUT_SAVED: String = "Точка, точка, тире — так я мигал тебе из Снега, помнишь? А этот стучит глубже, чем я спускался. Ровно, как сердце."   # i18n: таблица
# TRANSLATORS: сколько жителей рассказали, кто, по их мнению, стучит: «Версий собрано: 2 из 6»
const TOLD: String = "Кто стучит? Версий собрано: %d из %d."   # i18n: таблица
const ALL_TOLD: String = "Шесть котиков — шесть ответов. А кто же прав?"   # i18n: таблица
## Подзаголовок карточки «Сейчас»: дома — про стук, у воды — про лапу, запела роща — про остальные голоса, а
## запел котёнок — про новый мир.
const TITLE: String = "Кто стучит?"   # i18n: таблица
const PAW_TITLE: String = "Кто там, в озере?"   # i18n: таблица
const VOICES_TITLE: String = "Голоса за озером"   # i18n: таблица
const MEET_TITLE: String = "Точка сбора"   # i18n: таблица
## Плашка у колокольчика (HUD): что сделает E. Пока снизу отвечают, E не звонит — слушаем.
const HINT_ANSWER: String = "[E] — ответить на стук"   # i18n: таблица
const HINT_MORE: String = "[E] — стучи ещё, в любом ритме!"   # i18n: таблица
const HINT_LISTEN: String = "Тс-с… слушай!"   # i18n: таблица
const HINT_PLAY: String = "[E] — позвонить: снизу повторят"   # i18n: таблица
const HINT_GIFT: String = "[E] — взять подарок снизу"   # i18n: таблица

## Сценарий или съёмка просит пролог: в проверках он сам не начинается, как и гости (StrangeFolk).
static var staged: bool = false

var state: int = St.QUIET
## Смены: когда колокольчик звонил сам в последний раз, когда звали словами, когда котик ответил.
var rang: int = 0
var said: int = 0
var answered: int = 0
## Сколько вечеров уже звали словами.
var calls: int = 0
## Мир подняли из файла, а на стук ещё не ответили: первый вечер снова зовёт словами. Не сохраняем.
var _again: bool = false
## Кто из жителей уже рассказал свою версию: бит — номер жителя.
var told: int = 0
## День, когда снизу впервые ответили лампе у этого котика (0 — ещё нет): слова об этом звучат раз в
## каждом краю.
var lamp: int = 0
## Пушок уже сказал, что днём внизу спят (раз за заход в мир).
var day_said: bool = false
## По сети: чью версию слышал сам котик (uid → биты, как told). Счёт версий общий, а послушать каждую может
## каждый. Не сохраняем: кто вошёл позже, знает то, что рассказали до него (_told_before).
var _heard: Dictionary = {}
var _told_before: int = 0
## Снизу отвечают в первый раз: пока не отзвучало, карточка не торопит дальше.
var _replying: bool = false
## Для следующего имени есть и новый цвет, и новая форма: с какого дня и сколько имён было тогда
## (_names_step). Не сохраняем: после загрузки мира карточка подождёт ещё день.
var _names_from: Vector2i = Vector2i.ZERO
## Когда лампа звала в последний раз, с какой секунды ей ответят снова и сколько потом молчать.
var _lamp_call: float = -INF
var _lamp_next: float = 0.0
var _lamp_pause: float = LAMP_GAP
var _t: float = 0.0


static func enabled() -> bool:
	if _hushed():
		return false
	return not Game.creative and not Game.editing and not Game.handmade \
			and not Game.in_mission() and not Game.on_paper and World.biome == Biomes.MEADOW \
			and not WorldPack.active() and DailyTask.number() == 0


## Проверка пролога не просила: он молчит.
static func _hushed() -> bool:
	return (Game.scenario_mode or TestEnv.active()) and not staged


func reset() -> void:
	state = St.QUIET
	rang = 0
	said = 0
	answered = 0
	calls = 0
	_again = false
	told = 0
	lamp = 0
	_lamp_call = -INF
	day_said = false
	_heard.clear()
	_told_before = 0
	_replying = false
	_names_from = Vector2i.ZERO
	_t = 0.0
	RollCallFx.stop()


# ------------------------------------------------------------------ ВЕЧЕР И УТРО

## Такт игры (Game._process, тот, кто считает мир): сумерки — колокольчик, утро после ответа — росток.
## Все в шахте или у игры никого — стук подождёт: до рассвета постучат, как только услышат.
func tick(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	if not enabled() or not World.yard_stands() or heroes().all(_deep) or _nobody():
		return
	if state == St.ANSWERED and Game.day_number > answered and not Game.is_night():
		state = St.GIFT
		_show(Show.WAITS)
	elif rang != Game.day_number and _awake() and not RollCallFx.playing():   # поют у ядра — подождёт
		_ring_itself()


## Сумерки: колокольчик звонит сам. Пока не ответили — ещё и словами, но не больше CALLS вечеров — и по одному
## после каждой загрузки мира: пока не играли, забылось, что это звенит. В мире ребёнка все три вечера ушли в
## пустоту ещё в старой версии, и без этого колокольчик там навсегда остался бы немым.
func _ring_itself() -> void:
	rang = Game.day_number
	if state > St.CALLED:
		_show(Show.SOFT)
		return
	state = St.CALLED
	if calls >= CALLS and not _again:
		_show(Show.RING)
		return
	_again = false
	calls = mini(calls + 1, CALLS)
	_show(Show.FIRST if calls == 1 else Show.AGAIN)


## Котик p нажал E у колокольчика b. true — колокольчик занят прологом, и обычного звона не нужно.
func ring(p, b: YardBell) -> bool:
	if not enabled():
		return false
	if KnockFx.busy():
		return true   # колокольчик звенит сам или снизу отвечают — не перебиваем
	if state == St.GIFT:
		_take(p)
		return true
	if state == St.CALLED:
		state = St.ANSWERED
		_show(Show.ANSWER)
		PlayDiary.act(p, "story", "answer")
		Chronicle.note("knock", Chronicle.nick_of(p))   # хроника мира
	elif state > St.CALLED and (_awake() or KnockFx.listening()):
		_show(Show.TAP if KnockFx.listening() else Show.PHRASE)   # вечером и ночью снизу повторяют любой ритм
	elif state > St.CALLED and not day_said:
		day_said = true
		_show(Show.DAY)
		if _neighbour() != null:
			p.tell(Village.note_pack(Village.NEIGHBOUR, PUSHOK_DAY), COLOR_CAT)
	else:
		return false
	b.rings += 1
	return true


## Клиент: этот звон возьмёт пролог, и ответ покажет хост (show). Днём Пушок отвечает, как обычно.
func takes_bell() -> bool:
	return enabled() and (KnockFx.busy() or KnockFx.listening() or state == St.CALLED or state == St.GIFT
			or (state > St.CALLED and _awake()))


## История ждёт лапу у самого колокольчика: на стук ещё не ответили, звучит первый ответ или под ним подарок.
## Тогда E там — ему, что бы ни стояло рядом (Player.interact_target): сундук вплотную к столбику забирал E,
## и ответить на стук было нельзя.
func wants_bell() -> bool:
	return enabled() and (state == St.CALLED or state == St.GIFT or _first_reply())


## Снизу отвечают в первый раз: дослушаем.
func _first_reply() -> bool:
	return _replying and KnockFx.playing()


## Внизу не спят: сумерки и ночь.
static func _awake() -> bool:
	return Game.is_dusk() or Game.is_night()


func _on_reply() -> void:
	_replying = false
	Game.notify(REPLIED, COLOR)
	_neighbour_says(PUSHOK_DIARY if diary_cell().x >= 0 else PUSHOK_REPLY)


## Подарок взял один котик, а росток получает каждый, кто сейчас в игре: никто не остался без подарка.
func _take(p) -> void:
	state = St.DONE
	PlayDiary.act(p, "story", "gift")
	for h in heroes():
		var left: int = h.inv.add(IDs.I.LIGHT_BUD, 1)
		if left > 0:
			ItemEntity.drop(IDs.I.LIGHT_BUD, left, h.global_position)
		if h == p:
			h.tell(TAKEN, COLOR, IDs.I.LIGHT_BUD)
		else:
			h.tell(Tr.pack(SHARED, [p.nick]), COLOR, IDs.I.LIGHT_BUD)
	p._sfx_here("pickup", -4.0, 1.4)
	_show(Show.STATE)


## Крыльцо Пушка высоко над колокольчиком, облачко с земли не видно: слова идут ещё и строкой.
func _neighbour_says(line: String) -> void:
	var nb: YardNeighbour = _neighbour()
	if nb == null:
		return
	nb.say(line)
	Game.notify(Village.note_pack(Village.NEIGHBOUR, line), COLOR_CAT)


static func _neighbour() -> YardNeighbour:
	var nb: YardNeighbour = World.yard_neighbour
	return nb if nb != null and is_instance_valid(nb) and nb.visible else null


## Котики в игре: одиночная — свой, по сети — все, кроме «сервера» выделенного сервера.
static func heroes() -> Array:
	var out: Array = Game.players.filter(func(h) -> bool: return is_instance_valid(h) and not h.server_ghost)
	if out.is_empty() and Game.local_player != null and not Net.is_online():
		out.append(Game.local_player)
	return out


## За компьютером никого. По сети не узнать: хозяин отошёл, а друзья играют, — там стук не ждёт.
static func _nobody() -> bool:
	return not Net.is_online() and UI.focus_hold != null and UI.focus_hold.alone()


static func _deep(p) -> bool:
	return p == null or not is_instance_valid(p) or p.dead \
			or FarmGoal._depth(World.world_to_cell(p.global_position)) > DEEP


## Терминал лагеря, где про этот стук написано, — пока его не прочли: над ним висит конверт (LetterMarks), к
## нему ведёт карточка. (-1, -1) — ещё не стучали, уже прочли или терминала нет.
func diary_cell() -> Vector2i:
	if state >= St.CALLED and enabled() and World.yard_stands() and not Tech.is_chapter_read(DIARY):
		for c in World.terminals:
			# У клиента прочитанный терминал остаётся в списке до снимка — верим клетке.
			if int(World.terminal_chapters.get(c, -1)) == DIARY and World.get_tile_v(c) == IDs.T.TERMINAL:
				return c
	return Vector2i(-1, -1)


## «Звоночки» прочли, а глав в журнале ещё не все: каждый непрочитанный терминал дома отдаст новую, и конверт
## прыгает над ним, как над письмами в чужих краях (LetterMarks).
func diary_goes_on() -> bool:
	return state >= St.CALLED and enabled() and Tech.is_chapter_read(DIARY) \
			and Tech.chapters_read() < Lore.chapter_count()


## Лежит ли под колокольчиком подарок (YardBell рисует его).
func gift_waits() -> bool:
	return state == St.GIFT and enabled()


## Что сделает E у колокольчика ("" — обычный звон).
func bell_hint() -> String:
	if not enabled():
		return ""
	if KnockFx.busy():
		return HINT_LISTEN
	if KnockFx.listening():
		return HINT_MORE
	match state:
		St.CALLED:
			return HINT_ANSWER
		St.GIFT:
			return HINT_GIFT
	return HINT_PLAY if state > St.CALLED and _awake() else ""


# ------------------------------------------------------------------ ОТВЕТ ЛАМПЕ

## Лампа в точке at мигнула позывным (SignalLamp, LightCall): вечером и ночью снизу отвечают и ей. Дома
## так можно ответить и на первый стук — вместо колокольчика.
func lamp_called(at: Vector2) -> void:
	if Net.is_client() or not _sees_lamps() or not _awake() or KnockFx.playing() or RollCallFx.playing():
		return
	var who: Node2D = CatMob.nearest_hero(at, float(LAMP_NEAR * World.TILE))
	if who == null or _nobody() or not _lamp_turn(Game.game_time):
		return
	if state == St.CALLED and enabled():
		state = St.ANSWERED
		PlayDiary.act(who, "story", "answer")
		Chronicle.note("knock", Chronicle.nick_of(who))
	_show(Show.LAMP, at)


## Видят ли снизу лампы: дома — с первого стука, в чужом краю — когда котик прочёл хоть кусочек его
## письма. Фонарщик пишет из Снега, что на его маяк ответили «из-под снега».
func _sees_lamps() -> bool:
	if enabled():
		return state >= St.CALLED
	var land: int = SevenLetters.index_of(World.biome)
	return land >= 0 and RollCall.enabled() and Tech.letter_parts(land) > 0


## Очередь ли ответить. Схема зовёт весь вечер по кругу, и ей отвечают всё реже: паузы 5, 10, 20 секунд…
## Зов после тишины — от лапы на рычаге, от вернувшегося котика, новым вечером — слышат сразу.
func _lamp_turn(now: float) -> bool:
	if absf(now - _lamp_call) >= LAMP_GAP:
		_lamp_next = now
		_lamp_pause = LAMP_GAP
	_lamp_call = now
	if now < _lamp_next:
		return false
	_lamp_next = now + _lamp_pause
	_lamp_pause *= 2.0
	return true


## Снизу ответили лампе. Кто был рядом, один раз читает, что это было, а лампа вместо колокольчика — это
## ещё и ответ на первый стук: Пушок посылает к дневнику, как после звона.
func _on_lamp(at: Vector2) -> void:
	var me = Game.local_player
	if lamp == 0 and is_instance_valid(me) and not me.server_ghost \
			and me.global_position.distance_to(at) < float(LAMP_NEAR * World.TILE):
		lamp = Game.day_number
		PlayDiary.act(me, "story", "lamp")
		Game.notify(LAMP_SEEN, COLOR)
	if _replying:
		_replying = false
		_neighbour_says(PUSHOK_DIARY if diary_cell().x >= 0 else PUSHOK_REPLY)


## Снизу слышат стук, а про лампу котик ещё не знает: совет в тетради схем (SchemeAdvice).
func lamp_waits() -> bool:
	return lamp == 0 and state != St.CALLED and _sees_lamps()


# ------------------------------------------------------------------ КАЖДОМУ НА ЭКРАН

## Тот, кто считает мир: показать у себя, а по сети — и у каждого (NetCodec.Fx.KNOCK). at — точка события.
func _show(what: int, at: Vector2 = _bell_at()) -> void:
	show(what, at)
	if Net.is_host():
		var elder: int = ELDER_BIT if (told & (1 << Village.ELDER)) != 0 else 0
		NetPlayers.send_fx(NetCodec.Fx.KNOCK, at, state | (what << SHOW_SHIFT) | elder)


## Сигнал ядра ушёл — перекличка (RollCall.begin). tune — имя рощи, если котёнок споёт его сам.
func roll(tune: Array[int]) -> void:
	_show(Show.ROLL if tune.is_empty() else Show.SING, RollCall.pack_tune(tune))


## Клиент: что решил хост (NetPlayers.play_fx).
func on_fx(arg: int, at: Vector2) -> void:
	if not Net.is_client():
		return
	state = clampi(arg & 7, St.QUIET, St.DONE)
	if (arg & ELDER_BIT) != 0:
		told |= 1 << Village.ELDER
	show((arg & (ELDER_BIT - 1)) >> SHOW_SHIFT, at)


## Звон, огни и слова на этом экране.
func show(what: int, at: Vector2 = Vector2.ZERO) -> void:
	match what:
		Show.FIRST, Show.AGAIN:
			said = Game.day_number
			KnockFx.play(KnockFx.CALL)
			if what == Show.FIRST:
				PlayDiary.act(Game.local_player, "story", "knock")
			Game.notify(FIRST if what == Show.FIRST else AGAIN, COLOR)
			_neighbour_says(PUSHOK_CALL)
		Show.RING:
			KnockFx.play(KnockFx.CALL)
		Show.SOFT:
			KnockFx.play(KnockFx.CALL, true)
		Show.ANSWER:
			answered = Game.day_number
			_replying = true
			KnockFx.tap(KnockFx.CALL, _on_reply)
		Show.PHRASE:
			KnockFx.tap()
		Show.TAP:
			if KnockFx.listening() or not KnockFx.playing():
				KnockFx.tap()
			elif _bell() != null:
				_bell().sway()   # связь задержала удар: здесь фраза уже кончилась, снизу отвечают
		Show.DAY:
			if _bell() != null:
				_bell().sway()
				Sfx.play_at("gondola_bell", _bell_at(), -6.0)
			if _neighbour() != null:
				_neighbour().say(PUSHOK_DAY)
		Show.WAITS:
			Game.notify(WAITS, COLOR, IDs.I.LIGHT_BUD)
		Show.ROLL:
			RollCallFx.play(RollCall.answers())
			RollCall.mark_heard(false)
		Show.SING:
			RollCallFx.play(RollCall.answers(), RollCall.unpack_tune(at))
			RollCall.mark_heard(true)
		Show.LAMP:
			if state == St.ANSWERED and answered == 0:   # лампа — вместо колокольчика
				answered = Game.day_number
				_replying = true
			KnockFx.below(at, _on_lamp.bind(at))


# ------------------------------------------------------------------ ВЕРСИИ ЖИТЕЛЕЙ

## Версия жителя i для котика p — ключ каталога, по разу от каждого ("" — разговор идёт как обычно). По
## сети счёт общий, а послушать может каждый, кто был в игре, когда о стуке заговорили.
func theory(p, i: int) -> String:
	if state < St.CALLED or i < 0 or i >= THEORIES.size() or not enabled():
		return ""
	var uid: int = WormPets.uid_of(p)
	var heard: int = int(_heard.get(uid, _told_before)) if Net.is_online() else told
	if (heard & (1 << i)) != 0:
		return ""
	if Village.marker(Game.village, i, p.inv) == "?":
		return ""   # принёс, что просили, — сначала задание
	var fresh: bool = (told & (1 << i)) == 0
	told |= 1 << i
	_heard[uid] = heard | (1 << i)
	var n: int = told_count()
	for h in (heroes() if fresh else [p]):
		h.tell(ALL_TOLD if n == THEORIES.size() else Tr.pack(TOLD, [n, THEORIES.size()]), COLOR)
	if fresh and i == Village.ELDER:
		_show(Show.STATE)
	# Что котик прошёл в кампании, знает только его компьютер: по сети Уголёк узнаёт хозяина мира.
	if i == Village.SCOUT and p == Game.local_player and Profile.load_or_create().campaign_done.has("post_snow"):
		return SCOUT_SAVED
	return THEORIES[i]


func told_count() -> int:
	var n: int = 0
	for i in THEORIES.size():
		n += (told >> i) & 1
	return n


# ------------------------------------------------------------------ КАРТОЧКА «СЕЙЧАС»

## Вечер, снизу стучат: до рассвета карточка зовёт к колокольчику, а ответил — к терминалу, где про этот
## стук написано ({} — не зовёт).
func call_card(p) -> Dictionary:
	if not enabled() or _deep(p) or not World.yard_stands():
		return {}
	if (state == St.CALLED and said == Game.day_number) or _first_reply():
		return _answer_step()
	return _diary_step() if state == St.ANSWERED and answered == Game.day_number and _awake() else {}


## Стук ждёт ответа. Счёт зовов у него свой ("part"): на долгое «потом» не уйдут зовы к подарку и ростку.
func _answer_step() -> Dictionary:
	return _card("Ответь на стук", IDs.I.GARLAND, _bell_at(), 0,   # i18n: таблица
			Tr.s("Позвони в колокольчик под Большим деревом")).merged({"part": "call"})


## Снизу ответили — прочитать, что про этот стук знала Первая семёрка; счёт зовов тоже свой. В день ответа это
## первое дело: туда послал Пушок. Потом — после Бабушки: не хочет читать — к ней карточка всё равно позовёт.
func _diary_step() -> Dictionary:
	var cell: Vector2i = diary_cell()
	if cell.x < 0:
		return {}
	return _card("Прочитай терминал", IDs.I.GARLAND, World.cell_to_world(cell),   # i18n: таблица
			90 if state == St.ANSWERED else 110,
			Tr.s("Там дневник Первой семёрки: они тоже слышали этот стук")).merged({"part": "diary"})


## Следующий шаг истории для котика p, как у FarmGoal: "done" растёт от шага к шагу. Ответить на стук →
## прочитать дневник → подарок → росток посажен → на него светит горелка → пока он растёт — спросить в
## Мурграде → раскрылся — лепесток к лапе в озере (к ней зовём и того, кто на стук не ответил, а цветок
## вырастил, и в любом краю, где есть озеро: двора и колокольчика там нет) → роща запела — к остальным именам →
## запел котёнок — под вечер к телескопу, в новый мир: остальное подождёт до утра. {} — всё сделано.
## tired — части, к которым звали уже сколько можно (FarmGoal): мимо них — к следующей.
func step(p, tired: Array = []) -> Dictionary:
	var ways: Array[Callable] = [_meet_step.bind(p), _paw_step.bind(p)]
	if state >= St.CALLED and enabled() and World.yard_stands():
		ways.insert(1, _gift_step.bind(p))
		match state:
			St.CALLED:
				ways.append(_answer_step)
			St.ANSWERED:
				ways.append_array([_diary_step, _ask_step])
			_:
				ways.append_array([_ask_step, _diary_step])
	ways.append(_names_step.bind(p))
	for way in ways:
		var next: Dictionary = way.call()
		if not next.is_empty() and not tired.has(FarmGoal.story_part(next)):
			return next
	return {}


## Подарок под колокольчиком, а взял — росток: пока в мире не раскрылся первый цветок.
func _gift_step(p) -> Dictionary:
	if state == St.GIFT:
		return _card("Загляни под колокольчик", IDs.I.LIGHT_BUD, _bell_at(), 10, Tr.s("Там что-то светится"))   # i18n: таблица
	return _light_step(p) if state == St.DONE and Game.light_blooms <= 0 and not Game.star_song.awake else {}


## Лапа ждёт у берега: первый цветок уже раскрывался, а озеро в краю есть.
static func _paw_waits() -> bool:
	var echo: StarEcho = Game.star_echo
	return not _hushed() and echo != null and is_instance_valid(echo) and echo.bank != StarEcho.NO_BANK \
			and echo.enabled() and Game.star_song.awake


## Первый цветок раскрылся, и из озера тянется лапа (StarEcho): сорвать лепестки → отнести к воде.
func _paw_step(p) -> Dictionary:
	if not _paw_waits() or Game.star_song.color != 0:
		return {}
	var show_it: String = Tr.s("Из воды тянется лапа: покажи ей цвет")
	return _petal_step(p, StarEchoSong.petal(p.inv), Herbarium.ORDER, 70,
			[show_it, Tr.s("Цветок раскрылся: нажми E"), show_it], PAW_TITLE)


## Роща запела, а голосов за озером семь, и говорят об этом только у самой воды. Есть и лепесток, какого лапа ещё
## не видела, и новое дело двора (StarEchoYard), а котик к ней не идёт — карточка зовёт и туда. Но не раньше, чем
## назавтра: сначала пусть вернётся сам (ADR-039, «Как поймём, что вышло»).
func _names_step(p) -> Dictionary:
	var song: StarEchoSong = Game.star_song
	var shape: int = song.next_shape()
	var today: Vector2i = Vector2i(Game.day_number, song.words.size())
	if shape == 0 or song.color == 0 or _names_from == today or not _paw_waits():
		return {}
	var fresh: Array = Herbarium.ORDER.filter(func(mask: int) -> bool:
		return mask != LightBud.RAINBOW and song.shape_for(mask) < 0)
	# TRANSLATORS: карточка «Сейчас»: что вырастет за озером, если дать имя, — «новое за рощей: домик»
	var grows: String = Tr.f("новое за рощей: {what}", {"what": Tr.lower(Tr.s(StarEchoSong.SHAPES[shape]))})
	var unseen: String = "%s · %s" % [Tr.s("Такого цвета лапа ещё не видела"), grows]
	var next: Dictionary = _petal_step(p, song.new_petal(p.inv), fresh, 120,
			["%s · %s" % [Tr.s("Возьми его в лапку и покажи лапе"), grows], unseen, unseen], VOICES_TITLE)
	if not next.is_empty() and (_names_from.x == 0 or _names_from.y != today.y):
		_names_from = today
		return {}
	return next


## Котёнок спел, и дорога в новый мир открыта (RollCall.road_open): под вечер — к ближнему телескопу. Оставил там
## семечко (MeetingPlace) — больше не зовём.
func _meet_step(p) -> Dictionary:
	if Game.seconds_to_night() > MEET_SOON or Game.star_song.gift != 0 or not RollCall.road_open() or RollCallFx.playing():
		return {}
	var scope: Array = _scope(p)
	if scope.is_empty():
		return {}
	# TRANSLATORS: карточка «Сейчас»: вокруг нового мира в телескопе горят семь огоньков; {name} — имя рощи: «Лу-лу»
	return _card(scope[1], IDs.I.LENS, scope[0], 130,
			Tr.f("Коснись огоньков и лети к роще «{name}»", {"name": StarEchoSong.title(RollCall.song())}), MEET_TITLE)


## Телескоп, до которого котику p ближе: [место, что сделать]. Он у Звёздочки, а пока котолёт на площадке, тот же
## вид открывает карта в его кабине.
static func _scope(p) -> Array:
	var found: Array = []
	var house: VillageHouse = World.house_of(Village.STARGAZER)
	if house != null:
		found.append([house.door_pos(), "Загляни в телескоп Звёздочки"])   # i18n: таблица
	var rocket: Rocket = Game.voyage.rocket
	if rocket != null and is_instance_valid(rocket) and Game.voyage.rocket_build >= 1.0:
		found.append([rocket.door_pos(), "Открой карту в котолёте"])   # i18n: таблица
	found.sort_custom(func(a: Array, b: Array) -> bool:
		return p.global_position.distance_to(a[0]) < p.global_position.distance_to(b[0]))
	return found[0] if not found.is_empty() else []


## Дорога лепестка к лапе: petal уже в рюкзаке — к озеру; сорвал, а рюкзак полон — лепестки лежат под лапами:
## освободить место и забрать; раскрылся цветок одного из цветов masks — сорвать; такой лепесток лежит в сундуке у
## дома — взять. words — подсказки: у озера, у цветка, у сундука.
func _petal_step(p, petal: int, masks: Array, done: int, words: Array, title: String) -> Dictionary:
	if petal != 0:
		return _card("Отнеси лепесток к озеру", Herbarium.petal(petal), World.cell_to_world(Game.star_echo.bank),   # i18n: таблица
				done + 2, words[0], title)
	var fallen: ItemEntity = ItemEntity.near_any(p, masks.map(Herbarium.petal), FarmGoal.GROUND_CELLS)
	if fallen != null:
		return _card("", fallen.item_id, Vector2.INF, done + 1, "", title).merged(FarmGoal.pick_up(p, fallen, words[2]), true)
	for m in World.machines.values():
		var bud: LightBud = m as LightBud
		if bud != null and is_instance_valid(bud) and masks.has(bud.bloom) and bud.mine(p):
			return _card("Сорви лепестки", LightBud.petal_of(bud.bloom), bud.global_position, done, words[1], title)   # i18n: таблица
	var stored: Dictionary = _stored(masks.map(Herbarium.petal))
	return {} if stored.is_empty() else _card("", IDs.I.NONE, Vector2.INF, done + 1, words[2], title).merged(stored, true)


## Спросить у Бабушки Мурлыки, кто стучит. Письма семёрки уже сказали сами — спрашивать не о чем.
func _ask_step() -> Dictionary:
	var known: bool = SevenLetters.WHO_KNOCKS.any(func(land: String) -> bool:
		return Tech.letter_done(SevenLetters.index_of(land)))
	if known or (told & (1 << Village.ELDER)) != 0 or World.village_npcs.size() <= Village.ELDER:
		return {}
	var elder = World.village_npcs[Village.ELDER]
	if elder == null or not is_instance_valid(elder):
		return {}
	return _card("Спроси, кто стучит", IDs.I.GARLAND, elder.home, 100,   # i18n: таблица
			Tr.s("Бабушка Мурлыка живёт в Мурграде давно и слышала этот стук")).merged({"part": "ask"})


## Росток снизу: посадить, посветить на него и донести топлива до самого цветка. Горелка с углём — самый простой
## луч: четыре камня, две глины. Убрал росток в сундук — взять оттуда; помял налёт — починить: помятый и под
## лучом не растёт. {} — растёт, и топлива хватит, или ростка больше нет.
func _light_step(p) -> Dictionary:
	var own: Dictionary = _growers()
	var bud: LightBud = _bud(p, own)
	if bud == null:
		if p.inv.count_of(IDs.I.LIGHT_BUD) > 0:
			return _card("Посади росток света", IDs.I.LIGHT_BUD, Vector2.INF, 20,   # i18n: таблица
					Tr.s("На траву или землю, над ростком — пустая клетка"))
		var found: Dictionary = FarmGoal._lost(p, IDs.I.LIGHT_BUD)
		if found.is_empty():
			found = _stored([IDs.I.LIGHT_BUD])
		return {} if found.is_empty() else _card("", IDs.I.LIGHT_BUD, Vector2.INF, 15,
				Tr.s("Луч горелки растит росток света")).merged(found, true)
	if bud.raid_stopped:
		return _card("Почини росток света", IDs.I.LIGHT_BUD, bud.global_position, 25,   # i18n: таблица
				Tr.s(MachineBase.REPAIR_AFTER_RAID)).merged({"part": "mend"})
	if bud.lit != 0:
		# Под коллектором, двумя горелками или другим цветом котик растит его по-своему — углём не помогаем. А гостю
		# по сети не видно, сколько горит начатый уголёк: ему счёт покажем, когда росток останется в темноте.
		var from: Array = AwayLight.feeders(bud) if Net.is_authority() else []
		return _fuel_step(p, from[0], bud) if from.size() == 1 and bud.lit == Beams.R else {}
	var beside: Array = _beside(bud)
	var burner: Burner = own.get(bud)
	for b: Burner in beside:
		if burner == null and LightBud.of(b) == null and not ArcGoal.busy(b):
			burner = b
	if burner == null:
		return _burner_step(p, bud, beside.any(ArcGoal.busy))
	if ArcGoal.color_in(burner) == 0:
		return _fuel_step(p, burner, bud)
	if not burner.enabled:
		return _card("Включи горелку", IDs.I.BURNER, burner.global_position, 54,   # i18n: таблица
				Tr.s("нажми E у горелки пустой лапой"))
	return _aim_step(burner, bud)


## Росток котика p, который ещё не раскрылся: первым — под лучом, потом со своей горелкой, потом тот, что вырос
## больше. own — у каких ростков горелка уже есть (_growers).
static func _bud(p, own: Dictionary) -> LightBud:
	var best: LightBud = null
	var top: float = -1.0
	for m in World.machines.values():
		var bud: LightBud = m as LightBud
		if bud == null or not is_instance_valid(bud) or bud.bloom != 0 or not bud.mine(p):
			continue
		var rank: float = bud.grow + (2.0 if bud.lit != 0 else 0.0) + (1.0 if own.has(bud) else 0.0)
		if rank > top:
			best = bud
			top = rank
	return best


## Росток → горелка, что ему служит (LightBud.of): из двух — та, что с топливом.
static func _growers() -> Dictionary:
	var out: Dictionary = {}
	for m in World.machines.values():
		var b: Burner = m as Burner
		if b == null or not is_instance_valid(b):
			continue
		var bud: LightBud = LightBud.of(b)
		if bud != null and (not out.has(bud) or ArcGoal.color_in(out[bud]) == 0):
			out[bud] = b
	return out


## Горелки не дальше NEAR клеток от ростка — ближние первыми.
static func _beside(bud: LightBud) -> Array:
	var far: Callable = func(b: Burner) -> int: return maxi(absi(b.cell.x - bud.cell.x), absi(b.cell.y - bud.cell.y))
	var out: Array = []
	for m in World.machines.values():
		var b: Burner = m as Burner
		if b != null and is_instance_valid(b) and not b.permanent and far.call(b) <= NEAR:
			out.append(b)
	out.sort_custom(func(a: Burner, b: Burner) -> bool: return far.call(a) < far.call(b))
	return out


## taken — горелка рядом есть, но она для дуг ядра.
func _burner_step(p, bud: LightBud, taken: bool) -> Dictionary:
	var item: int = IDs.I.BURNER
	if p.inv.count_of(item) > 0:
		return _card("Поставь горелку у ростка", item, bud.global_position, 40,   # i18n: таблица
				Tr.s("Луч идёт прямо или наискосок — поставь её в один ряд с ростком"))
	var out: Dictionary = _card("", item, Vector2.INF, 30, Tr.s("Горелка рядом — для ядра, ростку нужна своя") if taken
			else Tr.s("Луч горелки растит росток света"))
	var lost: Dictionary = FarmGoal._lost(p, item)
	if not lost.is_empty():
		return out.merged(lost, true)
	var stored: Dictionary = _stored([item])
	if not stored.is_empty():
		return out.merged(stored, true)
	var stone: int = p.inv.count_of(IDs.I.STONE)
	var clay: int = p.inv.count_of(IDs.I.CLAY)
	var make: Dictionary = Game.burner_step_for(false, false, 0, stone, clay)
	out["done"] = 30 + mini(stone, Game.BURNER_STONE) + mini(clay, Game.BURNER_CLAY)
	return out.merged(make, true)


## Уголь горит 22 секунды, а первому ростку нужно четыре минуты красного луча. Сначала FIRST_COAL штуки — увидеть,
## как он тянется к свету, дальше — сразу всё, чего не хватает до цветка: одна ходка в шахту вместо восьми.
## {} — хватит того, что уже горит, лежит в топке и в сундуке вплотную.
func _fuel_step(p, burner: Burner, bud: LightBud) -> Dictionary:
	var item: int = IDs.I.COAL
	var first: bool = bud.grow <= 0.0 and bud.lit == 0
	var need: int = ceili((bud.seconds_under(Beams.R) - CallDeeds.fuel_seconds(burner)) / Balance.COAL_BURN)
	if first:
		need = mini(need, FIRST_COAL)
	if need <= 0:
		return {}
	var have: int = p.inv.count_of(item)
	var done: int = (52 if first else 69) - clampi(need - have, 0, 11)
	var why: String = "" if first else Tr.s("Столько угля хватит до самого цветка")
	if have >= need:
		return _card("Положи уголь в горелку", item, burner.global_position, done,   # i18n: таблица
				Tr.s("Красный луч — будет красный цветок") if first else why)
	var stored: Dictionary = _stored([item])
	# Из сундука вплотную горелка берёт сама, и этот уголь уже посчитан.
	if not stored.is_empty() and World.world_to_cell(stored["at"]).distance_squared_to(burner.cell) > 1:
		return _card("", item, Vector2.INF, done, Tr.s("Топливо для горелки") if first else why) \
				.merged(stored, true).merged({"have": have, "need": need})
	if first or OreGoal.seen_at(p, item) == Vector2.INF:
		why = Tr.cap(OreGoal.words(p, item))   # где искать — важнее
	return _card("Накопай уголь", item, OreGoal.aim_at(p, item), done, why).merged({"have": have, "need": need})   # i18n: таблица


## Горелка горит, а росток в темноте: переставить её, повернуть или убрать то, что на пути. {} — путь чист: лучи
## пересчитают в следующем кадре, или горелку остановил красный луч огонька.
func _aim_step(burner: Burner, bud: LightBud) -> Dictionary:
	var at: Vector2 = burner.global_position
	var to: Vector2i = bud.cell - burner.cell
	if to.x != 0 and to.y != 0 and absi(to.x) != absi(to.y):
		return _card("Переставь горелку", IDs.I.BURNER, at, 55,   # i18n: таблица
				Tr.s("Луч идёт прямо или наискосок — поставь её в один ряд с ростком"))
	if Beams.DIR[burner.dir & 7] != to.sign():
		return _card("Поверни горелку к ростку", IDs.I.BURNER, at, 56,   # i18n: таблица
				Tr.s("Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в росток"))
	var ahead: MachineBase = burner.aimed_at()
	if ahead != null:
		return {} if ahead == bud else _card("Переставь горелку", IDs.I.BURNER, at, 55,   # i18n: таблица
				Tr.s("На пути луча другая постройка: поставь горелку с другой стороны"))
	return _card("Убери блоки перед лучом", IDs.I.BURNER, at, 57,   # i18n: таблица
			Tr.s("Между горелкой и ростком должно быть пусто"))


## Одна из вещей items лежит в сундуке у дома — взять оттуда ({} — не лежит). Тайник далёкой руины не в счёт:
## котик о нём ещё не знает, и подсказка увела бы его за горелкой на другой конец карты.
static func _stored(items: Array) -> Dictionary:
	var found: Array = Game.voyage.chest_with_any(items, _bell_at())
	var c: Vector2i = found[0]
	var far: Vector2i = (c - World.beacon_cell).abs()
	if c.x < 0 or maxi(far.x, far.y) > ArcGoal.CHEST_CELLS:
		return {}
	return {"text": "%s · %s" % [Tr.s("Возьми из сундука"), Tr.s(DB.item_name(found[1]))], "icon": found[1],
			"at": World.cell_to_world(c)}


static func _bell() -> YardBell:
	var b: YardBell = World.yard_bell
	return b if b != null and is_instance_valid(b) else null


static func _bell_at() -> Vector2:
	var b: YardBell = _bell()
	return b.bell_center() if b != null else World.cell_to_world(World.beacon_cell)


## "item" — вещь, которую копит шаг (FarmGoal, Voyage.store_step): пролог рюкзак не считает.
static func _card(text: String, icon: int, at: Vector2, done: int, detail: String, title: String = TITLE) -> Dictionary:
	return {"item": IDs.I.NONE, "title": title, "text": text, "icon": icon, "at": at, "done": done, "detail": detail}


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	if state == St.QUIET and rang == 0 and lamp == 0:
		return {}
	return {"state": state, "rang": rang, "said": said, "answered": answered, "calls": calls, "told": told,
			"lamp": lamp}


func load_state(data: Variant) -> void:
	reset()
	if not (data is Dictionary):
		return
	state = clampi(_num(data, "state"), St.QUIET, St.DONE)
	rang = _num(data, "rang")
	said = _num(data, "said")
	answered = _num(data, "answered")
	calls = _num(data, "calls")
	_again = state == St.CALLED
	told = _num(data, "told") & ((1 << THEORIES.size()) - 1)
	lamp = _num(data, "lamp")
	_told_before = told


static func _num(data: Dictionary, key: String) -> int:
	var v: Variant = data.get(key, 0)
	return maxi(0, int(v)) if v is int or v is float else 0
