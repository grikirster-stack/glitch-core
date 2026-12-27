//! Вулкан Адского края: кому достаётся от извержения и что переживает загрузку.
use mur_glitch_core::{
    body::center,
    catalog::{Form, Machine, Tile},
    hero::{Hurt, Traits},
    legacy_save::LegacySave,
    math::Vec2,
    skills::{Perk, Skills},
    terrain::Biome,
    world::{GameWorld, Pace, Player, VolcanoPhase},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Разбудили взрывом. Фонтан уже бьёт, первый камень ещё не вылетел.
fn erupting() -> GameWorld {
    let mut w = [31337, 4242, 12345]
        .into_iter()
        .map(|seed| GameWorld::new(seed, Biome::Hell, PLAYER))
        .find(|w| w.land.volcano.is_some())
        .unwrap();
    let v = w.land.volcano.unwrap();
    let at = Cell {
        x: v.x,
        y: v.peak + 1,
    };
    w.volcano_blast(at, 4, false);
    w.step_volcano(8., false);
    assert_eq!(w.eruption.phase, VolcanoPhase::Erupt);
    w.hero.invuln = 0.;
    w
}

fn fireproof(w: &mut GameWorld) {
    w.gifts.worn.set(Perk::Fireproof, true);
    w.traits = Traits::of(PLAYER.skills, w.gifts.worn);
}

#[test]
fn fountain_obeys_hit_immunity_and_fireproof_whiskers() {
    let mut w = erupting();
    let x = w.land.volcano.unwrap().x;
    w.hero.teleport(center((x, w.eruption.mouth_y - 4)));
    let hp = w.hero.hp;
    w.step_volcano(0.01, false);
    assert_eq!((w.hero.hp, w.hero.hurt), (hp - 5., Some(Hurt::Lava)));
    assert_eq!(w.hero.velocity, Vec2::default());
    w.hero.recover(&w.traits, 0.59);
    w.step_volcano(0.59, false);
    assert_eq!(w.hero.hp, hp - 5.);
    fireproof(&mut w);
    w.hero.recover(&w.traits, 0.02);
    w.step_volcano(0.02, false);
    assert_eq!(w.hero.hp, hp - 7.5);

    w.clock.pace = Pace::Workshop;
    w.hero.safe = true;
    w.hero.recover(&w.traits, 0.61);
    w.step_volcano(0.61, false);
    assert_eq!(w.eruption.phase, VolcanoPhase::Erupt);
    assert_eq!(w.hero.hp, hp - 7.5);
}

#[test]
fn the_fountain_spares_a_salamander_but_not_its_head_on_a_mouse() {
    let mut w = erupting();
    let x = w.land.volcano.unwrap().x;
    w.hero.teleport(center((x, w.eruption.mouth_y - 4)));
    let hp = w.hero.hp;
    (w.hero.shape.body, w.hero.shape.left) = (Some(Form::Salamander), 30.);
    w.step_volcano(0.01, false);
    assert_eq!(w.hero.hp, hp, "саламандре поток не страшен");
    (w.hero.shape.body, w.hero.shape.head) = (Some(Form::Mouse), Some(Form::Salamander));
    w.step_volcano(0.01, false);
    assert_eq!(w.hero.hp, hp - 5., "одной головы мало");
}

#[test]
fn a_rock_reaches_exactly_24_pixels_and_hits_even_with_fireproof_whiskers() {
    let mut w = erupting();
    fireproof(&mut w);
    let launch = w.eruption.rocks[0].t;
    w.step_volcano(launch + 0.1, false);
    let rock = &w.eruption.rocks[0];
    assert!(rock.y >= 0 && !rock.down);
    // Удар приходится в середину верхней грани блока. Первый камень летит вправо.
    let at = center((rock.x, rock.y)).offset(0., -8.);
    let hp = w.hero.hp;
    let mut miss = GameWorld::from_snapshot(&w.snapshot()).unwrap();
    miss.hero.teleport(at.offset(24.25, 0.));
    miss.step_volcano(1.71, false);
    assert!(miss.eruption.rocks[0].down);
    assert_eq!((miss.hero.hp, miss.hero.velocity), (hp, Vec2::default()));
    w.hero.teleport(at.offset(24., 0.));
    w.step_volcano(1.71, false);
    assert_eq!((w.hero.hp, w.hero.hurt), (hp - 10., Some(Hurt::Lava)));
    assert_eq!(w.hero.velocity, Vec2::new(120., -120.));
    assert_eq!(w.eruption.impacts, [at]);
    w.step_volcano(0.01, false);
    assert!(w.eruption.impacts.is_empty());
}

#[test]
fn cooling_spares_the_stone_under_a_chest() {
    let mut w = erupting();
    let x = w.land.volcano.unwrap().x + 7;
    let y = w.eruption.flows[0][0];
    let next = w.eruption.flows[0][1];
    w.set_tile(x, y, Tile::STONE.0);
    w.set_tile(x + 1, next, Tile::STONE.0);
    let chest = Cell { x, y: y - 1 };
    w.build(Machine::Chest, chest).unwrap();
    w.step_volcano(25., false);
    assert!(w.building_at(chest).is_some());
    assert_eq!(w.cells.tile(x, y), Tile::STONE.0);
    assert_eq!(w.cells.tile(x + 1, next), Tile::OBSIDIAN.0);
}

#[test]
fn only_a_snapshot_continues_the_eruption() {
    let mut w = erupting();
    w.step_volcano(6., false);
    assert!(w.eruption.rocks.iter().any(|r| r.down));
    assert!(w.eruption.rocks.iter().any(|r| !r.down));
    let mut guest = GameWorld::from_snapshot(&w.snapshot()).unwrap();
    assert_eq!(guest.eruption.phase, VolcanoPhase::Erupt);
    assert_eq!(guest.eruption.key, w.eruption.key);
    w.step_volcano(4., false);
    guest.step_volcano(4., false);
    assert!(guest.snapshot() == w.snapshot());

    let loaded = GameWorld::open(LegacySave { data: w.save() }, PLAYER).unwrap();
    assert!(loaded.volcano_standing());
    assert_eq!(loaded.eruption.phase, VolcanoPhase::Sleep);
    assert_eq!(loaded.eruption.key, 0);
    assert!(loaded.eruption.rocks.is_empty());
}

#[test]
fn the_fountain_can_take_a_life_but_not_indoors() {
    use mur_glitch_core::world::Plight;
    let mut w = erupting();
    let x = w.land.volcano.unwrap().x;
    w.hero.teleport(center((x, w.eruption.mouth_y - 4)));
    w.hero.hp = 1.;
    w.hero.indoors = true;
    w.step_volcano(0.01, false);
    assert_eq!(w.hero.hp, 1.);
    w.hero.indoors = false;
    w.gifts.worn.set(Perk::Lives, true);
    w.traits = Traits::of(PLAYER.skills, w.gifts.worn);
    w.play(Default::default());
    assert_eq!(w.plight, Some(Plight::Spared));
    assert!(w.hero.hp > 0.);
    w.hero.hp = 1.;
    w.hero.invuln = 0.;
    w.play(Default::default());
    assert_eq!(w.plight, Some(Plight::Fell));
    assert_eq!(w.hero.hp, 0.);
    w.wake_home();
    assert!(w.hero.hp > 0.);
}

#[test]
fn the_glow_lifts_only_the_dim_part_of_the_fog() {
    use mur_glitch_core::fog::Fog;
    let mut w = erupting();
    let v = w.land.volcano.unwrap();
    let (x, y) = (v.x * 16 + 8, w.eruption.mouth_y * 16);
    let mut fog = Fog::default();
    let light = |world: &GameWorld, fog: &mut Fog| {
        let mut frame = [0xffffffff];
        fog.step(world, 0.);
        fog.draw(&mut frame, (1, 1), (x, y), &world.explored);
        frame[0] & 0xff
    };
    w.explored.fill(0);
    assert_eq!(light(&w, &mut fog), 0);
    w.explored.fill(1);
    assert_eq!(light(&w, &mut fog), 255);
    w.step_volcano(45., false);
    let dimmer = light(&w, &mut fog);
    w.step_volcano(20., false);
    let asleep = light(&w, &mut fog);
    assert!(asleep < dimmer && dimmer < 255, "{asleep}, {dimmer}");
}

#[test]
fn changing_the_day_breaks_the_schedule_but_not_a_blast() {
    use mur_glitch_core::catalog::balance::{DUSK_START, NIGHT_END, PLAY_DAY, VOLCANO_AT};
    let mut w = GameWorld::new(31337, Biome::Hell, PLAYER);
    let v = w.land.volcano.unwrap();
    w.clock.day = 2;
    w.clock.time = NIGHT_END + (DUSK_START - NIGHT_END) * (VOLCANO_AT - 4.) / PLAY_DAY;
    w.step();
    assert_ne!(w.eruption.key, 0);
    assert_eq!(w.eruption.phase, VolcanoPhase::Sleep);
    w.step();
    assert_eq!(w.eruption.phase, VolcanoPhase::Warn);
    w.clock.day = 4;
    w.step();
    assert_eq!(w.eruption.key, 0);
    // Расписание не ждёт конца отдыха.
    w.step();
    assert_ne!(w.eruption.key, 0);
    w.clock.day = 5;
    w.step_volcano(0.1, false);
    w.step_volcano(90., false);
    w.volcano_blast(Cell { x: v.x, y: v.peak }, 4, false);
    w.clock.day = 7;
    w.step_volcano(8., false);
    assert_eq!(w.eruption.phase, VolcanoPhase::Erupt);
}

#[test]
fn reaching_the_rim_pays_once_even_after_rolling_back_the_world() {
    use mur_glitch_core::world::Purse;
    let mut w = GameWorld::new(31337, Biome::Hell, PLAYER);
    let v = w.land.volcano.unwrap();
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    w.take_purse(purse, 87654);
    let before = w.save();
    w.hero.teleport(center((v.x + 10, v.peak)));
    w.step_volcano(0.5, false);
    w.hero.teleport(center((v.x + 9, v.peak - 10)));
    w.step_volcano(1.0, true);
    w.step_volcano(0.125, false);
    assert!(!w.volcano_visited());
    assert_eq!(w.purse.fish, Some(0));
    w.step_volcano(0.375, false);
    assert!(w.volcano_visited());
    assert_eq!(w.purse.fish, Some(5));
    let after = GameWorld::open(LegacySave { data: w.save() }, PLAYER).unwrap();
    assert!(after.volcano_visited());

    let mut old = GameWorld::open(LegacySave { data: before }, PLAYER).unwrap();
    old.take_purse(w.purse, 123);
    assert!(!old.volcano_visited());
    old.hero.teleport(center((v.x - 9, v.peak + 2)));
    old.step_volcano(0.5, false);
    assert!(old.volcano_visited());
    assert_eq!(old.purse.fish, Some(5));
    assert_eq!(old.purse.paid.get("volcano_87654_0"), Some(&1));
}

#[test]
fn the_cat_can_climb_to_the_crater_by_running_and_jumping() {
    use mur_glitch_core::{
        body::cell_of,
        world::{Input, Purse},
    };

    for seed in [31337, 4242, 12345] {
        let mut w = GameWorld::new(seed, Biome::Hell, PLAYER);
        w.give_kit();
        let purse = Purse {
            fish: Some(0),
            ..Purse::default()
        };
        w.take_purse(purse, seed);
        let v = w.land.volcano.unwrap();
        let side = (w.land.camp.x - v.x).signum();
        let goal = w.now(false).unwrap();
        assert_eq!(goal.text, "Поднимись к вулкану", "Сид {seed}");
        assert!(goal.at.is_some());
        let rim = center((v.x + side * 6, v.peak - 1));
        assert_eq!(w.volcano_card().unwrap().at, Some(rim));

        // Как в tools/scenarios/volcano.gd, ставим котика у подножия со стороны лагеря.
        // Отсюда до кратера он идёт сам, без полёта, копки и ступенек под лапы.
        let foot = v.x + side * 36;
        let y = i32::from(w.land.surface[foot as usize]);
        w.hero.teleport(center((foot, y - 1)).offset(0., -3.));
        w.hero.invuln = 1.0e9;
        for _ in 0..24 {
            w.play(Input::default());
        }
        assert!(!w.volcano_visited());
        assert_eq!(w.purse.fish, Some(0));
        let mut input = Input::default();
        input.keys.left = side > 0;
        input.keys.right = side < 0;
        for frame in 0..40 * 60 {
            // Держим прыжок 0,25 с, отпускаем на 0,1 с.
            input.keys.jump = frame % 21 < 15;
            w.play(input);
            if w.volcano_visited() {
                break;
            }
        }
        let (x, y) = cell_of(w.hero.position);
        assert!(
            w.volcano_visited(),
            "Сид {seed}, котик в ({x}, {y}), гора {v:?}"
        );
        assert!((x - v.x).abs() <= 9 && (v.peak - 10..=v.peak + 2).contains(&y));
        assert_eq!((w.purse.earned, w.purse.fish), (5, Some(5)));
        assert!(w.volcano_card().is_none());
        assert_ne!(w.now(false).unwrap().text, goal.text);
    }
}

#[test]
fn a_fuse_in_the_crater_wakes_the_volcano_except_in_the_editor() {
    use mur_glitch_core::{editor::stroke::History, world::Reply};

    for (workshop, editing) in [(false, false), (true, false), (true, true)] {
        let mut w = if workshop {
            GameWorld::new_workshop(31337, Biome::Hell, PLAYER, 1)
        } else {
            GameWorld::new(31337, Biome::Hell, PLAYER)
        };
        let v = w.land.volcano.unwrap();
        let cell = Cell {
            x: v.x + 6,
            y: v.peak - 1,
        };
        w.build(Machine::Dynamite, cell).unwrap();
        let i = w.building_at(cell).unwrap();
        assert_eq!(w.tend_fuse(i), Some(Reply::Fused(cell)));
        let mut history = History::default();
        let view = center((cell.x, cell.y));
        for frame in 0..190 {
            if editing {
                history.live(&mut w, view);
            } else {
                w.play(Default::default());
            }
            if frame < 175 {
                assert_eq!(w.eruption.key, 0);
            }
        }
        assert!(w.building_at(cell).is_none());
        assert_eq!(w.eruption.by_blast, !editing);
        assert_eq!(w.eruption.phase == VolcanoPhase::Warn, !editing);
    }
}
