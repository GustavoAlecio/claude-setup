#!/usr/bin/env node
// Replays an eval case (bin/eval-case.py capture) through smart-implement in a throwaway worktree and grades the
// result with the cycle's accepted tests. Usage:
//   node eval.mjs --case NAME[,NAME...] [--variant FILE] [--repeat N] [--out DIR] [--keep]
//   node eval.mjs --check --case NAME[,NAME...]   grades the accepted tree itself and records `oracle` in case.json
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";
import { createLog } from "./log.mjs";
import { loadWorkflow, sdkAgent, shExec } from "./workflow-runner.mjs";

const HOME = join(homedir(), ".claude");
const BIN = join(HOME, "bin");
const LADDER = ["haiku", "sonnet", "opus", "fable"];
const TIER0 = { S: "haiku", M: "sonnet", L: "opus" };

export function applyVariant(tasks, v = {}) {
  return tasks.map((t) => {
    const key = `${t.complexity}:${t.risk === "high" ? "high" : "low"}`;
    let tier0 = v.tier0_map?.[key] || t.tier0 || TIER0[t.complexity] || "sonnet";
    if (v.tier_shift) tier0 = LADDER[Math.min(2, Math.max(0, LADDER.indexOf(tier0) + v.tier_shift))];
    return { ...t, tier0 };
  });
}

export function score(result, grade) {
  const tasks = result?.tasks || [];
  const done = tasks.filter((t) => t.status === "done").length;
  return {
    status: result?.status ?? "crashed",
    tasks_done: done,
    tasks_total: tasks.length,
    attempts: tasks.reduce((n, t) => n + (t.attempts || 0), 0),
    escalations: tasks.reduce((n, t) => n + (t.escalations?.length || 0), 0),
    tier0_pass: tasks.filter((t) => t.status === "done" && !t.escalations?.length).length,
    grade_pass: grade?.verdict === "pass",
    grade_blocking: grade?.blocking ?? null,
  };
}

function sh(cmd, args, opts = {}) {
  return execFileSync(cmd, args, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], ...opts }).trim();
}

export function loadCase(name) {
  const dir = existsSync(name) ? resolve(name) : join(HOME, "evals", "cases", name);
  return { dir, ...JSON.parse(readFileSync(join(dir, "case.json"), "utf8")) };
}

// The grader puts the cycle's accepted tests over the replay's tree and lets the deterministic G0 run them,
// so the verdict covers analyze + tests on the whole cycle diff, judged by the same code as production.
function grade(c, wt, cp, dir) {
  const files = [...c.hidden_tests, ...(c.hidden_support || [])];
  sh("git", ["-C", wt, "checkout", c.final_ref, "--", ...files]);
  const p = spawnSync("python3", [join(BIN, "gate_g0.py"), "--repo", wt, "--stack", c.stack_name, "--checkpoint", cp,
    "--tests", c.hidden_tests.join(","), "--run-dir", dir, "--task", "GRADE", "--attempt", "1", "--tier", "eval",
    "--profile", join(dir, "stack.json")], { encoding: "utf8", maxBuffer: 64 << 20 });
  try {
    const v = JSON.parse(p.stdout);
    const blocking = (v.findings || []).filter((f) => ["critical", "major"].includes(f.severity));
    return { verdict: v.verdict, blocking: blocking.length, findings: blocking.slice(0, 30) };
  } catch {
    return { verdict: "error", blocking: null, stderr: (p.stderr || "").slice(-2000) };
  }
}

function checkout(c, ref) {
  const wt = mkdtempSync(join(tmpdir(), `eval-${c.name.slice(0, 40)}-`));
  sh("git", ["-C", c.repo, "worktree", "add", "--detach", "--force", wt, ref]);
  for (const s of c.setup || []) {
    const p = spawnSync(s.cmd[0], s.cmd.slice(1), { cwd: join(wt, s.cwd || "."), encoding: "utf8" });
    if (p.status !== 0) {
      spawnSync("git", ["-C", c.repo, "worktree", "remove", "--force", wt]);
      throw new Error(`setup ${s.cmd.join(" ")}: ${(p.stderr || "").slice(-500)}`);
    }
  }
  return wt;
}

// A case is only worth replaying if the tree the cycle accepted passes its own grade.
export function checkOracle(c, outRoot) {
  const dir = join(outRoot, c.name, "oracle");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "stack.json"), JSON.stringify(c.stack, null, 2));
  const wt = checkout(c, c.final_ref);
  try {
    return grade(c, wt, c.base_tree, dir);
  } finally {
    spawnSync("git", ["-C", c.repo, "worktree", "remove", "--force", wt]);
  }
}

