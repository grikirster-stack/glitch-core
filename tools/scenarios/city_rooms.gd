extends ScenarioBase
## Комнаты Города котиков (#957). Слова владельца: «в городе котиков внутри больших помещений
## комнаты маленькие — должны быть соразмерны зданиям и по теме: что там банк — значит банк,
## магазин — значит магазин». Внутри любого городского дома было два этажа и одна и та же
## обстановка: клубок, цветы, миска.
##  * в каждом городе есть банк и все три лавки, банк — ближняя к площади; тот же сид — те же лавки;
##  * этажей внутри столько же, сколько снаружи (два-четыре), у ратуши — три; лесенка идёт
##    сквозь все перекрытия, вещи стоят в своих комнатах и не мешают ни двери, ни лесенке;
##  * первый этаж — по делу дома: окошко кассира и сейф, прилавок с рыбой и аквариум, яблоки и
##    ящики, игрушки, печь с витриной, стол ратуши с доской; наверху — спальня с секретиком;
##  * комната часов в башне ратуши у́же этажа под ней, по бокам — стены;
##  * мансарда снаружи у́же корпуса — и внутри верхний этаж у́же, по бокам стены и пустота (#1044);
##  * по лесенке — до самого верха и обратно; карта дома накрывает героя и наверху;
##  * кассир называет рыбки героя, доска ратуши листает объявления, часы в башне бьют;
##  * вещь вплотную к двери — E по вещи, а не выход на улицу: кто ближе к герою, тому и E;
##  * у двери подсказка по вывеске: в банк, в лавку, в ратушу;
##  * карты соседних домов накрывают друг друга, поэтому дом чужого героя (сеть) — тот, в
##    который он вошёл, а не тот, чья дверь ближе (#1037);
##  * домики Мурграда — как были: один-два этажа, вещи по хозяину.

const HOMES: Array = [31337, 4242, 12345]
const SHOPS: Array = ["bank", "fish", "green", "toys"]
## Что видно у двери снаружи и что стоит на первом этаже.
const HOME_ITEMS: Array = ["yarn", "pots", "bowl"]
## Вещи, которых до города внутри не было: в домике Мурграда им не место.
const CITY_KINDS: Array = ["counter_fish", "aquarium", "barrel", "counter_green", "crates", "teller", "safe", "coins",
		"counter_toys", "toy_shelf", "counter_pie", "flour", "desk", "board", "flagpole", "gears"]

var _seed0: int = 0
## Сколько мансард (верхний этаж у́же карты) нашлось во всех городах и в Мурграде.
var _attics: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	_murgrad()
	for home in HOMES:
		make_biome(Biomes.CITY, Biomes.world_seed(int(home), Biomes.CITY))
		await wait(0.1)
		_trades("дом %d" % int(home))
		_rooms("дом %d" % int(home))
	ok("мансарды нашлись: внутри они у́же, как снаружи", _attics >= 2, "мансард %d" % _attics)
	var before: Array = _trade_list()
	make_biome(Biomes.CITY, Biomes.world_seed(int(HOMES[HOMES.size() - 1]), Biomes.CITY))
	await wait(0.1)
	ok("тот же сид — те же лавки на тех же местах", before == _trade_list() and not before.is_empty(),
			"%d домов" % before.size())
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	await wait(0.3)
	await _climb_tallest()
	await _visit_bank()
	await _visit_hall()
	await _item_by_door()
	await _door_hints()
	_neighbors()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


## Дома города без пекарни: [VillageHouse] (ратуша — тоже городской дом).
func _town() -> Array:
	var out: Array = []
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() == VillageHouse.TOWN:
			out.append(h)
	return out


## Дом города с делом trade — ближний к площади (null — такого нет).
func _house_of(trade: String) -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in _town():
		var vh: VillageHouse = h
		if vh.trade() != trade:
			continue
		var d: float = absf(vh.floor_left.x + vh.wall_w() * 0.5 - float(World.W / 2 * World.TILE))
		if d < best_d:
			best_d = d
			best = vh
	return best


func _trade_list() -> Array:
	var out: Array = []
	for h in _town():
		out.append("%d:%s" % [int((h as VillageHouse).floor_left.x), (h as VillageHouse).trade()])
	out.sort()
	return out


func _kinds(it: HouseInterior, f: int) -> Array:
	var out: Array = []
	for x in it.items:
		if int(x["f"]) == f:
			out.append(String(x["kind"]))
	return out


func _item_of(it: HouseInterior, kind: String) -> Dictionary:
	for x in it.items:
		if String(x["kind"]) == kind:
			return x
	return {}


func _has_all(have: Array, want: Array) -> bool:
	for k in want:
		if not have.has(k):
			return false
	return true


# ------------------------------------------------------------------ МУРГРАД

