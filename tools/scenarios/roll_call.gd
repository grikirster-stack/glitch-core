extends ScenarioBase
## Перекличка (RollCall, RollCallFx; ADR-039, глава 4): на сигнал Радужного ядра отвечают те, чьи письма сложены.
##  * первый сигнал — ядром, как играют: позывной «два коротких, длинный», семь мест молчат, снизу повторяют;
##    в ленте — слова Зелёнчика и чем оживить перекличку;
##  * три письма — три огонька, по гамме, каждый со своей нотой и позывным; промолчал — в гамме дырка; за
##    котиком с двойником с опозданием звенит ещё кто-то;
##  * семь писем, а имён нет — семёрка в сборе, снизу пока только повторяют;
##  * семь писем и семь имён — все замолкают, котёнок поёт имя рощи сам, роща на горизонте мигает, «А кто
##    восьмой?» — имя котика; имени нет — «Это ты»;
##  * отзовётся кто-то новый, а ядро горит — карточка «Сейчас» через минуту зовёт к нему и говорит, кто; на
##    день — один раз; послушали — молчит; семь имён за озером — зовёт ещё раз; ночью, под землёй и когда
##    сигнал не послать, не зовёт; котолёт ждёт — зовёт, а о прочих делах молчит;
##  * котёнок спел — на прощание зовут к роще, а под вечер карточка ведёт к ближнему телескопу: к Звёздочке или к
##    карте в котолёте; посадил там семечко — молчит;
##  * телескоп ночью и журнал показывают, кто отозвался; говорят об этом один раз; чем позвать, сказано в
##    подписи под письмом;
##  * где переклички нет: проверки, мастерская, игра не из Мурграда; мир сменился — она прервалась; загрузка и
##    перелёт её не начинают, а кого уже слышали — помнят;
##  * имя рощи доезжает по сети в точке события; строки влезают в ленту на шести языках и до писем не
##    говорят, кто стучит.

const SLOT: String = "roll_call_scn"
const LINES_MAX: int = 140
## Чего нельзя сказать, пока письма не сложены (ADR-039, правило 6).
const SECRETS: Array[String] = ["котён", "кошк", "луминар", "погиб", "страш", "злой", "злая"]
## Карточка к телескопу: у Звёздочки и в кабине котолёта.
const LOOK: String = "Загляни в телескоп Звёздочки"
const MAP: String = "Открой карту в котолёте"

var _slot0: String = ""
var _nick0: String = ""
var _seed0: int = 0
var _diary: PlayDiary = null


func run() -> void:
	_slot0 = Save.slot
	Save.slot = SLOT
	_nick0 = player.nick
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	_diary = PlayDiary.new()
	_diary.hero = player
	_diary.start()
	Game.time_of_day = 0.3
	_texts()
	_by_wire()
	_where_not()
	RollCall.staged = true
	await _first_signal()
	await _three_letters()
	await _seven_letters()
	await _kitten_sings()
	await _card_calls()
	_sky_and_journal()
	await _heard()
	await _cut_short()
	_done()


func _done() -> void:
	RollCall.staged = false
	RollCallFx.stop()
	_diary.stop()
	player.nick = _nick0
	clear_input()
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	Game.reset_run()
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

## Сложить письма краёв lands, остальные — не начаты.
func _fold(lands: Array) -> void:
	var pages: Array = []
	for land in lands:
		for part in SevenLetters.PARTS:
			pages.append(SevenLetters.page(int(land), part))
	Tech.read_chapters = pages


## Роща «Лу-лу» и ещё words имён за озером.
func _names(words: int) -> void:
	var song: StarEchoSong = Game.star_song
	song.load_state({"color": 1, "beats": 2, "worked": StarEchoSong.ALL_WORK}, false)
	for i in words:
		var mask: int = [2, 4, 3, 6, 5, 7][i]
		song.learn(i + 1, mask, StarEchoSong.compose(mask, 1, 2))


## Сигнал ушёл — сразу, без удержания.
func _signal() -> RollCallFx:
	UI.hud.clear_notes()
	Game._signal_finish()
	return RollCallFx.live if RollCallFx.playing() else null


## Прокрутить перекличку быстрее, чем она идёт: до события what или до конца.
func _spin(what: int = -1) -> void:
	while RollCallFx.playing():
		var fx: RollCallFx = RollCallFx.live
		if what >= 0 and fx.struck > 0 and int(fx.score[fx.struck - 1][1]) == what:
			return
		fx._process(0.05)
	await await_frame()


## События партитуры без времени: [[что, какой], …].
func _steps(fx: RollCallFx) -> Array:
	return fx.score.map(func(step: Array) -> Array: return [int(step[1]), int(step[2])])


