class_name Blast
extends RefCounted
## Взрыв (docs/adr/0035-blast.md, #1527): динамит и атомная бомба — постройки с фитилём
## (Dynamite, AtomBomb), а здесь — что взрыв делает с миром. Детская игра: взрыв никого не
## ранит и не ломает постройки, а цена заряда выше любой выгоды от находок.
##
##   * Динамит выбивает мягкие блоки и роняет предмет с каждой Balance.DYNAMITE_DROP_EVERY-й клетки.
##     Атомный заряд сохраняет число блоков: земля и песок становятся плотнее, предметов нет.
##   * Не трогает (guard_cells, breaks): постройки и клетку под каждой, землю под растениями и
##     могилками, чертёж соседа по миру, фундаменты (World.protected_rects), воду и лаву.
##   * След бомбы (aftermath): кольцо вокруг области оплавляется — песок в стекло, внизу атомное
##     стекло, в породе жилы кристалла глитча и обсидиан. Что чем станет, решает хэш клетки.
##   * Где нельзя (refusal_pack): у домов котиков, у Большого дерева, а на выделенном сервере —
##     у чужих построек (NetLapse). Там фитиль не загорается и заряд не ставится.
##   * Волна (wave): героев рядом подбрасывает, и они приземляются мягко; тени разбегаются.
##
## Считает тот, кто считает мир (хост, одиночная): клетки и предметы уходят клиентам обычным
## путём (дельты клеток, ItemEntity), вспышка и толчок своему герою — событием Fx.BLAST.

## Порода, в которой от жара растут кристаллы и плавится обсидиан.
const HOSTS: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT]
## Руды и стройматериалы не становятся трофеями, даже если попали на нижний край.
const MELTABLE: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS, IDs.T.SAND]
## Соль хэша клетки: порядок находок и выпавших предметов не совпадает с другими хэшами мира.
const SALT: int = 0x424C5354   # «BLST»
## Бит «атомная» в аргументе события Fx.BLAST; младшие семь бит — радиус в клетках.
const FX_ATOMIC: int = 128
const NOTE_COLOR: Color = Color(1.0, 0.75, 0.55)

## Последний взрыв — что вышло (detonate): сценарии и ревизия.
static var last: Dictionary = {}
## Сколько взрывов было с запуска (сценарии).
static var count: int = 0


# ------------------------------------------------------------------ КРУГ И КОЛЬЦО

## Большой заряд — для своего свободного мира. В сети и главах остаётся старый размер.
static func bomb_radius() -> int:
	return Balance.BOMB_RADIUS if Net.is_online() or Game.mission != null else Balance.BOMB_WIDE_RADIUS


static func depth(r: int) -> int:
	return Balance.BOMB_WIDE_DEPTH if r == Balance.BOMB_WIDE_RADIUS else r


## Круг без шипов по осям; широкую область сплющиваем по вертикали.
static func offsets(r: int) -> Array[Vector2i]:
	return _offsets(r, depth(r))


