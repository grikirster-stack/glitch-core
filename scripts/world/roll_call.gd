class_name RollCall
extends RefCounted
## Перекличка — глава 4 сквозной истории (docs/adr/0039-answer-me.md, «Перекличка»).
##
## Сигнал Радужного ядра — это позывной «Я здесь, отзовись!». За каждое сложенное письмо отвечает его автор
## (SevenLetters): огонёк своего цвета слетает к ядру и звенит своей нотой. Зовут по гамме мяу-пианино,
## поэтому того, кто промолчал, слышно: в гамме дырка. За котиком с двойником, с опозданием, звенит ещё
## кто-то — восьмой из дневника («Восьмой повторяет слово в слово, как эхо в пещере»). А потом снизу
## повторяют весь позывной, как в прологе (Knock): там слушают и учатся.
##
## Отозвались все семеро, а у лапы из озера поют семь голосов (StarEchoSong) — огоньки замолкают, и первым,
## сам, запевает тот, кто до сих пор только повторял: имя твоей рощи. «А кто восьмой?» — имя твоего котика.
##
## Песню услышали — открыта дорога в новый мир (road_open): туда летят из телескопа (MeetingPlace, глава 5).
## Зовут на прощание огоньки (invite_line), а вечером — карточка «Сейчас» (Knock). По сети летит каждый у своей
## линзы, а семечко там одно на всех (plant).
##
## Здесь правила и слова. Звук и рисунок у ядра — RollCallFx, огоньки на небе — телескоп (TelescopeView), у
## письма — журнал. Письма помнит Tech, имена — Game.star_song, ушёл ли сигнал — Game.signal_sends, а своё
## число одно: кого уже слышали (Game.signal_heard). По нему к ядру зовёт карточка «Сейчас» (call_card) —
## только когда отзовётся кто-то новый. По сети начинает тот, кто считает мир (Knock.Show.ROLL и SING), а
## видит и слышит каждый у себя.

const SEATS: int = 7
const ALL: int = (1 << SEATS) - 1
## Бит за семью местами круга (Game.signal_heard): котёнок уже запел первым, сам.
const SANG: int = 1 << SEATS
## Голос автора письма — маска света, по порядку SevenLetters.LANDS (таблица главы 3 в ADR-039): фонарщик
## белый, как снег; лекарь зелёный, как травы; мастер жёлтый, как окна; летун голубой, как небо; звонарь
## красный, как лава; вожак пурпурный, как черника; рудокоп синий, как кристалл. Нота — у цвета своя.
const VOICES: Array[int] = [7, 2, 3, 6, 1, 5, 4]
const COLOR: Color = Color(1.0, 0.92, 0.62)

