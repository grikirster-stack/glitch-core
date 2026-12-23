class_name BirdSplash
extends Node2D
## Одиночный «Плюх»: летящая капля и след. След на объекте хранит точку в его координатах.
## Узел не считает физику, пока нет капель или пятен; капля проверяет только короткий отрезок.

const GROUP: StringName = &"bird_splash_fx"
const TARGET_GROUPS: Array[StringName] = [
	&"village_cat", &"city_cat", &"cat_mob", &"yard_neighbour",
	&"bird_splash_cow", &"bird_splash_drop", &"toy_ball", &"phantom",
]
## Сосед по ярмарке отвечает на кляксу на вывеске не чаще, чем раз в столько миллисекунд.
const GULLS_EVERY_MS: int = 8000
const MAX_DROPS: int = 3
const MAX_MARKS: int = 192  # запас больше всех капель за минуту, даже если ни одна не ушла в воду
const DROP_TIME: float = 2.0
## Капля сохраняет скорость полёта птички по горизонтали (не быстрее DRIFT_MAX px/с) и падает туда, над
## чем птичка летит. Раньше она брала только 0,53 скорости и отставала: над убегающей тенью-воровкой
## капля падала позади неё, попадал только тот, кто сбрасывал заранее впереди (замер splash_chase, #1516).
## DRIFT_MAX чуть меньше бега тени с рыбками (120 px/с): на полной скорости птички капля падает на неё.
const DRIFT: float = 1.0
const DRIFT_MAX: float = 115.0
## Брызги кляксы задевают тень, если капля прошла в стольких px от её силуэта (половина ширины SHAPE ×
## размер следа): тень узкая, 12 px, и бегает, а клякса на земле шириной с неё же.
const SPLAT_REACH: float = 6.0
const GRAVITY: float = 530.0
const GROUND_FADE: float = 3.0
const BURST_TIME: float = 0.30
const RINSE_COLOR: Color = Color("#9ce6f2")
const CREAM: Color = Color("#fff4cf")
const EDGE: Color = Color("#807362")
const SHADE: Color = Color("#d1bf9d")
const SPECKS: Array[Color] = [Color("#92735b"), Color("#ac8b6a"), Color("#ded797"), Color("#bea68a")]
const SHAPE: Array[Vector2] = [
	Vector2(-7, 0), Vector2(-6, -2), Vector2(-4, -2), Vector2(-3, -4),
	Vector2(-1, -3), Vector2(0, -5), Vector2(2, -4), Vector2(3, -2),
	Vector2(6, -3), Vector2(5, -1), Vector2(8, 0), Vector2(6, 2),
	Vector2(4, 2), Vector2(3, 4), Vector2(1, 3), Vector2(-1, 4),
	Vector2(-3, 2), Vector2(-6, 3), Vector2(-5, 1),
]


class Drop:
	var at: Vector2
	var velocity: Vector2
	var owner: Node2D
	var age: float = 0.0
	var scan_left: float = 0.0
	var candidates: Array[Node2D] = []


class Hit:
	var portion: float = INF
	var target: Node2D = null
	var tile := Vector2i(-1, -1)
	var angle: float = 0.0


class Mark:
	var at: Vector2
	var target: Node2D
	var attached: bool = false
	var local_at: Vector2
	var face: int = 1
	var tile := Vector2i(-1, -1)
	var tile_id: int = IDs.T.AIR
	var angle: float = 0.0
	var size: float = 1.0
	var pattern: int = 0
	var age: float = 0.0
	var splat_at: Vector2
	var last_point: Vector2

	func point() -> Vector2:
		if not attached or not is_instance_valid(target):
			return at
		return target.to_global(Vector2(local_at.x * face * BirdSplash._face_of(target), local_at.y))


var _shape: PackedVector2Array = PackedVector2Array(SHAPE)
var drops: Array[Drop] = []
var marks: Array[Mark] = []
var _pattern: int = 0
static var _gulls_ms: int = 0


