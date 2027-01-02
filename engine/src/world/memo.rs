//! Что котик только что сделал: выкопал, построил, с кем поговорил, за что получил рыбок. Мир дела лишь
//! перечисляет, а словами их рассказывает «Запись прогона» ([`super::Record`]). Пока её не ведут, списка нет.

use super::GameWorld;
use crate::{
    catalog::{Item, Tile},
    lore::Page,
    worldgen::PlantKind,
};
use alloc::vec::Vec;

/// За что рыбки пришли в кошелёк или ушли из него.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Cause {
    Dawn,
    Quest,
    Neighbour,
    Lock,
    Muro,
    Volcano,
    Star,
    Chapter,
    Bird,
    Worm,
    Ninja,
    Shadow,
    Raid,
    /// Вернул себе рыбок, которых утащила тень.
    Back,
    /// Выкуп за лазутчика соседа.
    Ransom,
    Fountain,
    Bucket,
    Secret,
    Catch,
    Rod,
    /// Улов работника, которому не хватило места в копилке.
    Fisher,
    Stall,
    Mail,
    Rental,
    Lap,
    Statue,
    Pond,
    Rent,
    Shop,
    Kit,
    Cargo,
    Skill,
    /// Из копилки, в копилку и от снятого памятника: рыбки лишь переехали.
    Pail,
    PailIn,
    StatueBack,
}

impl Cause {
    /// Из какой кассы мира выдали рыбок.
    pub(super) fn of_cash(source: &str) -> Self {
        match source.split_once('_') {
            Some(("mail", _)) => Self::Mail,
            Some(("statue", _)) => Self::StatueBack,
            _ => Self::Pail,
        }
    }

    /// Рыбки переложили с места на место: не доход и не трата.
    pub fn is_move(self) -> bool {
        matches!(self, Self::Pail | Self::PailIn | Self::StatueBack)
    }
}

/// Шаг истории «Отзовись!».
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StoryStep {
    Knock,
    Answer,
    Gift,
    Lamp,
    Boom,
    Glint,
    Grove,
    PawReturn,
    GrovePiano,
    StarWord,
    WordPiano,
    StarDream,
    MeetingPlace,
    MeetingGift,
    AnswerBack,
    AnswerWave,
    RollCall,
    KittenSong,
    Eighth,
    Aerial,
    /// Глава 6: новая звезда позвала словами, ей ответили и дали имя.
    AfarCall,
    AfarAnswer,
    AfarName,
    /// На неё прилетели, нашли её котёнка и подружились с ним.
    AfarVisit,
    AfarFound,
    AfarFriend,
    /// Его колокольчик висит на Большом дереве. С седьмым сложилась сказка, и в театре её досмотрели.
    AfarBell,
    AfarTale,
    /// Старый друг позвонил в рупор, ему ответили, и он в гостях удивился чему-то во дворе.
    HornCall,
    HornAnswer,
    GuestSees,
    /// На доску улик повесили снимок из письма, а повесили все — раскрыли дело.
    Clue,
    CaseSolved,
    /// Прилетели в новый мир котёнка и дали там имя месту.
    CradleVisit,
    CradleName,
    CradleHome,
    CradleEvening,
    KittenReply,
    CradleTale,
    TwinName,
    /// Сказку, которую сочинил котик, показали в театре.
    OwnTale,
    /// У лагеря познакомились с хозяевами домика, а через несколько дней они подарили зелье края.
    LodgeMet,
    LodgeTreat,
    /// На почте Снега взяли письмо, отдали его, а за шестое стали почтальоном.
    LetterTaken,
    LetterGiven,
    Postman,
    /// Дальняя почта: сумку взяли, письмо в другом краю отдали, флажок повесили, все шесть на месте, и друзья собрались на крыше.
    FarTaken,
    FarGiven,
    FarFlag,
    FarPostman,
    Evening,
    /// Котик забрался к ним на крышу.
    Roof,
    /// Сосед рассказал, как отозвался на стук, а его мир спел котику своё имя.
    KeeperTale,
    NameSung,
    /// Житель сам заговорил о том, что случилось в истории.
    TownNews,
    /// Хор у озера повторил слово на все миры, а другое слово котик шепнул одной лапе.
    Luminara,
    Whisper,
    /// Снизу вернули мешок, который котик потерял дважды подряд.
    SackBack,
}

/// Одно дело котика.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Memo {
    Dug(Tile),
    Felled(PlantKind),
    /// Блок или фон из лапы.
    Placed(Item),
    /// Постройка из лапы.
    Built(Item),
    Sown(Item),
    Ate(Item),
    Made(Item, u32),
    /// Поговорил с жителем под этим номером, без номера — с Пушком.
    Talked(Option<usize>),
    Read(Page),
    /// Рассеял тень.
    Dispelled,
    /// Рыбки: пришли, а с минусом — ушли.
    Fish(Cause, i32),
    /// Сложил груз на склад.
    Stored(Item, u32),
    /// Научил работника с этим именем.
    Taught(u8),
    Feast,
    Story(StoryStep),
}

impl GameWorld {
    /// Отметить дело котика, чей сейчас ход.
    pub(super) fn jot(&mut self, memo: Memo) {
        if let Some(memos) = &mut self.memos {
            memos.push(memo);
        }
    }

    /// Отметить то, что видел или слышал каждый котик.
    pub(super) fn jot_all(&mut self, memo: Memo) {
        self.each_cat(|world| world.jot(memo));
    }

    /// Шаг истории, который котик прожил у линзы телескопа: он бывает в окне, и мир его не видит.
    pub fn mark_story(&mut self, step: StoryStep) {
        self.jot(Memo::Story(step));
    }

    /// Рыбок считает кошелёк, а дела здесь: перенести, что он насчитал с прошлого раза.
    pub(super) fn jot_cash(&mut self) {
        let flow = core::mem::take(&mut self.purse.flow);
        if let Some(memos) = &mut self.memos {
            let flow = flow.into_iter();
            memos.extend(flow.map(|(why, count)| Memo::Fish(why, count)));
        }
    }

    /// Что котик сделал с прошлого вопроса. После первого вопроса мир и начинает это отмечать.
    pub fn take_memos(&mut self) -> Vec<Memo> {
        self.jot_cash();
        self.memos.replace(Vec::new()).unwrap_or_default()
    }
}
