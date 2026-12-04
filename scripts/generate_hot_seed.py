#!/usr/bin/env python3
"""
Generate a lightweight, verified hot-songs chorus seed JSON from Netease official charts
and LRCLIB fallback for iconic tracks without Netease copyright.
"""

import json
import re
import time
import urllib.parse
import urllib.request
from pathlib import Path

HEADERS_NCM = {
    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
    "Referer": "https://music.163.com/",
}
HEADERS_LRC = {"User-Agent": "AppleMusicChorus/1.1"}

# Official Netease Charts:
# 3778678: 热歌榜 (Hot Songs), 2809513713: 欧美热歌榜 (Western Hot),
# 3779629: 新歌榜 (New Songs), 5059644681: 日语榜 (J-Pop), 745956260: 韩语榜 (K-Pop)
CHARTS = [
    (3778678, "热歌榜", 200),
    (2809513713, "欧美热歌榜", 100),
    (5059644681, "日语榜", 60),
    (745956260, "韩语榜", 60),
]

# Classic high-frequency tracks whose original studio versions may not be on Netease (e.g. Jay Chou)
LRCLIB_CLASSICS = [
    ("晴天", "周杰伦", 269),
    ("七里香", "周杰伦", 299),
    ("稻香", "周杰伦", 223),
    ("夜曲", "周杰伦", 226),
    ("告白气球", "周杰伦", 215),
    ("青花瓷", "周杰伦", 239),
    ("一路向北", "周杰伦", 295),
    ("搁浅", "周杰伦", 240),
    ("简单爱", "周杰伦", 270),
    ("以父之名", "周杰伦", 342),
    ("花海", "周杰伦", 264),
    ("反方向的钟", "周杰伦", 258),
    ("不能说的秘密", "周杰伦", 296),
    ("说好不哭", "周杰伦", 222),
    ("兰亭序", "周杰伦", 253),
]

UNWANTED_RE = re.compile(
    r"(live|现场|演唱会|remix|dj|伴奏|纯音乐|翻唱|cover|原唱|mv版|sped up|slowed)",
    re.IGNORECASE,
)


def fetch_json(url: str, headers: dict, timeout: int = 10):
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8", errors="replace"))


def collect_netease_entries():
    songs_by_id = {}
    for pid, label, limit in CHARTS:
        try:
            d = fetch_json(
                f"https://music.163.com/api/v6/playlist/detail?id={pid}&n={limit}",
                HEADERS_NCM,
            )
            tracks = d.get("playlist", {}).get("tracks", [])
            print(f"[NCM] {label}: fetched {len(tracks)} tracks")
            for t in tracks[:limit]:
                sid = t.get("id")
                name = (t.get("name") or "").strip()
                ars = [a.get("name", "").strip() for a in t.get("ar", []) if a.get("name")]
                dt = t.get("dt", 0) / 1000.0
                if not sid or not name or not ars or dt < 60 or dt > 600:
                    continue
                if UNWANTED_RE.search(name):
                    continue
                if sid not in songs_by_id:
                    songs_by_id[sid] = (name, ", ".join(ars), round(dt, 1))
        except Exception as e:
            print(f"[NCM] {label} failed: {e}")

    all_ids = list(songs_by_id.keys())
    chorus_map = {}
    batch_size = 50
    for i in range(0, len(all_ids), batch_size):
        batch = all_ids[i : i + batch_size]
        ids_param = urllib.parse.quote(json.dumps(batch, separators=(",", ":")))
        try:
            cd = fetch_json(
                f"https://music.163.com/api/song/chorus?ids={ids_param}",
                HEADERS_NCM,
            )
            for item in cd.get("chorus") or cd.get("data") or []:
                sid = item.get("id")
                st = item.get("startTime", 0) / 1000.0
                et = item.get("endTime", 0) / 1000.0
                if sid in songs_by_id:
                    _, _, dur = songs_by_id[sid]
                    span = et - st
                    if 0 <= st < dur - 8 and et <= dur + 2 and 12 <= span <= 105:
                        chorus_map[sid] = (round(st, 2), round(min(et, dur - 0.5), 2))
        except Exception as e:
            print(f"[NCM] batch chorus err: {e}")
        time.sleep(0.15)

    entries = []
    seen_meta = set()
    for sid, (st, et) in chorus_map.items():
        name, artist, dur = songs_by_id[sid]
        sig = (name.lower(), artist.lower(), int(round(dur / 2.0)))
        if sig in seen_meta:
            continue
        seen_meta.add(sig)
        entries.append([name, artist, dur, st, et, "n"])

    print(f"[NCM] verified chorus entries: {len(entries)}")
    return entries