static func current() -> BirdSplash:
	return World.get_tree().get_first_node_in_group(GROUP) as BirdSplash


static func _ensure() -> BirdSplash:
	var fx: BirdSplash = current()
	if fx == null:
		fx = BirdSplash.new()
		fx.z_index = 22  # над домиками, котиками и лучами, под туманом и интерфейсом
		fx.add_to_group(GROUP)
		World.add_world_node(fx)
	return fx


static func clear_world() -> void:
	var fx: BirdSplash = current()
	if fx != null:
		fx.drops.clear()
		for i in range(fx.marks.size() - 1, -1, -1):
			fx._remove(i)
		fx._idle_if_empty()
		fx.queue_redraw()


static func launch(owner: Node2D, at: Vector2, motion: Vector2) -> bool:
	if Net.is_online() or not is_instance_valid(owner) or not at.is_finite() or not motion.is_finite():
		return false
	var fx: BirdSplash = _ensure()
	if fx.drops.size() >= MAX_DROPS or fx.marks.size() + fx.drops.size() >= MAX_MARKS:
		return false
	var drop := Drop.new()
	drop.at = at
	drop.velocity = Vector2(clampf(motion.x * DRIFT, -DRIFT_MAX, DRIFT_MAX), maxf(26.0, 61.0 + motion.y * 0.18))
	drop.owner = owner
	fx.drops.append(drop)
	fx.set_physics_process(true)
	fx.queue_redraw()
	return true


func _ready() -> void:
	set_physics_process(false)


func _idle_if_empty() -> void:
	if drops.is_empty() and marks.is_empty():
		set_physics_process(false)


func _physics_process(delta: float) -> void:
	if Net.is_online():
		clear_world()
		return
	var redraw: bool = not drops.is_empty()
	for i in range(marks.size() - 1, -1, -1):
		var mark: Mark = marks[i]
		var was_splashing: bool = mark.age <= BURST_TIME
		var water_check: bool = int(mark.age * 8.0) != int((mark.age + delta) * 8.0)
		mark.age += delta
		if _mark_gone(mark):
			_remove(i)
			redraw = true
			continue
		var at: Vector2 = mark.point()
		var point: Vector2 = at.round()
		if water_check and _mark_wet(mark, at):
			var hero: Player = mark.target as Player
			_remove(i)
			Sfx.play_at("bird_splash", point, -18.0, 1.24)
			if hero != null and hero == Game.local_player:
				Game.notify(tr("Вода смыла плюх!"), RINSE_COLOR)
			redraw = true
			continue
		if point != mark.last_point or was_splashing \
				or (not mark.attached and mark.age >= Balance.BIRD_SPLASH_GROUND_TIME - GROUND_FADE):
			mark.last_point = point
			redraw = true
	for i in range(drops.size() - 1, -1, -1):
		var drop: Drop = drops[i]
		drop.age += delta
		if drop.age >= DROP_TIME:
			drops.remove_at(i)
			continue
		drop.scan_left -= delta
		if drop.scan_left <= 0.0:
			drop.scan_left = 0.10
			_scan_targets(drop)
		var next: Vector2 = drop.at + drop.velocity * delta + Vector2(0.0, 0.5 * GRAVITY * delta * delta)
		drop.velocity.y += GRAVITY * delta
		var hit: Hit = _trace(drop.at, next, drop)
		if hit.portion != INF:
			var point: Vector2 = drop.at.lerp(next, hit.portion)
			if _wet(point):
				Sfx.play_at("bird_splash", point, -19.0, 1.26)
			else:
				_stick(hit, point)
			drops.remove_at(i)
			continue
		drop.at = next
		if next.x < 0.0 or next.x >= World.W * World.TILE or next.y >= World.H * World.TILE:
			drops.remove_at(i)
	if redraw:
		queue_redraw()
	_idle_if_empty()


