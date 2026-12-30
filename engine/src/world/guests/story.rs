//! «Что было в мире?» — только факты для экрана вошедшего. Как NetAway.tale, биты писем
//! идут по краям из SevenLetters.LANDS, а не по нотам переклички. Не запоминаем ники, текст или язык.
use super::home::Welcome;
use crate::{
    godot::Variant,
    lore::LETTER_COUNT,
    seven::SANG,
    state::State,
    world::{GameWorld, KnockStage},
};

/// Что друзья успели сделать после ухода. Для рощи храним цвет и число слогов, не перевод имени.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct MissedStory {
    pub answered: bool,
    pub letters: u8,
    pub grove: Option<(u8, u8)>,
    pub names: u8,
    pub solo: bool,
    pub planted: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum GuestStory {
    /// Если ни писем, ни рощи ещё нет, друзья только ответили на стук. Финал новичку не рассказываем.
    First {
        letters: u8,
        grove: Option<(u8, u8)>,
    },
    Return(Welcome),
}

/// Формат Godot: [маска писем, число имён вместе с рощей, котёнок спел, семя в земле, стук принят].
#[derive(Clone, Copy, Default)]
pub(super) struct Mark {
    letters: u8,
    names: u8,
    solo: bool,
    planted: bool,
    answered: bool,
}

impl Mark {
    /// В наших мирах этой истории нет, и отметка там пустая.
    pub(super) fn now(world: &GameWorld) -> Self {
        if !world.has_seven() {
            return Self::default();
        }
        let song = &world.echo.song;
        let letters = (0..LETTER_COUNT).fold(0, |bits, land| {
            bits | (u8::from(world.diary.is_whole(land)) << land)
        });
        Self {
            letters,
            names: song.voices().count() as u8,
            solo: world.rainbow.heard & SANG != 0,
            planted: song.gift != 0,
            answered: world.knock.stage >= KnockStage::Answered,
        }
    }

    pub(super) fn save(self) -> Variant {
        Variant::from_iter([
            i64::from(self.letters),
            i64::from(self.names),
            self.solo.into(),
            self.planted.into(),
            self.answered.into(),
        ])
    }

    pub(super) fn read(row: &Variant) -> Option<Self> {
        use Variant::Int;
        let [Int(letters @ 0..=127), Int(names @ 0..=7), Int(solo @ 0..=1), Int(planted @ 0..=1), Int(answered @ 0..=1)] =
            row.as_array()?
        else {
            return None;
        };
        Some(Self {
            letters: *letters as u8,
            names: *names as u8,
            solo: *solo != 0,
            planted: *planted != 0,
            answered: *answered != 0,
        })
    }
}

impl GameWorld {
    /// Что в истории нового с этой отметки.
    pub(super) fn missed_since(&self, before: Mark) -> MissedStory {
        let (now, song) = (Mark::now(self), &self.echo.song);
        let grove = (song.color != 0).then_some((song.color, song.beats));
        MissedStory {
            answered: now.answered && !before.answered,
            letters: now.letters & !before.letters,
            grove: grove.filter(|_| before.names == 0 && now.names > 0),
            names: now.names.saturating_sub(before.names.max(1)),
            solo: now.solo && !before.solo,
            planted: now.planted && !before.planted,
        }
    }

