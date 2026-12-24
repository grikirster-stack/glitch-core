extends ScenarioBase
## Замер баланса вражды (#1516, ADR-034 «Двор игрока против соседей»): настоящий двор игрока рядом с
## дворами Снежка и Ириски, много смен подряд, вражда с соседом при каждой возможности, до конца.
## Соседей по сменам меряет neighbor_economy; этот сценарий отвечает, кто у кого выигрывает.
##  * --yard=pond | pond_stall | full — пруд с рыбаком; ещё прилавок с продавцом; ещё почтовая
##    площадка. По умолчанию pond_stall: двор, с которого начинается борьба;
##  * --yard-rival=snow | iriska — кого вызывать (по умолчанию Снежок), --yard-shifts=N — сколько смен;
##  * --yard-feed — хозяин ещё и подкармливает пруд, когда рыбы меньше трёх четвертей, — как Снежок
##    (FairYards: корм из яблони); без флага пруд живёт сам;
##  * --yard-wait=N — первый вызов не сразу, а через N смен: у похожих дворов улов чередуется (4 и 5
##    рыбок), и три раунда вражды попадают то на свои сильные смены, то на чужие;
##  * --yard-hunt — хозяин ловит удачный день: проиграл вражду — следующий вызов на смену позже,
##    выиграл — вызывает сразу;
##  * --yard-scheme — хозяин подсмотрел схему у выросшего Снежка: пруд на ряд глубже, вторая удочка с
##    рыбаком, датчик «ПУСТО» и огонёк — «Пруд дышит» из тетради (FairYards.grow_light);
##  * без флагов (так идёт CI) — сторож баланса: двор с одним рыбаком и кормом, не сильнее Снежка,
##    с охотой за удачным днём. Раньше он брал флажок за флажком, а Снежок не рос; теперь после
##    первой проигранной вражды сосед достраивается (NeighborFair._grow_rivals), и флажок один;
##  * хозяин ведёт себя как внимательный игрок: забирает рыбки из копилки, пока она не полна, и
##    подвозит в сундук товар края и уголь; в постройки не вмешивается;
##  * строки «ДВОР …» — замер: очки за смену у игрока и соседей, вражды, раунды, флажки, тренировки.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const SHIFTS_DEFAULT: int = 16
const PAIL_KEEP: int = 14          ## столько рыбок хозяин оставляет в копилке на зарплаты
const STOCK: int = 30              ## столько товара края хозяин держит в сундуке
const COAL: int = 4

var _uid: int = 0
var _lot: Vector2i = Vector2i.ZERO
var _box: Chest = null
var _fruit: int = 0
var _mine: Array = []
var _feed: bool = false
var _wait: int = 0
var _hunt: bool = false
var _scheme: bool = false
var _ember: Ember = null


