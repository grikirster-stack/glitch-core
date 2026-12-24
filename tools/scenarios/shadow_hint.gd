extends ScenarioBase
## Плашка о тени (#1516, прогон «Снега»: 100 здоровья за 6 с, а плашка звала поставить блок).
## Шов ввода. HUD._shadow_threat, Phantom.hunts_hero.
##  * тени нет — плашка молчит; гонится за героем — «бить лапой», ещё до первого удара;
##  * двойника до удара не выдаёт, после удара — говорит, и с блоком в лапе, и когда герой валится с ног;
##  * герой делает, как сказано, — тень рассеяна, плашка снова молчит;
##  * налётная, «понарошку» и занятая постройкой — не о герое: молчит;
##  * упал сам, а тень далеко — молчит; на телефоне — своя строка.

var _hero_cell: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.time_of_day = 0.75
	_dig_room()
	select_empty_slot()
	player.fatigue = 0.0
	await _rest()
	ok("тени нет — плашка о ней молчит", not _said(), "«%s»" % UI.hud.hint_text)
	ok("на телефоне — своя строка", String(UI.hud._touch_hint(HUD.HINT_SHADOW)) == HUD.TOUCH_SHADOW)

	# --- Гонится: предупреждает до удара.
	var foe: Phantom = _shadow(9, "burrower")
	var warned: bool = await wait_until(func() -> bool: return _said(), 3.0)
	ok("тень гонится — плашка: бей лапой, до первого удара", warned and player.hp >= Player.MAX_HP,
			"«%s», здоровье %.0f" % [UI.hud.hint_text, player.hp])
	await _advice(foe, "копатель")

	# --- Двойник: до удара не выдаёт, после — говорит.
	await _rest()
	foe = _shadow(-7 * player.facing, "doppel")
	var early: bool = false
	var t0: float = now()
	while now() - t0 < 8.0 and player.hp >= Player.MAX_HP:
		early = early or _said()
		await get_tree().physics_frame
		if player.hp < Player.MAX_HP:
			break
	ok("двойник ударил, а до удара плашка его не выдала", player.hp < Player.MAX_HP and not early,
			"здоровье %.0f" % player.hp)
	ok("после удара — говорит", await wait_until(func() -> bool: return _said(), 1.0), "«%s»" % UI.hud.hint_text)
	player.fatigue = Balance.FATIGUE_EXHAUSTED
	await wait(0.3)
	ok("и когда котик валится с ног", _said(), "«%s»" % UI.hud.hint_text)
	player.fatigue = 0.0
	player.inv.slots[player.inv.selected] = ItemStack.new(IDs.I.STONE, 5)
	aim(World.cell_to_world(_hero_cell + Vector2i(2, -1)))
	await wait(0.3)
	ok("и с блоком в лапе", _said(), "«%s»" % UI.hud.hint_text)
	player.inv.slots[player.inv.selected] = ItemStack.new()
	await _advice(foe, "двойник")

	# --- Чужие тени — не о герое.
	for case in ["контроль", "налёт", "понарошку", "постройка"]:
		await _rest()
		foe = _shadow(4, "burrower")
		foe.set_physics_process(false)   # стоит, где поставили: решает только её цель
		foe.state = Phantom.St.CHASE
		foe.raid = case == "налёт"
		foe.harmless = case == "понарошку"
		foe.target_machine = player if case == "постройка" else null
		await wait(0.4)
		ok("%s: плашка %s" % [case, "говорит" if case == "контроль" else "молчит"], _said() == (case == "контроль"),
				"«%s»" % UI.hud.hint_text)
		_dismiss(foe)

	# --- Ушиб без тени рядом.
	await _rest()
	player.damage(12.0, Vector2.ZERO, "fall")
	await wait(0.3)
	ok("ушибся сам — плашка о тени молчит", not _said() and player.hp < Player.MAX_HP, "«%s»" % UI.hud.hint_text)
	await _rest()
	clear_input()
	finish()


## Герой щёлкает по тени, как сказано: она рассеяна, он жив, плашка молчит.
func _advice(foe: Phantom, who: String) -> void:
	var t0: float = now()
	while now() - t0 < 8.0 and is_instance_valid(foe) and foe.alive and not player.dead:
		aim(foe.global_position)
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.08)
		release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.08)
	ok("%s: бьёт, как сказано, — тень рассеяна, котик цел" % who,
			(not is_instance_valid(foe) or not foe.alive) and not player.dead,
			"за %.1f с, здоровье %.0f" % [now() - t0, player.hp])
	ok("%s: и плашка о тени молчит" % who, await wait_until(func() -> bool: return not _said(), 1.0),
			"«%s»" % UI.hud.hint_text)


func _said() -> bool:
	return UI.hud.hint_text == HUD.HINT_SHADOW


func _shadow(dx: int, kind: String) -> Phantom:
	return spawn_phantom_at(World.cell_to_world(_hero_cell + Vector2i(dx, 0)), kind) as Phantom


func _dismiss(foe: Phantom) -> void:
	if is_instance_valid(foe):
		foe.alive = false
		foe.queue_free()


## Герой снова цел и стоит посередине комнаты, теней нет.
func _rest() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		_dismiss(p as Phantom)
	clear_input()
	stand_at_cell(_hero_cell)
	aim(player.global_position + Vector2(20.0, -8.0))
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	UI.hud.hurt_t = 0.0
	await wait(0.4)


## Тёмная комната под землёй: пол и стены каменные, шириной 25 клеток.
func _dig_room() -> void:
	var x: int = World.W / 2 + 60
	_hero_cell = Vector2i(x, World.surface[x] + 24)
	for dx in range(-14, 15):
		for dy in range(-6, 4):
			World.set_tile(x + dx, _hero_cell.y + dy, IDs.T.STONE)
	clear_box(_hero_cell + Vector2i(-12, -4), 25, 5)
