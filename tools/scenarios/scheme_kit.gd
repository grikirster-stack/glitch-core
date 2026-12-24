extends ScenarioBase
## Детали схемы за рыбки (SchemeKit; docs/logic.md, «Детали за рыбки», ADR-020 § 8, #1516). Игра ребёнка
## 23.12.2026: 155 рыбок заработано, потрачено 0, ни одного огонька — в родном краю рыбкам некуда деться.
##  * таблица: у каждого блока каждой страницы тетради есть цена — или его делают лапками (список HAND);
##    перепродать детали покупателям и почте — в убыток;
##  * кнопка «Детали за …» — с ценой ровно того, чего нет; всё есть, мастерская, глава — кнопки нет; ряд
##    кнопок влезает в страницу на телефоне и на компьютере, на шести языках;
##  * заказ: призрак встал, рыбки списаны, детали в рюкзаке; призрак этой схемы уже стоит — дозаказ;
##  * рыбок мало — ничего не выдано и сказано, сколько нужно; рюкзак полон — детали у лап;
##  * отказ — рыбки вернулись; на ярмарке один заказ за смену, загрузка мира его не обнуляет, рассвет — да;
##  * карточка «Сейчас» за сырьём говорит «или закажи за …», когда рыбок хватает, и открывает страницу.

## Блоки страниц, которые кузнец не присылает: постройки двора, взрывчатка и нейрон.
const HAND: Array[int] = [IDs.I.WORK_ROD, IDs.I.WORKBENCH, IDs.I.FISH_PAIL, IDs.I.CHEST, IDs.I.ORDER_BOX, IDs.I.STALL,
		IDs.I.NEURON, IDs.I.DYNAMITE, IDs.I.WORM_FEEDER, IDs.I.OVEN]

const Fair = preload("res://scripts/world/neighbor_fair.gd")

var _o: Vector2i = Vector2i.ZERO
var _book: SchemeBook = null
var _page: int = 0
var _bag: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_book = UI.schemes
	_page = SchemeAdvice.page_of(SchemeAdvice.POND)
	SchemeAdvice.reset()
	GhostPlan.stop()
	_save_bag()
	_table()
	_yard()
	await _button()
	await _order()
	await _poor()
	await _full()
	_refuse()
	_fair()
	await _card()
	_fit()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ТАБЛИЦА

func _table() -> void:
	var bad: PackedStringArray = []
	var used: Dictionary = {}
	for s in SchemeBook.PAGES:
		for id in SchemeBook.need_of(s):
			used[int(id)] = true
			if SchemeKit.PRICES.has(int(id)) == HAND.has(int(id)):
				bad.append("%s («%s»)" % [DB.item_name(int(id)), s["title"]])
	ok("у каждого блока тетради есть цена — или его делают лапками", bad.is_empty() and used.size() > 20, ", ".join(bad))
	var resale: PackedStringArray = []
	for id in SchemeKit.PRICES:
		var best: float = 0.0
		for f in Farm.GOODS:
			if int(f[0]) == id:
				best = maxf(best, float(f[2]) * 2.0 / float(f[1]))
		for biome in Mail.GOODS:
			for m in Mail.GOODS[biome]:
				if int(m[0]) == id:
					best = maxf(best, float(m[2]) * Balance.MAIL_DEMAND_MAX / float(m[1]))
		if float(SchemeKit.PRICES[id]) < best * float(CityShop.RESALE_MARKUP) or int(SchemeKit.PRICES[id]) < 1:
			resale.append("%s: %d, покупатель до %.1f" % [DB.item_name(id), SchemeKit.PRICES[id], best])
	ok("перепродать детали — в убыток", resale.is_empty(), "; ".join(resale))


# ------------------------------------------------------------------ КНОПКА

