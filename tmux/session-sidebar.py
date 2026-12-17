#!/usr/bin/env python3
"""Manage a per-window session switcher pane without replacing work panes."""

import os
from pathlib import Path
import shlex
import subprocess
import sys

HERE = Path(__file__).resolve().parent
MARKER = '@helpful_sidebar'


def tmux(*args):
    return subprocess.check_output(['tmux', *args], text=True).strip()


def panes(window):
    rows = tmux('list-panes', '-t', window, '-F',
                '#{pane_id}\t#{?@helpful_sidebar,1,0}\t#{pane_active}').splitlines()
    return [dict(zip(('id', 'sidebar', 'active'), row.split('\t'))) for row in rows]


def work_pane(window, preferred=None):
    work = [p for p in panes(window) if p['sidebar'] != '1']
    return next((p['id'] for p in work if p['id'] == preferred), None) or next(
        (p['id'] for p in work if p['active'] == '1'), None) or (work[0]['id'] if work else None)


def sidebar_work(pane):
    window = tmux('display-message', '-p', '-t', pane, '#{window_id}')
    preferred = tmux('show-options', '-pqv', '-t', pane, '@helpful_sidebar_work')
    return work_pane(window, preferred)


def sync_path(pane):
    work = sidebar_work(pane)
    if work:
        path = tmux('display-message', '-p', '-t', work, '#{pane_current_path}')
        tmux('set-option', '-p', '-t', pane, '@helpful_sidebar_path', path)


def leave(pane):
    work = sidebar_work(pane)
    if work:
        tmux('select-pane', '-t', work)


def toggle(target, client, focus_only=False):
    window = tmux('display-message', '-p', '-t', target, '#{window_id}')
    lock = 'helpful-sidebar-' + window
    tmux('wait-for', '-L', lock)
    try:
        existing = next((p['id'] for p in panes(window) if p['sidebar'] == '1'), None)
        if existing:
            if focus_only:
                tmux('set-option', '-p', '-t', existing, '@helpful_sidebar_client', client)
                tmux('select-pane', '-t', existing)
            else:
                if tmux('display-message', '-p', '-t', existing, '#{pane_active}') == '1':
                    leave(existing)
                tmux('kill-pane', '-t', existing)
            return
        work = work_pane(window, target)
        if not work:
            raise ValueError('No work pane available for the sidebar.')
        width = int(tmux('display-message', '-p', '-t', work, '#{window_width}'))
        if width < 60:
            raise ValueError('The sidebar needs a window at least 60 columns wide.')
        path = tmux('display-message', '-p', '-t', work, '#{pane_current_path}')
        command = shlex.join(['python3', str(HERE / 'session-sidebar.py'), 'run', work, client])
        pane = tmux('split-window', '-h', '-b', '-f', '-l', str(min(48, width // 3)),
                    '-t', work, '-c', path, '-P', '-F', '#{pane_id}', command)
        tmux('set-option', '-p', '-t', pane, MARKER, '1')
    finally:
        tmux('wait-for', '-U', lock)


def run(work, client):
    pane = os.environ['TMUX_PANE']
    for option, value in ((MARKER, '1'), ('@helpful_sidebar_work', work),
                          ('@helpful_sidebar_client', client), ('remain-on-exit', 'off')):
        tmux('set-option', '-p', '-t', pane, option, value)
    sync_path(pane)
    env = dict(os.environ, HELPFUL_SWITCHER_MODE='sidebar', HELPFUL_SWITCHER_STYLE='modern')
    try:
        return subprocess.call(['bash', str(HERE / 'session-switcher.sh')], env=env)
    finally:
        try:
            if tmux('display-message', '-p', '-t', pane, '#{pane_active}') == '1':
                leave(pane)
        except subprocess.CalledProcessError:
            pass  # The window or sidebar may already have been closed.


def switch_session(name, pane):
    client = tmux('show-options', '-pqv', '-t', pane, '@helpful_sidebar_client')
    clients = tmux('list-clients', '-F', '#{client_name}').splitlines()
    if not client or client not in clients:
        raise ValueError('Focus the sidebar with prefix + g from an attached client first.')
    window = tmux('display-message', '-p', '-t', '=' + name + ':', '#{window_id}')
    work = work_pane(window)
    if not work:
        raise ValueError('The destination session has no work pane.')
    tmux('switch-client', '-c', client, '-t', '=' + name)
    tmux('select-pane', '-t', work)


def main():
    action, *args = sys.argv[1:]
    if action in ('toggle', 'focus'):
        toggle(args[0], args[1] if len(args) > 1 else '', focus_only=action == 'focus')
    elif action == 'run':
        return run(*args)
    elif action == 'switch':
        switch_session(*args)
    elif action == 'leave':
        leave(*args)
    elif action == 'sync':
        sync_path(*args)
    else:
        raise ValueError('Unknown sidebar action: ' + action)
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (subprocess.CalledProcessError, ValueError) as error:
        message = 'Session sidebar: ' + str(error)
        print(message, file=sys.stderr)
        subprocess.run(['tmux', 'display-message', message], capture_output=True)
        sys.exit(1)
