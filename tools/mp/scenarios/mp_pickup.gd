extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_pickup (#309, A1): клавиатурный забор клиента LAN доходит до хоста.
##
## X — бит 12 маски ввода (KEY_BITS), не счётчик нажатий: фронт считает прокси
## по уровню бита. Клиент держит X у своей горелки; хост видит, что прокси снял
## машину и получил предмет. ЛКМ ту же клетку не снимает.
##
## Телефон клиента (отзыв: «сундук не получалось забрать обратно»): тап по плашке
## «Забрать» раньше у клиента сети молча ничего не делал — машину снимает только хост.
## Теперь плашка шлёт хосту тот же X над клеткой. Тап по сундуку с вещами: клиент сам
## говорит, что его надо опустошить (пуст ли сундук, он знает от хоста). Про сенсорный
## экран клиента хост знает по флагу ввода IF_TOUCH: его подсказки называют кнопки.
## «Нажал и отпустил» одной пачкой пакетов в кадре хоста не теряется.
##
## Граница хотбара прокси — как у владельца (флаг IF_HOTBAR6), а не как у хоста: настройка
## «Хотбар: 6 / 10» у каждого своя, на телефоне по умолчанию шесть. Раньше хост считал по
## себе: у хоста с телефона клиент с компьютера не мог взять в лапу ячейки 7–10.

const WAIT: float = 8.0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await barrier("bar6")
		await barrier("bar6ok")
		await barrier("bar10")
		await barrier("barend")
		await barrier("plan")
		await barrier("lmb")
		await barrier("held")
		await barrier("again")
		await barrier("tapped")
		await barrier("chest")
		await barrier("said")
		await barrier("burst")
		await barrier("done")
		finish()
		return
	await _hotbar_host(p0)
	var cell: Vector2i = await _prep(p0)
	var had: int = p0.inv.count_of(IDs.I.BURNER)
	share_put("plan", {"cx": cell.x, "cy": cell.y})
	await barrier("plan")
	await barrier("lmb")
	ok("хост: ЛКМ клиента горелку не снял", World.machines.has(cell)
			and p0.inv.count_of(IDs.I.BURNER) == had)
	await barrier("held")
	var gone: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and p0.inv.count_of(IDs.I.BURNER) == had + 1, WAIT)
	ok("хост: X клиента снял горелку и вернул предмет прокси", gone,
			"машина %s, горелок %d → %d" % [World.machines.has(cell), had, p0.inv.count_of(IDs.I.BURNER)])
	# Телефон: та же горелка, забор — тапом по плашке.
	MachineBase.place_machine("Burner", cell)
	var had2: int = p0.inv.count_of(IDs.I.BURNER)
	await barrier("again")
	await barrier("tapped")
	var gone2: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and p0.inv.count_of(IDs.I.BURNER) == had2 + 1, WAIT)
	ok("хост: тап клиента по плашке «Забрать» снял горелку", gone2,
			"машина %s, горелок %d → %d" % [World.machines.has(cell), had2, p0.inv.count_of(IDs.I.BURNER)])
	ok("хост: прокси знает, что клиент играет с телефона", p0.net_touch and p0.uses_touch())
	# Сундук с вещами: его не забрать — клиенту говорят почему.
	if World.machines.has(cell):
		World.machines[cell].dismantle()
	MachineBase.place_machine("Chest", cell)
	var chest: Chest = World.machines.get(cell) as Chest
	chest.receive_item(IDs.I.COAL, 2)
	await barrier("chest")
	await barrier("said")
	ok("хост: сундук с вещами остался на месте", World.machines.get(cell) == chest and chest_count(chest, IDs.I.COAL) == 2)
	chest.dismantle()
	await _burst(p0, cell)
	await barrier("burst")
	await barrier("done")
	share_clear(["plan"])
	finish()