func _seat_time(fx: RollCallFx, seat: int) -> float:
	for step in fx.score:
		if int(step[1]) == RollCallFx.SEAT and int(step[2]) == seat:
			return float(step[0])
	return -1.0


func _told(key: String) -> int:
	return int(_diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS[key], 0))


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


# ---------------------------------------------------------------- СЛОВА И СЕТЬ

func _texts() -> void:
	var language: String = Tr.language()
	var long: Array = []
	var told: Array = []
	var wide: Array = []
	for i in RollCall.NAMES_MAX:
		wide.append("Мурлыкин%08d" % i)
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var early: Array = [Village.note_pack(Village.GREENIE, RollCall.GREENY_SAYS), RollCall.NOBODY, RollCall.NOBODY_LAP, RollCall.INVITE,
				Tr.pack(RollCall.SOME, {"n": 6})]
		var late: Array = [RollCall.SEVEN, RollCall.SEVEN_LAKE, RollCall.sings_line([1, 1, 1] as Array[int]),
				Tr.pack(RollCall.FLY, {"name": StarEchoSong.packed([6, 6, 6] as Array[int])}),
				Tr.pack(RollCall.SEED, {"who": wide[0], "name": StarEchoSong.packed([6, 6, 6] as Array[int])}),
				Tr.pack(RollCall.EIGHTH, {"who": Tr.join(wide)})]
		for text in early + late:
			var shown: String = Tr.shown(String(text))
			if shown.length() > LINES_MAX + 30 or not fits_feed(shown):
				long.append("%s: %s" % [lang, shown])
			if lang == Tr.SOURCE and text != late[-1] and shown.length() > LINES_MAX:
				long.append("%d: %s" % [shown.length(), shown])
			for word in SECRETS:
				if lang == Tr.SOURCE and early.has(text) and shown.to_lower().contains(word):   # i18n: регистр — ищем по русским словам
					told.append(shown)
		for text in [RollCall.CARD_TITLE, RollCall.CARD, HUD.HINT_BEACON, Tr.f(RollCall.CARD_ONE, {"name": ""}),
				Tr.f(RollCall.CARD_MANY, {"n": 7}), Tr.s(RollCall.CARD_SONG), Knock.MEET_TITLE, LOOK, MAP]:
			var shown: String = Tr.s(text)
			if text in [RollCall.CARD_TITLE, RollCall.CARD, Knock.MEET_TITLE, LOOK, MAP] \
					and shown.split(" ", false).size() > HUD.CARD_WORDS:
				long.append("%s, карточка: %s" % [lang, shown])
			if lang != Tr.SOURCE and has_cyrillic(shown):
				long.append("%s, без перевода: %s" % [lang, shown])
			for word in SECRETS:
				if lang == Tr.SOURCE and shown.to_lower().contains(word):   # i18n: регистр — ищем по русским словам
					told.append(shown)
	Tr.set_language(language, false)
	ok("строки переклички влезают в ленту, а слова карточки — в карточку на всех языках", long.is_empty(),
			" | ".join(PackedStringArray(long)))
	ok("пока письма не сложены, не сказано, кто стучит", told.is_empty(), " | ".join(PackedStringArray(told)))
	var voices: Array = range(RollCall.SEATS).map(func(seat: int) -> String:
		return "%s %s" % [SevenLetters.ROLES[RollCall.land_at(seat)], StarEchoSong.SYLLABLES[seat]])
	ok("голоса — по таблице истории: звонарь ЛУ, лекарь НА, рудокоп МИ, мастер РА, летун МУР, вожак ЛЯ, фонарщик ВИ",
			voices == ["звонарь Лу", "лекарь На", "рудокоп Ми", "мастер Ра", "летун Мур", "вожак Ля", "фонарщик Ви"], str(voices))
	var back: Array = []
	for land in SevenLetters.LANDS.size():
		if RollCall.land_at(RollCall.seat_of(land)) != land:
			back.append(land)
	ok("у каждого письма своё место в кругу", back.is_empty() and RollCall.seat_of(-1) == -1 and RollCall.seat_of(8) == -1, str(back))


