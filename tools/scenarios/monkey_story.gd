extends "res://tools/scenarios/monkey_play.gd"
## «Обезьянка» посреди сюжета и вражды (ADR-039, ADR-034): те же случайные клавиши, окна и постройки, что у
## monkey_play, а каждое третье действие — дело истории: колокольчик, лампа с позывным, лапа с лепестком,
## терминал с письмом, сигнал, телескоп с огоньками семёрки, перелёт в другой край, дело двора, команда на
## ярмарке, вечер или рассвет. И сохранение с загрузкой посреди любого из них. Начинает с любого места
## истории: с первого вечера, от проснувшейся лапы или когда уже есть письма, имена и сигнал.
##
## story и first_seven проверяют историю в том порядке, в каком она задумана. Эта проба — в каком попало:
##  * после загрузки мир тот же целиком: стук, имена за озером, письма, книги ярмарки;
##  * стук и перекличка всегда кончаются, имена за озером разные, писем не больше семи;
##  * окна закрываются, и котик после любого дела идёт.
##
## Долгая проба руками:
##   godot --headless --fixed-fps 60 --path . -- --scenario=monkey_story --seed=7 --fuzz-ops=2000 [--fuzz-often]
##   … --touch --fuzz-canvas=1600x720 — телефон лёжа;
##   … --scenario-world=worlds/murgrad.json — наш мир: стука, лапы и писем там нет, а сигнал и ярмарка есть.
## По сети то же делают двое — mp_monkey_story.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const STORY_STEPS: int = 120
## Доля дел истории среди шагов.
const STORY_SHARE: float = 0.35
## Перелёт строит новый мир — это секунды: по одному на столько шагов.
const FLIGHT_EVERY: int = 60
## Дольше стольких секунд подряд стук и перекличка звучать не могут.
const SHOW_MAX: float = 45.0
## Часы, у которых в истории что-то начинается: сумерки, ночь, поздняя ночь, рассвет, день.
const HOURS: Array = [Balance.DUSK_START - 0.0005, Balance.NIGHT_START - 0.0005, Balance.NIGHT_START + 0.05,
		Balance.NIGHT_END - 0.0005, 0.3]
## Кнопки телескопа: карта краёв и огоньки семёрки.
const SKY_KEYS: Array = [KEY_R, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_SPACE, KEY_1, KEY_2, KEY_3,
		KEY_4, KEY_5, KEY_6, KEY_7, KEY_E, KEY_ESCAPE]

var _show_from: float = -1.0
var _flights: int = 0


func _init() -> void:
	steps = STORY_STEPS
	labels.append_array(["стук и перекличка кончаются", "имена за озером разные", "писем не больше семи"])


## История начата с любого места: вечер первого дня или озеро уже светится, сосед по ярмарке есть или нет.
func _prepare() -> void:
	open_story()
	Game.fish_in_scenario = true
	player.nick = "Мурка"
	Game.day_number = rng.randi_range(1, 5)
	if Game.day_number > 1:
		Game.star_song.fallen = true
		Game.star_song.awake = rng.randf() < 0.7
		var how: float = rng.randf()
		if how < 0.7:   # половина таких — всё собрано: огоньки ответили, котёнок спел, ждёт Точка сбора
			_go_on(1.0 if how < 0.35 else rng.randf_range(0.4, 1.0))
	if rng.randf() < 0.7:
		Game.fair.command(player, Fair.Act.JOIN)
	print("  сюжет: день %d, лапа %s, писем %d, имён %d, сигналов %d, на ярмарке %s" % [Game.day_number,
			str(Game.star_song.awake), Tech.letters_done(), Game.star_song.words.size() + int(Game.star_song.color != 0),
			Game.signal_sends, str(not Game.fair.view(player).is_empty())])


