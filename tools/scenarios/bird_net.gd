extends ScenarioBase
## Сачок (#1210, docs/adr/0025-bird-feather.md § 11; хотелка детей: «сачок — ловить птиц живыми»).
##  * предмет: в рюкзаке один, не ставится и не естся; лапками — брёвна и колоски, раздел «Основа»;
##    строка рецепта появляется с колоском или пером; описание и шаги есть;
##  * сачок в лапе — подсказка: на ПК ЛКМ по птице, на телефоне тап;
##  * взмах сачком ловит птицу живой: она улетает вверх, её не поймать и не сбить второй раз; перо
##    и рыбки — как со сбитой, элитр нет даже при удаче; строка «В сачке — …», с первым пером —
##    как им взмахнуть; птица — в птичий альбом, повтор без строки альбома;
##  * сачок ловит чуть дальше когтей; без сачка взмах сбивает птицу, как раньше;
##  * тень под курсором сачок бьёт, как когти: бой важнее охоты;
##  * мастерская альбом не пишет; личное событие альбома птиц — туда-обратно.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 40
const HALL_H: int = 14

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	Game.fish_in_scenario = true
	_item()
	await _hint()
	await _catch()
	await _again()
	await _reach()
	await _claws()
	await _foe()
	await _creative()
	_net()
	_clear_album()
	_take_all()
	Game.fish_in_scenario = false
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРЕДМЕТ

func _item() -> void:
	var id: int = IDs.I.NET
	ok("сачок — предмет: один в ячейке, не ставится и не естся", DB.item_defs.has(id) and DB.item_name(id) == "Сачок"
			and DB.item_place(id) == "" and DB.item_max_stack(id) == 1 and DB.item_food(id) <= 0.0)
	var r: Dictionary = DB.find_recipe_for(id)
	ok("лапками: %d бревна и %d колоска, раздел «Основа»" % [Balance.NET_LOGS, Balance.NET_WHEAT], not r.is_empty()
			and String(r["station"]) == "hand" and int(r["in"].get(IDs.I.LOG, 0)) == Balance.NET_LOGS
			and int(r["in"].get(IDs.I.WHEAT, 0)) == Balance.NET_WHEAT and r["in"].size() == 2 and int(r["amount"]) == 1
			and CraftCats.of(id) == CraftCats.BASE, str(r.get("in", {})))
	var hidden: bool = not DB.recipe_unlocked(r, player)
	player.inv.add(IDs.I.WHEAT, 1)
	var shown: bool = DB.recipe_unlocked(r, player)
	player.inv.remove_id(IDs.I.WHEAT, 1)
	ok("строка сачка появляется с колоском в рюкзаке", hidden and shown)
	ok("у сачка есть описание и шаги", ItemNotes.about(id) != "" and ItemNotes.howto(id).size() >= 3
			and ItemNotes.how_to_get(IDs.I.FEATHER).contains("сачком"), ItemNotes.how_to_get(IDs.I.FEATHER))
	ok("сачок достаёт дальше когтей, но не через полэкрана", Balance.NET_REACH > 20.0 and Balance.NET_REACH <= 40.0)


func _hint() -> void:
	await _stand(6)
	_hold_net()
	aim(player.global_position + Vector2(0.0, -90.0))
	await wait(0.3)
	var pc: String = UI.hud.hint_text
	UI.touch_on = true
	await wait(0.3)
	var phone: String = UI.hud.hint_text
	UI.touch_on = false
	ok("сачок в лапе — подсказка: на ПК ЛКМ по птице, на телефоне тап", pc == HUD.HINT_NET and phone == HUD.TOUCH_NET,
			"«%s» / «%s»" % [pc, phone])


# ------------------------------------------------------------------ ПОЙМАЛ