## Клиенту имя рощи приносит точка события: старый клиент её не читает.
func _by_wire() -> void:
	var bad: Array = []
	for mask in range(1, 8):
		for beats in [2, 3]:
			var tune: Array[int] = []
			for i in beats:
				tune.append(mask)
			var wire: PackedByteArray = NetCodec.encode_fx(RollCall.pack_tune(tune), NetCodec.Fx.KNOCK, Knock.Show.SING << Knock.SHOW_SHIFT)
			if RollCall.unpack_tune(NetCodec.decode_event(wire).get("pos", Vector2.ZERO)) != tune:
				bad.append([mask, beats])
	ok("имя рощи доезжает по сети: семь голосов, два и три слога", bad.is_empty()
			and RollCall.unpack_tune(Vector2.ZERO).is_empty() and RollCall.unpack_tune(Vector2(99.0, 7.0)).is_empty(), str(bad))
	ok("вид показа помещается в байт события", Knock.Show.SING <= 15, str(Knock.Show.SING))


func _where_not() -> void:
	_fold([0])
	ok("в проверках сигнал уходит молча", not RollCall.enabled() and _signal() == null)
	RollCall.staged = true
	var home: bool = RollCall.enabled()
	Game.creative = true
	var workshop: bool = RollCall.enabled()
	Game.creative = false
	var visited: PackedStringArray = Game.voyage.visited
	Game.voyage.visited = PackedStringArray([Biomes.SNOW])
	var other: bool = RollCall.enabled()
	Game.voyage.visited = visited
	RollCall.staged = false
	ok("перекличка — где есть письма: дома да, в мастерской и в игре не из Мурграда нет", home and not workshop and not other,
			"дома %s, мастерская %s, край дня %s" % [home, workshop, other])
	Game.reset_run()


# ---------------------------------------------------------------- ПЕРВЫЙ СИГНАЛ

func _first_signal() -> void:
	Game.reset_run()
	Game.time_of_day = 0.3
	stand_in_corridor(4)
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	clear_cells(cell + Vector2i(-1, -6), cell + Vector2i(1, 0))
	ok("ядро стоит", put_machine("RainbowCore", cell, 0) != null and Game.core_placed())
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(color)
	UI.hud.clear_notes()
	ok("ядро запущено", Game.core_launch(), Game.core_block_text())
	Game.relay_timer = 0.05
	ok("сигнал ушёл — началась перекличка", await wait_until(func() -> bool: return RollCallFx.playing(), 3.0)
			and Game.signal_sends == 1)
	var fx: RollCallFx = RollCallFx.live
	if fx == null:
		return
	ok("ядро стучит позывной: два коротких и длинный", _steps(fx).slice(0, 3) == [[RollCallFx.CALL, 0], [RollCallFx.CALL, 0], [RollCallFx.CALL, 1]],
			str(_steps(fx).slice(0, 3)))
	ok("узел — над ядром", fx.global_position == World.cell_to_world(cell))
	ok("в ленте — что передаёт Зелёнчик", await wait_until(func() -> bool: return note_has("Зелёнчик: Бип! Я понял, что передать"), 2.0), _notes())
	var steps: Array = _steps(fx)
	ok("молчат все семеро, а снизу повторяют позывной", fx.answers == 0
			and steps.slice(3, 10) == range(7).map(func(k: int) -> Array: return [RollCallFx.SEAT, k])
			and steps.slice(10, 13) == [[RollCallFx.ECHO, 0], [RollCallFx.ECHO, 0], [RollCallFx.ECHO, 1]], str(steps))
	var most: float = fx.length()
	ok("перекличка без ответов недолгая", most < 16.0, "%.1f с" % most)
	ok("прошла и сама закончилась", await wait_until(func() -> bool: return not RollCallFx.playing(), most + 3.0))
	ok("в ленте — чем её оживить", note_has("Письма Первой семёрки — в других краях"), _notes())
	ok("на небе пока темно, в дневнике игры тоже пусто", RollCall.lit() == 0 and _told("roll_call") == 0)


# ---------------------------------------------------------------- ОТВЕЧАЮТ

