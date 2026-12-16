extends ScenarioBase
## Гербарий света и первый росток в подарок (docs/light-flower.md, ADR-018 § 4, этапы Ц2а и Ц2б).
##  * герой не видел ни ростка, ни лепестка — гербария в карточках «Находок» нет;
##  * росток побывал в лапах — в его карточке гербарий: «0 из 8», полоска из восьми цветков и
##    восемь строк «каким лучом вырастить»;
##  * сорвал красный цветок — «В гербарии света новый цветок: красный. Собрано 1 из 8.»; в
##    карточке «1 из 8», красный из списка «ещё не выросли» ушёл; второй красный — без новости;
##  * семь цветов луча — гербарий ещё не собран; восьмой, радужный, — «гербарий собран» и салют
##    в подарок, один раз;
##  * гербарий стоит в карточке каждого лепестка; полоска из восьми цветков влезает в карточку на
##    мониторе, телефоне лёжа, экране стоя и с крупным интерфейсом, карточка читается целиком;
##  * первое задание Мятки-садовницы: кроме награды, она дарит росток света и говорит, что с ним
##    делать; рецепт ростка открыт; на втором круге ростка не дарят; в своём мире сервера, где
##    у садовницы свои задания, подарка нет.

## Ряд стенда в небе: над ним пусто, под ним — полка травы.
const ROW: int = 30
## Холст и способ управления, как в journal_finds: [px холста, палец, подпись, размер интерфейса].
const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1600, 720), true, "телефон лёжа"],
		[Vector2(1280, 2844), true, "экран стоя"], [Vector2(1600, 720), true, "телефон лёжа, интерфейс ×2", 2.0]]
const PETALS: Array[int] = [IDs.I.PETAL_R, IDs.I.PETAL_G, IDs.I.PETAL_Y, IDs.I.PETAL_B, IDs.I.PETAL_M, IDs.I.PETAL_C,
		IDs.I.PETAL_W, IDs.I.PETAL_RAINBOW]

var journal: JournalPanel = null
var _x0: int = 0
var _seen_keep: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.30
	journal = UI.journal
	_seen_keep = player.inv.seen_items.duplicate()
	_x0 = World.W / 2 + 40
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 4, ROW + 3))
	for x in range(_x0 - 4, _x0 + 5):
		World.set_tile(x, ROW + 1, IDs.T.GRASS)
		World.set_tile(x, ROW + 2, IDs.T.DIRT)
	stand_at_cell(Vector2i(_x0 - 2, ROW))
	await wait(0.2)
	_hidden()
	_empty()
	_grow_all()
	_screens()
	_gift()
	remove_machine(Vector2i(_x0, ROW))
	clear_cells(Vector2i(_x0 - 4, ROW - 6), Vector2i(_x0 + 4, ROW + 3))
	player.inv.seen_items = _seen_keep.duplicate()
	player.invuln = 0.0
	finish()


func _texts(lines: Array) -> String:
	var parts: PackedStringArray = []
	for l in lines:
		parts.append(String(l[0]))
	return " | ".join(parts)


## Забыть всё про цветок света: ни ростка, ни лепестков герой ещё не видел.
func _forget() -> void:
	for id in PETALS + [IDs.I.LIGHT_BUD]:
		player.inv.seen_items.erase(int(id))
		player.inv.remove_id(int(id), player.inv.count_of(int(id)))


# ------------------------------------------------------------------ ГЕРБАРИЯ ЕЩЁ НЕТ

func _hidden() -> void:
	_forget()
	ok("герой не видел ни ростка, ни лепестка — гербария в карточках нет", journal.herbarium_lines(IDs.I.LIGHT_BUD).is_empty()
			and journal.herbarium_lines(IDs.I.PETAL_R).is_empty() and not _texts(journal.find_lines(IDs.I.PETAL_R)).contains("ГЕРБАРИЙ"),
			_texts(journal.find_lines(IDs.I.PETAL_R)))
	ok("у обычной вещи гербария нет никогда", journal.herbarium_lines(IDs.I.LAMP).is_empty() and Herbarium.count(player.inv) == 0
			and not Herbarium.shows(IDs.I.LAMP) and Herbarium.shows(IDs.I.LIGHT_BUD) and Herbarium.shows(IDs.I.PETAL_W))


