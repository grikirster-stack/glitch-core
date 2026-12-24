extends ScenarioBase
## Сундуки без лишних открытий. Игра ребёнка 23.12.2026: 43 окна сундука за час, большинство по
## три-шесть секунд — заглянуть, донести одну вещь и закрыть.
##  * плашка над закрытым сундуком (Chest.peek_for, HUD.peek_rect): что лежит, чего больше — раньше,
##    пять видов и «+N»; пустой — «пусто»; тайник, сосед, ящик заказа и чужой соперник — молчат;
##  * плашка в кадре, не на клавише и не на сундуке, у верхнего края — под сундуком, на телефоне крупнее;
##  * «Разложить» (InvOps.sort_bag): вещи рюкзака — в ящик заказа до числа, потом туда, где такие
##    лежат; хотбар, прокатное и то, чему места нет, остаются; тайник и дальний сундук — мимо;
##  * кнопка есть, когда рядом свой сундук, на четырёх экранах и шести языках ничего не задевает,
##    рамка стрелок до неё доходит; стопка из лапы сначала возвращается в рюкзак.

const SCREENS: Array = [[Vector2(1280, 720), false, "ПК"], [Vector2(1600, 720), true, "телефон лёжа"],
		[Vector2(1290, 600), true, "низкий телефон"], [Vector2(1280, 2844), true, "экран стоя"]]
const LANGS: Array = ["ru", "en", "es", "pt", "id", "tr"]

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var panel: InventoryPanel = null


func run() -> void:
	panel = UI.panel
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	await wait(0.3)
	_what()
	await _plate()
	_sort()
	await _button()
	panel.close()
	clear_input()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m is Chest:
		(m as Chest).owner_uid = _uid
	if m != null:
		(m as Node).set_process(false)
	return m


func _in_bag(id: int) -> int:
	var n: int = 0
	for s in player.inv.slots:
		n += s.count if s.id == id else 0
	return n


func _drop(cells: Array) -> void:
	for dx in cells:
		remove_machine(Vector2i(_bx + int(dx), _row))


func _empty_bag() -> void:
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()


# ------------------------------------------------------------------ ЧТО ВНУТРИ

func _what() -> void:
	var a: Chest = _place("Chest", 4) as Chest
	if a == null:
		ok("сундук встал", false)
		return
	ok("пустой свой сундук — «пусто»", a.peek_for(player) == [[IDs.I.NONE, 0]], str(a.peek_for(player)))
	a.slots[0] = ItemStack.new(IDs.I.SAND, 30)
	a.slots[1] = ItemStack.new(IDs.I.GLASS, 5)
	a.slots[2] = ItemStack.new(IDs.I.SAND, 12)
	ok("стопки одной вещи сложены, чего больше — раньше", a.peek_for(player) == [[IDs.I.SAND, 42], [IDs.I.GLASS, 5]],
			str(a.peek_for(player)))
	var kinds: Array = [IDs.I.COAL, IDs.I.STONE, IDs.I.CLAY, IDs.I.LOG, IDs.I.APPLE]
	for k in kinds.size():
		a.slots[3 + k] = ItemStack.new(int(kinds[k]), 1 + k)
	var many: Array = a.peek_for(player)
	ok("семь видов — пять самых частых и «+2»", many.size() == Chest.PEEK_KINDS + 1 and many.back() == [IDs.I.NONE, 2], str(many))
	a.owner_uid = -1
	ok("ничей сундук старого мира — виден", not a.peek_for(player).is_empty())
	World.ruin_caches.append({"chest": a})
	ok("тайник руины молчит, и «Разложить» его не видит", a.peek_for(player).is_empty() and InvOps.sort_homes(player).is_empty())
	World.ruin_caches.pop_back()
	a.owner_uid = _uid
	var box: OrderBox = _place("OrderBox", 6) as OrderBox
	ok("у ящика заказа своя табличка: плашки нет, а раскладывать в него можно", box.peek_for(player).is_empty()
			and box.home_for(player))
	var worm: Chest = _place("RequestBox", 8) as Chest
	if worm != null:
		ok("ящик червя — груз рейса: ни плашки, ни раскладки", worm.peek_for(player).is_empty() and not worm.home_for(player))
	_drop([4, 6, 8])


# ------------------------------------------------------------------ ПЛАШКА

