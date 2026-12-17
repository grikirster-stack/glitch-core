extends ScenarioBase
## Замочек на сундуке (ADR-007, этап 2, #1298; Chest.stash):
##  * сундук с замочком хозяйство не видит: верстак не берёт из него припасы и не кладёт в него,
##    корзина не кладёт, прилавок не продаёт его товар, ракета не грузит; второй сундук рядом
##    работает, как раньше; снял замочек — сундук снова в деле;
##  * рядом только сундук с замочком — работник говорит «сундук рядом с замочком», а не «поставь
##    сундук рядом»;
##  * постройки вплотную (раздатчик, тележка) берут из него, как раньше: Chest.gives_to прежний;
##  * кнопка окна: у своего сундука есть, у чужого, у ящика заказа и у тайника — нет; клик
##    вешает и снимает, строка обратной связи, заголовок; на четырёх экранах кнопка в окне, не
##    налезает на соседей, подписи кнопки и метки базы в своих рамках — на всех языках игры;
##  * плашка HUD у сундука с замочком влезает в плашку ПК вместе с « · [X] — забрать»;
##  * команда окна от героя клиента (net_cmd): хозяин вешает, чужой — отказ; замочек едет в
##    записи сети и в сохранении.

const SCREENS: Array = [[Vector2(1280, 720), false, "монитор 16:9"], [Vector2(1280, 960), false, "монитор 4:3"],
		[Vector2(1600, 720), true, "телефон лёжа"], [Vector2(1280, 2844), true, "экран стоя"]]
const LANGS: Array = ["ru", "en", "es", "pt", "id", "tr"]

var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	await wait(0.3)
	_rules()
	await _window()
	await _hint()
	_net_and_save()
	clear_input()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m == null:
		return null
	if m is Chest:
		(m as Chest).owner_uid = _uid
	elif m.has_method("stamp"):
		m.call("stamp", player)
	(m as Node).set_process(false)
	return m


func _drop(cells: Array) -> void:
	for dx in cells:
		remove_machine(Vector2i(_bx + int(dx), _row))


func _cells(list: Array) -> Array:
	var out: Array = []
	for m in list:
		out.append((m as MachineBase).cell)
	return out


# ------------------------------------------------------------------ ПРАВИЛА

func _rules() -> void:
	# Верстак · сундук A · корзина · прилавок · ракета: все в шести клетках от A.
	var bench: WorkBench = _place("Bench", 4) as WorkBench
	var a: Chest = _place("Chest", 6) as Chest
	var basket: WorkBasket = _place("Basket", 8) as WorkBasket
	var stall: Stall = _place("Stall", 9) as Stall
	var pad: MailPad = _place("Mail", 10) as MailPad
	for m in [bench, a, basket, stall, pad]:
		if m == null:
			ok("постройки встали", false)
			return
	a.receive_item(IDs.I.SAND, 10)
	a.receive_item(IDs.I.GLASS, 5)
	ok("без замочка: верстак берёт из сундука и кладёт в него, прилавок и ракета его видят",
			_cells(bench.stores()) == [a.cell] and _cells(bench.chests()) == [a.cell]
			and int(stall.stock().get(IDs.I.GLASS, 0)) == 5 and _cells(pad.stores()) == [a.cell])
	var said: String = a.set_stash(player, true)
	ok("хозяин повесил замочек — ответ окна", a.stash and said == Chest.STASH_ON, said)
	ok("с замочком хозяйство сундук не видит: верстак не берёт и не кладёт, корзина не кладёт, прилавок не продаёт, ракета не грузит",
			bench.stores().is_empty() and bench.chests().is_empty() and basket.chests().is_empty()
			and stall.stock().is_empty() and pad.stores().is_empty() and Workplace.chest_near(stall.cell) == null,
			"верстак %s, прилавок %s, ракета %s" % [_cells(bench.stores()), stall.stock(), _cells(pad.stores())])
	ok("рядом только сундук с замочком — верстак и корзина говорят об этом, а не «поставь сундук рядом»",
			bench.setup_problem() == "сундук рядом с замочком" and basket.setup_problem() == "сундук рядом с замочком",
			"«%s», «%s»" % [bench.setup_problem(), basket.setup_problem()])
	bench.why = Workplace.Why.NO_CHEST
	bench.state = Workplace.St.IDLE
	ok("причина простоя — тоже про замочек: в строке по E и над головой",
			bench._why_text() == "ждёт: сундук рядом с замочком" and bench.why_short() == "сундук с замочком",
			"«%s», «%s»" % [bench._why_text(), bench.why_short()])
	ok("постройкам вплотную сундук с замочком отдаёт, как раньше", a.gives_to(bench) and a.gives_to(stall))
	# Второй сундук рядом — без замочка: в деле он один.
	var b: Chest = _place("Chest", 3) as Chest
	b.receive_item(IDs.I.COAL, 3)
	ok("второй сундук без замочка — в деле только он: верстак кладёт в него, прилавок продаёт его товар",
			_cells(bench.chests()) == [b.cell] and bench.setup_problem() == "" and stall.stock() == {IDs.I.COAL: 3},
			"%s, %s" % [_cells(bench.chests()), stall.stock()])
	_drop([3, 6])
	ok("сундука рядом нет вовсе — как раньше: «поставь сундук рядом»", bench.setup_problem() == "поставь сундук рядом"
			and bench._why_text() == "ждёт: поставь сундук рядом", bench.setup_problem())
	a = _place("Chest", 6) as Chest
	a.set_stash(player, true)
	said = a.set_stash(player, false)
	ok("замочек снят — сундук снова в деле", not a.stash and said == Chest.STASH_OFF
			and _cells(bench.chests()) == [a.cell], said)
	# Кому замочек не вешают.
	var box: OrderBox = _place("OrderBox", 12) as OrderBox
	ok("ящику заказа замочек не вешают", box.set_stash(player, true) == Chest.STASH_FIXED and not box.stash)
	a.owner_uid = _uid + 7
	ok("чужому сундуку — тоже: «Замочек вешает хозяин сундука»", a.set_stash(player, true) == Chest.STASH_FOREIGN
			and not a.stash)
	a.owner_uid = _uid
	_drop([4, 6, 8, 9, 10, 12])


