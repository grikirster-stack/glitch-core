extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_fair_away: вражда двух друзей и котолёт (ADR-034, «Ярмарка и котолёт»; ADR-039, правило 8). Одному то же
## проверяет fair_away.
##  * друзья записались на ярмарку, вызвали друг друга, раунд идёт — и улетели вместе в «Снег»;
##  * в «Снегу» ярмарки нет: домашняя таблица гостю там не мерещится;
##  * прошло два рассвета, вернулись: раунд, начатый дома, сыгран у обоих одинаково, следующие ждут хозяев;
##  * гостю сказали то же, что хозяину: одна строка о счёте и одна о вражде — после посадки, а не в полёте;
##  * вражду доиграли дома — флажок у победителя, и у обоих об этом одно и то же.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const WAIT: float = 15.0
## Что из книги двора видит и гость (как в mp_monkey_story).
const BOOK: Array = ["id", "phase", "target", "rounds", "wins", "losses", "result", "flags", "history"]


func _book(hero: Player) -> Dictionary:
	var full: Dictionary = Game.fair.view(hero)
	var out: Dictionary = {}
	for key: String in BOOK:
		out[key] = full.get(key)
	return out


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хозяин и друг в одном мире", await wait_players(2, 60.0) and await wait_proxies(1, 30.0))
	var guest: Player = hero_of(0)
	var own: int = WormPets.uid_of(player)
	var uid: int = WormPets.uid_of(guest)
	var v: Voyage = Game.voyage
	var home: int = World.world_seed
	player.invuln = 1.0e9
	Game.fair_rule = Fair.Rule.FAIR
	Game.time_of_day = 0.3
	ok("оба записались, друг принял вызов", Game.fair.command(player, Fair.Act.JOIN)["ok"] and Game.fair.command(guest, Fair.Act.JOIN)["ok"]
			and Game.fair.command(player, Fair.Act.INVITE, Game.fair.view(guest)["id"])["ok"]
			and Game.fair.command(guest, Fair.Act.ACCEPT, Game.fair.view(player)["id"])["ok"])
	_dawn(own, 0, uid, 0)
	ok("вражда идёт", int(_book(player)["phase"]) == Fair.Phase.PLAY, str(_book(player)))
	# Раунд, в котором хозяин впереди.
	Game.fair.record(own, "fish", 6)
	Game.fair.record(uid, "fish", 1)
	await _agreed("feud", guest)

	ok("улетели в «Снег»", v.travel(Biomes.SNOW) and await _landed())
	await barrier("snow", -1, 60.0)
	for k in 2:
		Game.day_number += 1
		Game.fair.dawn(Game.day_number)
	notes.clear()
	await barrier("dawns")
	ok("вернулись домой", v.travel(Biomes.MEADOW) and await _landed() and World.world_seed == home)
	var mine: Dictionary = _book(player)
	ok("раунд, начатый дома, сыгран: хозяин впереди 1–0, остальные смены ждут", int(mine["rounds"]) == 1
			and int(mine["wins"]) == 1 and int(mine["losses"]) == 0 and int(mine["phase"]) == Fair.Phase.PLAY, str(mine))
	ok("хозяину сказали: одна строка о вражде", notes_with("Вражда · пока тебя не было") == 1, str(notes))
	await _agreed("back", guest)

	_dawn(own, 6, uid, 1)
	var over: Dictionary = _book(player)
	ok("дома вражду доиграли: 2–0, флажок хозяину", int(over["result"]) == Fair.Result.WON and int(over["flags"]) == 1, str(over))
	await _agreed("over", guest)
	await wait_exit([0], 20.0)
	v.reset()
	for b in Biomes.ORDER:
		Save.remove(v.park_slot(b))
	Save.remove(v.main_slot())
	share_clear(["feud", "back", "over"])
	Game.time_of_day = 0.3
	finish()


## Гость сверил свою таблицу с той, что у хоста, — дальше.
func _agreed(key: String, guest: Player) -> void:
	Game.fair.publish()
	share_put(key, _book(guest))
	await barrier(key, -1, 90.0)
	await barrier(key + " ✓", -1, 60.0)


## Рассвет дома: улов хозяина и друга за смену.
func _dawn(own: int, mine: int, uid: int, theirs: int) -> void:
	Game.fair.record(own, "fish", mine)
	Game.fair.record(uid, "fish", theirs)
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _landed() -> bool:
	return await wait_until(func() -> bool: return Game.net_world.synced.size() == 1, 60.0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	player.invuln = 1.0e9
	ok("c%d: вражда идёт и у гостя" % i, await _same("feud"), str(_book(player)))
	await barrier("feud ✓")
	ok("c%d: в «Снегу»" % i, await _arrived(Biomes.SNOW))
	ok("c%d: в «Снегу» ярмарки нет — и таблицы тоже" % i, Game.fair.view(player).is_empty(), str(_book(player)))
	await barrier("snow")
	notes.clear()
	await barrier("dawns")
	ok("c%d: дома" % i, await _arrived(Biomes.MEADOW))
	ok("c%d: гостю сказали то же, что хозяину, и он читает это после посадки, а не за звёздами" % i,
			note_has("Вражда · пока тебя не было: победы 0–1") and note_has("Ярмарка · пока тебя не было"), "в ленте: %s | всего было: %s" % [
			" | ".join(PackedStringArray(note_texts())), str(notes)])
	ok("c%d: раунд сыгран и у гостя: 0–1" % i, await _same("back") and int(_book(player)["losses"]) == 1, str(_book(player)))
	await barrier("back ✓")
	ok("c%d: вражда проиграна, флажок у хозяина" % i, await _same("over") and int(_book(player)["result"]) == Fair.Result.LOST,
			str(_book(player)))
	await barrier("over ✓")
	finish()


func _same(key: String) -> bool:
	await barrier(key, -1, 90.0)
	return await wait_until(func() -> bool: return _book(player) == share_get(key), WAIT)


func _arrived(b: String) -> bool:
	var v: Voyage = Game.voyage
	return await wait_until(func() -> bool:
		return World.biome == b and v.biome == b and not v._await_snapshot and v.flight < 0.0, 60.0)
