extends ScenarioBase
## Ателье, этап А1 (docs/adr/0010-atelier.md): свой рисунок на грудке котика.
##  * запись рисунка: цифра на клетку, пустой холст — пустая строка; чужая длина и чужой знак —
##    пустой холст; туда и обратно без потерь;
##  * нитки: первая катушка в подарок; новая клетка берёт нитку, перекрасить — даром, распороть —
##    нитка возвращается; без ниток клетка не вышивается; катушка стоит 10, 15, 20… рыбок, без
##    рыбок кошелёк цел; на весь холст хватает шести купленных катушек, дальше катушки — на шапку
##    (А4, § 7д; сама шапка — сценарий atelier_hat);
##  * профиль: рисунок и катушки пишутся рядом с рыбками и ником и ничего не стирают;
##  * схемы для вышивки: каждая — холст из цветов палитры, имена разные; первая — по ниткам
##    подарка и трёх катушек; остаток по схеме считает только клетки, вышитые её цветом;
##  * рисунок на котике: полоски сливают соседние клетки одного цвета; клетка стоит на своём
##    пикселе тела под головой; котик повернулся — рисунок отзеркален; ни в одной позе (стоит,
##    шагает, прыгает, копает, сидит на санках, на доске, в трюках, присел) рисунок не выходит
##    за тело и не залезает под голову и лапки;
##  * герой: рисунок надет — полоски готовы и идут в рисование; снят — пусто; двойник носит
##    тот же рисунок, раскладка его цела; двойник в маске товарища (сеть) берёт рисунок
##    хозяина маски по нику;
##  * наряды про запас (А3б, #1335): у всех один наряд; второй — за 100 рыбок, третий — за 200,
##    четвёртого нет; без рыбок не купить; надеть другой — рисунок прежнего цел в своей ячейке;
##    нитки общие — клетки других нарядов держат свои нитки; катушки продаются до 17 и до 24 —
##    на все холсты нарядов и на шапку;
##    старый профиль без нарядов — один наряд, его рисунок — chest.

const TMP: String = "user://atelier_scn.cfg"

var _path: String = ""


func run() -> void:
	_path = TestEnv.file(TMP)
	DirAccess.remove_absolute(_path)
	_record()
	_threads()
	_profile()
	_guides()
	_on_cat()
	await _hero()
	_outfits()
	DirAccess.remove_absolute(_path)
	finish()


func _heart() -> PackedByteArray:
	var cells: PackedByteArray = Atelier.blank()
	var rows: Array = [".XX..XX.", "XWXXXXXX", "XXXXXXXX", ".XXXXXX.", "..XXXX..", "...XX...", "........"]
	for y in rows.size():
		for x in Atelier.W:
			var ch: String = String(rows[y])[x]
			cells[y * Atelier.W + x] = 4 if ch == "X" else (1 if ch == "W" else 0)
	return cells


# ------------------------------------------------------------------ ЗАПИСЬ

func _record() -> void:
	var heart: PackedByteArray = _heart()
	var code: String = Atelier.encode(heart)
	ok("запись рисунка: цифра на клетку — %d знаков; пустой холст — пустая строка" % Atelier.CELLS,
			code.length() == Atelier.CELLS and Atelier.encode(Atelier.blank()) == "" and Atelier.CELLS == 56, code)
	ok("запись читается обратно без потерь", Atelier.decode(code) == heart and Atelier.used(heart) == 32)
	var bad_len: PackedByteArray = Atelier.decode(code + "0")
	var bad_char: PackedByteArray = Atelier.decode("z" + code.substr(1))
	ok("чужая длина и чужой знак — пустой холст, а не мусор на котике", Atelier.used(bad_len) == 0 and Atelier.used(bad_char) == 0
			and bad_len.size() == Atelier.CELLS and Atelier.used(Atelier.decode("")) == 0)
	var full: PackedByteArray = Atelier.blank()
	for i in Atelier.CELLS:
		full[i] = 1 + i % 15
	ok("все пятнадцать цветов и ластик переживают запись", Atelier.decode(Atelier.encode(full)) == full
			and Atelier.PALETTE.size() == 16 and Atelier.PALETTE_NAMES.size() == 16)


