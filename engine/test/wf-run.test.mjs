import { test } from "node:test";
import assert from "node:assert/strict";
import { runWorkflow } from "../wf-run.mjs";
import { shExec } from "../workflow-runner.mjs";

const STACK = { rules_dir: ".claude/rules", adr_dir: "docs/adr", g1_task_reviewer: "flutter-architecture" };

test("runWorkflow: agents go through the SDK, G0 and rollback through exec, cost is the sum of the agents", async () => {
  const models = [];
  let g1 = 0;
  const queryFn = ({ options }) => (async function* () {
    models.push(options.model);
    const dev = options.outputFormat.schema.required.includes("files_changed");
    const out = dev ? { status: "done", summary: "s", files_changed: ["lib/a.dart"] } : ++g1 <= 2 ? { gate: "G1", verdict: "fail", findings: [{ id: "X", severity: "major", file: "lib/a.dart", rule_ref: `r${g1}`, message: "m" }] } : { gate: "G1", verdict: "pass", findings: [] };
    yield { type: "result", subtype: "success", is_error: false, structured_output: out, modelUsage: { m: { outputTokens: 5 } }, total_cost_usd: 0.5, num_turns: 1 };
  })();
  const cmds = [];
  const exec = async (cmd, o) => {
    cmds.push(o.label);
    if (o.label.startsWith("g0")) return { code: 0, stdout: JSON.stringify({ gate: "G0", verdict: "pass", findings: [], snapshot: "t", changed_files: ["lib/a.dart"] }), stderr: "" };
    return { code: 0, stdout: "restored 1 path(s) to cp0", stderr: "" };
  };
  const args = { project_path: "/r", run_dir: "/d", stack_name: "flutter", stack: STACK, checkpoint: "cp0", plan_path: "p", spec_path: "s", tasks: [{ id: "T1", complexity: "S" }] };
  const r = await runWorkflow({ name: "smart-implement", args, queryFn, exec });
  assert.equal(r.result.status, "done");
  assert.equal(r.result.tasks[0].tier, "sonnet");
  assert.deepEqual(cmds, ["g0:T1#1", "g0:T1#2", "rollback:T1", "event:T1", "g0:T1#3"]);
  assert.deepEqual(r.calls.map((c) => c.label), ["dev:T1#1@haiku", "g1:T1#1", "dev:T1#2@haiku", "g1:T1#2", "dev:T1#3@sonnet", "g1:T1#3"]);
  assert.equal(r.cost_usd, 3);
  assert.equal(r.out_tokens, 30);
});

test("shExec: returns the exit code and output instead of throwing", async () => {
  const exec = shExec({ cwd: "/" });
  assert.deepEqual(await exec("echo hi; echo err >&2; exit 3"), { code: 3, stdout: "hi\n", stderr: "err\n" });
  assert.equal((await exec("pwd")).stdout, "/\n");
});
