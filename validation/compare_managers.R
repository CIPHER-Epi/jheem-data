# One comparison of a candidate manager with a reference manager: the structural
# checks of the reference's spec, the value comparison of every shared array, the
# comparison of stored data and verified metadata, and how many arrays each holds (so
# that a reproduction can show every array was compared). Uses only the manager's
# fields, so it runs on plain lists as well as on loaded jheem2 data managers.
# Source manager_spec_tools.R, manager_value_delta.R and manager_reproduction.R first.

# Arrays in a manager's data, found as compare.manager.data.values walks it.
count_manager_arrays <- function(data) {
  if (is.array(data)) return(1L)
  if (is.list(data)) return(sum(vapply(data, count_manager_arrays, integer(1))))
  0L
}

compare_managers <- function(reference, candidate) {
  report <- validate_manager_structure(candidate, extract_manager_spec(reference))
  report$value_delta <- compare.manager.data.values(reference$data, candidate$data)
  report$reproduction <- compare.manager.reproduction(reference, candidate)
  report$arrays <- list(reference = count_manager_arrays(reference$data),
                        candidate = count_manager_arrays(candidate$data))
  report
}

write_report <- function(report, path) {
  jsonlite::write_json(report, path, pretty = TRUE, auto_unbox = TRUE, null = "null",
                       digits = NA)
}
