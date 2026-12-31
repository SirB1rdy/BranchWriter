#!/usr/bin/env python3
"""
Dialogue demo: check a dialogue CSV made with the editor, then play through it.

    python tools/dialogue_demo.py examples/showcase.csv
    python tools/dialogue_demo.py examples/showcase.csv --check          (only the report)
    python tools/dialogue_demo.py examples/showcase.csv --set gold=7 has_key=true
    python tools/dialogue_demo.py examples/showcase.csv --start guard_talk
    python tools/dialogue_demo.py examples/showcase.csv --json           (problems as JSON, for BranchWriter)

While playing:  a number = pick that option,  Enter = continue,
                v = show variables,  s name=value = set a variable,
                b = go back,  r = restart,  q = quit
"""
import argparse
import ast
import csv
import json
import os
import re
import sys
from collections import Counter, deque

LIST_SEP = "|"
LIST_COLUMNS = ("options", "conditions", "next")  # turned into each node's "options"

# ------------------------------------------------------------------ colours
if os.name == "nt":
    os.system("")  # turns on colour support in the Windows console
try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass
USE_COLOUR = sys.stdout.isatty() and not os.environ.get("NO_COLOR")


def c(text, code):
    return f"\033[{code}m{text}\033[0m" if USE_COLOUR else text


TYPE_COLOUR = {"Start": "32", "Line": "34", "Choice": "35", "End": "31", "": "37"}
dim = lambda t: c(t, "2")
bold = lambda t: c(t, "1")
yellow = lambda t: c(t, "33")
red = lambda t: c(t, "31")
green = lambda t: c(t, "32")


# ------------------------------------------------------------------ loading
def split_list(text):
    r"""Split an options/conditions/next cell: 'a\|b|c' -> ['a|b', 'c'].
    \| is a literal |, \\ a literal backslash; any other backslash is kept as is.
    Same as split_list in scripts/csv_io.gd and tools/dialogue_data.gd: keep them in sync."""
    parts, current, i = [], [], 0
    while i < len(text):
        ch = text[i]
        if ch == "\\" and i + 1 < len(text) and text[i + 1] in (LIST_SEP, "\\"):
            current.append(text[i + 1])
            i += 2
            continue
        if ch == LIST_SEP:
            parts.append("".join(current))
            current = []
        else:
            current.append(ch)
        i += 1
    parts.append("".join(current))
    return parts


def load(path):
    """Read the CSV into {id: node}. Each node has its columns plus "options": [{text, condition, next}]."""
    with open(path, newline="", encoding="utf-8-sig") as f:
        sample = f.read(2048)
        f.seek(0)
        delimiter = ";" if sample.count(";") > sample.count(",") else ","
        reader = csv.DictReader(f, delimiter=delimiter)
        rows = list(reader)
    # The dialogue ends with the "next" column; anything after it is only for the editor.
    names = reader.fieldnames or []
    keep = names[: names.index("next") + 1] if "next" in names else names
    nodes, order, duplicates, records = {}, [], [], []
    for row in rows:
        node_id = (row.get("id") or "").strip()
        texts = split_list(row.get("options") or "")
        conds = split_list(row.get("conditions") or "")
        nexts = split_list(row.get("next") or "")
        count = max(len(texts), len(conds), len(nexts))
        node = {k: (row.get(k) or "") for k in keep if k not in LIST_COLUMNS}
        node["type"] = (row.get("type") or "").strip()
        node["options"] = [
            {
                "text": texts[i] if i < len(texts) else "",
                "condition": (conds[i] if i < len(conds) else "").strip(),
                "next": (nexts[i] if i < len(nexts) else "").strip(),
            }
            for i in range(count)
        ]
        # an End node, or a node whose only exit is empty, has no options
        node["options"] = [o for o in node["options"] if o["text"] or o["condition"] or o["next"]]
        if node_id in nodes:
            duplicates.append(node_id)
        else:
            order.append(node_id)
            nodes[node_id] = node  # with duplicate ids, the first one wins (like a lookup in the game)
        records.append((node_id, node))
    return nodes, order, duplicates, records


# --------------------------------------------------------------- conditions
ALLOWED = (ast.Expression, ast.BoolOp, ast.And, ast.Or, ast.UnaryOp, ast.Not, ast.USub,
           ast.Compare, ast.Eq, ast.NotEq, ast.Lt, ast.LtE, ast.Gt, ast.GtE,
           ast.Name, ast.Constant, ast.Load)


def to_python(condition):
    """Godot-style condition -> Python expression text (&&, ||, !, true/false)."""
    s = condition.replace("&&", " and ").replace("||", " or ")
    s = re.sub(r"!(?!=)", " not ", s)
    s = re.sub(r"\btrue\b", "True", s)
    s = re.sub(r"\bfalse\b", "False", s)
    return s


