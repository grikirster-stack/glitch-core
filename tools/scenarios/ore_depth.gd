extends ScenarioBase
## Карточка говорит, где руда (OreGoal): виденная жила — стрелка, не виденная — глубина (docs/rocket.md).
## Замер 23.12.2026: до кристалла синей дуги в пяти мирах из восьми больше 60 клеток, а карточка
## знала одно слово — «в глубине».
##  * на траве — «жилы — с глубины N, ты на 0», ниже — счёт растёт, на месте — «копай вбок»;
##  * жила в тумане — о ней ни слова; открыл туман — стрелка; выкопал — к следующей или снова глубина;
##  * жила в фундаменте Мурграда (копать нельзя) — не цель: стрелка к той, что дальше, но берётся;
##    под фундаментом — тоже, пока он между ней и котиком: «копай вбок», обошёл — стрелка;
##  * на мостовой Мурграда копать нельзя — «иди по стрелке» к краю, за краем — снова глубина;
##  * из забоя под мостовой к жителю — вбок из-под неё, потом вверх, а не в фундамент;
##  * до новой глубокой жилы копать дольше, чем вернуться к виденной, — «знакомая жила», стрелка на траву
##    над ней; мелкую руду, жилу под мостовой и ту, что не ближе новой, не вспоминает (#1516);
##  * груз котолёта и топливо дуги ведут одинаково; поиск — быстрый;
##  * кристалл нужен трём дугам: в шахте карточка просит сразу три, у ядра — ведёт зажигать.

const ORES: Array = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.CRYSTAL]


func run() -> void:
	player.invuln = 1.0e9
	var pos0: Vector2 = player.global_position
	var fog0: PackedByteArray = World.explored.duplicate()
	stand_in_corridor(4)
	var x: int = World.world_to_cell(player.global_position).x
	var top: int = World.surface[x]
	World.explored.fill(0)
	_depths(x, top)
	_seen(x, top)
	_far(x, top)
	_street(x, top)
	_from_under(x, top)
	_cards(x, top)
	_one_dive(x, top)
	World.explored = fog0
	OreGoal._asked.clear()
	player.global_position = pos0
	player.invuln = 0.0
	finish()


func _stand(x: int, y: int) -> void:
	player.global_position = World.cell_to_world(Vector2i(x, y))
	OreGoal._asked.clear()
	OreGoal._left.clear()
	OreGoal._far.clear()


func _open(c: Vector2i, on: int) -> void:
	World.explored[c.y * World.W + c.x] = on
	OreGoal._asked.clear()


func _depths(x: int, top: int) -> void:
	var from: Array = ORES.map(func(id: int) -> int: return OreGoal.depth_from(id, x))
	ok("чем дороже руда, тем глубже: уголь, медь, железо, кристалл", from[0] < from[1] and from[1] < from[2]
			and from[2] < from[3] and from[0] > 0 and from[3] < World.H - top, str(from))
	var deep: int = from[3]
	for down in [0, 30]:
		_stand(x, top + down)
		var line: String = OreGoal.words(player, IDs.I.CRYSTAL)
		ok("котик на глубине %d — строка так и говорит" % down, line == "жилы — с глубины %d, ты на %d" % [deep, down], line)
	_stand(x, top + deep)
	ok("дошёл — копай вбок", OreGoal.words(player, IDs.I.CRYSTAL) == "глубина подходит — копай вбок")
	ok("не руда — ни слов, ни стрелки", OreGoal.words(player, IDs.I.LOG) == ""
			and OreGoal.seen_at(player, IDs.I.LOG) == Vector2.INF)


