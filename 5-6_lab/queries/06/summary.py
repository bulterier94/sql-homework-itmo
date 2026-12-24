"""Медианы пяти замеров из вывода 02_benchmark.sql. Прогрев пропускается."""
import re
import sys
import statistics
import csv
from pathlib import Path

source = Path(sys.argv[1] if len(sys.argv)>1 else 'docs/results/plans.txt')
stages = re.split(r'^STAGE (\w+)\s*$', source.read_text(encoding="utf-8"), flags=re.M)
if len(stages) != 15:
    raise ValueError('Ожидалось семь серий')
out = csv.writer(sys.stdout, lineterminator='\n')
out.writerow(['stage','query','median_ms','hit','read','plan','runs_ms'])
for stage, text in zip(stages[1::2], stages[2::2]):
    runs = re.split(r'^RUN\d+$', text, flags=re.M)[1:]
    if len(runs) != 5:
        raise ValueError(stage)
    for q in range(1,4):
        times, hits, reads, scans = [], [], [], set()
        for run in runs:
            plan = re.split(r'^Q[123]$', run, flags=re.M)[q]
            times.append(float(re.search(r'Execution Time: ([\d.]+)',plan)[1]))
            # Верхний узел уже учитывает дочерние.
            buffers = re.search(r'Buffers: shared (.*)',plan)[1]
            for label, series in [('hit',hits),('read',reads)]:
                series.append(int((re.findall(label+r'=(\d+)',buffers) or ['0'])[0]))
            scans.add(' + '.join(re.findall(r'((?:Seq|Bitmap Heap|Bitmap Index|Index Only|Index) Scan.*?)  \(cost=',plan)))
        out.writerow([stage, 'Q'+str(q), *map(statistics.median,[times,hits,reads]),
                      ' / '.join(sorted(scans)), ' '.join(map(str,times))])
