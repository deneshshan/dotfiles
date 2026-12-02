#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

repo="__REPO__"
pr="__PR__"
reviewed_sha="__SHA__"

head_sha=$(gh pr view "$pr" --repo "$repo" --json headRefOid --jq .headRefOid)
if [[ "$head_sha" != "$reviewed_sha" ]]; then
  echo "PR head moved to $head_sha since $reviewed_sha was reviewed. Re-run /automultireview." >&2
  exit 1
fi

review_id=$(jq '.body = "Changes requested:" | del(.file_comments)' github_review.json \
  | gh api --method POST "repos/$repo/pulls/$pr/reviews" --input - --jq .node_id)

jq -c '.file_comments[]?' github_review.json | while read -r comment; do
  gh api graphql --silent \
    -f query='mutation($review: ID!, $path: String!, $body: String!) {
      addPullRequestReviewThread(input: {
        pullRequestReviewId: $review, path: $path, body: $body, subjectType: FILE
      }) { thread { id } }
    }' \
    -f review="$review_id" \
    -f path="$(jq -r .path <<<"$comment")" \
    -f body="$(jq -r .body <<<"$comment")"
done

jq -c '.[]' github_replies.json | while read -r reply; do
  gh api graphql --silent \
    -f query='mutation($review: ID!, $thread: ID!, $body: String!) {
      addPullRequestReviewThreadReply(input: {
        pullRequestReviewId: $review, pullRequestReviewThreadId: $thread, body: $body
      }) { comment { id } }
    }' \
    -f review="$review_id" \
    -f thread="$(jq -r .thread_id <<<"$reply")" \
    -f body="$(jq -r .body <<<"$reply")"
done

gh api graphql --silent \
  -f query='mutation($review: ID!) {
    submitPullRequestReview(input: { pullRequestReviewId: $review, event: COMMENT }) {
      pullRequestReview { id }
    }
  }' \
  -f review="$review_id"

echo "Review submitted: https://github.com/$repo/pull/$pr/files"
