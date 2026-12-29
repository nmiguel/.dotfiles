#!/usr/bin/env python3
"""Print the state of open tmux sessions and jj workspaces as JSON.

Read-only: jj always runs with --ignore-working-copy, so nothing is snapshotted
or fetched, and GitHub is only queried. Edits that jj has not recorded yet are
found by comparing the files with git instead.
"""

import json
import os
import re
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PROJECTS = Path.home() / "projects"
# Always open, so never worth reporting. Matched by directory, not session name.
EXCLUDED = [PROJECTS / "personal/notes", PROJECTS / "personal/.dotfiles"]
MAX_COMMITS = 8  # listed per workspace; the counts cover all of them

ENV = os.environ | {
    "GH_TELEMETRY": "false",
    "DO_NOT_TRACK": "1",
    "GH_PROMPT_DISABLED": "1",
    "GIT_OPTIONAL_LOCKS": "0",
}
PR_FIELDS = (
    "number,title,url,state,isDraft,author,headRefName,baseRefName,headRefOid,"
    "reviewDecision,mergeable,statusCheckRollup,updatedAt,mergedAt,commits"
)


def run(*cmd):
    """Return (ok, stdout or error text)."""
    try:
        p = subprocess.run(
            [str(c) for c in cmd], capture_output=True, text=True, env=ENV, timeout=45
        )
    except (OSError, subprocess.TimeoutExpired) as e:
        return False, str(e)
    return p.returncode == 0, p.stdout if p.returncode == 0 else p.stderr.strip()


def jj(repo, *args):
    return run("jj", "-R", repo, "--ignore-working-copy", "--color=never", *args)


def git(root, *args):
    return run("git", "-C", root, *args)


def lines(result):
    ok, out = result
    return [line for line in out.splitlines() if line] if ok else []


def ago(epoch):
    hours = (time.time() - int(epoch)) / 3600
    return f"{hours * 60:.0f}m" if hours < 1 else f"{hours:.0f}h" if hours < 48 else f"{hours / 24:.0f}d"


def excluded(path):
    return any(Path(path).is_relative_to(e) for e in EXCLUDED)


# --- tmux ---------------------------------------------------------------------


def repo_root(path):
    """Closest directory holding a jj workspace or git repo, if any."""
    path = Path(path)
    for d in [path, *path.parents]:
        if (d / ".jj").is_dir() or (d / ".git").exists():
            return d
    return None


def tmux_sessions():
    fmt = "\t".join(
        "#{%s}" % f
        for f in (
            "session_name", "session_path", "session_activity",
            "window_index", "pane_current_command", "pane_current_path", "pane_title",
        )
    )  # fmt: skip
    ok, out = run("tmux", "list-panes", "-a", "-F", fmt)
    if not ok:
        return [], f"tmux: {out}"
    sessions = {}
    for line in out.splitlines():
        name, path, activity, window, command, cwd, title = line.split("\t", 6)
        s = sessions.setdefault(
            name, {"name": name, "path": path, "last_active": ago(activity), "panes": []}
        )
        s["panes"].append({"window": int(window), "command": command, "cwd": cwd, "title": title})

    result = []
    for s in sessions.values():
        if excluded(s["path"]) and all(excluded(p["cwd"]) for p in s["panes"]):
            continue
        s["directory_exists"] = Path(s["path"]).is_dir()
        root = repo_root(s["path"])
        s["root"] = str(root) if root else None
        # Conversation titles say what the session is being used for.
        s["claude"] = [
            {"title": p["title"], "cwd": p["cwd"]} for p in s["panes"] if "claude" in p["command"]
        ]
        s["other_directories"] = sorted(
            {
                p["cwd"] + ("" if Path(p["cwd"]).is_dir() else " (gone)")
                for p in s.pop("panes")
                if not Path(p["cwd"]).is_relative_to(s["path"])
            }
        )
        result.append(s)
    return result, None


# --- jj and git ---------------------------------------------------------------


