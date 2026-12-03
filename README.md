# BranchWriter

> **AI disclosure:** AI-assisted coding and writing were used in this project.

A flowchart editor for branching game dialogue. You build the conversation as connected nodes, and it's
saved as a CSV file that your game can read (a reader script for Godot is included). The files also open
in Excel or Google Sheets.

## Getting started
1. Download `BranchWriter-<version>-windows.zip` from the repository's **Releases** page, unzip it
   anywhere, and run `BranchWriter.exe`. (No install needed; the folder is the whole app.)
2. The first time it starts, a short welcome explains the basics and offers to open the example
   (**Help > Welcome...** shows it again). You can also choose **File > Open...** and pick
   `examples/showcase.csv` to see every feature, or start drawing:
   right-click the canvas and choose **Add node here**, or press **N**.
3. Save with **Ctrl+S**. Open and Save start in the `saves/` folder next to the .exe.

## Building a dialogue
Each box is a **node**: one line of dialogue (or a choice). Drag from a node's exit dot on the right to
another node's entry dot on the left to say what comes next. Everything is in the menu bar (File, Edit,
View, Node, Tools, Help); **Help > Controls** lists every mouse action and shortcut, and
**Help > Open README** opens this file.

Finding your way in a big chart: hover a wire to light it up and click it to jump to its other end;
select a node to light up all its wires; **F** zooms to the selected nodes (or the whole chart), and
**Ctrl+F** finds a node by id, speaker, text or option. A wire that goes back to an earlier node (like
"Back" returning to a hub) is drawn around the nodes in between (through the nearest gap, or over or
under them), so it never hides behind them; **View > Loop wires around nodes** switches back to plain curves.

**Ids:** every node has an editable id (default `n1`, `n2`, ...). Ids must be unique and can't contain `|`;
Save refuses them otherwise.

**Options:** every node starts with one exit (except End, which has none). Leave its text empty for a
plain "next". Click **+ Add option** for a choice; each option gets its own output dot. Option texts
and conditions may contain `|` (saved as `\|`, see the CSV format).

**Conditions:** the second box on an option row ("if...") makes the option appear only when it is true,
e.g. `has_key`, `gold >= 10`, `met_birdy and not angry`. Conditional options get a yellow tint.
Options *without* text but *with* conditions act as automatic branches: the game takes the first one
whose condition is true. `and`/`or`/`not` and `&&`/`||`/`!` both work.

**Undo:** Ctrl+Z is separate for the active text box and the rest of the program.
- While the cursor is in a text box, Ctrl+Z undoes the typing in that box only.
- Anywhere else (or the Undo button), Ctrl+Z undoes the last change to the chart: nodes, wires,
  moves, Tidy, types, pastes, and typing. Typing counts as one change once you pause for about
  half a second.

## Node types
Right-click a node (on its title bar or an empty part of it) to choose its type:

| Type | Colour | Hides |
|------|--------|-------|
| Auto | by the colour rules below | nothing |
| Start | green | prompt and its input (nothing can lead into it; incoming wires are removed) |
| Line | blue | prompt |
| Choice | purple | nothing |
| End | red | prompt and options (no exits; its wires are removed) |

Hidden fields keep their text, so switching back restores it (wires removed by a type change come back
with Ctrl+Z). To change several nodes at once, select them and use **Node > Set type of selected**.

### Colours of Auto nodes
A node with a type gets that type's colour. **Auto** nodes (no type) are coloured by the `color_rules`
in `node_types.json`, checked top to bottom (first match wins). Nodes recolour live while you type:

| Rule | Colour |
|------|--------|
| id starts with "start_" (e.g. `start_intro`) | green, and the node becomes a **Start** node |
| id starts with "end_" (e.g. `end_good`) | red, and the node becomes an **End** node |
| has options (several exits, or one exit with option text) | purple |
| no options | blue |

The Start/End change happens when you finish typing the id (press Enter or click elsewhere), so you see
it coming; Ctrl+Z undoes it. Only the start of the id counts, so ids like `friend_hi` or `restart_town` don't match.

