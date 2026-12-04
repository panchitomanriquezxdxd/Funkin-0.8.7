use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use crate::{Kind, Settings, ENGINE_VERSION};

static COUNTER: AtomicU64 = AtomicU64::new(0);

pub struct Cache {
    dir: PathBuf,
}

pub fn key(kind: Kind, settings: &Settings, input: &[u8]) -> String {
    let mut hasher = blake3::Hasher::new();
    hasher.update(ENGINE_VERSION.as_bytes());
    hasher.update(kind.tag().as_bytes());
    if kind == Kind::Png {
        hasher.update(&[settings.png_level, settings.png_strip as u8]);
    }
    hasher.update(input);
    hasher.finalize().to_hex().to_string()
}

impl Cache {
    pub fn new(dir: PathBuf) -> Self {
        fs::create_dir_all(&dir).ok();
        Cache { dir }
    }

    fn path(&self, key: &str) -> PathBuf {
        self.dir.join(&key[0..2]).join(key)
    }

    pub fn get(&self, key: &str) -> Option<Vec<u8>> {
        fs::read(self.path(key)).ok()
    }

    pub fn put(&self, key: &str, bytes: &[u8]) {
        let target = self.path(key);
        if target.exists() {
            return;
        }
        if let Some(parent) = target.parent() {
            if fs::create_dir_all(parent).is_err() {
                return;
            }
        }
        let id = COUNTER.fetch_add(1, Ordering::Relaxed);
        let temp = target.with_extension(format!("tmp{}-{}", std::process::id(), id));
        if fs::write(&temp, bytes).is_ok() && fs::rename(&temp, &target).is_err() {
            fs::remove_file(&temp).ok();
        }
    }
}