func _button() -> void:
	_empty_bag()
	var full: int = SchemeKit.price({IDs.I.EMBER: 1, IDs.I.SENSOR: 1})
	ok("кнопка с ценой обеих деталей «Пруд дышит»", _kit_text() == tr("Детали за %s") % CityShop.price_text(full), _kit_text())
	player.inv.add(IDs.I.SENSOR, 1)
	ok("датчик есть — только за огонёк", _kit_text().contains(CityShop.price_text(SchemeKit.PRICES[IDs.I.EMBER])), _kit_text())
	player.inv.add(IDs.I.EMBER, 1)
	ok("всё есть — кнопки нет", _kit_text() == "", _kit_text())
	_empty_bag()
	Game.creative = true
	var shop: String = _kit_text()
	Game.creative = false
	ok("в мастерской блоки даром — кнопки нет", shop == "", shop)
	ok("заказ дороже одного байта не берут", SchemeKit.cost({IDs.I.CLOCKWORK: 40}) == 0)
	await wait(0.05)


# ------------------------------------------------------------------ ЗАКАЗ

func _order() -> void:
	Game.fish_in_scenario = true
	_empty_bag()
	var price: int = SchemeKit.price({IDs.I.EMBER: 1, IDs.I.SENSOR: 1})
	_wallet(price + 5)
	UI.hud.clear_notes()
	_open()
	_book.press("kit")
	await wait(0.1)
	ok("заказал: призрак стоит, рыбки списаны, детали в рюкзаке", GhostPlan.active != null
			and GhostPlan.active.title == SchemeAdvice.POND and Game.wallet() == 5
			and player.inv.count_of(IDs.I.EMBER) == 1 and player.inv.count_of(IDs.I.SENSOR) == 1, _state())
	ok("в ленте — что прислали", note_has("Рыжик-кузнец прислал детали: "), " | ".join(note_texts()))
	ok("ещё раз заказать нечего", _kit_text() == "", _kit_text())
	player.scheme_kit_buy()
	ok("и рыбки целы", Game.wallet() == 5, _state())
	# Огонёк потратили на другое — дозаказ, призрак тот же.
	player.inv.remove_id(IDs.I.EMBER, 1)
	var ghost: GhostPlan = GhostPlan.active
	_open()
	_book.press("kit")
	await wait(0.1)
	ok("не хватает огонька — дозаказ к тому же призраку", GhostPlan.active == ghost and player.inv.count_of(IDs.I.EMBER) == 1
			and player.inv.count_of(IDs.I.SENSOR) == 1 and Game.wallet() == 5 - int(SchemeKit.PRICES[IDs.I.EMBER]), _state())
	for e in ghost.cells:
		if not e["done"]:
			player.inv.remove_id(int(e["item"]), 1)
			MachineBase.place_machine(String(e["kind"]), e["c"])
	ghost._check()
	ok("из присланного схема собирается целиком", ghost.pending() == 0, str(ghost.pending()))
	_strip()


func _poor() -> void:
	_empty_bag()
	_wallet(2)
	UI.hud.clear_notes()
	_open()
	_book.press("kit")
	await wait(0.1)
	ok("рыбок мало — ничего не выдано, рыбки целы, сказано почему", Game.wallet() == 2 and player.inv.count_of(IDs.I.EMBER) == 0
			and note_has("Не хватает рыбок: нужно "), _state() + " | ".join(note_texts()))
	ok("а призрак стоит: собирай сам", GhostPlan.active != null)
	GhostPlan.stop()


func _full() -> void:
	_empty_bag()
	_wallet(20)
	var filled: Array = []
	for i in mini(player.inv.open, player.inv.size):
		if player.inv.slots[i].is_empty():
			player.inv.slots[i].id = IDs.I.STONE
			player.inv.slots[i].count = DB.item_max_stack(IDs.I.STONE)
			filled.append(i)
	UI.hud.clear_notes()
	_open()
	_book.press("kit")
	await wait(0.05)
	ok("рюкзак полон — сказано, что детали у лап", note_has("остальное у твоих лап"), " | ".join(note_texts()))
	for i in filled:
		player.inv.slots[i].id = IDs.I.NONE
		player.inv.slots[i].count = 0
	player.inv.changed.emit()
	ok("место появилось — детали подобраны", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.EMBER) == 1 and player.inv.count_of(IDs.I.SENSOR) == 1, 6.0), _state())
	GhostPlan.stop()