def parse_condition(condition):
    """Returns (tree, variable names) or raises ValueError."""
    try:
        tree = ast.parse(to_python(condition), mode="eval")
    except SyntaxError as e:
        raise ValueError(f"syntax error: {e.msg}")
    for n in ast.walk(tree):
        if not isinstance(n, ALLOWED):
            raise ValueError(f"not allowed in a condition: {type(n).__name__}")
    names = {n.id for n in ast.walk(tree) if isinstance(n, ast.Name) and n.id not in ("True", "False")}
    return tree, names


def check_condition(condition, variables):
    """Like the game: empty = True; bad condition or unknown variable = False."""
    if not condition:
        return True, ""
    try:
        tree, names = parse_condition(condition)
    except ValueError as e:
        return False, str(e)
    missing = names - variables.keys()
    if missing:
        return False, "unknown variable: " + ", ".join(sorted(missing))
    try:
        return bool(eval(compile(tree, "<condition>", "eval"), {"__builtins__": {}}, dict(variables))), ""
    except Exception as e:
        return False, str(e)


def parse_value(text):
    t = text.strip()
    if t.lower() in ("true", "yes", "y", "1"):
        return True
    if t.lower() in ("false", "no", "n", "0", ""):
        return False if t.lower() != "0" else 0
    try:
        return int(t)
    except ValueError:
        pass
    try:
        return float(t)
    except ValueError:
        return t


# ------------------------------------------------------------------ checks
def find_start(nodes, order):
    for i in order:
        if nodes[i]["type"] == "Start":
            return i
    for i in order:
        if i.lower().startswith("start_"):  # same rule as the editor's colour rules
            return i
    return order[0] if order else None


def find_problems(nodes, order, duplicates, records):
    """Every problem as (node id, message), plus the start node and the variables used."""
    problems = []
    variables = set()
    for d in sorted(set(duplicates)):
        problems.append((d, f"id '{d}' is used more than once"))
    for i, n in records:  # every row, so duplicates are checked too
        if not i:
            problems.append(("", "a node has an empty id"))
        for k, o in enumerate(n["options"]):
            if o["next"] and o["next"] not in nodes:
                problems.append((i, f"option {k + 1} points to '{o['next']}', which doesn't exist"))
            elif o["next"] and nodes[o["next"]]["type"] == "Start":
                problems.append((i, f"option {k + 1} leads into Start node '{o['next']}' (Start nodes have no input)"))
            if o["condition"]:
                try:
                    variables |= parse_condition(o["condition"])[1]
                except ValueError as e:
                    problems.append((i, f"option {k + 1} condition '{o['condition']}': {e}"))
        if n["type"] != "End" and not any(o["next"] for o in n["options"]):
            problems.append((i, "dead end (not an End node, but nothing comes after it)"))
        if n["type"] == "End" and n["options"]:
            problems.append((i, "End node still has options"))

    start = find_start(nodes, order)
    seen, queue = ({start}, deque([start])) if start is not None else (set(), deque())
    while queue:
        for o in nodes[queue.popleft()]["options"]:
            if o["next"] in nodes and o["next"] not in seen:
                seen.add(o["next"])
                queue.append(o["next"])
    for i in order:
        if i not in seen:
            problems.append((i, f"can't be reached from '{start}'"))
    return problems, start, variables


def report(path, nodes, order, duplicates, records):
    problems, start, variables = find_problems(nodes, order, duplicates, records)
    types = Counter(n["type"] or "Auto" for _, n in records)
    speakers = Counter(n.get("speaker", "") for _, n in records if n.get("speaker"))
    print(bold(f"\n{os.path.basename(path)}") + dim(f"  ({len(records)} nodes, start: {start})"))
    print("  types:     " + ", ".join(c(f"{t} {n}", TYPE_COLOUR.get(t if t != "Auto" else "", "37")) for t, n in types.items()))
    print("  speakers:  " + (", ".join(f"{s} ({n})" for s, n in speakers.most_common()) or "-"))
    print("  variables: " + (", ".join(sorted(variables)) or "-"))
    if problems:
        print(red(f"  {len(problems)} problem(s):"))
        for node_id, message in problems:
            print("   - " + (f"{node_id}: {message}" if node_id else message))
    else:
        print(green("  no problems found"))
    return start, variables


# -------------------------------------------------------------------- play
def show_node(node_id, node):
    t = node["type"]
    tag = c(f"[{t or 'Auto'}]", TYPE_COLOUR.get(t, "37"))
    print("\n" + dim("-" * 60))
    print(f"{tag} {dim(node_id)}")
    speaker = node.get("speaker", "")
    text = node.get("text", "")
    if text:
        lines = text.split("\n")
        print(f"{bold(speaker + ':') if speaker else ''} {lines[0]}")
        for line in lines[1:]:
            print(" " * (len(speaker) + 2 if speaker else 1) + line)
    if node.get("prompt"):
        print(yellow(node["prompt"]))
    for k, v in node.items():  # extra fields from the schema
        if k not in ("id", "type", "speaker", "text", "prompt", "options") and v:
            print(dim(f"  {k}: {v}"))