# ------------------------------------------------------------------ НИТКИ

func _threads() -> void:
	var cells: PackedByteArray = Atelier.blank()
	ok("первая катушка — в подарок: %d ниток, катушек не куплено" % Atelier.GIFT, Atelier.threads(_path) == Atelier.GIFT
			and Atelier.spools(_path) == 0 and Atelier.free_threads(cells, _path) == Atelier.GIFT)
	var fails: Array = []
	for i in Atelier.GIFT:
		if Atelier.paint(cells, i, 4, _path) != "":
			fails.append(i)
	var ninth: String = Atelier.paint(cells, Atelier.GIFT, 4, _path)
	ok("восемь клеток вышиты подарочными нитками; девятой нитки нет — клетка пустая и сказано почему",
			fails.is_empty() and Atelier.used(cells) == Atelier.GIFT and int(cells[Atelier.GIFT]) == 0
			and ninth.contains("катушка"), ninth)
	ok("перекрасить вышитую клетку — даром, и без свободных ниток", Atelier.paint(cells, 3, 11, _path) == ""
			and int(cells[3]) == 11 and Atelier.used(cells) == Atelier.GIFT)
	ok("распороть клетку — нитка возвращается и вышивает другую", Atelier.paint(cells, 0, 0, _path) == ""
			and Atelier.free_threads(cells, _path) == 1 and Atelier.paint(cells, 20, 6, _path) == ""
			and Atelier.free_threads(cells, _path) == 0)
	ok("мимо холста и чужой цвет — отказ, холст цел", Atelier.paint(cells, -1, 4, _path) != ""
			and Atelier.paint(cells, Atelier.CELLS, 4, _path) != "" and Atelier.paint(cells, 2, 16, _path) != ""
			and Atelier.used(cells) == Atelier.GIFT)
	# Катушки за рыбки.
	var poor: String = Atelier.buy_spool(_path)
	ok("без рыбок катушку не купить: кошелёк и нитки целы", poor.contains("10 рыбок") and Profile.read_fish(_path) == 0
			and Atelier.spools(_path) == 0, poor)
	Profile.add_fish(1000, _path)
	var prices: Array = []
	var bought: int = 0
	while Atelier.can_buy(_path) and bought < 6:
		prices.append(Atelier.spool_price(_path))
		if Atelier.buy_spool(_path) != "":
			break
		bought += 1
	var paid: int = 1000 - Profile.read_fish(_path)
	ok("катушка — восемь ниток за 10, 15, 20… рыбок; на весь холст хватает шести, дальше катушки — на шапку",
			prices == [10, 15, 20, 25, 30, 35] and bought == 6 and paid == 135 and Atelier.threads(_path) == Atelier.CELLS
			and Atelier.can_buy(_path) and Atelier.spool_price(_path) == 40 and Profile.read_fish(_path) == 865,
			"цены %s, заплачено %d, ниток %d" % [str(prices), paid, Atelier.threads(_path)])
	var all_ok: bool = true
	for i in Atelier.CELLS:
		all_ok = all_ok and Atelier.paint(cells, i, 9, _path) == ""
	ok("с шестью катушками вышит весь холст", all_ok and Atelier.used(cells) == Atelier.CELLS
			and Atelier.free_threads(cells, _path) == 0)


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	var heart: PackedByteArray = _heart()
	Atelier.write(heart, _path)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path)
	ok("рисунок в профиле — рядом с рыбками и катушками, ничего не стёр", Atelier.read(_path) == heart
			and Profile.read_fish(_path) == 865 and Atelier.spools(_path) == 6
			and String(cfg.get_value(Atelier.SECTION, "chest", "")).length() == Atelier.CELLS)
	Atelier.write(Atelier.blank(), _path)
	ok("распоротый рисунок — пустая запись; катушки остались", Atelier.used(Atelier.read(_path)) == 0
			and Atelier.spools(_path) == 6 and Profile.read_fish(_path) == 865)
	cfg = ConfigFile.new()
	Profile.fetch(cfg, _path)
	cfg.set_value(Atelier.SECTION, "chest", "не рисунок")
	cfg.set_value(Atelier.SECTION, "spools", "много")
	Profile.store(cfg, _path)
	ok("мусор в профиле — пустой холст и ноль катушек", Atelier.used(Atelier.read(_path)) == 0 and Atelier.spools(_path) == 0
			and Atelier.threads(_path) == Atelier.GIFT)


