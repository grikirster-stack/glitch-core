class_name Blast
extends RefCounted
## Взрыв (docs/adr/0035-blast.md, #1527): динамит и атомная бомба — постройки с фитилём
## (Dynamite, AtomBomb), а здесь — что взрыв делает с миром. Детская игра: взрыв никого не
## ранит и не ломает постройки, а цена заряда выше любой выгоды от находок.
##
##   * Круг (disc): клетки мягче Balance.BLAST_HARD_MAX выбиты. Динамит роняет предмет с каждой
##     Balance.DYNAMITE_DROP_EVERY-й выбитой клетки, из воронки бомбы не падает ничего.
##   * Не трогает (guard_cells, breaks): постройки и клетку под каждой, землю под растениями и
##     могилками, чертёж соседа по миру, фундаменты (World.protected_rects), воду и лаву.
##   * След бомбы (aftermath): кольцо вокруг воронки оплавляется — песок в стекло, на дне атомное
##     стекло, в породе жилы кристалла глитча и обсидиан. Что чем станет, решает хэш клетки.
##   * Где нельзя (refusal_pack): у домов котиков, у Большого дерева, а на выделенном сервере —
##     у чужих построек (NetLapse). Там фитиль не загорается и заряд не ставится.
##   * Волна (wave): героев рядом подбрасывает, и они приземляются мягко; тени разбегаются.
##
## Считает тот, кто считает мир (хост, одиночная): клетки и предметы уходят клиентам обычным
## путём (World.set_tile, ItemEntity), вспышка и толчок своему герою — событием Fx.BLAST.

## Порода, в которой от жара растут кристаллы и плавится обсидиан.
const HOSTS: Array[int] = [IDs.T.STONE, IDs.T.SANDSTONE, IDs.T.DIRT]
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

