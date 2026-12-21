extends ScenarioBase
## Хозяйство, этап 4 (docs/workers.md § 5): почтовая ракета — торговля с другими краями.
##  * рецепт площадки — когда в руках побывал прилавок;
##  * заказы: три края (не свой), три разных товара, тот же день — те же заказы; доверие края
##    делает заказы крупнее; спрос падает на пятую часть за привоз (не ниже 60 %) и растёт на
##    десятую в день (не выше полутора); все три заказа каждый день — не больше 110 % дохода;
##  * первый рассвет площадки — только заказы; товар и два угля в сундуке — на рассвете ракета
##    улетает, на следующем возвращается: рыбки в ящике, письмо хозяину;
##  * без угля не улетает и говорит почему; уголь на старт не уходит в заказ угля;
##  * рыбки из ящика: E хозяина — в кошелёк; копилка рядом — сами в копилку;
##  * работает и без хозяина рядом; вторая площадка закрыта, чужую не забрать; снятая и
##    поставленная заново не начинает день сначала;
##  * сундуков рядом несколько — берёт из всех, ближние первыми: заказ по частям из двух
##    сундуков, уголь из ящика червя (груз червя); сундук дальше шести клеток — не её, но
##    доска знает, что товар в хозяйстве есть, и зовёт донести (чужие сундуки и тайники — не в счёт);
##  * зелье края (ADR-029 § 20): рецепт мира не найден — зелий не просят; найден — раз в
##    MAIL_POTION_EVERY дней первый край дня просит зелья вместо своего товара, строка по E
##    говорит, что зелье варят в котле; зелья в сундуке — ракета увозит их по цене заказа, а
##    вернувшись, привозит письмо края о зелье, а не очередное по кругу;
##  * сохранение и запись сети; подсказки.

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	await wait(0.3)
	_recipe()
	_rules()
	_marks()
	await _first_day()
	await _flight()
	await _fuel_and_till()
	await _full_cashbox()
	await _owners()
	await _many_chests()
	await _potions()
	_net_and_save()
	_hints()
	_cleanup()
	finish()


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Значок края на доске (аудит декабря 2026, § 15): у каждого края котолёта свой, 7×7 и все
## разные. Край без значка (новый) рисуется прежним квадратиком — о нём строка в журнале прогона.
func _marks() -> void:
	var six: Array = Array(Biomes.ORDER)
	var seen: Dictionary = {}
	var shaped: bool = true
	for b in six:
		var pat: Array = Biomes.MARKS.get(b, [])
		shaped = shaped and pat.size() == 7 and "".join(pat).replace(".", "") != ""
		for row in pat:
			shaped = shaped and String(row).length() == 7
		seen["/".join(pat)] = true
	ok("у каждого края свой значок 7×7 на доске почты: дерево, снежинка, гриб, домик, горы, пламя, ель",
			shaped and seen.size() == six.size(), "разных значков %d из %d" % [seen.size(), six.size()])
	for b in Biomes.ORDER:
		if not Biomes.MARKS.has(b):
			print("  [почта] у края «%s» значка нет — на доске квадратик его цвета" % b)


func _pad() -> MailPad:
	return World.machines.get(Vector2i(_bx + 6, _row)) as MailPad


func _chest() -> Chest:
	return World.machines.get(Vector2i(_bx + 7, _row)) as Chest


func _mail() -> Dictionary:
	return Mail.state(_uid)


## Строка заказа почты с вещью id на доске хозяйства ("" — нет такой).
func _board_text(id: int) -> String:
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if int(r["icon"]) == id and String(r.get("place", "")) != "":
				return String(r["text"])
	return ""


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


## Новый рассвет: смена на одну больше, площадка успевает обработать.
func _dawn() -> void:
	Game.day_number += 1
	await wait(0.8)


# ------------------------------------------------------------------ РЕЦЕПТ И ПРАВИЛА

func _recipe() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.MAIL_PAD)
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.STALL)
	player.inv.seen_items.erase(IDs.I.MAIL_PAD)
	ok("рецепт почтовой площадки закрыт, пока не было прилавка", not r.is_empty() and not DB.recipe_unlocked(r, player))
	player.inv.mark_seen(IDs.I.STALL)
	ok("прилавок в руках открывает почтовую площадку", DB.recipe_unlocked(r, player))
	player.inv.seen_items = seen


