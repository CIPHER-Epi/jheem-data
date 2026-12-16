#!/usr/bin/env bash
# Summarize a failed manager build for the run's summary page.
#
#   bash scripts/summarize_build_failure.sh [--detail] _ci_outputs/build_log.txt [other logs ...] >> "$GITHUB_STEP_SUMMARY"
#
# By default (a held or public reference build), no text from the logs is shown: they can
# hold data values and labels anywhere, error messages and R's call lines included, and
# they stay on the runner. The summary gives fixed fields only: which of the given logs was
# written last (the failing step's, when that step writes one), its length and the line of
# the R error that stopped it, and a fixed troubleshooting category for that error (a
# missing package, file, function or object; memory; an argument; a census input that is not
# the Full Census Manager; another error). With
# TIME_METRICS naming /usr/bin/time's output, a process stopped by a signal is reported by
# its number.
#
# --detail (a routine build once publishing is cleared, whose logs are in its artifact):
# the R error with the lines before it, or the end of the log, as before.
#
# Logs that don't exist are ignored. Write the output only to the step summary.
set -uo pipefail

detail=false
if [[ "${1:-}" == --detail ]]; then detail=true; shift; fi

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

if [[ "$detail" == true ]]; then
  if [[ -n "$line" ]]; then
    start=$(( line > 8 ? line - 8 : 1 ))
    echo "The R error in \`$name\` is on line $line of $total:"
    echo
    echo '```'
    # The lines before the error show what was being processed; the error runs
    # until R's "Execution halted" (at most 25 lines). Very long lines are cut.
    awk -v s="$start" -v e="$line" 'NR >= s && NR < e' "$newest" | cut -c1-1000
    awk -v e="$line" 'NR >= e { print; if (/^Execution halted/ || NR >= e + 24) exit }' "$newest" | cut -c1-1000
    echo '```'
  else
    echo "No R error in \`$name\`, the last log written. Its last lines:"
    echo
    echo '```'
    tail -n 20 "$newest" | cut -c1-1000
    echo '```'
  fi
  echo
  echo "The full logs are in this run's artifact."
  exit 0
fi

# Fixed fields only. The category is chosen by matching the error's lines; none is shown.
category="Another R error"
advice="Its message is not shown here: it may quote data. Rerun where the full log can be read."
if [[ -n "$line" ]]; then
  block=$(awk -v e="$line" 'NR >= e { print; if (/^Execution halted/ || NR >= e + 11) exit }' "$newest")
  if grep -qE 'is not the Full Census Manager|does not have the tables the HIV merge reads' <<< "$block"; then
    category="The census input is not the Full Census Manager"
    advice="Leave the census input blank for the declared release, or give a dated full-census-manager release (or a census-manager release made before the switch)."
  elif grep -qE 'there is no package called|Missing packages:' <<< "$block"; then
    category="A missing R package"; advice="Check R_PACKAGES in the manager's ci/config.sh and the install step."
  elif grep -qE 'cannot allocate vector of size|memory exhausted|vector memory limit' <<< "$block"; then
    category="Out of memory"; advice="Compare the merge's peak memory with the runner's RAM and swap (Report peak memory)."
  elif grep -qE 'cannot open (file|the connection)|No such file or directory' <<< "$block"; then
    category="A missing file or connection"; advice="Check the inputs this step reads (the download steps and their paths)."
  elif grep -qE 'could not find function' <<< "$block"; then
    category="A missing function"; advice="Check the packages and the scripts this step sources."
  elif grep -qE "object .* not found" <<< "$block"; then
    category="A missing object"; advice="A script used a name it had not defined; check the scripts this step sources."
  elif grep -qE 'unused argument|is missing, with no default' <<< "$block"; then
    category="A wrong or missing argument"; advice="A function was called with arguments it does not take; check package versions."
  fi
  echo "\`$name\` ($total lines) stopped with an R error on line $line."
else
  category="No R error in the log"
  advice="The process may have been stopped from outside (see below), or failed in the shell."
  echo "\`$name\` ($total lines) has no R error."
fi
echo
echo "- Category: $category"
echo "- Next step: $advice"
if [[ -n "${TIME_METRICS:-}" && -f "$TIME_METRICS" ]]; then
  signal=$(sed -nE 's/^[[:space:]]*Command terminated by signal ([0-9]+)$/\1/p' "$TIME_METRICS" | head -1)
  if [[ -n "$signal" ]]; then
    echo "- The process was stopped by signal $signal$( [[ "$signal" == 9 ]] && echo ' (on a runner, usually for running out of memory)')."
  fi
fi
echo
echo "No log text is shown: the logs can hold data values, and they stay on the runner, which is discarded after the run."
