extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_press_answer: постройка отвечает тому, кто нажал E (MachineBase.answer, sound_here), и
## шкатулка теней отдаёт кристаллы тому, кто её подобрал (Threat.open_black_box). Нажатие клиента
## считает хост: раньше строку «Огонёк: зелёный луч» видел хозяин сервера, а игрок — ничего.
## Клиент играет по-английски: строка приходит ключом и переводится у него.

const WAIT: float = 8.0
## Постройка → начало её ответа (ключ каталога до первой подстановки).
const ASKS: Array = [
	["Ember", "Огонёк: %s луч"],   # i18n: нет — ключи каталога
	["Mirror", "Зеркало раздваивает луч: он идёт и прямо, и в сторону"],
	["Shutter", "Заслонка: %s"],
	["ColorGlass", "Цветное стекло: пропускает %s"],
	["Delay", "Задержка: %s"],
	["Blinker", "Мигалка: %s горит, %s нет"],
	["Burner", "Горелка: %s"],
	["Accumulator", "Накопитель: %s"],
	["Siren", "Сирене нужен луч."],
]
const STEP: int = 5


func client_args(_i: int) -> PackedStringArray:
	return PackedStringArray(["--lang=en"])


func _head(key: String) -> String:
	return key.get_slice("%", 0)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	Game.time_of_day = 0.3
	p0.invuln = 1.0e9
	var o := Vector2i(clampi(World.world_to_cell(World.spawn_point).x + 40, 30, World.W - 80), 10)
	for x in range(o.x - 3, o.x + ASKS.size() * STEP + 3):
		for y in range(o.y - 4, o.y + 1):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, o.y + 1, IDs.T.STONE)
	var cells: Array = []
	var stands: bool = true
	for i in ASKS.size():
		var c: Vector2i = o + Vector2i(i * STEP, 0)
		stands = MachineBase.place_machine(String(ASKS[i][0]), c) and stands
		cells.append([c.x, c.y])
	ok("постройки стоят: %d" % ASKS.size(), stands)
	share_put("cells", cells)
	await barrier("built")
	for i in ASKS.size():
		await teleport_proxy(p0, World.cell_to_world(o + Vector2i(i * STEP + 1, 0)) + Vector2(0.0, -3.0))
		await barrier("at%d" % i)
		await barrier("said%d" % i, -1, 30.0)
	var mine: PackedStringArray = PackedStringArray()
	for a in ASKS:
		if note_has(_head(String(a[1]))):
			mine.append(String(a[0]))
	ok("хосту ответы на чужие нажатия не показаны", mine.is_empty(), ", ".join(mine))
	var had: int = p0.inv.count_of(IDs.I.CRYSTAL)
	var own: int = player.inv.count_of(IDs.I.CRYSTAL)
	p0.inv.add(IDs.I.BLACK_BOX, 1)
	var want: int = had + Balance.BLACK_BOX_CRYSTALS
	var got: bool = await wait_until(func() -> bool: return p0.inv.count_of(IDs.I.CRYSTAL) == want, WAIT)
	ok("шкатулка клиента: кристаллы — ему, а не герою хоста",
			got and player.inv.count_of(IDs.I.CRYSTAL) == own, "%d → %d" % [had, p0.inv.count_of(IDs.I.CRYSTAL)])
	ok("о записке в общий журнал слышит и хост", note_has("Шкатулка: +"))
	await barrier("box", -1, 30.0)
	await barrier("done")
	share_clear(["cells"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("built")
	var cells: Array = share_get("cells")
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	for i in ASKS.size():
		await barrier("at%d" % i)
		var at: Vector2 = World.cell_to_world(Vector2i(int(cells[i][0]), int(cells[i][1])))
		await wait_until(func() -> bool: return World.machines.has(World.world_to_cell(at)), WAIT)
		aim(at)
		UI.net_events.clear()
		await wait(0.3)
		hold(KEY_E)
		await wait(0.15)
		release(KEY_E)
		var head: String = Tr.s(String(ASKS[i][1])).get_slice("%", 0)
		var heard: bool = await wait_until(func() -> bool: return _said(head) != "", WAIT)
		ok("c0: %s отвечает нажавшему по-английски: «%s»" % [ASKS[i][0], _said(head)],
				heard and not has_cyrillic(_said(head)), "ждали «%s…»" % head)
		if String(ASKS[i][0]) != "Siren":
			var clicked: bool = await wait_until(func() -> bool: return _clicks(at) > 0, 3.0)
			ok("c0: и щелчок слышно (%s)" % ASKS[i][0], clicked)
		await barrier("said%d" % i)
	var box: String = Tr.s("Шкатулка: +%d кристалла (%s). Записка: «%s»").get_slice("%", 0)
	var told: bool = await wait_until(func() -> bool: return _said(box) != "", WAIT)
	ok("c0: шкатулка — строка по-английски: «%s»" % _said(box), told and not has_cyrillic(_said(box)))
	var kept: String = "" if Tech.fragments.is_empty() else String(Tech.fragments.back())
	ok("c0: записка в журнале — целиком и по-английски", kept.contains(Tr.NOTE) and Lore.read(kept).length() > 10
			and not has_cyrillic(Lore.read(kept)) and _said(box).contains(Lore.read(kept)),
			"«%s», показано «%s»" % [Lore.read(kept), _said(box)])
	await barrier("box")
	clear_input()
	await barrier("done")
	finish()


func _clicks(at: Vector2) -> int:
	return events_near(NetCodec.Ev.SOUND, "sound", "power", at, 24.0) \
			+ events_near(NetCodec.Ev.SOUND, "sound", "place", at, 24.0)


func _said(head: String) -> String:
	for n in UI.hud.notes:
		if String(n.get("text", "")).begins_with(head):
			return String(n["text"])
	return ""
