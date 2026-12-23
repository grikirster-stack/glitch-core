extends ScenarioBase
## Стрелка карточки «Сейчас» к жителю спрятанного Мурграда (World.way_to). Раньше она вела по прямой:
## под остров, где подъёма нет, или в землю над пещерой, хотя лиана и колодец — в стороне
## («Снег», сид 4242: семьдесят три клетки). Теперь:
##  * остров и пещера: сначала — к лиане (низ) или к устью колодца, строкой — «Вверх по лиане»;
##    у лианы — вдоль неё; на острове и в пещере — к самому жителю;
##  * котик в шахте под лианой: стрелка — к её низу, строка — «Наверх, к лиане»: лианы рядом нет;
##  * котик проходит подъём клавишами туда, куда показывает карточка;
##  * обратно (дерево на траве, котик в деревне) — тем же путём наоборот;
##  * дерево на острове над головой не считается ближним: до него — через лиану;
##  * деревня на траве — стрелка прямо к жителю, как была;
##  * в своём раскопе над пещерой к колодцу не зовём.

## Сколько соседних сидов меряем на «сколько клеток от прежней стрелки до подъёма».
const MEASURED: int = 6
const ORE: int = 8   # поручение Рыжика в «Снеге» и первое в лугу — медная руда

var hud: HUD
var _seed0: int = 0


func run() -> void:
	var world0: int = World.world_seed
	var force0: int = World.village_force
	hud = UI.hud
	player.invuln = 1.0e9
	_seed0 = hidden_village_seed(world0)
	await _sky()
	await _deep()
	await _surface()
	_measure()
	World.village_force = World.V_SURFACE if force0 < 0 else force0
	make_biome(Biomes.MEADOW, world0)
	World.village_force = force0
	clear_input()
	finish()


func _make(mode: int, sd: int) -> void:
	World.village_force = mode
	make_biome(Biomes.MEADOW, sd)
	# Рейс в «Снег» открывают поручения: карточка о них — без постройки котолёта.
	player.inv.add(IDs.I.COPPER_ORE, 60)
	player.inv.add(IDs.I.LOG, 60)


func _cell() -> Vector2i:
	return World.world_to_cell(player.global_position)


func _aim() -> Vector2i:
	Game.voyage._recount()
	var c: Dictionary = Game.voyage._village_card(Biomes.SNOW)
	hud.tracker_detail = String(c["detail"])
	hud._set_card(String(c["text"]), int(c["have"]), int(c["need"]), int(c["icon"]), c["at"])
	return World.world_to_cell(hud.card_at) if hud.card_at.is_finite() else Vector2i(-1, -1)


func _home() -> Vector2i:
	return World.world_to_cell(World.village_npcs[int(Game.voyage._village_ask()["who"])].home)


func _seen(at: Vector2i) -> String:
	return "котик %s, стрелка %s, житель %s · %s · %s" % [_cell(), at, _home(), hud.card_text, hud.tracker_detail]


func _climb(code: int, done: Callable, secs: float) -> bool:
	hold(code)
	var got: bool = await wait_until(done, secs)
	release(code)
	return got


