# Apex Echo · cache matrix

Install the framework and `examples/account-intake` first. The native validation checks use the Account trigger supplied by the demo.

Run from the root of the Git project against your isolated Echo development org. Requires Python 3.9+, Salesforce CLI, and permission to deploy tests, run Apex and manage your own debug logging. No pip dependencies. The optional Metadata API package stays outside force-app and adds only one test class. It will participate in org-wide test runs while installed.

## Run

```bash
sf project deploy start --metadata-dir benchmarks/cache35/metadata --single-package --wait 20
python3 benchmarks/cache35/run.py --runs 1 --output benchmark-results/smoke
xdg-open benchmark-results/smoke/report.html
```

Both commands use your default target. To specify a different org, append the same -o YOUR_ALIAS to both the deploy command and Python invocation. If user discovery is unavailable, pass --user-id 005... with the ID of the CLI user. Leave the Developer Console closed for consistent logging.

For a comparison with less timing noise, run three complete rounds on the same org under similar load.

```bash
python3 benchmarks/cache35/run.py --runs 3 --output benchmark-results/median
xdg-open benchmark-results/median/report.html
```

The runner uses only the authenticated sf CLI. It reuses an active USER_DEBUG trace unchanged or creates its own low-verbosity debug level and trace for the current user for up to 30 minutes per run. It attempts to remove only its own trace and level when the tests finish. Existing traces are untouched. A forced interruption may leave its settings until expiry. Salesforce retains debug logs. No raw logs are written locally. Warnings include the affected IDs if cleanup fails.

## What runs

There are 36 isolated Apex test methods in one class, covering native and in-memory writes, caching on and off, 1/50/200 child Accounts and 5/10/25 distinct unconditional rules. Each test assigns up to ten parents in round-robin order. It overrides test-visible routes only inside that test. There are no CMDT writes. Native DML is test data. No production service or cache code is changed.

1. Five reads of the same child IDs use Name, ParentId and overlapping projections. Both providers begin with a cleared record cache. This isolates incremental field loading. With ordinary readable fields the expected native SOQL counts are 5 off and 2 on. There are no rules evaluated during the reads.
2. After clearing entries and counters again, one bulk update changes every child's Name. The validation formulas use Parent.Name, Parent.BillingCity and Parent.Phone with unique nonmatching values. All rules should run. With no other automation, expected native SOQL is one per rule when off and one total when on. The memory path should use zero SOQL and DML. These are hypotheses. The report uses observed numbers only.

Validation includes formula compilation, which is intentionally inside the measured operation. The selector phase runs first, so schema and runtime caches may already be warm. The exercise measures the v3.5 switch as a whole, including parent prefetch. It is not a general performance claim about all Flow, Apex or database workloads. Tests assert returned counts, action count, saved data and memory isolation. No timing threshold can fail a test. Native org automation outside the registry may add work.

## Results and recovery

- report.html is a self-contained dashboard. Select phase, size, rule count and metric. It shows the median for each successful group. A missing result appears as a dash.
- samples.csv contains two phase rows per completed case, with CPU and elapsed milliseconds, signed heap delta in bytes, actual query and DML counts, rows and cache counters. testMs includes setup and both operations and repeats on both rows. Do not sum those values. Heap delta can be negative and is not peak heap.
- results.json contains the raw measurements, job IDs and failure details. Review test errors before sharing. Only successful cases with complete logs contribute to medians.
- Missing log entries can occur if trace settings suppress ERROR messages, logs are truncated or expired, or storage is full. The runner exits with status 2 when cases are incomplete. Check your user trace, then rerun the benchmark if logs were never captured.
- For a collection failure or timeout after submission, reuse the printed job ID with python3 benchmarks/cache35/run.py --job 707... . Repeat --job for additional IDs. This mode does not start tests or change trace settings. It requires the original logs to still be available.
- Allow time for 36 individual log downloads per run. Do not compare results from different debug verbosity levels. For tiny timings, compare repeated samples and avoid ratios with a zero denominator.
