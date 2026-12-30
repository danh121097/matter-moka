"""Land the signed build through the same protected PR path as other changes."""
import json
import re
import subprocess
import time

from release_github import OWNER, REPO, gh, git, push, require, write_github

FIELDS = ("state,author,isCrossRepository,baseRefName,baseRefOid,headRefName,headRefOid,"
          "isDraft,mergeStateStatus,statusCheckRollup,mergeCommit,mergedBy")


def branch_tip(ref):
    result = git("ls-remote", "--heads", "origin", ref)
    return result.split()[0] if result else None


def publish_branch(branch, base, commit):
    ref = f"refs/heads/{branch}"
    require(branch_tip("refs/heads/main") == base, "Main changed during the build. Run again.")
    tip = branch_tip(ref)
    if not tip:
        # An empty lease means creation only, even if a concurrent push wins.
        push(f"--force-with-lease={ref}:", "origin", f"{commit}:{ref}")
        return commit
    git("fetch", "--no-tags", "origin", ref)
    require(git("rev-parse", "FETCH_HEAD") == tip and git("show", "-s", "--format=%P", tip) == base
            and git("rev-parse", tip + "^{tree}") == git("rev-parse", commit + "^{tree}"),
            f"Inspect {branch}. Its base or contents differ from this release.")
    return tip


def open_pr(branch, title, notes):
    rows = json.loads(gh("pr", "list", "--head", branch, "--base", "main", "--state", "open",
                         "--json", "number,isCrossRepository"))
    for row in rows:
        if not row["isCrossRepository"]:
            return str(row["number"])
    url = write_github("pr", "create", "--base", "main", "--head", branch,
                       "--title", title, "--body", notes)
    prefix = f"https://github.com/{REPO}/pull/"
    require(url.startswith(prefix) and re.fullmatch(r"[0-9]+", url[len(prefix):]),
            "Unexpected release PR URL.")
    return url[len(prefix):]


def squash(number, branch, base, tip, title, resuming):
    print(f"Waiting for https://github.com/{REPO}/pull/{number}", flush=True)
    deadline = time.monotonic() + 900
    requested = False
    while time.monotonic() < deadline:
        pr = json.loads(gh("pr", "view", number, "--json", FIELDS))
        require(not pr["isCrossRepository"] and pr["author"]["login"] == OWNER and
                pr["baseRefName"] == "main" and pr["headRefName"] == branch and
                pr["headRefOid"] == tip, "Release PR changed. Inspect it before retrying.")
        if pr["state"] == "MERGED":
            require((requested or resuming) and (pr["mergedBy"] or {}).get("login") == OWNER,
                    "Unexpected merge.")
            return pr["mergeCommit"]["oid"]
        require(pr["state"] == "OPEN" and not pr["isDraft"] and pr["baseRefOid"] == base
                and pr["mergeStateStatus"] != "DIRTY",
                "Main or the PR changed. Release stopped.")
        checks = [item.get("conclusion") for item in pr["statusCheckRollup"]
                  if item.get("name") == "Names and licences"]
        require(all(value in (None, "", "SUCCESS") for value in checks),
                "Names and licences failed. Inspect the release PR.")
        if not requested and checks == ["SUCCESS"] and pr["mergeStateStatus"] == "CLEAN":
            require(branch_tip("refs/heads/main") == base, "Main changed before merge.")
            write_github("pr", "merge", number, "--squash", "--match-head-commit", tip,
                         "--subject", title, "--author-email", git("config", "user.email"))
            requested = True
            continue
        time.sleep(5)
    raise SystemExit("GitHub checks or merge pending. Inspect the release PR.")


def open_release(version, base, candidate, notes):
    branch = f"release/{version}"
    tip = publish_branch(branch, base, candidate)
    number = open_pr(branch, f"🛠build(release): {version}", notes)
    return dict(number=number, base=base, tip=tip, tree=git("rev-parse", candidate + "^{tree}"))


def merge_release(record, resuming):
    version, tip, base = record["version"], record["tip"], record["base"]
    branch = f"release/{version}"
    merged = squash(record["number"], branch, base, tip, f"🛠build(release): {version}", resuming)
    git("fetch", "--no-tags", "origin", "refs/heads/main")
    git("merge-base", "--is-ancestor", merged, "FETCH_HEAD")
    require(git("show", "-s", "--format=%P", merged) == base and
            git("rev-parse", merged + "^{tree}") == record["tree"],
            "The squash differs from the signed build. No tag was pushed.")
    ref = f"refs/heads/{branch}"
    try:
        if branch_tip(ref) == tip:
            push(f"--force-with-lease={ref}:{tip}", "origin", f":{ref}")
    except subprocess.CalledProcessError:
        print(f"Could not remove {branch}. Check the remote branch.")
    return merged
