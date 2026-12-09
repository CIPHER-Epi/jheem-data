# The publication hold (.github/publication-hold): the kinds of public release this
# repository's upload scripts must not create or change yet. Each upload script calls
# stop.if.publication.held() just before its first write, after any --dry-run exit.
# Publishing a kind is cleared only by a readable, non-empty hold file that does not list
# it; a missing, empty or unreadable hold file holds every kind.
# PUBLICATION_HOLD_FILE names another hold file (the tests use it).

publication.hold.file <- function(script_dir) {
    Sys.getenv("PUBLICATION_HOLD_FILE",
               file.path(script_dir, "..", ".github", "publication-hold"))
}

# "cleared", "held" (the file lists the kind) or "unreadable" (missing, empty or unreadable).
publication.hold.status <- function(kind, script_dir) {
    file <- publication.hold.file(script_dir)
    lines <- if (!file.exists(file) || dir.exists(file)) NULL else
        tryCatch(readLines(file, warn = FALSE), error = function(e) NULL,
                 warning = function(w) NULL)
    if (!length(lines)) return("unreadable")
    if (kind %in% trimws(sub("#.*$", "", lines))) "held" else "cleared"
}

stop.if.publication.held <- function(kind, script_dir, what, repo) {
    status <- publication.hold.status(kind, script_dir)
    if (identical(status, "cleared")) return(invisible(FALSE))
    reason <- if (identical(status, "held")) {
        paste0("Publishing '", kind, "' from this repository has not been cleared yet; ",
               "see .github/publication-hold.")
    } else {
        paste0("The publication hold file (", publication.hold.file(script_dir),
               ") is missing, empty or unreadable, so every kind is held. Restore it with ",
               "git checkout -- .github/publication-hold.")
    }
    message("\nPublication hold: not publishing ", what, " to ", repo, ".\n", reason,
            "\nNothing was created, uploaded, moved or deleted.",
            "\nUse --dry-run (where available) to check the files.")
    quit(save = "no", status = 3)
}
