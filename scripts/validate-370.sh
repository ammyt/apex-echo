#!/usr/bin/env bash
# Validation only. This never installs the release or changes permission assignments.
set -euo pipefail
cd "$(dirname "$0")/.."
org="${1:-personal}"
args=(-d force-app)
tests=(EchoAccessTest EchoCoreTest EchoHealthTest EchoReleaseTest EchoIndexTest EchoCacheTest EchoFilterTest EchoActionsTest EchoSelectorSourceTest)
case "${2:-full}" in
    full) args+=(-d examples/account-intake); tests+=(EchoMemoryTest EchoNativeTest) ;;
    core) ;;
    lab)
        # Validate this checkout and the API 67 callers together before installing anything.
        # The read-only permission set and API 67 tests exist only in this dry run.
        scratch=$(mktemp -d)
        trap 'rm -rf -- "$scratch"' EXIT
        cp -R force-app "$scratch/force-app"
        cp -R experiments/sharing370/src/main/default/. "$scratch/force-app/main/default/"
        printf '%s\n' '{"packageDirectories":[{"path":"force-app","default":true}],"name":"echo-api67-parity","sourceApiVersion":"67.0"}' > "$scratch/sfdx-project.json"
        cd "$scratch"
        args+=(--api-version 67.0)
        tests+=(EchoAccessLabTest)
        ;;
    *) echo "Use bash scripts/validate-370.sh ORG [core|full|lab]" >&2; exit 2 ;;
esac
for suite in "${tests[@]}"; do args+=(--tests "$suite"); done
sf project deploy start --dry-run --target-org "$org" --test-level RunSpecifiedTests "${args[@]}" --wait 30