func _three_letters() -> void:
	# Звонарь (ЛУ), фонарщик (ВИ) и котик с двойником; он и сам звонарь или фонарщик — тогда ещё лекарь.
	var twin: int = SevenLetters.ROLES.find(String(Lore.impostor["role"]))
	var lands: Array = [4, 0, twin if twin not in [4, 0] else 1]
	_fold(lands)
	var seats: Array = lands.map(func(land: int) -> int: return RollCall.seat_of(land))
	seats.sort()
	var fx: RollCallFx = _signal()
	ok("второй сигнал — снова перекличка", fx != null and Game.signal_sends == 2)
	if fx == null:
		return
	ok("Зелёнчик второй раз не объясняет", not note_has("Я понял, что передать"), _notes())
	var said: Array = []
	while RollCallFx.playing() and fx.struck < fx.score.size():
		var had: String = "".join(fx._said)
		fx._process(0.05)
		if "".join(fx._said) != had:
			said.append("".join(fx._said))
	await await_frame()
	ok("отозвались трое, по гамме", fx.rang == seats, "%s, ждали %s" % [str(fx.rang), str(seats)])
	var calls: Array = []
	for seat in seats:
		var sign: String = String(Lore.letter_author(RollCall.land_at(seat))["callsign"])
		calls.append("Я — %s!" % sign)
		if RollCall.land_at(seat) == twin:
			calls.append("…%s…" % sign)
	ok("каждый назвал свой позывной из письма, а двойник повторил слово в слово", said == calls, "%s, ждали %s" % [str(said), str(calls)])
	var tones: Array = seats.map(func(seat: int) -> float: return RollCallFx._note(seat))
	var up: Array = tones.duplicate()
	up.sort()
	ok("нота за нотой выше, цвет у каждого свой", tones == up and is_equal_approx(RollCallFx._note(4), 1.0)
			and RollCall.tone(seats[0]) != RollCall.tone(seats[2]), str(tones))
	var hole: int = range(7).filter(func(k: int) -> bool: return not seats.has(k) and k < 6)[0]
	ok("промолчал — в гамме короткая дырка", is_equal_approx(_seat_time(fx, hole + 1) - _seat_time(fx, hole), RollCallFx.SILENT)
			and RollCallFx.VOICE > RollCallFx.SILENT)
	var double: int = RollCall.seat_of(twin)
	var late: Array = fx.score.filter(func(step: Array) -> bool: return int(step[1]) == RollCallFx.TWIN)
	ok("за котиком с двойником звенит ещё кто-то, с опозданием", late.size() == 1 and int(late[0][2]) == double
			and is_equal_approx(float(late[0][0]) - _seat_time(fx, double), RollCallFx.TWIN_LATE), str(late))
	ok("в ленте — сколько отозвалось и где узнать про остальных", note_has("На перекличке 3 из 7! Кто молчит, видно в журнале"), _notes())
	ok("в дневнике игры — отметка", _told("roll_call") == 1)
	_spin()


func _seven_letters() -> void:
	_fold(range(7))
	_names(3)
	var fx: RollCallFx = _signal()
	ok("семь писем, а имён три — котёнок ещё не поёт", fx != null and fx.tune.is_empty() and fx.answers == RollCall.ALL
			and RollCall.song().is_empty() and not RollCall.gathered())
	if fx == null:
		return
	var steps: Array = _steps(fx)
	_spin()
	ok("отозвались все семь, снизу повторили", fx.rang == range(7) and steps.has([RollCallFx.ECHO, 1]) and not steps.has([RollCallFx.SING, 0]))
	ok("в ленте — семёрка на связи и что осталось", note_has("Вся Первая семёрка на связи") and note_has("лапа ждёт у озера"), _notes())
	Game.star_song.load_state({}, false)
	ok("цветка света ещё не было — о лапе ни слова", RollCall.line(RollCall.ALL) == RollCall.SEVEN)


# ---------------------------------------------------------------- КОТЁНОК ПОЁТ САМ

