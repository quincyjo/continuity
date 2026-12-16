local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local Wrapped = class.union("FlatmapWrapper", Subscribable, Removable)

local Flatmap = {}

---@generic K, V, K2, V2
---@param observable Observable<K, V>
---@param mapper fun(observed: V): V2[]
---@return Observable<K2, V2>
function Flatmap.new(observable, mapper)
	local self = Observable({})
	-- Upstream key -> set of output keys (each output's `id`, until M2).
	---@type table<any, table<any, true>?>
	local keys_map = {}
	---@type table<any, true|nil?>
	local owned = {}

	local function wrap(item)
		if not class.instance_of(item, Removable) then
			local wrapped = Wrapped(item)
			owned[wrapped] = true
			return wrapped
		end
		return item
	end

	local function insert(output)
		output = wrap(output)
		Transformation.insert(self, output.id, output)
	end

	local function drop(output_key)
		local removed = self:remove(output_key)
		if removed and owned[removed] then
			owned[removed] = nil
			class.teardown(removed)
		end
	end

	local function on_addition(key, observed)
		local keys = {}
		for _, output in ipairs(mapper(observed)) do
			insert(output)
			keys[output.id] = true
		end
		keys_map[key] = keys
	end

	local function on_update(key, observed)
		local old_keys = keys_map[key] or {}
		local new_keys = {}
		for _, output in ipairs(mapper(observed)) do
			new_keys[output.id] = true
			if old_keys[output.id] then
				local current = self:get(output.id)
				-- A mapper that passes an upstream item through returns the item that already emitted.
				if current ~= nil and output ~= current then
					current:emit(output.state)
				end
				Transformation.notify_update(self, output.id, current)
			else
				insert(output)
			end
		end

		for output_key in pairs(old_keys) do
			if not new_keys[output_key] then
				drop(output_key)
			end
		end

		keys_map[key] = new_keys
	end

	local function on_removal(key)
		for output_key in pairs(keys_map[key] or {}) do
			drop(output_key)
		end
		keys_map[key] = nil
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Flatmap
