import { execFile } from "node:child_process";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

export function loadWorkflow(name, file = join(ROOT, "workflows", `${name}.js`)) {
  const src = readFileSync(file, "utf8").replace("export const meta", "const meta");
  const fn = new AsyncFunction("args", "budget", "agent", "parallel", "pipeline", "log", "phase", "workflow", "exec", src);
  return ({ args, agent, exec, workflow = async () => null, log = () => {}, budget = { spent: () => 0, total: null, remaining: () => Infinity } }) => {
    const parallel = (thunks) => Promise.all(thunks.map((t) => t().catch(() => null)));
    return fn(args, budget, agent, parallel, null, log, () => {}, workflow, exec);
  };
}

// exec() for the deterministic steps (G0, rollback): no model relays a script's output. Never throws: the workflow
// reads the exit code.
export function shExec({ cwd, signal, log = () => {} }) {
  return (cmd, o = {}) =>
    new Promise((resolve) => {
      const started = Date.now();
      execFile("/bin/bash", ["-c", cmd], { cwd: typeof cwd === "function" ? cwd() : cwd, maxBuffer: 64 << 20, signal }, (err, stdout, stderr) => {
        const code = err ? (typeof err.code === "number" ? err.code : 1) : 0;
        log(`${o.label || "exec"}: exit ${code} (${Date.now() - started}ms)`);
        resolve({ code, stdout: String(stdout), stderr: String(stderr || err?.message || "") });
      });
    });
}

export function agentBody(type, dir) {
  return readFileSync(join(dir, `${type}.md`), "utf8").replace(/^---\n[\s\S]*?\n---\n/, "").trim();
}

// agent() for workflows outside the Workflow tool. Same contract the scripts rely on: null without throwing only
// for a stop or an API error; any other failure throws, so the workflow judges it as a missing result.
export function sdkAgent({ cwd, agentsDir = join(ROOT, "agents"), modelMap = {}, roleModels = {}, permissionMode = "bypassPermissions", env = {}, abortController, queryFn, log = () => {} }) {
  let outTokens = 0;
  let cost = 0;
  const calls = [];

  async function agent(prompt, o = {}) {
    const append = o.agentType ? agentBody(o.agentType, agentsDir) : undefined;
    const options = {
      cwd: typeof cwd === "function" ? cwd() : cwd,
      model: roleModels[o.label?.split(":")[0]] || modelMap[o.model] || o.model,
      permissionMode,
      allowDangerouslySkipPermissions: permissionMode === "bypassPermissions",
      settingSources: ["user", "project"],
      systemPrompt: { type: "preset", preset: "claude_code", ...(append ? { append } : {}) },
      env: { ...process.env, ...env },
      ...(o.schema ? { outputFormat: { type: "json_schema", schema: o.schema } } : {}),
      ...(o.effort ? { effort: o.effort } : {}),
      ...(abortController ? { abortController } : {}),
    };
    const started = Date.now();
    const run = queryFn || (await import("@anthropic-ai/claude-agent-sdk")).query;
    let result = null;
    for await (const m of run({ prompt, options })) if (m.type === "result") result = m;
    const usage = Object.values(result?.modelUsage || {});
    const out = usage.reduce((n, u) => n + (u.outputTokens || 0), 0);
    outTokens += out;
    cost += result?.total_cost_usd || 0;
    calls.push({ label: o.label, model: options.model, subtype: result?.subtype ?? null, out_tokens: out, cost_usd: result?.total_cost_usd || 0, turns: result?.num_turns ?? 0, ms: Date.now() - started });
    log(`${o.label || "agent"} @${options.model}: ${result?.subtype ?? "sem resultado"} (${out} tokens de saida)`);

    if (!result || result.terminal_reason === "api_error" || result.terminal_reason === "model_error" || String(result.terminal_reason || "").startsWith("aborted")) return null;
    if (result.subtype !== "success" || result.is_error) throw new Error(`${o.label || "agent"}: ${result.subtype} ${result.terminal_reason || ""}`.trim());
    if (!o.schema) return result.result;
    if (result.structured_output == null) throw new Error(`${o.label || "agent"}: sem structured_output`);
    return result.structured_output;
  }

  return {
    agent,
    calls,
    budget: { spent: () => outTokens, total: null, remaining: () => Infinity },
    cost: () => cost,
  };
}
