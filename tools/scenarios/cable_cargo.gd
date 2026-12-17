extends ScenarioBase
## Грузовая гондола (docs/workers.md § 3 «Грузовая гондола», docs/ski.md). Площадка в небе:
## опоры A и B на каменном полу, C — над B на 10 клеток (лифт) с полочкой. У A — сундук с
## углём, брёвнами и рудой, у B и на полочке у C — ящики заказа. Кабинку зовут к опоре, как
## зовёт её E героя; подъём лифтом — на автоматике (луч огонька в опору).
##  * без заказов кабинка груз не трогает;
##  * заказ 30 угля у B: за рейс не больше 24, привезено ровно 30, из сундука ушло 30;
##  * заказ набран — возить больше нечего;
##  * два заказа — место в кабинке пополам;
##  * заказ набрали руками, пока груз ехал, — лишнее вернулось в сундук, ничего не пропало;
##  * лифт на автоматике: заказ наверху — груз поднялся сам, у B по пути не остался;
##  * чужой сундук кабинка не трогает, в чужой ящик не кладёт;
##  * берёт и из ящика запроса червя, а лишнее кладёт в обычный сундук;
##  * сохранение: груз в кабинке цел; мусор в записи груза отброшен; клиенту — метка вместо uid;
##  * кабинку с грузом сняли — груз упал предметами;
##  * игра сама говорит про груз: ящик заказа встал у опоры, гондолу повесили на линию с ящиком;
##  * доска хозяйства (#1276): раздел «ГОНДОЛЫ» у хозяина ящика заказа — заказы набраны, стоит
##    без луча, ходит пустой, стоит с грузом, везёт; у строки — опора, где гондола стоит или куда едет.

const COAL0: int = 80
const LOG0: int = 40
const ORE0: int = 40
## uid хозяина как у настоящего профиля: шире 32 бит (ключ из двух чисел его бы обрезал).
const OWNER: int = 3141592653589793238

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(_pick_x(), 22)
	_clear(Rect2i(_o.x - 6, 0, 46, _o.y + 4))
	for x in range(_o.x - 4, _o.x + 26):
		World.set_tile(x, _o.y, IDs.T.STONE)
	# Полочка у верхней опоры лифта.
	for x in range(_o.x + 15, _o.x + 20):
		World.set_tile(x, _o.y - 10, IDs.T.STONE)
	stand_at_cell(Vector2i(_o.x + 23, _o.y - 1))
	_build()
	await wait(0.2)
	_no_orders()
	await _order_thirty()
	await _two_orders()
	await _filled_by_hand()
	await _lift_auto()
	_owners()
	_worm_box()
	await _board()
	await _save_load()
	_remove_cabin()
	await _tips()
	clear_input()
	finish()


func _a() -> Vector2i:
	return Vector2i(_o.x + 2, _o.y - 1)


func _b() -> Vector2i:
	return Vector2i(_o.x + 14, _o.y - 1)


func _c() -> Vector2i:
	return Vector2i(_o.x + 14, _o.y - 11)


## Сундук станции A, ящики заказа станций B и C (после загрузки постройки новые — берём по клетке).
func _chest() -> Chest:
	return World.machines.get(_a() + Vector2i(2, 0)) as Chest


func _box_b() -> OrderBox:
	return World.machines.get(_b() + Vector2i(2, 0)) as OrderBox


func _box_c() -> OrderBox:
	return World.machines.get(_c() + Vector2i(2, 0)) as OrderBox


func _cab() -> Dictionary:
	return World.cableway.cabin_on_line(_a())


func _build() -> void:
	var cw: Cableway = World.cableway
	for c in [_a(), _b(), _c()]:
		put_machine("Pylon", c, 0)
	cw.link(_a(), _b())
	cw.link(_b(), _c())
	ok("линия A — B — C и гондола у A", cw.line_of(_a()).size() == 3 and cw.add_cabin(_a()) == "",
			"линия %s" % str(cw.line_of(_a())))
	put_machine("Chest", _a() + Vector2i(2, 0), 0)
	put_machine("OrderBox", _b() + Vector2i(2, 0), 0)
	put_machine("OrderBox", _c() + Vector2i(2, 0), 0)
	Inventory.stack_into(_chest().slots, IDs.I.COAL, COAL0)
	Inventory.stack_into(_chest().slots, IDs.I.LOG, LOG0)
	Inventory.stack_into(_chest().slots, IDs.I.IRON_ORE, ORE0)
	ok("сундук у A — станция A, ящики заказа — станции B и C", Cableway.stores_at(_a()) == [_chest()]
			and Cableway.order_boxes_at(_b()) == [_box_b()] and Cableway.order_boxes_at(_c()) == [_box_c()]
			and Cableway.order_boxes_at(_a()).is_empty() and Cableway.stores_at(_b()).is_empty(),
			"A %s, B %s, C %s" % [str(Cableway.stores_at(_a())), str(Cableway.order_boxes_at(_b())), str(Cableway.order_boxes_at(_c()))])


