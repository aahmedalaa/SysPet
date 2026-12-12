#!/usr/bin/env python3
"""Generate sample data for all 7 moods (+ an empty and a partial case).
Usage:  python3 make_samples.py     then:  cd .. && DATA_DIR=test/tired python3 server.py"""
import os, random, time

HERE = os.path.dirname(os.path.abspath(__file__))
random.seed(12)
NOW, STEP, N, TAIL = int(time.time()), 5, 720, 120   # 720 rows x 5 s = 1 hour; last 120 rows get the scenario
BASE = dict(cpu=15, mem=45, disk=32.1, load=0.45, temp=52, extra=0, sec=0)
JIT = dict(cpu=4, mem=1, disk=0.05, load=0.08, temp=1, extra=0, sec=0)

utc = lambda t: time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(t))
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))
G = lambda off, msg: f"[{utc(NOW + off)}] [GUARD ALERT] {msg}"
B = lambda off, msg: f"{iso(NOW + off)} [BRAIN] Worried: {msg}"

SCEN = {
  "happy":    dict(alerts=[]),                                           # empty alerts.log
  "tired":    dict(over=dict(cpu=88, load=2.6), alerts=[B(-900, "cpu_pct MA6=81.2% rising +9.4 per 30 min; trend line predicts 90.1% vs limit 70.0%")]),
  "hungry":   dict(over=dict(disk=1.8), alerts=[B(-600, "disk_free_gb falling; trend line predicts 1.2 GB vs limit 5.0 GB")]),
  "feverish": dict(over=dict(temp=82, cpu=40), alerts=[]),
  "scared":   dict(over=dict(sec=1), guard="New listening port detected: 0.0.0.0:4444 ;Failed login attempts detected (3)",
                   alerts=[G(-3000, "Failed login attempts detected (1)"), G(-2400, "Watched file modified (sha256sum mismatch)"),
                           G(-1800, "Unknown high-CPU process: miner(93.0%) "), G(-900, "Failed login attempts detected (2)"),
                           G(-60, "New listening port detected: 0.0.0.0:4444 "), G(-30, "Failed login attempts detected (3)"),
                           G(-10, "New listening port detected: 0.0.0.0:4444 ")]),
  "worried":  dict(over=dict(cpu=lambda p: 20 + 42 * p), brain="cpu_pct MA6=60.8% rising +14.0 per 30 min (slope +0.0078/s); trend line predicts 74.8% vs limit 70.0% (R2=0.93; ETA ~21 min)",
                   alerts=[B(-20, "cpu_pct MA6=60.8% rising +14.0 per 30 min")]),
  "sleeping": dict(over=dict(cpu=0.8, load=0.05), alerts=None, skip={"guard_events.csv", "brain_prediction.csv", "alerts.log"}),  # missing files
  "empty":    dict(empty=True),                                           # zero-byte files (fresh start)
}

def val(over, k, p):
    v = over.get(k, BASE[k]); v = v(p) if callable(v) else v
    return v + random.uniform(-JIT[k], JIT[k])

for name, s in SCEN.items():
    d = os.path.join(HERE, name); os.makedirs(d, exist_ok=True)
    files = {}
    if s.get("empty"):
        files = {"history.csv": "", "guard_events.csv": "", "brain_prediction.csv": "", "alerts.log": ""}
    else:
        over = s.get("over", {}); rows = []
        for i in range(N):
            tail = i - (N - TAIL); p = max(0, tail) / (TAIL - 1); o = over if tail >= 0 else {}
            r = {k: val(o, k, p) for k in BASE}
            rows.append(f"{NOW - (N - 1 - i) * STEP},{max(0, r['cpu']):.1f},{r['mem']:.1f},{max(0, r['disk']):.1f},{max(0, r['load']):.2f},{max(0, r['temp']):.1f},0,{round(max(0, r['sec']))}")
        files["history.csv"] = "timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag\n" + "\n".join(rows) + "\n"
        g = ["timestamp,security_event,mood,reason"]
        for i in range(12, 0, -1):
            t = NOW - i * 10
            g.append(f"{utc(t)},1,Scared,{s['guard']}" if s.get("guard") else f"{utc(t)},0,OK,No security threats")
        files["guard_events.csv"] = "\n".join(g) + "\n"
        reason = (s.get("brain") or "all metrics stable or trend too weak").replace(",", ";")
        files["brain_prediction.csv"] = f"timestamp,mood,reason\n{NOW},{'Worried' if s.get('brain') else 'OK'},{reason}\n"
        if s.get("alerts") is not None:
            files["alerts.log"] = "".join(a + "\n" for a in s["alerts"])
    for fn, text in files.items():
        path = os.path.join(d, fn)
        if fn in s.get("skip", ()):
            if os.path.exists(path): os.remove(path)
            continue
        open(path, "w").write(text)
    print("wrote", name, sorted(f for f in files if f not in s.get("skip", ())))
