extends RefCounted
## Reading and writing the dialogue CSV.
##
## One row per node:
##   id, <schema fields...>, options, next, x, y
##
## "options" and "next" are lists with the same order, separated by "|":
##   options = Look around|Go back to sleep
##   next    = n3|n4
## A normal line has one exit with no option text:  options = ""  next = n2
## x and y are last, so the game can simply ignore (or delete) them.

## "," works everywhere. If Excel on your PC puts everything in one column
## (common with Dutch regional settings), change this to ";".
const DELIMITER := ","

## Separates the entries inside the options and next cells.
## Option texts can't contain this character.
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
