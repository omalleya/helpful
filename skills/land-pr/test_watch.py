import unittest

from watch import changes, summarize


def approval(**updates):
    return dict(dict(number=7, state='OPEN', viewerDidAuthor=True, isDraft=False,
                     isInMergeQueue=False, reviewDecision='APPROVED', mergeStateStatus='CLEAN',
                     headRefOid='a', baseRefName='main', baseRefOid='b', updatedAt='t',
                     reviewThreads={'nodes': [], 'pageInfo': {'hasNextPage': False}},
                     commits={'nodes': [{'commit': {'statusCheckRollup': {'state': 'SUCCESS'}}}]}),
                **updates)


class WatchTest(unittest.TestCase):
    def test_approval_is_not_sufficient(self):
        self.assertEqual(summarize(approval())['action'], 'candidate; verify policy')
        for update in [dict(isDraft=True), dict(viewerDidAuthor=False), dict(mergeStateStatus='DIRTY'),
                       dict(reviewDecision='REVIEW_REQUIRED'), dict(commits={'nodes': []}),
                       dict(reviewThreads={'nodes': [], 'pageInfo': {'hasNextPage': True}})]:
            with self.subTest(update=update):
                self.assertNotIn('candidate', summarize(approval(**update))['action'])

    def test_feedback_on_unchanged_head(self):
        before = {7: summarize(approval())}
        self.assertEqual(list(changes(before, before)), [])
        threads = {'nodes': [{'id': 'x', 'isResolved': False}], 'pageInfo': {'hasNextPage': False}}
        event, = changes(before, {7: summarize(approval(reviewThreads=threads))})
        self.assertEqual(event['action'], 'triage feedback')

    def test_queue_exit_requires_an_explicit_outcome(self):
        queued = {7: summarize(approval(isInMergeQueue=True))}
        for state, expected in [('OPEN', 'left queue; investigate'), ('CLOSED', 'closed'), ('MERGED', 'merged')]:
            event, = changes(queued, {7: summarize(approval(state=state))})
            self.assertEqual(event['action'], expected)