func _seen(x: int, top: int) -> void:
	var y: int = top + 30
	var a: Vector2i = Vector2i(x + 6, y)
	var b: Vector2i = Vector2i(x - 9, y + 2)
	var was: Array = [World.get_tile_v(a), World.get_tile_v(b)]
	World.set_tile(a.x, a.y, IDs.T.CRYSTAL_ORE)
	World.set_tile(b.x, b.y, IDs.T.CRYSTAL_ORE)
	_stand(x, y)
	ok("жила в тумане — карточка о ней молчит", OreGoal.seen_at(player, IDs.I.CRYSTAL) == Vector2.INF)
	_open(a, 1)
	_open(b, 1)
	ok("туман открыт — стрелка к ближней жиле", OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(a)
			and OreGoal.words(player, IDs.I.CRYSTAL) == "жила уже видна — иди по стрелке")
	World.protected_rects.append(Rect2i(a, Vector2i.ONE))
	OreGoal._asked.clear()
	ok("ближняя жила в фундаменте Мурграда — стрелка к той, что можно выкопать",
			OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(b))
	World.protected_rects.pop_back()
	OreGoal._asked.clear()
	OreGoal.seen_at(player, IDs.I.CRYSTAL)
	World.set_tile(a.x, a.y, IDs.T.AIR)
	ok("выкопал её — стрелка сразу к следующей", OreGoal.seen_at(player, IDs.I.CRYSTAL) == World.cell_to_world(b))
	World.set_tile(b.x, b.y, IDs.T.AIR)
	ok("жил больше не видно — снова глубина", OreGoal.seen_at(player, IDs.I.CRYSTAL) == Vector2.INF
			and OreGoal.words(player, IDs.I.CRYSTAL).begins_with("жилы — с глубины "))
	World.set_tile(a.x, a.y, was[0])
	World.set_tile(b.x, b.y, was[1])
	_under_floor(x, y)
	World.explored.fill(1)
	var t0: int = Time.get_ticks_usec()
	for k in 20:
		OreGoal._find(Vector2i(x, y), IDs.T.COAL_ORE)
	var each: int = int((Time.get_ticks_usec() - t0) / 20.0)
	ok("поиск по открытому миру — быстрый (раз в секунду)", each < 3000, "%d мкс" % each)
	World.explored.fill(0)


## Кристалл у лагеря котик видел, а сам уже в Мурграде: вернуться быстрее, чем рыть шахту на шестьдесят клеток.
func _far(x: int, top: int) -> void:
	var item: int = IDs.I.CRYSTAL
	var deep: int = OreGoal.depth_from(item, x)
	var fx: int = x - 150
	var ftop: int = World.surface[fx]
	var rects0: Array[Rect2i] = World.protected_rects.duplicate()
	World.protected_rects.clear()
	var c: Vector2i = Vector2i(fx, ftop + 20)
	var was: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.CRYSTAL_ORE)
	_stand(x, top)
	ok("дальняя жила в тумане — о ней ни слова", OreGoal.aim_at(player, item) == Vector2.INF
			and OreGoal.words(player, item).begins_with("жилы — с глубины "))
	_open(c, 1)
	_stand(x, top)
	ok("видел её — «знакомая жила», стрелка на траву над ней", OreGoal.words(player, item) == "знакомая жила — иди по стрелке"
			and OreGoal.aim_at(player, item) == World.cell_to_world(Vector2i(fx, ftop - 1)),
			"%s, %s" % [OreGoal.words(player, item), OreGoal.aim_at(player, item)])
	_stand(fx + 3, ftop - 1)
	ok("пришёл — стрелка на саму жилу", OreGoal.aim_at(player, item) == World.cell_to_world(c)
			and OreGoal.words(player, item) == "жила уже видна — иди по стрелке")
	_stand(x, top + deep - 20)
	ok("в шахте, до глубины двадцать клеток — копай дальше", OreGoal.words(player, item).begins_with("жилы — с глубины "))
	World.protected_rects.append(Rect2i(fx - 5, ftop, 11, 3))
	_stand(x, top)
	ok("жила под мостовой — не вспоминает", OreGoal.far_vein(player, item).x < 0)
	World.protected_rects.clear()
	World.set_tile(c.x, c.y, was)
	_open(c, 0)
	var low: Vector2i = Vector2i(fx, ftop + deep)
	var low_was: int = World.get_tile_v(low)
	World.set_tile(low.x, low.y, IDs.T.CRYSTAL_ORE)
	_open(low, 1)
	_stand(x, top)
	ok("жила на той же глубине — ближе новая", OreGoal.far_vein(player, item).x < 0)
	World.set_tile(low.x, low.y, IDs.T.COPPER_ORE)
	_stand(x, top)
	ok("медь мелкая — не вспоминает", OreGoal.far_vein(player, IDs.I.COPPER_ORE).x < 0)
	World.set_tile(low.x, low.y, low_was)
	World.explored.fill(1)
	var t0: int = Time.get_ticks_usec()
	for k in 5:
		OreGoal._far.clear()
		OreGoal.far_vein(player, item)
	var each: int = int((Time.get_ticks_usec() - t0) / 5.0)
	ok("поиск по всему миру — быстрый (раз в секунду)", each < 6000, "%d мкс" % each)
	World.explored.fill(0)
	World.protected_rects = rects0
	OreGoal._far.clear()


