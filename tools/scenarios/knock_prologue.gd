extends ScenarioBase
## «Кто стучит?» — пролог сквозной истории (Knock, docs/home-yard.md, «Кто стучит?»).
##  * день — тихо; сумерки, а котик в шахте — стук ждёт, пока он поднимется; поднялся, пусть и ночью, —
##    колокольчик звонит сам: два коротких, один длинный, Пушок говорит, что это не он; карточка зовёт
##    к колокольчику;
##  * E у колокольчика — ответ: стучи в любом ритме, а замолчал — снизу повторяют удар в удар и в первый
##    раз добавляют свой позывной; пока снизу отвечают, E не перебивает; днём внизу спят;
##  * с первого стука над терминалом лагеря, где про него написано, прыгает конверт; снизу ответили — Пушок и
##    карточка посылают туда, а глава открывается на листке; прочли — карточка молчит, а конверты прыгают над
##    остальными терминалами, пока в журнале нет всех глав;
##  * у каждого из шести жителей своя версия, по разу; принёс, что просили, — сначала задание; кто прошёл
##    кампанию, того Уголёк узнаёт: стучат тем же сигналом, каким он сам мигал из Снега;
##  * утром под колокольчиком росток света: E — в рюкзаке; рюкзак полон — под ногами;
##  * карточка ведёт дальше: посади → горелка → три угля → поверни → ещё восемь, чтобы хватило до цветка →
##    спроси в Мурграде; зовёт раз в день, а сделал шаг — следующий сразу; рядом ядро — у ростка и у дуг
##    горелки разные; росток лежит в сундуке — взять оттуда, помял налёт — починить;
##  * мимо зов не проходит: у игры никого — стук ждёт, пока вернутся; не ответил вечером — раз в день
##    зовёт карточка, и не больше FarmGoal.KNOCK_TIMES раз; живёт далеко от двора — свет толкается прямо
##    под ним и мигают его фонари, а ответил — дальше только у двора;
##  * у столбика сундук, а в арке ядро: пока ждут ответа или лежит подарок, E — колокольчику, а щёлкнул по
##    сундуку сам или подошёл к ядру — им; с блоком в лапе ПКМ строит в арке, а звонит только по колокольчику;
##  * не ответил — три вечера словами, четвёртый только звон, а вернулся в мир — ещё один вечер словами;
##    вечером на звон отзываются снова;
##  * котолёт построен и ждёт ядра и дуг — карточка не забывает и об истории, а пока его защищают или котик
##    заряжает и поворачивает горелку у ядра, о ней молчит;
##  * сохранение; файл до пролога и мусор в нём; где пролога нет — мастерская, карта из мастерской,
##    другой край, проверки;
##  * реплики не длиннее 140 знаков, влезают в ленту и не выдают, кто стучит.

const LINES_MAX: int = 140
## Чего пролог не говорит: ответ — в письмах Семёрки (ADR-039); и чем не пугает.
const SECRETS: Array[String] = ["котён", "кошк", "луминар", "погиб", "страш", "злой", "злая"]

## Последняя строка кампании подводит к этой же загадке (first_flight.gd, outro).
const Flight = preload("res://scripts/campaign/first_flight.gd")

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	World.yard_skip = false
	World.village_force = World.V_SURFACE
	Knock.staged = true
	Game.time_of_day = 0.3
	_make()
	await wait(0.4)
	_texts()
	await _first_evening()
	await _answer()
	_theories()
	await _gift()
	await _to_the_flower()
	_saved()
	await _waits_for_you()
	await _far_from_home()
	await _things_by_the_bell()
	await _three_evenings()
	await _rocket_waits()
	_where_not()
	Knock.staged = false
	Game.knock.reset()
	World.village_force = -1
	_make()
	clear_input()
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.hp = player.max_hp()


func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


func _dusk() -> void:
	Game.time_of_day = Balance.DUSK_START + 0.001


func _night() -> void:
	Game.time_of_day = Balance.NIGHT_START + 0.02


func _next_day() -> void:
	Game.day_number += 1
	Game.time_of_day = 0.3


## Встать у колокольчика двора.
func _to_bell() -> void:
	player.global_position = HomeYard.bell_pos(World.beacon_cell) + Vector2(0.0, -11.0)
	player.vel = Vector2.ZERO
	player.inv.selected = maxi(0, empty_slot())


## Убрать из рюкзака все вещи id: remove_id с числом больше имеющегося не убирает ничего.
func _drop_all(id: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.12)


func _rung() -> bool:
	return await wait_until(func() -> bool: return not KnockFx.playing(), 8.0)


func _card() -> Dictionary:
	return Game.voyage.card(true)


## Узел с конвертами и листком; что над чем висит, он сверяет четыре раза в секунду — здесь сразу.
func _marks() -> LetterMarks:
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			n._poll()
			return n
	return null


## Терминал лагеря с главой «Звоночки».
func _diary_at() -> Vector2i:
	for c in World.terminals:
		if int(World.terminal_chapters.get(c, -1)) == Knock.DIARY:
			return c
	return Vector2i(-1, -1)


# ---------------------------------------------------------------- СЛОВА

func _texts() -> void:
	var all: Array = [Knock.FIRST, Knock.AGAIN, Knock.REPLIED, Knock.PUSHOK_CALL, Knock.PUSHOK_REPLY,
			Knock.PUSHOK_DIARY, Knock.PUSHOK_DAY, Knock.WAITS, Knock.TAKEN, Knock.SHARED, Knock.ALL_TOLD, Knock.LAMP_SEEN,
			Knock.SCOUT_SAVED, Flight.ANSWER_BELOW]
	all.append_array(Knock.THEORIES)
	var long: Array = []
	var told: Array = []
	for text in all:
		if String(text).length() > LINES_MAX or not fits_feed(String(text)):
			long.append(text)
		for word in SECRETS:
			if String(text).to_lower().contains(word):   # i18n: регистр — ищем по русским словам
				told.append(text)
	ok("реплики пролога не длиннее %d знаков и влезают в ленту" % LINES_MAX, long.is_empty(), " | ".join(PackedStringArray(long)))
	ok("пролог не говорит, кто стучит, и не пугает", told.is_empty(), " | ".join(PackedStringArray(told)))
	ok("версий столько же, сколько жителей", Knock.THEORIES.size() == Village.count())
	var chapter: Dictionary = Lore.CHAPTERS[Knock.DIARY]
	var silent: Array = (chapter["variants"] as Array).filter(func(lines: Array) -> bool:
		var page: String = " ".join(PackedStringArray(lines))
		return not (page.contains("две короткие") and page.contains("«Я здесь, отзовись!»")))
	ok("глава, куда посылает Пушок, объясняет стук — какой вариант дневника ни выпади", chapter["title"] == "Звоночки"
			and silent.is_empty(), str(silent))