func _sky() -> void:
	_make(World.V_SKY, _seed0)
	await wait(0.2)
	if World.village_mode != World.V_SKY:
		ok("остров на месте", false, "мир %d" % _seed0)
		return
	var vc: Vector2i = World.village_cell
	var at: Vector2i = _aim()
	var way: Vector3i = _way_at(at)
	ok("остров: из лагеря стрелка — к низу лианы, а не к жителю", way.x >= 0 and at == Vector2i(way.x, way.z)
			and World.is_solid_cell(at + Vector2i.DOWN), _seen(at))
	ok("остров: строкой — «Вверх по лиане» и чьё поручение", hud.tracker_detail.begins_with("Вверх по лиане · Поручение · "),
			hud.tracker_detail)
	if way.x < 0:
		return
	stand_at_cell(at)
	await wait(0.2)
	at = _aim()
	ok("у лианы — стрелка вверх вдоль неё", at.x == way.x and at.y < vc.y, _seen(at))
	# На каждой клетке лианы стрелка — выше котика, пока не повернёт к жителю; строка — о том же.
	var astray: PackedStringArray = []
	for y in range(way.z, way.y - 3, -1):
		player.global_position = World.cell_to_world(Vector2i(way.x, y))
		at = _aim()
		var turned: bool = at == _home() and y < way.y + 1
		if not turned and (at.y >= y or not hud.tracker_detail.begins_with("Вверх по лиане")):
			astray.append("%d → %s %s" % [y, at, hud.tracker_detail.get_slice(" · ", 0)])
	ok("на всей лиане стрелка и строка — вверх", astray.is_empty(), "; ".join(astray))
	# В шахте под лианой и в стороне от неё (#1516, «Снег», сид 4242).
	var lost: PackedStringArray = []
	for dx in [-3, -1, 0, 1, 3]:
		var mine: Vector2i = Vector2i(way.x + int(dx), way.z + 18)
		player.global_position = World.cell_to_world(mine)
		at = _aim()
		if at != Vector2i(way.x, way.z) or not hud.tracker_detail.begins_with("Наверх, к лиане · Поручение · "):
			lost.append("%s → %s %s" % [mine, at, hud.tracker_detail])
	ok("в шахте под лианой: стрелка — к её низу, строка — «Наверх, к лиане»", lost.is_empty(), "; ".join(lost))
	await _mine(way)
	stand_at_cell(Vector2i(way.x, way.z))
	await wait(0.2)
	# Игрок держит W, пока стрелка не повернёт к жителю.
	var up: bool = await _climb(KEY_W, func() -> bool:
		return _aim() == _home(), float(way.z - way.y) / 5.0 + 5.0)
	at = _aim()
	ok("поднялся клавишей W — стрелка к самому жителю, строка — без лианы", up and at == _home()
			and hud.tracker_detail.begins_with("Поручение · "), _seen(at))
	var inside: int = KEY_D if way.x < vc.x else KEY_A
	ok("шаг на остров по стрелке", signi(at.x - way.x) == (1 if inside == KEY_D else -1) and await _climb(inside,
			func() -> bool: return player.on_ground and absi(_cell().x - vc.x) <= World.VILLAGE_HALF + 2, 3.0), str(_cell()))
	# Обратно: цель на траве у лагеря — к верху лианы.
	var camp: Vector2i = World.world_to_cell(World.spawn_point)
	stand_at_cell(Vector2i(vc.x, vc.y - 1))
	await wait(0.1)
	var back: Vector2i = World.way_to(_cell(), camp)
	ok("с острова в лагерь — к верху лианы", _way_at(back).x >= 0 and back.y < vc.y, "%s → %s" % [_cell(), back])
	await _down(way)
	# Под островом: дерево над головой — не ближнее.
	stand_at_cell(Vector2i(vc.x, World.surface[vc.x] - 1))
	await wait(0.1)
	var tree: Plant = Game.voyage._nearest_log_plant(player.global_position)
	var got: int = World.way_steps(_cell(), World.world_to_cell(tree.global_position)) if tree != null else -1
	var least: int = 1 << 30
	for p: Plant in World.plants:
		if is_instance_valid(p) and p.grown() and not p.no_chop and p != World.yard_apple and int(Plant.info(p.kind)["logs"]) > 0:
			least = mini(least, World.way_steps(_cell(), World.world_to_cell(p.global_position)))
	ok("под островом ближнее дерево — по шагам, а не по прямой", got == least, "%d и %d" % [got, least])


## На дне шахты шириной в три клетки, в лапе камень: карточка зовёт наверх — плашка говорит про
## присоски. Залез HUD.HINT_CLIMB_TIMES раз — больше не говорит. На траве и пока за рудой — тоже.
func _mine(way: Vector3i) -> void:
	var depth: int = 18
	var x: int = way.x + 8
	var top: int = World.surface[x]
	for y in range(top - 4, top + depth + 2):
		for cx in range(x - 3, x + 4):
			World.set_tile(cx, y, IDs.T.DIRT if y >= top and (absi(cx - x) > 1 or y > top + depth) else IDs.T.AIR)
	player.inv.add(IDs.I.STONE, 20)
	for s in Inventory.HOTBAR_MAX:
		if player.inv.get_slot(s).id == IDs.I.STONE:
			player.inv.selected = s
	var was: int = player.wall_climbs
	player.wall_climbs = 0
	stand_at_cell(Vector2i(x, top + depth))
	await wait(0.3)
	_aim()
	ok("на дне шахты с грузом, в лапе камень — «Прижмись к стене…»", player.on_ground
			and hud._compute_hint(player.global_position) == tr(HUD.HINT_HOLE),
			"%s · %s" % [hud._compute_hint(player.global_position), hud.card_text])
	var at0: Vector2 = hud.card_at
	hud.card_at = Vector2.INF
	ok("карточка никуда не ведёт — плашки нет", hud._compute_hint(player.global_position) != tr(HUD.HINT_HOLE))
	hud.card_at = at0
	var secs: PackedStringArray = []
	for k in HUD.HINT_CLIMB_TIMES:
		stand_at_cell(Vector2i(x, top + depth))
		await wait(0.3)
		var t0: float = Game.game_time
		hold(KEY_D)
		var out: bool = await _climb(KEY_W, func() -> bool: return _cell().y < top, 8.0)
		release(KEY_D)
		secs.append("%.1f" % (Game.game_time - t0) if out else "не вылез")
	ok("к стене и прыжок — вылез из шахты в %d клеток" % depth, not secs.has("не вылез"), ", ".join(secs))
	stand_at_cell(Vector2i(x, top + depth))
	await wait(0.3)
	ok("освоился — плашки про стену больше нет", player.wall_climbs >= HUD.HINT_CLIMB_TIMES
			and hud._compute_hint(player.global_position) != tr(HUD.HINT_HOLE), "подъёмов %d" % player.wall_climbs)
	player.wall_climbs = 0
	stand_at_cell(Vector2i(way.x, way.z))
	await wait(0.2)
	_aim()
	ok("на траве про стену не говорим", hud._compute_hint(player.global_position) != tr(HUD.HINT_HOLE),
			hud._compute_hint(player.global_position))
	player.wall_climbs = was