## Нора Уголька: медь под полом, который не копается. Из норы — «копай вбок», сбоку от пола — стрелка.
func _under_floor(x: int, y: int) -> void:
	var floor_rect: Rect2i = Rect2i(x - 8, y + 1, 17, 3)
	var ore: Vector2i = Vector2i(x + 2, y + 6)
	var was: int = World.get_tile_v(ore)
	# На иных сидах рядом видна и своя медь: на время проверки её нет.
	var others: Array[Vector2i] = []
	for cx in range(x - OreGoal.SEE - 1, x + 2 * OreGoal.SEE):
		for cy in range(y - OreGoal.SEE - 1, y + 2 * OreGoal.SEE):
			if World.in_bounds(cx, cy) and World.get_tile(cx, cy) == IDs.T.COPPER_ORE:
				others.append(Vector2i(cx, cy))
				World.set_tile(cx, cy, IDs.T.STONE)
	World.protected_rects.append(floor_rect)
	World.set_tile(ore.x, ore.y, IDs.T.COPPER_ORE)
	_open(ore, 1)
	_stand(x, y)
	ok("жила под полом норы — без стрелки: «копай вбок»", OreGoal.seen_at(player, IDs.I.COPPER_ORE) == Vector2.INF
			and OreGoal.words(player, IDs.I.COPPER_ORE) == "глубина подходит — копай вбок",
			OreGoal.words(player, IDs.I.COPPER_ORE))
	_stand(floor_rect.end.x + 1, ore.y)
	ok("обошёл пол сбоку — стрелка к ней", OreGoal.seen_at(player, IDs.I.COPPER_ORE) == World.cell_to_world(ore))
	World.protected_rects.pop_back()
	World.set_tile(ore.x, ore.y, was)
	for cell in others:
		World.set_tile(cell.x, cell.y, IDs.T.COPPER_ORE)
	_open(ore, 0)


## Мостовая Мурграда: копать нельзя, и глубина тут ни к чему — карточка ведёт за край.
func _street(x: int, top: int) -> void:
	var item: int = IDs.I.CRYSTAL
	var here: String = "здесь копать нельзя — иди по стрелке"
	var rects0: Array[Rect2i] = World.protected_rects.duplicate()
	World.protected_rects.clear()
	_stand(x, top - 1)
	ok("на траве — глубина без стрелки", OreGoal.aim_at(player, item) == Vector2.INF
			and OreGoal.words(player, item).begins_with("жилы — с глубины "))
	var road: Rect2i = Rect2i(x - 9, top - 8, 14, 20)
	World.protected_rects.append(road)
	_stand(x, top - 9)
	var at: Vector2i = World.world_to_cell(OreGoal.aim_at(player, item))
	ok("на мостовой — «%s»" % here, OreGoal.words(player, item) == here, OreGoal.words(player, item))
	ok("стрелка — за ближний край, на траву", at.x >= road.end.x and at.x <= road.end.x + 12
			and at.y == World.surface[at.x] - 1, "%s, край %d" % [at, road.end.x])
	var need0: Dictionary = Game.voyage.cargo_need.duplicate()
	Game.voyage.cargo_need = {item: 1}
	var card: Dictionary = Game.voyage._cargo_card(item, "")
	Game.voyage.cargo_need = need0
	ok("карточка груза ведёт туда же", card["at"] == World.cell_to_world(at)
			and String(card["detail"]).begins_with(Tr.cap(here)), str(card["detail"]))
	_stand(at.x, at.y)
	ok("дошёл до края — глубина, стрелки нет", OreGoal.aim_at(player, item) == Vector2.INF
			and OreGoal.words(player, item).begins_with("жилы — с глубины "), OreGoal.words(player, item))
	# Нора: пол не копается, а стены — копаются. Стрелка вбок, а не наверх.
	World.protected_rects.clear()
	World.protected_rects.append(Rect2i(x - 9, top + 15, 14, 3))
	_stand(x, top + 14)
	at = World.world_to_cell(OreGoal.aim_at(player, item))
	ok("на полу норы — вбок, на той же глубине", at.x >= x + 5 and at.y == top + 14, str(at))
	_stand(x, top + OreGoal.depth_from(item, x))
	ok("глубже пола — «копай вбок», без стрелки", OreGoal.aim_at(player, item) == Vector2.INF
			and OreGoal.words(player, item) == "глубина подходит — копай вбок")
	World.protected_rects.clear()
	World.protected_rects.append(Rect2i(0, 0, World.W, World.H))
	_stand(x, top - 9)
	ok("края рядом нет — как раньше, глубина", OreGoal.aim_at(player, item) == Vector2.INF
			and OreGoal.words(player, item).begins_with("жилы — с глубины "))
	var t0: int = Time.get_ticks_usec()
	OreGoal._left.clear()
	OreGoal._way_off(player, item)
	var spent: int = Time.get_ticks_usec() - t0
	ok("поиск края — быстрый (раз в секунду)", spent < 3000, "%d мкс" % spent)
	World.protected_rects = rects0
	OreGoal._left.clear()


