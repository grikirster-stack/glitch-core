extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_story, mp_story_server: сюжет подряд вдвоём, от первого стука до «На этот раз стучу не я!» (ADR-039, правило 8:
## по сети история общая) — сетевая пара сценария story.
##
## Каждую главу по сети проверяет свой сценарий (mp_knock, mp_paw, mp_rocket, mp_dedicated, mp_roll_call). Этот
## следит, что друзья проходят историю вместе и по дороге она у них не расходится:
##  * первый вечер — на стук отвечает Аня, дневник читает её друг; утром росток света у каждого;
##  * имя роще даёт Аня;
##  * семь краёв подряд: летят вместе, письма читают по очереди, а сложены они у обоих. Роща видна отовсюду, и
##    домашних дел карточка в чужом краю не навязывает никому;
##  * дома ещё шесть имён, тоже по очереди, и сон Гостя у каждого;
##  * сигнал шлёт Аня: отзываются семеро, котёнок поёт, восьмой — оба котика;
##  * той же ночью друзья у одного телескопа летят к роще: семечко сажает Аня, а цветок вырастает у обоих;
##  * Аня ушла и вернулась — вся история при ней;
##  * игру записали и подняли из файла — всё на месте.
## После каждой главы история у гостя — та же, что у того, кто считает мир (_tale). Ускоряем только ожидание, как в
## story.
##
## mp_story — друг Ани и есть хозяин мира. mp_story_server — выделенный сервер одного края: оба друга гости, а
## письма приносят облёты планеты, по одному за облёт.

const WAIT: float = 12.0
const SLOT: String = "mp_story_scn"
## Постройки, чьи дела открывают формы новых вещей, и цвета лепестков для их имён — как в story. Первое, третье и
## пятое имя даёт друг Ани, остальные — она сама.
const YARD: Array[String] = ["Rod", "Oven", "Stall", "WormBurrow", "Cart", "SignalLamp"]
const PETALS: Array[int] = [Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M, Beams.G | Beams.B | Beams.R]
const ANYA: String = "Аня"

var _seed0: int = 0
var _shared: Array = []


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ОБЩЕЕ

## История у этого процесса: край, стук, озеро, страницы и сигналы. Сон Гостя у каждого свой — его не сверяем.
func _tale() -> Dictionary:
	var song: Dictionary = Game.star_song.save_state()
	song.erase("dream")
	var pages: Array = Tech.read_chapters.duplicate()
	pages.sort()
	return {"край": World.biome, "сид": World.world_seed, "стук": Game.knock.state, "озеро": song, "страницы": pages,
			"сигналы": Game.signal_sends}


## Чем история у гостя отличается от той, что у хоста.
func _differs(chapter: String) -> String:
	var theirs = share_get(chapter)
	if not theirs is Dictionary:
		return "у хоста ничего нет"
	var out: PackedStringArray = []
	var own: Dictionary = _tale()
	for key: String in own:
		if own[key] != theirs.get(key):
			out.append("%s: %s, а у хоста %s" % [key, str(own[key]), str(theirs.get(key))])
	return " | ".join(out)


## Хост: глава пройдена, вот что стало. Дальше — когда все гости сверили у себя (_same).
func _written(chapter: String) -> void:
	_share(chapter, _tale())
	await barrier(chapter, -1, 60.0)
	await barrier(chapter + " ✓")


func _share(key: String, value) -> void:
	_shared.append(key)
	share_put(key, value)


## Гость: глава пройдена — история у него та же ("") или чем отличается.
func _same(chapter: String, limit: float = 60.0) -> String:
	await barrier(chapter, -1, limit)
	var same: bool = await wait_until(func() -> bool: return _tale() == share_get(chapter), WAIT)
	var why: String = "" if same else _differs(chapter)
	await barrier(chapter + " ✓")
	return why


## why — ответ _same.
func _check(i: int, when: String, why: String) -> void:
	ok("c%d: %s история у всех одна" % [i, when], why == "", why)


## Куда история зовёт этого котика ("" — никуда).
func _step() -> String:
	return String(Game.knock.step(player).get("text", ""))


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Котик этого процесса у воды: лепесток цвета mask в лапку, показать и спеть.
func _sing(mask: int) -> void:
	var echo: StarEcho = Game.star_echo
	var petal: int = Herbarium.petal(mask)
	await wait_until(func() -> bool:
		return echo.in_reach(player.global_position) and slot_of(petal) >= 0 and echo._left == 0, WAIT)
	player.inv.selected = maxi(0, slot_of(petal))
	aim(echo.global_position + Vector2(0.0, -32.0))
	await wait(0.2)
	await _press_e()
	await wait_until(func() -> bool: return echo.preview == mask, 3.0)
	await _press_e()
	await wait_until(func() -> bool: return Game.star_song.shape_for(mask) >= 0, WAIT)


## Прокрутить перекличку быстрее, чем она идёт: у каждого процесса она своя.
func _spin() -> void:
	while RollCallFx.playing():
		RollCallFx.live._process(0.05)
	await await_frame()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	_seed0 = World.world_seed
	Knock.staged = true
	RollCall.staged = true
	World.yard_skip = false
	make_biome(Biomes.MEADOW, _seed0)
	Net.session["biome"] = World.biome
	player.invuln = 1.0e9
	_set_day(1, 0.3)
	_share("server", Net.dedicated)
	launch(range(clients))
	ok("друзья в одном мире", await wait_players(1 + clients, 90.0) and await wait_proxies(clients, 30.0))
	await barrier("in")
	if hero_of(0) == null or _friend() == null:
		ok("прокси друзей есть", false)
		await _tidy()
		return
	for i in clients:
		hero_of(i).invuln = 1.0e9
		for s in hero_of(i).inv.slots:
			s.take(s.count)
	await _evening()
	await _morning()
	await _first_name()
	if Net.dedicated:
		await _seven_laps()
	else:
		await _seven_lands()
	await _more_names()
	await _signal()
	await _meeting()
	await _she_returns()
	await _saved()
	await _tidy()


## Друг Ани: хозяин мира, а на сервере — второй гость.
func _friend() -> Player:
	return hero_of(1) if Net.dedicated else player


## Смена day и час t — сразу и у гостей: пакет GLOBAL иначе ждёт до секунды.
func _set_day(day: int, t: float) -> void:
	Game.day_number = day
	Game.time_of_day = t
	Game.net_world.publish_global()


func _dusk() -> float:
	return Balance.DUSK_START + 0.001


func _at_bell() -> Vector2:
	return HomeYard.bell_pos(World.beacon_cell) + Vector2(0.0, -11.0)


func _at_lake() -> Vector2:
	var bank: Vector2i = Game.star_echo.bank
	return Vector2(float(bank.x * World.TILE) + 8.0, float((bank.y + 1) * World.TILE) - Player.SIZE.y * 0.5)


## Терминал, где лежит глава chapter; −1 — любые, пока отдают страницы письма. Читает reader.
func _read(reader: Player, chapter: int = -1) -> void:
	for t: Vector2i in World.terminals.duplicate():
		if chapter < 0 and Tech.next_letter_page() < 0:
			return
		if chapter < 0 or int(World.terminal_chapters.get(t, -1)) == chapter:
			reader._read_terminal(t)


func _evening() -> void:
	_set_day(1, _dusk())
	ok("хост: первый вечер — снизу стучат", await wait_until(func() -> bool: return Game.knock.state == Knock.St.CALLED, 4.0))
	ok("хост: Аня у колокольчика", await teleport_proxy(hero_of(0), _at_bell(), 6.0))
	Game.time_of_day = _dusk()
	await barrier("bell")
	ok("хост: на стук ответила Аня, и снизу услышали", await wait_until(func() -> bool:
		return Game.knock.state == Knock.St.ANSWERED and (Net.dedicated or note_has("Тебя услышали")), 25.0), _notes())
	await wait_until(func() -> bool: return not KnockFx.playing(), WAIT)
	Game.time_of_day = _dusk()
	Game.net_world.publish_global()
	await barrier("heard", -1, 40.0)
	_read(_friend(), Knock.DIARY)
	await _written("evening")


func _morning() -> void:
	_set_day(2, 0.3)
	ok("хост: утро — под колокольчиком подарок", await wait_until(func() -> bool: return Game.knock.state == Knock.St.GIFT, 4.0))
	ok("хост: Аня снова у колокольчика", await teleport_proxy(hero_of(0), _at_bell(), 6.0))
	await barrier("gift")
	ok("хост: подарок взяла Аня, а росток — у каждого", await wait_until(func() -> bool:
		return Game.knock.state == Knock.St.DONE, 20.0) and _friend().inv.count_of(IDs.I.LIGHT_BUD) == 1
			and hero_of(0).inv.count_of(IDs.I.LIGHT_BUD) == 1, "состояние %d, ростков %d и %d" % [Game.knock.state,
			_friend().inv.count_of(IDs.I.LIGHT_BUD), hero_of(0).inv.count_of(IDs.I.LIGHT_BUD)])
	await _written("morning")


## Росток котика who раскрылся красным, и лепестки он сорвал сам.
func _blooms(who: Player) -> void:
	who.inv.remove_id(IDs.I.LIGHT_BUD, 1)
	var cell := Vector2i(World.beacon_cell.x + 40, 30)
	for dx in 2:
		World.set_tile(cell.x - dx, cell.y + 1, IDs.T.GRASS)
	var bud: LightBud = put_machine("LightBud", cell, 0) as LightBud
	if bud != null:
		bud.stamp(who)
		bud.lit = Beams.R
		bud.shine(LightBud.seconds_for(Beams.R))
		bud.interact(who)


func _first_name() -> void:
	var song: StarEchoSong = Game.star_song
	_set_day(2, _dusk())
	ok("хост: второй вечер — в озеро падает звёздочка", await wait_until(func() -> bool: return song.fallen, 4.0) and not song.awake)
	_set_day(3, 0.3)
	var anya: Player = hero_of(0)
	_blooms(anya)
	ok("хост: её цветок раскрылся — из озера тянется лапа", await wait_until(func() -> bool:
		return song.awake and Game.star_echo.bank != StarEcho.NO_BANK, 5.0)
			and anya.inv.count_of(Herbarium.petal(Beams.R)) == Balance.LIGHT_BUD_PETALS)
	ok("хост: Аня у воды", await teleport_proxy(anya, _at_lake(), 6.0))
	await barrier("lake")
	ok("хост: имя роще дала Аня", await wait_until(func() -> bool: return song.color == Beams.R, 25.0) and song.beats == 3
			and (Net.dedicated or note_has("%s даёт имя за озером: Роща «Лу-лу-лу»" % ANYA)), _notes())
	await _written("grove")


## Игра вдвоём: котолёт садится в каждом из семи краёв.
func _seven_lands() -> void:
	var v: Voyage = Game.voyage
	var bad: Array = []
	for land in SevenLetters.LANDS.size():
		var b: String = SevenLetters.LANDS[land]
		if not v.travel(b) or not await _landed():
			bad.append("%s: не долетели" % b)
		_read(player if land % 2 == 0 else hero_of(0))
		if not Tech.letter_done(land) or Tech.letters_done() != land + 1:
			bad.append("%s: кусочков %d, писем %d" % [b, Tech.letter_parts(land), Tech.letters_done()])
		await _written(b)
	ok("хост: семь краёв вдвоём — семь писем", bad.is_empty() and Tech.letters_done() == SevenLetters.LANDS.size(),
			" | ".join(PackedStringArray(bad)))
	ok("хост: дома колокольчик, глава и роща — как оставили", v.travel(Biomes.MEADOW) and await _landed()
			and Game.knock.state == Knock.St.DONE and Tech.read_chapters.has(Knock.DIARY) and World.world_seed == _seed0
			and Game.star_song.color == Beams.R, str(_tale()))
	await _written("home")


## Гость получил снимок нового края.
func _landed() -> bool:
	return await wait_until(func() -> bool: return Game.net_world.synced.size() == 1, 60.0)


## Сервер одного края: в другие не долететь, и письмо залетает в окно на облёте.
func _seven_laps() -> void:
	var bad: Array = []
	for land in SevenLetters.LANDS.size():
		Game.voyage._lap_done()
		if not Tech.letter_done(land) or Tech.letters_done() != land + 1:
			bad.append("облёт %d: писем %d" % [land + 1, Tech.letters_done()])
	Game.voyage._lap_done()
	ok("сервер: семь облётов — семь писем, а восьмой нового уже не приносит", bad.is_empty()
			and Tech.letters_done() == SevenLetters.LANDS.size(), " | ".join(PackedStringArray(bad)))
	await _written("home")


func _more_names() -> void:
	var echo: StarEcho = Game.star_echo
	var song: StarEchoSong = Game.star_song
	_set_day(3, 0.3)
	var shelf := Vector2i(World.beacon_cell.x + 45, 9)
	for x in YARD.size() * 2:
		World.set_tile(shelf.x + x, shelf.y + 1, IDs.T.STONE)
	await wait_until(func() -> bool: return echo.bank != StarEcho.NO_BANK, 5.0)
	var together: bool = await teleport_proxy(hero_of(0), _at_lake(), 6.0)
	if Net.dedicated:
		together = await teleport_proxy(hero_of(1), _at_lake(), 6.0) and together
	else:
		stand_at_cell(echo.bank)
	ok("хост: оба у воды", together)
	await barrier("choir")
	for i in YARD.size():
		var who: Player = _friend() if i % 2 == 0 else hero_of(0)
		var machine: MachineBase = put_machine(YARD[i], shelf + Vector2i(i * 2, 0), 0)
		if machine == null:
			continue
		if "owner_uid" in machine:
			machine.owner_uid = WormPets.uid_of(who)
		machine.placed_by = WormPets.uid_of(who)
		echo.worked(machine)
		who.inv.add(Herbarium.petal(PETALS[i]), 1)
		if who == player:
			await _sing(PETALS[i])
		await wait_until(func() -> bool: return song.words.size() == i + 1, 30.0)
		who.inv.remove_id(Herbarium.petal(PETALS[i]), 1)
		await barrier("name%d" % i, -1, 60.0)
	ok("хост: ещё шесть имён, три дала Аня", song.words.size() == StarEchoSong.EXTRA, str(song.words))
	ok("хост: котёнок готов спеть", RollCall.song() == ([1, 1, 1] as Array[int]) and not RollCall.gathered())
	await _written("names")
	await wait_until(func() -> bool: return echo._left == 0, WAIT)
	_set_day(3, 0.95)
	if not Net.dedicated:
		ok("хост: ночью Гость прилетел к хозяину мира", await wait_until(func() -> bool: return song.dream == 7, 30.0), "сон %d" % song.dream)
	await barrier("dream", -1, 60.0)


func _signal() -> void:
	_set_day(4, 0.3)
	if not Net.dedicated:
		stand_in_corridor(4)
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	clear_cells(cell + Vector2i(-1, -6), cell + Vector2i(1, 0))
	put_machine("RainbowCore", cell, 0)
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(color)
	await wait(0.4)
	ok("хост: Аня у ядра, шесть дуг горят", await teleport_proxy(hero_of(0), World.cell_to_world(cell) + Vector2(16.0, -3.0), 6.0)
			and Game.core_block_text() == "", Game.core_block_text())
	notes.clear()
	await barrier("core")
	ok("хост: Аня удержала E — ядро запущено", await wait_until(func() -> bool: return Game.relay_active, 25.0))
	Game.relay_timer = minf(Game.relay_timer, 0.05)
	ok("хост: сигнал ушёл — началась перекличка", await wait_until(func() -> bool: return RollCallFx.playing(), 5.0))
	if RollCallFx.playing():
		ok("хост: отзовутся все семеро, и котёнок споёт сам", RollCallFx.live.answers == RollCall.ALL
				and RollCallFx.live.tune == ([1, 1, 1] as Array[int]), "%d, %s" % [RollCallFx.live.answers, str(RollCallFx.live.tune)])
	await _spin()
	ok("хост: котёнок запел, а «кто восьмой» спросили один раз", notes_with("«Лу-лу-лу!» Котёнок запел первым") == 1
			and notes_with("А кто восьмой?") == 1, str(notes))
	_share("friend", _friend().nick if Net.dedicated else Chronicle.nick_of(player))
	await _written("signal")


## Глава 5. Друзья собрались у телескопа Звёздочки и летят к роще. Сажает Аня — третью песенку гаммы.
func _meeting() -> void:
	var look: VillageHouse = World.house_of(Village.STARGAZER)
	_set_day(4, _dusk())
	await barrier("dusk")
	if not Net.dedicated:
		ok("хост: под вечер карточка зовёт к телескопу", _to_telescope(), _step())
	await barrier("called")
	_set_day(4, 0.95)
	var door: Vector2 = look.door_pos() + Vector2(0.0, 4.0) if look != null else Vector2.ZERO
	var together: bool = look != null
	for i in clients:
		together = await teleport_proxy(hero_of(i), door, 6.0) and together
	ok("хост: друзья у обсерватории", together)
	await barrier("lens")
	if Net.dedicated:
		await barrier("clearing", -1, 40.0)
	else:
		player.global_position = door
		player.vel = Vector2.ZERO
		var place = await _fly()
		await barrier("clearing", -1, 40.0)
		await _sees_her_flower(place, "хост")
	ok("хост: семечко Аня посадила", await wait_until(func() -> bool: return Game.star_song.gift == RollCall.mask_at(2), 40.0),
			str(Game.star_song.gift))
	await _written("flower")
	if not Net.dedicated:
		_fly_home()
	_set_day(5, 0.3)


## Карточка зовёт к ближнему телескопу: у Звёздочки или в каюте котолёта.
func _to_telescope() -> bool:
	return _step() in ["Загляни в телескоп Звёздочки", "Открой карту в котолёте"]


## Котик этого процесса у телескопа: огоньки → «Лететь». null — не вышло.
func _fly() -> RefCounted:
	var view: TelescopeView = UI.telescope
	if player.house == null:
		player.call("_enter_house", World.house_of(Village.STARGAZER))
	await wait(0.4)
	UI.open_telescope(player)
	await wait_until(view.open_answers, WAIT)
	view.open_meeting()
	return view.meeting


func _fly_home() -> void:
	UI.telescope.close()
	if player.house != null:
		player.call("_leave_house")


## Поляна живёт на своём экране, и крутим её сами: на занятом ПК игровая секунда длиннее настоящей.
static func _hurry(place, done: Callable) -> bool:
	for k in 200:
		if done.call():
			return true
		place.tick(0.1)
	return done.call()


## Нажать на поляне клавиши по порядку: каждую — когда котик дошёл.
static func _press_there(place, codes: Array) -> void:
	var stands := func() -> bool: return place.landing == 0.0 and place._arrived
	for code: int in codes:
		_hurry(place, stands)
		UI.telescope.key(code)
	_hurry(place, stands)


## Снизу отвечают: последние слова главы 5.
static func _not_me(place) -> bool:
	return _hurry(place, func() -> bool:
		return place.knocks == 3 and String(place._line()).contains("На этот раз стучу не я"))


## Анино семечко посажено, и цветок вырос на этом экране.
func _grew(place) -> bool:
	return await wait_until(func() -> bool: return Game.star_song.gift == RollCall.mask_at(2), 40.0) \
			and _hurry(place, func() -> bool: return place.bloom == 1.0)


## Друг стоит у грядки и ничего не нажимает: семечко сажает Аня, а цветок вырос и у него, и снизу ответили.
func _sees_her_flower(place, who: String) -> void:
	if place == null:
		ok("%s: полетел к роще" % who, false)
		return
	ok("%s: у телескопа вдвоём — и на поляне вдвоём" % who, await wait_until(func() -> bool:
		return place.mates.keys().any(func(h: Player) -> bool: return Chronicle.nick_of(h) == ANYA), WAIT), str(place.mates))
	ok("%s: Аня посадила семечко — цветок вырос и здесь" % who, await _grew(place), "%d, %.2f" % [Game.star_song.gift, place.bloom])
	ok("%s: и снизу отвечают" % who, _not_me(place), "%d, %s" % [place.knocks, place._line()])
	ok("%s: в ленте — кто посадил" % who, note_has("%s сажает семечко у рощи «Лу-лу-лу»" % ANYA), _notes())


func _she_returns() -> void:
	await barrier("leave")
	ok("хост: Аня ушла домой", await wait_until(func() -> bool: return Net.peers.size() == clients, 20.0))
	relaunch(0)
	ok("хост: Аня вернулась", await wait_players(1 + clients, 90.0))
	await _written("back")
	ok("хост: наигрались, все ушли", await wait_until(func() -> bool: return Net.peers.size() == 1, 30.0))


func _saved() -> void:
	var before: Dictionary = _tale()
	ok("хост: игра записана", Save.save_game(SLOT), Save.last_error)
	Game.star_song.load_state({}, false)
	Tech.reset()
	Game.knock.reset()
	Game.signal_sends = 0
	ok("хост: игра поднята из файла", Save.load_net(SLOT), Save.last_error)
	await wait(0.4)
	ok("хост: история в файле — вся", _tale() == before, "%s / %s" % [_tale(), before])
	var world_log: String = " | ".join(Chronicle.lines())
	# Новое — сверху.
	ok("хост: в хронике на стук ответила Аня, потом выросла роща, потом ушёл сигнал, и семечко посадила она",
			world_log.contains("В новом мире посажено семечко — %s" % ANYA) and world_log.contains("К звёздам ушёл сигнал")
			and world_log.find("За озером выросла роща «Лу-лу-лу»") > world_log.find("К звёздам ушёл сигнал")
			and world_log.find("На стук снизу ответили — %s" % ANYA) > world_log.find("За озером выросла роща"), world_log)


## Мир для следующих сценариев — обычный, а файлы этой игры не нужны.
func _tidy() -> void:
	Knock.staged = false
	RollCall.staged = false
	RollCallFx.stop()
	clear_input()
	share_clear(_shared)
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(Game.voyage.main_slot())
	Save.remove(SLOT)
	Game.voyage.reset()
	Game.star_song.load_state({}, false)
	Tech.reset()
	Game.signal_sent = false
	Game.signal_sends = 0
	Game.signal_heard = 0
	Game.time_of_day = 0.3
	Net.session["biome"] = Biomes.MEADOW
	Net.session["seed"] = _seed0
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ГОСТИ: 0 — Аня, 1 — её друг на сервере

func run_client(i: int) -> void:
	Knock.staged = true
	RollCall.staged = true
	if is_rejoin():
		await _back(i)
		return
	ok("c%d: мир получен" % i, await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0) and World.yard_stands())
	await barrier("in")
	await _my_evening(i)
	await _my_morning(i)
	await _my_grove(i)
	if share_get("server") != true:
		await _my_lands(i)
	_check(i, "дома, с семью письмами", await _same("home"))
	await _my_names(i)
	await _my_signal(i)
	await _my_meeting(i)
	await barrier("leave")
	if i != 0:
		_check(i, "после возвращения Ани", await _same("back", 180.0))   # её процесс поднимается заново
	finish()


