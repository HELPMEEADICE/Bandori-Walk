"""Offline evidence reader. Each file is a real frame from a Godot window."""
import json
from summary import D,labels,S,CN,read
runs=['before','retest','before_hot','release_hot']
metrics=read(D/'metrics.json')
series={}
for run in runs:
    series[run]={v['tag']:[a[0] for a in v['frames']] for v in read(D/run/'data.json')['views']}
data=dict(series=series,metrics={r:metrics[r] for r in runs},visual=read(D/'visual.json'),labels=labels,schools=dict(zip(S,CN)))
html=(D.parent.parent/'tools/perf016/template.html').read_text('utf8')
(D/'index.html').write_text(html.replace('/*payload*/',json.dumps(data,ensure_ascii=False,separators=(',',':'))),encoding='utf8')
