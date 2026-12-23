extends ScenarioBase
## Карточка «Сейчас» и поручения жителей в новом мире (запись прогона ребёнка 19.12.2026: 56 минут
## в Снегу под «Собери припасы · Бревно ×7 · Поручения 0/5»):
##  * собираешь — счёт собранного (брёвна, а не поручения), где взять — строкой, стрелка — к дереву;
##  * принёс часть — счёт с остатка;
##  * в рюкзаке хватает на поручение другого жителя — «Отнеси жителям» и стрелка к нему;
##  * отдал — карточка зовёт к тому, кому ещё не помогали: пять поручений — пять жителей;
##  * кому не помогали — несколько: сначала то, что растёт на траве, потом шахта и поделки;
##    E у куста рядом с жителем — цветы, раз карточка ведёт к ним; куст обобран — карточка ждёт цветов, а не прыгает в шахту; кустов в мире нет — шахта;
##  * руда — без стрелки (где жила, карточка не выдаёт), цветы — к кусту с цветами.

const SNOW_LOGS: int = 15   # Village.BIOME_FIRST: дрова к печке

var hud: HUD
var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	hud = UI.hud
	make_biome(Biomes.SNOW, _seed0)
	await wait(0.2)
	for i in Village.count():
		_empty(int(Village.quest(i, 0)["item"]))
	_card()
	var tree: Plant = Game.voyage._nearest_log_plant(player.global_position)
	ok("собираешь — на карточке счёт брёвен, а не поручений", hud.card_text == "Собери припасы · Бревно"
			and hud.card_have == 0 and hud.card_need == SNOW_LOGS, _seen())
	ok("стрелка — к ближайшей ёлочке, а не к Бабушке", tree != null and hud.card_at == tree.reach_point(), str(hud.card_at))
	ok("строкой — где взять, кто просит и сколько поручений сделано", hud.tracker_detail
			== "Сруби любое дерево · %s · Поручения 0/5" % Village.shown_name(0), hud.tracker_detail)
	player.inv.add(IDs.I.LOG, 8)
	_card()
	ok("срубил — счёт вырос", hud.card_have == 8 and hud.card_need == SNOW_LOGS, _seen())
	Game.village_talk(player, 0)
	_card()
	ok("отнёс часть — счёт с остатка", hud.card_have == 0 and hud.card_need == SNOW_LOGS - 8, _seen())
	await _full_bag()
	_easy_first()
	_ready_elsewhere()
	_five_cats()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


## Рюкзак полон, а срубленное бревно лежит у лап: карточка — о нём, а не о следующем дереве. Начатая
## стопка брёвен или пустая ячейка — как обычно: бревно само прыгнет в рюкзак.
func _full_bag() -> void:
	_empty(IDs.I.LOG)
	var stone: int = player.inv.count_of(IDs.I.STONE)
	while not player.inv.is_full():
		player.inv.add(IDs.I.STONE, 99)
	_card()
	ok("рюкзак полон, на земле пусто — собираешь, как обычно", hud.card_text == "Собери припасы · Бревно", _seen())
	ItemEntity.drop(IDs.I.LOG, 4, player.global_position)
	_card()
	ok("рюкзак полон, бревно у лап — «Освободи место в рюкзаке», стрелка к нему", hud.card_text == "Освободи место в рюкзаке"
			and hud.card_at.distance_to(player.global_position) < 64.0
			and hud.tracker_detail.begins_with("Нужное лежит на земле"), _seen())
	player.inv.remove_id(IDs.I.STONE, 99)
	_card()
	ok("место есть — карточка снова о брёвнах", hud.card_text == "Собери припасы · Бревно", _seen())
	await wait_until(func() -> bool: return player.inv.count_of(IDs.I.LOG) > 0, 4.0)
	_card()
	ok("бревно в рюкзаке — счёт вырос", hud.card_have == 4, _seen())
	_empty(IDs.I.LOG)
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE) - stone)
	_card()


## Дрова отданы, у остальных — первые поручения: цветы с куста раньше медной руды из шахты, хотя
## Рыжик в списке жителей стоит до Мятки. Мир потом — как был: Бабушка ждёт остаток брёвен.
func _easy_first() -> void:
	var granny: Array = Game.village[0]
	Game.village[0] = [1, 0]
	_card()
	var bush: Plant = Game.voyage._nearest_source_plant(IDs.I.FLOWER)
	ok("после дров — цветы с куста, а не руда", hud.card_text == "Собери припасы · Цветок" and bush != null
			and hud.card_at == bush.reach_point(), _seen())
	if bush != null:
		_bush_by_cat(bush)
	var flora: Dictionary = {}
	for plant: Plant in World.plants:
		if is_instance_valid(plant) and plant.kind == "bush":
			flora[plant] = [Game.flora[plant.index], plant.alive]
			Game.flora[plant.index] = 0
	_card()
	ok("кусты обобраны — карточка ждёт новых цветов", hud.card_text == "Собери припасы · Цветок"
			and not hud.card_at.is_finite() and hud.tracker_detail.contains(Village.shown_name(Village.GARDENER)), _seen())
	for plant: Plant in flora:
		plant.alive = false
	_card()
	ok("кустов в мире нет — руда для Рыжика", hud.card_text == "Собери припасы · Медная руда", _seen())
	for plant: Plant in flora:
		Game.flora[plant.index] = flora[plant][0]
		plant.alive = flora[plant][1]
	Game.village[0] = granny
	_card()


