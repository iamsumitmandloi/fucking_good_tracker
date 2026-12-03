import json, re, collections, sys
rows = json.load(open(sys.argv[1]))
ONE_OFF_ROWS_BY_ID = set()
def num(v):
    if v is None: return None
    v = str(v).strip().replace(',', '')
    if v == '': return None
    try: return float(v)
    except ValueError: return None
def s(v, n=None):
    if v is None: return None
    v = str(v).strip()
    if not v: return None
    return v[:n] if n else v
def hm(v):
    v = s(v)
    if not v: return None
    m = re.match(r'^(\d{1,2}):(\d{2})', v)
    return f'{int(m.group(1)):02d}:{m.group(2)}' if m else None
def cat_for(r):
    c = (s(r.get('category')) or '').lower().replace(' ', '_')
    label = (s(r.get('label')) or '').lower()
    note = (s(r.get('note')) or '').lower()
    if r['type'] != 'spend':
        return c or None
    if c in ('bills', 'one_off'): return c
    if c in ('subscription', 'home_repair'): return 'one_off'
    if re.search(r'one[- ]?off', note): return 'one_off'
    if c in ('cigarettes', 'smoking', 'tobacco'): return 'tobacco'
    if c == 'food':
        if re.search(r'zomato|swiggy', label): return 'food_delivery'
        if re.search(r'zepto|instamart|blinkit', label): return 'quick_commerce'
        if re.search(r'\btea\b|chai|coffee', label): return 'tea'
        if re.search(r'yakult|lahori|juice|drink', label): return 'drinks'
        return 'food_out'
    if c == 'groceries' and re.search(r'zepto|instamart|blinkit', label): return 'quick_commerce'
    return c or None
out, skipped = [], []
for r in rows:
    id_ = s(r.get('id')); date = s(r.get('date')); typ = s(r.get('type'))
    if not id_ or not date or not typ or not re.match(r'^\d{4}-\d{2}-\d{2}$', date):
        skipped.append(r.get('_row')); continue
    amt = num(r.get('amount_inr'))
    ev = {
        'id': id_[:128], 'date': date, 'type': typ,
        'time': hm(r.get('time')), 'end_time': hm(r.get('end_time')),
        'qty': num(r.get('qty')), 'unit': s(r.get('unit'), 32), 'label': s(r.get('label'), 500),
        'amount_inr': amt if typ == 'spend' else None,
        'category': cat_for(r),
        'approx': str(r.get('approx', '')).strip().upper() == 'TRUE',
        'source': (s(r.get('source'), 64) or 'sheet'),
        'note': s(r.get('note'), 1000),
    }
    out.append({k: v for k, v in ev.items() if v is not None})
json.dump(out, open(sys.argv[2], 'w'), ensure_ascii=False, separators=(',', ':'))
print('events', len(out), 'skipped rows', skipped)
# sanity: Nov 11-30 totals
sp = [e for e in out if e['type']=='spend' and '2026-11-11'<=e['date']<='2026-11-30']
oneoff = sum(e['amount_inr'] for e in sp if e.get('category') in ('bills','one_off'))
day = sum(e['amount_inr'] for e in sp if e.get('category') not in ('bills','one_off'))
cigs = sum(e.get('qty',1) for e in out if e['type']=='cigarette' and '2026-11-11'<=e['date']<='2026-11-30')
print('Nov spend total', round(oneoff+day,2), 'one-off', round(oneoff,2), 'day-to-day', round(day,2), 'cigs', cigs)
print('cats', collections.Counter(e.get('category') for e in out if e['type']=='spend').most_common())
