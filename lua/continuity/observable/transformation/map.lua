local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local Wrapped = class.union("MapWrapper", Subscribable, Removable)

local Map = {}

---@generic T, S
---@param observable Observable<T>
---@param mapper fun(observed: T): S
---@return Observable<S>
function Map.new(observable, mapper)
	local self = Observable({})
	---@type table<string, string>
	local id_map = {}

	local function wrap(item)
		if not item.removal then
			return Wrapped(item)
		end
		return item
	end

	local function on_addition(observed)
		local output = wrap(mapper(observed))
		self:add(output)
		id_map[observed.id] = output.id
	end

	local function on_update(observed)
		local new = mapper(observed)
		local old_id = id_map[observed.id]
		if new.id == old_id then
			self:update(old_id, new.state)
		else
			self:remove(old_id)
			self:add(wrap(new))
			id_map[observed.id] = new.id
		end
	end

	local function on_removal(id)
		self:remove(id_map[id])
		id_map[id] = nil
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Map
