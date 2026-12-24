extends ScenarioBase
## Игра на компьютере ждёт, пока окно не перед глазами (FocusHold), а протокол прогона не
## приписывает мастерской целей и не зовёт свёрнутую игру занятием.
##  * мигнуло уведомление (меньше FocusHold.GRACE_SEC) — мир не вставал;
##  * окно свёрнуто — мир и время стоят, рюкзак остаётся открытым; вернулись — мир идёт сам;
##  * пауза игрока — его: ни уход, ни возвращение её не снимают;
##  * картинка стоит без окна — игра рисует REST_FPS кадров, вернулись — скорость прежняя; мир на
##    ходу и сеть не замедляются;
##  * сеть, запуск с флагами и сценарии — мир не встаёт;
##  * окно на месте, а нажатий нет полминуты — первый удар по герою не проходит, мир встаёт; мышь
##    задели — стоит, нажали — идёт, и две секунды героя не ранят; играет — удар как удар;
##  * запись: время в фоне — ни занятию, ни месту, ни окну; мастерская названа, цели нет;
##  * телефон, мастерская: плашка не зовёт копать камень и глину для горелки.
##
## Часы раннера стоят вместе с миром — ждём кадрами по часам компьютера (_real).

var _hold: FocusHold = null


func run() -> void:
	player.invuln = 1.0e9
	_hold = UI.focus_hold
	ok("сторож окна создан, мир идёт", _hold != null and not _hold.holding and not get_tree().paused)
	if _hold == null:
		finish()
		return
	await _guards()
	if GamePad.connected():
		_hold.in_tests = true
		ok("подключён геймпад — мир не встаёт: кнопки доходят и без окна", not _hold.can_hold())
	else:
		_hold.in_tests = true
		await _blink()
		await _away()
		await _own_pause()
	await _nobody()
	_hold.in_tests = false
	await _record()
	await _workshop_phone()
	finish()


## Уведомления окна — те же, что шлёт движок.
func _focus(on: bool) -> void:
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN if on else NOTIFICATION_APPLICATION_FOCUS_OUT)


func _real(sec: float) -> void:
	var t0: int = Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - t0) / 1000.0 < sec:
		await get_tree().process_frame


func _guards() -> void:
	_focus(false)
	await _real(FocusHold.GRACE_SEC + 0.5)
	ok("сценарии и запуск с флагами: окна нет, а мир идёт", not _hold.holding and not get_tree().paused)
	ok("мир идёт — и скорость полная", not _hold.resting and not _hold.can_rest())
	_focus(true)
	_hold.in_tests = true
	var role: int = Net.role
	Net.role = Net.Role.HOST
	var online: bool = _hold.can_hold()
	get_tree().paused = true
	var online_rest: bool = _hold.can_rest()
	Net.role = role
	var alone_rest: bool = _hold.can_rest()
	get_tree().paused = false
	ok("в сети мир не встаёт: он идёт у всех", not online)
	ok("пауза в сети скорость не режет, в одиночной — режет", not online_rest and alone_rest)


func _blink() -> void:
	_focus(false)
	await _real(0.4)
	_focus(true)
	await _real(FocusHold.GRACE_SEC + 0.3)
	ok("окно мигнуло — мир не вставал", not _hold.holding and not get_tree().paused)


func _away() -> void:
	UI.panel.open(player)
	var fps0: int = Engine.max_fps
	_focus(false)
	await _real(FocusHold.GRACE_SEC + 0.5)
	ok("окно свёрнуто — игра притихла: %d кадров в секунду" % FocusHold.REST_FPS,
			_hold.resting and Engine.max_fps == FocusHold.REST_FPS, str(Engine.max_fps))
	ok("окно свёрнуто — мир встал, поверх строка «Мир ждёт тебя»", _hold.holding and get_tree().paused and _hold.visible)
	var t0: float = Game.game_time
	var tod0: float = Game.time_of_day
	await _real(1.0)
	ok("пока окна нет, время игры не идёт: ни ночи, ни налёта", Game.game_time == t0 and Game.time_of_day == tod0,
			"%.2f → %.2f" % [t0, Game.game_time])
	_focus(true)
	ok("вернулись — скорость прежняя с того же кадра", not _hold.resting and Engine.max_fps == fps0, str(Engine.max_fps))
	ok("вернулись — мир идёт сам, рюкзак как был открыт", not _hold.holding and not get_tree().paused
			and not _hold.visible and UI.panel.visible and not UI.pause.visible)
	await wait(0.3)
	ok("время снова идёт", Game.game_time > t0)
	UI.panel.close()


func _own_pause() -> void:
	var fps0: int = Engine.max_fps
	UI.pause.open()
	_focus(false)
	await _real(FocusHold.GRACE_SEC + 0.5)
	var held: bool = _hold.holding
	var quiet: bool = _hold.resting and Engine.max_fps == FocusHold.REST_FPS
	_focus(true)
	ok("ушли с паузы — игра притихла, вернулись — скорость прежняя", quiet and Engine.max_fps == fps0)
	ok("пауза игрока остаётся паузой: вернулись — она на месте", not held and UI.pause.visible and get_tree().paused)
	UI.pause.close()
	ok("«Продолжить» — мир идёт", not get_tree().paused)