## Из забоя под улицей — к жителю на ней: сначала вбок из-под мостовой, потом вверх, потом к нему.
func _from_under(x: int, top: int) -> void:
	var rects0: Array[Rect2i] = World.protected_rects.duplicate()
	World.protected_rects.clear()
	var cat: Vector2i = Vector2i(x, top + 15)
	var goal: Vector2i = Vector2i(x - 6, top - 1)
	ok("фундамента нет — стрелка прямо к жителю", OreGoal.around(cat, goal) == goal)
	World.protected_rects.append(Rect2i(x - 30, top, 35, 3))
	World.protected_rects.append(Rect2i(x + 5, top + 6, 4, 3))   # нора впритык к улице
	var out: Vector2i = OreGoal.around(cat, goal)
	ok("под мостовой — вбок, за край улицы и норы", out == Vector2i(x + 9, cat.y), str(out))
	var up: Vector2i = OreGoal.around(out, goal)
	ok("за краем — прямо вверх", up.x == out.x and up.y == maxi(goal.y, World.surface[out.x] - 1), str(up))
	ok("вышел на траву — к жителю", OreGoal.around(Vector2i(out.x, World.surface[out.x] - 1), goal) == goal)
	ok("цель глубже котика — стрелка прямая", OreGoal.around(cat, cat + Vector2i(4, 3)) == cat + Vector2i(4, 3))
	# Улица над обрывом: котик на траве ниже мостовой, у самой её стены, и поодаль.
	World.protected_rects.clear()
	var low: int = World.surface[x - 1] - 1
	World.protected_rects.append(Rect2i(x, low - 4, 2, 8))
	goal = Vector2i(x + 1, low - 5)
	ok("под стеной улицы — вверх", OreGoal.around(Vector2i(x - 1, low), goal) == Vector2i(x - 1, goal.y),
			str(OreGoal.around(Vector2i(x - 1, low), goal)))
	ok("залез вровень — к жителю", OreGoal.around(Vector2i(x - 1, goal.y), goal) == goal)
	# Фундамент — плита в три клетки, под ней простой камень: котик у стены ниже плиты.
	World.protected_rects.clear()
	World.protected_rects.append(Rect2i(x, low - 7, 40, 3))
	var surface0 = World.surface.duplicate()
	for sx in range(x, x + 40):
		World.surface[sx] = low - 7
	goal = Vector2i(x + 38, low - 8)
	for down in [0, -2, -5]:
		var by: Vector2i = Vector2i(x - 1, low + down)
		ok("у стены ниже плиты фундамента (%d) — вверх, а не в камень под улицей" % down,
				OreGoal.around(by, goal) == Vector2i(x - 1, goal.y), str(OreGoal.around(by, goal)))
	ok("забрался вровень с улицей — к жителю", OreGoal.around(Vector2i(x - 1, goal.y), goal) == goal)
	World.surface = surface0
	World.protected_rects.append(Rect2i(x - 4, low - 22, 12, 6))   # островок звездочёта
	ok("островок в небе — не стена, стрелка прямо к нему",
			OreGoal.around(Vector2i(x - 2, low), Vector2i(x, low - 23)) == Vector2i(x, low - 23))
	var far: Vector2i = Vector2i(x - 9, mini(low, World.surface[x - 9] - 1))
	ok("до стены далеко — к жителю", OreGoal.around(far, goal) == goal)
	goal = Vector2i(x - 6, top - 1)
	World.protected_rects.clear()
	World.protected_rects.append(Rect2i(x - 30, top, 35, 3))
	World.protected_rects.append(Rect2i(x + 5, top + 6, 4, 3))
	var hud: HUD = UI.hud
	_stand(cat.x, cat.y)
	hud._set_card("Отнеси жителям", 0, 0, -1, World.cell_to_world(goal))
	ok("карточка «Сейчас» ведёт так же", hud.card_at == World.cell_to_world(out), str(hud.card_at))
	World.protected_rects = rects0
	var den: Rect2i = World.village_burrow
	if den.has_area():
		var home: Vector2i = Vector2i(World.village_cell.x, World.village_cell.y - 1)
		var well: Vector2i = OreGoal.around(Vector2i(den.position.x + 4, den.position.y - 1), home)
		ok("из норы Уголька на улицу — к колодцу", well == Vector2i(den.end.x - 2, den.position.y - 1), str(well))
		well = OreGoal.around(well, home)
		ok("в колодце — вверх", well.x == den.end.x - 2 and well.y < den.position.y - 9, str(well))