## Хотбар прокси — шесть ячеек или десять — хост берёт из флага ввода владельца.
func _hotbar_host(p0: Player) -> void:
	await barrier("bar6")
	var six: bool = await wait_until(func() -> bool: return p0.inv.hotbar_size == Inventory.HOTBAR_MIN, WAIT)
	ok("хост: клиент выбрал «Хотбар: 6» — у прокси шесть ячеек", six, "у прокси %d" % p0.inv.hotbar_size)
	await barrier("bar6ok")
	await barrier("bar10")
	# Хост с телефона: его собственная граница — шесть. Клиенту с десятью она не указ.
	p0.inv.hotbar_size = Inventory.HOTBAR_MIN
	var ten: bool = await wait_until(func() -> bool:
		return p0.inv.hotbar_size == Inventory.HOTBAR_MAX and p0.inv.selected == 8, WAIT)
	ok("хост: у клиента десять ячеек — девятая берётся в лапу, а не обрезается до шестой", ten,
			"у прокси хотбар %d, в лапе ячейка %d" % [p0.inv.hotbar_size, p0.inv.selected])
	await barrier("barend")


## Тап пальца — один-два пакета ввода. Сеть доставила их пачкой: «нажата» и «отпущена»
## в одном кадре хоста. Раньше второй пакет затирал первый, и тап пропадал. Пакеты
## собраны здесь же и отданы приёмнику хоста подряд — как их отдаёт сеть.
func _burst(p0: Player, cell: Vector2i) -> void:
	MachineBase.place_machine("Burner", cell)
	var had: int = p0.inv.count_of(IDs.I.BURNER)
	await wait(0.3)
	var st: Dictionary = np()._st[p0.peer_id]
	var seq: int = (int(st["seq"]) + 1) & 0xFFFF
	var press: Dictionary = {"seq": seq, "keys": 1 << NetCodec.BIT_X, "mouse": World.cell_to_world(cell),
			"slot": p0.inv.selected, "presses": int(st["presses"]), "pos": p0.global_position, "vel": Vector2.ZERO,
			"flags": ((int(st["epoch"]) & 3) << NetCodec.IF_EPOCH_SHIFT) | NetCodec.IF_ON_GROUND | NetCodec.IF_TOUCH}
	var lift: Dictionary = press.duplicate()
	lift["seq"] = (seq + 1) & 0xFFFF
	lift["keys"] = 0
	lift["mouse"] = p0.global_position + Vector2(260.0, 180.0)   # палец ушёл с плашки
	np()._on_input(p0.peer_id, NetCodec.encode_input(press))
	np()._on_input(p0.peer_id, NetCodec.encode_input(lift))
	var gone: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and p0.inv.count_of(IDs.I.BURNER) == had + 1, 2.0)
	ok("хост: «нажал и отпустил» одной пачкой в кадре — забор не теряется", gone,
			"машина %s, горелок %d → %d" % [World.machines.has(cell), had, p0.inv.count_of(IDs.I.BURNER)])
	if World.machines.has(cell):
		World.machines[cell].dismantle()


## Горелка в воздухе у ног прокси, курсор клиента дотягивается.
func _prep(p0: Player) -> Vector2i:
	var sx: int = World.world_to_cell(World.spawn_point).x
	var stand: Vector2 = vent_free_spot(sx + 18, 1)
	ok("клиент у своей горелки", await teleport_proxy(p0, stand))
	var foot: Vector2i = World.world_to_cell(p0.global_position)
	var cell: Vector2i = Vector2i(foot.x + 1, foot.y - 1)
	if World.get_tile_v(cell) != IDs.T.AIR or World.machines.has(cell):
		cell = Vector2i(foot.x, foot.y - 1)
	if World.machines.has(cell):
		var old = World.machines[cell]
		if is_instance_valid(old):
			old.dismantle()
	if World.get_tile_v(cell) != IDs.T.AIR:
		World.set_tile(cell.x, cell.y, IDs.T.AIR)
	MachineBase.place_machine("Burner", cell)
	return cell


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await _hotbar_client()
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("cx"):
		ok("c0: план клетки получен", false)
		await barrier("lmb")
		await barrier("held")
		await barrier("again")
		await barrier("tapped")
		await barrier("chest")
		await barrier("said")
		await barrier("burst")
		await barrier("done")
		finish()
		return
	var cell: Vector2i = Vector2i(int(plan["cx"]), int(plan["cy"]))
	var aim_at: Vector2 = World.cell_to_world(cell)
	aim(aim_at)
	var had: int = player.inv.count_of(IDs.I.BURNER)
	# Короткий ЛКМ: удар или копка, не забор. Машину снимает только X.
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_LEFT)
	await barrier("lmb")
	aim(aim_at)
	hold(KEY_X)
	var got: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.BURNER) == had + 1, WAIT)
	ok("c0: горелка вернулась в свой инвентарь (INV)", got,
			"%d → %d" % [had, player.inv.count_of(IDs.I.BURNER)])
	release(KEY_X)
	await barrier("held")
	await barrier("again")
	await _touch_plate(cell)
	await barrier("tapped")
	await barrier("chest")
	await _touch_chest(cell)
	await barrier("said")
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc != null:
		tc.set_enabled(false)
	await barrier("burst")
	await barrier("done")
	finish()


