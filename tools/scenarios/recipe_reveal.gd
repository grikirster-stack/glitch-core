extends ScenarioBase
## Открытие рецепта по первому подбору (#171, ADR-005 § 7.1).
##
## Новый забег: светокристалл виден (уголь стартового набора), стекло и медный
## слиток — нет. Песок открывает стекло. Уведомление приходит один раз.
## Заодно — запрещённые слова словаря не встречаются в игровых строках scripts/.
##
## Сверка предметов (декабрь 2026): новая находка называет себя одной строкой «что это и
## зачем» (ItemNotes) — один раз; та же строка стоит в подсказке ячейки рюкзака и рецепта;
## дверь и обшивка делаются лапками со старта (раньше были только в стартовом наборе).

const BANNED: PackedStringArray = ["мощность", "перегруз", "узел", "эффективность", "манипулятор", "сборщик"]


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var panel: InventoryPanel = UI.panel
	_before_backpack(panel)
	key_event(KEY_I)
	await wait(0.3)
	ok("панель открыта", panel.visible)

	var hand: Array = panel._recipes("hand")
	var names: PackedStringArray = PackedStringArray()
	for r in hand:
		names.append(DB.item_name(int(r["out"])))
	ok("со старта виден фонарь", names.has("Фонарь"), ", ".join(names))
	ok("со старта нет стекла: песка ещё не было", not names.has("Стекло"), ", ".join(names))
	ok("со старта нет медного слитка: руда не в стартовом наборе", not names.has("Медный слиток"))
	if IDs.I.has("BURNER"):
		ok("горелка открыта камнем и глиной старта", names.has("Горелка"), ", ".join(names))
	else:
		ok("горелки ещё нет в IDs — рецепт не заведён", true)

	ok("со старта видны дверь и обшивка: брёвна и панели есть в наборе", names.has("Дверь")
			and names.has("Обшивка"), ", ".join(names))
	ok("стартовый набор лёг молча: ни одной строки «что это»", _count_notes(" — ") == 0
			or not _has_note(ItemNotes.first_line(IDs.I.LAMP)), str(UI.hud.notes))

	var notes0: int = _count_notes("Теперь можно сделать: Стекло")
	var about0: int = _count_notes(ItemNotes.first_line(IDs.I.SAND))
	player.inv.add(IDs.I.SAND, 1)
	await wait(0.2)
	ok("новая находка называет себя: «Песок — …», с иконкой песка", _count_notes(ItemNotes.first_line(IDs.I.SAND))
			== about0 + 1 and _note_icon(ItemNotes.first_line(IDs.I.SAND)) == IDs.I.SAND, str(UI.hud.notes))
	panel._check_cache()
	var hand2: Array = panel._recipes("hand")
	var names2: PackedStringArray = PackedStringArray()
	for r in hand2:
		names2.append(DB.item_name(int(r["out"])))
	ok("песок открыл стекло", names2.has("Стекло"), ", ".join(names2))
	# Аудит 2026-12, § 10: окно открыто — прежние строки на местах, стекло в конце списка. В
	# DB.recipes стекло третье: раньше оно вставало выше и сдвигало строку под пальцем.
	var glass_at: int = -1
	for i in hand2.size():
		if int(hand2[i]["out"]) == IDs.I.GLASS:
			glass_at = i
	ok("окно открыто — прежние строки на местах, стекло встало в конец", hand2.slice(0, hand.size()) == hand
			and glass_at >= hand.size(), "стекло %d из %d: %s" % [glass_at, hand2.size(), ", ".join(names2)])
	ok("уведомление про стекло пришло один раз", _count_notes("Теперь можно сделать: Стекло") == notes0 + 1,
			str(UI.hud.notes))
	var icon_ok: bool = false
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains("Стекло") and int(n.get("icon", 0)) == IDs.I.GLASS:
			icon_ok = true
	ok("у уведомления иконка стекла", icon_ok)

	panel._count_inventory()
	ok("цель для песка указывает недостающее количество",
			panel._ingredient_goal(IDs.I.SAND) == "Для «Стекло» не хватает: Песок ×1", panel._ingredient_goal(IDs.I.SAND))
	player.inv.add(IDs.I.SAND, 3)
	panel._count_inventory()
	ok("теперь цель для песка можно сделать", panel._ingredient_goal(IDs.I.SAND) == "Можно сделать: Стекло")
	await wait(0.2)
	ok("повторный песок уведомление не повторяет", _count_notes("Теперь можно сделать: Стекло") == notes0 + 1)
	ok("и строку «что это» — тоже один раз", _count_notes(ItemNotes.first_line(IDs.I.SAND)) == about0 + 1)

	# Подсказка ячейки рюкзака и рецепта: что это, зачем и где взять.
	player.inv.add(IDs.I.FLOWER, 2)
	var slot: int = slot_of(IDs.I.FLOWER)
	var tip: String = _tip_text(panel._tooltip_for({"kind": "inv", "i": slot}))
	ok("подсказка ячейки: что это и где взять", tip.contains(ItemNotes.about(IDs.I.FLOWER))
			and tip.contains("Где взять: " + ItemNotes.source(IDs.I.FLOWER)), tip)
	var door: Dictionary = {}
	for r in panel._recipes("hand"):
		if int(r["out"]) == IDs.I.DOOR:
			door = r
	ok("подсказка рецепта: что это", not door.is_empty()
			and _tip_text(panel._recipe_tooltip(door)).contains(ItemNotes.about(IDs.I.DOOR)))
	if not door.is_empty():
		var doors0: int = player.inv.count_of(IDs.I.DOOR)
		var logs0: int = player.inv.count_of(IDs.I.LOG)
		panel._count_inventory()
		panel._craft(door)
		ok("дверь делается лапками из трёх брёвен", player.inv.count_of(IDs.I.DOOR) == doors0 + 1
				and player.inv.count_of(IDs.I.LOG) == logs0 - 3, panel.last_feedback)

	var glass: Dictionary = {}
	for r in hand2:
		if int(r["out"]) == IDs.I.GLASS:
			glass = r
	ok("стекло в списке кликабельно", not glass.is_empty())
	if not glass.is_empty():
		panel.station_tab = 0
		panel._count_inventory()
		panel._craft(glass)
		ok("стекло скрафчено руками", player.inv.count_of(IDs.I.GLASS) >= 1, panel.last_feedback)

	var wall: Dictionary = {}
	for r in DB.recipes_for("hand"):
		if int(r["out"]) == IDs.I.STEEL_WALL:
			wall = r
	ok("стальная стена без чертежа не в панели",
			wall.is_empty() or not panel._recipes("hand").has(wall))

	# Окно закрыли и открыли — порядок снова как в DB.recipes: стекло на своём месте. Первыми —
	# только рецепты цели карточки (goal_recipe).
	key_event(KEY_I)
	await wait(0.2)
	key_event(KEY_I)
	await wait(0.2)
	var db_order: Array = []
	for r in DB.recipes_for("hand"):
		if DB.recipe_unlocked(r, player):
			db_order.append(r)
	db_order = panel._goals_first(db_order)
	var hand3: Array = panel._recipes("hand")
	ok("окно открыли заново — строки в порядке рецептов (цель первой), стекло не в конце", panel.visible
			and hand3 == db_order and hand3.find(glass) >= 0 and hand3.find(glass) < hand3.size() - 1,
			"стекло %d из %d" % [hand3.find(glass), hand3.size()])

	_locked_words()
	_discovery_steps(panel)
	var banned: PackedStringArray = _banned_in_scripts()
	ok("в scripts/ нет слов словаря-запрета", banned.is_empty(), ", ".join(banned))

	key_event(KEY_I)
	await wait(0.2)
	finish()


