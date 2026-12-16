extends ScenarioBase
## Язык игры, этапы Л3г и Л3д (docs/adr/0013-localization.md): строки, которые хост говорит
## герою, — на языке того, кто читает. Хост собирает строку (котёл, нора червя, бочка, фонарик,
## росток света, найм работника, сундук соседа, подарок рассвета; строка по E прилавка и рабочих
## мест — свободных, с работником в каждом состоянии и по каждой причине, верстака с образцом,
## тележки с грузом), а показывает её Game.notify у героя: у клиента язык может быть другим.
##  * строка, собранная по-русски, у читающего по-английски — английская, без кириллицы;
##  * та же строка, собранная по-английски, у читающего по-русски — та же, что собранная по-русски:
##    внутри нет готового перевода языка того, кто собирал;
##  * котёл говорит герою через tell — заглушка героя записывает строку как есть, без перевода;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"

var _bad: PackedStringArray = PackedStringArray()


## Заглушка героя: котёл зовёт у неё tell, как у героя клиента на хосте, — строку записываем
## как есть, перевод — дело того, кто её покажет.
class Listener extends Node2D:
	var inv: Inventory = Inventory.new()
	var said: PackedStringArray = PackedStringArray()

	func tell(text: String, _color: Color = Color.WHITE) -> void:
		said.append(text)


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var ru_built: Dictionary = _packs()
	var ru: Dictionary = _shown(ru_built)
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("бочка/пусто"), ru.get("котёл/не тот дар")],
			String(ru.get("бочка/нет неба", "")).begins_with("Бочке нужно открытое небо: над ней ")
			and String(ru.get("котёл/миска", "")) == "Пуф! Почти: из трёх даров верных два. Замени один — и получится."
			and String(ru.get("нора/ждёт", "")).ends_with(" ждёт: кормушка пуста."))
	Tr.set_language(EN, false)
	var en: Dictionary = _shown(ru_built)
	_check(ru, en)
	var en_built: Dictionary = _packs()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _shown(en_built)
	ok("собранные по-английски строки по-русски — те же, что собранные по-русски: перевода внутри нет",
			back == ru, _diff(ru, back))
	ok("снова по-русски — строки те же", _shown(_packs()) == ru, _diff(ru, _shown(_packs())))
	finish()


## Строки, как их собирает хост для героя: ключ или Tr.pack. Ключ — «что/случай».
func _packs() -> Dictionary:
	var out: Dictionary = {}
	_barrel(out)
	_flower(out)
	_bud(out)
	_burrow(out)
	_cauldron(out)
	_stall(out)
	_places(out)
	out["найм/предел мира"] = Tr.pack("В этом мире уже работают %d котиков — новым места нет.", [Balance.WORKERS_PER_WORLD])
	var far: Vector2 = player.global_position + Vector2(float((Balance.WORKER_HIRE_CELLS + 40) * World.TILE), 0.0)
	out["найм/мест нет"] = String(Workers.hire(player, far)["text"])
	out["сосед/список"] = KeeperPost.list_pack({IDs.I.STONE: 5, IDs.I.LOG: 3})
	var many: Dictionary = {}
	for id in [IDs.I.STONE, IDs.I.LOG, IDs.I.COAL, IDs.I.GLASS, IDs.I.SAND, IDs.I.CLAY, IDs.I.IRON_ORE]:
		many[id] = 2
	out["сосед/длинный список"] = KeeperPost.list_pack(many)
	out["подарок/имя"] = Tr.pack("Подарок «{name}» с котиком до следующего рассвета.", {"name": Perks.name_word(0)})
	out["подарок/что даёт"] = Tr.pack("Подарок рассвета: «{name}» — {line}.", {"name": Perks.name_word(0), "line": Perks.line_word(0)})
	return out


