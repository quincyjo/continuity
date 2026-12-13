local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")

local Filter = {}

---@generic T
---@param observable Observable<T>
---@param predicate fun(observed: T): boolean
---@return Observable<T>
function Filter.new(observable, predicate)
	local self = Observable({})

	local function on_addition(observed)
		if predicate(observed) then
			self:add(observed)
		end
	end

	local function on_update(observed)
		local was_passing = self.items[observed.id] ~= nil
		local is_passing = predicate(observed)
		if was_passing and is_passing then
			self.updates:emit({ id = observed.id, value = observed })
		elseif was_passing and not is_passing then
			self.items[observed.id] = nil
			self.removals:emit({ id = observed.id, value = nil })
		elseif not was_passing and is_passing then
			self:add(observed)
		end
	end

	local function on_removal(id)
		if self.items[id] then
			self.items[id] = nil
			self.removals:emit({ id = id, value = nil })
		end
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Filter
