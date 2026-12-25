# Working on Wheeler

Read [CONTRIBUTING.md](CONTRIBUTING.md) before changing the repo.

## Prose

Apply these rules to all prose, including comments, docs, commit messages,
reviews, and replies.

- Write like a patch author on the Linux kernel mailing list (LKML). State the
  problem, explain the cause, and say how the change fixes it. Cut filler.
- Use plain words and active verbs. Name the code that does the work. Give
  exact limits and examples when they help.
- State the point directly. Avoid contrasting sentences and “not X, but Y”
  phrasing.
- Skip em dashes, en dashes, and semicolons in prose.
- Avoid words like “supplies”, “explicit”, “retained”, and “bounded”. Say what
  the caller passes, what the code keeps, or how much it accepts.

## Code

- Aim for simple, elegant code. Choose names and control flow that make the
  logic easy to follow, test, and maintain.
- Write comments in a literate style. Guide the reader through the reasoning.
  Explain why a step matters, what it assumes, and how it fits with the next
  step. Let the code describe routine operations.
- In every block you change, put a blank line between paragraphs of code.
  Keep related statements together. Start a new paragraph when the job changes.
- Test the behavior you change. For a bug fix, add a test that reproduces the
  failure. Run the relevant checks from the contributor guide.

## Commits

- Keep the branch easy to review. Give each commit one job and a short subject
  that says what changed. Explain why in the body.
- Keep the tests and docs for a change in the same commit. Separate unrelated
  cleanup. Make sure each commit builds and passes its checks.
- Review the diff before committing. Leave other people's changes alone.
