class_name MLPPolicy
extends RefCounted
## Runs an exported Stable-Baselines3 policy network in GDScript, so a trained
## agent plays without Python or ONNX.

var layers: Array[Dictionary] = []


## Loads a policy that `metal-water` exported as JSON.
static func load_json(path: String) -> MLPPolicy:
	var file := FileAccess.open(path, FileAccess.READ)
	assert(file != null, "MLPPolicy: file not found: %s" % path)
	var data: Variant = JSON.parse_string(file.get_as_text())
	assert(data is Dictionary and data.has("layers"), "MLPPolicy: malformed policy json: %s" % path)
	return from_layers(data["layers"])


## A policy from parsed layers: [{"w": [[...]], "b": [...], "act": "tanh|relu|linear"}].
static func from_layers(raw_layers: Array) -> MLPPolicy:
	var policy := MLPPolicy.new()
	for layer: Dictionary in raw_layers:
		var rows: Array[PackedFloat64Array] = []
		for row: Array in layer["w"]:
			rows.append(PackedFloat64Array(row))
		policy.layers.append({
			"w": rows, "b": PackedFloat64Array(layer["b"]), "act": layer.get("act", "linear"),
		})
	return policy


## The action for `observation`, each value clipped to [-1, 1] as SB3 does.
func forward(observation: Array) -> Array:
	var v := PackedFloat64Array(observation)
	assert(v.size() == layers[0]["w"][0].size(), "MLPPolicy: observation size %d does not match the policy" % v.size())
	for layer in layers:
		v = _dense(v, layer["w"], layer["b"], layer["act"])
	var action: Array = []
	for x in v:
		action.append(clampf(x, -1.0, 1.0))
	return action


func _dense(x: PackedFloat64Array, w: Array[PackedFloat64Array], b: PackedFloat64Array, act: String) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(b.size())
	for j in b.size():
		var s: float = b[j]
		var row := w[j]
		for i in x.size():
			s += x[i] * row[i]
		out[j] = _activate(s, act)
	return out


static func _activate(s: float, act: String) -> float:
	match act:
		"tanh":
			return tanh(s)
		"relu":
			return maxf(0.0, s)
		_:
			return s