static func _wet(at: Vector2) -> bool:
	var cell: Vector2i = World.world_to_cell(at)
	if not World.in_bounds(cell.x, cell.y) or World.get_tile_v(cell) != IDs.T.WATER:
		return false
	var depth: int = World.fluid_level(cell)
	return depth >= World.FLUID_VISIBLE and at.y >= float((cell.y + 1) * World.TILE) \
			- float(depth * World.TILE) / float(World.FLUID_MAX)


static func _mark_wet(mark: Mark, at: Vector2) -> bool:
	if mark.target is Player:
		var player: Player = mark.target as Player
		return not player.indoors() and _wet(player.global_position - Vector2(0.0, player.body.y * 0.4))
	if mark.attached:
		if not _target_visible(mark.target):
			return false
		if _wet(at):
			return true
		# Клетка лампы не принимает воду, но вода прямо на её верхушке смывает пятно.
		if mark.target is SignalLamp:
			var lamp: SignalLamp = mark.target as SignalLamp
			var top: float = float(lamp.cell.y * World.TILE)
			return at.y <= top + 4.0 and _wet(Vector2(at.x, top - 0.5))
		return false
	# Сухое пятно сидит на самой границе блока: вода смачивает его с наружной стороны.
	return _wet(at + Vector2.UP.rotated(mark.angle) * 1.5)


static func _terrain_at(at: Vector2) -> bool:
	var cell: Vector2i = World.world_to_cell(at)
	if not World.in_bounds(cell.x, cell.y):
		return false
	if World.is_hero_solid_cell(cell):
		return true
	var slope: int = World.slope_at(cell)
	return slope != 0 and at.y >= float((cell.y + 1) * World.TILE) \
			- DB.slope_height(slope, at.x - float(cell.x * World.TILE))


func _scan_targets(drop: Drop) -> void:
	drop.candidates.clear()
	# Этот список обновляется только пока капля падает. Запас покрывает движение целей до следующей сверки.
	var window := Rect2(drop.at - Vector2(80.0, 62.0), Vector2(160.0, 210.0))
	for group in TARGET_GROUPS:
		for node in get_tree().get_nodes_in_group(group):
			var target: Node2D = node as Node2D
			if target == null or target == drop.owner or not window.has_point(target.global_position):
				continue
			drop.candidates.append(target)
	for node in Game.players:
		var target: Player = node as Player
		if is_instance_valid(target) and target != drop.owner and window.has_point(target.global_position):
			drop.candidates.append(target)
	# Вывески дворов соседей по ярмарке: доска висит в стороне от клетки копилки, по клеткам пути
	# капли её не найти.
	for cell in Game.fair.sites.lots.values():
		var bank: FishPail = World.machines.get(cell) as FishPail
		if bank != null and window.intersects(_bounds(bank)):
			drop.candidates.append(bank)


static func _face_of(target: Node2D) -> int:
	if target is Player or target is CatMob or target is VillageCat or target is CityCat or target is YardNeighbour:
		return -1 if int(target.get("facing")) < 0 else 1
	return 1


static func _bounds(target: Node2D) -> Rect2:
	if not is_instance_valid(target) or target.is_queued_for_deletion() or not target.is_visible_in_tree():
		return Rect2()
	var at: Vector2 = target.global_position
	if target is Player:
		var hero: Player = target as Player
		return Rect2() if hero.dead or hero.indoors() or hero.editing else Rect2(at - hero.body * 0.5, hero.body)
	if target is Plant:
		var cow: Plant = target as Plant
		return cow.hit_rect() if cow.alive else Rect2()
	if target is ItemEntity:
		return Rect2(at - Vector2(6.0, 6.0), Vector2(12.0, 12.0))
	if target is ToyBall:
		return Rect2(at - ToyBall.SIZE * 0.5, ToyBall.SIZE)
	if target is CatMob:
		var mob: CatMob = target as CatMob
		return Rect2() if mob is NinjaCat and not (mob as NinjaCat).alive else Rect2(at - mob.size * 0.5, mob.size)
	if target is Phantom:
		var shade: Phantom = target as Phantom
		return Rect2(at - shade.body * 0.5, shade.body) if shade.alive else Rect2()
	if target is SignalLamp:
		return Rect2(at - Vector2(5.0, 8.0), Vector2(10.0, 16.0))
	if target is FishPail and _sign_id(target) != 0:
		# Вывеска двора соседа по ярмарке (FairYards.draw_sign): доска над копилкой, сбоку от неё.
		var side: float = -36.0 if _sign_id(target) == Game.fair.sites.FISHER else 36.0
		return Rect2(at + Vector2(side - 43.0, -83.0), Vector2(86.0, 26.0))
	if target is MachineBase:
		return Rect2(at - Vector2(7.5, 7.5), Vector2(15.0, 15.0))
	return Rect2(at - Vector2(7.0, 11.0), Vector2(14.0, 22.0))


