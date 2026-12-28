extends "res://tools/mp/scenarios/mp_story.gd"
## mp_story_late: друга позвали посреди истории (ADR-039, правило 8). В mp_story друзья вместе с первого вечера, а чаще
## ребёнок начинает один, и папа или друг заходит потом. Каждый раз входит новый котик — без вещей и без своих
## отметок. История у него с порога та же, что у хозяина, и дальше они идут вместе:
##  * снизу стучат, хозяин ещё не ответил — карточка зовёт и вошедшего, и отвечает он;
##  * подарок взяли без него, роща уже поёт — второе имя даёт он;
##  * назавтра: игру записали и подняли из файла, хозяин в «Снегу», письмо сложено на два кусочка из трёх — третий читает
##    вошедший, и листок у него на экране;
##  * ядро считает до сигнала — у вошедшего тот же отсчёт, на перекличке отзываются семеро, и котёнок поёт;
##  * всё это прошло без него — игра туда не зовёт, а огоньки на небе горят;
##  * что здесь уже было, новичку говорит одна строка в ленте («Кто стучит? …»), пока было нечего — молчит.

const STAGE_FLAG: String = "--late-stage="
const STAGES: Array[String] = ["knock", "grove", "letter", "count", "sung"]
const FRIENDS: Array[String] = ["Аня", "Борис", "Вера", "Глаша", "Дина"]
## Что слышит каждый, едва войдя. Пусто — ещё ничего не было: зовёт карточка.
const HEARD: Array[String] = ["",
		"Кто стучит? За озером растёт роща «Лу-лу-лу». Всё записано в журнале (J).",
		"Кто стучит? За озером растёт роща «Лу-лу-лу». Всё записано в журнале (J).",
		"Кто стучит? Писем Первой семёрки сложено: 7 из 7. За озером растёт роща «Лу-лу-лу». Всё записано в журнале (J).",
		"Кто стучит? Писем Первой семёрки сложено: 7 из 7. За озером растёт роща «Лу-лу-лу». Всё записано в журнале (J)."]
## Столько считает ядро, пока друг входит: процесс на занятом ПК поднимается дольше самого отсчёта.
const COUNT_HELD: float = 60.0

var _stage: int = 0


func client_args(_i: int) -> PackedStringArray:
	return PackedStringArray(["--nick=" + FRIENDS[_stage], STAGE_FLAG + str(_stage)])


## Гость: на каком месте истории его позвали.
static func _my_stage() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(STAGE_FLAG):
			return int(arg.trim_prefix(STAGE_FLAG))
	return 0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	_seed0 = World.world_seed
	Knock.staged = true
	RollCall.staged = true
	World.yard_skip = false
	make_biome(Biomes.MEADOW, _seed0)
	Net.session["biome"] = World.biome
	player.invuln = 1.0e9
	await _knocking()
	await _grove_sings()
	await _next_day()
	await _half_letter()
	await _counting()
	await _all_sung()
	await _tidy()


## Входит новый друг: котика с прошлого раза, его рюкзака и отметок здесь не помнят. hold_on — что держать, пока он
## входит.
func _comes(stage: int, hold_on: Callable = Callable()) -> bool:
	_stage = stage
	Net.parked.erase(client_uid(0))
	launch([0])
	var t0: int = Time.get_ticks_msec()
	var came: bool = await wait_until(func() -> bool:
		if hold_on.is_valid():
			hold_on.call()
		var p: Player = hero_of(0)
		return p != null and np()._st.has(p.peer_id) and int(np()._st[p.peer_id]["rx"]) >= 5, JOIN_LIMIT)
	mp().extend(Time.get_ticks_msec() - t0)
	ok("хост: %s в игре" % FRIENDS[stage], came)
	if came:
		hero_of(0).invuln = 1.0e9
		await _written(STAGES[stage] + " in")
	return came


## Дело сделано: история у обоих одна, друг уходит.
func _goes() -> void:
	await _written(STAGES[_stage])
	ok("хост: %s ушёл" % FRIENDS[_stage], await wait_until(func() -> bool: return Net.peers.size() == 1, 30.0))


func _knocking() -> void:
	_set_day(1, _dusk())
	ok("хост: первый вечер — снизу стучат", await wait_until(func() -> bool: return Game.knock.state == Knock.St.CALLED, 4.0))
	if not await _comes(0, func() -> void: Game.time_of_day = _dusk()):
		return
	ok("хост: друг у колокольчика", await teleport_proxy(hero_of(0), _at_bell(), 6.0))
	await barrier("bell")
	ok("хост: на стук ответил тот, кто только что вошёл", await wait_until(func() -> bool:
		return Game.knock.state == Knock.St.ANSWERED and note_has("Тебя услышали"), 25.0), _notes())
	_read(player, Knock.DIARY)
	await _goes()


