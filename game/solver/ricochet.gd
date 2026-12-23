# same as ricochet_probability in ml/armoursim/full_calibre.py
extends RefCounted

# angles are where the ricochet chance is 0%, 50% and 100%
# note: the defaults are War Thunder's values, so this is game data and not test data
static func ricochet_probability(obliquity, a0 = 48.0, a50 = 63.0, a100 = 71.0):
	if obliquity <= a0:
		return 0.0
	if obliquity >= a100:
		return 1.0
	if obliquity <= a50:
		return 0.5 * (obliquity - a0) / (a50 - a0)
	return 0.5 + 0.5 * (obliquity - a50) / (a100 - a50)