func _my_evening(i: int) -> void:
	var knock: Knock = Game.knock
	ok("c%d: первый вечер — стучат и у гостя, карточка зовёт ответить" % i, await wait_until(func() -> bool:
		return knock.state == Knock.St.CALLED and String(knock.call_card(player).get("text", "")) == "Ответь на стук", WAIT), _notes())
	await barrier("bell")
	if i == 0:
		await _at_bell_with(Knock.HINT_ANSWER)
		await _press_e()
	ok("c%d: на стук ответили — и снизу услышали" % i, await wait_until(func() -> bool:
		return knock.state == Knock.St.ANSWERED and note_has("Тебя услышали"), 25.0), _notes())
	ok("c%d: карточка ведёт к дневнику" % i, await wait_until(func() -> bool:
		return String(knock.call_card(player).get("text", "")) == "Прочитай терминал", WAIT), str(knock.call_card(player)))
	await barrier("heard")
	_check(i, "в первый вечер", await _same("evening"))
	ok("c%d: дневник прочёл друг — туда уже не зовут никого" % i, String(knock.call_card(player).get("text", "")) != "Прочитай терминал",
			str(knock.call_card(player)))


## Гость у колокольчика, и E сделает hint.
func _at_bell_with(hint: String) -> void:
	var bell: YardBell = World.yard_bell
	await wait_until(func() -> bool:
		return YardBell.near(player.global_position) == bell and not KnockFx.playing() and Game.knock.bell_hint() == hint, WAIT)
	player.inv.selected = maxi(0, empty_slot())
	aim(bell.bell_center())
	await wait(0.3)


