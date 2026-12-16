extends ScenarioBase
## Язык игры, этап Л3е (docs/adr/0013-localization.md): ответы хоста на команды клиента — на
## языке того, кто читает. Хост отвечает ключом каталога или Tr.pack — итог InvOps (забрать,
## переложить, забрать всё, сложить всё, бросить, скрафтить), запертый сундук, отказы «не
## забрать» построек и короткие отказы команды, — а переводит ответ клиент (InvOps._on_result).
##  * ответ, собранный по-русски, у читающего по-английски — английский, без кириллицы;
##  * тот же ответ, собранный по-английски, у читающего по-русски — тот же, что собранный
##	по-русски: внутри нет готового перевода того, кто собирал;
##  * ответ длиннее прежних 255 байт доходит целым: причина в CMD_RESULT — u16 длина;
##  * снова по-русски — те же ответы, что в начале.

const EN: String = "en"
## Ник хозяина чужих построек: латиницей — проверка ищет кириллицу в ответе.
const NICK: String = "Tim"

var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var ru_built: Dictionary = _packs()
	var ru: Dictionary = _shown(ru_built)
	ok("по-русски ответы прежние: «%s», «%s», «%s»" % [ru.get("забрать стопку"), ru.get("бросить"), ru.get("сундук пуст")],
			String(ru.get("забрать стопку", "")) == "Забрано в инвентарь: %s ×5" % DB.item_name(IDs.I.COAL)
			and String(ru.get("бросить", "")).begins_with("Брошено: %s ×2." % DB.item_name(IDs.I.GLASS))
			and String(ru.get("сундук пуст", "")) == "Сундук пуст."
			and String(ru.get("не забрать/копилка", "")) == "Это копилка котика %s" % NICK)
	Tr.set_language(EN, false)
	_check(ru, _shown(ru_built))
	var en_built: Dictionary = _packs()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _shown(en_built)
	ok("собранные по-английски ответы по-русски — те же, что собранные по-русски: перевода внутри нет",
			back == ru, _diff(ru, back))
	_long()
	ok("снова по-русски — ответы те же", _shown(_packs()) == ru, _diff(ru, _shown(_packs())))
	finish()


## Ответы, как их собирает хост для клиента: ключ или Tr.pack. Ключ — «что/случай».
func _packs() -> Dictionary:
	var out: Dictionary = {}
	var bag: Inventory = Inventory.new()
	var box: Chest = MachineBase.create("Chest") as Chest
	box.slots[0] = ItemStack.new(IDs.I.COAL, 5)
	out["забрать стопку"] = String(InvOps.quick_from_chest(bag, box, 0)["pack"])
	out["стопку в сундук"] = String(InvOps.quick_from_inv(bag, box, 0)["pack"])
	out["забрать всё"] = String(InvOps.take_all(bag, box)["pack"])
	out["сундук пуст"] = String(InvOps.take_all(bag, box)["pack"])
	out["сложить всё, рюкзак пуст"] = String(InvOps.put_all(bag, box)["pack"])
	out["из хотбара в рюкзак"] = String(InvOps.quick_from_inv(bag, null, 0)["pack"])
	out["сложить всё"] = String(InvOps.put_all(bag, box)["pack"])
	box.free()
	out["бросить"] = InvOps.drop_pack(IDs.I.GLASS, 2)
	out["бросить за дверь"] = InvOps.drop_pack(IDs.I.GLASS, 2, true)
	out["скрафтить"] = InvOps.craft_pack(player, IDs.I.COPPER_INGOT, 2)
	out["сундук заперт"] = NetLapse.locked_pack(0)
	out["сундук заперт, забрать"] = NetLapse.locked_pack(0, true)
	out["станет общим"] = NetLapse.soon_pack(3)
	out["отказ/сундук далеко"] = InvOps.FAR_CHEST
	out["отказ/постройка далеко"] = InvOps.FAR_MACHINE
	out["отказ/опоздали"] = InvOps.LATE
	out["отказ/нет ячейки"] = InvOps.NO_SLOT
	out["отказ/ячейка заперта"] = InvOps.LOCKED_SLOT
	out["отказ/прокатное"] = InvOps.RENT_STAYS
	_denied(out)
	return out


## «Не забрать»: чужая копилка, прилавок, почтовая площадка, прокат, рабочее место с работником.
func _denied(out: Dictionary) -> void:
	var uid: int = WormPets.uid_of(player) + 7
	for kind in ["Pail", "Stall", "Mail", "Cart"]:
		var m: MachineBase = MachineBase.create(kind)
		m.set("owner_uid", uid)
		m.set("owner_nick", NICK)
		if m is Workplace:
			(m as Workplace).worker = 1
		out["не забрать/%s" % {"Pail": "копилка", "Stall": "прилавок", "Mail": "почта", "Cart": "тележка"}[kind]] = \
				m.pickup_denied_for(player)
		m.free()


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
	ok("ответы клиенту (%d) — по-английски у читающего по-английски" % en.size(), _bad.is_empty() and en.size() >= 20,
			" | ".join(_bad.slice(0, 6)))
	ok("забрать и копилка: «%s», «%s»" % [en.get("забрать стопку"), en.get("не забрать/копилка")],
			String(en.get("забрать стопку", "")).ends_with(" ×5") and String(en.get("не забрать/копилка", "")).contains(NICK))


## Длинный ответ — запертый сундук со сроком: упакованный, он длиннее 255 байт.
func _long() -> void:
	var pack: String = Tr.join([NetLapse.locked_pack(0), NetLapse.soon_pack(3)], " ")
	var bytes: int = pack.to_utf8_buffer().size()
	var back: Dictionary = NetCodec.decode_cmd_result(NetCodec.encode_cmd_result(7, false, pack))
	ok("ответ длиннее 255 байт (%d) доходит целым" % bytes, bytes > 255 and String(back.get("reason", "")) == pack
			and Tr.shown(String(back.get("reason", ""))).ends_with("он станет общим."), Tr.shown(String(back.get("reason", ""))))


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