## Любой закрытый рецепт говорит правду о том, как его открыть: журнал и отказ хоста — одно и то же, а
## терминал с чертежом — только у тех, у кого чертёж есть. Новое особое условие в DB.recipe_unlocked
## без слов в ItemNotes.REVEAL_HOW уронит эту проверку.
func _locked_words() -> void:
	var saved: Dictionary = player.inv.seen_items
	var village: Array = Game.village.duplicate(true)
	for entry in Game.village:
		entry[0] = 0
	player.inv.seen_items = {}
	var bad: PackedStringArray = []
	var closed: int = 0
	for r in DB.recipes:
		var id: int = int(r["out"])
		var reveal: String = String(r.get("reveal", ""))
		if DB.recipe_unlocked(r, player) or Game.blueprint_name(id) != "":
			continue
		closed += 1
		var why: String = String(InvOps.craft_check(player, r)["reason"])
		var told: bool = reveal == "seen" or ItemNotes.where_lines(id, player).has(why)
		if why == "" or why.contains("терминал") or not told:
			bad.append("%s (%s): %s" % [DB.item_name(id), reveal, why])
	# Снег, припасы печки и лепесток открывают строки не молча: о них говорит «Теперь можно сделать».
	var biome: String = World.biome
	World.biome = Biomes.MEADOW
	var snow: Array = DB.recipes_opened_by(IDs.I.SNOW, player)
	var bake: Array = DB.recipes_opened_by(IDs.I.EGG, player)
	var petal: Array = DB.recipes_opened_by(IDs.I.PETAL_B, player)
	player.inv.mark_seen(IDs.I.WHEAT)
	var again: Array = DB.recipes_opened_by(IDs.I.EGG, player)
	World.biome = biome
	var outs: Callable = func(list: Array) -> Array: return list.map(func(r: Dictionary) -> int: return int(r["out"]))
	ok("снег открывает курорт, яйцо — печку, лепесток — фонарик-цветок: об этом говорят один раз",
			outs.call(snow).has(IDs.I.SLED) and snow.size() >= 7 and outs.call(bake).has(IDs.I.OVEN)
			and outs.call(petal).has(IDs.I.FLOWER_LAMP) and not outs.call(again).has(IDs.I.OVEN),
			"%s | %s | %s" % [ItemNotes.unlock_names(snow), ItemNotes.unlock_names(bake), ItemNotes.unlock_names(petal)])
	_events()
	player.inv.seen_items = saved
	Game.village = village
	ok("закрытые рецепты (%d) говорят, как их открыть, журнал и отказ — одно" % closed, closed > 60 and bad.is_empty(),
			" | ".join(bad))


