extends ScenarioBase
## Хранитель мира, этапы К0 и К1 (docs/adr/0009-living-universe.md): устав в файле мира и
## «лапы» — котик, который возвращает мир к уставу теми же лапами, что и игрок.
##  * устав: раздел keeper файла worlds/keeper_glade.json разобран без замечаний; кривой
##    устав (нет имени, чужая постройка, слишком большие области) — ошибки словами;
##  * пост хранителя и его сундук стоят рядом у первой его постройки, в сундуке запас,
##    забрать их нельзя; эталон — клетки построек файла, мир с ним совпадает;
##  * сломали блок — хранитель берёт такой же из сундука, идёт по дороге и ставит; говорит,
##    что чинит, и что закончил;
##  * чужой блок на его клетке снимает и уносит в сундук;
##  * поломки рядом чинит одной ходкой, по блоку;
##  * блоков нет — ждёт и говорит об этом; подвоз кладёт недостающее — чинит; положил блоки
##    игрок — чинит сразу;
##  * на голову герою блок не ставит: ждёт, пока тот уйдёт;
##  * вне эталона ничего не трогает; постройку игрока на своей клетке не трогает;
##  * для игроков он сосед, а не «хранитель»: увидел героя — здоровается по имени облачком и
##    строкой чата, как игрок; второй раз в чат не здоровается; о деле пишет редко («чиню» —
##    раз в четыре минуты), «готово» — только облачком; чат выключен или сосед в списке «не
##    слушать» — строки нет; в подсказках, на табличке и в текстах мира слова «хранитель» нет;
##    на миникарте он — точка, как товарищ; E у таблички — хроника мира (сценарий chronicle);
##  * на готовые фразы чата отвечает, как игрок: «Спасибо!» — «Мяу!», «Привет!» — приветствием
##    (уже здоровался — просто «Привет!»); не частит, издалека и на фразы без ответа молчит;
##  * нашивка на грудке: устав называет схемы ателье или свои рисунки (кривые — ошибки
##    словами), ниток — подарок, по нитке за четыре блока работы и по две за смену; шьёт по
##    клетке, пока хватает ниток; закончил — говорит об этом, носит две смены и берётся за
##    следующую; сохранение помнит нашивку;
##  * сохранение помнит счёт и пост; мир из сохранения без поста получает его при загрузке;
##  * область устава (кусок мира, которого нет в файле) он держит такой, какой застал: землю
##    подсыпает без запаса, чужой блок уносит; трава и земля для него одно и то же; снимок
##    области живёт в сохранении;
##  * мир без устава — без хранителя.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_test"
const WAIT: float = 25.0