# ------------------------------------------------------------------ ОКНО СУНДУКА

func _window() -> void:
	var panel: InventoryPanel = UI.panel
	var a: Chest = _place("Chest", 3) as Chest
	a.receive_item(IDs.I.GLASS, 4)
	player.global_position = World.cell_to_world(Vector2i(_bx + 2, _row))
	player.vel = Vector2.ZERO
	UI.open_chest(a)
	await wait(0.2)
	ok("окно своего сундука открыто, кнопка замочка есть", panel.visible and panel.chest == a and panel._stash_rect().has_area())
	panel._click(panel._stash_rect().get_center(), false)
	ok("клик по кнопке вешает замочек, окно говорит, что это значит", a.stash
			and panel.last_feedback == Tr.shown(Chest.STASH_ON), panel.last_feedback)
	ok("заголовок окна — с замочком", panel._chest_caption().begins_with("СУНДУК · с замочком"), panel._chest_caption())
	panel._click(panel._stash_rect().get_center(), false)
	ok("второй клик снимает", not a.stash and panel.last_feedback == Tr.shown(Chest.STASH_OFF), panel.last_feedback)
	# Четыре экрана, все языки: кнопка в окне, ни на что не налезает, подписи в своих рамках.
	var touch0: bool = UI.touch_on
	var fails: Array = []
	var shots: int = 0
	a.stash = true
	for lang in LANGS:
		Tr.set_language(String(lang), false)
		for screen in SCREENS:
			UI.touch_on = bool(screen[1])
			UI.force_canvas = screen[0]
			panel.open_chest(player, a)
			await wait(0.05)
			_geometry(panel, "%s, %s" % [lang, screen[2]], fails)
			await _audit(panel, "%s, %s" % [lang, screen[2]], fails)
			shots += 1
	Tr.set_language(Tr.SOURCE, false)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	ok("кнопка замочка на четырёх экранах и шести языках: в окне, не налезает на соседей, подписи кнопки и метки в рамках",
			fails.is_empty() and shots == LANGS.size() * SCREENS.size(), "%d окон; %s" % [shots, "; ".join(fails.slice(0, 4))])
	a.stash = false
	# Кому кнопки нет.
	a.owner_uid = _uid + 7
	panel.open_chest(player, a)
	ok("у чужого сундука кнопки нет: строка метки целиком", not panel._stash_rect().has_area()
			and is_equal_approx(panel._mark_rect().size.x, panel._mark_full().size.x))
	a.owner_uid = _uid
	var box: OrderBox = _place("OrderBox", 5) as OrderBox
	panel.open_chest(player, box)
	ok("у ящика заказа кнопки нет", not panel._stash_rect().has_area())
	var cache = null
	for c in World.ruin_caches:
		if c["chest"] != null:
			cache = c["chest"]
			break
	if cache != null:
		panel.open_chest(player, cache)
		ok("у тайника руины кнопки нет", not panel._stash_rect().has_area())
	panel.close()
	await wait(0.1)
	_drop([3, 5])


