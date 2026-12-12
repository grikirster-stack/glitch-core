extends ScenarioBase
## Цветок света растёт и без хозяина (docs/light-flower.md, ADR-018 § 4.4, этап Ц1б; отдых мира —
## docs/come-back.md).
##  * угля в горелке на часть цветка: росток вырос ровно на то, что сгорело, горелка пуста,
##    росток ждёт луч и не вянет, карточка зовёт подложить топлива; пауза перед выходом обещала
##    рост, а теперь просит посветить на росток; пять минут отсутствия ничего не меняют;
##  * угля вдоволь (топка и сундук вплотную): цветок раскрылся, сгорело ровно на недостающий
##    рост, остальное лежит; карточка зовёт сорвать лепестки; второй цветок без хозяина не
##    растёт — второй отдых ничего не меняет; сорвали лепестки — растёт заново; горелка, что
##    светит мимо, на бумаге не горит;
##  * коллектор светит в росток — без хозяина росток не растёт (солнца на бумаге нет): ни один,
##    ни вместе с горелкой, и горелка зря не жжёт; мир записан ночью — светит одна горелка, и
##    росток растёт;
##  * уголь и медная руда в смеситель — жёлтый луч; руда кончилась раньше — дальше красный:
##    рост и доли цвета сошлись с временем горения; отдых короче запаса топлива — росток
##    растёт и дальше, карточка говорит «подросли» и никуда не зовёт;
##  * червь носит уголь в ящик запроса у горелки — она берёт его и без хозяина: три лакомства —
##    три рейса, весь уголь стал светом;
##  * настоящий файл: сохранились, загрузились через два часа — первый цветок мира раскрылся.

const SLOT: String = "selftest_away_light"
## Ряд стенда в небе: над ним пусто, под ним — полка травы.
const ROW: int = 30
const HOUR: int = 3600

var _x0: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_day()
	_x0 = World.W / 2 + 40
	_stand()
	await wait(0.2)
	_partial()
	_plenty()
	_sun()
	_mixed()
	_worm()
	_real_file()
	_clear_stand()
	Away.now_override = -1
	_day()
	player.invuln = 0.0
	finish()


# ------------------------------------------------------------------ СТЕНД

## Полка травы в небе: на ней стоит герой, на ней растут ростки.
func _stand() -> void:
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))
	for x in range(_x0 - 6, _x0 + 47):
		World.set_tile(x, ROW + 1, IDs.T.GRASS)
		World.set_tile(x, ROW + 2, IDs.T.DIRT)
	stand_at_cell(Vector2i(_x0, ROW))


## Снять всё со стенда: постройки пустые, из них ничего не падает.
func _clear_rig() -> void:
	for c in World.machines.keys():
		var cell: Vector2i = c
		if cell.x < _x0 - 6 or cell.x > _x0 + 46 or cell.y < ROW - 14 or cell.y > ROW + 3:
			continue
		var m = World.machines[c]
		if m is WormBurrow:
			(m as WormBurrow).clear()
		remove_machine(cell)
	_flush()


func _clear_stand() -> void:
	_clear_rig()
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))


func _day() -> void:
	Game.time_of_day = 0.30


func _flush() -> void:
	World.beams.note_machines()
	World.beams.rebuild()


func _put(kind: String, dx: int, d: int = 0, dy: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_x0 + dx, ROW + dy), d)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Сколько секунд света в горелке и сундуке вплотную: то, что горит, топка и запас.
func _fuel_sec(burner: Burner, store: Chest = null) -> float:
	var sec: float = burner.burn_left
	for e in burner.fuel:
		sec += float(Balance.FUEL[int(e[0])]) * float(int(e[1]))
	if store != null:
		for id in Balance.FUEL:
			sec += float(Balance.FUEL[id]) * float(chest_count(store, int(id)))
	return sec


## Уйти на secs секунд и вернуться. Возвращает строки итога одной строкой.
func _away(secs: int = HOUR) -> String:
	var stamp: int = 1_800_000_000
	Away.now_override = stamp + secs
	UI.hud.clear_notes()
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	return said


func _light() -> Dictionary:
	return Away.got.get("light", {})


# ------------------------------------------------------------------ УГЛЯ НА ЧАСТЬ ЦВЕТКА

