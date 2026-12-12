# prints a file with ">>" on lines that are still real carried-over code (lineage.py's "real" kind)
import sys, os, re, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lineage as L
P = {l.strip() for l in open(L.PRINTS) if l.strip() and not l.startswith("#")}
f = sys.argv[1]
a, b = (int(x) for x in sys.argv[2:4]) if len(sys.argv) > 3 else (1, 10**9)
for i, line in enumerate(open(f, encoding="utf-8"), 1):
    if i < a or i > b: continue
    x = L.norm(line)
    m = x and L.h(x) in P and L.kind(x) == "real"
    print(f"{'>>' if m else '  '}{i:5d} {line.rstrip()}")