# ------------------------------------------------------------------ СХЕМЫ ДЛЯ ВЫШИВКИ

func _guides() -> void:
	var names: Dictionary = {}
	var bad: Array = []
	var sizes: Array = []
	for k in Atelier.guide_count():
		var rows: Array = Atelier.GUIDES[k]["rows"]
		var name: String = Atelier.guide_name(k)
		var cells: PackedByteArray = Atelier.guide_cells(k)
		var marks: int = 0
		var shaped: bool = rows.size() == Atelier.H
		for row in rows:
			shaped = shaped and String(row).length() == Atelier.W
			for ch in String(row):
				if ch == ".":
					continue
				marks += 1
				shaped = shaped and Atelier.HEX.find(ch) > 0   # цвет палитры, не «пусто»
		if not shaped or name == "" or names.has(name) or Atelier.used(cells) != marks or marks < Atelier.GIFT \
				or Atelier.decode(Atelier.encode(cells)) != cells:
			bad.append(name if name != "" else "№ %d" % k)
		names[name] = true
		sizes.append(marks)
	ok("схемы для вышивки: %d штук, каждая — холст %d × %d из цветов палитры, имена разные" % [Atelier.guide_count(),
			Atelier.W, Atelier.H], bad.is_empty() and Atelier.guide_count() >= 6, "не годятся: %s; ниток %s" % [str(bad), str(sizes)])
	ok("первая схема — по ниткам подарка и трёх катушек, самая большая — не больше холста",
			int(sizes[0]) <= Atelier.threads_for(3) and int(sizes.max()) <= Atelier.CELLS
			and Atelier.used(Atelier.guide_cells(-1)) == 0 and Atelier.used(Atelier.guide_cells(Atelier.guide_count())) == 0
			and Atelier.guide_name(-1) == "", "первая %d, самая большая %d" % [int(sizes[0]), int(sizes.max())])
	var heart: PackedByteArray = Atelier.guide_cells(0)
	var work: PackedByteArray = Atelier.blank()
	var all_left: int = Atelier.guide_left(work, heart)
	work[1] = int(heart[1])
	work[2] = 11   # вышито, но не тем цветом — по схеме ещё не готово
	work[0] = 9    # схема тут пустая: лишняя клетка в счёт не идёт
	ok("остаток по схеме: пустой холст — вся схема; клетка её цветом — минус одна; чужой цвет и лишняя клетка счёт не меняют",
			all_left == Atelier.used(heart) and Atelier.guide_left(work, heart) == all_left - 1
			and Atelier.guide_left(heart, heart) == 0 and Atelier.guide_left(work, PackedByteArray()) == 0,
			"всего %d, осталось %d" % [all_left, Atelier.guide_left(work, heart)])


# ------------------------------------------------------------------ НА КОТИКЕ