## Самое раннее пересечение отрезка с прямоугольником, включая случай, когда цель вошла в каплю.
static func _box_portion(from: Vector2, to: Vector2, box: Rect2) -> float:
	if not box.has_area():
		return INF
	var low: float = 0.0
	var high: float = 1.0
	var delta: Vector2 = to - from
	for axis in 2:
		if absf(delta[axis]) < 0.0001:
			if from[axis] < box.position[axis] or from[axis] > box.end[axis]:
				return INF
			continue
		var a: float = (box.position[axis] - from[axis]) / delta[axis]
		var b: float = (box.end[axis] - from[axis]) / delta[axis]
		low = maxf(low, minf(a, b))
		high = minf(high, maxf(a, b))
		if low > high:
			return INF
	return low


static func _try_target(hit: Hit, target: Node2D, from: Vector2, to: Vector2) -> void:
	var bounds: Rect2 = _bounds(target)
	if target is Phantom and bounds.has_area():
		# Клякса шире капли (SHAPE — 15 px): тень задевают и брызги. След ляжет на её силуэт (_stick).
		bounds = bounds.grow_individual(SPLAT_REACH, 0.0, SPLAT_REACH, 0.0)
	var portion: float = _box_portion(from, to, bounds)
	if target is Plant and bounds.has_area():
		# У коровки морда выше спины. Капля не останавливается над пустым местом за рожками.
		var at: Vector2 = target.global_position
		portion = minf(_box_portion(from, to, Rect2(at + Vector2(-13, -12), Vector2(23, 12))),
				_box_portion(from, to, Rect2(at + Vector2(7, -20), Vector2(11, 12))))
	if portion < hit.portion:
		hit.portion = portion
		hit.target = target
		hit.tile = Vector2i(-1, -1)
		hit.angle = 0.0


func _trace(from: Vector2, to: Vector2, drop: Drop) -> Hit:
	var hit := Hit.new()
	var motion: Vector2 = to - from
	# Вода и настоящая поверхность ската, а не пустая половина его клетки.
	var samples: int = maxi(1, ceili(motion.length() / 1.8))
	for i in range(samples + 1):
		var portion: float = float(i) / float(samples)
		var at: Vector2 = from.lerp(to, portion)
		if not _terrain_at(at) and not _wet(at):
			continue
		var low: float = maxf(0.0, float(i - 1) / float(samples))
		for _step in 5:
			var mid: float = (low + portion) * 0.5
			var p: Vector2 = from.lerp(to, mid)
			if _terrain_at(p) or _wet(p):
				portion = mid
			else:
				low = mid
		hit.portion = portion
		hit.tile = World.world_to_cell(from.lerp(to, portion))
		var slope: int = World.slope_at(hit.tile)
		if slope != 0:
			hit.angle = atan2(DB.slope_height(slope, 0.0) - DB.slope_height(slope, float(World.TILE)), float(World.TILE))
		elif not _wet(at) and motion.x != 0.0 and World.world_to_cell(from.lerp(to, low)).x != hit.tile.x:
			hit.angle = PI * 0.5
		break
	_roof_hit(hit, from, to)
	var across: Rect2 = Rect2(from, Vector2.ZERO).expand(to).grow(1.0)
	var lo: Vector2i = World.world_to_cell(across.position)
	var hi: Vector2i = World.world_to_cell(across.end)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var machine = World.machines.get(Vector2i(x, y))
			if is_instance_valid(machine):
				_try_target(hit, machine, from, to)
	for target in drop.candidates:
		if is_instance_valid(target):
			_try_target(hit, target, from, to)
	return hit


