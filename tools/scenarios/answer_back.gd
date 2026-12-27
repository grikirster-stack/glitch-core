extends ScenarioBase
## Ответ семёрке из телескопа (ADR-039). Номера мест идут по гамме: у синего
## голоса клавиша 3, у жёлтого 4, хотя их маски в обратном порядке.
## Первое имя — два одинаковых слога. Дальше у каждого своё сочетание.
const TUNES := [[0, 0], [1, 0, 1], [2, 0], [3, 2, 3], [4, 3], [5, 4, 5], [6, 5]]

var view: TelescopeView
var diary := PlayDiary.new()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var house: VillageHouse = World.house_of(TelescopeView.STARGAZER)
	ok("есть обсерватория Звёздочки", house != null)
	if house == null:
		finish()
		return
	player.call("_enter_house", house)
	await wait(0.3)
	view = UI.telescope
	var pages: Array = Tech.read_chapters.duplicate()
	var song: Dictionary = Game.star_song.save_state()
	var heard: int = Game.signal_heard
	var sends: int = Game.signal_sends
	var hour: float = Game.time_of_day
	var told: Dictionary = view._told.duplicate()
	var bag: Array = _bag()
	var target: String = Game.voyage.target_biome()
	var route: String = Game.voyage.target
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	var insets0: Vector4 = UI.force_insets
	var canvas0: Vector2 = UI.force_canvas

	RollCall.staged = true
	diary.hero = player
	diary.start()
	_names()
	_gates()
	_keyboard()
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var before: Dictionary = Game.star_song.save_state()
	Game.signal_heard = RollCall.ALL
	_phone(Vector2(1600, 720), Vector4(90, 0, 0, 40), false)
	Game.signal_heard = RollCall.ALL | RollCall.SANG
	_phone(Vector2(1280, 2844), Vector4(0, 100, 0, 60), true)
	ok("в дневнике по одной отметке за каждый разговор и одна за лапу", _told("answer_back") == 4 and _told("answer_wave") == 1)
	ok("цель котолёта и все ячейки рюкзака на месте", target == Game.voyage.target_biome()
			and route == Game.voyage.target and bag == _bag())
	ok("песни не меняют имена и не отправляют новый сигнал", Game.star_song.save_state() == before
			and Game.signal_sends == 1 and Game.signal_heard == (RollCall.ALL | RollCall.SANG))

	view.close()
	view._told = told
	diary.stop()
	RollCall.staged = false
	UI.touch_on = touch0
	UI.force_insets = insets0
	UI.set_ui_scale(scale0, false)
	UI.force_canvas = canvas0
	Tech.read_chapters.assign(pages)
	Game.star_song.load_state(song, false)
	Game.signal_heard = heard
	Game.signal_sends = sends
	Game.time_of_day = hour
	player.call("_leave_house")
	clear_input()
	finish()


func _told(key: String) -> int:
	return int(diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS[key], 0))


func _bag() -> Array:
	var bag: Array = [player.inv.selected]
	for slot: ItemStack in player.inv.slots:
		bag.append([slot.id, slot.count, slot.dna, slot.garden_crop])
	return bag


func _names() -> void:
	Game.star_song.load_state({"color": 1, "beats": 2, "worked": StarEchoSong.ALL_WORK}, false)
	for seat in range(1, RollCall.SEATS):
		var notes: Array[int] = []
		for key in TUNES[seat]:
			notes.append(Herbarium.ORDER[key])
		Game.star_song.learn(seat, notes[0], notes)
	ok("названы все семь мест за озером", Game.star_song.words.size() == StarEchoSong.EXTRA)


func _gates() -> void:
	Game.time_of_day = Balance.NIGHT_START + 0.05
	Game.signal_sends = 1
	Game.signal_heard = RollCall.ALL
	Tech.read_chapters.clear()
	view.closed_ms = -100000
	UI.open_telescope(player)
	ok("без писем нечему отвечать", not view.open_answers() and view.answers == null)
	for land in SevenLetters.LANDS.size():
		for part in SevenLetters.PARTS:
			Tech.read_chapters.append(SevenLetters.page(land, part))
	view.close()
	ok("вне телескопа ответ не начинается", not view.open_answers() and view.answers == null)
	view.closed_ms = -100000
	UI.open_telescope(player)
	Game.time_of_day = 0.3
	ok("даже вся семёрка днём не зовёт", not view.open_answers() and view.answers == null)
	Game.time_of_day = Balance.NIGHT_START + 0.05
	Game.signal_sends = 0
	ok("до первого сигнала ответа нет", not view.open_answers() and view.answers == null)
	Game.signal_sends = 1
	Game.signal_heard = 0
	view.key(KEY_R)
	ok("если письма собрали после сигнала, огоньки видны, но R ещё не зовёт",
			RollCall.lit() == RollCall.ALL and RollCall.heard() == 0 and view.answers == null)
	ok("на карте объяснили, как получить ответ", view.note.contains("сигнал"))
	view.note = ""
	view.click(view.answers_rect().get_center())
	ok("тап без голоса тоже объясняет, что делать", view.answers == null and view.note.contains("сигнал"))
	Game.signal_heard = RollCall.ALL
	ok("семеро слышны, котёнка ещё не слышали", RollCall.heard() == RollCall.ALL and not RollCall.heard_song())
	RollCall.staged = false
	ok("вне истории вход закрыт", not view.open_answers() and view.answers == null)
	RollCall.staged = true
	RollCallFx.play(RollCall.answers())
	ok("не перебиваем тех, кто ещё поёт у ядра", not view.open_answers() and view.answers == null)
	RollCallFx.stop()
	var names: Dictionary = Game.star_song.save_state()
	Game.star_song.load_state({}, false)
	view.click(view.lens_center() + TelescopeView.GAP_AT * view.lens_r())
	ok("тап по кругу звёзд открывает разговор даже до первого имени", view.answers != null)
	if view.answers != null:
		view.answers.press(0)
		ok("без имени голос зовёт к озеру", view.answers.line.contains("озера")
				and view.answers.completed == 0 and view.answers.expected == -1)
		view.click(view.answers_rect().get_center())
		ok("тап по кнопке возврата ведёт на карту", view.answers == null and view.visible)
	Game.star_song.load_state(names, false)


