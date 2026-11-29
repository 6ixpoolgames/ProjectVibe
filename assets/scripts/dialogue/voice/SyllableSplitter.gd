# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Splits a parsed line into syllables for the voice, by the usual rule of thumb for English spelling.
##
## A syllable is a run of vowels with the consonants before it. One consonant between two vowels starts the next syllable
## ("ba-na-na"); of two or more, the first ends the syllable before ("hel-lo"). A final silent e joins the syllable before ("make"),
## except after a consonant and l ("ta-ble"). y is a vowel after a consonant ("rhy-thm" is one). Digraphs (sh, th, ch, ph, wh, ck,
## ng, qu) count as one consonant. A word with no vowel ("hmm") is one syllable, a hum.[br]
## It needn't be correct English: it only has to give speech its rhythm. Each digit is one syllable. Letters outside the Latin
## alphabet are one syllable each, until localisation handles other scripts. Text inside [code][voice=off][/code] is skipped.
class_name SyllableSplitter
extends RefCounted

const VOWELS := "aeiou"
const CONSONANT_DIGRAPHS := ["sh", "th", "ch", "ph", "wh", "ck", "ng", "qu"]
# Accented Latin letters read as their base letter.
const ACCENTED := {"á": "a", "à": "a", "â": "a", "ä": "a", "ã": "a", "å": "a", "é": "e", "è": "e", "ê": "e", "ë": "e", "í": "i",
	"ì": "i", "î": "i", "ï": "i", "ó": "o", "ò": "o", "ô": "o", "ö": "o", "õ": "o", "ú": "u", "ù": "u", "û": "u", "ü": "u", "ñ": "n",
	"ç": "c", "ý": "y", "ÿ": "y", "ß": "s"}
# How each digit sounds, roughly, as its name's first consonant and vowel: one syllable a digit.
const DIGIT_SOUNDS := {"0": ["z", "i"], "1": ["w", "u"], "2": ["t", "u"], "3": ["th", "i"], "4": ["f", "o"], "5": ["f", "i"],
	"6": ["s", "i"], "7": ["s", "e"], "8": ["", "e"], "9": ["n", "i"]}
# Sentence ends: what a gap between words holds when a sentence ends there.
const SENTENCE_MARKS := ".!?…"

static var _word_pattern: RegEx = null


## The syllables of [param parsed], in order.
static func split(parsed: DialogueMarkup.ParsedLine) -> Array[VoiceSyllable]:
	if _word_pattern == null:
		_word_pattern = RegEx.create_from_string("\\p{L}+(?:['\\x{2019}]\\p{L}+)*|\\p{N}")
	var syllables: Array[VoiceSyllable] = []
	var text := parsed.text
	var sentence := 0
	var matches := _word_pattern.search_all(text)
	for m in matches.size():
		var match: RegExMatch = matches[m]
		var word_start := match.get_start()
		var word_end := match.get_end()
		var next_start := matches[m + 1].get_start() if m + 1 < matches.size() else text.length()
		# Text the voice skips splits a word into the voiced parts.
		var part_start := word_start
		var word_syllables: Array[VoiceSyllable] = []
		for i in range(word_start, word_end + 1):
			var voiced := i < word_end and parsed.voiced[i] == 1
			if voiced:
				continue
			if i > part_start:
				word_syllables.append_array(_split_word(text.substr(part_start, i - part_start), part_start))
			part_start = i + 1
		if word_syllables.is_empty():
			continue
		var word := text.substr(word_start, word_end - word_start)
		var word_hash := word.to_lower().hash()
		var in_caps := word.length() >= 2 and word == word.to_upper() and word != word.to_lower()
		for s in word_syllables.size():
			var syllable := word_syllables[s]
			syllable.text = text.substr(syllable.start_index, syllable.end_index - syllable.start_index)
			syllable.word_hash = word_hash
			syllable.index_in_word = s
			syllable.word_syllable_count = word_syllables.size()
			syllable.word_in_caps = in_caps
			syllable.sentence_index = sentence
			syllable.mood = parsed.moods[syllable.start_index]
		var mark := _sentence_mark(text.substr(word_end, next_start - word_end), next_start >= text.length())
		if not mark.is_empty():
			word_syllables.back().sentence_mark = mark
			sentence += 1
		syllables.append_array(word_syllables)
	return syllables


