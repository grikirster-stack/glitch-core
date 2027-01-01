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
        }
    }

    pub fn count(&self) -> usize {
        self.pages.len()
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