func _grove_sings() -> void:
	var echo: StarEcho = Game.star_echo
	var song: StarEchoSong = Game.star_song
	_set_day(2, 0.3)
	ok("хост: утром подарок берёт хозяин — друга нет, и ростка ему не досталось", await wait_until(func() -> bool:
		return Game.knock.state == Knock.St.GIFT, 4.0) and Game.knock.ring(player, World.yard_bell)
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 1)
	_set_day(2, _dusk())
	await wait_until(func() -> bool: return song.fallen, 4.0)
	_set_day(3, 0.3)
	_blooms(player)
	ok("хост: цветок раскрылся — из озера тянется лапа", await wait_until(func() -> bool:
		return song.awake and echo.bank != StarEcho.NO_BANK, 5.0))
	stand_at_cell(echo.bank)
	await _sing(Beams.R)
	ok("хост: роща запела", song.color == Beams.R, str(song.save_state()))
	var shelf := Vector2i(World.beacon_cell.x + 45, 9)
	World.set_tile(shelf.x, shelf.y + 1, IDs.T.STONE)
	var rod: MachineBase = put_machine(YARD[0], shelf, 0)
	if rod != null:
		rod.placed_by = WormPets.uid_of(player)
		echo.worked(rod)
	_share("step", _step())
	if not await _comes(1):
		return
	hero_of(0).inv.add(Herbarium.petal(Beams.G), 1)
	ok("хост: друг у воды", await teleport_proxy(hero_of(0), _at_lake(), 6.0))
	await barrier("lake")
	ok("хост: второе имя дал он", await wait_until(func() -> bool: return song.words.size() == 1, 30.0)
			and note_has("%s даёт имя за озером" % FRIENDS[1]), "%s | %s" % [song.words, _notes()])
	await _goes()


## Легли спать: игру записали, а наутро подняли из файла.
func _next_day() -> void:
	var before: Dictionary = _tale()
	ok("хост: игра записана", Save.save_game(SLOT), Save.last_error)
	Game.star_song.load_state({}, false)
	Tech.reset()
	Game.knock.reset()
	ok("хост: назавтра история на месте", Save.load_net(SLOT) and _tale() == before, "%s / %s" % [_tale(), before])
	player.invuln = 1.0e9
	await wait(0.4)


func _half_letter() -> void:
	var v: Voyage = Game.voyage
	ok("хост: один улетел в «Снег»", v.travel(Biomes.SNOW))
	for t: Vector2i in World.terminals.duplicate():
		if Tech.letter_parts(0) < 2:
			player._read_terminal(t)
	ok("хост: в письме не хватает кусочка", Tech.letter_parts(0) == 2, str(Tech.read_chapters))
	_share("unread", World.terminals.size())
	if not await _comes(2):
		return
	await barrier("snow")
	hero_of(0)._read_terminal(World.terminals[0])
	ok("хост: последний прочёл друг — письмо сложено", Tech.letter_done(0) and note_has("сложено"), _notes())
	await _goes()
	ok("хост: домой", v.travel(Biomes.MEADOW) and World.world_seed == _seed0)


## Остальные письма и имена — как в mp_story: там их собирают по одному.
func _counting() -> void:
	var song: StarEchoSong = Game.star_song
	_set_day(5, 0.3)
	for land in SevenLetters.LANDS.size():
		for part in SevenLetters.PARTS:
			Tech.read_chapter(SevenLetters.page(land, part))
	song.worked = StarEchoSong.ALL_WORK
	for i in range(1, PETALS.size()):
		song.learn(song.next_shape(), PETALS[i], StarEchoSong.compose(PETALS[i], PETALS[i], 2))
	ok("хост: семь писем и семь имён", Tech.letters_done() == SevenLetters.LANDS.size() and RollCall.song() == ([1, 1, 1] as Array[int]),
			"%d, %s" % [Tech.letters_done(), str(song.words)])
	stand_in_corridor(4)
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	clear_cells(cell + Vector2i(-1, -6), cell + Vector2i(1, 0))
	put_machine("RainbowCore", cell, 0)
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(color)
	player.global_position = World.cell_to_world(cell) + Vector2(16.0, -3.0)
	player.vel = Vector2.ZERO
	player.inv.selected = maxi(0, empty_slot())
	aim(World.cell_to_world(cell))
	hold(KEY_E)
	ok("хост: ядро запущено, до сигнала полторы минуты", await wait_until(func() -> bool: return Game.relay_active, 25.0),
			Game.core_block_text())
	release(KEY_E)
	if not await _comes(3, func() -> void: Game.relay_timer = maxf(Game.relay_timer, COUNT_HELD)):
		return
	_share("left", Game.relay_timer)
	notes.clear()
	await barrier("counting")
	Game.relay_timer = minf(Game.relay_timer, 0.05)
	ok("хост: сигнал ушёл — перекличка", await wait_until(func() -> bool: return RollCallFx.playing(), 5.0))
	await _spin()
	ok("хост: котёнок запел, восьмые — оба котика", notes_with("«Лу-лу-лу!» Котёнок запел первым") == 1
			and notes.any(func(line: String) -> bool: return line.contains("А кто восьмой?") and line.contains(FRIENDS[3])), str(notes))
	await _goes()