var _seed0: int = 0
var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	ok("обычный мир — без хранителя", World.keeper_post() == null and not WorldPack.has_keeper())
	var src: String = FileAccess.get_file_as_string(FILE)
	_charter(src)
	ok("файл мира применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("пост хранителя стоит", false)
		_restore(plain_hash)
		finish()
		return
	_placed()
	await _fix_one()
	await _tidy()
	await _batch()
	await _gather()
	await _not_on_head()
	await _not_mine()
	await _talk()
	_bubble_edge()
	await _replies()
	await _patch(src)
	await _saving()
	await _areas(src)
	await _file_wins(src)
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ УСТАВ

func _charter(src: String) -> void:
	var r: Dictionary = WorldPack.parse(src)
	var k: Dictionary = (r["pack"] as Dictionary).get("keeper", {})
	ok("файл мира с уставом разобран без ошибок и предупреждений", bool(r["ok"]) and (r["errors"] as Array).is_empty()
			and (r["warnings"] as Array).is_empty(), "%s %s" % [str(r["errors"]), str(r["warnings"])])
	ok("устав: имя, вид, постройки, темп, сумка, стартовый запас и фразы на пять случаев; подвоза нет",
			String(k.get("name", "")) == "Попрыгун" and k.get("look") == [7, 5, 1, 0]
			and k.get("keeps") == ["Беседка", "Батут"] and is_equal_approx(float(k.get("pace", 0.0)), 2.0)
			and int(k.get("carry", 0)) == 8 and not k.has("supply") and int(k.get("kit", -1)) == 0
			and (k.get("stock", []) as Array).size() == 4 and (k.get("phrases", {}) as Dictionary).size() == 5, str(k.keys()))
	var j: Dictionary = JSON.parse_string(src)
	# Бесплатного подвоза нет: ключ supply из старого файла — предупреждение. Запас — конечный:
	# в нём можно назвать и блок без своего предмета, если он падает с тайла (железный блок).
	var old_file: Dictionary = j.duplicate(true)
	old_file["keeper"]["supply"] = 12
	var iron: Dictionary = j.duplicate(true)
	iron["keeper"]["stock"] = [["IRON_BLOCK", 30], ["LOG", 4]]
	iron["keeper"]["kit"] = 2
	var junk: Dictionary = j.duplicate(true)
	junk["keeper"]["stock"] = [["ВОЗДУХ", 5]]
	var w_old: Array = WorldPack.parse(JSON.stringify(old_file))["warnings"]
	var r_iron: Dictionary = WorldPack.parse(JSON.stringify(iron))
	var e_junk: Array = WorldPack.parse(JSON.stringify(junk))["errors"]
	ok("запас конечный: supply из старого файла — предупреждение; в запасе годится железный блок; номер запаса kit; чужой предмет — ошибка",
			w_old.size() == 1 and String(w_old[0]).contains("supply") and bool(r_iron["ok"])
			and r_iron["pack"]["keeper"]["stock"] == [[IDs.I.IRON_BLOCK, 30], [IDs.I.LOG, 4]] and int(r_iron["pack"]["keeper"]["kit"]) == 2
			and e_junk.size() == 1 and String(e_junk[0]).contains("«ВОЗДУХ»"), "%s | %s | %s" % [str(w_old), str(r_iron["errors"]), str(e_junk)])
	ok("чего стоит блок: земля — глина, железный блок и песчаник — то, что с них падает; даром — только то, с чего не падает ничего",
			KeeperRules.cost_item(IDs.T.GRASS) == IDs.I.CLAY and KeeperRules.cost_item(IDs.T.DIRT) == IDs.I.CLAY
			and KeeperRules.cost_item(IDs.T.IRON_BLOCK) == IDs.I.IRON_BLOCK and KeeperRules.cost_item(IDs.T.SANDSTONE) == IDs.I.STONE
			and KeeperRules.cost_item(IDs.T.LOG) == IDs.I.LOG and KeeperRules.cost_item(IDs.T.STEEL) == IDs.I.NONE
			and KeeperRules.cost_item(IDs.T.AIR) == IDs.I.NONE)
	var no_name: Dictionary = j.duplicate(true)
	(no_name["keeper"] as Dictionary).erase("name")
	var foreign: Dictionary = j.duplicate(true)
	no_name["keeper"]["keeps"] = []
	foreign["keeper"]["keeps"] = ["Маяк"]
	var huge: Dictionary = j.duplicate(true)
	huge["keeper"]["areas"] = [{"name": "Всё", "rect": [0, 0, 200, 100]}]
	var e1: Array = WorldPack.parse(JSON.stringify(no_name))["errors"]
	var e2: Array = WorldPack.parse(JSON.stringify(foreign))["errors"]
	var e3: Array = WorldPack.parse(JSON.stringify(huge))["errors"]
	ok("кривой устав — ошибки словами: нет имени, чужая постройка, области больше, чем удержать",
			e1.size() == 1 and String(e1[0]).contains("имя") and e2.size() == 1 and String(e2[0]).contains("«Маяк»")
			and String(e2[0]).contains("Беседка") and e3.size() == 1 and String(e3[0]).contains("клеток"),
			"%s | %s | %s" % [str(e1), str(e2), str(e3)])
	var bare: Dictionary = j.duplicate(true)
	bare.erase("keeper")
	var plain: Dictionary = WorldPack.parse(JSON.stringify(bare))
	ok("файл без раздела keeper — мир без хранителя, без замечаний", bool(plain["ok"])
			and ((plain["pack"] as Dictionary)["keeper"] as Dictionary).is_empty() and (plain["warnings"] as Array).is_empty())
	ok("фразы: чего нет в уставе — словами по умолчанию; вид — число для Avatar",
			KeeperRules.phrases({}, "wait") == KeeperRules.DEFAULT_PHRASES["wait"]
			and KeeperRules.phrases(k, "hello").size() == 2 and KeeperRules.look(k) == Profile.Look.pack(PackedInt32Array([7, 5, 1, 0]))
			and KeeperRules.same(IDs.T.GRASS, IDs.T.DIRT) and not KeeperRules.same(IDs.T.STONE, IDs.T.DIRT)
			and KeeperRules.item_for(IDs.T.LOG) == IDs.I.LOG and KeeperRules.item_for(IDs.T.GRASS) == IDs.I.NONE)


# ------------------------------------------------------------------ ПОСТ И ЭТАЛОН

func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _chest_count(id: int) -> int:
	var box: Chest = _post.chest()
	return chest_count(box, id) if box != null else -1


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _placed() -> void:
	var box: Chest = _post.chest()
	var hut: Rect2i = _rect(0)
	ok("пост хранителя и его сундук стоят рядом, на земле у беседки", box != null and box.cell == _post.cell + Vector2i(1, 0)
			and DB.tile_solid(World.get_tile(_post.cell.x, _post.cell.y + 1)) and absi(_post.cell.x - hut.position.x) <= 12
			and not hut.has_point(_post.cell), "пост %s, беседка %s" % [str(_post.cell), str(hut)])
	ok("в сундуке — запас устава; пост и сундук забрать нельзя", _chest_count(IDs.I.LOG) == 16
			and _chest_count(IDs.I.GLASS) == 24 and _chest_count(IDs.I.STONE) == 24 and _chest_count(IDs.I.RUBBER) == 16
			and _post.permanent and box.permanent and _post.pickup_denied() != "")
	var bp: Dictionary = _post.blueprint()
	var pad: Rect2i = _rect(1)
	# Площадку порта (keeper.port, сценарий port) он держит тоже: её клетки — сверх построек.
	var dock: int = KeeperPost.port_rect().get_area() if World.port_cell.x >= 0 else 0
	ok("эталон: клетки беседки, батута и площадки порта; мир с ним совпадает",
			bp.size() == hut.get_area() - 2 + pad.get_area() + dock and dock > 0
			and int(bp[hut.position + Vector2i(0, 2)]) == IDs.T.LOG and int(bp[hut.position + Vector2i(4, 3)]) == IDs.T.AIR
			and int(bp[pad.position + Vector2i(3, 1)]) == IDs.T.RUBBER and not bp.has(hut.position)
			and KeeperRules.faults(bp, _post.cell, 8).is_empty(), "клеток %d, из них порт %d" % [bp.size(), dock])
	ok("котик-хранитель стоит у поста и зовётся по уставу", _post.keeper_name() == "Попрыгун"
			and _post.state == KeeperPost.St.HOME and _post.keeper_world_pos().distance_to(_post.global_position) < 24.0)


# ------------------------------------------------------------------ ПОЧИНКА

func _fix_one() -> void:
	var c: Vector2i = _rect(0).position + Vector2i(0, 3)
	var logs0: int = _chest_count(IDs.I.LOG)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var went: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 6.0)
	ok("сломали бревно беседки: хранитель взял бревно из сундука и пошёл; говорит, что чинит", went
			and _post.carry_tile == IDs.T.LOG and _chest_count(IDs.I.LOG) == logs0 - 1 and _post.trip_cells == c - _post.cell
			and KeeperRules.phrases(WorldPack.keeper(), "fix").has(_post.say_text) and _post.path_cells() > 0,
			"в сундуке %d, говорит «%s», дорога %d клеток" % [_chest_count(IDs.I.LOG), _post.say_text, _post.path_cells()])
	var away: bool = await wait_until(func() -> bool:
		return _post.keeper_world_pos().distance_to(_post.global_position) > 40.0, 6.0)
	ok("идёт по земле к беседке, а не стоит у поста", away)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.LOG, WAIT)
	ok("дошёл и поставил бревно на место", fixed and _post.fixed == 1 and _post.tidied == 0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("вернулся к посту и сказал, что порядок", home and KeeperRules.phrases(WorldPack.keeper(), "done").has(_post.say_text)
			and _post.trips == 1 and _chest_count(IDs.I.LOG) == logs0 - 1, "«%s»" % _post.say_text)


func _tidy() -> void:
	var c: Vector2i = _rect(0).position + Vector2i(4, 3)
	var stone0: int = _chest_count(IDs.I.STONE)
	World.set_tile(c.x, c.y, IDs.T.STONE)
	var gone: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.AIR, WAIT)
	ok("чужой камень посреди беседки хранитель снял", gone and _post.tidied == 1)
	var home: bool = await wait_until(_calm, WAIT)
	ok("и унёс в свой сундук: камней стало на один больше", home and _chest_count(IDs.I.STONE) == stone0 + 1,
			"было %d, стало %d" % [stone0, _chest_count(IDs.I.STONE)])


