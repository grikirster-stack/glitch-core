extends ScenarioBase
## Сюжет подряд, одной игрой (ADR-039): от первого стука до «На этот раз стучу не я!».
##
## Каждую главу по отдельности проверяет свой сценарий (knock_prologue, star_echo, first_words, first_seven,
## roll_call, meeting_place). Этот следит, что они складываются в одну историю и ничего не теряют по дороге:
##  * первый вечер — стук, ответ, карточка ведёт к главе «Звоночки»; утром под колокольчиком росток;
##  * второй вечер — звёздочка; росток раскрылся — карточка ведёт к лепесткам и к озеру, роща «Лу-лу-лу»;
##  * семь краёв подряд, в каждом складывается письмо; роща видна отовсюду, а колокольчик ждёт дома;
##  * дома дела двора дают ещё шесть имён, ночью прилетает Гость;
##  * сигнал — отзываются семеро, котёнок поёт имя рощи сам, восьмой — котик игрока, на небе новый мир;
##  * туда зовут и на прощание, и карточкой вечером; в телескопе — «Лететь», семеро у рощи, своё семечко, дуэт, и
##    снизу стучит уже кто-то другой;
##  * записали и загрузили — всё на месте; хроника и дневник игры помнят путь, а карточка больше никуда из
##    истории не зовёт.
## Ускоряем только ожидание: рост цветка, смены и удержание сигнала. Мурград, куда история посылает спросить,
## стоит то на траве, то на острове в небе, то в пещере — по сиду.

const SLOT: String = "story_scn"
const NICK: String = "Мурка"
## Постройки, чьи дела дают формы новых вещей (StarEchoYard.SHAPES), и цвета лепестков для их имён.
const YARD: Array[String] = ["Rod", "Oven", "Stall", "WormBurrow", "Cart", "SignalLamp"]
const PETALS: Array[int] = [Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M, Beams.G | Beams.B | Beams.R]

var _slot0: String = ""
var _nick0: String = ""
var _seed0: int = 0
var _diary: PlayDiary = null
var _echo: StarEcho = null
var _song: StarEchoSong = null


func run() -> void:
	_slot0 = Save.slot
	_nick0 = player.nick
	_seed0 = World.world_seed
	Save.slot = SLOT
	player.nick = NICK
	player.invuln = 1.0e9
	World.yard_skip = false
	World.village_force = _seed0 % 7 % 3   # на траве, в небе или под землёй: сиды CI дают все три
	Knock.staged = true
	RollCall.staged = true
	_make()
	_echo = Game.star_echo
	_song = Game.star_song
	_diary = PlayDiary.new()
	_diary.hero = player
	_diary.start()
	await wait(0.4)
	await _first_evening()
	await _first_name()
	await _seven_lands()
	await _more_names()
	await _signal()
	await _new_world()
	await _saved()
	_done()


func _done() -> void:
	_diary.stop()
	Knock.staged = false
	RollCall.staged = false
	RollCallFx.stop()
	World.village_force = -1
	player.nick = _nick0
	clear_input()
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	_make()
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	Game.time_of_day = 0.3
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Куда история зовёт сейчас ("" — никуда).
func _step() -> String:
	return String(Game.knock.step(player).get("text", ""))


func _told(key: String) -> int:
	return int(_diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS[key], 0))


## Прочитать терминал, где лежит глава chapter; −1 — любой, который отдаёт страницу письма.
func _read(chapter: int) -> void:
	for t in World.terminals:
		if chapter < 0 and Tech.next_letter_page() >= 0 or int(World.terminal_chapters.get(t, -1)) == chapter:
			player._read_terminal(t)
			if chapter >= 0 or Tech.next_letter_page() < 0:
				return


# ---------------------------------------------------------------- ПЕРВЫЙ ВЕЧЕР

