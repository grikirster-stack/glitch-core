extends ScenarioBase
## Город котиков — город, а не посёлок (docs/city.md). Отзыв владельца: «на ожидаемом городе
## котиков помимо деревни стоял всего один какой-то дом»: домики шли одной линией в сторону
## от Мурграда, и прилетевший видел у площадки одну пекарню.
##  * кварталы стоят у площадки котолёта и сплошь от неё до Мурграда, за Мурградом — ещё квартал;
##    пекарня — первый дом у площадки, ратуша с часами — рядом с ней или напротив;
##  * дома в два-четыре этажа, стена к стене; под каждым — твёрдая улица, над улицей пусто;
##  * улица вымощена (свой вид земли, как снег у Снега), за городом — луг; флора лишайника на
##    мостовой не растёт, озёра и дикие растения в город не встают, а всё для пирога в мире есть;
##  * город на виду: центр открыт с посадки, исследованные улицы туман не затемняет;
##  * мир на том же сиде — тот же; другим краям город не достаётся;
##  * мир, записанный до кварталов: улицы достраиваются при загрузке, постройки игрока целы;
##    фонари прежних домиков без столбиков в воздухе не висят, фонари игрока и на кронштейнах целы (#1044).

const HOMES: Array = [31337, 4242, 12345, 2]

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	var meadow_houses: int = World.village_houses.size()
	ok("в стартовом мире города нет: мостовой и кварталов нет", World.city_span.x < 0 and not World.is_paved(World.W / 2)
			and World.city_lots.is_empty() and World.town_hall == null and not World.city_rect(World.city_span).has_area())
	for home in HOMES:
		# Сид города — от сида дома, как при перелёте котолётом (Voyage._fresh_world).
		make_biome(Biomes.CITY, Biomes.world_seed(int(home), Biomes.CITY))
		await wait(0.1)
		_layout(int(home), meadow_houses)
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	await wait(0.3)
	_houses()
	_ground()
	_nature()
	await _in_view()
	await _cable_ride()
	_same_seed()
	_old_save()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("после города стартовый мир прежний: мостовой нет", World.city_span.x < 0 and not World.is_paved(World.W / 2)
			and World.cell_atlas(World.W / 2 + 30, World.surface[World.W / 2 + 30]) == _grass_cell(World.W / 2 + 30, 0))
	finish()


## Дома города (не Мурграда): [VillageHouse].
func _town() -> Array:
	var out: Array = []
	for h in World.village_houses:
		var o: int = (h as VillageHouse).owner_index()
		if o == VillageHouse.TOWN or o == VillageHouse.BAKERY:
			out.append(h)
	return out


## Участок дома: левая колонка и колонка за правым краем.
func _lot(h: VillageHouse) -> Vector2i:
	var fp: Vector2i = h.footprint()
	var left: int = int(round(h.floor_left.x / float(World.TILE))) + fp.x
	return Vector2i(left, left + fp.y - fp.x)


func _floor_row(h: VillageHouse) -> int:
	return int(round(h.floor_left.y / float(World.TILE)))


# ------------------------------------------------------------------ РАСКЛАДКА

func _layout(home: int, meadow_houses: int) -> void:
	var bx: int = World.W / 2
	var vx: int = World.village_cell.x
	var town: Array = _town()
	var tag: String = "дом %d" % home
	ok("%s: домов города втрое больше, чем в Мурграде" % tag, town.size() >= meadow_houses * 3
			and World.village_houses.size() >= meadow_houses * 4, "%d города, всего %d" % [town.size(), World.village_houses.size()])
	# Пекарня — у самой площадки: её участок касается площади лагеря.
	var bl: Vector2i = _lot(World.bakery) if World.bakery != null else Vector2i(-99, -99)
	var bakery_gap: int = mini(absi(bl.x - (bx + World.CITY_SQUARE + 1)), absi(bl.y - (bx - World.CITY_SQUARE)))
	ok("%s: пекарня — первый дом у площадки котолёта" % tag, World.bakery != null and bakery_gap == 0, "участок %s, зазор %d" % [bl, bakery_gap])
	var hall: VillageHouse = World.town_hall
	var hl: Vector2i = _lot(hall) if hall != null else Vector2i(-99, -99)
	ok("%s: ратуша с часами — у площадки, сразу за площадью или за пекарней" % tag, hall != null and hall.landmark == "hall"
			and hall.deco.has("clock") and mini(absi(hl.x - bx), absi(hl.y - bx)) <= 36, "участок %s" % hl)
	# По обе стороны лагеря в 80 клетках — дома (городские или Мурграда).
	var left: int = 0
	var right: int = 0
	for h in World.village_houses:
		var l: Vector2i = _lot(h)
		var c: int = (l.x + l.y) / 2
		if c < bx and bx - c <= 80:
			left += 1
		elif c > bx and c - bx <= 80:
			right += 1
	ok("%s: дома стоят по обе стороны лагеря" % tag, left >= 3 and right >= 3, "слева %d, справа %d" % [left, right])
	# На пути к Мурграду нет пустыря: в каждом окне в 24 клетки между площадью и деревней — дом.
	var side: int = 1 if vx >= bx else -1
	var from: int = bx + side * (World.CITY_SQUARE + 1)
	var to: int = vx - side * (World.VILLAGE_HALF + 1)
	var holes: Array = []
	var x: int = from
	while (to - x) * side >= 24:
		var seen: bool = false
		for l in World.city_lots:
			if l.y > mini(x, x + side * 23) and l.x <= maxi(x, x + side * 23):
				seen = true
		if not seen:
			holes.append(x)
		x += side * 24
	ok("%s: от площадки до Мурграда — сплошь кварталы" % tag, holes.is_empty(), "пустыри у %s (от %d до %d)" % [holes, from, to])
	# За Мурградом город продолжается.
	var beyond: int = 0
	for l in World.city_lots:
		if (l.x - vx) * side > World.VILLAGE_HALF:
			beyond += 1
	ok("%s: Мурград — старая часть города, а не его край" % tag, beyond >= World.CITY_WING_MIN.y, "за деревней домов %d" % beyond)
	# Улица: ступенька между соседними колонками не выше двух клеток.
	var step: int = 0
	for cx in range(World.city_span.x + 1, World.city_span.y + 1):
		step = maxi(step, absi(World.surface[cx] - World.surface[cx - 1]))
	ok("%s: улица ровная — ступеньки не выше двух клеток" % tag, step <= 2, "ступенька %d" % step)
	# Озёра — за городом.
	var wet: Array = []
	for lk in World.lakes:
		if int(lk[0]) + int(lk[1]) > World.city_span.x and int(lk[0]) < World.city_span.y:
			wet.append(lk)
	ok("%s: озёр в городе нет" % tag, wet.is_empty(), str(wet))
	# Котолёт садится на площадь, а не в дом.
	var pad: Vector2i = Game.voyage.find_pad(World.world_to_cell(World.spawn_point))
	var in_lot: bool = false
	for l in World.city_lots:
		if pad.x >= l.x - 1 and pad.x <= l.y:
			in_lot = true
	ok("%s: площадка котолёта — на площади лагеря" % tag, pad.x >= 0 and absi(pad.x - bx) <= World.CITY_SQUARE and not in_lot, str(pad))
	_tower(tag)
	_cable_plan(tag)


## Башня ратуши — выше любого дома города вместе с его трубой: в каждом мире, а не в одном.
func _tower(tag: String) -> void:
	var hall: VillageHouse = World.town_hall
	if hall == null:
		return
	var tower_top: float = 0.0
	for p in hall.parts:
		if bool(p.get("tower", false)):
			tower_top = float(p["r1"]) + float(p["rise"]) / VillageHouse.C
	var others_top: float = 0.0
	for h in _town():
		if h != hall:
			others_top = maxf(others_top, _house_top(h))
	ok("%s: башня ратуши выше всех домов города" % tag, tower_top > others_top,
			"башня %.1f клеток, дома до %.1f" % [tower_top, others_top])


# ------------------------------------------------------------------ ДОМА

func _houses() -> void:
	var town: Array = _town()
	var tall: int = 0
	var low: Array = []
	var too_tall: Array = []
	var touching: int = 0
	var shops: int = 0
	for h in town:
		var house: VillageHouse = h
		if house.owner_index() == VillageHouse.BAKERY:
			continue
		var fl: int = house.floors()
		if fl < 2:
			low.append(_lot(house))
		if fl > 4:
			too_tall.append(_lot(house))
		if fl >= 3:
			tall += 1
		if house.deco.has("shop"):
			shops += 1
		var l: Vector2i = _lot(house)
		for o in World.city_lots:
			if o.x == l.y or o.y == l.x:
				touching += 1
				break
	ok("городские дома — от двух до четырёх этажей", low.is_empty() and too_tall.is_empty(), "ниже %s, выше %s" % [low, too_tall])
	ok("в три этажа и выше — не меньше пяти домов", tall >= 5, "%d" % tall)
	ok("дома стоят стена к стене: у большинства есть сосед вплотную", touching >= (town.size() - 1) * 2 / 3, "%d из %d" % [touching, town.size() - 1])
	ok("у части домов внизу лавка под навесом", shops >= 3, "%d" % shops)
	var hall: VillageHouse = World.town_hall
	var tower_top: float = 0.0
	for p in hall.parts:
		if bool(p.get("tower", false)):
			tower_top = float(p["r1"]) + float(p["rise"]) / VillageHouse.C
	var others_top: float = 0.0
	for h in town:
		if h == hall:
			continue
		for p in (h as VillageHouse).parts:
			others_top = maxf(others_top, float(p["r1"]) + float(p["rise"]) / VillageHouse.C)
	ok("башня ратуши выше всех домов города — её видно от площадки", tower_top > others_top and tower_top >= 14.0,
			"башня %.1f клеток, дома до %.1f" % [tower_top, others_top])
	ok("выше башни город небо не занимает", tower_top + 2.0 <= float(World.CITY_CLEAR_UP), "%.1f из %d" % [tower_top, World.CITY_CLEAR_UP])
	# Под каждым домом — твёрдая улица, над ней — воздух на всю высоту дома; пол не копается.
	var bad: Array = []
	for h in town:
		var house: VillageHouse = h
		var l: Vector2i = _lot(house)
		var row: int = _floor_row(house)
		for x in range(l.x, l.y):
			if not World.is_solid_cell(Vector2i(x, row)) or World.get_tile(x, row) == IDs.T.WATER:
				bad.append("дыра %s" % Vector2i(x, row))
			for dy in range(1, 13):
				if World.is_solid_cell(Vector2i(x, row - dy)):
					bad.append("порода в доме %s" % Vector2i(x, row - dy))
					break
			if not World.is_protected(Vector2i(x, row)):
				bad.append("пол копается %s" % Vector2i(x, row))
	ok("под домами твёрдая улица, в домах нет породы и воды, пол не подкопать", bad.is_empty(), str(bad.slice(0, 6)))
	ok("в дом горожанина можно зайти: внутри два этажа", World.town_hall.has_upper() and (town[town.size() - 1] as VillageHouse).has_upper())