func _batch() -> void:
	var hut: Rect2i = _rect(0)
	var cells: Array = []
	for dx in range(2, 7):
		cells.append(hut.position + Vector2i(dx, 0))
	var trips0: int = _post.trips
	var fixed0: int = _post.fixed
	var glass0: int = _chest_count(IDs.I.GLASS)
	for c in cells:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	var whole: Callable = func() -> bool:
		for c in cells:
			if World.get_tile_v(c) != IDs.T.GLASS:
				return false
		return true
	var done: bool = await wait_until(whole, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("пять стёкол крыши починил одной ходкой, по блоку", done and home and _post.trips == trips0 + 1
			and _post.fixed == fixed0 + 5 and _chest_count(IDs.I.GLASS) == glass0 - 5,
			"ходок %d, починил %d, стёкол в сундуке %d" % [_post.trips - trips0, _post.fixed - fixed0, _chest_count(IDs.I.GLASS)])


# ------------------------------------------------------------------ ЗАПАС

func _empty(id: int) -> void:
	var box: Chest = _post.chest()
	for s in box.slots:
		if not s.is_empty() and s.id == id:
			s.take(s.count)


func _gather() -> void:
	# Резину не накопать и не срубить: из воздуха она не берётся — он ждёт, пока принесут.
	var c: Vector2i = _rect(1).position + Vector2i(2, 1)
	_empty(IDs.I.RUBBER)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 6.0)
	ok("резины в сундуке нет, а самому её не добыть: хранитель ждёт и говорит об этом, с места не уходит", waits
			and KeeperRules.phrases(WorldPack.keeper(), "wait").has(_post.say_text) and World.get_tile_v(c) == IDs.T.AIR
			and _post.keeper_world_pos().distance_to(_post.global_position) < 24.0 and _post.status_line().contains("добыть их негде"),
			"«%s»" % _post.say_text)
	# Ждёт блоков и встречает героя: после «Привет» — и о деле, когда облачко погаснет (#908). Раньше
	# следующая фраза о нужде была только через WAIT_SAY_EVERY, и при встрече он о ней молчал.
	_stand(-9)
	_post._greeted.clear()
	_post._chat_until = 0.0
	_post.say_t = 0.0
	var hi: bool = await wait_until(func() -> bool:
		return _post.say_case == WorldPack.KEEPER_CASES.find("hello") and _post.say_t > 0.0, 4.0)
	var then_wait: bool = await wait_until(func() -> bool:
		return _post.say_case == WorldPack.KEEPER_CASES.find("wait") and _post.say_t > 0.0, KeeperPost.SAY_TIME + 4.0)
	ok("ждёт блоков, а к нему подошли: сначала «Привет», потом — что ждёт блоков в сундук", hi and then_wait
			and KeeperRules.phrases(WorldPack.keeper(), "wait").has(_post.say_text) and _post.state == KeeperPost.St.WAIT,
			"привет %s, о деле %s: «%s»" % [hi, then_wait, _post.say_text])
	await wait(6.0)
	var still: bool = World.get_tile_v(c) == IDs.T.AIR and _chest_count(IDs.I.RUBBER) == 0
	_post.chest().receive_item(IDs.I.RUBBER, 3)
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.RUBBER, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("бесплатного подвоза нет: ждёт сколько угодно; игрок положил резину в его сундук — починил", still and fixed and home
			and _chest_count(IDs.I.RUBBER) == 2, "резины осталось %d" % _chest_count(IDs.I.RUBBER))
	# Камень он добывает сам, как игрок: копает в своей шахте под постом.
	var s: Vector2i = _rect(0).position + Vector2i(4, 5)
	_empty(IDs.I.STONE)
	var mine: Rect2i = KeeperRules.mine_rect(_post.cell)
	var rock0: int = KeeperRules.mine_count(_post.cell, IDs.I.STONE, _post.blueprint())
	var dug0: int = _post.dug
	World.set_tile(s.x, s.y, IDs.T.AIR)
	var went: bool = await wait_until(func() -> bool: return _post.job == KeeperPost.Job.DIG and _post.state != KeeperPost.St.HOME, 6.0)
	var said: String = _post.say_text
	var at: Vector2i = _post.cell + _post.trip_cells
	ok("камня в сундуке нет — идёт копать сам: говорит об этом, цель — порода в его шахте под постом", went and rock0 > 0
			and KeeperRules.phrases(WorldPack.keeper(), "dig").has(said) and mine.has_point(at) and mine.position.y == _post.cell.y + 2
			and _post.status_line().contains("копает в своей шахте"), "«%s», клетка %s, шахта %s, камня в ней %d" % [said, str(at), str(mine), rock0])
	fixed = await wait_until(func() -> bool: return World.get_tile_v(s) == IDs.T.STONE, 60.0)
	home = await wait_until(_calm, WAIT)
	ok("накопал камня и починил пол беседки: в шахте камня стало меньше ровно на выкопанное, пол под постом цел, в сундуке лишнего нет",
			fixed and home and _post.dug == dug0 + 1 and KeeperRules.mine_count(_post.cell, IDs.I.STONE, _post.blueprint()) == rock0 - 1
			and World.get_tile_v(at) == IDs.T.AIR and DB.tile_solid(World.get_tile(_post.cell.x, _post.cell.y + 1))
			and _chest_count(IDs.I.STONE) == 0 and _post.job == KeeperPost.Job.FIX,
			"выкопано %d, камня в шахте %d" % [_post.dug - dug0, KeeperRules.mine_count(_post.cell, IDs.I.STONE, _post.blueprint())])
	# Брёвна — с дерева: срубит ближнее взрослое дикое (оно вырастет снова — уже его деревом) и
	# принесёт, что с него упало. Дерево, которое посадил игрок, — ещё ближе, но его он не рубит.
	var l: Vector2i = _rect(0).position + Vector2i(0, 3)
	_empty(IDs.I.LOG)
	var wild: Plant = World.add_planted("apple", _post.cell.x - 2, _post.cell.y + 1, -1.0)
	var kids: Plant = World.add_planted("apple", _post.cell.x - 1, _post.cell.y + 1, -1.0, 0, "Аня")
	# Нашивка хранителя вышита целиком: его ДНК — с неё.
	_post.patch_done = Atelier.used(_post.patch_drawing())
	var own: int = _post.own_dna()
	var grown0: int = _grown_trees()
	var chopped0: int = _post.chopped
	World.set_tile(l.x, l.y, IDs.T.AIR)
	went = await wait_until(func() -> bool: return _post.job == KeeperPost.Job.CHOP, 6.0)
	var chop_line: String = _post.status_line()
	fixed = await wait_until(func() -> bool: return World.get_tile_v(l) == IDs.T.LOG, 90.0)
	home = await wait_until(_calm, WAIT)
	ok("брёвен в сундуке нет — срубил дерево: взрослых деревьев стало на одно меньше, бревно на месте, остальные брёвна — в сундуке",
			went and chop_line.contains("рубит дерево") and fixed and home and _post.chopped == chopped0 + 1
			and _grown_trees() == grown0 - 1 and _chest_count(IDs.I.LOG) >= 1,
			"срублено %d, взрослых деревьев %d → %d, брёвен в сундуке %d" % [_post.chopped - chopped0, grown0, _grown_trees(), _chest_count(IDs.I.LOG)])
	ok("на месте срубленного он посадил своё дерево: росток с ДНК его нашивки и табличкой «посадил котик Попрыгун»; дерево, которое посадила Аня, цело",
			own != Dna.NONE and own == Dna.with_coat(Dna.from_patch(_post.patch_drawing()),
					Avatar.resolve(KeeperRules.look(_post.rules()), Profile.Look.COLOR)) and Dna.coat(own) >= 0
			and not bool(wild.call("grown")) and wild.born >= 0.0
			and wild.dna == own and wild.by == _post.keeper_name() and wild.by_text() == "посадил котик Попрыгун"
			and bool(kids.call("grown")) and kids.by == "Аня" and kids.alive,
			"ДНК %d (его %d), табличка «%s», у Ани выросло %s" % [wild.dna, own, wild.by_text(), str(bool(kids.call("grown")))])
	var spec: Array = World.plant_specs()[World.plants.find(wild)]
	ok("его дерево — в записи растения: ДНК шестым полем, имя седьмым (сеть и сохранение)",
			spec.size() == 7 and int(spec[5]) == own and String(spec[6]) == _post.keeper_name(), str(spec))
	# Дальше сценарию снова нужен полный сундук: как в начале.
	for e in [[IDs.I.LOG, 16], [IDs.I.STONE, 24], [IDs.I.RUBBER, 16]]:
		_empty(int(e[0]))
		_post.chest().receive_item(int(e[0]), int(e[1]))


