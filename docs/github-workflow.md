# GitHub workflow

## Issues

Use a short, plain-language, sentence-case title for one piece of work. Aim for 80 characters or fewer. Describe the change for a Feature or the problem for a Bug. Use the team’s existing product names when they clarify the title. Don’t add an app-name prefix, priority, or issue number to the title; put metadata in GitHub’s fields. Never prefix titles with `Feature:`, `Bug:`, `[Feature]`, or `[Bug]`.

- `Add demo mode`
- `Beariscope fails to launch on macOS`

### Type

- **Bug:** Existing behavior is broken, unreliable, or incorrect.
- **Feature:** New functionality or an improvement. If the expected behavior is unclear, don’t assume it was a bug.

### Priority and effort

Use High, Medium, or Low. Rate each independently: an urgent fix can be easy, and polish can be hard.

| Rating | Priority: how much it matters | Effort: how much work it takes |
| --- | --- | --- |
| High | Core competition work is blocked, data is wrong or at risk, or a major workflow is unreliable. | Substantial investigation, broad architecture work, multiple integrations, or major uncertainty. |
| Medium | A meaningful problem or improvement that isn’t currently critical. | Several related changes or some investigation and coordination. |
| Low | Polish, small improvements, or ideas that can comfortably wait. | A straightforward, limited change. |

For an actionable issue, suggest both ratings. Use Medium if there’s no strong signal for High or Low. Preserve any priority or effort explicitly given by the requester. Rate priority by impact, not how strongly the note is worded. Rate each sub-issue on its own scope. For a parent that only organizes work, leave both blank. Don’t invent deadlines, estimates, milestones, assignees, or project status while drafting an issue.

### Scope and sub-issues

Combine duplicates. Split work only when the pieces are useful and can be implemented and reviewed independently. Use a parent Feature when multiple Features or Bugs contribute to one larger outcome, such as a picklist redesign with separate issues for crossing out and locking teams. Don’t create a parent just because issues touch the same screen.

### Body

For a Feature, explain the outcome and why it matters. For a Bug, say what happens, what should happen, and how to reproduce it if known. One sentence is enough for a small issue; omit the body if it adds nothing. Include acceptance criteria only when the expected outcome isn’t clear from the title and body. Include implementation notes only when the requester supplied them. Don’t add an empty section, placeholder, or a summary that simply repeats the title.

Don’t guess product or implementation decisions. If a decision changes the work and still needs an answer, add a short **Open question** rather than delaying the draft for clarification. Keep unrelated event logistics, scout training, and hardware out of the Bearings software tracker.

## Branch naming

- Tied to an issue: `<issue-number>-<issue-title>`, e.g. `93-add-a-demo-mode`.
- Not tied to an issue: `<title>`, e.g. `update-local-setup-guide`.

Lowercase the title, drop punctuation, and separate words with hyphens. Never add a type prefix like `feat/`, `fix/`, or `chore/`. Keep the name if the issue title later changes.

If the issue already has a linked branch, use it. Otherwise, open Development → Create a branch on the issue and keep GitHub’s suggested name. When creating a branch from the terminal, use the same naming pattern and start from `main` unless the work needs a different base.

Assign the issue to the contributor and move it to In Progress. Leave issues with draft PRs In Progress. Don’t change the shared Apps Tracker views or filters.

## Pull requests

Use `type(scope): description` for the title. Use `feat` for new functionality, `fix` for a bug, and `chore` for maintenance. Use the affected app or package as the scope.

- `feat(beariscope): add demo mode`
- `fix(bearimetric): preserve saved scouting sessions`
- `chore(workspace): scaffold new apps`

Say what changed and how it was tested. Add a screenshot or recording if it helps reviewers see a UI change. End with `Closes #93` when merging the PR should close that issue. Assign the PR to the contributor. Once it’s ready, move the issue to Waiting for Review if it didn’t move automatically.

Before review, test the change in the app when possible and run `melos run format`, `melos run analyze`, and `melos run test`. `melos run ci` runs the full validation sequence. Say what you couldn’t run. Address feedback on the same branch.

## Commit messages and squash merges

Use any clear commit message on a PR branch. The PR title still uses `type(scope): description`.

Bearings uses squash merges. After required checks and approvals, a lead merges the PR. When merging, check the squash commit subject and edit it if needed so the final commit on `main` follows [Git Commit Instructions](../.github/git-commit-instructions.md). Leave the contributor’s branch commits alone. Verify that any linked issue closed and moved to Done.
