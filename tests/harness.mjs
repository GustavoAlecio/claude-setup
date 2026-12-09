export { loadWorkflow } from '../engine/workflow-runner.mjs'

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
