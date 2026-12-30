//! «С возвращением!» в мире, который шёл и без котика (scripts/net/net_away.gd, docs/come-back.md): что наработало его
//! хозяйство, что выросло, что успел сосед мира и кто заходил.
//!
//! Второй бухгалтерии нет. Уходя, котик оставляет в своей записи отметку: когда он ушёл и что у него тут было. Вернулся —
//! мир сравнивает её с тем, что есть. Так в счёт идёт и работа при других игроках, и смены на бумаге.

use super::story::{Mark, MissedStory};
use crate::{
    catalog::{balance::AWAY_MIN, Item},
    godot::{Dictionary, Variant},
    state::State,
    world::{
        away::{news, News},
        work::Job,
        GameWorld, Work, Worm,
    },
    worldgen::Cell,
};
use alloc::{collections::BTreeMap, format, vec::Vec};
use core::mem::take;

/// Отметка в записи котика. Историю серверы 0.94 отмечали отдельно, а хозяйства не считали.
const MARK: &str = "away";
const STORY: &str = "story_away";
/// Столько видов вещей помнит отметка: сначала то, чего больше.
const GOODS: usize = 64;
/// Столько секунд новость о спавшем мире ждёт того, у кого здесь хозяйство.
const FRESH: i64 = 120;

/// Что рассказать вернувшемуся. Мир считает это, пока котик входит, а показывает его экран.
#[derive(Clone, Debug, Default, Eq, PartialEq, State)]
pub struct Welcome {
    /// Сколько секунд его не было. Ноль — рассказывать нечего.
    pub seconds: i64,
    /// Что прибавилось у его хозяйства.
    pub farm: Vec<News>,
    /// Что друзья успели в истории.
    pub missed: MissedStory,
    /// Что выросло, что сделал сосед мира и кто заходил.
    pub world: Vec<News>,
}

/// Что у котика есть в этом мире.
#[derive(Debug, Default, PartialEq)]
struct Holdings {
    /// Вещи в его сундуках и ящиках.
    goods: BTreeMap<u16, i64>,
    /// Рыбки в копилках.
    fish: i64,
    /// Сколько рейсов сделал червь каждой норы.
    trips: BTreeMap<(i32, i32), i64>,
    /// Стоит ли тут его копилка, нора или рабочее место.
    has_farm: bool,
}

/// Числа по ключам, как их хранит файл мира.
fn counts<K: Into<Variant>>(rows: impl IntoIterator<Item = (K, i64)>) -> Variant {
    let rows = rows
        .into_iter()
        .map(|(key, count)| (key.into(), count.into()));
    Variant::Dictionary(Dictionary(rows.collect()))
}

impl Holdings {
    fn is_empty(&self) -> bool {
        *self == Self::default()
    }

    /// Из отметки. `None` — котик ушёл, когда хозяйства ещё не считали.
    fn read(mark: &Variant) -> Option<Self> {
        let rows = |key: &str| mark.get(key)?.as_dictionary();
        let goods = rows("items")?.0.iter().filter_map(|(item, count)| {
            let item = u16::try_from(item.as_int()?).ok()?;
            Some((item, count.as_int()?.max(0)))
        });
        let trips = rows("trips").into_iter().flat_map(|rows| &rows.0);
        let trips = trips.filter_map(|(cell, count)| {
            let (x, y) = cell.as_str()?.split_once(',')?;
            Some(((x.parse().ok()?, y.parse().ok()?), count.as_int()?.max(0)))
        });
        Some(Self {
            goods: goods.collect(),
            fish: mark.int("fish", 0).max(0),
            trips: trips.collect(),
            has_farm: false,
        })
    }

    fn save(self, mark: &mut Variant) {
        let mut goods: Vec<_> = self.goods.into_iter().collect();
        goods.sort_unstable_by_key(|&(item, count)| (-count, item));
        goods.truncate(GOODS);
        let trips = self.trips.into_iter();
        let trips = trips.map(|((x, y), count)| (Variant::String(format!("{x},{y}")), count));
        mark.set("items", counts(goods));
        mark.set("fish", self.fish);
        mark.set("trips", counts(trips));
    }
}

