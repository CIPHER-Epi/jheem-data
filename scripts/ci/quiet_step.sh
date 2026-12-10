#!/usr/bin/env bash
# Run a build command whose output can hold data (a merge, a comparison, a consumer or
# quality check) with its stdout and stderr in a file on the runner only. Nothing it
# prints reaches the job log, so none of it can become a log line, an annotation (the
# setup-r problem matchers turn console lines starting "Error" or "Warning" into one) or
# part of a summary. The console gets one line of fixed fields: the log file, the exit
# status, how many lines were written and how long it took. Exits with the command's
# status. Callers print any further detail from the JSON reports, choosing safe fields.
# Usage: bash scripts/ci/quiet_step.sh <log-file> <command> [argument ...]
set -uo pipefail
[[ $# -ge 2 ]] || { echo "Usage: quiet_step.sh <log-file> <command> [argument ...]" >&2; exit 64; }
log=$1; shift
mkdir -p "$(dirname "$log")"
start=$SECONDS
"$@" > "$log" 2>&1 < /dev/null
status=$?
lines=$(wc -l < "$log" | tr -d ' ')
echo "$(basename "$log"): exit status $status; $lines lines kept on the runner, not shown; $((SECONDS - start)) s"
exit $status