func _no_orders() -> void:
	var cw: Cableway = World.cableway
	var moved: bool = cw.cargo_stop(_cab(), _a())
	ok("без заказов кабинка груз не трогает", not moved and Cableway.cargo_count(_cab()) == 0
			and chest_count(_chest(), IDs.I.COAL) == COAL0 and cw.cargo_wanted(_a()).is_empty(),
			"груз %s, угля в сундуке %d" % [Cableway.cargo_text(_cab()), chest_count(_chest(), IDs.I.COAL)])
	ok("подсказка опоры без груза — «позвать гондолу»", (World.machines.get(_a()) as Pylon).logic_hint() == Pylon.HINT_CALL)


func _order_thirty() -> void:
	var cw: Cableway = World.cableway
	_order(_box_b(), 0, IDs.I.COAL, 30)
	ok("заказ 30 угля у B — линия ждёт 30 угля", str(cw.cargo_wanted(_a())) == str([[IDs.I.COAL, 30, -1]]), str(cw.cargo_wanted(_a())))
	cw.call_to(_b())
	ok("позвали к B: кабинка взяла у A не больше %d за рейс" % Balance.CABIN_CARGO,
			Cableway.cargo_count(_cab()) == Balance.CABIN_CARGO and chest_count(_chest(), IDs.I.COAL) == COAL0 - Balance.CABIN_CARGO,
			"груз %s, в сундуке %d" % [Cableway.cargo_text(_cab()), chest_count(_chest(), IDs.I.COAL)])
	var hint: String = (World.machines.get(_a()) as Pylon).logic_hint()
	ok("подсказка опоры говорит, что везёт гондола", hint == Pylon.hint_cargo("%s ×%d" % [_name(IDs.I.COAL), Balance.CABIN_CARGO])
			and hint.contains("груз") and hint.contains("[E]"), hint)
	ok("доехала до B", await _arrive(_b()))
	ok("у B груз лёг в ящик заказа, кабинка пуста", _box_b().have(IDs.I.COAL) == Balance.CABIN_CARGO
			and Cableway.cargo_count(_cab()) == 0, "в ящике %d, груз %s" % [_box_b().have(IDs.I.COAL), Cableway.cargo_text(_cab())])
	ok("вернулась к A", await _send(_a()))
	ok("у A взяла остаток заказа — 6", Cableway.cargo_count(_cab()) == 30 - Balance.CABIN_CARGO,
			"груз %s" % Cableway.cargo_text(_cab()))
	ok("и привезла", await _send(_b()))
	ok("привезено ровно 30, из сундука ушло 30", _box_b().have(IDs.I.COAL) == 30 and chest_count(_chest(), IDs.I.COAL) == COAL0 - 30
			and Cableway.cargo_count(_cab()) == 0, "в ящике %d, в сундуке %d, груз %s" % [_box_b().have(IDs.I.COAL),
			chest_count(_chest(), IDs.I.COAL), Cableway.cargo_text(_cab())])
	ok("заказ набран — линия больше ничего не ждёт", cw.cargo_wanted(_a()).is_empty() and _box_b().done(), str(cw.cargo_wanted(_a())))


func _two_orders() -> void:
	var half: int = Balance.CABIN_CARGO / 2
	_order(_box_b(), 1, IDs.I.LOG, 20)
	_order(_box_b(), 2, IDs.I.IRON_ORE, 20)
	ok("с набранным заказом приехала к A", await _send(_a()))
	ok("два заказа — место в кабинке пополам", _cargo_of(IDs.I.LOG) == half and _cargo_of(IDs.I.IRON_ORE) == half
			and _cargo_of(IDs.I.COAL) == 0, "груз %s" % Cableway.cargo_text(_cab()))
	ok("подсказка опоры: первая вещь и сколько ещё", (World.machines.get(_b()) as Pylon).logic_hint()
			== Pylon.hint_cargo("%s ×%d +%d" % [_name(IDs.I.LOG), half, half]), (World.machines.get(_b()) as Pylon).logic_hint())
	ok("отвезла к B", await _send(_b()))
	ok("в ящике по %d брёвен и руды, уголь на месте" % half, _box_b().have(IDs.I.LOG) == half
			and _box_b().have(IDs.I.IRON_ORE) == half and _box_b().have(IDs.I.COAL) == 30,
			"брёвен %d, руды %d, угля %d" % [_box_b().have(IDs.I.LOG), _box_b().have(IDs.I.IRON_ORE), _box_b().have(IDs.I.COAL)])


