# Apex Echo 3.6.2 · release candidate

- Simulate external trigger effects in tests with per-session hooks and field defaults.
- Assert stored records, execution counts and order. Inspect nested action history and enforce explicit resource budgets.
- Separate read-only validation from action dispatch, skip unused contexts and dynamic variant handling for simple formulas, share eligible batches and group direct parent comparisons.
- Add a resumable validation benchmark with isolated jobs, a baseline generator and regression tests.
- Historical website numbers remain labelled 3.6. A Salesforce build, regression run and timing measurements are pending.

The release combines the planned 3.6.1 and 3.6.2 changes. Echo.trace() continues returning action names. Use db.history for structured events. Native tracing is available only in Apex tests.
