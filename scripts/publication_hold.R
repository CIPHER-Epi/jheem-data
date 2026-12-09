# The publication hold (.github/publication-hold): the kinds of public release this
# repository's upload scripts must not create or change yet. Each upload script calls
# stop.if.publication.held() just before its first write, after any --dry-run exit.
# PUBLICATION_HOLD_FILE names another hold file (the tests use it).

publication.hold.file <- function(script_dir) {
    Sys.getenv("PUBLICATION_HOLD_FILE",
               file.path(script_dir, "..", ".github", "publication-hold"))
}

publication.held <- function(kind, script_dir) {
    file <- publication.hold.file(script_dir)
    if (!file.exists(file)) return(FALSE)
    entries <- trimws(sub("#.*$", "", readLines(file, warn = FALSE)))
    kind %in% entries
}

stop.if.publication.held <- function(kind, script_dir, what, repo) {
    if (!publication.held(kind, script_dir)) return(invisible(FALSE))
    message("\nPublication hold: not publishing ", what, " to ", repo, ".\n",
            "Publishing '", kind, "' from this repository has not been cleared yet; ",
            "see .github/publication-hold.\nNothing was created, uploaded, moved or deleted.",
            "\nUse --dry-run (where available) to check the files.")
    quit(save = "no", status = 3)
}
