---
id: 0026
title: Fluxo Smart orquestrado pela engine
status: accepted
date: 2026-10-07
affects: ["engine/**", "workflows/*.js", "skills/implement/SKILL.md", "skills/verify/SKILL.md", "skills/plan/SKILL.md", "tests/harness.mjs", "bin/wf-run.sh"]
supersedes: []
superseded_by: []
tags: [engine, agents, workflow]
---

# 0026 — Fluxo Smart orquestrado pela engine

## Contexto
`smart-implement`, `smart-verify` e `tot-plan` rodam no Workflow tool do Claude Code. As skills `/implement`, `/verify` e `/plan` chamam esse tool. Por isso, toda skill roda em Anthropic (ADR 0023), e uma org em Antigravity só tem conversa livre.

Os scripts usam pouca API: `agent(prompt, {model, agentType, schema, effort, label, phase})`, `parallel`, `phase`, `log` e `args`. O `tests/harness.mjs` já carrega cada workflow como função comum, com `agent` injetado, e o `tests/ladder.test.mjs` cobre a escada inteira assim. A orquestração não depende do Claude Code, só a execução de cada `agent()`.

## Decisão
- **Runner na engine.** `engine/wf-run.mjs`, chamado por `bin/wf-run.sh`, executa os mesmos `workflows/*.js` pelo loader do harness (`engine/workflow-runner.mjs`). O `agent()` é uma sessão do Agent SDK no `project_path`, com settings do usuário e do projeto, o preset `claude_code` e o corpo de `agents/<nome>.md` como `append`. O `workflow()` aninhado (reentrada do verify) roda no mesmo processo.
- **Passos determinísticos sem modelo.** O runner expõe `exec(cmd)`, que devolve `{code, stdout, stderr}`. O G0 (`gate_g0.py`), o rollback (`wf-checkpoint.sh restore`) e o evento de escalada rodam por ele; nenhum modelo repassa a saída de um script.
- **Processo, não endpoint.** As skills `/implement`, `/verify` e `/plan` (ToT) gravam os args em arquivo e rodam o `wf-run.sh` em background. O runner grava `workflow-result.json` e o custo por agente em `workflow-result.calls.json`, e a skill persiste quando o processo sai. Funciona com ou sem o app aberto e não depende do ciclo de vida da engine HTTP. O progresso segue pelo `events.jsonl` do `run_dir`.
- **Permissão.** Os agentes rodam em modo `auto` por padrão, porque em background ninguém aprova prompts; `--permission-mode` troca o modo.
- **Saída estruturada.** `outputFormat` com o `schema`. Resultado nulo só em parada ou erro de API; qualquer outra falha lança, e o script julga como resultado ausente, como no Workflow tool.
- **Só Claude por ora.** A escada por provider (`orgs[].agent.ladder`), o adapter do `agy` e as filhas como sessões no app ficam para um ADR seguinte.

## Alternativas consideradas
- **Manter o Workflow tool.** O Fluxo fica preso ao Claude Code, e as orgs em Antigravity não têm Fluxo.
- **LangGraph.** Traz checkpointing e grafo explícito, mas troca a escada já testada por um framework Python novo. Também foi descartado na comparação de 2026-10-07.
- **Orquestrar em Python no `bin/`.** Duplica o que a engine já sabe fazer: sessões, gate, SSE, tokens e custo.
- **Endpoint `POST /api/workflows/run` na engine HTTP.** Exige o app aberto e um run que sobreviva a restart da engine (retomar do `events.jsonl`). O processo destacado dispensa os dois; o custo é não ter as filhas como sessões no app.
- **`exec` opcional com fallback para o relay.** Mantém o Workflow tool, mas o ganho fica só fora dele e são dois caminhos até a migração.

## Consequências
- O G0 deixa de custar um agente por tentativa: no replay de `rotulos-padronizados` caiu de 18–36s e US$ 0,06–0,11 para 2–15s e zero, e o ciclo de ~7,5 para 5,7 min.
- O custo por run é a soma exata das sessões, em `workflow-result.calls.json`, o que alimenta o orçamento por ciclo.
- O `/workflows` do Claude Code deixa de mostrar o Fluxo; o acompanhamento é o app ou o `events.jsonl`.
- Conta sem auto mode precisa de `--permission-mode acceptEdits` e de allowlist para os comandos de teste.
- O Workflow tool deixa de ser dependência. Mudanças nos scripts são testadas no harness (`tests/`) e no runner (`engine/test/wf-run.test.mjs`); os evals por replay (`engine/eval.mjs`) usam o mesmo runner.
- Antigravity continua sem Fluxo até o ADR da escada por provider.

## Relacionados
- [[0008-testes-fora-do-g0-incluem-engine]]
- [[0021-gates-como-pergunta-e-fluxo-com-sessao]]
- [[0023-provider-antigravity-com-gate-por-hook-e-home-sombra]]
