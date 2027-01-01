#!/usr/bin/env python3
"""
Turn a dialogue CSV (from BranchWriter) into a dialogue JSON, without the app.

    py tools/csv_to_json.py my_dialogue.csv                  (writes my_dialogue.json next to it)
    py tools/csv_to_json.py my_dialogue.csv other_name.json
    py tools/csv_to_json.py my_dialogue.csv --clean          (leave the layout, groups and locks out)

The JSON is the same as BranchWriter's File > Export: a clean CSV (or --clean) gives a clean
JSON, a full save gives a full JSON with each node's "editor" part (group, locked, size, x, y) and
the "groups" (colour, box size). json_to_csv.py turns it back.
"""
import csv
import json
import os
import sys

LIST_SEP = "|"
LIST_COLUMNS = ("options", "conditions", "next")
EDITOR_COLUMNS = ("group", "group_color", "group_box", "locked", "node_size", "x", "y")


def split_list(text):
    """"a\\|b|c" -> ["a|b", "c"]: the same as the editor (csv_io.gd) and dialogue_demo.py."""
    parts, current, i = [], "", 0
    while i < len(text):
        ch = text[i]
        if ch == "\\" and i + 1 < len(text) and text[i + 1] in (LIST_SEP, "\\"):
            current += text[i + 1]
            i += 2
            continue
        if ch == LIST_SEP:
            parts.append(current)
            current = ""
        else:
            current += ch
        i += 1
    parts.append(current)
    return parts


def number(text):
    try:
        return int(round(float(text)))
    except ValueError:
        return 0


def find_start(rows):
    """The first Start node, else the first id starting with "start_", else the first node."""
    for r in rows:
        if r.get("type", "") == "Start":
            return r["id"]
    for r in rows:
        if r["id"].lower().startswith("start_"):
            return r["id"]
    return rows[0]["id"] if rows else ""


def is_end(row):
    return row.get("type", "") == "End" or (row.get("type", "") == "" and row["id"].lower().startswith("end_"))


def convert(csv_path, json_path, clean=False):
    with open(csv_path, newline="", encoding="utf-8-sig") as f:
        sample = f.read(2048)
        f.seek(0)
        delimiter = ";" if sample.count(";") > sample.count(",") else ","
        reader = csv.DictReader(f, delimiter=delimiter)
        rows = [{k: (v or "") for k, v in r.items() if k is not None} for r in reader]
        names = reader.fieldnames or []
    rows = [r for r in rows if r.get("id", "").strip()]
    fields = [n for n in names if n not in ("id", "type") + LIST_COLUMNS + EDITOR_COLUMNS]
    full = not clean and ("x" in names or "group" in names or "locked" in names)

    nodes, groups = {}, {}
    for r in rows:
        node = {"id": r["id"], "type": r.get("type", "")}
        for name in fields:
            node[name] = r.get(name, "")
        texts, conds, nexts = (split_list(r.get(c, "")) for c in LIST_COLUMNS)
        empty = not any(r.get(c, "") for c in LIST_COLUMNS)
        count = 0 if empty and is_end(r) else max(len(texts), len(conds), len(nexts))
        node["options"] = [{
            "text": texts[i] if i < len(texts) else "",
            "condition": conds[i].strip() if i < len(conds) else "",
            "next": nexts[i].strip() if i < len(nexts) else "",
        } for i in range(count)]
        if full:
            group = r.get("group", "").strip()
            node["editor"] = {"group": group, "locked": r.get("locked", "").strip().lower() in ("1", "true", "yes", "x"),
                              "size": r.get("node_size", "").strip(),
                              "x": number(r.get("x", "0")), "y": number(r.get("y", "0"))}
            if group and (group not in groups or not groups[group]["color"]):
                groups.setdefault(group, {"color": "", "box": ""})
                if r.get("group_color", "").strip():
                    groups[group]["color"] = r["group_color"].strip()
                if r.get("group_box", "").strip():
                    groups[group]["box"] = r["group_box"].strip()
        nodes[r["id"]] = node

    data = {"start": find_start(rows), "nodes": nodes}
    if full:
        data["groups"] = groups
    with open(json_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    return len(nodes), full


def main():
    args = [a for a in sys.argv[1:] if a != "--clean"]
    clean = "--clean" in sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    csv_path = args[0]
    json_path = args[1] if len(args) > 1 else os.path.splitext(csv_path)[0] + ".json"
    try:
        count, full = convert(csv_path, json_path, clean)
    except (OSError, ValueError, KeyError) as e:
        print(f"Couldn't convert {csv_path}: {e}")
        return 1
    print(f"{count} nodes written to {json_path} ({'full' if full else 'clean'} JSON)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