# ---------------------------------------------------------------- ПЕРВЫЙ ВЕЧЕР

func _first_evening() -> void:
	var bell: YardBell = World.yard_bell
	var nb: YardNeighbour = World.yard_neighbour
	UI.hud.clear_notes()
	await wait(1.2)
	ok("день — снизу тихо, и конвертов в лагере нет", Game.knock.state == Knock.St.QUIET and not KnockFx.playing()
			and _marks().cells.is_empty())
	# Котик в шахте: колокольчика он не слышит, стук его дождётся.
	var pit: Vector2i = Vector2i(World.beacon_cell.x + 30, 0)
	pit.y = int(World.surface[pit.x]) + Knock.DEEP + 4
	clear_cells(pit + Vector2i(-1, -1), pit + Vector2i(1, 0))
	stand_at_cell(pit)
	_dusk()
	await wait(1.4)
	ok("сумерки, а котик в шахте — стук его ждёт", Game.knock.state == Knock.St.QUIET and Game.knock.rang == 0)
	_night()
	await wait(1.2)
	var deep: bool = Game.knock.state == Knock.St.QUIET
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	var called: bool = await wait_until(func() -> bool: return Game.knock.state == Knock.St.CALLED, 3.0)
	called = called and deep and Game.is_night()
	_dusk()
	await wait(0.1)
	ok("поднялся уже ночью — колокольчик звонит сам, Пушок проснулся: «Это не я звонил»", called and KnockFx.playing()
			and bell._swing_t > 0.0 and nb.awake and nb.say_text == HUD.device_words(Tr.shown(Knock.PUSHOK_CALL))
			and note_has("зазвонил сам") and note_has("Это не я звонил"), " | ".join(PackedStringArray(note_texts())))
	var garlands: int = KnockFx.lanterns(World.yard_area()).size()
	ok("гирлянды Большого дерева на месте — есть чему мигать", garlands >= 8, str(garlands))
	var fx: KnockFx = KnockFx.live
	var struck: Array = [0]
	while is_instance_valid(fx) and KnockFx.live == fx:
		struck[0] = fx.struck
		await wait(0.05)
	ok("три удара: два коротких, один длинный", struck[0] == 3 and not bool(KnockFx.CALL[0][2]) and not bool(KnockFx.CALL[1][2])
			and bool(KnockFx.CALL[2][2]), str(struck[0]))
	var c: Dictionary = _card()
	ok("карточка «Сейчас» зовёт ответить и ведёт к колокольчику", String(c.get("text", "")) == "Ответь на стук"
			and Vector2(c.get("at", Vector2.INF)) == bell.bell_center(), str(c))
	UI.hud._compute_tracker()
	ok("та же карточка на экране", UI.hud.card_text == tr("Ответь на стук"), UI.hud.card_text)
	ok("над терминалом, где про этот стук написано, прыгает конверт — и только над ним", _diary_at().x >= 0
			and _marks().cells == ([_diary_at()] as Array[Vector2i]), str(_marks().cells))
	var rang: int = Game.knock.rang
	await wait(1.2)
	ok("за один вечер колокольчик звонит сам один раз", Game.knock.rang == rang and not KnockFx.playing() and Game.knock.calls == 1)


# ---------------------------------------------------------------- ОТВЕТ

## Постучать в колокольчик: E в моменты at (секунды от первого удара).
func _knock_like(at: Array) -> void:
	for i in at.size():
		if i > 0:
			await wait(maxf(0.0, float(at[i]) - float(at[i - 1]) - 0.1))
		hold(KEY_E)
		await wait(0.05)
		release(KEY_E)
		await wait(0.05)


## Промежутки между ударами [секунда, кто, длинный] того, кто звенит who, с сотыми долями.
func _gaps(score: Array, who: int) -> Array:
	var at: Array = []
	for hit in score:
		if int(hit[1]) == who:
			at.append(float(hit[0]))
	var out: Array = []
	for i in range(1, at.size()):
		out.append(snappedf(at[i] - at[i - 1], 0.01))
	return out


