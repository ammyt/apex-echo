# Apex Echo 3.8.0

- Choose user or system mode directly on Apex selectors and stores. Custom IEchoSelector implementations must implement userMode() and systemMode().
- Reuse eligible positive ID reads and isolate system fields from user results. Track system fills, fetched columns, hits and bypasses.
- Configure all five Flow actions independently. Existing actions with no execution mode use User Mode. Review required access before upgrading.
- Keep system-mode permissions separate from registry administration and the Account demo.
- Load parent data for registered native validation in a private dispatch cache, including validation entry conditions.
- Explore the execution contexts in the developer guide. Run the optional security lab from the full checkout.

# Apex Echo 3.6.3 · release candidate

- Inspect registry metadata from the console, trusted Apex or CI. Active errors, order collisions, inactive configuration problems and manual Flow reviews are distinct.
- Report Get Records schema, access, relationship and type errors separately. Selected fields and lookup keys now require read access in both providers.
- Resolve explicitly qualified names without guessing a namespace. Use standard Task and User fixtures for typed filter tests.
- Cache compiled change and prior-value variants by a three-bit key. Runtime performance is pending a fresh benchmark.

# Apex Echo 3.6.2 ·

- Simulate external trigger effects in tests with per-session hooks and field defaults.
- Assert stored records, execution counts and order. Inspect nested action history and enforce explicit resource budgets.
- Separate read-only validation from action dispatch, skip unused contexts and dynamic variant handling for simple formulas, share eligible batches and group direct parent comparisons.
- Add a resumable validation benchmark with isolated jobs, a baseline generator and regression tests.

The release combines the planned 3.6.1 and 3.6.2 changes. Echo.trace() continues returning action names. Use db.history for structured events. Native tracing is available only in Apex tests.
