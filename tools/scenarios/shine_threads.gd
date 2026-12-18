extends ScenarioBase
## Блестящие нитки за рыбки (docs/adr/0010-atelier.md, А3б, § 7б; #1340).
##  * пять ниток, у каждой три цвета палитры: все пятнадцать цветов разобраны ровно по разу; у
##    ластика нитки нет; маска — пять бит, чужие биты отбрасываются;
##  * цена растёт с числом купленных, в любом порядке: 50, 75, 100, 125, 150 — все пять 500;
##  * покупка: без рыбок — сказано, сколько нужно, кошелёк и маска целы; с рыбками — нитка в
##    профиле, рыбки списаны; та же нитка второй раз не продаётся; шестой нет;
##  * полоски рисунка несут нитку: у цветов купленной — её номер, у остальных 0; полосок столько
##    же, сколько без ниток; нитки света и блестящие друг другу не мешают;
##  * блеск: пайетки — соседние клетки светлее и темнее; блик пробегает рисунок наискосок и
##    отдыхает; искорки вспыхивают вразнобой — у каждой клетки раз за круг, разом — немногие;
##    цвет блика у нитки свой; ночью блестящая клетка не светится;
##  * герой: рисунок надевают с блестящими нитками — блестит только их цвет; рисунка нет — и
##    блестеть нечему; двойник носит рисунок вместе с блеском;
##  * слова: подпись под кнопкой, подсказка, вопрос, «уже твоя», «твоя!» и совет вышить.

const TMP: String = "user://shine_threads_scn.cfg"
const GOLD: int = 1
const SILVER: int = 2
const RUBY: int = 3

var _path: String = ""


func run() -> void:
	_path = TestEnv.file(TMP)
	DirAccess.remove_absolute(_path)
	_data()
	_prices()
	_buy()
	_runs()
	_sparkle()
	await _hero()
	_words()
	DirAccess.remove_absolute(_path)
	finish()


## Сердечко: красное (4) с белым бликом (1).
func _heart() -> PackedByteArray:
	var cells: PackedByteArray = Atelier.blank()
	var rows: Array = [".XX..XX.", "XWXXXXXX", "XXXXXXXX", ".XXXXXX.", "..XXXX..", "...XX...", "........"]
	for y in rows.size():
		for x in Atelier.W:
			var ch: String = String(rows[y])[x]
			cells[y * Atelier.W + x] = 4 if ch == "X" else (1 if ch == "W" else 0)
	return cells


## Блестящая нитка полосок цвета color: −1 — таких полосок нет, −2 — у полосок разная.
func _shine_in(runs: Array, color: int) -> int:
	var seen: int = -1
	for run in runs:
		if int(run[3]) != color:
			continue
		if seen == -1:
			seen = int(run[5])
		elif seen != int(run[5]):
			return -2
	return seen


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var owners: Dictionary = {}
	var doubles: int = 0
	var threes: bool = true
	for kind in range(1, Atelier.SHINE_KINDS + 1):
		threes = threes and (Atelier.SHINE_COLORS[kind] as Array).size() == 3
		for c in Atelier.SHINE_COLORS[kind]:
			if owners.has(int(c)):
				doubles += 1
			owners[int(c)] = kind
	ok("пять блестящих ниток по три цвета: все пятнадцать цветов палитры разобраны ровно по разу",
			Atelier.SHINE_KINDS == 5 and threes and owners.size() == Atelier.PALETTE.size() - 1 and doubles == 0
			and not owners.has(0), "цветов %d, повторов %d" % [owners.size(), doubles])
	var mapped: bool = true
	for c in range(1, Atelier.PALETTE.size()):
		mapped = mapped and Atelier.shine_of_color(c) == int(owners.get(c, -1))
	ok("у каждого цвета своя нитка: жёлтый — золотая, белый — серебряная, красный — рубиновая; у ластика нет",
			mapped and Atelier.shine_of_color(6) == GOLD and Atelier.shine_of_color(1) == SILVER
			and Atelier.shine_of_color(4) == RUBY and Atelier.shine_of_color(0) == 0 and Atelier.shine_of_color(16) == 0)
	ok("маска: бит на нитку, чужие биты отбрасываются, счёт верен",
			Atelier.shine_bit(1) == 1 and Atelier.shine_bit(5) == 16 and Atelier.shine_bit(0) == 0 and Atelier.shine_bit(6) == 0
			and Atelier.shine_clean(0xFF) == 0x1F and Atelier.shine_count(0b10101) == 3 and Atelier.shine_has(0b100, RUBY)
			and not Atelier.shine_has(0b100, GOLD))
	ok("золотая нитка — жёлтый, оранжевый и коричневый; с ней блестят ровно они",
			Atelier.shine_colors_text(GOLD) == "жёлтый, оранжевый и коричневый"
			and Atelier.shiny_colors(Atelier.shine_bit(GOLD)) == (1 << 6 | 1 << 5 | 1 << 14)
			and Atelier.shiny_colors(0x1F) == 0xFFFE and Atelier.shiny_colors(0) == 0,
			Atelier.shine_colors_text(GOLD))
	var names_ok: bool = Atelier.SHINE_NAMES.size() == Atelier.SHINE_KINDS + 1 and Atelier.SHINE_TINTS.size() == Atelier.SHINE_KINDS + 1
	ok("у каждой нитки имя и свой цвет блика: золото тёплое, серебро белое",
			names_ok and Atelier.shine_name(GOLD) == "золотая" and Atelier.shine_name(5) == "сапфировая"
			and Atelier.shine_name(0) == "" and Atelier.SHINE_TINTS[GOLD].b < Atelier.SHINE_TINTS[GOLD].r
			and Atelier.SHINE_TINTS[SILVER] == Color.WHITE)