## Отказ того, у кого рюкзак: рыбки не пропадают.
func _refuse() -> void:
	_empty_bag()
	ok("без призрака не выдают", not SchemeKit.hand_out(player, 100)["ok"] and player.inv.count_of(IDs.I.EMBER) == 0)
	_ghost()
	ok("заплачено меньше цены — не выдают", not SchemeKit.hand_out(player, 1)["ok"] and player.inv.count_of(IDs.I.EMBER) == 0)
	var paid: int = SchemeKit.price({IDs.I.EMBER: 1, IDs.I.SENSOR: 1})
	player.inv.add(IDs.I.SENSOR, 1)
	ok("пока шёл заказ, нашли датчик — по старой цене не выдают", not SchemeKit.hand_out(player, paid)["ok"]
			and player.inv.count_of(IDs.I.EMBER) == 0 and player.inv.count_of(IDs.I.SENSOR) == 1)
	GhostPlan.stop()


# ------------------------------------------------------------------ ЯРМАРКА

func _fair() -> void:
	var pilot: bool = Game.rivalry_pilot
	Game.rivalry_pilot = false
	var saved: Dictionary = Game.fair.save_state()
	var joined: bool = bool(Game.fair.command(player, Fair.Act.JOIN)["ok"])
	_empty_bag()
	_wallet(60)
	_ghost()
	player.scheme_kit_buy()
	var after: int = Game.wallet()
	ok("на ярмарке первый заказ за смену — как обычно", joined and player.inv.count_of(IDs.I.EMBER) == 1 and after < 60, _state())
	_empty_bag()
	UI.hud.clear_notes()
	player.scheme_kit_buy()
	ok("второй за смену — отказ, рыбки вернулись, сказано почему", player.inv.count_of(IDs.I.EMBER) == 0 and Game.wallet() == after
			and note_has("На ярмарке кузнец шлёт детали раз в смену"), _state() + " | ".join(note_texts()))
	var book: Dictionary = Game.fair.save_state()
	Game.fair.restore(book)
	player.scheme_kit_buy()
	ok("сохранился и загрузил — заказ за смену всё равно один", player.inv.count_of(IDs.I.EMBER) == 0, _state())
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)
	player.scheme_kit_buy()
	ok("рассвело — снова можно", player.inv.count_of(IDs.I.EMBER) == 1, _state())
	Game.day_number -= 1
	GhostPlan.stop()
	Game.fair = Fair.new()
	if not saved.is_empty():
		Game.fair.restore(saved)
	Game.rivalry_pilot = pilot


# ------------------------------------------------------------------ КАРТОЧКА

func _card() -> void:
	_empty_bag()
	FarmGoal.reset()
	_ghost()
	_wallet(3)
	# Стекло в сундуке, который встал рядом на этом сиде, карточка назвала бы раньше заказа.
	var kept: Dictionary = {}
	for m in World.machines.values():
		if m is Chest:
			kept[m] = (m as Chest).slots
			(m as Chest).slots = [] as Array[ItemStack]
	var poor: Dictionary = SchemeGoal.build(player)
	ok("рыбок мало — карточка о заказе молчит", not String(poor.get("detail", "")).contains("закажи") and not poor.has("scheme"), str(poor))
	_wallet(30)
	var rich: Dictionary = SchemeGoal.build(player)
	ok("рыбок хватает — «или закажи за …», тап откроет страницу", String(rich.get("detail", "")).contains("или закажи за ")
			and int(rich.get("scheme", -1)) == _page, str(rich))
	for m in kept:
		(m as Chest).slots = kept[m]
	GhostPlan.stop()
	FarmGoal.reset()
	await wait(0.05)


# ------------------------------------------------------------------ РАСКЛАДКА

