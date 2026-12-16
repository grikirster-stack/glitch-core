extends ScenarioBase
## Обмен излишками между мирами (docs/adr/0009-living-universe.md § 7, «Обмен излишками»;
## задача #1078): заказ дня от своего мира другому.
##  * карточка мира с соседом говорит, чего у него в избытке: то, что можно прислать почтой, —
##    когда сверх стартового запаса и того, чего он ждёт сейчас, в сундуке лежит хотя бы партия
##    заказа; самое обильное — первым, не больше двух строк; свой запас он не раздаёт;
##  * карточка соседнего мира читается: чужой ключ и свой блок мира — мимо; спящий мир и мир
##    другой версии излишков не дают;
##  * заказ мира, у соседа которого есть излишек, — с обменом: половину рыбок сосед того мира
##    платит излишком по цене почты, но не больше, чем у него лишнего; тот же товар, что заказан,
##    и заказ в одну рыбку не делятся; на доске — значок излишка, по E и на доске хозяйства — что
##    ещё пришлют; клиенту — в хвосте заказа;
##  * ракета улетела — в посылке записано, кому и чем сосед того мира расплатится;
##  * мир-получатель: сосед принял посылку и сразу отдал излишек из сундука — посылкой хозяину
##    почты того мира; излишка уже нет — отдаёт рыбки; в мире без соседа — тоже рыбки;
##  * мир хозяина почты: излишек ложится в сундук у почтовой площадки (сундука нет — на
##    площадку), рыбки — в почтовый ящик; хозяину сказано, откуда и что;
##  * посылка в тот мир не ушла — часть соседа привозит ракета рыбками;
##  * запись почты помнит заказ с обменом, ящик с излишком и новости.

const FILE: String = "res://worlds/keeper_glade.json"
const GLADE: String = "glade"
const GLADE_NAME: String = "Поляна Попрыгуна"

var _seed0: int = 0
var _dir: String = ""
var _row: int = 0
var _bx: int = 0
var _uid: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	_uid = WormPets.uid_of(player)
	_dir = "user://links_barter_%d/" % OS.get_process_id()
	Links.forced = true
	Links.configure(_dir, "home")
	Links.wipe()
	Links.configure(_dir, "home")
	await _gives_card()
	_read_gives()
	await _orders()
	await _flight()
	await _glade_side()
	await _home_side()
	_unsent()
	_saving()
	_english()
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир", not WorldPack.active() and hash(World.tiles) == plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ ИЗЛИШКИ В КАРТОЧКЕ МИРА