## История уже идёт: каждая страница письма и каждое имя есть с вероятностью part; сигнал, может быть, уходил.
func _go_on(part: float) -> void:
	for page in range(SevenLetters.page(0, 0), SevenLetters.page_total()):
		if rng.randf() < part:
			Tech.read_chapters.append(page)
	var song: StarEchoSong = Game.star_song
	song.awake = true
	song.color = rng.randi_range(1, 7)
	song.beats = rng.randi_range(2, 3)
	song.worked = StarEchoSong.ALL_WORK
	for mask in range(1, 8):
		if rng.randf() < part:
			song.learn(song.next_shape(), mask, StarEchoSong.compose(mask, song.color, rng.randi_range(2, 3)))
	if rng.randf() < part:
		Game.signal_sends = 1
		Game.signal_heard = RollCall.ALL | RollCall.SANG if part >= 1.0 else rng.randi_range(0, 255)


## Стук, письма и перекличка в проверках молчат, пока их не попросили.
static func open_story() -> void:
	Knock.staged = true
	RollCall.staged = true


func _tidy() -> void:
	Knock.staged = false
	RollCall.staged = false
	RollCallFx.stop()
	Game.fish_in_scenario = false
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))


# ------------------------------------------------------------------ ШАГ ИСТОРИИ

func _own_step() -> String:
	if rng.randf() >= STORY_SHARE:
		return ""
	if online:
		return await _online_step()
	match rng.randi_range(0, 14):
		0, 1:
			return await _bell()
		2, 3, 4:
			return await _paw()
		5, 6:
			return await _hour()
		7:
			return _letter()
		8:
			return _signal()
		9:
			return await _flight()
		10:
			return _yard_work()
		11:
			return _did("лампа зовёт, стук %d" % call_by_lamp(player, rng), "лампа")
		12, 13:
			return await _sky()
	return _fair()


func _tap_e() -> void:
	hold(KEY_E)
	await wait(rng.randf_range(0.02, 0.12))
	release(KEY_E)
	await wait(rng.randf_range(0.02, 0.5))


func _bell() -> String:
	if World.biome != Biomes.MEADOW:
		return _did("колокольчик далеко")
	_step_out()
	player.global_position = HomeYard.bell_pos(World.beacon_cell) + Vector2(rng.randf_range(-6.0, 6.0), -11.0)
	player.vel = Vector2.ZERO
	for i in rng.randi_range(1, 4):
		await _tap_e()
	return _did("звонит, стук %d" % Game.knock.state, "колокольчик")


## Лампа рядом с hero мигнула позывным (LightCall узнал его; как мигать — в answer_lamp).
func call_by_lamp(hero: Player, dice: RandomNumberGenerator) -> int:
	Game.knock.lamp_called(hero.global_position + Vector2(dice.randf_range(-400.0, 400.0), dice.randf_range(-60.0, 0.0)))
	return Game.knock.state


func _paw() -> String:
	var echo: StarEcho = Game.star_echo
	if echo.bank == StarEcho.NO_BANK:
		return _did("лапы нет")
	_step_out()
	var slot: int = rng.randi_range(0, player.inv.hotbar_size - 1)
	player.inv.slots[slot] = ItemStack.new(Herbarium.petal(rng.randi_range(1, 7)), rng.randi_range(1, 3))
	player.inv.selected = slot
	player.inv.changed.emit()
	stand_at_cell(echo.bank)
	return await _sing()


## У воды: показать лепесток, выбрать голос или форму, спеть — в любом порядке; иногда отойти или сменить вещь.
func _sing() -> String:
	var echo: StarEcho = Game.star_echo
	for i in rng.randi_range(1, 7):
		var r: float = rng.randf()
		if r < 0.55:
			aim(echo.global_position + Vector2(0.0, -32.0))
		else:
			aim(echo.global_position + Vector2(rng.randf_range(-70.0, 60.0), rng.randf_range(-110.0, 6.0)))
		await _tap_e()
		if r > 0.95:
			player.inv.selected = rng.randi_range(0, player.inv.hotbar_size - 1)
		elif r > 0.9 and not online:
			player.global_position.x += rng.randf_range(-24.0, 24.0)
	return _did("у лапы: цвет %d, имён %d" % [Game.star_song.color, Game.star_song.words.size()], "лапа")