func _kitten_sings() -> void:
	_fold(range(7))
	_names(6)
	player.nick = "Мурка"
	stand_in_corridor(4)
	ok("семь писем и семь имён", RollCall.answers() == RollCall.ALL and RollCall.song() == [1, 1], str(RollCall.song()))
	var fx: RollCallFx = _signal()
	if fx == null:
		ok("перекличка началась", false)
		return
	var tail: Array = _steps(fx).filter(func(step: Array) -> bool: return int(step[0]) > RollCallFx.ECHO or int(step[0]) == RollCallFx.ECHO)
	ok("после семерых — тишина, его песня, семеро подхватывают, «А кто восьмой?»", tail == [[RollCallFx.HUSH, 0], [RollCallFx.SING, 0],
			[RollCallFx.SING, 1], [RollCallFx.JOIN, 0], [RollCallFx.JOIN, 1], [RollCallFx.SAY, 1], [RollCallFx.ASK, 0],
			[RollCallFx.EIGHTH, 0], [RollCallFx.LEAVE, 0]], str(tail))
	_spin(RollCallFx.SEAT)
	ok("отозвался красный голос — мигает и роща, которую им назвали", fx.rang == [0] and Game.star_echo.voice_shape == 0
			and Game.star_echo.echo_pulse > 0.9, "%s, форма %d, %.2f" % [str(fx.rang), Game.star_echo.voice_shape, Game.star_echo.echo_pulse])
	fx._process(fx._seat_at[1] - fx._t + 0.01)
	ok("зелёный — мигает озеро", fx.rang == [0, 1] and Game.star_echo.voice_shape == Game.star_song.shape_for(2), str(Game.star_echo.voice_shape))
	_spin(RollCallFx.HUSH)
	var bright: float = float(fx._star(0)[1])
	for i in 24:
		fx._process(0.05)
	ok("все замолчали: огоньки притухли", bright > 0.9 and float(fx._star(0)[1]) < 0.5 and fx._t < fx._wake_at,
			"%.2f → %.2f" % [bright, float(fx._star(0)[1])])
	_spin(RollCallFx.SING)
	ok("первым запел котёнок: открылись глаза, роща на горизонте мигнула", fx._wake_at < INF and fx._voice > 0.9
			and Game.star_echo.echo_pulse > 0.9, "%.2f, роща %.2f" % [fx._voice, Game.star_echo.echo_pulse])
	ok("поёт по слогам", "".join(fx._said) == "Лу…", str(fx._said))
	_spin(RollCallFx.JOIN)
	ok("спел — и семеро подхватили", "".join(fx._said) == "Лу-лу!" and fx._join > 0.9, str(fx._said))
	_spin(RollCallFx.ASK)
	ok("в ленте — имя рощи", note_has("«Лу-лу!» Котёнок запел первым, сам! Это имя твоей рощи."), _notes())
	ok("в кругу вопрос", " ".join(fx._said) == "А кто восьмой?" and fx._said_till > fx._t, str(fx._said))
	_spin(RollCallFx.EIGHTH)
	ok("восьмой — имя котика: в кругу и в ленте", " ".join(fx._said) == "Мур, Мурка!"
			and note_has("«А кто восьмой?» — спрашивает семёрка. Мурка!"), "%s, %s" % [str(fx._said), _notes()])
	ok("в дневнике игры — песня и восьмой", _told("kitten_song") == 1 and _told("eighth") == 1)
	var lamp: Dictionary = fx._light
	var glows: bool = World._extra_lights.any(func(e: Dictionary) -> bool: return is_same(e, lamp))
	var most: float = fx.length()
	_spin()
	await await_frame()
	ok("огоньки светят, как лампа, и уносят свет с собой", glows and not lamp.is_empty()
			and not World._extra_lights.any(func(e: Dictionary) -> bool: return is_same(e, lamp)))
	ok("вся сцена — меньше минуты", most < 40.0 and not RollCallFx.playing(), "%.1f с" % most)
	ok("на прощание зовут к роще, а не просто к телескопу", RollCall.road_open() and note_has("Мы ждём тебя у рощи «Лу-лу»!")
			and not note_has(RollCall.INVITE), _notes())
	player.nick = Profile.DEFAULT_NICK
	ok("имени котику не дали — «Это ты»", RollCall.names() == [Tr.word(RollCall.YOU)]
			and Tr.shown(RollCall.eighth_line()).ends_with("Это ты!") and Tr.shown(RollCall.greeting()) == "Мур, это ты!",
			Tr.shown(RollCall.eighth_line()))
	# Спокойный показ и далёкий котик: сцена проходит так же.
	GlitchFx.calm = true
	player.global_position += Vector2(1600.0, 0.0)
	fx = _signal()
	_spin()
	GlitchFx.calm = false
	stand_in_corridor(4)
	ok("«Меньше глитча», котик далеко — строки те же", fx != null and note_has("Котёнок запел первым") and note_has("А кто восьмой?"), _notes())


# ---------------------------------------------------------------- КАРТОЧКА ЗОВЁТ К ЯДРУ

## Позовёт ли карточка «Сейчас» вне очереди (FarmGoal.early): подождать минуту и спросить ещё раз. bound — котолёт
## готов и ждёт героя. Кадров между вопросами нет: карточку в это же время спрашивает и HUD.
func _called(bound: bool = false) -> Dictionary:
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0
	if not FarmGoal.early(player, bound).is_empty():
		return {"text": "сразу, без минуты ожидания"}
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	return FarmGoal.early(player, bound)


func _to_signal(step: Dictionary) -> bool:
	return String(step.get("text", "")) == RollCall.CARD