func _on_cat() -> void:
	var heart: PackedByteArray = _heart()
	var runs: Array = Atelier.runs(heart)
	var covered: int = 0
	for r in runs:
		covered += int(r[2])
	ok("полоски: соседние клетки одного цвета слиты — %d полосок на %d клетки" % [runs.size(), Atelier.used(heart)],
			covered == Atelier.used(heart) and runs.size() < Atelier.used(heart) / 2 and Atelier.runs(Atelier.blank()).is_empty(),
			str(runs.slice(0, 4)))
	# Клетка — пиксель тела: левая верхняя клетка холста у смотрящего вправо — у спины, под головой.
	var look: int = Profile.DEFAULT_LOOK
	var lay: Dictionary = Avatar.layout(look, 1, 0.0, 0.0, 0.0, false, false)
	var torso: Rect2 = lay["torso"]
	var first: Rect2 = Atelier.run_rect(torso, 1, [0, 0, 1, 4])
	var last: Rect2 = Atelier.run_rect(torso, 1, [Atelier.W - 1, Atelier.H - 1, 1, 4])
	var head: Rect2 = lay["head_h"]
	ok("холст лежит на теле: первая клетка — у спины под головой и её контуром, последняя — над лапками",
			first.position == torso.position + Vector2(0.0, float(Atelier.TOP)) and first.position.y >= head.end.y + 1.0
			and last.end.x == torso.end.x and last.end.y <= (lay["leg_front"] as Rect2).position.y,
			"тело %s, первая %s, последняя %s, голова до %.0f" % [str(torso), str(first), str(last), head.end.y])
	var lay_l: Dictionary = Avatar.layout(look, -1, 0.0, 0.0, 0.0, false, false)
	var torso_l: Rect2 = lay_l["torso"]
	var first_l: Rect2 = Atelier.run_rect(torso_l, -1, [0, 0, 1, 4])
	var wide: Rect2 = Atelier.run_rect(torso, 1, [1, 2, 3, 4])
	var wide_l: Rect2 = Atelier.run_rect(torso_l, -1, [1, 2, 3, 4])
	ok("котик повернулся — рисунок отзеркален вместе с ним", is_equal_approx(first_l.end.x, -first.position.x)
			and is_equal_approx(wide_l.position.x, -wide.end.x) and is_equal_approx(wide_l.size.x, 3.0)
			and is_equal_approx(first_l.position.y, first.position.y), "вправо %s, влево %s" % [str(wide), str(wide_l)])
	# Во всех позах: рисунок внутри тела, не под головой и не на лапках.
	var full: PackedByteArray = Atelier.blank()
	full.fill(4)
	var all_runs: Array = Atelier.runs(full)
	var poses: Array = [["стоит", 0.0, 0.0, false, false, Avatar.POSE_STAND], ["шаг", 1.3, 1.0, false, false, Avatar.POSE_STAND],
			["шаг 2", 2.9, 1.0, false, false, Avatar.POSE_STAND], ["прыжок", 0.0, 0.6, true, false, Avatar.POSE_STAND],
			["копает", 0.0, 0.0, false, true, Avatar.POSE_STAND], ["санки", 0.0, 0.0, false, false, Avatar.POSE_SIT],
			["доска", 0.0, 0.0, false, false, Avatar.POSE_BOARD], ["доска вниз", 0.0, 0.0, false, false, Avatar.POSE_BOARD_DOWN],
			["доска вверх", 0.0, 0.0, false, false, Avatar.POSE_BOARD_UP], ["грэб", 0.0, 0.0, false, false, Avatar.POSE_BOARD_GRAB],
			["ножницы", 0.0, 0.0, false, false, Avatar.POSE_SKI_SPLIT]]
	var out: Array = []
	var drawn: int = 0
	for pose in poses:
		for f in [1, -1]:
			for squashed in [false, true]:
				var pl: Dictionary = Avatar.layout(look, f, float(pose[1]), 0.3, float(pose[2]), bool(pose[3]), bool(pose[4]),
						int(pose[5]))
				if squashed:
					pl = pl.duplicate()
					Avatar.squash(pl)
				var t: Rect2 = pl["torso"]
				var top: float = (pl["head_h"] as Rect2).end.y
				for r in all_runs:
					var rr: Rect2 = Atelier.run_rect(t, f, r)
					if not rr.has_area():
						continue
					drawn += 1
					if not t.grow(0.01).encloses(rr) or rr.position.y < top + 1.0 - 0.01:
						out.append("%s %s%s: %s вне тела %s" % [pose[0], "→" if f > 0 else "←", " присел" if squashed else "",
								str(rr), str(t)])
	ok("одиннадцать поз, обе стороны, стоя и присев: рисунок не выходит за тело и не лезет под голову", out.is_empty()
			and drawn > 200, "полосок %d; %s" % [drawn, "; ".join(PackedStringArray(out.slice(0, 3)))])


# ------------------------------------------------------------------ ГЕРОЙ

