extends "res://tests/unit/test_case.gd"

# the numbers of the training room, and its map. run_training.gd plays in it.


func test_the_meter_does_not_care_how_often_a_weapon_fires() -> void:
	for pause: float in [0.05, 0.1, 0.5, 1.0]:
		var meter: DamageMeter = DamageMeter.new()
		var now: float = 100.0
		while now < 108.0:
			meter.add(roundi(200.0 * pause), now)
			now += pause
		near(meter.per_second(), 200.0, "200 a second, one hit every %.2f s" % pause, 4.0)


func test_the_pellets_of_one_blast_are_one_hit() -> void:
	var whole: DamageMeter = DamageMeter.new()
	var split: DamageMeter = DamageMeter.new()
	for shot: int in 6:
		whole.add(80, 10.0 + shot * 0.8)
		for pellet: int in 8:
			split.add(10, 10.0 + shot * 0.8)
	near(split.per_second(), whole.per_second(), "eight times ten is eighty")
	eq(split.total, 480, "in all")


func test_the_last_second_is_one_second_long() -> void:
	var meter: DamageMeter = DamageMeter.new()
	meter.add(10, 5.0)
	meter.add(20, 5.5)
	eq(meter.last_second(5.9), 30, "both in it")
	eq(meter.last_second(6.0), 20, "the first is a second old")
	eq(meter.last_second(6.5), 0, "and so is the other")
	eq(meter.best_second, 30, "the best one is remembered")


func test_a_pause_ends_the_bout() -> void:
	var meter: DamageMeter = DamageMeter.new()
	meter.add(500, 1.0)
	meter.last_second(1.0 + DamageMeter.QUIET)
	eq(meter.total, 500, "its numbers stay up")
	meter.add(7, 1.1 + DamageMeter.QUIET)
	eq(meter.total, 7, "until the next hit")
	eq(meter.best_second, 7, "which begins a new one")


func test_every_husk_has_a_place_on_the_range() -> void:
	var places: Array[Vector3] = []
	for kind: int in Dummy.KINDS.size():
		for i: int in Training.MOST_OF_A_KIND:
			var place: Vector3 = TrainingGround.place_for(kind, i)
			check(absf(place.x) < TrainingGround.HALF.x - 1.0 and absf(place.z) < TrainingGround.HALF.y - 1.0, "%s is inside the walls" % place)
			check(places.all(func(p: Vector3) -> bool: return p.distance_to(place) > 1.0), "%s is free" % place)
			places.append(place)


func test_big_numbers_come_in_threes() -> void:
	eq(UiKit.format_number(0), "0")
	eq(UiKit.format_number(999), "999")
	eq(UiKit.format_number(1000), "1\u00a0000")
	eq(UiKit.format_number(1234567), "1\u00a0234\u00a0567")
	eq(UiKit.format_number(-12345), "-12\u00a0345")