func _first_evening() -> void:
	ok("новая игра: истории ещё нет, карточка о ней молчит", Game.knock.state == Knock.St.QUIET and not _song.awake
			and Tech.letters_done() == 0 and _step() == "")
	Game.time_of_day = Balance.DUSK_START + 0.001
	ok("первый вечер: снизу стучат, карточка зовёт ответить", await wait_until(func() -> bool:
		return Game.knock.state == Knock.St.CALLED, 4.0) and String(Game.knock.call_card(player).get("text", "")) == "Ответь на стук")
	ok("звёздочки в первый вечер нет: он — колокольчику", not _song.fallen)
	player.global_position = HomeYard.bell_pos(World.beacon_cell) + Vector2(0.0, -11.0)
	player.vel = Vector2.ZERO
	player.inv.selected = maxi(0, empty_slot())
	await wait_until(func() -> bool: return not KnockFx.playing(), 8.0)
	await _press_e()
	ok("ответил — снизу услышали", Game.knock.state == Knock.St.ANSWERED and await wait_until(func() -> bool:
		return note_has("Тебя услышали"), 8.0), _notes())
	await wait_until(func() -> bool: return not KnockFx.playing(), 8.0)
	ok("карточка ведёт к главе дневника про этот стук", String(Game.knock.call_card(player).get("text", "")) == "Прочитай терминал",
			str(Game.knock.call_card(player)))
	_read(Knock.DIARY)
	ok("глава «Звоночки» прочитана — к ней больше не зовут", Tech.read_chapters.has(Knock.DIARY)
			and String(Game.knock.call_card(player).get("text", "")) != "Прочитай терминал", str(Tech.read_chapters))
	Game.day_number = 2
	Game.time_of_day = 0.3
	ok("утро: под колокольчиком подарок", await wait_until(func() -> bool: return Game.knock.state == Knock.St.GIFT, 3.0)
			and _step() == "Загляни под колокольчик", _step())
	await _press_e()
	ok("росток света — в рюкзаке, карточка зовёт его посадить", player.inv.count_of(IDs.I.LIGHT_BUD) == 1
			and Game.knock.state == Knock.St.DONE and _step() == "Посади росток света", _step())


# ---------------------------------------------------------------- ПЕРВОЕ ИМЯ

func _first_name() -> void:
	Game.time_of_day = Balance.DUSK_START + 0.001
	ok("второй вечер: в озеро падает звёздочка, лапа ещё спит", await wait_until(func() -> bool: return _song.fallen, 4.0)
			and not _song.awake)
	Game.day_number = 3
	Game.time_of_day = 0.3
	var base: int = stand_in_corridor(2)
	var spot: Vector2i = Vector2i(World.beacon_cell.x + 13, base - 1)
	clear_cells(spot + Vector2i(-1, -3), spot + Vector2i(1, 0))
	World.set_tile(spot.x, base, IDs.T.GRASS)
	player.inv.remove_id(IDs.I.LIGHT_BUD, 1)
	var bud: LightBud = put_machine("LightBud", spot, 0) as LightBud
	bud.stamp(player)
	bud.lit = Beams.R
	UI.hud.clear_notes()
	bud.shine(LightBud.seconds_for(Beams.R))
	ok("росток раскрылся красным — из озера тянется лапа, карточка зовёт сорвать лепестки", bud.bloom == Beams.R
			and await wait_until(func() -> bool: return _song.awake and note_has("Из озера тянется лапа"), 4.0)
			and _step() == "Сорви лепестки", "%s | %s" % [_step(), _notes()])
	bud.interact(player)
	var petal: int = Herbarium.petal(Beams.R)
	ok("сорвал — карточка ведёт к озеру", player.inv.count_of(petal) == Balance.LIGHT_BUD_PETALS and _step() == "Отнеси лепесток к озеру", _step())
	await _to_paw(Beams.R)
	await _press_e()
	await _press_e()
	ok("спел — за озером роща «Лу-лу-лу», лепестки целы", _song.color == Beams.R and _song.beats == 3
			and player.inv.count_of(petal) == Balance.LIGHT_BUD_PETALS and note_has("«Лу-лу-лу!» Смотри, за озером выросла роща"), _notes())
	ok("про лапу карточка больше не говорит", _step() not in ["Сорви лепестки", "Отнеси лепесток к озеру", "Посади росток света"], _step())