func _partial() -> void:
	Game.light_blooms = 1   # первый цветок мира уже был: срок обычный
	var need: float = LightBud.seconds_for(Beams.R)
	var burner: Burner = _put("Burner", 2) as Burner
	var bud: LightBud = _put("LightBud", 5) as LightBud
	burner.add_fuel(IDs.I.COAL, 10)
	_flush()
	ok("красный луч горелки лёг на росток, и Beams знает, чья это горелка", bud.lit == Beams.R
			and World.beams.sources_of(bud.cell) == [burner] and AwayLight.feeders(bud) == [burner],
			"луч %d, источников %d" % [bud.lit, World.beams.sources_of(bud.cell).size()])
	var line: String = Away.preview()
	ok("пауза перед выходом обещает: ростки подрастут, пока в горелке есть топливо",
			line.contains("подрастут ростки света, пока в горелке есть топливо") and AwayLight.promised() == 1, "«%s»" % line)
	var fuel0: float = _fuel_sec(burner)
	# Пять минут — не уход.
	_away(300)
	ok("пять минут отсутствия ничего не меняют", Away.got.is_empty() and bud.grow == 0.0
			and is_equal_approx(_fuel_sec(burner), fuel0), "рост %.4f, топлива %.1f с" % [bud.grow, _fuel_sec(burner)])
	var said: String = _away()
	var light: Dictionary = _light()
	var want: float = fuel0 / need
	ok("десять угольков — 220 секунд красного луча: росток вырос ровно на них", is_equal_approx(fuel0, 220.0)
			and absf(bud.grow - want) < 0.0005 and absf(float(light.get("grown_sec", 0.0)) - fuel0) < 0.05
			and absf(float(light.get("burnt_sec", 0.0)) - fuel0) < 0.05,
			"рост %.4f, ждали %.4f; рос %.1f с, горело %.1f с" % [bud.grow, want, float(light.get("grown_sec", 0.0)),
			float(light.get("burnt_sec", 0.0))])
	ok("горелка догорела и пуста; росток ждёт луч и не вянет", not burner.burning() and burner.fuel_units() == 0
			and burner.burn_left == 0.0 and bud.lit == 0 and bud.dark() and bud.bloom == 0,
			"горит %s, в топке %d, луч %d" % [burner.burning(), burner.fuel_units(), bud.lit])
	ok("карточка зовёт подложить топлива — без упрёков", said.contains("Росток света ждёт луч: в горелке кончилось топливо.")
			and int(light.get("starved", 0)) == 1 and int(light.get("opened", 0)) == 0
			and not said.contains("Раскрылось") and not said.contains("подросли"), said)
	ok("на доске хозяйства росток зовёт «темно»; на бумаге он молчал", String(bud.board_row()["why"]) == LightBud.WHY_DARK
			and not Game.on_paper and not note_has("Росток"))
	ok("пауза роста больше не обещает — и просит посветить на росток горелкой", not Away.preview().contains("ростки света")
			and AwayLight.promised() == 0
			and Away.preview().contains("Росток света в темноте: посвети на него горелкой — и он будет расти без тебя."),
			"«%s»" % Away.preview())
	_clear_rig()


# ------------------------------------------------------------------ УГЛЯ ВДОВОЛЬ

