# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## The base options menu: one tab per [OptionsPage] in the preset ([method UIPreset.option_pages_in_use]): Interface, Audio and
## Dialogue by default. Changes show at once; every page saves when the menu closes. Each setting has a tooltip saying what it does.
class_name OptionsMenu
extends UIScreen

## The pages, in tab order.
var pages: Array[OptionsPage] = []


func _ready() -> void:
	var tabs: TabContainer = %Tabs
	for page_script in UIManager.preset.option_pages_in_use():
		var page := page_script.new() as OptionsPage
		if page == null:
			push_warning("OptionsMenu: %s isn't an OptionsPage, so it's skipped" % page_script.resource_path)
			continue
		tabs.add_child(page)
		pages.append(page)
	%Back.pressed.connect(close)


func _on_closed() -> void:
	for page in pages:
		page.save()


## The page with this title, or null.
func page(page_title: String) -> OptionsPage:
	for each in pages:
		if each.title == page_title:
			return each
	return null