def play(nodes, start, variables):
    history, current = [], start
    while True:
        if current not in nodes:
            print(red(f"\n'{current}' doesn't exist. The dialogue stops here."))
            return
        node = nodes[current]
        opts = node["options"]
        pointer = node["type"] in ("Start", "End") and not node.get("text")  # nothing to show
        if not pointer:
            show_node(current, node)
        elif node["type"] == "Start" and len(opts) == 1 and not opts[0]["text"] and not opts[0]["condition"]:
            print(dim(f"\n(start: {current})"))
            current = opts[0]["next"]
            continue
        if not opts or node["type"] == "End":
            print(green("\n(end of dialogue" + (f": {current})" if pointer else ")")) + dim("  r = restart, b = back, anything else = quit"))
            answer = input("> ").strip().lower()
            if answer == "r":
                history, current = [], start
                continue
            if answer == "b" and history:
                current = history.pop()
                continue
            return

        results = [(o, *check_condition(o["condition"], variables)) for o in opts]
        is_choice = len(opts) > 1 or bool(opts[0]["text"])
        auto_branch = all(not o["text"] for o in opts) and len(opts) > 1

        target = None
        if auto_branch:
            print(dim("automatic branch:"))
            for o, ok, why in results:
                cond = o["condition"] or "(always)"
                mark = green("pass") if ok else red("no  ")
                print(dim(f"  {mark} {cond} -> {o['next'] or '(end)'}") + (dim(f"  [{why}]") if why else ""))
            passing = [o for o, ok, _ in results if ok]
            target = passing[0]["next"] if passing else None
            if not passing:
                print(red("  no condition is true: the dialogue stops here"))
                return
            input(dim(f"(Enter to go to {target})"))
        elif is_choice:
            visible = []
            for o, ok, why in results:
                if ok:
                    visible.append(o)
                    print(f"  {bold(str(len(visible)))}. {o['text'] or '(continue)'}" +
                          (dim(f"   if {o['condition']}") if o["condition"] else ""))
                else:
                    print(dim(f"     {o['text']}   [hidden: {o['condition']}" + (f" -> {why}" if why else "") + "]"))
            if not visible:
                print(red("  every option is hidden by its condition: the player would be stuck here"))
        else:
            ok, why = results[0][1], results[0][2]
            target = opts[0]["next"] if ok else None

        # input loop
        while True:
            prompt = "> " if is_choice and not auto_branch else dim("(Enter) ")
            answer = "" if auto_branch else input(prompt).strip()
            low = answer.lower()
            if low == "q":
                return
            if low == "v":
                print("  " + (", ".join(f"{k}={v!r}" for k, v in sorted(variables.items())) or "(no variables)"))
                continue
            if low.startswith("s ") and "=" in answer:
                name, _, value = answer[2:].partition("=")
                variables[name.strip()] = parse_value(value)
                print(dim(f"  {name.strip()} = {variables[name.strip()]!r}  (r = restart this node to re-check options)"))
                continue
            if low == "r":
                target = current  # re-show this node with the new variables
                break
            if low == "b":
                if history:
                    current = history.pop()
                    target = None
                    break
                print(dim("  nothing to go back to"))
                continue
            if is_choice and not auto_branch:
                if answer.isdigit() and 1 <= int(answer) <= len(visible):
                    target = visible[int(answer) - 1]["next"]
                    break
                print(dim("  type a number, or v / s name=value / b / r / q"))
                continue
            break
        if target is None and low == "b":
            continue
        if target == current and low == "r":
            continue
        if not target:
            print(green("\n(this option leads nowhere: end of dialogue)"))
            return
        history.append(current)
        current = target


def main():
    ap = argparse.ArgumentParser(description="Check and play a dialogue CSV from BranchWriter.")
    ap.add_argument("csv", help="the dialogue CSV, e.g. examples/showcase.csv")
    ap.add_argument("--check", action="store_true", help="only print the report, don't play")
    ap.add_argument("--json", action="store_true", help="only print the problems as JSON (used by BranchWriter's Problems list)")
    ap.add_argument("--start", help="node id to start from (default: the Start node)")
    ap.add_argument("--set", nargs="*", default=[], metavar="NAME=VALUE", help="set variables, e.g. gold=7 has_key=true")
    args = ap.parse_args()

    nodes, order, duplicates, records = load(args.csv)
    if args.json:
        problems = find_problems(nodes, order, duplicates, records)[0] if order else []
        print(json.dumps({"problems": [{"node": i, "message": m} for i, m in problems]}))
        return 0
    if not order:
        print("The file has no nodes.")
        return 1
    start, used = report(args.csv, nodes, order, duplicates, records)
    if args.check:
        return 0

    variables = {}
    for pair in args.set:
        name, _, value = pair.partition("=")
        variables[name.strip()] = parse_value(value)
    missing = sorted(used - variables.keys())
    if missing:
        print(dim("\nSet the variables used in conditions (Enter = false/0):"))
        for name in missing:
            variables[name] = parse_value(input(f"  {name} = "))
    print(dim("\nCommands: number = pick, Enter = continue, v = variables, s name=value = set, b = back, r = restart node, q = quit"))
    try:
        play(nodes, args.start or start, variables)
    except (KeyboardInterrupt, EOFError):
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
