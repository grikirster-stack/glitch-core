extends ScenarioBase
## Подсказка «как рубить» на карточке — только до первого срубленного дерева (#1475, запись
## прогона ребёнка): за одиннадцать минут карточка сменилась пятьдесят раз — туда-обратно между
## целью «Собери брёвна для склада» и «Зажми левую кнопку мыши на стволе» у каждого ствола,
## хотя ребёнок уже рубил.
##  * у первого ствола карточка учит рубить (на телефоне — жест);
##  * срубил — у следующего ствола на карточке цель, а не подсказка, и на телефоне тоже;
##  * счёт срубленного — в сохранении героя; в старом файле его нет, но брёвна бывали — урок
##    после загрузки не возвращается (#1503).


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var v: Voyage = Game.voyage
	var hud: HUD = UI.hud
	if v == null:
		ok("котолёт: узел есть", false)
		finish()
		return
	player.trees_chopped = 0
	var tree: Plant = v._nearest_log_plant(player.global_position)
	ok("есть дерево для брёвен склада", tree != null)
	if tree == null:
		finish()
		return
	player.global_position = tree.reach_point()
	player.vel = Vector2.ZERO
	await wait(0.2)
	hud._compute_tracker()
	ok("первое дерево: у ствола карточка учит рубить", hud.card_text == "Зажми левую кнопку мыши на стволе",
			hud.card_text)
	aim(tree.hit_rect().get_center())
	press_mouse(MOUSE_BUTTON_LEFT)
	var felled: bool = await wait_until(func() -> bool: return not tree.alive, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("дерево срубили — счёт героя 1", felled and player.trees_chopped == 1, str(player.trees_chopped))
	# Подобранные брёвна убираем: цель склада снова «Собери брёвна».
	await wait(1.5)
	player.inv.remove_id(IDs.I.LOG, player.inv.count_of(IDs.I.LOG))
	var next_tree: Plant = v._nearest_log_plant(player.global_position)
	ok("есть следующее дерево", next_tree != null and next_tree != tree)
	if next_tree == null:
		finish()
		return
	player.global_position = next_tree.reach_point()
	player.vel = Vector2.ZERO
	await wait(0.2)
	hud._compute_tracker()
	ok("срубил одно — у следующего ствола на карточке цель, а не подсказка",
			hud.card_text == "Собери брёвна для склада" and hud.card_have == 0, hud.card_text)
	var was_touch: bool = UI.touch_on
	UI.touch_on = true
	hud._compute_tracker()
	ok("и на телефоне — цель, без жеста", hud.card_text == "Собери брёвна для склада", hud.card_text)
	UI.touch_on = was_touch
	# Счёт срубленного — в сохранении героя (#1503): после загрузки урок не возвращается.
	var saved: Dictionary = player.save_state()
	player.trees_chopped = 0
	player.load_state(saved)
	ok("счёт срубленного едет в сохранении героя", player.trees_chopped == 1, str(player.trees_chopped))
	# Файл старее этого счёта: брёвна в рюкзаке бывали — рубить герой умеет.
	saved.erase("chopped")
	player.trees_chopped = 0
	player.load_state(saved)
	ok("в старом файле счёта нет, а брёвна бывали — урок не возвращается", player.trees_chopped >= 1,
			str(player.trees_chopped))
	hud._compute_tracker()
	ok("после загрузки у ствола на карточке цель, а не урок", hud.card_text == "Собери брёвна для склада", hud.card_text)
	clear_input()
	finish()