## Кнопка замочка: в окне и ни на что нажимаемое не налезает.
func _geometry(panel: InventoryPanel, label: String, fails: Array) -> void:
	var r: Rect2 = panel._stash_rect()
	if not r.has_area():
		fails.append("%s: кнопки нет" % label)
		return
	var win: Rect2 = Rect2(panel._panel_pos(), panel._panel_size()).grow(0.5)
	if not win.encloses(r):
		fails.append("%s: кнопка за краем окна (%s)" % [label, str(r)])
	var others: Array = [["метка", panel._mark_rect()], ["забрать", panel._take_all_rect()],
			["сложить", panel._put_all_rect()], ["переложить", panel._move_rect()], ["осмотр", panel._inspect_rect()],
			["закрыть", panel._close_rect()]]
	for i in Chest.CAP:
		others.append(["сундук %d" % i, panel._chest_slot_rect(i)])
	for row in panel.recipe_rows():
		others.append(["рецепт %d" % row, panel._recipe_row_rect(row)])
	for pair in others:
		var o: Rect2 = pair[1]
		if o.has_area() and r.intersection(o).get_area() > 1.0:
			fails.append("%s: кнопка налезает на «%s»" % [label, pair[0]])
	if UI.touch_on and (r.size.x < 43.5 or r.size.y < 43.5):
		fails.append("%s: кнопка мала для пальца (%s)" % [label, str(r.size)])


## Подписи кнопки замочка и метки базы: целиком (без «…») и в своей рамке; заголовка шапки
## телефона кнопка не касается.
func _audit(panel: InventoryPanel, label: String, fails: Array) -> void:
	panel.mouse_pos = Vector2(-1, -1)
	panel.text_audit = []
	panel.queue_redraw()
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	var entries: Array = panel.text_audit
	panel.text_audit = null
	var stash_r: Rect2 = panel._stash_rect()
	var mark_r: Rect2 = panel._mark_rect()
	var seen_label: bool = stash_r.size.x <= InventoryPanel.STASH_W_WIDE + 1.0
	for e in entries:
		var ink: Rect2 = e["rect"]
		var box: Rect2 = e["box"]
		if box == stash_r or box == mark_r:
			if String(e["text"]) != String(e["full"]):
				fails.append("%s: подпись обрезана «%s»" % [label, e["full"]])
			if not box.grow(0.5).encloses(ink):
				fails.append("%s: подпись «%s» вылезла из кнопки" % [label, e["full"]])
			if box == stash_r:
				seen_label = true
		elif ink.intersection(stash_r).get_area() > 1.0:
			fails.append("%s: «%s» налезает на кнопку замочка" % [label, e["text"]])
	if not seen_label:
		fails.append("%s: у кнопки нет подписи" % label)


# ------------------------------------------------------------------ ПЛАШКА HUD

func _hint() -> void:
	var a: Chest = _place("Chest", 4) as Chest
	a.stash = true
	player.global_position = World.cell_to_world(Vector2i(_bx + 3, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(a.global_position)
	var full: String = tr(HUD.HINT_STASH) + tr(HUD.HINT_PICKUP_TAIL)
	var hinted: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == full, 3.0)
	ok("плашка у пустого своего сундука с замочком: что это значит, открыть и забрать", hinted, "«%s»" % UI.hud.hint_text)
	var long: Array = []
	for lang in LANGS:
		Tr.set_language(String(lang), false)
		var said: String = tr(HUD.HINT_STASH) + tr(HUD.HINT_PICKUP_TAIL)
		if UI.hud._fit_text(said, UI.FONT["body"], 584.0) != said:
			long.append("%s: %s" % [lang, said])
	Tr.set_language(Tr.SOURCE, false)
	ok("плашка входит в плашку ПК целиком на всех языках", long.is_empty(), "; ".join(long))
	a.receive_item(IDs.I.COAL, 1)
	var hinted_full: bool = await wait_until(func() -> bool: return String(UI.hud.hint_text) == tr(HUD.HINT_STASH), 3.0)
	ok("с вещами — без «забрать»", hinted_full, "«%s»" % UI.hud.hint_text)
	clear_input()
	_drop([4])


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var a: Chest = _place("Chest", 5) as Chest
	a.receive_item(IDs.I.GLASS, 2)
	ok("команда окна от героя-хозяина вешает замочек", a.net_cmd(player, Chest.ACT_STASH, 1) == Chest.STASH_ON and a.stash)
	ok("повтор той же команды замочек не снимает (аргумент — нужное состояние)",
			a.net_cmd(player, Chest.ACT_STASH, 1) == Chest.STASH_ON and a.stash)
	var twin: Chest = Chest.new()
	twin.apply_net_state(a.net_state())
	ok("замочек едет в записи сети: у «клиента» он висит, сундук не пуст", twin.stash and twin.net_fill == Chest.FILL_SOME
			and not twin.net_locked)
	var d: Dictionary = a.save_state()
	var back: Chest = Chest.new()
	back.load_state(d)
	ok("замочек — в сохранении", bool(d.get("stash", false)) and back.stash)
	a.net_cmd(player, Chest.ACT_STASH, 0)
	twin.apply_net_state(a.net_state())
	var plain: Dictionary = a.save_state()
	ok("снят — бит и ключ пропали", not a.stash and not twin.stash and not plain.has("stash"))
	twin.free()
	back.free()
	_drop([5])