# ------------------------------------------------------------------ ПУСТОЙ ГЕРБАРИЙ

func _empty() -> void:
	player.inv.add(IDs.I.LIGHT_BUD, 1)
	var lines: Array = journal.herbarium_lines(IDs.I.LIGHT_BUD)
	var said: String = _texts(lines)
	ok("росток побывал в лапах — в его карточке гербарий: «0 из 8» и полоска из восьми цветков", lines.size() == 11
			and String(lines[0][0]) == "ГЕРБАРИЙ СВЕТА: 0 ИЗ 8" and bool(lines[0][2])
			and (lines[1] as Array).size() > 3 and String(lines[1][3]) == JournalPanel.ROW_HERBARIUM, said)
	ok("под полоской — восемь строк, каким лучом вырастить каждый цветок", said.contains("красный — горелка с углём")
			and said.contains("радужный — три разных луча по очереди, каждый — не меньше четверти роста")
			and said.contains("зелёный — горелка с медной рудой") and said.contains("синий — горелка с кристаллом")
			and said.contains("жёлтый — красный и зелёный лучи в смеситель")
			and said.contains("голубой — зелёный и синий лучи в смеситель")
			and said.contains("пурпурный — красный и синий лучи в смеситель")
			and said.contains("белый — все три цвета в смеситель — или коллектор днём"), said)
	var card: String = _texts(journal.find_lines(IDs.I.LIGHT_BUD))
	ok("гербарий стоит в конце карточки ростка — после «где взять»", card.contains("ГДЕ ВЗЯТЬ")
			and card.find("ГЕРБАРИЙ СВЕТА") > card.find("ГДЕ ВЗЯТЬ") and card.ends_with("четверти роста"), card)


# ------------------------------------------------------------------ СЕМЬ ЦВЕТКОВ

## Вырастить на стенде цветок цвета mask и сорвать лепестки. Возвращает, что сказано герою.
func _harvest(bud: LightBud, mask: int) -> void:
	UI.hud.clear_notes()
	bud.beam_receive(mask)
	bud.shine(LightBud.seconds_for(mask) + 1.0)
	bud.interact(player)
	# Лепестки — из рюкзака: место под следующие. В гербарии цветок остаётся.
	var id: int = LightBud.petal_of(mask)
	player.inv.remove_id(id, player.inv.count_of(id))


## Радужный цветок: по трети роста под красным, зелёным и синим — и сорвать лепестки.
func _harvest_rainbow(bud: LightBud) -> void:
	UI.hud.clear_notes()
	for mask in [Beams.R, Beams.G, Beams.B]:
		bud.beam_receive(mask)
		bud.shine(LightBud.seconds_for(mask) * 0.34)
	bud.interact(player)
	player.inv.remove_id(IDs.I.PETAL_RAINBOW, player.inv.count_of(IDs.I.PETAL_RAINBOW))


