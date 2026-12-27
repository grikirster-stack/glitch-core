extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_calm_workers (docs/workers.md, § 3; `Workers.dawn_guests`): мир без ниндзя по сети — как «Космосклон»,
## «Резиновый лес» и «Заводной двор» на сервере. Рассвет считает хост, а котик приходит к герою клиента:
##  * первый рассвет — рецепты хозяйства открылись у клиента, строку о котике прочёл он, а не только хост;
##  * у клиента стоит корзина — на рассвете котик остался у него: работник и строка — у клиента;
##  * у хоста своих мест нет — к нему никто не нанялся.
## В конце хост возвращает обычный мир.

const WAIT: float = 12.0
const BARS: Array[String] = ["open", "plan", "hired", "done"]
const PACK: Dictionary = {"format": "glitch-world/1", "id": "calm", "title": "Тихий мир", "rules": {"phantoms": false,
		"mobs": {"ninja": false, "worm": false, "birds": false, "giant": false}}}

var _said: PackedStringArray = []


func _init() -> void:
	auto_launch = false


func _hear(text: String, _color: Color) -> void:
	_said.append(Tr.shown(text))


func _heard(start: String) -> bool:
	return Array(_said).any(func(line) -> bool: return String(line).begins_with(start))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	share_clear(["basket"])
	var seed0: int = World.world_seed
	ok("хост: файл мира без ниндзя применён", WorldPack.apply_text(JSON.stringify(PACK)) == "")
	_make(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in", 1, 40.0)
	var p0: Player = hero_of(0)
	var spot: Vector2i = flat_cell()
	if p0 == null or spot.x < 0:
		ok("прокси клиента и ровная площадка есть", false)
	else:
		p0.invuln = 1.0e9
		_dawn()
		ok("хост: первый рассвет — корзина у героя клиента отмечена", p0.inv.has_seen(IDs.I.WORK_BASKET))
	await barrier("open", 1, 40.0)
	var basket: Workplace = null
	if p0 != null and spot.x >= 0:
		MachineBase.place_machine("Basket", spot)
		basket = World.machines.get(spot) as Workplace
		basket.stamp(p0)
		# О постройке дальше Net.AOI_HALF клиент узнает, когда подойдёт: ровное место бывает и дальше.
		ok("клиент у своей корзины", await teleport_proxy(p0, World.cell_to_world(spot + Vector2i(2, 0))))
		share_put("basket", [spot.x, spot.y])
	await barrier("plan", 1, 40.0)
	if basket != null:
		_dawn()
		ok("хост: на рассвете котик нанялся к герою клиента, к хосту — никто", basket.worker > 0 and basket.is_owner(p0)
				and Workers.count_of(p0) == 1 and Workers.count_of(player) == 0, "у клиента %d, у хоста %d" % [
				Workers.count_of(p0), Workers.count_of(player)])
	await barrier("hired", 1, 40.0)
	await barrier("done", 1, 40.0)
	await wait_exit([0], 20.0)
	share_clear(["basket"])
	if basket != null:
		basket.worker = 0
	Net.session["pack"] = ""
	WorldPack.clear()
	_make(seed0)
	ok("хост: обычный мир вернулся", not WorldPack.active())
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.002
	Game.advance_clock(0.004)
	Game.time_of_day = 0.3


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = Biomes.MEADOW
	World.generate(s)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	Game.notification.connect(_hear)
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен, ниндзя в этом мире нет" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and Workers.come_alone())
	var recipe: Dictionary = DB.find_recipe_for(IDs.I.FISH_PAIL)
	ok("c%d: рецепт копилки пока закрыт и ждёт рассвета" % i, not DB.recipe_unlocked(recipe, player)
			and " ".join(PackedStringArray(ItemNotes.where_lines(IDs.I.FISH_PAIL, player))).contains("на рассвете"))
	await barrier("in")
	ok("c%d: первый рассвет — рецепты хозяйства открылись" % i, await wait_until(func() -> bool:
		return DB.recipe_unlocked(recipe, player), WAIT))
	ok("c%d: о котике сказали ему" % i, await wait_until(func() -> bool: return _heard("Утром заглянул котик"), WAIT), " | ".join(_said))
	await barrier("open")
	await wait_until(func() -> bool: return share_get("basket") is Array, WAIT)
	var at = share_get("basket")
	var cell: Vector2i = Vector2i(int(at[0]), int(at[1])) if at is Array else Vector2i(-1, -1)
	ok("c%d: своя корзина стоит и ждёт работника" % i, await wait_until(func() -> bool:
		return World.machines.get(cell) is Workplace and (World.machines[cell] as Workplace).mine(player), WAIT))
	await barrier("plan")
	ok("c%d: утром у корзины свой работник" % i, await wait_until(func() -> bool:
		return World.machines.get(cell) is Workplace and (World.machines[cell] as Workplace).worker > 0, WAIT))
	ok("c%d: и строка о нём" % i, await wait_until(func() -> bool: return _heard("Утром пришёл котик"), WAIT), " | ".join(_said))
	await barrier("hired")
	await barrier("done")
	finish()
