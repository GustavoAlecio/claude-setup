#!/usr/bin/env bash
# Smoke tests for the scripts and skills outside the Smart Flow (tracker, PR, app). Uses the repo's bin/.
set -euo pipefail
BIN="$(cd "$(dirname "$0")/../bin" && pwd)"
SKILLS="$(cd "$BIN/../skills" && pwd)"
DOCS_ROOT="$(cd "$BIN/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
tmp() { mktemp -d; }

# get-project, to-slug and current_json have a copy in the Smart Flow too: each repo tests its own.
echo "- get-project: one naming rule (remote, git root, worktree, outside git, divergence)"
T=$(tmp); H="$T/home"; mkdir -p "$H/workflow"
gp() { (cd "$1" && CLAUDE_HOME="$H" bash "$BIN/get-project.sh" 2>"$T/err"); }
git -C "$T" init -q local_name; git -C "$T/local_name" remote add origin git@host:org/My_Repo.git
mkdir -p "$T/local_name/app/lib"
[ "$(gp "$T/local_name")" = "My-Repo" ] || fail "remote name"
[ "$(gp "$T/local_name/app/lib")" = "My-Repo" ] || fail "subdirectory"
[ ! -s "$T/err" ] || fail "stderr without divergence"
git -C "$T" init -q main_repo; echo a > "$T/main_repo/a.txt"
git -C "$T/main_repo" add .; git -C "$T/main_repo" -c user.email=t@t -c user.name=t commit -qm init
[ "$(gp "$T/main_repo")" = "main-repo" ] || fail "no remote"
git -C "$T/main_repo" worktree add -q "$T/wt-checkout"
[ "$(gp "$T/wt-checkout")" = "main-repo" ] || fail "worktree without remote"
mkdir -p "$T/plain_dir"
[ "$(gp "$T/plain_dir")" = "plain-dir" ] || fail "outside git"
git -C "$T" init -q old_name; git -C "$T/old_name" remote add origin https://host/org/new-name.git
mkdir -p "$H/workflow/old_name"
[ "$(gp "$T/old_name")" = "old_name" ] || fail "divergence stdout"
[ "$(cat "$T/err")" = "workflow existente em old_name; usando old_name (remote: new-name)" ] || fail "divergence stderr"
mkdir -p "$H/workflow/new-name"
[ "$(gp "$T/old_name")" = "new-name" ] || fail "remote workflow wins when both exist"
[ "$(cd "$T/local_name" && CLAUDE_HOME="$H" bash -c "source '$BIN/get-project.sh'")" = "" ] || fail "sourcing prints"
! grep -q CURRENT_PROJECT "$BIN/get-project.sh" || fail "CURRENT_PROJECT still read"