func _plate() -> void:
	var a: Chest = _place("Chest", 4) as Chest
	for k in 7:
		a.slots[k] = ItemStack.new([IDs.I.SAND, IDs.I.GLASS, IDs.I.COAL, IDs.I.STONE, IDs.I.CLAY, IDs.I.LOG, IDs.I.APPLE][k], 20 - k)
	player.global_position = World.cell_to_world(Vector2i(_bx + 3, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(a.global_position)
	var hud: HUD = UI.hud
	var shown: bool = await wait_until(func() -> bool: return hud._mark_peek.size() == 6, 3.0)
	ok("встал у сундука — плашка говорит, что внутри", shown, str(hud._mark_peek))
	var zoom: float = get_viewport().get_canvas_transform().get_scale().x
	var frame: Rect2 = hud._mark_world.grow(HUD.MARK_GROW / zoom)
	var box: Rect2 = hud.peek_rect(frame, zoom)
	var on_screen: Rect2 = get_viewport().get_canvas_transform() * box
	ok("плашка в кадре целиком", get_viewport().get_visible_rect().encloses(on_screen), str(on_screen))
	ok("не на клавише и не на сундуке", not box.intersects(hud.mark_key_rect(frame, zoom)) and not box.intersects(frame))
	var touch: bool = UI.touch_on
	UI.touch_on = true
	ok("на телефоне крупнее", hud.peek_rect(frame, zoom).size.y > box.size.y * 1.3)
	UI.touch_on = touch
	# Сундук у самого верха экрана: места над ним нет.
	var seen: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
	var high: Rect2 = Rect2(Vector2(seen.position.x + 2.0, seen.position.y + 2.0), frame.size)
	var under: Rect2 = hud.peek_rect(high, zoom)
	ok("у верхнего края — под сундуком, у бокового — не за краем", under.position.y >= high.end.y
			and under.position.x >= seen.position.x, str(under))
	a.slots[0].take(a.slots[0].count)
	shown = await wait_until(func() -> bool: return not hud._mark_peek.is_empty() and int(hud._mark_peek[0][0]) == IDs.I.GLASS, 3.0)
	ok("вынули песок — плашка сменилась", shown, str(hud._mark_peek))
	player.global_position = World.cell_to_world(Vector2i(_bx - 6, _row))
	aim(player.global_position + Vector2(-40, 0))
	shown = await wait_until(func() -> bool: return hud._mark_peek.is_empty(), 3.0)
	ok("отошёл — плашки нет", shown, str(hud._mark_peek))
	clear_input()
	_drop([4])


# ------------------------------------------------------------------ РАЗЛОЖИТЬ

func _sort() -> void:
	player.global_position = World.cell_to_world(Vector2i(_bx + 3, _row))
	_empty_bag()
	var hot: int = player.inv.hotbar_size
	player.inv.slots[0] = ItemStack.new(IDs.I.GLASS, 9)
	player.inv.slots[hot] = ItemStack.new(IDs.I.GLASS, 15)
	ok("сундуков нет — «%s»" % InvOps.SORT_NO_HOME, String(InvOps.sort_bag(player)["text"]) == Tr.shown(InvOps.SORT_NO_HOME)
			and player.inv.slots[hot].count == 15)
	var a: Chest = _place("Chest", 4) as Chest
	var r: Dictionary = InvOps.sort_bag(player)
	ok("в сундуке такого нет — вещь остаётся, и сказано почему", int(r["n"]) == 0 and a.is_empty()
			and player.inv.slots[hot].count == 15, String(r["text"]))
	a.slots[0] = ItemStack.new(IDs.I.GLASS, 1)
	a.slots[1] = ItemStack.new(IDs.I.COAL, 1)
	var box: OrderBox = _place("OrderBox", 6) as OrderBox
	box.want_id[0] = IDs.I.GLASS
	box.want_n[0] = 10
	player.inv.slots[hot + 1] = ItemStack.new(IDs.I.COAL, 7)
	player.inv.slots[hot + 2] = ItemStack.new(IDs.I.APPLE, 3)
	player.inv.slots[hot + 3] = ItemStack.new(IDs.I.RENT_SKIS, 1)
	var far: Chest = _place("Chest", 4 + int(InvOps.SORT_CELLS) + 2) as Chest
	if far != null:
		far.slots[0] = ItemStack.new(IDs.I.APPLE, 1)
	r = InvOps.sort_bag(player)
	ok("ящик заказа — до своего числа, остальное — в сундук со стеклом", box.have(IDs.I.GLASS) == 10
			and a.slots[0].count == 6, "ящик %d, сундук %d" % [box.have(IDs.I.GLASS), a.slots[0].count])
	ok("уголь — к углю, счёт сходится", a.slots[1].count == 8 and int(r["n"]) == 22, "%d · %s" % [int(r["n"]), r["text"]])
	ok("яблок рядом нет — остались, дальний сундук не тронут", player.inv.slots[hot + 2].count == 3
			and (far == null or far.slots[0].count == 1))
	ok("прокатное и хотбар на месте", player.inv.slots[hot + 3].id == IDs.I.RENT_SKIS and player.inv.slots[0].count == 9)
	ok("ответ говорит, сколько осталось", String(r["text"]).contains("22") and String(r["text"]).contains("3"), String(r["text"]))
	for i in Chest.CAP:
		a.slots[i] = ItemStack.new(IDs.I.APPLE, DB.item_max_stack(IDs.I.APPLE))
	r = InvOps.sort_bag(player)
	ok("сундук полон — вещь не пропала", int(r["n"]) == 0 and player.inv.slots[hot + 2].count == 3, String(r["text"]))
	_empty_bag()
	r = InvOps.sort_bag(player)
	ok("рюкзак пуст — так и сказано", String(r["text"]) == Tr.shown(InvOps.SORT_EMPTY), String(r["text"]))
	_drop([4, 6, 4 + int(InvOps.SORT_CELLS) + 2])


# ------------------------------------------------------------------ КНОПКА

func _button() -> void:
	panel.open(player)
	ok("своего сундука рядом нет — кнопки нет", not panel._sort_rect().has_area())
	var a: Chest = _place("Chest", 4) as Chest
	a.slots[0] = ItemStack.new(IDs.I.STONE, 1)
	panel.open(player)
	ok("рядом свой сундук — кнопка есть, рюкзак пуст — бледная", panel._sort_rect().has_area() and not panel._bag_full())
	panel.held = ItemStack.new(IDs.I.STONE, 5)
	panel._click(panel._sort_rect().get_center(), false)
	ok("стопка из лапы не пропала", panel.held.is_empty()
			and _in_bag(IDs.I.STONE) + a.slots[0].count == 6, "%d + %d" % [_in_bag(IDs.I.STONE), a.slots[0].count])
	_empty_bag()
	a.slots[0] = ItemStack.new(IDs.I.STONE, 1)
	player.inv.slots[player.inv.hotbar_size] = ItemStack.new(IDs.I.STONE, 5)
	var ways: Array = []
	for from in [0, player.inv.hotbar_size - 1]:
		panel._focus_set({"kind": "inv", "i": from})
		for _i in 12:
			if panel._focus_kind() == "sort":
				break
			panel._focus_step(Vector2i.RIGHT if panel._focus_kind() == "skills" else Vector2i.DOWN)
		ways.append(panel._focus_kind())
	ok("рамка стрелок доходит до кнопки и из левой, и из правой колонки", ways == ["sort", "sort"], str(ways))
	panel._focus_press()
	ok("Enter раскладывает", a.slots[0].count == 6 and panel.last_feedback.contains("5"), panel.last_feedback)
	panel.open_chest(player, a)
	ok("открыт сундук — там своя «Сложить всё», этой кнопки нет", not panel._sort_rect().has_area())
	panel.close()
	await _fits()
	_drop([4])


func _fits() -> void:
	var touch: bool = UI.touch_on
	var lang: String = TranslationServer.get_locale()
	var bad: Array = []
	var seen: int = 0
	player.inv.slots[player.inv.hotbar_size] = ItemStack.new(IDs.I.STONE, 5)
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		for code in LANGS:
			TranslationServer.set_locale(String(code))
			panel.open(player)
			await _frames(2)
			var where: String = "%s, %s" % [screen[2], code]
			var r: Rect2 = panel._sort_rect()
			seen += 1
			if not Rect2(panel._panel_pos(), panel._panel_size()).encloses(r):
				bad.append("%s: кнопка за окном %s" % [where, str(r)])
			if r.size.y < (44.0 if UI.touch_on else 28.0) or r.size.x < 90.0:
				bad.append("%s: кнопка мала %s" % [where, str(r.size)])
			bad.append_array(_hits(where, r))
			await _words(where, r, bad)
	TranslationServer.set_locale(lang)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch
	ok("четыре экрана, шесть языков: кнопка в окне, ничего не задевает, подписи целы", bad.is_empty() and seen == 24,
			"; ".join(bad.slice(0, 5)))


func _hits(where: String, r: Rect2) -> Array:
	var out: Array = []
	for i in player.inv.size:
		if panel._inv_slot_hit(i) and panel._inv_slot_rect(i).intersects(r):
			out.append("%s: на ячейке %d" % [where, i])
	for k in panel.recipe_rows():
		if panel._recipe_row_rect(k).intersects(r):
			out.append("%s: на рецепте %d" % [where, k])
	for other in [panel._close_rect(), panel._inspect_rect(), panel._skills_rect()]:
		if (other as Rect2).has_area() and (other as Rect2).intersects(r):
			out.append("%s: на соседней кнопке" % where)
	return out


## Подписи обеих кнопок ряда — внутри своих рамок и без «…», чужие слова кнопку не задевают.
func _words(where: String, r: Rect2, bad: Array) -> void:
	panel.mouse_pos = Vector2(-1, -1)
	panel.text_audit = []
	panel.queue_redraw()
	await _frames(2)
	var entries: Array = panel.text_audit
	panel.text_audit = null
	var own: bool = false
	for e in entries:
		var ink: Rect2 = e["rect"]
		var tag: String = String(e["tag"])
		if tag == "sort" or tag == "skills":
			var home: Rect2 = r if tag == "sort" else panel._skills_rect()
			own = own or tag == "sort"
			if String(e["text"]) != String(e["full"]) or not home.encloses(ink):
				bad.append("%s: «%s» не влезла в кнопку" % [where, e["full"]])
		elif ink.intersection(r).get_area() > 2.0:
			bad.append("%s: «%s» на кнопке" % [where, e["text"]])
	if not own:
		bad.append("%s: кнопка без подписи" % where)


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame
