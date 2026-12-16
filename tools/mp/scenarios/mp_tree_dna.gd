extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_tree_dna и mp_tree_dna_off: дерево берёт ДНК посадившего — по сети (#950).
##
## Сажает хост: клиент жмёт по траве с семечком в лапе, хост ставит росток и пишет в него ДНК
## героя клиента — с его нашивки из списка игроков. Список растений с ДНК уходит всем.
##
## mp_tree_dna — хост и два клиента, у каждого своя нашивка:
##  * клиент 0 сажает яблоню — у хоста росток с ДНК его нашивки, клиенту сказано, какие у неё
##    цвета; у клиента 1 в списке растений тот же росток с той же ДНК;
##  * хост скрыл чужие рисунки на своём экране — ДНК клиента 1 никуда не делась: его дерево
##    всё равно растёт по его нашивке;
##  * хост сажает сам — дерево с ДНК его нашивки, оба клиента её получили;
##  * каждый росток помнит ник посадившего (Plant.by, #1067): он дошёл до хоста и до обоих
##    клиентов, и на табличке у ростка — «посадил котик Аня».
##
## mp_tree_dna_off — хозяин игры рисунки выключил: нашивок в списке игроков нет, ДНК взять
## неоткуда — дерево обычное, и в ателье клиента не зовут. Ник от рисунков не зависит:
## табличка у ростка есть и тут.

const HOST_ART: String = "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777"
const ARTS: Array = ["04400440414444444444444404444440004444000004400000000000",
		"00066000000660006666666606666660006666000660066066000066"]
const NICKS: Array = ["Аня", "Борис"]
const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "sown0", "seen0", "sown1", "seen1", "host", "done"]
## На сколько клеток правее героя клетка посадки.
const AHEAD: int = 2


func client_args(i: int) -> PackedStringArray:
	return PackedStringArray(["--nick=" + String(NICKS[i]), "--chest=" + String(ARTS[i])])


func _off() -> bool:
	return mp_name == "mp_tree_dna_off"


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _dna(code: String) -> int:
	return Dna.from_patch(Atelier.decode(code))


## Гены нашивки в ДНК дерева — без гена окраса (#955): его ставит хост по окрасу посадившего.
func _genes(d: int) -> int:
	return Dna.with_coat(d, -1)


## Хост: травяная полянка в небе над миром — в стороне от фонтана и домиков Мурграда (у
## фонтана не сажают). Растения на земле под ней убраны: растению мешает любое другое ближе
## трёх клеток по горизонтали. Итог — клетка над травой, от неё вправо двенадцать клеток.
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


## Росток в столбце x (null — нет): последний живой из списка растений.
func _sprout(x: int) -> Plant:
	var found: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and World.world_to_cell((p as Plant).global_position).x == x:
			found = p
	return found


