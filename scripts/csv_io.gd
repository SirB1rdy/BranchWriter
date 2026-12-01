extends RefCounted
## Reading and writing the dialogue CSV.
##
## One row per node:
##   id, type, <schema fields...>, options, conditions, next, x, y
##
## "options", "conditions" and "next" are lists in the same order, separated by "|":
##   options    = Look around|Open the door
##   conditions = |has_key
##   next       = n3|n4
## A normal line has one exit with no option text:  options = ""  next = n2
## x and y are last, so the game can simply ignore (or delete) them.

## "," works everywhere. If Excel on your PC puts everything in one column
## (common with Dutch regional settings), change this to ";".
const DELIMITER := ","

## Separates the entries inside the options, conditions and next cells.
## A | inside an entry is written as \| and a backslash as \\ (see join_list / split_list).
const LIST_SEPARATOR := "|"

## Byte-order mark: tells Excel the file is UTF-8, so characters like è or é
## show correctly. read_rows() strips it again.
const WRITE_BOM := true


static func write_rows(path: String, header: PackedStringArray, rows: Array) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	if WRITE_BOM:
		f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
	f.store_csv_line(header, DELIMITER)
	for row in rows:
		f.store_csv_line(PackedStringArray(row), DELIMITER)
	f.close()
	return OK


## Returns each row as a Dictionary: column name -> value.
static func read_rows(path: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return result
	var header := f.get_csv_line(DELIMITER)
	if header.size() > 0:
		header[0] = header[0].trim_prefix(char(0xFEFF))
	while not f.eof_reached():
		var line := f.get_csv_line(DELIMITER)
		if line.size() == 1 and line[0].strip_edges() == "":
			continue  # empty line, usually the last one
		var row := {}
		for i in header.size():
			row[header[i].strip_edges()] = line[i] if i < line.size() else ""
		result.append(row)
	return result


## Escape one entry: \ -> \\ and | -> \|, so it can contain the separator.
static func escape_item(text: String) -> String:
	return text.replace("\\", "\\\\").replace(LIST_SEPARATOR, "\\" + LIST_SEPARATOR)


## Join entries into one cell, escaping each: ["a|b", "c"] -> "a\|b|c"
static func join_list(items: PackedStringArray) -> String:
	var escaped := PackedStringArray()
	for item in items:
		escaped.append(escape_item(item))
	return LIST_SEPARATOR.join(escaped)


## Split a cell into entries, undoing the escapes: "a\|b|c" -> ["a|b", "c"].
## (tools/dialogue_data.gd and tools/dialogue_demo.py have their own copy: keep them the same.)
## A backslash before anything else is kept as is, so older files read the same.
static func split_list(text: String) -> PackedStringArray:
	var parts := PackedStringArray()
	var current := ""
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\\" and i + 1 < text.length() and (text[i + 1] == LIST_SEPARATOR or text[i + 1] == "\\"):
			current += text[i + 1]
			i += 2
			continue
		if ch == LIST_SEPARATOR:
			parts.append(current)
			current = ""
		else:
			current += ch
		i += 1
	parts.append(current)
	return parts