func _keyboard() -> void:
	Game.signal_heard = 1 << 1
	var sel: int = view.sel
	view.key(KEY_UP)
	var pad = view.answers
	if pad != null:
		view.key(KEY_ENTER)
		view.key(KEY_LEFT)
		view.key(KEY_ENTER)
		view.key(KEY_RIGHT)
		view.key(KEY_ENTER)
	ok("стрелки и подтверждение играют На-лу-на с первого слышного места",
			pad != null and pad.completed == 2 and view.sel == sel)
	view.key(KEY_DOWN)
	ok("вниз возвращает к карте", view.visible and view.answers == null)
	view.key(KEY_R)
	var a = view.answers
	ok("R открывает перекличку, даже если слышали только лекаря", a != null and RollCall.heard() == 2)
	if a == null:
		return
	a.press(0)
	ok("неуслышанный голос просит послать сигнал", a.completed == 0 and a.expected == -1 and a.line.contains("сигнал"))
	view.key(KEY_D)
	view.key(KEY_ENTER)
	ok("клавиши карты не меняют край под разговором", view.sel == sel and view.answers == a)
	view.key(KEY_2)
	ok("На… ждёт Лу, хотя звонарь ещё не отвечал", a.selected == 1 and a.expected == 0)
	Game.time_of_day = 0.3
	view._process(90.0)
	ok("рассвет и долгая пауза не прерывают начатое имя", view.answers == a and a.expected == 0)
	view.key(KEY_1)
	ok("На-лу… ещё не всё", a.completed == 0 and a.expected == 1)
	view.key(KEY_2)
	ok("На-лу-на прозвучало целиком", a.completed == 2 and a.expected == -1)
	view.key(KEY_ESCAPE)
	ok("Esc возвращает к прежнему краю на карте", view.visible and view.answers == null and view.sel == sel)
	ok("снова позвать можно только ночью", not view.open_answers() and view.answers == null)


func _phone(canvas: Vector2, insets: Vector4, tap: bool) -> void:
	UI.touch_on = true
	UI.force_insets = insets
	UI.set_ui_scale(2.5, false)
	UI.force_canvas = canvas
	var room: Rect2 = view._room().grow(1.0)
	var button: Rect2 = view.answers_rect()
	ok("кнопка ответа в безопасной области", button.has_area() and room.encloses(button), str([canvas, room, button]))
	var sel: int = view.sel
	view.click(button.get_center())
	var a = view.answers
	ok("тап с карты открывает перекличку", a != null, str(canvas))
	if a == null:
		return
	var centers: Array[Vector2] = []
	var radius: float = a.sky.touch_radius()
	for seat in RollCall.SEATS:
		var at: Vector2 = a.seat_at(seat)
		var apart: bool = true
		for other in centers:
			if at.distance_to(other) < 2.0 * radius:
				apart = false
		if apart and room.encloses(Rect2(at, Vector2.ZERO).grow(radius)) and not button.has_point(at) and not view.close_rect().has_point(at):
			centers.append(at)
	ok("все семь огоньков доступны, области нажатия не пересекаются", centers.size() == 7, str([room, centers, radius]))
	if not tap:
		for tune in TUNES:
			for key in tune:
				view.key(KEY_1 + int(key))
		for i in 3:
			a.tick(0.7)
		ok("семеро ответили, но песню у ядра ещё не слышали — лапа не машет", a.completed == RollCall.ALL
				and not a.waving and a.line == Tr.s(RollCall.CARD_SONG) and _told("answer_wave") == 0)
		view.key(KEY_1)
		view.key(KEY_E)
		ok("E посреди имени закрывает телескоп целиком", not view.visible and view.answers == null and not UI.blocking())
		view.closed_ms = -100000
		UI.open_telescope(player)
		ok("после прерывания открывается карта", view.visible and view.answers == null)
		return

	view.click(a.seat_at(0))
	ok("роще нужен ещё такой же слог", a.expected == 0 and a.completed == 0)
	view.click(a.seat_at(0))
	ok("повторный тап по тому же голосу — Лу-лу", a.completed == 1)
	a.press(1)
	a.press(2)
	ok("ошибка в следующем имени не стирает первое", a.completed == 1)
	ok("можно взять другой голос", a.selected == 2 and a.expected == 0)
	view.key(KEY_1)
	ok("ответили рудокопу, зелёный ещё ждёт", a.completed == 5)
	for seat in [1, 3, 4, 5, 6]:
		for key in TUNES[seat]:
			view.click(a.seat_at(key))
	ok("в кругу все семь имён", a.completed == RollCall.ALL and a.expected == -1 and RollCall.heard_song(), str(a.completed))
	a.tick(0.7)
	a.tick(0.7)
	ok("последний голос успел допеть своё имя", not a.waving and a.sky.sounding == 5)
	a.tick(0.7)
	ok("после песни у ядра в середине круга машет лапа", a.waving and _told("answer_wave") == 1)
	a.press(0)
	a.press(0)
	for i in 3:
		a.tick(0.7)
	ok("повтор рощи звучит без второго приветствия", not a.waving and _told("answer_wave") == 1)
	view.key(KEY_ESCAPE)
	ok("тап по огонькам не выбирает другой край", view.answers == null and view.visible and view.sel == sel)