func _all_sung() -> void:
	if await _comes(4):
		await _goes()


# ------------------------------------------------------------------ ДРУГ

func run_client(i: int) -> void:
	Knock.staged = true
	RollCall.staged = true
	_stage = _my_stage()
	ok("%s: вошёл" % FRIENDS[_stage], await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0))
	_check(i, "«%s», с порога," % STAGES[_stage], await _same(STAGES[_stage] + " in"))
	if HEARD[_stage] == "":
		ok("%s: рассказывать ещё нечего — о прошлом лента молчит" % FRIENDS[_stage], notes_with("Всё записано") == 0, str(notes))
	else:
		ok("%s: лента говорит, что здесь уже было, — одной строкой" % FRIENDS[_stage], await wait_until(func() -> bool:
			return notes_with(HEARD[_stage]) == 1, WAIT) and notes_with("Кто стучит?") == 1, str(notes))
	match _stage:
		0:
			await _late_knock()
		1:
			await _late_grove()
		2:
			await _late_letter()
		3:
			await _late_count()
		4:
			_late_sung()
	_check(i, "«%s», напоследок," % STAGES[_stage], await _same(STAGES[_stage]))
	finish()


func _late_knock() -> void:
	var knock: Knock = Game.knock
	ok("Аня: снизу стучат — карточка зовёт ответить", await wait_until(func() -> bool:
		return String(knock.call_card(player).get("text", "")) == "Ответь на стук", WAIT), str(knock.call_card(player)))
	await barrier("bell")
	await _at_bell_with(Knock.HINT_ANSWER)
	await _press_e()
	ok("Аня: ответила — и снизу услышали", await wait_until(func() -> bool:
		return knock.state == Knock.St.ANSWERED and note_has("Тебя услышали"), 25.0), _notes())


func _late_grove() -> void:
	var song: StarEchoSong = Game.star_song
	ok("Борис: роща на горизонте, лапа ждёт", song.color == Beams.R and Game.star_echo.waits()
			and Game.star_echo.grove_color() == LightBud.tone_of(Beams.R))
	ok("Борис: история зовёт его туда же, куда хозяина", _step() != "" and _step() == String(share_get("step")),
			"«%s», а хозяина — «%s»" % [_step(), str(share_get("step"))])
	await barrier("lake")
	await _sing(Beams.G)
	ok("Борис: спел — имя у вещи его", await wait_until(func() -> bool:
		return song.words.size() == 1 and note_has("Голосов теперь 2 из 7"), WAIT), _notes())


func _late_letter() -> void:
	ok("Вера: в «Снегу», письмо на два кусочка, а конверты — только над непрочитанными", World.biome == Biomes.SNOW
			and Tech.letter_parts(0) == 2 and World.terminals.size() == int(share_get("unread")),
			"%s, кусочков %d, терминалов %d" % [World.biome, Tech.letter_parts(0), World.terminals.size()])
	await barrier("snow")
	ok("Вера: третий кусочек — и письмо сложено", await wait_until(func() -> bool:
		return Tech.letter_done(0) and note_has("сложено"), WAIT), _notes())
	ok("Вера: листок у неё на экране", await wait_until(_paper_shown, 5.0))


## Виден ли листок с последним кусочком письма (LetterMarks).
func _paper_shown() -> bool:
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			return n.paper.visible and n.paper.text == Lore.letter_part(0, SevenLetters.PARTS - 1)
	return false


func _late_count() -> void:
	ok("Глаша: ядро считает и у неё — столько же", await wait_until(func() -> bool:
		return Game.relay_active and share_get("left") is float and absf(Game.relay_timer - float(share_get("left"))) < 5.0, WAIT),
			"%.0f, а у хозяина %s" % [Game.relay_timer, str(share_get("left"))])
	notes.clear()
	await barrier("counting")
	var went: bool = await wait_until(func() -> bool: return RollCallFx.playing(), 20.0)
	ok("Глаша: сигнал ушёл — перекличка", went)
	var fx: RollCallFx = RollCallFx.live
	if fx != null:
		var rang: Array[int] = fx.rang
		var tune: Array[int] = fx.tune
		await _spin()
		ok("Глаша: отозвались семеро, и котёнок запел", rang.size() == RollCall.SEATS and tune == ([1, 1, 1] as Array[int]),
				"%s, %s" % [str(rang), str(tune)])
	ok("Глаша: «А кто восьмой?» — и она тоже", await wait_until(func() -> bool:
		return notes.any(func(line: String) -> bool: return line.contains("А кто восьмой?") and line.contains("Глаша")), WAIT), str(notes))


func _late_sung() -> void:
	ok("Дина: на небе семь огоньков и новый мир", RollCall.gathered() and RollCall.heard() == RollCall.ALL,
			"%d, %s" % [RollCall.lit(), str(RollCall.song())])
	ok("Дина: к тому, что прошло без неё, игра не зовёт", _step() == "" and RollCall.fresh() == 0 and RollCall.call_card().is_empty(),
			"%s, %d" % [_step(), RollCall.fresh()])
