class_name WorldHold
extends RefCounted
## Трюм котолёта (docs/adr/0009-living-universe.md, § 7, этап К5б; #1078): груз, который игрок
## везёт в соседний мир созвездия. Рюкзак между мирами не летит (ADR-009, § 8) — летит трюм: у
## каждого игрока свой отсек до Balance.HOLD_SLOTS стопок. Положил в кабине (ящик «Трюм» у
## дверцы, RocketCabin) — при рейсе в соседний мир отсек уходит записью в папку созвездия
## (Links.send_cargo) и в мире прилёта ложится в отсек того же игрока: там его и забирают.
## Мир прилёта не поднялся за Links.CARGO_RETURN — груз возвращается в отсек мира отлёта
## (Links.reclaim_cargo).
##
## Чего не возят (why): блоков своего мира (custom — в другом мире под тем же номером другой
## блок), старых предметов и того, что этот мир выдаёт новичкам даром (rules.starter_kit и
## starter_extra файла мира): слетал в «Космосклон» — и привёз бы домой элитры мимо всей цепочки.
##
## Считает хост; отсек игрока клиенту — в кадре ROCKET (wire, mine_from), команды «положить» и
## «забрать» — InvOp.VOYAGE (Voyage.Act.HOLD_PUT, HOLD_TAKE).

## uid игрока → Array[ItemStack] (хост). Пустой отсек не хранится.
var rows: Dictionary = {}
## Хост: у кого груз прилетел или вернулся, а игроку ещё не сказано (uid → true).
var news: Dictionary = {}
## Клиент: свой отсек из кадра ROCKET — [[предмет, сколько], …].
var mine: Array = []


func clear() -> void:
	rows.clear()
	news.clear()
	mine = []


## Почему вещь id не возят в другой мир ("" — возят).
static func why(id: int) -> String:
	if id >= IDs.I.CUSTOM_0 and id <= IDs.I.CUSTOM_7:
		return "Блоки этого мира в других мирах — другие: их в трюм не берут."   # i18n: таблица
	if id <= IDs.I.NONE or not DB.item_defs.has(id) or DB.item_legacy(id):
		return "Это в другой мир не возят."   # i18n: таблица
	if gifts().has(id):
		return "Это мир дарит новичкам — отсюда его не вывозят."   # i18n: таблица
	return ""


## Что этот мир дарит новичкам по своему файлу (rules.starter_kit, starter_extra): {предмет: true}.
## Обычный набор — фонари, уголь, камень — есть в каждом мире, его возить можно.
static func gifts() -> Dictionary:
	var out: Dictionary = {}
	if not WorldPack.active():
		return out
	var rules: Dictionary = WorldPack.data.get("rules", {})
	var own = rules.get("starter_kit")
	if own is Array:
		for e in own:
			out[int(e[0])] = true
	var extra = rules.get("starter_extra", [])
	if extra is Array:
		for e2 in extra:
			out[int(e2[0])] = true
	return out


## Чей отсек у героя: uid игрока (0 — без профиля: груз такому не лететь).
static func key_of(hero) -> int:
	return int(hero.get("net_uid")) if hero != null and is_instance_valid(hero) else 0


## Отсек героя: [[предмет, сколько], …] (у семечка с памятью — третьим полем ДНК, #955). Клиент
## знает только свой — из кадра ROCKET.
func of(hero) -> Array:
	if Net.is_client():
		return mine
	return list_of(key_of(hero))


func list_of(uid: int) -> Array:
	var out: Array = []
	for s in rows.get(uid, []):
		if not (s as ItemStack).is_empty():
			out.append([s.id, s.count] if s.dna == 0 else [s.id, s.count, s.dna])
	return out