## Сколько в мире взрослых деревьев, которые рубят.
func _grown_trees() -> int:
	var n: int = 0
	for i in World.plants.size():
		if is_instance_valid(World.plants[i]) and Game.plant_fellable(i) and bool(World.plants[i].call("grown")):
			n += 1
	return n


# ------------------------------------------------------------------ ИГРОК РЯДОМ

func _not_on_head() -> void:
	var hut: Rect2i = _rect(0)
	var c: Vector2i = hut.position + Vector2i(0, 4)
	var above: Vector2i = c + Vector2i(0, -1)
	# Герой встаёт в проём двух выбитых брёвен: блок на голову ему не поставят.
	World.set_tile(c.x, c.y, IDs.T.AIR)
	World.set_tile(above.x, above.y, IDs.T.AIR)
	player.global_position = World.cell_to_world(c) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO
	var came: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.FIX, WAIT)
	await wait(2.5)
	var spared: bool = World.get_tile_v(c) == IDs.T.AIR and World.get_tile_v(above) == IDs.T.AIR
	ok("герой стоит в выбитом проёме: хранитель пришёл, но блоки на него не ставит", came and spared,
			"герой в клетке %s" % str(World.world_to_cell(player.global_position)))
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-48.0, -3.0)
	player.vel = Vector2.ZERO
	var fixed: bool = await wait_until(func() -> bool:
		return World.get_tile_v(c) == IDs.T.LOG and World.get_tile_v(above) == IDs.T.LOG, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("герой ушёл — брёвна встали на место", fixed and home)


func _not_mine() -> void:
	var hut: Rect2i = _rect(0)
	var out_c: Vector2i = Vector2i(hut.end.x + 2, hut.end.y - 2)
	var in_c: Vector2i = hut.position + Vector2i(2, 4)
	var trips0: int = _post.trips
	World.set_tile(out_c.x, out_c.y, IDs.T.STONE)
	var lamp: bool = MachineBase.place_machine("Chest", in_c)
	await wait(SCAN * 2.5)
	ok("блок игрока рядом с беседкой и его сундук внутри неё хранитель не трогает", lamp and _post.trips == trips0
			and World.get_tile_v(out_c) == IDs.T.STONE and World.machines.get(in_c) is Chest and _post.state == KeeperPost.St.HOME)
	World.set_tile(out_c.x, out_c.y, IDs.T.AIR)
	remove_machine(in_c)


const SCAN: float = KeeperPost.SCAN_EVERY


## Поставить героя на землю в колонке x (клетки от таблички): рельеф слева от неё неровный.
func _stand(dx: int) -> void:
	var x: int = _post.cell.x + dx
	var y: int = World._keeper_floor(x)
	player.global_position = World.cell_to_world(Vector2i(x, y)) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO


## Сколько строк соседа сейчас в уведомлениях («Попрыгун: …» — как строка чата от игрока).
func _chat_notes() -> int:
	var n: int = 0
	for note in UI.hud.notes:
		if String(note.get("text", "")).begins_with("Попрыгун: "):
			n += 1
	return n


## Облачко у края экрана (#908): говорящий у края кадра — плашка сдвигается внутрь, хвостик
## остаётся под ней; посреди экрана облачко на месте.
func _bubble_edge() -> void:
	var probe := Node2D.new()
	scene.add_child(probe)
	var view: Rect2 = probe.get_viewport_rect()
	var to_world: Transform2D = probe.get_viewport().get_canvas_transform().affine_inverse()
	var lines: PackedStringArray = SpeechBubble.wrap("Положишь блоков в мой сундук — починю.", KeeperPost.SAY_COLS)
	var r: Rect2 = SpeechBubble.rect(lines, -20.0)
	var room: float = r.size.x * 0.5 - 4.0
	probe.global_position = to_world * Vector2(view.position.x + 30.0, view.get_center().y)
	var left: float = SpeechBubble.screen_shift(probe, r)
	var left_edge: float = (probe.get_global_transform_with_canvas() * (r.position + Vector2(left, 0.0))).x
	probe.global_position = to_world * view.get_center()
	var mid: float = SpeechBubble.screen_shift(probe, r)
	probe.global_position = to_world * Vector2(view.end.x - 30.0, view.get_center().y)
	var right: float = SpeechBubble.screen_shift(probe, r)
	var right_edge: float = (probe.get_global_transform_with_canvas() * (r.end + Vector2(right, 0.0))).x
	probe.global_position = to_world * Vector2(view.position.x + 1.0, view.get_center().y)
	var corner: float = SpeechBubble.screen_shift(probe, r)
	probe.queue_free()
	ok("облачко у края экрана сдвинуто внутрь кадра, посреди экрана — на месте, хвостик всегда под плашкой",
			left > 0.0 and left_edge >= view.position.x + SpeechBubble.SCREEN_EDGE - 0.5 and mid == 0.0
			and right < 0.0 and right_edge <= view.end.x - SpeechBubble.SCREEN_EDGE + 0.5 and corner <= room + 0.01,
			"сдвиг %.1f / %.1f / %.1f, у самого края %.1f из %.1f" % [left, mid, right, corner, room])


func _talk() -> void:
	var k: Dictionary = WorldPack.keeper()
	var nick0: String = player.nick
	player.nick = "Кира"
	NetChat.solo_setting = ChatRules.Mode.TEXT
	var hello: Array = []
	for s in KeeperRules.phrases(k, "hello"):
		hello.append(KeeperRules.fill(String(s), "Кира"))
	ok("фразы: «{nick}» — имя того, к кому он обращается; не к кому — уходит вместе с запятой",
			KeeperRules.fill("Привет, {nick}! Заходи.", "Кира") == "Привет, Кира! Заходи."
			and KeeperRules.fill("Привет, {nick}! Заходи.", "") == "Привет! Заходи."
			and KeeperRules.fill("{nick}, смотри, батут!", "") == "Смотри, батут!"
			and KeeperRules.fill("Чиню.", "Кира") == "Чиню." and String(hello[0]).begins_with("Привет, Кира!"), str(hello))
	# Героя не видно — молчит.
	_stand(-int(KeeperPost.SEE_DIST / float(World.TILE)) - 6)
	_post._hello_t = 0.0
	_post.say_t = 0.0
	_post._chat_until = 0.0
	_post._greeted.clear()
	_post.say_n = _post.cell.x % 2   # первой пойдёт фраза с именем
	UI.hud.notes = []
	var lines0: int = _post.chat_lines
	await wait(1.0)
	ok("героя не видно — сосед молчит и в чат не пишет", _post.say_t <= 0.0 and _post.chat_lines == lines0
			and _chat_notes() == 0)
	# Увидел: здоровается по имени — облачком над собой и строкой в чат, как игрок.
	_stand(-9)
	var greeted: bool = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 1, 5.0)
	ok("увидел героя — здоровается по имени: облачко над ним и строка в чате, как от игрока", greeted
			and _post.say_text == String(hello[0]) and _post.say_t > 0.0 and _post.say_nick == "Кира"
			and note_has("Попрыгун: " + String(hello[0])) and _chat_notes() == 1,
			"«%s», строк в чате %d" % [_post.say_text, _post.chat_lines - lines0])
	# Не частит: ушёл и вернулся — второй раз в чат не здоровается.
	_stand(-int(KeeperPost.SEE_DIST / float(World.TILE)) - 6)
	await wait(0.5)
	_post.say_t = 0.0
	_post._chat_until = 0.0
	_stand(-9)
	await wait(1.5)
	ok("ушёл и вернулся — в чат второй раз не здоровается", _post.chat_lines == lines0 + 1 and _chat_notes() == 1)
	# У самой таблички — облачко (как раньше), но не строка в чат.
	_post._hello_t = 0.0
	_post.say_t = 0.0
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-24.0, -3.0)
	player.vel = Vector2.ZERO
	var bubble: bool = await wait_until(func() -> bool: return hello.has(_post.say_text) and _post.say_t > 0.0, 5.0)
	ok("герой подошёл к табличке — здоровается облачком, а в чат одно и то же не пишет", bubble
			and _post.chat_lines == lines0 + 1, "«%s»" % _post.say_text)
	var said: String = _post.say_text
	await wait(1.0)
	ok("и не повторяет приветствие каждую секунду", _post.say_text == said and _post._hello_t > 10.0)
	# О деле — в чат, но редко: первая поломка при игроке — строкой, «готово» — только облачком,
	# вторая поломка подряд — только облачком.
	var c: Vector2i = _rect(0).position + Vector2i(0, 3)
	_post._chat_until = 0.0
	_post._case_until.clear()   # о починках он уже писал выше, пока герой стоял у беседки
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var wrote: bool = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 2, 6.0)
	ok("сломали при нём блок — пишет в чат, что чинит", wrote and KeeperRules.phrases(k, "fix").has(_post.say_text)
			and note_has("Попрыгун: " + _post.say_text), "«%s», строк %d" % [_post.say_text, _post.chat_lines - lines0])
	var home: bool = await wait_until(_calm, WAIT)
	ok("«готово» говорит только облачком", home and KeeperRules.phrases(k, "done").has(_post.say_text)
			and _post.chat_lines == lines0 + 2, "«%s»" % _post.say_text)
	_post._chat_until = 0.0   # общий перерыв прошёл, а перерыв «чиню» — ещё нет
	World.set_tile(c.x, c.y, IDs.T.AIR)
	var went: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 6.0)
	ok("вторая поломка подряд — облачко есть, строки в чате нет: о деле он пишет редко", went
			and KeeperRules.phrases(k, "fix").has(_post.say_text) and _post.chat_lines == lines0 + 2
			and float(_post._case_until.get("fix", 0.0)) > _post._clock + 200.0)
	await wait_until(_calm, WAIT)
	# Чат выключен в настройках устройства — строки нет, облачко остаётся.
	NetChat.solo_setting = ChatRules.Mode.OFF
	_post._chat_until = 0.0
	_post._case_until.clear()
	World.set_tile(c.x, c.y, IDs.T.AIR)
	went = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 6.0)
	ok("чат выключен в настройках — в чат не пишет, облачко остаётся", went and _post.chat_lines == lines0 + 2
			and _post.say_t > 0.0 and _post._chat_until <= _post._clock)
	await wait_until(_calm, WAIT)
	# «Не слушать» работает и для соседа: он сказал, а у игрока строки нет.
	NetChat.solo_setting = ChatRules.Mode.TEXT
	NetChat.muted["Попрыгун"] = true
	UI.hud.notes = []
	_post._chat_until = 0.0
	_post._case_until.clear()
	World.set_tile(c.x, c.y, IDs.T.AIR)
	wrote = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 3, 6.0)
	ok("сосед в списке «не слушать» — его строки у игрока нет", wrote and _chat_notes() == 0)
	NetChat.muted.erase("Попрыгун")
	NetChat.solo_setting = -1
	await wait_until(_calm, WAIT)
	player.nick = nick0
	# Слова: для игрока он не «хранитель».
	var port_board = World.machines.get(World.port_board)
	var shown: Array = [_post.logic_hint(), _post.status_line(), _post.pickup_denied(),
			String(port_board.pickup_denied()) if port_board != null else "",
			String(WorldPack.data.get("description", "")), JSON.stringify(WorldPack.data.get("lore", {})),
			JSON.stringify(k.get("phrases", {})), JSON.stringify(KeeperRules.DEFAULT_PHRASES)]
	var named: bool = false
	for s in shown:
		named = named or String(s).to_lower().contains("хранител")
	ok("в подсказке, на табличке, на доске порта, в описании мира и во фразах слова «хранитель» нет", not named
			and _post.logic_hint().begins_with("Попрыгун") and _post.pickup_denied().contains("Попрыгун"), str(shown.slice(0, 4)))
	ok("строка о том, чем он занят и сколько сделал; у таблички E открывает хронику мира (сценарий chronicle)",
			_post.status_line().contains("Попрыгун") and _post.status_line().contains("Починено блоков: %d" % _post.fixed)
			and _post.logic_hint().contains("[E] — хроника мира"), _post.status_line())
	# На миникарте он — точка, как товарищ по игре.
	UI.hud._team_t = 0.0
	await wait(0.3)
	var dots: PackedInt32Array = UI.hud._team_dots
	ok("на миникарте сосед — точка цвета его скафандра, хотя играем одни", dots.size() == 3
			and dots[2] == KeeperRules.look(k) and UI.hud.team_mates.is_empty(), str(dots))