func _gives_card() -> void:
	ok("файл мира с соседом применён", WorldPack.apply_text(FileAccess.get_file_as_string(FILE)) == ""
			and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	var post: KeeperPost = World.keeper_post()
	if post == null or post.chest() == null:
		ok("табличка и сундук соседа стоят", false)
		return
	var box: Chest = post.chest()
	_stock_only(post)
	ok("в сундуке только стартовый запас — излишков в карточке нет", not _card_now(post).has("gives"),
			str(_card_now(post).get("gives")))
	_put(box, IDs.I.STONE, 40)
	var one: Dictionary = _card_now(post)
	ok("камня сверх запаса — 40 (больше партии почты): карточка говорит, что он в избытке",
			one.get("gives") == [["STONE", 40]], str(one.get("gives")))
	_put(box, IDs.I.GLASS, 30)
	_put(box, IDs.I.LOG, 50)
	_put(box, IDs.I.RUBBER, 9)
	var many: Dictionary = _card_now(post)
	ok("излишков больше двух — в карточке два самых обильных; резины лишней меньше партии — её нет",
			many.get("gives") == [["LOG", 50], ["STONE", 40]], str(many.get("gives")))
	# Чего он ждёт сейчас, он не раздаёт: брёвен ждёт 30 — лишних остаётся 20, меньше партии.
	post.asks = [[IDs.I.LOG, 30]]
	var asked: Dictionary = _card_now(post)
	ok("чего он ждёт сейчас, в излишек не идёт", asked.get("gives") == [["STONE", 40], ["GLASS", 30]]
			and post.spare_of(IDs.I.LOG) == 20, str(asked.get("gives")))
	post.asks = []
	_stock_only(post)


# ------------------------------------------------------------------ КАРТОЧКА СОСЕДНЕГО МИРА

func _read_gives() -> void:
	WorldPack.clear()
	_make()
	_glade_card([["RUBBER", 6]], [["STONE", 40], ["ЧУЖОЕ", 3], ["CUSTOM_0", 2]])
	var c: Dictionary = Links.neighbor(GLADE, true)
	ok("карточка соседнего мира: чего у соседа в избытке; чужой ключ и свой блок мира — мимо",
			c.get("gives") == [[IDs.I.STONE, 40]] and Links.gives_of(GLADE) == [[IDs.I.STONE, 40]], str(c.get("gives")))
	_glade_card([["RUBBER", 6]], [["STONE", 40]], 0.0)
	var asleep: Array = Links.gives_of(GLADE)
	_glade_card([["RUBBER", 6]], [["STONE", 40]], -1.0, Net.PROTO + 1)
	var other: Array = Links.gives_of(GLADE)
	ok("спящий мир и мир другой версии излишков не дают", asleep.is_empty() and other.is_empty(),
			"%s %s" % [str(asleep), str(other)])
	# Цена почты: 30 камней — 4 рыбки; половина двух рыбок — одна, за неё — 8 камней.
	_glade_card([["RUBBER", 6]], [["STONE", 40]])
	var half: Array = Mail.barter(GLADE, IDs.I.RUBBER, 2)
	var tiny: Array = Mail.barter(GLADE, IDs.I.RUBBER, 1)
	var same: Array = Mail.barter(GLADE, IDs.I.STONE, 4)
	_glade_card([["RUBBER", 6]], [["RUBBER", 40], ["STONE", 40]])
	var skip: Array = Mail.barter(GLADE, IDs.I.RUBBER, 2)
	_glade_card([["RUBBER", 6]], [["STONE", 5]])
	var short: Array = Mail.barter(GLADE, IDs.I.RUBBER, 2)
	ok("обмен по цене почты: половина рыбок — излишком; одна рыбка не делится; тот же товар — мимо; лишнего мало — обмена нет",
			half == [IDs.I.STONE, 8, 1] and tiny.is_empty() and same.is_empty() and skip == [IDs.I.STONE, 8, 1]
			and short.is_empty(), "%s | %s | %s | %s | %s" % [str(half), str(tiny), str(same), str(skip), str(short)])
	# Мелкие партии: целым числом вещей цену не набрать — заводной котик за рыбку стоил бы вдвое
	# дороже почты, таким излишком не платят; за две рыбки — уже по цене.
	var clock: Array = Mail.world_good(IDs.I.CLOCKWORK)
	var ember: Array = Mail.world_good(IDs.I.EMBER)
	_glade_card([["RUBBER", 6]], [["CLOCKWORK", 9]])
	var clock_one: Array = Mail.barter(GLADE, IDs.I.RUBBER, 2)
	var clock_two: Array = Mail.barter(GLADE, IDs.I.RUBBER, 4)
	ok("мелкая партия: целым числом вещей цену не набрать — этим излишком не платят",
			Mail.barter_n(clock, 1) == 0 and Mail.barter_n(clock, 2) == 1 and Mail.barter_n(ember, 1) == 0
			and Mail.barter_n(ember, 3) == 2 and clock_one.is_empty() and clock_two == [IDs.I.CLOCKWORK, 1, 2],
			"%s | %s" % [str(clock_one), str(clock_two)])
	_glade_card([["RUBBER", 6]], [["STONE", 40]])
	var o: Array = Mail.world_order(777, {}, [])
	_glade_card([["RUBBER", 40]], [["STONE", 40]])
	var big: Array = Mail.world_order(777, {Mail.WORLD + GLADE: 8}, [])
	_glade_card([["RUBBER", 6]], [])
	var plain: Array = Mail.world_order(777, {}, [])
	ok("заказ мира с обменом: в строке рыбки без части соседа и чем он расплатится; без излишков — как раньше",
			o == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 1, IDs.I.STONE, 8, 1]
			and big == [Mail.WORLD + GLADE, IDs.I.RUBBER, 15, 3, IDs.I.STONE, 23, 3]
			and plain == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2], "%s | %s | %s" % [str(o), str(big), str(plain)])


