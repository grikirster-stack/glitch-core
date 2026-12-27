extends ScenarioBase
## Карточка «Сейчас» от первого цветка света до лапы в озере (Knock._paw_step, StarEcho; ADR-039, глава 1) и
## дальше, к остальным голосам (Knock._names_step, глава 3).
##  * цветок раскрылся — «Сорви лепестки» у цветка; сорвал — «Отнеси лепесток к озеру» у воды;
##  * лепесток в сундуке у дома — «Возьми из сундука»;
##  * рюкзак полон, и лепестки упали под лапы — «Освободи место в рюкзаке», освободил — «Подбери вещь с земли»;
##  * зовёт и того, кто на стук не ответил; пока растёт росток, о лапе молчит;
##  * свой счёт зовов: на пролог сегодня уже звали и все его зовы вышли — к лапе всё равно зовут; вышли
##    зовы к лапе — назавтра карточка ведёт дальше по истории, к колокольчику;
##  * дал первое имя — в тот же день карточка больше не зовёт; есть новый цвет и новое дело двора — зовёт к
##    лапе назавтра, раз в день и не больше пяти раз, а дал ещё имя — день ждёт заново;
##  * озера нет — тоже молчит;
##  * другой край, где есть озеро, — зовёт и там, хотя двора и колокольчика нет.

const RED: int = Beams.R


## Убрать из рюкзака все вещи id: remove_id с числом больше имеющегося не убирает ничего.
func _drop_all(id: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))


func run() -> void:
	player.invuln = 1.0e9
	Knock.staged = true
	Game.time_of_day = 0.3
	Game.reset_run()
	_drop_all(IDs.I.LIGHT_BUD)
	var echo: StarEcho = Game.star_echo
	ok("пока ничего не цвело — о лапе карточка молчит", Game.knock._paw_step(player).is_empty() and echo != null)
	# Цветок раскрылся: счёт цветков мира и пробуждение лапы — как в игре.
	var base: int = stand_in_corridor(2)
	var spot: Vector2i = Vector2i(World.beacon_cell.x + 10, base - 1)
	clear_cells(spot + Vector2i(-2, -3), spot + Vector2i(2, 0))
	World.set_tile(spot.x, base, IDs.T.GRASS)
	var bud: LightBud = put_machine("LightBud", spot, 0) as LightBud
	bud.stamp(player)
	bud.grow = 1.0
	bud.bloom = RED
	Game.light_blooms = 1
	var awake: bool = await wait_until(func() -> bool: return Game.star_song.awake and echo.bank != StarEcho.NO_BANK, 4.0)
	ok("первый цветок раскрылся — лапа проснулась, озеро нашлось", awake, str(echo.bank))
	var pick: Dictionary = Game.knock.step(player)
	ok("карточка зовёт сорвать лепестки и ведёт к цветку — хотя на стук никто не отвечал", Game.knock.state == Knock.St.QUIET
			and String(pick.get("text", "")) == "Сорви лепестки" and Vector2(pick["at"]) == bud.global_position
			and String(pick["title"]) == Knock.PAW_TITLE, str(pick))
	bud.interact(player)
	var petal: int = LightBud.petal_of(RED)
	var carry: Dictionary = Game.knock.step(player)
	ok("сорвал — «Отнеси лепесток к озеру», стрелка — к берегу", player.inv.count_of(petal) == Balance.LIGHT_BUD_PETALS
			and String(carry.get("text", "")) == "Отнеси лепесток к озеру" and int(carry["icon"]) == petal
			and Vector2(carry["at"]) == World.cell_to_world(echo.bank) and int(carry["done"]) > int(pick["done"]), str(carry))
	await _full_bag(bud, petal)
	# Лепестки лежат в сундуке у дома.
	var box: Chest = put_machine("Chest", spot + Vector2i(-3, 0), 0) as Chest
	remove_machine(spot)
	await wait(0.5)
	_drop_all(petal)
	ok("ни цветка, ни лепестка — карточка молчит", Game.knock.step(player).is_empty(), str(Game.knock.step(player)))
	box.receive_item(petal, 3)
	var fetch: Dictionary = Game.knock.step(player)
	ok("лепесток в сундуке у дома — «Возьми из сундука»", String(fetch.get("text", ""))
			== "%s · %s" % [tr("Возьми из сундука"), tr(DB.item_name(petal))] and Vector2(fetch["at"]) == World.cell_to_world(box.cell),
			str(fetch))
	# Приглашение приходит само, как остальные ранние.
	FarmGoal.reset()
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("карточка «Сейчас» зовёт к лапе сама", String(FarmGoal.early(player).get("title", "")) == Knock.PAW_TITLE)
	# На пролог сегодня уже звали, и больше его зовов нет: у лапы свой счёт.
	FarmGoal.reset()
	FarmGoal._knock_day = Game.day_number
	FarmGoal._knock_calls[Knock.TITLE] = FarmGoal.KNOCK_TIMES
	ok("зовы пролога вышли — к лапе зовут в тот же день", _called() == Knock.PAW_TITLE)
	_hang_up()
	ok("второй раз за день — нет", _called() != Knock.PAW_TITLE)
	await _paw_can_wait()
	FarmGoal.reset()
	# Росток уже есть у берега: дал первое имя — и карточка замолчала.
	player.inv.add(petal, 1)
	stand_at_cell(echo.bank)
	await wait(0.4)
	echo.interact(player)
	echo.interact(player)
	ok("дал роще имя — о лапе карточка больше не говорит", Game.star_song.color != 0 and Game.knock.step(player).is_empty(),
			"цвет %d" % Game.star_song.color)
	_other_voices(echo, box, spot)
	_voices_call()
	_voices_words()
	Game.star_song.color = 0
	Game.star_song.beats = 0
	var bank: Vector2i = echo.bank
	echo.bank = StarEcho.NO_BANK
	ok("озера нет — карточка молчит", Game.knock.step(player).is_empty())
	echo.bank = bank
	remove_machine(box.cell)
	await _other_land()
	Knock.staged = false
	Game.reset_run()
	finish()


