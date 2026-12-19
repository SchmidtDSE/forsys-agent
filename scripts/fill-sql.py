"""Print a report query with its tokens filled as glen fills them, to run on the MCP server.

Usage: python3 scripts/fill-sql.py <kind> <id> <section/query> [control=value ...]
  kind: region | fire | state | county | nf | forest | huc12
  controls take their defaults unless given, e.g. years=2018,2020 k=1 land=all
A drawn area's {{SHAPE}} is not filled. No query runs here: national H3 joins take
gigabytes, so run the output on the duckdb-geo MCP server the app uses.
"""
import json, re, sys
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
cfg = json.loads((APP / 'layers-input.json').read_text())
text = lambda v: (APP / v['file']).read_text() if isinstance(v, dict) else v


def _num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def fill(sql, t):
    for _ in range(10):
        out = re.sub(r'\{\{(\w+)\}\}', lambda m: t.get(m.group(1), m.group(0)), sql)
        if out == sql:
            return out
        sql = out
    return sql


kind, sid, qpath = sys.argv[1:4]
given = dict(a.split('=', 1) for a in sys.argv[4:])
controls = next(p['options']['controls'] for p in cfg['plugins']
                if isinstance(p, dict) and 'controls' in p.get('options', {}))
t = {k: text(v) for k, v in cfg.get('tokens', {}).items()}
for c in controls:
    tok = c.get('token', c['id'].upper())
    values = [o['value'] if isinstance(o, dict) else o for o in c['options']]
    if c.get('control') == 'range':
        lo, hi = given[c['id']].split(',') if c['id'] in given else c['default']
        t[tok + '_MIN'], t[tok + '_MAX'] = str(lo), str(hi)
        continue
    v = given.get(c['id'], c.get('default', values[0]))
    same = lambda a, b: str(a) == str(b) or (_num(a) is not None and _num(a) == _num(b))
    opt = next(o for o in c['options'] if same(o['value'] if isinstance(o, dict) else o, v))
    t[tok] = str(v)
    if isinstance(opt, dict):
        t.update(opt.get('tokens', {}))
t.update(KIND=kind, ID=sid.replace("'", "''"))
kinds = {k['id']: k for k in cfg['subject']['kinds']}
# A drawn or uploaded area's cells default to {{SHAPE}}, which stays unfilled here.
cells = cfg['subject']['region']['cells'] if kind == 'region' else kinds[kind].get('cells', '{{SHAPE}}')
t['CELLS'] = fill(text(cells), t)
sec, q = qpath.split('/')
section = next(s for s in cfg['sections'] if s['id'] == sec)
print(fill(text(section['queries'][q]), t))
