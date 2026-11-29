# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## One syllable of a line, as [SyllableSplitter] finds it: where it is in the visible text, its sounds, and what the voice needs to
## know about its word and sentence.
class_name VoiceSyllable
extends RefCounted

## The visible index of its first character: it sounds when that character appears.
var start_index := 0
## The visible index just past its last character.
var end_index := 0
## Its characters as shown.
var text := ""
## Its consonants before the vowel, lower case, a digraph such as [code]sh[/code] as one ([code]["s", "t"][/code] for "st").
var onset := PackedStringArray()
## Its vowel letters, lower case ([code]ea[/code] in "beat"). Empty for a word with none ("hmm"): a hum.
var vowels := ""
## Its consonants after the vowel.
var coda := PackedStringArray()
## The word's hash (lower case), the same wherever the word comes up: what its pitch and variations are picked from.
var word_hash := 0
## Its place in its word, from 0.
var index_in_word := 0
## How many syllables its word has.
var word_syllable_count := 1
## Its word is in CAPITALS.
var word_in_caps := false
## [code]"?"[/code], [code]"!"[/code] or [code]"."[/code] if it's the last syllable of a sentence ending that way; empty otherwise.
var sentence_mark := ""
## Which sentence of the line it's in, from 0.
var sentence_index := 0
## The mood at its first character.
var mood := &""