func _barrel(out: Dictionary) -> void:
	var barrel: RainBarrel = MachineBase.create("Barrel") as RainBarrel
	barrel.sky = false
	out["бочка/нет неба"] = barrel.status_pack()
	barrel.sky = true
	barrel.water = 0.0
	out["бочка/пусто"] = barrel.status_pack()
	barrel.water = 3.0
	out["бочка/есть вода"] = barrel.status_pack()
	barrel.free()


func _flower(out: Dictionary) -> void:
	var lamp: FlowerLamp = MachineBase.create("FlowerLamp") as FlowerLamp
	out["фонарик/пуст"] = lamp.status_pack()
	lamp.petal = 1
	out["фонарик/светит"] = lamp.status_pack()
	lamp.raid_stopped = true
	out["фонарик/помят"] = lamp.status_pack()
	lamp.free()


func _bud(out: Dictionary) -> void:
	var bud: LightBud = MachineBase.create("LightBud") as LightBud
	out["росток/темно"] = bud.status_pack()
	bud.grow = 0.4
	out["росток/темно, вырос"] = bud.status_pack()
	bud.lit = 1
	out["росток/под лучом"] = bud.status_pack()
	bud.free()


func _burrow(out: Dictionary) -> void:
	var burrow: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	out["нора/чего не хватает"] = burrow.setup_pack()
	burrow.has_worm = true
	burrow.name_i = 0
	burrow.trips = 3
	burrow.cargo_id = IDs.I.COAL
	burrow.state = WormBurrow.St.AWAY
	out["нора/в рейсе"] = burrow.status_pack()
	burrow.state = WormBurrow.St.WAIT
	burrow.why = WormBurrow.Why.HUNGRY
	out["нора/ждёт"] = burrow.status_pack()
	burrow.why = WormBurrow.Why.NO_BOX
	out["нора/ждёт ящик"] = burrow.status_pack()
	burrow.why = WormBurrow.Why.NO_GEAR
	out["нора/ждёт снаряжения"] = burrow.status_pack()
	burrow.state = WormBurrow.St.HOME
	out["нора/доволен"] = burrow.status_pack()
	var help: PackedStringArray = burrow.gear_help_packs(1)
	for i in help.size():
		out["нора/снаряжение %d" % i] = help[i]
	burrow.free()


## Котёл: строка по E пустой лапой и ответы на дар в лапе — через tell заглушки героя.
func _cauldron(out: Dictionary) -> void:
	var pot: Cauldron = MachineBase.create("Cauldron") as Cauldron
	var hero: Listener = Listener.new()
	add_child(hero)
	var keep_state: int = Game.brew_state
	Game.brew_state = 0
	out["котёл/пустой"] = pot.status_pack()
	out["котёл/миска"] = Cauldron.miss_line(2)
	pot.last = Cauldron.larder().slice(0, 3)
	pot.last_hits = 1
	out["котёл/прошлая варка"] = pot.status_pack()
	# В лапе — то, чего в кладовой края нет.
	for id in [IDs.I.STONE, IDs.I.SAND, IDs.I.CLAY, IDs.I.GLASS]:
		if not Cauldron.larder().has(id):
			hero.inv.add(id, 1)
			break
	pot._interact_frame = -10
	pot.interact(hero)
	out["котёл/не тот дар"] = hero.said[hero.said.size() - 1] if not hero.said.is_empty() else ""
	pot.raid_stopped = true
	pot._interact_frame = -10
	pot.interact(hero)
	out["котёл/помят"] = hero.said[hero.said.size() - 1] if not hero.said.is_empty() else ""
	Game.brew_state = keep_state
	hero.queue_free()
	pot.free()


