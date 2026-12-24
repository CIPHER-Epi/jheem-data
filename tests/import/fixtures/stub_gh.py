#!/usr/bin/env python3
"""A stand-in for the gh commands the census release scripts use, for tests only.

Releases live on disk under $GH_STORE/<owner>__<repo>/<tag>/ (body.md, flags, assets/).
Every write is appended to $GH_LOG. Release commands need GH_TOKEN=repo-token; the private
repository's workflow calls need GH_TOKEN=app-token. $PRIVATE_RUN says how the private run
behaves: pass, fail, inconclusive, cancelled, two-answers, contradicts, never-ends,
refused, no-id. $GH_FAIL_CREATE names a tag whose creation fails once the old one is gone;
$GH_FAIL_UPLOAD names a file whose upload to a release fails, after the old copy is gone too if
$GH_FAIL_UPLOAD_LATE is set (--clobber deletes, then uploads). Each fails every time, or only
the first $GH_FAIL_TIMES times since $GH_LOG was last emptied. $GH_FAIL_LIST names a release on
the page where listing the releases fails, after the others have been printed; $GH_FAIL_CHANGE
makes deleting a release's file and editing its notes fail.
"""
import hashlib, json, os, shutil, subprocess, sys

args, env = sys.argv[1:], os.environ
store = env["GH_STORE"]

def log(*words):
    with open(env["GH_LOG"], "a") as f:
        f.write(" ".join(words) + "\n")

def die(message, status=1):
    print("stub gh: " + message, file=sys.stderr)
    sys.exit(status)

def fails(entry):  # called once the try is logged
    tries = sum(line.strip() == entry for line in open(env["GH_LOG"]))
    return tries <= int(env.get("GH_FAIL_TIMES") or 10**6)

def need(token):
    if env.get("GH_TOKEN") != token:
        die("wrong token for this call", 4)

def home(repo, tag):
    return os.path.join(store, repo.replace("/", "__"), tag)

def listing(repo, tag):
    d = home(repo, tag)
    if not os.path.isdir(d):
        return None
    assets = [{"name": n, "digest": "sha256:" + hashlib.sha256(open(os.path.join(d, "assets", n), "rb").read()).hexdigest()}
              for n in sorted(os.listdir(os.path.join(d, "assets")))]
    return {"tag_name": tag, "draft": False, "prerelease": os.path.exists(os.path.join(d, "prerelease")),
            "body": open(os.path.join(d, "body.md")).read(), "assets": assets}

def show(value, jq):
    text = json.dumps(value)
    if jq:
        text = subprocess.run(["jq", "-r", jq], input=text, capture_output=True, text=True, check=True).stdout
        sys.stdout.write(text)
    else:
        print(text)

def options(words, valued):
    found, rest = {}, []
    words = list(words)
    while words:
        w = words.pop(0)
        if w in valued:
            found[w] = words.pop(0)
        elif w.startswith("-") and w != "-":
            found[w.split("=")[0]] = True
        else:
            rest.append(w)
    return found, rest

def private_run(path):
    mode = env.get("PRIVATE_RUN", "pass")
    if path.endswith("/dispatches"):
        request = json.load(sys.stdin)
        log("dispatch", json.dumps(request, sort_keys=True))
        if mode == "refused":
            die("HTTP 403")
        return {} if mode == "no-id" else {"workflow_run_id": 4242}
    ended = mode != "never-ends"
    conclusion = {"pass": "success", "contradicts": "failure", "cancelled": "cancelled"}.get(mode, "failure")
    if path.endswith("/runs/4242"):
        return {"status": "completed" if ended else "in_progress", "conclusion": conclusion if ended else None}
    ran = {"pass": ["pass"], "contradicts": ["pass"], "fail": ["fail"], "inconclusive": ["inconclusive"],
           "two-answers": ["pass", "fail"]}.get(mode, [])
    steps = [{"name": "Result: " + r, "conclusion": "success" if r in ran else "skipped"}
             for r in ("pass", "fail", "inconclusive")]
    # A step of the same name in another job must not count.
    return {"jobs": [{"name": "Baltimore", "steps": [{"name": "Result: pass", "conclusion": "success"}]},
                     {"name": "Result", "steps": steps}]}

