extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_keeper_plaques: таблички помощников по сети (docs/adr/0009-living-universe.md, К6, § 24). Хост
## поднимает «Резиновый лес» (worlds/rubber_forest.json: у соседа библиотека «на вырост») и пускает
## клиента. Протокол прежний: запись поста соседа приходит клиенту снимком входа, а когда табличка
## встала, хост шлёт её заново (NetMachines.resend → MACHINE_ADD; у клиента пост берёт состояние).
##  * у клиента табличек нет, пока сосед ничего не построил;
##  * клиент помог соседу блоками, пока тот строил первую постройку библиотеки, — постройка готова,
##    и у клиента на её табличке его ник, на том же месте, что у хоста; вошедшему позже пересылать
##    нечего — табличка у него в снимке;
##  * счёт стройки (кто сколько дал) клиенту не идёт — табличку ставит хост.
## В конце хост возвращает обычный мир.

const FILE: String = "res://worlds/rubber_forest.json"
const WAIT: float = 15.0


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	share_clear(["plaque"])
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("хост: файл мира «Резиновый лес» применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	var seed0: int = World.world_seed
	_make(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	var post: KeeperPost = World.keeper_post()
	ok("хост: пост соседа стоит, табличек нет", post != null and post.plaques.is_empty())
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 40.0))
	await barrier("in", 1, 40.0)
	var c0: Player = hero_of(0)
	if post != null and c0 != null:
		# Сосед строит первую постройку библиотеки; герой клиента положил ему нужные блоки.
		post.lib_n = maxi(post.lib_n, 1)
		post.lib_busy = true
		post._note_help(Chronicle.nick_of(c0), 12)
		post._library_step()
		var spots: Array = post.plaque_spots()
		share_put("plaque", {"name": post.thing_name(), "nick": Chronicle.nick_of(c0),
				"at": [(spots[0][0] as Vector2).x, (spots[0][0] as Vector2).y] if not spots.is_empty() else []})
		ok("хост: постройка «%s» готова — на табличке ник клиента" % post.thing_name(),
				post.plaques.get(post.thing_name(), []) == [Chronicle.nick_of(c0)] and spots.size() == 1)
	await barrier("plaque", 1, 40.0)
	await barrier("done", 1, 40.0)
	await wait_exit([0], 20.0)
	share_clear(["plaque"])
	Net.session["pack"] = ""
	WorldPack.clear()
	_make(seed0)
	ok("хост: обычный мир вернулся", not WorldPack.active())
	finish()


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(s)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	var post: KeeperPost = World.keeper_post()
	ok("c%d: пост соседа пришёл, табличек нет" % i, post != null and post.plaques.is_empty() and post.plaque_spots().is_empty())
	await barrier("in")
	await wait_until(func() -> bool: return share_get("plaque") is Dictionary, WAIT)
	var plan = share_get("plaque")
	var name: String = String((plan as Dictionary).get("name", "")) if plan is Dictionary else ""
	var nick: String = String((plan as Dictionary).get("nick", "")) if plan is Dictionary else ""
	var got: bool = post != null and await wait_until(func() -> bool: return post.plaques.get(name, []) == [nick], WAIT)
	var spots: Array = post.plaque_spots() if post != null else []
	var at: Array = (plan as Dictionary).get("at", []) if plan is Dictionary else []
	ok("c%d: постройка готова — у клиента на её табличке его ник, там же, где у хоста" % i, got and name != "" and nick != ""
			and spots.size() == 1 and at.size() == 2 and (spots[0][0] as Vector2).is_equal_approx(Vector2(float(at[0]), float(at[1])))
			and String(spots[0][1]) == "Помогали строить: %s" % nick, str(spots))
	ok("c%d: счёт стройки клиенту не пришёл — табличку ставит хост" % i, post != null and post._build_help.is_empty())
	await barrier("plaque")
	await barrier("done")
	finish()