# ------------------------------------------------------------------ ЗАКАЗ С ОБМЕНОМ НА ПОЧТЕ

func _orders() -> void:
	var base: int = stand_in_corridor(1)
	_row = base - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	_glade_card([["RUBBER", 6]], [["STONE", 40]])
	var pad: MailPad = _place("Mail", 6) as MailPad
	_place("Chest", 7)
	await wait(0.9)
	var st: Dictionary = Mail.state(_uid)
	var orders: Array = st["orders"]
	var last: Array = orders[orders.size() - 1] if not orders.is_empty() else []
	ok("последний заказ дня — от мира, с обменом: резина за рыбку и камень соседа",
			last == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 1, IDs.I.STONE, 8, 1], str(orders))
	var row: Array = pad.orders[pad.orders.size() - 1] if not pad.orders.is_empty() else []
	var lines: PackedStringArray = PackedStringArray()
	for raw in pad.info_lines():
		lines.append(Tr.shown(raw))   # строки E — Tr.pack: их переводит тот, кому их говорят
	var stone: String = DB.item_name(IDs.I.STONE)
	ok("на доске площадки — что ещё пришлют; по E — из чьих излишков", row.size() == 8 and int(row[6]) == IDs.I.STONE
			and int(row[7]) == 8 and lines.size() > 2 and lines[2].contains("И ещё пришлют из его излишков: %s × 8." % stone),
			lines[2] if lines.size() > 2 else str(lines))
	var board: Dictionary = FarmBoard._mail(pad)
	var pay: String = ""
	for r in board["rows"]:
		if int(r["icon"]) == IDs.I.RUBBER:
			pay = String(r["num"])
	ok("доска хозяйства: в оплате — и рыбки, и излишек соседа", pay.contains("+ %s × 8" % stone), pay)
	var copy: MailPad = MailPad.new()
	var read: int = copy.apply_net_state(pad.net_state())
	var client_row: Array = copy.orders[copy.orders.size() - 1] if not copy.orders.is_empty() else []
	copy.free()
	ok("клиенту — излишек и сколько его в хвосте заказа", read > 0 and client_row.size() == 8
			and String(client_row[0]) == Mail.WORLD and int(client_row[6]) == IDs.I.STONE and int(client_row[7]) == 8,
			str(client_row))


func _flight() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	if pad == null or chest == null:
		ok("площадка и сундук стоят", false)
		return
	chest.receive_item(IDs.I.RUBBER, 6)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	_glade_card([["RUBBER", 6]], [["STONE", 40]])
	Game.day_number += 1
	await wait(0.9)
	var st: Dictionary = Mail.state(_uid)
	var files: Array = _parcel_files(GLADE)
	var parcel: Dictionary = {}
	if files.size() == 1:
		parcel = JSON.parse_string(FileAccess.get_file_as_string(_dir + "parcels/%s/%s" % [GLADE, files[0]]))
	var back: Dictionary = parcel.get("back", {})
	ok("рассвет: ракета увезла резину; в посылке — кому и чем сосед того мира расплатится", bool(st["away"])
			and files.size() == 1 and int(back.get("uid", -1)) == _uid and String(back.get("item", "")) == "STONE"
			and int(back.get("n", 0)) == 8 and int(back.get("fish", 0)) == 1, "посылок %d: %s" % [files.size(), str(parcel)])
	ok("ракета привезёт рыбки без части соседа", int(st["due"]) == 1, "due %d" % int(st["due"]))


# ------------------------------------------------------------------ МИР-ПОЛУЧАТЕЛЬ

