# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## How fast dialogue text is revealed, and how long punctuation pauses: what [RevealSchedule] works from.
##
## The defaults read like an unhurried speaker. The player's text speed setting scales [member characters_per_second] on top.
class_name DialogueRevealSettings
extends Resource

## Letters revealed a second. Spaces take no time, so words appear in a steady rhythm. 0: the whole line at once, with no pauses.
@export_range(0.0, 200.0, 1.0, "or_greater", "suffix:/s") var characters_per_second := 40.0
## Seconds after a comma, semicolon, colon or dash followed by a space.
@export_range(0.0, 2.0, 0.01, "suffix:s") var comma_pause := 0.15
## Seconds after a full stop, question mark or exclamation mark that ends a sentence (one followed by a space or a closing quote).
## One inside a word, such as [code]3.5[/code], doesn't pause.
@export_range(0.0, 2.0, 0.01, "suffix:s") var sentence_pause := 0.35
## Seconds after each dot of an ellipsis ([code]...[/code], or three for [code]…[/code]), so trailing off reads slowly.
@export_range(0.0, 2.0, 0.01, "suffix:s") var ellipsis_dot_pause := 0.15
