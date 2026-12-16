extends ScenarioBase
## Торговля миров, этап К5а (docs/adr/0009-living-universe.md § 7; задача #1074): заказы почты
## от настоящих миров созвездия.
##  * карточка мира с соседом говорит, чего он ждёт: то, чего ему не хватает, и то, чего в
##    сундуке меньше стартового запаса, — только то, что можно прислать почтой и что сам он не
##    добудет (камень он накопает); ждёт сейчас — эта строка первая;
##  * карточка соседнего мира читается: чужой ключ, снятый предмет и то, чего почтой не просят,
##    пропускаются; спящий мир, мир другой версии и карточка без заказов заказов не дают;
##  * на почтовой площадке один из трёх заказов дня — от мира: размер — по доверию мира, но не
##    больше, чем там ждут; рыбки — за то, что везут; товар, который уже просят края, не
##    повторяется; на доске — золотая звёздочка и цвет края того мира; по E — чей это сосед;
##  * ракета улетела — посылка лежит в папке созвездия у мира-получателя; спрос и доверие — как
##    у края; на следующем рассвете — рыбки и письмо от соседа того мира;
##  * мир-получатель забирает посылку: нужное соседу — в его сундук, ни за кем не числится;
##    ненужное — у таблички; хроника мира пишет, откуда посылка и от кого;
##  * кривые посылки не принимаются; папка получателя полна — новых не шлём;
##  * запись почты помнит заказ мира и доверие; клиенту — старший бит номера края;
##  * книга миров: доска порта и страница «Мир» знают, чего ждут соседи других миров, — у клиента
##    то же из кадра ROCKET; двенадцать соседей с тремя заказами — кадр всё равно влезает.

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
	_dir = "user://links_mail_%d/" % OS.get_process_id()
	Links.forced = true
	Links.configure(_dir, "home")
	Links.wipe()
	Links.configure(_dir, "home")
	await _keeper_card()
	_read_cards()
	_book()
	await _orders()
	await _flight()
	await _receive()
	_bad_parcels()
	_saving()
	Links.wipe()
	Links.configure("", "")
	Links.forced = false
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир", not WorldPack.active() and hash(World.tiles) == plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ КАРТОЧКА МИРА С СОСЕДОМ

func _keeper_card() -> void:
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира с соседом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	var post: KeeperPost = World.keeper_post()
	if post == null:
		ok("табличка соседа стоит", false)
		return
	_take_all(post.chest(), IDs.I.RUBBER)
	_take_all(post.chest(), IDs.I.STONE)
	post._world_orders_ms = -1000000
	var card: Dictionary = Links.card()
	ok("карточка мира говорит, чего ждёт сосед: резины до стартового запаса; камня в ней нет — его он накопает",
			String(card.get("keeper", "")) == "Попрыгун" and card.get("orders") == [["RUBBER", 16]], str(card.get("orders")))
	# Пробили батут: резину он ждёт сейчас — эта строка первая, сколько — с запасом.
	_take_all(post.chest(), IDs.I.GLASS)
	post._world_orders_ms = -1000000
	post.asks = [[IDs.I.GLASS, 2]]
	var urgent: Array = post.world_orders()
	ok("чего он ждёт сейчас — первым; сколько — не меньше, чем не хватает до запаса", urgent == [[IDs.I.GLASS, 24], [IDs.I.RUBBER, 16]],
			str(urgent))
	post.asks = []
	WorldPack.clear()
	_make()
	await wait(0.3)
	ok("в мире без соседа заказов в карточке нет", not Links.card().has("orders") and not Links.card().has("keeper"))


# ------------------------------------------------------------------ КАРТОЧКИ СОСЕДЕЙ