## Положить в отсек героя стопку из ячейки slot его рюкзака (хост). Влезает не вся — кладётся
## сколько влезло. Итог — строка герою (Tr.pack: переводит тот, кто её увидит).
func put(hero, slot: int) -> String:
	var inv = hero.inv
	if slot < 0 or slot >= inv.slots.size() or (inv.slots[slot] as ItemStack).is_empty():
		return "Возьми в лапу то, что повезёшь в другой мир, — и E у трюма."   # i18n: таблица
	var st: ItemStack = inv.slots[slot]
	var no: String = why(st.id)
	if no != "":
		return no
	var uid: int = key_of(hero)
	if uid == 0:
		return "Груз в другой мир возят только игроки с профилем."   # i18n: таблица
	var room: Array[ItemStack] = _room(uid, Balance.HOLD_SLOTS)
	var item: int = st.id
	var left: int = Inventory.stack_into(room, item, st.count, 0, -1, st.dna)
	var moved: int = st.count - left
	if moved <= 0:
		return Tr.pack("Трюм полон: {n} {stacks}. Забери что-нибудь — E с пустой лапой.",
				{"n": Balance.HOLD_SLOTS, "stacks": Tr.plural(Balance.HOLD_SLOTS, ["стопка", "стопки", "стопок"])})
	inv.remove_at(slot, moved)
	inv.changed.emit()
	_store(uid, room)
	return Tr.pack("В трюме: {item} ×{n}. Полетишь в другой мир — груз полетит с тобой.",
			{"item": Tr.word(DB.item_name(item)), "n": moved})


## Забрать всё из отсека героя в рюкзак (хост). Не влезло — остаётся в трюме.
func take(hero) -> String:
	var uid: int = key_of(hero)
	var have: Array = list_of(uid)
	if have.is_empty():
		return "Трюм пуст. Возьми в лапу то, что повезёшь в другой мир, — и E у трюма."   # i18n: таблица
	var room: Array[ItemStack] = []
	var got: int = 0
	for e in have:
		var memory: int = int(e[2]) if (e as Array).size() > 2 else 0
		var left: int = hero.inv.add(int(e[0]), int(e[1]), memory)
		if left < int(e[1]):
			got += 1
		if left > 0:
			room.append(ItemStack.new(int(e[0]), left, memory))
	_store(uid, room)
	if room.is_empty():
		return Tr.pack("Из трюма — всё тебе: {n} {stacks}.", {"n": got, "stacks": Tr.plural(got, ["стопка", "стопки", "стопок"])})
	return "Рюкзак полон — часть груза осталась в трюме."   # i18n: таблица


## Отсек uid стопками для раскладки: не меньше n ячеек (пустые — в конце).
func _room(uid: int, n: int) -> Array[ItemStack]:
	var out: Array[ItemStack] = []
	for s in rows.get(uid, []):
		out.append(ItemStack.new((s as ItemStack).id, (s as ItemStack).count, (s as ItemStack).dna))
	while out.size() < n:
		out.append(ItemStack.new())
	return out


func _store(uid: int, room: Array) -> void:
	var keep: Array[ItemStack] = []
	for s in room:
		if not (s as ItemStack).is_empty():
			keep.append(s)
	if keep.is_empty():
		rows.erase(uid)
	else:
		rows[uid] = keep


# ------------------------------------------------------------------ РЕЙС

## Хост: герой p улетает рейсом созвездия в мир с карточкой card — его отсек уходит грузом в
## папку созвездия. true — груз улетел (отсек пуст); false — груза не было или папка не приняла
## (тогда груз остаётся в трюме, герою сказано).
func ship(p, card: Dictionary) -> bool:
	var uid: int = key_of(p)
	var items: Array = list_of(uid)
	if items.is_empty():
		return false
	var nick: String = String(p.get("nick"))
	if not Links.send_cargo(String(card.get("id", "")), uid, nick, items):
		p.tell(Tr.pack("Груз не полетел — он остался в трюме мира «{world}».", {"world": Tr.word(Links.title())}),
				Color(1.0, 0.7, 0.4))
		return false
	rows.erase(uid)
	return true