## Домики Мурграда прежние: один-два этажа, во всю ширину, вещи по хозяину, городских вещей нет.
func _murgrad() -> void:
	var bad: Array = []
	var seen: int = 0
	for h in World.village_houses:
		var vh: VillageHouse = h
		var it: HouseInterior = vh.open_interior()
		seen += 1
		var want: int = 2 if vh.has_upper() else 1
		if vh.trade() != "" or it.floors != want or HouseInterior.storeys_of(vh) != want:
			bad.append("%s: этажей %d, дело «%s»" % [String(vh.s()["kind"]), it.floors, vh.trade()])
		for f in it.floors:
			# Во всю ширину — кроме мансарды: она у́же и снаружи (#1044).
			var want_span: Vector2i = HouseInterior.upper_span(vh, it.cols) if f > 0 and f == it.floors - 1 \
					else Vector2i(1, it.cols - 1)
			if it.span_of(f) != want_span:
				bad.append("%s: этаж %d — %s, а нужно %s" % [String(vh.s()["kind"]), f, it.span_of(f), want_span])
		var attic: String = _attic_bad(vh, it)
		if attic != "":
			bad.append("%s: %s" % [String(vh.s()["kind"]), attic])
		for x in it.items:
			if CITY_KINDS.has(String(x["kind"])):
				bad.append("%s: городская вещь %s" % [String(vh.s()["kind"]), String(x["kind"])])
		vh.close_interior()
	ok("домики Мурграда — как были: один-два этажа, мансарда у́же, городских вещей нет", seen >= 5 and bad.is_empty(),
			"%d домиков; %s" % [seen, "; ".join(bad)])
	var elder: VillageHouse = World.house_of(0)
	var smith: VillageHouse = World.house_of(1)
	var e_kinds: Array = _kinds(elder.open_interior(), 0) if elder != null else []
	var s_kinds: Array = _kinds(smith.open_interior(), 0) if smith != null else []
	if elder != null:
		elder.close_interior()
	if smith != null:
		smith.close_interior()
	ok("у старейшины кресло-качалка, у кузнеца наковальня", e_kinds.has("chair") and s_kinds.has("anvil"),
			"старейшина %s, кузнец %s" % [e_kinds, s_kinds])
	# Карта домика Мурграда выше двух этажей не тянется: слову «я в гостях» хост верит только
	# у самого домика. Над норой разведчика (она ниже улицы) герой на улице — не в гостях.
	var low: VillageHouse = null
	for h in World.village_houses:
		if low == null or (h as VillageHouse).door_pos().y > low.door_pos().y:
			low = h
	var above: Vector2 = low.door_pos() + Vector2(0.0, -(HouseInterior.SPAN.y + 20.0))
	var claimed: VillageHouse = World.house_around(above)
	ok("над самым низким домиком Мурграда, выше двух этажей, слово «я в гостях» не принимается",
			is_equal_approx(HouseInterior.reach_up(low), HouseInterior.SPAN.y) and claimed != low
			and World.house_around(low.door_pos()) == low, "домик «%s», выше двери на %.0f px" % [String(low.s()["kind"]),
			HouseInterior.SPAN.y + 20.0])


# ------------------------------------------------------------------ ЛАВКИ

func _trades(tag: String) -> void:
	var count: Dictionary = {}
	var odd: Array = []
	var nearest: VillageHouse = null
	var nearest_d: float = INF
	for h in _town():
		var vh: VillageHouse = h
		var t: String = vh.trade()
		count[t] = int(count.get(t, 0)) + 1
		var shop: bool = vh.deco.has("shop")
		# Навес — лавка или банк; без навеса — жильё (или ратуша).
		if shop != SHOPS.has(t) or (not shop and t != "home" and t != "hall"):
			odd.append("%d: навес %s, дело «%s»" % [int(vh.floor_left.x), str(shop), t])
		if shop:
			var d: float = absf(vh.floor_left.x + vh.wall_w() * 0.5 - float(World.W / 2 * World.TILE))
			if d < nearest_d:
				nearest_d = d
				nearest = vh
	var all_shops: bool = true
	for s in SHOPS:
		if int(count.get(s, 0)) < 1:
			all_shops = false
	ok("%s: в городе есть банк, рыбная, зелёная лавка и лавка игрушек" % tag, all_shops, str(count))
	ok("%s: ратуша одна, жилые дома есть, под каждым навесом — лавка" % tag, int(count.get("hall", 0)) == 1
			and int(count.get("home", 0)) >= 3 and odd.is_empty(), "%s; %s" % [str(count), "; ".join(odd)])
	ok("%s: банк — ближняя к площади лавка" % tag, nearest != null and nearest.trade() == "bank",
			"ближняя — «%s»" % (nearest.trade() if nearest != null else "нет"))
	ok("%s: пекарня — пекарня" % tag, World.bakery != null and (World.bakery as VillageHouse).trade() == "bakery")


