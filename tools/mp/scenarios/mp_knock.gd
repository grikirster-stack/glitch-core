extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_knock, mp_knock_server: «Кто стучит?» по сети (Knock, ADR-039, пролог; docs/home-yard.md).
##
## Пролог один на всех, считает его хост, а видит и слышит каждый у себя:
##  * вошёл посреди вечера — снимок принёс, что снизу стучат: карточка зовёт к колокольчику;
##  * следующий вечер — у клиента колокольчик звонит сам, строка в ленте и Пушок: «Это не я звонил»;
##  * E клиента у колокольчика — ответ: снизу повторяют у обоих, потом «Тебя услышали», а Пушок и карточка
##    посылают к дневнику Первой семёрки; прочёл один — карточка замолкает у всех, а конверты прыгают над
##    остальными главами;
##  * фраза из трёх ударов клиента ложится у хоста и у клиента в одну партитуру;
##  * версии жителей: счёт общий и виден обоим, а Бабушку может послушать каждый;
##  * утром росток под колокольчиком видит клиент; взял — по ростку получили оба, у хоста строка, кто взял;
##  * росток у клиента — карточка зовёт посадить;
##  * лампа рядом с клиентом мигнула позывным — снизу отвечают под ней у обоих, а слова об этом каждый
##    читает у себя один раз (docs/home-yard.md, «Снизу видят и свет»).
##
## mp_knock_server — то же на выделенном сервере: своего героя у него нет, и пока никто не вошёл, снизу
## не стучат; «серверу» росток не достаётся.

const WAIT: float = 10.0
const BARS: Array[String] = ["in", "called", "bell", "answered", "phrase", "heard", "gift", "taken", "lamp", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Точка «стоит у колокольчика» (центр героя).
func _at_bell() -> Vector2:
	var c: Vector2i = HomeYard.at(World.beacon_cell, HomeYard.BELL_X, HomeYard.BELL_H)
	return Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - Player.SIZE.y * 0.5)


## Смена day и час t — сразу и у клиента: пакет GLOBAL иначе ждёт до секунды.
func _set_day(day: int, t: float) -> void:
	Game.day_number = day
	Game.time_of_day = t
	Game.net_world.publish_global()