func _catch() -> void:
	_clear_album()
	await _stand(6)
	_hold_net()
	player.feather_told = false
	UI.hud.clear_notes()
	var fish0: int = Game.shift_fish
	# Удача на элитры: со сбитой упали бы, а из сачка — нет.
	var bird: Bird = _put_bird(player.global_position + Vector2(30.0, -14.0), true)
	await _slash(bird.global_position)
	ok("взмах сачком поймал птицу живой: она отпущена и улетает", is_instance_valid(bird) and bird.freed
			and bird.state == Bird.St.LEAVE)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == Balance.BIRD_FEATHERS, 4.0)
	ok("на память — перо, рыбки — как за сбитую, элитр нет", got and Game.shift_fish == fish0 + Game.FISH_BIRD
			and player.inv.count_of(IDs.I.ELYTRA) == 0 and _on_ground(IDs.I.ELYTRA) == 0,
			"перьев %d, рыбок +%d" % [player.inv.count_of(IDs.I.FEATHER), Game.shift_fish - fish0])
	var name: String = BirdAlbum.bird_name(World.biome)
	ok("строка: «В сачке — %s!», с первым пером — как им взмахнуть" % name, note_has("В сачке — %s!" % name)
			and note_has("взмахни правой кнопкой мыши") and player.feather_told, _notes())
	ok("птица — в птичьем альбоме, строка со счётом", BirdAlbum.has(World.biome) and BirdAlbum.count() == 1
			and note_has("В птичьем альбоме новая птичка: %s. Собрано 1 из %d." % [name, BirdAlbum.lands().size()]), _notes())
	# Отпущенную не поймать и не сбить: взмах мимо, пера больше нет.
	await wait(0.5)
	await _slash(bird.global_position if is_instance_valid(bird) else player.global_position + Vector2(30.0, -14.0))
	await wait(0.3)
	ok("отпущенную второй раз не поймать и не сбить", is_instance_valid(bird) and bird.alive and bird.freed
			and player.inv.count_of(IDs.I.FEATHER) == Balance.BIRD_FEATHERS and not bird.hit_test(bird.global_position, 30.0))
	# Отпущенная летит вверх сквозь камень и пропадает высоко над землёй.
	var y0: float = bird.global_position.y
	var bird_id: int = bird.get_instance_id()
	bird.set_physics_process(true)
	await wait(0.4)
	var up: bool = is_instance_valid(bird) and bird.global_position.y < y0 - 20.0
	# Ждём по номеру узла: лямбда с самой птицей ругалась бы, когда узел освободят.
	var gone: bool = await wait_until(func() -> bool: return not is_instance_id_valid(bird_id), 20.0)
	ok("отпущенная улетает вверх и пропадает", up and gone)


func _again() -> void:
	await _stand(6)
	_hold_net()
	UI.hud.clear_notes()
	var bird: Bird = _put_bird(player.global_position + Vector2(-30.0, -14.0), false)
	await _slash(bird.global_position)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == 2 * Balance.BIRD_FEATHERS, 4.0)
	ok("вторая птица того же края: строка короткая, в альбом второй раз не идёт", got and bird.freed
			and note_has("В сачке —") and not note_has("правой кнопкой") and not note_has("В птичьем альбоме")
			and BirdAlbum.count() == 1, _notes())
	_drop_bird(bird)


func _reach() -> void:
	await _stand(6)
	# Курсор в 24 px от птицы: когти (20 px) не достают, сачок (NET_REACH) — достаёт.
	var bird: Bird = _put_bird(player.global_position + Vector2(30.0, -20.0), false)
	select_empty_slot()
	await _slash(bird.global_position + Vector2(24.0, 0.0))
	var missed: bool = is_instance_valid(bird) and bird.alive and not bird.freed
	await wait(0.5)
	_hold_net()
	await _slash(bird.global_position + Vector2(24.0, 0.0))
	ok("в 24 px от птицы когти не достают, сачок ловит", missed and is_instance_valid(bird) and bird.freed)
	_drop_bird(bird)


func _claws() -> void:
	await _stand(6)
	select_empty_slot()
	var feathers: int = player.inv.count_of(IDs.I.FEATHER)
	var bird: Bird = _put_bird(player.global_position + Vector2(30.0, -14.0), false)
	await _slash(bird.global_position)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FEATHER) == feathers + Balance.BIRD_FEATHERS, 4.0)
	ok("без сачка взмах сбивает птицу, как раньше", got and (not is_instance_valid(bird) or not bird.alive))


