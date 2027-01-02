//! Ночь, сон и гибель в клиенте: импульс с клавиши и с кнопки, ушиб, подсказка о тени и её
//! рисунок, экран передышки и сон.
mod blast;
mod fair;
mod gamepad;
mod garden;
pub(super) mod language;
mod paws;
pub(super) mod proof;
mod recap;
mod show;
mod speed;
mod statue;
mod thread;
mod vine;

use super::{hud::HUNTED, *};
use crate::{render::Canvas as Paper, worlds, App};
use mur_glitch_core::{
    body::cell_of,
    canvas::Draw,
    catalog::{Item, Machine, Tile},
    godot::ConfigFile,
    hero::Nap,
    inventory::Stack,
    night::Shadow,
    profile::Profile,
    world::Purse,
};

/// Котик на стальной площадке в небе, вокруг ни растений, ни построек. И снизу не стучат: у игры как будто никого.
pub(super) fn terrace() -> Scene {
    const FLOOR: i32 = 14;
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    for x in 60..140 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.position = Vec2::new(1608., f64::from(FLOOR * SIZE - 11));
    world.is_idle = true;
    Scene::new(Rc::new(Gallery::new()), world, Look(0), None)
}

/// Та же площадка, а справа от котика — удочка и свой пруд, где хватит места девяти рыбам.
pub(super) fn pier(fish: f64) -> (Scene, usize) {
    let mut scene = terrace();
    let world = &mut scene.world;
    let purse = Purse {
        fish: Some(3),
        ..Purse::default()
    };
    world.take_purse(purse, 7);
    for x in 102..=109 {
        for y in 14..=17 {
            let is_wet = (103..109).contains(&x) && y < 17;
            let tile = if is_wet { Tile::WATER } else { Tile::STEEL };
            world.set_tile(x, y, tile.0);
        }
    }
    let cell = Cell { x: 102, y: 13 };
    world.build(Machine::Rod, cell).unwrap();
    let rod = world.building_at(cell).unwrap();
    live(&mut scene, 0.1);
    let mut waters = scene.world.waters.list.iter_mut();
    let pond = waters.find(|water| water.lake.is_none()).unwrap();
    pond.fish = fish;
    live(&mut scene, 2.1);
    (scene, rod)
}

#[test]
fn the_embroidered_cat_keeps_only_the_light_thread_lit_as_it_lies_down() {
    use mur_glitch_core::{canvas::Canvas, dna::PALETTE};
    let mut scene = terrace();
    let mut patch = [0; 56];
    patch[0..4].fill(4);
    patch[4..8].fill(2);
    scene.sewn.chest = Some(patch);
    let mut hat = [0; 32];
    hat[4..8].fill(4);
    hat[8..12].fill(2);
    scene.sewn.hat = Some(hat);
    scene.sewn.light = 1;
    for side in [1, -1] {
        scene.world.hero.facing = side;
        for lie in [0., 0.5, 1.] {
            scene.doze.lie = lie;
            let mut canvas = Canvas::default();
            let mut seams = Vec::new();
            scene.draw_hero(&mut canvas, |s, layer| seams.push((s.list.len(), layer)));
            assert_eq!(seams.len(), 4);
            for pair in seams.chunks_exact(2) {
                let [(from, Material::Plain), (to, Material::Lit)] = *pair else {
                    panic!("Границы света")
                };
                assert_eq!(to - from, if lie == 0.5 { 2 } else { 1 });
                assert!(from > 0 && to < canvas.list.len());
                let color = |d: &Draw| match d {
                    Draw::Rect(_, c) | Draw::Triangle(_, c) => *c,
                    _ => panic!(),
                };
                for draw in &canvas.list[from..to] {
                    assert!(color(draw).r >= PALETTE[4].r);
                }
                assert_eq!(color(&canvas.list[to]), PALETTE[2]);
            }
        }
    }
    scene.sewn.light = 0;
    scene.draw_hero(&mut Canvas::default(), |_, _| {
        panic!("Обычная нить не светится")
    });
}