## Рюкзак забит, и сорванные лепестки не влезли: они лежат под лапами, а карточка о них раньше молчала — так вышло
## в копии мира ребёнка на 26-м дне.
func _full_bag(bud: LightBud, petal: int) -> void:
	_drop_all(petal)
	var cobble: Array[int] = []   # ячейки, которые занял сценарий
	for i in player.inv.open:
		if player.inv.get_slot(i).is_empty():
			player.inv.slots[i] = ItemStack.new(IDs.I.STONE, 99)
			cobble.append(i)
	player.global_position = bud.global_position
	bud.bloom = RED
	bud.interact(player)
	await wait(0.4)
	var full: Dictionary = Game.knock.step(player)
	ok("рюкзак полон, лепестки под лапами — «Освободи место в рюкзаке», на карточке лепесток", player.inv.count_of(petal) == 0
			and String(full.get("text", "")) == "Освободи место в рюкзаке" and int(full["icon"]) == petal
			and String(full["title"]) == Knock.PAW_TITLE and Vector2(full["at"]).distance_to(player.global_position) < 64.0, str(full))
	# Отошёл и освободил место: лепестки ждут у цветка, а не пропали.
	player.global_position += Vector2(-8.0 * World.TILE, 0.0)
	for i in cobble:
		player.inv.slots[i] = ItemStack.new()
	var free: Dictionary = Game.knock.step(player)
	ok("место есть — «Подбери вещь с земли», стрелка к лепесткам", String(free.get("text", "")) == "Подбери вещь с земли"
			and int(free["icon"]) == petal and String(free["detail"]) == tr("Из воды тянется лапа: покажи ей цвет")
			and Vector2(free["at"]).distance_to(bud.global_position) < 64.0, str(free))
	player.global_position = bud.global_position
	var taken: bool = await wait_until(func() -> bool: return player.inv.count_of(petal) == Balance.LIGHT_BUD_PETALS, 4.0)
	ok("подобрал — снова к озеру", taken and String(Game.knock.step(player).get("text", "")) == "Отнеси лепесток к озеру",
			str(Game.knock.step(player)))


