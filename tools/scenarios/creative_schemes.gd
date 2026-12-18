extends "res://tools/scenarios/scheme_library.gd"
## Мастерская, этап М3 (docs/adr/0011-workshop.md): схема из тетради встаёт целиком.
##  * обычная игра: «Построить по схеме» ставит призрак и ничего больше — блоки свои;
##  * мастерская: кнопка называется «Поставить схему»; каждая из десяти страниц тетради встаёт
##    целиком одним нажатием — блоки даром, повёрнуты и настроены как на странице, огоньки с
##    углём и горят, рюкзак не тронут, тетрадь закрыта, «Схема собрана»;
##  * двадцать одна схема каталога по кодам из docs/schemes/README.md: каждая встаёт целиком и
##    совпадает с каталогом; шесть из них — разных по устройству — проходят свою проверку
##    «работает, как написано» (остальные четырнадцать проверяет scheme_library);
##  * клетка занята камнем — остальное встало, клетка ждёт; выкопал, нажал на призрак с пустым
##    рюкзаком — блок появился сам и встал, схема собрана;
##  * код из буфера: страница в тетради — и «Поставить схему» ставит её.

## Схемы каталога, которые проходят и проверку работы: дверь с датчиком, заслонки с рычагами,
## нейрон, лампа, мигалки, ворота.
const RUN_TESTS: Array[String] = ["day_door", "trap_lock", "neuron_lock", "night_lamp", "traffic", "base_gate"]

var _floor: int = 0      ## ряд пола площадки, на которой стоит котик
var _mine0: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	GhostPlan.stop()
	_o = Vector2i(World.W / 2 - 90, 4)
	_floor = _o.y + 28
	for y in range(_o.y - 2, _floor + 2):
		for x in range(_o.x - 4, _o.x + 32):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_o.x - 4, _o.x + 32):
		World.set_tile(x, _floor, IDs.T.STONE)
	_mine0 = Profile.read_schemes()
	Profile.write_schemes([])
	_empty_bag()
	await wait(0.2)
	await _plain_game()
	Game.creative = true
	await wait(0.1)
	await _book_pages()
	await _catalog()
	await _blocked()
	await _paste()
	Game.creative = false
	GhostPlan.stop()
	_wipe()
	SchemeLibrary.clear(_o)
	Profile.write_schemes(_mine0)
	_empty_bag()
	clear_input()
	finish()


func _empty_bag() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.selected = 0


func _bag_count() -> int:
	var n: int = 0
	for s in player.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