func _cards(x: int, top: int) -> void:
	var v: Voyage = Game.voyage
	_stand(x, top)
	var need0: Dictionary = v.cargo_need.duplicate()
	v.cargo_need = {IDs.I.IRON_ORE: 8}
	var card: Dictionary = v._cargo_card(IDs.I.IRON_ORE, "")
	ok("груз: железо — с какой глубины", card["at"] == Vector2.INF and String(card["detail"]).begins_with(
			"Жилы — с глубины %d, ты на 0" % OreGoal.depth_from(IDs.I.IRON_ORE, x)), str(card["detail"]))
	var c: Vector2i = Vector2i(x + 3, top + 12)
	var was: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.IRON_ORE)
	_open(c, 1)
	card = v._cargo_card(IDs.I.IRON_ORE, "")
	ok("груз: жилу видели — стрелка к ней", card["at"] == World.cell_to_world(c), str(card["detail"]))
	World.set_tile(c.x, c.y, was)
	_open(c, 0)
	v.cargo_need = need0
	var had: int = player.inv.count_of(IDs.I.CRYSTAL)
	player.inv.remove_id(IDs.I.CRYSTAL, had)
	var step: Dictionary = ArcGoal._fetch_step(player, 2, Beams.B)
	ok("синяя дуга: кристалл — с какой глубины", String(step.get("detail", ""))
			== "Синяя дуга: жилы — с глубины %d, ты на 0" % OreGoal.depth_from(IDs.I.CRYSTAL, x), str(step))
	if had > 0:
		player.inv.add(IDs.I.CRYSTAL, had)


## Один спуск вместо трёх: в шахте счёт — на все дуги этого цвета, у ядра — на ближайшую.
func _one_dive(x: int, top: int) -> void:
	var core0: Vector2i = Game.core_cell
	var arcs0: int = Game.core_arcs
	var had: int = player.inv.count_of(IDs.I.CRYSTAL)
	player.inv.remove_id(IDs.I.CRYSTAL, had)
	Game.core_cell = Vector2i(x, top - 1)
	Game.core_arcs = 0b11   # красная и зелёная горят, впереди синяя
	_stand(x, top)
	ok("у ядра: синей дуге — один кристалл", int(ArcGoal._fetch_step(player, 2, Beams.B).get("need", 0)) == 1)
	_stand(x, top + 60)
	ok("в шахте: кристаллы сразу на синюю, голубую и розовую",
			int(ArcGoal._fetch_step(player, 2, Beams.B).get("need", 0)) == 3)
	player.inv.add(IDs.I.CRYSTAL, 1)
	var more: Dictionary = ArcGoal._fetch_step(player, 2, Beams.B)
	ok("в шахте с одним: счёт 1 из 3", int(more.get("have", -1)) == 1 and int(more.get("need", 0)) == 3, str(more))
	_stand(x, top)
	ok("поднялся с одним — карточка ведёт зажигать, а не вниз", ArcGoal._fetch_step(player, 2, Beams.B).is_empty())
	player.inv.add(IDs.I.CRYSTAL, 2)
	_stand(x, top + 60)
	ok("в шахте с тремя — хватит, наверх", ArcGoal._fetch_step(player, 2, Beams.B).is_empty())
	Game.core_arcs = 0b111
	ok("синяя горит — считаем только две смеси", ArcGoal.fuel_left(Beams.B) == 2)
	player.inv.remove_id(IDs.I.CRYSTAL, 3)
	if had > 0:
		player.inv.add(IDs.I.CRYSTAL, had)
	Game.core_cell = core0
	Game.core_arcs = arcs0
