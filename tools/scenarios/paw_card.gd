extends ScenarioBase
## Карточка «Сейчас» от первого цветка света до лапы в озере (Knock._paw_step, StarEcho; ADR-039, глава 1).
##  * цветок раскрылся — «Сорви лепестки» у цветка; сорвал — «Отнеси лепесток к озеру» у воды;
##  * лепесток в сундуке у дома — «Возьми из сундука»;
##  * зовёт и того, кто на стук не ответил; пока растёт росток, о лапе молчит;
##  * свой счёт зовов: на пролог сегодня уже звали и все его зовы вышли — к лапе всё равно зовут; вышли
##    зовы к лапе — назавтра карточка ведёт дальше по истории, к колокольчику;
##  * дал первое имя — карточка больше не зовёт;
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
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0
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


## Стучат, а лепестки у котика ждут: пять раз звали к лапе — он не пошёл. Раньше она заслоняла собой всё
## остальное, и к колокольчику карточка не звала до следующей загрузки мира.
func _paw_can_wait() -> void:
	Game.knock.state = Knock.St.CALLED
	FarmGoal.reset()
	FarmGoal._knock_calls[Knock.PAW_TITLE] = FarmGoal.KNOCK_TIMES - 1
	var last: String = _called()
	await wait(0.4)   # HUD спрашивает карточку сам — посреди зова она не меняется
	var still: String = String(FarmGoal.early(player).get("title", ""))
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0
	var same_day: String = _called()
	Game.day_number += 1
	FarmGoal._early = IDs.I.NONE
	FarmGoal._early_from = -1.0
	var next_day: String = _called()
	ok("к лапе пять раз не пошёл — назавтра карточка зовёт к колокольчику", last == Knock.PAW_TITLE
			and still == Knock.PAW_TITLE and same_day not in [Knock.PAW_TITLE, Knock.TITLE] and next_day == Knock.TITLE,
			"%s, %s / %s / %s" % [last, still, same_day, next_day])
	Game.knock.state = Knock.St.QUIET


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