func _filled_by_hand() -> void:
	var cw: Cableway = World.cableway
	var rest: int = 20 - Balance.CABIN_CARGO / 2
	ok("за остатком — к A", await _send(_a()))
	ok("взяла остаток обоих заказов", _cargo_of(IDs.I.LOG) == rest and _cargo_of(IDs.I.IRON_ORE) == rest,
			"груз %s" % Cableway.cargo_text(_cab()))
	cw.call_to(_b())
	await wait(0.8)
	# Хозяин сам донёс брёвна, пока гондола ехала.
	Inventory.stack_into(_box_b().slots, IDs.I.LOG, rest)
	ok("доехала до B", await _arrive(_b()))
	ok("руда легла в ящик, лишние брёвна остались в кабинке: у B нет сундука", _box_b().have(IDs.I.IRON_ORE) == 20
			and _box_b().have(IDs.I.LOG) == 20 and _cargo_of(IDs.I.LOG) == rest and _cargo_of(IDs.I.IRON_ORE) == 0,
			"руды %d, брёвен %d, груз %s" % [_box_b().have(IDs.I.IRON_ORE), _box_b().have(IDs.I.LOG), Cableway.cargo_text(_cab())])
	ok("вернулась к A", await _send(_a()))
	ok("лишнее легло обратно в сундук: ни одно бревно не пропало", Cableway.cargo_count(_cab()) == 0
			and chest_count(_chest(), IDs.I.LOG) + _box_b().have(IDs.I.LOG) == LOG0 + rest,
			"в сундуке %d, в ящике %d, груз %s" % [chest_count(_chest(), IDs.I.LOG), _box_b().have(IDs.I.LOG), Cableway.cargo_text(_cab())])


func _lift_auto() -> void:
	var cw: Cableway = World.cableway
	_order(_box_c(), 0, IDs.I.COAL, 10)
	# Луч огонька в опору A — автоматика: гондола идёт сама до дальнего конца (C), у B стоит по пути.
	var ember_c: Vector2i = _a() + Vector2i(-3, 0)
	var em: Ember = put_machine("Ember", ember_c, 0) as Ember
	em.add_coal(2)
	World.beams.mark_dirty()
	await wait(0.2)
	ok("луч бьёт в опору A — автоматика", (World.machines.get(_a()) as Pylon).lit)
	var d0: int = cw.departures
	# Только что приехала: стоянка на конце — CABIN_ARRIVE_WAIT и ещё CABIN_AUTO_WAIT.
	var left: bool = await wait_until(func() -> bool: return cw.departures > d0, 7.0)
	ok("гондола ушла сама и взяла уголь для верхнего ящика", left and _cargo_of(IDs.I.COAL) == 10,
			"груз %s" % Cableway.cargo_text(_cab()))
	var halted: bool = await wait_until(func() -> bool:
		return cw.cabin_stop(_cab()) == _b() and int(_cab()["st"]) == Cableway.ST_STOP, 5.0)
	ok("у B — остановка по пути: уголь едет дальше, в набранный ящик не лёг", halted and _cargo_of(IDs.I.COAL) == 10
			and _box_b().have(IDs.I.COAL) == 30, "груз %s, у B угля %d" % [Cableway.cargo_text(_cab()), _box_b().have(IDs.I.COAL)])
	ok("лифтом вверх до C", await _arrive(_c()))
	ok("груз поднялся: в верхнем ящике 10 угля, кабинка пуста", _box_c().have(IDs.I.COAL) == 10 and Cableway.cargo_count(_cab()) == 0
			and chest_count(_chest(), IDs.I.COAL) == COAL0 - 40,
			"наверху %d, груз %s, в сундуке %d" % [_box_c().have(IDs.I.COAL), Cableway.cargo_text(_cab()), chest_count(_chest(), IDs.I.COAL)])
	remove_machine(ember_c)
	World.beams.mark_dirty()
	await wait(0.2)
	ok("луч погас", not (World.machines.get(_a()) as Pylon).lit)
	await wait_until(func() -> bool: return int(_cab()["st"]) == Cableway.ST_STOP, 12.0)


