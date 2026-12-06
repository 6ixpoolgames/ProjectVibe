# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## The state for when nothing else fits: its prerequisites always hold.
##
## It has the lowest priority and catches every case the other states don't. Every state manager should have one, or there are
## moments when no state fits.
## Design: pawn spec 10.6.
class_name AIIdleState
extends AIStateBase


func prerequisites_met(_context: AIManager) -> bool:
	return true


## Always fits, as data; a script extending this one is asked instead, as it may check more.
func describe() -> Dictionary:
	return {"kind": "always"} if get_script() == AIIdleState else super()
