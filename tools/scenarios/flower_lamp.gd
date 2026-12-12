extends ScenarioBase
## Фонарик-цветок (docs/light-flower.md, ADR-018 § 4, этап Ц2б): фонарик, в который кладут
## лепесток цветка света, — и он светит его цветом.
##  * рецепт: фонарь и стекло, раздел «Основа»; строка закрыта, пока в лапах не побывал лепесток;
##  * пустой фонарик не светит: подсказка над хотбаром и E пустой лапой говорят, что делать;
##  * E с красным лепестком в лапе: один лепесток ушёл внутрь, фонарик светит красным;
##  * тот же лепесток второй раз не берёт; синий — меняет цвет, красный возвращается в рюкзак;
##  * E не с лепестком — что внутри и как сменить цвет;
##  * пакет сети и файл: цвет лепестка возвращается, свет зажигается снова;
##  * сняли фонарик — предмет в рюкзаке, лепесток падает рядом и подбирается;
##  * фонарик и лепестки не продаются и не горят.

## Ряд стенда в небе: над ним пусто, под ним — полка.
const ROW: int = 30

var _x0: int = 0
var _hud: HUD = null


func run() -> void:
	player.invuln = 1.0e9
	_hud = UI.hud
	Game.time_of_day = 0.30
	_x0 = World.W / 2 + 40
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 8, ROW + 3))
	for x in range(_x0 - 4, _x0 + 9):
		World.set_tile(x, ROW + 1, IDs.T.STONE)
	stand_at_cell(Vector2i(_x0, ROW))
	await wait(0.2)
	_recipe()
	await _petals()
	await _save_net()
	await _taken()
	_data()
	for c in World.machines.keys():
		var cell: Vector2i = c
		if cell.x >= _x0 - 4 and cell.x <= _x0 + 8 and cell.y >= ROW - 6 and cell.y <= ROW + 3:
			remove_machine(cell)
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 8, ROW + 3))
	player.invuln = 0.0
	finish()


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _clear_petals() -> void:
	for id in range(IDs.I.PETAL_R, IDs.I.PETAL_W + 1):
		player.inv.remove_id(id, player.inv.count_of(id))


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.FLOWER_LAMP)
	ok("фонарик-цветок делают лапками: фонарь и стекло; раздел крафта — «Основа»", not r.is_empty()
			and int(r["in"].get(IDs.I.LAMP, 0)) == 1 and int(r["in"].get(IDs.I.GLASS, 0)) == 1 and int(r["amount"]) == 1
			and CraftCats.of(IDs.I.FLOWER_LAMP) == CraftCats.BASE and DB.item_place(IDs.I.FLOWER_LAMP) == "machine:FlowerLamp", str(r))
	var seen0: Dictionary = player.inv.seen_items.duplicate()
	for id in range(IDs.I.PETAL_R, IDs.I.FLOWER_LAMP + 1):
		player.inv.seen_items.erase(id)
	ok("пока в лапах не было лепестка, строки рецепта нет", not DB.recipe_unlocked(r, player))
	player.inv.seen_items[IDs.I.PETAL_C] = true
	ok("голубой лепесток побывал в лапах — рецепт фонарика открыт", DB.recipe_unlocked(r, player))
	player.inv.seen_items = seen0


# ------------------------------------------------------------------ ЛЕПЕСТКИ