## Прилавок (Л3д): строка по E во всех состояниях — ничей, запасной, хозяин далеко, ночь,
## покупатели кончились, ждут хозяина, без сундука, с продавцом, покупатель просит.
func _stall(out: Dictionary) -> void:
	for w in Stall.Why.values():
		var s: Stall = MachineBase.create("Stall") as Stall
		s.why = int(w)
		s.forecast = [IDs.I.APPLE, IDs.I.COAL, IDs.I.GLASS]
		s.hearts = 5
		s.streak = int(Balance.STALL_STREAK[0])
		out["прилавок/%s" % Stall.Why.keys()[int(w)]] = s.status_pack()
		s.has_chest = true
		s.waits_owner = true
		out["прилавок/%s/ждут" % Stall.Why.keys()[int(w)]] = s.status_pack()
		s.free()
	var s2: Stall = MachineBase.create("Stall") as Stall
	s2.why = Stall.Why.OPEN
	s2.has_chest = true
	s2.seller.worker = 1
	s2.seller.state = Workplace.St.IDLE
	s2.seller.why = Workplace.Why.NOTHING
	out["прилавок/продавец"] = s2.status_pack()
	s2.queue.append({"st": Stall.Cs.WAIT, "who": 0, "id": IDs.I.COAL, "n": 5, "price": 2, "left": 10.0, "full": 20.0, "t": 0.0,
			"pay": 0, "x": -1.0, "solo": false, "goods": false})
	out["прилавок/просят, продавец"] = s2.status_pack()
	s2.seller.worker = 0
	out["прилавок/просят"] = s2.status_pack()
	s2.free()


## Рабочие места (Л3д): свободное; работник в каждом состоянии и по каждой причине; верстак с
## образцом, тележка с образцом груза.
func _places(out: Dictionary) -> void:
	for kind in ["Basket", "Cart", "Rod", "Bench", "Lumber", "Guard"]:
		var w: Workplace = MachineBase.create(kind) as Workplace
		out["%s/свободно" % kind] = w.status_pack()
		w.worker = 1
		w.moved = 7
		for st in [Workplace.St.WORK, Workplace.St.REST, Workplace.St.SLEEP, Workplace.St.COME]:
			w.state = int(st)
			out["%s/%s" % [kind, Workplace.St.keys()[int(st)]]] = w.status_pack()
		w.state = Workplace.St.IDLE
		for why in Workplace.Why.values():
			w.why = int(why)
			out["%s/%s" % [kind, Workplace.Why.keys()[int(why)]]] = w.status_pack()
		w.free()
	var bench: WorkBench = MachineBase.create("Bench") as WorkBench
	bench.sample = IDs.I.GLASS
	out["Bench/образец, свободно"] = bench.status_pack()
	bench.worker = 1
	bench.state = Workplace.St.WORK
	out["Bench/образец, делает"] = bench.status_pack()
	bench.free()
	var cart: WorkCart = MachineBase.create("Cart") as WorkCart
	cart.only = IDs.I.COAL
	cart.worker = 1
	cart.state = Workplace.St.IDLE
	cart.why = Workplace.Why.NO_TARGET
	out["Cart/образец, некуда"] = cart.status_pack()
	cart.free()


## Строки на языке того, кто читает (как их покажет Game.notify).
func _shown(packs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in packs:
		out[key] = Tr.shown(String(packs[key]))
	return out


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("строки хоста герою (%d) — по-английски у читающего по-английски" % en.size(), _bad.is_empty() and en.size() >= 25,
			" | ".join(_bad.slice(0, 6)))
	ok("прилавок и места: «%s», «%s»" % [en.get("прилавок/просят"), en.get("Basket/свободно")],
			String(en.get("прилавок/просят", "")).contains(" wants Coal × 5. ")
			and String(en.get("Basket/свободно", "")).begins_with("Basket: free spot. "))
	ok("сундук соседа и нора: «%s», «%s», «%s»" % [en.get("сосед/список"), en.get("сосед/длинный список"), en.get("нора/ждёт")],
			String(en.get("сосед/список", "")) == "Stone ×5, Log ×3"
			and String(en.get("сосед/длинный список", "")).ends_with(" and %d more" % (2 * (7 - KeeperPost.MINE_SHOWN)))
			and String(en.get("нора/ждёт", "")).ends_with(" is waiting: the feeder is empty."))


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