func _rules() -> void:
	var here: String = World.biome
	var a: Array = Mail.make_orders(777, here, {})
	var b: Array = Mail.make_orders(777, here, {})
	var biomes: Dictionary = {}
	var items: Dictionary = {}
	var fair: bool = a.size() == Balance.MAIL_ORDERS and a == b
	for o in a:
		biomes[String(o[0])] = true
		items[int(o[1])] = true
		var known: bool = false
		for g in Mail.GOODS[String(o[0])]:
			if Biomes.local_item(here, int(g[0])) == int(o[1]) and int(g[1]) == int(o[2]) and int(g[2]) == int(o[3]):
				known = true
		if String(o[0]) == here or not known:
			fair = false
	ok("заказы дня: три других края, три разных товара, тот же день — те же заказы", fair and biomes.size() == 3
			and items.size() == 3, str(a))
	var varied: Dictionary = {}
	for s in 40:
		for o in Mail.make_orders(1000 + s, here, {}):
			varied[int(o[1])] = true
	ok("за сорок дней спрашивают всё, что вообще просят края", varied.size() == Mail.all_items(here).size(),
			"%d из %d" % [varied.size(), Mail.all_items(here).size()])
	# Доверие: с третьего заказа края — на четверть крупнее, с восьмого — в полтора раза.
	var big: Array = []
	for count in [0, 3, 8]:
		var trust: Dictionary = {}
		for bb in Biomes.ORDER:
			trust[bb] = int(count)
		var o2: Array = Mail.make_orders(777, here, trust)[0]
		big.append([int(o2[2]), int(o2[3])])
	var base_n: int = int(big[0][0])
	ok("доверие края растит заказ: с 3 заказов — ×1,25, с 8 — ×1,5", Mail.trust_level(2) == 0 and Mail.trust_level(3) == 1
			and Mail.trust_level(8) == 2 and int(big[1][0]) == int(ceil(float(base_n) * 1.25)) and int(big[1][1]) == 5
			and int(big[2][0]) == int(ceil(float(base_n) * 1.5)) and int(big[2][1]) == 6, str(big))
	# Спрос.
	var m: float = 1.0
	for k in 12:
		m = Mail.demand_drop(m)
	var up: float = 1.0
	for k in 12:
		up = Mail.demand_rise(up)
	ok("спрос: привоз — минус пятая часть, но не ниже 60 %; простой — плюс десятая в день, не выше полутора",
			is_equal_approx(Mail.demand_drop(1.0), 0.8) and is_equal_approx(m, Balance.MAIL_DEMAND_MIN)
			and is_equal_approx(Mail.demand_rise(1.0), 1.1) and is_equal_approx(up, Balance.MAIL_DEMAND_MAX)
			and Mail.payout(4, 0.6) == 2 and Mail.payout(4, 1.5) == 6 and Mail.payout(1, 0.6) == 1)
	# Каждый третий день — цена держится; каждый день — падает до пола.
	var third: float = 1.0
	for day in 30:
		third = Mail.demand_drop(third) if day % 3 == 0 else Mail.demand_rise(third)
	ok("возишь товар раз в три дня — цена держится у обычной", third > 0.85 and third <= 1.1, "%.2f" % third)
	var top: int = 0
	for g in Mail.GOODS[Biomes.SNOW]:
		top = maxi(top, int(floor(float(int(g[2])) * float(Balance.MAIL_TRUST_K[2]))))
	ok("все три заказа каждый день при полном доверии — не больше 110 % обычного дохода (19 рыбок)",
			float(top * Balance.MAIL_ORDERS) <= 19.0 * 1.1, "%d рыбок" % (top * Balance.MAIL_ORDERS))
	var texts: bool = true
	for bb in Biomes.ORDER:
		if not Mail.TO.has(bb) or not Mail.FROM.has(bb) or (Mail.LETTERS.get(bb, []) as Array).size() < 4 \
				or (Mail.GOODS.get(bb, []) as Array).size() != 3:
			texts = false
	ok("у каждого края — три товара, имя «кому» и «откуда» и четыре письма", texts and Mail.letter(Biomes.SNOW, 5) == Mail.letter(Biomes.SNOW, 1))


# ------------------------------------------------------------------ ПЛОЩАДКА