func run() -> void:
	player.invuln = 1.0e9
	Game.rivalry_pilot = false
	_uid = WormPets.uid_of(player)
	_fruit = Biomes.local_item(World.biome, IDs.I.APPLE)
	var yard: String = "pond_stall"
	var rival: int = Fair.ANGLER
	var shifts: int = SHIFTS_DEFAULT
	var guard: bool = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--yard"):
			guard = false
		if arg.begins_with("--yard="):
			yard = arg.trim_prefix("--yard=")
		elif arg == "--yard-rival=iriska":
			rival = Fair.MERCHANT
		elif arg == "--yard-feed":
			_feed = true
		elif arg.begins_with("--yard-wait="):
			_wait = clampi(int(arg.trim_prefix("--yard-wait=")), 0, 8)
		elif arg == "--yard-hunt":
			_hunt = true
		elif arg == "--yard-scheme":
			_scheme = true
		elif arg.begins_with("--yard-shifts="):
			shifts = clampi(int(arg.trim_prefix("--yard-shifts=")), 4, 64)
	if guard:
		yard = "pond"
		_feed = true
		_hunt = true
	ok("двор из списка: pond, pond_stall или full", yard in ["pond", "pond_stall", "full"], yard)
	if not Game.fair.command(player, Fair.Act.JOIN)["ok"]:
		ok("для соседей нашлось место", false)
		finish()
		return
	_lot = _build(yard)
	ok("двор игрока построен рядом с соседями", _lot != Vector2i.ZERO, str(_lot))
	if _lot == Vector2i.ZERO:
		finish()
		return
	player.global_position = World.cell_to_world(_lot + Vector2i(0, -1))

	var own: int = Game.fair.view(player)["id"]
	var mine_total: int = 0
	var totals: Array = [0, 0]
	var lanes: Array = [0, 0, 0, 0]
	var feuds: Dictionary = {"all": 0, "won": 0, "lost": 0, "draw": 0, "drill": 0, "rounds_won": 0, "rounds_lost": 0}
	var was_phase: int = Fair.Phase.FREE
	var drill_now: bool = false
	var call_from: int = _wait
	_dawn()
	for shift in shifts:
		var view: Dictionary = Game.fair.view(player)
		if int(view["phase"]) == Fair.Phase.FREE and shift >= call_from:
			# Вызвал и сразу подтвердил: сосед согласен всегда.
			Game.fair.command(player, Fair.Act.INVITE, rival)
			Game.fair.command(player, Fair.Act.ACCEPT, rival)
			drill_now = bool(Game.fair.view(player).get("drill", false))
		elif int(view["phase"]) == Fair.Phase.OFFER:
			Game.fair.command(player, Fair.Act.ACCEPT, int(view["target"]))
		was_phase = int(Game.fair.view(player)["phase"])
		_owner_chores()
		_work_day()
		var cash: Array = _book(own)["cash"]
		for lane in 4:
			lanes[lane] += int(cash[lane])
		_dawn()
		view = Game.fair.view(player)
		var rows: Array = view["rows"]
		mine_total += int(view["history"].back())
		totals[0] += int(rows[0]["history"].back())
		totals[1] += int(rows[1]["history"].back())
		if was_phase == Fair.Phase.PLAY and int(view["phase"]) == Fair.Phase.FREE:
			feuds["all"] += 1
			feuds["rounds_won"] += int(view["wins"])
			feuds["rounds_lost"] += int(view["losses"])
			if drill_now:
				feuds["drill"] += 1
			match int(view["result"]):
				Fair.Result.WON:
					feuds["won"] += 1
				Fair.Result.LOST:
					feuds["lost"] += 1
					if _hunt:
						call_from = shift + 2   # следующий вызов на смену позже: раунды лягут на другие дни
				_:
					feuds["draw"] += 1
		print("ДВОР смена %d · выручка %s · игрок %d · Снежок %d · Ириска %d · фаза %d победы %d–%d · флажков %d / %d / %d · рост Снежка %d, Ириски %d" % [
				shift + 1, str(cash), int(view["history"].back()), int(rows[0]["history"].back()), int(rows[1]["history"].back()),
				int(view["phase"]), int(view["wins"]), int(view["losses"]), int(view["flags"]),
				int(_book(Fair.ANGLER)["flags"]), int(_book(Fair.MERCHANT)["flags"]),
				Game.fair.sites.fisher_level(), Game.fair.sites.shop_level()])

	var flags_mine: int = Game.fair.view(player)["flags"]
	var flags_rival: int = _book(rival)["flags"]
	print("ДВОР %s%s%s%s против %s · сид %d · смен %d · за смену: игрок %.1f, Снежок %.1f, Ириска %.1f · выручка игрока пруд %d прилавок %d почта %d зарплаты %d" % [
			yard, " со схемой" if _scheme else "", " с кормом" if _feed else "", ", охота за удачным днём" if _hunt else "",
			"Снежка" if rival == Fair.ANGLER else "Ириски", World.world_seed, shifts,
			float(mine_total) / shifts, float(totals[0]) / shifts, float(totals[1]) / shifts,
			lanes[0], lanes[1], lanes[2], lanes[3]])
	print("ДВОР враждей %d: побед %d, поражений %d, ничьих %d, из них тренировок %d · раунды %d–%d · флажков игроку %d, сопернику %d" % [
			feuds["all"], feuds["won"], feuds["lost"], feuds["draw"], feuds["drill"], feuds["rounds_won"],
			feuds["rounds_lost"], flags_mine, flags_rival])
	ok("двор работает: рыбак ловит, зарплаты платятся", lanes[0] > shifts and lanes[3] >= shifts, str(lanes))
	if yard != "pond":
		ok("продавец торгует", lanes[1] > 0, str(lanes))
	ok("за %d смен сыграно не меньше трёх враждей" % shifts, feuds["all"] >= 3 or shifts < SHIFTS_DEFAULT, str(feuds))
	ok("флажки совпадают с итогами: побед без тренировок — столько же флажков", flags_mine <= feuds["won"]
			and flags_rival <= feuds["lost"], "%d и %d" % [flags_mine, flags_rival])
	if guard:
		var mine_rate: float = float(mine_total) / shifts
		var snow_rate: float = float(totals[0]) / shifts
		ok("двор с одним рыбаком и кормом не сильнее Снежка", mine_rate <= snow_rate, "%.1f против %.1f" % [mine_rate, snow_rate])
		ok("выбором дня вызова он берёт не больше одного флажка: проиграв вражду, Снежок достраивается",
				flags_mine <= 1 and (flags_mine == 0 or Game.fair.sites.pond_deep()), "флажков %d" % flags_mine)
		ok("и Снежку есть что выигрывать", feuds["lost"] >= 1, str(feuds))
	# Строки о росте и вражде не оставляем следующим сценариям.
	UI.hud.clear_notes()
	Workers.local_crew = []
	Game.fair.depart(player)
	player.invuln = 0.0
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func _book(id: int) -> Dictionary:
	return Game.fair._yards[id]