# ------------------------------------------------------------------ ЦЕНА

func _prices() -> void:
	var ladder: Array = []
	for n in Atelier.SHINE_KINDS:
		ladder.append(Atelier.shine_price_for(n))
	ok("цена растёт с числом купленных: 50, 75, 100, 125, 150 — все пять 500 рыбок",
			ladder == [50, 75, 100, 125, 150] and Atelier.shine_price_all() == 500, str(ladder))
	ok("у нового котика блестящих ниток нет, первая — 50 рыбок",
			Atelier.read_shine(_path) == 0 and Atelier.shine_price(_path) == 50)


# ------------------------------------------------------------------ ПОКУПКА

func _buy() -> void:
	Profile.add_fish(40, _path)
	var poor: String = Atelier.buy_shine(RUBY, _path)
	ok("сорока рыбок мало: сказано, сколько нужно; кошелёк и нитки целы",
			poor == "Нужно 50 рыбок, а у тебя 40" and Profile.read_fish(_path) == 40 and Atelier.read_shine(_path) == 0, poor)
	Profile.add_fish(360, _path)
	var first: String = Atelier.buy_shine(RUBY, _path)
	ok("рубиновая — первая: за 50 рыбок, нитка в профиле", first == "" and Profile.read_fish(_path) == 350
			and Atelier.read_shine(_path) == Atelier.shine_bit(RUBY) and Atelier.shine_price(_path) == 75,
			"%s, рыбок %d" % [first, Profile.read_fish(_path)])
	var again: String = Atelier.buy_shine(RUBY, _path)
	ok("та же нитка второй раз не продаётся — рыбки целы", again == "Рубиновая нитка у тебя уже есть"
			and Profile.read_fish(_path) == 350, again)
	var gold: String = Atelier.buy_shine(GOLD, _path)
	ok("золотая — вторая: цена по счёту, а не по номеру — 75", gold == "" and Profile.read_fish(_path) == 275
			and Atelier.read_shine(_path) == (Atelier.shine_bit(RUBY) | Atelier.shine_bit(GOLD)) and Atelier.shine_price(_path) == 100)
	ok("шестой нитки нет", Atelier.buy_shine(6, _path) == "Такой блестящей нитки нет" and Atelier.buy_shine(0, _path) != ""
			and Profile.read_fish(_path) == 275)
	# Профиль: нитки рядом с рисунком и рыбками, ничего не стирают.
	Atelier.write(_heart(), _path)
	ok("нитки в профиле рядом с рисунком: рисунок и рыбки целы", Atelier.read(_path) == _heart()
			and Profile.read_fish(_path) == 275 and Atelier.read_shine(_path) == 0b101)
	# Ещё 225 рыбок: в кошельке 500, на три оставшиеся нитки уйдут 100 + 125 + 150.
	Profile.add_fish(225, _path)
	for kind in [2, 4, 5]:
		Atelier.buy_shine(kind, _path)
	ok("все пять — 500 рыбок за все; следующей цены нет", Atelier.read_shine(_path) == 0x1F
			and Profile.read_fish(_path) == 125 and Atelier.shine_price(_path) == 0,
			"рыбок %d" % Profile.read_fish(_path))


# ------------------------------------------------------------------ ПОЛОСКИ

