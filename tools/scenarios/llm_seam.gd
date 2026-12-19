extends ScenarioBase
## Шов ввода для внешнего ИИ-агента (tools/llm_play.gd): те же команды, что
## приходят агенту снаружи, — коды клавиш, мировая точка мыши, кнопки мыши.
##
## Сценарий держит контракт из docs/llm-agent.md: если формат команды или
## геометрия цели разъедутся с игрой, падает здесь, а не у агента в поле.

func run() -> void:
	await wait(0.3)

	# 1. Мышь — мировая точка: ЛКМ бьёт по наведённому тайлу (из спавна,
	#    луч от героя до цели ничем не перекрыт).
	var cell: Vector2i = find_mineable()
	ok("найден тайл для добычи", cell.x >= 0, str(cell))
	if cell.x >= 0:
		var tile_before: int = World.get_tile_v(cell)
		aim(World.cell_to_world(cell))
		press_mouse(MOUSE_BUTTON_LEFT)
		var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(cell) != tile_before, 6.0)
		release_mouse(MOUSE_BUTTON_LEFT)
		ok("мышь в мировых координатах: тайл сломан", broke,
			"%s → воздух" % DB.tile_name(tile_before))

	# 2. Клавиши из команды едут в игрока. Ровный пол базы: из спавна герой стоит
	#    в щели между блоками и не сдвигается (удар о сплошной тайл гасит
	#    ускорение) — это мешает проверить ходьбу.
	stand_in_corridor()
	await wait(0.3)
	var x0: float = player.global_position.x
	player.test_input = {"keys": {KEY_D: true}, "mouse": Vector2.ZERO, "mouse_buttons": {}}
	await wait(0.9)
	var step: float = player.global_position.x - x0
	ok("клавиши из команды двигают героя", step > 80.0, "%.1f px" % step)
	player.test_input = {"keys": {}, "mouse": Vector2.ZERO, "mouse_buttons": {}}
	await wait(0.5)
	ok("пустая команда останавливает героя", absf(player.vel.x) < 5.0, "%.1f px/с" % player.vel.x)

	# 3. Растение: цель — хитбокс кроны, а не ствол.
	var pl: Plant = _nearest_plant()
	if pl == null:
		ok("в мире есть растение для рубки", false, "не нашлось")
	else:
		# Ставим героя рядом с деревом: agent-снаружи так и делает — идёт до цели.
		player.global_position = pl.global_position + Vector2(26.0, -6.0)
		player.vel = Vector2.ZERO
		await wait(0.3)
		var trunk: Vector2 = pl.global_position + Vector2(0.0, 6.0)
		var crown: Vector2 = pl.global_position + Vector2(0.0, -20.0)
		ok("ствол вне хитбокса кроны", not pl.hit_rect().has_point(trunk), str(pl.hit_rect()))
		ok("крона в хитбоксе", pl.hit_rect().has_point(crown), str(pl.hit_rect()))
		aim(crown)
		press_mouse(MOUSE_BUTTON_LEFT)
		var chopped: bool = await wait_until(func() -> bool: return not pl.alive, 8.0)
		release_mouse(MOUSE_BUTTON_LEFT)
		ok("по кроне дерево рубят", chopped, "%s" % pl.kind)
		ok("после рубки рядом брёвна", _items_near(pl.global_position, IDs.I.LOG) > 0,
			"брёвен рядом: %d" % _items_near(pl.global_position, IDs.I.LOG))

	# 4. Данные для снимка состояния доступны из игры.
	ok("жители деревни на месте", World.village_npcs.size() > 0, "%d" % World.village_npcs.size())
	ok("у предметов есть названия", DB.item_name(IDs.I.LOG) == "Бревно", DB.item_name(IDs.I.LOG))
	ok("карточка цели доступна", UI.hud != null and str(UI.hud.card_text) != "",
		str(UI.hud.card_text))
	finish()


## Ближайшее взрослое дерево, которое можно рубить и с которого падают брёвна. Колоски и
## кусты срезают так же, но брёвен с них нет (сид 2468: ближе всех к герою — колоски).
func _nearest_plant() -> Plant:
	var best: Plant = null
	var best_d: float = 1.0e9
	for p in World.plants:
		if p == null or not is_instance_valid(p) or not bool(p.alive):
			continue
		if bool(p.get("no_chop")):
			continue
		var info: Dictionary = Plant.info(String(p.kind))
		if int(info.get("logs", 0)) <= 0 or int(info.get("log_item", IDs.I.LOG)) != IDs.I.LOG:
			continue
		if not bool(p.call("grown")):
			continue
		var d: float = p.global_position.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


## Сколько предметов нужного типа лежит рядом с точкой.
func _items_near(pos: Vector2, id: int) -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and c.item_id == id and c.global_position.distance_to(pos) < 64.0:
			n += 1
	return n
