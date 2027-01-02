use super::*;
use crate::{
    afar::{Keepsake, Quirk},
    canvas::Canvas,
    echo::Art,
};
use alloc::collections::BTreeSet;

const DT: f64 = 1.0 / 60.0;

fn name(steps: [u8; 3]) -> Name {
    Name::new(steps).unwrap()
}

/// Прожить столько секунд и сказать, что за это время случилось.
fn live(circle: &mut Circle, seconds: f64) -> Vec<Turn> {
    let steps = (seconds / DT).round() as usize;
    (0..steps).filter_map(|_| circle.step(DT)).collect()
}

#[test]
fn voices_come_forward_one_by_one_and_go_round() {
    let mut circle = Circle::default();
    assert!(!circle.catch(0), "круг ещё собирается");
    let turns = live(&mut circle, GATHER + PACE * 8.5);
    let order: Vec<Turn> = [0, 1, 2, 3, 4, 5, 6, 0, 1].map(Turn::Front).to_vec();
    assert_eq!(turns, order);
}

#[test]
fn three_caught_voices_make_a_word_and_then_the_choir_asks() {
    let mut circle = Circle::default();
    live(&mut circle, GATHER + 0.2);
    assert_eq!(circle.front(), Some(0));
    assert!(circle.catch(5));
    assert!(!circle.catch(5), "одно нажатие — один голос");
    live(&mut circle, LOCK + DT);
    assert!(circle.catch(2) && circle.word().is_none());
    live(&mut circle, LOCK + DT);
    assert!(circle.catch(0));
    let word = name([5, 2, 0]);
    assert_eq!((circle.word(), circle.asks()), (Some(word), None));
    assert_eq!(circle.notes(), word.notes());
    let front = circle.front();
    let turns = live(&mut circle, PAUSE + SUNG + DT);
    assert_eq!(turns, [Turn::Whole(word)], "слово поют целиком, и один раз");
    assert_eq!(circle.front(), front, "круг остановился");
    assert_eq!(circle.asks(), Some(word));
    assert!(!circle.catch(1), "четвёртого слога нет");
}

/// Голова, на которую показали, ловится там, где её видно.
#[test]
fn a_finger_finds_the_head_it_sees() {
    let mut circle = Circle::default();
    live(&mut circle, GATHER + PACE * 3.0 + 0.1);
    let front = circle.pick(Vec2::new(0.0, -46.0), false);
    assert_eq!(front, circle.front(), "впереди и ниже всех — тот, кто поёт");
    let spots = (-120..=120).flat_map(|x| (-130..=0).map(move |y| Vec2::new(x.into(), y.into())));
    let heads = spots.filter(|&at| circle.pick(at, false).is_some());
    let heads: Vec<Vec2> = heads.collect();
    let seen: BTreeSet<_> = heads.iter().map(|&at| circle.pick(at, false)).collect();
    assert_eq!(seen.len(), VOICES, "показать можно на любого");
    assert!(
        heads.into_iter().all(|at| circle.covers(at)),
        "рамка закрывает весь круг"
    );
    assert!(!circle.covers(Vec2::new(0.0, -10.0)), "а запястье — нет");
}

#[test]
fn every_beat_sounds_once_and_in_order() {
    let mut show = Lumin::new(Vec2::default(), name([4, 6, 0]), Reply::Echo(false), true);
    let mut heard = Vec::new();
    while !show.is_over() {
        show.time += DT;
        while let Some(beat) = show.next_beat() {
            heard.push(beat);
        }
    }
    assert_eq!(heard.len(), show.score.len());
    assert!(show.score.is_sorted_by(|a, b| a.0 <= b.0));
    assert!(matches!(heard[0], Beat::Word(0)) && heard.last() == Some(&Beat::Leave));
    let count = |is: fn(&Beat) -> bool| heard.iter().filter(|beat| is(beat)).count();
    assert_eq!(count(|beat| matches!(beat, Beat::Voice(..))), VOICES * 3);
    assert_eq!(count(|beat| matches!(beat, Beat::Place(_))), VOICES);
    assert!(show.time < 26.0, "праздник короче вечера");
}