func _glade_side() -> void:
	ok("файл мира получателя применён", WorldPack.apply_text(FileAccess.get_file_as_string(FILE)) == "")
	_make()
	_hold_intake()
	await wait(0.4)
	var post: KeeperPost = World.keeper_post()
	if post == null or post.chest() == null:
		ok("сосед получателя стоит", false)
		return
	var box: Chest = post.chest()
	_stock_only(post)
	_put(box, IDs.I.STONE, 40)
	var stone0: int = chest_count(box, IDs.I.STONE)
	var rubber0: int = chest_count(box, IDs.I.RUBBER)
	# Тот же процесс становится «Поляной Попрыгуна» — только теперь, когда сундук сосчитан.
	Links.configure(_dir, GLADE)
	post._world_gives_ms = -1000000   # служба «home» уже спрашивала его карточку — без кэша
	Links.write_card()
	var card: Dictionary = Links.parse_card(FileAccess.get_file_as_string(_dir + "worlds/%s.json" % GLADE), GLADE)
	ok("служба мира пишет излишки соседа в свою карточку", card.get("gives") == [[IDs.I.STONE, 40]], str(card.get("gives")))
	var took: bool = await wait_until(func() -> bool: return _parcel_files(GLADE).is_empty(), 4.0)
	var backs: Array = _parcel_files("home")
	var paid: Dictionary = _read_parcel("home", backs[0]) if backs.size() == 1 else {}
	ok("сосед принял резину и сразу отдал излишек из сундука: камень — посылкой хозяину почты того мира",
			took and chest_count(box, IDs.I.RUBBER) == rubber0 + 6 and chest_count(box, IDs.I.STONE) == stone0 - 8
			and int(paid.get("to_uid", -1)) == _uid and Links.parse_items(paid.get("items")) == [[IDs.I.STONE, 8]]
			and int(paid.get("fish", -1)) == 0
			and String(paid.get("name", "")) == GLADE_NAME,
			"камня %d → %d, резины %d → %d | %s" % [stone0, chest_count(box, IDs.I.STONE), rubber0,
			chest_count(box, IDs.I.RUBBER), str(paid)])
	# Излишек забрали, пока посылка летела, — сосед отдаёт рыбки.
	_take_all(box, IDs.I.STONE)
	_put(box, IDs.I.STONE, 29)
	_send_from_home([[IDs.I.RUBBER, 2]], {"uid": _uid, "item": IDs.I.STONE, "n": 8, "fish": 1})
	await wait_until(func() -> bool: return _parcel_files(GLADE).is_empty(), 4.0)
	var fish_back: Dictionary = _newest_back("home", backs)
	ok("излишка уже нет — сосед отдаёт рыбки, камень остаётся у него", chest_count(box, IDs.I.STONE) == 29
			and (fish_back.get("items", []) as Array).is_empty() and int(fish_back.get("fish", 0)) == 1, str(fish_back))
	# Мир без соседа: расплатиться излишком некому — служба отдаёт рыбки.
	WorldPack.clear()
	_make()
	var before: Array = _parcel_files("home")
	_send_from_home([[IDs.I.RUBBER, 2]], {"uid": _uid, "item": IDs.I.STONE, "n": 8, "fish": 1})
	await wait_until(func() -> bool: return _parcel_files(GLADE).is_empty(), 4.0)
	var nobody: Dictionary = _newest_back("home", before)
	ok("в мире без соседа — тоже рыбки", int(nobody.get("to_uid", -1)) == _uid and int(nobody.get("fish", 0)) == 1
			and (nobody.get("items", []) as Array).is_empty(), str(nobody))


# ------------------------------------------------------------------ МИР ХОЗЯИНА ПОЧТЫ