func _read_cards() -> void:
	_glade_card([["RUBBER", 6], ["ЧУЖОЕ", 3], ["IRON_BLOCK", 5], ["FLOWER", 4], ["CUSTOM_0", 2]])
	var c: Dictionary = Links.neighbor(GLADE, true)
	ok("карточка соседнего мира: сосед и чего он ждёт; чужой ключ, свой блок мира и то, чего почтой не просят, — мимо",
			String(c.get("keeper", "")) == "Попрыгун" and c.get("orders") == [[IDs.I.RUBBER, 6]], str(c.get("orders")))
	ok("заказы мира — для почты", Links.offers() == [{"id": GLADE, "item": IDs.I.RUBBER, "n": 6}], str(Links.offers()))
	_glade_card([["RUBBER", 6]], 0.0)
	var asleep: Array = Links.offers()
	_glade_card([["RUBBER", 6]], -1.0, Net.PROTO + 1)
	var other: Array = Links.offers()
	_glade_card([])
	var none: Array = Links.offers()
	ok("спящий мир, мир другой версии и мир без заказов заказов не дают", asleep.is_empty() and other.is_empty()
			and none.is_empty(), "%s %s %s" % [str(asleep), str(other), str(none)])
	_glade_card([["RUBBER", 6]])
	var o: Array = Mail.world_order(777, {}, [])
	var big: Array = Mail.world_order(777, {Mail.WORLD + GLADE: 8}, [])
	var taken: Array = Mail.world_order(777, {}, [IDs.I.RUBBER])
	_glade_card([["RUBBER", 40]])
	var full: Array = Mail.world_order(777, {Mail.WORLD + GLADE: 8}, [])
	ok("заказ мира: не больше, чем там ждут, рыбки — за то, что везут; доверие растит заказ; товар краёв не повторяется",
			o == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2] and big == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2]
			and full == [Mail.WORLD + GLADE, IDs.I.RUBBER, 15, 6] and taken.is_empty(),
			"%s | %s | %s | %s" % [str(o), str(big), str(full), str(taken)])


# ------------------------------------------------------------------ КНИГА МИРОВ

func _book() -> void:
	var v = Game.voyage
	_glade_card([["RUBBER", 6], ["GLASS", 20]])
	v._recount()
	var target: String = Voyage.LINK + GLADE
	var l: Dictionary = v.link_of(target)
	ok("доска порта знает, чего ждёт сосед соседнего мира", String(l.get("keeper", "")) == "Попрыгун"
			and l.get("orders") == [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20]], str(l))
	var rows: Array = v.book_rows()
	var lines: PackedStringArray = PackedStringArray()
	for r in UI.journal.world_card():
		lines.append(String(r[0]))
	var joined: String = " | ".join(lines)
	var want: String = "%s ×6, %s ×20" % [DB.item_name(IDs.I.RUBBER), DB.item_name(IDs.I.GLASS)]
	ok("книга миров на странице «Мир»: чего ждут в других мирах и как это отправить", rows.size() == 1
			and String(rows[0]["text"]) == want and joined.contains("Ждут в других мирах:")
			and joined.contains("«%s» — %s" % [GLADE_NAME, want]) and joined.contains("почтовой ракетой"), joined)
	var blurb: String = StoragePanel.world_blurb(v, target, "Там: луг.")
	ok("на доске порта под стрелками — чего там ждут и что это отправляют почтой", blurb.contains("Там ждут: " + want)
			and blurb.contains("почтовой ракетой") and blurb.contains("рюкзак там свой"), blurb)
	var back: Array = Voyage.links_from_wire(v._links_wire())
	var junk: Array = Voyage.links_from_wire([["x", "X", Biomes.MEADOW, "", "Кот",
			PackedInt32Array([IDs.I.FLOWER, 3, 99999, 2, IDs.I.COAL, 500])]])
	var old: Array = Voyage.links_from_wire([["x", "X", Biomes.MEADOW, ""]])
	var mine: Dictionary = {}
	for e in back:
		if String(e["id"]) == GLADE:
			mine = e
	ok("клиенту — то же в кадре ROCKET; чего почтой не просят и чужой предмет — мимо; старая запись читается",
			String(mine.get("keeper", "")) == "Попрыгун" and mine.get("orders") == [[IDs.I.RUBBER, 6], [IDs.I.GLASS, 20]]
			and junk.size() == 1 and junk[0]["orders"] == [[IDs.I.COAL, 255]] and old.size() == 1
			and old[0]["orders"] == [] and String(old[0]["keeper"]) == "", "%s | %s" % [str(mine), str(junk)])
	# Двенадцать соседей с длинными названиями и тремя заказами — кадр ROCKET всё равно влезает.
	var many: Array = []
	for i in Links.MAX_NEIGHBORS:
		var wid: String = "мир%02d" % i
		many.append(wid)
		var f: FileAccess = FileAccess.open(_dir + "worlds/%s.json" % wid, FileAccess.WRITE)
		f.store_string(JSON.stringify({"id": wid, "name": "Очень длинное название мира котиков №%02d" % i,
				"biome": Biomes.SNOW, "port": 24700 + i, "addrs": ["kot%02d.example.org:31337" % i],
				"t": Time.get_unix_time_from_system(), "players": 0, "max": 8, "proto": Net.PROTO, "dock": true,
				"keeper": "Котик-соседушка номер %02d" % i, "orders": [["RUBBER", 200], ["GLASS", 200], ["CLOCKWORK", 200]]}))
		f.close()
	Links.neighbors(true)
	v._recount()
	var size: int = NetCodec.encode_rocket(v.state_dict()).size()
	ok("двенадцать соседей с длинными названиями и тремя заказами — кадр ROCKET влезает", v.links.size() == Links.MAX_NEIGHBORS
			and size <= NetCodec.ROCKET_MAX, "%d байт из %d, соседей %d" % [size, NetCodec.ROCKET_MAX, v.links.size()])
	for wid in many:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_dir + "worlds/%s.json" % wid))
	Links.neighbors(true)
	v._recount()