func _dusk() -> float:
	return Balance.DUSK_START + 0.001


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	var server: bool = Net.dedicated
	Knock.staged = true
	World.yard_skip = false
	make_biome(Biomes.MEADOW, seed0)
	Net.session["biome"] = World.biome
	player.invuln = 1.0e9
	Game.time_of_day = _dusk()
	if server:
		await wait(1.2)
		ok("сервер: никто не вошёл — снизу не стучат", Game.knock.state == Knock.St.QUIET and Game.knock.rang == 0)
		Game.time_of_day = 0.3
	else:
		ok("хост: первый вечер — снизу стучат", await wait_until(func() -> bool: return Game.knock.state == Knock.St.CALLED, 4.0)
				and Game.knock.calls == 1)
	share_put("server", server)
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 90.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 30.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS.slice(1))
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	# Вечер при клиенте: у хоста — второй, на сервере — первый.
	var evening: int = Game.knock.calls + 1
	_set_day(2, 0.3)
	await wait(0.3)
	_set_day(2, _dusk())
	ok("хост: вечер — снизу стучат", await wait_until(func() -> bool: return Game.knock.calls == evening, 4.0))
	await barrier("called", -1, 40.0)
	ok("клиент у колокольчика", await teleport_proxy(p0, _at_bell(), 6.0))
	Game.time_of_day = _dusk()
	UI.hud.clear_notes()
	await barrier("bell")
	await barrier("answered", -1, 40.0)
	ok("хост: клиент ответил на стук, снизу услышали — и хозяину видно", Game.knock.state == Knock.St.ANSWERED
			and (server or await wait_until(func() -> bool: return note_has("Тебя услышали"), WAIT)), _notes())
	await wait_until(func() -> bool: return not KnockFx.playing(), WAIT)
	Game.time_of_day = _dusk()
	share_put("phrase", true)
	var most: Array = [0]
	await wait_until(func() -> bool:
		if KnockFx.playing():
			most[0] = maxi(int(most[0]), KnockFx.live.taps.size())
		return KnockFx.busy(), 20.0)
	ok("хост: три удара клиента — одна фраза", int(most[0]) == 3, "%d" % int(most[0]))
	await barrier("phrase", -1, 40.0)
	# Версии жителей: счёт общий, послушать может каждый.
	UI.hud.clear_notes()
	var first: String = Game.village_talk(p0, Village.ELDER)
	var second: String = first if server else Game.village_talk(player, Village.ELDER)
	var again: String = Game.village_talk(p0, Village.ELDER)
	ok("хост: Бабушка рассказала свою версию каждому, а в счёте она одна", first == Knock.THEORIES[Village.ELDER]
			and second == first and again != first and Game.knock.told_count() == 1, "%s | %s | %s" % [first, second, again])
	if not server:
		ok("хост: счёт версий виден и тому, кто не спрашивал", note_has("Версий собрано: 1 из 6"), _notes())
	Tech.read_chapter(Knock.DIARY)
	await barrier("heard", -1, 30.0)
	# Утро: росток под колокольчиком.
	_set_day(3, 0.3)
	ok("хост: утро — под колокольчиком подарок", await wait_until(func() -> bool: return Game.knock.state == Knock.St.GIFT, 4.0))
	ok("клиент снова у колокольчика", await teleport_proxy(p0, _at_bell(), 6.0))
	var had: int = player.inv.count_of(IDs.I.LIGHT_BUD)
	UI.hud.clear_notes()
	await barrier("gift")
	await barrier("taken", -1, 40.0)
	var own: int = player.inv.count_of(IDs.I.LIGHT_BUD) - had
	ok("хост: подарок взял клиент — росток у него", Game.knock.state == Knock.St.DONE and p0.inv.count_of(IDs.I.LIGHT_BUD) == 1)
	if server:
		ok("сервер: «серверу» росток не достался", own == 0, "%d" % own)
	else:
		ok("хост: и хозяину такой же, в ленте — кто его раздал", own == 1 and note_has("%s раздаёт подарки" % p0.nick), _notes())
	# Лампа у клиента мигнула позывным: ответ снизу видят оба.
	await wait_until(func() -> bool: return not KnockFx.playing(), WAIT)
	Game.knock.rang = Game.day_number   # колокольчик этим вечером уже звонил
	Game.time_of_day = _dusk()
	for k in 2:
		Game.knock.lamp_called(p0.global_position)
		await wait_until(func() -> bool: return not KnockFx.playing(), WAIT)
		await wait(Knock.LAMP_GAP)
	ok("хост: лампе ответили снизу, а слова об этом — у каждого свои", Game.knock.lamp == (0 if server else Game.day_number),
			str(Game.knock.lamp))
	await barrier("lamp", -1, 40.0)
	await barrier("done", -1, 40.0)
	share_clear(["phrase", "server"])
	await wait_exit([0], 20.0)
	await _home(seed0)


func _home(seed0: int) -> void:
	Knock.staged = false
	Game.time_of_day = 0.3
	Net.session["biome"] = Biomes.MEADOW
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.12)