func _home_side() -> void:
	# Мир хозяина почты — снова «home»: площадка и сундук на своих местах.
	Links.configure(_dir, "home-wait")
	var base: int = stand_in_corridor(1)
	_row = base - 1
	_bx = World.beacon_cell.x
	var pad: MailPad = _place("Mail", 6) as MailPad
	var chest: Chest = _place("Chest", 7) as Chest
	await wait(0.6)
	if pad == null or chest == null:
		ok("площадка и сундук хозяина стоят", false)
		return
	var st: Dictionary = Mail.state(_uid)
	var till0: int = int(st["till"])
	UI.hud.clear_notes()
	_hold_intake()
	Links.configure(_dir, "home")
	var took: bool = await wait_until(func() -> bool: return _parcel_files("home").is_empty(), 4.0)
	await wait(0.8)
	var stone: String = DB.item_name(IDs.I.STONE)
	ok("служба забрала расплату: камень — в сундуке у площадки, рыбки — в почтовом ящике", took
			and chest_count(chest, IDs.I.STONE) == 8 and int(st["till"]) == till0 + 2 and (st["inbox"] as Array).is_empty(),
			"камня %d, рыбок %d → %d, ящик %s" % [chest_count(chest, IDs.I.STONE), till0, int(st["till"]), str(st["inbox"])])
	ok("хозяину сказано, кто и чем доплатил", note_has("Мир «%s» доплатил за посылку: %s × 8" % [GLADE_NAME, stone])
			and note_has("Мир «%s» доплатил за посылку рыбками: 1 рыбка" % GLADE_NAME)
			and note_has("Мир «%s» доплатил за посылку рыбками" % GLADE) and (st["news"] as Array).is_empty(), _notes())
	# Сундука рядом нет — излишек ложится на площадку.
	remove_machine(chest.cell)
	Mail.receive_back(_uid, GLADE_NAME, [[IDs.I.GLASS, 5]], 0)
	await wait(0.8)
	var heap: ItemEntity = _on_ground(IDs.I.GLASS)
	ok("сундука рядом нет — излишек на площадке", heap != null and heap.count == 5 and (st["inbox"] as Array).is_empty(),
			"кучка %s" % ("есть" if heap != null else "нет"))


# ------------------------------------------------------------------ ПОСЫЛКА НЕ УШЛА

func _unsent() -> void:
	var st: Dictionary = Mail.state(_uid)
	st["due"] = 1
	Mail.barter_unsent(_uid, [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 1, IDs.I.STONE, 8, 1])
	var with_deal: int = int(st["due"])
	Mail.barter_unsent(_uid, [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2])
	ok("посылка в тот мир не ушла — часть соседа привезёт ракета рыбками; заказ без обмена — как был",
			with_deal == 2 and int(st["due"]) == 2, "due %d → %d" % [with_deal, int(st["due"])])


# ------------------------------------------------------------------ ЗАПИСЬ

func _saving() -> void:
	var st: Dictionary = Mail.clean({"day": 3, "orders": [[Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 1, IDs.I.STONE, 8, 1],
			[Mail.WORLD + GLADE, IDs.I.GLASS, 20, 2, IDs.I.FLOWER, 3, 1]],
			"inbox": [[IDs.I.STONE, 8], [99999, 3], [IDs.I.GLASS, 0], ["x"]],
			"news": ["раз", "два", "три", "четыре", "пять"]})
	ok("запись почты помнит обмен, ящик и новости; кривые строки — мимо",
			st["orders"] == [[Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 1, IDs.I.STONE, 8, 1], [Mail.WORLD + GLADE, IDs.I.GLASS, 20, 2]]
			and st["inbox"] == [[IDs.I.STONE, 8]] and st["news"] == ["два", "три", "четыре", "пять"], str(st))
	var round_trip: Dictionary = Mail.clean(JSON.parse_string(JSON.stringify(st)))
	ok("после JSON — то же", round_trip["orders"] == st["orders"] and round_trip["inbox"] == st["inbox"], str(round_trip))


# ------------------------------------------------------------------ ПО-АНГЛИЙСКИ

