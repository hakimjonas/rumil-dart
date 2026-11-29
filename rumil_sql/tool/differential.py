#!/usr/bin/env python3
"""L1 differential acceptance against pinned SQLGlot and SQLFluff.

Reads `conformance/statements.jsonl` (written by `tool/l0.dart`) and
`conformance/l0.json` for the Dart outcome, attempts every statement with
SQLGlot's `spark` dialect and SQLFluff's `sparksql` dialect, and writes
`conformance/differential.json`.

Acceptance is syntax acceptance only: our `Success` (not `Partial`), a
SQLGlot parse that raises no exception, and a SQLFluff parse that raises no
exception. This is an agreement measure, not AST equality.

Run from the package root:
    /tmp/opencode/sql-diff-venv/bin/python tool/differential.py
"""

from __future__ import annotations

import argparse
import json
import logging
import re
import signal
import sys
from collections import Counter
from pathlib import Path

import sqlfluff
import sqlglot
from sqlfluff.api import parse as sqlfluff_parse
from sqlglot import parse as sqlglot_parse

logging.getLogger("sqlfluff").setLevel(logging.ERROR)

DEFAULT_TIMEOUT = 20.0


class _Timeout(Exception):
    pass


def _alarm(_signum, _frame):
    raise _Timeout()


def _attempt(parse, text: str, timeout: float) -> tuple[bool, str | None]:
    signal.setitimer(signal.ITIMER_REAL, timeout)
    try:
        parse(text)
        return True, None
    except _Timeout:
        return False, "timeout"
    except Exception as exc:  # noqa: BLE001 - the point is to record the failure
        message = str(exc).replace("\n", " ")
        return False, f"{type(exc).__name__}: {message[:300]}"
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


def _accepts_sqlglot(text: str, timeout: float) -> tuple[bool, str | None]:
    return _attempt(lambda sql: sqlglot_parse(sql, read="spark"), text, timeout)


def _accepts_sqlfluff(text: str, timeout: float) -> tuple[bool, str | None]:
    return _attempt(
        lambda sql: sqlfluff_parse(sql, dialect="sparksql"), text, timeout
    )


def _agreement(rows: list[dict], left: str, right: str) -> dict:
    both_accept = sum(1 for row in rows if row[left] and row[right])
    both_reject = sum(1 for row in rows if not row[left] and not row[right])
    left_only = sum(1 for row in rows if row[left] and not row[right])
    right_only = sum(1 for row in rows if row[right] and not row[left])
    total = len(rows)
    agreement = (both_accept + both_reject) / total if total else 0.0
    return {
        "total": total,
        "both_accept": both_accept,
        "both_reject": both_reject,
        "left_only": left_only,
        "right_only": right_only,
        "agreement": round(agreement, 6),
    }


def _sample(rows: list[dict], predicate, limit: int = 12) -> list[dict]:
    out = []
    for row in rows:
        if predicate(row):
            out.append(
                {
                    "file": row["file"],
                    "index": row["index"],
                    "class": row["class"],
                    "ours": row["ours"],
                    "oursResult": row["oursResult"],
                    "sqlglot": row["sqlglot"],
                    "sqlfluff": row["sqlfluff"],
                    "text": " ".join(row["text"].split())[:200],
                    "error": row.get("error"),
                }
            )
            if len(out) >= limit:
                break
    return out