func run_client(i: int) -> void:
	Knock.staged = true
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — луг с двором" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.yard_stands(), World.biome)
	var knock: Knock = Game.knock
	var server: bool = share_get("server") == true
	if not server:
		ok("c%d: вошёл посреди вечера — снизу уже стучат, карточка зовёт к колокольчику" % i, knock.state == Knock.St.CALLED
				and String(knock.call_card(player).get("text", "")) == "Ответь на стук", "%d, %s" % [knock.state, str(knock.call_card(player))])
	UI.hud.clear_notes()
	await barrier("in")
	var bell: YardBell = World.yard_bell
	var nb: YardNeighbour = World.yard_neighbour
	var line: String = "зазвонил сам" if server else "Снизу опять стучат"
	var rang: bool = await wait_until(func() -> bool: return KnockFx.playing(), WAIT)
	ok("c%d: вечер — колокольчик звонит сам и у клиента, Пушок: «Это не я звонил»" % i, rang
			and await wait_until(func() -> bool: return note_has(line) and note_has("Это не я звонил"), 3.0)
			and nb.say_text == HUD.device_words(Tr.shown(Knock.PUSHOK_CALL)), _notes())
	ok("c%d: карточка зовёт к колокольчику" % i, await wait_until(func() -> bool:
		return not knock.call_card(player).is_empty(), 3.0), "говорили %d, смена %d" % [knock.said, Game.day_number])
	await wait_until(func() -> bool: return not KnockFx.playing(), WAIT)
	await barrier("called")
	await barrier("bell")
	var near: bool = await wait_until(func() -> bool: return YardBell.near(player.global_position) == bell, WAIT)
	aim(bell.bell_center())
	var hinted: bool = await wait_until(func() -> bool: return knock.bell_hint() == Knock.HINT_ANSWER, 3.0)
	UI.hud.clear_notes()
	nb.say_t = 0.0
	await _press_e()
	ok("c%d: E у колокольчика — удар ложится в ответ, Пушок не перебивает" % i, near and hinted
			and await wait_until(func() -> bool: return KnockFx.playing() and KnockFx.live.taps.size() == 1, WAIT)
			and knock.state == Knock.St.ANSWERED and nb.say_t <= 0.0, "рядом %s, плашка %s, состояние %d" % [near, hinted, knock.state])
	ok("c%d: снизу повторили — тебя услышали" % i, await wait_until(func() -> bool:
		return note_has("Тебя услышали") and note_has("Он тебя услышал"), WAIT), _notes())
	ok("c%d: Пушок и карточка посылают к дневнику Первой семёрки" % i, note_has("Ищи конверт над терминалом")
			and String(knock.call_card(player).get("text", "")) == "Прочитай терминал", str(knock.call_card(player)))
	await barrier("answered")
	await wait_until(func() -> bool: return share_get("phrase") != null and not KnockFx.playing(), WAIT)
	for k in 3:   # у хоста затянулся кадр — короткое нажатие пропало: жмём ещё раз, пока внизу слушают
		await _press_e()
		if not await wait_until(func() -> bool: return KnockFx.playing() and KnockFx.live.taps.size() > k, 0.3):
			await _press_e()
	var phrase: bool = await wait_until(func() -> bool: return KnockFx.playing() and KnockFx.live.taps.size() == 3, 4.0)
	ok("c%d: три удара подряд — одна фраза, и снизу её повторяют" % i, phrase
			and await wait_until(func() -> bool: return KnockFx.playing() and KnockFx.live.score.size() == 6, 4.0),
			"ударов %d" % (KnockFx.live.taps.size() if KnockFx.playing() else -1))
	UI.hud.clear_notes()
	await barrier("phrase")
	ok("c%d: Бабушка рассказала — счёт версий в ленте, больше к ней карточка не зовёт" % i, await wait_until(func() -> bool:
		return note_has("Версий собрано: 1 из 6") and knock._ask_step().is_empty(), WAIT), _notes())
	ok("c%d: дневник прочли в команде — туда больше не зовём, а конверты — над другими главами" % i,
			await wait_until(func() -> bool:
		return Tech.is_chapter_read(Knock.DIARY) and knock.diary_cell().x < 0 and knock.diary_goes_on(), WAIT),
			str(Tech.read_chapters))
	UI.hud.clear_notes()
	await barrier("heard")
	await barrier("gift")
	ok("c%d: утро — под колокольчиком светится подарок" % i, await wait_until(func() -> bool:
		return knock.gift_waits() and note_has("что-то светится"), WAIT), _notes())
	# Снизу ещё отвечают на вечерние удары — E ждёт: звон не перебивает.
	near = await wait_until(func() -> bool:
		return YardBell.near(player.global_position) == bell and not KnockFx.playing() and knock.bell_hint() == Knock.HINT_GIFT, WAIT)
	aim(bell.bell_center())
	await wait(0.3)
	await _press_e()
	ok("c%d: E — росток света в рюкзаке, подарка под колокольчиком больше нет" % i, near and await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and knock.state == Knock.St.DONE and note_has("Подарок снизу"), WAIT),
			"ростков %d, состояние %d" % [player.inv.count_of(IDs.I.LIGHT_BUD), knock.state])
	ok("c%d: дальше карточка зовёт посадить росток" % i, String(knock.step(player).get("text", "")) == "Посади росток света",
			str(knock.step(player)))
	UI.hud.clear_notes()
	await barrier("taken")
	clear_input()
	var said: Array = [0]
	var last: Array = [null]
	await wait_until(func() -> bool:
		if KnockFx.playing() and KnockFx.live._for_lamp and KnockFx.live != last[0]:
			last[0] = KnockFx.live
			said[0] = int(said[0]) + 1
		return int(said[0]) == 2 and not KnockFx.playing(), 25.0)
	ok("c%d: лампа мигнула — снизу ответили и у клиента, а слова про это звучат один раз" % i, int(said[0]) == 2
			and knock.lamp == Game.day_number and _notes().count("Лампа мигнула") == 1, "ответов %d | %s" % [said[0], _notes()])
	await barrier("lamp")
	await barrier("done")
	finish()
