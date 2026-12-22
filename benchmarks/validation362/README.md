# Validation benchmark · 3.6.2

Install the framework and `examples/account-intake` first. The native validation checks use the Account trigger supplied by the demo.

Use an isolated development org with the Echo Account trigger and the example fields. Close Developer Console and let verbose debug flags expire. Python 3.9+ and an authenticated Salesforce CLI are required. The optional test class adds 42 methods to org-wide test runs. Keep it out of production.

## Before upgrading (optional)

For a paired comparison, start with the branded 3.6.0 code on the same org. Run from the new project root. This generates a benchmark without the new profiling APIs.

```bash
python3 benchmarks/validation362/run.py -o dev --deploy --baseline --runs 3
```

## After upgrading

Deploy force-app first. The default matrix runs both providers with 200 rows and 25 rules sharing ten parents. It measures OFF, BASIC and DETAILED separately. Use the same CLI alias throughout.

```bash
python3 benchmarks/validation362/run.py -o dev --deploy --runs 3
```

The `--deploy` flag builds a ZIP with package.xml at its root and waits for successful deployment before opening a trace. Omit it to resume with the installed class.

Add `--compare benchmark-results/validation362/before/results.json` for signed median CPU deltas (after minus before). Use `--all` on both runs for all scenarios. The full suite includes no rules, direct fields, one/ten/200 distinct parents, shared entry, mixed fields, changed and prior values, and an atomic rejection. Only ten-parent runs include BASIC. Each method submits one job and logs one compact marker. The runner temporarily creates and cleans up its own trace settings when needed, leaving existing flags unchanged. Raw logs remain in Salesforce. Allow time for individual jobs.

Rerun the same command to resume. Results accumulate to the requested count per method under `benchmark-results/validation362/after/results.json`. Use a fresh `--output` folder for a different build or org. Only complete markers from a passing matching method count. A missing marker stops the run and preserves earlier samples. Test the parser with `python3 benchmarks/validation362/test_runner.py`.

## Reading results

Use OFF for CPU comparisons. CPU and elapsed milliseconds cover the update, dispatch and any DML. Native includes platform costs. DETAILED adds instrumentation. Preparation includes collecting dependencies, initial plan creation and shared hydration. Planning measures subsequent registration checks. Evaluation includes grouping, lazy hydration and expression evaluation. Stage timings exclude some dispatcher and validation work. Calls count final Boolean evaluations, excluding auxiliary prior checks. Reused counts rows served by parent grouping. Entry reuses counts whole eligibility lists reused. The ten-parent profile asserts 250 evaluations instead of 5,000. That is an algorithmic expectation, not a measured runtime improvement. The full suite checks update or rollback and the number of rules invoked.
