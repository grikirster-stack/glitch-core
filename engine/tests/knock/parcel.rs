//! Мешок, который вернули снизу (engine/src/world/knock/parcel.rs): попал в ту же беду второй раз подряд — за мешком больше не
//! ходи.
use super::kitten::song;
use super::*;
use mur_glitch_core::{
    body::cell_of,
    drops::Drop,
    echo::song::Promise,
    hero::Hurt,
    world::{Loot, Memo, Plight, StoryStep},
};

const SACK: &str = "из-под земли вылетел твой мешок";

impl Evening {
    /// Погибнуть там, где котик стоит, с углём в лапе, и проснуться дома. Ответ — что об этом сказать.
    fn perish(&mut self, cause: Hurt) -> Plight {
        self.forget();
        self.world.bag.slots[0] = Stack::new(Item::COAL, 20);
        self.world.hero.invuln = 0.;
        assert!(self.world.hero.strike(500., Vec2::default(), cause));
        for _ in 0..(20. / STEP) as usize {
            self.play(Input::default());
            let plight = self.world.plight.filter(|&plight| plight != Plight::Fell);
            if let Some(plight) = plight {
                return plight;
            }
        }
        panic!("котик не проснулся");
    }

    fn coal(&self) -> u32 {
        self.world.bag.count_of(Item::COAL)
    }

    /// Какими словами карточка зовёт к мешку.
    fn sack_card(&mut self) -> Option<(String, String)> {
        let card = self.world.now(false)?;
        (card.text == "Забери свой мешок").then_some((card.text, card.detail))
    }
}

#[test]
fn a_sack_lost_twice_in_the_same_trouble_comes_home() {
    let mut evening = Evening::new();
    evening.live(4.);
    assert_eq!(evening.world.knock.stage, Stage::Called);
    let far = evening.go_far();
    assert_eq!(evening.perish(Hurt::Fall), Plight::Home);
    evening.live(3.);
    assert!(!evening.has(SACK) && evening.coal() == 0);
    assert!(evening.world.loot[0].drop.position.distance_to(far) < 100.);
    let (_, detail) = evening.sack_card().expect("карточка ведёт к мешку");
    assert!(detail.contains("по стенке"), "{detail}");

    // Не дошёл и погиб рядом: теперь мешки принесут, оба.
    evening.world.take_memos();
    evening.world.hero.teleport(far.offset(60., 0.));
    assert_eq!(evening.perish(Hurt::Fall), Plight::HomeSafe);
    assert!(!evening.has(SACK), "сперва стучат");
    assert_eq!(evening.sack_card(), None, "и карточка молчит");
    evening.live(1.5);
    assert!(evening.has(SACK), "{:?}", evening.said);
    let knocks = [Sound::KnockDeep, Sound::KnockPurr].map(|sound| evening.count(sound));
    assert_eq!(knocks, [2, 1]);
    assert_eq!(evening.world.loot.len(), 2);
    for sack in &evening.world.loot {
        let gap = sack.drop.position.distance_to(evening.world.hero.position);
        assert!(gap < 90., "мешок рядом: {gap}");
    }
    evening.live(3.);
    assert_eq!((evening.coal(), evening.world.loot.len()), (40, 0));
    let steps = evening.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::SackBack)));
}

/// Другая беда или та же, но давно, — за мешком идут как обычно. И в Godot он всегда ждёт там, где упал.
#[test]
fn another_trouble_keeps_its_sack() {
    let twice = |aside: f64, later: f64, bell_only: bool| {
        let mut evening = Evening::new();
        evening.world.knock.stage = Stage::Done;
        evening.world.bell_only = bell_only;
        let far = evening.go_far();
        evening.perish(Hurt::Drown);
        evening.world.clock.seconds += later;
        evening.world.hero.teleport(far.offset(aside, 0.));
        let woke = evening.perish(Hurt::Drown);
        evening.live(4.);
        (woke, evening.world.loot.len())
    };
    assert_eq!(twice(0., 0., false), (Plight::HomeSafe, 0));
    for (aside, later, bell_only) in [(-40. * 16., 0., false), (0., 700., false), (0., 0., true)] {
        let away = (Plight::Home, 2);
        assert_eq!(twice(aside, later, bell_only), away, "{aside} {later}");
    }
}

/// До первого стука о том, кто внизу, не говорят ни слова. А когда история рассказана, мешок приносит огонёк котёнка.
#[test]
fn who_brings_it_depends_on_the_story() {
    let mut early = Evening::new();
    early.world.clock.time = 0.3;
    for _ in 0..2 {
        early.go_far();
        early.perish(Hurt::Shadow);
    }
    early.live(3.);
    assert!(early.has("Твой мешок нашёлся") && early.coal() == 40);
    assert!(early.heard.is_empty() && !early.has("снизу"));

    let mut late = Evening::new();
    late.world.knock.stage = Stage::Done;
    late.world.echo.song = song(Promise::Kept);
    late.world.clock.time = 0.3;
    for _ in 0..2 {
        late.go_far();
        late.perish(Hurt::Worm);
    }
    late.live(1.5);
    let wisp = late.world.wisp().expect("огонёк прилетел");
    assert!(wisp.speech().unwrap().text.starts_with("Твой мешок!"));
    assert!(late.has("Огонёк котёнка") && late.heard.is_empty());
    late.live(3.);
    assert_eq!(late.coal(), 40);
}

/// Мешок друга остаётся другу, даже если лежит там же.
#[test]
fn a_friends_sack_waits_for_the_friend() {
    let mut evening = Evening::new();
    evening.world.knock.stage = Stage::Done;
    evening.invite();
    let far = evening.go_far();
    let sack = |owner: i64| {
        let mut drop = Drop::new(Stack::new(Item::GLASS, 1), far);
        drop.keeps = true;
        Loot {
            drop,
            bag: vec![Stack::new(Item::GLASS, 5)],
            bag_owner: Some(owner),
        }
    };
    evening.world.loot.push(sack(FRIEND));
    for _ in 0..2 {
        evening.go_far();
        evening.perish(Hurt::Lava);
    }
    evening.live(4.);
    assert_eq!(evening.coal(), 40);
    let left = &evening.world.loot[..];
    assert_eq!((left.len(), left[0].bag_owner), (1, Some(FRIEND)));
    let (x, _) = cell_of(left[0].drop.position);
    assert_eq!(x, cell_of(far).0);
}