# ------------------------------------------------------------------ МОСТОВАЯ

## Клетка атласа травы в (x, поверхность) для атласного биома bio.
func _grass_cell(x: int, bio: int) -> Vector2i:
	var y: int = World.surface[x]
	var alt: int = ((x * 374761393 + y * 668265263) >> 15) & (DB.TEX_ALTS - 1)
	return DB.atlas_var[IDs.T.GRASS * DB.VARIANTS + DB.variant_index(bio, alt, World._cell_variant(x, y, IDs.T.GRASS) & 15)]


func _ground() -> void:
	var span: Vector2i = World.city_span
	var paved_ok: bool = true
	var first_bad: int = -1
	for l in World.city_lots:
		for x in range(l.x, l.y):
			if not World.is_paved(x) or World.get_tile(x, World.surface[x]) != IDs.T.GRASS \
					or World.cell_atlas(x, World.surface[x]) != _grass_cell(x, DB.BIO_PAVED):
				paved_ok = false
				first_bad = x
	ok("под домами и на площади — мостовая (свой вид земли)", paved_ok and World.is_paved(World.W / 2 + 18)
			and World.is_paved(World.village_cell.x), "первая не мощёная колонка %d" % first_bad)
	var out: int = span.x - 12
	ok("за городом — луг: трава прежняя", not World.is_paved(out) and not World.is_paved(span.y + 12)
			and (World.get_tile(out, World.surface[out]) != IDs.T.GRASS
			or World.cell_atlas(out, World.surface[out]) == _grass_cell(out, 0)), "колонка %d" % out)
	ok("мостовая в атласе — не трава луга", _grass_cell(span.x + 2, DB.BIO_PAVED) != _grass_cell(span.x + 2, 0)
			and DB.BIOMES == DB.BIO_PAVED + 1)
	# Камень мостовой — сиреневато-серый, не горчичный лишайник: первый ряд клетки.
	var tile: Image = DB.variant_image(IDs.T.GRASS, DB.BIO_PAVED, 0, 1)
	var grass: Image = DB.variant_image(IDs.T.GRASS, 0, 0, 1)
	var stone: Color = tile.get_pixel(1, 1)
	var moss: Color = grass.get_pixel(1, 1)
	ok("брусчатка серая, лишайник луга горчичный", absf(stone.r - stone.b) < 0.12 and moss.r - moss.b > 0.25,
			"камень %s, лишайник %s" % [stone.to_html(false), moss.to_html(false)])
	# Флора лишайника на мостовой не растёт: по всему городу в клетке над улицей декора нет.
	var d = World.decor
	var grown: Array = []
	for x in range(span.x, span.y + 1):
		if World.get_tile(x, World.surface[x]) == IDs.T.GRASS and d.expected_at(x, World.surface[x] - 1) != 0:
			grown.append(x)
	ok("пузырники и дождевики на мостовой не растут", grown.is_empty(), str(grown.slice(0, 8)))


# ------------------------------------------------------------------ ПРИРОДА

