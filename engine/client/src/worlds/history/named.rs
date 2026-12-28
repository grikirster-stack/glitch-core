//! «Сохранить как…». Подтверждение относится к конкретной версии занятого слота.
use super::{checked, directory, invalid, records};
use crate::worlds::{self, MapFile};
use std::{
    fs::{self, File, Metadata},
    io,
    path::{Path, PathBuf},
};

#[derive(Debug)]
pub(crate) struct Named {
    title: String,
    path: PathBuf,
    from: Option<PathBuf>,
    previous: Option<MapFile>,
    detached: bool,
}

impl Named {
    pub(crate) fn reserved(title: &str) -> bool {
        worlds::workshop::reserved(&worlds::title_slot(title))
    }

    pub(crate) fn pick(own: &Path, title: &str, source: Option<&MapFile>) -> io::Result<Self> {
        if Self::reserved(title) {
            return Err(invalid());
        }
        let _guard = worlds::lock(own)?;
        let mut path = own.join(format!("{}.{}", worlds::title_slot(title), worlds::OWN));
        let history = directory(own, &path)?;
        let from = source.map(|file| file.path().to_owned());
        let mut previous = None;
        if let Some(info) = checked(&path, Metadata::is_file)? {
            // На диске без учёта регистра другое написание может вести в тот же слот.
            if let Some(src) = from.as_deref() {
                directory(own, src)?;
                if src != path && src.canonicalize()? == path.canonicalize()? {
                    path = src.to_owned();
                }
            }
            if from.as_ref() != Some(&path) {
                if info.len() > 64 * 1024 * 1024 {
                    return Err(invalid());
                }
                let old = MapFile::new(&path, fs::read(&path)?);
                if !old.unchanged(&path) {
                    return Err(invalid());
                }
                previous = Some(old);
            }
        } else if checked(&history, Metadata::is_dir)?.is_some() {
            // Слот без мира, но с чужой историей, несвободен.
            return Err(invalid());
        }
        // Второе окно восстановило или убрало исходник. Свою игру
        // можно записать отдельно, но уже без истории другого окна.
        let detached = if let Some(src) =
            source.filter(|_| previous.is_none() && from.as_ref() != Some(&path))
        {
            directory(own, src.path())?;
            !src.unchanged(src.path())
        } else {
            false
        };
        Ok(Self {
            title: title.to_owned(),
            detached,
            path,
            from,
            previous,
        })
    }

    pub(crate) fn title(&self) -> &str {
        &self.title
    }

    pub(crate) fn occupied(&self) -> bool {
        self.previous.is_some()
    }

    fn verify(&self, own: &Path, source: Option<&MapFile>) -> io::Result<PathBuf> {
        if self.from.as_deref() != source.map(MapFile::path) {
            return Err(invalid());
        }
        if let Some(file) = source {
            directory(own, file.path())?;
            if !self.detached && !file.unchanged(file.path()) {
                return Err(invalid());
            }
        }
        let history = directory(own, &self.path)?;
        if let Some(old) = &self.previous {
            if !old.unchanged(&self.path) {
                return Err(invalid());
            }
        } else if self.from.as_ref() != Some(&self.path)
            && (checked(&self.path, Metadata::is_file)?.is_some()
                || checked(&history, Metadata::is_dir)?.is_some())
        {
            return Err(invalid());
        }
        Ok(history)
    }

    pub(crate) fn prepare<'a>(
        &'a self,
        own: &'a Path,
        source: Option<&'a MapFile>,
    ) -> io::Result<Prepared<'a>> {
        let guard = worlds::lock(own)?;
        let history = self.verify(own, source)?;
        let stage = if self.from.as_ref() == Some(&self.path) {
            None
        } else {
            let mut work = Stage::new(own)?;
            if self.occupied() {
                let name = self.path.file_name().ok_or_else(invalid)?;
                work.copy(&self.path, &work.dir.join(name))?;
                if checked(&history, Metadata::is_dir)?.is_some() {
                    records(&history)?;
                    fs::create_dir(work.dir.join("history"))?;
                }
            }
            if let Some(src) = self.from.as_ref().filter(|_| !self.detached) {
                work.copy_history(&directory(own, src)?)?;
            }
            Some(work)
        };
        Ok(Prepared {
            named: self,
            own,
            source,
            stage,
            guard,
        })
    }
}

/// Старую карту копируем заранее. До последнего переименования её файл
/// остаётся на месте, даже если на запись нового мира не хватит места.
struct Stage {
    dir: PathBuf,
    files: Vec<PathBuf>,
}

