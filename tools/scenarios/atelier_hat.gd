extends ScenarioBase
## Шапка ателье (docs/adr/0010-atelier.md, А4, § 7д): второй холст — 8 × 4 клетки над головой котика.
##  * запись шапки: цифра на клетку, пустая — пустая строка; чужая длина и знак — пустая шапка; для
##    списка игроков — шестнадцать байт, туда и обратно без потерь;
##  * схемы шапок: четыре, каждая — холст 8 × 4 из цветов палитры, имена разные;
##  * нитки общие: клетка шапки держит нитку — рисунку на грудке её не дать, и наоборот; катушки
##    продаются, пока ниток меньше, чем клеток во всех нарядах и в шапке: после шести на грудку —
##    ещё четыре на шапку, 40, 45, 50, 55 рыбок, одиннадцатую не продают;
##  * профиль: шапка рядом с рисунком и рыбками, ничего не стирает; мусор — пустая шапка;
##  * на котике: полоски сливают соседние клетки; нижний ряд лежит на макушке, холст — по центру
##    головы, между ушками; котик повернулся — шапка отзеркалена; во всех одиннадцати позах, обе
##    стороны, стоя и присев, шапка сидит на голове и не выходит за рамку котика;
##  * герой: шапка надета — полоски готовы; нитки света и блестящие — те же, что у рисунка, и без
##    рисунка на грудке; двойник носит ту же шапку, в маске — шапку хозяина маски по нику;
##  * сеть: шапка едет в приветствии и в записи списка игроков, старое приветствие без неё
##    читается; хост чужие рисунки не раздаёт или игрок их скрыл — шапки на чужом котике нет.

const TMP: String = "user://atelier_hat_scn.cfg"

var _path: String = ""


func run() -> void:
	_path = TestEnv.file(TMP)
	DirAccess.remove_absolute(_path)
	player.invuln = 1.0e9
	_wire()
	_guides()
	_threads()
	_profile()
	_on_cat()
	await _hero()
	_net()
	player.set_hat(PackedByteArray())
	player.set_chest(PackedByteArray())
	player.invuln = 0.0
	DirAccess.remove_absolute(_path)
	finish()


## Корона из схем шапок.
func _crown() -> PackedByteArray:
	return Atelier.hat_guide_cells(0)


# ------------------------------------------------------------------ ЗАПИСЬ

func _wire() -> void:
	var crown: PackedByteArray = _crown()
	var s: String = Atelier.encode_hat(crown)
	ok("запись шапки: цифра на клетку — 32 знака; пустая шапка — пустая строка", s.length() == Atelier.HAT_CELLS
			and Atelier.HAT_CELLS == 32 and Atelier.HAT_W == 8 and Atelier.HAT_H == 4
			and Atelier.encode_hat(Atelier.hat_blank()) == "", s)
	ok("запись шапки читается обратно без потерь", Atelier.decode_hat(s) == crown and Atelier.clean_hat(s.to_upper()) == s)
	var bad: bool = Atelier.used(Atelier.decode_hat(s + "0")) == 0 and Atelier.used(Atelier.decode_hat("x" + s.substr(1))) == 0 \
			and Atelier.used(Atelier.decode_hat(Atelier.encode(Atelier.guide_cells(0)))) == 0 \
			and Atelier.clean_hat("шапка") == ""
	ok("чужая длина и чужой знак — пустая шапка; запись рисунка грудки шапкой не читается", bad)
	var packed: PackedByteArray = Atelier.pack_hat(crown)
	ok("для списка игроков — шестнадцать байт, по две клетки на байт; туда и обратно без потерь",
			packed.size() == Atelier.HAT_WIRE_BYTES and Atelier.HAT_WIRE_BYTES == 16 and Atelier.unpack_hat(packed) == crown
			and Atelier.pack_hat(Atelier.hat_blank()).is_empty() and Atelier.used(Atelier.unpack_hat(PackedByteArray([1, 2]))) == 0,
			"%d байт" % packed.size())