func _card_calls() -> void:
	var core_at: Vector2 = World.cell_to_world(Game.core_cell)
	Game.time_of_day = 0.3
	FarmGoal.reset()
	ok("всех, кто отзовётся, уже слышали — к ядру не зовём", RollCall.fresh() == 0 and _called().is_empty(),
			"%d, ждут %d" % [Game.signal_heard, RollCall.fresh()])
	Game.signal_heard = 0
	_fold([4])
	var step: Dictionary = _called()
	ok("сложил письмо, а ядро горит — через минуту карточка зовёт к нему и говорит, кто отзовётся", _to_signal(step)
			and step["title"] == RollCall.CARD_TITLE and step["at"] == core_at
			and String(step["detail"]).contains("отзовётся «%s»!" % Lore.letter_author(4)["callsign"]), str(step))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	var stays: bool = _to_signal(FarmGoal.early(player))
	Game.game_time += 6.0
	ok("постояла минуту и ушла", stays and FarmGoal.early(player).is_empty())
	ok("в тот же день о том же больше не зовём", _called().is_empty())
	_fold([4, 0])
	step = _called()
	ok("сложил ещё одно — зовёт в тот же день: новых голосов уже два", _to_signal(step)
			and String(step["detail"]).contains("новых голосов будет 2!"), str(step))
	Game.day_number += 1
	ok("не послал — назавтра зовёт снова", _to_signal(_called()))
	UI.hud._compute_tracker()
	ok("в карточке — «Пошли сигнал», стрелка ведёт к ядру, а в подсказке — что нажать", UI.hud.card_text == "Пошли сигнал"
			and UI.hud.card_at == core_at and UI.hud.tracker_title == "Кто отзовётся?"
			and UI.hud.tracker_detail.begins_with("Держи E у Радужного ядра"), "%s | %s | %s" % [UI.hud.card_text,
			UI.hud.tracker_title, UI.hud.tracker_detail])
	Game.day_number += 1
	ok("сигнал ушёл — пока у ядра звенят, карточка молчит", _signal() != null and RollCall.call_card().is_empty())
	_spin()
	ok("послушали — больше не зовёт", RollCall.fresh() == 0 and _called().is_empty())
	_card_song()
	_card_hush()
	await _core_plate()
	FarmGoal.reset()


## Письма сложены, а имена за озером появились позже: сигнал зовёт ещё раз — ради песни.
func _card_song() -> void:
	_fold(range(7))
	_names(3)
	_signal()
	_spin()
	ok("вся семёрка отозвалась, а имён за озером три — звать не за чем", RollCall.fresh() == 0)
	_names(6)
	var step: Dictionary = _called()
	ok("научил семи именам — зовёт послушать, а кто запоёт, не говорит", _to_signal(step)
			and step["detail"] == RollCall.CARD_SONG and not String(step["detail"]).to_lower().contains("котён"), str(step))   # i18n: регистр
	ok("запел котёнок — и о нём карточка помнит", _signal() != null and (Game.signal_heard & RollCall.SANG) != 0)
	_spin()
	Game.day_number += 1
	ok("спел — больше не зовёт", RollCall.fresh() == 0 and _called().is_empty())
	_card_road()


## Дорога в новый мир открыта: под вечер карточка ведёт к телескопу, который ближе, пока там не посажено семечко.
func _card_road() -> void:
	var look: VillageHouse = World.house_of(Village.STARGAZER)
	ok("дорога открыта, а телескоп есть у Звёздочки", RollCall.road_open() and look != null)
	if look == null:
		return
	Game.time_of_day = 0.55
	var near_night: float = Game.seconds_to_night()
	var step: Dictionary = _called()
	ok("под вечер — к телескопу Звёздочки, а в подсказке роща", near_night > 0.0 and near_night < Knock.MEET_SOON
			and step.get("text") == LOOK and step.get("at") == look.door_pos() and step.get("title") == Knock.MEET_TITLE
			and String(step.get("detail", "")).contains("лети к роще «Лу-лу»"), "до ночи %.0f с: %s" % [near_night, step])
	ok("на день — один раз", _called().is_empty())
	Game.voyage._land_rocket()
	Game.day_number += 1
	player.global_position = Game.voyage.rocket.door_pos()
	step = _called()
	ok("котолёт на площадке ближе — к карте в его кабине", step.get("text") == MAP and step.get("at") == Game.voyage.rocket.door_pos(), str(step))
	UI.hud._compute_tracker()
	ok("на карточке — те же слова и стрелка к котолёту", UI.hud.card_text == MAP and UI.hud.card_at == Game.voyage.rocket.door_pos()
			and UI.hud.tracker_title == "Точка сбора" and UI.hud.tracker_detail.contains("Коснись огоньков"), "%s | %s | %s" % [
			UI.hud.card_text, UI.hud.tracker_title, UI.hud.tracker_detail])
	Game.day_number += 1
	player.global_position = look.door_pos()
	step = _called()
	ok("в гостях у Звёздочки — к её телескопу", step.get("text") == LOOK, str(step))
	Game.day_number += 1
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var night: Dictionary = _called()
	Game.time_of_day = 0.55
	var waits: bool = _called().get("text") == LOOK
	Game.day_number += 1
	var planted: bool = Game.star_song.plant(Beams.R)
	ok("ночью не начинает, посадил семечко — больше не зовёт", night.is_empty() and waits and planted and _called().is_empty(), str(night))
	Game.star_song.gift = 0
	Game.voyage.rocket_cell = Vector2i(-1, -1)
	Game.voyage._sync_rocket_node()
	stand_in_corridor(4)
	Game.time_of_day = 0.3