## Смещения клеток круга радиуса r от центра: dx² + dy² ≤ r² + r — «круглый» круг без шипов по
## осям. Радиус 3 — 37 клеток, 7 в ширину; радиус 7 — 177 клеток, 15 в ширину.
static func offsets(r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var limit: int = r * r + r
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy <= limit:
				out.append(Vector2i(dx, dy))
	return out


## Клетки круга взрыва вокруг center.
static func disc(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o in offsets(r):
		out.append(center + o)
	return out


## Кольцо в одну клетку вокруг круга: край воронки. У радиуса 7 — 48 клеток.
static func ring(center: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var inner: int = r * r + r
	for o in offsets(r + 1):
		if o.x * o.x + o.y * o.y > inner:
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
static func guard_cells(center: Vector2i, reach: int) -> Dictionary:
	var out: Dictionary = {}
	for dy in range(-reach - 1, reach + 1):
		for dx in range(-reach, reach + 1):
			var c: Vector2i = center + Vector2i(dx, dy)
			var m = World.machines.get(c)
			if m != null and is_instance_valid(m) and not m.is_queued_for_deletion():
				out[c + Vector2i(0, 1)] = true
	for p in World.plants:
		if not is_instance_valid(p) or not (p as Plant).alive:
			continue
		for at in [(p as Plant).home_pos, (p as Plant).global_position]:
			var g: Vector2i = World.world_to_cell(at)
			if absi(g.x - center.x) <= reach and absi(g.y - center.y) <= reach:
				out[g] = true
	for rec in World.graves:
		if rec.has("lift"):
			continue   # могилку несут в лапах (#1528): она встанет на новом месте
		var under: Vector2i = Vector2i(int(rec.get("x", -9999)), int(rec.get("y", -9999)) + 1)
		if absi(under.x - center.x) <= reach and absi(under.y - center.y) <= reach:
			out[under] = true
	var post: KeeperPost = World.keeper_post()
	if post != null and is_instance_valid(post) and not post.rules().is_empty():
		var plan: Dictionary = post.blueprint()
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var c: Vector2i = center + Vector2i(dx, dy)
				if plan.has(c):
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
	for site in Game.fair.sites.lots.values():
		if Rect2i(site - Vector2i(12, 5), Vector2i(25, 10)).grow(reach).has_point(center):
			return Tr.word("Рядом чужие постройки: здесь взрывать нельзя.")
	for rect in World.protected_rects:
		if (rect as Rect2i).grow(reach).has_point(center):
			return Tr.word("Здесь взрывать нельзя: рядом дома котиков.")
	var yard: Rect2i = World.yard_area()
	if yard.has_area() and World.yard_stands() and yard.grow(reach).has_point(center):
		return Tr.word("У Большого дерева взрывать нельзя: это дом.")
	if not NetLapse.active():
		return ""
	for c in World.machines:
		if absi(c.x - center.x) > reach or absi(c.y - center.y) > reach:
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

## Взорвать заряд радиуса r в клетке center. atomic — атомная бомба: из воронки ничего не падает,
## зато край оплавляется (aftermath). uid — кто поджёг. Сам заряд к этому времени из мира убран
## (Dynamite.explode). Итог — что вышло: {"broken" — выбито клеток, "dropped" — выпало {предмет:
## число}, "glass", "trophy", "crystals", "obsidian" — клетки следа, "chained" — зажжено соседей}.
static func detonate(center: Vector2i, r: int, atomic: bool, uid: int = 0) -> Dictionary:
	var out: Dictionary = {"center": center, "radius": r, "atomic": atomic, "broken": 0, "dropped": {},
			"glass": 0, "trophy": 0, "crystals": 0, "obsidian": 0, "chained": 0}
	if not Net.is_authority():
		return out
	var guards: Dictionary = guard_cells(center, r + 2)
	var hit: Array[Vector2i] = []
	var was: Dictionary = {}
	for c in disc(center, r):
		if breaks(c, guards):
			was[c] = World.get_tile_v(c)
			hit.append(c)
	# След считаем до воронки: кольцо оплавляется по тому, что в нём стояло.
	if atomic:
		aftermath(center, r, guards, out)
	for c in hit:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	out["broken"] = hit.size()
	if not atomic and not Game.creative:
		out["dropped"] = _drop(center, hit, was)
	# Стебли и шляпки свечников из старых сохранений, оставшиеся без опоры, опадают.
	World.fix_floating_near(center)
	out["chained"] = _chain(center, r, uid)
	wave(center, r, atomic)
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


## След атомной бомбы: кольцо вокруг воронки. Оплавляются только твёрдые клетки, которые взрыв
## мог бы взять. На дне (ближайшие к нижней точке кольца) — до BOMB_TROPHIES клеток атомного
## стекла; песок — в стекло; в породе (HOSTS) по порядку хэша — до BOMB_CRYSTALS жил кристалла
## глитча и до BOMB_OBSIDIAN клеток обсидиана. Счёт — в out.
static func aftermath(center: Vector2i, r: int, guards: Dictionary, out: Dictionary) -> void:
	var soft: Array[Vector2i] = []
	for c in ring(center, r):
		if breaks(c, guards) and DB.tile_solid(World.get_tile_v(c)):
			soft.append(c)
	var bottom: Vector2i = center + Vector2i(0, r + 1)
	soft.sort_custom(_nearer.bind(bottom))
	var rock: Array[Vector2i] = []
	for c in soft:
		var tid: int = World.get_tile_v(c)
		if int(out["trophy"]) < Balance.BOMB_TROPHIES:
			World.set_tile(c.x, c.y, IDs.T.ATOM_GLASS)
			out["trophy"] = int(out["trophy"]) + 1
		elif tid == IDs.T.SAND:
			World.set_tile(c.x, c.y, IDs.T.GLASS)
			out["glass"] = int(out["glass"]) + 1
		elif HOSTS.has(tid):
			rock.append(c)
	var i: int = 0
	for c in by_mix(rock):
		if i < Balance.BOMB_CRYSTALS:
			World.set_tile(c.x, c.y, IDs.T.CRYSTAL_ORE)
			out["crystals"] = int(out["crystals"]) + 1
		elif i < Balance.BOMB_CRYSTALS + Balance.BOMB_OBSIDIAN:
			World.set_tile(c.x, c.y, IDs.T.OBSIDIAN)
			out["obsidian"] = int(out["obsidian"]) + 1
		else:
			break
		i += 1


## Заряды в круге взрыва загораются коротким фитилём (горящие — догорают быстрее): ряд хлопает
## по очереди. Сколько зажглось. Отвечает за них тот же, кто поджёг первый.
static func _chain(center: Vector2i, r: int, uid: int) -> int:
	var n: int = 0
	for c in disc(center, r):
		var m = World.machines.get(c)
		if m is Dynamite and is_instance_valid(m) and not m.is_queued_for_deletion():
			if (m as Dynamite).chain(uid):
				n += 1
	return n


# ------------------------------------------------------------------ ВОЛНА

## Взрывная волна: героям рядом — мягкая посадка (тот, кто считает их урон), тени разбегаются,
## всем рядом — вспышка, грохот и толчок своему герою (Fx.BLAST, on_fx у каждого экрана).
static func wave(center: Vector2i, r: int, atomic: bool) -> void:
	var at: Vector2 = World.cell_to_world(center)
	var reach: float = toss_reach(r)
	for h in Game.players:
		var hero: Player = h as Player
		if hero != null and is_instance_valid(hero):
			hero.blast_shield(at, reach)
	var flee: float = float(r * World.TILE) * Balance.BLAST_FLEE_REACH
	for p in World.get_tree().get_nodes_in_group("phantom"):
		if not is_instance_valid(p) or not bool(p.get("alive")) or not p.has_method("force_flee"):
			continue
		if at.distance_to((p as Node2D).global_position) <= flee:
			p.force_flee(Balance.BLAST_FLEE_TIME, at)
	var arg: int = clampi(r, 0, FX_ATOMIC - 1) | (FX_ATOMIC if atomic else 0)
	var volume: float = 2.0 if atomic else -2.0
	var pitch: float = 0.62 if atomic else 1.0
	NetPlayers.play_fx(NetCodec.Fx.BLAST, at, arg)
	Sfx.play_at("blast", at, volume, pitch)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.BLAST, at, arg)
		NetPlayers.send_sound(at, "blast", volume, pitch)


## Докуда волна подбрасывает героя, px от центра.
static func toss_reach(r: int) -> float:
	return (float(r) + 0.5) * float(World.TILE) * Balance.BLAST_TOSS_REACH


## Событие Fx.BLAST на этом экране (NetPlayers.play_fx): вспышка в мире и толчок своему герою.
## arg — радиус в клетках и бит FX_ATOMIC.
static func on_fx(at: Vector2, arg: int) -> void:
	var r: int = arg & (FX_ATOMIC - 1)
	var atomic: bool = (arg & FX_ATOMIC) != 0
	UI.spawn_blast(at, (float(r) + 0.5) * float(World.TILE), atomic)
	var hero: Player = Game.player as Player
	if hero != null and is_instance_valid(hero):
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
		"trophies": Balance.BOMB_TROPHIES,
		"crystals": Balance.BOMB_CRYSTALS,
		"obsidian": Balance.BOMB_OBSIDIAN,
		"hard_max": Balance.BLAST_HARD_MAX,
		"soft_tiles": soft,
		"dynamite": IDs.I.keys()[IDs.I.DYNAMITE],
		"bomb": IDs.I.keys()[IDs.I.ATOM_BOMB],
		"trophy": IDs.I.keys()[IDs.I.ATOM_GLASS],
	}
