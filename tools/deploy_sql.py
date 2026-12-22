"""Run the project's T-SQL scripts against SQL Server through pyodbc.

    python tools/deploy_sql.py sql/01_schema.sql sql/02_enhancements.sql ...

- Uses DB_CONNECTION from .env (credentials never appear on the command line).
- Splits each file on lines containing only GO, like sqlcmd/SSMS.
- With --skip-existing, a batch that CREATEs a table, view, type, function,
  procedure, trigger or rule that already exists is skipped instead of failing.
  This completes a database where 01_schema.sql was run only partly, without
  dropping or altering anything that is already there. Nothing is ever dropped.
- Prints one line per batch and stops at the first real error (exit code 1).
- With --show, result sets are printed too (used for tests/sql/*.sql).
"""
import os
import re
import sys

from dotenv import load_dotenv

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
load_dotenv(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), '.env'), override=True)

import pyodbc  # noqa: E402

GO = re.compile(r'^\s*GO\s*$', re.IGNORECASE | re.MULTILINE)
CREATE = re.compile(r'^\s*CREATE\s+(TABLE|VIEW|TYPE|FUNCTION|PROCEDURE|PROC|TRIGGER|RULE|UNIQUE\s+INDEX|INDEX)\s+'
                    r'(?:dbo\.)?\[?(\w+)\]?', re.IGNORECASE | re.MULTILINE)
ADD_CONSTRAINT = re.compile(r'^\s*ALTER\s+TABLE\s+\S+\s+ADD\s+CONSTRAINT\s+\[?(\w+)\]?', re.IGNORECASE)
USE = re.compile(r'^\s*USE\s+\[?(\w+)\]?\s*;?\s*$', re.IGNORECASE)


def strip_comments(sql):
    sql = re.sub(r'/\*.*?\*/', '', sql, flags=re.DOTALL)
    return re.sub(r'--[^\n]*', '', sql)


def exists(cur, kind, name):
    kind = kind.upper().split()[-1]
    if kind == 'TYPE':
        return cur.execute('SELECT 1 FROM sys.types WHERE is_user_defined = 1 AND name = ?', name).fetchone() is not None
    if kind == 'INDEX':
        return cur.execute('SELECT 1 FROM sys.indexes WHERE name = ?', name).fetchone() is not None
    return cur.execute("SELECT 1 FROM sys.objects WHERE name = ? AND schema_id = SCHEMA_ID('dbo')", name).fetchone() is not None


def print_rows(cur, rows):
    names = [d[0] for d in cur.description]
    cells = [['' if v is None else str(v) for v in row] for row in rows]
    widths = [min(60, max([len(n)] + [len(r[i]) for r in cells])) for i, n in enumerate(names)]
    print('    ' + ' | '.join(n.ljust(w) for n, w in zip(names, widths)))
    for r in cells:
        print('    ' + ' | '.join(c[:w].ljust(w) for c, w in zip(r, widths)))


def drain(cur, show=False):
    """Consume all result sets and messages; return the PRINT/RAISERROR messages."""
    messages = []
    while True:
        messages.extend(m[1] for m in (cur.messages or []))
        try:
            if cur.description is not None:
                rows = cur.fetchall()
                if show:
                    print_rows(cur, rows)
        except pyodbc.ProgrammingError:
            pass
        if not cur.nextset():
            break
    messages.extend(m[1] for m in (cur.messages or []))
    return messages


def run_file(conn, path, skip_existing, show=False):
    text = open(path, encoding='utf-8-sig').read()
    batches = [b for b in GO.split(text) if strip_comments(b).strip()]
    cur = conn.cursor()
    ran = skipped = 0
    for number, batch in enumerate(batches, 1):
        code = strip_comments(batch).strip()
        use = USE.match(code)
        if use:
            cur.execute('USE ' + '[' + use.group(1) + ']')
            continue
        match = CREATE.search(code)
        first_line = code.splitlines()[0][:90]
        if skip_existing and match and code.upper().startswith('CREATE') and exists(cur, match.group(1), match.group(2)):
            skipped += 1
            print('  skip  #%-3d %s (exists)' % (number, match.group(2)))
            continue
        added = ADD_CONSTRAINT.match(code)
        if skip_existing and added and exists(cur, 'CONSTRAINT', added.group(1)):
            skipped += 1
            print('  skip  #%-3d %s (exists)' % (number, added.group(1)))
            continue
        try:
            cur.execute(batch)
            for msg in drain(cur, show):
                text_msg = re.sub(r'\[[^\]]*\]', '', msg).strip()
                if text_msg and 'Changed database context' not in text_msg:
                    print('  info  #%-3d %s' % (number, text_msg[:160]))
            ran += 1
        except pyodbc.Error as exc:
            print('  FAIL  #%-3d %s' % (number, first_line))
            print('        ' + re.sub(r'\[[^\]]*\]', '', str(exc.args[1] if len(exc.args) > 1 else exc))[:600])
            return False
    print('  %s: %d batches run, %d skipped' % (path, ran, skipped))
    return True


def main(argv):
    skip_existing = '--skip-existing' in argv
    show = '--show' in argv
    files = [a for a in argv if not a.startswith('--')]
    if not files:
        print(__doc__)
        return 2
    conn_str = os.getenv('DB_CONNECTION')
    if not conn_str:
        print('DB_CONNECTION is not set (.env)')
        return 2
    # Start in master: 01_schema.sql creates the database if it does not exist.
    conn = pyodbc.connect(re.sub(r'DATABASE=[^;]*;?', 'DATABASE=master;', conn_str, flags=re.IGNORECASE),
                          autocommit=True, timeout=15)
    for path in files:
        print('== ' + path)
        if not run_file(conn, path, skip_existing, show):
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
