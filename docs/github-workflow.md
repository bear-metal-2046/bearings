# GitHub workflow

## Issues

Use a short title that says what to add or what’s broken. Use the GitHub type, app labels, and Apps Tracker fields for metadata instead of putting it in the title.

Examples of issue titles:

- `Add demo mode`
- `Beariscope fails to launch on macOS`

Never prefix an issue title with `Feature:`, `Bug:`, `[Feature]`, or `[Bug]`. Set the issue type separately in GitHub.

For a feature, explain what should change and why. For a bug, describe what happens, what should happen, and how to reproduce it if known. Keep the body short when the title already explains the work. Use Bug or Feature for type; rate Priority and Effort separately when applicable.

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