/// Когда котик с этой записью ушёл, секунды Unix. Ноль — неизвестно.
pub(super) fn left(entry: &Variant) -> i64 {
    let marks = [MARK, STORY].map(|key| entry.get(key).map_or(0, |mark| mark.int("at", 0)));
    marks.into_iter().max().unwrap_or(0)
}

/// Котик улетел в другой край вместе с миром: здешнего хозяйства там нет, и сравнивать нечего.
pub(super) fn forget_farm(entry: &mut Variant) {
    if let Some(mark) = entry.get_mut(MARK) {
        for key in ["items", "fish", "trips", "day"] {
            mark.set_or_drop(key, None::<i64>);
        }
    }
}

/// Отметки в записи котика, который прилетел из другого края: вместо тамошних — здешние, если он тут бывал.
pub(super) fn change_marks(entry: &mut Variant, known: Option<&Variant>) {
    for key in [MARK, STORY] {
        let mark = known.and_then(|known| known.get(key)).cloned();
        entry.set_or_drop(key, mark);
    }
    // Бывалый котик и в новом краю не новичок.
    entry.set("dead", false);
}

/// Запись котика, который улетел в край `to`: кто он и какой у него здесь двор, без рюкзака.
pub(super) fn stub(whole: &Variant, to: &str) -> Variant {
    let mut stub = Variant::Nil;
    for key in ["nick", "look", "stats", MARK, STORY] {
        stub.set_or_drop(key, whole.get(key).cloned());
    }
    stub.set("dead", false);
    stub.set(super::FLOWN, to);
    stub
}

impl GameWorld {
    fn holdings(&self, uid: i64) -> Holdings {
        let mut have = Holdings::default();
        for building in &self.buildings {
            if let Some(chest) = &building.chest {
                let stacks = chest.slots.iter().filter(|stack| !stack.is_empty());
                for stack in stacks.filter(|_| chest.owner == Some(uid)) {
                    *have.goods.entry(stack.item.0).or_default() += i64::from(stack.count);
                }
                continue;
            }
            match &building.work {
                Work::Pail(pail) if pail.owner == Some(uid) => have.fish += i64::from(pail.fish),
                Work::Burrow(home) if home.is_of(uid) => {
                    let Cell { x, y } = building.cell;
                    let trips = home.worm.as_ref().map(|worm| ((x, y), worm.trips));
                    have.trips.extend(trips);
                }
                // У прилавка хозяйства ещё нет: торговать можно и одному.
                Work::Place(place)
                    if place.owner == Some(uid) && !matches!(place.job, Job::Stall(_)) => {}
                _ => continue,
            }
            have.has_farm = true;
        }
        have
    }

    /// Котик выходит, или мир записывают при нём: что у него тут сейчас. Живого котика отметка не меняет.
    pub(in crate::world) fn mark_leaving(&self, uid: i64, entry: &mut Variant) {
        if self.unix <= 0 {
            return;
        }
        let mut mark = Variant::Nil;
        mark.set("at", self.unix);
        mark.set("day", self.clock.day);
        self.holdings(uid).save(&mut mark);
        mark.set("tale", Mark::now(self).save());
        entry.set(MARK, mark);
        entry.set_or_drop(STORY, None::<i64>);
    }

