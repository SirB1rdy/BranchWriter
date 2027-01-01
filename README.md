![BranchWriter: write dialogue that branches](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/banner.png)

# BranchWriter

> **AI disclosure:** AI-assisted coding and writing were used in this project.

A flowchart editor for branching game dialogue. You build the conversation as connected nodes, and it's
saved as a CSV file that your game can read. A reader script for Godot is included, and the files also open
in Excel or Google Sheets.

![BranchWriter with a short dialogue, and the Groups, Controls, Variables and Problems windows docked beside it](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/overview.png)

## Getting started
1. Download `BranchWriter-<version>-windows.zip` from the **Releases** page, unzip it anywhere and run
   `BranchWriter.exe`. There is nothing to install.
2. Open `examples/showcase.csv` with **File > Open...** to look around, or start your own: right-click the
   canvas and choose **Add node here**, or press **N**.
3. Save with **Ctrl+S**. Your dialogues go in the `saves` folder next to `BranchWriter.exe`, unless you pick
   another place.

**Help > Controls** lists every mouse action and shortcut.

## Nodes, wires and options
Each box is a **node**: one line of dialogue, or a choice. Drag from the dot on a node's right side to the dot
on another node's left side to say what comes next.

![The parts of a node: entry dot, id, speaker, text, prompt, options, condition and exit dots](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/node.png)

- **Options:** **+ Add option** adds a choice for the player. Each option has its own exit dot. Leave the option
  text empty if the dialogue just continues.
- **Id:** every node needs its own id, without `|` in it. Your game uses it to find the node.
- **Wires:** right-click a wire to delete it or go to either end.
- **Tidy** (**Ctrl+T**) arranges the chart for you.

## Conditions
The second box of an option ("if...") decides when the option shows, for example `has_key`, `gold >= 10` or
`reputation >= 3 and not angry`. The names are your game's variables.

Options with a condition but without text work as an automatic branch: the game takes the first one that is true.

**Windows > Variables** lists every variable you use, so a typo is easy to spot. You can also rename a variable
everywhere at once there.

## Node types
![The four node types: a green Start, a blue Line, a purple Choice and a red End](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/node_types.png)

Right-click a node to choose its type:

| Type | Colour | What it's for |
|------|--------|---------------|
| Start | green | Where a dialogue begins. Only points to the first line |
| Line | blue | Someone says something |
| Choice | purple | The player picks an option |
| End | red | Where a branch ends |
| Auto | by its content | No fixed type: purple with options, blue without |

An Auto node whose id starts with `start_` or `end_` becomes a Start or End node.

## Speakers
Type a name, or pick one from the list with the arrow. The **+** button keeps a new name in the list. The list is
saved as `speakers.json` in the same folder as your dialogue.

## Groups
A group is a coloured box around nodes that belong together, like a shop or a hub.

![The same group open and folded](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/groups.png)

- Select nodes and press **Ctrl+G** to make one.
- Click its title bar to fold or unfold it, and drag the title bar to move it.
- Drag a node onto the box to add it. **Ctrl+Shift+G** takes the selected nodes out.
- Right-click the box to rename it, change its colour or ungroup.

## Lock
**Ctrl+L** locks the selected nodes or group, so that Tidy and dragging leave them in place. Press it again to
unlock.

## Find and replace
**Ctrl+F** finds a node by its id, speaker, text or options. **Ctrl+H** replaces text in the nodes it finds.

## Windows and problems
The **Windows** menu opens Variables, Problems, Groups and Controls. Drag a window by its title bar to a side to
dock it there.

**Windows > Problems** finds mistakes while you work, like a dead end, a node that can't be reached or a
condition that doesn't make sense. Click a problem to go to its node.

![The Problems and Variables windows beside a chart with two mistakes](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/problems.png)

## Preferences
**Edit > Preferences** (**Ctrl+,**) has the settings, such as the theme, the interface size and every keyboard shortcut.

## Themes
Pick a theme in **View > Theme**: BranchWriter, Light, Classic or High contrast.

![The same chart in the BranchWriter, Light, Classic and High contrast themes](https://raw.githubusercontent.com/SirB1rdy/BranchWriter/main/docs/themes.png)

To make your own, go to **Edit > Preferences > Appearance**, choose **Make a copy to edit** and click a colour to
change it.

Your themes are `.json` files in the `themes/user` folder next to `BranchWriter.exe`. Change a file yourself for
the corner rounding and font sizes, then choose **View > Theme > Reload theme**. To add someone else's theme,
drop its file on the window. A small theme looks like this; what you leave out comes from the BranchWriter theme:

```json
{
	"name": "Midnight",
	"values": {
		"colour.window.background": "#101418",
		"colour.bar.background": "#0b0e11",
		"size.radius.control": 0
	}
}
```

## Your own fields and node types
`node_types.json` next to `BranchWriter.exe` sets which fields a node has, the node types and their colours. Open it
in a text editor, change it and restart BranchWriter. The file explains every setting. For example, this line in
`fields` gives every node a mood to pick:

```json
{ "name": "mood", "type": "enum", "options": ["calm", "angry"] }
```

## Examples
Open these from the `examples` folder:

| File | What it shows |
|------|---------------|
| `showcase.csv` | Every node feature in one market scene |
| `forest_intro.csv` | The smallest one: seven nodes and one condition |
| `tavern_hub.csv` | A hub with groups, and options that lead back to it |
| `quest_variables.csv` | Variables and an automatic branch |
| `problems_demo.csv` | Mistakes on purpose, for the Problems window |

## The CSV format
There is one row per node. This is part of `forest_intro.csv`:

| id | type | speaker | text | prompt | options | conditions | next |
|----|------|---------|------|--------|---------|------------|------|
| start | Start | | | | | | n1 |
| n1 | Line | Narrator | You wake up in a forest. | | | | n2 |
| n2 | Choice | Narrator | The trees creak around you. | What do you do? | Look around\|Open the old door\|Go back to sleep | \|has_key\| | n3\|n5\|n6 |
| end | End | | | | | | |

`options`, `conditions` and `next` are lists in the same order, with `|` between the items. Here, "Open the old door"
only shows when `has_key` is true, and leads to `n5`. An empty `next` means that the dialogue ends.

BranchWriter adds columns after `next` for its own layout. Your game can ignore them. The
[export guide](https://github.com/SirB1rdy/BranchWriter/blob/main/tools/EXPORT_GUIDE.md) explains every column.

## Exporting
Choose a format in **File > Export**:

| Format | What's in it |
|--------|--------------|
| Clean CSV | The dialogue only, for your game or a spreadsheet |
| Clean JSON | The same as JSON, for engines other than Godot |
| Full JSON | Also the layout, groups and locks. **File > Import JSON...** turns it back into the same chart |

**Godot:** copy `tools/dialogue_data.gd` and the clean CSV into your game project. Set the CSV's import mode to
**Keep File**, or Godot treats it as a translation. Then read it:

```gdscript
var nodes := DialogueData.load_csv("res://dialogue/forest_intro.csv")
var node: Dictionary = nodes["n2"]
var options := DialogueData.visible_options(node, {"has_key": true})   # your game's variables
```

The [export guide](https://github.com/SirB1rdy/BranchWriter/blob/main/tools/EXPORT_GUIDE.md) has a full Godot example, every column, the JSON format, and scripts that convert
between CSV and JSON.

## Preview a dialogue
**Tools > Preview dialogue...** checks a dialogue and lets you play it in a terminal window. This needs
Python 3: install it from python.org and tick **Add python.exe to PATH**.

## License
MIT, see [LICENSE](LICENSE).
