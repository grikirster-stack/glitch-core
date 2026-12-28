extends "res://tools/scenarios/campaign_common.gd"
## Запись живого прогона (#318) и звёзды глав (ADR-005 § 12.2).
## PlaytestLog в сценариях сам не включается — ставим его руками и смотрим файл:
## цель карточки, простой ≥ 20 с, гибель, итог главы со звёздами.
## Звёзды: первая глава рейса проходится быстро и без гибели — три; профиль хранит лучшее.


func run() -> void:
	player.invuln = 1.0e9
	var m: Mission = start_chapter("postcard")
	ok("первая глава рейса для записи", m != null)
	if m == null:
		finish()
		return
	var log: PlaytestLog = playtest_log()
	scene.add_child(log)
	await wait(0.5)
	ok("файл записи создан", FileAccess.file_exists(log.path), log.path)
	# Версия и мир — в шапке: по записям 26.12.2026 было не узнать, дошло ли до ребёнка исправление.
	var head: String = FileAccess.get_file_as_string(log.path).get_slice("| время |", 0)
	ok("шапка называет версию игры, край, день и номер мира", head.contains("версия %s;" % Profile.build_version())
			and head.contains("мир: %s, день %d, номер %d" % [Biomes.name_of(World.biome), Game.day_number,
					World.world_seed]) and head.contains("- режим: глава"), head)
	# Карточка по кругу между целью и подсказкой «как» (#1473): в записи ребёнка пятьдесят
	# «целей» за одиннадцать минут были двумя. Строка — новая карточка или новый счёт.
	var goals0: int = log.goals
	for k in 2:
		log.note_card("Собери брёвна для склада", 0, 6)
		log.note_card("Зажми левую кнопку мыши на стволе", 0, 6)
	log.note_card("Собери брёвна для склада", 3, 6)
	ok("карточка по кругу между целью и подсказкой — две цели, а не пять", log.goals == goals0 + 2,
			str(log.goals - goals0))
	# Время игры прыгнуло (загрузили сохранение со своим временем, начали заново): не игра и не
	# простой — в записи ребёнка было «снова играет после 1684 с простоя».
	var idles0: int = log.idles
	var t_before: float = log._now()
	Game.game_time += 1684.0
	await wait(0.3)
	var jumped: float = log._now() - t_before
	Game.game_time -= 1684.0
	await wait(0.3)
	ok("время игры прыгнуло вперёд и назад — протокол считает дальше, без простоя",
			jumped < 5.0 and log._now() - t_before < 5.0 and log.idles == idles0,
			"%.1f с, %.1f с, простоев %d" % [jumped, log._now() - t_before, log.idles - idles0])
	ok("итог налёта и постройка — словами, а не ключом и классом", PlaytestLog.damage_words("") == "цело"
			and PlaytestLog.damage_words("device").contains("сломали постройку")
			and PlaytestLog.damage_words("section").contains("стены")
			and PlaytestLog.machine_words("WormBurrow") == DB.item_name(IDs.I.WORM_BURROW)
			and PlaytestLog.machine_words("WormBurrow") != "WormBurrow", PlaytestLog.machine_words("WormBurrow"))
	# Простой: ни одного нажатия 21 с игрового времени (ввод сценария — шов, не Input).
	Engine.time_scale = 8.0
	await wait_until(func() -> bool: return log.idles >= 1, 30.0)
	Engine.time_scale = 1.0
	ok("простой ≥ 20 с записан", log.idles >= 1, "простоев %d" % log.idles)
	# Гибель героя: пишется один раз на фронт, с причиной (#1477) — как её оставляет _die().
	player.death_cause = "lava"
	player.dead = true
	await wait(0.3)
	player.dead = false
	await wait(0.3)
	ok("гибель записана один раз", log.deaths == 1, str(log.deaths))
	ok("глава считает гибель для звезды", m.deaths == 1, str(m.deaths))
	# Откат цели (запись ребёнка 21.12.2026): «Сделай доску склада» будто висела 14 минут, а карточка
	# давно вернулась к брёвнам. Держится RETURN_SEC — строка «снова цель»; мелькнула — нет.
	var hud: HUD = UI.hud
	var real: String = hud.card_text
	ok("у главы есть цель на карточке", real != "", real)
	log.note_card(real, hud.card_have, hud.card_need)
	log.note_card("Сделай доску склада", 0, 0)
	log.note_card(real, hud.card_have, hud.card_need)
	var line0: String = log._card_line
	log._process(0.0)
	var quick: String = log._card_line
	for k in 5:
		log.hold_card(PlaytestLog.RETURN_SEC / 4.0)
	log._process(0.0)
	ok("цель вернулась и держится %d с — строка «снова цель», мелькнула — строки нет" % int(PlaytestLog.RETURN_SEC),
			line0 == "Сделай доску склада" and quick == line0 and log._card_line == real, "%s → %s" % [quick, log._card_line])
	var held0: float = float(log.held[real][0])
	log._away_from = log._now()
	log.hold_card(100.0)
	log._away_from = -1.0
	ok("окно в фоне — минуты цели не идут", is_equal_approx(held0, float(log.held[real][0])), "%.1f с" % held0)
	# Победа: звёзды без второй (гибель была), третья — по времени.
	m.win()
	await wait(0.5)
	var marks: Array = m.star_marks()
	ok("звёзды: пройдена, без гибели — нет", marks.size() == 3 and bool(marks[0]) and not bool(marks[1]),
			str(marks))
	ok("звёзд столько, сколько условий", m.stars == m.star_count() and m.stars >= 1, str(m.stars))
	ok("лучшее в профиле", int(Profile.read_stars().get("postcard", 0)) >= m.stars,
			str(Profile.read_stars()))
	ok("рекорд не перезаписывается меньшим", not Profile.write_best_stars("postcard", 0))
	var es = scene.get("end_screen")
	ok("экран итога показывает звёзды", es != null and int(es.stars) == m.stars
			and (es.star_marks as Array).size() == 3, "звёзд %d" % (int(es.stars) if es != null else -1))
	var log_path: String = log.path
	log.queue_free()
	await wait(0.3)
	var text: String = FileAccess.get_file_as_string(log_path)
	ok("в файле: цель, простой, гибель, итог и сводка", text.contains("цель: «")
			and text.contains("простой") and text.contains("гибель") and text.contains("глава пройдена")
			and text.contains("Итог:"), text.substr(0, 300))
	ok("в файле гибель с причиной словами: «— лава»", text.contains("**гибель** на «") and text.contains("» — лава"))
	ok("причины гибели — словами, как на могилке", PlaytestLog.cause_words("fall") == "упал с высоты"
			and PlaytestLog.cause_words("") == "причина неизвестна" and PlaytestLog.cause_words("ninja") == "ниндзя")
	ok("в файле карточка по кругу — одной строкой, новый счёт — второй; прыжка времени нет",
			text.count("цель: «Собери брёвна для склада» 0/6") == 1 and text.contains("«Собери брёвна для склада» 3/6")
			and text.count("цель: «Зажми левую кнопку мыши на стволе»") == 1 and not text.contains("1684"))
	var goals_at: int = text.find("## Сколько висела каждая цель")
	ok("в файле: откат цели строкой и сколько висела каждая", text.contains("снова цель: «%s»" % real)
			and goals_at > text.find("Итог:") and text.substr(goals_at).contains("- «%s» — " % real), text.substr(maxi(0, goals_at), 200))
	DirAccess.remove_absolute(log_path)
	if es != null:
		es.hide_end()
	# Настоящая гибель: _die() стирает last_cause для следующей жизни, а причину оставляет в
	# death_cause — её и читает запись.
	player.invuln = 0.0
	player.damage(100000.0, Vector2.ZERO, "worm")
	ok("гибель от червя: причина осталась в death_cause, last_cause пуст", player.dead
			and player.death_cause == "worm" and player.last_cause == "", "%s / «%s»" % [player.dead, player.death_cause])
	player.invuln = 1.0e9
	finish()
