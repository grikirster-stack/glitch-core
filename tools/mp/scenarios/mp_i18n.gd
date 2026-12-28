extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_i18n: приёмка этапа Л3 (docs/adr/0013-localization.md) — русский хост и английский клиент
## в одном мире видят каждый своё. Клиент играет по-английски (--lang=en) под ником «Íñigo» (Л3и),
## хост — по-русски.
##  * ник «Íñigo» доходит до хоста как есть;
##  * клиент говорит с Рыжиком (InvOp.TALK): подсказка, реплика в ленте и облачко — по-английски (Л3ж);
##  * отказы хоста на команды клиента — печь (BAKE), прокат (RENT), стол с печатью (ERRAND), подарок
##    (UNLOCK), сундук и постройка далеко (TAKE_ALL, NEURON) — у клиента по-английски (Л3е, Л3з);
##  * хост говорит герою клиента ключом и Tr.pack (tell) и всей команде (team_notify): у клиента —
##    по-английски, у хоста та же строка команды — по-русски (Л3б, Л3г);
##  * строки, которые хост складывает из кусочков сам, — первая находка вещи, плоды и срубленное дерево,
##    терминал с названием места, гербарий и нитка света, могилка, посаженное семечко — у клиента
##    по-английски, до последнего слова (Л3к);
##  * вся лента клиента за сценарий — без кириллицы (ники и название мира — как есть).

const SMITH: int = 1
const NICK: String = "Íñigo"
## Клетка, где ни сундука, ни постройки нет: ответ «далеко».
const FAR: Vector2i = Vector2i(3, 3)
## По чему у клиента узнать строки, которые хост сложил из кусочков (_tell_pieces).
const PIECES: Array[String] = ["Prism — ", "Terminal “", "Gift: ", "A new flower in the light herbarium: red.",
		"The sprout took your DNA — ", "Chopped: ", "red light thread", "Lives left: 8 of 9"]

## Что лента показала клиенту за весь сценарий: сами строки гаснут через несколько секунд.
var _heard: PackedStringArray = PackedStringArray()


func client_args(_i: int) -> PackedStringArray:
	return PackedStringArray(["--lang=en", "--nick=%s" % NICK])


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	var p0: Player = hero_of(0)
	ok("ник клиента с надстрочными знаками дошёл как есть: «%s»" % (String(p0.nick) if p0 != null else ""),
			p0 != null and String(p0.nick) == NICK)
	await barrier("in")
	if p0 == null or World.village_npcs.size() <= SMITH:
		finish()
		return
	Game.village = Village.fresh_state()
	Net.send(NetCodec.Msg.VILLAGE, var_to_bytes(Game.village))
	var smith: VillageCat = World.village_npcs[SMITH]
	smith.set_process(false)
	smith.global_position = smith.home
	var stand: Vector2 = surface_stand(World.world_to_cell(smith.home).x + 1)
	ok("клиент у Рыжика", await teleport_proxy(p0, stand, 6.0), "%.0f px" % p0.global_position.distance_to(stand))
	await barrier("ready")
	await barrier("asked")
	# Хост говорит герою клиента: ключом каталога и строкой с подстановкой; и всей команде.
	p0.tell(Game.STALL_OPENED, Color(0.75, 1.0, 0.7))
	p0.tell(Oven.lack_pack([[IDs.I.FLOUR, 1], [IDs.I.EGG, 2]]), Color(1.0, 0.85, 0.6))
	NetCoop.team_notify(Tr.pack("Задание выполнено! (%d/%d)", [1, 3]), Color(0.4, 0.95, 0.6))
	ok("у хоста та же строка команды — по-русски", note_has("Задание выполнено! (1/3)"))
	await barrier("told")
	_tell_pieces(p0)
	await barrier("pieces")
	await barrier("done")
	finish()


## Строки, которые хост складывает из кусочков за героя клиента. До 28.12 он складывал их на своём
## языке, и друг за границей читал свои находки по-русски.
func _tell_pieces(hero: Player) -> void:
	hero.inv.add(IDs.I.PRISM, 1)   # первая находка: строка идёт от item_first_seen
	hero._announce_terminal(0, Tech.Page.CHAPTER, -1, World.terminal_gift(0))
	hero.inv.add(IDs.I.PETAL_R, 1)
	hero.tell(Herbarium.news(hero.inv, 1, false))
	var held: int = hero.inv.selected
	for i in hero.inv.slots.size():
		if hero.inv.slots[i].id == IDs.I.PETAL_R:
			hero.inv.selected = i
	hero._thread_press()   # на нитку света одного лепестка мало
	hero.inv.selected = held
	World.graves.append(Graves.make(hero.global_position, NICK, 0, 2, ""))
	hero._grave_interact(World.graves.size() - 1)   # надпись на могилке собирает хост
	World.graves.pop_back()
	var own: int = hero.dna
	hero.dna = Dna.from_patch(Atelier.guide_cells(0))
	hero.tell(hero._seed_note("apple"))
	hero.dna = own
	var tree: int = _tree()
	ok("в мире есть взрослое дерево", tree >= 0)
	hero.tell(Game.plant_pick(hero, tree))
	hero.tell(Game.chop_plant(hero, tree))