## К воде, лепесток цвета mask в лапке, целимся в ладонь.
func _to_paw(mask: int) -> void:
	await wait_until(func() -> bool: return _echo.bank != StarEcho.NO_BANK, 3.0)
	player.inv.selected = slot_of(Herbarium.petal(mask))
	stand_at_cell(_echo.bank)
	aim(_echo.global_position + Vector2(0.0, -32.0))
	await wait_until(func() -> bool: return _echo.in_reach(player.global_position), 3.0)


# ---------------------------------------------------------------- СЕМЬ КРАЁВ

func _seven_lands() -> void:
	var v: Voyage = Game.voyage
	var bad: Array = []
	var followed: int = 0
	for land in SevenLetters.LANDS.size():
		var b: String = SevenLetters.LANDS[land]
		UI.hud.clear_notes()
		if not v.travel(b):
			bad.append("%s: не долетели" % b)
			continue
		await wait(0.3)
		followed += int(Tr.shown(Game.village_hint_text(player.global_position)).contains("прилетел следом"))
		_read(-1)
		if not Tech.letter_done(land):
			bad.append("%s: письмо не сложено, кусочков %d" % [b, Tech.letter_parts(land)])
		if Tech.letters_done() != land + 1:
			bad.append("%s: сложено писем %d" % [b, Tech.letters_done()])
		if _echo.grove_color() != LightBud.tone_of(Beams.R):
			bad.append("%s: рощи не видно" % b)
		if Knock.enabled() or _step() != "":
			bad.append("%s: чужому краю — домашнее дело «%s»" % [b, _step()])
	ok("семь краёв подряд: в каждом сложилось своё письмо, роща видна отовсюду, а домашних дел карточка не навязывает",
			bad.is_empty() and Tech.letters_done() == SevenLetters.LANDS.size(), " | ".join(PackedStringArray(bad)))
	ok("про деревню, которая прилетела следом, сказано один раз", followed == 1, str(followed))
	ok("домой: колокольчик, глава, росток и роща — как оставили", v.travel(Biomes.MEADOW) and Game.knock.state == Knock.St.DONE
			and Tech.read_chapters.has(Knock.DIARY) and _song.color == Beams.R and _song.beats == 3
			and World.world_seed == _seed0, "состояние %d, цвет %d" % [Game.knock.state, _song.color])
	await wait(0.3)


# ---------------------------------------------------------------- ЕЩЁ ШЕСТЬ ИМЁН

func _more_names() -> void:
	Game.time_of_day = 0.3
	var at: Vector2i = Vector2i(World.beacon_cell.x + 45, 9)
	for x in YARD.size() * 2:
		World.set_tile(at.x + x, at.y + 1, IDs.T.STONE)
	var named: Array = []
	var guest: int = 0
	for i in YARD.size():
		var machine: MachineBase = put_machine(YARD[i], at + Vector2i(i * 2, 0), 0)
		if machine == null:
			continue
		if "owner_uid" in machine:
			machine.owner_uid = WormPets.uid_of(player)
		machine.placed_by = WormPets.uid_of(player)
		_echo.worked(machine)
		var mask: int = PETALS[i]
		player.inv.add(Herbarium.petal(mask), 1)
		await _to_paw(mask)
		await _press_e()
		await _press_e()
		if _song.shape_for(mask) > 0:
			named.append(StarEchoSong.title(_song.tune(mask)))
		if i == 1 or i == 3 or i == 5:
			# Ночь после третьего, пятого и седьмого имени — за Гостем.
			await wait_until(func() -> bool: return _echo._left == 0, 6.0)
			Game.time_of_day = Balance.NIGHT_START + 0.02
			var stage: int = i + 2
			if await wait_until(func() -> bool: return _song.dream == stage, 14.0):
				guest += 1
			Game.day_number += 1
			Game.time_of_day = 0.3
			await wait(0.2)
	ok("дела двора дали ещё шесть имён, все разные", named.size() == 6 and _song.words.size() == StarEchoSong.EXTRA, str(named))
	ok("Гость прилетал трижды: после третьего, пятого и седьмого имени", guest == 3, "сон %d, ночей %d" % [_song.dream, guest])
	ok("семь писем и семь имён — котёнок готов спеть", RollCall.song() == ([1, 1, 1] as Array[int]) and not RollCall.gathered())