## Рюкзак ещё ни разу не открыт (новый забег, загрузка сохранения): находка всё равно говорит, что
## открыла. Стартовый набор — молчит.
func _before_backpack(panel: InventoryPanel) -> void:
	ok("рюкзак ещё не открывали", not panel.visible)
	var saved: Dictionary = player.inv.seen_items.duplicate()
	UI.hud.clear_notes()
	player.quiet_finds = true
	player.inv.mark_seen(IDs.I.SAND)
	ok("стартовый набор кладут молча", _count_notes("Теперь можно сделать: ") == 0, str(UI.hud.notes))
	player.quiet_finds = false
	player.inv.seen_items = saved.duplicate()
	player.inv.mark_seen(IDs.I.SAND)
	ok("рюкзак не открывали — песок уже говорит о стекле", _count_notes("Теперь можно сделать: Стекло") == 1,
			str(UI.hud.notes))
	player.inv.seen_items = saved
	UI.hud.clear_notes()


## Событие тоже называет, что открыло: первый котик-ниндзя — всё хозяйство, даже если он сразу занял
## удочку и слов о корзине не сказал; сваренное зелье — свою склянку. Второй раз — молчат.
func _events() -> void:
	player.inv.seen_items = {IDs.I.WORK_ROD: true}
	UI.hud.clear_notes()
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	var closed: Array = DB.recipes.filter(func(r: Dictionary) -> bool:
		return String(r.get("reveal", "")) == "worker" and not DB.recipe_unlocked(r, player))
	ok("первый котик-ниндзя открыл семь построек хозяйства — сказано сколько", closed.is_empty()
			and _count_notes("Теперь можно сделать: Корзина (+6)") == 1, str(UI.hud.notes))
	var flask: Dictionary = DB.recipes.filter(func(r: Dictionary) -> bool: return String(r.get("reveal", "")) == "potion")[0]
	var potion: int = Brew.flask_potion(int(flask["out"]))
	UI.hud.clear_notes()
	player.inv.mark_seen(potion)
	player.inv.mark_seen(IDs.I.WORK_BASKET)
	ok("зелье сварено — сказано о склянке, о корзине второй раз молчит", DB.recipe_unlocked(flask, player)
			and _count_notes("Теперь можно сделать: ") == 1
			and _has_note("Теперь можно сделать: %s" % DB.item_name(int(flask["out"]))), str(UI.hud.notes))
	UI.hud.clear_notes()