## Взрослое дерево, которое можно срубить: номер в World.plants (−1 — нет). Какое — решает край: в
## «Космосклоне» это ёлка.
func _tree() -> int:
	for i in World.plants.size():
		var plant: Plant = World.plants[i] as Plant
		if is_instance_valid(plant) and plant.alive and plant.grown() and not plant.no_chop \
				and int(Game._plant_info(i).get("logs", 0)) > 0:
			return i
	return -1


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	Game.notification.connect(func(line: String, _color: Color) -> void: _heard.append(line))
	ok("c0: язык клиента — английский", Tr.language() == "en", Tr.language())
	await barrier("in")
	if World.village_npcs.size() > SMITH:
		var smith: VillageCat = World.village_npcs[SMITH]
		smith.set_process(false)
		smith.global_position = smith.home
	await barrier("ready")
	var hint: String = tr(HUD.HINT_TALK) % Village.shown_name(SMITH)
	ok("c0: подсказка у Рыжика — по-английски: «%s»" % hint, await wait_until(func() -> bool:
		return UI.hud.hint_text == hint, 4.0) and not has_cyrillic(hint), UI.hud.hint_text)
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	var name: String = Village.shown_name(SMITH)
	ok("c0: реплика Рыжика в ленте — по-английски", await wait_until(func() -> bool:
		return _note_from(name + ": ") != "", 5.0) and not has_cyrillic(_note_from(name + ": ")), _note_from(name + ": "))
	var smith_c: VillageCat = World.village_npcs[SMITH]
	ok("c0: облачко над Рыжиком — по-английски: «%s»" % smith_c.say_text, smith_c.say_text != ""
			and not has_cyrillic(smith_c.say_text))
	# Команды, на которые хост отвечает отказом: ответ переводит клиент (InvOps._on_result).
	var replies: Dictionary = {}
	var asks: Array = [
		["печь", NetCodec.InvOp.BAKE, {}],
		["прокат", NetCodec.InvOp.RENT, {"item": IDs.I.STONE}],
		["стол с печатью", NetCodec.InvOp.ERRAND, {"n": 0}],
		["подарок", NetCodec.InvOp.UNLOCK, {"node": 0}],
		["сундук далеко", NetCodec.InvOp.TAKE_ALL, {"cell": NetCodec.cell_idx(FAR)}],
		["постройка далеко", NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(FAR), "act": 1, "arg": 0}],
	]
	for a in asks:
		var what: String = String(a[0])
		InvOps.send(int(a[1]), a[2], func(_ok: bool, said: String) -> void:
			replies[what] = said)
	await wait_until(func() -> bool: return replies.size() == asks.size(), 6.0)
	var bad: PackedStringArray = PackedStringArray()
	for a in asks:
		var said: String = String(replies.get(String(a[0]), ""))
		if said == "" or has_cyrillic(said):
			bad.append("%s: «%s»" % [a[0], said])
	ok("c0: ответы хоста на %d команд — по-английски: «%s»" % [asks.size(), replies.get("печь", "")],
			bad.is_empty() and replies.size() == asks.size(), " | ".join(bad))
	await barrier("asked")
	ok("c0: хост сказал герою ключом и строкой с подстановкой, команде — всё по-английски", await wait_until(func() -> bool:
		return note_has("Task complete! (1/3)") and _note_from("A pie needs: ") != "" and not _english_notes().is_empty(), 5.0),
			" | ".join(_notes()))
	await barrier("told")
	await wait_until(func() -> bool: return _missing_pieces().is_empty(), 6.0)
	ok("c0: находка, терминал, подарок, гербарий, нитка, могилка, семечко и дерево — по-английски", _missing_pieces().is_empty(),
			"нет: %s; было: %s" % [" | ".join(_missing_pieces()), " | ".join(_heard)])
	await barrier("pieces")
	var cyr: PackedStringArray = PackedStringArray()
	for line in _heard:
		if has_cyrillic(_without_names(line)):
			cyr.append(line)
	ok("c0: вся лента клиента за сценарий — без кириллицы (%d строк)" % _heard.size(), cyr.is_empty() and _heard.size() >= 10,
			" | ".join(cyr))
	await barrier("done")
	finish()


## Каких строк из PIECES клиент ещё не видел.
func _missing_pieces() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for head in PIECES:
		var seen: bool = false
		for line in _heard:
			seen = seen or line.contains(head)
		if not seen:
			out.append(head)
	return out


## Строки ленты HUD.
func _notes() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return out


## Строка ленты, которая начинается с head ("" — такой нет).
func _note_from(head: String) -> String:
	for line in _notes():
		if line.begins_with(head):
			return line
	return ""


## Строки ленты без кириллицы.
func _english_notes() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for line in _notes():
		if not has_cyrillic(_without_names(line)):
			out.append(line)
	return out


## Строка без ников игроков и названия мира: их игра не переводит.
func _without_names(line: String) -> String:
	var out: String = line
	for peer in Net.peers:
		out = out.replace(String((Net.peers[peer] as Dictionary).get("nick", "")), "")
	return out.replace(String(Net.session.get("session_name", "")), "")
