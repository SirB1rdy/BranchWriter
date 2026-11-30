# TreeChartToTableBuilder

A dialogue flowchart editor for Godot 4, saved as CSV.

## Run it
1. Open Godot 4.7 (the version this project is set up for), click **Import**, and select
   `project.godot` in this folder.
2. Press **F5** (Run).
3. Click **Open...** and pick `examples/showcase.csv` (every feature) or `examples/chapter1.csv`
   (a short one). The dialog starts in your `saves/` folder, so go up one level first.

## Showcase example
Open `examples/showcase.csv` for a small market scene that uses every feature:

| Feature | Where to look |
|---------|---------------|
| Node types (Start, Line, Choice, End) | colours, hidden fields, no entry dot on Start, no exits on End: `market_start`, `gate_open`, `guard_talk`, `end_buy` |
| Auto type + colour rules | `gate_check` has no type, so the colour rules make it purple (it has options) |
| Automatic branch | `gate_check`: options without text, only conditions. The game takes the first one that's true (`has_key`), else the next |
| Conditional options | `guard_talk`: `gold >= 5`, `reputation >= 3 and not angry`; `merchant_hello`: `met_merchant`; `shop`: `gold >= 10` |
| Loop | `guard_refuse` leads back to `guard_talk` (Tidy still lays it out left to right) |
| Two options to one node | `shop`: Lantern and Map both go to `end_buy` |
| Pick-list speakers | Narrator, Guard, Player, Merchant Émile (accents survive the CSV) |
| Multi-line text, commas, quotes | `merchant_hello`, `shop`, `player_bribe` |

Things to try: right-click `end_leave` and make it a Line (its exit comes back), Tidy, Ctrl+Z,
drag a wire from an exit onto empty canvas, type "Me" in a speaker box, and Ctrl+D a few nodes.

## Controls
| Action | How |
|--------|-----|
| Canvas menu | Right-click empty canvas: add node here, paste here, tidy, select all, delete selected |
| Node menu | Right-click a node's title bar or an empty part of it: type, duplicate, copy, cut, delete. (Right-click inside a text box gives the normal copy/paste menu) |
| New node at the mouse | **Space** or **N** (click empty canvas first if you were typing) |
| Tidy layout | **Ctrl+T** or the **Tidy** button. Lays the chart out left to right; the camera doesn't move, the chart keeps its top-left corner and snaps to the grid. (Godot's own arrange button is hidden: it uses a different, vertical layout) |
| Undo / redo | **Ctrl+Z** / **Ctrl+Shift+Z** (or Ctrl+Y), or the toolbar buttons |
| Select | Click a node's title bar or any of its fields. **Ctrl+click** adds to the selection |
| Box select | Left-drag on empty canvas |
| Move | Drag a selected node's title bar; all selected nodes move together |
| Save / Save as | **Ctrl+S** / **Ctrl+Shift+S** |
| Unsaved changes | The Save button shows **Save \*** and the window title a **\***. New, Open and closing the window ask: Save, Don't save, or Cancel |
| Select all | **Ctrl+A** |
| Delete selected nodes | **Delete** |
| Copy / cut / paste / duplicate | **Ctrl+C** / **Ctrl+X** / **Ctrl+V** (pastes at the mouse) / **Ctrl+D**, or right-click a node. Wires between the copied nodes come along; ids get a free name (`n12`, `shop_2`). Copied nodes can be pasted into another running editor too |
| Delete one node | **Ctrl+right-click** it |
| Connect | Drag from an output dot (right) to an input dot (left). Start nodes have no input dot, End nodes no output dots |
| Quick connected node | Drag a wire and drop it on empty canvas |
| Disconnect | Drag a wire off its input dot |
| Pan / zoom | Middle-mouse drag (or scroll) / Ctrl+scroll |

**Undo:** Ctrl+Z is separate for the active text box and the rest of the program.
- While the cursor is in a text box, Ctrl+Z undoes the typing in that box only.
- Anywhere else (or the Undo button), Ctrl+Z undoes the last change to the chart: nodes, wires,
  moves, Tidy, types, pastes, and typing. Typing counts as one change once you pause for about
  half a second.