# ------------------------------------------------------------------ КОМНАТЫ

## Карты всех домов города: этажи, лесенка, вещи. Героя внутри нет — карта строится и убирается.
func _rooms(tag: String) -> void:
	var floors_bad: Array = []
	var ladder_bad: Array = []
	var items_bad: Array = []
	var trade_bad: Array = []
	var top_bad: Array = []
	var tallest: int = 0
	var houses: Array = _town()
	if World.bakery != null:
		houses.append(World.bakery)
	for h in houses:
		var vh: VillageHouse = h
		var t: String = vh.trade()
		var it: HouseInterior = vh.open_interior()
		var name: String = "%s@%d" % [t, int(vh.floor_left.x)]
		var want: int = HouseInterior.HALL_FLOORS if t == "hall" else (vh.floors() if t != "bakery" else (2 if vh.has_upper() else 1))
		tallest = maxi(tallest, it.floors)
		if it.floors != want or it.rows != 1 + it.floors * HouseInterior.STOREY or (t != "bakery" and t != "hall"
				and (it.floors < 2 or it.floors > HouseInterior.MAX_FLOORS)):
			floors_bad.append("%s: внутри %d, снаружи %d" % [name, it.floors, vh.floors()])
		# Лесенка: люк в каждом перекрытии, под ним ступеньки до пола.
		for f in range(1, it.floors):
			if it.cell(it.ladder_c, it.slab_row(f)) != HouseInterior.Cell.HATCH:
				ladder_bad.append("%s: нет люка на этаж %d" % [name, f])
			for r in range(it.slab_row(f) + 1, it.slab_row(f - 1)):
				if it.cell(it.ladder_c, r) != HouseInterior.Cell.LADDER:
					ladder_bad.append("%s: нет ступеньки, ряд %d" % [name, r])
		# Вещи: в своей комнате, не на двери и не на лесенке, друг на друга не встают.
		var used: Dictionary = {}
		for x in it.items:
			var f: int = int(x["f"])
			var room: Vector2i = it.span_of(f)
			if not HouseInterior.ACTIONS.has(String(x["kind"])) and not CityShop.sells(String(x["kind"])):
				items_bad.append("%s: у %s нет ни подписи, ни товара" % [name, String(x["kind"])])
			for k in int(x["w"]):
				var c: int = int(x["c"]) + k
				var key: int = f * 100 + c
				if c < room.x or c >= room.y or used.has(key) or c == it.ladder_c or (f == 0 and c == it.door_c):
					items_bad.append("%s: %s в клетке %d этажа %d" % [name, String(x["kind"]), c, f])
				used[key] = true
		# Первый этаж — по делу дома.
		var ground: Array = HouseInterior.TRADE_ITEMS.get(t, [])
		if not _has_all(_kinds(it, 0), ground):
			trade_bad.append("%s: внизу %s, а нужно %s" % [name, _kinds(it, 0), ground])
		# Наверху: у ратуши — часы и секретик, у дома и лавки — спальня с секретиком.
		var top: int = it.floors - 1
		var up: Array = _kinds(it, top)
		if t == "hall":
			if not _has_all(up, HouseInterior.HALL_TOWER) or not _has_all(_kinds(it, 1), ["shelf", "globe"]):
				top_bad.append("%s: кабинет %s, башня %s" % [name, _kinds(it, 1), up])
		elif not _has_all(up, ["bed", "secret"]):
			top_bad.append("%s: наверху %s" % [name, up])
		var attic: String = _attic_bad(vh, it)
		if attic != "":
			top_bad.append("%s: %s" % [name, attic])
		vh.close_interior()
	ok("%s: этажей внутри — как снаружи, у ратуши три" % tag, floors_bad.is_empty() and tallest >= 3,
			"самый высокий — %d; %s" % [tallest, "; ".join(floors_bad)])
	ok("%s: лесенка идёт сквозь все перекрытия" % tag, ladder_bad.is_empty(), "; ".join(ladder_bad))
	ok("%s: вещи стоят в комнатах, мимо двери и лесенки, у каждой есть подпись" % tag, items_bad.is_empty(),
			"; ".join(items_bad))
	ok("%s: первый этаж — по вывеске: банк, лавки, пекарня, ратуша, жильё" % tag, trade_bad.is_empty(),
			"; ".join(trade_bad))
	ok("%s: наверху спальня с секретиком, в башне ратуши — часы" % tag, top_bad.is_empty(), "; ".join(top_bad))
	# Башня ратуши: комната часов у́же этажа под ней, по бокам над крышей пусто и твёрдо.
	var hall: VillageHouse = World.town_hall
	if hall == null:
		ok("%s: ратуша есть" % tag, false)
		return
	var hi: HouseInterior = hall.open_interior()
	var tower: Vector2i = hi.span_of(hi.floors - 1)
	var below: Vector2i = hi.span_of(hi.floors - 2)
	var mid_row: int = hi.slab_row(hi.floors - 1) - 2
	ok("%s: комната часов в башне ратуши у́же кабинета, лесенка и дверь — под башней" % tag,
			tower.y - tower.x == HouseInterior.TOWER_COLS and below == Vector2i(1, hi.cols - 1)
			and hi.ladder_c >= tower.x and hi.ladder_c < tower.y and hi.door_c >= tower.x and hi.door_c < tower.y
			and hi.ladder_c != hi.door_c, "башня %s, кабинет %s, лесенка %d, дверь %d" % [tower, below, hi.ladder_c, hi.door_c])
	ok("%s: по бокам от башни — стена и пустота, в комнате — воздух" % tag,
			hi.cell(tower.x - 1, mid_row) == HouseInterior.Cell.WALL and hi.cell(tower.y, mid_row) == HouseInterior.Cell.WALL
			and hi.cell(tower.x - 2, mid_row) == HouseInterior.Cell.VOID and hi.cell(tower.y + 1, mid_row) == HouseInterior.Cell.VOID
			and hi.cell(tower.x, mid_row) == HouseInterior.Cell.AIR and hi.cell(tower.y - 1, mid_row) != HouseInterior.Cell.WALL)
	hall.close_interior()