static func _roof_hit(hit: Hit, from: Vector2, to: Vector2) -> void:
	if to.y <= from.y:
		return
	var left: float = minf(from.x, to.x)
	var right: float = maxf(from.x, to.x)
	for node in World.village_houses:
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		var house: VillageHouse = node as VillageHouse
		var span: Vector2 = house.ledge_span()
		if span.y < left or span.x > right:
			continue
		for line: PackedVector2Array in house.ledges():
			for i in range(line.size() - 1):
				var at: Variant = Geometry2D.segment_intersects_segment(from, to, line[i], line[i + 1])
				if not (at is Vector2):
					continue
				var portion: float = (from.y - at.y) / (from.y - to.y)
				if portion < hit.portion:
					hit.portion = portion
					hit.tile = Vector2i(-1, -1)
					hit.angle = (line[i + 1] - line[i]).angle()


func _stick(hit: Hit, point: Vector2) -> void:
	var mark := Mark.new()
	mark.at = point
	mark.splat_at = point
	mark.last_point = point.round()
	mark.pattern = _pattern
	_pattern += 1
	mark.angle = hit.angle
	mark.tile = hit.tile
	if is_instance_valid(hit.target):
		mark.attached = true
		mark.target = hit.target
		mark.face = _face_of(hit.target)
		var bounds: Rect2 = _bounds(hit.target)
		# Середина следа чуть внутри силуэта: край брызг всё ещё на месте удара, не в воздухе.
		var inset := Vector2(1.0, minf(2.0, bounds.size.y * 0.25))
		var coat_at: Vector2 = point + Vector2(0.0, inset.y)
		mark.local_at = hit.target.to_local(coat_at.clamp(bounds.position + inset, bounds.end - inset))
		mark.size = _mark_size(hit.target)
		for i in range(marks.size() - 1, -1, -1):
			if marks[i].target == hit.target:
				marks.remove_at(i)
		if hit.target is SignalLamp:
			(hit.target as SignalLamp).set_splash_dirty(true)
		_apply_damage(hit.target)
		_react(hit.target, point)
	elif hit.tile.x >= 0:
		mark.tile_id = World.get_tile_v(hit.tile)
	marks.append(mark)
	Sfx.play_at("bird_splash", point, -12.0, 0.96 + float(mark.pattern % 5) * 0.025)


## Урон здесь только числом: не запускаем боевой стан, не будим и не открываем окно неуязвимости.
static func _apply_damage(target: Node2D) -> void:
	if Net.is_online() or Game.creative or Balance.BIRD_SPLASH_DAMAGE <= 0.0:
		return
	if target is Player:
		var hero: Player = target as Player
		if not hero.dead and not hero.indoors() and hero.invuln <= 0.0 and hero.hp > 1.0:
			hero.hp = maxf(1.0, hero.hp - Balance.BIRD_SPLASH_DAMAGE)
	elif target is NinjaCat:
		var ninja: NinjaCat = target as NinjaCat
		if ninja.alive and ninja.hp > 1.0:
			ninja.hp = maxf(1.0, ninja.hp - Balance.BIRD_SPLASH_DAMAGE)