## За рудой с острова: карточка — «Вниз по лиане», стрелка — вдоль неё до самой земли. У верха лианы
## было «Жилы — с глубины 8, ты на 0» без стрелки, а к дереву на траве стрелка вела прямо с обрыва.
func _down(way: Vector3i) -> void:
	var item: int = IDs.I.COPPER_ORE
	var foot: Vector2i = Vector2i(way.x, way.z)
	var inside: int = signi(World.village_cell.x - way.x)
	var wrong: PackedStringArray = []
	for x: int in [way.x + inside * 20, way.x + inside, way.x]:
		player.global_position = World.cell_to_world(Vector2i(x, World.village_cell.y - 1))
		if OreGoal.words(player, item) != "вниз по лиане — жилы под землёй" \
				or World.world_to_cell(OreGoal.aim_at(player, item)) != foot:
			wrong.append("%d: %s" % [x, OreGoal.words(player, item)])
	ok("на острове за рудой — «вниз по лиане», а не «ты на 0»", wrong.is_empty(), "; ".join(wrong))
	var tree: Vector2i = foot + Vector2i(-inside * 30, 0)
	wrong = []
	for y in range(way.y - 1, way.z - World.VILLAGE_WAY_STEP):
		var got: Vector2i = World.way_to(Vector2i(way.x, y), tree)
		if got != foot:
			wrong.append("%d → %s" % [y, got])
	ok("с лианы к дереву на траве — вниз вдоль неё, а не с обрыва", wrong.is_empty(), "; ".join(wrong))
	ok("у низа лианы — уже прямо к дереву", World.way_to(foot, tree) == tree)
	# Дерево на траве, а котик на острове или на лиане: строка шага начинается с дороги, внизу — без неё.
	var step: String = "Сруби дерево и подбери брёвна"
	wrong = []
	for c: Vector2i in [Vector2i(World.village_cell.x, World.village_cell.y - 1), Vector2i(way.x, way.y), Vector2i(way.x, way.y + 6), foot]:
		player.global_position = World.cell_to_world(c)
		var said: String = Game.voyage.way_detail(step, World.cell_to_world(tree))
		if said != (step if c == foot else "Вниз по лиане · " + step):
			wrong.append("%s: %s" % [c, said])
	ok("с острова к дереву на траве — «Вниз по лиане · Сруби дерево…»", wrong.is_empty(), "; ".join(wrong))
	ok("дорога уже названа — второй раз не говорим", Game.voyage.way_detail("Вниз по лиане — жилы под землёй",
			World.cell_to_world(foot)) == "Вниз по лиане — жилы под землёй")
	# Боком на краю острова, середина уже над лианой: S тоже спускает, а не стоит на месте.
	player.invuln = 0.0
	for off: float in [1.0, 3.0, 5.0]:
		var edge: float = float((way.x + (1 if inside > 0 else 0)) * World.TILE) - float(inside) * off
		player.global_position = Vector2(edge, World.cell_to_world(World.village_cell + Vector2i.UP).y)
		player.vel = Vector2.ZERO
		player._liana_hold = false   # от прошлого спуска: перенесённый котик висел бы, а не стоял
		await wait(0.3)
		var stood: bool = player.on_ground and _cell() == Vector2i(way.x, World.village_cell.y - 1)
		var hp: float = player.hp
		var down: bool = await _climb(KEY_S, func() -> bool:
			return _cell().y >= way.z and player.on_ground, float(way.z - way.y) / 5.0 + 5.0)
		ok("с края острова клавишей S — вниз по лиане и цел (%d px от края)" % int(off), stood and down and player.hp >= hp,
				"стоял %s, теперь %s, здоровье %d" % [stood, _cell(), int(player.hp)])
	player.invuln = 1.0e9
	ok("на земле — снова глубина жил", OreGoal.words(player, item) != "вниз по лиане — жилы под землёй",
			OreGoal.words(player, item))