def jj_store(root):
    """Shared repo directory of a workspace. It is a file in secondary ones."""
    link = Path(root) / ".jj/repo"
    if link.is_file():
        return (link.parent / link.read_text().strip()).resolve()
    return link.resolve() if link.is_dir() else None


def github_slug(url):
    m = re.search(r"github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?/?$", url.strip())
    return m and m[1]


COMMIT_TEMPLATE = (
    'commit_id ++ "\\t" ++ empty ++ "\\t" ++ mine ++ "\\t" ++ committer.timestamp().format("%s")'
    ' ++ "\\t" ++ local_bookmarks.map(|b| b.name()).join(",")'
    ' ++ "," ++ remote_bookmarks.filter(|b| b.remote() != "git").map(|b| b.name()).join(",")'
    ' ++ "\\t" ++ description.first_line() ++ "\\n"'
)


def jj_commits(repo, revset):
    """Commits in the revset, newest first, or None if it can't be resolved."""
    ok, out = jj(repo, "log", "--no-graph", "-r", revset, "-T", COMMIT_TEMPLATE)
    if not ok:
        return None
    commits = []
    for line in out.splitlines():
        oid, empty, mine, when, names, title = line.split("\t", 5)
        branches = list(dict.fromkeys(n for n in names.split(",") if n))
        commits.append(
            {"oid": oid, "empty": empty == "true", "mine": mine == "true", "when": when,
             "branches": branches, "title": title or "(no description)"}
        )  # fmt: skip
    return commits


def unrecorded_edits(root, commit):
    """Files on disk that differ from the commit, or None if git can't tell."""
    ok, changed = git(root, "diff", "--name-only", commit)
    ok2, untracked = git(root, "ls-files", "--others", "--exclude-standard")
    if not (ok and ok2):
        return None
    files = set(changed.splitlines())
    if new := set(untracked.splitlines()):
        files |= new - set(lines(git(root, "ls-tree", "-r", "--name-only", "--full-tree", commit)))
    return sorted(files)


def read_workspace(repo, name, root):
    """Facts about one jj workspace, before looking at PRs."""
    ws = {"name": name, "root": root, "kind": "jj", "repo": repo["name"], "slug": repo["slug"],
          "is_main": Path(root) == repo["main"], "notes": []}  # fmt: skip
    store = jj_store(root)
    if store != repo["store"]:
        ws["directory"] = "belongs to another repo now" if store else "gone"
    main, at = repo["main"], f'"{name}"@'
    tip, edits = at, None
    if "directory" not in ws:
        ids = lines(jj(main, "log", "--no-graph", "-r", at, "-T",
                       'commit_id ++ "\\n" ++ parents.map(|p| p.commit_id()).join("\\n") ++ "\\n"'))  # fmt: skip
        head = "".join(lines(git(root, "rev-parse", "HEAD")))
        if ids and head and head not in ids[1:]:
            ws["notes"].append(
                "stale checkout: the files are still at an older commit than jj's, which is what is reported here"
            )
            tip = head
            edits = unrecorded_edits(root, head)
        elif ids and head:
            edits = unrecorded_edits(root, ids[0])
        if edits is None:
            ws["notes"].append("could not check for edits that jj has not recorded")
    commits = jj_commits(main, f"trunk()..({tip})")
    if commits is None:
        ws["error"] = "could not read the commits of this workspace"
    pushed = jj_commits(main, f"(trunk()..({tip})) & ::remote_bookmarks()") or []
    ws |= {"edits": edits or [], "commits": commits or [], "pushed": {c["oid"] for c in pushed}}
    return ws