func _foe() -> void:
	await _stand(6)
	_hold_net()
	var at: Vector2 = player.global_position + Vector2(40.0, 0.0)
	var foe: Node = spawn_phantom_at(at, "shade")
	if foe == null:
		ok("тень появилась", false)
		return
	foe.set_physics_process(false)
	foe.global_position = at
	var hp0: float = float(foe.get("hp"))
	var bird: Bird = _put_bird(at + Vector2(6.0, -4.0), false)
	await _slash(at)
	ok("тень под курсором сачок бьёт, как когти, а птицу рядом не ловит", float(foe.get("hp")) < hp0
			and is_instance_valid(bird) and not bird.freed, "здоровье тени %.0f → %.0f" % [hp0, float(foe.get("hp"))])
	_drop_bird(bird)
	if is_instance_valid(foe):
		foe.queue_free()
	await wait(0.2)


func _creative() -> void:
	_clear_album()
	await _stand(6)
	_hold_net()
	Game.creative = true
	var bird: Bird = _put_bird(player.global_position + Vector2(30.0, -14.0), false)
	await _slash(bird.global_position)
	Game.creative = false
	ok("в мастерской сачок ловит, а альбом не пишет", is_instance_valid(bird) and bird.freed and BirdAlbum.count() == 0)
	_drop_bird(bird)


func _net() -> void:
	var land: int = Biomes.ORDER.find(Biomes.SNOW)
	var bytes: PackedByteArray = NetCodec.encode_album(Vector2(40.0, 50.0), NetCodec.ALBUM_BIRDS, land)
	var d: Dictionary = NetCodec.decode_event(bytes)
	ok("личное событие альбома птиц туда-обратно", int(d.get("album", -1)) == NetCodec.ALBUM_BIRDS
			and int(d.get("value", -1)) == land and NetCodec.ALBUM_BIRDS != NetCodec.ALBUM_RECIPES, str(d))
	_clear_album()
	UI.hud.clear_notes()
	player.album_granted(NetCodec.ALBUM_BIRDS, land)
	ok("событие пишет птицу того края в альбом своего героя", BirdAlbum.has(Biomes.SNOW) and BirdAlbum.count() == 1
			and note_has(BirdAlbum.bird_name(Biomes.SNOW)), _notes())


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _hold_net() -> void:
	var slot: int = slot_of(IDs.I.NET)
	if slot < 0 or slot >= player.inv.hotbar_size:
		slot = empty_slot()
		player.inv.slots[slot] = ItemStack.new(IDs.I.NET, 1)
		player.inv.changed.emit()
	player.inv.selected = slot


func _stand(k: int) -> void:
	clear_input()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Ночная птица в точке at: стоит на месте. lucky — сбитая уронила бы элитры (первый randf()
## меньше шанса), иначе — нет.
func _put_bird(at: Vector2, lucky: bool) -> Bird:
	var bird: Bird = Bird.create(at, 1)
	World.add_world_node(bird)
	bird.global_position = at
	bird.set_physics_process(false)
	if lucky:
		bird.rng.seed = _seed_where(func(x: float) -> bool: return x < Balance.BIRD_DROP_ELYTRA)
	else:
		bird.rng.seed = _seed_where(func(x: float) -> bool: return x >= Balance.BIRD_DROP_ELYTRA)
	return bird


func _drop_bird(bird: Bird) -> void:
	if is_instance_valid(bird):
		bird.queue_free()


func _slash(at: Vector2) -> void:
	aim(at)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.5)


func _seed_where(cond: Callable) -> int:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in range(1, 5000):
		r.seed = s
		if cond.call(r.randf()):
			return s
	return 1


func _on_ground(id: int) -> int:
	var n: int = 0
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and int(e.item_id) == id:
			n += int(e.count)
	return n


func _clear_album() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(BirdAlbum.SECTION):
		cfg.erase_section(BirdAlbum.SECTION)
		Profile.store(cfg, path)
	BirdAlbum.forget()


func _take_all() -> void:
	for id in [IDs.I.FEATHER, IDs.I.ELYTRA, IDs.I.NET]:
		player.inv.remove_id(int(id), player.inv.count_of(int(id)))


func _notes() -> String:
	var texts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		texts.append(String(n.get("text", "")))
	return " | ".join(texts)


## Вырезать прямоугольник: воздух внутри, камень по краю.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 2):
			var edge: bool = x < x0 or x > x1 or y < y0 or y >= y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)
