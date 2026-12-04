#!/usr/bin/env python3
import argparse
import fnmatch
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
CORE_DIR = SCRIPT_DIR / "core"
BINARY_NAME = "funkin-optimizer.exe" if os.name == "nt" else "funkin-optimizer"
EXTENSIONS = {".png": "png", ".json": "json", ".xml": "xml"}
ALL_KINDS = ("png", "json", "xml")


def parse_args():
    parser = argparse.ArgumentParser(description="Optimize Funkin' assets and mods with the Rust core.")
    parser.add_argument("--config", type=Path, default=SCRIPT_DIR / "config.json")
    parser.add_argument("--target", action="append", default=[], help="PATH or PATH:kind,kind (png, json, xml)")
    parser.add_argument("--only-targets", action="store_true", help="Ignore the targets from the config file")
    parser.add_argument("--cache", type=Path, default=None)
    parser.add_argument("--no-cache", action="store_true")
    parser.add_argument("--level", type=int, default=None, help="PNG optimization level, 0 to 6")
    parser.add_argument("--threads", type=int, default=0)
    parser.add_argument("--report", type=Path, default=None)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--python-only", action="store_true")
    return parser.parse_args()


def load_config(path):
    if not path.is_file():
        return {}
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def parse_target(text):
    path, separator, suffix = text.rpartition(":")
    selected = [kind.strip() for kind in suffix.split(",") if kind.strip()]
    if separator and selected and all(kind in ALL_KINDS for kind in selected):
        return {"path": path, "kinds": selected}
    return {"path": text, "kinds": list(ALL_KINDS)}


def excluded(relative, patterns):
    return any(fnmatch.fnmatch(relative, pattern) or fnmatch.fnmatch("/" + relative, pattern) for pattern in patterns)


def collect_jobs(targets, patterns):
    jobs = []
    seen = set()
    for target in targets:
        base = (REPO_ROOT / target["path"]).resolve()
        if not base.is_dir():
            print(f"skipping missing target {target['path']}")
            continue
        kinds = set(target.get("kinds", ALL_KINDS))
        for directory, folders, files in os.walk(base):
            folders[:] = [folder for folder in folders if not folder.startswith(".")]
            for name in files:
                if name.startswith("."):
                    continue
                kind = EXTENSIONS.get(Path(name).suffix.lower())
                if kind is None or kind not in kinds:
                    continue
                full = Path(directory) / name
                relative = full.relative_to(REPO_ROOT).as_posix()
                if relative in seen or excluded(relative, patterns):
                    continue
                seen.add(relative)
                jobs.append({"path": relative, "kind": kind})
    jobs.sort(key=lambda job: job["path"])
    return jobs


def binary_candidates():
    override = os.environ.get("FUNKIN_OPTIMIZER_BIN")
    if override:
        yield Path(override)
    target_dir = os.environ.get("CARGO_TARGET_DIR")
    if target_dir:
        yield Path(target_dir) / "release" / BINARY_NAME
    yield CORE_DIR / "target" / "release" / BINARY_NAME


def find_binary(allow_build):
    for candidate in binary_candidates():
        if candidate.is_file():
            return candidate
    if not allow_build or shutil.which("cargo") is None:
        return None
    print("building the Rust optimizer core...")
    result = subprocess.run(["cargo", "build", "--release", "--locked", "--manifest-path", str(CORE_DIR / "Cargo.toml")])
    if result.returncode != 0:
        print("cargo build failed, using the Python engine")
        return None
    for candidate in binary_candidates():
        if candidate.is_file():
            return candidate
    return None


def run_rust(binary, jobs, settings, cache, threads):
    with tempfile.TemporaryDirectory(prefix="funkin-optimizer-") as temp:
        job_path = Path(temp) / "jobs.json"
        report_path = Path(temp) / "report.json"
        job_path.write_text(json.dumps({"root": str(REPO_ROOT), "settings": settings, "jobs": jobs}), encoding="utf-8")
        command = [str(binary), "--jobs", str(job_path), "--report", str(report_path), "--threads", str(threads)]
        if cache is not None:
            command += ["--cache", str(cache)]
        result = subprocess.run(command)
        if not report_path.is_file():
            raise SystemExit(f"optimizer core exited with code {result.returncode} and no report")
        return json.loads(report_path.read_text(encoding="utf-8")), result.returncode


def strip_bom(data):
    return data[3:] if data.startswith(b"\xef\xbb\xbf") else data


def minify_json(data):
    text = strip_bom(data).decode("utf-8")
    value = json.loads(text)
    output = json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    if json.loads(output.decode("utf-8")) != value:
        raise ValueError("round trip mismatch")
    return output


def minify_xml(data):
    source = strip_bom(data)
    if b"<![CDATA[" in source or b"xml:space" in source:
        return None
    output = bytearray()
    index = 0
    in_tag = False
    quote = 0
    length = len(source)
    while index < length:
        byte = source[index]
        if in_tag:
            output.append(byte)
            if quote:
                if byte == quote:
                    quote = 0
            elif byte in (0x22, 0x27):
                quote = byte
            elif byte == 0x3E:
                in_tag = False
            index += 1
            continue
        if source.startswith(b"<!--", index):
            end = source.find(b"-->", index + 4)
            if end < 0:
                raise ValueError("unterminated xml comment")
            index = end + 3
            continue
        if byte == 0x3C:
            in_tag = True
            output.append(byte)
            index += 1
            continue
        if chr(byte).isspace():
            start = index
            while index < length and chr(source[index]).isspace():
                index += 1
            previous = output[-1] if output else None
            following = source[index] if index < length else None
            if not ((previous is None or previous == 0x3E) and (following is None or following == 0x3C)):
                output.extend(source[start:index])
            continue
        output.append(byte)
        index += 1
    if in_tag:
        raise ValueError("unterminated xml tag")
    return bytes(output)


