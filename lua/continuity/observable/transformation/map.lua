local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local Wrapped = class.union("MapWrapper", Subscribable, Removable)

local Map = {}

---@generic K, V, K2, V2
---@param observable Observable<K, V>
---@param mapper fun(observed: V): V2
---@return Observable<K2, V2>
function Map.new(observable, mapper)
	local self = Observable({})
	-- Upstream key -> output key (the output's `id`, until M2).
	---@type table<any, any>
	local key_map = {}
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

	local function insert(key, output)
		output = wrap(output)
		Transformation.insert(self, output.id, output)
		key_map[key] = output.id
	end

	local function drop(output_key)
		local removed = self:remove(output_key)
		if removed and owned[removed] then
			owned[removed] = nil
			class.teardown(removed)
		end
	end

	local function on_addition(key, observed)
		insert(key, mapper(observed))
	end

	local function on_update(key, observed)
		local new = mapper(observed)
		local old_key = key_map[key]
		if new.id == old_key then
			local current = self:get(old_key)
			-- A mapper that passes an upstream item through returns the item that already emitted.
			if current ~= nil and new ~= current then
				current:emit(new.state)
			end
			Transformation.notify_update(self, old_key, current)
		else
			drop(old_key)
			insert(key, new)
		end
	end

	local function on_removal(key)
		drop(key_map[key])
		key_map[key] = nil
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Map