# Строка ленты — не длиннее 140 знаков и без разгадки, пока не сложены письма (сценарий roll_call).
const GREENY_SAYS: String = "Бип! Я понял, что передать: «Я здесь, отзовись!»"   # i18n: таблица
const INVITE: String = "Теперь твоя очередь! Ночью загляни в телескоп и коснись наших огоньков."   # i18n: таблица
# TRANSLATORS: Первая семёрка зовёт в новый мир; {name} — имя рощи из слогов, которое придумал игрок: «Лу-лу»
const FLY: String = "Мы ждём тебя у рощи «{name}»! Ночью загляни в телескоп, коснись наших огоньков и лети."   # i18n: таблица
# TRANSLATORS: по сети: {who} — имя котика друга, {name} — имя рощи из слогов: «Лу-лу». Друг побывал в новом мире, зовёт и тебя
const SEED: String = "{who} сажает семечко у рощи «{name}»! Ночью загляни в телескоп, коснись огоньков и лети туда же."   # i18n: таблица
const NOBODY: String = "Пока тихо. Письма Первой семёрки — в других краях: сложишь письмо — автор отзовётся!"   # i18n: таблица
# TRANSLATORS: то же на сервере, который живёт в одном краю: письма приносит облёт планеты
const NOBODY_LAP: String = "Пока тихо: Первая семёрка далеко. Облети планету на котолёте — вдруг в окно залетит её письмо!"   # i18n: таблица
# TRANSLATORS: {n} — сколько котиков Первой семёрки отозвалось на сигнал, от 1 до 6
const SOME: String = "На перекличке {n} из 7! Кто молчит, видно в журнале: его письмо ещё не сложено."   # i18n: таблица
const SEVEN: String = "Вся Первая семёрка на связи! А котёнок пока только повторяет: он ещё учится."   # i18n: таблица
const SEVEN_LAKE: String = "Вся Первая семёрка на связи! А котёнок пока только повторяет. Научи его семи именам: лапа ждёт у озера."   # i18n: таблица
# TRANSLATORS: {name} — имя рощи из слогов, которое придумал игрок: «Лу-лу»
const SINGS: String = "«{name}!» Котёнок запел первым, сам! Это имя твоей рощи."   # i18n: таблица
const ASK: String = "А кто восьмой?"   # i18n: таблица
# TRANSLATORS: {who} — имя котика игрока, по сети — имена всех через запятую
const EIGHTH: String = "«А кто восьмой?» — спрашивает семёрка. {who}!"   # i18n: таблица
# TRANSLATORS: ответ на «А кто восьмой?», когда игрок не назвал своего котика
const YOU: String = "Это ты"   # i18n: таблица
# TRANSLATORS: облачко у огонька: котик Первой семёрки называет свой позывной (слово со звоночка): «Я — Искра!»
const HAIL: String = "Я — {name}!"   # i18n: таблица
# TRANSLATORS: облачко: семёрка здоровается с восьмым; {who} — имя котика игрока, несколько имён через запятую или «это ты»
const GREET: String = "Мур, {who}!"   # i18n: таблица
## Карточка «Сейчас»: к ядру зовут те же слова, что стоят в подписи под письмом (SevenLetters.SIGN).
const CARD_TITLE: String = "Кто отзовётся?"   # i18n: таблица
const CARD: String = "Пошли сигнал"   # i18n: таблица
# TRANSLATORS: {name} — позывной котика Первой семёрки, слово со звоночка: «Искра»
const CARD_ONE: String = "Держи E у Радужного ядра — отзовётся «{name}»!"   # i18n: таблица
# TRANSLATORS: {n} — сколько котиков Первой семёрки отзовётся впервые, от 2 до 7
const CARD_MANY: String = "Держи E у Радужного ядра — новых голосов будет {n}!"   # i18n: таблица
# TRANSLATORS: семь голосов — семь имён, которые игрок дал местам за озером; кто запоёт, не говорим: это сюрприз
const CARD_SONG: String = "Голосов теперь 7 из 7. Держи E у Радужного ядра — и слушай!"   # i18n: таблица
## Больше стольких имён в строку не пишем: на большом сервере котиков десятки.
const NAMES_MAX: int = 4

## Сценарий или съёмка просит перекличку: в остальных проверках сигнал уходит молча (Knock.staged).
static var staged: bool = false


## Есть ли перекличка в этой игре: там же, где письма и имена. Мастерская, глава кампании, мир со своим
## файлом, «Мир дня» и игра, которая началась не в Мурграде, живут без неё.
static func enabled() -> bool:
	if (Game.scenario_mode or TestEnv.active()) and not staged:
		return false
	return not Game.creative and not Game.editing and not Game.handmade and not Game.in_mission() \
			and not Game.on_paper and not WorldPack.active() and DailyTask.number() == 0 \
			and Game.voyage != null and Game.voyage.visited.has(Biomes.MEADOW)


## Чьё письмо у места seat: места идут по гамме (Herbarium.ORDER), а письма — по краям.
static func land_at(seat: int) -> int:
	return VOICES.find(mask_at(seat))


static func mask_at(seat: int) -> int:
	return Herbarium.ORDER[clampi(seat, 0, SEATS - 1)]


