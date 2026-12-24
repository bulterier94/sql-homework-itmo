"""Демо бронирования P5-A. Нужны Python и запущенный сервис db из Compose."""
import argparse
from pathlib import Path
import subprocess

SQL = """
INSERT INTO booking (booking_code, user_id, room_id, start_at, end_at)
SELECT 'P5-app-' || txid_current(), u.user_id, r.room_id,
       :'start_at'::timestamptz, :'end_at'::timestamptz
FROM room r CROSS JOIN app_user u
WHERE r.room_code = 'P5-A' AND lower(u.email) = 'p5@example.test'
RETURNING booking_code;
"""

def reserve(start, end, local=False):
    """Вернуть код брони или None для пересечения активных броней."""
    command = [] if local else [
        'docker', 'compose', 'exec', '-T', '-e', 'PGCLIENTENCODING=UTF8', 'db'
    ]
    command += ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose',
                '-v', 'start_at=' + start, '-v', 'end_at=' + end]
    if not local:
        command += ['-U', 'app', '-d', 'coworking']

    # psql экранирует значения через :'имя'. Один INSERT выполняется атомарно.
    result = subprocess.run(command, cwd=Path(__file__).resolve().parent,
                            input=SQL, capture_output=True, text=True, encoding='utf-8')
    if result.returncode:
        # Диагностика хранится отдельно от строк RETURNING.
        if '23P01:' in result.stderr and 'booking_no_overlap' in result.stderr:
            return None
        raise RuntimeError(result.stderr.strip() or f'Код завершения {result.returncode}')
    code = result.stdout.strip()
    if not code:
        raise RuntimeError('Сначала запусти python queries/05/run.py')
    return code


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Бронирование P5-A')
    parser.add_argument('--start', default='2032-03-02 10:30+00')
    parser.add_argument('--end', default='2032-03-02 11:30+00')
    parser.add_argument('--local', action='store_true', help='Использовать локальный psql с переменными PG*')
    args = parser.parse_args()
    try:
        code = reserve(args.start, args.end, args.local)
    except (OSError, RuntimeError) as error:
        raise SystemExit(str(error))
    print(f'Бронь создана. Код {code}' if code else 'Комната уже занята. Выбери другое время.')
