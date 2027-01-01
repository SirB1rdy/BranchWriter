extends RefCounted
class_name BWDialogs
## The small windows that open over the editor. There are two kinds, so each kind works the
## same everywhere:
##   temporary()  shows something (About, Search for an action). Closes with the title bar's
##                x, Esc or a click outside it, and has no Close button.
##   question()   asks something (unsaved changes, quit, a group's name...). Stays open until
##                you answer; a click outside does nothing.
## Both make the window under `parent`, still hidden: show it with popup_centered().
## (The windows that dock in a sidebar, like Windows > Controls, are in panels.gd.)


static func temporary(parent: Node, title: String, content: Control) -> AcceptDialog:
	var w := AcceptDialog.new()
	w.title = title
	w.exclusive = false
	w.popup_window = true      # a click outside closes it
	w.get_ok_button().hide()   # (the x, Esc or a click outside close it)
	w.add_child(content)
	parent.add_child(w)
	return w


## The answers are the window's `confirmed` and `canceled` signals; Esc and the x cancel.
## `content` is for a dialog with more than a text (its dialog_text), like a text box.
static func question(parent: Node, title: String, ok := "OK", cancel := "Cancel", content: Control = null) -> ConfirmationDialog:
	var w := ConfirmationDialog.new()  # (it's `exclusive`: the rest of the editor waits)
	w.title = title
	w.ok_button_text = ok
	w.cancel_button_text = cancel
	if content != null:
		w.add_child(content)
	parent.add_child(w)
	return w