## Место автора письма land в кругу.
static func seat_of(land: int) -> int:
	return Herbarium.ORDER.find(VOICES[land]) if land >= 0 and land < VOICES.size() else -1


static func tone(seat: int) -> Color:
	return LightBud.tone_of(mask_at(seat))


## Где в кругу место seat: первый — наверху, дальше по часовой. Так же стоят звёзды в телескопе.
static func seat_dir(seat: int) -> Vector2:
	return Vector2.from_angle(TAU * float(seat) / float(SEATS) - PI * 0.5)


## Кто отзовётся: бит — место в кругу.
static func answers() -> int:
	var bits: int = 0
	for seat in SEATS:
		bits |= int(Tech.letter_done(land_at(seat))) << seat
	return bits


static func count(bits: int) -> int:
	var n: int = 0
	for seat in SEATS:
		n += (bits >> seat) & 1
	return n


## Имя рощи, которое котёнок споёт сам: он знает все семь голосов. Иначе пусто: он пока только повторяет.
static func song() -> Array[int]:
	var s: StarEchoSong = Game.star_song
	if s.color == 0 or s.words.size() < StarEchoSong.EXTRA:
		return []
	return s.tune(s.color)


## Огоньки семёрки на небе (телескоп, журнал): сигнал уже слышали — отзывается каждый, чьё письмо сложено.
static func lit() -> int:
	return answers() if Game.signal_sends > 0 else 0


## Круг на небе полный: посередине светится тот, кого искали.
static func gathered() -> bool:
	return lit() == ALL and not song().is_empty()


## Кто уже отзывался. Письмо, сложенное после сигнала, ждёт следующей переклички.
static func heard() -> int:
	return lit() & Game.signal_heard


## Седьмое имя позволяет котёнку запеть. Его голос услышат при следующем зове всей семёрки.
static func heard_song() -> bool:
	return (Game.signal_heard & (ALL | SANG)) == (ALL | SANG) and gathered()


## Открыта ли дорога в новый мир (глава 5): его песню слышали.
static func road_open() -> bool:
	return enabled() and heard_song()


## Семечко в новом мире (MeetingPlace): цвет песенки mask, один на всю игру. По сети сажает хост: клиент просит той
## же командой, что и об имени за озером (InvOp.NAME, форма StarEchoSong.SEED), и кто первый, того и цветок.
## Остальным — строка: цветок вырос и для них.
static func plant(p, mask: int) -> bool:
	if not road_open() or not Game.star_song.plant(mask):
		return false
	Chronicle.note("seed", Chronicle.nick_of(p))   # хроника мира
	if is_instance_valid(Game.star_echo):
		Game.star_echo.share()
	var said: String = Tr.pack(SEED, {"who": Chronicle.nick_of(p), "name": StarEchoSong.packed(song())})
	for h in Knock.heroes():
		if h != p:
			h.tell(said, LightBud.tone_of(mask))
	return true


# ------------------------------------------------------------------ КТО ОТЗОВЁТСЯ ВПЕРВЫЕ

## Кого на сигнал ещё не слышали: биты мест круга, а SANG — котёнок запоёт первым, сам.
static func fresh() -> int:
	var bits: int = answers()
	if bits == ALL and not song().is_empty():
		bits |= SANG
	return bits & ~Game.signal_heard


## Перекличка началась на этом экране: за этими голосами карточка больше не зовёт. sang — поёт и котёнок.
static func mark_heard(sang: bool) -> void:
	Game.signal_heard |= answers() | (SANG if sang else 0)


