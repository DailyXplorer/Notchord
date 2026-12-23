# Print each bridge line with its arrival time, without the artwork bytes.
import json, sys, time
t0 = time.time()
for raw in sys.stdin.buffer:
    try: e = json.loads(raw)
    except Exception as x: print(f"{time.time()-t0:6.2f} BAD {len(raw)} {x}"); continue
    a = e.pop("artwork", None)
    t = e.get("title")
    print(f"{time.time()-t0:6.2f} type={e['type']} title={ascii(t[:40]) if t else None} len={len(t) if t else 0} elapsed={e.get('elapsed')} playing={e.get('playing')} artwork64={len(a) if a else 0} line={len(raw)}", flush=True)