func _my_morning(i: int) -> void:
	await barrier("gift")
	if i == 0:
		await _at_bell_with(Knock.HINT_GIFT)
		await _press_e()
	ok("c%d: росток света — в рюкзаке, карточка зовёт его посадить" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and _step() == "Посади росток света", 20.0), _step())
	_check(i, "утром", await _same("morning"))


func _my_grove(i: int) -> void:
	if i == 0:
		ok("c0: свой цветок раскрылся — карточка ведёт к озеру", await wait_until(func() -> bool:
			return _step() == "Отнеси лепесток к озеру", 30.0), _step())
	await barrier("lake")
	if i == 0:
		await _sing(Beams.R)
		ok("c0: спела — за озером роща «Лу-лу-лу», лепестки целы", await wait_until(func() -> bool:
			return note_has("«Лу-лу-лу!» Смотри, за озером выросла роща"), WAIT)
				and player.inv.count_of(Herbarium.petal(Beams.R)) == Balance.LIGHT_BUD_PETALS, _notes())
	else:
		ok("c%d: в ленте — кто дал имя роще" % i, await wait_until(func() -> bool:
			return note_has("%s даёт имя за озером: Роща «Лу-лу-лу»" % ANYA), 25.0), _notes())
	_check(i, "после первого имени", await _same("grove"))