## Чем плюх полезен (ADR-025, § 12; разбор зарядов и плюха, #1516). Раньше клякса была только
## шуткой: ни тени, ни соседи по ярмарке её не замечали.
##  * Тень-воровка с рыбками из копилки бросает их и убегает, как от звона сторожа: птичке импульс
##    недоступен, а птицы и воровки приходят ночью — клякса сверху отбивает выручку. Рыбки
##    возвращает сама тень (Phantom.drop_fish), хозяину говорит копилка. Тень без добычи только
##    пачкается: ночная оборона от плюха сильнее не становится.
##  * Клякса на вывеске двора соседа по ярмарке — сосед ворчит строкой в ленте. Ни очков, ни ссоры.
static func _react(target: Node2D, at: Vector2) -> void:
	if Net.is_online() or Game.creative:
		return
	var shade: Phantom = target as Phantom
	if shade != null:
		if shade.alive and (shade.loot_fish > 0 or shade.spy > 0):
			shade.force_flee(Balance.BIRD_SPLASH_FLEE, at)
		return
	var id: int = _sign_id(target)
	var now: int = Time.get_ticks_msec()
	if id == 0 or now < _gulls_ms:
		return
	_gulls_ms = now + GULLS_EVERY_MS
	Game.notify(Tr.pack("%s: «Опять чайки!»", [Tr.word("Снежок" if id == Game.fair.sites.FISHER else "Ириска")]), RINSE_COLOR)


## Номер двора соседа по ярмарке, если target — копилка с его вывеской; иначе 0.
static func _sign_id(target: Node2D) -> int:
	var bank: FishPail = target as FishPail
	if bank == null or not Game.fair.sites.has_sign(bank.cell):
		return 0
	return int(Game.fair.sites.lots.find_key(bank.cell))


static func _mark_gone(mark: Mark) -> bool:
	if mark.attached:
		var target: Node2D = mark.target
		return not is_instance_valid(target) or target.is_queued_for_deletion() \
				or (target is Player and (target as Player).dead) \
				or (target is NinjaCat and not (target as NinjaCat).alive) \
				or (target is Phantom and not (target as Phantom).alive) \
				or (target is Plant and not (target as Plant).alive)
	return mark.age >= Balance.BIRD_SPLASH_GROUND_TIME \
			or (mark.tile.x >= 0 and World.get_tile_v(mark.tile) != mark.tile_id)


func _remove(i: int) -> void:
	var target: Node2D = marks[i].target
	if is_instance_valid(target) and target is SignalLamp:
		(target as SignalLamp).set_splash_dirty(false)
	marks.remove_at(i)


## Ведро попадает в клетку с целью или в клетку прямо над ней. Сквозь стены не льём (Player).
static func can_rinse(cell: Vector2i) -> bool:
	if Net.is_online():
		return false
	var fx: BirdSplash = current()
	return fx != null and fx._rinse_index(cell) >= 0


static func rinse(cell: Vector2i) -> bool:
	var fx: BirdSplash = current()
	if Net.is_online() or fx == null:
		return false
	var index: int = fx._rinse_index(cell)
	if index < 0:
		return false
	fx._remove(index)
	fx._idle_if_empty()
	fx.queue_redraw()
	return true


func _rinse_index(cell: Vector2i) -> int:
	var below: int = -1
	for i in marks.size():
		var mark: Mark = marks[i]
		if _mark_gone(mark) or (mark.attached and not _target_visible(mark.target)):
			continue
		var target_cell: Vector2i = World.world_to_cell(mark.point())
		if mark.target is MachineBase:
			target_cell = (mark.target as MachineBase).cell
		elif not mark.attached and mark.tile.x >= 0:
			target_cell = mark.tile
		if target_cell == cell:
			return i
		if target_cell == cell + Vector2i.DOWN:
			below = i
	return below


## Для сохраняемых целей — только точка на предмете, нормализованная по направлению взгляда.
static func saved_at(target: Node2D) -> Variant:
	if Net.is_online():
		return null
	var fx: BirdSplash = current()
	if fx == null:
		return null
	for mark in fx.marks:
		if mark.target == target:
			return Vector2(mark.local_at.x * mark.face, mark.local_at.y)
	return null


