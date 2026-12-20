extends ScenarioBase
## Наряд работникам (docs/adr/0010-atelier.md, А4, § 7в; #1350): хозяин выбирает в ателье, какой из
## своих нарядов вышит на фартуках его работников.
##  * в профиле: по умолчанию — никакой; выбор только среди открытых нарядов; по кругу «нет → 1 →
##    … → нет»; старый профиль с выбором больше открытых — никакой;
##  * рисунок работникам — клетки выбранного наряда (носимого или другого), никакого — пусто;
##  * вышивка по форме фартука: нагрудник и полотнище, кайма и пояс — цвета фартука; котик
##    повернулся — клетки считаются от зеркала, на экране вышивка внутри фартука;
##  * работник героя носит наряд героя, ничей и чужой (в одиночной игре чужих нет) — простой
##    фартук; метка хозяина для сети та же, что у построек;
##  * работник у корзины героя рисуется с вышивкой, ничего не ломая; котик-ниндзя, которого герой
##    расколдовал, по дороге к этой корзине уже в наряде хозяйства (раньше — в простом фартуке);
##  * флаг хозяйства: над копилкой героя на древке — тот же наряд; у ничьей копилки флага нет;
##    наряд убрали — флаг снят за секунду; полотнище правее копилки и выше её ушек.

const TMP: String = "user://crew_outfit_scn.cfg"

var _path: String = ""


func run() -> void:
	_path = TestEnv.file(TMP)
	DirAccess.remove_absolute(_path)
	_profile()
	_clip()
	_owner()
	await _worker()
	await _flag()
	Workers.local_crew = []
	DirAccess.remove_absolute(_path)
	finish()


func _heart() -> PackedByteArray:
	return Atelier.guide_cells(0)


func _star() -> PackedByteArray:
	return Atelier.guide_cells(1)


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	ok("по умолчанию работники в простых фартуках", Atelier.crew(_path) == 0 and Atelier.used(Atelier.crew_cells(_path)) == 0)
	Atelier.write(_heart(), _path)
	Atelier.set_crew(3, _path)
	ok("наряд один — выбрать можно только его: третий не выбирается", Atelier.crew(_path) == 1
			and Atelier.crew_cells(_path) == _heart(), "выбор %d" % Atelier.crew(_path))
	ok("по кругу: при одном наряде «нет → 1 → нет», при трёх «нет → 1 → 2 → 3 → нет»",
			Atelier.next_crew(0, 1) == 1 and Atelier.next_crew(1, 1) == 0 and Atelier.next_crew(2, 3) == 3
			and Atelier.next_crew(3, 3) == 0)
	# Второй наряд — звезда; носится первый (сердечко), работникам — второй.
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path)
	cfg.set_value(Atelier.SECTION, "outfits", 2)
	cfg.set_value(Atelier.SECTION, "outfit", 0)
	cfg.set_value(Atelier.SECTION, "wardrobe", [Atelier.encode(_heart()), Atelier.encode(_star())])
	Profile.store(cfg, _path)
	Atelier.set_crew(2, _path)
	ok("работникам — второй наряд, на котике — первый: рисунки разные",
			Atelier.crew(_path) == 2 and Atelier.crew_cells(_path) == _star() and Atelier.read(_path) == _heart())
	Atelier.set_crew(0, _path)
	ok("«нет» — фартуки снова простые", Atelier.crew(_path) == 0 and Atelier.used(Atelier.crew_cells(_path)) == 0)
	# Старый профиль: выбран второй наряд, а открыт один (так не бывает, но файл мог быть правлен руками).
	Profile.fetch(cfg, _path)
	cfg.set_value(Atelier.SECTION, "crew", 2)
	cfg.set_value(Atelier.SECTION, "outfits", 1)
	Profile.store(cfg, _path)
	ok("выбор больше открытых нарядов — никакой, а не чужой рисунок", Atelier.crew(_path) == 0
			and Atelier.used(Atelier.crew_cells(_path)) == 0)


# ------------------------------------------------------------------ ПО ФОРМЕ ФАРТУКА