# ------------------------------------------------------------------ ОТВЕТЫ В ЧАТЕ

func _phrase(text: String) -> int:
	return ChatRules.PHRASES.find(text)


## Готовые фразы чата он слышит и отвечает на них, как ответил бы игрок. В одиночной игре
## чата нет — тут фразу «говорит» сам сценарий (по сети это делает NetChat, сценарий mp_keeper).
func _replies() -> void:
	var nick0: String = player.nick
	player.nick = "Кира"
	NetChat.solo_setting = ChatRules.Mode.TEXT
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-24.0, -3.0)
	player.vel = Vector2.ZERO
	UI.hud.notes = []
	_post._reply_until = 0.0
	var lines0: int = _post.chat_lines
	_post.hear(player, _phrase("Спасибо!"))
	ok("ответ не мгновенный: сначала он «набирает»", _post._reply_to == player and _post.chat_lines == lines0)
	var answered: bool = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 1, 4.0)
	ok("на «Спасибо!» отвечает «Мяу!» — облачком и строкой чата, той же готовой фразой, что есть у всех", answered
			and _post.say_text == "Мяу!" and _post.say_case == KeeperPost.CASE_READY and note_has("Попрыгун: Мяу!"),
			"«%s»" % _post.say_text)
	_post.hear(player, _phrase("Мяу!"))
	await wait(KeeperPost.REPLY_DELAY + 1.0)
	ok("сразу на вторую фразу не отвечает: не чаще раза в %d с" % int(KeeperPost.REPLY_GAP),
			_post.chat_lines == lines0 + 1 and _post._reply_to == null)
	# «Привет!»: с этим героем он уже здоровался — отвечает просто «Привет!».
	_post._reply_until = 0.0
	_post.hear(player, _phrase("Привет!"))
	answered = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 2, 4.0)
	ok("на «Привет!» того, с кем уже здоровался, отвечает коротко — «Привет!»", answered and _post.say_text == "Привет!",
			"«%s»" % _post.say_text)
	# С кем ещё не здоровался — приветствием из устава, по имени.
	_post._reply_until = 0.0
	_post._greeted.clear()
	_post.hear(player, _phrase("Привет!"))
	answered = await wait_until(func() -> bool: return _post.chat_lines == lines0 + 3, 4.0)
	ok("на «Привет!» нового знакомого — приветствием из устава, по имени", answered
			and _post.say_text.begins_with("Привет, Кира!") and _post._greeted.has("Кира"), "«%s»" % _post.say_text)
	# Фраза без ответа и герой далеко — молчит.
	_post._reply_until = 0.0
	_post.hear(player, _phrase("Нет"))
	var deaf: bool = _post._reply_to == null
	_stand(-int(KeeperPost.HEAR_DIST / float(World.TILE)) - 6)
	_post.hear(player, _phrase("Спасибо!"))
	ok("на фразу, на которую нечего ответить, и на слова издалека — молчит", deaf and _post._reply_to == null
			and _post.chat_lines == lines0 + 3)
	player.global_position = World.cell_to_world(_post.cell) + Vector2(-24.0, -3.0)
	player.vel = Vector2.ZERO
	player.nick = nick0
	NetChat.solo_setting = -1