/// Триста сорок три праздника: огоньки нигде не тонут и не улетают туда, где их не видно, а у каждого второго слога походка
/// своя.
#[test]
fn every_word_sends_its_lanterns_up() {
    let mut walks = BTreeSet::new();
    for number in 0..Name::COUNT {
        let word = Name::numbered(number).unwrap();
        for is_calm in [false, true] {
            let mut show = Lumin::new(Vec2::default(), word, Reply::Twin, true);
            let mut flown = 0;
            let mut walk = Vec::new();
            for tenth in 0..240 {
                show.time = f64::from(tenth) * 0.1;
                for i in 0..LANTERNS {
                    let Some((at, light)) = show.lantern(i, is_calm) else {
                        continue;
                    };
                    assert!((0.0..=1.0).contains(&light), "{} {light}", word.title());
                    assert!(at.x().abs() <= 300.0, "{}: {at:?}", word.title());
                    assert!(
                        (-340.0..=40.0).contains(&at.y()),
                        "{}: {at:?}",
                        word.title()
                    );
                    flown += 1;
                    if i < 2 && tenth % 5 == 0 {
                        walk.push((at.x as i32, at.y as i32));
                    }
                }
            }
            assert!(flown > LANTERNS * 60, "{flown}");
            if !is_calm {
                walks.insert(walk);
            }
        }
    }
    assert_eq!(
        walks.len(),
        Quirk::ALL.len(),
        "походку даёт один второй слог"
    );
}

#[test]
fn every_keepsake_has_its_own_whole_picture() {
    let mut shapes = BTreeSet::new();
    for keepsake in Keepsake::ALL {
        let picture = picture(keepsake);
        let dots = picture
            .stars
            .iter()
            .chain(picture.threads.iter().copied().flatten());
        for &(x, y) in dots {
            assert!(x.abs() <= 15 && y.abs() <= 15, "{keepsake:?} {x} {y}");
        }
        assert!((7..=12).contains(&picture.stars.len()), "{keepsake:?}");
        assert!(picture.threads.iter().all(|thread| thread.len() > 1));
        shapes.insert(picture.stars);
    }
    assert_eq!(shapes.len(), Keepsake::ALL.len());
}

/// Праздник виден весь: круг, огоньки, свет на фонариках. С «Меньше глитча» света меньше.
#[test]
fn the_show_is_drawn_from_the_first_word_to_the_last() {
    let art = Art::default();
    let lamps = [Vec2::new(200.0, 0.0), Vec2::new(-700.0, 20.0)];
    let mut show = Lumin::new(Vec2::default(), name([0, 1, 2]), Reply::Twin, true);
    let mut seen = [0, 0];
    while !show.is_over() {
        show.time += 0.25;
        while show.next_beat().is_some() {}
        for (is_calm, seen) in [false, true].into_iter().zip(&mut seen) {
            let (mut canvas, mut shine) = (Canvas::default(), Canvas::default());
            for is_behind in [true, false] {
                let before = canvas.list.len();
                show.draw_ring(&mut canvas, &art, &SCALE, (show.time, is_calm, is_behind));
                assert!(
                    is_behind || canvas.list.len() > before,
                    "впереди всегда кто-то есть"
                );
            }
            show.draw(&mut canvas, &mut shine, is_calm, &lamps);
            assert!(canvas.list.len() > 50 && !shine.list.is_empty());
            *seen += shine.list.len();
        }
    }
    assert!(seen[0] >= seen[1]);
}

#[test]
fn what_was_said_is_kept_in_the_file() {
    let mut said = Said::default();
    let mut file = Variant::Nil;
    said.save(&mut file);
    assert!(
        file.get("luminara").is_none(),
        "пока не пели, в файле пусто"
    );
    said.secret = Some(name([5, 5, 0]));
    said.save(&mut file);
    assert_eq!(Said::read(&file), said);
    said.spread(name([4, 6, 0]), 12);
    said.spread(name([0, 0, 6]), 15);
    said.has_called = true;
    assert_eq!(said.seen(), 2);
    said.save(&mut file);
    assert_eq!(Said::read(&file), said);

    // В другом краю вселенной пели позже.
    let mut other = Said::default();
    other.spread(name([1, 1, 1]), 20);
    let mut both = said.clone();
    both.absorb(&other);
    assert_eq!((both.word, both.day), (other.word, 20));
    assert_eq!((both.seen(), both.secret), (3, said.secret));
    other.absorb(&said);
    assert_eq!(other, both, "и там знают то же");
}