echo "- agents: no reviewer describes one product"
! grep -nIiE 'r10|betting|sports platform|per project CLAUDE' "$DOCS_ROOT"/agents/*.md || fail "a reviewer names one product"

echo "- agents: the architecture and testing reviewers take conventions from the project, not from one app"
for a in flutter-architecture flutter-testing python-architecture react-architecture; do
  f="$DOCS_ROOT/agents/$a.md"
  grep -q '^## Project context$' "$f" || fail "$a: no project context"
  grep -q '^### Principles: hold by default$' "$f" && grep -q '^### Conventions: only the ones this project has$' "$f" || fail "$a: principles and conventions not separated"
  ! grep -nE 'app_router|_providers\.dart|resolve\(\)|project convention|rest_backend|dataloader|business_logic/|env_settings|hooks/api|packages/shared|wouter|mocktail|bloc_test' "$f" || fail "$a: carries one project's convention"
done

echo "- current_json: update_json writes any path atomically under its own lock"
T=$(tmp)
python3 - "$T" "$BIN" <<'PY2'
import sys; from pathlib import Path
sys.path.insert(0, sys.argv[2])
from current_json import update_json
d = Path(sys.argv[1])
update_json(d / "x.json", d / ".x.json.lock", lambda x: {**x, "n": x.get("n", 0) + 1}, default={"n": 10})
r = update_json(d / "x.json", d / ".x.json.lock", lambda x: {**x, "n": x["n"] + 1})
assert r == {"n": 12}, r
PY2
[ -z "$(find "$T" -name '*.tmp')" ] || fail "update_json left .tmp"


echo "- to-slug: accents are transliterated"
[ "$(bash "$BIN/to-slug.sh" "Mínimo Ação — Phase 3g.3")" = "minimo-acao-phase-3g-3" ] || fail "to-slug"


echo "- app/install.sh: running sessions stop the install, --force skips the check, unreachable engine only warns"
INSTALL="$(cd "$(dirname "$0")/../app" && pwd)/install.sh"
ROOT=$(tmp); SRV=$(tmp); mkdir -p "$ROOT/.dashboard/engine-sessions" "$SRV/api"
printf '%s' '[{"id":"s-run","status":"running","project":"demo","command":"/plan"},{"id":"s-perm","status":"waiting_permission","project":"demo","command":"/fix"},{"id":"s-idle","status":"idle","project":"demo","command":"/status"}]' > "$SRV/api/sessions"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$SRV" >/dev/null 2>&1 &
FAKE_ENGINE=$!
trap 'kill "$FAKE_ENGINE" 2>/dev/null || true' EXIT
echo "$FAKE_ENGINE" > "$ROOT/.dashboard/engine-sessions/engine.pid"
for _ in $(seq 1 50); do
  lsof -nP -a -p "$FAKE_ENGINE" -iTCP -sTCP:LISTEN >/dev/null 2>&1 && break
  sleep 0.1
done
# Belt and braces: if the source guard ever regresses, main() must die on the stub before touching /Applications.
STUBS=$(tmp); for b in flutter osascript open; do printf '#!/bin/sh\necho "stub $0 called" >&2\nexit 97\n' > "$STUBS/$b"; chmod +x "$STUBS/$b"; done
guard() { PATH="$STUBS:$PATH" WORKFLOW_ROOT="$1" bash -c 'source "$1"; shift; guard_sessions "$@"' guard "$INSTALL" "${@:2}"; }
PATH="$STUBS:$PATH" bash -c 'source "$1" --force; echo sourced-ok' guard "$INSTALL" 2>"$ROOT/src" | grep -q sourced-ok || fail "install.sh: sourcing ran main"
! grep -q "stub" "$ROOT/src" || fail "install.sh: sourcing reached a build/quit command" 
got=0; guard "$ROOT" 2>"$ROOT/err" || got=$?
[ "$got" = 1 ] || fail "install guard: expected exit 1 with running sessions, got $got"
grep -q "s-run	running	demo	/plan" "$ROOT/err" || fail "install guard: running session not listed"
grep -q "s-perm	waiting_permission" "$ROOT/err" || fail "install guard: waiting_permission session not listed"
! grep -q "s-idle" "$ROOT/err" || fail "install guard: idle session listed"
guard "$ROOT" --force 2>/dev/null || fail "install guard: --force must pass"
printf '%s' '[{"id":"s-idle","status":"idle"}]' > "$SRV/api/sessions"
guard "$ROOT" 2>/dev/null || fail "install guard: idle-only engine must pass"
kill "$FAKE_ENGINE"; wait "$FAKE_ENGINE" 2>/dev/null || true
guard "$ROOT" 2>"$ROOT/err" || fail "install guard: unreachable engine must pass"
grep -q "engine inacessível" "$ROOT/err" || fail "install guard: no warning for an unreachable engine"
guard "$(tmp)" 2>/dev/null || fail "install guard: missing engine.pid must pass"

echo "- release-base.sh: maior versão, preferência por release/X.Y.Z e fallback /main"
RB="$BIN/release-base.sh"
out=$(printf '%s\n' release/3.12.0/main release/3.12.0/notified_feature release/3.12.0/merge-3.13 release/stable-merge-main release/draft release-1.0.0 release/3.11.0 | "$RB")
[ "$out" = "$(printf 'release/3.12.0/main\n3.12.0')" ] || fail "release-base: fixture da spec ($out)"
out=$(printf '%s\n' release/0.0.3 release/0.0.4 | "$RB")
[ "$out" = "$(printf 'release/0.0.4\n0.0.4')" ] || fail "release-base: 0.0.4 vs 0.0.3 ($out)"
out=$(printf '%s\n' release/1.0.0 release/1.0.0/main | "$RB")
[ "$(sed -n 1p <<<"$out")" = "release/1.0.0" ] || fail "release-base: release/X.Y.Z deve vencer /main"
got=0; out=$(printf '%s\n' release/2.0.0/a release/2.0.0/b release/1.0.0 | "$RB") || got=$?
[ "$got" = 3 ] || fail "release-base: esperava exit 3, veio $got"
[ "$out" = "$(printf 'release/2.0.0/a\nrelease/2.0.0/b')" ] || fail "release-base: candidatas ($out)"
got=0; out=$(printf '%s\n' main release/draft release/stable-x release-1.0.0 | "$RB") || got=$?
[ "$got" = 1 ] && [ -z "$out" ] || fail "release-base: nada casa deveria sair 1 sem saída"

echo "- skills: kickoff and pr-open"
echo "- skills: greps de kickoff, adr, pr-open e dev-implementer"
grep -q "release-base.sh" "$DOCS_ROOT/skills/kickoff/SKILL.md" || fail "kickoff: não chama release-base.sh"
grep -qF 'wf-report.py seed --workflow-dir "$WF_DIR" --tracker "$REF"' "$SKILLS/kickoff/SKILL.md" || fail "kickoff: card route does not seed through wf-report.py"
grep -qF 'wf-report.py seed --workflow-dir "$WF_DIR" --manual-file' "$SKILLS/kickoff/SKILL.md" || fail "kickoff: manual route does not seed through wf-report.py"
[ "$(grep -c 'wf-report.py active --workflow-dir' "$SKILLS/kickoff/SKILL.md")" = 2 ] || fail "kickoff: both routes check the active flow through wf-report.py"
! grep -qE 'current_json|json.load\(open' "$SKILLS/kickoff/SKILL.md" || fail "kickoff still reads or writes current.json itself"
grep -q "wf-report.py stage-end kickoff " "$SKILLS/kickoff/SKILL.md" || fail "kickoff: no stage-end"
grep -q 'Resetar.*OK do usu.*wf-report.py reset' "$SKILLS/kickoff/SKILL.md" || fail "kickoff: reset must follow the Resetar OK"
[ "$(grep -c 'wf-report.py reset' "$SKILLS/kickoff/SKILL.md")" = "1" ] || fail "kickoff: reset outside the Resetar branch"
! grep -q 'wf-report.py' "$SKILLS/pr-open/SKILL.md" || fail "pr-open must not write the report"
grep -q -- '--from-complete' "$SKILLS/pr-open/SKILL.md" || fail "pr-open: no --from-complete contract"
MISSING=$(cd "$SKILLS" && for s in review approve-review post-review refine ado-refine; do echo "$s/SKILL.md"; done | xargs grep -L 'source ~/.claude/bin/get-project.sh' || true)
[ -z "$MISSING" ] || fail "skills without get-project: $MISSING"
! grep -qE "ado_id|linear_key" "$DOCS_ROOT/skills/kickoff/SKILL.md" "$DOCS_ROOT/skills/pr-open/SKILL.md" "$DOCS_ROOT/skills/pr-status/SKILL.md" || fail "skills ainda citam ado_id/linear_key"
grep -q "ADRs propostas" "$DOCS_ROOT/skills/pr-open/SKILL.md" || fail "pr-open: sem seção ADRs propostas"

echo "- to-app: asks the connected app to open this session at the CLI's cwd; without a session it refuses"
C=$(tmp); mkdir -p "$C/.claude/sessions" "$C/.claude/workflow/.dashboard/engine-sessions" "$C/stub"
SID=11111111-1111-4111-8111-111111111111
echo "{\"pid\":4242,\"sessionId\":\"$SID\",\"cwd\":\"/repos/demo/pkg\"}" > "$C/.claude/sessions/4242.json"
printf '#!/bin/sh\necho "$@" >> "%s/opened"\n' "$C" > "$C/stub/open"; chmod +x "$C/stub/open"
printf '#!/bin/sh\nexit 1\n' > "$C/stub/pgrep"; chmod +x "$C/stub/pgrep"  # no instance open: falls back to open -b
python3 - "$C" <<'PY' &
import http.server, json, sys
root = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def reply(self, body):
        self.send_response(200); self.send_header("content-type", "application/json"); self.end_headers()
        self.wfile.write(json.dumps(body).encode())
    def do_GET(self): self.reply({"clients": 1})
    def do_POST(self):
        open(f"{root}/posted", "w").write(self.path + " " + self.rfile.read(int(self.headers["content-length"])).decode())
        self.reply({"clients": 1})
s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(f"{root}/.claude/workflow/.dashboard/engine-sessions/engine.json", "w").write(json.dumps({"pid": 1, "port": s.server_port}))
s.serve_forever()
PY
SRV=$!
for _ in $(seq 50); do [ -s "$C/.claude/workflow/.dashboard/engine-sessions/engine.json" ] && break; sleep 0.1; done
OUT=$(PATH="$C/stub:$PATH" CLAUDE_HOME="$C/.claude" CLAUDE_CODE_SESSION_ID=$SID CLAUDE_PID=4242 python3 "$BIN/to-app.py")
kill $SRV; wait $SRV 2>/dev/null || true
[ "$(cat "$C/posted")" = "/api/ui/open-terminal {\"sdkSessionId\": \"$SID\", \"cwd\": \"/repos/demo/pkg\"}" ] || fail "to-app body: $(cat "$C/posted")"
grep -q -- "-b dev.claudesetup.claudeFlow" "$C/opened" || fail "to-app did not bring the app forward"
case "$OUT" in "sessao 11111111 enviada"*) ;; *) fail "to-app output: $OUT" ;; esac
env -u CLAUDE_CODE_SESSION_ID CLAUDE_HOME="$C/.claude" python3 "$BIN/to-app.py" 2>/dev/null && fail "to-app without a session must fail"

echo "- tracker: org by root or explicit project, card ref per kind, ado env"
C=$(tmp); mkdir -p "$C/.claude/workflow" "$C/rivet/app" "$C/lumen/app" "$C/loose" "$C/other"
cat > "$C/.claude/workflow/.dashboard.json" <<JSON
{"orgs": [
  {"name": "RVT", "roots": ["$C/rivet"], "tracker": {"kind": "ado", "org": "Rivet Corp", "project": "Rivet App", "base": "release"}},
  {"name": "Lumen", "roots": ["$C/lumen"], "tracker": {"kind": "jira", "site": "x.atlassian.net", "project": "LC", "email": "e"}},
  {"name": "Bare", "roots": ["$C/other"]}
 ],
 "projects": [{"name": "loose", "path": "$C/loose", "org": "Lumen"}]}
JSON
trk() { CLAUDE_HOME="$C/.claude" python3 "$BIN/tracker.py" "$@"; }
[ "$(trk resolve "$C/rivet/app" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d["org"],d["tracker"]["kind"])')" = "RVT ado" ] || fail "resolve by root"
[ "$(trk resolve "$C/loose" | python3 -c 'import json,sys;print(json.load(sys.stdin)["org"])')" = "Lumen" ] || fail "resolve by explicit project"
[ "$(trk resolve "$C/other")" = '{"org": "Bare", "tracker": null}' ] || fail "org without tracker"
[ "$(trk resolve /nowhere)" = '{"org": null, "tracker": null}' ] || fail "outside every org"
[ "$(trk ref '#4821' "$C/rivet/app")" = '{"kind": "ado", "id": "4821", "url": "https://dev.azure.com/Rivet%20Corp/Rivet%20App/_workitems/edit/4821"}' ] || fail "ado ref"
trk ref LC-1 "$C/rivet/app" >/dev/null 2>&1 && fail "a key is not an ADO card"
[ "$(trk ref 77 "$C/lumen/app")" = '{"kind": "jira", "id": "LC-77", "url": "https://x.atlassian.net/browse/LC-77"}' ] || fail "jira number gets the project key"
[ "$(trk ref lc-9 "$C/lumen/app" | python3 -c 'import json,sys;print(json.load(sys.stdin)["id"])')" = "LC-9" ] || fail "jira key uppercased"
rc=0; trk ref 1 "$C/other" >/dev/null 2>&1 || rc=$?; [ "$rc" = 2 ] || fail "no tracker exits 2"
[ "$(trk env "$C/rivet/app")" = "$(printf "export ADO_ORG='Rivet Corp'\nexport ADO_PROJECT='Rivet App'")" ] || fail "ado env"
[ -z "$(trk env "$C/lumen/app")" ] || fail "jira has no env"

echo "- pr-registry: register stores the card as tracker, or null without one"
H=$(tmp); git -C "$H" init -q demo; mkdir -p "$H/.claude"; ln -s "$BIN" "$H/.claude/bin"
(cd "$H/demo" && HOME="$H" CLAUDE_HOME="$H/.claude" bash "$BIN/pr-registry.sh" register 7 feat/x main "T" https://github.com/o/demo/pull/7 jira LC-1 https://x/browse/LC-1 >/dev/null)
(cd "$H/demo" && HOME="$H" CLAUDE_HOME="$H/.claude" bash "$BIN/pr-registry.sh" register 8 feat/y main "U" https://github.com/o/demo/pull/8 >/dev/null)
python3 -c "
import json,sys
prs={p['pr_number']:p for p in json.load(open(sys.argv[1]))['prs']}
assert prs[7]['tracker']=={'kind':'jira','id':'LC-1','url':'https://x/browse/LC-1'}, prs[7]
assert prs[8]['tracker'] is None and 'ado_id' not in prs[8], prs[8]
" "$H/.claude/workflow/demo/prs.json" || fail "registry tracker"

echo "- gen.sh: a project with repo whose gate pr has no map fails (sandbox, never the committed fixtures)"
T=$(tmp); G="$T/app/test/fixtures"; mkdir -p "$G/src"
cp "$DOCS_ROOT/app/test/fixtures/gen.sh" "$G/gen.sh"
cat > "$G/src/semmapa.json" <<'JSON'
{"current": {"feature": "Sem mapa", "start_date": "2026-03-12T08:00:00Z", "exec": {}},
 "runs": [],
 "repo": {"base": {"lib/a.dart": "a\n"}, "tree": {"lib/a.dart": "b\n"}},
 "files": {"pr.diff": ""},
 "report": [
  {"cmd": "stage-start", "stage": "plan"},
  {"cmd": "brief", "name": "plan", "file": {"summary": "Plano sem mapa.", "artifact": "plan.md"}},
  {"cmd": "stage-start", "stage": "complete"},
  {"cmd": "brief", "name": "pr", "file": {"summary": "PR sem mapa.", "artifact": "pr.diff"}}
 ]}
JSON
bash "$G/gen.sh" >/dev/null 2>"$T/err" && fail "gen.sh with repo and no map must fail"
grep -q "semmapa.json tem repo e o gate pr ficou sem map" "$T/err" || fail "gen.sh guard message: $(cat "$T/err")"

echo "OK"
