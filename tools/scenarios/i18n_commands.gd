extends ScenarioBase
## Язык игры, этап Л3з (docs/adr/0013-localization.md): ответы хоста на остальные команды
## клиента — на языке того, кто читает. Печь пекарни (BAKE), лавка и прокат (RENT), стол с
## печатью в ратуше (ERRAND), рыбка лапами (FISH), окна построек (NEURON: нейрон, копилка,
## прокат, ящик запроса, ящик заказа, пульт заводного котика, замок ящика без хозяина) и
## подарок рассвета (UNLOCK) отвечают ключом каталога или Tr.pack, а переводит ответ клиент
## (InvOps._on_result); своё окно — Tr.shown.
##  * ответ, собранный по-русски, у читающего по-английски — английский, без кириллицы;
##  * тот же ответ, собранный по-английски, у читающего по-русски — тот же, что собранный
##	по-русски: внутри нет готового перевода того, кто собирал;
##  * снова по-русски — те же ответы, что в начале.

const EN: String = "en"
## Ник хозяина проката: латиницей — проверка ищет кириллицу в ответе.
const NICK: String = "Tim"

var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var ru_built: Dictionary = _packs()
	var ru: Dictionary = _shown(ru_built)
	ok("по-русски ответы прежние: «%s», «%s», «%s»" % [ru.get("ящик заказа/заказ"), ru.get("нейрон/забыл"), ru.get("поручение/сдано")],
			String(ru.get("ящик заказа/заказ", "")) == "Заказ: стекло × %d. Работники рядом несут и делают, пока не станет столько." % OrderBox.DEFAULT_COUNT
			and String(ru.get("нейрон/забыл", "")) == "Нейрон забыл всё: веса 0, порог %d." % Neuron.T_START
			and String(ru.get("поручение/сдано", "")).begins_with("Шлёп! Печать ратуши: поручение выполнено. Тебе — ")
			and String(ru.get("поручение/сдано", "")).ends_with(" Рюкзак полон: награда лежит за дверью ратуши. Теперь ты — гость города!")
			and String(ru.get("печь/не хватает", "")).begins_with("Для пирога нужно: мука, яйцо, ")
			and String(ru.get("прокат/занят", "")) == "Прокат уже занят: хозяин — %s" % NICK)
	Tr.set_language(EN, false)
	_check(ru, _shown(ru_built))
	var en_built: Dictionary = _packs()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _shown(en_built)
	ok("собранные по-английски ответы по-русски — те же, что собранные по-русски: перевода внутри нет",
			back == ru, _diff(ru, back))
	ok("снова по-русски — ответы те же", _shown(_packs()) == ru, _diff(ru, _shown(_packs())))
	finish()


## Ответы, как их собирает хост для клиента: ключ или Tr.pack. Ключ — «что/случай». Постройки
## каждый раз новые: ответы окон меняют их состояние.
func _packs() -> Dictionary:
	var out: Dictionary = {}
	_bake(out)
	_shop(out)
	_errand(out)
	_windows(out)
	out["рыбка лапами/осталось"] = Fishery.left_pack(8, 12)
	out["подарок/ещё нет"] = player.gift_take(0) if not player.gift_pending else Player.GIFT_NO_CARD
	out["подарок/нет карточки"] = Player.GIFT_NO_CARD
	out["ящик без хозяина"] = NetLapse.settings_pack(0)
	out["ящик без хозяина, срок"] = NetLapse.settings_pack(0, 3)
	return out


## Печь пекарни и печка: чего не хватает на пирог и где это взять; пирог готов.
func _bake(out: Dictionary) -> void:
	var keep: Dictionary = {}
	for id in Oven.part_ids():
		keep[int(id)] = player.inv.count_of(int(id))
		player.inv.remove_id(int(id), int(keep[int(id)]))
	out["печь/не хватает"] = HouseInterior.bake(player)
	for id in keep:
		player.inv.add(int(id), int(keep[id]))
	out["печь/пирог"] = HouseInterior.PIE_READY
	out["печка/не хватает муки и яйца"] = Oven.lack_pack([[IDs.I.FLOUR, 1], [IDs.I.EGG, 2]])