## Мансарда внутри — как снаружи (#1044): верхний этаж у́же карты, но не у́же ATTIC_MIN, по бокам —
## стены, за ними пустота над нижней крышей; лесенка и вещи верхнего этажа — в комнате. Дом, у
## которого верх во всю ширину (и ратуша — у неё башня), не в счёт. "" — всё так.
func _attic_bad(vh: VillageHouse, it: HouseInterior) -> String:
	var up: Vector2i = vh.upper_cols()
	if vh.trade() == "hall" or it.floors < 2 or up.x < 0 or (up.x <= 0 and up.y >= vh.body_cols):
		return ""
	_attics += 1
	var top: int = it.floors - 1
	var room: Vector2i = it.span_of(top)
	var row: int = it.slab_row(top) - 2
	var void_l: bool = room.x <= 1 or it.cell(room.x - 2, row) == HouseInterior.Cell.VOID
	var void_r: bool = room.y >= it.cols - 1 or it.cell(room.y + 1, row) == HouseInterior.Cell.VOID
	if room.y - room.x >= it.cols - 2 or room.y - room.x < HouseInterior.ATTIC_MIN:
		return "мансарда %s на карте в %d колонок — не у́же" % [room, it.cols]
	if it.cell(room.x - 1, row) != HouseInterior.Cell.WALL or it.cell(room.y, row) != HouseInterior.Cell.WALL \
			or not void_l or not void_r or it.cell(room.x, row) != HouseInterior.Cell.AIR:
		return "у мансарды %s по бокам не стены и пустота" % room
	if it.ladder_c < room.x or it.ladder_c >= room.y:
		return "лесенка %d мимо мансарды %s" % [it.ladder_c, room]
	for x in it.items:
		if int(x["f"]) == top and (int(x["c"]) < room.x or int(x["c"]) + int(x["w"]) > room.y):
			return "%s в клетке %d мимо мансарды %s" % [String(x["kind"]), int(x["c"]), room]
	return ""


# ------------------------------------------------------------------ ПО ЛЕСЕНКЕ