static func _offsets(rx: int, ry: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x2: int = rx * (rx + 1)
	var y2: int = ry * (ry + 1)
	for dy in range(-ry, ry + 1):
		var row: int = x2 * (y2 - dy * dy)
		var half: int = mini(rx, floori(sqrt(float(row) / float(y2)))) if y2 > 0 else rx
		for dx in range(-half, half + 1):
			out.append(Vector2i(dx, dy))
	return out


static func _inside(dx: int, dy: int, rx: int, ry: int) -> bool:
	if absi(dx) > rx or absi(dy) > ry:
		return false
	var x2: int = rx * (rx + 1)
	var y2: int = ry * (ry + 1)
	return dx * dx * y2 + dy * dy * x2 <= x2 * y2


## Клетки круга взрыва вокруг center.
static func disc(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o in offsets(r):
		out.append(center + o)
	return out


## Кольцо в одну клетку вокруг круга: край следа. У радиуса 7 — 48 клеток.
static func ring(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var ry: int = depth(r)
	for o in _offsets(r + 1, ry + 1):
		if not _inside(o.x, o.y, r, ry):
			out.append(center + o)
	return out


## Хэш клетки для порядка: один и тот же взрыв в одном и том же месте даёт одно и то же.
static func mix(c: Vector2i) -> int:
	return posmod(hash(Vector3i(c.x, c.y, SALT)), 1000003)


# ------------------------------------------------------------------ ЧТО ВЗРЫВ БЕРЁТ

## Берёт ли взрыв блок вида tid: не воздух, не жидкость и мягче плиты мастерской.
static func soft_tile(tid: int) -> bool:
	return tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) < Balance.BLAST_HARD_MAX


## Клетки, которые взрыв вокруг center не трогает, какой бы блок в них ни стоял (клетка → true):
## опора под каждой постройкой, земля под растениями и могилками, чертёж соседа по миру. reach —
## на сколько клеток от центра смотреть.
static func guard_cells(center: Vector2i, reach: int, down: int = -1) -> Dictionary:
	var height: int = reach if down < 0 else down
	var area := Rect2i(center - Vector2i(reach, height), Vector2i(reach * 2 + 1, height * 2 + 1))
	var out: Dictionary = {}
	for c in World.machines:
		var under: Vector2i = c + Vector2i.DOWN
		if not area.has_point(under):
			continue
		var m = World.machines[c]
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			out[under] = true
	for p in World.plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		for at in [(p as Plant).home_pos, (p as Plant).global_position]:
			var g: Vector2i = World.world_to_cell(at)
			if area.has_point(g):
				out[g] = true
	for rec in World.graves:
		if rec.has("lift"):
			continue   # могилку несут в лапах (#1528): она встанет на новом месте
		var under: Vector2i = Vector2i(int(rec.get("x", -9999)), int(rec.get("y", -9999)) + 1)
		if area.has_point(under):
			out[under] = true
	var post: KeeperPost = World.keeper_post()
	if post != null and is_instance_valid(post) and not post.rules().is_empty():
		var plan: Dictionary = post.blueprint()
		for c in plan:
			if area.has_point(c):
				out[c] = true
	return out


## Выбьет ли взрыв клетку c: блок мягкий, клетка в мире, не под охраной (guards) и не фундамент
## (в мастерской карта своя — фундаменты копаются, как лапами).
static func breaks(c: Vector2i, guards: Dictionary) -> bool:
	if not World.in_bounds(c.x, c.y) or guards.has(c):
		return false
	if not soft_tile(World.get_tile_v(c)):
		return false
	return Game.creative or not World.is_protected(c)


# ------------------------------------------------------------------ ГДЕ НЕЛЬЗЯ

## На сколько клеток от центра заряда радиуса r взрывать нельзя рядом с домами и чужими
## постройками: круг, кольцо следа и запас.
static func keep_out(r: int) -> int:
	return r + 1 + Balance.BLAST_GUARD


## Чья чужая постройка m мешает взрыву игрока uid (0 — не мешает): считает выделенный сервер,
## хозяйство её хозяина ещё не стало общим по сроку, а uid — не он и не его друг хозяйства.
## То же правило, что у разбора чужих построек (NetLapse.dismantle_barred, Ф5).
static func foreign_owner(m, uid: int) -> int:
	if not NetLapse.active() or m == null or not is_instance_valid(m):
		return 0
	var owner: int = NetLapse.builder_of(m)
	if owner <= 0 or not NetLapse.keeps(owner) or NetLapse.may_take(owner, uid):
		return 0
	return owner


## Почему заряд радиуса r в клетке center взрывать нельзя ("" — можно). uid — кто поджигает
## (0 — неизвестно: на выделенном сервере такому мешает любая постройка с хозяином). Tr.pack:
## хост говорит это и герою клиента — переведёт тот, кто прочтёт. В мастерской можно всё.
static func refusal_pack(center: Vector2i, r: int, uid: int) -> String:
	if Game.creative:
		return ""
	var reach: int = keep_out(r)
	var height: int = keep_out(depth(r))
	# Для широкой волны не закрываем глубокую шахту только потому, что высоко над ней город.
	var area := Rect2i(center - Vector2i(reach, height), Vector2i(reach * 2 + 1, height * 2 + 1))
	for site in Game.fair.sites.lots.values():
		if Rect2i(site - Vector2i(12, 5), Vector2i(25, 10)).intersects(area):
			return Tr.word("Рядом чужие постройки: здесь взрывать нельзя.")
	for rect in World.protected_rects:
		if (rect as Rect2i).intersects(area):
			return Tr.word("Здесь взрывать нельзя: рядом дома котиков.")
	var yard: Rect2i = World.yard_area()
	if yard.has_area() and World.yard_stands() and yard.intersects(area):
		return Tr.word("У Большого дерева взрывать нельзя: это дом.")
	if not NetLapse.active():
		return ""
	for c in World.machines:
		if not area.has_point(c):
			continue
		var owner: int = foreign_owner(World.machines[c], uid)
		if owner <= 0:
			continue
		var who: String = NetLapse.nick_of(owner)
		if who != "":
			return Tr.pack("Рядом постройки котика %s: здесь взрывать нельзя.", [who])
		return Tr.word("Рядом чужие постройки: здесь взрывать нельзя.")
	return ""


# ------------------------------------------------------------------ ВЗРЫВ

## Атомная волна оставляет открытые места открытыми и не превращает руду, дерево или постройки.
## Плотность передаётся более твёрдым существующим материалом, без новых предметов или клеток.
static func compaction(center: Vector2i, r: int, guards: Dictionary, footprint: Array[Vector2i], out: Dictionary) -> Dictionary[Vector2i, int]:
	var changes: Dictionary[Vector2i, int] = {}
	var map: PackedByteArray = World.tiles
	var forbidden: Array[Rect2i] = []
	var box := Rect2i(center - Vector2i(r, depth(r)), Vector2i(2 * r + 1, 2 * depth(r) + 1))
	if not Game.creative:
		for rect: Rect2i in World.protected_rects:
			if rect.intersects(box):
				forbidden.append(rect)
	# Пруды соседей по ярмарке проверяем через тот же реестр, что при обычной копке.
	var fair: bool = not Game.creative and not Game.fair.sites.lots.is_empty()
	for c in footprint:
		if c.x < 0 or c.x >= World.W or c.y < 0 or c.y >= World.H:
			continue
		var before: int = map[c.y * World.W + c.x]
		var after: int = before
		match before:
			IDs.T.DIRT, IDs.T.GRASS, IDs.T.MOSS:
				after = IDs.T.STONE
			IDs.T.SAND:
				after = IDs.T.SANDSTONE
		if after == before or guards.has(c):
			continue
		var blocked: bool = false
		for rect: Rect2i in forbidden:
			if rect.has_point(c):
				blocked = true
				break
		if not blocked and (not fair or Game.fair.sites.site_at(c) == 0):
			changes[c] = after
	aftermath(center, r, guards, out, changes)
	return changes


## Взорвать заряд после удаления фитиля. Только динамит выбивает клетки и даёт предметы.
## Атомный заряд меняет породу на месте; вся правка проходит одним ходом хоста.
static func detonate(center: Vector2i, r: int, atomic: bool, uid: int = 0) -> Dictionary:
	var out: Dictionary = {"center": center, "radius": r, "atomic": atomic, "broken": 0, "compacted": 0, "dropped": {},
			"glass": 0, "trophy": 0, "crystals": 0, "obsidian": 0, "chained": 0}
	if not Net.is_authority():
		return out
	var start: int = Time.get_ticks_usec()
	var guards: Dictionary = guard_cells(center, r + 2, depth(r) + 2)
	var footprint: Array[Vector2i] = disc(center, r)
	var scenery: Dictionary = {}
	var scenery_us: int = 0
	if atomic:
		var changes: Dictionary[Vector2i, int] = compaction(center, r, guards, footprint, out)
		out["plan_us"] = Time.get_ticks_usec() - start
		if not Net.no_view and is_instance_valid(UI.world_fx):
			var sample_start: int = Time.get_ticks_usec()
			scenery = UI.world_fx.capture_atom_ground(center, r, changes)
			scenery_us = Time.get_ticks_usec() - sample_start
		var commit_start: int = Time.get_ticks_usec()
		World.compact_blast_cells(changes)
		out["commit_us"] = Time.get_ticks_usec() - commit_start
		out["compacted"] = changes.size()
		if r == Balance.BOMB_WIDE_RADIUS:
			World.reveal_cells(footprint)
	else:
		var hit: Array[Vector2i] = []
		var was: Dictionary = {}
		for c in footprint:
			if breaks(c, guards):
				if not Game.creative:
					was[c] = World.get_tile_v(c)
				hit.append(c)
		for c in hit:
			World.set_tile(c.x, c.y, IDs.T.AIR)
		out["broken"] = hit.size()
		if not Game.creative:
			out["dropped"] = _drop(center, hit, was)
		World.fix_floating_near(center)
	out["chained"] = _chain(center, r, uid)
	out["terrain_us"] = Time.get_ticks_usec() - start - scenery_us
	out["scenery_us"] = scenery_us
	if atomic:
		out["cows_moved"] = _scatter_cows(World.cell_to_world(center), r)
	wave(center, r, atomic, scenery)
	last = out
	count += 1
	return out


## Что выпало из выбитых клеток динамита: предмет даёт каждая DYNAMITE_DROP_EVERY-я клетка по
## порядку хэша. Одинаковое складывается в стопку — в центре взрыва, на дне ямы.
static func _drop(center: Vector2i, hit: Array[Vector2i], was: Dictionary) -> Dictionary:
	var counts: Dictionary = {}
	var k: int = 0
	for c in by_mix(hit):
		k += 1
		if k % Balance.DYNAMITE_DROP_EVERY != 0:
			continue
		var item: int = DB.tile_drop(int(was[c]))
		if item != IDs.I.NONE:
			counts[item] = int(counts.get(item, 0)) + 1
	var at: Vector2 = World.cell_to_world(center)
	for item in counts:
		ItemEntity.drop(int(item), int(counts[item]), at)
	return counts


## Клетки по порядку хэша (одинаковый хэш — по столбцу и строке): порядок от обхода не зависит.
static func by_mix(list: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = list.duplicate()
	out.sort_custom(_mix_before)
	return out


static func _mix_before(a: Vector2i, b: Vector2i) -> bool:
	var ha: int = mix(a)
	var hb: int = mix(b)
	if ha != hb:
		return ha < hb
	return a.x < b.x if a.x != b.x else a.y < b.y


static func _nearer(a: Vector2i, b: Vector2i, to: Vector2i) -> bool:
	var da: int = (a - to).length_squared()
	var db: int = (b - to).length_squared()
	if da != db:
		return da < db
	return a.x < b.x if a.x != b.x else a.y < b.y


## След атомной бомбы: кольцо вокруг области. Оплавляются только грунт и порода вне защиты. На дне (ближайшие к нижней точке кольца) — до BOMB_TROPHIES клеток атомного
## стекла; песок — в стекло (у большого заряда с лимитом); в породе (HOSTS) по порядку хэша —
## до BOMB_CRYSTALS жил кристалла глитча и до BOMB_OBSIDIAN клеток обсидиана. Счёт — в out.
static func aftermath(center: Vector2i, r: int, guards: Dictionary, out: Dictionary, changes: Dictionary[Vector2i, int]) -> void:
	var soft: Array[Vector2i] = []
	for c in ring(center, r):
		if MELTABLE.has(World.get_tile_v(c)) and breaks(c, guards):
			soft.append(c)
	var bottom: Vector2i = center + Vector2i(0, depth(r) + 1)
	soft.sort_custom(_nearer.bind(bottom))
	var glass_max: int = Balance.BOMB_WIDE_GLASS if r == Balance.BOMB_WIDE_RADIUS else soft.size()
	var rock: Array[Vector2i] = []
	for c in soft:
		var tid: int = World.get_tile_v(c)
		if int(out["trophy"]) < Balance.BOMB_TROPHIES:
			changes[c] = IDs.T.ATOM_GLASS
			out["trophy"] = int(out["trophy"]) + 1
		elif tid == IDs.T.SAND and int(out["glass"]) < glass_max:
			changes[c] = IDs.T.GLASS
			out["glass"] = int(out["glass"]) + 1
		elif HOSTS.has(tid):
			rock.append(c)
	var i: int = 0
	for c in by_mix(rock):
		if i < Balance.BOMB_CRYSTALS:
			changes[c] = IDs.T.CRYSTAL_ORE
			out["crystals"] = int(out["crystals"]) + 1
		elif i < Balance.BOMB_CRYSTALS + Balance.BOMB_OBSIDIAN:
			changes[c] = IDs.T.OBSIDIAN
			out["obsidian"] = int(out["obsidian"]) + 1
		else:
			break
		i += 1


## Заряды в круге взрыва загораются коротким фитилём (горящие — догорают быстрее): ряд хлопает
## по очереди. Сколько зажглось. Отвечает за них тот же, кто поджёг первый.
static func _chain(center: Vector2i, r: int, uid: int) -> int:
	var n: int = 0
	var ry: int = depth(r)
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and m is Dynamite and not m.is_queued_for_deletion() \
				and _inside(c.x - center.x, c.y - center.y, r, ry):
			if (m as Dynamite).chain(uid):
				n += 1
	return n


# ------------------------------------------------------------------ ВОЛНА

static func _scatter_cows(at: Vector2, r: int) -> int:
	var moved: int = 0
	var reach: float = toss_reach(r)
	for node in World.get_tree().get_nodes_in_group("bird_splash_cow"):
		var cow: Plant = node as Plant
		if not is_instance_valid(cow):
			continue
		var delta: Vector2 = cow.global_position - at
		delta.y *= float(r) / float(depth(r))
		if delta.length_squared() <= reach * reach and cow.scatter_from_blast(at):
			moved += 1
	if moved > 0:
		Game.mark_cow_moved()
	return moved


## Взрывная волна: героям рядом — мягкая посадка (тот, кто считает их урон), тени разбегаются,
## всем рядом — вспышка, грохот и толчок своему герою (Fx.BLAST, on_fx у каждого экрана).
static func wave(center: Vector2i, r: int, atomic: bool, scenery: Dictionary = {}) -> void:
	var at: Vector2 = World.cell_to_world(center)
	var reach: float = toss_reach(r)
	for h in Game.players:
		var hero: Player = h as Player
		if hero != null and is_instance_valid(hero) and _wave_hits(hero.global_position - at, r):
			hero.blast_shield(at, reach)
	var flee: float = float(mini(r, Balance.BOMB_RADIUS) * World.TILE) * Balance.BLAST_FLEE_REACH
	for p in World.get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")) or not p.has_method("force_flee"):
			continue
		if at.distance_to((p as Node2D).global_position) <= flee:
			p.force_flee(Balance.BLAST_FLEE_TIME, at)
	var arg: int = clampi(r, 0, FX_ATOMIC - 1) | (FX_ATOMIC if atomic else 0)
	var volume: float = 2.0 if atomic else -2.0
	var pitch: float = 0.62 if atomic else 1.0
	if not Net.no_view:
		on_fx(at, arg, scenery)
	Sfx.play_at("blast", at, volume, pitch)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.BLAST, at, arg)
		NetPlayers.send_sound(at, "blast", volume, pitch)


## Докуда волна подбрасывает героя, px от центра.
static func toss_reach(r: int) -> float:
	return (float(r) + 0.5) * float(World.TILE) * Balance.BLAST_TOSS_REACH


static func _wave_hits(delta: Vector2, r: int) -> bool:
	if r != Balance.BOMB_WIDE_RADIUS:
		return true
	delta.y *= float(r) / float(depth(r))
	var reach: float = toss_reach(r)
	return delta.length_squared() <= reach * reach


## Событие Fx.BLAST на этом экране (NetPlayers.play_fx): вспышка в мире и толчок своему герою.
## arg — радиус в клетках и бит FX_ATOMIC.
static func on_fx(at: Vector2, arg: int, scenery: Dictionary = {}) -> void:
	var r: int = arg & (FX_ATOMIC - 1)
	var atomic: bool = (arg & FX_ATOMIC) != 0
	if is_instance_valid(UI.world_fx):
		if scenery.is_empty() and atomic:
			# На клиенте событие приходит перед обычной пачкой тайлов в том же канале.
			var c: Vector2i = World.world_to_cell(at)
			var guards: Dictionary = guard_cells(c, r + 2, depth(r) + 2)
			scenery = UI.world_fx.capture_atom_ground(c, r, compaction(c, r, guards, disc(c, r), {"trophy": 0, "glass": 0, "crystals": 0, "obsidian": 0}))
		UI.world_fx.spawn_blast(at, (float(r) + 0.5) * float(World.TILE), atomic, scenery)
	var hero: Player = Game.player as Player
	if hero != null and is_instance_valid(hero) and _wave_hits(hero.global_position - at, r):
		hero.blast_toss(at, toss_reach(r), Balance.BOMB_TOSS if atomic else Balance.DYNAMITE_TOSS)


# ------------------------------------------------------------------ РЕВИЗИЯ ЭКОНОМИКИ

## Числа для ревизии (tools/economy_dump.gd → economy_audit.py, § 7 «Взрывы»): сколько клеток в
## кругах и кольце, сколько предметов и находок самое большее и какие блоки взрыв берёт.
static func audit() -> Dictionary:
	var tk: Array = IDs.T.keys()
	var soft: Array = []
	for t in range(1, IDs.TILE_COUNT):
		if soft_tile(t) and int(DB.tile_drop(t)) != IDs.I.NONE:
			soft.append(tk[t])
	return {
		"dynamite_cells": offsets(Balance.DYNAMITE_RADIUS).size(),
		"dynamite_drops": offsets(Balance.DYNAMITE_RADIUS).size() / Balance.DYNAMITE_DROP_EVERY,
		"drop_every": Balance.DYNAMITE_DROP_EVERY,
		"bomb_cells": offsets(Balance.BOMB_RADIUS).size(),
		"bomb_ring": ring(Vector2i.ZERO, Balance.BOMB_RADIUS).size(),
		"bomb_wide_cells": offsets(Balance.BOMB_WIDE_RADIUS).size(),
		"bomb_wide_width": Balance.BOMB_WIDE_RADIUS * 2 + 1,
		"bomb_wide_glass": Balance.BOMB_WIDE_GLASS,
		"trophies": Balance.BOMB_TROPHIES,
		"crystals": Balance.BOMB_CRYSTALS,
		"obsidian": Balance.BOMB_OBSIDIAN,
		"hard_max": Balance.BLAST_HARD_MAX,
		"soft_tiles": soft,
		"dynamite": IDs.I.keys()[IDs.I.DYNAMITE],
		"bomb": IDs.I.keys()[IDs.I.ATOM_BOMB],
		"trophy": IDs.I.keys()[IDs.I.ATOM_GLASS],
	}
