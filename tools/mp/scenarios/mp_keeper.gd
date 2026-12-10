extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_keeper: хранитель мира по сети (docs/adr/0009-living-universe.md, этап К1). Хост
## применяет worlds/keeper_glade.json — мир с уставом — и пускает клиента. Хранителя ведёт
## хост; клиенту его пост приходит постройкой, а котик — хвостом её состояния.
##  * у клиента пост хранителя и его сундук стоят там же, где у хоста;
##  * хост выбивает бревно беседки — у клиента клетка пустая, хранитель идёт к ней той же
##    дорогой, с бревном в лапах и с той же фразой; бревно встаёт — у клиента тоже;
##  * хранитель вернулся — у клиента он у поста и говорит, что порядок;
##  * герой клиента подошёл к хранителю — тот здоровается с ним по нику: у клиента облачко
##    с его ником и одна строка в чате «Попрыгун: Привет, …» — как от игрока; слов в кадре
##    нет, клиент берёт фразу из своей копии файла мира; вторая строка не приходит;
##  * клиент говорит в чате готовую фразу «Спасибо!» — хранитель рядом слышит и отвечает
##    «Мяу!», как ответил бы игрок: клиент видит его строку в чате и облачко;
##  * нашивка на грудке хранителя у клиента та же, что у хоста: номер рисунка и число стежков;
##  * клиент жмёт E у поста — ему (и только ему) хост отвечает, чем занят хранитель.
## В конце хост возвращает обычный мир.

const FILE: String = "res://worlds/keeper_glade.json"
const KEYS: Array = ["hole", "patch"]
const WAIT: float = 25.0


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	share_clear(KEYS)
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("хост: файл мира с уставом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	var seed0: int = World.world_seed
	_make(seed0)
	Net.session["biome"] = World.biome
	Net.session["pack"] = WorldPack.wire()
	var post: KeeperPost = World.keeper_post()
	ok("хост: пост хранителя стоит", post != null and post.chest() != null)
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 40.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 15.0))
	await barrier("in", 1, 40.0)
	if post != null:
		await _host_fix(post)
	await barrier("done", 1, 40.0)
	await wait_exit([0], 20.0)
	share_clear(KEYS)
	Net.session["pack"] = ""
	WorldPack.clear()
	_make(seed0)
	ok("хост: обычный мир вернулся, хранителя нет", not WorldPack.active() and World.keeper_post() == null)
	finish()


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(s)


func _host_fix(post: KeeperPost) -> void:
	var hut: Rect2i = World.pack_structures[0]["rect"]
	var c: Vector2i = hut.position + Vector2i(0, 3)
	share_put("hole", {"cell": c, "post": post.cell})
	await barrier("ready", 1, 20.0)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	ok("хост: хранитель пошёл чинить", await wait_until(func() -> bool: return post.state == KeeperPost.St.GO, 8.0))
	ok("хост: бревно на месте", await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.LOG, WAIT))
	ok("хост: хранитель вернулся к посту", await wait_until(func() -> bool:
		return post.state == KeeperPost.St.HOME, WAIT))
	ok("хост: пока рядом никого не было, хранитель говорил только облачком — в чат ни строки", post.chat_lines == 0)
	await barrier("fixed", 1, 40.0)
	# Клиент у поста: хранитель видит его героя и здоровается по нику — облачком и строкой чата.
	# Первой пойдёт фраза с именем; счётчик фраз — заведомо не тот, что уже знает клиент.
	post.say_n = 10 + post.cell.x % 2
	post.say_t = 0.0
	var p0: Player = hero_of(0)
	ok("хост: герой клиента у поста", p0 != null
			and await teleport_proxy(p0, World.cell_to_world(post.cell) + Vector2(-12.0, -3.0)))
	var wrote: bool = await wait_until(func() -> bool: return post.chat_lines == 1, 8.0)
	var chat: NetChat = NetChat.instance
	ok("хост: хранитель поздоровался с героем клиента в чате — одна строка, по нику", wrote and p0 != null
			and post.say_nick == String(p0.nick) and post.say_nick != "" and post.say_text.contains(post.say_nick)
			and post.say_to == int(Net.peers.get(p0.peer_id, {}).get("slot", -1))
			and chat != null and int(chat.stats.get("resident", 0)) == 1,
			"«%s», слот %d" % [post.say_text, post.say_to])
	await barrier("hello", 1, 20.0)
	ok("хост: и больше не пишет — с этим игроком он уже здоровался", post.chat_lines == 1)
	# Клиент говорит «Спасибо!»: хранитель слышит готовую фразу и отвечает своей — «Мяу!».
	var replied: bool = await wait_until(func() -> bool: return post.chat_lines == 2, 12.0)
	ok("хост: на «Спасибо!» клиента хранитель ответил «Мяу!»", replied and post.say_text == "Мяу!"
			and post.say_case == KeeperPost.CASE_READY, "«%s»" % post.say_text)
	# Нашивка: вторая схема устава, шесть стежков — клиенту идёт двумя байтами состояния.
	post._stitch_t = 1.0e9
	post.patch_no = 1
	post.patch_done = 6
	share_put("patch", [post.patch_no, post.patch_done])
	await barrier("thanks", 1, 30.0)
	# Клиент у поста жмёт E: герой клиента — прокси, отвечает хост.
	await barrier("talk", 1, 20.0)


