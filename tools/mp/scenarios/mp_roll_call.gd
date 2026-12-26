extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_roll_call, mp_roll_call_server: перекличка по сети (RollCall, ADR-039, глава 4).
##
## Начинает её тот, кто считает мир, а видит и слышит каждый у себя:
##  * письма общие — два письма сложены, и у гостя отзываются те же двое, с позывными на его языке; строки
##    в ленте — у обоих по одному разу; чего гость не видел сам, договаривает хост;
##  * семь писем и семь имён за озером, а они общие (StarEcho.share): котёнок поёт имя рощи и у гостя,
##    вещи на горизонте гостя мигают в ответ; «А кто восьмой?» — имена всех, кто в игре;
##  * огоньки в телескопе горят и у гостя: счёт сигналов — в пакете GLOBAL; кого уже слышали, каждый считает у
##    себя — и карточка гостя к ядру больше не зовёт.
##
## mp_roll_call_server — то же на выделенном сервере: своего героя у него нет, и восьмой — гость.

const WAIT: float = 10.0
const BARS: Array[String] = ["in", "two", "all"]


## Прокрутить перекличку быстрее, чем она идёт: у каждого процесса она своя.
func _spin() -> void:
	while RollCallFx.playing():
		RollCallFx.live._process(0.05)
	await await_frame()


func _heard(line: String) -> bool:
	return await wait_until(func() -> bool: return notes_with(line) > 0, WAIT)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var server: bool = Net.dedicated
	player.invuln = 1.0e9
	RollCall.staged = true
	ok("хост + клиент вошли", await wait_players(2, 90.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 30.0))
	var p0: Player = hero_of(0)
	if p0 != null:
		p0.invuln = 1.0e9
	share_put("server", server)
	# Два письма: читает хост, страницы приезжают клиенту.
	for land in [4, 0]:
		for part in SevenLetters.PARTS:
			Tech.read_chapter(SevenLetters.page(land, part))
	await barrier("in")
	notes.clear()
	var fresh: int = RollCall.count(RollCall.fresh())
	Game._signal_finish()
	ok("хост: сигнал ушёл — перекличка, отвечают двое", RollCallFx.playing() and RollCallFx.live.answers == RollCall.answers()
			and RollCall.count(RollCall.answers()) == 2)
	ok("хост: были двое новых — теперь их слышали", fresh == 2 and RollCall.fresh() == 0, "%d → %d" % [fresh, RollCall.fresh()])
	await _spin()
	ok("хост: сколько отозвалось — в ленте, один раз", notes_with("На перекличке 2 из 7") == 1, str(notes))
	await barrier("two", -1, 60.0)
	# Все письма и семь имён за озером.
	for land in SevenLetters.LANDS.size():
		for part in SevenLetters.PARTS:
			Tech.read_chapter(SevenLetters.page(land, part))
	var song: StarEchoSong = Game.star_song
	song.load_state({"color": 5, "beats": 3, "worked": StarEchoSong.ALL_WORK}, false)
	for i in StarEchoSong.EXTRA:
		var mask: int = [2, 4, 3, 6, 1, 7][i]
		song.learn(i + 1, mask, StarEchoSong.compose(mask, 5, 2))
	Game.star_echo.share()
	await wait(0.6)
	notes.clear()
	Game._signal_finish()
	ok("хост: семь писем и семь имён — котёнок поёт сам", RollCallFx.playing() and RollCallFx.live.tune == ([5, 5, 5] as Array[int])
			and (Game.signal_heard & RollCall.SANG) != 0 and RollCall.fresh() == 0)
	await _spin()
	ok("хост: имя рощи и восьмой — в ленте, по одному разу", notes_with("«Ля-ля-ля!» Котёнок запел первым") == 1
			and notes_with("А кто восьмой?") == 1, str(notes))
	await barrier("all", -1, 60.0)
	song.load_state({}, false)
	Tech.reset()
	Game.signal_sent = false
	Game.signal_sends = 0
	Game.signal_heard = 0
	RollCall.staged = false
	share_clear(["server"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	RollCall.staged = true
	ok("c%d: два письма хозяина — и у гостя" % i, await wait_until(func() -> bool: return RollCall.count(RollCall.answers()) == 2, WAIT),
			str(Tech.read_chapters))
	ok("c%d: этих двоих гость ещё не слышал — карточке есть куда позвать" % i, RollCall.enabled() and RollCall.count(RollCall.fresh()) == 2,
			"%s, %d" % [RollCall.enabled(), RollCall.fresh()])
	notes.clear()
	await barrier("in")
	ok("c%d: перекличка началась и у гостя" % i, await wait_until(func() -> bool: return RollCallFx.playing(), WAIT))
	var fx: RollCallFx = RollCallFx.live
	if fx == null:
		for b in BARS.slice(1):
			await barrier(b)
		finish()
		return
	var rang: Array[int] = fx.rang   # узел уйдёт, а список останется
	var tune: Array[int] = fx.tune
	await _spin()
	ok("c%d: отозвались те же двое — звонарь и фонарщик, снизу повторили" % i, rang == ([0, 6] as Array[int]) and tune.is_empty(),
			str(rang))
	ok("c%d: строки хозяина — и у гостя, по одному разу" % i, await _heard("На перекличке 2 из 7") and notes_with("На перекличке") == 1
			and notes_with("Я понял, что передать") == 1 and notes_with("СИГНАЛ УШЁЛ") == 1, str(notes))
	ok("c%d: огоньки в телескопе горят и у гостя" % i, Game.signal_sends == 1 and RollCall.count(RollCall.lit()) == 2,
			"сигналов %d" % Game.signal_sends)
	ok("c%d: теперь слышал — больше не зовёт" % i, RollCall.fresh() == 0, str(Game.signal_heard))
	notes.clear()
	await barrier("two")
	ok("c%d: вторая перекличка" % i, await wait_until(func() -> bool: return RollCallFx.playing(), WAIT))
	fx = RollCallFx.live
	if fx != null:
		ok("c%d: семь имён пришли и гостю, котёнок поёт у него имя рощи" % i, fx.tune == ([5, 5, 5] as Array[int]) and fx.answers == RollCall.ALL
				and Game.star_song.color == 5 and Game.star_song.words.size() == StarEchoSong.EXTRA, "%s, %d" % [str(fx.tune), fx.answers])
		ok("c%d: и песню он слышал" % i, (Game.signal_heard & RollCall.SANG) != 0 and RollCall.fresh() == 0, str(Game.signal_heard))
	await _spin()
	var both: bool = share_get("server") != true
	ok("c%d: котёнок запел сам, восьмой — все, кто в игре" % i, await _heard("«Ля-ля-ля!» Котёнок запел первым") and await _heard("А кто восьмой?")
			and notes_with("Аня") == 1 and notes_with("Хост") == int(both), str(notes))
	await barrier("all")
	RollCall.staged = false
	finish()