func _first_day() -> void:
	var pad: MailPad = _place("Mail", 6) as MailPad
	await wait(0.8)
	ok("площадка поставлена: хозяин — герой, на доске три заказа, ракета дома", pad != null and pad.is_owner(player)
			and pad.orders.size() == Balance.MAIL_ORDERS and not pad.away and int(_mail()["day"]) == Game.day_number,
			str(pad.orders))
	ok("без сундука площадка зовёт его поставить", pad.why == MailPad.Why.NO_CHEST and pad.logic_hint().contains("сундук"),
			pad.logic_hint())
	var chest: Chest = _place("Chest", 7) as Chest
	await wait(0.7)
	ok("с сундуком рядом почта готова", chest != null and pad.why == MailPad.Why.READY
			and pad.logic_hint() == "[E] — почта: что просят другие края", pad.logic_hint())
	# Заказы — известные: проверяем дальше по ним.
	_mail()["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 4], [Biomes.HELL, IDs.I.LAMP, 7, 4], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 4]]
	await wait(0.7)
	player.global_position = World.cell_to_world(Vector2i(_bx + 5, _row))
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(pad.global_position)
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)
	ok("E у площадки говорит первый заказ: кому, что, сколько заплатят и куда класть", String(tg.get("kind", "")) == Player.ET_STALL
			and note_has("Снегу нужно: Бревно × 30 — заплатят 4 рыбки, положи в сундук рядом"), String(tg.get("kind", "")))
	pad.interact(player)
	ok("второе нажатие — второй заказ", note_has("Адскому краю нужно: Фонарь × 7"))
	# Доску заказов видно только вблизи: отошёл — площадка перерисована без неё, вернулся — с ней,
	# хотя на самой площадке ничего не менялось (раньше доска не появлялась, пока не сменится заказ).
	var near: Vector2 = player.global_position
	var draws: Array = [0]
	var count: Callable = func() -> void: draws[0] += 1
	pad.draw.connect(count)
	await wait(0.3)
	var seen0: bool = pad._board_shown() and pad._board_near
	var lift0: float = pad.mark_lift()
	draws[0] = 0
	player.global_position = near + Vector2(float((Balance.MAIL_BOARD_CELLS + 4) * World.TILE), 0.0)
	await wait(0.3)
	var away_draws: int = draws[0]
	var hidden: bool = not pad._board_shown() and not pad._board_near
	var lift1: float = pad.mark_lift()
	draws[0] = 0
	player.global_position = near
	player.vel = Vector2.ZERO
	await wait(0.3)
	pad.draw.disconnect(count)
	ok("герой отошёл — доска заказов убрана, подошёл — нарисована снова, клавиша «E» над ней",
			seen0 and hidden and pad._board_near and away_draws >= 1 and draws[0] >= 1 and lift1 < lift0
			and is_equal_approx(pad.mark_lift(), lift0), "перерисовок %d и %d, «E» на %.0f → %.0f px" % [away_draws, draws[0], lift0, lift1])
	chest.receive_item(IDs.I.LOG, 31)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	await wait(0.7)
	ok("товар в сундуке — заказ на доске отмечен готовым", (int(pad.orders[0][4]) & MailPad.OF_READY) != 0
			and (int(pad.orders[1][4]) & MailPad.OF_READY) == 0 and Tr.shown(pad.info_lines()[0]).contains("уже лежит в сундуке"),
			str(pad.orders))
	aim(player.global_position + Vector2(0.0, -60.0))


func _flight() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	await _dawn()
	ok("рассвет: ракета забрала заказ и два угля и улетела", bool(_mail()["away"]) and pad.away
			and chest_count(chest, IDs.I.LOG) == 1 and chest_count(chest, IDs.I.COAL) == 0 and int(_mail()["due"]) == 4
			and note_has("Ракета улетела: Снегу — Бревно × 30"), "брёвен %d, угля %d, везёт %d" % [
			chest_count(chest, IDs.I.LOG), chest_count(chest, IDs.I.COAL), int(_mail()["due"])])
	ok("в пути: подсказка и взлёт", pad.logic_hint() == "[E] — ракета в пути, вернётся на рассвете" and pad._fly_t > 0.0 and pad._fly_up)
	ok("спрос: на брёвна упал на пятую часть, остальное подорожало на десятую",
			is_equal_approx(Mail.demand(_mail(), IDs.I.LOG), 0.8) and is_equal_approx(Mail.demand(_mail(), IDs.I.LAMP), 1.1))
	ok("доверие Снега выросло, на доске — новые заказы", int(_mail()["trust"].get(Biomes.SNOW, 0)) == 1
			and int(_mail()["day"]) == Game.day_number and pad.orders.size() == Balance.MAIL_ORDERS)
	# Возвращение: рыбки в ящике, письмо. Сундук пуст — второй раз не улетает.
	_empty(chest)
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	await _dawn()
	ok("следующий рассвет: ракета вернулась с рыбками и письмом, рыбки в почтовом ящике", not bool(_mail()["away"])
			and int(_mail()["till"]) == 4 and pad.till == 4 and note_has("Почтовая ракета вернулась: 4 рыбки")
			and note_has("Письмо из Снега: «%s»" % Mail.letter(Biomes.SNOW, 0)), "в ящике %d" % int(_mail()["till"]))
	ok("в ящике рыбки — подсказка зовёт забрать", pad.logic_hint() == "[E] — забрать рыбки из ящика: 4", pad.logic_hint())
	pad.interact(player)
	ok("E хозяина забирает рыбки в кошелёк", Profile.read_fish() == f0 + 4 and int(_mail()["till"]) == 0 and pad.till == 0
			and note_has("Из почтового ящика — в кошелёк: 4 рыбки"), "%d → %d" % [f0, Profile.read_fish()])
	Game.fish_in_scenario = false


