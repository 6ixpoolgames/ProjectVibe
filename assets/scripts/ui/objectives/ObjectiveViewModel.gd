# Written by Claude (claude-opus-5-5), 2026-12-02. History: ui/CHANGELOG.md.
## What the player is doing now, as the UI shows it: a heading (the place, or the quest) and its objectives, each done or not. The
## game fills one and hands it to [member UIManagerSingleton.objectives]; every [ObjectivePanel] (the HUD's tracker, the pause
## menu's corner) shows it. Nothing here is the game's quest itself.
## [codeblock]
## var tracker := ObjectiveViewModel.new()
## tracker.title = "Marsh Sanctum"
## tracker.set_objectives(PackedStringArray(["Clear the boardwalk"]))
## UIManager.objectives = tracker
## tracker.set_done(0, true)
## [/codeblock]
class_name ObjectiveViewModel
extends UIViewModel

## The heading: the place, or the quest.
var title := "":
	set(value):
		if value != title:
			title = value
			notify(&"title")
## The objectives' text, in order.
var lines := PackedStringArray()
## Which are done, by index.
var done: Array[bool] = []


## Replaces the objectives with [param texts], none done.
func set_objectives(texts: PackedStringArray) -> void:
	lines = texts
	done.resize(texts.size())
	done.fill(false)
	notify(&"lines")


## Changes objective [param index]'s text.
func set_text(index: int, text: String) -> void:
	if index >= 0 and index < lines.size() and lines[index] != text:
		lines[index] = text
		notify(&"lines")


## Marks objective [param index] done or not.
func set_done(index: int, is_done: bool) -> void:
	if index >= 0 and index < done.size() and done[index] != is_done:
		done[index] = is_done
		notify(&"lines")


## True if there's nothing to show.
func is_empty() -> bool:
	return title == "" and lines.is_empty()