func _nature() -> void:
	var span: Vector2i = World.city_span
	var kinds: Dictionary = {}
	var inside: Array = []
	var alley: int = 0
	for p in World.plants:
		var plant: Plant = p
		var kind: String = String(plant.kind)
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		var cx: int = World.world_to_cell(plant.global_position).x
		if World.city_trees.has(Vector2i(cx, World.surface[cx])):
			alley += 1
			continue
		if absi(cx - World.village_cell.x) <= World.VILLAGE_HALF + 4:
			continue   # садики и околица Мурграда — свои
		for l in World.city_lots:
			if cx >= l.x and cx < l.y:
				inside.append("%s в доме %s" % [kind, l])
	ok("дикие растения на участки домов не встают", inside.is_empty(), str(inside))
	var rubber_spots: int = (World.city_spots["rubber"] as Array).size()
	ok("в переулках растут деревья: сакуры, яблони и каучуковые", alley == World.city_trees.size()
			and alley + rubber_spots >= 4 and rubber_spots >= 2, "сакур и яблонь %d, каучуковых %d" % [alley, rubber_spots])
	# Сквер у площади: мука, яйцо и сок — в первой же прогулке, как на лугах других краёв.
	var near: Dictionary = {}
	var off_spot: Array = []
	for kind in ["wheat", "nest", "rubber"]:
		for c in World.city_spots[kind]:
			var cell: Vector2i = c
			var found: bool = false
			for p in World.plants:
				if String((p as Plant).kind) == kind and World.world_to_cell((p as Plant).global_position).x == cell.x:
					found = true
			if not found or World.city_built(cell.x) or World.get_tile(cell.x, cell.y) != IDs.T.GRASS \
					or World.get_tile(cell.x, cell.y - 1) != IDs.T.AIR:
				off_spot.append("%s %s" % [kind, cell])
			# «У лагеря» — как на лугах других краёв: World.PIE_PLANTS и RUBBER_NEAR.
			var reach: int = World.RUBBER_NEAR.y if kind == "rubber" else int(World.PIE_PLANTS[kind]["near"].y)
			if absi(cell.x - World.W / 2) <= reach:
				near[kind] = int(near.get(kind, 0)) + 1
	ok("в сквере у площади растут колоски, гнездо пыхтунов и каучуковое дерево — в первой же прогулке от лагеря",
			off_spot.is_empty() and int(near.get("wheat", 0)) >= 1 and int(near.get("nest", 0)) >= 1
			and int(near.get("rubber", 0)) >= 1, "у лагеря %s, не на месте %s" % [near, off_spot])
	ok("всё для пирога в мире города есть: колоски, гнёзда пыхтунов, сакуры", int(kinds.get("wheat", 0)) >= 6
			and int(kinds.get("nest", 0)) >= 4 and int(kinds.get("sakura", 0)) >= 3, str(kinds))
	# Город не закапывает подземелье: вентиляции на месте, терминалы руин целы.
	var lost: Array = []
	for v in World.vents:
		if World.is_solid_cell(v):
			lost.append("вентиляция %s" % v)
	for t in World.terminals:
		if World.get_tile_v(t) != IDs.T.TERMINAL:
			lost.append("терминал %s" % t)
	ok("под городом всё цело: вентиляции открыты, терминалы на месте", lost.is_empty(), str(lost))
	ok("за городом остаётся луг: не меньше трети мира", span.y - span.x + 1 <= World.W * 2 / 3, "город %d клеток из %d" % [span.y - span.x + 1, World.W])


# ------------------------------------------------------------------ ГОРОД НА ВИДУ

func _fog() -> FogLayer:
	for n in scene.get_children():
		if n is FogLayer:
			return n
	return null


func _in_view() -> void:
	var bx: int = World.W / 2
	var hall_x: int = _lot(World.town_hall).x + 4
	var bakery_x: int = _lot(World.bakery).x + 4
	var top: int = World.surface[hall_x] - 14
	ok("центр города открыт с посадки: ратуша до шпиля и пекарня видны сразу",
			World.is_explored(Vector2i(hall_x, top)) and World.is_explored(Vector2i(hall_x, World.surface[hall_x] - 1))
			and World.is_explored(Vector2i(bakery_x, World.surface[bakery_x] - 3)), "ратуша %d, пекарня %d" % [hall_x, bakery_x])
	var deep: Vector2i = Vector2i(bx + 30, World.surface[bx + 30] + 8)
	ok("подземелье под городом закрыто, край города — тоже", not World.is_explored(deep)
			and not World.is_explored(Vector2i(World.city_span.x + 1, World.surface[World.city_span.x + 1] - 2)))
	var fog: FogLayer = _fog()
	await wait(0.7)
	var lit: Rect2 = World.yard_lit_rect()
	var want: Rect2i = World.city_rect(World.city_span)
	ok("город на виду: исследованные улицы туман не затемняет — от края до края", fog != null and lit.has_area()
			and fog.home_rect() == lit and int(lit.position.x) == want.position.x * World.TILE
			and int(lit.size.x) == want.size.x * World.TILE, "%s" % lit)
	# После посадки — общий план: камера смотрит на середину между ратушей и пекарней.
	var view: Vector2 = World.city_view()
	var view_cell: Vector2i = World.world_to_cell(view)
	var hall_mid: float = World.town_hall.floor_left.x + World.town_hall.wall_w() * 0.5
	var bakery_mid: float = World.bakery.floor_left.x + World.bakery.wall_w() * 0.5
	ok("общий план смотрит между ратушей и пекарней, над улицей", view.is_finite()
			and view.x >= minf(hall_mid, bakery_mid) and view.x <= maxf(hall_mid, bakery_mid)
			and view_cell.y < World.surface[bx], str(view_cell))
	var reach: int = 36   # полкадра общего плана, клеток
	ok("всё, что видно на общем плане, открыто с посадки", World.is_explored(Vector2i(view_cell.x - reach, World.surface[view_cell.x - reach] - 2))
			and World.is_explored(Vector2i(view_cell.x + reach, World.surface[view_cell.x + reach] - 2))
			and World.is_explored(Vector2i(view_cell.x, view_cell.y - 12)))
	var vz: ViewZoom = player.view_zoom
	vz.skip_intro()
	var zoom0: float = vz.target
	Game.voyage.biome = Biomes.CITY
	Game.voyage._landed()
	ok("посадка в городе: камера на общем плане смотрит на площадь, зум игрока прежний", vz.intro_on()
			and is_equal_approx(vz.current, ViewZoom.INTRO_FROM) and is_equal_approx(vz.target, zoom0)
			and (player.global_position + vz.position).distance_to(view) < 2.0, "%s" % vz.position)
	ok("о посадке сказано: край и чем он знаменит", note_has("Город котиков") and note_has("ратуша с часами"))
	vz.skip_intro()
	ok("показ кончился — камера у котика", not vz.intro_on() and vz.position.x == 0.0)
	Game.voyage.biome = World.biome