## Новость собирает хост, а показывает герой на своём языке: шаблон и названия вещей
## переводятся у него (Tr.pack), несколько вещей — через запятую (Tr.join).
func _english() -> void:
	var paid: String = Tr.pack("Мир «%s» доплатил за посылку: %s. Ищи у почтовой площадки.",
			[GLADE_NAME, Mail.items_word([[IDs.I.STONE, 8], [IDs.I.GLASS, 5]])])
	var ru: String = Tr.shown(paid)
	var st: Dictionary = Mail.state(_uid)
	st["news"] = []
	Mail.receive_back(_uid, GLADE_NAME, [], 3)
	var fish: String = String(st["news"][0]) if not (st["news"] as Array).is_empty() else ""
	st["news"] = []
	Tr.set_language("en", false)
	var en: String = Tr.shown(paid)
	var en_fish: String = Tr.shown(fish)
	Tr.set_language(Tr.SOURCE, false)
	ok("новость о доплате — на языке героя: шаблон, названия вещей и слово по числу",
			ru == "Мир «%s» доплатил за посылку: %s × 8, %s × 5. Ищи у почтовой площадки." % [GLADE_NAME,
			DB.item_name(IDs.I.STONE), DB.item_name(IDs.I.GLASS)]
			and en.begins_with("The world “%s” paid extra for the parcel: " % GLADE_NAME) and en.contains(" × 8, ")
			and not en.contains("Камень") and en_fish.contains(": 3 fish") and en_fish.contains("nothing spare"),
			"%s | %s | %s" % [ru, en, en_fish])


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Почту мир забирает раз в секунду (Links.INTAKE_EVERY): отсчёт — заново, чтобы служба не
## забрала посылки раньше, чем сценарий сосчитает сундуки.
func _hold_intake() -> void:
	if Game.voyage != null and Game.voyage.links_node != null:
		Game.voyage.links_node._intake_t = Links.INTAKE_EVERY


## Карточка «Поляны Попрыгуна» в папке созвездия: заказы и излишки (ключи), t < 0 — сейчас.
func _glade_card(orders: Array, gives: Array, t: float = -1.0, proto: int = -1) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir + "worlds"))
	var f: FileAccess = FileAccess.open(_dir + "worlds/%s.json" % GLADE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"id": GLADE, "name": GLADE_NAME, "biome": Biomes.MUSHROOM, "port": 24650, "addrs": [],
			"t": Time.get_unix_time_from_system() if t < 0.0 else t, "players": 0, "max": 8,
			"proto": Net.PROTO if proto < 0 else proto, "dock": true, "keeper": "Попрыгун", "orders": orders,
			"gives": gives}))
	f.close()
	Links.neighbors(true)


## Карточка этого мира сейчас: излишки соседа — без кэша в десять секунд.
func _card_now(post: KeeperPost) -> Dictionary:
	post._world_gives_ms = -1000000
	post._world_orders_ms = -1000000
	return Links.card()


## В сундуке соседа из того, что ходит почтой, — ровно стартовый запас.
func _stock_only(post: KeeperPost) -> void:
	var box: Chest = post.chest()
	for item in Mail.WORLD_GOODS:
		_take_all(box, int(item))
	for e in post.rules().get("stock", []):
		_put(box, int(e[0]), int(e[1]))


## Посылка из мира «home» в «Поляну Попрыгуна» с обменом back: мир на миг становится «home» —
## без ожидания, чтобы служба не успела забрать чужие посылки.
func _send_from_home(items: Array, back: Dictionary) -> void:
	Links.configure(_dir, "home")
	Links.send_parcel(GLADE, "Тим", items, back)
	Links.configure(_dir, GLADE)


func _read_parcel(world: String, fn: String) -> Dictionary:
	var v = JSON.parse_string(FileAccess.get_file_as_string(_dir + "parcels/%s/%s" % [world, fn]))
	return v if v is Dictionary else {}


## Посылка в папке мира, которой не было в before ({} — нет такой).
func _newest_back(world: String, before: Array) -> Dictionary:
	for fn in _parcel_files(world):
		if not before.has(fn):
			return _read_parcel(world, fn)
	return {}


func _parcel_files(world: String) -> Array:
	var out: Array = []
	var d: DirAccess = DirAccess.open(_dir + "parcels/%s" % world)
	if d != null:
		for fn in d.get_files():
			out.append(fn)
	out.sort()
	return out


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _pad() -> MailPad:
	return World.machines.get(Vector2i(_bx + 6, _row)) as MailPad


func _chest() -> Chest:
	return World.machines.get(Vector2i(_bx + 7, _row)) as Chest


func _put(box: Chest, id: int, n: int) -> void:
	Inventory.stack_into(box.slots, id, n)
	box.queue_redraw()


func _take_all(box: Chest, id: int) -> void:
	if box == null:
		return
	for s in box.slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


## Кучка предмета id, которая лежит на земле (null — такой нет).
func _on_ground(id: int) -> ItemEntity:
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				return c
	return null


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