func _answer() -> void:
	var bell: YardBell = World.yard_bell
	var diary: PlayDiary = PlayDiary.new()
	diary.hero = player
	diary.start()
	_to_bell()
	var hinted: bool = await wait_until(func() -> bool: return UI.hud.hint_text == tr(Knock.HINT_ANSWER), 2.0)
	ok("у колокольчика плашка «ответить на стук»", hinted, UI.hud.hint_text)
	UI.hud.clear_notes()
	var rings0: int = bell.rings
	await _knock_like([0.0, 0.3, 0.9])
	var fx: KnockFx = KnockFx.live
	ok("E — удар сразу, и фразу слушают дальше: плашка зовёт стучать ещё", Game.knock.state == Knock.St.ANSWERED
			and bell.rings == rings0 + 3 and fx != null and fx.taps.size() == 3 and KnockFx.listening()
			and UI.hud.hint_text == tr(Knock.HINT_MORE) and not note_has("повторили"), UI.hud.hint_text)
	var echoed: bool = await wait_until(func() -> bool: return KnockFx.live != fx or fx.score.size() > 3, 3.0)
	var score: Array = fx.score.duplicate() if is_instance_valid(fx) else []
	var mine: Array = _gaps(score, KnockFx.BELL)
	var below: Array = _gaps(score, KnockFx.BELOW)
	ok("замолчал — снизу повторяют удар в удар, а потом стучат по-своему: два коротких, один длинный", echoed
			and score.size() == 9 and below.slice(0, 2) == mine and below.slice(3) == [0.46, 0.46]
			and bool(score[8][2]) and not bool(score[7][2]), "%s | %s" % [mine, below])
	await wait(0.2)
	await _press_e()
	ok("пока снизу отвечают, E не перебивает: «слушай!», и карточка никуда не торопит", KnockFx.live == fx
			and bell.rings == rings0 + 3 and UI.hud.hint_text == tr(Knock.HINT_LISTEN)
			and String(_card().get("text", "")) == "Ответь на стук", "%s, %s" % [UI.hud.hint_text, _card()])
	var ended: bool = await _rung()
	ok("отзвенело — тебя услышали, Пушок посылает к дневнику Первой семёрки", ended and note_has("Тебя услышали")
			and note_has("Ищи конверт над терминалом"), " | ".join(PackedStringArray(note_texts())))
	var c: Dictionary = _card()
	ok("туда же ведёт карточка", String(c.get("text", "")) == "Прочитай терминал"
			and Vector2(c.get("at", Vector2.INF)) == World.cell_to_world(_diary_at()), str(c))
	diary.stop()
	var lines: String = " | ".join(PackedStringArray(diary.out.map(func(e) -> String: return String(e[1]))))
	ok("в дневнике игры — «ответил на стук»", lines.contains("история: ответил на стук"), lines)
	var world_log: String = " | ".join(Chronicle.lines())
	ok("и в хронике мира, один раз", world_log.count("На стук снизу ответили") == 1, world_log)
	# Дальше — игрушка: вечером любой ритм возвращается, без слов и без позывного.
	UI.hud.clear_notes()
	await _knock_like([0.0, 0.2, 0.4, 0.6, 0.8])
	var again: KnockFx = KnockFx.live
	await wait_until(func() -> bool: return KnockFx.live != again or again.score.size() > 5, 3.0)
	var toy: Array = again.score.duplicate() if is_instance_valid(again) else []
	ok("вечером снизу повторяют любой ритм — без слов и без позывного", toy.size() == 10
			and _gaps(toy, KnockFx.BELL) == _gaps(toy, KnockFx.BELOW) and note_texts().is_empty(), str(toy))
	await _rung()
	# Барабанит без остановки: фраза кончается сама, вспышек не больше, чем раз в FLASH_GAP.
	for i in KnockFx.TAPS_MAX + 3:
		await _knock_like([0.0])
	ok("барабанит без остановки — после %d ударов отвечают" % KnockFx.TAPS_MAX, KnockFx.playing()
			and KnockFx.live.taps.size() == KnockFx.TAPS_MAX and KnockFx.busy())
	await _rung()
	Game.time_of_day = 0.3
	UI.hud.clear_notes()
	World.yard_neighbour.say_t = 0.0
	await _press_e()
	var day: bool = not KnockFx.playing() and note_has("Днём внизу спят")
	UI.hud.clear_notes()
	await wait(0.5)
	await _press_e()
	ok("днём внизу спят: Пушок говорит об этом один раз, дальше — обычный звон", day and not KnockFx.playing()
			and not note_has("Днём внизу спят"), " | ".join(PackedStringArray(note_texts())))
	var by_day: Dictionary = Game.knock.call_card(player)
	_dusk()
	ok("к дневнику без очереди зовут только в вечер ответа, днём — как все дела", by_day.is_empty()
			and not Game.knock.call_card(player).is_empty(), str(by_day))


# ---------------------------------------------------------------- ВЕРСИИ ЖИТЕЛЕЙ

## Какие главы кампании прошёл игрок; ответ — что было. Профиль у сценариев одного процесса общий.
func _flown(chapters: PackedStringArray) -> PackedStringArray:
	var was: PackedStringArray = Profile.load_or_create().campaign_done
	Profile.done_memory = PackedStringArray()
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, Profile.default_path())
	cfg.set_value("campaign", "done", chapters)
	Profile.store(cfg, Profile.default_path())
	return was


func _theories() -> void:
	var chapters: PackedStringArray = _flown(PackedStringArray())
	UI.hud.clear_notes()
	# Рыжику принесли, что он просил: сначала задание, версия — следующим разговором.
	var smith: Dictionary = Village.quest(Village.SMITH, 0)
	player.inv.add(int(smith["item"]), int(smith["need"]))
	var first: String = Tr.shown(Game.village_talk(player, Village.SMITH))
	ok("принёс, что просили, — сначала задание", first.contains("Новое задание") and Game.knock.told == 0, first)
	_drop_all(int(Village.quest(Village.SMITH, 1)["item"]))
	var wrong: Array = []
	for i in Village.count():
		var said: String = Game.village_talk(player, i)
		if said != Knock.THEORIES[i] or Game.knock.told_count() != i + 1:
			wrong.append("%d: %s" % [i, said])
		var next: String = Game.village_talk(player, i)
		if Knock.THEORIES.has(next) or next == "":
			wrong.append("%d, второй раз: %s" % [i, next])
	ok("у каждого из шести жителей своя версия — по разу, дальше обычный разговор", wrong.is_empty(),
			" | ".join(PackedStringArray(wrong)))
	ok("счёт версий в ленте, после шестой — «а кто же прав?»", note_has("Версий собрано: 5 из 6")
			and note_has("А кто же прав?"), " | ".join(PackedStringArray(note_texts())))
	# Кампанию прошли: в последней главе нашли Уголька, и он это помнит. Счёт версий от этого не меняется.
	_flown(PackedStringArray(["post_snow"]))
	Game.knock.told &= ~(1 << Village.SCOUT)
	var saved: String = Game.village_talk(player, Village.SCOUT)
	ok("кто прошёл кампанию, того Уголёк узнаёт: «так я мигал тебе из Снега»", saved == Knock.SCOUT_SAVED
			and Game.knock.told_count() == Village.count(), saved)
	_flown(chapters)


# ---------------------------------------------------------------- УТРО

func _gift() -> void:
	UI.hud.clear_notes()
	_night()
	await wait(0.8)
	ok("та же ночь — подарка ещё нет", Game.knock.state == Knock.St.ANSWERED)
	_next_day()
	var waits: bool = await wait_until(func() -> bool: return Game.knock.state == Knock.St.GIFT, 3.0)
	ok("утро — под колокольчиком что-то светится", waits and Game.knock.gift_waits() and note_has("что-то светится"))
	var c: Dictionary = Game.knock.step(player)
	ok("шаг карточки — «Загляни под колокольчик»", String(c.get("text", "")) == "Загляни под колокольчик", str(c))
	_to_bell()
	var hinted: bool = await wait_until(func() -> bool: return UI.hud.hint_text == tr(Knock.HINT_GIFT), 2.0)
	var had: int = player.inv.count_of(IDs.I.LIGHT_BUD)
	await _press_e()
	ok("E — росток света в рюкзаке, пролог передал его котику", hinted and Game.knock.state == Knock.St.DONE
			and player.inv.count_of(IDs.I.LIGHT_BUD) == had + 1 and note_has("Подарок снизу"), UI.hud.hint_text)
	# Полный рюкзак: росток не пропадает, а ложится под ноги.
	var kept: Array = player.inv.slots.duplicate()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new(IDs.I.SAND, 999)
	Game.knock.state = Knock.St.GIFT
	Game.knock.ring(player, World.yard_bell)
	var fell: ItemEntity = ItemEntity.near(player, IDs.I.LIGHT_BUD, 6)
	ok("рюкзак полон — росток лежит под ногами", Game.knock.state == Knock.St.DONE and fell != null)
	if fell != null:
		fell.free()
	for i in kept.size():
		player.inv.slots[i] = kept[i]