## Чужое: кабинка берёт только из сундуков хозяина заказа и ничьих, кладёт только в его ящики.
func _owners() -> void:
	var cw: Cableway = World.cableway
	var cab: Dictionary = _cab()
	_order(_box_b(), 0, IDs.I.COAL, 40)
	_chest().owner_uid = OWNER
	ok("заказ ничей, сундук чужой — не трогает", not cw.cargo_stop(cab, _a()) and Cableway.cargo_count(cab) == 0
			and chest_count(_chest(), IDs.I.COAL) == COAL0 - 40, "груз %s" % Cableway.cargo_text(cab))
	_box_b().owner_uid = 5
	ok("заказ одного игрока, сундук другого — не трогает", not cw.cargo_stop(cab, _a()) and Cableway.cargo_count(cab) == 0)
	_box_b().owner_uid = OWNER
	ok("заказ и сундук одного хозяина — берёт, груз помнит хозяина", cw.cargo_stop(cab, _a())
			and str(cab.get("cargo", [])) == str([[IDs.I.COAL, 10, OWNER]]), str(cab.get("cargo", [])))
	_box_b().owner_uid = 5
	ok("в ящик другого игрока не кладёт", not cw.cargo_stop(cab, _b()) and _box_b().have(IDs.I.COAL) == 30
			and Cableway.cargo_count(cab) == 10, "в ящике %d, груз %s" % [_box_b().have(IDs.I.COAL), Cableway.cargo_text(cab)])
	_box_b().owner_uid = OWNER
	ok("в ящик своего хозяина — кладёт", cw.cargo_stop(cab, _b()) and _box_b().have(IDs.I.COAL) == 40
			and Cableway.cargo_count(cab) == 0, "в ящике %d, груз %s" % [_box_b().have(IDs.I.COAL), Cableway.cargo_text(cab)])
	_chest().owner_uid = -1
	_box_b().owner_uid = -1


## Ящик запроса червя — тоже сундук станции: из него берут, а лишнее кладут в обычный сундук.
func _worm_box() -> void:
	var cw: Cableway = World.cableway
	var cab: Dictionary = _cab()
	var worm: RequestBox = put_machine("RequestBox", _a() + Vector2i(3, 0), 0) as RequestBox
	Inventory.stack_into(worm.slots, IDs.I.CRYSTAL, 5)
	_order(_box_b(), 3, IDs.I.CRYSTAL, 5)
	ok("обычный сундук станции — первым, ящик запроса червя — за ним", Cableway.stores_at(_a()) == [_chest(), worm],
			str(Cableway.stores_at(_a())))
	ok("берёт из ящика запроса червя", cw.cargo_stop(cab, _a()) and _cargo_of(IDs.I.CRYSTAL) == 5
			and chest_count(worm, IDs.I.CRYSTAL) == 0, "груз %s" % Cableway.cargo_text(cab))
	# Заказ сняли, пока груз в кабинке: кристаллы идут в сундук, а не обратно к червю.
	_order(_box_b(), 3, IDs.I.NONE, 0)
	ok("заказ сняли — лишнее легло в обычный сундук", cw.cargo_stop(cab, _a()) and Cableway.cargo_count(cab) == 0
			and chest_count(_chest(), IDs.I.CRYSTAL) == 5 and chest_count(worm, IDs.I.CRYSTAL) == 0,
			"груз %s, в сундуке %d, у червя %d" % [Cableway.cargo_text(cab), chest_count(_chest(), IDs.I.CRYSTAL), chest_count(worm, IDs.I.CRYSTAL)])
	remove_machine(worm.cell)


## Строка гондолы на доске хозяйства героя ({} — раздела «ГОНДОЛЫ» нет).
func _gondola_row() -> Dictionary:
	for s in FarmBoard.build(player).get("sections", []):
		if String(s["title"]) == "ГОНДОЛЫ" and not (s["rows"] as Array).is_empty():
			return s["rows"][0]
	return {}


