//! Альбом истории (docs/adr/0039-answer-me.md, пятьдесят четвёртый проход): снимки, которые игра сделала сама. Это папка рядом с
//! мирами, одна на все игры этого устройства. Снимок в ней — обычная картинка: её откроет и отправит любая программа, а что на
//! ней и в какой день, записано внутри файла. Сжимает и пишет его отдельный поток, поэтому кадр альбома не ждёт.
use mur_glitch_core::png;
use std::{
    cell::RefCell,
    fs, io,
    path::{Path, PathBuf},
    rc::Rc,
    sync::Arc,
    thread,
};

pub(crate) const NAME: &str = "Альбом";
const KIND: &str = "png";

/// Снимок и что о нём написано.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Snap {
    /// Подпись по-русски: на язык игрока её переводит экран.
    pub words: String,
    pub day: i64,
    /// Номер мира: друг может заглянуть в такой же. В гостях, на звезде и в новом мире его нет.
    pub seed: Option<i64>,
    /// Точки ряд за рядом и сколько их в ряду.
    pub dots: Vec<u32>,
    pub wide: usize,
}

impl Snap {
    /// Строчка в файле: подпись, день и номер мира, каждое со своей строки.
    fn about(&self) -> String {
        let seed = self.seed.map(|seed| seed.to_string()).unwrap_or_default();
        format!("{}\n{}\n{seed}", self.words, self.day)
    }

    fn read(file: &[u8]) -> Option<Self> {
        let (dots, wide, about) = png::read_keepsake(file)?;
        let mut lines = about.lines();
        Some(Self {
            words: lines.next()?.into(),
            day: lines.next()?.parse().ok()?,
            seed: lines.next().and_then(|seed| seed.parse().ok()),
            dots,
            wide,
        })
    }

    /// Файл появляется под своим именем целиком: выключат игру посреди записи — в альбоме не будет половины снимка.
    fn write(&self, path: &Path) -> io::Result<()> {
        let draft = path.with_extension("tmp");
        fs::write(&draft, png::keepsake(&self.dots, self.wide, &self.about()))?;
        fs::rename(draft, path)
    }
}

/// Страница: номер файла и снимок, если его уже смотрели или только что сделали.
struct Page {
    number: u32,
    snap: Option<Arc<Snap>>,
}

/// Без папки снимки живут, пока открыта игра: так альбом видят проверки.
#[derive(Default)]
pub(crate) struct Album {
    folder: Option<PathBuf>,
    pages: Vec<Page>,
    /// Последний снимок, уменьшенный для карточки в меню, и его номер.
    cover: Option<(u32, Arc<Vec<u32>>)>,
}

impl Snap {
    /// Середина снимка такого размера: там котик. Лишнее срезаем с боков или сверху и снизу, остальное уменьшаем.
    pub fn middle(&self, size: (usize, usize)) -> Vec<u32> {
        let tall = self.dots.len() / self.wide.max(1);
        let wide = (tall * size.0 / size.1).min(self.wide);
        let high = (wide * size.1 / size.0).min(tall);
        let (left, top) = ((self.wide - wide) / 2, (tall - high) / 2);
        let rows = self.dots.chunks_exact(self.wide.max(1));
        let rows = rows.skip(top).take(high);
        let part = Self {
            words: String::new(),
            dots: rows
                .flat_map(|row| &row[left..left + wide])
                .copied()
                .collect(),
            wide,
            ..*self
        };
        shrink(&part, size)
    }
}

/// Уменьшить картинку: каждая новая точка — среднее тех, что были на её месте.
fn shrink(snap: &Snap, (wide, tall): (usize, usize)) -> Vec<u32> {
    let (across, down) = (snap.wide, snap.dots.len() / snap.wide.max(1));
    let span = |i: usize, small: usize, big: usize| i * big / small..((i + 1) * big / small);
    let dot = |x: usize, y: usize| {
        let mut sum = [0; 3];
        let mut count = 0;
        for v in span(y, tall, down) {
            for dot in &snap.dots[v * across..][span(x, wide, across)] {
                let [_, rgb @ ..] = dot.to_be_bytes();
                (0..3).for_each(|i| sum[i] += u32::from(rgb[i]));
                count += 1;
            }
        }
        let [r, g, b] = sum.map(|sum| (sum / count.max(1)) as u8);
        u32::from_be_bytes([0xff, r, g, b])
    };
    (0..tall)
        .flat_map(|y| (0..wide).map(move |x| (x, y)))
        .map(|(x, y)| dot(x, y))
        .collect()
}

/// Альбом один, а смотрят в него и мир, и меню.
pub(crate) type Shared = Rc<RefCell<Album>>;

impl Album {
    /// Открыть альбом. Сами снимки пока не читаем: смотрят их по одному.
    pub fn open(folder: PathBuf) -> Self {
        let files = fs::read_dir(&folder).into_iter().flatten().flatten();
        let numbers = files.filter_map(|file| {
            let path = file.path();
            let is_snap = path.extension().is_some_and(|kind| kind == KIND);
            let name = path.file_stem().filter(|_| is_snap)?;
            name.to_str()?.parse().ok()
        });
        let mut numbers: Vec<u32> = numbers.collect();
        numbers.sort_unstable();
        let pages = numbers
            .into_iter()
            .map(|number| Page { number, snap: None });
        Self {
            folder: Some(folder),
            pages: pages.collect(),
            cover: None,
        }
    }

    pub fn count(&self) -> usize {
        self.pages.len()
    }

