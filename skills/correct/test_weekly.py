import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory

from weekly import check


class WeeklyAuditTest(unittest.TestCase):
    def test_concurrent_handoffs_and_interrupted_audit(self):
        with TemporaryDirectory() as root:
            folder = Path(root) / 'audits'
            today = date(2026, 1, 1)
            self.assertTrue(check(folder, today).startswith('due:'))
            self.assertFalse(folder.exists())
            with ThreadPoolExecutor(4) as pool:
                claims = list(pool.map(lambda _: check(folder, today, True), range(4)))
            self.assertEqual(sum(c.startswith('claimed:') for c in claims), 1)
            self.assertTrue(check(folder, today + timedelta(days=1)).startswith('due:'))

    def test_completed_report_defers_next_audit_for_seven_days(self):
        with TemporaryDirectory() as root:
            folder = Path(root)
            today = date(2026, 1, 1)
            (folder / f'{today}-correct.md').write_text('No repeated issues.')
            self.assertTrue(check(folder, today + timedelta(days=6), True).startswith('not due'))
            self.assertTrue(check(folder, today + timedelta(days=7), True).startswith('claimed:'))