# ------------------------------------------------------------------ СХЕМЫ

func _guides() -> void:
	var names: Dictionary = {}
	var bad: Array = []
	var threads: Array = []
	for k in Atelier.hat_guide_count():
		var g: Dictionary = Atelier.HAT_GUIDES[k]
		var rows: Array = g["rows"]
		var cells: PackedByteArray = Atelier.hat_guide_cells(k)
		var used: int = Atelier.used(cells)
		threads.append(used)
		names[String(g["name"])] = true
		if rows.size() != Atelier.HAT_H or used == 0 or Atelier.hat_guide_title(k) == "":
			bad.append(String(g["name"]))
		for row in rows:
			if String(row).length() != Atelier.HAT_W:
				bad.append("%s: ряд «%s»" % [g["name"], row])
	ok("схемы шапок: %d штуки, каждая — холст 8 × 4 из цветов палитры, имена разные" % Atelier.hat_guide_count(),
			Atelier.hat_guide_count() == 4 and names.size() == 4 and bad.is_empty() and Atelier.hat_guide_cells(9).size() == Atelier.HAT_CELLS
			and Atelier.used(Atelier.hat_guide_cells(-1)) == 0, "не годятся: %s; ниток %s" % [str(bad), str(threads)])
	var crown: PackedByteArray = _crown()
	var work: PackedByteArray = Atelier.hat_blank()
	var all: int = Atelier.guide_left(work, crown)
	work[3] = 6
	ok("остаток по схеме шапки — как у грудки; схема чужого холста не считается",
			all == Atelier.used(crown) and Atelier.guide_left(work, crown) == all - 1
			and Atelier.guide_left(work, Atelier.guide_cells(0)) == 0, "всего %d" % all)


# ------------------------------------------------------------------ НИТКИ

func _threads() -> void:
	var heart: PackedByteArray = Atelier.guide_cells(0)
	# Подарок — 8 ниток. Пять из них держит шапка — грудке остаётся три.
	var hat: PackedByteArray = Atelier.hat_blank()
	for i in 5:
		hat[i] = 4
	Atelier.write_hat(hat, _path)
	var cells: PackedByteArray = Atelier.blank()
	var painted: int = 0
	var note: String = ""
	for i in Atelier.CELLS:
		if int(heart[i]) == 0:
			continue
		note = Atelier.paint(cells, i, int(heart[i]), _path)
		if note != "":
			break
		painted += 1
	ok("нитки общие: пять ниток держит шапка — на грудке вышито три, дальше сказано про катушку",
			painted == 3 and note.contains("катушка") and Atelier.others_used(_path) == 5
			and Atelier.threads_here(_path) == 3, "вышито %d, «%s»" % [painted, note])
	Atelier.write(cells, _path)
	var more: PackedByteArray = hat.duplicate()
	var hat_note: String = Atelier.paint_with(more, 10, 6, Atelier.hat_threads_here(_path))
	ok("и наоборот: три нитки держит рисунок — шапке остаётся пять, шестой клетки нет",
			Atelier.hat_threads_here(_path) == 5 and hat_note.contains("катушка") and int(more[10]) == 0, hat_note)
	ok("перекрасить клетку шапки — даром, мимо холста — отказ", Atelier.paint_with(more, 0, 9, 5) == "" and int(more[0]) == 9
			and Atelier.paint_with(more, Atelier.HAT_CELLS, 4, 99) != "" and Atelier.paint_with(more, 0, 16, 99) != "")
	# Катушки: шесть — на грудку, ещё четыре — на шапку, одиннадцатую не продают.
	Profile.add_fish(1000, _path)
	var prices: Array = []
	while Atelier.can_buy(_path) and prices.size() < 20:
		prices.append(Atelier.spool_price(_path))
		if Atelier.buy_spool(_path) != "":
			break
	var last: String = Atelier.buy_spool(_path)
	ok("катушки — на грудку и на шапку: шесть по 10…35, ещё четыре по 40, 45, 50, 55; одиннадцатую не продают",
			prices == [10, 15, 20, 25, 30, 35, 40, 45, 50, 55] and Atelier.threads(_path) == Atelier.CELLS + Atelier.HAT_CELLS
			and Atelier.threads_cap(1) == 88 and last.contains("шапку") and Profile.read_fish(_path) == 1000 - 325,
			"%s; «%s»" % [str(prices), last])
	var full: PackedByteArray = Atelier.hat_blank()
	full.fill(10)
	var full_chest: PackedByteArray = Atelier.blank()
	full_chest.fill(4)
	Atelier.write(full_chest, _path)
	var fails: int = 0
	var free_hat: PackedByteArray = Atelier.hat_blank()
	for i in Atelier.HAT_CELLS:
		if Atelier.paint_with(free_hat, i, 10, Atelier.hat_threads_here(_path)) != "":
			fails += 1
	ok("с десятью катушками вышиты и вся грудка, и вся шапка", fails == 0 and free_hat == full
			and Atelier.hat_threads_here(_path) == Atelier.HAT_CELLS)


