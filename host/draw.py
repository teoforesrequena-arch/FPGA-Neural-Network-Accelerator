#!/usr/bin/env python3
"""Draw a digit in the browser, let the board classify it.

    make draw

The page only collects the strokes. This script turns them into a 28x28 picture made the
same way as MNIST's (digit scaled to fit 20x20, centred by its centre of mass), sends that
to the board, and shows what comes back. --model answers with the Python model, no board.
"""
import json
import os
import subprocess
import sys
import webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

import numpy as np

from board import ROOT, Board
from quantise import infer, load_quantised

PORT = 8765
RADIUS = 1.35          # half the pen width, in pixels of the 28x28 picture; gives the same amount of ink as MNIST
Q = load_quantised()


def render(strokes, scale, shift):
    """Strokes (lists of points) -> 28x28 greys: each pixel by its distance to the nearest line."""
    yy, xx = np.mgrid[0:28, 0:28] + 0.0
    near = np.full((28, 28), 1e9)
    for s in strokes:
        p = np.asarray(s, float) * scale + shift
        for a, b in zip(p, p[1:] if len(p) > 1 else p):
            d = b - a
            t = np.clip(((xx - a[0]) * d[0] + (yy - a[1]) * d[1]) / max(d @ d, 1e-9), 0, 1)
            near = np.minimum(near, np.hypot(xx - a[0] - t * d[0], yy - a[1] - t * d[1]))
    return np.clip(RADIUS + 0.5 - near, 0, 1)


def picture(strokes):
    pts = np.concatenate([np.asarray(s, float) for s in strokes])
    lo, hi = pts.min(0), pts.max(0)
    scale = (20 - 2 * RADIUS) / max((hi - lo).max(), 40)        # 40: a dot must not become a blob
    shift = 13.5 - (lo + hi) / 2 * scale
    for _ in range(2):                                          # move the centre of mass to the middle
        img = render(strokes, scale, shift)
        yy, xx = np.mgrid[0:28, 0:28]
        shift = shift + 13.5 - np.array([(img * xx).sum(), (img * yy).sum()]) / img.sum()
    return np.rint(render(strokes, scale, shift) * 255).astype(np.uint8)


def connect():
    try:
        return Board()
    except SystemExit:
        print("no accelerator on the board yet, loading it")
    fs = os.path.join(ROOT, "build", "mnist_top.fs")
    cmd = ["openFPGALoader", "-b", "tangnano9k", fs] if os.path.exists(fs) else ["make", "flash", "TOP=mnist_top"]
    if subprocess.run(cmd, cwd=ROOT, stdout=subprocess.DEVNULL).returncode:
        sys.exit("Could not load the board. Is it plugged in? If it is, run `make board` first.")
    return Board()


