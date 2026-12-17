"""Exercise sidebar lifecycle and switching against real, isolated tmux panes."""

import json
import os
from pathlib import Path
import pty
import re
import select
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('tmux') and shutil.which('fzf'), 'tmux and fzf are required')
class SidebarTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix='sidebar-test-', dir='/tmp')
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.socket = str(self.root / 'socket')
        self.env = dict(os.environ, XDG_CONFIG_HOME=str(self.root / 'config'),
                        XDG_CACHE_HOME=str(self.root / 'cache'), TMPDIR=str(self.root),
                        SHELL='/bin/sh', TERM='xterm-256color')
        for key in ('TMUX', 'TMUX_PANE', 'HELPFUL_SWITCHER_RUNTIME', 'HELPFUL_SWITCHER_MODE',
                    'HELPFUL_SWITCHER_SOURCE_DIR', 'HELPFUL_SWITCHER_STYLE'):
            self.env.pop(key, None)
        self.work = self.tm('-f', '/dev/null', 'new-session', '-d', '-s', 'source',
                            '-x', '160', '-y', '45', '-c', str(self.root),
                            '-P', '-F', '#{pane_id}', '/bin/sh')
        self.addCleanup(subprocess.run, ['tmux', '-S', self.socket, 'kill-server'],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.env['TMUX'] = self.tm('display-message', '-p', '#{socket_path},#{pid},0')
        self.client_fd = None

    def tm(self, *args):
        return subprocess.check_output(['tmux', '-S', self.socket, *args],
                                       env=self.env, text=True).strip()

    def sidebar(self, window='source:0'):
        rows = self.tm('list-panes', '-t', window, '-F', '#{pane_id}\t#{?@helpful_sidebar,1,0}')
        return next((row.split('\t')[0] for row in rows.splitlines() if row.endswith('\t1')), None)

    def control(self, action, target=None, client=''):
        subprocess.run(['bash', str(ROOT / 'session-switcher.sh'), '--sidebar-' + action,
                        target or self.work, client], env=self.env, check=True,
                       capture_output=True, timeout=8)

    def wait(self, condition):
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if self.client_fd is not None and select.select([self.client_fd], [], [], 0)[0]:
                os.read(self.client_fd, 65536)
            if condition():
                return
            time.sleep(.05)
        self.fail('Timed out waiting for sidebar behavior')

    def active(self, pane):
        return self.tm('display-message', '-p', '-t', pane, '#{pane_active}') == '1'

    def test_toggle_focus_leave_and_close_preserve_work_pane(self):
        self.control('toggle')
        sidebar = self.sidebar()
        self.assertIsNotNone(sidebar)
        self.wait(lambda: 'source' in self.tm('capture-pane', '-p', '-t', sidebar))
        self.assertTrue(self.active(sidebar))
        self.tm('send-keys', '-t', sidebar, 'Tab')
        self.wait(lambda: self.active(self.work))
        self.assertEqual(self.sidebar(), sidebar)
        self.control('focus')
        self.assertTrue(self.active(sidebar))
        self.assertEqual(len(self.tm('list-panes', '-t', 'source:0').splitlines()), 2)
        self.tm('send-keys', '-t', sidebar, 'Escape')
        self.wait(lambda: self.sidebar() is None)
        self.assertTrue(self.active(self.work))
        self.control('toggle')
        self.control('toggle')
        self.assertIsNone(self.sidebar())
        self.assertEqual(self.tm('list-panes', '-t', 'source:0', '-F', '#{pane_id}'), self.work)

    def attach(self):
        pid, fd = pty.fork()
        if pid == 0:
            os.execvpe('tmux', ['tmux', '-S', self.socket, 'attach-session', '-t', 'source'], self.env)
        self.client_fd = fd

        def cleanup():
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.waitpid(pid, 0)
            os.close(fd)
        self.addCleanup(cleanup)
        self.wait(lambda: bool(self.tm('list-clients', '-F', '#{client_name}')))
        return self.tm('list-clients', '-F', '#{client_name}')

    def test_enter_switches_to_work_pane_and_keeps_source_sidebar_alive(self):
        destination = self.tm('new-session', '-d', '-s', 'destination', '-c', str(self.root),
                              '-P', '-F', '#{pane_id}', '/bin/sh')
        client = self.attach()
        self.control('toggle', destination, client)
        destination_sidebar = self.sidebar('destination:0')
        self.assertTrue(self.active(destination_sidebar))
        self.control('toggle', self.work, client)
        sidebar = self.sidebar()
        self.assertEqual(self.tm('list-clients', '-F', '#{session_name}'), 'source')
        self.wait(lambda: 'destination' in self.tm('capture-pane', '-p', '-t', sidebar))
        self.tm('send-keys', '-t', sidebar, '/')
        self.tm('send-keys', '-t', sidebar, '-l', 'destination')
        def filtered_destination():
            screen = self.tm('capture-pane', '-p', '-t', sidebar)
            return 'search' in screen and re.search(r'^\s*\d+\s+destination', screen, re.MULTILINE) and 'source' not in screen
        self.wait(filtered_destination)
        self.tm('send-keys', '-t', sidebar, 'Enter')
        self.wait(lambda: self.tm('list-clients', '-F', '#{session_name}') == 'destination'
                  and self.active(destination))
        self.assertTrue(self.active(destination), self.tm('list-panes', '-t', 'destination:0', '-F',
                        '#{pane_id} active=#{pane_active} sidebar=#{@helpful_sidebar}'))
        self.assertEqual(self.sidebar('source:0'), sidebar)
        self.assertEqual(self.sidebar('destination:0'), destination_sidebar)

    def test_sidebar_is_excluded_from_agent_status_preview_and_session_path(self):
        self.control('toggle')
        sidebar = self.sidebar()
        self.wait(lambda: 'source' in self.tm('capture-pane', '-p', '-t', sidebar))
        record = json.dumps({'state': 'waiting'})
        self.tm('set-option', '-p', '-t', sidebar, '@helpful_agent_claude', record)
        snapshot = subprocess.check_output(['python3', str(ROOT / 'agent-state.py'), '--snapshot'],
                                           env=self.env, text=True).strip()
        self.assertEqual(snapshot, 'source\t-\t-')
        result = subprocess.check_output(['bash', str(ROOT / 'session-switcher.sh'), '--json'],
                                         env=self.env, text=True)
        self.assertEqual(Path(json.loads(result)[0]['path']).resolve(), self.root.resolve())
        preview = subprocess.check_output(['bash', str(ROOT / 'session-switcher.sh'), '--preview', 'source'],
                                          env=dict(self.env, HELPFUL_SWITCHER_STYLE='classic'), text=True)
        self.assertIn('pane 1/1', preview)


if __name__ == '__main__':
    unittest.main()
