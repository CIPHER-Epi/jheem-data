# Run every tests/test_*.R in its own R process, from the repository root.
# The tests use small synthetic objects: no data, no jheem2, no network.
tests <- sort(list.files("tests", pattern = "^test_.*\\.R$", full.names = TRUE))
if (!length(tests)) stop("No tests found; run from the repository root")
failed <- character()
for (test in tests) {
  status <- system2(file.path(R.home("bin"), "Rscript"), test)
  cat(sprintf("%s %s\n", if (status == 0L) "ok  " else "FAIL", test))
  if (status != 0L) failed <- c(failed, test)
}
if (length(failed)) {
  cat(sprintf("%d of %d test files failed\n", length(failed), length(tests)))
  quit(save = "no", status = 1L)
}
cat(sprintf("All %d test files passed\n", length(tests)))