func _my_lands(i: int) -> void:
	var bad: Array = []
	for land in SevenLetters.LANDS.size():
		var b: String = SevenLetters.LANDS[land]
		if not await _arrived(b):
			bad.append("%s: не долетел" % b)
		if Game.star_echo.grove_color() != LightBud.tone_of(Beams.R):
			bad.append("%s: рощи не видно" % b)
		if Knock.enabled() or _step() != "":
			bad.append("%s: чужому краю — домашнее дело «%s»" % [b, _step()])
		if not await wait_until(func() -> bool: return Tech.letters_done() == land + 1, 40.0):
			bad.append("%s: писем %d" % [b, Tech.letters_done()])
		var why: String = await _same(b)
		if why != "":
			bad.append("%s: %s" % [b, why])
	ok("c%d: семь краёв вслед за хозяином — все семь писем и у гостя, роща видна отовсюду" % i, bad.is_empty(),
			" | ".join(PackedStringArray(bad)))
	ok("c%d: домой" % i, await _arrived(Biomes.MEADOW))


## Гость в краю b: снимок получен, котолёт сел.
func _arrived(b: String) -> bool:
	var v: Voyage = Game.voyage
	return await wait_until(func() -> bool:
		return World.biome == b and v.biome == b and not v._await_snapshot and v.flight < 0.0, 60.0)


