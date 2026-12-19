extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_brew_import: привезённые дары по сети (Т1 эпика #1516, #908; docs/adr/0029-cauldron.md, § 23).
##
## Книга рецептов клиента живёт в его профиле; хост узнаёт её из приветствия (поле book). Клиент
## входит с краем в книге (флаг --book), и котёл у хоста варит ему зелье того края из привезённых
## даров:
##  * хост: книга героя клиента — та, что пришла в приветствии;
##  * клиент кладёт дар края, которого нет в книге, — котёл не берёт, клиенту сказано почему;
##  * клиент кладёт дары рецепта края из книги: привезённый дар виден в котле и у клиента (номер
##    дара в записи сети — за кладовой края), котёл варит, зелье того края приходит в рюкзак,
##    сказано, что рецепт — из книги; у хоста мир рецепт своего края не узнал, книга героя прежняя.

const WAIT: float = 8.0
const LONG: float = 60.0


## Край для книги клиента: в его рецепте есть дар, которого нет в кладовой этого мира. Хост и
## клиент считают его одинаково — по сиду вселенной и краю.
static func pick_land() -> String:
	var own: Array = Cauldron.larder()
	for b in Biomes.ORDER:
		if String(b) == World.biome:
			continue
		for id in Cauldron.land_recipe(String(b)):
			if not own.has(int(id)):
				return String(b)
	return ""


## Дар края, которого в книге нет: не из кладовой этого мира и не из кладовой края книги.
static func stranger_of(land: String) -> int:
	var own: Array = Cauldron.larder()
	for id in Brew.all_gifts():
		if not own.has(int(id)) and not Brew.larder(land).has(int(id)) and not Brew.lands_with(int(id)).is_empty():
			return int(id)
	return IDs.I.NONE


func client_args(i: int) -> PackedStringArray:
	var a: PackedStringArray = super(i)
	a.append("--book=%d" % RecipeAlbum.bit(pick_land()))
	return a


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var land: String = pick_land()
	var stranger: int = stranger_of(land)
	if p0 == null or land == "" or stranger == IDs.I.NONE:
		ok("прокси клиента, край для книги и дар не из книги", false, "%s %d" % [land, stranger])
		await barrier("placed")
		await barrier("brewed", -1, LONG)
		finish()
		return
	var brew0: int = Game.brew_state
	Game.brew_state = 0
	var recipe: Array = Cauldron.land_recipe(land)
	ok("хост: книга героя клиента — из приветствия", p0.recipe_book() == RecipeAlbum.bit(land),
			"книга %d, ждали %d (%s)" % [p0.recipe_book(), RecipeAlbum.bit(land), land])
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
	ok("герой клиента у котла", await teleport_proxy(p0, stand, 6.0))
	# Хотбар героя клиента: дары рецепта края из книги и дар края, которого в книге нет.
	for k in p0.inv.hotbar_size:
		var st: ItemStack = p0.inv.slots[k]
		if not st.is_empty():
			p0.inv.remove_at(k, st.count)
	for id in recipe:
		p0.inv.add(int(id), 1)
	p0.inv.add(stranger, 1)
	p0.hp = p0.max_hp()
	p0.invuln = 1.0e9
	share_put("brew", {"cell": [pot_cell.x, pot_cell.y], "land": land, "recipe": recipe, "stranger": stranger})
	await barrier("placed")
	await barrier("brewed", -1, LONG)
	var potion: int = Brew.potion_of(land)
	ok("хост: зелье края из книги — в рюкзаке героя клиента; дары рецепта ушли, дар не из книги остался",
			pot != null and pot.potions == 1 and p0.inv.count_of(potion) == 1 and p0.inv.count_of(stranger) == 1
			and p0.inv.count_of(int(recipe[0])) == 0, "зелий %d" % p0.inv.count_of(potion))
	ok("хост: ввоз рецепт не открывает — мир рецепт своего края не узнал, книга героя прежняя",
			(Game.brew_state & Game.BREW_KNOWN) == 0 and p0.recipe_book() == RecipeAlbum.bit(land))
	Game.brew_state = brew0
	share_clear(["brew"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	var plan = share_get("brew")
	if not (plan is Dictionary):
		ok("c%d: план от хоста" % i, false)
		await barrier("brewed", -1, LONG)
		finish()
		return
	var cell: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	var land: String = String(plan["land"])
	var recipe: Array = plan["recipe"]
	var stranger: int = int(plan["stranger"])
	ok("c%d: котёл пришёл с хоста" % i, await wait_until(func() -> bool: return World.machines.get(cell) is Cauldron, WAIT))
	var pot: Cauldron = World.machines.get(cell) as Cauldron
	ok("c%d: дары от хоста — в хотбаре" % i, await wait_until(func() -> bool:
		return player.inv.count_of(stranger) == 1 and player.inv.count_of(int(recipe[0])) == 1, WAIT))
	if pot == null:
		await barrier("brewed", -1, LONG)
		finish()
		return
	# Дар края, которого нет в книге: котёл не берёт.
	UI.hud.clear_notes()
	await _press(stranger, pot)
	ok("c%d: дар края, которого нет в книге, котёл не берёт — сказано почему" % i, await wait_until(func() -> bool:
		return note_has("Это дар другого края"), WAIT) and pot.pot.is_empty() and player.inv.count_of(stranger) == 1, _notes())
	# Дары рецепта края из книги: привезённый — первым, он виден и у клиента.
	var brought: int = IDs.I.NONE
	for id in recipe:
		if not Cauldron.larder().has(int(id)):
			brought = int(id)
	var order: Array = [brought]
	for id in recipe:
		if int(id) != brought:
			order.append(int(id))
	UI.hud.clear_notes()
	ok("c%d: привезённый дар в котле виден и клиенту" % i, await _put(brought, pot) and pot.pot == [brought], str(pot.pot))
	for id in order.slice(1):
		await _put(int(id), pot)
	ok("c%d: три дара рецепта края из книги — котёл варит" % i, await wait_until(func() -> bool: return pot.brewing, WAIT))
	var potion: int = Brew.potion_of(land)
	ok("c%d: зелье того края пришло в рюкзак" % i, await wait_until(func() -> bool:
		return player.inv.count_of(potion) == 1, Balance.BREW_TIME + WAIT), "зелий %d" % player.inv.count_of(potion))
	ok("c%d: сказано, что рецепт — из книги рецептов" % i, await wait_until(func() -> bool:
		return note_has("Это рецепт края"), WAIT), _notes())
	await barrier("brewed", -1, LONG)
	finish()


## Нажать E с даром id в лапе у котла.
func _press(id: int, pot: Cauldron) -> void:
	var slot: int = slot_of(id)
	if slot < 0 or slot >= player.inv.hotbar_size:
		return
	player.inv.selected = slot
	aim(pot.global_position)
	await wait(0.3)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.3)


## Дар id из хотбара — в котёл: выбрать, навести, E. Ждёт, пока хост его принял.
func _put(id: int, pot: Cauldron) -> bool:
	var before: int = pot.pot.size()
	await _press(id, pot)
	return await wait_until(func() -> bool: return pot.pot.size() == before + 1 or pot.brewing, WAIT)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
