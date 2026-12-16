extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_seed_memory: семечко помнит дерево — по сети (ADR-019 § 4.6, #955, PROTO 126).
##
## Рюкзак героя клиента считает хост: семечко с памятью лежит у прокси, клиенту оно приходит
## кадром INV с хвостом памяти. Сажает хост — из ячейки прокси, помесь дерева и посадившего.
##  * хост кладёт клиенту семечко яблони с памятью дерева-сердечка и обычное семечко —
##    у клиента две стопки, у первой та же ДНК, у второй памяти нет;
##  * клиент сажает семечко с памятью — у хоста росток-помесь: листва и цветы от разных
##    родителей; у клиента в списке растений тот же росток с той же ДНК;
##  * обычное семечко клиента — дерево по его нашивке, как раньше.

const ART: String = "00066000000660006666666606666660006666000660066066000066"
const HEART: int = 0
const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "got", "sown", "seen", "moved", "plain", "done"]
const AHEAD: int = 2


func client_args(_i: int) -> PackedStringArray:
	return PackedStringArray(["--nick=Аня", "--chest=" + ART])


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## ДНК дерева-сердечка, которую помнит семечко.
func _tree() -> int:
	return Dna.from_patch(Atelier.guide_cells(HEART))


func _glade() -> Vector2i:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 8, World.W - 40)
	var top: int = World.H
	for x in range(x0 - 4, x0 + 16):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 16, 10)
	for x in range(x0 - 4, x0 + 16):
		for y in range(fy - 9, fy):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, fy, IDs.T.GRASS)
	for p in World.plants:
		if is_instance_valid(p) and absi(World.world_to_cell((p as Plant).global_position).x - x0 - 6) < 16:
			(p as Plant).alive = false
	Game._send_flora()
	return Vector2i(x0, fy - 1)


func _sprout(x: int) -> Plant:
	var found: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and World.world_to_cell((p as Plant).global_position).x == x:
			found = p
	return found


## Клиент: в рюкзаке две стопки семечек яблони — с памятью tree и обычная.
func _two_stacks(tree: int) -> bool:
	var a: ItemStack = player.inv.slots[0]
	var b: ItemStack = player.inv.slots[1]
	return a.id == IDs.I.SEED_APPLE and a.count == 2 and a.dna == tree and b.count == 1 and b.dna == Dna.NONE


## Клиент: росток в столбце x встал, одно семечко с памятью потрачено.
func _sown(x: int, tree: int) -> bool:
	return _sprout(x) != null and player.inv.slots[0].count == 1 and player.inv.slots[0].dna == tree


## Росток в столбце x стоит и у него ДНК dna.
func _grown_as(x: int, dna: int) -> bool:
	return _sprout(x) != null and _sprout(x).dna == dna


## Свой герой: стопка slot — в лапу, нажатие по клетке над травой в AHEAD клетках правее.
func _sow(slot: int) -> void:
	player.inv.selected = slot
	var at: Vector2i = World.world_to_cell(player.global_position) + Vector2i(AHEAD, 0)
	aim(World.cell_to_world(at))
	await wait(0.3)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		ok("прокси клиента есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	var spot: Vector2i = _glade()
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	p0.inv.slots[0] = ItemStack.new(IDs.I.SEED_APPLE, 2, _tree())
	p0.inv.slots[1] = ItemStack.new(IDs.I.SEED_APPLE, 1)
	p0.inv.changed.emit()
	ok("клиент на полянке", await teleport_proxy(p0, World.cell_to_world(spot), 6.0))
	share_put("x0", spot.x + AHEAD)
	await barrier("plan")
	await barrier("got", -1, 40.0)
	await barrier("sown", -1, 40.0)
	var x0: int = spot.x + AHEAD
	ok("хост: росток клиента стоит", await wait_until(func() -> bool: return _sprout(x0) != null, WAIT))
	var kid: Plant = _sprout(x0)
	var planter: int = Dna.with_coat(p0.dna, Avatar.resolve(int(p0.look), Profile.Look.COLOR))
	var want: int = Dna.cross(_tree(), planter, hash([x0, spot.y]))
	ok("хост: росток из семечка с памятью — помесь дерева-сердечка и героя клиента", kid != null and kid.dna == want
			and want != _tree() and want != planter, "ДНК %d, ждали %d" % [kid.dna if kid != null else -1, want])
	ok("хост: у прокси семечко с памятью потрачено, память у остального на месте",
			p0.inv.slots[0].count == 1 and p0.inv.slots[0].dna == _tree() and p0.inv.slots[1].count == 1
			and p0.inv.slots[1].dna == Dna.NONE)
	share_put("want", want)
	await barrier("seen", -1, 40.0)
	# Обычное семечко клиента — по его нашивке. Героя клиента на новое место ставит хост.
	ok("клиент на втором месте", await teleport_proxy(p0, World.cell_to_world(spot + Vector2i(4, 0)), 6.0))
	await barrier("moved", -1, 40.0)
	await barrier("plain", -1, 40.0)
	var x1: int = x0 + 4
	ok("хост: обычное семечко клиента — дерево по его нашивке, как раньше",
			await wait_until(_grown_as.bind(x1, planter), WAIT))
	await barrier("done", -1, 40.0)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	await barrier("plan", -1, 40.0)
	var tree: int = _tree()
	ok("c0: кадр INV принёс семечко с памятью дерева и обычное — две стопки",
			await wait_until(_two_stacks.bind(tree), WAIT), "%s | %s" % [str(player.inv.slots[0]), str(player.inv.slots[1])])
	await barrier("got", -1, 40.0)
	var x0: int = World.world_to_cell(player.global_position).x + AHEAD
	await _sow(0)
	ok("c0: росток встал, одно семечко с памятью потрачено", await wait_until(_sown.bind(x0, tree), WAIT))
	await barrier("sown", -1, 40.0)
	await barrier("seen", -1, 40.0)
	var want = share_get("want")
	ok("c0: в списке растений — та же помесь, что у хоста", want is int
			and await wait_until(_grown_as.bind(x0, int(want) if want is int else -1), WAIT))
	# Хост переставил героя на четыре клетки правее — обычное семечко там.
	await barrier("moved", -1, 40.0)
	await wait(0.3)
	await _sow(1)
	await barrier("plain", -1, 40.0)
	await barrier("done", -1, 40.0)
	finish()
