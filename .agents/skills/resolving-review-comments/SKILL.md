---
name: resolving-review-comments
description: Resolve GitHub pull-request review comments end to end — read every thread, verify each finding against the code, fix the valid ones, reply with what changed, and resolve the thread. Use whenever a PR has review comments, Copilot findings, or a reviewer asks for changes, even if the user just says "cek PR", "review-nya", or "resolve comments".
---

# Resolving review comments

Work through every review thread on the open PR for the current branch. A thread is only resolved after its finding is either fixed and pushed, or answered with evidence for why it does not apply.

## 1. Read every thread

```powershell
gh pr view --json number,headRefOid,url
gh api graphql -f query='query($owner:String!,$name:String!,$n:Int!){repository(owner:$owner,name:$name){pullRequest(number:$n){reviewThreads(first:100){nodes{id isResolved path line comments(first:20){nodes{author{login} body}}}}}}}' -F owner=<owner> -F name=<repo> -F n=<pr>
```

Read the review overview too (`gh api repos/<owner>/<repo>/pulls/<pr>/reviews`). Do not rely on the summary alone: open the file and the lines each thread names.

## 2. Classify before touching code

For each finding decide: **valid**, **already fixed**, or **wrong**. Verify with the real source and the framework docs, not memory. If the finding says a call is missing, search the whole repo for that call. If it claims data loss, check the actual data format. Reply with evidence when you disagree; never silently resolve a wrong finding.

## 3. Fix in one coherent change

Group the valid findings, make the smallest complete fix, and keep the repo's conventions. Follow the project's build rules (read AGENTS.md/CLAUDE.md): do not run cargo after every edit; one gate before pushing, and subagents do not run builds.

If a fix needs a migration, a startup hook, or a compatibility fallback, do it fully; a partial fix is a new finding.

## 4. Reply, then resolve

Reply to the thread with what changed and the commit, then resolve it through GraphQL:

```powershell
# reply
gh api graphql -f query='mutation($id:ID!,$body:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:$id,body:$body}){comment{id}}}' -F id=<thread-id> -F body="Fixed in <sha>: <one sentence>."

# resolve
gh api graphql -f query='mutation($id:ID!){resolveReviewThread(input:{threadId:$id}){thread{isResolved}}}' -F id=<thread-id>
```

Resolve only threads that are fixed or answered. Leave a thread open when the fix is still pending.

## 5. Gate and report

Run the project's single verification gate after integrating everything (affected tests, not per edit), push, then confirm the PR head and CI:

```powershell
git push origin HEAD
gh pr view --json headRefOid,mergeable
gh pr checks
```

Report which findings were fixed, which were disagreed with and why, and the gate result. If CI fails, read the failing log and fix it before claiming the review is resolved.