func _hero() -> void:
	ok("сценарий начинается без рисунка: рисунок игрока в проверки не попадает", player.chest.is_empty()
			and player._chest_runs.is_empty())
	player.set_chest(_heart())
	await wait(0.2)
	ok("герой надел рисунок: полоски готовы и идут в рисование", player.chest == _heart()
			and player._chest_runs == Atelier.runs(_heart()) and not player._chest_runs.is_empty())
	# Двойник копирует облик героя целиком — с вышивкой.
	var doppel: Node = spawn_phantom_at(player.global_position + Vector2(96.0, 0.0), "doppel")
	var copied: bool = false
	var whole: bool = false
	if doppel != null and doppel.has_method("_hero_layout"):
		# Пара кадров: двойник рисуется с рисунком — раскладка должна это пережить.
		await wait(0.2)
		var dl: Dictionary = doppel._hero_layout()
		copied = dl.get("stitch", []) == player._chest_runs
		# Рисунок лежит под своим ключом: прямоугольник грудки в раскладке не затёрт.
		whole = dl.get("chest") is Rect2 and dl.get("torso") is Rect2
		doppel.queue_free()
	ok("двойник носит тот же рисунок: по грудке его не отличить", copied)
	ok("раскладка двойника цела: рисунок лежит рядом с грудкой, а не вместо неё", whole)
	# Сеть: двойник в маске товарища ищет хозяина маски по нику и берёт его рисунок.
	var ph: Phantom = Phantom.new()
	var nick0: String = player.nick
	player.nick = "Маска"
	ph.net_apply_mask("Маска", player.look)
	var by_nick: bool = ph._mask_stitch() == player._chest_runs
	ph.net_apply_mask("Никто", player.look)
	ok("двойник в маске: рисунок хозяина маски — по нику; хозяина нет — пусто", by_nick
			and (ph._mask_stitch() as Array).is_empty())
	ph.free()
	player.nick = nick0
	player.set_chest(Atelier.blank())
	ok("пустой холст — рисунка нет", player.chest.is_empty() and player._chest_runs.is_empty())
	player.set_chest(PackedByteArray([1, 2, 3]))
	ok("чужой размер холста герой не надевает", player.chest.is_empty() and player._chest_runs.is_empty())
	await wait(0.1)


# ------------------------------------------------------------------ НАРЯДЫ ПРО ЗАПАС