## Настройка «Хотбар: 6 / 10» у клиента: сначала шесть, потом десять и девятая ячейка в лапе.
func _hotbar_client() -> void:
	var size0: int = player.inv.hotbar_size
	var slot0: int = player.inv.selected
	player.apply_hotbar_size(Inventory.HOTBAR_MIN)
	await barrier("bar6")
	await barrier("bar6ok")   # хост увидел шесть — только теперь меняем обратно
	player.apply_hotbar_size(Inventory.HOTBAR_MAX)
	hold(KEY_9)
	await wait(0.3)
	release(KEY_9)
	ok("c0: с десятью ячейками клавиша 9 берёт девятую", player.inv.selected == 8, "в лапе ячейка %d" % player.inv.selected)
	await barrier("bar10")
	await barrier("barend")
	player.apply_hotbar_size(size0)
	player.inv.selected = mini(slot0, player.inv.hotbar_size - 1)
	await wait(0.2)


## Телефон: тап по плашке «Забрать» у своей горелки. Шов сценария снят — ввод идёт
## настоящими касаниями (Input.parse_input_event) через сенсорный слой.
func _touch_plate(cell: Vector2i) -> void:
	clear_input()
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("c0: сенсорное управление на месте", tc != null)
	if tc == null:
		return
	tc.set_enabled(true)
	ok("c0: горелка снова стоит (пришла с хоста)", await wait_until(func() -> bool:
		return World.machines.has(cell), WAIT))
	var hud: HUD = UI.hud
	var plate_ok: bool = await wait_until(func() -> bool:
		return hud.pickup_plate_at(hud.layout_screen_rect("hint").get_center()), WAIT)
	ok("c0: у своей горелки плашка «Забрать»", plate_ok, "«%s»" % hud._plate_text())
	var had: int = player.inv.count_of(IDs.I.BURNER)
	await _tap(3, hud.layout_screen_rect("hint").get_center())
	var got: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and player.inv.count_of(IDs.I.BURNER) == had + 1, WAIT)
	ok("c0: тап по плашке «Забрать» вернул горелку в рюкзак", got,
			"машина %s, горелок %d → %d" % [World.machines.has(cell), had, player.inv.count_of(IDs.I.BURNER)])


## Телефон: тап по сундуку — то же, что кнопка E (docs/kids-controls.md): что под пальцем,
## решает герой клиента, окно сундука присылает хост. Раньше тап только говорил «открой и вынь
## всё»; теперь о том, что забрать можно пустой, говорят плашка и заголовок окна.
func _touch_chest(cell: Vector2i) -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		return
	ok("c0: сундук на месте горелки (пришёл с хоста)", await wait_until(func() -> bool:
		return World.machines.get(cell) is Chest, WAIT))
	tc.build_mode = false
	player.inv.selected = empty_slot()
	if player.camera != null:
		player.camera.reset_smoothing()
		player.camera.force_update_scroll()
	await wait(0.3)
	UI.hud.notes = []
	var screen: Vector2 = get_viewport().get_canvas_transform() * World.cell_to_world(cell)
	ok("c0: сундук на экране, не под кнопками", not UI.hud.covers_screen(screen) and tc.control_at(screen) == "",
			str(screen))
	var chest: Chest = World.machines.get(cell) as Chest
	var taps0: int = tc.use_taps
	await _tap(2, screen)
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, WAIT)
	ok("c0: тап по сундуку с вещами открывает его (то же E: окно прислал хост)", opened and tc.use_taps == taps0 + 1,
			"окно %s, тапов-действий %d" % [str(UI.panel.visible), tc.use_taps - taps0])
	ok("c0: сундук на месте — тап его не снял", World.machines.get(cell) == chest)
	if UI.panel.visible:
		UI.panel.close()
	await wait(0.2)


func _tap(index: int, pos: Vector2) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	for pressed in [true, false]:
		e.pressed = pressed
		Input.parse_input_event(e.duplicate())
		await get_tree().physics_frame
		await get_tree().physics_frame
