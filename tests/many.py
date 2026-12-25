# Matches between two computer generals on all cores: python tests/many.py <matches> <army> <army> [level level [opening opening [first seed]]]
# All nine pairs of openings:  python tests/many.py pairs <matches for each pair> <army> <army> [first seed]
# Every seed is played with both armies on both sides of the map, so that the place cannot decide.
import collections, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
godot = os.path.join(here, "..", "..", "tools", "godot", "Godot_v4.8-stable_win64_console.exe")

def run(job):
    r = subprocess.run([godot, "--headless", "--path", here, "--script", "res://tests/run.gd", "--"] + [str(x) for x in job], capture_output=True, text=True, encoding="utf-8", errors="replace")
    bad = [l for l in (r.stdout + r.stderr).splitlines() if "ERROR" in l]
    return job, [l.split()[1:] for l in r.stdout.splitlines() if l.startswith("M ")], bad

def matches(n, a, b, la=2, lb=2, oa="", ob="", first=1, cores=8, part=3):
    jobs = []
    for turn in range(2):
        q = first
        while q < first + n // 2:
            to = min(q + part, first + n // 2)
            j = ["many", q, to] + ([a, b, la, lb] if turn == 0 else [b, a, lb, la])
            if oa:
                j += [oa, ob] if turn == 0 else [ob, oa]
            jobs.append((turn, j))
            q = to
    res, errors = [], []
    with ThreadPoolExecutor(cores) as ex:
        for (turn, _), (_, lines, bad) in zip(jobs, ex.map(run, [j for _, j in jobs])):
            errors += bad
            for l in lines:
                w = int(l[1])
                res.append({"seed": int(l[0]), "won": -1 if w < 0 else (w if turn == 0 else 1 - w), "place": w, "how": l[2], "sec": int(l[3]), "ops": l[4:6] if turn == 0 else [l[5], l[4]], "first": l[6:8], "earned": [int(l[8]), int(l[9])], "hash": l[10]})
    return res, errors

def show(res, errors, title=""):
    n = len(res)
    if not n:
        print("no matches", errors[:3]); return
    a = sum(r["won"] == 0 for r in res); b = sum(r["won"] == 1 for r in res)
    s = sorted(r["sec"] for r in res)
    how = collections.Counter(r["how"] for r in res)
    print("%s %d matches: first %.0f%%, second %.0f%%, none %.0f%% | lower left place won %.0f%% | length middle %d:%02d, shortest %d:%02d, longest %d:%02d | %s | errors %d" % (title, n, 100 * a / n, 100 * b / n, 100 * (n - a - b) / n, 100 * sum(r["place"] == 0 for r in res) / n, s[n // 2] // 60, s[n // 2] % 60, s[0] // 60, s[0] % 60, s[-1] // 60, s[-1] % 60, dict(how), len(errors)))
    pair = collections.defaultdict(lambda: [0, 0])
    for r in res:
        pair[tuple(r["ops"])][0] += r["won"] == 0
        pair[tuple(r["ops"])][1] += 1
    for k in sorted(pair):
        print("   %-9s against %-9s won %d of %d" % (k[0], k[1], pair[k][0], pair[k][1]))
    for e in errors[:3]:
        print(e)

if __name__ == "__main__":
    v = sys.argv[1:]
    if v[0] == "pairs":
        n, a, b, first = int(v[1]), int(v[2]), int(v[3]), int(v[4]) if len(v) > 4 else 1
        won = place = total = 0
        for x in ["fast", "balanced", "economy"]:
            line = "%-9s" % x
            for y in ["fast", "balanced", "economy"]:
                res, errors = matches(n, a, b, 2, 2, x, y, first)
                w = sum(r["won"] == 0 for r in res)
                won += w; total += len(res); place += sum(r["place"] == 0 for r in res)
                line += " | %-9s %3d of %d (%2.0f%%)%s" % (y, w, len(res), 100 * w / max(1, len(res)), " ERRORS %d" % len(errors) if errors else "")
            print(line, flush=True)
        print("all: first army %.0f%% of %d, lower left place %.0f%%" % (100 * won / total, total, 100 * place / total))
        sys.exit()
    n, a, b = int(v[0]), int(v[1]), int(v[2])
    show(*matches(n, a, b, *(v[3:5] or [2, 2]), *(["" if x == "-" else x for x in v[5:7]] or ["", ""]), first=int(v[7]) if len(v) > 7 else 1))