## Самый высокий жилой дом: по лесенке на самый верх и обратно.
func _climb_tallest() -> void:
	var home: VillageHouse = null
	for h in _town():
		var vh: VillageHouse = h
		if vh.trade() != "hall" and (home == null or vh.floors() > home.floors()):
			home = vh
	ok("в городе есть дом в три этажа или выше", home != null and home.floors() >= 3,
			"этажей %d" % (home.floors() if home != null else 0))
	if home == null:
		return
	var it: HouseInterior = await _enter(home)
	if it == null:
		return
	var top: int = it.floors - 1
	ok("внутри столько же этажей, сколько снаружи", it.floors == home.floors(), "внутри %d, снаружи %d" % [it.floors, home.floors()])
	await _climb(it, top)
	ok("W по лесенке — на верхнем этаже, стоит на полу", it.floor_of(player.global_position) == top and player.on_ground,
			"этаж %d из %d, y %.0f" % [it.floor_of(player.global_position), top, player.global_position.y - it.global_position.y])
	# Отпустил лесенку у самого пола: на три пикселя ниже его края (ноги уже в перекрытии) и на два
	# выше. Раньше котик повисал там — пола под ним нет, а вбок с лесенки не сойти. Внизу так же:
	# не дополз до земли двух пикселей — и «не ходит».
	var hung: Array = []
	for spot: Array in [[0, -2.0], [top, 3.0], [top, -2.0]]:
		var level: int = spot[0]
		var off: float = spot[1]
		var stand_y: float = it.global_position.y + it.floor_y(level) - 11.0
		player.global_position = Vector2(it.ladder_x(), stand_y + off)
		player.vel = Vector2.ZERO
		player.on_ground = false
		player._on_ladder = true
		await wait(0.6)
		if not player.on_ground or absf(player.global_position.y - stand_y) > 1.0 or it.floor_of(player.global_position) != level:
			hung.append("этаж %d, %+.0f px: y %.1f, на полу %s" % [level, off, player.global_position.y - stand_y,
					str(player.on_ground)])
	ok("отпустил лесенку у самого пола — чуть ниже или чуть выше — котик встаёт на него, а не висит", hung.is_empty(),
			"; ".join(hung))
	ok("карта дома накрывает героя и на верхнем этаже — хост верит, что он в гостях", it.covers(player.global_position)
			and HouseInterior.may_cover(home.door_pos(), player.global_position, HouseInterior.reach_up(home))
			and NetPlayers.indoor_spot(player.global_position) and player.indoors(),
			"герой выше двери на %.0f px, дом тянется на %.0f" % [home.door_pos().y - player.global_position.y,
			HouseInterior.reach_up(home)])
	var bed: Dictionary = _item_of(it, "bed")
	ok("лежанка и секретик — на верхнем этаже", not bed.is_empty() and int(bed["f"]) == top
			and int(_item_of(it, "secret").get("f", -1)) == top)
	# Сон героя клиента считает хост: дом горожанина он узнаёт по месту героя, а не по хозяину.
	# Раньше хост искал «свой дом» героя — и сон в городе не лечил.
	player.fatigue = Balance.SLEEP_MIN + 1.0
	var napped: String = player.net_nap(0xFF)
	ok("хост засчитывает сон на лежанке в доме горожанина, а вдали от домов — нет", napped == "nap" and player.sleeping,
			"«%s»" % napped)
	player.wake_up(false)
	var here: Vector2 = player.global_position
	player.global_position = here + Vector2(0.0, -900.0)
	player.fatigue = Balance.SLEEP_MIN + 1.0
	var far_nap: String = player.net_nap(0xFF)
	if player.sleeping:
		player.wake_up(false)
	player.global_position = here
	player.vel = Vector2.ZERO
	ok("в небе над городом хост сон не засчитывает", far_nap == "", "«%s»" % far_nap)
	await wait(0.2)
	player.global_position = Vector2(it.ladder_x(), it.global_position.y + it.floor_y(top) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	ok("наверху у лесенки подсказка", UI.hud.hint_text == "W / S — лезть по лесенке", "«%s»" % UI.hud.hint_text)
	hold(KEY_S)
	var down: bool = await wait_until(func() -> bool:
		return it.floor_of(player.global_position) == 0 and player.on_ground, 14.0)
	release(KEY_S)
	await wait(0.3)
	ok("S по лесенке — снова на первом этаже", down and it.floor_of(player.global_position) == 0,
			"этаж %d" % it.floor_of(player.global_position))
	await _leave(it)
	ok("вышел из дома на улицу", player.house == null and home.interior == null and not player.indoors())


## Войти в дом h клавишей E у двери. Карта дома или null.
func _enter(h: VillageHouse) -> HouseInterior:
	player.global_position = h.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()
	var it: HouseInterior = h.interior
	ok("E у двери — герой в доме («%s»)" % h.trade(), player.house == h and it != null)
	return it if player.house == h else null


func _leave(it: HouseInterior) -> void:
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.25)
	await _press_e()


## Подняться по лесенке с первого этажа на этаж top.
func _climb(it: HouseInterior, top: int) -> void:
	player.global_position = Vector2(it.ladder_x(), it.door_spawn().y)
	player.vel = Vector2.ZERO
	await wait(0.2)
	hold(KEY_W)
	await wait_until(func() -> bool:
		return player.global_position.y - it.global_position.y <= it.floor_y(top) - 10.0, 14.0)
	release(KEY_W)
	await wait(0.4)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


## Встать у вещи kind и нажать E. Подсказка, что была перед нажатием ("" — вещи нет).
func _use(it: HouseInterior, kind: String) -> String:
	var x: Dictionary = _item_of(it, kind)
	if x.is_empty():
		return ""
	player.global_position = it.item_pos(x)
	player.vel = Vector2.ZERO
	await wait(0.25)
	var hint: String = UI.hud.hint_text
	await _press_e()
	return hint


