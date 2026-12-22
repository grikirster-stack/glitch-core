extends ScenarioBase
## Помощь скрывается и возвращается (C3, #317). Состояние в сейве.
## В новом мире мастерская включается по желанию. Старый выбор восстанавливается.


func run() -> void:
	player.invuln = 1.0e9
	var hud: HUD = UI.hud
	ok("HUD на месте", hud != null)
	if hud == null:
		finish()
		return
	ok("новый мир ведёт к перелёту", Game.help_hidden)
	hud._on_guide_help()
	await _frames(hud, 3)
	var shown: String = hud.card_text
	ok("мастерская включена: первый шаг", shown == "Поставь панель у лагеря", shown)
	hud._on_guide_hide()
	await _frames(hud, 2)
	ok("скрыто: вернулись к складу", hud.card_text == "Собери брёвна для склада", hud.card_text)
	ok("флаг скрытия записан", Game.help_hidden)
	var slot: String = Save.slot
	Save.slot = "guide_hide"
	Save.remove("guide_hide")
	ok("сейв помощи", Save.save_game("guide_hide"))
	Game.help_hidden = false
	ok("загрузка вернула скрытие", Save.load_game("guide_hide") and Game.help_hidden)
	Save.remove("guide_hide")
	Save.slot = slot
	# В старом мире игрок мог ещё не начать мастерскую или уже поставить стену.
	var old: Dictionary = Save.gather()
	var game: Dictionary = old["game"]
	game.erase("guide_latch")
	game.erase("workshop_help")
	old["game"] = game
	Game.help_hidden = true
	Game.guide_latch = 4
	Save.apply(old)
	ok("старый файл без мастерской: основная цель", Game.help_hidden and Game.guide_latch == 0,
			"скрыта %s, защёлка %d" % [Game.help_hidden, Game.guide_latch])
	game["guide_latch"] = 2
	game["help_hidden"] = false
	Save.apply(old)
	ok("продолжаем начатую мастерскую", not Game.help_hidden and Game.guide_latch == 2)
	game["help_hidden"] = true
	Save.apply(old)
	ok("сохраняем скрытие старой мастерской", Game.help_hidden)
	hud._on_guide_help()
	await _frames(hud, 2)
	ok("«?» вернул текущий шаг", hud.card_text == "Поставь дверь", hud.card_text)
	await _record()
	finish()


## Запись прогона (игра ребёнка 21.12.2026): включённая настройкой только смотрит — после второго
## налёта подсказки на месте. Прогон по протоколу (--playtest) прячет их на две минуты, но
## сохранение помнит, что они включены, и конец записи их возвращает.
func _record() -> void:
	var log: PlaytestLog = playtest_log()
	scene.add_child(log)
	await wait(0.2)
	ok("запись настройкой — без вмешательства", not log.hides_help)
	Game.help_hidden = false
	_raids(log, 2)
	ok("запись настройкой: после второго налёта подсказки на месте", not Game.help_hidden and not Game.help_borrowed)
	log._raid_seen = 0
	log.hides_help = true
	_raids(log, 2)
	ok("прогон по протоколу: подсказки спрятаны, в сохранении — включены", Game.help_hidden
			and bool(Save.gather()["game"]["workshop_help"]))
	log._hide_until = log._now()
	log._watch_free()
	ok("две минуты прошли — подсказки вернулись", not Game.help_hidden and not Game.help_borrowed)
	log._raid_seen = 0
	log._hide_until = -1.0
	_raids(log, 2)
	UI.hud._on_guide_hide()
	ok("игрок скрыл подсказки сам — сохранение помнит его выбор", not bool(Save.gather()["game"]["workshop_help"]))
	log._hide_until = log._now()
	log._watch_free()
	ok("скрытое игроком запись не возвращает", Game.help_hidden)
	Game.help_hidden = false
	log._raid_seen = 0
	log._hide_until = -1.0
	_raids(log, 2)
	var path: String = log.path
	var hidden: bool = Game.help_hidden
	log.queue_free()
	await wait(0.2)
	ok("запись закрыли раньше срока — подсказки вернулись", hidden and not Game.help_hidden)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_basename() + "_map.png")


## n налётов глазами записи: предупреждение, налёт, итог. Фазы — подряд, без кадра между ними.
func _raids(log: PlaytestLog, n: int) -> void:
	var was: int = Game.raid_phase
	for k in n:
		for phase in [1, 2, 3, 0]:
			Game.raid_phase = phase
			log._watch_free()
	Game.raid_phase = was


func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)