# ------------------------------------------------------------------ НАШИВКА

## Нашивка на грудке: он вышивает её, как игрок в ателье, — ниток столько, сколько заработал.
func _patch(src: String) -> void:
	var k: Dictionary = WorldPack.keeper()
	var list: Array = KeeperRules.patches(k)
	ok("устав: три нашивки — схемы ателье «лапка», «радуга» и «звезда»", list.size() == 3
			and list[0] == Atelier.guide_cells(4) and list[1] == Atelier.guide_cells(5) and list[2] == Atelier.guide_cells(1))
	var j: Dictionary = JSON.parse_string(src)
	var own: Dictionary = j.duplicate(true)
	own["keeper"]["patches"] = [["........", ".4....4.", "........", "...66...", "........", ".5....5.", "..5555.."], "Котик"]
	var r_own: Dictionary = WorldPack.parse(JSON.stringify(own))
	var own_list: Array = KeeperRules.patches(r_own["pack"]["keeper"])
	var bad: Dictionary = j.duplicate(true)
	bad["keeper"]["patches"] = ["дракон", ["...", "..."], ["........", "....z...", "........", "........", "........", "........", "........"]]
	var e_bad: Array = WorldPack.parse(JSON.stringify(bad))["errors"]
	var none: Dictionary = j.duplicate(true)
	none["keeper"]["patches"] = []
	var auto: Dictionary = j.duplicate(true)
	(auto["keeper"] as Dictionary).erase("patches")
	var auto_list: Array = KeeperRules.patches(WorldPack.parse(JSON.stringify(auto))["pack"]["keeper"])
	ok("нашивки в уставе: свой рисунок рядами и схема по имени; кривые — ошибки словами; [] — без нашивки; нет ключа — все схемы ателье",
			bool(r_own["ok"]) and own_list.size() == 2 and Atelier.used(own_list[0]) == 10 and int(own_list[0][1 * Atelier.W + 1]) == 4
			and own_list[1] == Atelier.guide_cells(7)
			and e_bad.size() == 3 and String(e_bad[0]).contains("«дракон»") and String(e_bad[0]).contains("сердечко")
			and String(e_bad[1]).contains("рядов") and String(e_bad[2]).contains("«z»")
			and KeeperRules.patches(WorldPack.parse(JSON.stringify(none))["pack"]["keeper"]).is_empty()
			and auto_list.size() == Atelier.guide_count(), "%s | %d" % [str(e_bad), auto_list.size()])
	# Нитки: подарок, по нитке за четыре блока работы и по две за смену.
	var fixed0: int = _post.fixed
	var tidied0: int = _post.tidied
	var day0: int = Game.day_number
	_post.fixed = 0
	_post.tidied = 0
	Game.day_number = 1
	var gift: bool = _post.threads() == Atelier.GIFT
	_post.fixed = 9
	_post.tidied = 3
	var worked: bool = _post.threads() == Atelier.GIFT + 3
	Game.day_number = 4
	ok("нитки: подарок — как игроку, по нитке за четыре блока работы и по две за прожитую смену; больше холста не нужно",
			gift and worked and _post.threads() == Atelier.GIFT + 3 + 6
			and (func() -> bool:
				_post.fixed = 100000
				return _post.threads() == Atelier.CELLS).call(), "ниток %d" % _post.threads())
	# Шьёт по клетке, пока хватает ниток.
	_post.fixed = 0
	_post.tidied = 0
	Game.day_number = 1
	_post.patch_no = 0
	_post.patch_done = 0
	_post.patch_day = 0
	var total: int = Atelier.used(list[0])
	for i in 3:
		_post._stitch_t = 0.0
		await wait(0.15)
	ok("шьёт по клетке: три стежка — три клетки «лапки» на грудке, ряд за рядом", _post.patch_done == 3
			and Atelier.used(KeeperRules.patch_cells(list[0], 3)) == 3 and not _post.patch_runs().is_empty()
			and _post.patch_drawing() == list[0], "вышито %d" % _post.patch_done)
	_post.patch_done = Atelier.GIFT
	_post._stitch_t = 0.0
	await wait(0.15)
	var stuck: bool = _post.patch_done == Atelier.GIFT
	_post.fixed = KeeperPost.PATCH_WORK
	_post._stitch_t = 0.0
	await wait(0.15)
	ok("нитки кончились — не шьёт; починил четыре блока — ещё нитка и ещё клетка", stuck
			and _post.patch_done == Atelier.GIFT + 1, "вышито %d из %d, ниток %d" % [_post.patch_done, total, _post.threads()])
	# Последняя клетка: рисунок готов — говорит об этом; носит PATCH_WEAR смен и берётся за следующий.
	_post.fixed = 100000
	_post.patch_done = total - 1
	_post.say_t = 0.0
	_post._stitch_t = 0.0
	await wait(0.15)
	ok("последний стежок — нашивка готова, и он об этом говорит", _post.patch_done == total and _post.patch_day == 1
			and KeeperRules.phrases(k, "patch").size() == 2
			and (_post.say_text.contains("ашивк")), "«%s»" % _post.say_text)
	_post._stitch_t = 0.0
	await wait(0.15)
	var worn: bool = _post.patch_no == 0 and _post.patch_done == total
	Game.day_number = 1 + KeeperPost.PATCH_WEAR
	_post._stitch_t = 0.0
	await wait(0.15)
	ok("готовую нашивку носит две смены, потом распарывает и берётся за следующую — «радугу»", worn
			and _post.patch_no == 1 and _post.patch_done == 0 and _post.patch_drawing() == list[1] and _post.patch_runs().is_empty())
	# Клиенту нашивка идёт двумя байтами в хвосте состояния, сохранение её помнит.
	_post.patch_done = 7
	var tail: PackedByteArray = _post.net_state()
	# За нашивкой в хвосте — номер постройки библиотеки (сценарий inventor; тут её нет) и то,
	# чего он ждёт от игроков (сценарий chronicle).
	var o: int = tail.size() - KeeperPost.NET_TAIL
	ok("нашивка в хвосте состояния: номер рисунка и число стежков", o >= 0
			and int(tail[o + 10]) == 1 and int(tail[o + 11]) == 7 and int(tail[o + 12]) == 0)
	ok("сохранение с нашивкой записано", Save.save_game(SLOT))
	_post.patch_no = 2
	_post.patch_done = 1
	ok("загрузка вернула нашивку: вторая, семь стежков", Save.load_game(SLOT) and World.keeper_post() != null
			and World.keeper_post().patch_no == 1 and World.keeper_post().patch_done == 7)
	await wait(0.3)
	_post = World.keeper_post()
	Save.remove(SLOT)
	_post.fixed = fixed0
	_post.tidied = tidied0
	Game.day_number = day0
	_post._stitch_t = 1.0e9   # дальше сценарий считает ходки и фразы: шитьё не мешает


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var fixed0: int = _post.fixed
	var tidied0: int = _post.tidied
	var trips0: int = _post.trips
	var cell0: Vector2i = _post.cell
	var c: Vector2i = _rect(0).position + Vector2i(8, 2)
	ok("сохранение записано", Save.save_game(SLOT))
	World.set_tile(c.x, c.y, IDs.T.AIR)
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	ok("после загрузки пост на месте, счёт цел, беседка цела", _post != null and _post.cell == cell0 and _post.fixed == fixed0
			and _post.tidied == tidied0 and _post.trips == trips0 and World.get_tile_v(c) == IDs.T.LOG
			and _post.chest() != null and _post.chest().permanent)
	# Сохранение мира, в котором хранителя ещё не было: устав дописали позже.
	if _post != null:
		var box: Vector2i = _post.cell + Vector2i(1, 0)
		remove_machine(_post.cell)
		remove_machine(box)
		World.keeper_cell = Vector2i(-1, -1)
	ok("старое сохранение записано без поста", World.keeper_post() == null and Save.save_game(SLOT))
	ok("загрузка поставила пост: устав в файле мира есть", Save.load_game(SLOT) and World.keeper_post() != null
			and World.keeper_post().chest() != null)
	await wait(0.2)
	_post = World.keeper_post()
	Save.remove(SLOT)