## Когда к сигналу не зовут: послать его сейчас нельзя или не время.
func _card_hush() -> void:
	Game.signal_heard = 0
	var loud: Array = []
	var arcs: int = Game.core_arcs
	Game.core_arcs = arcs & (arcs - 1)
	if not RollCall.call_card().is_empty():
		loud.append("дуг мало")
	Game.core_arcs = arcs
	var core: Vector2i = Game.core_cell
	Game.core_cell = Vector2i(-1, -1)
	if not RollCall.call_card().is_empty():
		loud.append("ядра нет")
	Game.core_cell = core
	Game.relay_active = true
	if not RollCall.call_card().is_empty():
		loud.append("отсчёт уже идёт")
	Game.relay_active = false
	Game.voyage.fueling = true
	if not RollCall.call_card().is_empty():
		loud.append("котолёт заправляется")
	Game.voyage.fueling = false
	RollCall.staged = false
	if not RollCall.call_card().is_empty():
		loud.append("переклички в этой игре нет")
	RollCall.staged = true
	ok("сигнал сейчас не послать — не зовём", loud.is_empty() and not RollCall.call_card().is_empty(), str(loud))
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var night: Dictionary = _called()
	Game.time_of_day = 0.3
	var at: Vector2 = player.global_position
	player.global_position = World.cell_to_world(Vector2i(World.beacon_cell.x, World.surface[World.beacon_cell.x] + FarmGoal.EARLY_DEEP + 2))
	var deep: Dictionary = _called()
	player.global_position = at
	ok("ночью и под землёй — тоже: до утра ядро подождёт", night.is_empty() and deep.is_empty(), "%s | %s" % [night, deep])
	ok("а выбрался утром — зовёт", _to_signal(_called()))
	# Котолёт готов и ждёт героя: дома дел больше нет, но услышать, кто отзовётся, ещё можно.
	Game.day_number += 1
	ok("котолёт ждёт — к сигналу зовём и тогда", _to_signal(_called(true)))
	Game.signal_heard = RollCall.ALL | RollCall.SANG
	Knock.staged = true
	Game.knock.state = Knock.St.GIFT
	var gift: Dictionary = _called()
	FarmGoal.reset()
	var bound: Dictionary = _called(true)
	Knock.staged = false
	Game.knock.reset()
	ok("котолёт ждёт — о прочих делах молчим", not gift.is_empty() and not _to_signal(gift) and bound.is_empty(),
			"%s | %s" % [gift, bound])


## Плашка у ядра называет дело теми же словами, что письмо и карточка.
func _core_plate() -> void:
	ok("встали у ядра", stand_beside(Game.core_cell))
	player.inv.selected = empty_slot()
	aim(World.cell_to_world(Game.core_cell))
	await wait(0.3)
	ok("у готового ядра плашка — послать сигнал", UI.hud.hint_text == UI.hud.HINT_BEACON
			and UI.hud.hint_text.contains("послать сигнал"), UI.hud.hint_text)
	stand_in_corridor(4)


# ---------------------------------------------------------------- НЕБО И ЖУРНАЛ

func _sky_and_journal() -> void:
	var view: TelescopeView = UI.telescope
	var told0: Dictionary = view._told
	var known: Dictionary = {Biomes.MOUNTAINS: true, Biomes.HELL: true, Biomes.BONES: true}
	var look: Callable = func() -> String:
		view.closed_ms = -100000
		view.open(player)
		var said: String = view.note
		view.close()
		return said
	view._told = known.duplicate()
	_names(3)
	Game.time_of_day = 0.3
	ok("днём звёзд не видно — Звёздочка об огоньках молчит", RollCall.lit() == RollCall.ALL and look.call() == "")
	Game.time_of_day = Balance.NIGHT_START + 0.05
	ok("ночью Звёздочка показывает огоньки — один раз", look.call() == "Вокруг пустого места горят огоньки: 7 из 7. Это семёрка тебе отвечает!"
			and look.call() == "")
	_names(6)
	ok("котёнок запел сам — посередине новый мир", RollCall.gathered() and String(look.call()).contains("новый мир") and look.call() == "")
	var planted: bool = Game.star_song.plant(Beams.G)
	var bloom: String = look.call()
	ok("посадил там семечко — виден цветок, и о нём тоже один раз", planted and bloom.contains("зацвёл твой цветок")
			and look.call() == "", bloom)
	Game.star_song.gift = 0
	view._told = known.duplicate()
	view.closed_ms = -100000
	view.open(player, true)
	ok("в кабине об этом говорит бортовой компьютер", view.note.begins_with("Бип! Новые огоньки"), view.note)
	view.close()
	view._told = told0
	Game.time_of_day = 0.3
	_fold([0, 4])
	ok("огоньки в телескопе и в журнале — у тех, чьи письма сложены", RollCall.lit() == (1 << RollCall.seat_of(0)) | (1 << RollCall.seat_of(4)),
			str(RollCall.lit()))
	ok("в подписи под письмом сказано, чем позвать", Lore.letter_sign(0).ends_with("Пошли сигнал — отзовусь!"), Lore.letter_sign(0))
	var sends: int = Game.signal_sends
	Game.signal_sends = 0
	ok("сигнала ещё не было — огоньков нет", RollCall.lit() == 0)
	Game.signal_sends = sends


