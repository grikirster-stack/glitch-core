extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_city_shop: лавка Города котиков по сети (#964, docs/city.md, «Лавки»).
##
## Рыбки живут в профиле игрока — у клиента; рюкзак героя — у хоста. Клиент платит из своего
## кошелька и шлёт хосту команду «вещь за рыбки» (InvOp.RENT, как прокат курорта); хост кладёт
## покупку в рюкзак его героя, а если герой не в лавке — отказывает, и рыбки возвращаются.
##
## Хост поднимает мир Города и только потом пускает клиента. Проверки:
##  * клиент входит в зелёную лавку и покупает шишку: у него стало на две рыбки меньше, шишка
##    пришла в рюкзак от хоста; кошелёк хоста не тронут;
##  * клиент вышел на улицу и «покупает» оттуда: хост не выдаёт, рыбки вернулись, сказано почему.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "inside", "bought", "refused", "done"]
const WALLET: int = 7


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


## Зелёная лавка, ближняя к площади (у хоста и клиента — одна и та же: мир по одному сиду).
func _green() -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in World.village_houses:
		var vh: VillageHouse = h
		if vh.trade() != "green":
			continue
		var d: float = absf(vh.floor_left.x + vh.wall_w() * 0.5 - float(World.W / 2 * World.TILE))
		if d < best_d:
			best_d = d
			best = vh
	return best


func _counter(it: HouseInterior) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == "counter_green":
			return x
	return {}


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.CITY, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var shop: VillageHouse = _green()
	if p0 == null or shop == null:
		ok("прокси клиента и зелёная лавка есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var cone: int = IDs.I.SEED_SPRUCE
	var have0: int = p0.inv.count_of(cone)
	var host_fish: int = Profile.read_fish()
	var door: Vector2 = shop.door_pos() + Vector2(0.0, 5.0)
	# Хост — в стороне от лавки.
	player.global_position = surface_stand(World.world_to_cell(door).x + 24)
	player.vel = Vector2.ZERO
	ok("клиент у двери зелёной лавки", await teleport_proxy(p0, door, 6.0))
	await barrier("plan")

	# --- 1. Клиент вошёл в лавку и купил шишку.
	await barrier("inside", -1, 40.0)
	ok("хост: герой клиента в лавке — бит ввода дошёл", await wait_until(func() -> bool: return p0.net_inside, WAIT))
	await barrier("bought", -1, 40.0)
	ok("хост: шишка в рюкзаке героя клиента, кошелёк хоста не тронут", await wait_until(func() -> bool:
		return p0.inv.count_of(cone) == have0 + 1, WAIT) and Profile.read_fish() == host_fish,
			"шишек %d → %d, рыбок хоста %d → %d" % [have0, p0.inv.count_of(cone), host_fish, Profile.read_fish()])

	# --- 2. Клиент вышел и «покупает» с улицы: хост не выдаёт.
	await barrier("refused", -1, 40.0)
	ok("хост: с улицы шишка не выдана", not p0.net_inside and p0.inv.count_of(cone) == have0 + 1,
			"шишек %d, в гостях %s" % [p0.inv.count_of(cone), str(p0.net_inside)])
	await barrier("done", -1, 40.0)
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт Мурград.
func _home(seed0: int) -> void:
	Net.session["biome"] = Biomes.MEADOW
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — Город котиков" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.CITY, World.biome)
	await barrier("in")
	await barrier("plan")
	var shop: VillageHouse = _green()
	if shop == null:
		ok("c%d: зелёная лавка есть и у клиента" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var cone: int = IDs.I.SEED_SPRUCE
	# Кошелёк клиента — свой: рыбки в его профиле.
	Game.fish_in_scenario = true
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(WALLET)

	# --- 1. Вошёл, дошёл до прилавка, купил.
	await wait(0.3)
	await _press_e()
	ok("c%d: E у двери — в зелёной лавке" % i, await wait_until(func() -> bool:
		return player.house == shop and shop.interior != null, WAIT))
	await barrier("inside", -1, 40.0)
	var it: HouseInterior = shop.interior
	var counter: Dictionary = _counter(it) if it != null else {}
	if counter.is_empty():
		ok("c%d: прилавок в лавке есть" % i, false)
		await _skip(BARS.slice(2))
		finish()
		return
	# До прилавка — шагом: скачок по карте дома хост принял бы за подделку и вернул бы к двери.
	var goal: float = it.item_pos(counter).x
	var key: int = KEY_D if goal > player.global_position.x else KEY_A
	hold(key)
	await wait_until(func() -> bool: return absf(player.global_position.x - goal) < 5.0, 6.0)
	release(key)
	await wait(0.4)
	var deal: Array = CityShop.offer("counter_green", Game.day_number)
	var want: String = "[E] — купить: %s за %s" % [CityShop.ware_text(int(deal[0]), int(deal[1])),
			CityShop.price_text(int(deal[2]))]
	ok("c%d: у прилавка подсказка — товар дня и цена" % i, UI.hud.hint_text == want and int(deal[0]) == cone,
			"«%s», ждали «%s»" % [UI.hud.hint_text, want])
	var have0: int = player.inv.count_of(cone)
	await _press_e()
	ok("c%d: купил — рыбки списаны из своего кошелька, шишка пришла от хоста" % i, await wait_until(func() -> bool:
		return player.inv.count_of(cone) == have0 + 1, WAIT) and Profile.read_fish() == WALLET - int(deal[2])
			and note_has("Куплено: шишка за 2 рыбки"), "шишек %d → %d, рыбок %d" % [have0, player.inv.count_of(cone),
			Profile.read_fish()])
	await barrier("bought", -1, 40.0)

	# --- 2. Вышел и «покупает» с улицы: отказ хоста, рыбки назад.
	key = KEY_D if it.door_spawn().x > player.global_position.x else KEY_A
	hold(key)
	await wait_until(func() -> bool: return absf(player.global_position.x - it.door_spawn().x) < 4.0, 6.0)
	release(key)
	await wait(0.3)
	await _press_e()
	ok("c%d: E у двери — на улице" % i, await wait_until(func() -> bool: return player.house == null, WAIT))
	await wait(0.5)
	var fish0: int = Profile.read_fish()
	player.shop_buy("counter_green")
	ok("c%d: с улицы лавка не выдаёт — рыбки вернулись, сказано почему" % i, await wait_until(func() -> bool:
		return note_has("Лавка далеко"), WAIT) and Profile.read_fish() == fish0 and player.inv.count_of(cone) == have0 + 1,
			"рыбок %d → %d, шишек %d" % [fish0, Profile.read_fish(), player.inv.count_of(cone)])
	await barrier("refused", -1, 40.0)
	Game.fish_in_scenario = false
	await barrier("done", -1, 40.0)
	finish()