func _clip() -> void:
	var lay: Dictionary = Avatar.layout(Workers.look(), 1, 0.0, 0.0, 0.0, false, false)
	var torso: Rect2 = lay["torso"]
	var by: float = torso.position.y
	var full: PackedByteArray = Atelier.blank()
	for i in Atelier.CELLS:
		full[i] = 4
	var runs: Array = Atelier.runs(full)
	var rects: Array = Avatar.apron_rects(1, by)
	var cells: int = 0
	var inside: bool = true
	for clip in rects:
		for piece in Atelier.clip_runs(torso, 1, runs, clip):
			cells += int(piece[2])
			var r: Rect2 = Atelier.run_rect(torso, 1, piece)
			inside = inside and (clip as Rect2).grow(0.01).encloses(r)
	ok("вышивка по форме фартука: нагрудник 5 × 2 и полотнище 7 × 4 из холста 8 × 7 — 38 клеток, все внутри фартука",
			rects.size() == 2 and cells == 38 and inside, "клеток %d" % cells)
	# Повернулся влево: на экране внутри фартука, номера клеток — от зеркала.
	var lay_l: Dictionary = Avatar.layout(Workers.look(), -1, 0.0, 0.0, 0.0, false, false)
	var torso_l: Rect2 = lay_l["torso"]
	var one: PackedByteArray = Atelier.blank()
	one[3 * Atelier.W + 1] = 4   # ряд 3, второй столбец — левый край полотнища
	var left_ok: bool = true
	var left_cells: int = 0
	for clip in Avatar.apron_rects(-1, torso_l.position.y):
		for piece in Atelier.clip_runs(torso_l, -1, Atelier.runs(one), clip):
			left_cells += int(piece[2])
			left_ok = left_ok and int(piece[0]) == 1 and (clip as Rect2).grow(0.01).encloses(Atelier.run_rect(torso_l, -1, piece))
	ok("котик смотрит влево — клетка (1, 3) та же и внутри фартука", left_ok and left_cells == 1, "клеток %d" % left_cells)
	var corner: PackedByteArray = Atelier.blank()
	corner[0] = 4   # левый верхний угол холста — за краем фартука
	var hidden: int = 0
	for clip in rects:
		hidden += Atelier.clip_runs(torso, 1, Atelier.runs(corner), clip).size()
	ok("клетка за краем фартука не вышивается поверх каймы", hidden == 0)


# ------------------------------------------------------------------ ЧЕЙ РАБОТНИК

func _owner() -> void:
	Workers.local_crew = Atelier.runs(_star())
	ok("одиночная игра: работник героя носит наряд героя, ничейный — простой фартук",
			Workers.crew_of({"owner_uid": 0}) == Workers.local_crew and not Workers.local_crew.is_empty()
			and Workers.crew_of({"owner_uid": -1}).is_empty() and Workers.crew_of(null).is_empty())
	var same: bool = true
	for uid in [0, 1, 77, 123456789012, -5]:
		same = same and Net.owner_tag(uid) == Chest.owner_tag(uid)
	ok("метка хозяина для списка игроков — та же, что постройки шлют в сети", same)


# ------------------------------------------------------------------ РАБОТНИК У КОРЗИНЫ

func _worker() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var base: int = stand_in_corridor(1)
	var cell: Vector2i = Vector2i(World.beacon_cell.x + 4, base - 1)
	var place: Workplace = put_machine("Basket", cell, 0) as Workplace
	if place == null:
		ok("корзина встала", false)
		return
	place.stamp(player)
	place.worker = 1
	place.state = Workplace.St.IDLE
	place.queue_redraw()
	await wait(0.3)
	ok("работник у корзины героя — с вышивкой наряда героя", place.owner_uid == WormPets.uid_of(player)
			and Workers.crew_of(place) == Workers.local_crew and not Workers.crew_of(place).is_empty())
	# Котик-ниндзя, которого герой расколдовал, идёт к свободной корзине — уже в наряде.
	place.worker = 0
	var ninja: NinjaCat = NinjaCat.create(World.cell_to_world(Vector2i(cell.x + 3, cell.y)), 5)
	World.add_world_node(ninja)
	ninja._free_cat(player)
	ok("расколдованный котик-ниндзя по дороге к корзине уже в наряде хозяйства", ninja.hired >= 0
			and place.worker > 0 and not ninja._hire_crew.is_empty() and ninja._hire_crew == Workers.crew_of(place),
			"нанят %d, вышивка %d полосок" % [ninja.hired, ninja._hire_crew.size()])
	await wait(0.2)
	if is_instance_valid(ninja):
		ninja.queue_free()
	place.worker = 1
	Workers.local_crew = []
	place.queue_redraw()
	await wait(0.2)
	ok("наряда нет — фартук простой, работник на месте", Workers.crew_of(place).is_empty() and place.worker == 1)
	remove_machine(cell)
	player.invuln = 0.0


# ------------------------------------------------------------------ ФЛАГ ХОЗЯЙСТВА

func _flag() -> void:
	Workers.local_crew = Atelier.runs(_heart())
	var base: int = stand_in_corridor(1)
	var c: Vector2i = Vector2i(World.beacon_cell.x + 6, base - 1)
	var pail: FishPail = put_machine("Pail", c, 0) as FishPail
	var stray: FishPail = put_machine("Pail", c + Vector2i(3, 0), 0) as FishPail
	if pail == null or stray == null:
		ok("копилки встали", false)
		return
	pail.stamp(player)
	await wait(FishPail.FLAG_CHECK + 0.3)
	ok("над копилкой героя — флаг с нарядом хозяйства; у ничьей копилки флага нет",
			pail.flag_runs() == Workers.local_crew and pail._flag_runs == Workers.local_crew and not pail._flag_runs.is_empty()
			and stray.owner_uid < 0 and stray._flag_runs.is_empty())
	ok("полотнище 8 × 7 — правее копилки (её тело до 6 px) и выше кончиков ушек (−7 px)",
			FishPail.FLAG_AT.x > 6.0 and FishPail.FLAG_AT.y + float(Atelier.H) < -7.0)
	Workers.local_crew = []
	await wait(FishPail.FLAG_CHECK + 0.3)
	ok("наряд хозяйства убрали — флаг снят", pail._flag_runs.is_empty() and pail.flag_runs().is_empty())
	remove_machine(c)
	remove_machine(c + Vector2i(3, 0))