func _my_names(i: int) -> void:
	var song: StarEchoSong = Game.star_song
	await barrier("choir")
	for k in YARD.size():
		if k % 2 == 1 - i:
			await _sing(PETALS[k])
		await barrier("name%d" % k)
	ok("c%d: за озером семь голосов, в ленте — счёт" % i, await wait_until(func() -> bool:
		return song.words.size() == StarEchoSong.EXTRA and note_has("Голосов теперь 7 из 7"), WAIT), _notes())
	_check(i, "после семи имён", await _same("names"))
	ok("c%d: ночью прилетел Гость" % i, await wait_until(func() -> bool: return song.dream == 7, 40.0), "сон %d" % song.dream)
	await barrier("dream")


func _my_signal(i: int) -> void:
	ok("c%d: дуги горят — карточка зовёт послать сигнал и послушать" % i, await wait_until(func() -> bool:
		return RollCall.call_card().get("text") == RollCall.CARD and String(RollCall.call_card().get("detail", "")) == tr(RollCall.CARD_SONG),
			WAIT), str(RollCall.call_card()))
	notes.clear()
	await barrier("core")
	if i == 0:
		player.inv.selected = maxi(0, empty_slot())
		aim(World.cell_to_world(Game.core_cell))
		hold(KEY_E)
	var went: bool = await wait_until(func() -> bool: return RollCallFx.playing(), 35.0)
	release(KEY_E)
	ok("c%d: сигнал ушёл — перекличка идёт и у гостя" % i, went)
	var fx: RollCallFx = RollCallFx.live
	if fx != null:
		var rang: Array[int] = fx.rang   # узел уйдёт, а список останется
		var tune: Array[int] = fx.tune
		await _spin()
		ok("c%d: отозвались все семеро, и котёнок запел имя рощи сам" % i, rang == ([0, 1, 2, 3, 4, 5, 6] as Array[int])
				and tune == ([1, 1, 1] as Array[int]), "%s, %s" % [str(rang), str(tune)])
	_check(i, "после сигнала", await _same("signal"))
	ok("c%d: на небе семь огоньков и новый мир" % i, RollCall.gathered(), "%d, %s" % [RollCall.lit(), str(RollCall.song())])
	var friend: String = String(share_get("friend"))
	ok("c%d: «А кто восьмой?» — оба котика" % i, await wait_until(func() -> bool:
		return notes.any(func(line: String) -> bool: return line.contains("А кто восьмой?") and line.contains(ANYA) and line.contains(friend)),
			WAIT) and notes_with("А кто восьмой?") == 1, "%s | %s" % [friend, str(notes)])
	ok("c%d: всё слышали — к ядру больше не зовут, а улетая, огоньки зовут к роще" % i, RollCall.fresh() == 0
			and RollCall.call_card().is_empty() and await wait_until(func() -> bool:
				return note_has("Мы ждём тебя у рощи «Лу-лу-лу»! Ночью загляни в телескоп"), WAIT), "%d | %s" % [Game.signal_heard, _notes()])