## Стучат, а лепестки у котика ждут: пять раз звали к лапе — он не пошёл. Раньше она заслоняла собой всё
## остальное, и к колокольчику карточка не звала до следующей загрузки мира.
func _paw_can_wait() -> void:
	Game.knock.state = Knock.St.CALLED
	FarmGoal.reset()
	FarmGoal._knock_calls[Knock.PAW_TITLE] = FarmGoal.KNOCK_TIMES - 1
	var last: String = _called()
	await wait(0.4)   # HUD спрашивает карточку сам — посреди зова она не меняется
	var still: String = String(FarmGoal.early(player).get("title", ""))
	_hang_up()
	var same_day: String = _called()
	Game.day_number += 1
	_hang_up()
	var next_day: String = _called()
	ok("к лапе пять раз не пошёл — назавтра карточка зовёт к колокольчику", last == Knock.PAW_TITLE
			and still == Knock.PAW_TITLE and same_day not in [Knock.PAW_TITLE, Knock.TITLE] and next_day == Knock.TITLE,
			"%s, %s / %s / %s" % [last, still, same_day, next_day])
	Game.knock.state = Knock.St.QUIET


## Роща запела, а за озером ждут другие голоса: есть новый лепесток и новое дело двора — карточка зовёт к лапе и
## за следующим именем. Раньше история здесь замолкала: о семи голосах говорили только у самой воды.
func _other_voices(echo: StarEcho, box: Chest, spot: Vector2i) -> void:
	var song: StarEchoSong = Game.star_song
	var petal: int = LightBud.petal_of(Beams.B)
	song.worked = 0   # дела, которые сценарий сделал по дороге, не в счёт
	player.inv.add(petal, 1)
	ok("нового дела двора ещё нет — и за следующим именем не зовут", Game.knock.step(player).is_empty()
			and song.new_petal(player.inv) == Beams.B)
	song.remember(2)
	var today: Dictionary = Game.knock.step(player)
	Game.day_number += 1
	var carry: Dictionary = Game.knock.step(player)
	ok("и лепесток, и дело есть — в тот же день молчит, а назавтра ведёт к озеру и говорит, что вырастет", today.is_empty()
			and String(carry.get("text", "")) == "Отнеси лепесток к озеру" and String(carry["title"]) == Knock.VOICES_TITLE
			and int(carry["icon"]) == petal and Vector2(carry["at"]) == World.cell_to_world(echo.bank)
			and String(carry["detail"]).contains(Tr.lower(Tr.s("Домик"))), "%s / %s" % [str(today), str(carry)])
	_drop_all(petal)
	ok("в рюкзаке только спетый цвет — молчит", player.inv.count_of(LightBud.petal_of(RED)) > 0
			and Game.knock.step(player).is_empty(), str(Game.knock.step(player)))
	var bud: LightBud = put_machine("LightBud", spot, 0) as LightBud
	bud.stamp(player)
	bud.grow = 1.0
	bud.bloom = RED
	var known: Dictionary = Game.knock.step(player)
	bud.bloom = Beams.B
	var pick: Dictionary = Game.knock.step(player)
	ok("раскрылся цветок спетого цвета — молчит, нового — «Сорви лепестки»", known.is_empty()
			and String(pick.get("text", "")) == "Сорви лепестки" and int(pick["icon"]) == petal
			and Vector2(pick["at"]) == bud.global_position and String(pick["title"]) == Knock.VOICES_TITLE,
			"%s / %s" % [str(known), str(pick)])
	remove_machine(spot)
	box.receive_item(petal, 1)
	var fetch: Dictionary = Game.knock.step(player)
	ok("новый лепесток в сундуке, рядом со спетыми, — «Возьми из сундука» зовёт за новым", String(fetch.get("text", ""))
			== "%s · %s" % [tr("Возьми из сундука"), tr(DB.item_name(petal))] and int(fetch["icon"]) == petal
			and Vector2(fetch["at"]) == World.cell_to_world(box.cell), str(fetch))
	player.inv.add(petal, 1)
	song.learn(2, Beams.B, StarEchoSong.compose(Beams.B, RED, 2))
	song.remember(3)
	player.inv.add(LightBud.petal_of(Beams.G), 1)
	var named: Dictionary = Game.knock.step(player)
	Game.day_number += 1
	var again: Dictionary = Game.knock.step(player)
	ok("дал имя, и для следующего всё есть — день тишины заново, потом зовёт", song.words.size() == 1 and named.is_empty()
			and String(again.get("title", "")) == Knock.VOICES_TITLE and int(again["icon"]) == LightBud.petal_of(Beams.G)
			and String(again["detail"]).contains(Tr.lower(Tr.s("Базар"))), "%s / %s" % [str(named), str(again)])