func _runs() -> void:
	var heart: PackedByteArray = _heart()
	var plain: Array = Atelier.runs(heart)
	var ruby: Array = Atelier.runs(heart, 0, Atelier.shine_bit(RUBY))
	var silver: Array = Atelier.runs(heart, 0, Atelier.shine_bit(SILVER))
	ok("без блестящих ниток у полосок нитки нет", _shine_in(plain, 4) == 0 and _shine_in(plain, 1) == 0
			and (plain[0] as Array).size() == 6)
	ok("рубиновая: красное блестит, белое — нет; серебряная — наоборот; полосок столько же",
			_shine_in(ruby, 4) == RUBY and _shine_in(ruby, 1) == 0 and _shine_in(silver, 1) == SILVER
			and _shine_in(silver, 4) == 0 and ruby.size() == plain.size() and silver.size() == plain.size())
	var both: Array = Atelier.runs(heart, Atelier.light_bit(1), Atelier.shine_bit(RUBY))
	var lit_ok: bool = true
	for run in both:
		if int(run[3]) == 4:
			lit_ok = lit_ok and int(run[4]) == Atelier.Glow.LIT and int(run[5]) == RUBY
	ok("нитка света и блестящая вместе: красное и светится, и блестит", lit_ok and not both.is_empty())


# ------------------------------------------------------------------ БЛЕСК

func _sparkle() -> void:
	var col: Color = Atelier.PALETTE[4]
	# Миг, когда блик далеко за рисунком, а искорки у клеток (0, 0) и (1, 0) не горят.
	var rest: float = Atelier.SHINE_PERIOD * 0.95
	var calm0: bool = Atelier.shine_spark(0, 0, rest) == 0.0 and Atelier.shine_sweep(0, 0, rest) == 0.0
	var calm1: bool = Atelier.shine_spark(1, 0, rest) == 0.0 and Atelier.shine_sweep(1, 0, rest) == 0.0
	var even: Color = Atelier.shine_color(col, RUBY, 0, 0, rest)
	var odd: Color = Atelier.shine_color(col, RUBY, 1, 0, rest)
	ok("пайетки: в покое соседние клетки одного цвета — одна светлее, другая темнее",
			calm0 and calm1 and even.get_luminance() > col.get_luminance() and odd.get_luminance() < col.get_luminance())
	# Блик: найти миг, когда он на клетке (3, 3), и убедиться, что потом он ушёл дальше.
	var hit: float = -1.0
	for i in 260:
		var t: float = float(i) * Atelier.SHINE_PERIOD / 260.0
		if Atelier.shine_sweep(3, 3, t) > 0.95:
			hit = t
			break
	var later: float = hit + 0.25
	ok("блик пробегает наискосок: в свой миг клетка (3, 3) светлеет к цвету блика, чуть позже блик — дальше по диагонали",
			hit >= 0.0 and Atelier.shine_sweep(3, 3, later) < 0.5 and Atelier.shine_sweep(5, 4, later) > Atelier.shine_sweep(3, 3, later)
			and Atelier.shine_color(col, RUBY, 3, 3, hit).get_luminance() > col.lightened(Atelier.SHINE_GRAIN).get_luminance() + 0.1,
			"миг %.2f с" % hit)
	var resting: int = 0
	for i in 100:
		var t: float = float(i) * Atelier.SHINE_PERIOD / 100.0
		var any: bool = false
		for y in Atelier.H:
			for x in Atelier.W:
				any = any or Atelier.shine_sweep(x, y, t) > 0.0
		if not any:
			resting += 1
	ok("блик отдыхает: больше трети круга рисунок без блика", resting > 33, "%d из 100" % resting)
	# Искорки: у каждой клетки вспышка раз за круг, разом горят немногие.
	var circle: float = 1.0 / Atelier.SHINE_TWINKLE
	var flashed: int = 0
	var most: int = 0
	var flashes: Dictionary = {}
	for i in 200:
		var t: float = float(i) * circle / 200.0
		var now: int = 0
		for y in Atelier.H:
			for x in Atelier.W:
				if Atelier.shine_spark(x, y, t) > 0.3:
					now += 1
					flashes[Vector2i(x, y)] = true
		most = maxi(most, now)
	flashed = flashes.size()
	ok("искорки вразнобой: за круг вспыхнула каждая клетка, разом — не больше восьми из %d" % Atelier.CELLS,
			flashed == Atelier.CELLS and most <= 8 and most >= 1, "вспыхнуло %d, разом до %d" % [flashed, most])
	var gold_glint: Color = Atelier.shine_color(Atelier.PALETTE[6], GOLD, 3, 3, hit)
	var silver_glint: Color = Atelier.shine_color(Atelier.PALETTE[6], SILVER, 3, 3, hit)
	ok("у нитки свой блик: золотой теплее серебряного", gold_glint.b < silver_glint.b)


