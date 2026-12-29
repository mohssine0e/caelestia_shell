"""Read local process counters only while the Performance tab is open."""

import json
import os
from pathlib import Path
import sys
import time

TICKS = os.sysconf("SC_CLK_TCK")
PAGE_KIB = os.sysconf("SC_PAGE_SIZE") // 1024
SCRIPTS = Path(__file__).resolve().parent
HELPERS = {
    "Lyrics": {"rich_lyrics.py", "lyrics_translate.py", "lrclib_lyrics.py", "lyrics_cache.py", "lyrics_metadata.py"},
    "Assistant": {"assistant_api.py", "assistant_tts.py", "memory_engine.py"},
    "Notes": {"notes_files.py", "notes_voice.sh"},
    "Voice": {"voice_type.sh", "voice_transcribe.py"},
    "Prayer": {"prayer_times.py"},
    "Calendar": {"calendar_event.py", "calendar_edit.py"},
}


def counters(path):
    # comm may contain whitespace and closing parentheses. Fields start at 3.
    name, fields = (path / "stat").read_bytes().rsplit(b")", 1)
    fields = fields.split()
    return name.partition(b"(")[2], int(fields[19]), int(fields[11]) + int(fields[12]), int(fields[21]) * PAGE_KIB


def helper_name(path):
    # Only inspect the executable and script position, never publish arguments.
    with (path / "cmdline").open("rb") as cmd:
        args = cmd.read(1024).split(b"\0")
    exe = os.path.basename(args[0])
    if exe == b"cava":
        return "Visualizer"
    if not (exe.startswith(b"python") or exe in (b"bash", b"sh")):
        return None
    for arg in args[1:]:
        if arg in (b"-u", b"-B"):
            continue
        script = Path(os.fsdecode(arg))
        if script.parent == SCRIPTS:
            return next((name for name, files in HELPERS.items() if script.name in files), None)
        break
    return None


class Monitor:
    def __init__(self, pid, proc=Path("/proc")):
        self.shell = proc / str(pid)
        self.previous = {}
        self.last = None

    def sample(self, now):
        current = {}
        elapsed = now - self.last if self.last is not None else 0

        def cpu(path, start, ticks):
            key = (path, start)
            current[key] = ticks
            delta = max(0, ticks - self.previous.get(key, ticks))
            return delta * 100 / (TICKS * elapsed) if elapsed > 0 else 0

        _, start, ticks, rss = counters(self.shell)
        total = cpu(self.shell, start, ticks)
        threads = list((self.shell / "task").iterdir())
        children = set()
        lanes = dict(ui=0, render=0, workers=0)
        for thread in threads:
            try:
                name, start, ticks, _ = counters(thread)
                if thread.name == self.shell.name:
                    lane = "ui"
                elif name.startswith((b"QSGRender", b"qs:gdrv", b"qs:sh", b"qs:traceq")):
                    lane = "render"
                else:
                    lane = "workers"
                lanes[lane] += cpu(thread, start, ticks)
                children.update((thread / "children").read_text().split())
            except (OSError, ValueError, IndexError):
                continue  # Thread exited between reads.

        helpers = {}
        for pid in children - {str(os.getpid())}:
            path = self.shell.parent / pid
            try:
                name = helper_name(path)
                if name:
                    _, start, ticks, memory = counters(path)
                    group = helpers.setdefault(name, dict(name=name, cpu=0, kib=0))
                    group["cpu"] += cpu(path, start, ticks)
                    group["kib"] += memory
            except (OSError, ValueError, IndexError):
                continue
        self.previous, self.last = current, now
        return dict(cpu=total if elapsed else None, kib=rss, threads=len(threads),
                    lanes=lanes, helpers=sorted(helpers.values(), key=lambda h: -h["kib"]))


if __name__ == "__main__":
    monitor = Monitor(int(sys.argv[1]))
    try:
        while True:
            print(json.dumps(monitor.sample(time.monotonic())), flush=True)
            time.sleep(2)
    except (FileNotFoundError, BrokenPipeError):
        pass