## Приглашение приходит само: раз в день, не больше KNOCK_TIMES раз, и пролог не заслоняет.
func _voices_call() -> void:
	FarmGoal.reset()
	var days: Array = []
	for i in FarmGoal.KNOCK_TIMES + 1:
		var first: String = _called()
		_hang_up()
		var second: String = _called()
		_hang_up()
		days.append([first == Knock.VOICES_TITLE, second == Knock.VOICES_TITLE])
		Game.day_number += 1
	ok("к остальным голосам зовёт раз в день и пять раз, а дальше молчит", days.count([true, false]) == FarmGoal.KNOCK_TIMES
			and days[-1] == [false, false], str(days))
	FarmGoal.reset()
	Game.knock.state = Knock.St.CALLED
	ok("на стук ещё не ответил — сначала к колокольчику", _called() == Knock.TITLE)
	Game.knock.state = Knock.St.QUIET
	FarmGoal.reset()


## Слова карточки на всех языках: влезают и переведены.
func _voices_words() -> void:
	var song: StarEchoSong = Game.star_song
	var language: String = Tr.language()
	var bad: Array = []
	song.words.clear()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for shape in range(1, StarEchoSong.SHAPES.size()):
			song.worked = 1 << shape
			Game.knock._names_from = Vector2i(Game.day_number - 1, 0)
			var step: Dictionary = Game.knock.step(player)
			var words: Array = [Tr.s(String(step.get("text", ""))), Tr.s(String(step.get("title", "")))]
			for shown: String in words:
				if shown == "" or shown.split(" ", false).size() > HUD.CARD_WORDS:
					bad.append("%s, карточка: «%s»" % [lang, shown])
			for shown: String in words + [String(step.get("detail", ""))]:
				if lang != Tr.SOURCE and has_cyrillic(shown):
					bad.append("%s, без перевода: «%s»" % [lang, shown])
	Tr.set_language(language, false)
	song.worked = 0
	for mask in [Beams.G, Beams.B]:
		_drop_all(LightBud.petal_of(mask))
	ok("слова о голосах за озером влезают в карточку и переведены", bad.is_empty(), " | ".join(PackedStringArray(bad)))


## Минута карточки вышла: приглашение убрано, и считать до следующего — заново.
func _hang_up() -> void:
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0


## Заголовок карточки, которую позовёт early через минуту дня.
func _called() -> String:
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	return String(FarmGoal.early(player).get("title", ""))


## Снег: первый цветок раскрылся там. Двора нет, а лапа есть — и карточка о ней тоже.
func _other_land() -> void:
	var home: int = World.world_seed
	make_biome(Biomes.SNOW, home)
	Game.time_of_day = 0.3
	Game.star_song.awake = true
	Game.star_song.color = 0
	stand_at_cell(Vector2i(World.beacon_cell.x, int(World.surface[World.beacon_cell.x]) - 1))
	var echo: StarEcho = Game.star_echo
	var lake: bool = await wait_until(func() -> bool: return echo.bank != StarEcho.NO_BANK, 4.0)
	player.inv.add(LightBud.petal_of(RED), 1)
	var carry: Dictionary = Game.knock.step(player)
	ok("другой край: двора нет, а к лапе карточка ведёт", lake and not Knock.enabled()
			and String(carry.get("text", "")) == "Отнеси лепесток к озеру"
			and Vector2(carry["at"]) == World.cell_to_world(echo.bank), "%s %s" % [str(echo.bank), str(carry)])
	make_biome(Biomes.MEADOW, home)
