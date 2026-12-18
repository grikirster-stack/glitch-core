extends ScenarioBase
## «Показать» не меняет мир (C3, #317). Камера уезжает на 2 с и возвращается.
## Хэши мира, машин, позиция героя и сейв до и после совпадают.


func run() -> void:
	player.invuln = 1.0e9
	var hud: HUD = UI.hud
	ok("HUD на месте", hud != null)
	if hud == null or player.camera == null:
		finish()
		return
	Game.help_hidden = false
	await _frames(hud, 3)
	ok("цель показа — не пусто", hud.card_at != Vector2.INF, str(hud.card_at))
	var world0: int = NetWorld.world_hash()
	var mach0: int = NetWorld.machines_hash()
	var pos0: Vector2 = player.global_position
	var save0: int = hash(Save.gather())
	var cam0: Vector2 = player.camera.position
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	hud._card_hit.gui_input.emit(click)
	var aimed: Vector2 = hud.card_at - player.global_position
	ok("камера уехала к цели", player.camera.position.distance_to(aimed) < 1.0,
			"%s, ждали %s" % [player.camera.position, aimed])
	ok("герой на месте", player.global_position == pos0, str(player.global_position))
	ok("мир не изменился", NetWorld.world_hash() == world0, "%d → %d" % [world0, NetWorld.world_hash()])
	ok("машины не изменились", NetWorld.machines_hash() == mach0, "%d → %d" % [mach0, NetWorld.machines_hash()])
	ok("сейв не изменился", hash(Save.gather()) == save0)
	# 2 с показа. Ждём, пока HUD сам вернёт камеру: фиксированные 2.2 с
	# не дожидаются, если кадр длинный и таймер ещё не дотикал.
	var back: bool = await wait_until(func() -> bool:
		return not hud._card_looking and player.camera.position == cam0, 3.0)
	ok("камера вернулась", back, "%s → %s, показ %s" % [cam0, player.camera.position, str(hud._card_looking)])
	ok("после возврата мир тот же", NetWorld.world_hash() == world0 and player.global_position == pos0)
	ok("дерево не на паузе", not get_tree().paused and not UI.blocking())
	await _arrow_follows(hud)
	finish()


## Стрелка цели у края экрана: число на ней — шаги до цели. Раньше слой стрелки
## перерисовывался только при смене цели, и число застывало, пока герой шёл.
func _arrow_follows(hud: HUD) -> void:
	await _frames(hud, 2)
	ok("цель в кадре — стрелки нет", not hud.card_mark_on or hud.card_arrow_dist < 0, str(hud.card_arrow_dist))
	# Цель далеко за краем экрана. Пересчёт карточки придерживаем, чтобы он её не сменил.
	hud._state_t = 1.0e9
	hud.card_at = player.global_position + Vector2(60.0 * float(World.TILE), 0.0)
	hud.card_icon = IDs.I.COAL
	await _frames(hud, 3)
	var d0: int = hud.card_arrow_dist
	ok("стрелка цели показывает шаги до цели", d0 > 0 and d0 == hud._card_distance(),
			"на стрелке %d, до цели %d" % [d0, hud._card_distance()])
	ok("рамка стрелки — в экране", Rect2(Vector2.ZERO, hud.size).grow(0.5).encloses(hud.card_arrow_rect),
			"%s в %s" % [str(hud.card_arrow_rect), str(hud.size)])
	# Герой уходит от цели на пять клеток: число на стрелке обязано вырасти в тот же кадр-два.
	var away: float = -1.0 if hud.card_at.x > player.global_position.x else 1.0
	player.set_physics_process(false)
	player.global_position.x += away * 5.0 * float(World.TILE)
	await _frames(hud, 3)
	ok("герой отошёл — число на стрелке выросло", hud.card_arrow_dist == hud._card_distance()
			and hud.card_arrow_dist > d0, "было %d, стало %d, до цели %d" % [d0, hud.card_arrow_dist, hud._card_distance()])
	# Цель далеко внизу (котик на макушке Большого дерева, плейтест двора): рамка встаёт над
	# хотбаром, карточкой и плашкой, а не поверх первой ячейки хотбара.
	var side: Vector2 = hud.card_at
	hud.card_at = player.global_position + Vector2(0.0, 40.0 * float(World.TILE))
	await _frames(hud, 3)
	var free: bool = hud.card_arrow_dist > 0
	for b in hud.arrow_blocks():
		free = free and not hud.card_arrow_rect.intersects(b)
	var ar: Rect2 = hud.card_arrow_rect
	var at_side: bool = ar.position.x <= HUD.PAD + 1.0 or ar.end.x >= hud.size.x - HUD.PAD - 1.0
	ok("цель внизу — рамка стрелки у бокового края, не на хотбаре, карточке и плашке и не у котика под ногами",
			free and at_side and ar.position.y >= hud.size.y * 0.4
			and Rect2(Vector2.ZERO, hud.size).grow(0.5).encloses(ar),
			"%s, блоки %s" % [str(ar), str(hud.arrow_blocks())])
	hud.card_at = side
	await _frames(hud, 3)
	# Под открытым рюкзаком стрелка прячется.
	UI.toggle_inventory()
	await _frames(hud, 3)
	ok("рюкзак открыт — стрелки нет", hud.card_arrow_dist < 0, str(hud.card_arrow_dist))
	UI.toggle_inventory()
	await _frames(hud, 3)
	ok("рюкзак закрыт — стрелка вернулась", hud.card_arrow_dist == hud._card_distance(), str(hud.card_arrow_dist))
	player.set_physics_process(true)
	hud._state_t = 0.0


func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)