# ------------------------------------------------------------------ ПРОФИЛЬ

func _profile() -> void:
	var crown: PackedByteArray = _crown()
	var fish: int = Profile.read_fish(_path)
	Atelier.write_hat(crown, _path)
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path)
	ok("шапка в профиле — рядом с рисунком, рыбками и катушками; ничего не стёрла", Atelier.read_hat(_path) == crown
			and Atelier.used(Atelier.read(_path)) == Atelier.CELLS and Profile.read_fish(_path) == fish and Atelier.spools(_path) == 10
			and String(cfg.get_value(Atelier.SECTION, "hat", "")).length() == Atelier.HAT_CELLS)
	cfg.set_value(Atelier.SECTION, "hat", "не шапка")
	Profile.store(cfg, _path)
	ok("мусор в профиле — пустая шапка, рисунок цел", Atelier.used(Atelier.read_hat(_path)) == 0
			and Atelier.used(Atelier.read(_path)) == Atelier.CELLS)
	ok("нового котика шапка не ждёт: в чужом профиле её нет", Atelier.used(Atelier.read_hat(TestEnv.file("user://нет_такого.cfg"))) == 0)


# ------------------------------------------------------------------ НА КОТИКЕ

func _on_cat() -> void:
	var crown: PackedByteArray = _crown()
	var runs: Array = Atelier.hat_runs(crown)
	var covered: int = 0
	for r in runs:
		covered += int(r[2])
	ok("полоски шапки: соседние клетки одного цвета слиты — %d полосок на %d клеток" % [runs.size(), Atelier.used(crown)],
			covered == Atelier.used(crown) and runs.size() < Atelier.used(crown) and Atelier.hat_runs(Atelier.hat_blank()).is_empty()
			and Atelier.hat_runs(Atelier.guide_cells(0)).is_empty(), str(runs.slice(0, 4)))
	var look: int = Profile.DEFAULT_LOOK
	var lay: Dictionary = Avatar.layout(look, 1, 0.0, 0.0, 0.0, false, false)
	var hy: float = (lay["helmet"] as Rect2).position.y
	var first: Rect2 = Atelier.hat_rects(hy, 1, [[0, 0, 1, 4]])[0]
	var last: Rect2 = Atelier.hat_rects(hy, 1, [[Atelier.HAT_W - 1, Atelier.HAT_H - 1, 1, 4]])[0]
	var head: Rect2 = lay["head_v"]
	var ear_b: Array = lay["ear_back"]
	var ear_f: Array = lay["ear_front"]
	var ear_span: Vector2 = Vector2(minf((ear_b[0] as Rect2).position.x, (ear_f[0] as Rect2).position.x),
			maxf((ear_b[0] as Rect2).end.x, (ear_f[0] as Rect2).end.x))
	ok("шапка на голове: нижний ряд лежит на макушке, холст — по центру головы, между ушками",
			is_equal_approx(last.end.y, hy) and is_equal_approx(first.position.y, hy - float(Atelier.HAT_H))
			and is_equal_approx(first.position.x, -4.0) and is_equal_approx(last.end.x, 4.0)
			and first.position.x > ear_span.x and last.end.x < ear_span.y and head.position.x < first.position.x,
			"первая %s, последняя %s, голова %s, ушки %s" % [str(first), str(last), str(head), str(ear_span)])
	var wide: Rect2 = Atelier.hat_rects(hy, 1, [[1, 2, 3, 4]])[0]
	var wide_l: Rect2 = Atelier.hat_rects(hy, -1, [[1, 2, 3, 4]])[0]
	ok("котик повернулся — шапка отзеркалена вместе с ним", is_equal_approx(wide_l.position.x, -wide.end.x)
			and is_equal_approx(wide_l.position.y, wide.position.y) and is_equal_approx(wide_l.size.x, 3.0),
			"вправо %s, влево %s" % [str(wide), str(wide_l)])
	# Во всех позах шапка сидит на голове: над макушкой, по центру, в рамке котика (с контуром).
	var full: PackedByteArray = Atelier.hat_blank()
	full.fill(4)
	var all_runs: Array = Atelier.hat_runs(full)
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
				var top: float = (pl["helmet"] as Rect2).position.y
				var hv: Rect2 = pl["head_v"]
				for rr in Atelier.hat_rects(top, f, all_runs):
					drawn += 1
					var r: Rect2 = rr as Rect2
					var inside: bool = r.end.y <= top + 0.01 and r.position.y >= top - float(Atelier.HAT_H) - 0.01 \
							and r.position.x >= hv.position.x - 0.01 and r.end.x <= hv.end.x + 0.01 \
							and Avatar.BOUNDS.grow(0.01).encloses(r.grow(1.0))
					if not inside:
						out.append("%s %s%s: %s, голова %s" % [pose[0], "→" if f > 0 else "←", " присел" if squashed else "",
								str(r), str(hv)])
	ok("одиннадцать поз, обе стороны, стоя и присев: шапка сидит на голове и с контуром не выходит за рамку котика",
			out.is_empty() and drawn >= 44 * Atelier.HAT_H, "полосок %d; %s" % [drawn, "; ".join(PackedStringArray(out.slice(0, 3)))])


