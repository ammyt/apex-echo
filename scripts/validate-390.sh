#!/usr/bin/env bash
# Validation only. This never installs the release or changes permission assignments.
set -euo pipefail
cd "$(dirname "$0")/.."
org="${1:-personal}"
args=(-d force-app)
tests=(EchoAutomationTest EchoPersonaTest EchoAccessTest EchoCoreTest EchoHealthTest EchoReleaseTest EchoIndexTest EchoCacheTest EchoFilterTest EchoActionsTest EchoSelectorSourceTest)
case "${2:-full}" in
    full) args+=(-d examples/account-intake); tests+=(EchoMemoryTest EchoNativeTest) ;;
    core) ;;
    lab)
        # Validate this checkout and the API 67 callers together before installing anything.
        # Lab permission sets exist only in this dry run.
        labroot=experiments/sharing370/src/main/default
        required=(permissionsets/Echo_Parity_Contact_Read.permissionset-meta.xml)
        for cls in EchoAccessLabTest EchoParityChecks EchoParityDefault; do
            required+=("classes/$cls.cls" "classes/$cls.cls-meta.xml")
        done
        for file in "${required[@]}"; do
            if [[ ! -s "$labroot/$file" ]]; then
                echo "Missing or empty lab file: $labroot/$file" >&2
                exit 2
            fi
        done
        for method in bypassDenied bypassPermissions elevatedActions unauthorizedActions positiveSystemReadsOnly privateValidationParent; do
            grep -q "void $method(" "$labroot/classes/EchoAccessLabTest.cls" || {
                echo "Wrong lab version. Missing $method" >&2
                exit 2
            }
        done
        scratch=$(mktemp -d)
        trap 'rm -rf -- "$scratch"' EXIT
        cp -R force-app "$scratch/force-app"
        for file in "${required[@]}"; do
            cp "$labroot/$file" "$scratch/force-app/main/default/$file"
        done
        fixtures=experiments/personas390/src/main/default
        for file in classes/EchoPersonaLabTest.cls{,-meta.xml} permissionsets/Echo_Persona_{Base,Premium}.permissionset-meta.xml; do
            cp "$fixtures/$file" "$scratch/force-app/main/default/$file"
        done
        printf '%s\n' '{"packageDirectories":[{"path":"force-app","default":true}],"name":"echo-api67-parity","sourceApiVersion":"67.0"}' > "$scratch/sfdx-project.json"
        cd "$scratch"
        args+=(--api-version 67.0)
        tests+=(EchoAccessLabTest EchoPersonaLabTest)
        ;;
    *) echo "Use bash scripts/validate-390.sh ORG [core|full|lab]" >&2; exit 2 ;;
esac
for suite in "${tests[@]}"; do args+=(--tests "$suite"); done
if [[ "${2:-full}" == lab ]]; then
    result="$scratch/result.json"
    code=0
    sf project deploy start --dry-run --target-org "$org" --test-level RunSpecifiedTests "${args[@]}" --wait 30 --json > "$result" || code=$?
    python3 - "$result" <<'PYRESULT'
import json, sys
from pathlib import Path
try:
    data=json.loads(Path(sys.argv[1]).read_text())
except ValueError:
    sys.exit("No valid deployment report. Lab unverified.")
deploy=data.get("result") or {}
details=deploy.get("details") or {}
tests=details.get("runTestResult") or {}
print("Validation",deploy.get("id",""),deploy.get("status",data.get("message","unknown")))
def items(rows):
    return [rows] if isinstance(rows,dict) else rows or []
for row in items(details.get("componentFailures"))+items(tests.get("failures")):
    print(row.get("fullName",row.get("name")),row.get("methodName",""),row.get("problem",row.get("message")),row.get("stackTrace",""))
expected={"bypassDenied","bypassPermissions","withSharingCaller","withoutSharingCaller","noDeclarationCaller","inheritedFromWith","inheritedFromWithout","positiveSystemReadsOnly","oneBuilderAcrossCallers","elevatedActions","unauthorizedActions","privateValidationParent"}
passed={row.get("methodName") for row in items(tests.get("successes")) if row.get("name")=="EchoAccessLabTest"}
print("Apex tests run", tests.get("numTestsRun","unknown"), "| verified security methods",len(expected & passed),"/",len(expected))
persona_cases={'composeAndRevokeSets','importsAreAtomic','flowModesAndCustomPermissions', 'loadExplicitGrantsBeforeSession', 'systemWriteDoesNotElevateNestedUserWrite', 'sameLabelWarmCacheAndCleanup', 'beforeSaveUsesWritableFields', 'validationParentAndBypass', 'filterSortAndParentChecks', 'crudAndAtomicBatch'}
persona_passed={row.get("methodName") for row in items(tests.get("successes")) if row.get("name")=="EchoPersonaTest"}
print("Verified persona methods",len(persona_cases & persona_passed),"/",len(persona_cases))
if persona_cases-persona_passed:
    print("Unverified persona methods:",", ".join(sorted(persona_cases-persona_passed)))
    sys.exit("Persona suite incomplete.")
if not any(row.get("name")=="EchoPersonaLabTest" and row.get("methodName")=="overlappingNativeGrants"
           for row in items(tests.get("successes"))):
    sys.exit("Unverified permission set overlap lab.")
print("Verified permission set overlap 1 / 1")
if expected-passed:
    print("Unverified:",", ".join(sorted(expected-passed)))
    sys.exit("Security lab incomplete. Check the deployment report for the ID above.")
if deploy.get('status')!='Succeeded' or data.get('status')!=0 or tests.get("numFailures",0):
    sys.exit("Validation did not succeed. Inspect the deployment report.")
PYRESULT
    exit "$code"
fi
sf project deploy start --dry-run --target-org "$org" --test-level RunSpecifiedTests "${args[@]}" --wait 30