# ---------------------------------------------------------------- К ПЕРВОМУ ЦВЕТКУ

func _step_text() -> String:
	return String(Game.knock.step(player).get("text", ""))


func _to_the_flower() -> void:
	Game.time_of_day = 0.3
	Game.light_blooms = 0
	for id in [IDs.I.STONE, IDs.I.CLAY, IDs.I.BURNER, IDs.I.COAL]:
		_drop_all(int(id))
	FarmGoal.reset()
	# Зов — не раньше минуты дня, потом шаг за шагом: сделал один — на карточке сразу следующий.
	var early0: Dictionary = FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	var early1: Dictionary = FarmGoal.early(player)
	ok("минута дня прошла — карточка зовёт посадить росток", early0.is_empty()
			and String(early1.get("text", "")) == "Посади росток света", "%s → %s" % [early0, early1])
	# Площадка справа от ядра: ростку — земля и пустая клетка сверху, горелке — тот же ряд.
	var base: int = stand_in_corridor(2)
	var spot: Vector2i = Vector2i(World.beacon_cell.x + 13, base - 1)
	clear_cells(spot + Vector2i(-8, -3), spot + Vector2i(1, 0))
	# Росток убрали в сундук — карточка его не забывает.
	var shelf: Chest = put_machine("Chest", spot, 0) as Chest
	shelf.receive_item(IDs.I.LIGHT_BUD, 1)
	_drop_all(IDs.I.LIGHT_BUD)
	var away: Dictionary = Game.knock.step(player)
	ok("росток лежит в сундуке — «Возьми из сундука · Росток света», и стрелка к сундуку", away.get("text", "")
			== "%s · %s" % [tr("Возьми из сундука"), tr(DB.item_name(IDs.I.LIGHT_BUD))]
			and Vector2(away.get("at", Vector2.INF)) == World.cell_to_world(spot), str(away))
	remove_machine(spot)
	World.set_tile(_diary_at().x, _diary_at().y, IDs.T.TERMINAL)   # терминал лагеря стоял на этой же площадке
	World.set_tile(spot.x, base, IDs.T.GRASS)
	var bud: LightBud = put_machine("LightBud", spot, 0) as LightBud
	bud.stamp(player)
	_drop_all(IDs.I.LIGHT_BUD)
	ok("посадил, горелки нет — «Накопай 4 камня»", _step_text() == "Накопай 4 камня", _step_text())
	Game.star_song.awake = true
	ok("первый цветок раскрылся в другом краю или у друга — горелку карточка больше не просит",
			_step_text() != "Накопай 4 камня", _step_text())
	Game.star_song.awake = false
	player.inv.add(IDs.I.STONE, 4)
	player.inv.add(IDs.I.CLAY, 2)
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	ok("дело сдвинулось — карточка держится дальше: «Сделай горелку»",
			String(FarmGoal.early(player).get("text", "")) == "Сделай горелку", str(FarmGoal.early(player)))
	player.inv.remove_id(IDs.I.STONE, 4)
	player.inv.remove_id(IDs.I.CLAY, 2)
	player.inv.add(IDs.I.BURNER, 1)
	ok("горелка в рюкзаке — «Поставь горелку у ростка»", _step_text() == "Поставь горелку у ростка", _step_text())
	player.inv.remove_id(IDs.I.BURNER, 1)
	var burner: Burner = put_machine("Burner", spot + Vector2i(-5, 0), 2) as Burner   # носиком от ростка
	var get_coal: Array = ["Накопай уголь", "%s · %s" % [tr("Возьми из сундука"), tr(DB.item_name(IDs.I.COAL))]]
	var fuel: Dictionary = Game.knock.step(player)
	ok("горелка пустая, угля нет — накопать или взять из сундука, для начала три", get_coal.has(fuel.get("text", ""))
			and fuel.get("have", -1) == 0 and fuel.get("need", -1) == Knock.FIRST_COAL, str(fuel))
	player.inv.add(IDs.I.COAL, 3)
	ok("уголь в рюкзаке — «Положи уголь в горелку»", _step_text() == "Положи уголь в горелку", _step_text())
	burner.add_fuel(IDs.I.COAL, 3)
	burner.enabled = false
	ok("горелка выключена — «Включи горелку»", _step_text() == "Включи горелку", _step_text())
	burner.enabled = true
	var up: int = Beams.DIR.find(Vector2i(0, -1))
	while burner.dir != up:
		burner.turn()
	ok("светит мимо — «Поверни горелку к ростку»", _step_text() == "Поверни горелку к ростку", _step_text())
	var right: int = Beams.DIR.find(Vector2i(1, 0))
	while burner.dir != right:
		burner.turn()
	World.set_tile(spot.x - 2, spot.y, IDs.T.STONE)
	await wait(0.3)
	ok("на пути камень — «Убери блоки перед лучом»", bud.lit == 0 and _step_text() == "Убери блоки перед лучом", _step_text())
	World.set_tile(spot.x - 2, spot.y, IDs.T.AIR)
	var lit: bool = await wait_until(func() -> bool: return bud.lit != 0, 3.0)
	await wait(0.3)
	fuel = Game.knock.step(player)
	ok("луч на ростке, а трёх углей не хватит — сказано сразу, сколько ещё", lit and get_coal.has(fuel.get("text", ""))
			and fuel.get("have", -1) == 3 and fuel.get("need", -1) == 8, str(fuel))
	# Помятый налётом росток и под лучом не растёт: уголь подождёт.
	bud.raid_stop()
	var dent: Dictionary = Game.knock.step(player)
	ok("налёт помял росток — «Почини росток света», стрелка к нему и чем чинить", dent.get("text", "") == "Почини росток света"
			and Vector2(dent.get("at", Vector2.INF)) == bud.global_position
			and dent.get("detail", "") == tr(MachineBase.REPAIR_AFTER_RAID), str(dent))
	ok("к ростку звали уже сколько можно, а про помятый скажут всё равно",
			Game.knock.step(player, [Knock.TITLE]).get("text", "") == "Почини росток света",
			str(Game.knock.step(player, [Knock.TITLE])))
	bud.raid_restart()
	bud.hp = bud.max_hp
	player.inv.add(IDs.I.COAL, 5)
	fuel = Game.knock.step(player)
	ok("набрал восемь — «Положи уголь в горелку»: этого хватит до самого цветка", fuel.get("text", "") == "Положи уголь в горелку"
			and String(fuel.get("detail", "")).contains("до самого цветка"), str(fuel))
	burner.add_fuel(IDs.I.COAL, 8)
	_drop_all(IDs.I.COAL)
	ok("топлива хватит, росток растёт, Бабушку уже спросили — осталось прочитать дневник", bud.lit != 0
			and CallDeeds.fuel_seconds(burner) >= bud.seconds_left() and _step_text() == "Прочитай терминал",
			"горит ещё %.1f с, до цветка %.1f с, шаг %s" % [CallDeeds.fuel_seconds(burner), bud.seconds_left(), Game.knock.step(player)])
	await _read_diary()
	ok("прочитали — пролог всё сказал", bud.lit != 0 and Game.knock.step(player).is_empty(),
			"луч %d, шаг %s" % [bud.lit, Game.knock.step(player)])
	Game.knock.told = 0
	var ask: Dictionary = Game.knock.step(player)
	ok("не спросили — пока росток растёт, карточка ведёт к Бабушке Мурлыке", String(ask.get("text", "")) == "Спроси, кто стучит"
			and Vector2(ask["at"]) == World.village_npcs[Village.ELDER].home, str(ask))
	# Горелка не в ряд с ростком.
	remove_machine(burner.cell)
	var askew: Burner = put_machine("Burner", spot + Vector2i(-4, -1), right) as Burner
	askew.add_fuel(IDs.I.COAL, 3)
	bud.lit = 0
	ok("не в один ряд — «Переставь горелку»", _step_text() == "Переставь горелку", _step_text())
	remove_machine(askew.cell)
	await _core_beside(spot, get_coal)
	Game.light_blooms = 1
	ok("первый цветок раскрылся — о ростке карточка молчит", _step_text() == "Спроси, кто стучит", _step_text())
	var pages: Array = Tech.read_chapters.duplicate()
	for land in SevenLetters.WHO_KNOCKS:
		for part in SevenLetters.PARTS:
			Tech.read_chapters.append(SevenLetters.page(SevenLetters.index_of(land), part))
		var known: String = _step_text()
		Tech.read_chapters = pages.duplicate()
		ok("письмо сказало, кто стучит, — к Бабушке больше не зовём: %s" % Biomes.name_of(land), known == ""
				and _step_text() == "Спроси, кто стучит", "«%s», потом «%s»" % [known, _step_text()])
	remove_machine(spot)
	# Раз в день: минута вышла, а шаг не сделан — до завтра не зовём.
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	var again: Dictionary = FarmGoal.early(player)
	ok("не заинтересовало — в этот день больше не зовём", String(again.get("title", "")) != "Кто стучит?", str(again))
	Game.day_number += 1
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("завтра — ещё раз", String(FarmGoal.early(player).get("title", "")) == "Кто стучит?")
	FarmGoal.reset()


