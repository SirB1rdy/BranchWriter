# Tools

Four files that work with the dialogues the editor saves. Neither is used by the editor itself
(this folder has a `.gdignore`, so Godot skips it).

| File | What it's for |
|------|---------------|
| `dialogue_demo.py` | Check a dialogue CSV for problems and play through it in the terminal. |
| `dialogue_data.gd` | The reader for the game: copy it into the game project so it can load the CSVs. |
| `json_to_csv.py` | Turn a dialogue JSON (from **File > Export**) back into a CSV, without the app. |
| `csv_to_json.py` | Turn a dialogue CSV into JSON, without the app (the same JSON as **File > Export**). |

---

## dialogue_demo.py: check and play a dialogue

Needs Python 3 and nothing else. On Windows the command is `py`; on macOS/Linux use `python3`.

### 1. Open a terminal in the project folder
In File Explorer, go to the BranchWriter folder (where you unzipped it), click the address bar, type `cmd` and press Enter.
(Or right-click an empty spot and choose **Open in Terminal**.)

Check Python with `py --version`. If `py` isn't recognised, install Python 3 from python.org,
tick **Add python.exe to PATH** in the installer, and open a new terminal.

### 2. Check a file
```
py tools\dialogue_demo.py examples\showcase.csv --check
```
Prints how many nodes of each type there are, which speakers and which variables are used, and then
either `no problems found` or a list of problems:

| Problem | Meaning |
|---------|---------|
| `points to 'x', which doesn't exist` | an option's `next` is an id that isn't in the file |
| `id 'x' is used more than once` | two nodes have the same id; the game would only find the first |
| `can't be reached from 'start'` | nothing leads to this node |
| `dead end` | not an End node, but nothing comes after it |
| `End node still has options` | an End node with exits |
| `leads into Start node` | something links to a Start node; Start nodes have no input |
| `condition '...': syntax error` | a typo in a condition, e.g. `gold >=` with nothing after it |

### 3. Play through it
```
py tools\dialogue_demo.py examples\showcase.csv
```
It first asks for every variable used in the conditions. Type a value and press Enter:
`true`/`false`, a number like `7`, or just Enter for false/0.

Then it shows each node: its type, id, speaker and text. (Start and End nodes have no text: it only
says which one the dialogue begins and ends at.)
- **Normal line:** press Enter to continue.
- **Choice:** type the number of an option. Options hidden by their condition are greyed out with
  the reason, e.g. `[hidden: gold >= 5]`.
- **Automatic branch** (options without text, only conditions): it shows which condition passed and
  goes there.

### Commands while playing
| Type | Does |
|------|------|
| a number | pick that option |
| Enter | continue |
| `v` | show all variables |
| `s gold=12` | set a variable (then `r` to re-check the options) |
| `r` | show the current node again; at the end: restart from the beginning |
| `b` | go back one node |
| `q` | quit (Ctrl+C also works) |

### Options
```
py tools\dialogue_demo.py FILE.csv --check                 only the report
py tools\dialogue_demo.py FILE.csv --set gold=7 has_key=true   set variables, skip the questions
py tools\dialogue_demo.py FILE.csv --start guard_talk         start at another node
```
Works on any dialogue, e.g. `saves\chapter2.csv`. The demo only reads the file; it never changes it.

Conditions are checked the way the game reader does: `and`, `or`, `not`, `==`, `!=`, `<`, `<=`,
`>`, `>=`, numbers, `true`/`false` (`&&`, `||` and `!` also work). A variable that isn't set counts
as false.

---

## dialogue_data.gd: reading dialogues in the game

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
`{text, condition, next}`. Give the game the file from **File > Export > Clean CSV...**, which stops at
the `next` column. A full save works too: everything after `next` (`group`, `x`, `y` and the other
editor columns) is ignored. Escaped separators (`\|` for a `|` inside an option
text or condition, `\\` for a backslash) are already undone; `DialogueData.split_list()` does that if
you read cells yourself. `DialogueData.is_choice(node)` tells you whether
the player has to pick, or the dialogue just continues. An empty `next` means the dialogue ends.

A Start node only leads to the first line, and an End node only marks where the dialogue ends: skip both
when you show lines (they have an empty `text`). The example at the top of `dialogue_data.gd` does this.

When the CSV format changes (a new column, say), this file is updated in the same commit: copy it
into the game again.

---

## json_to_csv.py: turn a JSON back into a CSV

For a dialogue saved with **File > Export > Clean JSON** or **Full JSON** (or a JSON in the same shape
from another tool).
Needs Python 3, like `dialogue_demo.py`.

```
py tools\json_to_csv.py my_dialogue.json                 (writes my_dialogue.csv next to it)
py tools\json_to_csv.py my_dialogue.json other_name.csv
```
A clean JSON gives the same columns as **Export > Clean CSV**; BranchWriter tidies it when you open it, as
it has no positions. A full JSON gives a full CSV, with the layout, groups and locks. BranchWriter can also
do this itself: **File > Import JSON...**, which then asks where to save the CSV.

---

## csv_to_json.py: turn a CSV into JSON

The other way round: the same JSON as **File > Export** writes, without opening BranchWriter (handy in a
build script). Needs Python 3.

```
py tools\csv_to_json.py my_dialogue.csv                   (writes my_dialogue.json next to it)
py tools\csv_to_json.py my_dialogue.csv other_name.json
py tools\csv_to_json.py my_dialogue.csv --clean           (no layout, groups or locks)
```
A clean CSV (or `--clean`) gives a clean JSON; a full save gives a full JSON, with each node's `"editor"`
part and the `"groups"`.