def read_git_repo(root):
    """The same facts for a plain git repo that a tmux session is open in."""
    url = "".join(lines(git(root, "remote", "get-url", "origin")))
    branch = "".join(lines(git(root, "branch", "--show-current")))
    base = "".join(lines(git(root, "rev-parse", "--abbrev-ref", "origin/HEAD")))
    email = "".join(lines(git(root, "config", "user.email")))
    log = lambda *revs: lines(git(root, "log", "--no-merges", "--format=%H%x09%ae%x09%ct%x09%s", *revs))
    ws = {"name": branch or "(detached)", "root": str(root), "kind": "git", "repo": Path(root).name,
          "slug": github_slug(url), "is_main": (Path(root) / ".git").is_dir(), "notes": []}  # fmt: skip
    if not base:
        ws["notes"].append("no default remote branch, so unmerged commits are unknown")
    commits = []
    for i, line in enumerate(log(f"{base}..HEAD") if base else []):
        oid, author, when, title = line.split("\t", 3)
        commits.append({"oid": oid, "empty": False, "mine": author == email, "when": when,
                        "branches": [branch] if i == 0 and branch else [], "title": title})  # fmt: skip
    unpushed = {line.split("\t")[0] for line in log("HEAD", "--not", "--remotes")}
    ws |= {"edits": unrecorded_edits(root, "HEAD") or [], "commits": commits,
           "pushed": {c["oid"] for c in commits} - unpushed}  # fmt: skip
    return ws


# --- GitHub -------------------------------------------------------------------


def find_prs(ws):
    """PRs containing the workspace's commits, closest to its tip first."""
    slug, commits = ws["slug"], [c for c in ws["commits"] if not c["empty"]]
    if not slug or not commits:
        return []
    prs, errors = {}, []
    for branch in list(dict.fromkeys(b for c in ws["commits"] for b in c["branches"]))[:5]:
        ok, out = run("gh", "pr", "list", "-R", slug, "--head", branch, "--state", "all",
                      "--limit", "5", "--json", PR_FIELDS)  # fmt: skip
        if ok:
            for pr in json.loads(out):
                prs.setdefault(pr["number"], pr)
        else:
            errors.append(out)
    if not prs:
        # The branch may be gone after a merge, or never have had a bookmark here.
        for c in commits[:3]:
            ok, out = run("gh", "api", f"repos/{slug}/commits/{c['oid']}/pulls", "--jq", ".[].number")
            if not ok:
                if "HTTP 422" not in out:  # 422: GitHub has never seen this commit
                    errors.append(out)
                continue
            for number in out.split():
                ok, out = run("gh", "pr", "view", number, "-R", slug, "--json", PR_FIELDS)
                if ok:
                    prs.setdefault(int(number), json.loads(out))
                else:
                    errors.append(out)
            if prs:
                break
    if errors:
        ws["pr_error"] = errors[0].splitlines()[0]
    return list(prs.values())


def commits_in_pr(ws, main, pr):
    oids = {c["oid"] for c in pr["commits"]}  # GitHub lists at most 100
    if ws["kind"] == "jj":
        local = jj_commits(main, f"trunk()..{pr['headRefOid']}")
        oids |= {c["oid"] for c in local or []}
    return oids


def describe_pr(pr, me, slug):
    checks = {"passed": 0, "pending": 0, "failed": []}
    for c in pr["statusCheckRollup"] or []:
        outcome = c.get("conclusion") or c.get("state") or ""
        if outcome in ("SUCCESS", "NEUTRAL", "SKIPPED"):
            checks["passed"] += 1
        elif outcome in ("", "PENDING", "EXPECTED"):
            checks["pending"] += 1
        else:
            checks["failed"].append(c.get("name") or c.get("context"))
    author = pr["author"]["login"]
    out = {k: pr[k] for k in ("number", "title", "url", "state", "headRefName", "baseRefName")}
    out |= {"author": author, "mine": author == me if me else None}
    if pr["state"] == "OPEN":
        out |= {"draft": pr["isDraft"], "review": pr["reviewDecision"] or "none",
                "mergeable": pr["mergeable"], "checks": checks, "updated": pr["updatedAt"]}  # fmt: skip
    elif pr["mergedAt"]:
        out["merged"] = pr["mergedAt"]
    return out