func _plenty() -> void:
	Game.light_blooms = 1
	var need: float = LightBud.seconds_for(Beams.R)
	var chest: Chest = _put("Chest", 9) as Chest
	var burner: Burner = _put("Burner", 10) as Burner
	var bud: LightBud = _put("LightBud", 13) as LightBud
	# Горелка, что светит мимо ростка — в небо: без хозяина она не горит.
	var idle: Burner = _put("Burner", 16, 3) as Burner
	burner.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	chest.receive_item(IDs.I.COAL, 30)
	idle.add_fuel(IDs.I.COAL, 3)
	# Четверть роста уже есть: росло при хозяине.
	bud.beam_receive(Beams.R)
	bud.shine(need * 0.25)
	_flush()
	var fuel0: float = _fuel_sec(burner, chest)
	var idle0: float = _fuel_sec(idle)
	var blooms0: int = Game.light_blooms
	var said: String = _away()
	var light: Dictionary = _light()
	var burned: float = fuel0 - _fuel_sec(burner, chest)
	ok("угля вдоволь — цветок раскрылся без хозяина: красный", bud.bloom == Beams.R and bud.grow == 1.0
			and int(light.get("opened", 0)) == 1 and Game.light_blooms == blooms0 + 1, "цветок %d, рост %.4f" % [bud.bloom, bud.grow])
	ok("сгорело ровно на недостающие три четверти роста — шесть минут; остальной уголь лежит",
			absf(burned - need * 0.75) < 0.05 and chest_count(chest, IDs.I.COAL) + burner.fuel_units() == 25,
			"горело %.1f с из %.1f; в сундуке %d, в топке %d, догорает %.1f с" % [burned, need * 0.75,
			chest_count(chest, IDs.I.COAL), burner.fuel_units(), burner.burn_left])
	ok("горелка, что светит мимо ростка, без хозяина не горела", is_equal_approx(_fuel_sec(idle), idle0) and idle.burning(),
			"было %.1f с, стало %.1f с" % [idle0, _fuel_sec(idle)])
	ok("карточка зовёт сорвать лепестки; цветок зовёт и на доске хозяйства", said.contains("Раскрылось цветков света: 1 — сорви лепестки.")
			and not said.contains("кончилось топливо") and String(bud.board_row()["why"]) == LightBud.WHY_OPEN, said)
	# Раскрылся — ждёт хозяина: второй отдых ничего не меняет.
	var fuel1: float = _fuel_sec(burner, chest)
	said = _away()
	ok("второй цветок без хозяина не растёт: за второй отдых уголь цел, о ростках ни слова", _light().is_empty()
			and is_equal_approx(_fuel_sec(burner, chest), fuel1) and bud.bloom == Beams.R and bud.harvests == 0
			and not said.contains("света"), "топлива %.1f → %.1f с; %s" % [fuel1, _fuel_sec(burner, chest), said])
	# Хозяин сорвал лепестки — бутон растёт заново, и снова без хозяина.
	bud._close()
	_flush()
	_away()
	ok("сорвали лепестки — без хозяина раскрылся второй цветок: ещё восемь минут угля", bud.bloom == Beams.R
			and bud.harvests == 1 and absf(fuel1 - _fuel_sec(burner, chest) - need) < 0.05,
			"цветок %d, горело %.1f с" % [bud.bloom, fuel1 - _fuel_sec(burner, chest)])
	_clear_rig()


# ------------------------------------------------------------------ СОЛНЦА НА БУМАГЕ НЕТ

func _sun() -> void:
	Game.light_blooms = 1
	_day()
	var col: Collector = _put("Collector", 18) as Collector
	var bud: LightBud = _put("LightBud", 21) as LightBud
	col._check_sky()
	_flush()
	ok("коллектор днём светит в росток белым; пауза роста не обещает и ни о чём не просит", col.emitting() and bud.lit == Beams.W
			and AwayLight.promised() == 0 and not Away.preview().contains("ростки света")
			and not Away.preview().contains("Росток света"), "луч %d; «%s»" % [bud.lit, Away.preview()])
	var said: String = _away()
	ok("под коллектором росток без хозяина не растёт: бесплатного света на весь отдых нет", bud.grow == 0.0
			and _light().is_empty() and not said.contains("света"), "рост %.4f; %s" % [bud.grow, said])
	# Горелка с другой стороны: в луче — и солнце, и уголь.
	var burner: Burner = _put("Burner", 23, 2) as Burner
	burner.add_fuel(IDs.I.COAL, 6)
	_flush()
	var fuel0: float = _fuel_sec(burner)
	ok("коллектор и горелка вместе: луч белый, светят двое", bud.lit == Beams.W and World.beams.sources_of(bud.cell).size() == 2
			and AwayLight.feeders(bud).is_empty(), "луч %d, источников %d" % [bud.lit, World.beams.sources_of(bud.cell).size()])
	said = _away()
	ok("в луч подмешано солнце — росток не растёт, и горелка уголь зря не жжёт", bud.grow == 0.0
			and is_equal_approx(_fuel_sec(burner), fuel0) and not said.contains("света"),
			"рост %.4f, топлива %.1f → %.1f с" % [bud.grow, fuel0, _fuel_sec(burner)])
	# Мир записан ночью: коллектор молчит, светит одна горелка — растёт под красным.
	Game.time_of_day = Balance.NIGHT_START + 0.02
	_flush()
	ok("ночью коллектор молчит: на ростке красный луч одной горелки", not col.emitting() and bud.lit == Beams.R
			and AwayLight.feeders(bud) == [burner], "луч %d" % bud.lit)
	_away()
	ok("мир записан ночью — росток вырос на весь уголь горелки", absf(bud.grow - fuel0 / LightBud.seconds_for(Beams.R)) < 0.0005
			and not burner.burning() and absf(Game.time_of_day - (Balance.NIGHT_START + 0.02)) < 0.0001,
			"рост %.4f, ждали %.4f" % [bud.grow, fuel0 / LightBud.seconds_for(Beams.R)])
	_day()
	_clear_rig()


