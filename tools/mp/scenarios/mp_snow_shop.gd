extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_snow_shop: лавка курорта у кузнеца Снега по сети (#1328; ADR-020 § 6, «Лавки других
## краёв»; docs/ski.md, «Лавка курорта»).
##
## Как у лавок Города (mp_city_shop): рыбки — в профиле игрока, у клиента; рюкзак героя — у хоста.
## Клиент платит из своего кошелька и шлёт хосту InvOp.RENT; хост кладёт покупку герою, если тот
## в доме кузнеца Снега, — карты чужого дома у хоста нет, но вид дома и край он знает
## (HouseInterior.counters_of). Хост поднимает мир Снега и только потом пускает клиента.
##  * клиент входит к кузнецу и покупает шейпер: рыбки списаны из его кошелька, шейпер пришёл
##    в рюкзак от хоста, кошелёк хоста не тронут;
##  * клиент вышел на улицу и «покупает» оттуда: хост не выдаёт, рыбки вернулись, сказано почему.

const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "inside", "bought", "refused", "done"]
const WALLET: int = 9
const SMITH: int = 1
const KIND: String = "counter_snow"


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


func _counter(it: HouseInterior) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == KIND:
			return x
	return {}


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	make_biome(Biomes.SNOW, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	Game.day_number = 1
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var shop: VillageHouse = World.house_of(SMITH)
	if p0 == null or shop == null:
		ok("прокси клиента и дом кузнеца есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	var shaper: int = IDs.I.SHAPER
	var have0: int = p0.inv.count_of(shaper)
	var host_fish: int = Profile.read_fish()
	var door: Vector2 = shop.door_pos() + Vector2(0.0, 5.0)
	# Хост — в стороне от кузницы.
	player.global_position = surface_stand(World.world_to_cell(door).x + 24)
	player.vel = Vector2.ZERO
	ok("хост: у кузнеца Снега — лавка курорта", HouseInterior.counters_of(shop) == [KIND])
	ok("клиент у двери кузнеца", await teleport_proxy(p0, door, 6.0))
	await barrier("plan")

	# --- 1. Клиент вошёл к кузнецу и купил шейпер.
	await barrier("inside", -1, 40.0)
	ok("хост: герой клиента в доме — бит ввода дошёл", await wait_until(func() -> bool: return p0.net_inside, WAIT))
	await barrier("bought", -1, 40.0)
	ok("хост: шейпер в рюкзаке героя клиента, кошелёк хоста не тронут", await wait_until(func() -> bool:
		return p0.inv.count_of(shaper) == have0 + 1, WAIT) and Profile.read_fish() == host_fish,
			"шейперов %d → %d, рыбок хоста %d → %d" % [have0, p0.inv.count_of(shaper), host_fish, Profile.read_fish()])

	# --- 2. Клиент вышел и «покупает» с улицы: хост не выдаёт.
	await barrier("refused", -1, 40.0)
	ok("хост: с улицы шейпер не выдан", not p0.net_inside and p0.inv.count_of(shaper) == have0 + 1,
			"шейперов %d, в гостях %s" % [p0.inv.count_of(shaper), str(p0.net_inside)])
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
	ok("c%d: мир хоста получен — Снег" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.SNOW, World.biome)
	await barrier("in")
	await barrier("plan")
	var shop: VillageHouse = World.house_of(SMITH)
	if shop == null:
		ok("c%d: дом кузнеца есть и у клиента" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var shaper: int = IDs.I.SHAPER
	# Кошелёк клиента — свой: рыбки в его профиле.
	Game.fish_in_scenario = true
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(WALLET)

	# --- 1. Вошёл, дошёл до прилавка, купил.
	await wait(0.3)
	await _press_e()
	ok("c%d: E у двери — у кузнеца в гостях" % i, await wait_until(func() -> bool:
		return player.house == shop and shop.interior != null, WAIT))
	await barrier("inside", -1, 40.0)
	var it: HouseInterior = shop.interior
	var counter: Dictionary = _counter(it) if it != null else {}
	if counter.is_empty():
		ok("c%d: прилавок у кузнеца есть" % i, false)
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
	var deal: Array = CityShop.offer(KIND, Game.day_number)
	var want: String = CityShop.hint(KIND, Game.day_number)
	ok("c%d: у прилавка подсказка — «%s»" % [i, want], UI.hud.hint_text == want and int(deal[0]) == shaper,
			"«%s», ждали «%s»" % [UI.hud.hint_text, want])
	var have0: int = player.inv.count_of(shaper)
	await _press_e()
	ok("c%d: купил — рыбки списаны из своего кошелька, шейпер пришёл от хоста" % i, await wait_until(func() -> bool:
		return player.inv.count_of(shaper) == have0 + 1, WAIT) and Profile.read_fish() == WALLET - int(deal[2])
			and note_has("Куплено: шейпер за 4 рыбки"), "шейперов %d → %d, рыбок %d" % [have0, player.inv.count_of(shaper),
			Profile.read_fish()])
	await barrier("bought", -1, 40.0)

	# --- 2. Вышел и «покупает» с улицы: отказ хоста, рыбки назад.
	key = KEY_D if it.door_spawn().x > player.global_position.x else KEY_A
	hold(key)
	await wait_until(func() -> bool: return absf(player.global_position.x - it.door_spawn().x) < 4.0, 6.0)
	release(key)
	await wait(0.3)
	# Котик проскальзывает дальше двери; на сиде 2718 за ней — полка с книжкой, и E открывал её.
	# Как ребёнок: подходит шажками, пока подсказка не скажет «выйти».
	for _step in 12:
		if UI.hud.hint_text == Tr.s(HUD.HINT_HOUSE_OUT):
			break
		var back: int = KEY_D if it.door_spawn().x > player.global_position.x else KEY_A
		hold(back)
		await wait(0.04)
		release(back)
		await wait(0.2)
	await _press_e()
	ok("c%d: E у двери — на улице" % i, await wait_until(func() -> bool: return player.house == null, WAIT))
	await wait(0.5)
	var fish0: int = Profile.read_fish()
	player.shop_buy(KIND)
	ok("c%d: с улицы лавка не выдаёт — рыбки вернулись, сказано почему" % i, await wait_until(func() -> bool:
		return note_has("Лавка далеко"), WAIT) and Profile.read_fish() == fish0 and player.inv.count_of(shaper) == have0 + 1,
			"рыбок %d → %d, шейперов %d" % [fish0, Profile.read_fish(), player.inv.count_of(shaper)])
	await barrier("refused", -1, 40.0)
	Game.fish_in_scenario = false
	await barrier("done", -1, 40.0)
	finish()