## Лавка Города и прокат курорта: чего нет, далеко, занят.
func _shop(out: Dictionary) -> void:
	out["лавка/такого нет"] = String(CityShop.hand_out(player, IDs.I.STONE)["text"])
	out["лавка/далеко"] = String(CityShop.hand_out(player, IDs.I.PIE)["text"])
	out["прокат/такого нет"] = SkiRental.hand_out(player, IDs.I.STONE)
	out["прокат/далеко"] = SkiRental.hand_out(player, IDs.I.SLED)
	var r: SkiRental = MachineBase.create("SkiRental") as SkiRental
	r.stamp(player)
	r.owner_nick = NICK
	out["прокат/занят"] = r.claim(player)
	r.free()


## Стол с печатью в ратуше: на лугу ратуши нет; принеси ещё; сдано — с полным рюкзаком и званием.
func _errand(out: Dictionary) -> void:
	var ord: Dictionary = CityBoard.ORDERS[0]
	out["поручение/на лугу"] = String(CityBoard.hand_in(player)["text"])
	out["поручение/принеси"] = CityBoard.need_pack(ord, 3)
	out["поручение/сдано"] = CityBoard.done_pack(ord, true, 1)


## Окна построек (InvOp.NEURON): нейрон, копилка, ящик запроса, ящик заказа, пульт котика.
func _windows(out: Dictionary) -> void:
	var n: Neuron = MachineBase.create("Neuron") as Neuron
	out["нейрон/ошибка"] = n.teach(true)
	out["нейрон/верно"] = n.teach(n.firing)
	n.reset_learning()
	out["нейрон/забыл"] = n.last_note
	n.free()
	var pail: FishPail = MachineBase.create("Pail") as FishPail
	pail.owner_uid = WormPets.uid_of(player)
	pail.level = FishPail.max_level()
	out["копилка/самая большая"] = pail.grow(player)
	pail.free()
	var box: RequestBox = MachineBase.create("RequestBox") as RequestBox
	out["ящик запроса/держать"] = box.step_keep(true)
	out["ящик запроса/без предела"] = box.step_keep(false)
	for i in WormPets.CARGO.size():
		out["ящик запроса/груз %d" % i] = box.toggle_ask(i)
	box.free()
	var order: OrderBox = MachineBase.create("OrderBox") as OrderBox
	out["ящик заказа/заказ"] = order.set_order(0, IDs.I.GLASS)
	out["ящик заказа/больше"] = order.step(0, true)
	out["ящик заказа/уже заказана"] = order.set_order(1, IDs.I.GLASS)
	out["ящик заказа/нельзя"] = order.set_order(1, IDs.I.RENT_SLED)
	out["ящик заказа/пустая ячейка"] = order.step(2, true)
	order.want_n[0] = OrderBox.MAX_COUNT
	out["ящик заказа/не больше"] = order.step(0, true)
	order.want_n[0] = 1
	out["ящик заказа/снят"] = order.step(0, false)
	order.free()
	var console: ClockworkConsole = MachineBase.create("Clockwork") as ClockworkConsole
	var bag: Inventory = player.inv
	var slot: int = -1
	for i in bag.slots.size():
		if (bag.slots[i] as ItemStack).is_empty():
			slot = i
			break
	if slot >= 0:
		bag.slots[slot] = ItemStack.new(IDs.I.PLANKS, 2)
		out["пульт/образец"] = console.net_cmd(player, ClockworkConsole.ACT_WANT, slot)
		bag.slots[slot] = ItemStack.new()
	console.free()


## Строки на языке того, кто читает (как их покажет клиент: InvOps._on_result).
func _shown(packs: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in packs:
		out[key] = Tr.shown(String(packs[key]))
	return out


## По-английски каждый ответ — без кириллицы и не тот, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("ответы на команды клиента (%d) — по-английски у читающего по-английски" % en.size(), _bad.is_empty() and en.size() >= 30,
			" | ".join(_bad.slice(0, 6)))
	ok("пирог, прокат и образец: «%s», «%s», «%s»" % [en.get("печь/не хватает"), en.get("прокат/занят"), en.get("пульт/образец")],
			String(en.get("прокат/занят", "")).ends_with(NICK) and String(en.get("пульт/образец", "")) == "The kitty takes only: planks.")


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