func _discovery_steps(panel: InventoryPanel) -> void:
	var saved: Dictionary = player.inv.seen_items
	player.inv.seen_items = {}
	var lever: Dictionary = DB.find_recipe_for(IDs.I.LEVER)
	var sensor: Dictionary = DB.find_recipe_for(IDs.I.SENSOR)
	var counter: Dictionary = DB.find_recipe_for(IDs.I.COUNTER)
	var goal: Dictionary = DB.find_recipe_for(IDs.I.GOAL)
	player.inv.mark_seen(IDs.I.PLANKS)
	ok("одни доски не открывают ворота", not DB.recipe_unlocked(goal, player))
	player.inv.mark_seen(IDs.I.BALL)
	ok("даже купленный мяч открывает ворота", DB.recipe_unlocked(goal, player))
	var first: Array = DB.recipes_opened_by(IDs.I.BURNER, player)
	ok("до траты сырья видно, что откроет горелка", first.size() == 7 and first.has(lever)
			and _tip_text(panel._recipe_tooltip(DB.find_recipe_for(IDs.I.BURNER))).contains("Откроет: "))
	player.inv.mark_seen(IDs.I.BURNER)
	var refusal: Dictionary = InvOps.craft_check(player, sensor)
	ok("луч открывает замок, журнал и хост подсказывают путь к датчику",
			panel._recipes("hand").has(lever) and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.LIGHT_DOOR), player)
			and not panel._recipes("hand").has(sensor) and not DB.recipe_unlocked(counter, player)
			and refusal["code"] == "locked" and String(refusal["reason"]).contains(DB.item_name(IDs.I.LEVER))
			and ItemNotes.where_lines(IDs.I.SENSOR, player).has(refusal["reason"]))
	var second: Array = DB.recipes_opened_by(IDs.I.LEVER, player)
	player.inv.mark_seen(IDs.I.LEVER)
	ok("вторая ступень открывается один раз, любую кнопку можно пропустить",
			second.size() == 6 and second.has(sensor) and panel._recipes("hand").has(sensor)
			and not DB.recipe_unlocked(counter, player) and DB.recipes_opened_by(IDs.I.BUTTON, player).is_empty())
	var last: Array = DB.recipes_opened_by(IDs.I.SENSOR, player)
	player.inv.mark_seen(IDs.I.SENSOR)
	ok("датчик открывает автоматику и счётчик", last.size() == 6 and last.has(counter)
			and last.has(DB.find_recipe_for(IDs.I.SCREEN))
			and panel._recipes("hand").has(counter) and InvOps.craft_check(player, counter)["code"] != "locked")
	player.inv.seen_items = {IDs.I.COUNTER: true}
	ok("в старом мире рецепт уже найденного счётчика сохраняется", DB.recipe_unlocked(counter, player))
	player.inv.seen_items = {IDs.I.MIRROR: true, IDs.I.BUTTON: true, IDs.I.DELAY: true}
	ok("другой путь через зеркало, кнопку и задержку", DB.recipe_unlocked(lever, player)
			and DB.recipe_unlocked(sensor, player) and DB.recipe_unlocked(counter, player))
	player.inv.seen_items = saved
	panel._cache_size = -1


func _count_notes(part: String) -> int:
	var n: int = 0
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains(part):
			n += 1
	return n


func _has_note(part: String) -> bool:
	return part != "" and _count_notes(part) > 0


## Иконка оповещения с этим текстом (−1 — такого нет).
func _note_icon(part: String) -> int:
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains(part):
			return int(e.get("icon", 0))
	return -1


## Все строки подсказки одним текстом.
func _tip_text(lines: Array) -> String:
	var parts: PackedStringArray = []
	for l in lines:
		parts.append(String(l.get("t", "")))
	return "\n".join(parts)


func _banned_in_scripts() -> PackedStringArray:
	var hits: PackedStringArray = PackedStringArray()
	_scan(ProjectSettings.globalize_path("res://scripts"), hits)
	return hits


## Игровые строки. Комментарии и главы кампании не считаются.
func _scan(path: String, hits: PackedStringArray) -> void:
	var d: DirAccess = DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var name: String = d.get_next()
	while name != "":
		if name.begins_with("."):
			name = d.get_next()
			continue
		var full: String = path.path_join(name)
		if d.current_is_dir():
			if name != "campaign":
				_scan(full, hits)
		elif name.ends_with(".gd"):
			var text: String = _player_text(FileAccess.get_file_as_string(full)).to_lower()
			for w in BANNED:
				if text.contains(w) and hits.size() < 8:
					hits.append("%s:%s" % [name, w])
		name = d.get_next()


func _player_text(src: String) -> String:
	var out: String = ""
	var i: int = 0
	var n: int = src.length()
	while i < n:
		var c: String = src[i]
		if c == "#":
			var nl: int = src.find("\n", i)
			i = n if nl < 0 else nl
			continue
		if c == "\"":
			var j: int = i + 1
			var piece: String = ""
			while j < n:
				if src[j] == "\\":
					j += 2
					continue
				if src[j] == "\"":
					break
				piece += src[j]
				j += 1
			out += piece + " "
			i = j + 1
			continue
		i += 1
	return out


func _click(pos: Vector2) -> void:
	var mv: InputEventMouseMotion = InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	UI.panel._gui_input(mv)
	await wait(0.05)
	for pressed in [true, false]:
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		UI.panel._gui_input(ev)
	await wait(0.1)