# ------------------------------------------------------------------ ОБЛАСТИ

## Область устава: кусок мира, которого нет в файле (трассу строили руками), хранитель
## держит таким, каким застал. Тут — полоска земли слева от поста: ряд воздуха и ряд травы.
func _areas(src: String) -> void:
	var post_cell: Vector2i = _post.cell
	var rect: Rect2i = Rect2i(post_cell.x - 7, post_cell.y, 4, 2)
	var j: Dictionary = JSON.parse_string(src)
	j["keeper"]["areas"] = [{"name": "Лужайка", "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y]}]
	var r: Dictionary = WorldPack.parse(JSON.stringify(j))
	ok("устав с областью разобран", bool(r["ok"]) and (r["warnings"] as Array).is_empty()
			and ((r["pack"]["keeper"]["areas"]) as Array).size() == 1, "%s %s" % [str(r["errors"]), str(r["warnings"])])
	ok("мир с областью применён", WorldPack.apply_text(JSON.stringify(j)) == "")
	_make()
	# Лужайка ровная на любом сиде: ряд воздуха над рядом травы. Хранитель снимет её такой.
	for x in range(rect.position.x, rect.end.x):
		World.set_tile(x, rect.position.y, IDs.T.AIR)
		World.set_tile(x, rect.position.y + 1, IDs.T.GRASS)
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null or _post.cell != post_cell:
		ok("пост хранителя на прежнем месте", false, str(_post.cell if _post != null else Vector2i(-1, -1)))
		return
	var bp: Dictionary = _post.blueprint()
	var air_c: Vector2i = rect.position + Vector2i(1, 0)
	var soil_c: Vector2i = rect.position + Vector2i(2, 1)
	ok("область в эталоне: хранитель запомнил её такой, какой застал", bp.has(air_c) and int(bp[air_c]) == IDs.T.AIR
			and bp.has(soil_c) and KeeperRules.SOIL.has(int(bp[soil_c])) and _post.area_shots.size() == 1
			and (_post.area_shots[0] as PackedByteArray).size() == rect.get_area(), "клеток в эталоне %d" % bp.size())
	# Игрок выкопал землю и поставил камень на лужайке: глины в сундуке нет — хранитель
	# накопает её в своей шахте и подсыплет землю; камень унесёт.
	var stone0: int = _chest_count(IDs.I.STONE)
	var dug0: int = _post.dug
	World.set_tile(soil_c.x, soil_c.y, IDs.T.AIR)
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	var back: bool = await wait_until(func() -> bool:
		return KeeperRules.SOIL.has(World.get_tile_v(soil_c)) and World.get_tile_v(air_c) == IDs.T.AIR, 60.0)
	var home: bool = await wait_until(_calm, WAIT)
	ok("выкопанную землю подсыпал глиной, которую накопал сам; чужой камень унёс в сундук", back and home
			and _chest_count(IDs.I.STONE) == stone0 + 1 and _post.dug == dug0 + 1 and _chest_count(IDs.I.CLAY) == 0,
			"камней %d → %d, выкопано %d" % [stone0, _chest_count(IDs.I.STONE), _post.dug - dug0])
	# Трава на земле выросла или вытоптана — для хранителя это одно и то же.
	var trips0: int = _post.trips
	World.set_tile(soil_c.x, soil_c.y, IDs.T.DIRT if World.get_tile_v(soil_c) == IDs.T.GRASS else IDs.T.GRASS)
	await wait(SCAN * 2.5)
	ok("трава вместо земли и земля вместо травы — не поломка", _post.trips == trips0 and _post.state == KeeperPost.St.HOME)
	# Снимок области живёт в сохранении: после загрузки эталон прежний, а не «как сейчас».
	ok("сохранение мира с областью записано", Save.save_game(SLOT))
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	World.set_tile(air_c.x + 1, air_c.y, IDs.T.STONE)
	ok("загрузка вернула мир с областью", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	var kept: bool = _post != null and _post.area_shots.size() == 1 and int(_post.blueprint().get(air_c, -1)) == IDs.T.AIR
	World.set_tile(air_c.x, air_c.y, IDs.T.STONE)
	var cleared: bool = await wait_until(func() -> bool: return World.get_tile_v(air_c) == IDs.T.AIR, WAIT)
	ok("после загрузки область та же, что он запомнил: камень с неё снова убран", kept and cleared)
	await wait_until(_calm, WAIT)
	Save.remove(SLOT)


# ------------------------------------------------------------------ МИР

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ ФАЙЛ МИРА ГЛАВНЕЕ СОХРАНЕНИЯ

## Сервер запущен с файлом мира (--world=), а в сохранении — мир, который строили без файла
## или по прежней его копии. Файл главнее: так в живой мир дописывают соседа и порт. Мир при
## этом остаётся тем же — клетки из сохранения; файл с другим краем или своими блоками не
## подходит, и мир идёт по копии из сохранения.
func _file_wins(src: String) -> void:
	var j: Dictionary = JSON.parse_string(src)
	# Файл для мира, который строили без файла: край и рельеф — как у обычного мира.
	var plain_land: Dictionary = j.duplicate(true)
	plain_land.erase("world")
	var new_text: String = JSON.stringify(plain_land)
	var other_land: Dictionary = plain_land.duplicate(true)
	other_land["world"] = {"biome": "snow"}
	var own_blocks: Dictionary = plain_land.duplicate(true)
	own_blocks["blocks"] = [{"key": "kafel", "name": "Кафель", "colors": ["#F0A0C0"]}]
	var bare: Dictionary = j.duplicate(true)
	bare.erase("keeper")
	ok("что можно дописать в живой мир: соседа, порт, постройки, фразы; другой край или свои блоки — нельзя, и сказано почему",
			WorldPack.upgrade_blocker("", new_text) == "" and WorldPack.upgrade_blocker(JSON.stringify(bare), src) == ""
			and WorldPack.upgrade_blocker("", JSON.stringify(other_land)).contains("world")
			and WorldPack.upgrade_blocker("", JSON.stringify(own_blocks)).contains("blocks")
			and WorldPack.upgrade_blocker("", src).contains("world") and WorldPack.upgrade_blocker("", "{") != "",
			"%s | %s" % [WorldPack.upgrade_blocker("", JSON.stringify(other_land)), WorldPack.upgrade_blocker("", JSON.stringify(own_blocks))])
	# Мир без файла: игрок поставил стекло высоко над лагерем — в стороне от будущих построек.
	WorldPack.clear()
	_make()
	var mark: Vector2i = Vector2i(World.W / 2 + 3, 4)
	World.set_tile(mark.x, mark.y, IDs.T.GLASS)
	var saved_plain: bool = Save.save_game(SLOT)
	ok("обычный мир без файла и без соседа записан", World.keeper_post() == null and saved_plain,
			"пост %s, запись %s: %s" % [str(World.keeper_post() != null), str(saved_plain), Save.last_error])
	# Сервер запущен с файлом: мир построен по нему, поверх ложится сохранение.
	ok("файл мира применён (как флагом --world=)", WorldPack.apply_text(new_text) == "")
	_make()
	Save.file_pack_wins = true
	var loaded: bool = Save.load_game(SLOT)
	await wait(0.4)
	_post = World.keeper_post()
	var hut: Rect2i = _rect(0)
	# Порт в давно перестроенном мире встаёт только на ровное свободное место (сценарий port):
	# тут проверяем соседа.
	ok("сохранение без файла загружено под файлом: мир идёт по файлу — сосед встал; клетки мира — из сохранения",
			loaded and Save.pack_note == "file" and WorldPack.has_keeper() and _post != null
			and World.get_tile_v(mark) == IDs.T.GLASS and World.get_tile_v(hut.position + Vector2i(0, 2)) != IDs.T.LOG,
			"загружено %s (%s), пометка «%s», пост %s, порт %s, стекло %s" % [str(loaded), Save.last_error, Save.pack_note,
			str(_post != null), str(World.port_cell), str(World.get_tile_v(mark) == IDs.T.GLASS)])
	# Ждём три WAIT: на сиде 7331 хижина файла стоит над озером у лагеря, починок больше
	# (29 клеток, пять ходок), и сосед ставит это бревно на 60-й секунде.
	var built: bool = _post != null and await wait_until(func() -> bool:
		return World.get_tile_v(hut.position + Vector2i(0, 2)) == IDs.T.LOG, WAIT * 3.0)
	ok("постройку файла, которой в сохранении не было, сосед строит сам — как чинит", built
			and _post.blueprint().has(hut.position + Vector2i(0, 2)))
	ok("мир записан уже с файлом: следующая загрузка — без вопросов", Save.save_game(SLOT) and Save.load_game(SLOT)
			and Save.pack_note == "" and WorldPack.has_keeper() and World.keeper_post() != null)
	# Файл с другим краем этому сохранению не подходит: мир идёт по копии из сохранения.
	ok("файл с другим краем применён", WorldPack.apply_text(JSON.stringify(other_land)) == "")
	_make()
	var loaded2: bool = Save.load_game(SLOT)
	ok("файл с другим краем сохранению не подходит: мир идёт по копии из сохранения, и сказано почему", loaded2
			and Save.pack_note.contains("world") and WorldPack.text == new_text and World.biome == Biomes.MEADOW
			and World.keeper_post() != null, Save.pack_note)
	# Без флага (меню «Загрузить») — всегда копия из сохранения.
	Save.file_pack_wins = false
	ok("другой файл применён, флага нет", WorldPack.apply_text(src) == "")
	_make()
	ok("без флага --world= мир идёт по копии из сохранения", Save.load_game(SLOT) and Save.pack_note == ""
			and WorldPack.text == new_text)
	await wait(0.2)
	_post = World.keeper_post()
	Save.remove(SLOT)


func _restore(plain_hash: int) -> void:
	Save.file_pack_wins = false
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без хранителя", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null and World.keeper_cell.x < 0)