## Свой герой: семечко в лапе, нажатие по клетке над травой в двух клетках правее.
func _sow() -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == IDs.I.SEED_APPLE and not player.inv.slots[k].is_empty():
			player.inv.selected = k
	var at: Vector2i = World.world_to_cell(player.global_position) + Vector2i(AHEAD, 0)
	aim(World.cell_to_world(at))
	await wait(0.3)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиент(а) вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1) if clients > 1 else null
	if p0 == null or (clients > 1 and p1 == null):
		ok("прокси клиентов есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	var spot: Vector2i = _glade()
	var heroes: Array = [p0, p1] if p1 != null else [p0]
	for h in heroes:
		h.invuln = 1.0e9
		for s in h.inv.slots:
			s.take(s.count)
		h.inv.add(IDs.I.SEED_APPLE, 1)
		h.inv.changed.emit()
	for s in player.inv.slots:
		s.take(s.count)
	player.inv.add(IDs.I.SEED_APPLE, 1)
	# Стоят в ряд через четыре клетки: клиент 0, клиент 1, хост — каждый сажает в двух клетках
	# правее себя.
	var stand0: Vector2 = World.cell_to_world(spot)
	var stand1: Vector2 = World.cell_to_world(spot + Vector2i(4, 0))
	ok("клиент 0 на полянке", await teleport_proxy(p0, stand0, 6.0))
	if p1 != null:
		ok("клиент 1 на полянке", await teleport_proxy(p1, stand1, 6.0))
	player.global_position = World.cell_to_world(spot + Vector2i(8, 0))
	player.vel = Vector2.ZERO
	await barrier("plan")

	# --- 1. Клиент 0 сажает яблоню.
	await barrier("sown0", -1, 40.0)
	var x0: int = spot.x + AHEAD
	ok("хост: росток клиента 0 стоит", await wait_until(func() -> bool: return _sprout(x0) != null, WAIT))
	var t0: Plant = _sprout(x0)
	ok("хост: росток помнит, кто его посадил, — ник клиента 0", t0 != null and t0.by == String(NICKS[0])
			and t0.by == String(p0.nick), "«%s»" % (t0.by if t0 != null else "?"))
	if _off():
		ok("хост: рисунки выключены — у героя клиента ДНК нет, дерево обычное", t0 != null and t0.dna == Dna.NONE
				and p0.dna == Dna.NONE and not Net.patterns_on())
		await _skip(["seen0", "sown1", "seen1", "host"])
		await barrier("done", -1, 40.0)
		finish()
		return
	ok("хост: росток взял ДНК героя клиента 0 — с его нашивки и его окраса", t0 != null and _genes(t0.dna) == _dna(String(ARTS[0]))
			and t0.dna != Dna.NONE and p0.dna == _genes(t0.dna)
			and Dna.coat(t0.dna) == Avatar.resolve(int(p0.look), Profile.Look.COLOR), "ДНК %d" % (t0.dna if t0 != null else -1))
	await barrier("seen0", -1, 40.0)

	# --- 2. Хост скрыл чужие рисунки у себя: ДНК клиента 1 на месте.
	np().set_show_patterns(false)
	ok("хост скрыл чужие рисунки: на прокси рисунка нет, а ДНК героя та же", p1.chest.is_empty()
			and p1.dna == _dna(String(ARTS[1])) and p1.dna != Dna.NONE)
	await barrier("sown1", -1, 40.0)
	var x1: int = spot.x + 4 + AHEAD
	ok("хост: росток клиента 1 стоит", await wait_until(func() -> bool: return _sprout(x1) != null, WAIT))
	var t1: Plant = _sprout(x1)
	ok("хост: росток клиента 1 — с ДНК его нашивки, не такой, как у клиента 0", t1 != null
			and _genes(t1.dna) == _dna(String(ARTS[1])) and t1.dna != t0.dna)
	ok("хост: и ник у него свой — клиента 1, хотя рисунки хост скрыл", t1 != null and t1.by == String(NICKS[1])
			and t0.by == String(NICKS[0]), "«%s»" % (t1.by if t1 != null else "?"))
	np().set_show_patterns(true)
	await barrier("seen1", -1, 40.0)

	# --- 3. Хост сажает сам.
	await _sow()
	var xh: int = spot.x + 8 + AHEAD
	var th: Plant = _sprout(xh)
	ok("хост посадил сам — росток с ДНК его нашивки", th != null and _genes(th.dna) == _dna(HOST_ART)
			and player.dna == _genes(th.dna) and note_has("взял твою ДНК"), "ДНК %d" % (th.dna if th != null else -1))
	# Хост стоит ровно между ростком клиента 1 и своим: табличка у одного, ближнего. Шаг к своему.
	player.global_position.x += float(World.TILE)
	ok("хост: его росток помнит ник хоста — табличка «посадил котик …» у ближнего ростка, у прочих её нет", th != null
			and th.by == String(player.nick) and th.by != "" and th.by_shown()
			and th.by_text() == "посадил котик " + String(player.nick) and not t0.by_shown() and not t1.by_shown(),
			"«%s», до ростка %.0f px" % [th.by_text() if th != null else "?",
			player.global_position.distance_to(th.reach_point()) if th != null else -1.0])
	share_put("cols", [x0, x1, xh])
	share_put("who", String(player.nick))
	await barrier("host", -1, 40.0)
	await barrier("done", -1, 40.0)
	share_clear(["cols", "who"])
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await barrier("plan", -1, 40.0)
	UI.hud.clear_notes()
	var mine: int = _dna(String(ARTS[i]))
	var x0: int = -1

	# --- 1. Клиент 0 сажает.
	if i == 0:
		ok("c0: семечко пришло в рюкзак", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.SEED_APPLE) == 1, WAIT))
		x0 = World.world_to_cell(player.global_position).x + AHEAD
		await _sow()
		ok("c0: росток встал, семечко потрачено", await wait_until(func() -> bool:
			return _sprout(x0) != null and player.inv.count_of(IDs.I.SEED_APPLE) == 0, WAIT))
		var own: Plant = _sprout(x0)
		ok("c0: росток помнит, кто его посадил, — табличка со своим ником видна, пока герой рядом", own != null
				and own.by == String(NICKS[0]) and own.by_text() == "посадил котик " + String(NICKS[0]) and own.by_shown(),
				"«%s», до ростка %.0f px" % [own.by_text() if own != null else "?",
				player.global_position.distance_to(own.reach_point()) if own != null else -1.0])
		if _off():
			ok("c0: рисунки в игре выключены — дерево обычное, в ателье не зовут", await wait_until(func() -> bool:
				return note_has("Росток вырастет в дерево"), WAIT) and not note_has("ДНК") and not note_has("ателье")
					and _sprout(x0) != null and _sprout(x0).dna == Dna.NONE)
		else:
			ok("c0: сказано, что росток взял его ДНК, и какие у неё цвета", await wait_until(func() -> bool:
				return note_has("взял твою ДНК — красный и белый"), WAIT))
			ok("c0: у ростка в списке растений — ДНК своей нашивки", await wait_until(func() -> bool:
				return _sprout(x0) != null and _genes(_sprout(x0).dna) == mine, WAIT))
	await barrier("sown0", -1, 40.0)
	if _off():
		await _skip(["seen0", "sown1", "seen1", "host"])
		await barrier("done", -1, 40.0)
		finish()
		return
	if i == 1:
		var friend: int = _dna(String(ARTS[0]))
		ok("c1: росток товарища пришёл с его ДНК", await wait_until(func() -> bool:
			for p in World.plants:
				if is_instance_valid(p) and (p as Plant).alive and _genes((p as Plant).dna) == friend:
					return true
			return false, WAIT))
		var theirs: Plant = null
		for p in World.plants:
			if is_instance_valid(p) and (p as Plant).alive and _genes((p as Plant).dna) == friend:
				theirs = p
		ok("c1: и с его ником — «посадил котик Аня»: чужую табличку видно, c1 стоит в двух клетках", theirs != null
				and theirs.by == String(NICKS[0]) and theirs.by_text() == "посадил котик " + String(NICKS[0])
				and theirs.by_shown(), "«%s», до ростка %.0f px" % [theirs.by_text() if theirs != null else "?",
				player.global_position.distance_to(theirs.reach_point()) if theirs != null else -1.0])
	await barrier("seen0", -1, 40.0)

	# --- 2. Клиент 1 сажает, пока хост чужие рисунки скрыл.
	if i == 1:
		var x1: int = World.world_to_cell(player.global_position).x + AHEAD
		await _sow()
		ok("c1: росток встал — с ДНК своей нашивки, хотя хост рисунки у себя скрыл", await wait_until(func() -> bool:
			return _sprout(x1) != null and _genes(_sprout(x1).dna) == mine, WAIT),
				"столбец %d, строки: %s" % [x1, str(UI.hud.notes.map(func(n): return String(n.get("text", ""))))])
		ok("c1: сказано про его ДНК — жёлтый", await wait_until(func() -> bool:
			return note_has("взял твою ДНК — жёлтый"), WAIT))
		ok("c1: свой росток — со своим ником, не с ником товарища", _sprout(x1) != null
				and _sprout(x1).by == String(NICKS[1]), "«%s»" % (_sprout(x1).by if _sprout(x1) != null else "?"))
	await barrier("sown1", -1, 40.0)
	await barrier("seen1", -1, 40.0)

	# --- 3. Дерево хоста.
	await barrier("host", -1, 40.0)
	var cols = share_get("cols")
	var host_dna: int = _dna(HOST_ART)
	ok("c%d: росток хоста пришёл с ДНК хоста; все три ростка — с разной ДНК" % i, cols is Array and (cols as Array).size() == 3
			and await wait_until(func() -> bool:
				var th: Plant = _sprout(int(cols[2]))
				return th != null and _genes(th.dna) == host_dna, WAIT)
			and _sprout(int(cols[0])) != null and _sprout(int(cols[1])) != null
			and _genes(_sprout(int(cols[0])).dna) == _dna(String(ARTS[0])) and _genes(_sprout(int(cols[1])).dna) == _dna(String(ARTS[1])))
	var who = share_get("who")
	var signs: Array = []
	if cols is Array and (cols as Array).size() == 3:
		for x in cols:
			signs.append(_sprout(int(x)).by if _sprout(int(x)) != null else "?")
	ok("c%d: у трёх ростков три ника — клиента 0, клиента 1 и хоста; табличку хоста издали не видно" % i,
			who is String and String(who) != "" and signs == [String(NICKS[0]), String(NICKS[1]), String(who)]
			and not _sprout(int(cols[2])).by_shown(), str(signs))
	await barrier("done", -1, 40.0)
	finish()