_FEATURES: list[tuple[str, re.Pattern]] = [
    (
        "CTE (WITH)",
        re.compile(r"^\s*(?:(?:--[^\n]*\n)|(?:/\*.*?\*/\s*))*WITH\b", re.I | re.S),
    ),
    (
        "CTE in subquery",
        re.compile(r"\(\s*WITH\b", re.I),
    ),
    (
        "typed date/time/INTERVAL literal",
        re.compile(
            r"\bINTERVAL\b|\b(?:DATE|TIME|TIMESTAMP|TIMESTAMP_NTZ|TIMESTAMP_LTZ)"
            r"\s*['\"]",
            re.I,
        ),
    ),
    ("inline table (FROM VALUES)", re.compile(r"\bFROM\s+VALUES\b", re.I)),
    (
        "multiple FROM relations",
        re.compile(r"\bFROM\s+[`\w.]+(?:\s+[`\w]+)?\s*,", re.I),
    ),
    (
        "double-quoted identifier",
        re.compile(r'\b(?:FROM|JOIN|AS)\s+"', re.I),
    ),
    ("EXTRACT(field FROM ...)", re.compile(r"\bEXTRACT\s*\(", re.I)),
    (
        "table column alias list",
        re.compile(r"\bAS\s+[`\w]+\s*\(", re.I),
    ),
    (
        "subquery in expression",
        re.compile(
            r"\bEXISTS\b|\bIN\s*\(\s*SELECT\b|[=<>]\s*\(\s*SELECT\b", re.I
        ),
    ),
    ("shift operators", re.compile(r"<<|>>|<\s*<|>\s*>")),
    (
        "grouping sets / CUBE / ROLLUP",
        re.compile(r"\bGROUPING\s+SETS\b|\bCUBE\s*\(|\bROLLUP\s*\(", re.I),
    ),
    (
        "! negation or empty IN",
        re.compile(r"!\s*[A-Za-z(]|\bIN\s*\(\s*\)", re.I),
    ),
    (
        "hex/binary or adjacent strings",
        re.compile(r"\bX'|\bB'|'\s*'", re.I),
    ),
    (
        "DISTRIBUTE/SORT/CLUSTER BY",
        re.compile(r"\b(?:DISTRIBUTE|SORT|CLUSTER)\s+BY\b", re.I),
    ),
    (
        "LATERAL VIEW/PIVOT/UNPIVOT/TABLESAMPLE/QUALIFY",
        re.compile(
            r"\bLATERAL\s+VIEW\b|\bPIVOT\b|\bUNPIVOT\b|\bTABLESAMPLE\b"
            r"|\bQUALIFY\b",
            re.I,
        ),
    ),
    ("join", re.compile(r"\bJOIN\b", re.I)),
    ("subscript", re.compile(r"[\)\]\w]\s*\[")),
    (
        "window frame",
        re.compile(r"\bOVER\s*\([^)]*\b(?:ROWS|RANGE)\b", re.I | re.S),
    ),
    ("simple CASE", re.compile(r"\bCASE\s+(?!WHEN\b)[A-Za-z_`(]", re.I)),
    ("hint comment", re.compile(r"/\*\+")),
    ("set operation", re.compile(r"\b(?:UNION|INTERSECT|EXCEPT)\b", re.I)),
    ("lambda or named argument", re.compile(r"->|=>")),
    ("complex type", re.compile(r"\b(?:ARRAY|MAP|STRUCT)\s*<", re.I)),
    (
        "FILTER (WHERE ...)",
        re.compile(r"\bFILTER\s*\(\s*WHERE\b", re.I),
    ),
    ("COLLATE expression", re.compile(r"\bCOLLATE\b", re.I)),
    ("other", re.compile(r"")),
]


def _feature_name(text: str) -> str:
    for name, pattern in _FEATURES:
        if pattern.search(text):
            return name
    return "other"


def _gap_features(rows: list[dict]) -> dict:
    gap = [
        row for row in rows if not row["ours"] and row["sqlglot"]
    ]
    counts = Counter(_feature_name(row["text"]) for row in gap)
    return {
        "count": len(gap),
        "byFirstFeature": dict(counts.most_common()),
        "definition": (
            "Query-class statements we reject and SQLGlot accepts, bucketed "
            "by the first matching unsupported feature. A statement with "
            "several missing features counts once."
        ),
    }


