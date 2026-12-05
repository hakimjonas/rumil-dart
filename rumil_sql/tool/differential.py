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


def _strip_leading(text: str) -> str:
    i = 0
    while i < len(text):
        if text[i].isspace():
            i += 1
        elif text.startswith("--", i):
            j = text.find("\n", i)
            i = len(text) if j < 0 else j + 1
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            i = len(text) if j < 0 else j + 2
        else:
            break
    return text[i:]


def _first_item_token(text: str) -> str:
    clean = _strip_leading(text)
    head = re.match(r"(?is)(SELECT|WITH)\b", clean)
    rest = _strip_leading(clean[head.end() :] if head else clean)
    token = re.match(
        r"\s*(`[^`]*`|[A-Za-z_][A-Za-z0-9_]*|\d+(?:\.\d+)?|.)", rest, re.S
    )
    if not token:
        return "empty"
    value = token.group(1)
    return value.lower() if re.match(r"[A-Za-z_]", value) else value


_OTHER_MARKERS: list[tuple[str, re.Pattern]] = [
    ("function transform", re.compile(r"\btransform\s*\(", re.I)),
    ("function udf", re.compile(r"\budf\s*\(", re.I)),
    ("function try_cast", re.compile(r"\btry_cast\s*\(", re.I)),
    ("function named_struct", re.compile(r"\bnamed_struct\s*\(", re.I)),
    ("function from_json", re.compile(r"\bfrom_json\s*\(", re.I)),
    ("function to_json", re.compile(r"\bto_json\s*\(", re.I)),
    ("function array", re.compile(r"\barray\s*\(", re.I)),
    ("function map", re.compile(r"\bmap\s*\(", re.I)),
    ("function struct", re.compile(r"\bstruct\s*\(", re.I)),
    ("function date_add", re.compile(r"\bdate_add\s*\(", re.I)),
    ("function date_sub", re.compile(r"\bdate_sub\s*\(", re.I)),
    ("function regexp_*", re.compile(r"\bregexp_[a-z_]+\s*\(", re.I)),
    ("lambda/named argument", re.compile(r"=>|->")),
    ("subscript", re.compile(r"[\)\]\w]\s*\[")),
    ("COLLATE", re.compile(r"\bCOLLATE\b", re.I)),
    ("EXCEPT", re.compile(r"\bEXCEPT\b", re.I)),
    ("REPLACE", re.compile(r"\bREPLACE\b", re.I)),
    ("FILTER", re.compile(r"\bFILTER\b", re.I)),
    (
        "window frame",
        re.compile(r"\bOVER\s*\([^)]*\b(?:ROWS|RANGE)\b", re.I | re.S),
    ),
    ("hex/binary literal", re.compile(r"\bX'|\bB'", re.I)),
    ("adjacent strings", re.compile(r"'\s*'")),
]


def _other_marker(text: str) -> str:
    for name, pattern in _OTHER_MARKERS:
        if pattern.search(text):
            return name
    return "unknown"


def _cause_of(own: dict) -> str:
    reason = own.get("reason")
    if isinstance(reason, dict) and reason.get("cause"):
        return reason["cause"]
    failure = own.get("failureReason")
    if isinstance(failure, dict) and failure.get("keyword"):
        return failure["keyword"]
    return "unclassified"


def _is_fallback_cause(cause: str) -> bool:
    return cause.startswith(
        (
            "identifier ",
            "symbol ",
            "literal",
            "number",
            "unclosed ",
            "other",
            "unknown",
            "unclassified",
        )
    )


def _gap_features(rows: list[dict]) -> dict:
    gap = [row for row in rows if not row["ours"] and row["sqlglot"]]
    counts = Counter(_feature_name(row["text"]) for row in gap)
    other = [row for row in gap if _feature_name(row["text"]) == "other"]
    other_counts = Counter(_first_item_token(row["text"]) for row in other)
    other_top = other_counts.most_common(10)
    marker_counts = Counter(_other_marker(row["text"]) for row in other)
    marker_unknown = marker_counts.get("unknown", 0)
    gap_causes = Counter(row["cause"] for row in gap)
    other_causes = Counter(row["cause"] for row in other)
    return {
        "count": len(gap),
        "gapByCause": {
            "count": len(gap),
            "byCause": [
                {"cause": cause, "count": count}
                for cause, count in gap_causes.most_common()
            ],
            "unclassified": sum(
                count
                for cause, count in gap_causes.items()
                if _is_fallback_cause(cause)
            ),
        },
        "byFirstFeature": dict(counts.most_common()),
        "otherByCause": {
            "count": len(other),
            "byCause": [
                {"cause": cause, "count": count}
                for cause, count in other_causes.most_common()
            ],
            "unclassified": sum(
                count
                for cause, count in other_causes.items()
                if _is_fallback_cause(cause)
            ),
        },
        "otherBreakdown": {
            "count": len(other),
            "top": [
                {"token": token, "count": count} for token, count in other_top
            ],
            "other": sum(
                count for _token, count in other_counts.most_common()[10:]
            ),
        },
        "otherByMarker": {
            "count": len(other),
            "byMarker": [
                {"marker": marker, "count": count}
                for marker, count in marker_counts.most_common()
                if marker != "unknown"
            ],
            "unknown": marker_unknown,
        },
        "definition": (
            "Query-class statements we reject and SQLGlot accepts. gapByCause "
            "groups all of them by the per-statement cause; otherByCause "
            "groups the first-feature 'other' subset. byFirstFeature is the "
            "secondary cross-check. otherBreakdown and otherByMarker are "
            "diagnostic views of the same subset."
        ),
    }


_THREE_WAY_LABELS = {
    (True, True, True): "all_accept",
    (True, True, False): "ours_and_sqlglot",
    (True, False, True): "ours_and_sqlfluff",
    (False, True, True): "sqlglot_and_sqlfluff",
    (True, False, False): "ours_only",
    (False, True, False): "sqlglot_only",
    (False, False, True): "sqlfluff_only",
    (False, False, False): "all_reject",
}


def _three_way(rows: list[dict]) -> dict:
    counts = Counter(
        (row["ours"], row["sqlglot"], row["sqlfluff"]) for row in rows
    )
    result = {label: counts[key] for key, label in _THREE_WAY_LABELS.items()}
    result["total"] = len(rows)
    return result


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
                "We accept, SQLFluff rejects. SQLFluff is stricter than the "
                "Spark grammar or does not cover the form."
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
                "Both references reject. The Spark grammar accepts these: "
                "primitiveType includes unsupportedType=identifier "
                "(SqlBaseParser-4.2.1.g4:1515-1519) and LIMIT takes an "
                "expression. The difference is tool strictness or "
                "parse-versus-analysis, not a parser defect."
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
    parser.add_argument(
        "--statements", default="conformance/out/statements.jsonl"
    )
    parser.add_argument("--l0", default="conformance/out/l0.json")
    parser.add_argument("--out", default="conformance/out/differential.json")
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
                "cause": _cause_of(own),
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

    query_rows = [row for row in rows if row["class"] in ("select", "with")]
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
    three_way = {
        "all": _three_way(rows),
        "query": _three_way(query_rows),
    }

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
        "statements": l0.get("statements"),
        "counts": {
            "statements": len(rows),
            "byClass": dict(Counter(row["class"] for row in rows)),
        },
        "pairwise": pairwise,
        "threeWay": three_way,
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
                    "cause",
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
    print("three-way (query):")
    for label, count in three_way["query"].items():
        print(f"  {label}: {count}")
    print("wrote", args.out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