export async function runOne(c, variant, rep, outRoot, keep, log, sdkOverride) {
  const dir = join(outRoot, c.name, variant.name, String(rep));
  const runDir = join(dir, "run");
  mkdirSync(runDir, { recursive: true });
  const started = Date.now();
  let result = null;
  let gradeOut = null;
  let error = null;
  let wt = null;
  const sdk = sdkOverride || sdkAgent({ cwd: () => wt, modelMap: variant.model_map, roleModels: variant.role_models, agentsDir: variant.agents_dir, env: { CLAUDE_FLOW_EVAL: "1" }, log });
  try {
    wt = checkout(c, c.base_ref);
    const cp = sh("bash", [join(BIN, "wf-checkpoint.sh"), "create", wt]);
    const stack = { ...c.stack, ...(variant.stack || {}) };
    writeFileSync(join(runDir, "stack.json"), JSON.stringify(stack, null, 2));
    writeFileSync(join(dir, "stack.json"), JSON.stringify(stack, null, 2));
    const args = {
      project_path: wt,
      workflow_dir: dir,
      run_dir: runDir,
      stack_name: c.stack_name,
      stack,
      checkpoint: cp,
      plan_path: join(c.dir, "plan.md"),
      spec_path: join(c.dir, "spec.md"),
      tasks: applyVariant(c.tasks, variant),
      max_attempts: variant.max_attempts || 5,
      per_tier: variant.per_tier || 2,
    };
    writeFileSync(join(runDir, "args.json"), JSON.stringify(args, null, 2));
    const wf = loadWorkflow("smart-implement", variant.workflow ? resolve(variant.workflow) : undefined);
    result = await wf({ args, agent: sdk.agent, exec: sdk.exec || shExec({ cwd: () => wt, log }), budget: sdk.budget, log });
    writeFileSync(join(runDir, "result.json"), JSON.stringify(result, null, 2));
    gradeOut = grade(c, wt, cp, dir);
  } catch (e) {
    error = String(e?.stack || e).slice(0, 2000);
    log(`${c.name} #${rep}: ${error.split("\n")[0]}`);
  } finally {
    if (wt && keep) log(`worktree mantida em ${wt}`);
    else if (wt) spawnSync("git", ["-C", c.repo, "worktree", "remove", "--force", wt]);
  }
  const rec = {
    case: c.name,
    variant: variant.name,
    repeat: rep,
    ...score(result, gradeOut),
    out_tokens: sdk.budget.spent(),
    cost_usd: Number(sdk.cost().toFixed(4)),
    duration_s: Math.round((Date.now() - started) / 1000),
    error,
    grade: gradeOut,
    calls: sdk.calls,
  };
  writeFileSync(join(dir, "eval.json"), JSON.stringify(rec, null, 2));
  return rec;
}

async function main() {
  const { values } = parseArgs({ options: {
    case: { type: "string" }, variant: { type: "string" }, repeat: { type: "string", default: "1" },
    out: { type: "string" }, keep: { type: "boolean", default: false }, check: { type: "boolean", default: false },
  } });
  if (!values.case) throw new Error("--case obrigatório");
  if (values.check) {
    const outRoot = values.out || join(tmpdir(), "eval-oracle");
    for (const name of values.case.split(",")) {
      const c = loadCase(name);
      let g;
      try {
        g = checkOracle(c, outRoot);
      } catch (e) {
        g = { verdict: "error", stderr: String(e.message || e).slice(0, 500) };
      }
      const { dir, ...stored } = c;
      writeFileSync(join(dir, "case.json"), JSON.stringify({ ...stored, oracle: { verdict: g.verdict, blocking: g.blocking ?? null, checked: new Date().toISOString() } }, null, 2));
      process.stdout.write(`${name}\t${g.verdict}\t${g.blocking ?? ""}\t${g.findings?.[0]?.message?.slice(0, 120) || g.stderr?.slice(0, 120) || ""}\n`);
    }
    return;
  }
  const variant = values.variant ? JSON.parse(readFileSync(values.variant, "utf8")) : { name: "baseline" };
  variant.name ||= "baseline";
  const outRoot = values.out || join(HOME, "evals", "results", new Date().toISOString().replace(/[:.]/g, "-"));
  const log = createLog();
  log(`resultados em ${outRoot}`);
  for (const name of values.case.split(",")) {
    const c = loadCase(name);
    if (c.oracle?.verdict !== "pass") log(`aviso: ${name} sem oráculo verificado (rode --check); a nota não é confiável`);
    for (let rep = 1; rep <= Number(values.repeat); rep++) {
      const r = await runOne(c, variant, rep, outRoot, values.keep, log);
      log(`${r.case} [${r.variant} #${rep}] ${r.status} ${r.tasks_done}/${r.tasks_total} nota=${r.grade_pass ? "pass" : "fail"} ${r.out_tokens} tokens $${r.cost_usd} ${r.duration_s}s`);
    }
  }
}

if (process.argv[1] && resolve(process.argv[1]) === resolve(new URL(import.meta.url).pathname)) {
  main().catch((e) => { process.stderr.write(`${e.stack || e}\n`); process.exit(1); });
}
