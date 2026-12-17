# Contributing

This is an experimental research archive for a university module. It is not a clinical product, and a contribution
that makes it look more certain than the evidence supports will be rejected even if the code is correct.

## Before you change data

- Every row you add needs a source you actually opened: the URL, the section, and the sentence. A class statement
  is not a pair statement, and a combination label is not evidence for the standalone drugs.
- Never turn "we did not find a named statement" into a documented absence. An absence record means a search was
  made and the result was recorded, with its source.
- Keep old values. If you regrade a row, the previous grade goes in the row's own fields and in `audit/`.
- No row is deleted for want of a quoted sentence. A doubtful lead stays in the graph, with the document it names, and deleting it is worse than keeping it.

## Before you change code

- Run `NEO4J_PASSWORD=... python3 scripts/verify_release.py` and make sure it stays at 11 checks, 11 passed, with
  Docker reported as not executed rather than passed. Add `--with-proof` to replay the loader twice and refresh
  the idempotency proof.
- If you change a count, the number in the documents must come from `scripts/make_docs.py`, never typed.
- New queries belong in `queries/`, with the parameters declared at the top of the file.
- Keep the end-user path read-only and typed: the CLI uses the Bolt driver, not text parsing.

## Style

Plain words. Say what a number means. If a result is uncertain, say so in the output rather than in a comment
nobody reads.
