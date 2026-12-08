# Wolf: how much of Wolf's code is still ForeverTrading's (the standalone plan, Dec 2026).
# Compares line by line against ForeverTrading 1.1.4 without keeping any of its code here: lineage-ft.txt holds only
# a short hash of each of its lines (20+ characters, not a comment), made once from a checkout of it.
#   python3 tools/study/lineage.py fingerprint <ForeverTrading checkout>   - (re)make lineage-ft.txt
#   python3 tools/study/lineage.py [<addon folder>] [--files]             - the report (default: this repository)
# A line counts when, spaces evened out, it's the same as one of his. Matches are told apart:
#   names   - a function's name and arguments, or an event hookup (the doors the rest of Wolf calls: kept on purpose)
#   short   - under 40 characters (`if not x then return end`: lines any addon has)
#   common  - also written, word for word, in other addons made apart from it (Goonberg, AMT, Auctionator, aux:
#             lineage-common.txt, their line hashes): the WoW idiom everyone writes, not his. Also a bare frame
#             made the one way the game allows (`local f = CreateFrame("Frame", nil, parent)`).
#   real    - the rest: carried-over code. The goal is 0.
#   python3 tools/study/lineage.py common <addon folder> [<addon folder>...]  - (re)make lineage-common.txt
import hashlib, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PRINTS = os.path.join(HERE, "lineage-ft.txt")
COMMON = os.path.join(HERE, "lineage-common.txt")
SKIP_DIRS = {".git", "tools", "Data", "companion", "media"}
MIN = 20
SHORT = 40
IDIOM = re.compile(r'^(local )?[\w.]+ = CreateFrame\("\w+", nil, [\w.]+\)$')
NAMES = re.compile(r"^(local )?function [\w.:]+\(|^FT\.On\(|^FT\.Fire\(|^[\w.]+ = [\w.]+$")


def strip_comment(line):
    # a trailing "-- comment" isn't code: dropped (a "--" inside quotes is kept), so a comment can't make a line new
    quote = None
    i = 0
    while i < len(line):
        ch = line[i]
        if quote:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
        elif line.startswith("--", i):
            return line[:i]
        i += 1
    return line


def norm(line):
    s = line.strip()
    if s.startswith("--"):
        return None
    s = re.sub(r"\s+", " ", strip_comment(s).strip())
    if len(s) < MIN:
        return None
    return s


def h(s):
    return hashlib.sha1(s.encode("utf-8")).hexdigest()[:12]


def lua_files(root):
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in SKIP_DIRS]
        for f in sorted(files):
            if f.endswith(".lua"):
                yield os.path.join(d, f)


def fingerprint(ft):
    prints = set()
    for p in lua_files(ft):
        for line in open(p, encoding="utf-8", errors="ignore"):
            s = norm(line)
            if s and not s.startswith("L["):
                prints.add(h(s))
    with open(PRINTS, "w") as f:
        f.write("# ForeverTrading 1.1.4 line hashes (sha1, 12 hex): tools/study/lineage.py\n")
        f.write("\n".join(sorted(prints)) + "\n")
    print(f"{len(prints)} line prints written to {PRINTS}")


def load(path):
    if not os.path.exists(path):
        return set()
    return {l.strip() for l in open(path) if l.strip() and not l.startswith("#")}


COMMON_PRINTS = load(COMMON)


def kind(x):
    if NAMES.match(x):
        return "names"
    if len(x) < SHORT:
        return "short"
    return "common" if (h(x) in COMMON_PRINTS or IDIOM.match(x)) else "real"


def common(folders):
    prints = set()
    for root in folders:
        for p in lua_files(root):
            for line in open(p, encoding="utf-8", errors="ignore"):
                s = norm(line)
                if s:
                    prints.add(h(s))
    ft = load(PRINTS)
    keep = sorted(prints & ft)  # only what matters here: lines his addon shares with the others
    with open(COMMON, "w") as f:
        f.write("# lines ForeverTrading shares word for word with addons made apart from it: lineage.py common\n")
        f.write("\n".join(keep) + "\n")
    print(f"{len(keep)} common lines written to {COMMON}")


def report(root, files, show=None):
    prints = {l.strip() for l in open(PRINTS) if l.strip() and not l.startswith("#")}
    total = same = real = 0
    per = []
    for p in lua_files(root):
        rel = os.path.relpath(p, root)
        t = s = r = 0
        for line in open(p, encoding="utf-8", errors="ignore"):
            x = norm(line)
            if not x:
                continue
            t += 1
            if h(x) in prints:
                s += 1
                if kind(x) == "real":
                    r += 1
                    if show and rel == show:
                        print("   real:", x[:140])
        total += t
        same += s
        real += r
        if s:
            per.append((r, s, t, rel))
    print(f"Wolf: {total} code lines; the same as ForeverTrading's: {same} ({100 * same / max(total, 1):.1f}%), "
          f"of them real carried-over code: {real} ({100 * real / max(total, 1):.1f}%)")
    if files:
        print("   real  /  all same  /  lines")
        for r, s, t, p in sorted(per, reverse=True):
            if s >= 10:
                print(f"  {r:5d}  / {s:5d}  / {t:5d}  {p}")
    return real


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if args and args[0] == "fingerprint":
        fingerprint(args[1])
    elif args and args[0] == "common":
        common(args[1:])
    else:
        show = next((a.split("=", 1)[1] for a in sys.argv if a.startswith("--show=")), None)
        report(args[0] if args else os.path.join(HERE, "..", ".."), "--files" in sys.argv or show, show)