func _hour() -> String:
	Game.time_of_day = HOURS[rng.randi_range(0, HOURS.size() - 1)]
	await wait(rng.randf_range(0.2, 2.0))
	return _did("час %.2f, день %d" % [Game.time_of_day, Game.day_number], "час истории")


## Телескоп Звёздочки: карта краёв, после сигнала — огоньки семёрки, а когда все в сборе — полянка у рощи (Точка
## сбора). Любые кнопки и щелчки, а иногда — запись и загрузка посреди песни. Закрыть забыли — закроет следующий шаг.
func _sky() -> String:
	var home: VillageHouse = World.house_of(TelescopeView.STARGAZER)
	if home == null:
		return _did("телескопа нет")
	_step_out()
	if rng.randf() < 0.8:
		Game.time_of_day = Balance.NIGHT_START + 0.1
	player._enter_house(home)
	await wait(0.3)
	var opened: bool = UI.telescope.open(player)
	if rng.randf() < 0.7:   # сразу к огонькам, а если уже зовут — и на полянку
		for code in [KEY_R, KEY_UP]:
			await _key(code)
			await wait(rng.randf_range(0.0, 2.6))
	for i in rng.randi_range(2, 12):
		if not UI.telescope.visible:
			break
		var r: float = rng.randf()
		if r < 0.7:
			await _key(int(SKY_KEYS[rng.randi_range(0, SKY_KEYS.size() - 1)]))
		elif r < 0.9:
			await _window_click()
		else:
			_did("запись посреди: %s" % _where())
			await _save_and_load()
		await wait(rng.randf_range(0.0, 0.8))
	return _did("телескоп %s, %s, огоньков %d, семечко %d" % [str(opened), _where(), RollCall.count(RollCall.lit()),
			Game.star_song.gift], "телескоп: %s" % _where())


func _where() -> String:
	if not UI.telescope.visible:
		return "закрыт"
	if UI.telescope.meeting != null:
		return "полянка"
	return "карта" if UI.telescope.answers == null else "огоньки"


func _letter() -> String:
	if World.terminals.is_empty():
		return _did("терминалов нет")
	player._read_terminal(World.terminals[rng.randi_range(0, World.terminals.size() - 1)])
	return _did("терминал: писем %d" % Tech.letters_done(), "терминал")


func _signal() -> String:
	return _did("сигнал %s" % str(send_signal(rng)), "сигнал")


## Радужное ядро есть, все дуги горят — запустить; чаще всего сигнал уходит сразу, без отсчёта.
func send_signal(dice: RandomNumberGenerator) -> bool:
	if not World.machines.values().any(func(m) -> bool: return is_instance_valid(m) and m is RainbowCore):
		put_machine("RainbowCore", World.beacon_cell + Vector2i(8, 0), 0)
	for color in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(color)
	var sent: bool = Game.core_launch()
	if sent and dice.randf() < 0.8:
		Game.relay_timer = 0.05
	return sent


func _flight() -> String:
	if _flights * FLIGHT_EVERY >= steps:
		return _did("котолёт отдыхает")
	_flights += 1
	var to: String = Biomes.ORDER[rng.randi_range(0, Biomes.ORDER.size() - 1)] if World.biome == Biomes.MEADOW else Biomes.MEADOW
	_step_out()
	var flew: bool = Game.voyage.travel(to)
	await wait(0.2)
	return _did("полёт в %s: %s" % [to, str(flew)], "полёт")


func _yard_work() -> String:
	return _did("дело двора: %s" % finish_work(player, rng), "дело двора")