func _deep() -> void:
	_make(World.V_DEEP, _seed0)
	await wait(0.2)
	if World.village_mode != World.V_DEEP or World.village_well.x < 0:
		ok("пещера с колодцем на месте", false, "мир %d" % _seed0)
		return
	var vc: Vector2i = World.village_cell
	var well: Vector3i = World.village_well
	var at: Vector2i = _aim()
	ok("пещера: из лагеря стрелка — к устью колодца", at == Vector2i(well.x, well.y - 1), _seen(at))
	ok("пещера: строкой — «Вниз по лиане»", hud.tracker_detail.begins_with("Вниз по лиане · Поручение · "), hud.tracker_detail)
	player.global_position = World.cell_to_world(Vector2i(well.x, well.y - 1))
	player.vel = Vector2.ZERO
	at = _aim()
	ok("у колодца — стрелка вниз", at == Vector2i(well.x, well.z), _seen(at))
	player.global_position = World.cell_to_world(Vector2i(well.x, well.y + 4))
	at = _aim()
	ok("в колодце — по-прежнему вниз, а не наверх", at.y > _cell().y, _seen(at))
	var wrong: PackedStringArray = []
	for y in range(well.y - 1, well.z):
		player.global_position = World.cell_to_world(Vector2i(well.x, y))
		at = _aim()
		if at.y <= y and at != _home():
			wrong.append("%d → %s" % [y, at])
	ok("во всём колодце стрелка не ведёт наверх", wrong.is_empty(), "; ".join(wrong))
	player.global_position = World.cell_to_world(Vector2i(well.x, well.y + 4))
	player.vel = Vector2.ZERO
	var down: bool = await _climb(KEY_S, func() -> bool:
		return player.on_ground and _cell().y >= vc.y - 2, float(well.z - well.y) / 5.0 + 5.0)
	at = _aim()
	ok("спустился — стрелка к самому жителю", down and at == _home(), _seen(at))
	var camp: Vector2i = World.world_to_cell(World.spawn_point)
	stand_at_cell(Vector2i(vc.x, vc.y - 1))
	await wait(0.1)
	var back: Vector2i = World.way_to(_cell(), camp)
	ok("из пещеры в лагерь — к низу колодца", back == Vector2i(well.x, well.z), "%s → %s" % [_cell(), back])
	var dug: Vector2i = Vector2i(vc.x, vc.y - World.VILLAGE_CAVE_H - 2)
	ok("в своём раскопе над пещерой — прямо вниз, к жителю", World.way_to(dug, _home()) == _home(),
			"раскоп %s, трава %d" % [dug, World.surface[dug.x]])


func _surface() -> void:
	_make(World.V_SURFACE, _seed0)
	await wait(0.2)
	var at: Vector2i = _aim()
	ok("деревня на траве: стрелка прямо к жителю, строка прежняя", at == _home()
			and hud.tracker_detail.begins_with("Поручение · "), _seen(at))


## Подъём, к началу или концу которого ведёт стрелка at; x = −1 — не к подъёму.
func _way_at(at: Vector2i) -> Vector3i:
	for way in World.village_ways():
		if at.x == way.x and (at.y == way.y or at.y == way.z):
			return way
	return Vector3i(-1, -1, -1)


## Сколько клеток вбок от места, куда вела прежняя стрелка, до ближайшего подъёма.
func _measure() -> void:
	var rows: PackedStringArray = []
	var bad: int = 0
	var n: int = 0
	for k in MEASURED:
		for mode in [World.V_SKY, World.V_DEEP]:
			_make(mode, _seed0 + k)
			if World.village_mode != mode or World.village_ways().is_empty():
				continue
			n += 1
			var home: Vector2i = _home()
			var off: int = 1 << 30
			for way in World.village_ways():
				off = mini(off, absi(way.x - home.x))
			rows.append("%s %d" % ["небо" if mode == World.V_SKY else "пещера", off])
			if _way_at(_aim()).x < 0:
				bad += 1
	print("  от прежней стрелки до подъёма, клеток: ", ", ".join(rows))
	ok("на соседних мирах стрелка из лагеря — всегда к подъёму", n > 0 and bad == 0, "миров %d, мимо %d" % [n, bad])