## Доска хозяйства (#1276): гондола, что возит хозяину ящика заказа, — раздел «ГОНДОЛЫ».
func _board() -> void:
	var cw: Cableway = World.cableway
	ok("ящик заказа ничей — раздела «ГОНДОЛЫ» на доске героя нет", _gondola_row().is_empty())
	_box_b().owner_uid = WormPets.uid_of(player)
	var row: Dictionary = _gondola_row()
	ok("ящик заказа героя у станции — гондола линии на доске; заказы набраны — возить нечего",
			String(row.get("text", "")) == "заказы набраны — возить нечего" and int(row.get("mark", -1)) == FarmBoard.Mark.IDLE
			and String(row.get("name", "")) == "Гондола" and int(row.get("icon", -1)) == IDs.I.GONDOLA, str(row))
	_order(_box_b(), 0, IDs.I.COAL, 46)
	row = _gondola_row()
	ok("заказ ждёт, гондола стоит без луча — строка говорит, что сделать; у строки — опора, где она стоит",
			String(row.get("text", "")).begins_with("стоит без луча:") and row.get("cell") == cw.cabin_stop(_cab())
			and not cw.powered(_cab()), str(row))
	# Позвали к B из пустой станции: едет порожняком.
	var from: Vector2i = cw.cabin_stop(_cab())
	if from == _a():
		ok("гондола уехала от A к B", await _send(_b()))
	cw.call_to(_a())
	row = _gondola_row()
	var empty_run: bool = Cableway.cargo_count(_cab()) == 0 and String(row.get("text", "")) == "ходит по линии: на станциях нет заказанного" \
			and row.get("cell") == _a()
	ok("едет пустой — «ходит по линии: на станциях нет заказанного», у строки — опора, куда едет", empty_run, str(row))
	ok("доехала до A и взяла 6 угля", await _arrive(_a()) and _cargo_of(IDs.I.COAL) == 6, "груз %s" % Cableway.cargo_text(_cab()))
	row = _gondola_row()
	ok("стоит с грузом без луча — что сделать, и сколько груза: «6 из 24»",
			String(row.get("text", "")).begins_with("стоит с грузом без луча:") and String(row.get("num", "")) == "6 из %d" % Balance.CABIN_CARGO,
			str(row))
	cw.call_to(_b())
	row = _gondola_row()
	ok("везёт — что и сколько, зелёный огонёк", String(row.get("text", "")) == "везёт: уголь × 6"
			and int(row.get("mark", -1)) == FarmBoard.Mark.OK and row.get("cell") == _b(), str(row))
	ok("довезла", await _arrive(_b()) and _box_b().have(IDs.I.COAL) == 46)
	row = _gondola_row()
	ok("заказ набран — снова «возить нечего»", String(row.get("text", "")) == "заказы набраны — возить нечего", str(row))
	# Как было: 40 угля в ящике у B, остальное — в сундуке у A, ящик ничей.
	Stall.chest_take(_box_b(), IDs.I.COAL, 6)
	Inventory.stack_into(_chest().slots, IDs.I.COAL, 6)
	_order(_box_b(), 0, IDs.I.COAL, 40)
	_box_b().owner_uid = -1


func _save_load() -> void:
	var cw: Cableway = World.cableway
	_order(_box_b(), 0, IDs.I.COAL, 50)
	_chest().owner_uid = OWNER
	_box_b().owner_uid = OWNER
	ok("перед сохранением в кабинке груз", cw.cargo_stop(_cab(), _a()) and _cargo_of(IDs.I.COAL) == 10,
			"груз %s" % Cableway.cargo_text(_cab()))
	var file_rows: Array = cw.state_dict()["c"][0][10]
	var net_rows: Array = cw.state_dict(true, true)["c"][0][10]
	ok("в файл груз идёт с uid хозяина, клиенту — с меткой вместо uid", str(file_rows) == str([IDs.I.COAL, 10, OWNER])
			and str(net_rows) == str([IDs.I.COAL, 10, Chest.owner_tag(OWNER)]) and Chest.owner_tag(OWNER) != OWNER and Chest.owner_tag(OWNER) < 0xFFFF,
			"файл %s, сеть %s" % [str(file_rows), str(net_rows)])
	var join: Dictionary = Save.gather_join()
	ok("снимок входа клиента — тоже с меткой", str(join["world"]["cable"]["c"][0][10]) == str(net_rows),
			str(join["world"]["cable"]["c"][0]))
	ok("сохранение", Save.save_game("cable_cargo_test"))
	cw.reset()
	ok("загрузка", Save.load_game("cable_cargo_test"))
	Save.remove("cable_cargo_test")
	await wait(0.2)
	ok("после загрузки груз в кабинке цел", str(_cab().get("cargo", [])) == str([[IDs.I.COAL, 10, OWNER]]), str(_cab()))
	# Запись груза из чужих рук: неизвестный предмет, число больше кабинки, обрывок тройки.
	var junk: Array = Cableway._cargo_rows([999999, 5, 0, IDs.I.COAL, 500, 0, IDs.I.LOG, 5, 0, IDs.I.LOG])
	ok("мусор в записи груза отброшен: только настоящие предметы и не больше кабинки",
			str(junk) == str([[IDs.I.COAL, Balance.CABIN_CARGO, 0]]), str(junk))


