class_name GSNpcAiHeatmap
extends RefCounted

## Where players go on a map, learned by watching them, and kept between rounds: a grid of cells with a weight per channel ([constant TRAFFIC], [constant DEATHS], or a game's own) that decays with a half-life, so it pictures recent play.
## Knowing where players GO lets a monster patrol the corridors they use and wait where they come through, not meet a wall. [method to_dictionary] and [method from_dictionary] keep it across restarts.

# No log channel: written by a game's tick and read by brains; the game logs persistence.

const TRAFFIC := &"traffic"
const DEATHS := &"deaths"

const META := &"gs_npc_ai_heatmap"

## Metres per cell. Three is about a corridor's width: fine enough that the left and the
## right corridor are different cells, coarse enough that a map is a few hundred of them.
var cell_size: float = 3.0

## Seconds for a cell's weight to halve with nothing added. Ten minutes is a few rounds:
## a map's habits outlast one round's oddities, and a new habit shows within a match.
var half_life: float = 600.0

## Cells kept per channel. The coldest go first when it is full. A map is a few hundred
## cells and a walked-on one a few dozen; this is a bound against a game that records
## something that is not on a floor.
var capacity: int = 4096

## The cells, in gs-sim's [code]GSSimNpcHeat[/code]; without GameSpice Sim nothing is learned.
var _heat: Variant = ClassDB.instantiate(&"GSSimNpcHeat") if ClassDB.class_exists(&"GSSimNpcHeat") else null


## Adds [param weight] at [param position] in [param channel], at [param now].
func record(channel: StringName, position: Vector3, now: float, weight: float = 1.0) -> void:
	if _heat != null:
		_heat.record(channel, position, now, weight, cell_size, half_life, capacity)


## [method record] for every point of [param positions], in one native call. A subclass that changes how a point is recorded overrides this too.
# native-twin: GSSimNpcAiHeat.record_all
func record_all(channel: StringName, positions: PackedVector3Array, now: float, weight: float = 1.0) -> void:
	if _heat != null:
		_heat.record_all(channel, positions, now, weight, cell_size, half_life, capacity)


## The weight of [param channel] at [param position], decayed to [param now].
# hot-script: hook for scripts; the stock game does not ask it a tick. Per-tick work here: WRITE IT IN RUST.
func value_at(channel: StringName, position: Vector3, now: float) -> float:
	return 0.0 if _heat == null else _heat.value_at(channel, position, now, cell_size, half_life)


## The centres of the [param count] hottest cells of [param channel] within [param radius]
## of [param near], hottest first. Only cells at or above [param minimum].
# hot-script: hook the native NPC tick does this itself; the script is for a game that overrides or calls it. Per-tick work here: WRITE IT IN RUST.
func hottest(
	channel: StringName,
	near: Vector3,
	radius: float,
	now: float,
	count: int = 4,
	minimum: float = 0.5
) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if _heat != null:
		out.assign(_heat.hottest(channel, near, now, count, PackedFloat64Array([cell_size, half_life, radius, minimum])))
	return out


## The heaviest direction of travel through [param position]'s neighbourhood: the sum of
## the directions to the hotter neighbouring cells. What an ambusher faces — the way the
## traffic comes from. Zero where there is no gradient.
func flow_at(channel: StringName, position: Vector3, now: float) -> Vector3:
	return Vector3.ZERO if _heat == null else _heat.flow_at(channel, position, now, cell_size, half_life)


func cell_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / cell_size), floori(position.z / cell_size))


## The centre of [param cell], on the floor (y 0) — a game snaps it to its navigation.
func centre_of(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) + 0.5) * cell_size, 0.0, (float(cell.y) + 0.5) * cell_size)


func cell_count(channel: StringName) -> int:
	return 0 if _heat == null else _heat.cell_count(channel)


func clear() -> void:
	if _heat != null:
		_heat.clear()



## A document of every channel, decayed to [param now] and stamped at zero, so a map loaded
## on a server whose clock started again carries the weights rather than the timestamps.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func to_dictionary(now: float) -> Dictionary:
	var channels := {}

	for channel: StringName in ([] if _heat == null else _heat.channel_names()):
		var flat: PackedFloat64Array = _heat.rows(channel, now, cell_size, half_life)
		var rows: Array = []
		for i in range(0, flat.size(), 3):
			rows.append([int(flat[i]), int(flat[i + 1]), flat[i + 2]])
		channels[String(channel)] = rows

	return {"version": 1, "cell_size": cell_size, "half_life": half_life, "channels": channels}


## Reads [method to_dictionary]'s document, stamping every cell at [param now].
## A different cell size is refused, not reinterpreted: three-metre cells read as two-metre put every hot corridor in the wrong place.
static func from_dictionary(data: Dictionary, now: float = 0.0) -> GSResult:
	var out := GSNpcAiHeatmap.new()
	out.cell_size = float(data.get("cell_size", out.cell_size))
	out.half_life = float(data.get("half_life", out.half_life))

	if out.cell_size <= 0.0:
		return GSResult.fail(GSError.CODE_INVALID, "A heat map needs a positive cell size.")

	var channels: Variant = data.get("channels", {})

	if not (channels is Dictionary):
		return GSResult.fail(GSError.CODE_INVALID, "A heat map's channels must be a dictionary.")

	for channel in (channels as Dictionary).keys():
		var rows: Variant = channels[channel]

		if not (rows is Array):
			continue

		var flat := PackedFloat64Array()

		for row in rows:
			if row is Array and (row as Array).size() >= 3:
				flat.append_array(PackedFloat64Array([float(row[0]), float(row[1]), float(row[2])]))

		if out._heat != null:
			out._heat.load(StringName(channel), flat, now)

	return GSResult.success(out)


## Writes this to [param path] as JSON. For a game keeping a map's heat across restarts.
# hot-script: rules runs on an event: attach, save and export on map load or save. Per-tick work here: WRITE IT IN RUST.
func save(path: String, now: float) -> GSResult:
	var file := FileAccess.open(path, FileAccess.WRITE)

	if file == null:
		return GSResult.fail(
			GSError.CODE_IO, "Could not write the heat map.", error_string(FileAccess.get_open_error())
		)

	file.store_string(JSON.stringify(to_dictionary(now)))
	file.close()
	GSWeb.sync_filesystem()
	return GSResult.success(path)


## Reads a heat map written by [method save]. A missing file is not an error: it is a map
## nobody has played yet, and the result is an empty heat map.
static func load_from(path: String, now: float = 0.0) -> GSResult:
	if not FileAccess.file_exists(path):
		return GSResult.success(GSNpcAiHeatmap.new())

	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)

	if not (parsed is Dictionary):
		return GSResult.fail(GSError.CODE_PARSE, "The heat map file is not a JSON object.", path)

	return from_dictionary(parsed, now)


# hot-script: rules runs on an event: attach, save and export on map load or save. Per-tick work here: WRITE IT IN RUST.
func attach(director: Node) -> void:
	if director != null:
		director.set_meta(META, self)


# hot-script: rules set up once per brain. Per-tick work here: WRITE IT IN RUST.
static func of(director: Object) -> GSNpcAiHeatmap:
	if director == null or not director.has_meta(META):
		return null

	return director.get_meta(META) as GSNpcAiHeatmap


func describe() -> Dictionary:
	var out := {"cell": cell_size, "half_life": half_life}

	for channel: StringName in ([] if _heat == null else _heat.channel_names()):
		out[String(channel)] = _heat.cell_count(channel)

	return out