# ---------------------------------------------------------------- СИГНАЛ

func _signal() -> void:
	stand_in_corridor(4)
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	clear_cells(cell + Vector2i(-1, -6), cell + Vector2i(1, 0))
	put_machine("RainbowCore", cell, 0)
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(color)
	await wait(0.5)
	var v: Voyage = Game.voyage
	ok("котолёт стоит дома без груза — дуги зажжены для сигнала, и последней ночи нет", v.rocket != null and v.core_near
			and not v.is_loaded() and not v.fueling and not Game.is_night(), "дуг %d, бак %.2f" % [v.arcs_have, v.fuel])
	UI.hud.clear_notes()
	var call: Dictionary = RollCall.call_card()
	ok("дуги горят, все в сборе — карточка зовёт послать сигнал и послушать", call.get("text") == RollCall.CARD
			and String(call.get("detail", "")) == tr(RollCall.CARD_SONG), str(call))
	ok("ядро запущено", Game.core_launch(), Game.core_block_text())
	Game.relay_timer = 0.05
	var began: bool = await wait_until(func() -> bool: return RollCallFx.playing(), 3.0)
	var fx: RollCallFx = RollCallFx.live
	if not began or fx == null:
		ok("сигнал ушёл — началась перекличка", false)
		return
	var rang: Array[int] = fx.rang   # узел уйдёт, а список останется
	var tune: Array[int] = fx.tune
	while RollCallFx.playing():
		RollCallFx.live._process(0.05)
	await await_frame()
	ok("на сигнал отозвались все семеро, и котёнок запел имя рощи сам", rang == ([0, 1, 2, 3, 4, 5, 6] as Array[int])
			and tune == ([1, 1, 1] as Array[int]) and note_has("«Лу-лу-лу!» Котёнок запел первым"), "%s, %s | %s" % [str(rang), str(tune), _notes()])
	ok("«А кто восьмой?» — котик игрока", note_has("А кто восьмой?") and note_has(NICK), _notes())
	ok("на небе семь огоньков, а посередине новый мир", RollCall.lit() == RollCall.ALL and RollCall.gathered())
	var once: Array = ["knock", "answer", "gift", "grove", "kitten_song", "eighth"].filter(func(key: String) -> bool: return _told(key) != 1)
	ok("дневник игры помнит весь путь", once.is_empty() and _told("star_word") == 6 and _told("star_dream") == 3,
			"%s | %s" % [str(once), str(_diary.totals.get("story", {}))])


# ---------------------------------------------------------------- НОВЫЙ МИР

