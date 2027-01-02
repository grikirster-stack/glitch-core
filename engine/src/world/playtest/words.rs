//! Слова записи: за что рыбки, что случилось в истории, отчего погиб котик, часы и склонения.

use super::{
    super::{work::words::plural, Cause, StoryStep},
    SECOND,
};
use crate::hero::Hurt;
use alloc::{format, string::String};

/// «Прошёл 21 клетку», «глубже всего — 21 клетка», «3 раза».
pub(super) const WALKED: [&str; 3] = ["клетку", "клетки", "клеток"];
pub(super) const CELLS: [&str; 3] = ["клетка", "клетки", "клеток"];
pub(super) const TIMES: [&str; 3] = ["раз", "раза", "раз"];

/// Число и слово по числу.
pub(super) fn many(count: i64, forms: [&str; 3]) -> String {
    format!("{count} {}", plural(count, forms))
}

/// «12:05» — минуты и секунды от начала прогона.
pub(super) fn clock(steps: i64) -> String {
    let seconds = steps / SECOND;
    format!("{}:{:02}", seconds / 60, seconds % 60)
}

/// За что рыбки пришли или на что ушли.
pub(super) const fn cause(why: Cause) -> &'static str {
    match why {
        Cause::Dawn => "рассвет",
        Cause::Quest => "задания жителей",
        Cause::Neighbour => "Пушок",
        Cause::Lock => "замок жителя",
        Cause::Muro => "мурозавр",
        Cause::Volcano => "вулкан",
        Cause::Star => "падающая звезда",
        Cause::Chapter => "звёзды главы",
        Cause::Bird => "птицы",
        Cause::Worm => "Большой червь",
        Cause::Ninja => "ниндзя",
        Cause::Shadow => "тени",
        Cause::Raid => "отбил налёт",
        Cause::Back => "отбил у тени",
        Cause::Ransom => "выкуп соседа",
        Cause::Fountain => "фонтан",
        Cause::Bucket => "рыбка из ведра",
        Cause::Secret => "секретики",
        Cause::Catch => "рыбалка",
        Cause::Rod => "удочка-место",
        Cause::Fisher => "улов работника мимо копилки",
        Cause::Stall => "прилавок",
        Cause::Mail => "почта",
        Cause::Rental => "свой прокат",
        Cause::Lap => "облёт",
        Cause::Statue => "памятник",
        Cause::Pond => "рыбки в пруд",
        Cause::Rent => "прокат",
        Cause::Shop => "лавки города",
        Cause::Kit => "детали схем",
        Cause::Cargo => "груз котолёта",
        Cause::Skill => "навыки",
        Cause::Pail => "из копилки",
        Cause::PailIn => "в копилку",
        Cause::StatueBack => "памятник снят",
    }
}