func _remove_cabin() -> void:
	var cw: Cableway = World.cableway
	var coal0: int = _items_of(IDs.I.COAL) + player.inv.count_of(IDs.I.COAL)
	cw.remove_cabin(int(_cab()["id"]))
	var got: int = _items_of(IDs.I.COAL) + player.inv.count_of(IDs.I.COAL) - coal0
	ok("кабинку с грузом сняли — груз упал предметами", cw.cabins.is_empty() and got == 10, "упало %d" % got)


## Игра сама говорит про груз: ящик заказа поставили у опоры; гондолу повесили на линию с ящиком.
func _tips() -> void:
	var cw: Cableway = World.cableway
	ok("опора с канатом рядом с клеткой — станция; вдали от опор её нет", cw.station_near(_b() + Vector2i(3, 0)) == _b()
			and cw.station_near(_a() + Vector2i(-9, 0)).x < 0, str(cw.station_near(_b() + Vector2i(3, 0))))
	UI.hud.notes.clear()
	stand_at_cell(_b() + Vector2i(5, 0))
	_give(IDs.I.ORDER_BOX, 2)
	await _rmb(_b() + Vector2i(3, 0))
	ok("ящик заказа поставили у опоры — игра говорит, что гондола его наполнит", World.machines.get(_b() + Vector2i(3, 0)) is OrderBox
			and note_has(Player.NOTE_ORDER_AT_PYLON), str(UI.hud.notes))
	UI.hud.notes.clear()
	stand_at_cell(_o + Vector2i(22, -1))
	await _rmb(_o + Vector2i(24, -1))
	ok("ящик заказа вдали от опор — без слов про гондолу", World.machines.get(_o + Vector2i(24, -1)) is OrderBox
			and not note_has("гондола"), str(UI.hud.notes))
	UI.hud.notes.clear()
	stand_at_cell(_a() + Vector2i(1, 0))
	_give(IDs.I.GONDOLA, 1)
	await _rmb(_a())
	ok("гондолу повесили на линию с ящиком заказа — игра говорит, что она возит груз", cw.cabins.size() == 1
			and note_has(Player.NOTE_GONDOLA_CARGO), str(UI.hud.notes))
	_give(IDs.I.NONE, 0)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## В лапе — только n штук id (IDs.I.NONE — пусто).
func _give(id: int, n: int) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	if id != IDs.I.NONE:
		player.inv.slots[0] = ItemStack.new(id, n)
	player.inv.selected = 0


func _rmb(c: Vector2i) -> void:
	aim(World.cell_to_world(c))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)


## Заказ в ячейке row ящика box: n штук id (IDs.I.NONE — снять).
func _order(box: OrderBox, row: int, id: int, n: int) -> void:
	box.want_id[row] = id
	box.want_n[row] = n


func _name(id: int) -> String:
	return DB.item_name(id).to_lower()


## Сколько предмета id в кабинке.
func _cargo_of(id: int) -> int:
	var n: int = 0
	for row in _cab().get("cargo", []):
		if int(row[0]) == id:
			n += int(row[1])
	return n


## Гондола встала у опоры c.
func _arrive(c: Vector2i) -> bool:
	var cw: Cableway = World.cableway
	return await wait_until(func() -> bool:
		return cw.cabin_stop(_cab()) == c and int(_cab()["st"]) == Cableway.ST_STOP, 12.0)


## Позвать гондолу к опоре c (как E героя по опоре) и дождаться её там.
func _send(c: Vector2i) -> bool:
	World.cableway.call_to(c)
	return await _arrive(c)


## Площадка в небе: 40 клеток, где земля ниже всего.
func _pick_x() -> int:
	var best: int = 20
	var best_row: int = -1
	for x0 in range(10, World.W - 56, 8):
		var top: int = World.H
		for x in range(x0, x0 + 44):
			top = mini(top, int(World.surface[x]))
		if top > best_row:
			best_row = top
			best = x0
	return best + 6


func _clear(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			World.set_tile(x, y, IDs.T.AIR)


func _items_of(id: int) -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				n += c.count
	return n