    /// Котик, чей ход, вернулся туда, где его помнят. Считать надо сразу, пока он ничего не тронул.
    pub(super) fn welcome_back(&mut self) -> Welcome {
        let at = left(&self.entry);
        if let Some((seen, farm)) = self.take_lapse(self.uid) {
            // Сундуки уже не его: что в них прибавилось, говорить не о чем.
            let left = if at > 0 { at } else { seen };
            return Welcome {
                seconds: (self.unix - left).max(1),
                farm,
                ..Welcome::default()
            };
        }
        let mark = self.entry.get(MARK);
        let is_story = mark.is_none_or(|mark| mark.int("at", 0) < at);
        let mark = if is_story {
            self.entry.get(STORY)
        } else {
            mark
        };
        let Some(mark) = mark.filter(|_| at > 0 && !self.is_workshop()).cloned() else {
            return Welcome::default();
        };
        let (was, have) = (Holdings::read(&mark), self.holdings(self.uid));
        if self.unix - self.woke.0 > FRESH {
            self.woke = Default::default();
        }
        // У кого хозяйства нет, тот новости не заберёт: она ждёт следующего.
        let has_farm = !have.is_empty() || was.as_ref().is_some_and(|was| !was.is_empty());
        let mut world = if has_farm {
            take(&mut self.woke.1)
        } else {
            Vec::new()
        };
        let seconds = self.unix - at;
        if seconds < AWAY_MIN as i64 {
            return Welcome::default();
        }
        if let Some(day) = mark.get("day").and_then(Variant::as_int) {
            let keeper = self.charter().map(|charter| &charter.name);
            let did = keeper.map(|name| self.chronicle.keeper_since(day, name));
            world.extend(did.into_iter().flatten());
            world.extend(self.chronicle.guests_since(day, &self.sower.nick));
        }
        let tale = mark.get("tale").and_then(Mark::read);
        Welcome {
            seconds,
            farm: was.map_or(Vec::new(), |was| self.farm_since(&was, &have)),
            missed: tale.map_or_else(Default::default, |before| self.missed_since(before)),
            world,
        }
    }

    /// Что у хозяйства изменилось: чего стало больше в сундуках, сколько рейсов сделали черви и сколько рыбок в копилках.
    fn farm_since(&self, was: &Holdings, have: &Holdings) -> Vec<News> {
        let mut lines = Vec::new();
        let more = have.goods.iter().filter_map(|(item, count)| {
            let more = count - was.goods.get(item).unwrap_or(&0);
            (more > 0).then_some((Item(*item), more))
        });
        if let Some((goods, most)) = self.list_goods(&more.collect::<Vec<_>>()) {
            lines.push(news(most, format!("В сундуках прибавилось: {goods}.")));
        }
        let trips = have.trips.iter().filter_map(|(&at, count)| {
            let more = count - was.trips.get(&at).unwrap_or(&0);
            (more > 0).then_some((at, more))
        });
        let trips: Vec<_> = trips.collect();
        let count: i64 = trips.iter().map(|(_, count)| count).sum();
        if count > 0 {
            let lodger = |(x, y)| self.burrow(self.building_at(Cell { x, y })?)?.worm.as_ref();
            let words = match trips[..] {
                [(at, _)] if lodger(at).is_some() => {
                    let who = lodger(at).map_or("", Worm::nick);
                    format!("{who} сходил в рейсы: {count}.")
                }
                _ => format!("Черви сходили в рейсы: {count}."),
            };
            lines.push(news(Item::WORM_BURROW, words));
        }
        if have.fish != was.fish {
            let words = format!("В копилках было рыбок: {}, стало: {}.", was.fish, have.fish);
            lines.push(news(Item::FISH_PAIL, words));
        }
        lines
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        catalog::{Machine, Tile},
        chat::Mode,
        inventory::Stack,
        legacy_save::LegacySave,
        skills::Skills,
        terrain::Biome,
        world::{save, worm::Burrow, Guest, GuestStory, Player, WorldFile},
    };
    use alloc::{
        string::{String, ToString},
        vec,
    };

    const NOW: i64 = 1_900_000_000;
    const HOUR: i64 = 3600;
    const ANYA: i64 = 7777;
    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    const FLOOR: i32 = 14;

    fn at(right: i32) -> Cell {
        Cell {
            x: 100 + right,
            y: FLOOR - 1,
        }
    }

    /// Мир сервера с чистой площадкой.
    fn served(mut world: GameWorld) -> GameWorld {
        for x in 80..=120 {
            for y in 0..FLOOR {
                world.set_tile(x, y, Tile::AIR.0);
            }
            world.set_tile(x, FLOOR, Tile::STEEL.0);
        }
        world.unix = NOW;
        world.open_to_guests(Mode::Text);
        world
    }

    fn yard() -> GameWorld {
        served(GameWorld::new(4242, Biome::Meadow, PLAYER))
    }

    fn enter(world: &mut GameWorld, uid: i64, nick: &str) {
        let mut guest = Guest::blank(uid, PLAYER);
        guest.sower.nick = nick.into();
        let who = world.join(guest);
        world.pass_turn(who);
        // Кто не сходил с места, того мир не помнит.
        world.hero.position = world.spawn.offset(96., 0.);
    }