/// Шаг истории «Отзовись!».
pub(super) const fn story(step: StoryStep) -> &'static str {
    match step {
        StoryStep::Knock => "услышал стук снизу",
        StoryStep::Answer => "ответил на стук",
        StoryStep::Gift => "взял росток, подарок снизу",
        StoryStep::Lamp => "мигнул лампой — и снизу ответили",
        StoryStep::Boom => "бабахнул — и снизу повторили",
        StoryStep::Glint => "посветил на озеро — лапа ловила зайчика",
        StoryStep::Grove => "дал роще первое имя",
        StoryStep::PawReturn => "вернулся к лапе и позвал рощу",
        StoryStep::GrovePiano => "сыграл имя рощи на мяу-пианино",
        StoryStep::StarWord => "дал имя новой вещи за озером",
        StoryStep::WordPiano => "сыграл новое имя на мяу-пианино",
        StoryStep::StarDream => "услышал, как Гость во сне зовёт рощу",
        StoryStep::MeetingPlace => "встретил семёрку у рощи",
        StoryStep::MeetingGift => "оставил семечко следующему гостю",
        StoryStep::AnswerBack => "допел имя в телескопе",
        StoryStep::AnswerWave => "увидел, как машет лапа",
        StoryStep::RollCall => "услышал перекличку Первой семёрки",
        StoryStep::KittenSong => "услышал, как котёнок запел сам",
        StoryStep::Eighth => "стал восьмым на перекличке",
        StoryStep::Aerial => "послушал Тима и Кира у антенны",
        StoryStep::AfarCall => "услышал, как стучит звезда",
        StoryStep::AfarAnswer => "ответил звезде",
        StoryStep::AfarName => "дал звезде имя",
        StoryStep::AfarVisit => "прилетел на звезду",
        StoryStep::AfarFound => "нашёл котёнка звезды",
        StoryStep::AfarFriend => "подружился с котёнком звезды",
        StoryStep::AfarBell => "повесил колокольчик звезды на Большое дерево",
        StoryStep::AfarTale => "досмотрел сказку в кукольном театре",
        StoryStep::HornCall => "услышал, как в рупор звонит друг со звезды",
        StoryStep::HornAnswer => "ответил другу в рупор",
        StoryStep::GuestSees => "показал гостю со звезды что-то во дворе",
        StoryStep::Clue => "повесил снимок на доску улик",
        StoryStep::CaseSolved => "раскрыл дело: стучит котёнок Мурры",
        StoryStep::CradleVisit => "прилетел в новый мир котёнка",
        StoryStep::CradleName => "дал имя месту в новом мире",
        StoryStep::CradleHome => "построил другу со звезды дачу в новом мире",
        StoryStep::CradleEvening => "увидел первый вечер нового мира",
        StoryStep::KittenReply => "постучал котёнку из дома, и тот отозвался",
        StoryStep::CradleTale => "попросил в новом мире сказку на ночь",
        StoryStep::TwinName => "дал имя двойнику",
        StoryStep::OwnTale => "рассказал в театре сказку, которую сочинил",
        StoryStep::LodgeMet => "познакомился с хозяевами домика у лагеря",
        StoryStep::LodgeTreat => "дождался, когда они доделают своё дело, и получил зелье края",
        StoryStep::LetterTaken => "взял у Ивы письмо",
        StoryStep::LetterGiven => "отнёс письмо",
        StoryStep::Postman => "разнёс все письма и стал почтальоном Снега",
        StoryStep::FarTaken => "взял на почте Снега сумку с дальней почтой",
        StoryStep::FarGiven => "отдал письмо друзьям в другом краю и получил флажок",
        StoryStep::FarFlag => "привёз флажок на почту Снега",
        StoryStep::FarPostman => "собрал все шесть флажков: почтальон всей планеты",
        StoryStep::Evening => "досмотрел вечер друзей у почты Снега до салюта",
        StoryStep::Roof => "забрался к друзьям на крышу почты",
        StoryStep::KeeperTale => "услышал от соседа мира, как тот отозвался на стук",
        StoryStep::NameSung => "постучал — и мир спел в ответ своё имя",
        StoryStep::TownNews => "услышал, как деревня говорит о его истории",
        StoryStep::Luminara => "услышал Луминару: хор спел слово на все миры",
        StoryStep::Whisper => "шепнул слово лапе",
        StoryStep::SackBack => "дважды потерял мешок — и его вернули снизу",
    }
}

/// Отчего котик погиб.
pub(super) const fn hurt(hurt: Option<Hurt>) -> &'static str {
    match hurt {
        Some(Hurt::Fall) => "упал с высоты",
        Some(Hurt::Lava) => "лава",
        Some(Hurt::Drown) => "утонул",
        Some(Hurt::Shadow) => "тени",
        Some(Hurt::Ninja) => "ниндзя",
        Some(Hurt::Worm) => "Большой червь",
        Some(Hurt::Giant) => "Большой Мур",
        None => "причина неизвестна",
    }
}