## Дела хозяина перед сменой: рыбки из копилки и товар в сундук; с --yard-feed — ещё корм пруду.
func _owner_chores() -> void:
	if _feed and not _mine.is_empty() and _mine[0] is WorkRod:
		var water: Dictionary = (_mine[0] as WorkRod).body()
		if not water.is_empty() and Fishery.count(water) < int(water["cap"]) * 3 / 4 and float(water["fed"]) <= 0.0:
			water["fed"] = Balance.POND_FEED_TIME
	if _ember != null and _ember.coal <= 0:
		_ember.add_coal(4)
	var pail = World.machines.get(_lot)
	if pail is FishPail and pail.fish > PAIL_KEEP:
		pail.take(pail.fish - PAIL_KEEP)
	if _box != null:
		var have: int = Stall.chest_count(_box, _fruit)
		if have < STOCK:
			Workplace.stow(_box, _fruit, STOCK - have)
		if Stall.chest_count(_box, IDs.I.COAL) < COAL:
			Workplace.stow(_box, IDs.I.COAL, COAL)


## Одна смена с шагом в секунду: постройки двора игрока и соседей, какими они стали к этой смене.
func _work_day() -> void:
	var machines: Array = _mine.duplicate()
	var seen: Dictionary = {}
	var light: bool = _scheme
	var toy: ClockworkConsole = null
	for m in World.machines.values():
		if seen.has(m) or not is_instance_valid(m):
			continue
		seen[m] = true
		# Световая схема выросшего Снежка: датчик и огонёк, лучи — раз в секунду прогона.
		if (m is BeamSensor or m is Ember) and Fair.Sites.bot_id(m.placed_by) != 0:
			machines.append(m)
			light = true
		# Пекарня Ириски: котика и мигалку ведут такты логики.
		if m is ClockworkConsole and Fair.Sites.bot_id(m.placed_by) != 0:
			toy = m
		if m is Oven and Fair.Sites.bot_id(m.placed_by) != 0:
			machines.append(m)
		if not "owner_uid" in m:
			continue
		if Fair.Sites.bot_id(int(m.owner_uid)) != 0 and (m is WorkRod or m is Stall or m is WorkBasket or m is MailPad):
			machines.append(m)
	for second in roundi(Game.cycle_seconds()):
		Game.time_of_day = Game.play_phase(float(second) / WorldPack.day_length())
		Game.game_time += 1.0
		Game._tick_flora(1.0)
		Fishery.tick(Balance.DAY_LENGTH / Balance.PLAY_CYCLE)
		for m in machines:
			m._process(1.0)
			if m is Stall:
				m.seller._process(1.0)
		if toy != null:
			for k in Balance.LOGIC_HZ:
				World.beams.clock(Game.game_time - 1.0 + float(k + 1) / float(Balance.LOGIC_HZ))
				if World.beams.dirty:
					World.beams.rebuild()
				toy._process(1.0 / float(Balance.LOGIC_HZ))
		elif light:
			World.beams.rebuild()