## Прогон первых дней новичка 27.12.2026: росток и ядро рядом, и карточка гоняла котика с одной горелкой туда и
## обратно. Теперь та, что смотрит на ядро, — для дуг, а та, что смотрит на росток, — для него.
func _core_beside(spot: Vector2i, get_coal: Array) -> void:
	var arcs0: int = Game.core_arcs
	var core: Vector2i = spot + Vector2i(-7, 0)
	var nozzle: Vector2i = spot + Vector2i(-5, 0)
	var to_core: int = Beams.DIR.find(Vector2i(-1, 0))
	Game.core_arcs = 0
	put_machine("RainbowCore", core, 0)
	var shared: Burner = put_machine("Burner", nozzle, to_core) as Burner
	await wait(0.2)
	var bud_step: Dictionary = Game.knock.step(player)
	ok("горелка смотрит на ядро — ростку карточка просит свою", bud_step.get("text", "") == "Накопай 4 камня"
			and String(bud_step.get("detail", "")).contains("ростку нужна своя"), str(bud_step))
	shared.dir = Beams.DIR.find(Vector2i(1, 0))
	bud_step = Game.knock.step(player)
	var arc_step: Dictionary = ArcGoal.step(player, 0)
	ok("повернули к ростку — она его: ей уголь, а ядру нужна своя", get_coal.has(bud_step.get("text", ""))
			and arc_step.get("text", "") == "Накопай 4 камня" and String(arc_step.get("detail", "")).contains("растит росток"),
			"%s, %s" % [bud_step, arc_step])
	shared.dir = to_core
	shared.add_fuel(IDs.I.COAL, 1)
	Game.core_arcs = Game.arc_need()
	ok("все дуги горят — горелка свободна: «Поверни горелку к ростку»", _step_text() == "Поверни горелку к ростку", _step_text())
	for cell in [nozzle, core]:
		remove_machine(cell)
	Game.core_arcs = arcs0


## Терминал с конвертом: E — и глава, где этот стук объяснён, открыта на листке; больше к ней не зовут.
func _read_diary() -> void:
	var at: Vector2i = _diary_at()
	var marks: LetterMarks = _marks()
	var hung: bool = marks.cells.has(at)
	var told0: int = Game.knock.told
	Game.knock.told = 0
	var first: String = _step_text()
	Game.knock.told = told0
	ok("дневник к Бабушке не загораживает: не спросили — сначала к ней", hung and first == "Спроси, кто стучит", first)
	stand_beside(at)
	player.inv.selected = maxi(0, empty_slot())
	await wait(0.4)
	hold(KEY_E)
	var read: bool = await wait_until(func() -> bool: return Tech.is_chapter_read(Knock.DIARY), 4.0)
	release(KEY_E)
	await wait(0.3)
	var said: String = " ".join(PackedStringArray(LetterMarks.chapter_sheets(Knock.DIARY).map(
			func(sheet: Array) -> String: return String(sheet[1]))))
	ok("E у терминала — глава «Звоночки» на листке прямо над ним", read and marks.paper.visible
			and marks.paper.title == "Глава 2. Звоночки" and said == Lore.chapter(Knock.DIARY)
			and said.contains("две короткие"), "%s: %s" % [marks.paper.title, marks.paper.text])
	ok("прочли — конверт отсюда ушёл и прыгает над каждой главой, которой в журнале ещё нет",
			Game.knock.diary_cell() == Vector2i(-1, -1) and World.terminals.size() > 1 and not World.terminals.has(at)
			and _marks().cells == World.terminals, "%s из %s" % [_marks().cells, World.terminals])
	var pages: Array = Tech.read_chapters.duplicate()
	Tech.read_chapters = range(Lore.chapter_count())
	ok("в журнале весь дневник — конвертов дома нет", _marks().cells.is_empty(), str(_marks().cells))
	Tech.read_chapters = pages
	marks._sheets.clear()
	marks.paper.close()