func _fit() -> void:
	_empty_bag()
	var touch0: bool = UI.touch_on
	var language: String = Tr.language()
	var fails: PackedStringArray = []
	var checked: int = 0
	_ghost()   # с призраком в ряду ещё и «Убрать»
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for screen in [[Vector2(1280, 720), false, "ПК"], [Vector2(1067, 480), true, "телефон лёжа"], [Vector2(480, 1040), true, "телефон стоя"]]:
			UI.touch_on = bool(screen[1])
			UI.force_canvas = screen[0]
			for p in SchemeBook.PAGES.size():
				_book.open(p)
				_book._lay_key = []
				_book._layout()
				for b in _book._buttons():
					checked += 1
					if (b["r"] as Rect2).end.x > _book._pg.end.x + 0.5:
						fails.append("%s, %s, стр. %d: «%s» на %.0f шире" % [lang, screen[2], p + 1, b["text"],
								(b["r"] as Rect2).end.x - _book._pg.end.x])
					if lang != "ru" and has_cyrillic(String(b["text"])):
						fails.append("%s: «%s»" % [lang, b["text"]])
	Tr.set_language(language, false)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	_book.close()
	GhostPlan.stop()
	ok("ряд кнопок влезает в страницу: %d кнопок на трёх экранах и шести языках" % checked, fails.is_empty() and checked > 500,
			"%d: %s" % [fails.size(), " | ".join(fails.slice(0, 12))])


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _open() -> void:
	_book.open(_page)


func _kit_text() -> String:
	_open()
	var out: String = ""
	for b in _book._buttons():
		if b["id"] == "kit":
			out = String(b["text"])
	_book.close()
	return out


func _ghost() -> GhostPlan:
	var spot: Dictionary = GhostPlan.spot_for(player, SchemeBook.PAGES[_page], _o)
	return GhostPlan.start(spot["s"], spot["at"])


func _wallet(n: int) -> void:
	Profile.spend_fish(Profile.read_fish())
	Profile.add_fish(n)


func _state() -> String:
	return "рыбок %d, огоньков %d, датчиков %d " % [Game.wallet(), player.inv.count_of(IDs.I.EMBER), player.inv.count_of(IDs.I.SENSOR)]


## Удочка у пруда на ровном месте, котик рядом. Рыбы мало — тетрадь советует «Пруд дышит» к ней.
func _yard() -> void:
	_o = Vector2i(World.W / 2 - 70, 14)
	for x in range(_o.x - 14, _o.x + 16):
		for y in range(_o.y - 8, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR if y <= _o.y else IDs.T.STONE)
			World.set_fluid(Vector2i(x, y), 0)
	for x in range(_o.x + 1, _o.x + 9):
		for y in [_o.y + 1, _o.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	Fishery.ensure()
	var rod: WorkRod = put_machine("Rod", _o, 0) as WorkRod
	rod.stamp(player)
	rod.take_worker(0, Game.day_number, rod.cell)
	rod._look()
	rod.body()["fish"] = float(rod.fish_cap) * 0.3
	rod._look()
	stand_at_cell(_o + Vector2i(-6, 0))


func _strip() -> void:
	GhostPlan.stop()
	for c in World.machines.keys():
		if World.machines[c] is Ember or World.machines[c] is BeamSensor:
			var d: Vector2i = ((c as Vector2i) - _o).abs()
			if maxi(d.x, d.y) <= 8:
				remove_machine(c)


## Детали и их сырьё: с сырьём в рюкзаке карточка зовёт делать, а не заказывать.
func _ids() -> Array:
	return SchemeKit.PRICES.keys() + [IDs.I.LOG, IDs.I.STONE, IDs.I.COAL, IDs.I.SAND, IDs.I.GLASS, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT]


func _save_bag() -> void:
	for id: int in _ids():
		var n: int = player.inv.count_of(id)
		if n > 0:
			_bag.append([id, n])


func _empty_bag() -> void:
	for id: int in _ids():
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	GhostPlan.stop()
	_strip()
	var rod: WorkRod = World.machines.get(_o) as WorkRod
	if rod != null:
		rod.worker = 0
		remove_machine(_o)
	for x in range(_o.x - 14, _o.x + 16):
		for y in range(_o.y - 8, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
	_empty_bag()
	for row in _bag:
		player.inv.add(row[0], row[1])
	_wallet(0)
	Game.fish_in_scenario = false
	Game.workers_waiting.clear()
	SchemeAdvice.reset()
	FarmGoal.reset()
	UI.hud.clear_notes()
