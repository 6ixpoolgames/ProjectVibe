# Written by Claude (claude-opus-5-5), 2026-12-01. History: navigation/CHANGELOG.md.
## The one way to reach the C++ nav library's [code]NavServer[/code] singleton.
##
## [code]Nav.server()[/code] is the NavServer, or null when the library isn't loaded for this platform, so a game that doesn't use nav
## still runs. The result is untyped: writing the class name NavServer in a script stops it compiling on a build without the library.
class_name Nav
extends RefCounted


## The NavServer singleton, or null without the nav library.
static func server() -> Object:
	return Engine.get_singleton(&"NavServer") if Engine.has_singleton(&"NavServer") else null