def finish(ws, main, me):
    """Attach PRs and decide the status."""
    commits = [c for c in ws["commits"] if not c["empty"]]
    prs = find_prs(ws)
    # A PR closed without merging does not deliver its commits.
    delivered = {}
    for pr in prs:
        if pr["state"] != "CLOSED":
            for oid in commits_in_pr(ws, main, pr):
                delivered.setdefault(oid, pr)
    outside = [c for c in commits if c["oid"] not in delivered]
    titles = {c["messageHeadline"] for pr in prs if pr["state"] == "MERGED" for c in pr["commits"]}

    if ws.get("error"):
        status = "unknown"
    elif ws["edits"]:
        status = "pending"
    elif not commits:
        status = "clean"
    elif prs and prs[0]["state"] == "CLOSED":
        status = "closed"
    elif outside:
        status = "unknown" if ws.get("pr_error") else "pending"
    else:
        status = "open" if any(delivered[c["oid"]]["state"] == "OPEN" for c in commits) else "merged"

    def brief(c):
        out = {"title": c["title"], "age": ago(c["when"])}
        if not c["mine"]:
            out["by_someone_else"] = True
        if c in outside:
            out["pushed"] = c["oid"] in ws["pushed"]
            if c["title"] in titles:
                out["same_title_in_merged_pr"] = True
        return out

    keep = ("name", "root", "kind", "is_main", "directory", "error", "pr_error", "notes")
    return {k: ws[k] for k in keep if ws.get(k)} | {
        "status": status,
        "branches": list(dict.fromkeys(b for c in ws["commits"] for b in c["branches"]))[:5],
        "prs": [describe_pr(pr, me, ws["slug"]) for pr in prs],
        "unrecorded_edits": {"count": len(ws["edits"]), "files": ws["edits"][:MAX_COMMITS]},
        "commits_not_in_a_pr": {"count": len(outside), "newest": [brief(c) for c in outside[:MAX_COMMITS]]},
        "commits_not_on_trunk": {"count": len(commits), "newest": [brief(c) for c in commits[:MAX_COMMITS]]},
    }


# --- report -------------------------------------------------------------------


def main():
    sessions, tmux_error = tmux_sessions()
    errors = [tmux_error] if tmux_error else []

    roots = {p.parent for p in PROJECTS.glob("*/*/.jj")}
    roots |= {Path(s["root"]) for s in sessions if s["root"]}
    roots = {r for r in roots if not excluded(r)}

    repos = {}
    for store in {jj_store(r) for r in roots} - {None}:
        main_root = store.parent.parent
        remotes = dict(line.split(maxsplit=1) for line in lines(jj(main_root, "git", "remote", "list")))
        url = remotes.get("origin") or next(iter(remotes.values()), "")
        repos[store] = {"store": store, "main": main_root, "name": main_root.name, "slug": github_slug(url)}

    with ThreadPoolExecutor(8) as pool:
        me_job = pool.submit(run, "gh", "api", "user", "--jq", ".login")
        jobs = []
        for repo in repos.values():
            ok, out = jj(repo["main"], "workspace", "list", "-T", 'name ++ "\\t" ++ root ++ "\\n"')
            if not ok:
                errors.append(f"{repo['name']}: {out}")
                continue
            for line in out.splitlines():
                name, root = line.split("\t", 1)
                jobs.append((repo["main"], pool.submit(read_workspace, repo, name, root)))
        for root in roots:
            if not (root / ".jj").is_dir():
                jobs.append((root, pool.submit(read_git_repo, root)))
        workspaces = [(main_root, job.result()) for main_root, job in jobs]
        ok, login = me_job.result()
        me = login.strip() if ok else None
        if not ok:
            errors.append(f"gh: {login}")
        done = list(pool.map(lambda w: (w[1]["repo"], finish(w[1], w[0], me)), workspaces))

    projects = {}
    matched = set()
    for repo_name, ws in done:
        ws["tmux"] = [s for s in sessions if s["root"] == ws["root"] and "directory" not in ws]
        matched |= {s["name"] for s in ws["tmux"]}
        projects.setdefault(repo_name, []).append(ws)
    for items in projects.values():
        items.sort(key=lambda w: (not w.get("is_main"), w["name"]))

    print(json.dumps({
        "projects": projects,
        "sessions_without_a_repo": [s for s in sessions if s["name"] not in matched],
        "errors": errors,
    }, indent=1))  # fmt: skip


if __name__ == "__main__":
    main()
