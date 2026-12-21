class_name SimTime
extends RefCounted
## Day/month progression. Months tick every 30 days.

static func advance_days(c: SimCampaign, days: int) -> void:
	for i: int in days:
		if c.is_over():
			return
		c.s["day"] = c.day() + 1
		c.emit("day_passed", [c.day()])
		_daily(c)
		if c.day() % SimCampaign.DAYS_PER_MONTH == 0:
			tick_month(c)
			c.emit("month_passed", [c.month()])

static func _daily(c: SimCampaign) -> void:
	# A battle that never reported back (scene missing, crash) is dropped after a while.
	var pb: Dictionary = c.s["pending_battle"]
	if not pb.is_empty() and c.day() - int(pb.get("day", 0)) > 10:
		c.s["pending_battle"] = {}
	SimRoads.daily(c)
	SimArmies.daily(c)
	SimDocket.daily(c)

static func tick_month(c: SimCampaign) -> void:
	var stats: Dictionary = c.s["stats"]
	stats["months"] = int(stats.get("months", 0)) + 1
	SimEconomy.tick_month(c)
	SimCourt.tick_month(c)
	if c.is_over():
		return
	SimRealm.tick_month(c)
	SimIntel.tick_month(c)
	SimLand.tick_month(c)
	SimRoads.tick_month(c)
	SimArmies.tick_month(c)
	SimDocket.tick_month(c)
	SimEpithets.tick_month(c)
	if c.is_over():
		return
	_crisis(c)
	var m: int = int(stats["months"])
	if m == 1:
		c.hint("province_loyalty")
	elif m == 2:
		c.hint("council")
	elif m == 3:
		c.hint("edicts")
	c.emit("resources_changed")
	c.emit("factions_changed")

static func _crisis(c: SimCampaign) -> void:
	var cr: Dictionary = c.s["crisis"]
	if cr.is_empty() or not bool(cr.get("active", false)):
		return
	if c.day() >= int(cr.get("ends_day", 0)):
		cr["active"] = false
		var cd: Dictionary = c.defs.ref("crises", String(cr["id"]))
		if String(cr["id"]) == "bandit_lord":
			var p: Dictionary = c.prov("greywood")
			if bool(p.get("bandits", false)):
				# He is still out there, but the merchants have learned other roads.
				p["bandits"] = false
		c.notify("%s has passed." % String(cd.get("name", "The crisis")), "good")