# ------------------------------------------------------------------ ГЕРОЙ

func _hero() -> void:
	ok("сценарий начинается без шапки: шапка игрока в проверки не попадает", player.hat.is_empty() and player._hat_runs.is_empty())
	var crown: PackedByteArray = _crown()
	player.set_hat(crown)
	await wait(0.2)
	ok("герой надел шапку: полоски готовы и идут в рисование; рисунок на грудке не нужен",
			player.hat == crown and player._hat_runs == Atelier.hat_runs(crown) and player.chest.is_empty())
	# Нитки света и блестящие — на котике: светятся и блестят клетки их цветов и на шапке.
	var yellow_lit: int = Atelier.light_bit(3)
	var gold: int = Atelier.shine_bit(1)
	player.set_chest(PackedByteArray(), yellow_lit, gold)
	var glows: bool = false
	var shines: bool = false
	for r in player._hat_runs:
		glows = glows or (int(r[3]) == 6 and int(r[4]) == int(Atelier.Glow.LIT))
		shines = shines or (int(r[3]) == 6 and int(r[5]) == 1)
	ok("нитки света и блестящие — и на шапке, даже без рисунка на грудке: жёлтая светится, золотая блестит",
			glows and shines and player.chest_light == yellow_lit and player.chest_shine == gold)
	player.set_hat(PackedByteArray())
	ok("сняли шапку и рисунка нет — светиться нечему", player._hat_runs.is_empty() and player.chest_light == 0)
	player.set_hat(crown)
	player.set_chest(PackedByteArray())
	# Двойник копирует облик героя целиком — и шапку.
	var doppel: Node = spawn_phantom_at(player.global_position + Vector2(96.0, 0.0), "doppel")
	var copied: bool = false
	if doppel != null and doppel.has_method("_hero_layout"):
		await wait(0.2)
		copied = doppel._hero_layout().get("hat_stitch", []) == player._hat_runs
		doppel.queue_free()
	ok("двойник носит ту же шапку: по голове его не отличить", copied)
	var ph: Phantom = Phantom.new()
	var nick0: String = player.nick
	player.nick = "Маска"
	ph.net_apply_mask("Маска", player.look)
	var by_nick: bool = ph._mask_stitch("_hat_runs") == player._hat_runs
	ph.net_apply_mask("Никто", player.look)
	ok("двойник в маске: шапка хозяина маски — по нику; хозяина нет — пусто", by_nick
			and (ph._mask_stitch("_hat_runs") as Array).is_empty())
	ph.free()
	player.nick = nick0
	player.set_hat(Atelier.blank())
	ok("чужой размер холста герой шапкой не надевает", player.hat.is_empty() and player._hat_runs.is_empty())
	await wait(0.1)