    /// Что рассказать котику, который только что вошёл. Спрашивают один раз, когда к нему пришёл первый снимок и его
    /// место уже известно. Починка связи, вход соседа и обычное открытие слота — не повод здороваться.
    pub fn guest_story(&self) -> Option<GuestStory> {
        if self.uid == 0 || !self.is_open_to_friends() {
            return None;
        } else if self.entry != Variant::Nil {
            let is_back = self.welcome.seconds > 0;
            return is_back.then(|| GuestStory::Return(self.welcome.clone()));
        }
        let (now, song) = (Mark::now(self), &self.echo.song);
        let grove = (song.color != 0 && self.has_seven()).then_some((song.color, song.beats));
        let has_tale = now.letters != 0 || grove.is_some() || now.answered;
        has_tale.then(|| GuestStory::First {
            letters: now.letters.count_ones() as u8,
            grove,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        chat::Mode,
        echo::song::{Shape, SCALE},
        lore::{Page, PARTS},
        skills::Skills,
        terrain::Biome,
        world::{save, Diary, Guest, Player},
    };

    fn returned(seconds: i64, missed: MissedStory) -> Option<GuestStory> {
        Some(GuestStory::Return(Welcome {
            seconds,
            missed,
            ..Welcome::default()
        }))
    }

    const NOW: i64 = 1_900_000_000;
    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    fn yard() -> GameWorld {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.unix = NOW;
        world.open_to_guests(Mode::Text);
        world
    }

    fn join(world: &mut GameWorld, uid: i64) {
        let who = world.join(Guest::blank(uid, PLAYER));
        world.pass_turn(who);
    }

    fn pages(world: &mut GameWorld, letters: u8) {
        let folded = (0..LETTER_COUNT).filter(|land| letters & (1 << land) != 0);
        let pages = folded
            .flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }.number()));
        let mut tech = Variant::Nil;
        tech.set("read_chapters", Variant::from_iter(pages));
        world.diary = Diary::load(Some(&tech));
    }

    #[test]
    fn guest_story_marks_are_personal_and_survive_save_and_snapshot() {
        let mut world = yard();
        world.knock.stage = KnockStage::Called;
        join(&mut world, 101);
        assert_eq!(world.guest_story(), None);
        world.knock.stage = KnockStage::Answered;
        pages(&mut world, 0b0000001);
        let earlier = GuestStory::First {
            letters: 1,
            grove: None,
        };
        assert_eq!(world.guest_story(), Some(earlier));
        world.hero.position = world.spawn.offset(64., 0.); // этот котик оставит героя в файле
                                                           // Другой игрок не выходил. Отметка первого с его уходом не должна сдвигаться.
        join(&mut world, 102);
        world.part(101);
        world.unix += 779;
        pages(&mut world, 0b0000111);
        let song = &mut world.echo.song;
        (song.awake, song.color, song.beats) = (true, 1, 2);
        song.remember(Shape::Lake);
        assert!(song.learn(Shape::Lake, SCALE[1], &[SCALE[1], 1]));
        let record = world.save();
        let back = save::decode(&save::encode(&record)).unwrap();
        let mut disk = GameWorld::open(back, PLAYER).unwrap();
        disk.open_to_guests(Mode::Text);
        disk.unix = world.unix;
        join(&mut disk, 101);
        let missed = MissedStory {
            letters: 0b0000110,
            grove: Some((1, 2)),
            names: 1,
            ..Default::default()
        };
        let expected = returned(779, missed);
        assert_eq!(disk.guest_story(), expected);
        // Так гостю приходит его первый снимок — не новое открытие файла.
        disk.share_turn();
        let mut remote = GameWorld::from_snapshot(&disk.snapshot()).unwrap();
        remote.pass_turn(remote.seat_of(101).unwrap());
        assert_eq!(remote.guest_story(), expected);
        // Больше ничего не изменилось, новое возвращение молчит.
        disk.part(101);
        disk.unix += 1800;
        join(&mut disk, 101);
        assert_eq!(disk.guest_story(), returned(1800, MissedStory::default()));
        join(&mut disk, 102);
        assert_eq!(
            disk.guest_story(),
            returned(1800, MissedStory::default()),
            "автосохранение запомнило прогресс при втором игроке"
        );
        join(&mut disk, 103);
        assert_eq!(
            disk.guest_story(),
            Some(GuestStory::First {
                letters: 3,
                grove: Some((1, 2))
            })
        );
    }

    /// Котик вошёл с такой отметкой из файла.
    fn enter_with(world: &mut GameWorld, away: Variant, unix: i64) -> Option<GuestStory> {
        world.part(305);
        world.unix = unix;
        let mut entry = Variant::Nil;
        entry.set("away", away);
        entry.set("state", Variant::Nil);
        let players = crate::godot::Dictionary([(305.into(), entry)].into());
        world.rest.set("players", Variant::Dictionary(players));
        join(world, 305);
        world.guest_story()
    }

    #[test]
    fn guest_story_reads_the_godot_mark_and_does_not_guess_from_a_bad_one() {
        let mut world = yard();
        world.knock.stage = KnockStage::Done;
        world.rainbow.heard = 255;
        let mark = |tale: Variant| {
            let mut away = Variant::Nil;
            away.set("at", NOW - 600);
            away.set("tale", tale);
            away
        };
        let whole = || mark(Variant::from_iter([0_i64; 5]));
        let expected = returned(
            600,
            MissedStory {
                answered: true,
                solo: true,
                ..Default::default()
            },
        );
        assert_eq!(enter_with(&mut world, whole(), NOW), expected);
        let saved = world.save_guest(world.seated());
        let fresh = saved.get("away").unwrap();
        assert_eq!(fresh.int("at", 0), NOW);
        assert_eq!(fresh.list("tale"), &[0, 0, 1, 0, 1].map(Variant::Int));
        assert_eq!(
            world.guest_story(),
            expected,
            "автосохранение не редактирует игрока"
        );
        assert_eq!(
            enter_with(&mut world, whole(), NOW - 1),
            None,
            "не было меньше десяти минут"
        );
        assert_eq!(
            enter_with(&mut world, whole(), NOW - 800),
            None,
            "часы вернулись назад"
        );
        for bad in [
            Variant::Nil,
            Variant::from_iter([0, 0]),
            Variant::from_iter([0, 8, 0, 0, 0]),
            Variant::from_iter([128, 0, 0, 0, 0]),
            Variant::from_iter([-1, 0, 0, 0, 0]),
            Variant::from_iter([Variant::Bool(false), 0.into(), 0.into(), 0.into(), 0.into()]),
        ] {
            assert_eq!(
                enter_with(&mut world, mark(bad), NOW),
                returned(600, MissedStory::default()),
                "по старой или неверной отметке не угадываем"
            );
        }
        assert_eq!(enter_with(&mut world, Variant::Nil, NOW), None);
        world.voyage.visited.clear();
        assert_eq!(
            enter_with(&mut world, whole(), NOW),
            returned(600, MissedStory::default()),
            "вне истории эта строка не нужна"
        );
    }
}