func _outfits() -> void:
	var path: String = TestEnv.file("user://atelier_outfits.cfg")
	DirAccess.remove_absolute(path)
	ok("у всех один наряд: носится первый, второй стоит 100 рыбок", Atelier.outfits(path) == 1 and Atelier.outfit(path) == 0
			and Atelier.wardrobe(path).size() == 1 and Atelier.outfit_price(path) == 100 and Atelier.OUTFITS == 3)
	var poor: String = Atelier.buy_outfit(path)
	ok("без рыбок наряд не купить: кошелёк цел, наряд один", poor.contains("100 рыбок") and Atelier.outfits(path) == 1
			and Profile.read_fish(path) == 0, poor)
	Profile.add_fish(2000, path)
	var heart: PackedByteArray = _heart()
	Atelier.write(heart, path)
	var bought: String = Atelier.buy_outfit(path)
	ok("второй наряд — за 100 рыбок: открыт пустым, носится прежний, третий стоит 200", bought == ""
			and Atelier.outfits(path) == 2 and Atelier.outfit(path) == 0 and Profile.read_fish(path) == 1900
			and Atelier.read(path) == heart and Atelier.used(Atelier.wardrobe(path)[1]) == 0 and Atelier.outfit_price(path) == 200,
			"%s, нарядов %d, рыбок %d" % [bought, Atelier.outfits(path), Profile.read_fish(path)])
	# Надеть второй: рисунок первого — в своей ячейке; на котике — пустой второй.
	var second: PackedByteArray = Atelier.wear(1, heart, path)
	ok("надеть второй наряд: на котике он (пустой), сердечко — в первой ячейке", Atelier.used(second) == 0
			and Atelier.outfit(path) == 1 and Atelier.used(Atelier.read(path)) == 0 and Atelier.wardrobe(path)[0] == heart)
	# Нитки общие: сердечко держит 32 нитки, у второго наряда их нет.
	ok("нитки общие: сердечко первого наряда держит свои нитки — второму их не дать",
			Atelier.threads(path) == Atelier.GIFT and Atelier.others_used(path) == 32
			and Atelier.threads_here(path) == 0 and Atelier.paint(second, 0, 6, path).contains("катушка"),
			"ниток %d, у других %d" % [Atelier.threads(path), Atelier.others_used(path)])
	# Катушки до 17: шесть на первый холст, семь — на второй, четыре — на шапку.
	var prices: Array = []
	while Atelier.can_buy(path) and prices.size() < 30:
		prices.append(Atelier.spool_price(path))
		if Atelier.buy_spool(path) != "":
			break
	ok("с двумя нарядами катушек — до 17: 10, 15 … 90 рыбок; на оба холста и шапку ниток ровно хватает",
			prices.size() == 17 and int(prices[0]) == 10 and int(prices[16]) == 90
			and Atelier.threads(path) == 2 * Atelier.CELLS + Atelier.HAT_CELLS
			and not Atelier.can_buy(path) and Atelier.buy_spool(path).contains("все наряды и шапку"), str(prices))
	var star: PackedByteArray = Atelier.guide_cells(1)
	var fails: int = 0
	for i in Atelier.CELLS:
		if int(star[i]) != 0 and Atelier.paint(second, i, int(star[i]), path) != "":
			fails += 1
	Atelier.write(second, path)
	ok("второй наряд вышит звездой; первый — по-прежнему сердечко", fails == 0 and Atelier.read(path) == star
			and Atelier.wardrobe(path)[0] == heart and Atelier.wardrobe(path)[1] == star)
	var back: PackedByteArray = Atelier.wear(0, second, path)
	ok("надеть первый — снова сердечко, звезда ждёт во второй ячейке", back == heart and Atelier.read(path) == heart
			and Atelier.outfit(path) == 0 and Atelier.wardrobe(path)[1] == star)
	# Третий наряд — 200; четвёртого нет; катушек — до 24.
	var third: String = Atelier.buy_outfit(path)
	var fourth: String = Atelier.buy_outfit(path)
	var more: int = 0
	while Atelier.can_buy(path) and more < 30:
		if Atelier.buy_spool(path) != "":
			break
		more += 1
	ok("третий наряд — за 200 рыбок, четвёртого нет; катушек всего 24 — на три холста и шапку",
			third == "" and Atelier.outfits(path) == 3 and fourth != "" and Atelier.spools(path) == 24 and more == 7
			and Atelier.threads(path) == 3 * Atelier.CELLS + Atelier.HAT_CELLS and Atelier.outfit_price(path) == 0,
			"%s | %s, катушек %d" % [third, fourth, Atelier.spools(path)])
	# Старая версия игры пишет только chest: носимый наряд берётся из него.
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, path)
	cfg.set_value(Atelier.SECTION, "chest", Atelier.encode(star))
	Profile.store(cfg, path)
	ok("старая версия переписала только рисунок на котике — носимый наряд берётся из него",
			Atelier.read(path) == star and Atelier.wardrobe(path)[0] == star and Atelier.wardrobe(path)[1] == star)
	# Старый профиль: ни нарядов, ни гардероба — один наряд, его рисунок — chest.
	var old_path: String = TestEnv.file("user://atelier_old.cfg")
	DirAccess.remove_absolute(old_path)
	var old: ConfigFile = ConfigFile.new()
	old.set_value(Atelier.SECTION, "chest", Atelier.encode(heart))
	old.set_value(Atelier.SECTION, "spools", 2)
	Profile.store(old, old_path)
	ok("старый профиль: один наряд, на котике — его рисунок, нитки те же", Atelier.outfits(old_path) == 1
			and Atelier.wardrobe(old_path).size() == 1 and Atelier.wardrobe(old_path)[0] == heart
			and Atelier.threads_here(old_path) == Atelier.threads_for(2) and Atelier.others_used(old_path) == 0)
	DirAccess.remove_absolute(old_path)
	DirAccess.remove_absolute(path)