# ------------------------------------------------------------------ БАНК И РАТУША

func _visit_bank() -> void:
	var bank: VillageHouse = _house_of("bank")
	ok("банк в городе есть", bank != null)
	if bank == null:
		return
	var it: HouseInterior = await _enter(bank)
	if it == null:
		return
	ok("в банке — окошко кассира, сейф и монеты, клубка и миски внизу нет", _has_all(_kinds(it, 0), ["teller", "safe", "coins"])
			and not _kinds(it, 0).has("yarn") and not _kinds(it, 0).has("bowl"), str(_kinds(it, 0)))
	var fish: int = Profile.read_fish()
	var hint: String = await _use(it, "teller")
	ok("у окошка подсказка — спросить про рыбки", hint == "[E] — спросить в окошке про свои рыбки", "«%s»" % hint)
	ok("кассир называет рыбки героя", note_has("у тебя %d " % fish) and note_has("Банк Города котиков"),
			"рыбок %d" % fish)
	hint = await _use(it, "safe")
	ok("сейф закрыт: крутишь ручку — не открывается", hint == "[E] — покрутить ручку сейфа" and note_has("сейф закрыт"), "«%s»" % hint)
	ok("от разговора с кассиром рыбок не прибавилось", Profile.read_fish() == fish, "%d → %d" % [fish, Profile.read_fish()])
	await _leave(it)


func _visit_hall() -> void:
	var hall: VillageHouse = World.town_hall
	if hall == null:
		return
	var it: HouseInterior = await _enter(hall)
	if it == null:
		return
	ok("в ратуше три этажа: зал, кабинет и комната часов", it.floors == HouseInterior.HALL_FLOORS
			and _has_all(_kinds(it, 0), ["desk", "board", "flagpole"]), "этажей %d, в зале %s" % [it.floors, _kinds(it, 0)])
	# Первым листком на доске — поручение города (CityBoard, сценарий city_board), дальше —
	# объявления по кругу.
	var hint: String = await _use(it, "board")
	var first: bool = note_has("Поручение города.")
	await _press_e()
	var second: bool = note_has(String(HouseInterior.HALL_NOTES[0]))
	await _press_e()
	ok("доска ратуши: первым листком — поручение города, дальше листаются объявления",
			hint == "[E] — почитать, что просит город" and first and second and note_has(String(HouseInterior.HALL_NOTES[1])),
			"«%s»" % hint)
	var top: int = it.floors - 1
	await _climb(it, top)
	var room: Vector2i = it.span_of(top)
	ok("по лесенке — в комнату часов в башне", it.floor_of(player.global_position) == top and player.on_ground,
			"этаж %d" % it.floor_of(player.global_position))
	# Стены башни держат: дальше комнаты герой не уходит ни влево, ни вправо.
	hold(KEY_A)
	await wait(1.6)
	release(KEY_A)
	await wait(0.2)
	var left_x: float = player.global_position.x - it.global_position.x
	hold(KEY_D)
	await wait(2.4)
	release(KEY_D)
	await wait(0.2)
	var right_x: float = player.global_position.x - it.global_position.x
	ok("стены башни держат героя в комнате часов", left_x >= float(room.x) * HouseInterior.C
			and left_x < float(room.x + 1) * HouseInterior.C and right_x <= float(room.y) * HouseInterior.C
			and right_x > float(room.y - 1) * HouseInterior.C and it.floor_of(player.global_position) == top,
			"x от %.0f до %.0f, комната %s" % [left_x, right_x, room])
	hint = await _use(it, "gears")
	ok("механизм часов: подсказка и бой", hint == "[E] — посмотреть, как идут часы на башне" and note_has("Бом!"), "«%s»" % hint)
	# Секретик ратуши — свой (ключ — дело дома, а не вид фасада) и лежит в башне.
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	hint = await _use(it, "secret")
	await _press_e()
	ok("секретик ратуши — в башне: +2 рыбки, второй раз пусто", int(_item_of(it, "secret").get("f", -1)) == top
			and Profile.read_fish() == fish0 + 2 and Profile.read_flag("secrets", it.secret_key()),
			"%d → %d, «%s»" % [fish0, Profile.read_fish(), hint])
	Game.fish_in_scenario = false
	ok("у ратуши секретик свой, а не общий с домами горожан", it.secret_key() == "%d_hall" % int(World.world_seed)
			and not Profile.read_flag("secrets", "%d_home" % int(World.world_seed)), it.secret_key())
	await _leave(it)


# ------------------------------------------------------------------ ВЕЩЬ У ДВЕРИ