# ------------------------------------------------------------------ ТОТ ЖЕ СИД

func _sign() -> String:
	var bits: PackedStringArray = PackedStringArray()
	for h in _town():
		var house: VillageHouse = h
		bits.append("%s/%d/%s" % [_lot(house), _floor_row(house), house.signature()])
	return "|".join(bits)


func _same_seed() -> void:
	var sd: int = World.world_seed
	var before: String = _sign()
	var tiles0: PackedByteArray = World.tiles.duplicate()
	make_biome(Biomes.CITY, sd)
	ok("на том же сиде город тот же: дома, участки и клетки мира", _sign() == before and World.tiles == tiles0)
	var looks: Dictionary = {}
	for h in _town():
		looks[(h as VillageHouse).signature()] = true
	ok("двух одинаковых домов почти нет", looks.size() >= _town().size() - 2, "%d разных из %d" % [looks.size(), _town().size()])


# ------------------------------------------------------------------ КАНАТКА

## Линия канатки стоит по плану: опоры, один канат через все, гондола.
func _cable_stands() -> bool:
	var plan: Dictionary = World.city_cable
	if plan.is_empty():
		return false
	var cw: Cableway = World.cableway
	var pyl: Array = plan["pylons"]
	for c in pyl:
		if not cw.is_pylon(c):
			return false
	var line: Array = cw.line_of(pyl[0])
	var back: Array = pyl.duplicate()
	back.reverse()
	return (line == pyl or line == back) and not cw.cabin_on_line(pyl[0]).is_empty()


## Убрать канатку из словаря сохранения: опоры, рычаг, огонёк, канаты и гондолу.
func _drop_cable(d: Dictionary) -> void:
	var plan: Dictionary = World.city_cable
	var cells: Array = (plan["pylons"] as Array) + [plan["lever"], plan["ember"]]
	var kept: Array = []
	for rec in d["machines"]:
		if not (rec is Dictionary and cells.has(rec.get("cell", Vector2i(-1, -1)))):
			kept.append(rec)
	d["machines"] = kept
	(d["world"] as Dictionary)["cable"] = {}


## Верх дома над улицей, клеток: стены, крыша, труба, а у ратуши — ещё и флажок.
func _house_top(h: VillageHouse) -> float:
	var top: float = 0.0
	for p in h.parts:
		top = maxf(top, float(p["r1"]) + float(p["rise"]) / VillageHouse.C)
	if not h.chimney.is_empty():
		top = maxf(top, -float(h.chimney["top"]) / VillageHouse.C + 0.5)
	if bool(h.deco.get("flag", false)):
		top += 1.5
	return top