# ------------------------------------------------------------------ СМЕСИТЕЛЬ: ОДНА ГОРЕЛКА КОНЧИЛАСЬ РАНЬШЕ

func _mixed() -> void:
	Game.light_blooms = 1
	var red: Burner = _put("Burner", 24) as Burner
	var green: Burner = _put("Burner", 26, 1, -2) as Burner
	var mixer: Mixer = _put("Mixer", 26) as Mixer
	var bud: LightBud = _put("LightBud", 29) as LightBud
	red.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	green.add_fuel(IDs.I.COPPER_ORE, Burner.FUEL_MAX)
	_flush()
	_flush()
	var from: Array = World.beams.sources_of(bud.cell)
	ok("уголь и медная руда в смеситель — на ростке жёлтый луч, и светят обе горелки", mixer != null and bud.lit == Beams.Y
			and from.size() == 2 and from.has(red) and from.has(green) and AwayLight.feeders(bud).size() == 2,
			"луч %d, источников %d" % [bud.lit, from.size()])
	var a: float = _fuel_sec(red)
	var b: float = _fuel_sec(green)
	_away()
	var light: Dictionary = _light()
	var want_y: float = b / LightBud.seconds_for(Beams.Y)
	var want_r: float = (a - b) / LightBud.seconds_for(Beams.R)
	ok("руда кончилась раньше: три минуты жёлтого и ещё 84 секунды красного — рост и доли цвета сошлись",
			is_equal_approx(a, 264.0) and is_equal_approx(b, 180.0) and absf(bud.share[Beams.Y] - want_y) < 0.0005
			and absf(bud.share[Beams.R] - want_r) < 0.0005 and absf(bud.grow - want_y - want_r) < 0.0005,
			"жёлтого %.4f (ждали %.4f), красного %.4f (ждали %.4f), рост %.4f" % [bud.share[Beams.Y], want_y,
			bud.share[Beams.R], want_r, bud.grow])
	ok("бутон жёлтый — под жёлтым он вырос больше; обе горелки пусты, росток ждёт луч", bud.lead() == Beams.Y
			and not red.burning() and not green.burning() and bud.lit == 0 and bud.dark()
			and absf(float(light.get("grown_sec", 0.0)) - a) < 0.05 and absf(float(light.get("burnt_sec", 0.0)) - a - b) < 0.05,
			"ведёт %d; рос %.1f с, горело %.1f с" % [bud.lead(), float(light.get("grown_sec", 0.0)), float(light.get("burnt_sec", 0.0))])
	_clear_rig()
	# Отдых короче запаса топлива: уголь (с сундуком) и кристаллы дают пурпурный луч — ему нужно
	# двенадцать минут, а хозяин вернулся через десять. Росток растёт и дальше, зова нет.
	var chest: Chest = _put("Chest", 23) as Chest
	red = _put("Burner", 24) as Burner
	var blue: Burner = _put("Burner", 26, 1, -2) as Burner
	_put("Mixer", 26)
	bud = _put("LightBud", 29) as LightBud
	red.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	chest.receive_item(IDs.I.COAL, 30)
	blue.add_fuel(IDs.I.CRYSTAL, Burner.FUEL_MAX)
	_flush()
	_flush()
	var red0: float = _fuel_sec(red, chest)
	var blue0: float = _fuel_sec(blue)
	var said: String = _away(600)
	light = _light()
	ok("отдых короче запаса топлива: росток рос под пурпурным все десять минут и растёт дальше", bud.bloom == 0
			and absf(bud.grow - 600.0 / LightBud.seconds_for(Beams.M)) < 0.0005 and bud.lit == Beams.M
			and red.burning() and blue.burning() and absf(red0 - _fuel_sec(red, chest) - 600.0) < 0.05
			and absf(blue0 - _fuel_sec(blue) - 600.0) < 0.05,
			"рост %.4f, луч %d; угля сгорело %.1f с, кристаллов %.1f с" % [bud.grow, bud.lit, red0 - _fuel_sec(red, chest),
			blue0 - _fuel_sec(blue)])
	ok("карточка говорит, что ростки подросли, — и никуда не зовёт", int(light.get("growing", 0)) == 1
			and int(light.get("starved", 0)) == 0 and int(light.get("opened", 0)) == 0
			and said.contains("Ростки света подросли под лучом.") and not said.contains("топливо"), said)
	_clear_rig()


