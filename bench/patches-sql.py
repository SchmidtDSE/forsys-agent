"""Print the SQL that lists a Plan subject's candidate patches as one string, for bench/select.py.

    python3 bench/patches-sql.py forest 99051700010343 [control=value ...]

It fills sql/plan/projects.sql with scripts/fill-sql.py, keeps everything up to the candidate
patches and replaces the greedy selection with a string_agg of seed:patch_score. Run the result
on the duckdb-geo MCP server and save the JSON reply.
"""
import subprocess, sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
sql = subprocess.run([sys.executable, str(root / 'scripts/fill-sql.py'), sys.argv[1], sys.argv[2],
                      'projects/projects', *sys.argv[3:]], check=True, capture_output=True, text=True).stdout
sql = "\n".join(l for l in sql.splitlines() if not l.strip().startswith('--'))
sql = sql[:sql.index('step AS (')].rstrip().rstrip(',')
print(sql + "\nSELECT COUNT(*) AS n, string_agg(h3_h3_to_string(seed) || ':' || "
      "round(patch_score, 5)::VARCHAR, ',' ORDER BY seed) AS p FROM patch")
