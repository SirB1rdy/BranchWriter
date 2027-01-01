#!/usr/bin/env python3
"""
Turn a dialogue JSON (from BranchWriter's File > Export) back into a dialogue CSV.

    py tools/json_to_csv.py my_dialogue.json                 (writes my_dialogue.csv next to it)
    py tools/json_to_csv.py my_dialogue.json other_name.csv

A clean JSON (File > Export > Clean JSON) gives a clean CSV: id, type, the fields, options,
conditions, next; BranchWriter lays it out with Tidy when you open it. A full JSON (Export >
Full JSON) gives a full CSV, with the layout, groups and locks after "next".
BranchWriter can also do this itself: File > Import JSON..., then save.
"""
import csv
import json
import os
import sys

LIST_SEP = "|"
LIST_COLUMNS = ("options", "conditions", "next")
EDITOR_COLUMNS = ("group", "group_color", "group_box", "locked", "node_size", "x", "y")


def escape_item(text):
    """\\ -> \\\\ and | -> \\|, the same as the editor (csv_io.gd)."""
    return text.replace("\\", "\\\\").replace(LIST_SEP, "\\" + LIST_SEP)


def join_list(items):
    return LIST_SEP.join(escape_item(i) for i in items)


def text(value):
    return "" if value is None else str(value)


def load_nodes(path):
    """The nodes of a dialogue JSON as a list of dicts, each with an "id", and its groups."""
    with open(path, encoding="utf-8-sig") as f:
        data = json.load(f)
    groups = data.get("groups", {}) if isinstance(data, dict) else {}
    nodes = data.get("nodes", data) if isinstance(data, dict) else data
    if isinstance(nodes, dict):
        nodes = [dict(n, id=n.get("id", key)) for key, n in nodes.items() if isinstance(n, dict)]
    if not isinstance(nodes, list):
        raise ValueError("no \"nodes\" found")
    return [n for n in nodes if isinstance(n, dict) and text(n.get("id")).strip()], groups


def convert(json_path, csv_path):
    nodes, groups = load_nodes(json_path)
    full = any(isinstance(n.get("editor"), dict) for n in nodes)
    # The fields in the order they first appear (id and type first, the lists last).
    fields = []
    for n in nodes:
        for key in n:
            if key not in ("id", "type", "options", "editor") and key not in fields:
                fields.append(key)
    header = ["id", "type"] + fields + list(LIST_COLUMNS) + (list(EDITOR_COLUMNS) if full else [])
    group_written = set()  # a group's colour and box go on its first row only, like the editor
    with open(csv_path, "w", newline="", encoding="utf-8-sig") as f:  # with BOM, like the editor (for Excel)
        w = csv.writer(f, lineterminator="\n")
        w.writerow(header)
        for n in nodes:
            options = [o for o in n.get("options") or [] if isinstance(o, dict)]
            row = [text(n.get("id")), text(n.get("type"))] + [text(n.get(k)) for k in fields]
            row.append(join_list([text(o.get("text")) for o in options]))
            row.append(join_list([text(o.get("condition")) for o in options]))
            row.append(join_list([text(o.get("next")) for o in options]))
            if full:
                e = n.get("editor") if isinstance(n.get("editor"), dict) else {}
                g = text(e.get("group"))
                info = groups.get(g, {}) if g and g not in group_written else {}
                if g:
                    group_written.add(g)
                row += [g, text(info.get("color")), text(info.get("box")), "1" if e.get("locked") else "",
                        text(e.get("size")), text(e.get("x", 0)), text(e.get("y", 0))]
            w.writerow(row)
    return len(nodes)


def main():
    if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    json_path = sys.argv[1]
    csv_path = sys.argv[2] if len(sys.argv) > 2 else os.path.splitext(json_path)[0] + ".csv"
    try:
        count = convert(json_path, csv_path)
    except (OSError, ValueError) as e:
        print(f"Couldn't convert {json_path}: {e}")
        return 1
    print(f"{count} nodes written to {csv_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
