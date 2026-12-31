"""Keep release writes on the official repository and the owner's GitHub account."""
import json
import os
import subprocess

OWNER = "danh121097"
REPO = f"{OWNER}/matter-moka"
URL = f"https://github.com/{REPO}.git"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args, capture=False, env=None, cwd=None):
    result = subprocess.run(args, check=True, text=True, env=env, cwd=cwd,
                            stdout=subprocess.PIPE if capture else None)
    if capture:
        return result.stdout.strip()


def git(*args):
    return run("git", *args, capture=True)


def gh(*args):
    return run("gh", *args, "--repo", REPO, capture=True)


def check_remote():
    allowed = (URL, f"git@github.com:{REPO}.git")
    require(git("remote", "get-url", "--all", "origin") in allowed and
            git("remote", "get-url", "--push", "--all", "origin") in allowed,
            "Expected a single official repository for fetch and push.")


def check_owner(env=None):
    identity = run("gh", "api", "user", "--jq", '[.login, (.id|tostring)] | join(" ")',
                   capture=True, env=env)
    require(identity == f"{OWNER} 43672278", "Only the repository owner can release.")


def owner_env():
    # A build can take minutes. Recheck the active account, then bind this one
    # operation to the same login even if the active account changes again.
    check_owner()
    token = run("gh", "auth", "token", "--hostname", "github.com", "--user", OWNER, capture=True)
    require(token, "Sign in with GitHub CLI as the owner first.")
    env = dict(os.environ, GH_TOKEN=token)
    check_owner(env)
    return env


def write_github(*args):
    return run("gh", *args, "--repo", REPO, env=owner_env(), capture=True)


def publish_draft(release_id, tag, filename, digest):
    # A tag can be reused by a replacement draft. Check and publish by ID.
    require(type(release_id) is int and release_id > 0, "Invalid draft ID.")
    endpoint = f"repos/{REPO}/releases/{release_id}"
    env = owner_env()
    draft = json.loads(run("gh", "api", endpoint, env=env, capture=True))
    assets = draft["assets"]
    require(draft["id"] == release_id and draft["draft"] and draft["tag_name"] == tag
            and not draft["prerelease"] and draft["author"]["login"] == OWNER
            and len(assets) == 1 and assets[0]["state"] == "uploaded"
            and assets[0]["name"] == filename and assets[0]["digest"] == "sha256:" + digest,
            "Check the draft on GitHub. The release or uploaded image did not match.")
    result = json.loads(run("gh", "api", endpoint, "--method", "PATCH",
                            "-F", "draft=false", "-f", "make_latest=true", env=env, capture=True))
    require(result["id"] == release_id and not result["draft"] and result["tag_name"] == tag,
            "Check the publication status on GitHub.")
    return result["html_url"]


def push(*args):
    check_remote()
    env = owner_env()
    # Ignore global URL rewrites and independent credential helpers on writes.
    env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0")
    run("git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
        "push", "--no-follow-tags", *args, env=env)