## Шаг карточки «Сейчас» (FarmGoal.early): ядро стоит и горит, а на сигнал отзовётся кто-то новый. Счёт зовов у
## каждого состава свой ("part"): сложил ещё письмо — позовёт в тот же день. {} — звать некого, или сигнал
## сейчас не послать: дуг мало, отсчёт уже идёт, котолёт заправляется, у ядра ещё поют.
static func call_card() -> Dictionary:
	if not enabled() or not Game.core_placed() or Game.core_next_arc() >= 0 or Game.relay_active \
			or Game.voyage.fueling or RollCallFx.playing():
		return {}
	var who: int = fresh()
	if who == 0:
		return {}
	return {"item": IDs.I.NONE, "title": CARD_TITLE, "text": CARD, "icon": IDs.I.RAINBOW_CORE,
			"at": World.cell_to_world(Game.core_cell), "done": 0, "detail": _who_answers(who), "part": "signal%d" % who}


static func _who_answers(who: int) -> String:
	if (who & SANG) != 0:
		return Tr.s(CARD_SONG)
	if count(who) > 1:
		return Tr.f(CARD_MANY, {"n": count(who)})
	for seat in SEATS:
		if (who >> seat) & 1:
			return Tr.f(CARD_ONE, {"name": Lore.letter_author(land_at(seat))["callsign"]})
	return ""


# ------------------------------------------------------------------ СИГНАЛ УШЁЛ

## Удержание кончилось (Game._signal_finish): тот, кто считает мир, начинает перекличку у себя, а по сети —
## и у каждого.
static func begin() -> void:
	if not enabled():
		return
	var tune: Array[int] = []
	if answers() == ALL:
		tune = song()
	Game.knock.roll(tune)
	if Game.signal_sends <= 1:
		NetCoop.team_notify(Village.note_pack(Village.GREENIE, GREENY_SAYS), Knock.COLOR_CAT)


## Имя рощи в точке события сети: цвет и число слогов. Место в нём не нужно — где ядро, клиент знает сам.
static func pack_tune(tune: Array[int]) -> Vector2:
	return Vector2(float(tune[0]), float(tune.size())) if not tune.is_empty() else Vector2.ZERO


static func unpack_tune(at: Vector2) -> Array[int]:
	var tune: Array[int] = []
	var mask: int = roundi(at.x)
	if mask >= 1 and mask <= 7:
		for i in clampi(roundi(at.y), 2, 3):
			tune.append(mask)
	return tune


## Строка после круга: сколько отозвалось и что дальше.
static func line(bits: int) -> String:
	var n: int = count(bits)
	if n == 0:
		return NOBODY_LAP if Game.voyage.planet_locked() else NOBODY
	if n < SEATS:
		return Tr.pack(SOME, {"n": n})
	# Лапа ждёт там, где уже расцвёл первый цветок света (StarEcho).
	return SEVEN_LAKE if Game.star_song.awake else SEVEN


## «Лу-лу!» — слоги словами каталога: получатель споёт имя на своём языке.
static func sings_line(tune: Array[int]) -> String:
	return Tr.pack(SINGS, {"name": StarEchoSong.packed(tune)})


## Огоньки улетают и зовут за собой: к телескопу, а спел котёнок — сразу к роще. tune — его песня.
static func invite_line(tune: Array[int]) -> String:
	return Tr.pack(FLY, {"name": StarEchoSong.packed(tune)}) if not tune.is_empty() and road_open() else INVITE


static func eighth_line() -> String:
	return Tr.pack(EIGHTH, {"who": Tr.join(names())})


static func greeting() -> String:
	return Tr.pack(GREET, {"who": Tr.join(names(true))})


## Кто восьмой: котики, которые сейчас в игре. Имени никто не дал — «Это ты» (middle — посреди фразы).
static func names(middle: bool = false) -> Array:
	var out: Array = []
	for h in Knock.heroes():
		var nick: String = Chronicle.nick_of(h)
		if nick not in ["", Profile.DEFAULT_NICK, Profile.default_nick()]:
			out.append(nick)
	if out.is_empty():
		return [Tr.word(YOU, middle)]
	if out.size() > NAMES_MAX:
		out = out.slice(0, NAMES_MAX)
		out.append("…")
	return out