## Хост: груз пришёл в этот мир (рейс сюда) или вернулся (мир прилёта не поднялся) — в отсек
## игрока uid. На прилёте места не жалко: отсек может стать больше обычного, лишь бы ничего не
## пропало. Кривые строки пропускаются.
func receive(uid: int, items: Array) -> int:
	if uid == 0:
		return 0
	var room: Array[ItemStack] = _room(uid, 0)
	var n: int = 0
	for e in items:
		if not (e is Array) or (e as Array).size() < 2 or (e as Array).size() > 3:
			continue
		var item: int = int(e[0])
		var count: int = int(e[1])
		if count <= 0 or why_alien(item) != "":
			continue
		# Семечко, которое помнит дерево (#955), помнит его и в другом мире.
		var memory: int = Plant.seed_memory(item, int(e[2])) if (e as Array).size() == 3 else 0
		var cap: int = room.size() + ceili(float(count) / float(maxi(1, DB.item_max_stack(item))))
		while room.size() < cap:
			room.append(ItemStack.new())
		Inventory.stack_into(room, item, count, 0, -1, memory)
		n += count
	_store(uid, room)
	if n > 0:
		news[uid] = true
	return n


## Почему чужой груз в этом мире не берут ("" — берут): то же, что why, но без подарков мира —
## их сюда возить можно, нельзя только вывозить.
static func why_alien(id: int) -> String:
	if id <= IDs.I.NONE or not DB.item_defs.has(id) or DB.item_legacy(id):
		return "нет такого"   # i18n: нет
	if id >= IDs.I.CUSTOM_0 and id <= IDs.I.CUSTOM_7:
		return "свой блок мира"   # i18n: нет
	return ""


## Хост: сказать игроку p, что в трюме его ждёт груз (прилетел или вернулся).
func tell_news(p) -> void:
	var uid: int = key_of(p)
	if not news.has(uid):
		return
	news.erase(uid)
	var have: Array = list_of(uid)
	if have.is_empty():
		return
	p.tell(Tr.pack("В трюме котолёта твой груз: {n} {stacks}. Зайди в кабину — E у ящика «Трюм».",
			{"n": have.size(), "stacks": Tr.plural(have.size(), ["стопка", "стопки", "стопок"])}), Color(0.7, 0.95, 1.0))


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

## Кадр ROCKET: отсеки игроков, которые сейчас в мире, — {uid: [предмет, сколько, …]}.
func wire() -> Dictionary:
	var out: Dictionary = {}
	for p in Game.players:
		if p == null or not is_instance_valid(p):
			continue
		var uid: int = key_of(p)
		var flat: PackedInt32Array = PackedInt32Array()
		for e in list_of(uid):
			flat.append(int(e[0]))
			flat.append(int(e[1]))
		if not flat.is_empty():
			out[uid] = flat
	return out


## Клиент: свой отсек из кадра ROCKET. Кривое пропускается.
func mine_from(hd) -> void:
	mine = []
	if not (hd is Dictionary):
		return
	var own = (hd as Dictionary).get(int(Net.local_profile.get("uid", 0)))
	if not (own is PackedInt32Array or own is Array):
		return
	var flat: Array = Array(own)
	for i in range(0, flat.size() - 1, 2):
		var item: int = int(flat[i])
		if why_alien(item) == "" and int(flat[i + 1]) > 0 and mine.size() < Balance.HOLD_SLOTS * 4:
			mine.append([item, clampi(int(flat[i + 1]), 1, 9999)])


## Запись в файл мира: [[uid, [[предмет, сколько], …]], …] (пустой трюм — пустой список).
func save() -> Array:
	var out: Array = []
	for uid in rows:
		var items: Array = list_of(int(uid))
		if not items.is_empty():
			out.append([int(uid), items])
	return out


func load_rows(v) -> void:
	rows.clear()
	news.clear()
	if not (v is Array):
		return
	for e in v:
		if e is Array and (e as Array).size() == 2 and e[1] is Array:
			receive(int(e[0]), e[1])
	news.clear()


## «Резиновый блок ×6, Стекло ×20» — на языке игрока.
static func list_text(items: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for e in items:
		parts.append("%s ×%d" % [Tr.s(DB.item_name(int(e[0]))), int(e[1])])
	return ", ".join(parts)
