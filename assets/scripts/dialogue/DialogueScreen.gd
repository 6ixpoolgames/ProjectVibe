# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The dialogue box as a screen of the UI framework: it opens on the HUD layer through [UIManagerSingleton], sits at the bottom of the
## screen, grows upward to fit its text, takes its look from the skin, and pauses with the game. It closes itself when its lines are
## done.
## [codeblock]
## DialogueScreen.say([DialogueLine.make("Hello.", mira), DialogueLine.make("Bye!", mira)])
## DialogueScreen.say(lines, mira_pawn)   # the voice comes from Mira in the world
## [/codeblock]
## The preset's name for it is [code]dialogue[/code], so a game can give it its own scene.
class_name DialogueScreen
extends UIScreen

## The box inside it, with its revealer and voice.
@onready var box: DialogueBox = %Box

## While someone is talking, the game takes no input (the player can't walk off mid-sentence). Off for dialogue beside play.
@export var blocks_game := true:
	set(value):
		blocks_game = value
		input_mode = InputMode.UI_ONLY if value else InputMode.GAME_AND_UI
		shows_cursor = value # dialogue beside play leaves the game its mouse
## Close once the last line is done.
@export var close_when_done := true


func _init() -> void:
	layer = UILayers.Layer.HUD
	input_mode = InputMode.UI_ONLY
	# The HUD's layer runs while paused (for menus); talking should stop with the game.
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	box.hide_when_done = false
	box.queue_finished.connect(func() -> void:
		if close_when_done:
			close())


## Opens the dialogue screen (or uses the open one) and plays [param lines]. [param from]: the character speaking, which the voice
## comes from in the world ([member DialogueVoice.speaker_node]); null, it plays flat. The screen, for its signals.
static func say(lines: Array[DialogueLine], from: Node3D = null) -> DialogueScreen:
	var screen := UIManager.open(&"dialogue") as DialogueScreen
	if screen:
		if screen.box.voice:
			screen.box.voice.speaker_node = from
		screen.box.show_lines(lines)
	return screen