# ---------------------------------------------------------------- СОХРАНЕНИЕ

func _saved() -> void:
	Game.knock.told = 5
	var saved: Dictionary = Game.save_state()
	var was: Dictionary = Game.knock.save_state()
	Game.knock.reset()
	Game.load_state(saved)
	ok("пролог пишется в сохранение и читается обратно", saved.get("knock", {}) == was and Game.knock.save_state() == was
			and Game.knock.state == Knock.St.DONE, str(was))
	saved.erase("knock")
	Game.load_state(saved)
	ok("файл до пролога — снизу ещё не стучали", Game.knock.state == Knock.St.QUIET and Game.knock.told == 0)
	for bad in ["пять", [1, 2], {"state": 99, "told": -4, "rang": "вчера"}]:
		Game.knock.load_state(bad)
	ok("мусор в файле пролог не ломает", Game.knock.state == Knock.St.DONE and Game.knock.told == 0 and Game.knock.rang == 0)
	Game.knock.reset()
	ok("новый мир: в файле о прологе ни слова", Game.knock.save_state().is_empty() and not Game.save_state().has("knock"))


# ---------------------------------------------------------------- ЗОВ НЕ ПРОПАДАЕТ

## Кого карточка позовёт вне очереди, когда пройдёт минута дня. HUD спрашивает её и сам — счёт заново.
func _early_call() -> Dictionary:
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	return FarmGoal.early(player)


## Записи ребёнка 26.12.2026: два вечера из трёх у игры никого не было, а днём про стук не напоминал никто.
func _waits_for_you() -> void:
	var hold: FocusHold = UI.focus_hold
	Game.knock.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	release_keys()
	hold.returned()   # у проверок окна перед глазами может и не быть: мир из-за него не встаёт
	hold.in_tests = true
	hold._input_at = Time.get_ticks_msec() - int(FocusHold.IDLE_SEC * 1000.0) - 500
	_next_day()
	_dusk()
	await wait(1.4)
	var quiet: Array = [Game.knock.calls]
	_night()
	await wait(1.2)
	quiet.append(Game.knock.calls)
	hold._input_at = Time.get_ticks_msec()
	var rung: bool = await wait_until(func() -> bool: return KnockFx.playing(), 3.0)
	hold.in_tests = false
	ok("у игры никого — стук ждёт; вернулись среди ночи — стучат", quiet == [0, 0] and rung and Game.knock.calls == 1,
			"%s, потом %d" % [quiet, Game.knock.calls])
	await _rung()
	FarmGoal.reset()
	_next_day()
	var soon: Dictionary = FarmGoal.early(player)
	var called: Dictionary = _early_call()
	ok("не ответил — днём карточка ведёт к колокольчику", String(soon.get("text", "")) != "Ответь на стук"
			and String(called.get("text", "")) == "Ответь на стук"
			and Vector2(called.get("at", Vector2.INF)) == World.yard_bell.bell_center(), "%s → %s" % [soon, called])
	var same_day: String = String(_early_call().get("text", ""))
	Game.day_number += 1
	var next_day: String = String(_early_call().get("text", ""))
	ok("зовёт раз в день, завтра — снова", same_day != "Ответь на стук" and next_day == "Ответь на стук",
			"%s / %s" % [same_day, next_day])
	FarmGoal._knock_calls["call"] = FarmGoal.KNOCK_TIMES
	Game.day_number += 1
	var enough: String = String(_early_call().get("text", ""))
	Game.knock.state = Knock.St.GIFT
	var gift: String = String(_early_call().get("text", ""))
	ok("не хочет отвечать — карточка отстала, а о подарке потом всё равно скажет", enough != "Ответь на стук"
			and gift == "Загляни под колокольчик", "%s / %s" % [enough, gift])
	FarmGoal._knock_calls[Knock.TITLE] = FarmGoal.KNOCK_TIMES
	Game.day_number += 1
	var further: String = String(_early_call().get("text", ""))
	ok("и за подарком не идёт — карточка зовёт к Бабушке, а подарок ждёт под колокольчиком",
			further == "Спроси, кто стучит" and Game.knock.gift_waits(), further)
	FarmGoal.reset()


## Вечер с этого места и с состоянием state: зов, который сейчас звучит (null — не зазвонил).
func _call_here(state: int) -> KnockFx:
	await wait(0.6)   # камера догоняет котика: «слышно ли колокольчик» считают от неё
	Game.knock.reset()
	Game.knock.state = state
	_dusk()
	if not await wait_until(func() -> bool: return KnockFx.playing(), 3.0):
		return null
	return KnockFx.live


## Тот же ребёнок жил в сотне клеток от двора: колокольчик оттуда не виден, а слышно его еле-еле.
func _far_from_home() -> void:
	var under_camp: Vector2 = World.cell_to_world(World.beacon_cell + Vector2i(0, KnockFx.UNDER))
	var garlands: Array[Vector2] = KnockFx.lanterns(World.yard_area())
	var at: Vector2i = Vector2i(World.beacon_cell.x + (100 if World.beacon_cell.x < World.W / 2 else -100), 0)
	at.y = int(World.surface[at.x]) - 1
	clear_cells(at + Vector2i(-2, -3), at + Vector2i(2, 0))
	World.set_tile(at.x, at.y + 1, IDs.T.STONE)
	World.set_tile(at.x + 2, at.y, IDs.T.LIGHT_CRYSTAL)
	stand_at_cell(at)
	var far: KnockFx = await _call_here(Knock.St.QUIET)
	ok("живёт далеко от двора — свет толкается прямо под ним, и мигают его фонари", far != null
			and far._pool_at == World.cell_to_world(at + Vector2i(0, KnockFx.UNDER))
			and far._lamps.has(World.cell_to_world(at + Vector2i(2, 0))) and not far._lamps.has(garlands[0]),
			"" if far == null else "%s, фонарей %d" % [World.world_to_cell(far._pool_at) - at, far._lamps.size()])
	await _rung()
	var later: KnockFx = await _call_here(Knock.St.DONE)
	ok("уже ответил — стучат тихо и только у двора", later != null and later.soft and later._pool_at == under_camp
			and later._lamps == garlands)
	await _rung()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	var home: KnockFx = await _call_here(Knock.St.QUIET)
	ok("дома — как и было: гирлянды Большого дерева и свет под лагерем", home != null and home._pool_at == under_camp
			and home._lamps == garlands)
	await _rung()
	clear_cells(at + Vector2i(2, 0), at + Vector2i(2, 0))