def _triage(rows: list[dict]) -> dict:
    return {
        "unsupported_by_us": {
            "count": sum(
                1 for row in rows if not row["ours"] and row["sqlglot"]
            ),
            "definition": (
                "We reject, SQLGlot accepts. The SELECT subset or statement "
                "class is not implemented."
            ),
            "samples": _sample(
                rows, lambda row: not row["ours"] and row["sqlglot"]
            ),
        },
        "unsupported_by_sqlfluff": {
            "count": sum(
                1 for row in rows if row["ours"] and not row["sqlfluff"]
            ),
            "definition": (
                "We accept, SQLFluff rejects. Some are valid Spark SQL that "
                "SQLFluff's sparksql dialect does not cover; some may be our "
                "false accepts."
            ),
            "samples": _sample(
                rows, lambda row: row["ours"] and not row["sqlfluff"]
            ),
        },
        "sqlglot_vs_sqlfluff": {
            "sqlglot_only": sum(
                1 for row in rows if row["sqlglot"] and not row["sqlfluff"]
            ),
            "sqlfluff_only": sum(
                1 for row in rows if row["sqlfluff"] and not row["sqlglot"]
            ),
            "sqlglot_only_samples": _sample(
                rows, lambda row: row["sqlglot"] and not row["sqlfluff"]
            ),
            "sqlfluff_only_samples": _sample(
                rows, lambda row: row["sqlfluff"] and not row["sqlglot"]
            ),
        },
        "ours_accepted_both_tools_rejected": {
            "count": sum(
                1
                for row in rows
                if row["ours"] and not row["sqlglot"] and not row["sqlfluff"]
            ),
            "definition": (
                "Suspicious: our parser accepts what both references reject."
            ),
            "samples": _sample(
                rows,
                lambda row: row["ours"]
                and not row["sqlglot"]
                and not row["sqlfluff"],
            ),
        },
        "ours_rejected_both_tools_accepted": {
            "count": sum(
                1
                for row in rows
                if not row["ours"] and row["sqlglot"] and row["sqlfluff"]
            ),
            "definition": (
                "Clear gap: both references accept a statement we reject."
            ),
            "samples": _sample(
                rows,
                lambda row: not row["ours"]
                and row["sqlglot"]
                and row["sqlfluff"],
                limit=20,
            ),
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--statements", default="conformance/statements.jsonl")
    parser.add_argument("--l0", default="conformance/l0.json")
    parser.add_argument("--out", default="conformance/differential.json")
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT)
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()

    l0 = json.loads(Path(args.l0).read_text())
    ours = {(row["file"], row["index"]): row for row in l0["results"]}

    statements = [
        json.loads(line)
        for line in Path(args.statements).read_text().splitlines()
        if line.strip()
    ]
    if args.limit:
        statements = statements[: args.limit]

    rows = []
    for position, statement in enumerate(statements, 1):
        key = (statement["file"], statement["index"])
        own = ours.get(key)
        if own is None:
            raise SystemExit(f"no l0 result for {key}")
        glot_ok, glot_error = _accepts_sqlglot(statement["text"], args.timeout)
        fluff_ok, fluff_error = _accepts_sqlfluff(
            statement["text"], args.timeout
        )
        rows.append(
            {
                "file": statement["file"],
                "index": statement["index"],
                "class": own["class"],
                "ours": own["result"] == "success",
                "oursResult": own["result"],
                "sqlglot": glot_ok,
                "sqlfluff": fluff_ok,
                "error": {
                    "sqlglot": glot_error,
                    "sqlfluff": fluff_error,
                }
                if not (glot_ok and fluff_ok)
                else None,
                "text": statement["text"],
            }
        )
        if position % 500 == 0:
            print(f"  {position}/{len(statements)}", file=sys.stderr)

    query_rows = [row for row in rows if row["class"] == "query"]
    pairwise = {
        "all": {
            "ours_vs_sqlglot": _agreement(rows, "ours", "sqlglot"),
            "ours_vs_sqlfluff": _agreement(rows, "ours", "sqlfluff"),
            "sqlglot_vs_sqlfluff": _agreement(rows, "sqlglot", "sqlfluff"),
        },
        "query": {
            "ours_vs_sqlglot": _agreement(query_rows, "ours", "sqlglot"),
            "ours_vs_sqlfluff": _agreement(query_rows, "ours", "sqlfluff"),
            "sqlglot_vs_sqlfluff": _agreement(
                query_rows, "sqlglot", "sqlfluff"
            ),
        },
    }
    query_triage = _triage(query_rows)
    query_triage["gapFeatures"] = _gap_features(query_rows)

    document = {
        "tools": {
            "python": sys.version.split()[0],
            "sqlglot": sqlglot.__version__,
            "sqlglotDialect": "spark",
            "sqlfluff": sqlfluff.__version__,
            "sqlfluffDialect": "sparksql",
            "ours": "rumil_sql 0.0.1 (tool/l0.dart)",
            "acceptance": (
                "ours: Success only (Partial counts as rejected); "
                "SQLGlot and SQLFluff: parse raises no exception"
            ),
        },
        "reference": l0["reference"],
        "counts": {
            "statements": len(rows),
            "byClass": dict(Counter(row["class"] for row in rows)),
        },
        "pairwise": pairwise,
        "triage": {"all": _triage(rows), "query": query_triage},
        "results": [
            {
                key: row[key]
                for key in (
                    "file",
                    "index",
                    "class",
                    "ours",
                    "oursResult",
                    "sqlglot",
                    "sqlfluff",
                    "error",
                )
            }
            for row in rows
        ],
    }
    Path(args.out).write_text(json.dumps(document, indent=2) + "\n")

    for scope in ("all", "query"):
        print(f"{scope}:")
        for name, stats in pairwise[scope].items():
            print(
                f"  {name}: agreement {stats['agreement']:.3f} "
                f"({stats['both_accept']} both accept, "
                f"{stats['both_reject']} both reject, "
                f"{stats['left_only']} left only, "
                f"{stats['right_only']} right only)"
            )
    print("wrote", args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
