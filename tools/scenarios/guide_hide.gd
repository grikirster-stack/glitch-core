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
	finish()


func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)