# ---------------------------------------------------------------- РЯДОМ СТОЯТ ВЕЩИ

## Встать в dx px от столбика; курсор — в точке at.
func _by_bell(dx: float, at: Vector2) -> void:
	player.global_position = HomeYard.bell_pos(World.beacon_cell) + Vector2(dx, -11.0)
	player.vel = Vector2.ZERO
	aim(at)
	await wait(0.25)


func _e_kind() -> String:
	return String(player.interact_target().get("kind", ""))


## Снова первый вечер: колокольчик отзвонил сам, на стук ещё не ответили.
func _called_again() -> void:
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	await _call_here(Knock.St.QUIET)
	await _rung()


func _click(at: Vector2) -> void:
	aim(at)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)


## Зонд 27.12.2026: сундук ближе 40 px к котику и ядро ближе 56 px забирали E, и ответить на стук было нельзя.
## А ядро в арку, стоя у столбика, не ставилось: ПКМ звонила.
func _things_by_the_bell() -> void:
	var bell: YardBell = World.yard_bell
	var nothing: Vector2 = World.cell_to_world(_at(1, 4))
	await _called_again()
	var chest: Chest = put_machine("Chest", _at(1, 0), 0) as Chest
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 5)
	player.inv.selected = 0
	await _by_bell(20.0, chest.global_position)   # котик ближе к сундуку
	var hinted: String = UI.hud.hint_text
	await _knock_like([0.0, 0.3, 0.9])
	var fx: KnockFx = KnockFx.live
	ok("сундук у столбика, курсор на нём, в лапе камень — E отвечает на стук, и вся фраза уходит вниз",
			hinted == tr(Knock.HINT_ANSWER) and Game.knock.state == Knock.St.ANSWERED and fx != null and fx.taps.size() == 3
			and not UI.panel.visible, "«%s», ударов %d" % [hinted, 0 if fx == null else fx.taps.size()])
	await _rung()
	player.inv.selected = maxi(0, empty_slot())
	await _by_bell(20.0, nothing)
	var kinds: Array = [_e_kind()]
	await _by_bell(0.0, nothing)
	kinds.append(_e_kind())
	await _by_bell(0.0, chest.global_position)
	kinds.append(_e_kind())
	ok("ответили — E снова у того, что ближе: у сундука — ему, под колокольчиком — колокольчику; под курсором сундук — ему",
			kinds == [Player.ET_CHEST, Player.ET_BELL, Player.ET_CHEST], str(kinds))
	await _called_again()
	await _by_bell(20.0, nothing)
	await _click(chest.global_position)
	var opened: bool = UI.panel.visible and UI.panel.chest == chest
	if UI.panel.visible:
		UI.panel.close()
	ok("щёлкнул по сундуку сам — открылся сундук, а стук подождёт", opened and Game.knock.state == Knock.St.CALLED)
	Game.knock.state = Knock.St.GIFT
	_drop_all(IDs.I.LIGHT_BUD)
	await _by_bell(20.0, chest.global_position)
	hinted = UI.hud.hint_text
	await _press_e()
	ok("и подарок сундук не загораживает", hinted == tr(Knock.HINT_GIFT) and Game.knock.state == Knock.St.DONE
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and not UI.panel.visible, hinted)
	remove_machine(chest.cell)
	await _core_in_the_arch(bell, nothing)
	_drop_all(IDs.I.LIGHT_BUD)
	player.inv.slots[0] = ItemStack.new()
	aim(World.spawn_point + Vector2(0.0, -300.0))


## Место ядра — в арке, в клетке от колокольчика.
func _core_in_the_arch(bell: YardBell, nothing: Vector2) -> void:
	await _called_again()
	player.inv.slots[0] = ItemStack.new(IDs.I.RAINBOW_CORE, 1)
	player.inv.selected = 0
	await _by_bell(0.0, nothing)
	var rings0: int = bell.rings
	await _click(World.cell_to_world(_at(0, 0)))
	ok("ядро в арку ставится и вплотную к столбику: ПКМ строит, а не звонит", World.machines.get(_at(0, 0)) is RainbowCore
			and bell.rings == rings0 and Game.knock.state == Knock.St.CALLED, "звонков %d" % (bell.rings - rings0))
	var kinds: Array = []
	for dx in [32.0, -4.0]:
		await _by_bell(dx, nothing)
		kinds.append(_e_kind())
	ok("ядро в арке: у него E — ему, а под колокольчиком, пока ждут ответа, — колокольчику",
			kinds == [Player.ET_BEACON, Player.ET_BELL], str(kinds))
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 5)
	await _click(bell.bell_center())
	ok("с блоком в лапе щелчок по самому колокольчику звонит", bell.rings == rings0 + 1
			and Game.knock.state == Knock.St.ANSWERED and not World.machines.has(_at(-1, 0))
			and World.get_tile_v(_at(-1, 0)) == IDs.T.AIR, "звонков %d" % (bell.rings - rings0))
	await _rung()
	player.inv.selected = maxi(0, empty_slot())
	await _by_bell(-4.0, nothing)
	var core: String = _e_kind()
	await _by_bell(-4.0, bell.bell_center())
	ok("ответили — E снова у ядра, а колокольчику — курсор на нём", core == Player.ET_BEACON and _e_kind() == Player.ET_BELL,
			"%s, %s" % [core, _e_kind()])
	Game.knock.state = Knock.St.GIFT
	await _by_bell(-4.0, nothing)
	await _press_e()
	ok("подарок берётся и при ядре в арке", Game.knock.state == Knock.St.DONE
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 2, str(player.inv.count_of(IDs.I.LIGHT_BUD)))
	remove_machine(_at(0, 0))


