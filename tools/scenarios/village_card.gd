extends ScenarioBase
## Карточка «Сейчас» и поручения жителей в новом мире (запись прогона ребёнка 19.12.2026: 56 минут
## в Снегу под «Собери припасы · Бревно ×7 · Поручения 0/5»):
##  * собираешь — счёт собранного (брёвна, а не поручения), где взять — строкой, стрелка — к дереву;
##  * принёс часть — счёт с остатка;
##  * в рюкзаке хватает на поручение другого жителя — «Отнеси жителям» и стрелка к нему;
##  * отдал — карточка зовёт к тому, кому ещё не помогали: пять поручений — пять жителей;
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
	_ready_elsewhere()
	_five_cats()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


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
