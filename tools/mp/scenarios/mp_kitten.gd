extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_kitten: котёнок на крыше по сети (docs/adr/0027-roof-kitten.md).
##
## Всё считает хост: когда малыш появился, у кого он на спине и донесли ли. Клиенту малыш
## приходит строкой моба (Msg.MOBS) — вид CatMob.Kind.KITTEN, в флагах хозяин и что малыш
## делает; новых команд нет: взять и донести — это оказаться рядом. Жители в сеть не идут: у
## клиента своя Бабушка Мурлыка, и слова она говорит сама — по марионетке малыша.
##
##  * хост сажает малыша Бабушки Мурлыки на её крышу: клиент видит марионетку там же, малыш
##    зовёт на помощь; герой клиента у хозяйки — она просит снять малыша;
##  * герой клиента на крыше рядом с малышом: у хоста малыш на спине его прокси, у клиента
##    марионетка едет на его герое, ему сказано, куда нести;
##  * герой клиента у хозяйки: хост засчитал — счёт вырос, событие разыграно, вещей и рыбок у
##    героя клиента столько же; клиенту сказано «дома», его Бабушка благодарит;
##  * малыш убегает в дом: марионетка у клиента пропадает.

const WAIT: float = 10.0
const BARS: Array[String] = ["placed", "ready", "spawned", "seen", "up", "picked", "carried", "home", "thanked", "gone", "done"]
## Герой клиента ждёт у хозяйки в стольких px левее её места: она его видит, а «донёс» ещё нет.
const ASIDE: float = 70.0


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _bag_total(p: Player) -> int:
	var n: int = 0
	for s in p.inv.slots:
		if not s.is_empty():
			n += s.count
	return n


## Марионетка малыша сидит на месте at и зовёт на помощь.
func _sits(k: Kitten, at: Vector2) -> bool:
	return is_instance_valid(k) and k.state == Kitten.St.STUCK and k.global_position.distance_to(at) < 2.0