func _petals() -> void:
	_clear_petals()
	var cell: Vector2i = Vector2i(_x0 + 2, ROW)
	var lamp: FlowerLamp = put_machine("FlowerLamp", cell, 0) as FlowerLamp
	ok("только что поставленный фонарик пуст и не светит", lamp != null and lamp.petal == 0 and lamp._light.is_empty()
			and lamp.logic_hint() == "Фонарик пуст: [E] с лепестком — засветится", lamp.logic_hint() if lamp != null else "нет")
	if lamp == null:
		return
	select_empty_slot()
	stand_at_cell(cell + Vector2i(-1, 0))
	aim(World.cell_to_world(cell))
	await wait(0.4)
	ok("плашка над хотбаром говорит, что фонарик пуст", _hud.hint_text.begins_with("Фонарик пуст"), "«%s»" % _hud.hint_text)
	_hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой объясняет, что вложить", note_has("Фонарик-цветок пуст. Возьми в лапу лепесток цветка света") and lamp.petal == 0)
	# Красный лепесток в лапе: E — один уходит внутрь.
	player.inv.add(IDs.I.PETAL_R, 3)
	player.inv.selected = slot_of(IDs.I.PETAL_R)
	_hud.clear_notes()
	await _tap_e()
	ok("E с красным лепестком: один лепесток ушёл внутрь, фонарик светит красным", lamp.petal == Beams.R
			and player.inv.count_of(IDs.I.PETAL_R) == 2 and not lamp._light.is_empty() and note_has("Фонарик-цветок светит: красный."),
			"лепестков %d, цвет %d" % [player.inv.count_of(IDs.I.PETAL_R), lamp.petal])
	ok("сила света — ночник: как у цветной лампы, не как у фонаря", is_equal_approx(float(lamp._light.get("strength",
			Balance.FLOWER_LAMP_LIGHT)), Balance.FLOWER_LAMP_LIGHT) and Balance.FLOWER_LAMP_LIGHT < 0.45)
	await wait(0.3)
	ok("плашка называет цвет и как его сменить", _hud.hint_text.begins_with("Светит: красный. [E] с лепестком — сменить"),
			"«%s»" % _hud.hint_text)
	_hud.clear_notes()
	await _tap_e()
	ok("тот же лепесток второй раз фонарик не берёт", lamp.petal == Beams.R and player.inv.count_of(IDs.I.PETAL_R) == 2
			and note_has("Такой лепесток в фонарике уже есть"))
	# Синий лепесток: цвет меняется, красный возвращается.
	player.inv.add(IDs.I.PETAL_B, 1)
	player.inv.selected = slot_of(IDs.I.PETAL_B)
	_hud.clear_notes()
	await _tap_e()
	ok("синий лепесток меняет цвет, а красный возвращается в рюкзак: ничего не пропало", lamp.petal == Beams.B
			and player.inv.count_of(IDs.I.PETAL_B) == 0 and player.inv.count_of(IDs.I.PETAL_R) == 3
			and note_has("Фонарик-цветок светит: синий.") and note_has("Прежний лепесток — снова в рюкзаке."),
			"красных %d, синих %d, цвет %d" % [player.inv.count_of(IDs.I.PETAL_R), player.inv.count_of(IDs.I.PETAL_B), lamp.petal])
	# Не лепесток в лапе: E говорит, что внутри.
	player.inv.add(IDs.I.STONE, 1)
	player.inv.selected = slot_of(IDs.I.STONE)
	_hud.clear_notes()
	await _tap_e()
	ok("E с камнем в лапе ничего не меняет и говорит, что внутри", lamp.petal == Beams.B and player.inv.count_of(IDs.I.STONE) >= 1
			and note_has("Фонарик-цветок светит: синий. Возьми в лапу другой лепесток"))
	player.inv.remove_id(IDs.I.STONE, 1)


# ------------------------------------------------------------------ СЕТЬ И ФАЙЛ

func _save_net() -> void:
	var cell: Vector2i = Vector2i(_x0 + 2, ROW)
	var lamp: FlowerLamp = World.machines.get(cell) as FlowerLamp
	var copy: FlowerLamp = FlowerLamp.new()
	var used: int = copy.apply_net_state(lamp.net_state())
	ok("пакет сети читается целиком: цвет лепестка доходит до клиента", used == lamp.net_state().size() and copy.petal == Beams.B)
	copy.free()
	var d: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("файл читается обратно", Save.apply(d), Save.last_error)
	await wait(0.2)
	var back: FlowerLamp = World.machines.get(cell) as FlowerLamp
	ok("фонарик вернулся из файла с тем же лепестком и снова светит", back != null and back.petal == Beams.B
			and not back._light.is_empty(), "цвет %d" % (back.petal if back != null else -1))


# ------------------------------------------------------------------ СНЯЛИ

func _taken() -> void:
	var cell: Vector2i = Vector2i(_x0 + 2, ROW)
	var lamp: FlowerLamp = World.machines.get(cell) as FlowerLamp
	if lamp == null:
		ok("фонарик на месте", false)
		return
	_clear_petals()
	var item: int = lamp.dismantle()
	ok("снятый фонарик возвращается предметом", item == IDs.I.FLOWER_LAMP)
	stand_at_cell(cell)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PETAL_B) == 1, 4.0)
	ok("лепесток снятого фонарика не пропал: упал рядом и подобран", got, "синих лепестков %d" % player.inv.count_of(IDs.I.PETAL_B))
	_clear_petals()
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var sold: Array = []
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.FLOWER_LAMP:
			sold.append("прилавок")
	ok("фонарик не товар прилавка, не топливо и не еда", sold.is_empty() and not Balance.FUEL.has(IDs.I.FLOWER_LAMP)
			and DB.item_food(IDs.I.FLOWER_LAMP) <= 0.0, str(sold))
	ok("в «Находках» у фонарика описание и три шага «как пользоваться»", ItemNotes.about(IDs.I.FLOWER_LAMP).contains("лепесток")
			and ItemNotes.howto(IDs.I.FLOWER_LAMP).size() == 3)
