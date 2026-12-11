#!/usr/bin/env python3
"""
Turns a finished Smart Flow cycle into a replayable eval case.

  eval-case.py capture --cycle DIR [--repo PATH] [--run impl-...] [--name N] [--setup "cmd args"]...
  eval-case.py list

A case freezes what smart-implement saw (base tree, tasks, plan, spec, stack) and what the cycle
accepted (final tree). Both trees are pinned under refs/evals/<name>/ so `git gc` never prunes them.
The grader is the cycle's own accepted tests (test files in base..final, plus the helpers under test dirs),
copied over the replay's tree before the deterministic G0 runs them.
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

HOME = Path.home() / ".claude"
CASES = HOME / "evals" / "cases"
TASK_RESET = ("tier", "attempts", "feedback", "status", "escalations")


def git(repo, *args, check=True):
    p = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)
    if check and p.returncode != 0:
        sys.exit(f"git {' '.join(args)}: {p.stderr.strip()}")
    return p.stdout.strip()


def is_tree(repo, sha):
    return bool(sha) and git(repo, "cat-file", "-t", sha, check=False) == "tree"


def pin(repo, name, which, tree):
    commit = git(repo, "-c", "user.name=eval", "-c", "user.email=eval@local", "commit-tree", tree, "-m", f"eval {name} {which}")
    git(repo, "update-ref", f"refs/evals/{name}/{which}", commit)
    return f"refs/evals/{name}/{which}"


def run_args(run):
    for f in ("args.json", "tasks-args.json"):
        if (run / f).exists():
            d = json.loads((run / f).read_text())
            return d if isinstance(d, dict) else {"tasks": d}
    return None


def load_stack(run, args):
    if (run / "stack.json").exists():
        return json.loads((run / "stack.json").read_text())
    name = args.get("stack_name")
    stack = dict(args.get("stack") or {})
    profile = HOME / "stacks" / f"{name}.json"
    if name and profile.exists():
        stack = json.loads(profile.read_text()) | stack
    return stack | {"name": name} if stack else None


def first_checkpoint(run):
    for line in (run / "events.jsonl").read_text().splitlines():
        e = json.loads(line)
        if e.get("checkpoint"):
            return e["checkpoint"]
    return None


def final_tree(repo, cycle, runs):
    comp = cycle / "completion.json"
    if comp.exists():
        rev = json.loads(comp.read_text()).get("revision_id")
        if is_tree(repo, rev):
            return rev
    for run in reversed(runs):
        trees = sorted((run / "checkpoints").glob("*.tree"), key=lambda p: p.stat().st_mtime)
        if trees:
            return trees[-1].read_text().strip()
    return None


def is_test_file(path, exts):
    stem, ext = Path(path).stem, Path(path).suffix
    return ext in exts and (stem.endswith("_test") or stem.endswith(".test") or stem.startswith("test_"))


def in_test_dir(path):
    return bool(re.search(r"(^|/)(test|tests|__tests__)/", path))


def default_setup(stack, repo, base):
    if stack.get("name") not in ("flutter", "dart-package"):
        return []
    files = git(repo, "ls-tree", "-r", "--name-only", base).splitlines()
    pubspecs = sorted((f for f in files if Path(f).name == "pubspec.yaml"), key=lambda f: f.count("/"))
    if not pubspecs:
        return []
    root = str(Path(pubspecs[0]).parent)
    markers = {str(Path(root) / m) if root != "." else m for m in stack.get("sdk_prefix_when", [])}
    prefix = stack.get("sdk_prefix", []) if markers & set(files) else []
    tool = "flutter" if stack.get("name") == "flutter" else "dart"
    return [{"cwd": root, "cmd": [*prefix, tool, "pub", "get"]}]


def baseline(cycle, runs):
    tokens = 0
    tasks = {}
    for run in runs:
        res = json.loads((run / "result.json").read_text()) if (run / "result.json").exists() else {}
        tokens += sum(t.get("tokens_out") or 0 for t in res.get("trace", []))
        for t in res.get("tasks", []):
            if t.get("status"):
                tasks[t["id"]] = {k: t.get(k) for k in ("tier0", "tier", "attempts", "status")} | {"escalations": len(t.get("escalations") or [])}
    comp = cycle / "completion.json"
    verdict = json.loads(comp.read_text()).get("verdict") if comp.exists() else None
    return {"tokens_out": tokens, "impl_runs": len(runs), "tasks": tasks, "verify": verdict}


def capture(a):
    cycle = Path(a.cycle).expanduser().resolve()
    runs = sorted(p for p in (cycle / "runs").glob("impl-*") if run_args(p))
    if not runs:
        sys.exit(f"nenhum run impl-* com args em {cycle}/runs")
    run = cycle / "runs" / a.run if a.run else runs[0]
    args = run_args(run)
    if not (a.repo or args.get("project_path")):
        sys.exit("--repo obrigatório: o run não grava project_path")
    repo = Path(a.repo or args["project_path"]).expanduser().resolve()

    base = args.get("checkpoint") if is_tree(repo, args.get("checkpoint")) else first_checkpoint(run)
    final = final_tree(repo, cycle, runs)
    for label, sha in (("base", base), ("final", final)):
        if not is_tree(repo, sha):
            sys.exit(f"tree {label} {sha} não existe em {repo} (gc ou repo errado)")

    project = cycle.parent.parent.name if cycle.parent.name == "history" else cycle.name
    name = re.sub(r"[^a-z0-9._-]+", "-", (a.name or f"{project}_{cycle.name}").lower()).strip("-")
    stack = load_stack(run, args)
    if not stack:
        sys.exit("sem stack.json no run nem stack nos args")
    exts = set(stack.get("source_ext") or [])
    changed = git(repo, "diff", "--name-only", "--no-renames", "--diff-filter=AM", base, final).splitlines()
    hidden = sorted(p for p in changed if is_test_file(p, exts))
    support = sorted(p for p in changed if in_test_dir(p) and p not in hidden)
    if not hidden:
        sys.exit("o ciclo não deixou testes no diff base..final: sem oráculo para dar nota")

    tasks = [{k: v for k, v in t.items() if k not in TASK_RESET} for t in args["tasks"]]
    out = CASES / name
    out.mkdir(parents=True, exist_ok=True)
    for f in ("plan.md", "spec.md"):
        if (cycle / f).exists():
            shutil.copy(cycle / f, out / f)

    case = {
        "version": 1,
        "name": name,
        "project": project,
        "repo": str(repo),
        "source": {"cycle": str(cycle), "run": run.name},
        "base_tree": base,
        "final_tree": final,
        "base_ref": pin(repo, name, "base", base),
        "final_ref": pin(repo, name, "final", final),
        "stack_name": stack.get("name"),
        "stack": stack,
        "setup": [{"cwd": ".", "cmd": s.split()} for s in a.setup] if a.setup else default_setup(stack, repo, base),
        "tasks": tasks,
        "hidden_tests": hidden,
        "hidden_support": support,
        "baseline": baseline(cycle, runs),
    }
    (out / "case.json").write_text(json.dumps(case, indent=2, ensure_ascii=False))
    print(f"{name}: {len(tasks)} tasks, {len(hidden)} testes de oráculo, verify={case['baseline']['verify']} → {out}")


def list_cases(_a):
    for c in sorted(CASES.glob("*/case.json")):
        d = json.loads(c.read_text())
        print(f"{d['name']}\t{len(d['tasks'])} tasks\t{len(d['hidden_tests'])} testes\t{d['repo']}")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("capture")
    c.add_argument("--cycle", required=True)
    c.add_argument("--repo")
    c.add_argument("--run")
    c.add_argument("--name")
    c.add_argument("--setup", action="append")
    c.set_defaults(fn=capture)
    sub.add_parser("list").set_defaults(fn=list_cases)
    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
