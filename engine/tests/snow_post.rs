//! Почта Снега в свободной игре: где она встаёт, кого узнают Ива с Тишей и чем Тиша отвечает на стук.
use mur_glitch_core::{
    body::{cell_of, center},
    campaign::Chapter,
    catalog::{balance::DUSK_START, Item, Machine, Tile},
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    snow_post::{skit, Site, Skit, Voice, WALLS},
    sound::Sound,
    terrain::{Biome, WIDTH},
    world::{
        save::{decode, encode},
        Deed, GameWorld, Input, Player, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

struct Visit {
    world: GameWorld,
    /// Что говорили у печки и что написали в ленте.
    told: Vec<&'static str>,
    said: Vec<String>,
}

impl Visit {
    fn of(world: GameWorld) -> Self {
        let mut visit = Self {
            world,
            told: Vec::new(),
            said: Vec::new(),
        };
        visit.live(1.);
        visit
    }

    /// Прилететь в Снег из Мурграда, который стоит на этом сиде.
    fn to(seed: i64) -> Self {
        let home = GameWorld::new(seed, Biome::Meadow, PLAYER);
        let mut world = home.open_land(Biome::Snow, None).unwrap();
        world.clock.time = 0.3;
        Self::of(world)
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.world.play(Input::default());
            self.said.append(&mut self.world.said);
            if let Some((line, _)) = self.world.post.line() {
                if self.told.last() != Some(&line.words) {
                    self.told.push(line.words);
                }
            }
        }
    }

    fn site(&self) -> Site {
        self.world.post.site.expect("почта стоит")
    }

    fn come(&mut self) {
        let at = self.site().seat(Voice::Iva).offset(-20., 0.);
        self.world.hero.teleport(at);
    }

    fn go_away(&mut self) {
        let at = self.site().stove().offset(-600., -40.);
        self.world.hero.teleport(at);
        self.live(0.2);
        self.told.clear();
    }

    /// Нажать E. Ответ — досталась ли она Иве с Тишей.
    fn press(&mut self) -> bool {
        let (x, y) = cell_of(self.world.hero.position);
        let target = self.world.target(Cell { x, y });
        let input = Input {
            touch: true,
            ..Input::default()
        };
        self.world.play(input);
        self.live(STEP);
        target.is_some_and(|target| target.deed == Deed::Post)
    }

    fn heard(&self, kind: Skit) -> bool {
        let lines = skit(kind).iter().map(|line| line.words);
        let words: Vec<_> = lines.collect();
        self.told.windows(words.len()).any(|told| told == words)
    }

    /// Дослушать сценку до конца.
    fn listen(&mut self) {
        self.live(0.1);
        while self.world.post.line().is_some() {
            self.live(0.5);
        }
    }
}

/// В каждом Снегу почта встаёт у самого лагеря, на ровном полу, и не занимает ни клетки. А в других краях её нет.
#[test]
fn the_post_stands_by_the_camp_of_every_snowy_land() {
    for seed in [31337, 7, 99, 424_242, 20_270_101] {
        let visit = Visit::to(seed);
        let (site, camp) = (visit.site(), visit.world.land.camp);
        assert_eq!(site.corner.x, camp.x + 4, "{seed}: справа, как в кампании");
        assert!(visit.world.post_depths().iter().all(|&depth| depth == 0));
        for x in site.columns() {
            let is_solid = |y: i32| visit.world.space().def(x, y).solid;
            assert!(is_solid(site.corner.y + 1), "{seed}: под домом земля");
            // Перед домом стоят заборчик и фонарь лагеря, а стен там нет.
            assert!((1..WALLS).all(|up| !is_solid(site.corner.y - up)), "{seed}");
        }
        assert!(visit.world.post.is_out);
    }
    for land in Biome::ALL.into_iter().filter(|&land| land != Biome::Snow) {
        let visit = Visit::of(GameWorld::new(31337, land, PLAYER));
        assert!(visit.world.post.site.is_none(), "{land:?}");
    }
    let mut godot = GameWorld::new(31337, Biome::Snow, PLAYER);
    godot.bell_only = true;
    assert!(Visit::of(godot).world.post.site.is_none(), "в Godot её нет");
}

/// Мурград, в котором котолёт готов лететь в Снег, а котик уже нажал красную кнопку.
fn take_off(seed: i64) -> GameWorld {
    let home = GameWorld::new(seed, Biome::Meadow, PLAYER);
    // Поодаль от домиков: E у дверцы достаётся котолёту.
    let x = home.land.camp.x - 30;
    let y = i32::from(home.land.surface[x as usize]) - 1;
    let mut file = home.save();
    let voyage = file.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", Cell { x, y });
    voyage.set("rocket_build", 1.);
    voyage.set("fuel", 1.);
    voyage.set("loaded_for", Biome::Snow.id());
    let mut world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    world.clock.time = 0.3;
    let press = |world: &mut GameWorld| {
        for touch in [true, false] {
            world.play(Input {
                touch,
                ..Input::default()
            });
        }
    };
    world.hero.teleport(center((x, y)));
    press(&mut world);
    let cabin = world.room().expect("котик в кабине").corner;
    world.hero.position = cabin.offset(168., -11.);
    press(&mut world);
    assert!(world.voyage.countdown.is_some());
    world
}

/// Котолёт садится у середины лагеря, и почта встаёт рядом с ним, как в кампании: котик выходит, а его уже зовут к печке.
#[test]
fn the_catcopter_lands_beside_the_post() {
    for seed in [31337, 7, 424_242] {
        let mut visit = Visit::of(take_off(seed));
        visit.live(17.);
        let (site, camp) = (visit.site(), visit.world.land.camp);
        let rocket = visit.world.voyage.rocket.as_ref().unwrap();
        assert_eq!(site.corner.x, camp.x + 4, "{seed}");
        assert!(rocket.cell.x + 2 < site.corner.x, "{seed}: не заслоняет");
        let is_told = |line: &String| line.contains("почта Снега");
        assert!(visit.said.iter().any(is_told), "{seed}: {:?}", visit.said);
    }
}

/// Кто разжёг им печку, того узнают, а с остальными знакомятся. И каждому Ива даёт карту: туман вокруг почты рассеивается.
#[test]
fn they_know_the_cat_who_lit_the_stove() {
    for (stars, kind) in [(3, Skit::Reunion), (0, Skit::Hello)] {
        let mut visit = Visit::to(31337);
        visit.world.laurels[Chapter::Snow as usize] = stars;
        let camp = visit.world.land.camp.x;
        let column = camp as usize + 60;
        let row = usize::from(visit.world.land.surface[column]) - 2;
        let sees = |visit: &Visit| visit.world.explored[row * WIDTH + column] != 0;
        assert!(!sees(&visit));
        visit.come();
        visit.live(0.5);
        visit.listen();
        assert!(visit.said.iter().any(|line| line.contains("почта Снега")));
        assert!(visit.heard(kind), "{:?}", visit.told);
        assert!(sees(&visit), "карта Ивы");
        assert!(visit
            .said
            .iter()
            .any(|line| line.contains("дала тебе карту")));
        // Про письмо фонарщика скажут тут же, а дальше сами молчат до завтра.
        visit.live(4.);
        visit.listen();
        assert!(visit.heard(Skit::Letter), "{:?}", visit.told);
        visit.told.clear();
        visit.live(30.);
        assert!(visit.told.is_empty(), "{:?}", visit.told);
    }
}

/// Клавиша E листает сценку, а когда молчат — начинает новую. Болтают каждый раз о другом.
#[test]
fn the_key_turns_the_lines_and_asks_for_more() {
    let mut visit = Visit::to(7);
    visit.come();
    visit.live(0.6);
    let first = visit.told.clone();
    assert_eq!(first.len(), 1);
    assert!(visit.press(), "E достаётся почте");
    assert_eq!(visit.told.len(), 2, "следующая реплика");
    visit.listen();
    visit.live(4.);
    visit.listen();
    let mut chats = Vec::new();
    for _ in 0..8 {
        visit.told.clear();
        assert!(visit.press());
        visit.listen();
        chats.push(visit.told[0]);
        visit.live(0.5);
    }
    chats.sort_unstable();
    chats.dedup();
    assert_eq!(chats.len(), 8, "{chats:?}");
}

/// Новость рассказывают один раз: о шахте — тому, кто в ней был, о письме — когда оно сложено.
#[test]
fn news_are_told_once_and_to_the_right_cat() {
    let mut visit = Visit::to(31337);
    visit.world.laurels[Chapter::Snow as usize] = 1;
    visit.world.laurels[Chapter::Mine as usize] = 1;
    visit.come();
    visit.live(0.5);
    visit.listen();
    assert!(visit.press());
    visit.listen();
    assert!(visit.heard(Skit::Shaft), "{:?}", visit.told);
    visit.told.clear();
    for _ in 0..10 {
        visit.live(0.5);
        visit.press();
        visit.listen();
    }
    assert!(!visit.heard(Skit::Shaft) && visit.heard(Skit::Letter));
    assert!(!visit.heard(Skit::Whole), "письмо ещё не сложено");
}

/// Пол раскопали — дом стоит на сваях. Застроили место у печки — Ива с Тишей греются внутри и возвращаются, когда его
/// освободят.
#[test]
fn the_cats_go_in_while_their_place_is_taken() {
    let mut visit = Visit::to(31337);
    let site = visit.site();
    let Cell { x, y } = site.corner;
    visit.world.set_tile(x + 2, y + 1, Tile::AIR.0);
    assert!(visit.world.post_depths()[2] > 0);
    assert!(visit.world.post_depths()[3] == 0);
    visit.live(1.);
    assert!(visit.world.post.is_out, "у двери они не стоят");
    let porch = site.porch().start + 1;
    visit.world.set_tile(porch, y, Tile::PLANKS.0);
    visit.live(1.);
    assert!(!visit.world.post.is_out && visit.world.post_at_hand().is_none());
    assert_eq!(visit.site(), site, "дом стоит где стоял");
    visit.world.set_tile(porch, y, Tile::AIR.0);
    visit.live(1.);
    assert!(visit.world.post.is_out);
}

/// Игрок обжил правую половину лагеря раньше, чем пришла почта, — она встаёт неподалёку и его базу не заслоняет.
#[test]
fn the_post_leaves_the_home_of_the_cat_alone() {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    let camp = world.land.camp;
    let bed = Cell {
        x: camp.x + 12,
        ..camp
    };
    world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    world.build(Machine::Chest, bed).unwrap();
    let visit = Visit::of(world);
    let (columns, yard) = (visit.site().columns(), camp.x - 17..=camp.x + 17);
    assert!(columns.clone().all(|x| !yard.contains(&x)), "{columns:?}");
    assert!(visit.world.post.is_out);
}

/// Игру начали в Снегу, и снизу стучат здесь. Тиша дослушает и повторит ложкой по трубе: два раза коротко, один длинно. А
/// потом постучит и сам.
#[test]
fn tisha_answers_with_a_spoon() {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    world.clock.time = 0.3;
    let mut visit = Visit::of(world);
    visit.come();
    visit.live(0.5);
    visit.listen();
    visit.live(4.);
    visit.listen();
    visit.world.clock.time = DUSK_START - 0.0001;
    let pipe = visit.site().pipe();
    let mut rings = Vec::new();
    let (mut below, mut seconds) = (0., 0.);
    for _ in 0..1200 {
        visit.world.play(Input::default());
        seconds += STEP;
        for cue in visit.world.ear.cues.drain(..) {
            let is_near = cue.at.is_some_and(|at: Vec2| at.distance_to(pipe) < 1.);
            match cue.sound {
                Sound::KnockDing | Sound::KnockDong if is_near => rings.push((cue.sound, seconds)),
                Sound::KnockDeep | Sound::KnockPurr => below = seconds,
                _ => {}
            }
        }
    }
    assert!(below > 0. && rings[0].1 > below, "{below}: {rings:?}");
    let sounds: Vec<Sound> = rings.iter().map(|(sound, _)| *sound).collect();
    let call = [Sound::KnockDing, Sound::KnockDing, Sound::KnockDong];
    assert_eq!(sounds, [call, call].concat(), "{rings:?}");
}

/// Почту помнит запись: дом на том же месте, второй раз не знакомятся, а болтают дальше.
#[test]
fn the_save_remembers_the_post() {
    let mut visit = Visit::to(31337);
    visit.come();
    visit.live(0.5);
    visit.listen();
    let site = visit.site();
    let file = encode(&visit.world.save());
    let world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let mut visit = Visit::of(world);
    assert_eq!(visit.site(), site);
    assert!(!visit.said.iter().any(|line| line.contains("почта Снега")));
    visit.come();
    visit.live(4.);
    visit.listen();
    visit.press();
    visit.listen();
    assert!(!visit.heard(Skit::Hello) && !visit.told.is_empty());
    visit.go_away();
    assert!(visit.world.post.line().is_none());
}

/// Место для печки и котиков на виду: под ними пол, и курсор на них показывает E.
#[test]
fn a_finger_finds_them_by_the_stove() {
    let mut visit = Visit::to(31337);
    visit.come();
    visit.live(0.2);
    let at = visit.world.post_at_hand().expect("Ива рядом");
    let target = visit.world.target_shown(at).unwrap();
    assert_eq!(target.deed, Deed::Post);
    let floor = center((visit.site().corner.x, visit.site().corner.y)).y();
    assert!((at.y() - floor).abs() < 8.);
}
