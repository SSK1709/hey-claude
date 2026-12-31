"""Talks to the screen server directly, as Claude Code would."""
import base64, json, os, re, subprocess, sys, time
server, log = sys.argv[1:]
p = subprocess.Popen([server, "--screen-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
n = bad = 0
def rpc(m, **k):
    global n; n += 1
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": m, "params": k}) + "\n"); p.stdin.flush()
    return json.loads(p.stdout.readline())["result"]
def do(tool, **k):
    t = time.time(); r = rpc("tools/call", name=tool, arguments=k); r["s"] = time.time() - t; return r
def text(r): return r["content"][0]["text"]
def at(r, label):
    m = re.search(r'"%s" (\d+),(\d+)' % label, text(r)); return dict(x=int(m[1]), y=int(m[2]))
def saw(): return open(log).read().split("\n")[:-1]
def check(name, ok, r=None):
    global bad; bad += not ok; print("PASS" if ok else "WRONG", name, "%.2fs" % r["s"] if r else "", "" if ok or not r else text(r)[:300])
def spot(r):
    """Where the magenta square is in the picture. The picture is deleted at once."""
    j, b = log + ".jpg", log + ".bmp"
    open(j, "wb").write(base64.b64decode(r["content"][1]["data"]))
    subprocess.run(["sips", "-s", "format", "bmp", j, "--out", b], capture_output=True); d = open(b, "rb").read(); os.remove(j); os.remove(b)
    i32 = lambda o: int.from_bytes(d[o:o + 4], "little", signed=True)
    start, w, h, size = i32(10), i32(18), i32(22), d[28] // 8; row = (w * size + 3) // 4 * 4; hits = []
    for y in range(0, abs(h), 2):
        o = start + (abs(h) - 1 - y if h > 0 else y) * row
        hits += [(x, y) for x in range(0, w, 2) if d[o + x * size] > 200 and d[o + x * size + 1] < 80 and d[o + x * size + 2] > 200]
    return (sum(x for x, _ in hits) / len(hits), sum(y for _, y in hits) / len(hits)) if hits else (0, 0)
def lines_up(r):
    """The square is 330 points right of the Blue button and 154 above it."""
    a, b, (x, y) = at(r, "Blue"), at(r, "Green"), spot(r); u = (b["x"] - a["x"]) / 160
    print("  square at", (round(x), round(y)), "expected", (round(a["x"] + 330 * u), round(a["y"] - 154 * u)))
    return abs(x - a["x"] - 330 * u) < 5 and abs(y - a["y"] + 154 * u) < 5
rpc("initialize", protocolVersion="2025-06-18")
check("lists its tools", len(rpc("tools/list")["tools"]) == 7)
r = do("click", x=5, y=5, purpose="Click"); check("won't click before looking", r.get("isError"), r)
s = r = do("look"); check("sees the window", not r.get("isError") and '"Green"' in text(r), r)
if r.get("isError"): sys.exit(1)
check("the picture lines up with the clicks", lines_up(r))
r = do("click", **at(s, "Your message"), purpose="Click the field"); check("clicks a field", not r.get("isError"), r)
r = do("type", text="Héllo, 日本 👋🏽", purpose="Write the message"); check("types", not r.get("isError"), r)
r = do("click", **at(s, "Blue"), purpose="Press Blue"); check("clicks a button, typed text is exact", saw() == ["Blue|Héllo, 日本 👋🏽"], r); print(saw())
r = do("click", **at(s, "Send"), purpose="Press the button"); check("won't press Send without a yes", r.get("isError") and len(saw()) == 1, r)
do("click", **at(s, "Your message"), purpose="Click the field")
r = do("press", keys="return", purpose="Finish"); check("won't press Return without a yes", r.get("isError") and len(saw()) == 1, r)
r = do("type", text="a\n", purpose="Write"); check("won't type a Return without a yes", r.get("isError") and len(saw()) == 1, r)
r = do("press", keys="cmd+a", purpose="Select all"); r = do("type", text="new", purpose="Replace text".replace("Replace", "Change"))
r = do("confirm", action="click", **at(s, "Send"), purpose="Send new"); check("presses Send after a yes; shortcuts work", saw()[-1] == "Send|new", r)
do("click", **at(s, "Password"), purpose="Click the field")
r = do("confirm", action="type", text="x", purpose="Type"); check("never types into a password field", r.get("isError") and "password" in text(r), r)
r = do("click", x=2, y=2, purpose="Click"); check("stays inside the test window", r.get("isError"), r)
p.stdin.close()
p = subprocess.Popen([server, "--screen-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env={k: v for k, v in os.environ.items() if k != "EFFIE_SCREEN_ONLY"})
r = do("look"); check("so does the picture of the whole screen", not r.get("isError") and lines_up(r), r)      # only the square is looked for
p.stdin.close(); print(bad, "wrong"); sys.exit(bad > 0)