## Котик — на полу площадки слева, лицом вправо; над полом пусто.
func _stand() -> void:
	clear_input()
	player.set_flying(false)
	player.global_position = Vector2(float(_o.x * World.TILE) + 8.0, float(_floor * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	player.facing = 1
	await wait(0.2)


## Убрать всё, что стоит над полом площадки.
func _wipe() -> void:
	SchemeLibrary.clear(Vector2i(_o.x - 2, _floor - 11), 34, 11)


# ------------------------------------------------------------------ ОБЫЧНАЯ ИГРА

func _plain_game() -> void:
	await _stand()
	var book: SchemeBook = UI.schemes
	book.open(0)
	var label: String = ""
	for b in book._buttons():
		if String(b["id"]) == "build":
			label = String(b["text"])
	book.press("build")
	var g: GhostPlan = GhostPlan.active
	var machines: int = 0
	if g != null:
		for e in g.cells:
			if World.machines.has(e["c"]):
				machines += 1
	ok("обычная игра: «Построить по схеме» ставит только призрак — блоки свои", label == "Построить по схеме"
			and g != null and g.pending() == 4 and machines == 0 and g.build_all(player) == 0 and g.pending() == 4
			and book.last_note.contains("Призрак схемы"), book.last_note)
	GhostPlan.stop()
	await wait(0.1)


# ------------------------------------------------------------------ ДЕСЯТЬ СТРАНИЦ ТЕТРАДИ

## Что не так с клетками собранного призрака: вид, поворот, режим, уголь огонька.
func _wrong(g: GhostPlan) -> Array:
	var out: Array = []
	for e in g.cells:
		var c: Vector2i = e["c"]
		var item: int = int(e["item"])
		if GhostPlan.TILE_ITEMS.has(item):
			if not (GhostPlan.TILE_ITEMS[item] as Array).has(World.get_tile(c.x, c.y)):
				out.append("%s: нет двери" % str(c))
			continue
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m) or String(m.kind) != String(e["kind"]):
			out.append("%s: нет «%s»" % [str(c), String(e["kind"])])
			continue
		var mb: MachineBase = m
		if int(e["dir"]) >= 0 and mb.can_turn:
			var steps: int = mb.turn_steps if mb.turn_steps > 1 else 4
			if mb.dir != posmod(int(e["dir"]), steps):
				out.append("%s: «%s» повёрнут на %d, а надо %d" % [str(c), String(e["kind"]), mb.dir, int(e["dir"])])
		if int(e["mode"]) >= 0 and (mb is Shutter or mb is Ember or mb is ColorGlass) and GhostPlan.mode_of(mb) != int(e["mode"]):
			out.append("%s: режим %d, а надо %d" % [str(c), GhostPlan.mode_of(mb), int(e["mode"])])
		if mb is Ember and (not (mb as Ember).lit() or (mb as Ember).coal < Balance.EMBER_FUEL_MAX - 1):
			out.append("%s: огонёк без угля (%d) или не горит" % [str(c), (mb as Ember).coal])
	return out


func _book_pages() -> void:
	var book: SchemeBook = UI.schemes
	book.open(0)
	var label: String = ""
	for b in book._buttons():
		if String(b["id"]) == "build":
			label = String(b["text"])
	book.close()
	ok("мастерская: кнопка страницы — «Поставить схему»", label == "Поставить схему", label)
	var fails: Array = []
	var blocks: int = 0
	for i in SchemeBook.PAGES.size():
		var title: String = String(SchemeBook.PAGES[i]["title"])
		_wipe()
		await _stand()
		_empty_bag()
		var done0: int = GhostPlan.completed
		book.open(i)
		book.press("build")
		var g: GhostPlan = GhostPlan.active
		if g == null or not is_instance_valid(g):
			fails.append("«%s»: призрака нет" % title)
			continue
		blocks += g.cells.size()
		if g.pending() != 0 or GhostPlan.completed != done0 + 1:
			fails.append("«%s»: ждёт %d клеток" % [title, g.pending()])
		for w in _wrong(g):
			fails.append("«%s» %s" % [title, String(w)])
		if _bag_count() != 0:
			fails.append("«%s»: в рюкзаке что-то появилось (%d)" % [title, _bag_count()])
		if book.visible or not book.last_note.contains("поставлена целиком"):
			fails.append("«%s»: тетрадь сказала «%s»" % [title, book.last_note])
		for e in g.cells:
			if player._cell_hits_hero(e["c"]):
				fails.append("«%s»: блок встал на котика" % title)
		GhostPlan.stop()
		await wait(0.1)
	ok("десять страниц тетради: «Поставить схему» ставит каждую целиком — блоки даром, повёрнуты и настроены, "
			+ "огоньки с углём, рюкзак пуст", fails.is_empty() and blocks >= 50, "блоков %d; %s" % [blocks,
			"; ".join(PackedStringArray(fails.slice(0, 5)))])
	ok("о собранной схеме в ленте одна строка — призрака; тетрадь её не повторяет", note_has("собрана")
			and not note_has("поставлена целиком") and book.last_note.contains("поставлена целиком"), book.last_note)
	_wipe()


# ------------------------------------------------------------------ ДВАДЦАТЬ СХЕМ КАТАЛОГА

func _catalog() -> void:
	var published: Dictionary = _published()
	var lib: Array = SchemeLibrary.all()
	var fails: Array = []
	var ran: int = 0
	for s in lib:
		var title: String = String(s["title"])
		if not published.has(title):
			fails.append("«%s»: кода нет в docs/schemes/README.md" % title)
			continue
		var back: Dictionary = published[title]
		var sz: Vector2i = SchemeLibrary.size_of(s)
		SchemeLibrary.clear(_o)
		await wait(0.1)
		var ghost: GhostPlan = GhostPlan.start(back, _o + Vector2i(0, sz.y - 1))
		var built: int = ghost.build_all(player)
		var shot: Dictionary = SchemeLibrary.snapshot(s, _o)
		if ghost.pending() != 0 or built != ghost.cells.size() or _plain(shot.get("cells", [])) != _plain(back["cells"]):
			fails.append("«%s»: встало %d из %d" % [title, built, ghost.cells.size()])
		for w in _wrong(ghost):
			fails.append("«%s» %s" % [title, String(w)])
		GhostPlan.stop()
		if RUN_TESTS.has(String(s["id"])):
			await wait(0.6)
			var broken: Array = await _run_test(s)
			ran += 1
			ok("«%s», поставленная целиком, работает, как написано" % title, broken.is_empty(), "; ".join(broken))
	ok("двадцать одна схема каталога по кодам из docs: каждая встаёт целиком и совпадает с каталогом", fails.is_empty()
			and lib.size() == 21 and ran == RUN_TESTS.size(), "; ".join(PackedStringArray(fails.slice(0, 5))))
	SchemeLibrary.clear(_o)


# ------------------------------------------------------------------ ЗАНЯТАЯ КЛЕТКА

func _blocked() -> void:
	_wipe()
	await _stand()
	_empty_bag()
	var s: Dictionary = SchemeBook.PAGES[0]   # «Автодверь»: огонёк, кнопка, дверь в две клетки
	var anchor: Vector2i = Vector2i(_o.x + 2, _floor - 1)
	var button_cell: Vector2i = anchor + Vector2i(2, 0)
	World.set_tile(button_cell.x, button_cell.y, IDs.T.STONE)
	var done0: int = GhostPlan.completed
	var g: GhostPlan = GhostPlan.start(s, anchor)
	var built: int = g.build_all(player)
	ok("клетка кнопки занята камнем: три блока встали, клетка ждёт", built == 3 and g.pending() == 1 and g.blocked() == 1
			and GhostPlan.completed == done0 and World.machines.get(anchor) is Ember, "встало %d, ждёт %d" % [built, g.pending()])
	# Выкопал камень и нажал на призрак: кнопки в рюкзаке нет — в мастерской она появляется сама.
	World.set_tile(button_cell.x, button_cell.y, IDs.T.AIR)
	await wait(0.2)
	aim(World.cell_to_world(button_cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var done: bool = await wait_until(func() -> bool: return GhostPlan.completed == done0 + 1, 1.5)
	ok("освободил клетку и нажал на призрак с пустым рюкзаком: кнопка появилась сама и встала, схема собрана",
			done and World.machines.get(button_cell) is BeamButton and player.inv.count_of(IDs.I.BUTTON) > 0,
			"кнопок в рюкзаке %d" % player.inv.count_of(IDs.I.BUTTON))
	# И работает: нажал кнопку — дверь открылась.
	var door: Vector2i = anchor + Vector2i(5, 0)
	var button: BeamButton = World.machines.get(button_cell) as BeamButton
	if button != null:
		button.press()
	var opened: bool = await wait_until(func() -> bool: return World.get_tile(door.x, door.y) == IDs.T.LIGHT_DOOR_OPEN, 1.5)
	ok("«Автодверь» из мастерской работает: кнопка открывает дверь", opened)
	GhostPlan.stop()
	_empty_bag()
	# Щуп: курсор на луче — плашка говорит, какой он. Тонкий луч огонька и сильный луч горелки
	# с виду похожи, а кормят разное.
	var hud: HUD = UI.hud
	var thin_cell: Vector2i = anchor + Vector2i(1, 0)
	aim(World.cell_to_world(thin_cell))
	await wait(0.3)
	var thin: String = hud.probe_hint()
	var on_plate: bool = hud.hint_text == thin
	var burner_cell: Vector2i = anchor + Vector2i(0, -3)
	put_burner(burner_cell, IDs.I.CRYSTAL, 0)
	var strong_cell: Vector2i = burner_cell + Vector2i(3, 0)
	await wait_until(func() -> bool: return World.beams.color_at(strong_cell) != 0, 3.0)
	aim(World.cell_to_world(strong_cell))
	await wait(0.3)
	var strong: String = hud.probe_hint()
	aim(World.cell_to_world(anchor + Vector2i(3, -6)))
	await wait(0.3)
	var empty: String = hud.probe_hint()
	ok("щуп: тонкий луч огонька и сильный луч горелки названы по-разному, пустая клетка молчит",
			thin == HUD.HINT_PROBE_THIN % "красный" and strong == HUD.HINT_PROBE_STRONG % "синий" and empty == "" and on_plate,
			"«%s» · «%s» · «%s»" % [thin, strong, empty])
	Game.creative = false
	aim(World.cell_to_world(strong_cell))
	await wait(0.3)
	var plain: String = hud.hint_text
	Game.creative = true
	ok("в обычной игре щупа нет", not plain.begins_with("Щуп"), plain)
	remove_machine(burner_cell)
	_wipe()


# ------------------------------------------------------------------ КОД ИЗ БУФЕРА

func _paste() -> void:
	await _stand()
	var published: Dictionary = _published()
	var title: String = "Ночной фонарь"
	var book: SchemeBook = UI.schemes
	book.open(0)
	var pages0: int = SchemeBook.pages().size()
	var pasted: bool = published.has(title) and book.paste_code(SchemeCode.encode(published[title]))
	ok("код схемы из буфера — страница в тетради, тетрадь зовёт «Поставить схему»", pasted
			and SchemeBook.pages().size() == pages0 + 1 and String(book.current()["s"]["title"]) == title
			and book.last_note.contains("Поставить схему"), book.last_note)
	var done0: int = GhostPlan.completed
	book.press("build")
	var g: GhostPlan = GhostPlan.active
	ok("вставленная по коду схема встаёт целиком", g != null and g.pending() == 0 and GhostPlan.completed == done0 + 1
			and _wrong(g).is_empty() and book.last_note.contains("поставлена целиком"), book.last_note)
	GhostPlan.stop()
	Profile.write_schemes([])
	_wipe()