## Speakers (pick-lists)
The speaker box is a pick-list: type a name or pick one from the list. (Any text field can work like
this by setting its type to `combo` in `node_types.json`:)
```json
{ "name": "speaker", "type": "combo", "options": ["Narrator", "Birdy"] }
```
- Type normally; matching names appear under the box. Click one, or use Up/Down and Enter/Tab.
- The arrow button opens the full list.
- The **+** button adds what you typed to the list for good. It's stored in `speakers.json` next to
  the dialogue CSV you have open (or in `saves/` before you've saved). Saving into another folder
  takes your list along.
- A new name typed without pressing + still works; it's suggested in the rest of that dialogue.

## Groups
A group is a labelled, coloured box around nodes that belong together, like a hub conversation or a shop.

- Select some nodes and press **Ctrl+G** (or **Node > Group selected...**, or right-click a node) and give
  the group a name. Using the name of an existing group adds the nodes to it.
- Drag the box by its title to move the whole group. Drag a node onto a box to add it; drag a node well
  away from the rest of its group to take it out (or **Ctrl+Shift+G**).
- The **▾** button on the box collapses the group into one small block (▸ expands it again).
  Find, Show problems and clicking a wire unfold a group when they need to show a node inside it.
- Right-click the box to rename it, change its colour, collapse it, tidy inside it, select its nodes, or
  ungroup (the nodes stay).
- **Tidy** keeps every group together as one block and leaves the layout inside it alone. To tidy the
  inside of one group, click its title (so the box is selected) and press **Ctrl+T**.

## Your saves
Open and Save start in the `saves/` folder next to `BranchWriter.exe`. Each folder you save
dialogues in also gets a `speakers.json` with your speaker list (see Speakers). Copy the finished
dialogue CSVs into the game project.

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

## Customising: node_types.json
`node_types.json` next to `BranchWriter.exe` decides the fields, the node types and the colours. Edit it
with any text editor and restart the editor. If it's missing, the built-in defaults are used.

- **Fields:** the `fields` list. Field types: `string`, `multiline`, `combo` (text with a pick-list, see
  Speakers), `enum` (fixed dropdown, with `"options"`), `bool`, `number`. A new field gets its own column
  (before `options`) on the next save; older files simply have it empty. A removed field's column is ignored
  when opening and dropped on the next save.
- **Node types:** the `node_types` list. Each type has a `color` and a `hide` list of field names, plus
  `"options"` to remove its exits and/or `"input"` to remove its entry dot.
- **Colours of Auto nodes:** the `color_rules` list (see Node types). A rule can use `id_starts_with` or
  `id_contains` (a text or a list of texts, not case sensitive), `has_options` (true/false), or several
  (then all must match). A rule with a `"type"` turns a matching Auto node into that type (fields and dots
  included) when you finish typing its id or open a file.

## The CSV format
One row per node. Columns: `id`, `type`, the fields from `node_types.json`, then `group`, `group_color`,
`options`, `conditions`, `next`, `x`, `y`. (The example below has no groups, so those two columns are left out.)

(From `examples/chapter1.csv`.)

| id | type | speaker | text | prompt | options | conditions | next | x | y |
|----|------|---------|------|--------|---------|------------|------|---|---|
| start | Start | Narrator | You wake up in a forest. | | | | n2 | 0 | 0 |
| n2 | Choice | Narrator | The trees creak around you. | What do you do? | Look around\|Open the old door\|Go back to sleep | \|has_key\| | n3\|n5\|end | 380 | 0 |
| end | End | Narrator | You drift off. The end. | | | | | 1140 | 80 |

- `options`, `conditions` and `next` are lists in the same order, separated by `|`.
  The 2nd option ("Open the old door") only shows when `has_key` is true, and goes to `n5`.
- An empty `next` means the dialogue ends there.
- `type` is empty for Auto nodes. Files without a `type`, `conditions` or `group` column still open.
- `group` is the name of the node's group (empty when it isn't in one). `group_color` is that group's
  colour in the editor, written only on the group's first row so it can't disagree with itself.
  Games can ignore both.
- `x` and `y` are only for the editor's layout and are always the last two columns.
- **File > Export clean CSV...** saves a copy without `group`, `group_color`, `x` and `y`, for handing to
  the game or to other people. Opening a file without `x`/`y` tidies it automatically.
- Inside `options`, `conditions` and `next`, a `|` that's part of the text is written as `\|` and a
  backslash as `\\` (e.g. `Left \| or right?`). The editor does this for you when saving; other backslashes are left as they are.

## Using the dialogue in your game
Copy `tools/dialogue_data.gd` into the game project. `DialogueData.load_csv(path)` returns a
Dictionary (hashmap) of id -> node, and `DialogueData.visible_options(node, vars)` filters the options
by their conditions using your game's variables. Set the CSVs' import mode to **Keep File** in the game
project (Godot otherwise treats CSVs as translations). Full instructions and an example:
[tools/README.md](tools/README.md).

## Checking and playing a dialogue (Python)
`tools/dialogue_demo.py` reads a dialogue CSV, reports problems, and lets you play through it in the
terminal. It needs Python 3 and nothing else. Step-by-step instructions: [tools/README.md](tools/README.md).

**Tools > Show problems** runs the same checks and lists every problem; click one (or use the arrow
keys) to jump to its node. To play through a dialogue from BranchWriter: choose **Tools > Check and play a dialogue...**, pick a CSV, and it runs in a
new window. With unsaved changes it asks to save first, because the checker reads the saved file.
Or run it yourself:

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

## Opening the CSV in Excel
The files are UTF-8 with commas. If Excel puts everything in one column, open the file with
**Data > From Text/CSV** and choose comma as the delimiter. Google Sheets and LibreOffice open them directly.

## License
MIT, see [LICENSE](LICENSE).
