extends ScenarioBase
## Песок у лагеря (#1615, docs/economy.md § 7): в каждом краю в 200 колонках от лагеря не
## меньше World.SAND_NEAR_MIN клеток песка — на стекло для заданий трёх жителей и поручения
## ратуши. Карманы песка ставятся раньше деревни и города, и Мурград с улицами их срезают.
##  * все края этого сида;
##  * Город на сиде 2024: Мурград и улицы оставили у лагеря 43 клетки — мир досыпал линзы,
##    и не у лагеря, не под Мурградом, не в фундаментах;
##  * Город на сиде 31337: песка хватает — мир не тронут.

const THIN_SEED: int = 2024
const RICH_SEED: int = 31337

var _seed0: int = 0
var _biome0: String = ""


func run() -> void:
	_seed0 = World.world_seed
	_biome0 = World.biome
	var thin: Array = []
	for b in Biomes.ORDER:
		make_biome(b, _seed0)
		var n: int = World.sand_near_camp()
		if n < World.SAND_NEAR_MIN:
			thin.append("%s: %d" % [Biomes.name_of(b), n])
	ok("в каждом краю у лагеря хватает песка на стекло для заданий (сид %d)" % _seed0, thin.is_empty(), str(thin))
	make_biome(Biomes.CITY, THIN_SEED)
	var near: int = World.sand_near_camp()
	ok("Город, сид %d: Мурград и улицы съели карманы — мир досыпал песок" % THIN_SEED,
			not World.sand_added.is_empty() and near >= World.SAND_NEAR_MIN,
			"досыпано %d, у лагеря %d" % [World.sand_added.size(), near])
	var bad: Array = _misplaced()
	ok("досыпанный песок — не у лагеря, не под Мурградом и не в фундаментах", bad.is_empty(), str(bad))
	make_biome(Biomes.CITY, RICH_SEED)
	ok("Город, сид %d: песка хватает — мир не тронут" % RICH_SEED, World.sand_added.is_empty(),
			"досыпано %d, у лагеря %d" % [World.sand_added.size(), World.sand_near_camp()])
	make_biome(_biome0, _seed0)
	finish()


## Досыпанные клетки, которые легли не туда (или уже не песок).
func _misplaced() -> Array:
	var out: Array = []
	var vx: int = World.village_cell.x
	for c in World.sand_added:
		var why: String = ""
		if World.get_tile_v(c) != IDs.T.SAND:
			why = "не песок"
		elif absi(c.x - World.W / 2) < 20:
			why = "у лагеря"
		elif vx >= 0 and c.x > vx - World.VILLAGE_HALF - 3 and c.x < vx + World.VILLAGE_HALF + 4:
			why = "под Мурградом"
		elif World.is_protected(c):
			why = "в фундаменте"
		if why != "":
			out.append("%s %s" % [str(c), why])
	return out
