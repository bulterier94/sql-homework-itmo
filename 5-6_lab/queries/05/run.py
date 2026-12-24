"""Два постоянных psql. Блоки с ! запускаются до снятия блокировки."""
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent
command = ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=on', '-v', 'VERBOSITY=verbose']
if '--local' not in sys.argv:
    command = ['docker','compose','exec','-T','-e','PGCLIENTENCODING=UTF8','db',
               *command, '-U','app','-d','coworking']


class Session:
    def __init__(self):
        # Docker может доставить stderr после маркера __end__ из stdout.
        # Диагностика идёт в терминал. В разбор попадают только данные и SQLSTATE.
        self.p = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=None, text=True, encoding='utf-8')
        self.pid = int(self.query("SET statement_timeout='20s'; SELECT pg_backend_pid();")[0])

    def send(self, sql, expected_error=False):
        if expected_error:
            sql = "\\set ON_ERROR_STOP off\n" + sql
        self.p.stdin.write(sql + "\n\\echo __end__ :SQLSTATE\n\\set ON_ERROR_STOP on\n")
        self.p.stdin.flush()

    def receive(self):
        rows = []
        for line in self.p.stdout:
            line = line.strip()
            if line.startswith('__end__ '):
                return line.split()[1], rows
            rows.append(line)
        raise RuntimeError('\n'.join(rows) or 'psql stopped')

    def query(self, sql):
        self.send(sql)
        state, rows = self.receive()
        if state != '00000':
            raise RuntimeError(rows)
        return rows

    def wait_for_lock(self, other):
        deadline = time.monotonic()+10
        while time.monotonic() < deadline:
            if self.query(f'SELECT pg_backend_pid()=ANY(pg_blocking_pids({other.pid}));') == ['t']:
                return
            time.sleep(.025)
        raise RuntimeError('Блокировка не обнаружена')

    def close(self):
        self.p.stdin.close()
        self.p.wait(timeout=25)


def sql_file(name):
    return (ROOT / (name+'.sql')).read_text(encoding='utf-8')


def run(name, expected, level='READ COMMITTED', errors=()):
    print(f'\n{name} | {level}')
    sessions['A'].query(sql_file('reset'))
    for s in sessions.values():
        s.query("\\set level '" + level + "'\nSELECT 1;")
    values, codes = [], []

    def collect(side):
        state, rows = sessions[side].receive()
        if state != '00000':
            codes.append(state)
        else:
            values.extend(rows)
        print(f'  {side} {state}', ' | '.join(rows))

    pending = None
    blocks = re.split(r'^-- ([AB])(!?)$',sql_file(name),flags=re.M)
    for side, wait, sql in zip(blocks[1::3],blocks[2::3],blocks[3::3]):
        allow = (name=='deadlock' and 'BEGIN' not in sql and 'UPDATE' in sql
                 or name=='lost' and ':old_a+1' in sql or name=='exclude' and wait)
        sessions[side].send(sql, allow)
        if wait:
            blocker = 'B' if side=='A' else 'A'
            sessions[blocker].wait_for_lock(sessions[side])
            print(f'  {side} waits for {blocker} (pg_blocking_pids)')
            pending = side
        else:
            collect(side)
            if pending:
                collect(pending)
                pending = None
    if pending or values not in expected or codes != list(errors):
        raise RuntimeError(f'{name}: {values}, SQLSTATE={codes}')
    print('  PASS')


if __name__ == '__main__':
    sessions = {}
    try:
        for label in 'AB':
            sessions[label] = Session()
            print(label, sessions[label].pid)
        sessions['A'].query(sql_file('setup'))
        levels = ['READ UNCOMMITTED','READ COMMITTED','REPEATABLE READ','SERIALIZABLE']
        for level in levels:
            stable = level in levels[2:]
            run('read', [['10', '10' if stable else '11']], level)
            run('phantom', [['2', '2' if stable else '3']], level)
            run('lost', [['10','10','12' if stable else '11']], level, ['40001'] if stable else [])
        run('atomic', [['13']])
        run('deadlock', [['11','21'],['12','22']], errors=['40P01'])
        run('ordered', [[a,b,a,b,'13','23'] for a,b in [('P5-A','P5-B'),('P5-B','P5-A')]])
        run('locked', [['t','f','1']])
        run('exclude', [['1']], errors=['23P01'])
        print('\n17/17 PASS')
    finally:
        for session in sessions.values():
            session.close()