PAGE = """<!doctype html><html lang="en"><meta charset="utf-8"><title>Draw a digit</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
:root{color-scheme:light dark;--bg:light-dark(#f4f5f3,#151817);--fg:light-dark(#1b211e,#e6eae7);
--mute:light-dark(#5d6761,#9aa6a0);--line:light-dark(#d3d8d4,#333a36);--hit:light-dark(#0b7a4b,#4fd394);
--gap:clamp(20px,3vw,56px);--pad:min(100vh - 2*var(--gap) - 132px,56vw)}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:18px/1.5 system-ui,sans-serif}
main{min-height:100vh;padding:var(--gap);display:grid;grid-template-columns:var(--pad) minmax(280px,720px);
grid-template-rows:auto 1fr;column-gap:var(--gap);row-gap:20px;justify-content:center}
header{grid-column:1/-1}h1{font-size:34px;line-height:1.2;margin:0}p{margin:4px 0 0;color:var(--mute)}
canvas{display:block;background:#000;border-radius:8px}
#pad{touch-action:none;cursor:crosshair;width:var(--pad);height:var(--pad)}
button{font:inherit;margin-top:16px;height:48px;padding:0 28px;border:1px solid var(--line);border-radius:8px;background:none;color:inherit;cursor:pointer}
button:hover{border-color:var(--mute)}button:focus-visible{outline:2px solid var(--hit);outline-offset:2px}
.out{height:var(--pad);min-height:430px;display:flex;flex-direction:column;gap:20px}
.top{display:flex;justify-content:space-between;align-items:flex-start;gap:24px;--h:clamp(120px,calc(var(--pad)*.34),280px)}
#digit{font-size:calc(var(--h)*1.25);line-height:var(--h);height:var(--h);font-weight:600;color:var(--hit)}
#seen{image-rendering:pixelated;width:var(--h);height:var(--h)}small{color:var(--mute);display:block;margin-top:4px;font-size:15px}
#bars{flex:1;display:flex;flex-direction:column;justify-content:space-between}
.b{display:grid;grid-template-columns:20px 1fr 60px;gap:14px;align-items:center;font-variant-numeric:tabular-nums;line-height:1.3}
.b i{height:clamp(8px,1.6vh,16px);border-radius:3px;background:var(--mute);width:0}.b.hit i{background:var(--hit)}.b.hit{font-weight:600}
.b span:last-child{text-align:right}#msg{height:48px;font-size:16px;color:var(--mute)}
@media(max-width:760px){main{--pad:calc(100vw - 2*var(--gap));grid-template-columns:1fr}.out{height:auto}#bars{gap:6px}.top{--h:120px}}
</style><main><header><h1>Draw a digit</h1><p>One digit, 0 to 9. The answer comes from WHO when you lift the pen.</p></header>
<div><canvas id="pad"></canvas><button id="clear">Clear</button></div>
<div class="out"><div class="top"><div id="digit"></div><div><canvas id="seen" width="28" height="28"></canvas><small>what the chip gets</small></div></div>
<div id="bars"></div><div id="msg"></div></div></main><script>
const $=i=>document.getElementById(i),pad=$("pad"),c=pad.getContext("2d"),seen=$("seen").getContext("2d");
let strokes=[],cur=null,turn=0;              // points are in a 300 x 300 frame, whatever the size on screen
$("bars").innerHTML=[...Array(10).keys()].map(d=>`<div class="b"><span>${d}</span><i></i><span></span></div>`).join("");
const at=e=>{const r=pad.getBoundingClientRect();return[(e.clientX-r.left)*300/r.width,(e.clientY-r.top)*300/r.height]};
const line=(a,b)=>{c.beginPath();c.moveTo(...a);c.lineTo(...b);c.stroke()};
function fit(){const n=Math.round(pad.clientWidth*devicePixelRatio);pad.width=pad.height=n;c.scale(n/300,n/300);
 c.strokeStyle="#fff";c.lineWidth=20;c.lineCap=c.lineJoin="round";for(const s of strokes)s.forEach((p,k)=>line(s[k?k-1:0],p))}
pad.onpointerdown=e=>{pad.setPointerCapture(e.pointerId);cur=[at(e)];strokes.push(cur);line(cur[0],cur[0])};
pad.onpointermove=e=>{if(!cur)return;const p=at(e);line(cur[cur.length-1],p);cur.push(p)};
pad.onpointerup=pad.onpointercancel=()=>{if(cur){cur=null;ask()}};
function show(r){$("digit").textContent=r?r.digit:"";$("msg").textContent=r?r.note:"";
 [...$("bars").children].forEach((b,d)=>{const p=r?r.prob[d]:0;b.className="b"+(r&&d===r.digit?" hit":"");
 b.children[1].style.width=100*p+"%";b.children[2].textContent=r?(100*p).toFixed(p>.0995?0:1)+"%":""});
 const im=seen.createImageData(28,28);for(let k=0;k<784;k++){const v=r?r.img[k]:0;im.data.set([v,v,v,255],4*k)}seen.putImageData(im,0,0)}
async function ask(){const t=++turn;try{const r=await(await fetch("/classify",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify(strokes)})).json();
 if(t!==turn)return;if(r.error){show();$("msg").textContent=r.error}else show(r)}
 catch{if(t===turn){show();$("msg").textContent="The script in the terminal has stopped. Start it again with: make draw"}}}
$("clear").onclick=()=>{turn++;strokes=[];cur=null;fit();show()};onresize=fit;fit();show();
</script></html>"""


def classify(board, strokes):
    img = picture(strokes)
    want = infer(Q, img.reshape(1, 784))[0]
    if board:
        digit, scores = board.classify(img.reshape(784)), board.scores()
        same = digit == want.argmax() and (scores == want).all()
        note = "All 10 scores from the chip match the Python model." if same else \
               f"The chip DIFFERS from the Python model, which says {want.argmax()}. That is a hardware bug."
    else:
        digit, scores, note = want.argmax(), want, "Answered by the Python model, not the board."
    z = scores / 1024.0                                         # the scores have 6 + 4 fraction bits
    p = np.exp(z - z.max())
    return {"digit": int(digit), "prob": (p / p.sum()).tolist(), "img": img.reshape(784).tolist(), "note": note}


def serve(board):
    class Handler(BaseHTTPRequestHandler):
        def reply(self, body, kind):
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            who = "your board" if board else "the Python model (no board)"
            self.reply(PAGE.replace("WHO", who).encode(), "text/html; charset=utf-8")

        def do_POST(self):
            try:
                strokes = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                out = classify(board, strokes)
                print(f"drawn digit: {'board' if board else 'model'} says {out['digit']} ({max(out['prob']):.0%})")
            except (Exception, SystemExit) as e:                # keep the page alive, show the reason
                print("error:", e)
                out = {"error": f"No answer from the board ({e}). Stop with Ctrl-C and run make draw again."}
            self.reply(json.dumps(out).encode(), "application/json")

        def log_message(self, *args):
            pass

    server = HTTPServer(("127.0.0.1", PORT), Handler)           # this computer only
    print(f"\nOpen http://127.0.0.1:{PORT} and draw. Stop with Ctrl-C.")
    webbrowser.open(f"http://127.0.0.1:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print()


if __name__ == "__main__":
    b = None
    if "--model" not in sys.argv:
        b = connect()
        b.load_weights()
    serve(b)