## Малыш едет на спине героя hero.
func _rides(k: Kitten, hero: Player) -> bool:
	return is_instance_valid(k) and k.state == Kitten.St.CARRIED and k.carrier == hero \
			and k.global_position.distance_to(Kitten.ride_point(hero)) < 1.0


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var owner: int = Village.ELDER
	var p0: Player = hero_of(0)
	var house: VillageHouse = World.house_of(owner)
	var cat: VillageCat = World.village_npcs[owner] as VillageCat if World.village_npcs.size() > owner else null
	if p0 == null or house == null or cat == null:
		ok("прокси клиента, дом Бабушки Мурлыки и она сама есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Game.kittens_saved = 0
	Game.kitten_key = ""
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	ok("клиент у хозяйки", await teleport_proxy(p0, cat.home + Vector2(-ASIDE, 0.0), 6.0))
	await barrier("placed")
	# Малыш лезет на крышу, когда клиент уже смотрит: герой клиента рядом — ему сказано сразу.
	await barrier("ready", -1, 40.0)
	var k: Kitten = Game.spawn_kitten(owner)
	ok("хост: малыш Бабушки Мурлыки сидит на её крыше", k != null and k.state == Kitten.St.STUCK and not k.net_puppet)
	if k == null:
		share_put("kitten", {})
		await _skip(BARS.slice(2))
		finish()
		return
	var spot: Vector2 = k.global_position
	share_put("kitten", {"spot": spot})
	await barrier("spawned")

	# --- 1. Клиент видит малыша на крыше и слышит просьбу хозяйки.
	await barrier("seen", -1, 40.0)
	ok("хост: пока герой клиента внизу, малыш сидит", k.state == Kitten.St.STUCK and Game.kittens_saved == 0)

	# --- 2. Герой клиента — на крыше рядом с малышом (клиент держит «вверх»: встанет на уступ).
	await barrier("up", -1, 40.0)
	var bag0: int = _bag_total(p0)
	var feet: float = spot.y + Kitten.BODY.y * 0.5
	var x: float = spot.x - 8.0
	var ledge: float = World.ledge_near(feet, x, Player.SIZE.x * 0.5, 30.0)
	if ledge == INF:
		x = spot.x
		ledge = feet
	await teleport_proxy(p0, Vector2(x, ledge - Player.SIZE.y * 0.5 - 0.5), 6.0)
	ok("хост: герой клиента дошёл до малыша — малыш на спине его героя",
			await wait_until(func() -> bool: return k.state == Kitten.St.CARRIED, WAIT) and k.carrier == p0,
			"что делает %d, герой %s, малыш %s" % [k.state, str(p0.global_position), str(k.global_position)])
	await barrier("picked")
	await barrier("carried", -1, 40.0)
	ok("хост: малыш едет на герое клиента и ещё не дома", k.state == Kitten.St.CARRIED
			and k.global_position.distance_to(Kitten.ride_point(p0)) < 1.0 and Game.kittens_saved == 0)

	# --- 3. Герой клиента — у хозяйки: донёс.
	await teleport_proxy(p0, cat.home + Vector2(-20.0, 0.0), 6.0)
	ok("хост: донёс до места хозяйки — малыш дома, счёт вырос, событие смены разыграно",
			await wait_until(func() -> bool: return k.state == Kitten.St.HOME, WAIT) and Game.kittens_saved == 1
			and Game.kitten_key == Game.kitten_event_key(), "что делает %d, счёт %d" % [k.state, Game.kittens_saved])
	ok("хост: наград нет — вещей у героя клиента столько же", _bag_total(p0) == bag0, "%d → %d" % [bag0, _bag_total(p0)])
	await barrier("home")
	await barrier("thanked", -1, 40.0)

	# --- 4. Малыш убегает в дом.
	ok("хост: малыш убежал в дом", await wait_until(func() -> bool: return Kitten.of_owner(owner) == null, Balance.KITTEN_BYE + 3.0))
	await barrier("gone")
	await barrier("done", -1, 40.0)
	Game.kittens_saved = 0
	Game.kitten_key = ""
	share_clear(["kitten"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("placed")
	var owner: int = Village.ELDER
	var cat: VillageCat = World.village_npcs[owner] as VillageCat if World.village_npcs.size() > owner else null
	UI.hud.clear_notes()
	await barrier("ready")
	await barrier("spawned", -1, 40.0)
	var plan = share_get("kitten")
	if not (plan is Dictionary) or not (plan as Dictionary).has("spot") or cat == null:
		ok("c%d: место малыша получено, Бабушка Мурлыка на месте" % i, false)
		await _skip(BARS.slice(3))
		finish()
		return
	var spot: Vector2 = plan["spot"]
	var fish0: int = Profile.read_fish()
	var bag0: int = _bag_total(player)
	ok("c%d: герой недалеко от малыша — ему сказано, кто зовёт на помощь" % i, await wait_until(func() -> bool:
		return note_has("Мяу-мяу! Вареник залез на крышу") and note_has("Бабушка Мурлыка зовёт на помощь"), WAIT), _notes())

	# --- 1. Марионетка малыша на крыше; хозяйка просит помочь.
	var seen: bool = await wait_until(func() -> bool: return Kitten.of_owner(owner) != null, WAIT)
	var k: Kitten = Kitten.of_owner(owner)
	var sits: bool = seen and k != null and await wait_until(func() -> bool: return _sits(k, spot), WAIT)
	ok("c%d: малыш хоста виден клиенту — марионетка сидит на крыше Бабушки Мурлыки, там же, где у хоста" % i,
			sits and k.net_puppet, "малыш %s, у хоста %s" % [str(k.global_position) if k != null else "нет", str(spot)])
	if k == null:
		await _skip(BARS.slice(3))
		finish()
		return
	ok("c%d: у марионетки тот же окрас, что у хозяйки, и она зовёт на помощь" % i, k.look == Village.npc_look(owner)
			and k.pet_name() == String(Village.KITTENS[owner]))
	ok("c%d: герой рядом с хозяйкой — она просит снять малыша" % i, await wait_until(func() -> bool:
		return cat.say_text == String(Village.KITTEN_HELP[owner]), WAIT), "«%s»" % cat.say_text)
	await barrier("seen")

	# --- 2. На крышу: хост ставит героя у малыша; «вверх» зажата — герой встаёт на уступ.
	UI.hud.clear_notes()
	hold(KEY_W)
	await wait(0.2)
	await barrier("up")
	await barrier("picked", -1, 40.0)
	var rides: bool = await wait_until(func() -> bool: return _rides(k, player), WAIT)
	release(KEY_W)
	ok("c%d: малыш прыгнул на спину его героя — марионетка едет на нём" % i, rides,
			"что делает %d, малыш %s, герой %s" % [k.state, str(k.global_position), str(player.global_position)])
	ok("c%d: ему сказано, чей это малыш и куда его нести" % i, await wait_until(func() -> bool:
		return note_has("Вареник прыгнул к тебе на спину") and note_has("Бабушка Мурлыка ждёт внизу"), WAIT), _notes())
	var stands: bool = await wait_until(func() -> bool: return player.on_ground and player.on_ledge, WAIT)
	var height: float = cat.home.y - player.global_position.y
	ok("c%d: герой с малышом стоит на крыше — выше подоконника" % i, stands and height >= Game.KITTEN_ROOF,
			"ступни над землёй на %.0f px" % height)
	await barrier("carried")

	# --- 3. У хозяйки: донёс.
	cat.say_t = 0.0
	cat.say_text = ""
	UI.hud.clear_notes()
	await barrier("home", -1, 40.0)
	ok("c%d: клиенту сказано, что малыш дома и сколько котят спасено" % i, await wait_until(func() -> bool:
		return note_has("Вареник дома! Котят спасено: 1."), WAIT), _notes())
	ok("c%d: его Бабушка Мурлыка благодарит" % i, await wait_until(func() -> bool:
		return cat.say_text == String(Village.KITTEN_THANKS[owner]), WAIT), "«%s»" % cat.say_text)
	ok("c%d: наград нет — рыбок и вещей столько же" % i, Profile.read_fish() == fish0 and _bag_total(player) == bag0,
			"рыбок %d → %d, вещей %d → %d" % [fish0, Profile.read_fish(), bag0, _bag_total(player)])
	await barrier("thanked")

	# --- 4. Малыш убежал в дом: марионетки нет.
	await barrier("gone", -1, 40.0)
	ok("c%d: малыш убежал в дом — марионетки у клиента нет" % i, await wait_until(func() -> bool:
		return Kitten.of_owner(owner) == null, WAIT))
	await barrier("done")
	finish()
