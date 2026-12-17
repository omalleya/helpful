"""Check weekly audit eligibility without opening session logs."""
import argparse
from datetime import date, timedelta
from pathlib import Path


def check(folder, today, claim=False):
    for age in range(7):
        day = today - timedelta(days=age)
        for suffix in ('correct', 'deep-audit'):
            report = folder / f'{day}-{suffix}.md'
            if report.is_file() and report.stat().st_size:
                return f'not due until {day + timedelta(days=7)}'

    marker = folder / f'.{today}-correct.claim'
    if claim:
        folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            marker.touch(mode=0o600, exist_ok=False)
        except FileExistsError:
            return 'already claimed today'
    elif marker.exists():
        return 'already claimed today'
    return f'{"claimed" if claim else "due"}: {folder / f"{today}-correct.md"}'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--claim', action='store_true')
    args = parser.parse_args()
    print(check(Path.home() / '.agents/audits', date.today(), args.claim))