func _fuel_and_till() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	# Товар есть, угля нет — не улетает и говорит почему.
	_mail()["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 4], [Biomes.HELL, IDs.I.LAMP, 7, 4], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 4]]
	chest.receive_item(IDs.I.LOG, 30)
	await _dawn()
	ok("товар есть, угля на старт нет — ракета не улетела, товар цел, сказано почему", not bool(_mail()["away"])
			and chest_count(chest, IDs.I.LOG) == 30 and note_has("на старт нужно %d угля" % Balance.MAIL_FUEL))
	# Уголь на старт не уходит в заказ угля.
	_mail()["orders"] = [[Biomes.MOUNTAINS, IDs.I.COAL, 20, 4], [Biomes.SNOW, IDs.I.LOG, 30, 4], [Biomes.HELL, IDs.I.LAMP, 7, 4]]
	chest.receive_item(IDs.I.COAL, 21)
	ok("угля 21: на заказ в 20 и старт не хватает — заказ угля не готов", Mail.ready(_mail()["orders"], chest) == [false, true, false])
	# Строка заказа угля говорит про уголь на старт: иначе «уголь × 20» при двадцати углях в
	# сундуке не готов непонятно почему (стенд завода, декабрь 2026).
	pad._refresh()
	var coal_line: String = Tr.shown(pad.info_lines()[0])
	var coal_row: String = _board_text(IDs.I.COAL)
	# По E — своей строкой ленты (на телефоне с ней заказ угля от мира не влезал в три ряда),
	# на доске хозяйства — хвостом строки, как раньше.
	var fuel_line: String = "Ракете на старт нужно ещё %d угля." % Balance.MAIL_FUEL
	var fuel_note: String = "(и ещё %d угля на старт)" % Balance.MAIL_FUEL
	ok("заказ угля не готов — строка по E и доска хозяйства говорят, что ракете нужен ещё уголь на старт",
			coal_line.ends_with(" " + fuel_line) and coal_row.contains(fuel_note), "%s | %s" % [coal_line, coal_row])
	chest.receive_item(IDs.I.COAL, 1)
	ok("угля 22 — хватает и на заказ, и на старт", Mail.ready(_mail()["orders"], chest) == [true, true, false])
	pad._refresh()
	ok("заказ угля готов — про уголь на старт не говорит", not Tr.shown(pad.info_lines()[0]).contains(fuel_line)
			and not _board_text(IDs.I.COAL).contains(fuel_note), Tr.shown(pad.info_lines()[0]))
	# Копилка рядом: рыбки из ящика идут в неё сами.
	var pail: FishPail = _place("Pail", 4) as FishPail
	var m_coal: float = Mail.demand(_mail(), IDs.I.COAL)
	var m_log: float = Mail.demand(_mail(), IDs.I.LOG)
	await _dawn()
	var due: int = int(_mail()["due"])
	ok("два заказа улетели одним рейсом: плата за оба, каждый — по своему спросу (уголь давно не возили — дороже)",
			bool(_mail()["away"]) and due == Mail.payout(4, m_coal) + Mail.payout(4, m_log) and m_coal > 1.2 and m_log < m_coal
			and chest_count(chest, IDs.I.COAL) == 0 and chest_count(chest, IDs.I.LOG) == 0,
			"везёт %d, спрос: уголь %.1f, брёвна %.1f" % [due, m_coal, m_log])
	# Хозяин далеко — ракета всё равно возвращается, рыбки сами ложатся в копилку.
	var home: Vector2 = player.global_position
	player.global_position = home + Vector2(float(60 * World.TILE), 0.0)
	await _dawn()
	ok("хозяин далеко: ракета вернулась, рыбки сами легли в копилку рядом", not bool(_mail()["away"]) and pail.fish == due
			and int(_mail()["till"]) == 0, "в копилке %d, в ящике %d" % [pail.fish, int(_mail()["till"])])
	player.global_position = home
	player.vel = Vector2.ZERO
	# Пустой сундук — никуда не летит и никого не дёргает.
	var notes0: int = UI.hud.notes.size()
	await _dawn()
	var told: bool = false
	for i in range(notes0, UI.hud.notes.size()):
		if String(UI.hud.notes[i].get("text", "")).contains("акет"):
			told = true
	ok("в сундуке пусто — ракета стоит и хозяина не дёргает", not bool(_mail()["away"]) and not told)
	pail.fish = 0
	remove_machine(pail.cell)


func _full_cashbox() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	var st: Dictionary = _mail()
	var kept: Dictionary = st.duplicate(true)
	var opening: int = Balance.MAIL_TILL - 2
	var payment: int = 7
	var barter: int = 3
	var orders: Array = [[Biomes.SNOW, IDs.I.LOG, 30, 4]]
	st["away"] = true
	st["due"] = payment
	st["from"] = [Biomes.SNOW]
	st["orders"] = orders
	st["till"] = opening
	chest.receive_item(IDs.I.LOG, 30)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	await _dawn()
	ok("при полной кассе новый рейс не тратит груз и уголь", not st["away"]
			and chest_count(chest, IDs.I.LOG) == 30 and chest_count(chest, IDs.I.COAL) == Balance.MAIL_FUEL)
	ok("из семи рыбок две сразу в ящике, пять ждут места", st["till"] == Balance.MAIL_TILL
			and st.get("waiting", 0) == 5 and Farm.ledger_of(player)["now"][Farm.LED_MAIL] == 2,
			"в ящике %d, ждут %d" % [st["till"], st.get("waiting", 0)])
	Mail.receive_back(_uid, "Поляна", [], barter)
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	var loaded: Dictionary = Farm.clean(saved["game"]["farm"][_uid])["mail"]
	ok("в сохранении ждут и плата ракеты, и доплата соседа", loaded.get("waiting", 0) == 5
			and loaded.get("barter_waiting", 0) == barter and loaded["till"] == Balance.MAIL_TILL)
	ok("игрок видит причину остановки и что делать", note_has("Почтовый ящик полон")
			and String(FarmBoard._mail(pad)["rows"][0]["text"]).contains("ящик полон"))
	Game.fish_in_scenario = true
	var wallet: int = Profile.read_fish()
	pad.interact(player)
	ok("после выдачи в ящик сразу поступает остаток, доплата не меняет выручку ракеты",
			Profile.read_fish() - wallet == Balance.MAIL_TILL and pad.till == 8
			and Farm.ledger_of(player)["now"][Farm.LED_MAIL] == payment)
	pad.interact(player)
	pad._refresh()
	ok("всё заработанное получено один раз", Profile.read_fish() - wallet == opening + payment + barter
			and st["till"] == 0 and st.get("waiting", 0) == 0 and st.get("barter_waiting", 0) == 0,
			"получено %d из %d" % [Profile.read_fish() - wallet, opening + payment + barter])
	Game.fish_in_scenario = false
	st["orders"] = orders
	await _dawn()
	ok("после освобождения места ближайший готовый рейс снова увозит заказ", st["away"] and chest.is_empty())
	# На рассвете рядом есть место в казне: полный ящик не останавливает рабочую цепочку.
	var pail: FishPail = _place("Pail", 4) as FishPail
	st["orders"] = orders
	st["till"] = Balance.MAIL_TILL
	st["away"] = false
	st["due"] = 0
	st["from"] = []
	chest.receive_item(IDs.I.LOG, 30)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	await _dawn()
	ok("копилка освободила полный ящик и ракета не пропустила рейс", pail.fish > 0
			and st["till"] + pail.fish == Balance.MAIL_TILL and st["away"] and chest.is_empty())
	pail.fish = 0
	remove_machine(pail.cell)
	_empty(chest)
	kept["day"] = Game.day_number
	Farm.state(_uid)["mail"] = kept
	pad._refresh()


func _owners() -> void:
	var pad: MailPad = _pad()
	var spare: MailPad = _place("Mail", 10) as MailPad
	await wait(0.8)
	ok("вторая площадка того же хозяина закрыта", spare.why == MailPad.Why.SPARE and pad.why == MailPad.Why.READY
			and spare.logic_hint().contains("закрыта") and spare.orders.is_empty(), spare.logic_hint())
	remove_machine(spare.cell)
	# Снял с рыбками в ящике — рыбки хозяину; поставил заново — день и заказы те же.
	_mail()["till"] = 7
	var kept: Array = (_mail()["orders"] as Array).duplicate(true)
	Game.fish_in_scenario = true
	var f0: int = Profile.read_fish()
	pad.dismantle()
	await wait(0.2)
	ok("снял площадку — рыбки из ящика в кошельке хозяина", Profile.read_fish() == f0 + 7 and int(_mail()["till"]) == 0,
			"%d → %d" % [f0, Profile.read_fish()])
	Game.fish_in_scenario = false
	var again: MailPad = _place("Mail", 6) as MailPad
	await wait(0.8)
	ok("поставил заново — день не начался сначала: заказы и доверие те же", _mail()["orders"] == kept
			and int(_mail()["trust"].get(Biomes.SNOW, 0)) >= 2 and again.orders.size() == Balance.MAIL_ORDERS, str(_mail()["orders"]))
	again.owner_uid = _uid + 7
	again.owner_nick = "Мурзик"
	ok("чужую площадку не забрать", Tr.shown(again.pickup_denied_for(player)).contains("Мурзик") and not again.mine(player))
	again.owner_uid = _uid
	var nobody: MailPad = MachineBase.create("Mail") as MailPad
	ok("ничья площадка так и говорит", nobody.why == MailPad.Why.NOBODY and nobody.logic_hint().contains("ничья"))
	nobody.free()
	await wait(0.6)


## Сундуков рядом несколько (склад у площадки): почта берёт из всех, ближние первыми, и из
## ящика червя тоже — груз червя уходит почтой без героя. Раньше брала только из ближайшего:
## положил в соседний сундук — «товара нет».
func _many_chests() -> void:
	var pad: MailPad = _pad()
	var near: Chest = _chest()
	var far: Chest = _place("Chest", 8) as Chest
	var box: RequestBox = _place("RequestBox", 5) as RequestBox
	var away: Chest = _place("Chest", 13) as Chest
	_empty(near)
	_mail()["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 4], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 4], [Biomes.HELL, IDs.I.LAMP, 7, 4]]
	near.receive_item(IDs.I.LOG, 12)
	far.receive_item(IDs.I.LOG, 25)
	box.receive_item(IDs.I.COAL, 21)
	away.receive_item(IDs.I.LAMP, 7)
	pad._stock_t = 0
	await wait(0.7)
	var flags: Array = []
	for o in pad.orders:
		flags.append((int(o[4]) & MailPad.OF_READY) != 0)
	ok("брёвна частями в двух сундуках — заказ готов; угля в ящике червя 21 — на заказ и старт мало; фонари в сундуке за семь клеток — не почты",
			flags == [true, false, false] and pad.why == MailPad.Why.READY and Tr.shown(pad.info_lines()[0]).contains("уже лежит в сундуке рядом"),
			"%s, «%s»" % [str(flags), Tr.shown(pad.info_lines()[0])])
	# Фонари ракета не возьмёт, но они лежат в своём сундуке хозяйства: доска зовёт их донести.
	var lamps: Dictionary = (FarmBoard._mail(pad)["rows"] as Array).back()
	ok("фонари в своём сундуке за семь клеток: заказ не готов, но доска знает, что товар в хозяйстве есть",
			_stocked(pad) == [false, false, true]
			and Tr.shown(pad.info_lines()[2]).contains("есть в твоих сундуках, но дальше %d клеток от площадки: донеси" % Balance.WORK_CHEST_CELLS)
			and String(lamps["text"]) == "Фонарь × 7 — есть в сундуках хозяйства: донеси к ракете"
			and int(lamps["mark"]) == FarmBoard.Mark.IDLE, "%s, «%s»" % [str(_stocked(pad)), Tr.shown(pad.info_lines()[2])])
	# Чужой сундук и тайник руин — не запас хозяина.
	away.owner_uid = _uid + 7
	pad._stock_t = 0
	await wait(0.7)
	var alien: Array = _stocked(pad)
	away.owner_uid = _uid
	away.permanent = true
	pad._stock_t = 0
	await wait(0.7)
	var cache: Array = _stocked(pad)
	away.permanent = false
	pad._stock_t = 0
	await wait(0.7)
	ok("чужой сундук и тайник руин запасом хозяйства не считаются", alien == [false, false, false]
			and cache == [false, false, false] and _stocked(pad) == [false, false, true], "%s, %s" % [str(alien), str(cache)])
	box.receive_item(IDs.I.COAL, 1)
	await wait(0.7)
	ok("угля в ящике червя 22 — готов и заказ угля", (int(pad.orders[1][4]) & MailPad.OF_READY) != 0, str(pad.orders))
	var want: int = Mail.payout(4, Mail.demand(_mail(), IDs.I.LOG)) + Mail.payout(4, Mail.demand(_mail(), IDs.I.COAL))
	await _dawn()
	ok("рассвет: брёвна ракета взяла из ближнего сундука и добрала из дальнего, уголь — из ящика червя", bool(_mail()["away"])
			and chest_count(near, IDs.I.LOG) == 0 and chest_count(far, IDs.I.LOG) == 7 and chest_count(box, IDs.I.COAL) == 0
			and chest_count(away, IDs.I.LAMP) == 7 and int(_mail()["due"]) == want,
			"брёвен %d и %d, угля в ящике %d, везёт %d из %d" % [chest_count(near, IDs.I.LOG), chest_count(far, IDs.I.LOG),
			chest_count(box, IDs.I.COAL), int(_mail()["due"]), want])
	# Сундуков не осталось, а ящик червя стоит — площадка сундук не просит.
	remove_machine(near.cell)
	remove_machine(far.cell)
	remove_machine(away.cell)
	await wait(0.7)
	ok("рядом только ящик червя — площадке его хватает", pad.why == MailPad.Why.READY, pad.logic_hint())
	remove_machine(box.cell)
	await wait(0.7)
	ok("ни сундука, ни ящика — зовёт поставить сундук", pad.why == MailPad.Why.NO_CHEST, pad.logic_hint())
	_place("Chest", 7)
	await wait(0.7)


## Зелье края по почте (ADR-029 § 20, решение владельца 19.12 по #908).
func _potions() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	var potion: int = Brew.potion_of(World.biome)
	var brew0: int = Game.brew_state
	Game.brew_state &= ~Game.BREW_KNOWN
	_mail()["potion"] = -1
	_empty(chest)
	var asked: int = 0
	for k in Balance.MAIL_POTION_EVERY + 1:
		await _dawn()
		asked += _potion_rows(potion).size()
	ok("рецепт мира не найден — зелья почтой не просят", asked == 0, "заказов зелья %d" % asked)
	# Рецепт нашли: на ближайшем рассвете первый край дня просит зелья вместо своего товара.
	Game.brew_state |= Game.BREW_KNOWN
	await _dawn()
	var rows: Array = _potion_rows(potion)
	var row: Array = rows[0] if rows.size() == 1 else []
	var first: Array = _mail()["orders"][0]
	ok("рецепт найден — первый край дня просит зелья края: %d за %d рыбки, свой край зелий не просит" % [
			Balance.MAIL_POTION_COUNT, Balance.MAIL_POTION_FISH], row.size() >= 4 and row == first
			and String(row[0]) != World.biome and Mail.GOODS.has(String(row[0])) and int(row[2]) == Balance.MAIL_POTION_COUNT
			and int(row[3]) == Balance.MAIL_POTION_FISH and int(_mail()["potion"]) == Game.day_number,
			str(_mail()["orders"]))
	pad._refresh()
	var line: String = Tr.shown(pad.info_lines()[0])
	ok("строка по E — как у товара, и что зелье варят в котле", line.contains("%s × %d" % [DB.item_name(potion),
			Balance.MAIL_POTION_COUNT]) and line.contains("Зелье варят в котле"), line)
	# Если в ящике выручка с прошлого рейса, первое E заберёт её, а заказ не пролистнёт.
	pad._tell_i = 0
	if pad.till > 0:
		pad.interact(player)
	UI.hud.clear_notes()
	pad.interact(player)
	var told: Array = note_texts()
	ok("одно E — заказ зелья и напоминание о котле отдельными строками ленты", told.size() == 2
			and " ".join(PackedStringArray(told)) == line and String(told[1]).begins_with("Зелье варят в котле")
			and fits_feed(String(told[0])) and fits_feed(String(told[1])), " | ".join(PackedStringArray(told)))
	# Зелья в сундуке — на рассвете ракета их увозит.
	var land: String = String(row[0]) if not row.is_empty() else ""
	var trust0: int = int(_mail()["trust"].get(land, 0))
	chest.receive_item(potion, Balance.MAIL_POTION_COUNT)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	await wait(0.7)
	ok("зелья в сундуке — заказ на доске отмечен готовым", (int(pad.orders[0][4]) & MailPad.OF_READY) != 0, str(pad.orders))
	# Готовому заказу напоминание о котле ни к чему: зелья уже сварены и лежат (#908).
	var ready_line: String = Tr.shown(pad.info_lines()[0])
	ok("у готового заказа зелья — «уже лежит в сундуке», без напоминания о котле",
			ready_line.contains("уже лежит в сундуке") and not ready_line.contains("Зелье варят в котле"), ready_line)
	await _dawn()
	ok("рассвет: ракета увезла зелья по цене заказа, доверие края выросло", bool(_mail()["away"])
			and chest_count(chest, potion) == 0 and int(_mail()["due"]) == Balance.MAIL_POTION_FISH
			and int(_mail()["trust"].get(land, 0)) == trust0 + 1,
			"зелий %d, везёт %d, доверие %d" % [chest_count(chest, potion), int(_mail()["due"]),
			int(_mail()["trust"].get(land, 0))])
	ok("в пути помнит, что везёт зелье, — и в сохранении", bool(_mail().get("brewed", false))
			and bool(Mail.clean(_mail().duplicate(true))["brewed"]) and not bool(Mail.clean({"brewed": "x"})["brewed"]))
	# Следующий заказ зелья — не раньше чем через MAIL_POTION_EVERY дней после прошлого.
	var days: Array = [_potion_rows(potion).size()]
	UI.hud.clear_notes()
	for k in Balance.MAIL_POTION_EVERY - 1:
		await _dawn()
		days.append(_potion_rows(potion).size())
		if k == 0:
			# Письмо края о зелье (#908): раньше за зелья край отвечал очередным письмом по кругу —
			# «Из твоей посылки вышел мостик через ручей».
			ok("ракета вернулась — письмо края о зелье, а не очередное по кругу", note_has(Mail.POTION_LETTER)
					and not bool(_mail().get("brewed", true)), " | ".join(PackedStringArray(note_texts())))
	var want: Array = []
	for k in Balance.MAIL_POTION_EVERY:
		want.append(1 if k == Balance.MAIL_POTION_EVERY - 1 else 0)
	ok("следующий заказ зелья — через %d дня, не раньше" % Balance.MAIL_POTION_EVERY, days == want, str(days))
	var back: Dictionary = Mail.clean(_mail().duplicate(true))
	ok("день заказа зелья и сам заказ пишутся в сохранение", int(back["potion"]) == int(_mail()["potion"])
			and back["orders"] == _mail()["orders"] and int(Mail.clean({"potion": "x"})["potion"]) <= 0,
			str(back["orders"]))
	Game.brew_state = brew0
	_mail()["potion"] = -1
	_empty(chest)


## Заказы зелья края на доске почты.
func _potion_rows(potion: int) -> Array:
	var out: Array = []
	for o in _mail()["orders"]:
		if int(o[1]) == potion:
			out.append(o)
	return out


## У каких заказов товар есть в сундуках хозяйства, но далеко от площадки (OF_STOCK).
func _stocked(pad: MailPad) -> Array:
	var out: Array = []
	for o in pad.orders:
		out.append((int(o[4]) & MailPad.OF_STOCK) != 0)
	return out


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _net_and_save() -> void:
	var pad: MailPad = _pad()
	pad.away = true
	pad.till = 9
	pad.orders = [[Biomes.SNOW, IDs.I.LOG, 45, 6, MailPad.OF_READY | MailPad.OF_DOWN, Biomes.SNOW],
			[Biomes.HELL, IDs.I.LAMP, 7, 6, MailPad.OF_UP | MailPad.OF_STOCK, Biomes.HELL]]
	var twin: MailPad = MachineBase.create("Mail") as MailPad
	var used: int = twin.apply_net_state(pad.net_state())
	ok("запись сети площадки читается обратно: хозяин, ракета в пути, ящик, заказы", used == pad.net_state().size()
			and twin.owner_uid == Chest.owner_tag(pad.owner_uid) and twin.away and twin.till == 9 and twin.orders == pad.orders
			and twin.why == pad.why, "прочитано %d из %d, %s" % [used, pad.net_state().size(), str(twin.orders)])
	ok("клиент видит взлёт, когда ракета улетела", twin._fly_t > 0.0 and twin._fly_up)
	pad.away = false
	twin._fly_t = 0.0
	twin.apply_net_state(pad.net_state())
	ok("и посадку, когда вернулась", twin._fly_t > 0.0 and not twin._fly_up and not twin.away)
	twin.free()
	var saved = Game.save_state().get("farm", {})
	var back: Dictionary = Farm.clean((saved as Dictionary).get(_uid, {})) if saved is Dictionary else {}
	var mail: Dictionary = back.get("mail", {})
	ok("почта пишется в сохранение мира: заказы, спрос, доверие, клетка площадки", mail.get("orders", []) == _mail()["orders"]
			and int((mail.get("trust", {}) as Dictionary).get(Biomes.SNOW, 0)) == int(_mail()["trust"].get(Biomes.SNOW, 0))
			and is_equal_approx(float((mail.get("demand", {}) as Dictionary).get(IDs.I.LOG, 1.0)), Mail.demand(_mail(), IDs.I.LOG))
			and mail.get("cell") == pad.cell and int(mail.get("day", -1)) == Game.day_number, str(mail))
	ok("мусор в файле почту не ломает", Mail.clean("нет") == Mail.fresh()
			and (Mail.clean({"orders": [["луна", 1, 1, 1], [Biomes.SNOW, 999999, 1, 1], "x"]})["orders"] as Array).is_empty()
			and float(Mail.clean({"demand": {IDs.I.LOG: 9.0}})["demand"][IDs.I.LOG]) == Balance.MAIL_DEMAND_MAX)
	pad._slow_t = 0.0


# ------------------------------------------------------------------ ПОДСКАЗКИ

func _hints() -> void:
	var worst: Array[String] = []
	var probe: MailPad = MachineBase.create("Mail") as MailPad
	for w in [MailPad.Why.READY, MailPad.Why.NO_CHEST, MailPad.Why.SPARE, MailPad.Why.NOBODY]:
		probe.why = int(w)
		worst.append(probe.logic_hint())
	probe.why = MailPad.Why.READY
	probe.away = true
	worst.append(probe.logic_hint())
	probe.free()
	worst.append("[E] — забрать рыбки из ящика: %d" % Balance.MAIL_TILL)
	var cut: Array[String] = []
	for h in worst:
		var full: String = h + " · [X] — забрать"
		if UI.hud._fit_text(full, UI.FONT["body"], 584.0) != full:
			cut.append(full)
	ok("подсказки почты (%d) влезают в плашку ПК целиком" % worst.size(), cut.is_empty(), " | ".join(cut))
	ok("описание площадки — в подсказке предмета", ItemNotes.about(IDs.I.MAIL_PAD).contains("Ракета"))


func _cleanup() -> void:
	for dx in [4, 5, 6, 7, 8, 10, 13]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m != null and is_instance_valid(m):
			if m is Chest:
				_empty(m)
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(Vector2i(_bx + dx, _row))
	Game.farm.clear()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