func _cable_plan(tag: String) -> void:
	var bx: int = World.W / 2
	var cw: Cableway = World.cableway
	var plan: Dictionary = World.city_cable
	ok("%s: над городом натянута канатка — опоры, один канат и гондола" % tag, _cable_stands(), str(plan.get("pylons", [])))
	if plan.is_empty():
		return
	var pyl: Array = plan["pylons"]
	var first: Vector2i = pyl[0]
	var last: Vector2i = pyl[pyl.size() - 1]
	var row: int = (pyl[1] as Vector2i).y
	var blocked: Array = []
	var far: Array = []
	for k in pyl.size() - 1:
		var why: String = cw.path_blocked(pyl[k], pyl[k + 1])
		if why != "":
			blocked.append([k, why])
		if Cableway.station(pyl[k]).distance_to(Cableway.station(pyl[k + 1])) > Balance.CABLE_RANGE * float(World.TILE):
			far.append(k)
	ok("%s: под канатом гондоле свободно, пролёты не длиннее каната" % tag, blocked.is_empty() and far.is_empty(),
			"заперто %s, далеко %s" % [blocked, far])
	var to_village: bool = String(plan["to"]) == "village"
	var end_gap: int = absi(last.x - World.village_cell.x) - World.VILLAGE_HALF if to_village \
			else mini(absi(last.x - World.city_span.x), absi(last.x - World.city_span.y))
	ok("%s: линия идёт от площади — до Мурграда или до края города, не короче 50 клеток" % tag,
			absi(first.x - bx) <= World.CITY_SQUARE and end_gap <= 24 and absi(last.x - first.x) >= 50,
			"от %d до %d (%s), до конца %d" % [first.x, last.x, plan["to"], end_gap])
	var stops_midway: Array = []
	for m in plan["masts"]:
		if Cableway.halt_ok(m):
			stops_midway.append(m)
	ok("%s: на концах гондола стоит у мостовой, над переулками — проезжает" % tag, Cableway.halt_ok(first)
			and Cableway.halt_ok(last) and not Cableway.halt_ok(pyl[1]) and stops_midway.is_empty(), str(stops_midway))
	# Кабинка идёт выше всех домов под линией: её пол — на ряд ниже клетки опоры.
	var low: Array = []
	for h in World.village_houses:
		var house: VillageHouse = h
		var l: Vector2i = _lot(house)
		if l.y < mini(first.x, last.x) or l.x > maxi(first.x, last.x) or String(house.s()["arch"]) == "burrow":
			continue
		if _floor_row(house) < World.surface[clampi(l.x, 0, World.W - 1)] - 3:
			continue   # обсерватория звездочёта — на островке, в стороне от спуска гондолы
		var roof_row: float = float(_floor_row(house)) - _house_top(house)
		if roof_row < float(row + 1) + 0.5:
			low.append("%s: крыша в ряду %.1f, пол кабинки %d" % [l, roof_row, row + 1])
	ok("%s: канат выше всех крыш на пути — и башни ратуши с флажком" % tag, low.is_empty(), str(low))
	var lv = World.machines.get(plan["lever"])
	var em = World.machines.get(plan["ember"])
	ok("%s: у площади рычаг включён, огонёк с углём светит в опору" % tag, lv is Lever and (lv as Lever).on and em is Ember
			and int(em.dir) == int(plan["ember_dir"]) and absi((plan["lever"] as Vector2i).x - bx) <= World.CITY_SQUARE)
	var sky: Dictionary = World.sky_plan()
	ok("%s: небесный тайник висит в стороне от канатки" % tag, sky.is_empty()
			or int(sky["x1"]) + 8 < mini(first.x, last.x) or int(sky["x0"]) - 2 > maxi(first.x, last.x), str(sky.get("x0", -1)))
	# Дома города — рисунки: обломок из стали над участком оказался бы у кого-то в мансарде.
	var wreck_cells: Array = []
	for c in World.sky_cells:
		if c.x >= World.city_span.x and c.x <= World.city_span.y:
			wreck_cells.append(c)
	ok("%s: небесный тайник есть и висит за городом, а не над его крышами" % tag,
			not World.sky_cache.is_empty() and wreck_cells.is_empty(), "%s в городе %s" % [wreck_cells.slice(0, 4), World.city_span])


func _cable_ride() -> void:
	var cw: Cableway = World.cableway
	var pyl: Array = World.city_cable["pylons"]
	var first: Vector2i = pyl[0]
	var last: Vector2i = pyl[pyl.size() - 1]
	var row: int = (pyl[1] as Vector2i).y
	Game.time_of_day = 0.3
	World.beams.mark_dirty()
	var lit: bool = await wait_until(func() -> bool: return (World.machines.get(first) as Pylon).lit, 3.0)
	ok("луч огонька через рычаг — в опору у площади", lit)
	var cab: Dictionary = cw.cabin_on_line(first)
	var at_start: bool = await wait_until(func() -> bool:
		return cw.cabin_stop(cab) == first and int(cab["st"]) == Cableway.ST_STOP, 90.0)
	player.global_position = Cableway.station(first) + Vector2(0.0, -12.0)
	player._ride_board(cab)
	ok("гондола ждёт у площади, котик садится", at_start and player.riding == int(cab["id"]))
	var d0: int = cw.departures
	var went: bool = await wait_until(func() -> bool: return cw.departures > d0, 8.0)
	ok("автоматика: гондола поехала сама", went)
	var up: bool = await wait_until(func() -> bool: return player.global_position.y < float((row + 2) * World.TILE), 12.0)
	var over: bool = await wait_until(func() -> bool: return absf(player.global_position.x - Cableway.station(first).x) > 160.0, 12.0)
	ok("гондола поднимает над крышами и везёт вдоль улицы", up and over and player.global_position.y < float((row + 2) * World.TILE),
			str(World.world_to_cell(player.global_position)))
	var arrived: bool = await wait_until(func() -> bool:
		return cw.cabin_stop(cab) == last and int(cab["st"]) == Cableway.ST_STOP, 60.0)
	ok("гондола привезла на другой конец линии", arrived, str(cab))
	player._ride_exit(false)
	await wait(0.2)
	ok("котик вышел на мостовую у конца линии", player.riding < 0
			and absf(player.global_position.x - Cableway.station(last).x) < 24.0
			and World.is_solid_cell(World.world_to_cell(player.global_position + Vector2(0.0, 14.0))),
			str(World.world_to_cell(player.global_position)))