if args[0] == "api":
    opts, rest = options(args[1:], {"-H", "-X", "--jq", "--input"})
    path = rest[0]
    if "/contents/" in path:
        # A file on a branch, raw (the promote scripts read main's publication hold). Served from
        # STUB_MAIN_HOLD; anything else, or no such file, is a 404.
        need("repo-token")
        wanted = "repos/CIPHER-Epi/jheem-data/contents/.github/publication-hold?ref=main"
        held = env.get("STUB_MAIN_HOLD", "")
        if path != wanted or opts.get("-H") != "Accept: application/vnd.github.raw+json" or not os.path.isfile(held):
            die("HTTP 404")
        sys.stdout.write(open(held).read())
        sys.exit(0)
    if "/actions/" in path:
        need("app-token")
        if not path.startswith("repos/CIPHER-Epi/jheem_analyses/actions/"):
            die("the App is not installed there: " + path)
        show(private_run(path.split("?")[0]), opts.get("--jq"))
    else:
        need("repo-token")
        _, owner, name, _, *tail = path.split("/")
        repo = owner + "/" + name
        if tail:
            found = listing(repo, tail[1]) or die("HTTP 404")
        else:
            base = os.path.join(store, repo.replace("/", "__"))
            unread = env.get("GH_FAIL_LIST")
            found = [listing(repo, t) for t in sorted(os.listdir(base)) if t != unread]
        show(found, opts.get("--jq"))
        if not tail and unread:
            die("HTTP 502")
    sys.exit(0)

if args[0] != "release":
    die("unexpected command: " + " ".join(args), 2)
need("repo-token")
opts, rest = options(args[2:], {"--repo", "--json", "--jq", "--dir", "--target", "--title", "--notes-file"})
action, tag, files, repo = args[1], rest[0], rest[1:], opts["--repo"]
d = home(repo, tag)
if action == "view":
    found = listing(repo, tag) or die("release not found")
    show(found, opts.get("--jq"))
elif action == "download":
    if not os.path.isdir(d):
        die("release not found")
    os.makedirs(opts["--dir"], exist_ok=True)
    for n in os.listdir(os.path.join(d, "assets")):
        shutil.copy(os.path.join(d, "assets", n), opts["--dir"])
elif action == "create":
    log("create", tag)
    if os.path.isdir(d):
        die("tag exists")
    if env.get("GH_FAIL_CREATE") == tag and fails("create " + tag):
        die("HTTP 502")
    os.makedirs(os.path.join(d, "assets"))
    shutil.copy(opts["--notes-file"], os.path.join(d, "body.md"))
    if "--prerelease" in opts:
        open(os.path.join(d, "prerelease"), "w").close()
    for f in files:
        shutil.copy(f, os.path.join(d, "assets"))
elif action == "upload":
    log("upload", tag, *[os.path.basename(f) for f in files])
    for f in files:
        n = os.path.basename(f)
        if env.get("GH_FAIL_UPLOAD") == n and fails("upload " + tag + " " + n):
            if env.get("GH_FAIL_UPLOAD_LATE") and os.path.exists(os.path.join(d, "assets", n)):
                os.remove(os.path.join(d, "assets", n))
            die("HTTP 502")
        shutil.copy(f, os.path.join(d, "assets"))
elif action == "delete-asset":
    log("delete-asset", tag, files[0])
    if env.get("GH_FAIL_CHANGE") or not os.path.exists(os.path.join(d, "assets", files[0])):
        die("HTTP 502")
    os.remove(os.path.join(d, "assets", files[0]))
elif action == "edit":
    log("edit", tag)
    if env.get("GH_FAIL_CHANGE"):
        die("HTTP 502")
    shutil.copy(opts["--notes-file"], os.path.join(d, "body.md"))
elif action == "delete":
    if not os.path.isdir(d):
        die("release not found")
    log("delete", tag)
    shutil.rmtree(d)
else:
    die("unexpected command: " + " ".join(args), 2)
