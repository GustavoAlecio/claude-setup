#!/usr/bin/env python3
"""
Compares eval variants from engine/eval.mjs results.

  eval-report.py DIR [DIR...] [--baseline NAME] [--json]

Reads every eval.json under the dirs. Per variant: grade pass rate (the cycle's accepted tests on the
replay's tree), tasks done, tier0 pass, escalations, tokens and cost. A variant only wins if it keeps the
baseline's grade on the cases both ran and costs less, or raises the grade.
"""
import argparse
import json
from collections import defaultdict
from pathlib import Path
from statistics import mean


def load(dirs):
    for d in dirs:
        for p in Path(d).expanduser().rglob("eval.json"):
            yield json.loads(p.read_text())


def summary(rows):
    return {
        "runs": len(rows),
        "cases": len({r["case"] for r in rows}),
        "grade_pass": mean(1 if r["grade_pass"] else 0 for r in rows),
        "tasks_done": mean(r["tasks_done"] / r["tasks_total"] if r["tasks_total"] else 0 for r in rows),
        "tier0_pass": mean(r["tier0_pass"] / r["tasks_total"] if r["tasks_total"] else 0 for r in rows),
        "escalations": sum(r["escalations"] for r in rows),
        "out_tokens": mean(r["out_tokens"] for r in rows),
        "cost_usd": mean(r["cost_usd"] for r in rows),
        "errors": sum(1 for r in rows if r.get("error")),
    }


def verdict(base, cand):
    if cand["grade_pass"] > base["grade_pass"]:
        return "melhor: nota subiu"
    if cand["grade_pass"] < base["grade_pass"]:
        return "pior: nota caiu"
    if cand["cost_usd"] < base["cost_usd"]:
        return f"melhor: mesma nota, {1 - cand['cost_usd'] / base['cost_usd']:.0%} mais barato" if base["cost_usd"] else "igual"
    return "pior: mesma nota, mais caro" if cand["cost_usd"] > base["cost_usd"] else "igual"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--baseline", default="baseline")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    by_variant = defaultdict(list)
    for r in load(a.dirs):
        by_variant[r["variant"]].append(r)
    if not by_variant:
        raise SystemExit("nenhum eval.json encontrado")

    out = {"variants": {v: summary(rows) for v, rows in sorted(by_variant.items())}, "comparisons": {}}
    base_rows = by_variant.get(a.baseline, [])
    base_cases = {r["case"] for r in base_rows}
    for v, rows in sorted(by_variant.items()):
        if v == a.baseline or not base_rows:
            continue
        shared = base_cases & {r["case"] for r in rows}
        if not shared:
            continue
        b = summary([r for r in base_rows if r["case"] in shared])
        c = summary([r for r in rows if r["case"] in shared])
        out["comparisons"][v] = {"shared_cases": len(shared), "verdict": verdict(b, c), "baseline": b, "variant": c}

    if a.json:
        print(json.dumps(out, indent=2, ensure_ascii=False))
        return
    print("| variante | runs | casos | nota | tasks done | tier0 | escaladas | tokens saída | custo médio | erros |")
    print("|---|---|---|---|---|---|---|---|---|---|")
    for v, s in out["variants"].items():
        print(f"| {v} | {s['runs']} | {s['cases']} | {s['grade_pass']:.0%} | {s['tasks_done']:.0%} | {s['tier0_pass']:.0%} | "
              f"{s['escalations']} | {s['out_tokens']:,.0f} | ${s['cost_usd']:.2f} | {s['errors']} |")
    for v, c in out["comparisons"].items():
        print(f"\n{v} vs {a.baseline} ({c['shared_cases']} casos em comum): {c['verdict']}")
    if any(s["runs"] < 3 for s in out["variants"].values()):
        print("\naviso: menos de 3 runs numa variante; uma execução só não decide nada")


if __name__ == "__main__":
    main()