## Двор игрока на настиле рядом с соседями: копилка, пруд с удочкой и рыбаком; для pond_stall и full —
## сундук с товаром края и прилавок с продавцом; для full — почтовая площадка.
func _build(yard: String) -> Vector2i:
	var sites = Game.fair.sites
	var lake: Vector2i = sites.lots[Fair.ANGLER]
	var market: Vector2i = sites.lots[Fair.MERCHANT]
	var lot: Vector2i = Vector2i.ZERO
	for pair in [[-1, lake], [1, market], [-1, market], [1, lake]]:
		var spot: Vector2i = sites._find(int(pair[0]), pair[1])
		if spot != Vector2i.ZERO and absi(spot.x - lake.x) >= Fair.Sites.MARGIN * 2 \
				and absi(spot.x - market.x) >= Fair.Sites.MARGIN * 2:
			lot = spot
			break
	if lot == Vector2i.ZERO:
		return lot
	Fair.Sites._deck(lot)
	var pail = _place("Pail", lot)
	if pail == null:
		return Vector2i.ZERO
	pail.put(12)
	player.global_position = World.cell_to_world(lot + Vector2i(0, -1))
	var floor_row: int = 5 if _scheme else 4
	for dx in range(3, 13):
		for dy in range(1, floor_row + 1):
			var c := lot + Vector2i(dx, dy)
			if dx == 3 or dx == 12 or dy == floor_row:
				World.set_tile(c.x, c.y, IDs.T.PLANKS)
			else:
				if dy == 1:
					World.set_tile(c.x, c.y, IDs.T.AIR)
				World.set_fluid(c, World.FLUID_MAX)
	var water: Dictionary = Fishery.body_at(lot + Fair.Sites.POND)
	Fishery.add(water, 8)
	Fishery.claim(water, _uid)
	var rod = _place("Rod", lot + Fair.Sites.ROD)
	if rod == null:
		return Vector2i.ZERO
	_mine.append(rod)
	Game.ninjas_freed += 1
	Workers.hire(player, World.cell_to_world(lot + Fair.Sites.ROD))
	if _scheme and not _copy_scheme(lot):
		return Vector2i.ZERO
	if yard in ["pond_stall", "full"]:
		_box = _place("Chest", lot + Fair.Sites.STORE)
		var stall = _place("Stall", lot + Fair.Sites.SHOP)
		if _box == null or stall == null:
			return Vector2i.ZERO
		Workplace.stow(_box, _fruit, STOCK)
		Workplace.stow(_box, IDs.I.COAL, COAL)
		stall.seller.follow_stall()
		stall.seller.hire(player, Workers.free_name(player, 7))
		_mine.append(stall)
	if yard == "full":
		var pad = _place("Mail", lot + Fair.Sites.PAD)
		if pad == null:
			return Vector2i.ZERO
		_mine.append(pad)
	return lot


## Схема «Пруд дышит» у себя — те же клетки, что у Снежка: он показывает, игрок повторяет.
func _copy_scheme(lot: Vector2i) -> bool:
	var step: Vector2i = lot + Fair.Sites.FISHER_STEP
	World.set_tile(step.x, step.y, IDs.T.PLANKS)
	_ember = _place("Ember", lot + Fair.Sites.FISHER_EMBER)
	var sensor = _place("Sensor", lot + Fair.Sites.FISHER_SENSOR)
	var rod = _place("Rod", lot + Fair.Sites.FISHER_ROD2)
	if _ember == null or sensor == null or rod == null:
		return false
	_ember.dir = 0
	_ember.add_coal(4)
	sensor.dir = BeamSensor.MODE_LOW
	_mine.append_array([_ember, sensor, rod])
	Game.ninjas_freed += 1
	Workers.hire(player, World.cell_to_world(lot + Fair.Sites.FISHER_ROD2))
	return true


func _place(kind: String, cell: Vector2i):
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	if not MachineBase.place_machine(kind, cell):
		return null
	var m = World.machines[cell]
	m.placed_by = _uid
	if "owner_uid" in m:
		m.owner_uid = _uid
	if "owner_nick" in m:
		m.owner_nick = String(player.nick)
	return m