## Сигнал ушёл раньше писем, а последнее имя появилось после ответа семёрки.
func _heard() -> void:
	Game.signal_heard = 0
	_fold([4])
	_names(5)
	_signal()
	await _spin()
	ok("новый голос зовёт ночью ответить ему через телескоп", note_has(RollCall.INVITE), _notes())
	_signal()
	await _spin()
	ok("повторный сигнал не зазывает снова", not note_has(RollCall.INVITE), _notes())
	_fold(range(7))
	ok("после сигнала сложили ещё шесть писем — слышали пока только звонаря",
			RollCall.lit() == RollCall.ALL and RollCall.heard() == (1 << RollCall.seat_of(4)))
	_signal()
	await _spin()
	_names(6)
	ok("седьмое имя уже есть, но котёнок ещё не запел сам",
			RollCall.heard() == RollCall.ALL and RollCall.gathered() and not RollCall.heard_song())
	Game.signal_heard = RollCall.SANG
	ok("одной отметки о песне без ответов семёрки мало", RollCall.heard() == 0 and not RollCall.heard_song())
	Game.signal_heard = RollCall.ALL
	_signal()
	ok("на следующей перекличке слышны и семёрка, и песня котёнка", RollCall.heard_song())
	await _spin()
	_fold([4])
	ok("из услышанных горят только те, чьи письма есть в этом мире",
			RollCall.heard() == (1 << RollCall.seat_of(4)) and not RollCall.heard_song())


# ---------------------------------------------------------------- ПРЕРВАЛИ

func _cut_short() -> void:
	_fold(range(7))
	_names(6)
	ok("сохранили после сигнала", Save.save_game(SLOT), Save.last_error)
	var sends: int = Game.signal_sends
	ok("идёт перекличка", _signal() != null)
	Game.signal_heard = 0
	ok("загрузили игру — перекличка прервалась и сама не началась", Save.load_game(SLOT) and Game.signal_sends == sends
			and not RollCallFx.playing() and RollCall.lit() == RollCall.ALL, Save.last_error)
	ok("кого слышали, помнит и файл: к ядру снова не зовём", Game.signal_heard == (RollCall.ALL | RollCall.SANG)
			and RollCall.fresh() == 0, str(Game.signal_heard))
	await wait(0.5)
	ok("и через полсекунды тихо", not RollCallFx.playing())
	_signal()
	ok("улетели посреди переклички", RollCallFx.playing() and Game.voyage.travel(Biomes.SNOW))
	await wait(0.4)
	ok("в другом краю её нет, а огоньки на небе горят", not RollCallFx.playing() and RollCall.lit() == RollCall.ALL
			and Game.signal_sends == sends + 1, "%d" % Game.signal_sends)
	ok("кого слышали дома, помним и здесь", RollCall.fresh() == 0, str(Game.signal_heard))
	var fx: RollCallFx = _signal()
	ok("ядра рядом нет — сигнал из лагеря", fx != null and fx.global_position == World.cell_to_world(World.beacon_cell))
	_spin()
	ok("домой", Game.voyage.travel(Biomes.MEADOW) and World.world_seed == _seed0)
	var old: Dictionary = Game.save_state()
	old.erase("signal_heard")
	Game.load_state(old)
	var before: int = Game.signal_heard
	Game.signal_heard = RollCall.ALL
	Game.reset_run()
	ok("файл до зова к сигналу и новая игра — никого ещё не слышали", before == 0 and Game.signal_heard == 0,
			"%d, %d" % [before, Game.signal_heard])