    /// Котик вышел, прошло столько секунд, и он вернулся. Что ему рассказали.
    fn back_after(world: &mut GameWorld, uid: i64, seconds: i64) -> Option<Welcome> {
        world.unix += seconds;
        enter(world, uid, "Аня");
        match world.guest_story() {
            Some(GuestStory::Return(welcome)) => Some(welcome),
            None => None,
            first => panic!("его тут уже видели: {first:?}"),
        }
    }

    fn words(lines: &[News]) -> Vec<&str> {
        lines.iter().map(|line| line.words.as_str()).collect()
    }

    fn put(world: &mut GameWorld, right: i32, slot: usize, item: Item, count: u32) {
        let i = world.building_at(at(right)).unwrap();
        world.buildings[i].chest.as_mut().unwrap().slots[slot] = Stack::new(item, count);
    }

    fn set_trips(world: &mut GameWorld, right: i32, trips: i64) {
        let i = world.building_at(at(right)).unwrap();
        let mut file = Variant::Nil;
        file.set("owner_uid", ANYA);
        let mut worm = Variant::Nil;
        worm.set("name", 0);
        worm.set("trips", trips);
        file.set("worm", worm);
        world.buildings[i].work = Work::Burrow(Burrow::read(&file).into());
    }

    fn set_fish(world: &mut GameWorld, right: i32, fish: i32) {
        let i = world.building_at(at(right)).unwrap();
        let Work::Pail(pail) = &mut world.buildings[i].work else {
            panic!("не копилка");
        };
        pail.fish = fish;
    }

    /// Двор Ани: сундук с углём, копилка, нора и ящик червя.
    fn farm() -> GameWorld {
        let mut world = yard();
        enter(&mut world, ANYA, "Аня");
        for (right, kind) in [
            (3, Machine::Chest),
            (5, Machine::Pail),
            (9, Machine::WormBurrow),
            (10, Machine::RequestBox),
        ] {
            world.build(kind, at(right)).unwrap();
        }
        put(&mut world, 3, 0, Item::COAL, 5);
        set_fish(&mut world, 5, 6);
        set_trips(&mut world, 9, 4);
        world.part(ANYA);
        world
    }

    /// Строки те же, что в сценарии `net_away` игры на Godot.
    #[test]
    fn the_farm_tells_what_it_did_without_its_cat() {
        let mut world = farm();
        put(&mut world, 3, 0, Item::COAL, 17);
        put(&mut world, 3, 1, Item::APPLE, 3);
        put(&mut world, 10, 0, Item::COAL, 8);
        set_trips(&mut world, 9, 6);
        set_fish(&mut world, 5, 4);
        // Чужой сундук рядом в счёт не идёт.
        enter(&mut world, 8, "Борис");
        world.build(Machine::Chest, at(12)).unwrap();
        put(&mut world, 12, 0, Item::IRON_ORE, 50);
        world.chronicle.meet(world.clock.day, "Борис");
        let welcome = back_after(&mut world, ANYA, HOUR).unwrap();
        assert_eq!(welcome.seconds, HOUR);
        let worm = Worm::name_of(0);
        assert_eq!(
            words(&welcome.farm),
            [
                "В сундуках прибавилось: уголь × 20, яблоко × 3.",
                &format!("{worm} сходил в рейсы: 2."),
                "В копилках было рыбок: 6, стало: 4.",
            ]
        );
        assert_eq!(words(&welcome.world), ["Заходили: Борис."]);
        let icons: Vec<Item> = welcome.farm.iter().map(|line| line.icon).collect();
        assert_eq!(icons, [Item::COAL, Item::WORM_BURROW, Item::FISH_PAIL]);
        // Второй раз о том же не говорим.
        world.part(ANYA);
        let again = back_after(&mut world, ANYA, HOUR).unwrap();
        assert_eq!((&*again.farm, again.seconds), (&[][..], HOUR));
    }