impl Stage {
    fn new(own: &Path) -> io::Result<Self> {
        let time = worlds::unix_now();
        for n in 1..=99 {
            let dir = own.join(format!("save-as-{time}-{n}"));
            match fs::create_dir(&dir) {
                Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
                Err(e) => return Err(e),
                Ok(()) => return Ok(Self { dir, files: vec![] }),
            }
        }
        Err(invalid())
    }

    fn copy(&mut self, src: &Path, dst: &Path) -> io::Result<()> {
        let info = checked(src, Metadata::is_file)?.ok_or_else(invalid)?;
        let mut input = File::open(src)?;
        let mut out = File::create_new(dst)?;
        self.files.push(dst.to_owned());
        if io::copy(&mut input, &mut out)? != info.len() {
            return Err(invalid());
        }
        out.set_modified(info.modified()?)?;
        out.sync_all()
    }

    fn copy_history(&mut self, dir: &Path) -> io::Result<()> {
        if checked(dir, Metadata::is_dir)?.is_none() {
            return Ok(());
        }
        let new = self.dir.join("new");
        for (i, item) in records(dir)?.into_iter().enumerate() {
            if i == 0 {
                fs::create_dir(&new)?;
            }
            let name = item.path.file_name().ok_or_else(invalid)?;
            self.copy(&item.path, &new.join(name))?;
        }
        Ok(())
    }

    fn check(&self) -> io::Result<()> {
        checked(&self.dir, Metadata::is_dir)?.ok_or_else(invalid)?;
        checked(&self.dir.join("history"), Metadata::is_dir)?;
        checked(&self.dir.join("new"), Metadata::is_dir)?;
        for path in &self.files {
            checked(path, Metadata::is_file)?.ok_or_else(invalid)?;
        }
        Ok(())
    }
}

impl Drop for Stage {
    fn drop(&mut self) {
        // Удаляем только свои временные файлы. Непустой архив остаётся.
        if self.check().is_err() {
            return;
        }
        for file in &self.files {
            let _ = fs::remove_file(file);
        }
        let _ = fs::remove_dir(self.dir.join("new"));
        let _ = fs::remove_dir(self.dir.join("history"));
        let _ = fs::remove_dir(&self.dir);
    }
}

/// Пока игра сверяет кошелёк и собирает мир, другие окна не меняют слоты.
pub(crate) struct Prepared<'a> {
    named: &'a Named,
    own: &'a Path,
    source: Option<&'a MapFile>,
    stage: Option<Stage>,
    guard: File,
}

fn move_dir(from: &Path, to: &Path) -> io::Result<()> {
    if checked(from, Metadata::is_dir)?.is_none() || checked(to, Metadata::is_dir)?.is_some() {
        return Err(invalid());
    }
    fs::rename(from, to)
}

impl Prepared<'_> {
    pub(crate) fn replace(self, bytes: Vec<u8>) -> io::Result<MapFile> {
        let path = &self.named.path;
        let Some(mut work) = self.stage else {
            self.named.verify(self.own, self.source)?;
            return worlds::Update {
                path,
                _guard: self.guard,
            }
            .replace(bytes);
        };
        work.check()?;
        let temp = work.dir.join("world.tmp");
        worlds::create(&temp, &bytes)?;
        work.files.push(temp.clone());
        let history = self.named.verify(self.own, self.source)?;
        let old = work
            .dir
            .join("history")
            .join(path.file_name().ok_or_else(invalid)?);
        let new = work.dir.join("new");
        let archived = checked(&history, Metadata::is_dir)?.is_some();
        let install = checked(&new, Metadata::is_dir)?.is_some();
        if archived {
            move_dir(&history, &old)?;
        }
        let mut installed = false;
        let write = (|| {
            if install {
                move_dir(&new, &history)?;
                installed = true;
            }
            // Если слот заняли вне игры, не трогаем появившийся файл или ссылку.
            if let Some(old) = &self.named.previous {
                if !old.unchanged(path) {
                    return Err(invalid());
                }
            } else if checked(path, Metadata::is_file)?.is_some() {
                return Err(invalid());
            }
            fs::rename(&temp, path)
        })();
        if let Err(error) = write {
            if installed && move_dir(&history, &new).is_err()
                || archived && move_dir(&old, &history).is_err()
            {
                work.files.clear();
                return Err(io::Error::other("Прежняя запись в отдельной папке"));
            }
            return Err(error);
        }
        work.files.clear();
        Ok(MapFile::new(path, bytes))
    }
}