# ------------------------------------------------------------------ ЧЕРВЬ НОСИТ УГОЛЬ

func _worm() -> void:
	Game.light_blooms = 1
	var home: WormBurrow = _put("WormBurrow", 32) as WormBurrow
	var feeder: WormFeeder = _put("WormFeeder", 33) as WormFeeder
	var box: RequestBox = _put("RequestBox", 35) as RequestBox
	var burner: Burner = _put("Burner", 36) as Burner
	var bud: LightBud = _put("LightBud", 39) as LightBud
	home.adopt(player, 0)
	for k in 3:
		feeder.receive_item(IDs.I.APPLE, 1)
	burner.add_fuel(IDs.I.COAL, 1)
	_flush()
	var load: int = WormPets.cargo_count(IDs.I.COAL, 1)
	var unit: float = float(Balance.FUEL[IDs.I.COAL])
	var fuel0: float = _fuel_sec(burner)
	ok("фармилка собрана: нора с червём, кормушка, ящик запроса на уголь вплотную к горелке, росток под лучом",
			home.has_worm and home.linked_feeder() == feeder and home.linked_box() == box and box.wanted() == IDs.I.COAL
			and bud.lit == Beams.R and feeder.stock.size() == 3, "луч %d, лакомств %d" % [bud.lit, feeder.stock.size()])
	var said: String = _away()
	var want: float = (fuel0 + 3.0 * float(load) * unit) / LightBud.seconds_for(Beams.R)
	ok("червь носит уголь в ящик у горелки — она берёт его и без хозяина: три лакомства — три рейса, весь уголь стал светом",
			home.trips == 3 and chest_count(box, IDs.I.COAL) == 0 and burner.fuel_units() == 0 and not burner.burning()
			and absf(bud.grow - want) < 0.0005, "рейсов %d, угля в ящике %d, в топке %d, рост %.4f (ждали %.4f)" % [home.trips,
			chest_count(box, IDs.I.COAL), burner.fuel_units(), bud.grow, want])
	ok("карточка: рейсы червя, он проголодался, росток ждёт луч", said.contains("сходил в рейсы: 3.")
			and said.contains("проголодался и уснул") and said.contains("Росток света ждёт луч: в горелке кончилось топливо."), said)
	_clear_rig()


# ------------------------------------------------------------------ НАСТОЯЩИЙ ФАЙЛ

func _real_file() -> void:
	Game.light_blooms = 0   # первого цветка мира ещё не было: он вдвое быстрее
	var burner_cell: Vector2i = Vector2i(_x0 + 2, ROW)
	var bud_cell: Vector2i = Vector2i(_x0 + 5, ROW)
	var burner: Burner = _put("Burner", 2) as Burner
	_put("LightBud", 5)
	burner.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	_flush()
	var fuel0: float = _fuel_sec(burner)
	var slot0: String = Save.slot
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	var stamp: int = Away.stamp_of(Save.path_for(SLOT))
	Away.now_override = stamp + 7200
	UI.hud.clear_notes()
	var loaded: bool = Save.load_game(SLOT)
	var said: String = ""
	for row in Away.welcome(stamp):
		said += String(row[0]) + " | "
	var bud: LightBud = World.machines.get(bud_cell) as LightBud
	var lit: Burner = World.machines.get(burner_cell) as Burner
	var burned: float = fuel0 - (_fuel_sec(lit) if lit != null else 0.0)
	ok("сохранились, загрузились через два часа: первый цветок мира раскрылся за четыре минуты угля", saved and loaded
			and bud != null and lit != null and bud.bloom == Beams.R and Game.light_blooms == 1
			and absf(burned - LightBud.seconds_for(Beams.R) / Balance.LIGHT_BUD_FIRST_K) < 0.05
			and said.contains("Раскрылось цветков света: 1"),
			"цветок %d, горело %.1f с; %s" % [bud.bloom if bud != null else -1, burned, said])
	Save.remove(SLOT)
	Save.slot = slot0
