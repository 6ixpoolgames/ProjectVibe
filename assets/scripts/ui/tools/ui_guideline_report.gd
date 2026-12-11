# Written by Claude (claude-sonnet-5-5), 2026-12-08. History: ui/CHANGELOG.md.
## Prints the UI guideline findings for every skin in the project, then quits.
##
## Checks the default skin and every skin resource in res://assets/ui/skins/ with [UIGuidelineCheck]. Run headless:
## [codeblock]
## godot --headless --path . res://assets/scripts/ui/tools/ui_guideline_report.tscn --quit-after 2000
## [/codeblock]
extends Node

## Where the project's skins live.
const SKIN_FOLDER := "res://assets/ui/skins/"


func _ready() -> void:
	var skins := {"default (UISkin.new())": UISkin.new()}
	for file in DirAccess.get_files_at(SKIN_FOLDER):
		if file.ends_with(".tres"):
			var skin := load(SKIN_FOLDER + file) as UISkin
			if skin:
				skins[file] = skin
	var core := 0
	var defaults := 0
	for skin_name in skins:
		var findings := UIGuidelineCheck.check_skin(skins[skin_name])
		print("== %s: %d finding(s)" % [skin_name, findings.size()])
		if not findings.is_empty():
			print(UIGuidelineCheck.report(findings))
		for finding in findings:
			if finding.tier == "core":
				core += 1
			else:
				defaults += 1
	print("Checked %d skins: %d notes on core guidelines, %d on defaults." % [skins.size(), core, defaults])
	get_tree().quit(0)