    #[test]
    fn five_minutes_away_is_not_a_return_and_nothing_new_is_nothing_to_tell() {
        let mut world = farm();
        put(&mut world, 3, 0, Item::COAL, 30);
        assert_eq!(back_after(&mut world, ANYA, 300), None);
        world.part(ANYA);
        let quiet = back_after(&mut world, ANYA, 2 * 86_400).unwrap();
        let expected = Welcome {
            seconds: 2 * 86_400,
            ..Welcome::default()
        };
        assert_eq!(quiet, expected);
        // Часы сервера перевели назад.
        world.part(ANYA);
        assert_eq!(back_after(&mut world, ANYA, -HOUR), None);
    }

    /// Отметка лежит в файле мира и переживает перезапуск, а автозапись при котике за уход не считается.
    #[test]
    fn the_mark_survives_a_restart_and_an_autosave_is_as_if_he_left_now() {
        let mut world = farm();
        let mark = world.save_players().unwrap();
        let (_, entry) = &mark.as_dictionary().unwrap().0[0];
        let mark = entry.get("away").unwrap();
        assert_eq!((mark.int("at", 0), mark.int("fish", 0)), (NOW, 6));
        let goods = mark.get("items").unwrap().as_dictionary().unwrap();
        assert_eq!(goods.0, [(Item::COAL.0.into(), 5.into())]);
        assert_eq!(mark.get("trips").unwrap().int("109,13", 0), 4);
        assert_eq!(entry.get("story_away"), None);

        // Он играет, а мир записался: сервер упал, и в файле он вышел в ту минуту.
        back_after(&mut world, ANYA, HOUR).unwrap();
        put(&mut world, 3, 0, Item::COAL, 9);
        world.unix += 60;
        world.share_turn();
        let file = save::decode(&save::encode(&world.save())).unwrap();
        let mut world = GameWorld::open(LegacySave { data: file.data }, PLAYER).unwrap();
        world.unix = NOW + HOUR + 60;
        world.open_to_guests(Mode::Text);
        put(&mut world, 3, 0, Item::COAL, 11);
        let welcome = back_after(&mut world, ANYA, 1200).unwrap();
        assert_eq!(welcome.seconds, 1200);
        assert_eq!(words(&welcome.farm), ["В сундуках прибавилось: уголь × 2."]);
    }

    /// Что выросло в спавшем мире, узнаёт первый вошедший с хозяйством, и только если вошёл сразу.
    #[test]
    fn what_grew_in_a_sleeping_world_goes_to_the_first_one_with_a_farm() {
        let grown = || {
            (
                NOW + HOUR,
                vec![news(Item::SEED_APPLE, "Выросло растений: 3.")],
            )
        };
        let mut world = farm();
        enter(&mut world, 8, "Борис");
        world.part(8);
        world.woke = grown();
        let guest = back_after(&mut world, 8, HOUR).unwrap();
        assert_eq!(words(&guest.world), [""; 0], "у Бориса тут ничего нет");
        let owner = back_after(&mut world, ANYA, 60).unwrap();
        assert_eq!(words(&owner.world), ["Выросло растений: 3."]);
        assert!(world.woke.1.is_empty());

        let mut world = farm();
        world.woke = grown();
        let late = back_after(&mut world, ANYA, HOUR + FRESH + 1).unwrap();
        assert_eq!(words(&late.world), [""; 0], "новость уже старая");
    }

    /// Мир сервера спал и дожил своё по часам: новость об этом он готовит сам.
    #[test]
    fn a_served_world_keeps_the_news_of_its_sleep() {
        let mut world = farm();
        world.unix = NOW + HOUR;
        let home = world.come_back(HOUR as f64, false).unwrap();
        assert_eq!(world.woke.0, NOW + HOUR);
        assert_eq!(world.woke.1, world.land_news(&home));
        let mut own = GameWorld::new(4242, Biome::Meadow, PLAYER);
        own.unix = NOW;
        own.come_back(HOUR as f64, false).unwrap();
        assert!(
            own.woke.1.is_empty(),
            "дома об этом скажет карточка хозяина"
        );
    }