## Отошёл от компьютера, окно игры на месте: открыт сундук, идёт ниндзя (игра ребёнка 24.12.2026).
func _nobody() -> void:
	release_keys()
	_hold.in_tests = true
	var quiet_ms: int = int(FocusHold.IDLE_SEC * 1000.0) + 500
	player.hp = player.max_hp()
	player.invuln = 0.0
	_hold._input_at = Time.get_ticks_msec()
	player.damage(1.0, Vector2.ZERO, "ninja")
	var hurt: float = player.hp
	ok("играет — удар как удар, мир идёт", hurt < player.max_hp() and not _hold.holding)
	player.invuln = 0.0
	_hold._input_at = Time.get_ticks_msec() - quiet_ms
	var role: int = Net.role
	Net.role = Net.Role.HOST
	var online: bool = _hold.spare(player)
	Net.role = role
	ok("в сети мир идёт у всех — удар проходит", not online and not _hold.dozing)
	await wait(0.2)
	ok("просто тишина мир не останавливает: кто-то смотрит на работников", not _hold.holding and not get_tree().paused)
	player.invuln = 0.0
	player.damage(1000.0, Vector2.ZERO, "ninja")
	ok("нажатий нет полминуты — удар не проходит, мир встал и ждёт", player.hp >= hurt and not player.dead
			and _hold.dozing and _hold.visible and get_tree().paused, "%.1f → %.1f" % [hurt, player.hp])
	var t0: float = Game.game_time
	Input.parse_input_event(InputEventMouseMotion.new())
	await _real(0.5)
	ok("мышь задели — мир стоит", _hold.dozing and Game.game_time == t0)
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_F12
	key.pressed = true
	Input.parse_input_event(key)
	# Кадрами, а не секундами часов: быстрая машина за 0,2 с проигрывает больше WAKE_SAFE_SEC игры.
	for i in 3:
		await get_tree().process_frame
	ok("нажали — мир идёт, герою дали опомниться", not _hold.holding and not _hold.visible and not get_tree().paused
			and player.invuln > 0.5, "%.2f" % player.invuln)
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	await _real(0.2)
	player.invuln = 0.0
	_hold._input_at = Time.get_ticks_msec() - quiet_ms
	player.damage(1.0, Vector2.ZERO, "ninja")
	ok("снова ушёл — снова ждёт", _hold.dozing)
	_focus(false)
	await _real(0.2)
	_focus(true)
	ok("переключился в игру — мир идёт", not _hold.holding and not get_tree().paused)
	player.hp = player.max_hp()
	player.invuln = 1.0e9


func _sum(d: Dictionary) -> float:
	var all: float = 0.0
	for k in d:
		all += float(d[k])
	return all


## Запись: в фоне (сеть, запуск с флагами — мир идёт) время не в счёт; мастерская — без целей.
func _record() -> void:
	var log: PlaytestLog = playtest_log()
	scene.add_child(log)
	await wait(1.5)
	var d: PlayDiary = log.diary
	UI.panel.open(player)
	await wait(1.5)
	log.went_away()
	await wait(0.2)
	var before: Array = [_sum(d.activity_sec), _sum(d.area_sec), _sum(d.window_sec)]
	Engine.time_scale = 8.0
	await wait(30.0)
	Engine.time_scale = 1.0
	var after: Array = [_sum(d.activity_sec), _sum(d.area_sec), _sum(d.window_sec)]
	log.came_back()
	ok("полминуты в фоне с открытым рюкзаком — ни занятию, ни месту, ни окну", before == after and float(before[2]) > 0.0,
			"%s → %s" % [str(before), str(after)])
	UI.panel.close()
	await wait(1.5)
	ok("вернулись — дневник снова считает", _sum(d.activity_sec) > float(after[0]) and _sum(d.area_sec) < float(after[1]) + 5.0,
			"%.1f → %.1f" % [float(after[0]), _sum(d.activity_sec)])
	# Мастерская: карточка была — и её нет.
	log.note_card("Поставь горелку", 0, 1)
	Game.creative = true
	await wait(0.6)
	var goals0: int = log.goals
	Engine.time_scale = 8.0
	await wait_until(func() -> bool: return log.idles >= 1, 40.0)
	Engine.time_scale = 1.0
	ok("в мастерской новых целей в записи нет", log.goals == goals0, str(log.goals - goals0))
	Game.creative = false
	await wait(0.6)
	var log_path: String = log.path
	log.queue_free()
	await wait(0.3)
	var text: String = FileAccess.get_file_as_string(log_path)
	var shop: String = text.get_slice("| мастерская:", 1).get_slice("обычная игра:", 0)
	ok("запись называет мастерскую и возвращение в обычную игру", text.contains("| мастерская:") and text.contains("обычная игра:"))
	ok("простой в мастерской — «в мастерской», а не на старой цели", shop.contains("с** в мастерской") and not shop.contains("Поставь горелку")
			and not shop.contains("подсказка:"), shop.substr(0, 300))
	DirAccess.remove_absolute(log_path)
	DirAccess.remove_absolute(log_path.get_basename() + "_map.png")


## Телефон: шаг обучения — в обычной игре есть, в мастерской плашка про задание молчит.
func _workshop_phone() -> void:
	var hud: HUD = UI.hud
	var touch0: bool = UI.touch_on
	var step0: int = hud.tutorial_step
	UI.touch_on = true
	hud.tutorial_step = HUD.Tut.DIG
	hud._compute_tutorial()
	var usual: String = hud.tutorial_text
	Game.creative = true
	hud._compute_tutorial()
	var shop: String = hud.tutorial_text
	var stage: String = hud._touch_stage_help()
	Game.creative = false
	hud._compute_tutorial()
	var back: String = hud.tutorial_text
	UI.touch_on = touch0
	hud.tutorial_step = step0
	ok("обычная игра: шаг обучения есть, после мастерской — тот же", usual != "" and back == usual, "«%s» / «%s»" % [usual, back])
	ok("мастерская: ни шага обучения, ни этапа сигнала", shop == "" and stage == "", "«%s» / «%s»" % [shop, stage])