# ---------------------------------------------------------------- НЕ ОТВЕЧАЮТ

func _three_evenings() -> void:
	Game.knock.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	var words: Array = []
	var rung: Array = []
	for evening in Knock.CALLS + 1:
		_next_day()
		UI.hud.clear_notes()
		_dusk()
		rung.append(await wait_until(func() -> bool: return KnockFx.playing(), 3.0))
		words.append([note_has("зазвонил сам"), note_has("Снизу опять стучат"), String(_card().get("text", "")) == "Ответь на стук"])
		await _rung()
	ok("не ответил — зовут три вечера, четвёртый колокольчик только звенит", rung == [true, true, true, true]
			and words == [[true, false, true], [false, true, true], [false, true, true], [false, false, false]], str(words))
	await _back_to_the_world()
	_to_bell()
	await wait(0.2)
	await _press_e()
	ok("ответить можно и потом", Game.knock.state == Knock.St.ANSWERED)
	UI.hud.clear_notes()
	await _rung()
	ok("дневник уже прочитан — Пушок зовёт спросить в Мурграде, карточка вернулась к своему делу",
			note_has("Спроси в Мурграде") and Game.knock.call_card(player).is_empty(), " | ".join(PackedStringArray(note_texts())))


## Мир ребёнка от 26.12.2026: день двадцать шестой, все три вечера словами прошли без него. Вернулся — первый
## вечер снова зовёт словами, второй уже только звенит; в файле при этом всё то же.
func _back_to_the_world() -> void:
	var file: Dictionary = Game.knock.save_state()
	Game.knock.load_state(file)
	var same: bool = Game.knock.save_state() == file and Game.knock.calls == Knock.CALLS
	var words: Array = []
	for evening in 2:
		_next_day()
		UI.hud.clear_notes()
		_dusk()
		var rung: bool = await wait_until(func() -> bool: return KnockFx.playing(), 3.0)
		words.append([rung, note_has("Снизу опять стучат"), String(_card().get("text", "")) == "Ответь на стук"])
		await _rung()
	ok("вернулся в мир, где на стук не ответили, — первый вечер снова зовут словами, второй только звенит", same
			and words == [[true, true, true], [true, false, false]] and Game.knock.calls == Knock.CALLS, str(words))


# ---------------------------------------------------------------- КОТОЛЁТ ЖДЁТ

func _card_text() -> String:
	return String(_card().get("text", ""))


## Прогон первых дней новичка 27.12.2026: котолёт встал на четвёртый день, и до седьмого карточка говорила
## только о ядре. Росток ждал угля, ниндзя приходили каждую вторую ночь — об этом не сказала ни разу.
func _rocket_waits() -> void:
	var v: Voyage = Game.voyage
	v._land_rocket()
	v.loaded_for = v.target_biome()
	await wait(0.4)
	Game.knock.reset()
	Game.knock.state = Knock.St.GIFT
	FarmGoal.reset()
	_next_day()
	var day: Array = [_card_text()]
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	day.append(_card_text())
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	day.append(_card_text())
	ok("котолёт ждёт ядра и дуг — карточка о нём, а раз в день на минуту зовёт к истории", v.is_loaded() and v.fuel < 1.0
			and day[1] == "Загляни под колокольчик" and day[0] == day[2] and day[0] != day[1], str(day))
	Game.knock.reset()
	_next_day()
	_dusk()
	var rung: bool = await wait_until(func() -> bool: return KnockFx.playing(), 3.0)
	var evening: Array = [_card_text()]
	v.fueling = true
	evening.append(_card_text())
	v.fueling = false
	v.fuel = 1.0
	evening.append(_card_text())
	_next_day()
	evening.append(_card_text())
	ok("снизу стучат — до рассвета зовёт ответить, даже если котолёт готов; пока бак заправляется — о нём", rung
			and evening[0] == "Ответь на стук" and evening[1] != "Ответь на стук" and evening[2] == "Ответь на стук"
			and evening[3] == "Садись в котолёт", str(evening))
	await _rung()
	await _not_amid_an_arc(v)
	v.reset()
	FarmGoal.reset()


## Уголь в горелке горит двадцать две секунды, а поход к колокольчику — минута: посреди дуги не зовём.
func _not_amid_an_arc(v: Voyage) -> void:
	Game.knock.reset()
	Game.knock.state = Knock.St.GIFT
	FarmGoal.reset()
	_next_day()
	v.fuel = 0.0
	var away: int = 6 if v.rocket_cell.x > World.beacon_cell.x else -6
	var core: Vector2i = v.rocket_cell + Vector2i(away, 0)
	var nozzle: Vector2i = core + Vector2i(-3, 0)
	clear_box(core + Vector2i(-4, -4), 9, 5)
	var built: bool = MachineBase.place_machine("RainbowCore", core) and put_burner(nozzle, IDs.I.COAL, 2) != null
	_to_bell()
	await wait(0.4)
	var said: Array = [_card_text()]
	stand_at_cell(core + Vector2i(1, 0))
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	said.append(_card_text())
	_to_bell()
	said.append(_card_text())
	ok("котик у ядра и поворачивает горелку — карточка о ней, а отошёл — зовёт к истории", built and v.core_near
			and said == ["Поверни горелку к ядру", "Поверни горелку к ядру", "Загляни под колокольчик"], str(said))
	for cell in [core, nozzle]:
		remove_machine(cell)


# ---------------------------------------------------------------- ГДЕ ПРОЛОГА НЕТ

func _where_not() -> void:
	var here: bool = Knock.enabled()
	Game.creative = true
	var workshop: bool = Knock.enabled()
	Game.creative = false
	Game.handmade = true
	var drawn: bool = Knock.enabled()
	Game.handmade = false
	var biome0: String = World.biome
	World.biome = Biomes.SNOW
	var snow: bool = Knock.enabled()
	World.biome = biome0
	Knock.staged = false
	var check: bool = Knock.enabled()
	Knock.staged = true
	ok("пролог — на лугу у своего дома: не в мастерской, не на её карте, не в другом краю и не в проверках", here
			and not workshop and not drawn and not snow and not check, str([here, workshop, drawn, snow, check]))
	Game.knock.state = Knock.St.CALLED
	Knock.staged = false
	ok("где пролога нет, колокольчик звенит как раньше", not Game.knock.ring(player, World.yard_bell)
			and Game.knock.bell_hint() == "" and Game.knock.theory(player, 0) == "" and Game.knock.call_card(player).is_empty())
	Knock.staged = true