# ------------------------------------------------------------------ КЛИЕНТ

## Сколько строк хранителя в окне чата у этого игрока.
func _resident_lines(chat: NetChat) -> int:
	var n: int = 0
	for m in chat.history:
		if String(m["nick"]) == "Попрыгун":
			n += 1
	return n


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	ok("c%d: устав пришёл с файлом мира в приветствии" % i, WorldPack.has_keeper()
			and String(WorldPack.keeper().get("name", "")) == "Попрыгун")
	await barrier("in")
	var plan = share_get("hole")
	var post: KeeperPost = World.keeper_post()
	if not (plan is Dictionary) or post == null:
		ok("c%d: пост хранителя и план сценария на месте" % i, false, "пост %s, план %s" % [str(post), str(plan)])
		await barrier("ready")
		await barrier("fixed")
		await barrier("hello")
		await barrier("thanks")
		await barrier("talk")
		await barrier("done")
		finish()
		return
	var c: Vector2i = plan["cell"]
	ok("c%d: пост хранителя и его сундук — там же, где у хоста; котик у поста" % i, post.cell == Vector2i(plan["post"])
			and post.chest() != null and post.state == KeeperPost.St.HOME and post.keeper_name() == "Попрыгун",
			"пост %s" % str(post.cell))
	ok("c%d: у клиента хранителя никто не считает — только рисуют" % i, not Net.is_authority() and post._bp.is_empty())
	await barrier("ready")
	ok("c%d: бревно беседки выбито и у клиента" % i, await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.AIR, 8.0))
	var walking: bool = await wait_until(func() -> bool:
		return post.state == KeeperPost.St.GO and post.trip_cells == c - post.cell, 10.0)
	ok("c%d: хранитель идёт к поломке — та же цель, бревно в лапах, та же фраза" % i, walking
			and post.carry_tile == IDs.T.LOG and KeeperRules.phrases(WorldPack.keeper(), "fix").has(post.say_text)
			and post.say_t > 0.0, "несёт тайл %d, «%s»" % [post.carry_tile, post.say_text])
	var away: bool = await wait_until(func() -> bool:
		return post.keeper_world_pos().distance_to(post.global_position) > 40.0, 8.0)
	ok("c%d: котик у клиента идёт по дороге, а не стоит у поста" % i, away and post.path_cells() > 0,
			"дорога %d клеток" % post.path_cells())
	ok("c%d: бревно встало на место и у клиента" % i, await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.LOG, WAIT))
	var home: bool = await wait_until(func() -> bool:
		return post.state == KeeperPost.St.HOME and KeeperRules.phrases(WorldPack.keeper(), "done").has(post.say_text), WAIT)
	ok("c%d: хранитель у поста и говорит, что порядок" % i, home
			and post.keeper_world_pos().distance_to(post.global_position) < 24.0, "«%s»" % post.say_text)
	var chat: NetChat = NetChat.instance
	ok("c%d: пока хранитель чинил вдали от героев, в чате от него ни строки" % i, chat != null
			and _resident_lines(chat) == 0 and not note_has("Попрыгун: "))
	await barrier("fixed")
	# Хранитель увидел героя клиента: здоровается по нику — облачком и строкой чата, как игрок.
	var me: String = String(Net.session.get("nick", ""))
	var want: String = KeeperRules.fill(String(KeeperRules.phrases(WorldPack.keeper(), "hello")[0]), me)
	var near: bool = await wait_until(func() -> bool:
		return player.global_position.distance_to(post.global_position) < 40.0, 6.0)
	var greeted: bool = await wait_until(func() -> bool: return _resident_lines(chat) == 1, 8.0)
	var last: Dictionary = chat.history[chat.history.size() - 1] if not chat.history.is_empty() else {}
	ok("c%d: хранитель здоровается с героем клиента по нику — строка в чате, как от игрока" % i, near and greeted
			and me != "" and String(last.get("nick", "")) == "Попрыгун" and String(last.get("text", "")) == want
			and not bool(last.get("own", true)) and note_has("Попрыгун: " + want) and want.contains(me),
			"«%s»" % String(last.get("text", "")))
	var bubble: bool = await wait_until(func() -> bool: return post.say_text == want and post.say_t > 0.0, 4.0)
	ok("c%d: и то же самое — облачком над ним, с ником клиента" % i, bubble and post.say_nick == me,
			"«%s»" % post.say_text)
	await wait(2.0)
	ok("c%d: вторая строка не приходит — он не частит" % i, _resident_lines(chat) == 1
			and int(chat.stats.get("resident", 0)) == 1)
	await barrier("hello")
	# Готовая фраза «Спасибо!» рядом с хранителем: он отвечает «Мяу!» — как ответил бы игрок.
	chat.say_phrase(ChatRules.PHRASES.find("Спасибо!"))
	var answered: bool = await wait_until(func() -> bool: return _resident_lines(chat) == 2, 12.0)
	last = chat.history[chat.history.size() - 1] if not chat.history.is_empty() else {}
	ok("c%d: на «Спасибо!» хранитель отвечает «Мяу!» — строкой чата и облачком" % i, answered
			and String(last.get("nick", "")) == "Попрыгун" and String(last.get("text", "")) == "Мяу!"
			and await wait_until(func() -> bool: return post.say_text == "Мяу!" and post.say_t > 0.0, 4.0),
			"«%s», облачко «%s»" % [String(last.get("text", "")), post.say_text])
	# Нашивка на его грудке — та же, что у хоста.
	var same_patch: bool = await wait_until(func() -> bool:
		var want_patch = share_get("patch")
		return want_patch is Array and post.patch_no == int(want_patch[0]) and post.patch_done == int(want_patch[1]), 10.0)
	var cells: PackedByteArray = KeeperRules.patch_cells(post.patch_drawing(), post.patch_done)
	ok("c%d: нашивка хранителя у клиента та же: вторая схема устава, шесть стежков" % i, same_patch
			and post.patch_drawing() == Atelier.guide_cells(5) and Atelier.used(cells) == 6 and not post.patch_runs().is_empty(),
			"рисунок %d, стежков %d" % [post.patch_no, post.patch_done])
	await barrier("thanks")
	# E у поста: отвечает хост — лично этому игроку.
	aim(post.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	var told: bool = await wait_until(func() -> bool: return note_has("следит за порядком"), 5.0)
	ok("c%d: E у поста — ответ, чем занят хранитель, и слова «хранитель» в нём нет" % i, near and told
			and tg.get("node") == post and not note_has("хранител"), "цель E: %s" % str(tg.get("kind", "")))
	await barrier("talk")
	await barrier("done")
	finish()