## Куст вплотную к жителю («Снег», сид 777): пришёл за цветами по карточке — E срывает их, а не
## заговаривает с Бабушкой; навёл курсор на неё или цветов уже нет — разговор.
func _bush_by_cat(bush: Plant) -> void:
	var granny = World.village_npcs[0]
	var was_cat: Vector2 = granny.global_position
	var was_player: Vector2 = player.global_position
	var was_cell: Vector2i = player.building_cell
	var flowers: int = Game.flora[bush.index]
	granny.global_position = bush.global_position + Vector2(16.0, -8.0)
	player.global_position = bush.reach_point() + Vector2(6.0, 0.0)
	player.building_cell = Vector2i(-1, -1)
	ok("куст у Бабушки: E — цветы, за которыми звала карточка", player.interact_target().get("plant", -1) == bush.index,
			str(player.interact_target()))
	player.building_cell = World.world_to_cell(bush.reach_point())
	ok("курсор на кусте — тоже цветы", player.interact_target().get("plant", -1) == bush.index)
	player.building_cell = World.world_to_cell(granny.global_position + Vector2(8.0, 0.0))
	ok("курсор на Бабушке — разговор", String(player.interact_target().get("kind", "")) == Player.ET_CAT)
	player.building_cell = Vector2i(-1, -1)
	Game.flora[bush.index] = 0
	ok("цветов на кусте нет — разговор", String(player.interact_target().get("kind", "")) == Player.ET_CAT)
	Game.flora[bush.index] = flowers
	var at: Vector2 = hud.card_at
	hud.card_at = Vector2.INF
	ok("карточка о другом — у куста с Бабушкой говорят, как раньше",
			String(player.interact_target().get("kind", "")) == Player.ET_CAT)
	hud.card_at = at
	granny.global_position = was_cat
	player.global_position = was_player
	player.building_cell = was_cell


## Накопал руды для себя — её просит Рыжик: карточка ведёт к нему, хотя Бабушка ещё ждёт брёвна.
func _ready_elsewhere() -> void:
	player.inv.add(IDs.I.COPPER_ORE, 8)
	_card()
	ok("руда для Рыжика уже в рюкзаке — «Отнеси жителям», стрелка к Рыжику",
			hud.card_text == "Отнеси жителям · Медная руда ×8" and hud.card_at == World.village_npcs[Village.SMITH].home
			and hud.card_have == 0 and hud.card_need == Biomes.TASKS_TO_OPEN
			and hud.tracker_detail.contains(Village.shown_name(Village.SMITH)), _seen())
	Game.village_talk(player, Village.SMITH)
	_card()
	ok("отдал — снова брёвна для Бабушки, поручений 1/5", hud.card_text == "Собери припасы · Бревно"
			and hud.tracker_detail.ends_with("Поручения 1/5"), _seen())


## Дальше — те, кому ещё не помогали: первые поручения легче второго круга у одного жителя.
func _five_cats() -> void:
	var helped: Array = [Village.SMITH]
	while helped.size() < Biomes.TASKS_TO_OPEN:
		_card()
		var ask: Dictionary = Game.voyage._village_ask()
		var item: int = ask["item"]
		var plant: Plant = Game.voyage._nearest_source_plant(item)
		if item == IDs.I.CRYSTAL:
			ok("кристаллы — без стрелки, строкой — где копать", not hud.card_at.is_finite()
					and hud.tracker_detail.begins_with("Жилы — с глубины "), _seen())
		elif item == IDs.I.FLOWER and plant != null:
			ok("цветы — стрелка к кусту с цветами", plant.kind == "bush" and hud.card_at == plant.reach_point(), _seen())
		helped.append(int(ask["who"]))
		player.inv.add(item, int(ask["left"]) - int(ask["have"]))
		Game.village_talk(player, int(ask["who"]))
		Game.voyage._recount()
	var cats: Dictionary = {}
	for who in helped:
		cats[who] = true
	ok("пять поручений — пять разных жителей", cats.size() == Biomes.TASKS_TO_OPEN, str(helped))
	ok("следующий мир открыт", Game.voyage.can_fly_to(Biomes.next_of(Biomes.SNOW)))


func _card() -> void:
	Game.voyage._recount()
	hud._compute_tracker()


func _empty(item: int) -> void:
	player.inv.remove_id(item, player.inv.count_of(item))


func _seen() -> String:
	return "%s · %d/%d · %s" % [hud.card_text, hud.card_have, hud.card_need, hud.tracker_detail]
