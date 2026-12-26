extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_cauldron: котёл и мышиное зелье по сети (docs/adr/0029-cauldron.md).
##
## Варит хост: дары уходят из рюкзака героя клиента у хоста, а клиент видит котёл по хвосту
## его состояния. Срок мышки тоже считает хост: владельцу «ты мышка» приходит байтом формы
## пакета OWN, остальным — байтом формы строки игрока в STATE.
##
##  * клиент кладёт три дара — два из рецепта мира и один чужой: у хоста дары ушли из рюкзака
##    его героя, котёл сварил и насчитал два верных; клиент видел дары в котле и варку, ему
##    сказано «почти», его котёл помнит счёт;
##  * клиент кладёт три дара рецепта: зелье приходит в его рюкзак, ему сказано про рецепт, хосту
##    — что рецепт найден; котёл у клиента показывает рецепт края; край записан в книгу
##    рецептов клиента (личное событие «запись в альбом»), а не хоста; хроника мира помнит;
##  * клиент пьёт зелье: у хоста зелье ушло, прокси — мышка, тени её не видят, в строке
##    состояния стоит байт формы; клиент — мышка, ему сказано; его шаг хост принимает без поправок;
##  * хост сам становится мышкой: клиент видит мышкой его марионетку;
##  * книжка с рецептом (этап К4): карта дома строится у клиента, и у него старая книжка на
##    полке называет второй дар — рецепт и «котёл был в лапах» он знает без новых пакетов;
##  * срок у хоста вышел, пока клиент в лазе в одну клетку (этап К2): и у хоста, и у клиента
##    герой остаётся мышкой без срока, клиенту сказано выбраться; выбрался — вырос сам, хост
##    узнал об этом из его ввода (бит «малое тело»): прокси снова котик, поправок позиции нет.

