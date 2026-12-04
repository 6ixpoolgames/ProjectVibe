# Written by Claude (claude-fable-5-2), 2026-12-04. History: face/CHANGELOG.md.
## Checks the face system's rules without drawing anything: a face set's lookups, which expression wins, blinks worked out from
## the tick alone, and the talking mouth. Uses a small set made here, so it needs no art.
extends SelfTest


func _ready() -> void:
	var face_set := FaceSet.new()
	face_set.eye_shapes = ["open", "half", "closed", "happy_closed"]
	face_set.brow_shapes = ["neutral", "raised"]
	face_set.mouth_shapes = ["closed", "smile", "small_o", "shout"]
	face_set.shut_eye_shapes = ["closed", "happy_closed"]
	face_set.expressions = {
		&"neutral": {&"eye_l": &"open", &"eye_r": &"open", &"brow_l": &"neutral", &"brow_r": &"neutral", &"mouth": &"closed"},
		&"smile": {&"eye_l": &"happy_closed", &"eye_r": &"happy_closed", &"brow_l": &"raised", &"brow_r": &"raised", &"mouth": &"smile"},
		&"wink": {&"eye_l": &"closed", &"eye_r": &"open", &"brow_l": &"neutral", &"brow_r": &"raised", &"mouth": &"smile"},
		&"bare": {&"mouth": &"shout"},
	}
	_check_equal(face_set.eye_index(&"closed"), 2, "a shape's place in its list is its layer")
	_check_equal(face_set.mouth_index(&"missing"), 0, "a shape the set hasn't got shows the first shape")
	_check_equal(face_set.get_expression(&"missing"), face_set.get_expression(&"neutral"), "an expression the set hasn't got shows neutral")
	_check(face_set.is_shut(&"happy_closed") and not face_set.is_shut(&"half"), "the set knows which eye shapes are shut")

	var face := FaceAnimator.new()
	face.face_set = face_set
	face.blinks = false
	add_child(face)
	var now := TickDriver.tick

	# Mood, then a reaction over it for a time.
	_check_equal(face.shapes_at(now)[&"mouth"], &"closed", "the mood shows when nothing else does")
	face.mood = &"bare"
	var bare := face.shapes_at(now)
	_check(bare[&"mouth"] == &"shout" and bare[&"eye_l"] == &"open" and bare[&"brow_r"] == &"neutral",
		"an expression that names only some parts gets the first shape for the rest")
	face.mood = &"neutral"
	face.play_expression(&"smile", 30)
	var ends_at := now + TickDriver.ticks_at_rate(30)
	_check_equal(face.shapes_at(now)[&"mouth"], &"smile", "a reaction shows over the mood")
	_check_equal(face.shapes_at(ends_at - 1)[&"mouth"], &"smile", "the reaction holds until its last tick")
	_check_equal(face.shapes_at(ends_at)[&"mouth"], &"closed", "the mood is back at the tick the reaction ends")
	face.play_expression(&"smile", 30)
	face.clear_expression()
	_check_equal(face.shapes_at(now)[&"mouth"], &"closed", "a cleared reaction stops at once")

	# Blinks: one in every stretch, the same for the same tick, different between seeds.
	face.blinks = true
	face.blink_seed = 7
	var stretch := TickDriver.ticks_at_rate(face.blink_every_ticks)
	var step := TickDriver.ticks_at_rate(face.blink_step_ticks)
	var whole := true
	var starts: Array[int] = []
	var wanted_blink: Array[StringName] = [&"half", &"closed", &"half"]
	for number in 6:
		var shut_ticks := 0
		var first := -1
		for tick in range(number * stretch, (number + 1) * stretch):
			if face.blink_shape_at(tick) != &"":
				shut_ticks += 1
				if first < 0:
					first = tick
		var order: Array[StringName] = []
		for i in face_set.blink_shapes.size():
			order.append(face.blink_shape_at(first + i * step))
		starts.append(first - number * stretch)
		if shut_ticks != step * face_set.blink_shapes.size() or order != wanted_blink:
			whole = false
	_check(whole, "every stretch holds one whole blink: half, closed, half")
	_check(starts.min() != starts.max(), "blinks fall at different places in their stretches (%s)" % str(starts))
	var again := true
	for tick in range(0, stretch * 3):
		if face.blink_shape_at(tick) != face.blink_shape_at(tick):
			again = false
	_check(again, "the same tick always gives the same blink")
	var other := FaceAnimator.new()
	other.face_set = face_set
	other.blink_seed = 8
	add_child(other)
	var differs := false
	for tick in range(0, stretch * 6):
		if face.blink_shape_at(tick) != other.blink_shape_at(tick):
			differs = true
	_check(differs, "two faces with different seeds don't blink together")

	# A blink changes open eyes only, and nothing but the eyes.
	var blink_tick := -1
	for tick in range(0, stretch):
		if face.blink_shape_at(tick) == &"closed":
			blink_tick = tick
			break
	face.mood = &"wink"
	var winking := face.shapes_at(blink_tick)
	_check(winking[&"eye_l"] == &"closed" and winking[&"eye_r"] == &"closed", "a blink shuts the open eye")
	_check(winking[&"mouth"] == &"smile" and winking[&"brow_r"] == &"raised", "a blink leaves the mouth and brows alone")
	face.mood = &"smile"
	_check_equal(face.shapes_at(blink_tick)[&"eye_l"], &"happy_closed", "a blink leaves a shut eye as it is")
	face.blinks = false
	_check_equal(face.blink_shape_at(blink_tick), &"", "no blinks when blinking is off")

	# Talking: the mouth alone cycles through the talking shapes.
	face.mood = &"smile"
	face.talking = true
	var talk_step := TickDriver.ticks_at_rate(face.talk_step_ticks)
	var spoken: Array[StringName] = []
	for i in face_set.talk_shapes.size() + 1:
		spoken.append(face.shapes_at(i * talk_step)[&"mouth"])
	var wanted_talk: Array[StringName] = [&"closed", &"small_o", &"shout", &"small_o", &"closed"]
	_check_equal(spoken, wanted_talk, "talking steps the mouth through the talking shapes and round again")
	_check_equal(face.shapes_at(0)[&"eye_l"], &"happy_closed", "talking leaves the eyes to the expression")
	face.talking = false
	_check_equal(face.shapes_at(talk_step)[&"mouth"], &"smile", "the expression's mouth is back when talking stops")

	# Squash and stretch: the jaw and brows follow the shapes, easing to each change and settling on it.
	face.mood = &"neutral"
	face_set.jaw_by_mouth = {&"shout": 1.0, &"smile": -0.5}
	face_set.brow_by_shape = {&"raised": 1.0, &"happy_closed": -1.0}
	var settle := TickDriver.ticks_at_rate(face.stretch_settle_ticks)
	_check_equal(face.stretch_at(now), Vector3.ZERO, "a face whose shapes name no stretch stays at rest")
	face.mood = &"wink"
	_check_equal(face.stretch_targets_at(now), Vector3(-0.5, 0.0, 1.0), "the jaw follows the mouth's shape and each brow its own")
	face.mood = &"bare"
	_check_equal(face.stretch_targets_at(now).x, 1.0, "an open mouth opens the jaw")
	face_set.brow_shapes = ["none"]
	face_set.expressions[&"grin"] = {&"eye_l": &"happy_closed", &"eye_r": &"happy_closed", &"mouth": &"smile"}
	face.mood = &"grin"
	_check_equal(face.stretch_targets_at(now).y, -1.0, "a brow with no amount of its own takes its eye shape's")
	face.mood = &"neutral"
	face.play_expression(&"bare", 600)
	var reaction_ends := now + TickDriver.ticks_at_rate(600)
	_check_equal(face.stretch_at(reaction_ends - 1).x, 1.0, "a change that is older than the settling time has settled")
	_check_equal(face.stretch_at(reaction_ends + settle).x, 0.0, "the jaw is back at rest once the change away has settled")
	var first := face.stretch_at(reaction_ends).x
	var highest := 1.0
	var lowest := 0.0
	for ago in settle:
		highest = maxf(highest, face.stretch_at(reaction_ends + ago).x)
		lowest = minf(lowest, face.stretch_at(reaction_ends + ago).x)
	_check(first < 1.0 and first > 0.0, "a change starts part of the way there (%.2f)" % first)
	_check(lowest < 0.0 and highest <= 1.0, "it overshoots the new place before settling (%.2f)" % lowest)
	_check_equal(face.stretch_at(reaction_ends + 3), face.stretch_at(reaction_ends + 3), "the same tick always gives the same stretch")
	face.clear_expression()

	_finish()
