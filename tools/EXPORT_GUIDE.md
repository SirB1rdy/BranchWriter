# BranchWriter export guide

How to use your dialogue in a game, what the CSV and JSON files look like, and the scripts that convert, check and
play a dialogue.

| File | What it's for |
|------|---------------|
| `dialogue_data.gd` | The reader for a Godot game: copy it into the game project so it can load the CSVs. |
| `dialogue_demo.py` | Check a dialogue CSV for problems and play through it in the terminal. |
| `json_to_csv.py` | Turn a dialogue JSON back into a CSV, without the app. |
| `csv_to_json.py` | Turn a dialogue CSV into JSON, without the app. |

The `.py` files need Python 3 and nothing else.

- [Reading dialogues in a Godot game](#reading-dialogues-in-a-godot-game)
- [The CSV format](#the-csv-format)
- [The JSON format](#the-json-format)
- [Converting between CSV and JSON](#converting-between-csv-and-json)
- [Checking and playing a dialogue](#checking-and-playing-a-dialogue)

---

## Reading dialogues in a Godot game

1. Copy `dialogue_data.gd` into the game project (anywhere). It registers the class `DialogueData`.
2. Put the dialogue CSVs in the game project. Select them, open the **Import** tab, set
   **Import As** to **Keep File (exported as is)** and click **Reimport**. Otherwise Godot treats
   CSVs as translation files and the game can't read them.
3. Use it:
```gdscript
var nodes := DialogueData.load_csv("res://dialogue/forest_intro.csv")   # id -> node
var node: Dictionary = nodes["n1"]
if node["text"] != "":                                               # Start and End have nothing to show
    print(node["speaker"], ": ", node["text"])

var vars := {"gold": 12, "has_key": true}                            # your game's variables
for option in DialogueData.visible_options(node, vars):              # only options whose condition is true
    print(option["text"], " -> ", option["next"])
```
Each node has its columns (`id`, `type`, `speaker`, `text`, `prompt`, ...) and `options`: a list of
`{text, condition, next}`. Give the game the file from **File > Export > Clean CSV...**, or a full save:
everything after `next` is ignored. `DialogueData.is_choice(node)` tells you whether the player has to
pick, or the dialogue just continues. An empty `next` means the dialogue ends.

A Start node only leads to the first line, and an End node only marks where the dialogue ends: skip both
when you show lines (they have an empty `text`). The example at the top of `dialogue_data.gd` does this.

After updating BranchWriter, copy this file into the game again: it may have changed with the CSV format.

---

## The CSV format

The main README shows the columns your game needs: [The CSV format](../README.md#the-csv-format). The rest:

- The fields from `node_types.json` come between `type` and `options`. A new field gets its own column the next
  time you save. A removed field's column is dropped then.
- `type` is empty for Auto nodes.
- After `next` come the columns only BranchWriter uses. **File > Export > Clean CSV...** leaves them out:

| Column | What it is |
|--------|------------|
| `group` | The name of the node's group, empty when it isn't in one |
| `group_color` | The group's colour, only on the group's first row |
| `group_box` | How far the group's box was dragged bigger (`left\|right\|bottom`), only on its first row |
| `locked` | `1` for a locked node |
| `node_size` | How big the node was dragged (`width\|height`), empty when it wasn't |
| `x`, `y` | The node's place. Opening a file without them tidies it |

- Inside `options`, `conditions` and `next`, a `|` that's part of the text is written as `\|`, and a backslash as
  `\\` (e.g. `Left \| or right?`). BranchWriter does this when saving, and `dialogue_data.gd` undoes it. If you read
  cells yourself, `DialogueData.split_list()` does that too.
- A cell with commas, quotes or line breaks is in double quotes, the CSV standard.

---

## The JSON format

**File > Export > Clean JSON...** saves the start node's id, and every node by id, in the same shape that
`DialogueData.load_csv()` gives a Godot game:
```json
{
  "start": "start",
  "nodes": {
    "n2": {
      "id": "n2", "type": "Choice", "speaker": "Narrator", "text": "The trees creak around you.",
      "prompt": "What do you do?",
      "options": [
        { "text": "Look around", "condition": "", "next": "n3" },
        { "text": "Open the old door", "condition": "has_key", "next": "n5" }
      ]
    }
  }
}
```
**File > Export > Full JSON...** also keeps what only BranchWriter uses: each node gets an `"editor"` part
(`group`, `locked`, `size`, `x`, `y`), and a `"groups"` part has each group's colour and box size.

**File > Import JSON...** opens either one and asks where to save it as a CSV. A full JSON comes back exactly as it
was; a clean one is laid out with Tidy.

---

## Converting between CSV and JSON

This does the same without opening BranchWriter, for example in a build script:
```
py tools\json_to_csv.py my_dialogue.json                  (writes my_dialogue.csv next to it)
py tools\json_to_csv.py my_dialogue.json other_name.csv
py tools\csv_to_json.py my_dialogue.csv                   (writes my_dialogue.json next to it)
py tools\csv_to_json.py my_dialogue.csv other_name.json
py tools\csv_to_json.py my_dialogue.csv --clean           (no layout, groups or locks)
```
A clean file gives a clean file, and a full one keeps the layout, groups and locks. To open a terminal in the
right folder: in File Explorer, go to the BranchWriter folder, click the address bar, type `cmd` and press Enter.

---

## Checking and playing a dialogue

**Tools > Preview dialogue...** in BranchWriter runs `dialogue_demo.py` for you. Or run it yourself:
```
py tools\dialogue_demo.py examples\showcase.csv                  (check, then play)
py tools\dialogue_demo.py examples\showcase.csv --check          (only the report)
py tools\dialogue_demo.py examples\showcase.csv --set gold=7 has_key=true   (set variables, skip the questions)
py tools\dialogue_demo.py examples\showcase.csv --start guard_talk          (start at another node)
```
(`py` on Windows; `python3` elsewhere.) It only reads the file.

The report shows the node types, speakers and variables used, and the problems it found:

| Problem | Meaning |
|---------|---------|
| `points to 'x', which doesn't exist` | an option's `next` is an id that isn't in the file |
| `id 'x' is used more than once` | two nodes have the same id; the game would only find the first |
| `can't be reached from 'start'` | nothing leads to this node |
| `dead end` | not an End node, but nothing comes after it |
| `End node still has options` | an End node with exits |
| `leads into Start node` | something links to a Start node; Start nodes have no input |
| `condition '...': syntax error` | a typo in a condition, e.g. `gold >=` with nothing after it |

While playing, it first asks for the variables used in conditions: `true`/`false`, a number like `7`, or just Enter for
false/0. Options whose condition is false are greyed out, with the reason. Type a number to pick an option, or:

| Key | What it does |
|-----|--------------|
| Enter | continue |
| `v` | show the variables |
| `s gold=12` | set a variable |
| `r` | show the node again; at the end, restart |
| `b` | go back |
| `q` | quit |

Conditions are checked the way the game does: `and`, `or`, `not` (also `&&`, `||`, `!`), comparisons, `true`/`false`.
An unknown variable counts as false.