# ------------------------------------------------------------------ СЕТЬ

func _net() -> void:
	var crown_s: String = Atelier.encode_hat(_crown())
	var hello: Dictionary = {"proto": Net.PROTO, "build": "dev", "uid": 7, "nick": "Аня", "look": 3, "skills": 0,
			"chest": "", "light": 0, "shine": 0, "crew": "", "hat": crown_s}
	var back: Dictionary = NetCodec.decode_hello(NetCodec.encode_hello(hello))
	var old: Dictionary = hello.duplicate()
	old.erase("hat")
	var old_back: Dictionary = NetCodec.decode_hello(NetCodec.encode_hello(old))
	ok("шапка едет в приветствии; приветствие без неё (игра старше) читается", String(back.get("hat", "")) == crown_s
			and not old_back.is_empty() and NetCodec.HELLO_OPTIONAL.has("hat"))
	var list: Array = [{"slot": 0, "peer": 1, "uid": 1, "look": 0, "nick": "Хост", "hat": crown_s},
			{"slot": 1, "peer": 2, "uid": 2, "look": 5, "nick": "Аня", "chest": Atelier.encode(Atelier.guide_cells(0)),
			"hat": "", "otag": 9, "tag": ""}]
	var roster = NetCodec.decode_roster(NetCodec.encode_roster(list))
	ok("шапка — в записи списка игроков рядом с рисунком; без шапки — пусто", roster is Array and (roster as Array).size() == 2
			and String(roster[0]["hat"]) == crown_s and String(roster[1]["hat"]) == ""
			and String(roster[1]["chest"]) == Atelier.encode(Atelier.guide_cells(0)) and int(roster[1]["otag"]) == 9)
	# На этом экране: игра рисунки не раздаёт или игрок чужие скрыл — шапки нет.
	var np: NetPlayers = NetPlayers.new()
	var info: Dictionary = {"hat": crown_s}
	var patterns0: bool = bool(Net.session.get("patterns", true))
	var shown: bool = np.hat_of(info) == _crown()
	np.show_patterns = false
	var hidden: bool = np.hat_of(info).is_empty()
	np.show_patterns = true
	Net.session["patterns"] = false
	var shared_off: String = Net.shared_hat({"hat": crown_s})
	Net.session["patterns"] = true
	var shared_on: String = Net.shared_hat({"hat": crown_s + "!"})
	if patterns0:
		Net.session.erase("patterns")
	else:
		Net.session["patterns"] = patterns0
	np.free()
	ok("чужая шапка видна, пока рисунки раздают и не скрыты; хост без рисунков шапку не раздаёт, кривую запись — тоже",
			shown and hidden and shared_off == "" and shared_on == "")