# ------------------------------------------------------------------ ЗАКАЗ НА ПОЧТЕ

func _orders() -> void:
	var base: int = stand_in_corridor(1)
	_row = base - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	_glade_card([["RUBBER", 6]])
	var pad: MailPad = _place("Mail", 6) as MailPad
	_place("Chest", 7)
	await wait(0.9)
	var st: Dictionary = Mail.state(_uid)
	var orders: Array = st["orders"]
	var last: Array = orders[orders.size() - 1] if not orders.is_empty() else []
	ok("на площадке три заказа, последний — от настоящего мира: резина, сколько там ждут", orders.size() == Balance.MAIL_ORDERS
			and last == [Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2], str(orders))
	var row: Array = pad.orders[pad.orders.size() - 1] if not pad.orders.is_empty() else []
	var lines: PackedStringArray = PackedStringArray()
	for raw in pad.info_lines():
		lines.append(Tr.shown(raw))   # строки E — Tr.pack: их переводит тот, кому их говорят
	ok("на доске он отмечен краем того мира; по E — кому и чей сосед получит посылку", not row.is_empty()
			and String(row[0]) == Mail.WORLD + GLADE and String(row[5]) == Biomes.MUSHROOM
			and lines[2].contains("Миру «%s» нужно: %s × 6" % [GLADE_NAME, DB.item_name(IDs.I.RUBBER)])
			and lines[2].contains("посылку получит его сосед — Попрыгун"), lines[2] if lines.size() > 2 else str(lines))
	var copy: MailPad = MailPad.new()
	var read: int = copy.apply_net_state(pad.net_state())
	var client_row: Array = copy.orders[copy.orders.size() - 1] if not copy.orders.is_empty() else []
	copy.free()
	ok("клиенту — старший бит номера края: заказ мира с цветом его края", read > 0 and client_row.size() == 6
			and String(client_row[0]) == Mail.WORLD and String(client_row[5]) == Biomes.MUSHROOM, str(client_row))