# ------------------------------------------------------------------ ГЕРОЙ

func _hero() -> void:
	player.set_chest(_heart(), 0, Atelier.shine_bit(RUBY))
	ok("рисунок надет с рубиновой ниткой: блестит красное, а не белое; свечения нет",
			player.chest_shine == Atelier.shine_bit(RUBY) and _shine_in(player._chest_runs, 4) == RUBY
			and _shine_in(player._chest_runs, 1) == 0 and player.chest_light == 0)
	var doppel: Node = spawn_phantom_at(player.global_position + Vector2(96.0, 0.0), "doppel")
	var copied: bool = false
	if doppel != null and doppel.has_method("_hero_layout"):
		await wait(0.2)
		var stitch: Array = doppel._hero_layout().get("stitch", [])
		copied = stitch == player._chest_runs and _shine_in(stitch, 4) == RUBY
		doppel.queue_free()
	ok("двойник носит рисунок вместе с блеском", copied)
	player.set_chest(PackedByteArray(), 0, 0x1F)
	ok("рисунка нет — и блестеть нечему", player.chest_shine == 0 and player._chest_runs.is_empty())
	player.set_chest(_heart(), 0, 0xFF)
	ok("чужие биты маски на героя не попадают", player.chest_shine == 0x1F)
	player.set_chest(PackedByteArray())


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	ok("подпись под кнопкой: без ниток — «Блёстки», дальше — счёт, все — «все»",
			ShineThreads.label(0) == "Блёстки" and ShineThreads.label(0b101) == "Блёстки: 2 из 5"
			and ShineThreads.label(0x1F) == "Блёстки: все", ShineThreads.label(0b101))
	ok("подсказка кнопки — про выбранный цвет: ластик, нитка куплена, нитка за рыбки",
			ShineThreads.tooltip(0, 0, 50) == "Блестящие нитки за рыбки: выбери цвет на палитре"
			and ShineThreads.tooltip(6, Atelier.shine_bit(GOLD), 75) == "Золотая нитка твоя: жёлтый, оранжевый и коричневый блестят"
			and ShineThreads.tooltip(4, 0, 50) == "Рубиновая нитка — 50 рыбок: красный, розовый и персиковый заблестят",
			ShineThreads.tooltip(4, 0, 50))
	ok("вопрос: хватает — что заблестит и «нажми ещё раз»; мало — сколько есть и откуда рыбки",
			ShineThreads.offer_text(GOLD, 50, 60) == "Золотая нитка — 50 рыбок: жёлтый, оранжевый и коричневый заблестят. Нажми ещё раз — и она твоя."
			and ShineThreads.offer_text(GOLD, 50, 5) == "Золотая нитка — 50 рыбок, а у тебя 5. Рыбки дают за задания котиков, птиц и ночи.",
			ShineThreads.offer_text(GOLD, 50, 5))
	var heart: PackedByteArray = _heart()
	ok("купил: «твоя!» и что блестит; цветов нитки нет в рисунке — совет вышить ими",
			ShineThreads.granted_text(RUBY, heart) == "Рубиновая нитка твоя! Красный, розовый и персиковый блестят."
			and ShineThreads.granted_text(GOLD, heart) == "Золотая нитка твоя! Жёлтый, оранжевый и коричневый блестят. Вышей этими цветами — и рисунок заблестит."
			and ShineThreads.owned_text(SILVER) == "Серебряная нитка уже твоя: белый, серый и чёрный блестят.",
			ShineThreads.granted_text(GOLD, heart))
	# Подпись ателье — три строки шрифта 15 при ширине 340 px: около 105 знаков.
	var short: bool = true
	var longest: String = ""
	for kind in range(1, Atelier.SHINE_KINDS + 1):
		for s in [ShineThreads.offer_text(kind, 150, 999), ShineThreads.offer_text(kind, 150, 3),
				ShineThreads.granted_text(kind, Atelier.blank()), ShineThreads.owned_text(kind), ShineThreads.pick_text()]:
			short = short and s.length() <= 105 and not s.contains("{")
			if s.length() > longest.length():
				longest = s
	ok("слова любой нитки без дыр и не длиннее трёх строк подписи (105 знаков)", short, "%d: %s" % [longest.length(), longest])
