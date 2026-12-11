import { loadWorkflow as load } from '../engine/workflow-runner.mjs'

// Tests stub G0 and rollback by label like any agent; this turns those stubs into what exec() returns.
export function execVia(agent, cmds = {}) {
  return async (cmd, o) => {
    cmds[o.label] = cmd
    if (o.label.startsWith('event')) return { code: 0, stdout: '', stderr: '' }
    const out = await agent(cmd, o)
    if (out == null) return { code: 1, stdout: '', stderr: 'stub' }
    if ('ok' in out) return { code: out.ok ? 0 : 1, stdout: out.output, stderr: '' }
    return { code: 0, stdout: JSON.stringify(out), stderr: '' }
  }
}

export function loadWorkflow(name) {
  const run = load(name)
  return ({ exec, ...rest }) => run({ ...rest, exec: exec || execVia(rest.agent) })
}

export const STACK = {
  rules_dir: '.claude/rules', adr_dir: 'docs/adr', g1_task_reviewer: 'flutter-architecture',
  g1_reviewers: ['flutter-architecture', 'dart-correctness'], g2_agent: 'qa-flutter', g2_device: 'macos',
}
export const pass = gate => ({ gate, verdict: 'pass', findings: [], snapshot: 'cpN' })
export function meteredBudget() {
  let spent = 0
  return { spend: n => { spent += n }, spent: () => spent, total: null, remaining: () => Infinity }
}
export const fail = (gate, file, rule) => ({ gate, verdict: 'fail', findings: [{ id: 'X', severity: 'major', file, rule_ref: rule, message: 'm' }] })
