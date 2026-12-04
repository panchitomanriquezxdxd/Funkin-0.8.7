mod cache;
mod minify;
mod png;

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use clap::Parser;
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use cache::Cache;

pub const ENGINE_VERSION: &str = concat!("funkin-optimizer-", env!("CARGO_PKG_VERSION"));

#[derive(Parser)]
#[command(name = "funkin-optimizer", version, about = "Parallel asset optimizer for Funkin' mobile builds")]
struct Cli {
    #[arg(long)]
    jobs: PathBuf,

    #[arg(long)]
    report: Option<PathBuf>,

    #[arg(long)]
    cache: Option<PathBuf>,

    #[arg(long, default_value_t = 0)]
    threads: usize,
}

#[derive(Deserialize, Clone)]
pub struct Settings {
    #[serde(default = "default_level")]
    pub png_level: u8,
    #[serde(default = "default_true")]
    pub png_strip: bool,
    #[serde(default)]
    pub write: bool,
}

fn default_level() -> u8 {
    2
}

fn default_true() -> bool {
    true
}

#[derive(Deserialize)]
struct JobFile {
    root: PathBuf,
    settings: Settings,
    jobs: Vec<Job>,
}

#[derive(Deserialize, Clone, Copy, PartialEq, Eq, Serialize, Debug)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Png,
    Json,
    Xml,
}

impl Kind {
    pub fn tag(self) -> &'static str {
        match self {
            Kind::Png => "png",
            Kind::Json => "json",
            Kind::Xml => "xml",
        }
    }
}

#[derive(Deserialize)]
struct Job {
    path: String,
    kind: Kind,
}

#[derive(Serialize, Clone, Copy, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
enum Status {
    Optimized,
    Cached,
    Unchanged,
    Skipped,
    Failed,
}

#[derive(Serialize)]
struct FileResult {
    path: String,
    kind: Kind,
    status: Status,
    before: u64,
    after: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

#[derive(Serialize, Default)]
struct Totals {
    files: usize,
    optimized: usize,
    cached: usize,
    unchanged: usize,
    skipped: usize,
    failed: usize,
    before: u64,
    after: u64,
}

#[derive(Serialize)]
struct Report {
    engine: &'static str,
    elapsed_ms: u128,
    threads: usize,
    totals: Totals,
    files: Vec<FileResult>,
}

fn process(root: &Path, job: &Job, settings: &Settings, cache: Option<&Cache>) -> FileResult {
    let full = root.join(&job.path);
    let input = match fs::read(&full) {
        Ok(bytes) => bytes,
        Err(err) => {
            return FileResult {
                path: job.path.clone(),
                kind: job.kind,
                status: Status::Failed,
                before: 0,
                after: 0,
                error: Some(err.to_string()),
            }
        }
    };

    let before = input.len() as u64;
    let key = cache::key(job.kind, settings, &input);

    let (output, mut status) = match cache.and_then(|c| c.get(&key)) {
        Some(cached) => (cached, Status::Cached),
        None => {
            let result = match job.kind {
                Kind::Png => png::optimize(&input, settings),
                Kind::Json => minify::json(&input),
                Kind::Xml => minify::xml(&input),
            };

            match result {
                Ok(Some(bytes)) if bytes.len() < input.len() => (bytes, Status::Optimized),
                Ok(_) => (input.clone(), Status::Unchanged),
                Err(err) => {
                    return FileResult {
                        path: job.path.clone(),
                        kind: job.kind,
                        status: Status::Skipped,
                        before,
                        after: before,
                        error: Some(err),
                    }
                }
            }
        }
    };

    if status != Status::Cached {
        if let Some(c) = cache {
            c.put(&key, &output);
        }
    }

    if status == Status::Cached && output.len() >= input.len() {
        status = Status::Unchanged;
    }

    let after = output.len() as u64;

    if settings.write && after < before {
        if let Err(err) = write_atomic(&full, &output) {
            return FileResult {
                path: job.path.clone(),
                kind: job.kind,
                status: Status::Failed,
                before,
                after: before,
                error: Some(err.to_string()),
            };
        }
    }

    FileResult {
        path: job.path.clone(),
        kind: job.kind,
        status,
        before,
        after: if after < before { after } else { before },
        error: None,
    }
}

fn write_atomic(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let mut temp = path.as_os_str().to_owned();
    temp.push(".fopt-tmp");
    let temp = PathBuf::from(temp);
    fs::write(&temp, bytes)?;
    fs::rename(&temp, path)
}

fn main() {
    let cli = Cli::parse();

    if cli.threads > 0 {
        rayon::ThreadPoolBuilder::new()
            .num_threads(cli.threads)
            .build_global()
            .ok();
    }

    let raw = fs::read(&cli.jobs).unwrap_or_else(|err| {
        eprintln!("cannot read job file {}: {}", cli.jobs.display(), err);
        std::process::exit(2);
    });

    let job_file: JobFile = serde_json::from_slice(&raw).unwrap_or_else(|err| {
        eprintln!("invalid job file: {}", err);
        std::process::exit(2);
    });

    let cache = cli.cache.as_ref().map(|dir| Cache::new(dir.clone()));
    let started = Instant::now();
    let done = AtomicUsize::new(0);
    let total = job_file.jobs.len();
    let step = (total / 20).max(1);

    let files: Vec<FileResult> = job_file
        .jobs
        .par_iter()
        .map(|job| {
            let result = process(&job_file.root, job, &job_file.settings, cache.as_ref());
            let finished = done.fetch_add(1, Ordering::Relaxed) + 1;
            if finished % step == 0 || finished == total {
                eprintln!("[{}/{}] {}", finished, total, job.path);
            }
            result
        })
        .collect();

    let mut totals = Totals::default();
    for file in &files {
        totals.files += 1;
        totals.before += file.before;
        totals.after += file.after;
        match file.status {
            Status::Optimized => totals.optimized += 1,
            Status::Cached => totals.cached += 1,
            Status::Unchanged => totals.unchanged += 1,
            Status::Skipped => totals.skipped += 1,
            Status::Failed => totals.failed += 1,
        }
    }

    let failed = totals.failed;
    let report = Report {
        engine: ENGINE_VERSION,
        elapsed_ms: started.elapsed().as_millis(),
        threads: rayon::current_num_threads(),
        totals,
        files,
    };

    let encoded = serde_json::to_vec(&report).expect("report serialization");
    match &cli.report {
        Some(path) => fs::write(path, encoded).unwrap_or_else(|err| {
            eprintln!("cannot write report {}: {}", path.display(), err);
            std::process::exit(2);
        }),
        None => println!("{}", String::from_utf8_lossy(&encoded)),
    }

    if failed > 0 {
        std::process::exit(1);
    }
}
