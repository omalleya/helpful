#!/usr/bin/env python3
"""Presentation for the optional modern fzf session switcher."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import unicodedata

RESET = '\033[0m'
MUTED = '\033[2m'
COLORS = {'working': '36', 'waiting': '31', 'done': '32', 'idle': '90'}
MARKS = {'working': '\uea77 ', 'waiting': '\ueaa2 ', 'done': '\ueab2 ', 'idle': '\ueb8a '}
LABELS = {'working': 'Working', 'waiting': 'Needs input', 'done': 'Finished', 'idle': 'Idle'}
AGENT_ICONS = {'claude': '\uec82', 'codex': '\uec81'}
STAGE_LABELS = {
    'unclassified': '\uec15 ',
    'in-progress': '\ueb2c  In progress',
    'self-review': '\uea70  Self-review',
    'in-review': '\uebb1  In review',
    'merged': '\uebb1  Merged',
    'experimental': '\uea79  Experimental',
}
STAGE_COLORS = {
    'unclassified': '93',
    'in-progress': '34',
    'self-review': '33',
    'in-review': '36',
    'merged': '38;2;173;149;233',
    'experimental': '35',
}
CI_MARKS = {'pending': ('\uea71  CI running', '33'), 'fail': ('\uea76  CI failed', '31'), 'pass': ('\ueab2  CI passed', '32')}
ANSI = re.compile(r'\x1b\[[0-9;?]*[a-zA-Z]')


def clean(value):
    return ''.join(c for c in str(value) if not unicodedata.category(c).startswith('C'))


def width(value):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in 'WF' else 1
               for c in ANSI.sub('', value))


def fit(value, limit):
    if width(value) <= limit:
        return value
    result = ''
    for char in value:
        if width(result + char) > max(0, limit - 1):
            break
        result += char
    return result + '…'


def color(value, code):
    return f'\033[{code}m{value}{RESET}'


def agents(session, verbose=False):
    parts = []
    for key, label in (('claude', 'Claude'), ('codex', 'Codex')):
        state = session.get(key)
        if state in MARKS:
            text = f'{AGENT_ICONS[key]}  {label} · {LABELS[state]}' if verbose else f'{AGENT_ICONS[key]}  {MARKS[state]}'
            parts.append(color(text, COLORS[state]))
    return '  '.join(parts)


def title(session):
    return clean(session.get('title') or session['pr'].get('title') or session['display'])


def write_json(path, value):
    temporary = path.with_name(f'{path.name}.{os.getpid()}')
    temporary.write_text(json.dumps(value))
    temporary.replace(path)


def share_snapshot(sessions):
    runtime = os.environ.get('HELPFUL_SWITCHER_RUNTIME')
    if not runtime:
        return
    folder = Path(runtime)
    titles_file = folder / 'titles.json'
    titles = json.loads(titles_file.read_text()) if titles_file.exists() else {}
    for session in sessions:
        session['title'] = titles.setdefault(session['name'], title(session))
    write_json(titles_file, titles)
    write_json(folder / 'sessions.json', sessions)


def metadata(session):
    stage = session['stage'] if session['stage'] in STAGE_LABELS else 'unclassified'
    parts = [color(STAGE_LABELS[stage], STAGE_COLORS[stage])]
    pr = session['pr']
    if pr.get('number'):
        code = '38;2;173;149;233' if pr['state'] == 'MERGED' else '31' if pr['state'] == 'CLOSED' else '90' if pr['isDraft'] else '32'
        parts.append(color('\uea64  PR #' + clean(pr['number']), code))
        if pr['state'] == 'OPEN' and pr.get('ci') in CI_MARKS:
            parts.append(color(*CI_MARKS[pr['ci']]))
    if session.get('ticket'):
        parts.append(MUTED + clean(session['ticket']) + RESET)
    if session.get('attached'):
        parts.append(MUTED + 'attached' + RESET)
    return f'{MUTED} · {RESET}'.join(parts)


def render_list(sessions):
    columns = int(os.environ.get('FZF_COLUMNS', '0'))
    if columns <= 0:
        try:
            with open('/dev/tty') as terminal:
                columns = os.get_terminal_size(terminal.fileno()).columns - 2
        except OSError:
            columns = shutil.get_terminal_size().columns - 2
    available = max(20, int(columns * .40) - 7)
    for index, session in enumerate(sessions, 1):
        status = agents(session)
        heading = fit(title(session), max(8, available - width(status) - 2))
        gap = ' ' * max(2, available - width(heading) - width(status))
        display = f'{MUTED}{index:2d}{RESET}  {heading}{gap}{status}\n    {metadata(session)}'
        # The unmodified session name remains fzf's identity and action target.
        sys.stdout.write(session['name'] + '\t' + display + '\0')


def tmux(*args):
    return subprocess.check_output(['tmux', *args], text=True).rstrip('\n')


def git_context(path):
    directory = Path(path)
    for root in (directory, *directory.parents):
        marker = root / '.git'
        try:
            if marker.is_dir():
                gitdir = marker
            elif marker.is_file():
                pointer = marker.read_text().strip()
                if not pointer.startswith('gitdir: '):
                    continue
                gitdir = root / pointer.removeprefix('gitdir: ')
            else:
                continue
            head = (gitdir / 'HEAD').read_text().strip()
            branch = head.removeprefix('ref: refs/heads/') if head.startswith('ref: refs/heads/') else 'detached ' + head[:12]
            return str(root), branch
        except OSError:
            continue
    return path, '—'


def render_preview(session, pane, index, count):
    path, command = tmux('display-message', '-p', '-t', pane,
                         '#{pane_current_path}\t#{pane_current_command}').split('\t', 1)
    root, branch = git_context(path)
    home = str(Path.home())
    short_path = '~' + path[len(home):] if path == home or path.startswith(home + '/') else path
    # Ten fixed lines stay visible while the live terminal output scrolls.
    header = [title(session), agents(session, True) or MUTED + 'No agent activity' + RESET, '',
              f'{color("Worktree", "36")}  {clean(Path(root).name)}',
              f'{color("Branch", "36")}    {clean(branch)}',
              f'{color("Path", "36")}      {clean(short_path)}', metadata(session),
              f'{session["windows"]} {"window" if session["windows"] == 1 else "windows"} · {count} panes', '',
              f'PANE {index}/{count} · {clean(command)}   [Tab →]']
    for line in header:
        print(' ' + line)
    content = tmux('capture-pane', '-ep', '-t', pane).splitlines()
    while content and not ANSI.sub('', content[-1]).strip():
        content.pop()
    print('\n'.join(content))


def main():
    if sys.argv[1] == 'cached-list':
        try:
            sessions = json.loads(Path(sys.argv[2]).read_text())
            live = set(tmux('list-sessions', '-F', '#{session_name}').splitlines())
            sessions = [session for session in sessions if session['name'] in live]
            share_snapshot(sessions)
            render_list(sessions)
        except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError):
            pass
        return
    if sys.argv[1] == 'restore':
        selected = Path(sys.argv[2])
        if selected.exists():
            name = selected.read_text()
            records = Path(sys.argv[3]).read_text().split('\0')
            for index, record in enumerate(records, 1):
                if record.split('\t', 1)[0] == name:
                    if index == int(os.environ.get('FZF_POS', '0')):
                        print('ignore')
                    else:
                        print(f'pos({index})')
                    return
        if not selected.exists():
            current = os.environ.get('HELPFUL_SWITCHER_CURRENT')
            records = Path(sys.argv[3]).read_text().split('\0')
            index = next((i for i, record in enumerate(records, 1)
                          if record.split('\t', 1)[0] == current), 1)
            print(f'pos({index})')
        else:
            print('ignore')
        return
    if sys.argv[1] == 'cached-preview':
        sessions = json.loads(Path(sys.argv[2]).read_text())
        session = next((s for s in sessions if s['name'] == sys.argv[3]), None)
        if session:
            render_preview(session, *sys.argv[4:7])
        return
    sessions = json.load(sys.stdin)
    if sys.argv[1] == 'list':
        snapshot = os.environ.get('HELPFUL_SWITCHER_SNAPSHOT')
        if snapshot:
            try:
                path = Path(snapshot)
                path.parent.mkdir(parents=True, exist_ok=True)
                write_json(path, sessions)
            except OSError:
                pass
        share_snapshot(sessions)
        render_list(sessions)
    elif sessions:
        render_preview(sessions[0], *sys.argv[2:5])


if __name__ == '__main__':
    main()