def detect_lrc_chorus(synced: str, duration: float):
    ts_re = re.compile(r"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]")
    raw = []
    for line in synced.splitlines():
        line = line.strip()
        matches = list(ts_re.finditer(line))
        if not matches:
            continue
        text = line[matches[-1].end() :].strip()
        for m in matches:
            mins = int(m.group(1))
            secs = int(m.group(2))
            frac = 0.0
            if m.group(3):
                frac = int(m.group(3)) / (10 ** len(m.group(3)))
            t = mins * 60 + secs + frac
            if t <= duration + 2:
                raw.append((t, text))
    raw.sort(key=lambda x: x[0])
    if len(raw) < 6:
        return None
    lines = []
    for idx, (t, txt) in enumerate(raw):
        nxt = min(raw[idx + 1][0], t + 10.0) if idx + 1 < len(raw) else min(duration, t + 5.0)
        norm = re.sub(r"[\W_]+", "", txt.lower())
        if not txt or not norm or t < min(15.0, duration * 0.1):
            continue
        lines.append((t, max(t + 1.0, nxt), norm))
    n = len(lines)
    if n < 6:
        return None

    def match(a, b):
        if len(a) < 4 or len(b) < 4:
            return False
        if a == b:
            return True
        ba = {a[k : k + 2] for k in range(len(a) - 1)}
        bb = {b[k : k + 2] for k in range(len(b) - 1)}
        return (2 * len(ba & bb) / (len(ba) + len(bb))) >= 0.72 if (ba and bb) else False

    best = None
    for i in range(max(0, n - 3)):
        for j in range(i + 3, n):
            if lines[j][0] - lines[i][0] < 16.0 or not match(lines[i][2], lines[j][2]):
                continue
            if i > 0 and j > 0 and match(lines[i - 1][2], lines[j - 1][2]):
                continue
            off = 0
            matched = 0
            last_m = 0
            miss = 0
            while i + off < j and j + off < n:
                if match(lines[i + off][2], lines[j + off][2]):
                    matched += 1
                    last_m = off
                    miss = 0
                else:
                    miss += 1
                    if miss > 1:
                        break
                off += 1
            if matched < 3:
                continue
            si, ei = i, i + last_m
            if lines[ei][1] - lines[si][0] > 60.0 and ei - si >= 4:
                best_gap, split_k = 0.0, None
                for k in range(si + 1, ei - 1):
                    gap = lines[k + 1][0] - lines[k][0]
                    tail = lines[ei][1] - lines[k + 1][0]
                    if gap >= 4.5 and 22.0 <= tail <= 64.0 and ei - k >= 3 and gap > best_gap:
                        best_gap, split_k = gap, k + 1
                if split_k is not None:
                    si = split_k
                else:
                    while ei > si + 2 and lines[ei][1] - lines[si][0] > 58.0:
                        ei -= 1
            st, et = lines[si][0], min(lines[ei][1], duration - 0.5)
            span = et - st
            if not (14.0 <= span <= duration * 0.65):
                continue
            ratio = st / duration
            score = min(ei - si + 1, 12) * 1.4 + (5.0 if 22 <= span <= 58 else 2.0) + (4.5 if 0.16 <= ratio <= 0.56 else 1.0)
            if best is None or score > best[0]:
                best = (score, round(st, 2), round(et, 2))
    return (best[1], best[2]) if best else None


def collect_lrclib_classics():
    entries = []
    for name, artist, dur in LRCLIB_CLASSICS:
        try:
            qs = urllib.parse.urlencode({"track_name": name, "artist_name": artist, "duration": dur})
            d = fetch_json(f"https://lrclib.net/api/get?{qs}", HEADERS_LRC, timeout=8)
            synced = d.get("syncedLyrics") or ""
            actual_dur = float(d.get("duration") or dur)
            res = detect_lrc_chorus(synced, actual_dur)
            if res:
                entries.append([name, artist, round(actual_dur, 1), res[0], res[1], "l"])
        except Exception as e:
            print(f"[LRCLIB] {name} skip: {e}")
    print(f"[LRCLIB] verified classic entries: {len(entries)}")
    return entries


def main():
    root = Path(__file__).resolve().parent.parent
    out_path = root / "Sources" / "ChorusCore" / "Resources" / "hot_chorus_seed.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)

    entries = collect_netease_entries() + collect_lrclib_classics()
    payload = {"version": 1, "entries": entries}
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    out_path.write_text(text, encoding="utf-8")
    print(f"Wrote {len(entries)} entries to {out_path} ({len(text.encode('utf-8')) / 1024:.1f} KB)")


if __name__ == "__main__":
    main()
