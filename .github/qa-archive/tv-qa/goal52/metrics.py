from pathlib import Path
import sys,re,statistics as stats
root=Path(__file__).resolve().parent
for name in sys.argv[1:]:
    lines=(root/(name+'.log')).read_text(encoding='utf8').splitlines()
    frames=[tuple(map(int,r.groups())) for s in lines if (r:=re.search(r'fps (\d+)s 缓存 (\d+)ms 输出 (\d+) 丢帧 (\d+) 跳过 (\d+)',s))]
    dm=[tuple(map(float,r.groups())) for s in lines if (r:=re.search(r'TVDanmaku fps=([\d.]+).*?cap=(\d+).*?active=(\d+)',s))]
    print(name,len(frames),'video samples; start & last:',frames[0],frames[-1])
    print('position increments (s)',sorted(set(b[0]-a[0] for a,b in zip(frames,frames[1:]))))
    print('dm windows',len(dm),'cap 3',sum(c==3 for _,c,_ in dm))
    for field, values in zip(['fps','cap','active'],zip(*dm)):
        print(field,'min',min(values),'median',stats.median(values),'mean',round(stats.mean(values),2),'max',max(values))
    print('switches',sum('低速切换' in line for line in lines),'retries',sum('队首重试' in line for line in lines))