func _flight() -> void:
	var pad: MailPad = _pad()
	var chest: Chest = _chest()
	if pad == null or chest == null:
		ok("площадка и сундук стоят", false)
		return
	chest.receive_item(IDs.I.RUBBER, 6)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	UI.hud.clear_notes()
	_glade_card([["RUBBER", 6]])
	Game.day_number += 1
	await wait(0.9)
	var st: Dictionary = Mail.state(_uid)
	var parcels: Array = _parcel_files(GLADE)
	var parcel: Dictionary = {}
	if parcels.size() == 1:
		parcel = JSON.parse_string(FileAccess.get_file_as_string(_dir + "parcels/%s/%s" % [GLADE, parcels[0]]))
	var rows: Array = parcel.get("items", [])
	ok("рассвет: ракета увезла резину — посылка лежит в папке созвездия у мира-получателя", bool(st["away"])
			and chest_count(chest, IDs.I.RUBBER) == 0 and parcels.size() == 1 and String(parcel.get("from", "")) == "home"
			and rows.size() == 1 and String(rows[0][0]) == "RUBBER" and int(rows[0][1]) == 6
			and String(parcel.get("nick", "")) == pad.owner_nick
			and note_has("Миру «%s» — %s × 6" % [GLADE_NAME, DB.item_name(IDs.I.RUBBER)]),
			"посылок %d: %s" % [parcels.size(), str(parcel)])
	ok("спрос и доверие — как у края: резина подешевела, доверие мира выросло",
			is_equal_approx(Mail.demand(st, IDs.I.RUBBER), 0.8) and int(st["trust"].get(Mail.WORLD + GLADE, 0)) == 1,
			"спрос %.2f, доверие %s" % [Mail.demand(st, IDs.I.RUBBER), str(st["trust"])])
	_glade_card([])
	Game.day_number += 1
	await wait(0.9)
	ok("следующий рассвет: рыбки в ящике и письмо от соседа того мира", int(st["till"]) == 2
			and note_has("Письмо из мира «%s»: «%s»" % [GLADE_NAME, Mail.world_letter(GLADE, 0)])
			and Mail.world_letter(GLADE, 0).begins_with("Попрыгун"), "в ящике %d" % int(st["till"]))


# ------------------------------------------------------------------ МИР-ПОЛУЧАТЕЛЬ

func _receive() -> void:
	ok("файл мира получателя применён", WorldPack.apply_text(FileAccess.get_file_as_string(FILE)) == "")
	_make()
	# Почту мир забирает раз в секунду (Links.INTAKE_EVERY): отсчёт — заново, иначе посылка могла
	# лечь в сундук раньше замера запаса (после `port` в том же прогоне так и выходило: 22 → 22).
	if Game.voyage != null and Game.voyage.links_node != null:
		Game.voyage.links_node._intake_t = Links.INTAKE_EVERY
	await wait(0.4)
	var post: KeeperPost = World.keeper_post()
	if post == null:
		ok("сосед получателя стоит", false)
		return
	var box: Chest = post.chest()
	var rubber0: int = chest_count(box, IDs.I.RUBBER)
	# Тот же процесс становится миром-получателем «Поляна Попрыгуна» — только теперь, когда сундук
	# соседа сосчитан: служба созвездия (Links._process) забирает посылки сама раз в секунду и
	# могла забрать её ещё в ожидании выше — тогда в счёте сундука она уже была бы (гонка,
	# которая роняла сценарий после port, i18n_cabin или world_hold).
	Links.configure(_dir, GLADE)
	var gifts: bool = await wait_until(func() -> bool: return _parcel_files(GLADE).is_empty(), 4.0)
	var rec: Dictionary = Chronicle.list[Chronicle.list.size() - 1] if not Chronicle.list.is_empty() else {}
	var told: String = Chronicle.body(rec, "Попрыгун")
	ok("мир-получатель забрал посылку: резина — в сундуке соседа и ни за кем не числится; хроника — откуда и сколько",
			gifts and chest_count(box, IDs.I.RUBBER) == rubber0 + 6 and post.mine_of(player).is_empty()
			and told.contains("Посылки почтой из мира «home»: %s — 6" % _nick()), "резины %d → %d | %s" % [rubber0,
			chest_count(box, IDs.I.RUBBER), told])
	# Ненужное соседу — у таблички.
	Links.configure(_dir, "home")
	Links.send_parcel(GLADE, "Тим", [[IDs.I.FLOWER, 3]])
	Links.configure(_dir, GLADE)
	await wait_until(func() -> bool: return _parcel_files(GLADE).is_empty(), 4.0)
	await wait(0.3)
	var flower: ItemEntity = _on_ground(IDs.I.FLOWER)
	ok("ненужное соседу (цветы) — у таблички, а не в сундуке", flower != null and flower.count == 3
			and chest_count(box, IDs.I.FLOWER) == 0, "кучка %s" % ("есть" if flower != null else "нет"))