## The syllables of one word (letters or a digit) starting at visible index [param offset]. Their word fields are filled by
## [method split].
static func _split_word(word: String, offset: int) -> Array[VoiceSyllable]:
	var result: Array[VoiceSyllable] = []
	if DIGIT_SOUNDS.has(word):
		var digit := VoiceSyllable.new()
		digit.start_index = offset
		digit.end_index = offset + 1
		var sounds: Array = DIGIT_SOUNDS[word]
		if not String(sounds[0]).is_empty():
			digit.onset.append(sounds[0])
		digit.vowels = sounds[1]
		result.append(digit)
		return result
	var latin := ""
	for character in word.to_lower():
		if character >= "a" and character <= "z":
			latin += character
		elif ACCENTED.has(character):
			latin += ACCENTED[character]
		elif character == "'" or character == "’":
			latin += "'"
		else:
			latin = ""
			break
	if latin.is_empty():
		# Not the Latin alphabet: one syllable a letter, its vowel picked from the letter, so it's the same every time.
		for i in word.length():
			var letter := VoiceSyllable.new()
			letter.start_index = offset + i
			letter.end_index = offset + i + 1
			letter.vowels = VOWELS[word.unicode_at(i) % VOWELS.length()]
			result.append(letter)
		return result

	# Units: each is a vowel group, a consonant (digraphs as one), or an apostrophe, with where it starts in the word.
	var units: Array[Dictionary] = []
	var i := 0
	while i < latin.length():
		var character := latin[i]
		if character == "'":
			i += 1
			continue
		var is_vowel := VOWELS.contains(character) or (character == "y" and i > 0 and not _vowel_at(latin, i - 1))
		if is_vowel:
			var group_end := i + 1
			while group_end < latin.length() and (VOWELS.contains(latin[group_end])):
				group_end += 1
			units.append({"vowel": true, "letters": latin.substr(i, group_end - i), "at": i})
			i = group_end
			continue
		var pair := latin.substr(i, 2)
		if pair in CONSONANT_DIGRAPHS:
			units.append({"vowel": false, "letters": pair, "at": i})
			i += 2
		else:
			units.append({"vowel": false, "letters": character, "at": i})
			i += 1

	var nuclei: Array[int] = []
	for u in units.size():
		if units[u]["vowel"]:
			nuclei.append(u)
	if nuclei.is_empty():
		var hum := VoiceSyllable.new()
		hum.start_index = offset
		hum.end_index = offset + word.length()
		for unit in units:
			hum.onset.append(unit["letters"])
		result.append(hum)
		return result
	# A final silent e joins the syllable before, except after a consonant and l ("table").
	# (An accented é is sounded, so only a plain e counts.)
	var last: int = nuclei.back()
	if nuclei.size() > 1 and last == units.size() - 1 and units[last]["letters"] == "e" and not units[last - 1]["vowel"] \
			and word.to_lower().ends_with("e"):
		var consonant_le: bool = units[last - 1]["letters"] == "l" and last >= 2 and not units[last - 2]["vowel"]
		if not consonant_le:
			nuclei.pop_back()

	# Where each syllable's units start: the first takes everything before its vowel; after that, a lone consonant between vowels
	# starts the next syllable, and of a cluster all but the first do (but a consonant then l before a final "le" both go on).
	var starts: Array[int] = [0]
	for n in range(1, nuclei.size()):
		var previous_vowel := nuclei[n - 1]
		var cluster := nuclei[n] - previous_vowel - 1
		var split_at := previous_vowel + 1
		if cluster >= 2:
			split_at += 1
			var final_le: bool = n == nuclei.size() - 1 and units[nuclei[n]]["letters"] == "e" and nuclei[n] == units.size() - 1 \
				and units[nuclei[n] - 1]["letters"] == "l"
			if final_le:
				split_at = nuclei[n] - 2
		starts.append(split_at)
	for s in starts.size():
		var first_unit := starts[s]
		var end_unit := starts[s + 1] if s + 1 < starts.size() else units.size()
		var syllable := VoiceSyllable.new()
		var vowel_unit := nuclei[s]
		for u in range(first_unit, end_unit):
			if u < vowel_unit:
				syllable.onset.append(units[u]["letters"])
			elif u == vowel_unit:
				syllable.vowels = units[u]["letters"]
			elif units[u]["vowel"]:
				# A silent e merged into this syllable: spelled, not sounded.
				continue
			else:
				syllable.coda.append(units[u]["letters"])
		syllable.start_index = offset + (0 if s == 0 else int(units[first_unit]["at"]))
		syllable.end_index = offset + (int(units[end_unit]["at"]) if end_unit < units.size() else word.length())
		result.append(syllable)
	return result


static func _vowel_at(latin: String, i: int) -> bool:
	return VOWELS.contains(latin[i])


## The mark ending a sentence in [param gap] (the text between two words), or empty if no sentence ends there. A mark needs a space
## after it, or the line's end, so "3.5" doesn't end one.
static func _sentence_mark(gap: String, at_line_end: bool) -> String:
	var mark_end := -1
	for i in gap.length():
		if SENTENCE_MARKS.contains(gap[i]):
			mark_end = i
	if mark_end < 0:
		return "." if at_line_end else ""
	var after := gap.substr(mark_end + 1)
	var followed_by_space := after.contains(" ") or after.contains("\n") or after.contains("\t")
	if not (followed_by_space or at_line_end):
		return ""
	if gap.contains("?"):
		return "?"
	if gap.contains("!"):
		return "!"
	return "."