    /// Нет ли в альбоме ничего, кроме снимков с такими подписями.
    pub fn has_only(&mut self, captions: &[String]) -> bool {
        let count = self.count();
        let is_known = |snap: Arc<Snap>| captions.contains(&snap.words);
        count <= captions.len() && (0..count).all(|page| self.snap(page).is_some_and(is_known))
    }

    /// Есть ли снимок с такой подписью.
    pub fn has(&mut self, caption: &str) -> bool {
        let mut pages = 0..self.count();
        pages.any(|page| self.snap(page).is_some_and(|snap| snap.words == caption))
    }

    /// Снимок на этой странице, от нуля. `None` — файла нет, или он испорчен.
    pub fn snap(&mut self, page: usize) -> Option<Arc<Snap>> {
        let page = self.pages.get_mut(page)?;
        if page.snap.is_none() {
            let path = place(self.folder.as_ref()?, page.number);
            page.snap = Snap::read(&fs::read(path).ok()?).map(Arc::new);
        }
        page.snap.clone()
    }

    /// Последний снимок размером с карточку. Его уменьшают один раз. `None` — альбом пуст, или снимок испорчен.
    pub fn cover(&mut self, size: (usize, usize)) -> Option<Arc<Vec<u32>>> {
        let last = self.pages.last()?.number;
        if let Some((_, cover)) = self.cover.as_ref().filter(|(number, _)| *number == last) {
            return Some(cover.clone());
        }
        let snap = self.snap(self.pages.len() - 1)?;
        let cover = Arc::new(shrink(&snap, size));
        self.cover = Some((last, cover.clone()));
        Some(cover)
    }

    /// Последние снимки, которые подошли, от старых к новым, и номер каждого. Каждый снимок — файл, поэтому дальше `pages`
    /// страниц назад не листаем.
    pub fn latest(
        &mut self,
        count: usize,
        pages: usize,
        fits: impl Fn(&Snap) -> bool,
    ) -> Vec<(u32, Arc<Snap>)> {
        let all = self.count();
        let mut found = Vec::new();
        for page in (all.saturating_sub(pages)..all).rev() {
            if let Some(snap) = self.snap(page).filter(|snap| fits(snap)) {
                found.push((self.pages[page].number, snap));
            }
            if found.len() == count {
                break;
            }
        }
        found.reverse();
        found
    }

    /// Номер последнего снимка. Ноль — альбом пуст.
    pub fn last_number(&self) -> u32 {
        self.pages.last().map_or(0, |page| page.number)
    }

    /// Положить в конец новый снимок.
    pub fn add(&mut self, snap: Snap) {
        let number = self.pages.last().map_or(1, |page| page.number + 1);
        let snap = Arc::new(snap);
        self.pages.push(Page {
            number,
            snap: Some(snap.clone()),
        });
        if let Some(folder) = self.folder.clone() {
            // Не записался — останется до конца игры. Терять из-за картинки саму игру незачем.
            thread::spawn(move || {
                let _ = fs::create_dir_all(&folder);
                let _ = snap.write(&place(&folder, number));
            });
        }
    }
}

fn place(folder: &Path, number: u32) -> PathBuf {
    folder.join(format!("{number:04}.{KIND}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    fn snap(day: i64) -> Snap {
        Snap {
            words: format!("День {day}"),
            day,
            seed: (day % 2 == 1).then_some(31337),
            dots: vec![0xff00_0000 | day as u32; 12 * 5],
            wide: 12,
        }
    }

    /// Дождаться, пока поток допишет все файлы.
    fn wait_for(folder: &Path, count: usize) -> Album {
        for _ in 0..200 {
            let album = Album::open(folder.into());
            if album.count() == count {
                return album;
            }
            thread::sleep(Duration::from_millis(20));
        }
        panic!("снимки не записались");
    }

    /// Карточка — тот же снимок, только маленький: половины остаются на своих местах, а цвет не уходит.
    #[test]
    fn the_cover_is_the_last_picture_made_small() {
        let mut album = Album::default();
        assert_eq!(album.cover((4, 2)), None);
        let mut halves = snap(1);
        for (i, dot) in halves.dots.iter_mut().enumerate() {
            *dot = if i % 12 < 6 { 0xffff_0000 } else { 0xff00_00ff };
        }
        album.add(halves);
        let row = [0xffff_0000, 0xffff_0000, 0xff00_00ff, 0xff00_00ff];
        assert_eq!(*album.cover((4, 2)).unwrap(), [row, row].concat());
        album.add(snap(2));
        assert_eq!(*album.cover((4, 2)).unwrap(), [0xff00_0002; 8]);
    }

    #[test]
    fn the_album_outlives_the_game_and_keeps_its_order() {
        let folder = std::env::temp_dir().join(format!("mur-story-album-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        let mut album = Album::open(folder.join("album"));
        assert_eq!((album.count(), album.snap(0)), (0, None));
        for day in 1..=3 {
            album.add(snap(day));
            assert_eq!(*album.snap(day as usize - 1).unwrap(), snap(day));
        }
        let mut album = wait_for(&folder.join("album"), 3);
        for day in 1..=3 {
            assert_eq!(*album.snap(day as usize - 1).unwrap(), snap(day));
        }
        // Следующий ложится после последнего, и чужой файл рядом ему не мешает.
        fs::write(folder.join("album/заметки.txt"), "x").unwrap();
        fs::write(folder.join("album/0009.png"), "это не картинка").unwrap();
        let mut album = Album::open(folder.join("album"));
        assert_eq!((album.count(), album.snap(3)), (4, None), "испорчен");
        album.add(snap(4));
        let mut album = wait_for(&folder.join("album"), 5);
        assert_eq!(*album.snap(4).unwrap(), snap(4));
        fs::remove_dir_all(&folder).unwrap();
    }
}
