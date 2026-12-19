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
##  * хроника мира (Chronicle): герой клиента пробыл в мире полминуты — он гость смены; рассвет
##    закрывает смену — в записи то, что хранитель починил; клиент получает те же записи кадром
##    CHRONICLE, слово в слово;
##  * чего хранителю не хватает (резина) — у клиента в хвосте состояния поста: подсказка у
##    таблички и карточка мира называют предмет и число;
##  * клиент жмёт E у поста — у него открывается журнал на странице «Мир»: хроника, сосед и
##    чем он занят, кто сейчас в мире;
##  * сундук соседа закрыт (§ 21): у клиента он заперт — плашка, окно «СУНДУК СОСЕДА»; взять
##    стопку окно не даёт, а команду «взять» мимо окна хост отклоняет теми же словами; цветы
##    клиент кладёт — у хоста они числятся за его героем; «Забрать своё» возвращает их, запас
##    соседа цел.
## В конце хост возвращает обычный мир.

const FILE: String = "res://worlds/keeper_glade.json"
const KEYS: Array = ["hole", "patch", "chron", "box"]
const WAIT: float = 25.0
const LOCKED: String = "Это запас соседа: положить можно, взять — нет. Своё вернёт кнопка «Забрать своё»."
const HINT: String = "Сундук соседа: взять — только своё · [E] — открыть"


func _init() -> void:
	auto_launch = false


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	share_clear(KEYS)
	Chronicle.reset()   # мир сценария новый — и хроника у него своя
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
	Chronicle.reset()
	ok("хост: обычный мир вернулся, хранителя нет", not WorldPack.active() and World.keeper_post() == null)
	finish()


