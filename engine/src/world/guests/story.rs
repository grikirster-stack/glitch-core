//! «Что было в мире?» — только факты для экрана вошедшего. Как NetAway.tale, биты писем
//! идут по краям из SevenLetters.LANDS, а не по нотам переклички. Не запоминаем ники, текст или язык.
use super::super::{GameWorld, KnockStage};
use crate::{catalog::balance::AWAY_MIN, godot::Variant, lore::LETTER_COUNT, seven::SANG};

/// Что друзья успели сделать после ухода. Для рощи храним цвет и число слогов, не перевод имени.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct MissedStory {
    pub answered: bool,
    pub letters: u8,
    pub grove: Option<(u8, u8)>,
    pub names: u8,
    pub solo: bool,
    pub planted: bool,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum GuestStory {
    /// Если ни писем, ни рощи ещё нет, друзья только ответили на стук. Финал новичку не рассказываем.
    First {
        letters: u8,
        grove: Option<(u8, u8)>,
    },
    Return {
        seconds: i64,
        missed: MissedStory,
    },
}

/// Формат Godot: [маска писем, число имён вместе с рощей, котёнок спел, семя в земле, стук принят].
#[derive(Clone, Copy)]
struct Mark {
    letters: u8,
    names: u8,
    solo: bool,
    planted: bool,
    answered: bool,
}

impl Mark {
    fn now(world: &GameWorld) -> Self {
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

    fn save(self) -> Variant {
        Variant::from_iter([
            i64::from(self.letters),
            i64::from(self.names),
            self.solo.into(),
            self.planted.into(),
            self.answered.into(),
        ])
    }

    fn read(row: &Variant) -> Option<Self> {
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
    /// Пишется только в копию записи при сохранении/выходе, не в живое состояние игрока. Старые
    /// поля игрока и отметки хозяйства не пропадают. На самом входе отметку не освежаем.
    pub(in crate::world) fn mark_guest_story(&self, entry: &mut Variant) {
        if self.unix <= 0 || !self.has_seven() {
            return;
        }
        // Не обновляем время в Godot-away: деньги, сундуки и рейсы этой старой отметки
        // могли быть посчитаны в другой день. У истории своя отметка времени.
        let mut away = Variant::Nil;
        away.set("at", self.unix);
        away.set("tale", Mark::now(self).save());
        entry.set("story_away", away);
    }

    /// Один раз при получении первого снимка, когда клиент уже выбрал собственное место.
    /// Повторная синхронизация мира, вход соседа и обычное открытие слота не повод здороваться.
    pub fn guest_story(&self) -> Option<GuestStory> {
        if self.uid == 0 || !self.is_open_to_friends() || !self.has_seven() {
            return None;
        }
        let now = Mark::now(self);
        let song = &self.echo.song;
        let grove = (song.color != 0).then_some((song.color, song.beats));
        if self.entry == Variant::Nil {
            return (now.letters != 0 || grove.is_some() || now.answered).then(|| {
                GuestStory::First {
                    letters: now.letters.count_ones() as u8,
                    grove,
                }
            });
        }
        let away = self
            .entry
            .get("story_away")
            .or_else(|| self.entry.get("away"))?;
        let Variant::Int(left) = away.get("at")? else {
            return None;
        };
        let seconds = self.unix.checked_sub(*left)?;
        if *left <= 0 || seconds < AWAY_MIN as i64 {
            return None;
        }
        let before = Mark::read(away.get("tale")?)?;
        let missed = MissedStory {
            answered: now.answered && !before.answered,
            letters: now.letters & !before.letters,
            grove: grove.filter(|_| before.names == 0),
            names: now.names.saturating_sub(before.names.max(1)),
            solo: now.solo && !before.solo,
            planted: now.planted && !before.planted,
        };
        (missed != MissedStory::default()).then_some(GuestStory::Return { seconds, missed })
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
        let expected = Some(GuestStory::Return {
            seconds: 779,
            missed: MissedStory {
                letters: 0b0000110,
                grove: Some((1, 2)),
                names: 1,
                ..Default::default()
            },
        });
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
        assert_eq!(disk.guest_story(), None);
        join(&mut disk, 102);
        assert_eq!(
            disk.guest_story(),
            None,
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

    #[test]
    fn guest_story_reads_godot_away_without_overwriting_the_farm_baseline() {
        let mut world = yard();
        join(&mut world, 305);
        world.knock.stage = KnockStage::Done;
        world.rainbow.heard = 255;
        let mut away = Variant::Nil;
        away.set("at", NOW - 600);
        away.set("fish", 17);
        away.set("tale", Variant::from_iter([0_i64; 5]));
        world.entry.set("away", away.clone());
        let expected = Some(GuestStory::Return {
            seconds: 600,
            missed: MissedStory {
                answered: true,
                solo: true,
                ..Default::default()
            },
        });
        assert_eq!(world.guest_story(), expected);
        let saved = world.save_guest(world.seated());
        assert_eq!(saved.get("away"), Some(&away));
        assert_eq!(
            saved.get("story_away").unwrap().list("tale"),
            &[0, 0, 1, 0, 1].map(Variant::Int)
        );
        assert_eq!(
            world.guest_story(),
            expected,
            "автосохранение не редактирует игрока"
        );
        world.unix = NOW - 1;
        assert_eq!(world.guest_story(), None, "не было меньше десяти минут");
        world.unix = NOW - 800;
        assert_eq!(world.guest_story(), None, "часы вернулись назад");
        world.unix = NOW;
        for bad in [
            Variant::Nil,
            Variant::from_iter([0, 0]),
            Variant::from_iter([0, 8, 0, 0, 0]),
            Variant::from_iter([128, 0, 0, 0, 0]),
            Variant::from_iter([-1, 0, 0, 0, 0]),
            Variant::from_iter([Variant::Bool(false), 0.into(), 0.into(), 0.into(), 0.into()]),
        ] {
            world.entry.get_mut("away").unwrap().set("tale", bad);
            assert_eq!(
                world.guest_story(),
                None,
                "по старой или неверной отметке не угадываем"
            );
        }
        world.entry = Variant::Nil;
        world.voyage.visited.clear();
        assert_eq!(world.guest_story(), None, "вне истории эта строка не нужна");
    }
}