func _bad_parcels() -> void:
	var folder: String = _dir + "parcels/%s/" % GLADE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var junk: FileAccess = FileAccess.open(folder + "junk.json", FileAccess.WRITE)
	junk.store_string("{не json")
	junk.close()
	var bad: FileAccess = FileAccess.open(folder + "bad.json", FileAccess.WRITE)
	bad.store_string(JSON.stringify({"from": "x", "name": "X", "nick": "", "items": [["ЧУЖОЕ", 5], ["CUSTOM_0", 3]],
			"t": Time.get_unix_time_from_system()}))
	bad.close()
	var got: Array = Links.take_parcels()
	ok("кривые посылки не принимаются: непрочитанная ждёт, посылка без настоящих вещей — стёрта", got.is_empty()
			and _parcel_files(GLADE) == ["junk.json"], str(_parcel_files(GLADE)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder + "junk.json"))
	# Папка получателя полна (его служба давно не забирает посылки) — новых не шлём.
	Links.configure(_dir, "home")
	var full_dir: String = _dir + "parcels/sleepy/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(full_dir))
	for i in Links.PARCELS_MAX:
		var f: FileAccess = FileAccess.open(full_dir + "p%d.json" % i, FileAccess.WRITE)
		f.store_string("{}")
		f.close()
	ok("папка мира-получателя полна — новых посылок не шлём", not Links.send_parcel("sleepy", "Кира", [[IDs.I.RUBBER, 2]])
			and Links.send_parcel(GLADE, "Кира", [[IDs.I.RUBBER, 2]]))
	# Запись мира сразу после посылки — дело выделенного сервера (NetCoop.save_now); в одиночной
	# игре писать нечего, и вызов ничего не ломает.
	ok("вне сервера «записать мир после посылки» ничего не пишет", not Links.save_world("проверка"))


# ------------------------------------------------------------------ ЗАПИСЬ

func _saving() -> void:
	var st: Dictionary = Mail.clean({"orders": [[Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2], ["@кривое имя", IDs.I.RUBBER, 1, 1],
			[Mail.WORLD + GLADE, IDs.I.FLOWER, 3, 1]], "trust": {Mail.WORLD + GLADE: 3, "nope": 1},
			"from": [Mail.WORLD + GLADE, "@"]})
	ok("запись почты помнит заказ мира, доверие и письмо; кривые строки — мимо",
			st["orders"] == [[Mail.WORLD + GLADE, IDs.I.RUBBER, 6, 2]] and st["trust"] == {Mail.WORLD + GLADE: 3}
			and st["from"] == [Mail.WORLD + GLADE], str(st))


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


## Карточка «Поляны Попрыгуна» в папке созвездия: заказы orders (ключи), t < 0 — сейчас.
func _glade_card(orders: Array, t: float = -1.0, proto: int = -1) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_dir + "worlds"))
	var f: FileAccess = FileAccess.open(_dir + "worlds/%s.json" % GLADE, FileAccess.WRITE)
	f.store_string(JSON.stringify({"id": GLADE, "name": GLADE_NAME, "biome": Biomes.MUSHROOM, "port": 24650, "addrs": [],
			"t": Time.get_unix_time_from_system() if t < 0.0 else t, "players": 0, "max": 8,
			"proto": Net.PROTO if proto < 0 else proto, "dock": true, "keeper": "Попрыгун", "orders": orders}))
	f.close()
	Links.neighbors(true)


## Ник героя этой игры — им подписана посылка (площадка помнит ник хозяина).
func _nick() -> String:
	var nick: String = String(player.get("nick"))
	return nick if nick != "" else "Игрок"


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
