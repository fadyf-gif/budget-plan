# Independent annual-formula reference, written separately from the Dart code.
T={2026:dict(f=[(58523,.14),(117045,.205),(181440,.26),(258482,.29),(1e12,.33)],bmax=16452,bmin=14829,cea=1501,
 o=[(53891,.0505),(107785,.0915),(150000,.1116),(220000,.1216),(1e12,.1316)],ob=12989,s1=5818,s2=7446,red=300,
 ympe=74600,rate=.0595,base=.0495,cmax=4230.45,yampe=85000,c2max=416,eim=68900,eir=.0163,eimax=1123.07),
 2027:dict(f=[(60044,.14),(120088,.205),(186157,.26),(265203,.29),(1e12,.33)],bmax=16879,bmin=15214,cea=1540,
 o=[(55023,.0505),(110049,.0915),(150000,.1116),(220000,.1216),(1e12,.1316)],ob=13261,s1=5940,s2=7603,red=306,
 ympe=76700,rate=.0575,base=.0475,cmax=4209,yampe=87400,c2max=428,eim=70800,eir=.0164,eimax=1161.12)}
def br(x,b):
    t=lo=0
    for up,r in b:
        if x>lo: t+=(min(x,up)-lo)*r
        lo=up
    return t
def ohp(a):
    for lim,base,frm,r,cap in [(20000,0,0,0,0),(36000,0,20000,.06,300),(48000,300,36000,.06,450),(72000,450,48000,.25,600),(200000,600,72000,.25,750),(1e12,750,200000,.25,900)]:
        if a<=lim: return min(cap,base+r*(a-frm))
def calc(year,g,rrsp=0,pre=0,other=0):
    t=T[year]
    cpp=min(max(min(g,t['ympe'])-3500,0)*t['rate'],t['cmax'])
    cpp2=min(max(min(g,t['yampe'])-t['ympe'],0)*.04,t['c2max'])
    ei=min(min(g,t['eim'])*t['eir'],t['eimax'])
    base=cpp*t['base']/t['rate']
    a=max(g+other-rrsp-pre-(cpp-base)-cpp2,0)
    hi_start,hi_end=t['f'][2][0],t['f'][3][0]
    bpa=t['bmax'] if a<=hi_start else max(t['bmin'],t['bmax']-(a-hi_start)*(t['bmax']-t['bmin'])/(hi_end-hi_start))
    fed=max(br(a,t['f'])-.14*(bpa+base+ei+min(t['cea'],g)),0)
    b=max(br(a,t['o'])-.0505*(t['ob']+base+ei),0)
    v1=.2*max(b-t['s1'],0)+.36*max(b-t['s2'],0)
    red=max(min(b+v1,2*t['red']-(b+v1)),0)
    return [round(x*100) for x in (fed,b+v1-red+ohp(a),cpp,cpp2,ei)]
rows=[]
for y in (2026,2027):
    for g in (0,3500,18000,28000,40000,58523,60000,74600,85000,90000,117045,150000,181440,250000,1000000):
        rows.append((y,g,0,0,0))
    rows+=[(y,90000,10000,0,0),(y,120000,5000,3000,0),(y,50000,0,0,4000)]
for r in rows:
    print(f"  [{r[0]}, {r[1]*100}, {r[2]*100}, {r[3]*100}, {r[4]*100}, {', '.join(map(str,calc(*r)))}],")

# --- Age and pension income credits -----------------------------------------
# Written from CRA line 30100 (age amount: reduced by 15% of net income above
# the threshold) and line 31400 (pension income amount: the lesser of $2,000
# and eligible pension income). Ontario has its own pension income amount.
# The 2026 and 2027 credit amounts are indexed from the published 2025 ones.
CREDITS = {
    2026: dict(age=9209, age_from=46434, on_pension=1795),
    2027: dict(age=9448, age_from=47639, on_pension=1833),
}
FED_PENSION = 2000


def calc_with_credits(year, g, rrsp=0, pre=0, other=0, age=None, pension=0):
    """Federal and Ontario tax with the age and pension income credits."""
    t = T[year]
    c = CREDITS[year]
    cpp = min(max(min(g, t['ympe']) - 3500, 0) * t['rate'], t['cmax'])
    cpp2 = min(max(min(g, t['yampe']) - t['ympe'], 0) * .04, t['c2max'])
    ei = min(min(g, t['eim']) * t['eir'], t['eimax'])
    base = cpp * t['base'] / t['rate']
    a = max(g + other - rrsp - pre - (cpp - base) - cpp2, 0)
    hi_start, hi_end = t['f'][2][0], t['f'][3][0]
    bpa = t['bmax'] if a <= hi_start else max(
        t['bmin'], t['bmax'] - (a - hi_start) * (t['bmax'] - t['bmin']) / (hi_end - hi_start))
    age_amount = 0 if age is None or age < 65 else max(
        0, c['age'] - .15 * max(0, a - c['age_from']))
    fed_pension = min(FED_PENSION, max(0, pension))
    on_pension = min(c['on_pension'], max(0, pension))
    fed = max(br(a, t['f']) - .14 * (bpa + base + ei + age_amount + fed_pension
                                     + min(t['cea'], g)), 0)
    b = max(br(a, t['o']) - .0505 * (t['ob'] + base + ei + on_pension), 0)
    v1 = .2 * max(b - t['s1'], 0) + .36 * max(b - t['s2'], 0)
    red = max(min(b + v1, 2 * t['red'] - (b + v1)), 0)
    return [round(x * 100) for x in (fed, b + v1 - red + ohp(a))]


if __name__ == '__main__':
    print('# age and pension credits: year, income, age, pension, fed, ont')
    for case in [(2026, 60000, 70, 40000), (2026, 60000, 60, 40000),
                 (2026, 60000, 70, 0), (2026, 95000, 70, 20000),
                 (2027, 60000, 70, 40000), (2027, 40000, 66, 12000),
                 (2026, 120000, 70, 50000)]:
        year, income, age, pension = case
        out = calc_with_credits(year, 0, other=income, age=age, pension=pension)
        print(f'  [{year}, {income*100}, {age}, {pension*100}, {out[0]}, {out[1]}],')