static func restore(target: Node2D, at: Variant) -> void:
	if Net.is_online() or not target.is_inside_tree() or not (at is Vector2) or not at.is_finite() \
			or at.length_squared() > 4096.0:
		return
	var fx: BirdSplash = _ensure()
	if fx.marks.size() >= MAX_MARKS:
		return
	var mark := Mark.new()
	mark.attached = true
	mark.target = target
	mark.face = _face_of(target)
	mark.local_at = Vector2(at.x * mark.face, at.y)
	mark.age = BURST_TIME + 0.01
	mark.size = _mark_size(target)
	mark.pattern = fx._pattern
	fx._pattern += 1
	mark.last_point = mark.point().round()
	fx.marks.append(mark)
	if target is SignalLamp:
		(target as SignalLamp).set_splash_dirty(true)
	fx.set_physics_process(true)
	fx.queue_redraw()


static func _mark_size(target: Node2D) -> float:
	return 0.66 if target is ItemEntity or target is ToyBall or target is MachineBase else 0.80


static func _target_visible(target: Node2D) -> bool:
	return is_instance_valid(target) and target.is_visible_in_tree() \
			and not (target is Player and (target as Player).indoors())


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	for drop in drops:
		var at: Vector2 = to_local(drop.at).round()
		draw_rect(Rect2(at + Vector2(-1, -6), Vector2(2, 4)), Color(CREAM, 0.35))
		draw_rect(Rect2(at + Vector2(-2, -2), Vector2(4, 5)), EDGE)
		draw_rect(Rect2(at + Vector2(-1, -2), Vector2(2, 4)), CREAM)
		draw_rect(Rect2(at + Vector2(0, 0), Vector2(1, 1)), SPECKS[0])
	for mark in marks:
		if not mark.attached or _target_visible(mark.target):
			_draw_mark(mark)


func _draw_mark(mark: Mark) -> void:
	var at: Vector2 = to_local(mark.point()).round()
	var alpha: float = 1.0 if mark.attached else clampf((Balance.BIRD_SPLASH_GROUND_TIME - mark.age) / GROUND_FADE, 0.0, 1.0)
	var squeeze: float = 0.7 + 0.3 * clampf(mark.age / 0.09, 0.0, 1.0)
	var ratio: float = 0.56 if not mark.attached else 0.9
	draw_set_transform(at, mark.angle, Vector2(mark.size, mark.size * ratio * squeeze))
	draw_colored_polygon(_shape, Color(EDGE, alpha * 0.92))
	draw_set_transform(at - Vector2(0.0, 0.5), mark.angle, Vector2(0.82, 0.79 * ratio * squeeze) * mark.size)
	draw_colored_polygon(_shape, Color(CREAM, alpha))
	draw_rect(Rect2(-3.0, 1.0, 6.0, 1.2), Color(SHADE, alpha * 0.7))
	draw_rect(Rect2(-2.0, -2.0, 3.0, 1.0), Color(Color.WHITE, alpha))
	for i in 5:
		var x: float = float((i * 7 + mark.pattern * 3) % 11 - 5)
		var y: float = float((i * 3 + mark.pattern) % 5 - 2)
		draw_rect(Rect2(x, y, 1.0, 1.0), Color(SPECKS[(i + mark.pattern) % SPECKS.size()], alpha))
	draw_set_transform(Vector2.ZERO)
	for i in 3:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var spot: Vector2 = Vector2(side * (7.2 + i * 1.4), -2.0 + float(i * 2)).rotated(mark.angle) * mark.size
		draw_rect(Rect2((at + spot).round(), Vector2(2, 1)), Color(CREAM, alpha * 0.95))
	if mark.age >= BURST_TIME:
		return
	var t: float = mark.age / BURST_TIME
	var origin: Vector2 = to_local(mark.splat_at)
	for i in 6:
		var spray: Vector2 = Vector2((i - 2.5) * (4.0 + 6.0 * t), -sin(t * PI) * (5.0 + float(i % 3) * 3.0))
		var fleck: Vector2 = (origin + spray.rotated(mark.angle)).round()
		var ink: Color = CREAM if i % 3 != 0 else SPECKS[2]
		draw_rect(Rect2(fleck, Vector2(1.5, 1.5)), Color(ink, (1.0 - t) * 0.9))