const WAIT: float = 8.0
const LONG: float = 60.0
const BARS: Array[String] = ["placed", "missed", "found", "drunk", "host_mouse", "seen", "tight", "out", "done"]


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Дар кладовой этого мира, которого нет в рецепте.
func _stranger() -> int:
	for id in Cauldron.larder():
		if not Cauldron.world_recipe().has(id):
			return int(id)
	return IDs.I.NONE


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 100.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	Game.brew_state = 0
	_clear_book()
	var recipe: Array = Cauldron.world_recipe()
	var stranger: int = _stranger()
	# Ровное место у лагеря: герой клиента — в двух клетках от котла.
	var spot: Vector2i = flat_cell()
	if spot.x < 0:
		var sx: int = World.beacon_cell.x + 25
		spot = Vector2i(sx, World.surface[sx] - 1)
	var stand: Vector2 = Vector2(float(spot.x * World.TILE) + 8.0, float((spot.y + 1) * World.TILE) - 11.0)
	var pot_cell: Vector2i = Vector2i(spot.x + 2, spot.y)
	World.set_tile(pot_cell.x, pot_cell.y, IDs.T.AIR)
	ok("хост: котёл поставлен", MachineBase.place_machine("Cauldron", pot_cell), str(pot_cell))
	var pot: Cauldron = World.machines.get(pot_cell) as Cauldron
	if pot == null:
		await _skip(BARS)
		finish()
		return
	player.global_position = surface_stand(spot.x - 12)
	player.vel = Vector2.ZERO
	await wait(0.8)
	ok("герой клиента у котла", await teleport_proxy(p0, stand, 6.0))
	# Хотбар героя клиента — только дары: по два первых дара рецепта, третий и один чужой.
	for k in p0.inv.hotbar_size:
		var st: ItemStack = p0.inv.slots[k]
		if not st.is_empty():
			p0.inv.remove_at(k, st.count)
	p0.inv.add(int(recipe[0]), 2)
	p0.inv.add(int(recipe[1]), 2)
	p0.inv.add(int(recipe[2]), 1)
	p0.inv.add(stranger, 1)
	# Котёл «был в лапах» героя клиента: список увиденного уходит клиенту с рюкзаком — книжка с
	# рецептом откроется и у него.
	p0.inv.mark_seen(IDs.I.CAULDRON)
	p0.hp = p0.max_hp()
	p0.invuln = 1.0e9
	share_put("pot", [pot_cell.x, pot_cell.y])
	UI.hud.clear_notes()
	await barrier("placed")

	# --- 1. Два верных дара из трёх.
	await barrier("missed", -1, LONG)
	ok("хост: котёл сварил и насчитал два верных дара; дары ушли из рюкзака героя клиента",
			pot.brews == 1 and pot.last_hits == 2 and pot.potions == 0 and not pot.brewing
			and p0.inv.count_of(int(recipe[0])) == 1 and p0.inv.count_of(int(recipe[1])) == 1
			and p0.inv.count_of(stranger) == 0 and (Game.brew_state & Game.BREW_KNOWN) == 0,
			"варок %d, верных %d, %s" % [pot.brews, pot.last_hits, str(pot.last)])

	# --- 2. Рецепт мира.
	await barrier("found", -1, LONG)
	ok("хост: рецепт найден — зелье в рюкзаке героя клиента, мир рецепт запомнил",
			pot.potions == 1 and p0.inv.count_of(IDs.I.MOUSE_POTION) == 1 and (Game.brew_state & Game.BREW_KNOWN) != 0,
			"зелий %d" % p0.inv.count_of(IDs.I.MOUSE_POTION))
	ok("хост: его герою сказано, что рецепт края найден", note_has("Секретный рецепт края найден")
			and note_has("любой котёл"), _notes())
	ok("хост: варил клиент — в книгу хоста край не попал; хроника мира помнит находку", not RecipeAlbum.has(World.biome)
			and _chronicle_has("brew"))

	# --- 3. Клиент пьёт зелье и бежит.
	var corr0: int = int(np()._st[p0.peer_id]["corr_n"])
	var x0: float = p0.global_position.x
	await barrier("drunk", -1, LONG)
	ok("хост: клиент выпил — зелье из рюкзака его героя ушло, прокси — мышка, тени её не видят",
			p0.is_mouse() and p0.unseen() and p0.inv.count_of(IDs.I.MOUSE_POTION) == 0 and p0.mouse_turns == 1,
			"мышка %s, зелий %d" % [p0.is_mouse(), p0.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("хост: в строке состояния героя клиента и в его пакете OWN стоит байт формы «мышка»",
			int(p0.net_state_row(0)["form"]) == Player.FORM_MOUSE and int(p0.net_own(0, 0, false)["form"]) == Player.FORM_MOUSE)
	ok("хост: шаг мышки принят — прокси ушёл вместе с клиентом, ни одной поправки позиции",
			absf(p0.global_position.x - x0) > 40.0 and int(np()._st[p0.peer_id]["corr_n"]) == corr0,
			"сдвиг %.0f px, поправок %d" % [p0.global_position.x - x0, int(np()._st[p0.peer_id]["corr_n"]) - corr0])

	# --- 4. Хост сам мышка: клиент видит это по его марионетке.
	player.mouse_begin()
	await barrier("host_mouse")
	await barrier("seen", -1, LONG)

	# --- 5. Срок вышел в лазе (этап К2). Лаз — каменный потолок над четырьмя клетками правее
	# котла: проход высотой в клетку. Мышка клиента — в его середине.
	for x in range(spot.x + 4, spot.x + 8):
		World.set_tile(x, spot.y - 1, IDs.T.STONE)
	var in_hole: Vector2 = Vector2(float((spot.x + 6) * World.TILE) + 8.0,
			float((spot.y + 1) * World.TILE) - Player.MOUSE_SIZE.y * 0.5 - 0.5)
	ok("хост: мышка клиента — в лазе, котику там тесно", await teleport_proxy(p0, in_hole, 6.0) and p0.is_mouse()
			and p0.body == Player.MOUSE_SIZE and not p0.cat_fits())
	await wait(0.5)
	var corr1: int = int(np()._st[p0.peer_id]["corr_n"])
	p0.mouse_t = 0.2
	ok("хост: срок вышел в лазе — прокси остаётся мышкой без срока, тени её уже видят", await wait_until(func() -> bool:
		return p0.mouse_tight, WAIT) and p0.is_mouse() and not p0.unseen()
			and int(p0.net_state_row(0)["form"]) == Player.FORM_TIGHT and int(p0.net_own(0, 0, false)["form"]) == Player.FORM_TIGHT)
	await barrier("tight", -1, LONG)
	ok("хост: пока клиент в лазе, прокси не растёт", p0.mouse_tight and p0.body == Player.MOUSE_SIZE)
	await barrier("out", -1, LONG)
	ok("хост: клиент выбрался и вырос — прокси снова котик, не в камне", await wait_until(func() -> bool:
		return not p0.is_mouse(), WAIT) and p0.body == Player.SIZE and not World.rect_solid_hero(Player.box_of(p0)))
	ok("хост: ни одной поправки позиции — ни в лазе, ни на выходе", int(np()._st[p0.peer_id]["corr_n"]) == corr1,
			"поправок %d" % (int(np()._st[p0.peer_id]["corr_n"]) - corr1))
	for x in range(spot.x + 4, spot.x + 8):
		World.set_tile(x, spot.y - 1, IDs.T.AIR)
	await barrier("done")
	player.mouse_reset()
	share_clear(["pot"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	var recipe: Array = Cauldron.world_recipe()
	var stranger: int = _stranger()
	_clear_book()
	var at = share_get("pot")
	var pot_cell: Vector2i = Vector2i(int(at[0]), int(at[1])) if at is Array else Vector2i(-1, -1)
	ok("c%d: котёл пришёл с хоста" % i, await wait_until(func() -> bool: return World.machines.get(pot_cell) is Cauldron, WAIT))
	var pot: Cauldron = World.machines.get(pot_cell) as Cauldron
	ok("c%d: дары от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(int(recipe[0])) == 2 and player.inv.count_of(stranger) == 1, WAIT)
			and slot_of(stranger) >= 0 and slot_of(stranger) < player.inv.hotbar_size)
	if pot == null:
		await _skip(BARS.slice(1))
		finish()
		return

	# --- 1. Два дара рецепта и чужой.
	UI.hud.clear_notes()
	ok("c%d: первый дар в котле виден клиенту" % i, await _put(int(recipe[0]), pot) and pot.pot == [int(recipe[0])], str(pot.pot))
	ok("c%d: второй — тоже" % i, await _put(int(recipe[1]), pot) and pot.pot.size() == 2, str(pot.pot))
	await _put(stranger, pot)
	ok("c%d: третий дар — котёл у клиента варит" % i, await wait_until(func() -> bool: return pot.brewing, WAIT)
			and pot.pot.size() == Brew.PARTS, "в котле %s" % str(pot.pot))
	ok("c%d: ему сказано, что котёл закипел" % i, await wait_until(func() -> bool: return note_has("Котёл закипел"), WAIT), _notes())
	ok("c%d: варка кончилась: котёл помнит счёт — два верных из трёх, над ним облачко" % i, await wait_until(func() -> bool:
		return not pot.brewing and pot.last_hits == 2, Balance.BREW_TIME + WAIT) and pot._puff > 0.0 and pot.pot.is_empty()
			and pot.last == [int(recipe[0]), int(recipe[1]), stranger], "верных %d, было %s" % [pot.last_hits, str(pot.last)])
	ok("c%d: и сказано «почти»" % i, await wait_until(func() -> bool: return note_has("верных два"), WAIT), _notes())
	ok("c%d: рецепт ещё не найден — котёл его не показывает" % i, not pot.known() and pot.logic_hint().contains("верных 2 из 3"), pot.logic_hint())
	# Книжка с рецептом (этап К4): карта дома — у клиента, читает он сам.
	var book: String = ""
	var book_house: VillageHouse = Cauldron.book_house()
	if book_house != null and await wait_until(func() -> bool: return player.inv.has_seen(IDs.I.CAULDRON), WAIT):
		var it: HouseInterior = book_house.open_interior()
		for x in it.items:
			if String(x["kind"]) == "shelf":
				book = it.interact(x, player)
		book_house.close_interior()
	ok("c%d: старая книжка на полке называет второй дар рецепта" % i, book.contains(Cauldron.names([int(recipe[1])]))
			and book.contains("Мышиное зелье"), book)
	await barrier("missed", -1, LONG)

	# --- 2. Три дара рецепта.
	UI.hud.clear_notes()
	for id in [recipe[2], recipe[0], recipe[1]]:
		await _put(int(id), pot)
	ok("c%d: три дара рецепта — котёл варит" % i, await wait_until(func() -> bool: return pot.brewing, WAIT))
	ok("c%d: зелье пришло в рюкзак" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MOUSE_POTION) == 1, Balance.BREW_TIME + WAIT), "зелий %d" % player.inv.count_of(IDs.I.MOUSE_POTION))
	ok("c%d: ему сказано, что секретный рецепт края найден" % i, await wait_until(func() -> bool:
		return note_has("Секретный рецепт края найден"), WAIT), _notes())
	ok("c%d: котёл у клиента показывает рецепт края" % i, await wait_until(func() -> bool: return pot.known(), WAIT)
			and pot.logic_hint().contains("Рецепт: %s" % Cauldron.names(recipe)), pot.logic_hint())
	ok("c%d: край записан в его книгу рецептов — в профиле клиента, и ему об этом сказано" % i, await wait_until(func() -> bool:
		return RecipeAlbum.has(World.biome), WAIT) and RecipeAlbum.count() == 1 and note_has("В книге рецептов новый край"), _notes())
	await barrier("found", -1, LONG)

	# --- 3. Выпить и побежать.
	var slot: int = slot_of(IDs.I.MOUSE_POTION)
	if slot < 0 or slot >= player.inv.hotbar_size:
		ok("c%d: зелье лежит в хотбаре" % i, false, "ячейка %d" % slot)
		await _skip(BARS.slice(3))
		finish()
		return
	player.inv.selected = slot
	UI.hud.clear_notes()
	await wait(0.3)
	aim(player.global_position + Vector2(-200.0, -80.0))
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("c%d: выпил — хост сделал героя мышкой, зелье потрачено" % i, await wait_until(func() -> bool:
		return player.is_mouse() and player.inv.count_of(IDs.I.MOUSE_POTION) == 0, WAIT),
			"мышка %s, зелий %d" % [player.is_mouse(), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("c%d: ему сказано, что он мышка" % i, await wait_until(func() -> bool: return note_has("Ты мышка"), WAIT), _notes())
	var epoch0: int = player.net_epoch
	var ran: float = 0.0
	for key: int in [KEY_A, KEY_D]:   # слева бывает бугор вплотную (сид 7) — тогда направо
		var x0: float = player.global_position.x
		hold(key)
		await wait(0.9)
		release(key)
		await wait(0.5)
		ran = maxf(ran, absf(player.global_position.x - x0))
		if ran > 60.0:
			break
	ok("c%d: мышка бежит, хост её не вернул" % i, ran > 60.0 and player.net_epoch == epoch0 and player.is_mouse(),
			"сдвиг %.0f px" % ran)
	await barrier("drunk", -1, LONG)

	# --- 4. Хост — мышка: видно по его марионетке.
	await barrier("host_mouse")
	var host_hero: Player = np().heroes.get(1) as Player
	ok("c%d: марионетка хоста — мышка" % i, host_hero != null and await wait_until(func() -> bool: return host_hero.is_mouse(), WAIT))
	UI.hud.clear_notes()
	await barrier("seen", -1, LONG)

	# --- 5. Срок вышел у хоста, а герой в лазе.
	ok("c%d: срок у хоста вышел в лазе — герой остаётся мышкой и ждёт простора" % i, await wait_until(func() -> bool:
		return player.mouse_tight, LONG) and player.is_mouse() and player.body == Player.MOUSE_SIZE and not player.cat_fits(),
			"мышка %s, тесно %s" % [player.is_mouse(), player.mouse_tight])
	ok("c%d: ему сказано выбраться на простор" % i, await wait_until(func() -> bool: return note_has("тесно"), WAIT)
			and not note_has("снова котик"), _notes())
	await barrier("tight", -1, LONG)
	var epoch1: int = player.net_epoch
	hold(KEY_A)
	var grown: bool = await wait_until(func() -> bool: return not player.is_mouse(), 6.0)
	release(KEY_A)
	await wait(0.5)
	ok("c%d: выбрался из лаза — снова котик, и ему об этом сказано" % i, grown and player.body == Player.SIZE
			and note_has("снова котик") and not World.rect_solid_hero(Player.box_of(player)), _notes())
	ok("c%d: хост его не вернул" % i, player.net_epoch == epoch1)
	await barrier("out", -1, LONG)
	await barrier("done")
	finish()


## Дар id из хотбара — в котёл: выбрать, навести, E. Ждёт, пока хост его принял.
func _put(id: int, pot: Cauldron) -> bool:
	var slot: int = slot_of(id)
	if slot < 0 or slot >= player.inv.hotbar_size:
		return false
	var before: int = pot.pot.size()
	player.inv.selected = slot
	aim(pot.global_position)
	await wait(0.3)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	return await wait_until(func() -> bool: return pot.pot.size() == before + 1 or pot.brewing, WAIT)


## Стереть книгу рецептов в профиле этого процесса: прогон начинает с пустой.
func _clear_book() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(RecipeAlbum.SECTION):
		cfg.erase_section(RecipeAlbum.SECTION)
		Profile.store(cfg, path)
	RecipeAlbum.forget()


## Есть ли в хронике мира событие вида kind.
func _chronicle_has(kind: String) -> bool:
	for rec in Chronicle.list:
		for e in (rec as Dictionary).get("ev", []):
			if String(e[0]) == kind:
				return true
	return false


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