def run_python(jobs, settings):
    started = time.time()
    files = []
    totals = {"files": 0, "optimized": 0, "cached": 0, "unchanged": 0, "skipped": 0, "failed": 0, "before": 0, "after": 0}
    for job in jobs:
        full = REPO_ROOT / job["path"]
        entry = {"path": job["path"], "kind": job["kind"]}
        try:
            data = full.read_bytes()
        except OSError as error:
            entry.update(status="failed", before=0, after=0, error=str(error))
            files.append(entry)
            continue
        before = len(data)
        try:
            if job["kind"] == "json":
                output = minify_json(data)
            elif job["kind"] == "xml":
                output = minify_xml(data)
            else:
                output = None
                entry["error"] = "png needs the Rust core"
        except (ValueError, UnicodeDecodeError) as error:
            output = None
            entry["error"] = str(error)
        if output is not None and len(output) < before:
            if settings["write"]:
                temp = full.with_name(full.name + ".fopt-tmp")
                temp.write_bytes(output)
                os.replace(temp, full)
            entry.update(status="optimized", before=before, after=len(output))
        else:
            entry.update(status="skipped" if "error" in entry else "unchanged", before=before, after=before)
        files.append(entry)
    for entry in files:
        totals["files"] += 1
        totals[entry["status"]] += 1
        totals["before"] += entry["before"]
        totals["after"] += entry["after"]
    report = {"engine": "python", "elapsed_ms": int((time.time() - started) * 1000), "threads": 1, "totals": totals, "files": files}
    return report, 1 if totals["failed"] else 0


def human(size):
    value = float(size)
    for unit in ("B", "KB", "MB", "GB"):
        if abs(value) < 1024 or unit == "GB":
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.2f} {unit}"
        value /= 1024
    return f"{value:.2f} GB"


def summarize(report, dry_run):
    totals = report["totals"]
    saved = totals["before"] - totals["after"]
    percent = (saved / totals["before"] * 100) if totals["before"] else 0.0
    per_kind = {}
    for entry in report["files"]:
        bucket = per_kind.setdefault(entry["kind"], {"files": 0, "before": 0, "after": 0})
        bucket["files"] += 1
        bucket["before"] += entry["before"]
        bucket["after"] += entry["after"]
    mode = "dry run" if dry_run else "written"
    lines = [
        f"engine: {report['engine']} ({report['threads']} threads, {report['elapsed_ms'] / 1000:.2f}s, {mode})",
        f"files: {totals['files']}  optimized: {totals['optimized']}  cached: {totals['cached']}  unchanged: {totals['unchanged']}  skipped: {totals['skipped']}  failed: {totals['failed']}",
        f"size: {human(totals['before'])} -> {human(totals['after'])}  saved {human(saved)} ({percent:.1f}%)",
    ]
    for kind, bucket in sorted(per_kind.items()):
        lines.append(f"  {kind}: {bucket['files']} files, {human(bucket['before'])} -> {human(bucket['after'])}")
    for entry in report["files"]:
        if entry["status"] == "failed":
            lines.append(f"  failed: {entry['path']}: {entry.get('error', '')}")
    print("\n".join(lines))

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        rows = "\n".join(
            f"| {kind} | {bucket['files']} | {human(bucket['before'])} | {human(bucket['after'])} |"
            for kind, bucket in sorted(per_kind.items())
        )
        markdown = (
            "### Asset optimizer\n\n"
            f"`{report['engine']}` · {report['elapsed_ms'] / 1000:.2f}s · "
            f"{totals['optimized']} optimized · {totals['cached']} from cache · saved **{human(saved)}** ({percent:.1f}%)\n\n"
            "| Kind | Files | Before | After |\n| --- | --- | --- | --- |\n"
            f"{rows}\n"
        )
        with open(summary_path, "a", encoding="utf-8") as handle:
            handle.write(markdown)


def main():
    args = parse_args()
    config = load_config(args.config)

    targets = [] if args.only_targets else list(config.get("targets", []))
    targets += [parse_target(text) for text in args.target]
    if not targets:
        print("no targets to optimize")
        return 0

    patterns = list(config.get("exclude", []))
    jobs = collect_jobs(targets, patterns)
    if not jobs:
        print("nothing to optimize")
        return 0

    level = args.level if args.level is not None else int(config.get("png_level", 2))
    settings = {
        "png_level": max(0, min(6, level)),
        "png_strip": bool(config.get("png_strip", True)),
        "write": not args.dry_run,
    }

    cache = None
    if not args.no_cache:
        cache = args.cache or Path(os.environ.get("FUNKIN_OPTIMIZER_CACHE", "") or (REPO_ROOT / config.get("cache", ".cache/funkin-optimizer")))
        cache = cache.resolve()

    binary = None if args.python_only else find_binary(not args.no_build)
    print(f"optimizing {len(jobs)} files from {', '.join(target['path'] for target in targets)}")
    if binary is not None:
        report, code = run_rust(binary, jobs, settings, cache, args.threads)
    else:
        report, code = run_python(jobs, settings)

    summarize(report, args.dry_run)

    if args.report is not None:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2), encoding="utf-8")

    return code


if __name__ == "__main__":
    sys.exit(main())