## Глава 5. Роща «Лу-лу-лу» — от красного голоса, а посадим песенку зелёного: её котёнок споёт у грядки.
func _new_world() -> void:
	ok("улетая, огоньки зовут к роще", note_has("Мы ждём тебя у рощи «Лу-лу-лу»! Ночью загляни в телескоп"), _notes())
	Game.time_of_day = 0.3
	ok("днём огоньков не видно — карточка к телескопу не торопит", _step() == "", _step())
	var look: VillageHouse = World.house_of(Village.STARGAZER)
	if look == null:
		ok("в Мурграде есть обсерватория", false)
		return
	# Вернулись домой на котолёте, он стоит у лагеря: в его кабине — тот же вид.
	Game.time_of_day = Balance.DUSK_START + 0.01
	var cabin: Dictionary = Game.knock.step(player)
	player.global_position = look.door_pos()
	var star: Dictionary = Game.knock.step(player)
	ok("вечером карточка ведёт к ближнему телескопу: дома — к карте в котолёте, в Мурграде — к Звёздочке",
			cabin.get("text") == "Открой карту в котолёте" and cabin.get("at") == Game.voyage.rocket.door_pos()
			and star.get("text") == "Загляни в телескоп Звёздочки" and star.get("at") == look.door_pos(), "%s | %s" % [cabin, star])
	Game.time_of_day = Balance.NIGHT_START + 0.05
	player.call("_enter_house", look)
	await wait(0.3)
	var view: TelescopeView = UI.telescope
	var opened: bool = UI.open_telescope(player) and view.key(KEY_R) and view.answers != null and view.key(KEY_UP)
	var place = view.meeting
	ok("в телескопе: огоньки, ответить, лететь", opened and place != null)
	if place == null:
		view.close()
		player.call("_leave_house")
		return
	place.tick(4.0)
	for code in [KEY_2, KEY_ENTER, KEY_ENTER]:   # послушать лекаря, к грядке, посадить
		view.key(code)
		place.tick(4.0)
	ok("в новом мире посажена песенка зелёного голоса", _song.gift == RollCall.mask_at(1), str(_song.gift))
	view.key(KEY_ENTER)
	for i in 45:
		place.tick(0.1)
	ok("спели вместе — и снизу стучит уже кто-то другой", place.knocks == 3
			and String(place._line()).contains("На этот раз стучу не я"), "%d, %s" % [place.knocks, place._line()])
	for i in 3:
		view.key(KEY_ESCAPE)
	player.call("_leave_house")
	await wait(0.2)
	ok("вернулись той же ночью в тот же двор, а карточка о новом мире молчит", not view.visible and Game.is_night()
			and World.biome == Biomes.MEADOW and World.world_seed == _seed0 and _step() == "", _step())
	ok("дневник игры помнит встречу и подарок", _told("meeting_place") == 1 and _told("meeting_gift") == 1,
			str(_diary.totals.get("story", {})))
	Game.time_of_day = 0.3


# ---------------------------------------------------------------- ЗАПИСЬ

func _saved() -> void:
	var names: Dictionary = _song.save_state()
	ok("сохранение", Save.save_game(SLOT), Save.last_error)
	_song.load_state({}, false)
	Tech.reset()
	Game.knock.reset()
	Game.signal_sends = 0
	ok("загрузка", Save.load_game(SLOT), Save.last_error)
	await wait(0.4)
	ok("после загрузки — письма, имена, семечко, стук и сигнал на месте, перекличка сама не начинается", _song.save_state() == names
			and _song.gift == RollCall.mask_at(1)
			and Tech.letters_done() == 7 and Game.knock.state == Knock.St.DONE and RollCall.gathered() and not RollCallFx.playing(),
			"писем %d, стук %d, сигналов %d" % [Tech.letters_done(), Game.knock.state, Game.signal_sends])
	var world_log: String = " | ".join(Chronicle.lines())
	# Новое — сверху.
	ok("хроника дома: на стук ответили, потом выросла роща, потом ушёл сигнал, и в новом мире — семечко", world_log.find("К звёздам ушёл сигнал") >= 0
			and world_log.contains("В новом мире посажено семечко — %s" % NICK)
			and world_log.find("За озером выросла роща «Лу-лу-лу»") > world_log.find("К звёздам ушёл сигнал")
			and world_log.find("На стук снизу ответили — %s" % NICK) > world_log.find("За озером выросла роща"), world_log)
	ok("история никуда больше не торопит: кто стучит, уже сказали письма — в Мурград за этим не зовут", _step() == ""
			and RollCall.call_card().is_empty(), "%s, %s" % [_step(), str(RollCall.call_card())])