## Дело двора (выпечка, продажа, рейс червя…): хозяин постройки — hero. Соседских не трогаем: это их дела.
func finish_work(hero: Player, dice: RandomNumberGenerator) -> String:
	var own: Array = World.machines.values().filter(func(m) -> bool: return is_instance_valid(m) and not m.permanent)
	if own.is_empty():
		return "построек нет"
	var machine: MachineBase = own[dice.randi_range(0, own.size() - 1)]
	machine.placed_by = WormPets.uid_of(hero)
	if "owner_uid" in machine:
		machine.owner_uid = WormPets.uid_of(hero)
	Game.star_echo.worked(machine)
	return String(machine.kind)


## Любая команда ярмарки, кроме записи: вызов, согласие, мир, дело, обмен, налёт.
func _fair() -> String:
	var act: int = rng.randi_range(Fair.Act.FOCUS, Fair.Act.RAID_MODE)
	var target: int = rng.randi_range(0, Fair.MERCHANT)
	var reply: Dictionary = Game.fair.command(player, act, target)
	return _did("ярмарка: дело %d, кому %d — %s" % [act, target, str(reply["ok"])], "ярмарка")


# ------------------------------------------------------------------ ПО СЕТИ

## Котика носит хост (mp_monkey_story), а здесь — что можно на этом месте: петь лапе, звонить, читать терминал.
## В других местах — команда ярмарки той же дорогой, что из журнала.
func _online_step() -> String:
	var at: Vector2 = player.global_position
	var echo: StarEcho = Game.star_echo
	if echo.bank != StarEcho.NO_BANK and at.distance_to(echo.global_position) < StarEcho.REACH * 1.5:
		var petals: Array = range(player.inv.hotbar_size).filter(func(i: int) -> bool:
			return Herbarium.ORDER.any(func(mask: int) -> bool: return Herbarium.petal(mask) == player.inv.slots[i].id))
		if not petals.is_empty():
			player.inv.selected = int(petals[rng.randi_range(0, petals.size() - 1)])
		return await _sing()
	if at.distance_to(HomeYard.bell_pos(World.beacon_cell)) < 60.0:
		for i in rng.randi_range(1, 4):
			await _tap_e()
		return _did("звонит, стук %d" % Game.knock.state, "колокольчик")
	for t: Vector2i in World.terminals:
		if at.distance_to(World.cell_to_world(t)) < 60.0:
			aim(World.cell_to_world(t))
			await _tap_e()
			return _did("терминал: писем %d" % Tech.letters_done(), "терминал")
	var act: int = [Fair.Act.JOIN, Fair.Act.FOCUS, Fair.Act.INVITE, Fair.Act.ACCEPT, Fair.Act.PEACE, Fair.Act.TRADE,
			Fair.Act.RAID][rng.randi_range(0, 6)]
	UI.journal._fair_action({"act": act, "target": rng.randi_range(0, Fair.MERCHANT)})
	await wait(0.1)
	return _did("ярмарка: дело %d" % act, "ярмарка")


# ------------------------------------------------------------------ ПРОВЕРКИ

func _look_around() -> void:
	super()
	if not KnockFx.playing() and not RollCallFx.playing():
		_show_from = -1.0
	elif _show_from < 0.0:
		_show_from = runner.sim_time
	elif runner.sim_time - _show_from > SHOW_MAX:
		_mark("стук и перекличка кончаются", "звучит дольше %d с" % int(SHOW_MAX))
	var song: StarEchoSong = Game.star_song
	var shapes: Dictionary = {}
	var voices: Dictionary = {}
	for word: Dictionary in song.words:
		shapes[word.shape] = true
		voices[word.color] = true
	if shapes.size() != song.words.size() or voices.size() != song.words.size() or voices.has(song.color) \
			or song.words.size() > StarEchoSong.EXTRA:
		_mark("имена за озером разные", "роща %d, имена %s" % [song.color, str(song.words)])
	if Tech.letters_done() > SevenLetters.LANDS.size():
		_mark("писем не больше семи", str(Tech.letters_done()))