func _grow_all() -> void:
	Game.light_blooms = 1
	var bud: LightBud = put_machine("LightBud", Vector2i(_x0, ROW), 0) as LightBud
	bud.stamp(player)
	_harvest(bud, Beams.R)
	ok("сорвал красный цветок — в гербарии новый цветок, сказан счёт", note_has("В гербарии света новый цветок: красный. Собрано 1 из 8.")
			and Herbarium.has(player.inv, Beams.R) and Herbarium.count(player.inv) == 1 and not Herbarium.full(player.inv))
	var lines: Array = journal.herbarium_lines(IDs.I.PETAL_R)
	ok("в карточке лепестка — «1 из 8», красного в списке «ещё не выросли» больше нет", lines.size() == 10
			and String(lines[0][0]) == "ГЕРБАРИЙ СВЕТА: 1 ИЗ 8" and not _texts(lines).contains("красный — горелка с углём")
			and _texts(lines).contains("зелёный — горелка с медной рудой"), _texts(lines))
	_harvest(bud, Beams.R)
	ok("второй красный цветок — без новости: он в гербарии уже есть", not note_has("В гербарии света новый цветок")
			and note_has("Сорвано: красный лепесток × 3") and Herbarium.count(player.inv) == 1)
	for mask in [Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		_harvest(bud, mask)
	var rockets: int = player.inv.count_of(IDs.I.FIREWORK)
	_harvest(bud, Beams.W)
	ok("семь цветов луча из восьми цветков: гербарий ещё не собран, салюта нет", Herbarium.count(player.inv) == 7
			and note_has("Собрано 7 из 8.") and not note_has("Гербарий света собран")
			and player.inv.count_of(IDs.I.FIREWORK) == rockets
			and _texts(journal.herbarium_lines(IDs.I.LIGHT_BUD)).ends_with("радужный — три разных луча по очереди, каждый — не меньше четверти роста"),
			_texts(journal.herbarium_lines(IDs.I.LIGHT_BUD)))
	_harvest_rainbow(bud)
	ok("восьмой, радужный, цветок — гербарий собран: салют в подарок", Herbarium.full(player.inv)
			and note_has("В гербарии света новый цветок: радужный. Собрано 8 из 8.") and note_has("Гербарий света собран")
			and player.inv.count_of(IDs.I.FIREWORK) == rockets + Herbarium.GIFT_FIREWORKS,
			"фейерверков %d → %d" % [rockets, player.inv.count_of(IDs.I.FIREWORK)])
	lines = journal.herbarium_lines(IDs.I.PETAL_W)
	ok("в карточке — «8 из 8» и «гербарий собран», списка «ещё не выросли» нет", lines.size() == 3
			and String(lines[0][0]) == "ГЕРБАРИЙ СВЕТА: 8 ИЗ 8" and String(lines[2][0]).contains("гербарий собран")
			and Herbarium.missing(player.inv).is_empty(), _texts(lines))
	_harvest_rainbow(bud)
	ok("салют дарят один раз", player.inv.count_of(IDs.I.FIREWORK) == rockets + Herbarium.GIFT_FIREWORKS
			and not note_has("Гербарий света собран"))
	player.inv.remove_id(IDs.I.FIREWORK, Herbarium.GIFT_FIREWORKS)


# ------------------------------------------------------------------ ЭКРАНЫ

## Четыре экрана: гербарий в карточке ростка и лепестков — пустой, наполовину и полный.
func _screens() -> void:
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	var fails: Array = []
	var small: int = 0
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		UI.set_ui_scale(float(screen[3]) if (screen as Array).size() > 3 else scale0, false)
		journal.open()
		journal.show_page(JournalPanel.PAGE_FINDS, IDs.I.LIGHT_BUD)
		journal._lay_key = []
		var label: String = String(screen[2])
		for have in [0, 3, 8]:
			for id in PETALS:
				player.inv.seen_items.erase(int(id))
			for k in have:
				player.inv.seen_items[Herbarium.petal(Herbarium.ORDER[k])] = true
			for id in PETALS + [IDs.I.LIGHT_BUD]:
				journal.finds_sel = int(id)
				var laid: Dictionary = journal.find_card(int(id))
				var card: Rect2 = journal._block("card")
				var who: String = "%s, цветков %d, карточка «%s»" % [label, have, DB.item_name(int(id))]
				if not bool(laid["fits"]):
					fails.append("%s не влезла и не листается до конца" % who)
				if journal.herbarium_width(card.size.x) > card.size.x + 0.5:
					fails.append("%s: полоска %.0f px шире карточки %.0f px" % [who, journal.herbarium_width(card.size.x), card.size.x])
				if journal.herbarium_icon(card.size.x) < JournalPanel.HERB_ICON:
					small += 1
				# Долистать до конца: последняя строка гербария читается.
				journal._scroll_at(card.get_center(), int(laid["max"]) + 3)
				var tail: Array = journal.find_card(int(id))["rows"]
				var lines: Array = journal.find_lines(int(id))
				if tail.is_empty() or String(tail[tail.size() - 1]["text"]) != String(lines[lines.size() - 1][0]):
					fails.append("%s: последняя строка гербария не читается" % who)
				journal._scroll_at(card.get_center(), -(int(laid["max"]) + 3))
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	journal.close()
	for id in PETALS:
		player.inv.seen_items[int(id)] = true
	ok("четыре экрана: гербарий в карточке ростка и каждого лепестка читается целиком, полоска не шире карточки",
			fails.is_empty(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	print("  [замер] карточек с мелкой полоской (значок 16 px): %d" % small)


# ------------------------------------------------------------------ ПОДАРОК МЯТКИ

func _gift() -> void:
	_forget()
	var village0: Array = Game.village.duplicate(true)
	var overrides0: Dictionary = Village.overrides.duplicate(true)
	Village.overrides = {}
	Game.village = Village.fresh_state()
	var g: int = Village.GARDENER
	var ask: Dictionary = Village.quest(g, 0)
	var recipe: Dictionary = {}
	for r in DB.recipes:
		if int((r as Dictionary).get("out", -1)) == IDs.I.LIGHT_BUD:
			recipe = r
	# Горелки и зеркала герой ещё не видел: рецепт ростка закрыт.
	var burner_seen: bool = player.inv.seen_items.has(IDs.I.BURNER)
	var mirror_seen: bool = player.inv.seen_items.has(IDs.I.MIRROR)
	player.inv.seen_items.erase(IDs.I.BURNER)
	player.inv.seen_items.erase(IDs.I.MIRROR)
	ok("до подарка рецепт ростка закрыт: ни горелки, ни зеркала в лапах не было", not recipe.is_empty()
			and not DB.recipe_unlocked(recipe, player))
	player.inv.add(int(ask["item"]), int(ask["need"]))
	UI.hud.clear_notes()
	var prize: Dictionary = Village.reward(g, 0)
	var prize0: int = player.inv.count_of(int(prize["item"]))
	var say: String = Tr.shown(Game.village_talk(player, g))
	ok("первое задание Мятки выполнено: награда — как раньше, и сверх неё росток света", int(Game.village[g][0]) == 1
			and player.inv.count_of(int(prize["item"])) == prize0 + int(prize["count"])
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and Village.gift(g, 0) == [IDs.I.LIGHT_BUD, 1], say)
	ok("Мятка говорит, что делать с ростком", note_has("Мятка дарит росток света! Посади его и посвети лучом"))
	ok("росток побывал в лапах — его рецепт открыт, а в карточке стоит гербарий", DB.recipe_unlocked(recipe, player)
			and not journal.herbarium_lines(IDs.I.LIGHT_BUD).is_empty())
	# Второй круг заданий: то же задание, но ростка уже не дарят.
	var laps: int = (Village.npc(g)["quests"] as Array).size()
	Game.village[g] = [laps, 0]
	var again: Dictionary = Village.quest(g, laps)
	player.inv.add(int(again["item"]), int(again["need"]))
	UI.hud.clear_notes()
	Game.village_talk(player, g)
	ok("на втором круге заданий ростка не дарят", int(Game.village[g][0]) == laps + 1
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and not note_has("дарит росток света")
			and Village.gift(g, laps).is_empty() and Village.gift(Village.ELDER, 0).is_empty())
	# Свой мир сервера: у садовницы свои задания — подарка нет.
	Village.overrides = {g: {"quests": [[IDs.I.STONE, 1]], "rewards": [[IDs.I.COAL, 1]]}}
	ok("в своём мире сервера, где у садовницы свои задания, подарка нет", Village.gift(g, 0).is_empty())
	Village.overrides = overrides0
	Game.village = village0
	if burner_seen:
		player.inv.seen_items[IDs.I.BURNER] = true
	if mirror_seen:
		player.inv.seen_items[IDs.I.MIRROR] = true
	player.inv.remove_id(IDs.I.LIGHT_BUD, player.inv.count_of(IDs.I.LIGHT_BUD))
	player.inv.remove_id(int(prize["item"]), int(prize["count"]))