## Вещь в соседней с дверью клетке: раньше E у неё выводил на улицу — дверь забирала E у всего
## рядом. Теперь E достаётся тому, что ближе к герою.
func _item_by_door() -> void:
	var found: VillageHouse = null
	var kind: String = ""
	for h in _town():
		var vh: VillageHouse = h
		var probe: HouseInterior = vh.open_interior()
		for x in probe.items:
			if int(x["f"]) == 0 and probe.item_pos(x).distance_to(probe.door_spawn()) < HouseInterior.DOOR_REACH:
				found = vh
				kind = String(x["kind"])
		vh.close_interior()
		if found != null:
			break
	ok("в городе есть дом, где вещь стоит вплотную к двери", found != null)
	if found == null:
		return
	await wait(0.1)
	var it: HouseInterior = await _enter(found)
	if it == null:
		return
	var hint: String = await _use(it, kind)
	ok("вещь вплотную к двери: E — по вещи, герой остаётся в доме", player.house == found
			and hint != "" and hint != HUD.HINT_HOUSE_OUT and hint == it.hint_at(it.item_pos(_item_of(it, kind))),
			"%s: «%s»" % [kind, hint])
	if player.house != found:
		return
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.25)
	ok("у самой двери — по-прежнему выход", UI.hud.hint_text == HUD.HINT_HOUSE_OUT, "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("E у двери — на улицу", player.house == null)


# ------------------------------------------------------------------ ПОДСКАЗКА У ДВЕРИ

func _door_hints() -> void:
	var wrong: Array = []
	var seen: int = 0
	for t in ["bank", "fish", "green", "toys", "hall", "home"]:
		var h: VillageHouse = _house_of(String(t))
		if h == null:
			wrong.append("нет дома «%s»" % t)
			continue
		player.global_position = h.door_pos() + Vector2(0.0, 5.0)
		player.vel = Vector2.ZERO
		await wait(0.3)
		seen += 1
		if UI.hud.hint_text != HUD.town_door_hint(String(t)):
			wrong.append("%s: «%s»" % [t, UI.hud.hint_text])
	ok("у двери подсказка по вывеске: в банк, в лавку, в ратушу, в гости", seen == 6 and wrong.is_empty(), "; ".join(wrong))
	ok("у каждой вывески своя подсказка, у жилого дома — «в гости»", HUD.town_door_hint("home") == HUD.HINT_TOWN_HOUSE
			and HUD.town_door_hint("bank") != HUD.town_door_hint("fish") and HUD.town_door_hint("hall").contains("ратуш")
			and HUD.town_door_hint("bank").contains("банк"))
	if World.bakery != null:
		player.global_position = (World.bakery as VillageHouse).door_pos() + Vector2(0.0, 5.0)
		player.vel = Vector2.ZERO
		await wait(0.3)
		ok("у пекарни подсказка прежняя", UI.hud.hint_text == HUD.HINT_BAKERY, "«%s»" % UI.hud.hint_text)


# ------------------------------------------------------------------ СОСЕДИ ЧЕРЕЗ СТЕНУ (#1037)

## Карта дома шире дома, а дома Города стоят стена к стене: карты соседей накрывают друг друга.
## Дом чужого героя (прокси хоста, марионетка клиента) — тот, в который он вошёл: его
## запоминают на входе (Player.net_set_inside). Свой герой тут стоит за чужого: ему приходят
## «пакеты» — в гостях или нет и где он стоит.
func _neighbors() -> void:
	# Расчёт краёв карты без самой карты сходится с построенной картой — у каждого дома.
	var off: Array = []
	for h in World.village_houses:
		var vh: VillageHouse = h
		var had: bool = vh.interior != null
		var it: HouseInterior = vh.open_interior()
		var span: Vector2 = HouseInterior.span_x(vh)
		if absf(span.x - it.global_position.x) > 0.01 or absf(span.y - (it.global_position.x + float(it.cols) * HouseInterior.C)) > 0.01 \
				or not is_equal_approx(it.door_spawn().x, vh.door_pos().x):
			off.append("%s: %s против %.0f" % [vh.trade(), str(span), it.global_position.x])
		if not had:
			vh.close_interior()
	ok("края карты дома считаются и без карты — как у построенной; вошедший стоит ровно у двери", off.is_empty(), str(off))
	# Пары соседей, у которых карты накрывают друг друга; берём самую широкую, где место гостя у
	# стены ближе к чужой двери, чем к своей.
	var pairs: int = 0
	var a: VillageHouse = null
	var b: VillageHouse = null
	var widest: float = 0.0
	var gap: float = HouseInterior.C + 9.0
	var doors: float = INF
	for ha in World.village_houses:
		for hb in World.village_houses:
			var la: VillageHouse = ha
			var rb: VillageHouse = hb
			if la == rb or rb.door_pos().x <= la.door_pos().x or absf(rb.door_pos().y - la.door_pos().y) > 1.0:
				continue
			doors = minf(doors, rb.door_pos().x - la.door_pos().x)
			var over: float = HouseInterior.span_x(la).y - HouseInterior.span_x(rb).x
			if over < 2.0 * HouseInterior.C:
				continue
			pairs += 1
			var gx: float = HouseInterior.span_x(rb).x + gap
			if over > widest and absf(gx - la.door_pos().x) + 8.0 < absf(gx - rb.door_pos().x):
				widest = over
				a = la
				b = rb
	print("  [соседи] пар домов с накрывающими друг друга картами: %d, самое широкое — %.0f px; двери не ближе %.0f px" % [pairs,
			widest, doors])
	ok("в городе есть соседи, чьи карты накрывают друг друга, а двери домов — не ближе двух Player.NET_ENTER_REACH",
			a != null and b != null and doors > 2.0 * Player.NET_ENTER_REACH, "пар %d, двери от %.0f px" % [pairs, doors])
	if a == null or b == null:
		return
	var home: Vector2 = player.global_position
	var door_b: Vector2 = b.door_pos() + Vector2(0.0, 5.0)
	var wall: Vector2 = Vector2(HouseInterior.span_x(b).x + gap, door_b.y)
	# Вошёл в дом Б: стоит у его двери.
	player.net_set_inside(true, door_b)
	player.global_position = door_b
	var entered: bool = player.guest_house() == b
	# Подошёл к стене со стороны соседа: дверь дома А ближе, его карта накрывает героя.
	player.net_set_inside(true, wall)
	player.global_position = wall
	ok("чужой герой вошёл в дом Б и подошёл к стене соседа: по месту вышел бы дом А, а дом его — по-прежнему Б", entered
			and World.house_around(wall) == a and player.guest_house() == b and CityShop.shop_of(player, IDs.I.PIE) == null,
			"по месту «%s», дом «%s»" % [(World.house_around(wall) as VillageHouse).trade() if World.house_around(wall) != null else "нет",
			(player.guest_house() as VillageHouse).trade() if player.guest_house() is VillageHouse else "нет"])
	ok("его место для мира — у двери дома Б", player.street_pos().distance_to(b.door_pos()) < 8.0, str(player.street_pos()))
	# Вышел.
	player.net_set_inside(false, door_b)
	player.global_position = door_b
	ok("вышел — дома нет", player.guest_house() == null and player.net_house == null and not player.indoors())
	# Вход не застали: первый же пакет — уже у стены. Тогда — по месту, как раньше.
	player.net_set_inside(true, wall)
	player.global_position = wall
	var guessed: bool = player.guest_house() == World.house_around(wall)
	player.net_set_inside(false, wall)
	# «Вышел» потерялся, а герой уже в другом доме, далеко: запомненный дом его не накрывает.
	var far: VillageHouse = null
	for h in World.village_houses:
		var vh: VillageHouse = h
		if far == null or absf(vh.door_pos().x - b.door_pos().x) > absf(far.door_pos().x - b.door_pos().x):
			far = vh
	player.net_set_inside(true, door_b)
	var jumped: bool = false
	if far != null and not HouseInterior.may_cover(b.door_pos(), far.door_pos(), HouseInterior.reach_up(b)):
		player.net_set_inside(true, far.door_pos() + Vector2(0.0, 5.0))
		player.global_position = far.door_pos() + Vector2(0.0, 5.0)
		jumped = player.guest_house() == far
	# Мир перестроен (перелёт в другой край): запомненный дом удалён, а герой всё ещё «в гостях».
	# Удалённый узел — не повод для ошибки: дом берётся заново.
	player.net_set_inside(false, door_b)
	player.net_set_inside(true, door_b)
	player.global_position = door_b
	var gone_house: Node2D = Node2D.new()
	player.net_house = gone_house
	gone_house.free()
	var by_place: bool = player.guest_house() == World.house_around(door_b)   # удалённый дом не возвращается
	player.net_set_inside(true, door_b)
	var rebuilt: bool = by_place and player.net_house == b and player.guest_house() == b
	player.net_set_inside(false, door_b)
	# В небе над городом карты домов нет: «в гостях» там — без дома.
	var sky: Vector2 = door_b + Vector2(0.0, -900.0)
	player.net_set_inside(true, sky)
	player.global_position = sky
	var nowhere: bool = player.guest_house() == null
	player.net_set_inside(false, sky)
	player.global_position = home
	player.vel = Vector2.ZERO
	ok("вход не застали — дом по месту; оказался вне карты запомненного дома — дом заново; в небе дома нет",
			guessed and jumped and nowhere, "по месту %s, другой дом %s, небо %s" % [str(guessed), str(jumped), str(nowhere)])
	ok("запомненный дом удалён вместе с миром — без ошибки, дом берётся заново", rebuilt)
