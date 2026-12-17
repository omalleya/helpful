"""Read-only GitHub snapshots. Wait for a change without spending model turns."""
import argparse
import json
import subprocess
import time


FIELDS = '''
  number state isDraft viewerDidAuthor headRefOid baseRefName baseRefOid
  isInMergeQueue mergeStateStatus reviewDecision updatedAt
  reviewThreads(first: 100) { pageInfo { hasNextPage } nodes { id isResolved } }
  commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
'''


def gh(*args):
    return json.loads(subprocess.check_output(['gh', *args], timeout=45))


def summarize(pr):
    threads = pr['reviewThreads']
    unresolved = [t['id'] for t in threads['nodes'] if not t['isResolved']]
    commits = pr['commits']['nodes']
    rollup = commits[-1]['commit']['statusCheckRollup'] if commits else None
    checks = rollup['state'] if rollup else 'UNKNOWN'
    merge = pr['mergeStateStatus']
    review = pr['reviewDecision']
    if not pr['viewerDidAuthor']:
        action = 'not yours'
    elif pr['state'] != 'OPEN':
        action = pr['state'].lower()
    elif pr['isDraft']:
        action = 'draft'
    elif pr['isInMergeQueue']:
        action = 'queued'
    elif threads['pageInfo']['hasNextPage']:
        action = 'inspect remaining threads'
    elif unresolved or review == 'CHANGES_REQUESTED':
        action = 'triage feedback'
    elif merge in ('DIRTY', 'BEHIND'):
        action = 'inspect base'
    elif checks in ('FAILURE', 'ERROR'):
        action = 'diagnose checks'
    elif checks == 'SUCCESS' and review == 'APPROVED' and merge == 'CLEAN':
        action = 'candidate; verify policy'
    else:
        action = 'waiting or blocked'
    return dict(action=action, head=pr['headRefOid'], base=pr['baseRefName'],
                parent=pr['baseRefOid'], merge=merge, checks=checks, review=review,
                threads=unresolved, updated=pr['updatedAt'])


def snapshot(repo, number, previous):
    if number:
        ids = {number}
    else:
        prs = gh('pr', 'list', '-R', repo, '--author', '@me', '--state', 'open',
                 '--limit', '101', '--json', 'number')
        if len(prs) > 100:
            raise SystemExit('More than 100 open PRs; watch one PR by number.')
        ids = {int(pr['number']) for pr in prs} | set(previous)
    if not ids:
        return {}
    owner, name = repo.split('/')
    fields = '\n'.join(f'p{i}:pullRequest(number:{i}){{{FIELDS}}}' for i in sorted(ids))
    query = 'query($owner:String!,$name:String!){repository(owner:$owner,name:$name){' + fields + '}}'
    result = gh('api', 'graphql', '-f', 'query=' + query, '-f', 'owner=' + owner, '-f', 'name=' + name)
    if result.get('errors'):
        raise SystemExit('Incomplete GitHub response; recheck before acting.')
    items = result['data']['repository']
    return {i: summarize(items[f'p{i}']) for i in sorted(ids)}


def changes(before, after):
    for number, row in after.items():
        old = before.get(number)
        if row == old:
            continue
        if old and old['action'] == 'queued' and row['action'] not in ('queued', 'merged', 'closed'):
            row = dict(row, action='left queue; investigate')
        yield dict(number=number, **row)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('number', nargs='?', type=int)
    parser.add_argument('--wait', type=int, default=0, help='minutes until timeout, or exit on first change')
    args = parser.parse_args()
    if args.number is not None and args.number < 1 or not 0 <= args.wait <= 60:
        parser.error('Use a positive PR number and 0–60 minutes.')
    repo = gh('repo', 'view', '--json', 'nameWithOwner')['nameWithOwner']
    before = snapshot(repo, args.number, {})
    print(json.dumps(dict(repo=repo, initial=list(changes({}, before)))), flush=True)
    if not args.wait or args.number and before[args.number]['action'] in ('merged', 'closed', 'not yours'):
        return
    deadline = time.monotonic() + args.wait * 60
    while time.monotonic() < deadline:
        time.sleep(max(0, min(60, deadline - time.monotonic())))
        delta = list(changes(before, snapshot(repo, args.number, before)))
        if delta:
            print(json.dumps(dict(repo=repo, changed=delta)))
            return
    print('Watch expired without a change; monitoring stopped.')


if __name__ == '__main__':
    main()
