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
## дальше только звенит. Награда одна — сам росток (по рецепту он стоит двух цветков и фонаря).
## Пока — одиночная игра (enabled): по сети о стуке никто не рассказывает.

## QUIET — ещё не стучали; CALLED — стучат и ждут ответа; ANSWERED — ответил, ждём утра;
## GIFT — росток под колокольчиком; DONE — росток у котика.
enum St { QUIET, CALLED, ANSWERED, GIFT, DONE }

## Столько вечеров зовём словами и карточкой.
const CALLS: int = 3
## Котик глубже стольких клеток под травой колокольчика не слышит: стук подождёт.
const DEEP: int = 6
## Горелка дальше стольких клеток от ростка — чужая этому делу (как у ядра, ArcGoal.NEAR).
const NEAR: int = 8
const TICK: float = 0.5
const COLOR: Color = Color(1.0, 0.86, 0.55)
const COLOR_CAT: Color = Color(1.0, 0.92, 0.75)

# Реплика — не длиннее 140 знаков: её читают в ленте и в облачке (сценарий knock_prologue).
const FIRST: String = "Колокольчик у Большого дерева зазвонил сам: два раза коротко, один длинно. Снизу кто-то стучит!"   # i18n: таблица
const AGAIN: String = "Снизу опять стучат: два раза коротко, один длинно. Ответь — позвони в колокольчик у Большого дерева!"   # i18n: таблица
const REPLIED: String = "Снизу повторили твой стук, а потом постучали по-своему. Тебя услышали!"   # i18n: таблица
const PUSHOK_CALL: String = "Это не я звонил, честно! Снизу кто-то стучит. Позвони ему в ответ!"   # i18n: таблица
const PUSHOK_REPLY: String = "Он тебя услышал! Спроси в Мурграде, кто это: котики давно гадают."   # i18n: таблица
const PUSHOK_DAY: String = "Днём внизу спят. Позвони вечером — отзовутся!"   # i18n: таблица
const WAITS: String = "Под колокольчиком у Большого дерева что-то светится. Загляни!"   # i18n: таблица
const TAKEN: String = "Подарок снизу — росток света! Кому-то там понравилось, как ты стучишь."   # i18n: таблица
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
# TRANSLATORS: сколько жителей рассказали, кто, по их мнению, стучит: «Версий собрано: 2 из 6»
const TOLD: String = "Кто стучит? Версий собрано: %d из %d."   # i18n: таблица
const ALL_TOLD: String = "Шесть котиков — шесть ответов. А кто же прав?"   # i18n: таблица
## Подзаголовок карточки «Сейчас»: дома — про стук, у воды — про лапу.
const TITLE: String = "Кто стучит?"   # i18n: таблица
const PAW_TITLE: String = "Кто там, в озере?"   # i18n: таблица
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
## Кто из жителей уже рассказал свою версию: бит — номер жителя.
var told: int = 0
## Пушок уже сказал, что днём внизу спят (раз за заход в мир).
var day_said: bool = false
var _t: float = 0.0


static func enabled() -> bool:
	if _hushed():
		return false
	return not Net.is_online() and not Game.creative and not Game.editing and not Game.handmade \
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
	told = 0
	day_said = false
	_t = 0.0


# ------------------------------------------------------------------ ВЕЧЕР И УТРО

