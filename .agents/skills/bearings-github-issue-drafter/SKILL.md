---
name: bearings-github-issue-drafter
description: Convert rough Bear Metal Apps notes or bullet points into clean, copy-paste-ready GitHub issue drafts for the Bearings repository. Use when the user provides one or more informal ideas, bugs, or desired changes and wants them triaged into Bug/Feature issues with priority and effort ratings, concise titles, useful bodies, and parent-child relationships when appropriate.
---

# Bearings GitHub Issue Drafter

1. Read [the Issues section of the GitHub workflow guide](../../../docs/github-workflow.md#issues) from the current Bearings checkout before drafting. It is the source of truth for titles, bodies, issue types, priority, effort, and sub-issues.
2. Turn the supplied notes into copy-paste-ready drafts. Merge duplicates and split or group work only as described in the guide. Don’t invent details. When a decision materially affects the work, include an **Open question** instead of guessing.
3. Return drafts only unless the user explicitly asks you to post them. Don’t assume an assignee or project status.

## Output format

Start with `# GitHub Issue Drafts`. For each issue, return:

- A level-two heading with the exact issue title (no type prefix).
- **Type**, **Priority**, and **Effort** on separate lines. Omit Priority and Effort for purely organizational parents.
- **Parent** for a sub-issue, and **Assignee** only if explicitly provided.
- `### Body` followed by a fenced Markdown block containing the issue body. If there is nothing to add, use `_No body needed._` instead; this is not text to post.

Put parents first and their children directly below them. Order remaining drafts by priority, highest first. If a note belongs outside the software tracker, put it under `# Not Software Issues` with a short reason. Don’t add a summary table.