#[test]
fn strong_beam_announces_its_color_only_once_and_outside_the_workshop() {
    let mut scene = terrace();
    let cell = Cell { x: 102, y: 13 };
    scene.world.build(Machine::Burner, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    assert_eq!(scene.world.feed(i, Stack::new(Item::COAL, 9)), 9);
    scene.world.clock.pace = Pace::Workshop;
    live(&mut scene, 0.6);
    assert_eq!(scene.discovery.seen, 0);
    scene.world.clock.pace = Pace::Game;
    live(&mut scene, 0.6);
    assert_eq!(scene.discovery.seen, 1 << 1);
    live(&mut scene, 4.1);
    assert_eq!(scene.discovery.left, 0.);
    assert_eq!(
        scene
            .cues
            .iter()
            .filter(|c| c.sound == Sound::Power && c.at.is_none() && c.volume == -6.)
            .count(),
        1
    );
}

#[test]
fn dig_frame_and_denied_cross_follow_different_cells() {
    let mut scene = terrace();
    for x in [102, 104] {
        scene.world.set_tile(x, 13, Tile::STONE.0);
    }
    let (left, top) = scene.corner();
    let at = (104 * SIZE + 8 - left, 13 * SIZE + 8 - top);
    scene.step(
        |_| false,
        Press {
            at,
            main: true,
            ..Press::default()
        },
    );
    assert_eq!(scene.world.paws.aim, Some((102, 13)));
    let (width, height) = scene.shape.size;
    let mut pixels = vec![0; (width * height) as usize];
    scene.draw_aim(&mut Paper::new(&mut pixels, scene.shape.size));
    let (left, top) = scene.corner();
    let pixel = |x: i32, y: i32| pixels[(y * width + x) as usize];
    let (x, y) = (102 * SIZE - left, 13 * SIZE - top);
    assert_eq!(pixel(x - 1, y - 1), 0);
    assert_eq!(pixel(x, y), 0xffe3b341);
    assert_eq!(pixel(x + 1, y + 1), 0);
    assert_eq!(pixel(x + 2 * SIZE + 8, y + 8), 0xff000000 | hud::DANGER);

    // Уводим мышь. Крест остаётся на камне, а четыре штриха следуют за мышью.
    scene.step(
        |_| false,
        Press {
            at: (80, 80),
            ..Press::default()
        },
    );
    pixels.fill(0);
    scene.draw_aim(&mut Paper::new(&mut pixels, scene.shape.size));
    let red = 0xff000000 | hud::DANGER;
    assert!(pixels.contains(&red));
    for (x, y) in [(75, 80), (85, 80), (80, 75), (80, 85)] {
        assert_ne!(pixels[(y * width + x) as usize], 0);
    }
    assert_eq!(pixels[(80 * width + 80) as usize], 0);
    let remaining = scene.world.paws.denied().unwrap();
    scene.choose(Action::Bag);
    assert!(scene.has_window());
    live(&mut scene, 0.4);
    assert_eq!(scene.world.paws.aim, None);
    assert_eq!(scene.world.paws.denied(), Some(remaining));
    assert!(scene.world.paws.events.is_empty());
    scene.choose(Action::Close);
    live(&mut scene, 0.4);
    pixels.fill(0);
    scene.draw_aim(&mut Paper::new(&mut pixels, scene.shape.size));
    assert!(!pixels.contains(&red));
}

#[test]
fn a_trunk_under_the_pointer_does_not_move_the_dig_frame() {
    let mut scene = terrace();
    let (left, top) = scene.corner();
    let root = Vec2::new(104. * 16. + 8., 14. * 16.);
    scene.world.plants[0].root = root;
    scene.pointer = (root.x as i32 - left, root.y as i32 - top - 4);
    assert!(scene
        .world
        .chop_target(scene.under(scene.pointer))
        .is_some());
    scene.world.paws.aim = Some((102, 13));
    let (width, height) = scene.shape.size;
    let mut pixels = vec![0; (width * height) as usize];
    scene.draw_aim(&mut Paper::new(&mut pixels, scene.shape.size));
    let row = ((13 * SIZE - top) * width) as usize;
    assert_eq!(pixels[row + (102 * SIZE - left + 1) as usize], 0xffe3b341);
    assert_eq!(pixels[row + (104 * SIZE - left + 1) as usize], 0);
}

impl Scene {
    pub(super) fn visible_notes(&self) -> impl Iterator<Item = &str> {
        self.notes
            .notes()
            .iter()
            .enumerate()
            .filter(move |&(i, _)| {
                self.lines.shown & (1 << i) != 0
                    && self
                        .lines
                        .lines
                        .iter()
                        .any(|line| line.source == i && !line.text.is_empty())
            })
            .map(|(_, note)| note.text.as_str())
    }

    // В очереди важен порядок, на экране оба сообщения могут поместиться сразу.
    pub(super) fn check_news(&mut self, first: &str, second: &str) {
        let mut queue = self.notes.notes().iter().map(|note| note.original());
        assert!(queue.any(|s| s == first), "{first}");
        assert!(queue.any(|s| s == second), "{second}");
        let mut pending: Vec<_> = self
            .notes
            .notes()
            .iter()
            .filter(|note| [first, second].contains(&note.original()))
            .map(|note| note.text.clone())
            .collect();
        // До 10 секунд занимает соседняя запись, если перед ней видна только часть строки.
        for _ in 0..=610 {
            pending.retain(|s| !self.visible_notes().any(|shown| shown == s.as_str()));
            if pending.is_empty() {
                return;
            }
            self.step(|_| false, Press::default());
        }
        panic!("Не показаны сообщения {pending:?}");
    }
}

impl Scene {
    /// Кадр целиком, как его увидит игрок.
    pub(super) fn shot(&mut self) -> Vec<u32> {
        self.settle();
        let size = self.shape.size;
        let mut dots = vec![0; (size.0 * size.1) as usize];
        self.draw(&mut Paper::new(&mut dots, size));
        dots
    }
}

pub(super) fn live(scene: &mut Scene, seconds: f64) {
    for _ in 0..(seconds / STEP) as usize {
        scene.step(|_| false, Press::default());
    }
}

/// Тень выходит из пара столькими клетками правее котика.
fn call(scene: &mut Scene, right: i32, kind: Shadow) {
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.beckon(Cell { x: x + right, y }, kind);
    live(scene, 2.1);
    assert!(!scene.world.phantoms.is_empty());
}

#[test]
fn pulse_comes_from_the_key_unless_a_window_is_open() {
    let dir = std::env::temp_dir().join(format!("mur-pulse-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    app.toggle_atlas();
    app.enter(None);
    fn charge(app: &mut App) -> f64 {
        app.advance(17);
        app.scene.as_ref().unwrap().world.charge()
    }
    let recharge = |app: &mut App| {
        app.scene.as_mut().unwrap().world.hero.pulse = 0.;
        assert_eq!(charge(app), 1.);
    };
    recharge(&mut app);
    app.key(Action::Place, true);
    assert!(charge(&mut app) < 0.1, "клавиша Q");
    app.key(Action::Place, false);
    recharge(&mut app);

    // Окно открыто: Q бросает вещь, а не пугает теней. Нажатую до него клавишу окно не слышит.
    app.key(Action::Bag, true);
    app.key(Action::Place, true);
    assert_eq!(charge(&mut app), 1.);
    app.key(Action::Bag, false);
    app.key(Action::Bag, true);
    assert_eq!(charge(&mut app), 1., "её нажали ещё в окне");
    app.key(Action::Place, false);
    assert!(!app.pressed(Action::Place) && !app.pressed(Action::Pulse));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn hints_name_the_keys_where_the_player_moved_them() {
    let dir = std::env::temp_dir().join(format!("mur-moved-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    app.toggle_atlas();
    let moved = b"[access]\nkeys={\"use\": 82, \"take\": 69}\n";
    app.profile = Profile::read(&ConfigFile::parse(moved).unwrap());
    app.enter(None);
    let scene = app.scene.as_mut().unwrap();
    scene.say("Сундук. E - открыть, X - забрать");
    let said = &scene.notes.notes().last().unwrap().text;
    assert_eq!(said, "Сундук. R - открыть, E - забрать");
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn the_crater_rumbles_and_marks_where_the_rocks_will_land_even_in_calm_mode() {
    use mur_glitch_core::{volcanic, world::VolcanoPhase};
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    for calm in [false, true] {
        let mut world = GameWorld::new(31337, Biome::Hell, player);
        let v = world.land.volcano.unwrap();
        world
            .hero
            .teleport(center((v.x - 6, v.peak - 1)).offset(0., -3.));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), None);
        scene.less_glitch = calm;
        scene
            .world
            .volcano_blast(Cell { x: v.x, y: v.peak }, 4, false);
        scene.step(|_| false, Press::default());
        assert_eq!(scene.world.eruption.phase, VolcanoPhase::Warn);
        assert!(scene.cues.iter().any(|cue| cue.sound == Sound::AtomRumble));
        assert_eq!(scene.shake > 0., !calm);
        let launch = scene.world.eruption.rocks[0].t;
        scene.world.step_volcano(8. + launch + 0.1, false);
        assert_eq!(scene.world.eruption.phase, VolcanoPhase::Erupt);
        let rock = scene.world.eruption.rocks[0];
        assert!(!rock.down && rock.y >= 0);
        let mut marks = Canvas::default();
        volcanic::fire(&mut marks, &scene.world, calm);
        assert!(!marks.list.is_empty());
        let first = scene.shot();
        assert!(scene
            .sketch
            .list
            .windows(marks.list.len())
            .any(|part| part == marks.list));
        assert!(first == scene.shot());
    }
}

#[test]
fn a_bite_reddens_and_shakes_the_screen_for_a_moment() {
    let mut scene = terrace();
    live(&mut scene, 0.1);
    let calm = scene.corner();
    let hp = scene.world.hero.hp;
    assert!(scene.world.hero.strike(12., Vec2::default(), Hurt::Shadow));
    scene.feel(hp);
    assert_eq!((scene.flash, scene.bitten), (1., BITTEN));
    let mut seen = Vec::new();
    while scene.shake > 0. {
        let (x, y) = scene.corner();
        assert!((x - calm.0).abs() <= 4 && (y - calm.1).abs() <= 4);
        seen.push((x, y));
        scene.feel(scene.world.hero.hp);
    }
    assert!(seen.len() == 14 && seen.iter().any(|&corner| corner != calm));
    assert_eq!(scene.corner(), calm);
    // У края мира камера трясётся внутрь, а не за край.
    let edge = scene.edge();
    scene.camera = (0., f64::from(edge.1));
    scene.shake = SHAKE;
    let (x, y) = scene.corner();
    assert!(x >= 0 && y <= edge.1);
    live(&mut scene, 0.5);
    assert_eq!(scene.flash, 0.);
}

#[test]
fn warning_keeps_the_doppel_a_secret_until_it_bites() {
    let mut scene = terrace();
    call(&mut scene, 6, Shadow::Doppel);
    assert!(scene.world.phantoms[0].hunts() && scene.warning().is_none());
    scene.bitten = BITTEN;
    assert!(scene.warning().is_some());

    let mut scene = terrace();
    assert!(scene.warning().is_none());
    call(&mut scene, 7, Shadow::Burrower);
    assert!(scene.warning().is_some());
    let at = scene.world.phantoms[0].position;
    let far = at.offset(HUNTED + 1., 0.);
    scene.world.hero.position = far;
    assert!(scene.warning().is_none(), "далеко — не страшно");
}

#[test]
fn shades_are_drawn_only_near_the_frame() {
    let mut scene = terrace();
    call(&mut scene, 6, Shadow::Doppel);
    let commands = |scene: &mut Scene| {
        scene.settle();
        scene.sketch.list.len()
    };
    let near = commands(&mut scene);
    let shade = scene.world.phantoms.remove(0);
    let empty = commands(&mut scene);
    // Сам двойник и имя над ним, точка за точкой.
    assert!(near > empty + 200, "{near} и {empty}");
    scene.world.phantoms.push(shade);
    scene.world.phantoms[0].position.x += 900.;
    assert_eq!(commands(&mut scene), empty);
}

/// Насколько светел кадр: сумма зелёного по всем точкам.
fn brightness(scene: &mut Scene) -> u64 {
    let (wide, tall) = scene.shape.size;
    let mut pixels = vec![0; (wide * tall) as usize];
    scene.settle();
    scene.draw(&mut Paper::new(&mut pixels, (wide, tall)));
    pixels.iter().map(|pixel| u64::from(pixel >> 8 & 255)).sum()
}

fn kill(scene: &mut Scene) {
    scene.world.bag.slots[0] = Stack::new(Item::STONE, 5);
    assert!(scene.world.hero.strike(900., Vec2::default(), Hurt::Shadow));
    live(scene, 0.1);
    assert!(scene.respite.is_some() && scene.world.hero.is_dead());
}

#[test]
fn a_dead_cat_hears_kind_words_and_wakes_up_at_home() {
    let mut scene = terrace();
    live(&mut scene, 0.1);
    let day = brightness(&mut scene);
    scene.open_window(None);
    kill(&mut scene);
    assert!(!scene.has_window(), "окно закрылось само");
    live(&mut scene, 1.);
    assert!(brightness(&mut scene) < day / 4, "мира почти не видно");
    // Клавиши под экраном передышки ничего не открывают.
    scene.choose(Action::Bag);
    scene.step(|action| action == Action::Use, Press::default());
    assert!(!scene.has_window());
    live(&mut scene, 2.);
    assert!(scene.respite.is_none() && scene.is_up());
    assert!(scene
        .visible_notes()
        .any(|s| s.starts_with("Котик проснулся в лагере")));
    // Мешок рисуется кулём, а не значком.
    scene.world.hero.position = scene.world.loot[0].drop.position.offset(120., 0.);
    scene.camera = scene.aim();
    scene.settle();
    let round = |draw: &Draw| matches!(draw, Draw::Circle { radius: 7., .. });
    assert!(scene.sketch.list.iter().any(round));
}

#[test]
fn returning_to_the_editor_keeps_a_trial_another_window_has_opened() {
    let dir = std::env::temp_dir().join(format!("mur-open-trial-{}", std::process::id()));
    let mut trial = App::open(&dir).unwrap();
    trial.toggle_atlas();
    trial.choose_workshop(Action::WorkshopClock);
    trial.choose_workshop(Action::Enter);
    assert!(trial.editing());
    trial.play_map().unwrap();
    let path = trial.file.clone();
    let mut other = App::open(&dir).unwrap().at_last_world();
    let index = other.own.iter().position(|file| file == &path).unwrap();
    assert!(other.reopen(index));
    let history = other.worlds.join("history").join(path.file_name().unwrap());
    assert!(history.join("e1.mgw").is_file());
    trial.return_to_workshop().unwrap();
    assert!(trial.editing() && path.exists());
    other.advance(100);
    other.pause().unwrap();
    assert_eq!(other.file, path);
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn two_windows_keep_the_fish_or_the_paid_cargo() {
    for paid_first in [false, true] {
        let dir =
            std::env::temp_dir().join(format!("mur-cargo-{paid_first}-{}", std::process::id()));
        let mut a = App::open(&dir).unwrap().with_saves(dir.join("godot"));
        a.toggle_atlas();
        a.enter(None);
        a.scene.as_mut().unwrap().world.purse.fish = Some(12);
        a.quick_save();
        let original = a.file.clone();
        let mut b = App::open(&dir)
            .unwrap()
            .with_saves(dir.join("godot"))
            .at_last_world();
        b.enter(None);
        assert_eq!(a.file, b.file);
        let buy = |app: &mut App| {
            let world = &mut app.scene.as_mut().unwrap().world;
            assert_eq!(world.purse.fish, Some(12));
            world.purse.fish = Some(9);
            world.bag.slots[0] = Stack::new(Item::COAL, 17);
            app.keep_purse();
        };
        if paid_first {
            buy(&mut b);
        }
        // Первое окно меняет только мир, кошелёк у него прежний.
        a.scene.as_mut().unwrap().world.clock.day += 1;
        a.pause().unwrap();
        let newer = std::fs::read(&original).unwrap();
        if paid_first {
            b.pause().unwrap();
            assert_ne!(b.file, original);
            let player = worlds::player(&b.profile, Device::Keys);
            let copy = worlds::open(&b.file, player).unwrap();
            assert_eq!(copy.bag.slots[0], Stack::new(Item::COAL, 17));
            assert_eq!(worlds::purse(&b.worlds, &b.profile).fish, Some(9));
        } else {
            buy(&mut b);
            assert!(b.pause().is_err());
            assert_eq!(worlds::purse(&b.worlds, &b.profile).fish, Some(12));
        }
        assert!(std::fs::read(&original).unwrap() == newer);
        std::fs::remove_dir_all(dir).unwrap();
    }
}

#[test]
fn a_world_closed_while_the_cat_is_dead_opens_with_a_live_one() {
    let dir = std::env::temp_dir().join(format!("mur-death-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    app.toggle_atlas();
    app.enter(None);
    let scene = app.scene.as_mut().unwrap();
    kill(scene);
    app.pause().unwrap();
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let world = worlds::open(&app.file, player).unwrap();
    assert_eq!((world.hero.hp, world.loot.len()), (world.traits.max_hp, 1));
    std::fs::remove_dir_all(dir).unwrap();
}

#[test]
fn notifications_move_the_hit_box_and_wait_behind_the_bag() {
    let mut scene = terrace();
    live(&mut scene, 0.1);
    scene.world.bury();
    live(&mut scene, 0.1);
    let center = |s: &Scene| (180..330).find(|&y| s.on_plate((320, y))).unwrap();
    let old = center(&scene);
    scene.say("Письмо из города");
    scene.say("Лестница готова");
    scene.say("Дверь открыта");
    assert!(center(&scene) < old);
    assert!(!scene.on_plate((320, old)));
    let ttl = scene.notes.notes().last().unwrap().ttl;
    scene.choose(Action::Bag);
    assert!(scene.has_window());
    live(&mut scene, 1.);
    assert_eq!(scene.notes.notes().last().unwrap().ttl, ttl);
}

#[test]
fn a_win_and_a_full_bag_on_the_same_step_both_reach_the_feed() {
    let mut scene = terrace();
    scene.world.omens.push(Omen::Dispelled {
        kind: Shadow::Burrower,
        at: scene.world.hero.position,
        credit: Some(0),
        star: false,
    });
    scene
        .world
        .drops
        .events
        .push(drops::Event::Full(0, Stack::new(Item::STONE, 2)));
    assert_eq!(
        scene.news(),
        [
            "Тень рассеяна! Хорошая работа",
            "Рюкзак полон: что не влезло, подождёт на земле. Сложи лишнее в сундук или выучи «Большой рюкзак» \
             (пауза → «Навыки котика»)."
        ]
    );
}

#[test]
fn a_grave_is_read_and_carried_with_the_same_keys_as_a_building() {
    let mut scene = terrace();
    live(&mut scene, 0.1);
    scene.world.bury();
    live(&mut scene, 0.1);
    let plate = |scene: &Scene| scene.plate_words().map(|(lines, _)| lines.join(" "));
    assert_eq!(
        plate(&scene).as_deref(),
        Some("Могилка Игрок. E - прочитать, X - перенести")
    );
    // Надпись длинная: сначала кто и почему, следом — где и сколько жизней осталось.
    let words = scene.world.graves[0].epitaph();
    scene.step(|action| action == Action::Use, Press::default());
    scene.check_news(&words[..2].join(". "), &words[2..].join(" "));

    let stone = |scene: &mut Scene| {
        scene.settle();
        let mut draws = scene.sketch.list.iter();
        draws.find_map(|draw| match draw {
            Draw::Picture { image, to, .. } if (image.width, image.height) == (36, 38) => Some(*to),
            _ => None,
        })
    };
    let standing = stone(&mut scene).unwrap();
    scene.step(|action| action == Action::Take, Press::default());
    live(&mut scene, 0.1);
    assert_eq!(plate(&scene).as_deref(), Some(words::carried(false)));
    let carried = stone(&mut scene).unwrap();
    assert!(carried.h == standing.h / 2. && carried.y < standing.y + 10.);
    scene.world.graves[0].at.x += 900.;
    assert_eq!(stone(&mut scene), None, "за кадром её не рисуют");
}

#[test]
fn picking_a_flower_announces_both_the_collection_and_the_thread_at_harvest_time() {
    use mur_glitch_core::world::Work;
    let mut scene = terrace();
    let cell = Cell { x: 102, y: 13 };
    scene.world.set_tile(cell.x, cell.y + 1, Tile::DIRT.0);
    scene.world.build(Machine::LightBud, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    let Work::Bud(bud) = &mut scene.world.buildings[i].work else {
        panic!()
    };
    bud.grow = 1.;
    bud.bloom = 1;
    scene.step(|a| a == Action::Use, Press::default());
    let Some(Reply::Plucked(flower)) = scene.world.reply else {
        panic!()
    };
    assert_eq!(flower.have, 3);
    let news = "В гербарии света новый цветок: красный. Собрано 1 из 8.";
    let progress = "На красную нитку света: 3 из 6 лепестков.";
    // Пополнения после нажатия E уже не меняют слова об этом сборе.
    scene.world.bag.slots[0] = Stack::new(Item::PETAL_R, 9);
    assert!(scene.news().iter().any(|s| s == progress));
    scene.sewn.light = 1;
    assert!(!scene.news().iter().any(|s| s.contains("нитку света")));
    let first = scene.world.catalog.first_line(Item::PETAL_R);
    let mut lines = scene.notes.notes().iter().map(|n| n.original());
    assert!(lines.any(|s| s == first));
    assert!(lines.any(|s| s.starts_with("Сорвано:")));
    assert!(lines.any(|s| s == news));
    assert!(lines.any(|s| s == progress));
    assert_eq!(
        scene
            .notes
            .notes()
            .iter()
            .filter(|n| n.original() == first)
            .count(),
        1
    );
    // Впереди ещё описание первой находки и уведомления об открытых рецептах.
    let mut pending = vec![news, progress];
    for _ in 0..=1800 {
        pending.retain(|line| !scene.visible_notes().any(|shown| shown == *line));
        if pending.is_empty() {
            return;
        }
        scene.step(|_| false, Press::default());
    }
    panic!("Не показаны сообщения {pending:?}");
}

#[test]
fn statue_follows_the_action_key_and_holding_it_never_pays_twice() {
    let mut scene = terrace();
    let cell = Cell { x: 102, y: 13 };
    scene.world.build(Machine::Statue, cell).unwrap();
    scene.world.purse.fish = Some(120);
    let i = scene.world.building_at(cell).unwrap();
    let plate = |s: &Scene| s.plate().unwrap().1.join(" ");
    assert_eq!(scene.keys.assign(b'E', b'R'), None);
    assert_eq!(
        plate(&scene),
        "R - отлить себя из бронзы: 40 рыбок · X - забрать"
    );
    for _ in 0..110 {
        scene.step(|a| a == Action::Use, Press::default());
    }
    assert_eq!(scene.world.statue(i).unwrap().level, 1);
    assert_eq!(scene.world.purse.fish, Some(80));
    scene.step(|_| false, Press::default());
    scene.play_with(Device::Gamepad);
    assert!(plate(&scene).starts_with("X - перелить в серебро: 80 рыбок"));
    scene.step(|a| a == Action::Use, Press::default());
    assert_eq!(scene.world.statue(i).unwrap().level, 2);
    assert_eq!(scene.world.purse.fish, Some(0));
}

#[test]
fn a_sleepy_cat_is_sent_to_bed_and_nothing_disturbs_its_sleep() {
    let mut scene = terrace();
    scene.world.tires = true;
    let plate = |scene: &Scene| scene.plate_words().map(|(lines, _)| lines.join(" "));
    live(&mut scene, 0.1);
    assert_eq!(
        plate(&scene),
        scene.advice(),
        "бодрый занят делом с карточки"
    );
    scene.world.hero.fatigue = 75.;
    assert_eq!(plate(&scene).as_deref(), Some(words::TIRED));
    scene.world.hero.fatigue = 95.;
    assert_eq!(plate(&scene).as_deref(), Some(words::SLEEPY));
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.build(Machine::CatBed, Cell { x, y }).unwrap();
    let day = brightness(&mut scene);
    scene.step(|action| action == Action::Use, Press::default());
    assert_eq!(scene.world.hero.nap, Some(Nap::Bed));
    assert!(plate(&scene).is_none());
    assert!(brightness(&mut scene) < day, "мир темнеет");
    live(&mut scene, 0.1);
    scene.step(|action| action == Action::Use, Press::default());
    assert!(!scene.has_window(), "E во сне не открывает рюкзак");
    scene.step(|action| action == Action::Jump, Press::default());
    assert!(scene.is_up());
}

/// Ночь на площадке и ниндзя столькими клетками правее котика.
pub(super) fn ambush(scene: &mut Scene, right: i32) {
    (scene.world.clock.day, scene.world.clock.time) = (2, 0.7);
    live(scene, 0.1);
    scene.world.ninjas.clear();
    scene.world.send_squad(7);
    scene.world.ninjas.truncate(1);
    scene.world.ninjas[0].position =
        (scene.world.hero.position).offset(f64::from(right * SIZE), 0.);
}

#[test]
fn words_about_ninjas_come_once_and_step_aside_for_a_door() {
    let mut scene = terrace();
    let plate = |scene: &Scene| scene.plate_words().map(|(lines, _)| lines.join(" "));
    assert_eq!(plate(&scene), None);
    scene.world.bag.slots[0] = Stack::new(Item::NINJA_STAR, 1);
    assert!(plate(&scene).unwrap().contains("бросить звёздочку"));
    ambush(&mut scene, 8);
    let warns = |scene: &Scene| plate(scene).is_some_and(|words| words.contains("Ниндзя рядом"));
    assert!(warns(&scene));
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.set_tile(x + 1, y, Tile::DOOR.0);
    assert!(!warns(&scene), "дверь под E важнее");
    scene.world.set_tile(x + 1, y, Tile::AIR.0);

    // Расколдованный спасибо скажет, а плашки о нём уже нет.
    scene.world.ninjas[0].position = scene.world.hero.position.offset(30., 0.);
    scene.world.ninjas[0].hp = 1.;
    scene.choose(Action::Pulse);
    scene.step(|_| false, Press::default());
    assert!(scene
        .visible_notes()
        .any(|s| s.starts_with("Ниндзя: «Мяу, спасибо!")));
    assert!(!warns(&scene));
    assert!(scene.touched, "находка попадёт в файл");
}

#[test]
fn a_ninja_and_its_star_are_drawn_with_glowing_eyes() {
    let mut scene = terrace();
    ambush(&mut scene, 6);
    let commands = |scene: &mut Scene| {
        scene.settle();
        scene.sketch.list.len()
    };
    let near = commands(&mut scene);
    let ninja = scene.world.ninjas.remove(0);
    let empty = commands(&mut scene);
    assert!(near > empty + 60, "{near} и {empty}");
    // Зрачки лежат в слое, который ночь не гасит.
    scene.world.ninjas.push(ninja);
    scene.settle();
    let glow = mur_glitch_core::catalog::Rgba::opaque(0x7FE6D2);
    let pupil = |draw: &mur_glitch_core::canvas::Draw| {
        matches!(draw, mur_glitch_core::canvas::Draw::Rect(rect, color)
            if *color == glow && (rect.w, rect.h) == (1., 2.))
    };
    let first = scene.sketch.list.iter().position(pupil).unwrap();
    let mut seams = scene.seams.iter();
    let (_, material) = seams.find(|(end, _)| *end > first).unwrap();
    assert!(matches!(material, Material::Glowing));
    scene.world.ninjas[0].position.x += 900.;
    assert_eq!(commands(&mut scene), empty);
}

#[test]
fn a_tap_on_the_clock_shows_how_long_a_frame_takes() {
    let dir = std::env::temp_dir().join(format!("mur-meter-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    app.toggle_atlas();
    app.enter(None);
    let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
    // Первый кадр ещё не измерен, цифры есть со второго.
    app.advance(17);
    app.render(&mut pixels);
    let mut tap = || {
        let (x, y) = (crate::WIDTH as i32 / 2, 12);
        app.pointer(0, x, y, true);
        // Лапам это нажатие не достаётся.
        assert!(!app.press().main);
        app.advance(17);
        app.render(&mut pixels);
        app.pointer(0, x, y, false);
        // У общей панели срезаны углы. Проверяем верхнюю рамку, фон под
        // ней и буквы первой строки, а не пиксель мира за левым углом.
        let edge = 64 * crate::WIDTH + 10;
        pixels[edge] == 0xff00_0000 | crate::title::BORDER
            && pixels[edge + crate::WIDTH] == 0xff00_0000 | crate::title::BACKGROUND
            && (67..74).any(|y| {
                let start = y * crate::WIDTH + 10;
                pixels[start..start + 90].contains(&(0xff00_0000 | crate::title::TEXT))
            })
    };
    assert_eq!([tap(), tap(), tap()], [true, false, true]);
    std::fs::remove_dir_all(dir).unwrap();
}
