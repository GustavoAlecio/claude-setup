import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { applyVariant, score } from "../eval.mjs";
import { sdkAgent } from "../workflow-runner.mjs";

const fakeQuery = (result) => async function* () { yield { type: "assistant" }; if (result) yield { type: "result", modelUsage: { m: { outputTokens: 7 } }, total_cost_usd: 0.01, num_turns: 2, ...result }; };

function agentsDir() {
  const d = mkdtempSync(join(tmpdir(), "agents-"));
  writeFileSync(join(d, "dev-implementer.md"), "---\nname: dev\n---\nVocê implementa.\n");
  return d;
}

test("applyVariant: tier0_map by complexity:risk, then tier_shift clamped to haiku..opus", () => {
  const tasks = [{ id: "T1", complexity: "M", risk: "high", tier0: "opus" }, { id: "T2", complexity: "S" }, { id: "T3", complexity: "L", tier0: "opus" }];
  assert.deepEqual(applyVariant(tasks, { tier0_map: { "M:high": "sonnet" } }).map((t) => t.tier0), ["sonnet", "haiku", "opus"]);
  assert.deepEqual(applyVariant(tasks, { tier_shift: -1 }).map((t) => t.tier0), ["sonnet", "haiku", "sonnet"]);
  assert.deepEqual(applyVariant(tasks, { tier_shift: 1 }).map((t) => t.tier0), ["opus", "sonnet", "opus"]);
  assert.deepEqual(applyVariant(tasks).map((t) => t.tier0), ["opus", "haiku", "opus"]);
});

test("score: counts tier0 passes and escalations; a crash scores as crashed and failing", () => {
  const s = score({ status: "done", tasks: [{ status: "done", attempts: 1 }, { status: "done", attempts: 3, escalations: [{}] }] }, { verdict: "pass", blocking: 0 });
  assert.deepEqual([s.status, s.tasks_done, s.tier0_pass, s.escalations, s.attempts, s.grade_pass], ["done", 2, 1, 1, 4, true]);
  const c = score(null, null);
  assert.deepEqual([c.status, c.grade_pass, c.tasks_total], ["crashed", false, 0]);
});

test("sdkAgent: structured output, agent body appended, tokens and cost metered", async () => {
  let seen;
  const queryFn = (q) => { seen = q; return fakeQuery({ subtype: "success", is_error: false, structured_output: { status: "done" } })(); };
  const sdk = sdkAgent({ cwd: "/w", agentsDir: agentsDir(), modelMap: { opus: "claude-opus-x" }, roleModels: { g1: "sonnet" }, queryFn });
  await sdk.agent("p", { model: "opus", schema: { type: "object" }, label: "g1:T1#1" });
  assert.equal(seen.options.model, "sonnet");
  const out = await sdk.agent("p", { model: "opus", agentType: "dev-implementer", schema: { type: "object" }, label: "dev:T1#1@opus" });
  assert.deepEqual(out, { status: "done" });
  assert.equal(seen.options.model, "claude-opus-x");
  assert.equal(seen.options.systemPrompt.append, "Você implementa.");
  assert.deepEqual(seen.options.outputFormat, { type: "json_schema", schema: { type: "object" } });
  assert.equal(sdk.budget.spent(), 14);
  assert.equal(sdk.cost(), 0.02);
});

test("sdkAgent: API error resolves null (workflow stops), other failures throw (workflow judges the diff)", async () => {
  const api = sdkAgent({ cwd: "/w", queryFn: fakeQuery({ subtype: "error_during_execution", is_error: true, terminal_reason: "api_error" }) });
  assert.equal(await api.agent("p", { model: "haiku" }), null);
  const turns = sdkAgent({ cwd: "/w", queryFn: fakeQuery({ subtype: "error_max_turns", is_error: true, terminal_reason: "max_turns" }) });
  await assert.rejects(turns.agent("p", { model: "haiku" }), /error_max_turns/);
  const noSchema = sdkAgent({ cwd: "/w", queryFn: fakeQuery({ subtype: "success", is_error: false }) });
  await assert.rejects(noSchema.agent("p", { model: "haiku", schema: {} }), /sem structured_output/);
  const none = sdkAgent({ cwd: "/w", queryFn: fakeQuery(null) });
  assert.equal(await none.agent("p", {}), null);
});
