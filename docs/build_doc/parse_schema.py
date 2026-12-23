import re, json, sys
src = open('/root/pro_database/postoffice_flask/sql/01_schema.sql', encoding='utf-8').read() + '\n' + \
      open('/root/pro_database/postoffice_flask/sql/02_enhancements.sql', encoding='utf-8').read()
tables = {}
for m in re.finditer(r'CREATE TABLE (?:dbo\.)?(\w+)\s*\((.*?)\)\s*;?\s*\n\s*GO', src, re.S):
    name, body = m.group(1), m.group(2)
    if name in tables: continue
    # split on commas at depth 0
    parts, depth, cur = [], 0, ''
    for ch in body:
        if ch == '(': depth += 1
        if ch == ')': depth -= 1
        if ch == ',' and depth == 0:
            parts.append(cur); cur = ''
        else: cur += ch
    parts.append(cur)
    cols, cons = [], []
    for p in parts:
        p = ' '.join(p.split())
        if not p: continue
        if p.upper().startswith('CONSTRAINT') or p.upper().startswith('PRIMARY') or p.upper().startswith('INDEX'):
            cons.append(p)
        else:
            mm = re.match(r'\[?(\w+)\]?\s+(.*)', p)
            colname, rest = mm.group(1), mm.group(2)
            inline = None
            ci = re.search(r'\bCONSTRAINT\b', rest)
            if ci:
                inline = rest[ci.start():]; rest = rest[:ci.start()].strip()
                cons.append(inline)
            null = 'NOT NULL' if 'NOT NULL' in rest.upper() else 'NULL'
            typ = re.sub(r'\s+(NOT NULL|NULL)\b.*$', '', rest, flags=re.I).strip()
            dflt = re.search(r'DEFAULT\s+(.*)$', inline or '', re.I)
            cols.append(dict(name=colname, type=typ, null=null, default=dflt.group(1) if dflt else ''))
    tables[name] = dict(cols=cols, cons=cons)
json.dump(tables, open('schema.json','w',encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(tables), list(tables))
for t,v in tables.items(): print(t, len(v['cols']), len(v['cons']))