## Такт игры (Game._process, тот, кто считает мир): сумерки — колокольчик, утро после ответа — росток.
func tick(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	if not enabled() or not World.yard_stands() or _deep(Game.local_player):
		return
	if state == St.ANSWERED and Game.day_number > answered and not Game.is_night():
		state = St.GIFT
		Game.notify(WAITS, COLOR, IDs.I.LIGHT_BUD)
	elif rang != Game.day_number and Game.is_dusk():
		_ring_itself()


## Сумерки: колокольчик звонит сам. Пока не ответили — ещё и словами, но не больше CALLS вечеров.
func _ring_itself() -> void:
	rang = Game.day_number
	KnockFx.play(KnockFx.CALL, state > St.CALLED)
	if state > St.CALLED:
		return
	state = St.CALLED
	if calls >= CALLS:
		return
	calls += 1
	said = Game.day_number
	if calls == 1:
		PlayDiary.act(Game.local_player, "story", "knock")
	Game.notify(FIRST if calls == 1 else AGAIN, COLOR)
	_neighbour_says(PUSHOK_CALL)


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
		answered = Game.day_number
		KnockFx.tap(KnockFx.CALL, _on_reply)
		PlayDiary.act(p, "story", "answer")
	elif state > St.CALLED and (_awake() or KnockFx.listening()):
		KnockFx.tap()   # привычка: вечером и ночью снизу повторяют любой ритм
	elif state > St.CALLED and not day_said:
		day_said = true
		b.sway()
		Sfx.play_at("gondola_bell", b.bell_center(), -6.0)
		_neighbour_says(PUSHOK_DAY)
	else:
		return false
	b.rings += 1
	return true


## Внизу не спят: сумерки и ночь.
static func _awake() -> bool:
	return Game.is_dusk() or Game.is_night()


func _on_reply() -> void:
	Game.notify(REPLIED, COLOR)
	_neighbour_says(PUSHOK_REPLY)


func _take(p) -> void:
	state = St.DONE
	PlayDiary.act(p, "story", "gift")
	var left: int = p.inv.add(IDs.I.LIGHT_BUD, 1)
	if left > 0:
		ItemEntity.drop(IDs.I.LIGHT_BUD, left, p.global_position)
	p.tell(TAKEN, COLOR, IDs.I.LIGHT_BUD)
	Sfx.play("pickup", -4.0, 1.4)


## Крыльцо Пушка высоко над колокольчиком, облачко с земли не видно: слова идут ещё и строкой.
func _neighbour_says(line: String) -> void:
	var nb: YardNeighbour = World.yard_neighbour
	if nb == null or not is_instance_valid(nb) or not nb.visible:
		return
	nb.say(line)
	Game.notify(Village.note_pack(Village.NEIGHBOUR, line), COLOR_CAT)


static func _deep(p) -> bool:
	return p == null or not is_instance_valid(p) or p.dead \
			or FarmGoal._depth(World.world_to_cell(p.global_position)) > DEEP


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


# ------------------------------------------------------------------ ВЕРСИИ ЖИТЕЛЕЙ

## Версия жителя i для котика p — ключ каталога, по разу от каждого ("" — разговор идёт как обычно).
func theory(p, i: int) -> String:
	if state < St.CALLED or i < 0 or i >= THEORIES.size() or (told & (1 << i)) != 0 or not enabled():
		return ""
	if Village.marker(Game.village, i, p.inv) == "?":
		return ""   # принёс, что просили, — сначала задание
	told |= 1 << i
	var n: int = told_count()
	p.tell(ALL_TOLD if n == THEORIES.size() else Tr.pack(TOLD, [n, THEORIES.size()]), COLOR)
	return THEORIES[i]


func told_count() -> int:
	var n: int = 0
	for i in THEORIES.size():
		n += (told >> i) & 1
	return n


# ------------------------------------------------------------------ КАРТОЧКА «СЕЙЧАС»

## Вечер, снизу стучат: до рассвета карточка зовёт к колокольчику ({} — не зовёт).
func call_card(p) -> Dictionary:
	if state != St.CALLED or said != Game.day_number or not enabled() or _deep(p) or not World.yard_stands():
		return {}
	return _card("Ответь на стук", IDs.I.GARLAND, _bell_at(), 0,   # i18n: таблица
			Tr.s("Позвони в колокольчик под Большим деревом"))


## Следующий шаг истории для котика p, как у FarmGoal: "done" растёт от шага к шагу. Подарок → росток
## посажен → на него светит горелка → пока он растёт — спросить в Мурграде → раскрылся — лепесток к
## лапе в озере (к ней зовём и того, кто на стук не ответил, а цветок вырастил, и в любом краю, где есть
## озеро: двора и колокольчика там нет). {} — всё сделано.
func step(p) -> Dictionary:
	var home: bool = state >= St.ANSWERED and enabled() and World.yard_stands()
	if home and state == St.GIFT:
		return _card("Загляни под колокольчик", IDs.I.LIGHT_BUD, _bell_at(), 10, Tr.s("Там что-то светится"))   # i18n: таблица
	if home and state == St.DONE and Game.light_blooms <= 0:
		var next: Dictionary = _light_step(p)
		if not next.is_empty():
			return next
	var paw: Dictionary = _paw_step(p)
	if not paw.is_empty() or not home:
		return paw
	return _ask_step()


## Первый цветок раскрылся, и из озера тянется лапа (StarEcho): сорвать лепестки → отнести к воде.
## Дал первое имя — карточка замолкает: к лапе возвращаются и без неё.
func _paw_step(p) -> Dictionary:
	var echo: StarEcho = Game.star_echo
	if _hushed() or echo == null or not is_instance_valid(echo) or echo.bank == StarEcho.NO_BANK or not echo.enabled() \
			or not Game.star_song.awake or Game.star_song.color != 0:
		return {}
	var petal: int = StarEchoSong.petal(p.inv)
	if petal != 0:
		return _card("Отнеси лепесток к озеру", Herbarium.petal(petal), World.cell_to_world(echo.bank), 72,   # i18n: таблица
				Tr.s("Из воды тянется лапа: покажи ей цвет"), PAW_TITLE)
	for m in World.machines.values():
		var bud: LightBud = m as LightBud
		if bud != null and is_instance_valid(bud) and bud.bloom != 0 and bud.mine(p):
			return _card("Сорви лепестки", LightBud.petal_of(bud.bloom), bud.global_position, 70,   # i18n: таблица
					Tr.s("Цветок раскрылся: нажми E"), PAW_TITLE)
	for mask in Herbarium.ORDER:
		var stored: Dictionary = _stored(Herbarium.petal(mask))
		if not stored.is_empty():
			return _card("", Herbarium.petal(mask), Vector2.INF, 71, Tr.s("Из воды тянется лапа: покажи ей цвет"),
					PAW_TITLE).merged(stored, true)
	return {}


func _ask_step() -> Dictionary:
	if (told & (1 << Village.ELDER)) != 0 or World.village_npcs.size() <= Village.ELDER:
		return {}
	var elder = World.village_npcs[Village.ELDER]
	if elder == null or not is_instance_valid(elder):
		return {}
	return _card("Спроси, кто стучит", IDs.I.GARLAND, elder.home, 100,   # i18n: таблица
			Tr.s("Бабушка Мурлыка живёт в Мурграде давно и слышала этот стук"))


## Росток снизу: посадить и посветить на него. Горелка с углём — самый простой луч: четыре камня, две
## глины. {} — уже растёт, или ростка больше нет.
func _light_step(p) -> Dictionary:
	var bud: LightBud = _bud(p)
	if bud == null:
		if p.inv.count_of(IDs.I.LIGHT_BUD) > 0:
			return _card("Посади росток света", IDs.I.LIGHT_BUD, Vector2.INF, 20,   # i18n: таблица
					Tr.s("На траву или землю, над ростком — пустая клетка"))
		var lost: Dictionary = FarmGoal._lost(p, IDs.I.LIGHT_BUD)
		return {} if lost.is_empty() else _card("", IDs.I.LIGHT_BUD, Vector2.INF, 15, "").merged(lost, true)
	if bud.lit != 0:
		return {}
	var burner: Burner = _burner(bud)
	if burner == null:
		return _burner_step(p, bud)
	if ArcGoal.color_in(burner) == 0:
		return _fuel_step(p, burner)
	if not burner.enabled:
		return _card("Включи горелку", IDs.I.BURNER, burner.global_position, 54,   # i18n: таблица
				Tr.s("нажми E у горелки пустой лапой"))
	return _aim_step(burner, bud)


## Росток котика p, который ещё не раскрылся: под лучом — первым.
static func _bud(p) -> LightBud:
	var best: LightBud = null
	for m in World.machines.values():
		var bud: LightBud = m as LightBud
		if bud == null or not is_instance_valid(bud) or bud.bloom != 0 or not bud.mine(p):
			continue
		if best == null or (bud.lit != 0 and best.lit == 0):
			best = bud
	return best


## Ближняя к ростку горелка (null — рядом нет).
static func _burner(bud: LightBud) -> Burner:
	var best: Burner = null
	var best_far: int = NEAR + 1
	for m in World.machines.values():
		var b: Burner = m as Burner
		if b == null or not is_instance_valid(b) or b.permanent:
			continue
		var far: int = maxi(absi(b.cell.x - bud.cell.x), absi(b.cell.y - bud.cell.y))
		if far < best_far:
			best_far = far
			best = b
	return best


func _burner_step(p, bud: LightBud) -> Dictionary:
	var item: int = IDs.I.BURNER
	if p.inv.count_of(item) > 0:
		return _card("Поставь горелку у ростка", item, bud.global_position, 40,   # i18n: таблица
				Tr.s("Луч идёт прямо или наискосок — поставь её в один ряд с ростком"))
	var out: Dictionary = _card("", item, Vector2.INF, 30, Tr.s("Луч горелки растит росток света"))
	var lost: Dictionary = FarmGoal._lost(p, item)
	if not lost.is_empty():
		return out.merged(lost, true)
	var stored: Dictionary = _stored(item)
	if not stored.is_empty():
		return out.merged(stored, true)
	var stone: int = p.inv.count_of(IDs.I.STONE)
	var clay: int = p.inv.count_of(IDs.I.CLAY)
	var make: Dictionary = Game.burner_step_for(false, false, 0, stone, clay)
	out["done"] = 30 + mini(stone, Game.BURNER_STONE) + mini(clay, Game.BURNER_CLAY)
	return out.merged(make, true)


func _fuel_step(p, burner: Burner) -> Dictionary:
	var item: int = IDs.I.COAL
	if p.inv.count_of(item) > 0:
		return _card("Положи уголь в горелку", item, burner.global_position, 52,   # i18n: таблица
				Tr.s("Красный луч — будет красный цветок"))
	var stored: Dictionary = _stored(item)
	if not stored.is_empty():
		return _card("", item, Vector2.INF, 50, Tr.s("Топливо для горелки")).merged(stored, true)
	return _card("Накопай уголь", item, OreGoal.aim_at(p, item), 48, Tr.cap(OreGoal.words(p, item)))   # i18n: таблица


## Горелка горит, а росток в темноте: переставить её, повернуть или убрать то, что на пути.
func _aim_step(burner: Burner, bud: LightBud) -> Dictionary:
	var at: Vector2 = burner.global_position
	var to: Vector2i = bud.cell - burner.cell
	if to.x != 0 and to.y != 0 and absi(to.x) != absi(to.y):
		return _card("Переставь горелку", IDs.I.BURNER, at, 55,   # i18n: таблица
				Tr.s("Луч идёт прямо или наискосок — поставь её в один ряд с ростком"))
	if Beams.DIR[burner.dir & 7] != to.sign():
		return _card("Поверни горелку к ростку", IDs.I.BURNER, at, 56,   # i18n: таблица
				Tr.s("Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в росток"))
	return _card("Убери блоки перед лучом", IDs.I.BURNER, at, 57,   # i18n: таблица
			Tr.s("Между горелкой и ростком должно быть пусто"))


## Вещь лежит в сундуке у дома — взять оттуда ({} — не лежит). Тайник далёкой руины не в счёт: котик
## о нём ещё не знает, и подсказка увела бы его за горелкой на другой конец карты.
static func _stored(item: int) -> Dictionary:
	var c: Vector2i = Game.voyage.chest_with(item, _bell_at())
	var far: Vector2i = (c - World.beacon_cell).abs()
	if c.x < 0 or maxi(far.x, far.y) > ArcGoal.CHEST_CELLS:
		return {}
	return {"text": "%s · %s" % [Tr.s("Возьми из сундука"), Tr.s(DB.item_name(item))], "at": World.cell_to_world(c)}


static func _bell_at() -> Vector2:
	var b: YardBell = World.yard_bell
	return b.bell_center() if b != null and is_instance_valid(b) else World.cell_to_world(World.beacon_cell)


## "item" — вещь, которую копит шаг (FarmGoal, Voyage.store_step): пролог рюкзак не считает.
static func _card(text: String, icon: int, at: Vector2, done: int, detail: String, title: String = TITLE) -> Dictionary:
	return {"item": IDs.I.NONE, "title": title, "text": text, "icon": icon, "at": at, "done": done, "detail": detail}


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	if state == St.QUIET and rang == 0:
		return {}
	return {"state": state, "rang": rang, "said": said, "answered": answered, "calls": calls, "told": told}


func load_state(data: Variant) -> void:
	reset()
	if not (data is Dictionary):
		return
	state = clampi(_num(data, "state"), St.QUIET, St.DONE)
	rang = _num(data, "rang")
	said = _num(data, "said")
	answered = _num(data, "answered")
	calls = _num(data, "calls")
	told = _num(data, "told") & ((1 << THEORIES.size()) - 1)


static func _num(data: Dictionary, key: String) -> int:
	var v: Variant = data.get(key, 0)
	return maxi(0, int(v)) if v is int or v is float else 0
