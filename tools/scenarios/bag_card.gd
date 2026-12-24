extends ScenarioBase
## После гибели карточка «Сейчас» ведёт за мешком (HUD._set_bag_card, #1516). Прогон «Снега» (сид 777)
## 24.12.2026: котик погиб под землёй с одиннадцатью кристаллами из четырнадцати, проснулся в лагере —
## карточка считала «Кристалл глитча 0/14» и звала копать заново.
##  * погиб с вещами — «Забери свой мешок», в строке — что в нём, стрелка к мешку;
##  * рюкзак полон у самого мешка — «Освободи место в рюкзаке»;
##  * забрал — карточка снова о деле; погиб с пустыми лапами — о мешке ни слова;
##  * не пошёл за BAG_CARD_SEC секунд — карточка его отпускает;
##  * чужой мешок (игра по сети) не зовёт.

var _hud: HUD = null
var _home: Vector2 = Vector2.ZERO
var _kept: Array = []


func run() -> void:
	Game.time_of_day = 0.3
	_hud = UI.hud
	stand_in_corridor(2)
	_home = player.global_position
	for i in player.inv.slots.size():
		_kept.append(player.inv.slots[i])
		player.inv.slots[i] = ItemStack.new()
	_look()
	var before: String = _hud.card_text
	await _bag_waits(before)
	_empty_paws()
	_expires()
	_strangers()
	for i in _kept.size():
		player.inv.slots[i] = _kept[i]
	player.inv.changed.emit()
	_hud._bag_t = 0.0
	player.global_position = _home
	player.invuln = 0.0
	finish()


func _look() -> String:
	_hud._note_bag()
	_hud._compute_tracker()
	return _hud.card_text


func _seen() -> String:
	return "«%s» · %s · %s" % [_hud.card_text, _hud._call_caption, _hud.card_at]


## Погиб там, где стоит, и проснулся за двадцать клеток. Мешок, если он есть.
func _die() -> ItemEntity:
	var spot: Vector2 = player.global_position
	player.dead = true
	var bag: ItemEntity = player.drop_hotbar_bag()
	_look()
	player.respawn_at(spot + Vector2(20 * World.TILE, 0))
	return bag


func _bag_waits(before: String) -> void:
	player.inv.slots[0] = _stack(IDs.I.CRYSTAL, 11)
	player.inv.slots[1] = _stack(IDs.I.COAL, 9)
	player.inv.slots[2] = _stack(IDs.I.STONE, 5)
	var bag: ItemEntity = _die()
	ok("погиб с вещами — «Забери свой мешок»", _look() == "Забери свой мешок", _seen())
	ok("в строке — чего больше всего", _hud._call_caption == "Кристалл глитча ×11, Уголь ×9 и ещё 1", _seen())
	ok("стрелка — к мешку, а не к старому делу", _hud.card_at != Vector2.INF
			and _hud.card_at.distance_to(bag.global_position) < 4.0 * World.TILE, _seen())
	player.global_position = bag.global_position + Vector2(World.TILE, 0)
	for i in player.inv.slots.size():
		player.inv.slots[i] = _stack(IDs.I.CLAY, 50)
	ok("у мешка с полным рюкзаком — «Освободи место в рюкзаке»", _look() == "Освободи место в рюкзаке", _seen())
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	bag._collect_bag(player)
	ok("забрал — всё на месте", player.inv.count_of(IDs.I.CRYSTAL) == 11 and player.inv.count_of(IDs.I.STONE) == 5)
	await wait(0.1)
	ok("забрал — карточка снова о деле", not _look().contains("мешок") and _hud._bag_t == 0.0, "%s, было «%s»" % [_seen(), before])


func _empty_paws() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	var bag: ItemEntity = _die()
	ok("погиб с пустыми лапами — о мешке ни слова", bag == null and not _look().contains("мешок") and _hud._bag_t == 0.0, _seen())


func _expires() -> void:
	player.inv.slots[0] = _stack(IDs.I.CRYSTAL, 3)
	var bag: ItemEntity = _die()
	var called: bool = _look() == "Забери свой мешок"
	_hud._bag_t = HUD.STATE_RECHECK_SEC
	ok("не пошёл за мешком — карточка отпускает", called and not _look().contains("мешок"), _seen())
	bag.queue_free()


func _strangers() -> void:
	player.inv.slots[0] = _stack(IDs.I.CRYSTAL, 3)
	var bag: ItemEntity = _die()
	bag.bag_owner = int(player.net_uid) + 7
	ok("чужой мешок не зовёт", not _look().contains("мешок"), _seen())
	bag.queue_free()


func _stack(id: int, n: int) -> ItemStack:
	return ItemStack.new(id, n)