# ------------------------------------------------------------------ СТАРОЕ СОХРАНЕНИЕ

## Фонари на кронштейнах нынешних столбиков: {клетка фонаря: столбик города (true) или Мурграда}.
func _lamp_hooks() -> Dictionary:
	var out: Dictionary = {}
	for n in World.village_decor:
		if is_instance_valid(n) and n is VillageLamp:
			var lamp: VillageLamp = n
			out[lamp.lantern_cell()] = World._city_posts.has(floori(lamp.position.x / float(World.TILE)))
	return out


## Клетка над травой за городом, где фонарь висел бы в воздухе: сама и четыре соседа — воздух.
func _open_cell_past_city() -> Vector2i:
	for x in range(World.city_span.y + 6, World.W - 24):
		var c: Vector2i = Vector2i(x, World.surface[x] - VillageLamp.LANTERN_ROW)
		var free: bool = true
		for d in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if World.get_tile_v(c + d) != IDs.T.AIR:
				free = false
		if free:
			return c
	return Vector2i(-1, -1)


func _old_save() -> void:
	# Стенка-фон у одного дома: фонарь игрока на ней — не «в воздухе».
	var lots0: Array[Vector2i] = World.city_lots.duplicate()
	var wall_lamp: Vector2i = Vector2i(lots0[4].x + 2, World.surface[lots0[4].x + 2] - 4)
	World.set_sheath(wall_lamp, World.SHEATH_BACK)
	var fresh: Dictionary = Save.gather()
	ok("новый файл помнит раскладку города", int((fresh["world"] as Dictionary).get("city", 0)) == World.CITY_LAYOUT)
	# Мир прежней версии: о раскладке в файле ни слова, а улицы в нём другие — бугор и вода там,
	# где теперь стоят дома; у одного дома игрок успел поставить доски и сундук.
	var old: Dictionary = fresh.duplicate(true)
	var wd: Dictionary = old["world"]
	wd.erase("city")
	var tiles: PackedByteArray = wd["tiles"]
	var lots: Array[Vector2i] = World.city_lots.duplicate()
	var hill: Vector2i = lots[2]
	var pond: Vector2i = lots[5]
	var mine: Vector2i = lots[8]
	var hill_row: int = World.surface[hill.x]
	var pond_row: int = World.surface[pond.x]
	var mine_row: int = World.surface[mine.x]
	for x in range(hill.x, hill.y):
		tiles[(hill_row - 1) * World.W + x] = IDs.T.DIRT
		tiles[(hill_row - 2) * World.W + x] = IDs.T.GRASS
	for x in range(pond.x, pond.y):
		tiles[pond_row * World.W + x] = IDs.T.WATER
		tiles[(pond_row + 1) * World.W + x] = IDs.T.WATER
	tiles[(mine_row - 1) * World.W + mine.x + 1] = IDs.T.PLANKS
	tiles[(mine_row - 2) * World.W + mine.x + 1] = IDs.T.PLANKS
	# Фонари (#1044): у прежних домиков висели свои — над нынешним участком и за городом, а у
	# нынешних столбиков фонарей ещё не было. Игрок поставил фонарь на доски и на стенку-фон.
	var hooks: Dictionary = _lamp_hooks()
	for hc in hooks:
		if bool(hooks[hc]):
			tiles[(hc as Vector2i).y * World.W + (hc as Vector2i).x] = IDs.T.AIR
	var stray_lot: Vector2i = Vector2i(lots[6].x + 2, World.surface[lots[6].x + 2] - VillageLamp.LANTERN_ROW)
	var stray_far: Vector2i = _open_cell_past_city()
	var mine_lamp: Vector2i = Vector2i(mine.x + 1, mine_row - 3)
	for lc in [stray_lot, stray_far, mine_lamp, wall_lamp]:
		if (lc as Vector2i).x >= 0:
			tiles[(lc as Vector2i).y * World.W + (lc as Vector2i).x] = IDs.T.LIGHT_CRYSTAL
	wd["tiles"] = tiles
	var chest_cell: Vector2i = Vector2i(mine.x + 3, mine_row - 1)
	(old["machines"] as Array).append({"kind": "Chest", "cell": chest_cell})
	# Канатки в том мире тоже не было: ни опор, ни канатов.
	_drop_cable(old)
	# И небесный тайник висел в другом месте: его сундук в файле — не там, где обломок теперь.
	var sky_cell: Vector2i = World.sky_cache.get("cell", Vector2i(-1, -1))
	var sky_was: Vector2i = Vector2i(20, 8)
	for rec in old["machines"]:
		if rec is Dictionary and rec.get("cell", Vector2i(-1, -1)) == sky_cell:
			rec["cell"] = sky_was
	UI.hud.notes.clear()
	var done: bool = Save.apply(old)
	ok("старый файл города грузится", done, Save.last_error)
	var ghosts: int = 0
	var host: Node = World.get_tree().current_scene if World.get_tree().current_scene != null else World
	for n in host.get_children():
		# Обломок (World.SkyWreck): силуэт с самописцем.
		if "recorder" in n and "haze" in n and not n.is_queued_for_deletion():
			ghosts += 1
	ok("обломок в старом файле висел в другом месте: сундук остался там, силуэта над пустым местом нет",
			World.machines.get(sky_was) is Chest and World.sky_cache.is_empty() and ghosts == 0, "силуэтов %d" % ghosts)
	var bad: Array = []
	for l in World.city_lots:
		for x in range(l.x, l.y):
			var row: int = World.surface[x]
			if not World.is_solid_cell(Vector2i(x, row)) or World.get_tile(x, row) == IDs.T.WATER:
				bad.append("дыра %s" % Vector2i(x, row))
			for dy in range(1, 8):
				var t: int = World.get_tile(x, row - dy)
				var at: Vector2i = Vector2i(x, row - dy)
				if World.is_solid_cell(at) and t != IDs.T.PLANKS and not World.machines.has(at) and at != mine_lamp \
						and at != wall_lamp:
					bad.append("порода в доме %s" % at)
	ok("после загрузки под домами улица: бугор срезан, вода засыпана", bad.is_empty()
			and World.get_tile(hill.x, hill_row - 2) == IDs.T.AIR and World.get_tile(pond.x, pond_row) == IDs.T.GRASS
			and World.surface[hill.x] == hill_row, str(bad.slice(0, 6)))
	ok("постройки игрока остались: доски и сундук на месте", World.get_tile(mine.x + 1, mine_row - 1) == IDs.T.PLANKS
			and World.get_tile(mine.x + 1, mine_row - 2) == IDs.T.PLANKS and World.machines.get(chest_cell) is Chest)
	var hooks_lit: Array = []
	for hc in _lamp_hooks():
		if World.get_tile_v(hc) != IDs.T.LIGHT_CRYSTAL:
			hooks_lit.append(str(hc))
	ok("фонари прежних домиков без столбиков убраны: над участком и за городом в воздухе не висят",
			stray_far.x >= 0 and World.get_tile_v(stray_lot) == IDs.T.AIR and World.get_tile_v(stray_far) == IDs.T.AIR,
			"над участком %d, за городом %s → %d" % [World.get_tile_v(stray_lot), stray_far, World.get_tile_v(stray_far)])
	ok("фонари игрока — на досках и на стенке-фоне — и фонари на кронштейнах столбиков целы",
			World.get_tile_v(mine_lamp) == IDs.T.LIGHT_CRYSTAL and World.get_tile_v(wall_lamp) == IDs.T.LIGHT_CRYSTAL
			and hooks_lit.is_empty() and hooks.size() >= 4, "без фонаря: %s из %d" % [", ".join(hooks_lit), hooks.size()])
	ok("игроку сказано, что город вырос", note_has("Город котиков вырос"))
	ok("канатка встала и в старом мире: опоры, канат и гондола — и об этом сказано", _cable_stands()
			and note_has("построили канатку"))
	# Следующее сохранение раскладку помнит — второй раз город не перестраивается.
	var next: Dictionary = Save.gather()
	UI.hud.notes.clear()
	var tiles1: PackedByteArray = World.tiles.duplicate()
	ok("после загрузки файл пишется с раскладкой, вторая загрузка мир не трогает",
			int((next["world"] as Dictionary).get("city", 0)) == World.CITY_LAYOUT and Save.apply(next)
			and World.tiles == tiles1 and not note_has("Город котиков вырос") and _cable_stands()
			and not note_has("построили канатку"))
	# Мир с кварталами, но записанный до канатки: улицы не трогаем (игрок мог копать), линия встаёт.
	var mid: Dictionary = Save.gather()
	(mid["world"] as Dictionary)["city"] = World.CITY_STREETS
	_drop_cable(mid)
	var dug: Vector2i = Vector2i(World.city_cable["pylons"][0].x + 1, World.surface[World.city_cable["pylons"][0].x + 1])
	var mid_tiles: PackedByteArray = (mid["world"] as Dictionary)["tiles"]
	mid_tiles[dug.y * World.W + dug.x] = IDs.T.AIR
	(mid["world"] as Dictionary)["tiles"] = mid_tiles
	UI.hud.notes.clear()
	ok("мир с кварталами без канатки: линия встаёт, выкопанная игроком клетка улицы остаётся выкопанной",
			Save.apply(mid) and _cable_stands() and note_has("построили канатку")
			and World.get_tile_v(dug) == IDs.T.AIR and not note_has("Город котиков вырос"))
	# Игрок разобрал канатку в нынешнем мире — после загрузки она не возвращается.
	var gone: Dictionary = Save.gather()
	_drop_cable(gone)
	UI.hud.notes.clear()
	ok("разобранная игроком канатка после загрузки не возвращается", Save.apply(gone) and not _cable_stands()
			and not note_has("построили канатку"))