**Ids:** every node has an editable id (default `n1`, `n2`, ...). Ids must be unique and can't contain `|`;
Save refuses them otherwise.

**Options:** every node starts with one exit (except End, which has none). Leave its text empty for a
plain "next". Click **+ Add option** for a choice; each option gets its own output dot. Option texts
and conditions may contain `|` (saved as `\|`, see the CSV format).

**Conditions:** the second box on an option row ("if...") makes the option appear only when it is true,
e.g. `has_key`, `gold >= 10`, `met_birdy and not angry`. Conditional options get a yellow tint.
Options *without* text but *with* conditions act as automatic branches: the game takes the first one
whose condition is true. `and`/`or`/`not` and `&&`/`||`/`!` both work.

## The CSV format
One row per node. Columns: `id`, `type`, the fields from the schema, then `options`, `conditions`, `next`, `x`, `y`.

(From `examples/chapter1.csv`.)

| id | type | speaker | text | prompt | options | conditions | next | x | y |
|----|------|---------|------|--------|---------|------------|------|---|---|
| start | Start | Narrator | You wake up in a forest. | | | | n2 | 0 | 0 |
| n2 | Choice | Narrator | The trees creak around you. | What do you do? | Look around\|Open the old door\|Go back to sleep | \|has_key\| | n3\|n5\|end | 380 | 0 |
| end | End | Narrator | You drift off. The end. | | | | | 1140 | 80 |

- `options`, `conditions` and `next` are lists in the same order, separated by `|`.
  The 2nd option ("Open the old door") only shows when `has_key` is true, and goes to `n5`.
- An empty `next` means the dialogue ends there.
- `type` is empty for Auto nodes. Files without a `type` or `conditions` column still open.
- `x` and `y` are only for the editor's layout and are always the last two columns.
- Inside `options`, `conditions` and `next`, a `|` that's part of the text is written as `\|` and a
  backslash as `\\` (e.g. `Left \| or right?`). The editor does this for you when saving; other backslashes are left as they are.

## Changing the fields
Edit `schema/node_types.json` and restart. Field types: `string`, `multiline`, `combo` (text with a pick-list),
`enum` (with `"options"`), `bool`, `number`.
- New field: its column is added (before `options`) on the next save. Older files simply have it empty.
- Removed field: its column is ignored when opening and dropped on the next save.