## Где встать герою вплотную к посту: слева, справа, чуть дальше — где тело не в клетке мира
## (сид 4242: слева от поста кочка лишайника, и герой туда не вставал).
func _beside(post: KeeperPost) -> Vector2:
	var at: Vector2 = World.cell_to_world(post.cell)
	for dx in [-12.0, 12.0, -28.0, 28.0]:
		var p: Vector2 = at + Vector2(float(dx), -3.0)
		if not World.rect_solid_hero(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			return p
	return at + Vector2(-12.0, -3.0)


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
	ok("хост: герой клиента у поста", p0 != null and await teleport_proxy(p0, _beside(post)))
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
	await _host_chronicle(post, p0)
	# Клиент у поста жмёт E: у него открывается страница «Мир» журнала.
	await barrier("talk", 1, 20.0)
	await _host_chest(post, p0)


## Сундук соседа закрыт (ADR-009, § 21): клиент пробует взять — хост не даёт; кладёт цветы —
## они числятся за его героем; «Забрать своё» возвращает их, запас соседа цел.
func _host_chest(post: KeeperPost, p0: Player) -> void:
	var box: Chest = post.chest()
	if box == null or p0 == null:
		ok("хост: сундук соседа и герой клиента на месте", false)
		for name in ["chest", "put", "mine"]:
			await barrier(String(name), 1, 30.0)
		return
	p0.inv.remove_id(IDs.I.FLOWER, p0.inv.count_of(IDs.I.FLOWER))
	p0.inv.remove_id(IDs.I.STONE, p0.inv.count_of(IDs.I.STONE))
	p0.inv.add(IDs.I.FLOWER, 4)
	var stock0: Dictionary = KeeperPost.stock_of(box)
	share_put("box", {"stone": int(stock0.get(IDs.I.STONE, 0))})
	await barrier("chest", 1, 30.0)
	await barrier("put", 1, 60.0)
	var with_flowers: Dictionary = stock0.duplicate()
	with_flowers[IDs.I.FLOWER] = 4
	ok("хост: клиент пробовал взять из сундука соседа — запас цел, камня у его героя нет",
			KeeperPost.stock_of(box) == with_flowers and p0.inv.count_of(IDs.I.STONE) == 0, str(KeeperPost.stock_of(box)))
	ok("хост: цветы клиента лежат в сундуке соседа и числятся за его героем", post.mine_of(p0) == {IDs.I.FLOWER: 4}
			and post.mine_of(player).is_empty(), str(post.mine_of(p0)))
	await barrier("mine", 1, 40.0)
	ok("хост: «Забрать своё» вернуло клиенту цветы — и только их", await wait_until(func() -> bool:
		return p0.inv.count_of(IDs.I.FLOWER) == 4, WAIT) and KeeperPost.stock_of(box) == stock0
			and post.mine_of(p0).is_empty(), "цветов у героя %d, сундук %s" % [p0.inv.count_of(IDs.I.FLOWER),
			str(KeeperPost.stock_of(box))])


## Хроника мира: гость, рассвет с работой хранителя, чего ему не хватает — и всё это у клиента.
func _host_chronicle(post: KeeperPost, p0: Player) -> void:
	var nw: NetWorld = Game.net_world
	var nick: String = String(p0.nick) if p0 != null else ""
	var guest: bool = await wait_until(func() -> bool:
		return not Chronicle.list.is_empty() and (Chronicle.list[Chronicle.list.size() - 1]["who"] as Array).has(nick), 45.0)
	ok("хост: герой клиента пробыл в мире полминуты — он гость этой смены в хронике", guest and nick != "",
			str(Chronicle.list))
	# Рассвет: смена закрыта — в её записи то, что хранитель починил.
	var day: int = Game.day_number
	Game.day_number += 1
	Chronicle.on_day(Game.day_number)
	var rec: Dictionary = Chronicle.list[0] if not Chronicle.list.is_empty() else {}
	ok("хост: рассвет — в записи прошлой смены гости и починенное бревно", int(rec.get("a", 0)) == day
			and (rec.get("who", []) as Array).has(nick) and int((rec.get("n", {}) as Dictionary).get("fix", 0)) == 1
			and Chronicle.body(rec, "Попрыгун").contains("Попрыгун — поставлено блоков: 1"), str(rec))
	# Резины нет, а батут пробит: её он ждёт от игроков.
	var box: Chest = post.chest()
	for s in box.slots:
		if not s.is_empty() and s.id == IDs.I.RUBBER:
			s.take(s.count)
	var pad: Rect2i = World.pack_structures[1]["rect"]
	World.set_tile(pad.position.x + 2, pad.position.y + 1, IDs.T.AIR)
	var asks: bool = await wait_until(func() -> bool: return post.asks == [[IDs.I.RUBBER, 1]], 8.0)
	ok("хост: резины нет — хранитель ждёт один блок от игроков", asks and post.state == KeeperPost.St.WAIT, str(post.asks))
	var lines: Array = []
	for r in Chronicle.list:
		lines.append(Chronicle.line(r, "Попрыгун"))
	var sent0: int = nw.chronicle_tx
	share_put("chron", lines)
	await barrier("chron", 1, 30.0)
	ok("хост: хроника ушла клиенту кадром, а не только снимком входа", nw.chronicle_tx >= 1 and sent0 >= 1,
			"кадров %d" % nw.chronicle_tx)


# ------------------------------------------------------------------ КЛИЕНТ

## Сколько строк хранителя в окне чата у этого игрока.
func _resident_lines(chat: NetChat) -> int:
	var n: int = 0
	for m in chat.history:
		if String(m["nick"]) == "Попрыгун":
			n += 1
	return n


## Хроника у клиента — те же записи, что положил хост (строки Chronicle.line), слово в слово.
func _chron_same() -> bool:
	var want_lines = share_get("chron")
	if not (want_lines is Array) or (want_lines as Array).size() != Chronicle.list.size():
		return false
	for k in Chronicle.list.size():
		if Chronicle.line(Chronicle.list[k], "Попрыгун") != String(want_lines[k]):
			return false
	return true


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: снимок получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	ok("c%d: устав пришёл с файлом мира в приветствии" % i, WorldPack.has_keeper()
			and String(WorldPack.keeper().get("name", "")) == "Попрыгун")
	await barrier("in")
	# План хост кладёт в файл обмена уже после барьера «in», а пакет «проходи» уходит клиенту
	# сразу: быстрый клиент читал файл раньше, чем он записан, получал пустоту, пропускал свои
	# шаги — и хост не дожидался «Спасибо!» (красный CI). Файла ждём, как ждём «patch» и «chron».
	await wait_until(func() -> bool: return share_get("hole") is Dictionary, WAIT)
	var plan = share_get("hole")
	var post: KeeperPost = World.keeper_post()
	if not (plan is Dictionary) or post == null:
		ok("c%d: пост хранителя и план сценария на месте" % i, false, "пост %s, план %s" % [str(post), str(plan)])
		await barrier("ready")
		await barrier("fixed")
		await barrier("hello")
		await barrier("thanks")
		await barrier("chron")
		await barrier("talk")
		for name in ["chest", "put", "mine"]:
			await barrier(String(name))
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
	# Хроника мира: те же записи, что у хоста, — слово в слово; чего не хватает хранителю.
	# Хост сначала ждёт, пока герой клиента пробудет в мире полминуты, и только потом кладёт строки.
	var same: bool = await wait_until(_chron_same, 90.0)
	var got = share_get("chron")
	ok("c%d: хроника мира у клиента — те же записи, что у хоста: гости и работа хранителя" % i, same
			and nw.chronicle_rx >= 1 and got is Array and not (got as Array).is_empty()
			and String(got[0]).contains(me) and String(got[0]).contains("Попрыгун — поставлено блоков: 1"),
			"кадров %d, у клиента %s, у хоста %s" % [nw.chronicle_rx, str(Chronicle.list), str(got)])
	var rubber: String = DB.item_name(IDs.I.RUBBER)
	var waits: bool = await wait_until(func() -> bool: return post.asks == [[IDs.I.RUBBER, 1]], 10.0)
	ok("c%d: чего хранителю не хватает — у клиента в состоянии поста: подсказка у таблички называет предмет и число" % i,
			waits and post.logic_hint() == "Попрыгун ждёт: %s ×1 — в сундук рядом" % rubber
			and post.now_line() == "ждёт блоки: нужных в сундуке нет", "%s | %s" % [str(post.asks), post.logic_hint()])
	await barrier("chron")
	# E у поста: журнал на странице «Мир» — у того, кто нажал.
	var journal: JournalPanel = UI.journal
	aim(post.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return journal.visible and journal.page == JournalPanel.PAGE_WORLD, 5.0)
	var card: PackedStringArray = PackedStringArray()
	for s in journal.world_card():
		card.append(String(s[0]))
	var text: String = " | ".join(card)
	ok("c%d: E у поста — журнал на странице «Мир»: мир, сосед и чем он занят, кто сейчас в мире, чего ему не хватает" % i,
			near and opened and tg.get("node") == post and card.size() >= 5 and card[0] == "МИР «ПОЛЯНА ПОПРЫГУНА»"
			and text.contains("Сосед: Попрыгун — ждёт блоки") and text.contains("Сейчас в мире: ") and text.contains(me)
			and text.contains("Соседу не хватает: %s ×1" % rubber), "цель E: %s · %s" % [str(tg.get("kind", "")), text])
	journal.world_placed()
	var top: Dictionary = journal._world_recs[journal._world_recs.size() - 1] if not journal._world_recs.is_empty() else {}
	ok("c%d: на странице — записи хроники с хоста; слова «хранитель» ни в карточке, ни в записях нет" % i,
			journal._world_recs.size() == Chronicle.list.size() and String(top.get("head", "")).contains("в гостях")
			and String(top.get("head", "")).contains(me) and not text.to_lower().contains("хранител")
			and not str(journal._world_recs).to_lower().contains("хранител") and not note_has("хранител"), str(top))
	journal.close()
	await barrier("talk")
	await _client_chest(i, post)
	await barrier("done")
	finish()


## Сундук соседа у клиента: заперт, взять нельзя ни окном, ни командой мимо окна; положить
## можно, «Забрать своё» возвращает положенное.
func _client_chest(i: int, post: KeeperPost) -> void:
	var box: Chest = post.chest()
	var panel: InventoryPanel = UI.panel
	await wait_until(func() -> bool: return share_get("box") is Dictionary, WAIT)
	var plan = share_get("box")
	var stone0: int = int((plan as Dictionary).get("stone", -1)) if plan is Dictionary else -1
	await barrier("chest")
	ok("c%d: сундук соседа заперт и у клиента: он тот же, что у хоста, плашка говорит об этом заранее" % i,
			box != null and box.neighbour() == post and box.locked_to(player) and box.locked_hint() == HINT)
	if box == null:
		await barrier("put")
		await barrier("mine")
		return
	UI.hud.clear_notes()
	select_empty_slot()
	aim(box.global_position)
	await wait(0.3)
	var hint: String = String(UI.hud.hint_text)
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return panel.visible and panel.chest == box, 5.0)
	release(KEY_E)
	ok("c%d: E у сундука — окно «СУНДУК СОСЕДА»; хост сказал, что тут можно" % i, opened and hint == HINT
			and panel._chest_caption().begins_with("СУНДУК СОСЕДА")
			and await wait_until(func() -> bool: return note_has("Сундук соседа: положить можно, взять — только своё."), 5.0),
			"плашка «%s», заголовок «%s»" % [hint, panel._chest_caption()])
	ok("c%d: содержимое пришло: камень соседа виден" % i, await wait_until(func() -> bool:
		return chest_count(box, IDs.I.STONE) == stone0 and stone0 > 0, WAIT), "камня %d, у хоста %d" % [chest_count(box, IDs.I.STONE), stone0])
	var full: int = -1
	for k in box.slots.size():
		if not box.slots[k].is_empty() and box.slots[k].id == IDs.I.STONE:
			full = k
			break
	# Окно отказывает само: команда хосту не уходит.
	panel.last_feedback = ""
	panel._click_chest(maxi(full, 0), false)
	ok("c%d: взять стопку в лапу окно не даёт и говорит почему — команда хосту не уходит" % i, full >= 0
			and panel.held.is_empty() and panel.last_feedback == LOCKED and InvOps.pending_count() == 0, "«%s»" % panel.last_feedback)
	# Команда «взять» мимо окна (чужая сборка, чит): хост отклоняет её теми же словами.
	var reply: Dictionary = {"got": false, "ok": true, "text": ""}
	if full >= 0:
		InvOps.send(NetCodec.InvOp.MOVE, {"from": NetCodec.Box.CHEST, "fslot": full, "to": NetCodec.Box.INV,
				"tslot": NetCodec.SLOT_AUTO, "id": IDs.I.STONE, "n": box.slots[full].count, "cell": InvOps.cell_of(box)},
				func(done: bool, said: String) -> void:
					reply["got"] = true
					reply["ok"] = done
					reply["text"] = said)
	var answered: bool = await wait_until(func() -> bool: return bool(reply["got"]), WAIT)
	await wait(0.3)
	ok("c%d: команду «взять» мимо окна хост отклонил теми же словами — камень соседа на месте" % i, answered
			and not bool(reply["ok"]) and String(reply["text"]) == LOCKED and chest_count(box, IDs.I.STONE) == stone0
			and player.inv.count_of(IDs.I.STONE) == 0, "ответ «%s», камня у героя %d" % [String(reply["text"]),
			player.inv.count_of(IDs.I.STONE)])
	# Положить можно.
	ok("c%d: цветы от хоста — в рюкзаке" % i, await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOWER) == 4, WAIT))
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	ok("c%d: цветы легли в сундук соседа" % i, await wait_until(func() -> bool:
		return chest_count(box, IDs.I.FLOWER) == 4 and player.inv.count_of(IDs.I.FLOWER) == 0, WAIT))
	# Хост прислал, что тут числится за героем клиента, — окно отмечает это лапкой.
	var marked: bool = await wait_until(func() -> bool:
		var n: int = 0
		for m in panel.chest_mine_marks():
			n += int(m)
		return box.client_mine == {IDs.I.FLOWER: 4} and n == 4, WAIT)
	ok("c%d: хост прислал, что в сундуке соседа его — цветы; в окне они с лапкой" % i, marked, str(box.client_mine))
	await wait(1.0)   # сосед сверяет сундук раз в полсекунды
	await barrier("put", -1, 60.0)
	panel.last_feedback = ""
	panel.take_all()
	var back: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.FLOWER) == 4 and chest_count(box, IDs.I.FLOWER) == 0, WAIT)
	ok("c%d: «Забрать своё» вернуло цветы — хост называет их; камень соседа в сундуке, как был" % i, back
			and panel.last_feedback == "Твоё из сундука соседа: %s ×4." % DB.item_name(IDs.I.FLOWER)
			and chest_count(box, IDs.I.STONE) == stone0, "«%s»" % panel.last_feedback)
	panel.close()
	await wait(0.2)
	await barrier("mine", -1, 40.0)