func _my_meeting(i: int) -> void:
	await barrier("dusk")
	ok("c%d: под вечер карточка зовёт к телескопу" % i, await wait_until(_to_telescope, WAIT), _step())
	await barrier("called")
	await barrier("lens")
	var place = await _fly()
	ok("c%d: в телескопе — огоньки, ответить, лететь" % i, place != null)
	await barrier("clearing", -1, 40.0)
	if i != 0:
		await _sees_her_flower(place, "c%d" % i)
	elif place != null:
		_press_there(place, [KEY_3, KEY_ENTER, KEY_ENTER])   # послушать третьего, к грядке, посадить
		ok("c0: посадила — на грядке цветок этой песенки", await _grew(place), "%d, %.2f" % [Game.star_song.gift, place.bloom])
		ok("c0: и снизу отвечают", _not_me(place), "%d, %s" % [place.knocks, place._line()])
	_check(i, "после встречи у рощи", await _same("flower"))
	_fly_home()
	ok("c%d: семечко посажено — к телескопу не зовут никого" % i, _step() == "", _step())


## Аня ушла и вернулась.
func _back(i: int) -> void:
	ok("c%d: вернулась" % i, await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0))
	_check(i, "после возвращения", await _same("back"))
	ok("c%d: в телескопе — семь огоньков и новый мир, а с семёркой можно перезваниваться" % i, RollCall.gathered()
			and RollCall.heard() == RollCall.ALL, "горят %d, слышали %d" % [RollCall.lit(), Game.signal_heard])
	ok("c%d: к тому, что уже прошли, история не зовёт" % i, _step() == "" and RollCall.fresh() == 0, "%s, %d" % [_step(), RollCall.fresh()])
	finish()