## Pick-lists (combo fields)
Any text field can get a pick-list by setting its type to `combo` in `node_types.json`:
```json
{ "name": "speaker", "type": "combo", "options": ["Narrator", "Birdy"] }
```
- Type normally; matching names appear under the box. Click one, or use Up/Down and Enter/Tab.
- The arrow button opens the full list.
- The **+** button adds what you typed to the list for good. It's stored in `lists.json` next to
  the dialogue CSV you have open (or in `saves/` before you've saved). Saving into another folder
  takes your list along.
- A new name typed without pressing + still works; it's suggested in the rest of that dialogue.

`enum` is still available for a fixed dropdown where typing new values isn't allowed.

## Node types
Right-click a node (on its title bar or an empty part of it) to choose its type:

| Type | Colour | Hides |
|------|--------|-------|
| Auto | by the colour rules below | nothing |
| Start | green | prompt and its input (nothing can lead into it; incoming wires are removed) |
| Line | blue | prompt |
| Choice | purple | nothing |
| End | red | prompt and options (no exits; its wires are removed) |

Types are defined in `node_types` in `schema/node_types.json`: a `color` and a `hide` list of field
names, plus `"options"` to remove the exits and/or `"input"` to remove the entry dot. Hidden fields
keep their text, so switching back restores it (wires removed by a type change come back with Ctrl+Z).
The type is saved in a `type` column right after `id`. Right-clicking inside a text box still gives the
normal copy/paste menu.

## Colours
A node with a type gets that type's colour. **Auto** nodes (no type) are coloured by the `color_rules`
in `schema/node_types.json`, checked top to bottom (first match wins):

| Rule | Colour |
|------|--------|
| id contains "start" | green |
| id contains "end" | red |
| has options (several exits, or one exit with option text) | purple |
| no options | blue |

A rule can use `id_contains` (a text or a list of texts, not case sensitive), `has_options` (true/false),
or both. Nodes recolour live while you type. Note that "end" also matches ids like "friend_talk";
use something like "end_" in the rule if that gets in the way.

## Your saves
Open and Save start in the `saves/` folder (in the project, or next to the .exe in the exported app).
`saves/` and every `lists.json` are in `.gitignore`: your dialogues and speaker lists stay on your PC
and aren't pushed. The finished dialogue CSVs go into the game's repo instead.

## Make it a portable app (folder + .exe)
The Windows export is already set up (`export_presets.cfg`).
1. In Godot: **Project > Export...**. "Windows Desktop" is already there.
2. The first time, Godot asks to download the **export templates**: click the link and let it download
   (once per Godot version).
3. Click **Export Project...**. It suggests `build/DialogueEditor.exe`; keep it or pick another folder.
   Leave **Export With Debug** ticked if you want the debug console (`DialogueEditor.console.exe`).
4. Copy the `build/` folder anywhere and run `DialogueEditor.exe`. It creates its own `saves/` folder
   next to the .exe.
5. Optional: put a `node_types.json` next to the .exe to change fields/types without exporting again.

`build/` is in `.gitignore`, so exports aren't pushed. Share the folder (zipped) with your team instead.

## Using the dialogue in your game
Copy `tools/dialogue_data.gd` into the game project. `DialogueData.load_csv(path)` returns a
Dictionary (hashmap) of id -> node, and `DialogueData.visible_options(node, vars)` filters the options
by their conditions using your game's variables. Set the CSVs' import mode to **Keep File** in the game
project (Godot otherwise treats CSVs as translations). Full instructions and an example:
[tools/README.md](tools/README.md).

## Checking and playing a dialogue (Python)
`tools/dialogue_demo.py` reads a dialogue CSV, reports problems, and lets you play through it in the
terminal. It needs Python 3 and nothing else. Step-by-step instructions: [tools/README.md](tools/README.md).

```
py tools\dialogue_demo.py examples\showcase.csv                  (check, then play)
py tools\dialogue_demo.py examples\showcase.csv --check          (only the report)
py tools\dialogue_demo.py examples\showcase.csv --set gold=7 has_key=true
py tools\dialogue_demo.py examples\showcase.csv --start guard_talk
```
(`py` on Windows; `python3` elsewhere.)

The report shows the node types, speakers and variables used, and finds: links to ids that don't
exist, duplicate ids, nodes that can't be reached from the start, dead ends (non-End nodes with
nowhere to go), and conditions with syntax errors.

While playing it asks for the variables used in conditions, then shows each node. Options whose
condition is false are shown greyed out with the reason, and automatic branches show which
condition passed. Commands: a number picks an option, Enter continues, `v` shows the variables,
`s gold=12` sets one, `r` re-shows the node (to re-check options), `b` goes back, `q` quits.
Conditions are checked the way the game does: `and`, `or`, `not`, comparisons, `true`/`false`;
an unknown variable counts as false.

## Debug messages
The editor prints what it's doing to the **Output** panel in Godot, one line per event:
```
[DE 3.512s] [keys] Ctrl+T pressed (typing in a text box: false)
[DE 3.513s] [layout] Tidy layout requested (5 nodes, 5 wires)
```
Areas: `start`, `schema`, `lists`, `keys`, `mouse`, `menu`, `node`, `type`, `wire`, `option`, `colour`,
`field`, `combo`, `clipboard`, `select`, `layout`, `grid`, `undo`, `file`. Problems are marked `WARNING` and also appear in the
Debugger panel's Errors tab. Turn them all off with `ENABLED = false` in `scripts/debug_log.gd`.

For the exported .exe: tick **Export With Debug** when exporting, then run the `.console.exe`
that Godot creates next to it to see the messages in a console window.

## Excel tip
If Excel shows everything in one column, change `DELIMITER` to `";"` in `scripts/csv_io.gd` (the editor)
and in `tools/dialogue_data.gd` (the game reader). The Python demo detects `;` by itself.