    /// Три записи хроники: до ухода, в смену ухода и после. Числа и строки — из того же сценария.
    #[test]
    fn a_guest_without_a_farm_hears_about_the_neighbour_and_the_guests() {
        let text = include_str!("../../../../worlds/rubber_forest.json").replace("\r\n", "\n");
        let mut world = served(WorldFile::read(&text).unwrap().found(7, PLAYER));
        world.clock.day = 10;
        enter(&mut world, ANYA, "Аня");
        world.part(ANYA);
        let mut chronicle = Variant::Nil;
        let list = Variant::from_json(
            r#"[{"a": 7, "b": 9, "who": ["Кира"], "n": {"fix": 50, "dig": 9}, "ev": [["lib", "Старая беседка", "", 1]]},
                {"a": 10, "b": 12, "who": ["Кира", "Тим", "Аня"], "n": {"fix": 120, "dig": 40, "chop": 3, "fuel": 7},
                 "ev": [["lib", "Беседка", "", 1], ["own", "Звездолёт", "", 1], ["mine", "", "", 3]]},
                {"a": 13, "b": 13, "who": ["Тим"], "n": {"fix": 5, "tidy": 2}, "ev": [["lib", "Горка", "", 1], ["own", "", "", 2]]}]"#,
        );
        chronicle.set("list", list.unwrap());
        world.chronicle = crate::world::Chronicle::read(Some(&chronicle));
        let welcome = back_after(&mut world, ANYA, HOUR).unwrap();
        assert_eq!(welcome.farm, []);
        assert_eq!(
            words(&welcome.world),
            [
                "Попрыгун за это время — поставлено блоков: 125, выкопано в шахте: 40, подкинуто угля: 7.",
                "Новые постройки: «Беседка», «Горка». Придумано и построено своих построек: 3.",
                "Порода в шахте соседа кончилась — открыта новая рядом, уже 3-я.",
                "Заходили: Кира, Тим.",
            ]
        );
    }

    #[test]
    fn long_names_of_buildings_give_way_to_a_number() {
        let events: Vec<String> = (0..5)
            .map(|k| format!(r#"["lib", "Очень длинная постройка номер {k}", "", 1]"#))
            .chain([r#"["own", "", "", 4]"#.to_string()])
            .collect();
        let list = format!(
            r#"[{{"a": 10, "b": 10, "who": [], "n": {{}}, "ev": [{}]}}]"#,
            events.join(", ")
        );
        let mut file = Variant::Nil;
        file.set("list", Variant::from_json(&list).unwrap());
        let chronicle = crate::world::Chronicle::read(Some(&file));
        let rows = chronicle.keeper_since(10, "Попрыгун");
        let [row] = &rows[..] else {
            panic!("{rows:?}");
        };
        assert!(
            row.words.len() <= 255 && row.words.contains(" и ещё "),
            "{}",
            row.words
        );
        assert!(row.words.ends_with("построено своих построек: 4."));
        assert_eq!(chronicle.keeper_since(11, "Попрыгун"), []);
        assert_eq!(chronicle.guests_since(10, "Аня"), None);
    }

    /// Мир улетел в другой край: прежний двор остался там, и сравнивать его не с чем.
    #[test]
    fn a_farm_left_in_another_land_is_not_compared_with_this_one() {
        let mut world = farm();
        let mut players = world.save_players().unwrap();
        let Variant::Dictionary(rows) = &mut players else {
            panic!("{players:?}");
        };
        forget_farm(&mut rows.0[0].1);
        world.rest.set("players", players);
        set_fish(&mut world, 5, 1);
        let welcome = back_after(&mut world, ANYA, HOUR).unwrap();
        let expected = Welcome {
            seconds: HOUR,
            ..Welcome::default()
        };
        assert_eq!(welcome, expected);
    }

    /// Серверы 0.94 отмечали только историю: о хозяйстве по такой записи судить нельзя, а о времени можно.
    #[test]
    fn an_older_mark_of_the_story_alone_tells_only_the_time() {
        let mut world = farm();
        let mut players = world.save_players().unwrap();
        let Variant::Dictionary(rows) = &mut players else {
            panic!("{players:?}");
        };
        let mut story = Variant::Nil;
        story.set("at", NOW + 60);
        rows.0[0].1.set("story_away", story);
        world.rest.set("players", players);
        put(&mut world, 3, 0, Item::COAL, 90);
        let welcome = back_after(&mut world, ANYA, HOUR).unwrap();
        assert_eq!((welcome.seconds, welcome.farm), (HOUR - 60, Vec::new()));
    }
}
