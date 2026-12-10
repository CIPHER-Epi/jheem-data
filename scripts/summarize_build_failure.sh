#!/usr/bin/env bash
# Summarize a failed manager build for the run's summary page, without showing data.
# The build's logs (merge, comparisons, consumer checks, validation) can hold data values
# anywhere, including in an R error message, so they stay on the runner. Only these
# fields are shown, each with every digit shown as "#":
#   - which of the given logs was written last (the failing step's, when that step writes
#     one), how many lines it has, and the line of the R error that stopped it;
#   - the function the error was raised in ("Error in <function>(...)"), if any;
#   - R's "Calls:" line, if it names functions only;
#   - the error message, only when it has one of the known shapes of environment and code
#     errors below (a missing package, file, function or object, memory, a bad argument).
#     Any other message is withheld: it may quote data.
# The lines around the error, and the end of a log without an R error, are not shown.
#
#   bash scripts/summarize_build_failure.sh _ci_outputs/build_log.txt [other logs ...] >> "$GITHUB_STEP_SUMMARY"
#
# Logs that don't exist are ignored. Write the output only to the step summary: echoed to
# the console, error lines would become annotations (setup-r's problem matchers).
set -uo pipefail

# Error messages shown (digits masked): R's and the build's own environment and code errors.
SAFE_MESSAGES='^(there is no package called .{1,80}|could not find function .{1,80}|object .{1,80} not found'\
'|cannot open file .{1,200}|cannot open the connection|cannot allocate vector of size [#.]+ [KMGT]?b'\
'|unused arguments? .{0,200}|argument .{1,80} is missing, with no default|subscript out of bounds'\
'|non-numeric argument to binary operator|missing value where TRUE/FALSE needed'\
'|Missing packages: [A-Za-z0-9._, ]+|Candidate merge requires explicit paths: [A-Z_, ]+'\
'|WRITE_SHARED_OUTPUT must be .{1,40})$'

newest=""
for log in "$@"; do
  [[ -f "$log" ]] || continue
  if [[ -z "$newest" || "$log" -nt "$newest" ]]; then newest="$log"; fi
done

echo "## Build failed"
echo
if [[ -z "$newest" ]]; then
  echo "The build stopped before writing any of its logs, so the failure is in an earlier step"
  echo "(checkout, package installation, or downloading inputs). Open the failed step in the run log."
  exit 0
fi

name=$(basename "$newest")
total=$(wc -l < "$newest" | tr -d ' ')
# The error that stopped R is the last one before "Execution halted"; without
# that line, take the first error.
halted=$(grep -n -m1 '^Execution halted' "$newest" | cut -d: -f1)
if [[ -n "$halted" ]]; then
  line=$(head -n "$halted" "$newest" | grep -n '^Error' | tail -n 1 | cut -d: -f1)
else
  line=$(grep -n -m1 '^Error' "$newest" | cut -d: -f1)
fi
if [[ -z "$line" ]]; then
  echo "\`$name\` ($total lines) has no R error; its last lines are not shown here."
else
  # The error's own lines: from "Error" to "Calls:" or "Execution halted" (at most 12).
  block=$(awk -v e="$line" 'NR >= e { print; if (/^Execution halted/ || NR >= e + 11) exit }' "$newest" | tr '0-9' '#')
  first=$(head -n 1 <<< "$block")
  function=$(sed -nE 's/^Error in ([A-Za-z.][A-Za-z0-9._$:]{0,80})\(.*/\1/p' <<< "$first")
  message=$(awk 'NR == 1 { sub(/^Error( in .*)? : /, ""); sub(/^Error: /, ""); print; next }
                 /^Calls: |^Execution halted|^In addition: / { exit } { print }' <<< "$block" \
            | tr '\n' ' ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')
  calls=$(grep -m1 -E '^Calls: [A-Za-z0-9._$:<> #-]+$' <<< "$block" | sed 's/^Calls: //' | cut -c1-300)
  echo "The R error in \`$name\` is on line $line of $total (digits are shown as #)."
  echo
  [[ -n "$function" ]] && echo "- Raised in: \`$function()\`"
  [[ -n "$calls" ]] && echo "- Calls: \`$calls\`"
  if [[ -n "$message" ]] && grep -qE "$SAFE_MESSAGES" <<< "$message"; then
    echo "- Message: \`$(cut -c1-300 <<< "$message" | sed 's/`/'"'"'/g')\`"
  else
    echo "- Message: withheld (${#message} characters): it is not a known environment or code error and may quote data."
  fi
fi
echo
echo "The logs stay on the runner, which is discarded after the run: they can hold data values."
