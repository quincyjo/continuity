local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")

local Filter = {}

---@generic K, V
---@param observable Observable<K, V>
---@param predicate fun(key: K, value: V): boolean
---@return Observable<K, V>
function Filter.new(observable, predicate)
	local self = Observable({})

	local function on_addition(key, observed)
		if predicate(key, observed) then
			Transformation.insert(self, key, observed)
		end
	end

	local function on_update(key, observed)
		local was_passing = self.items[key] ~= nil
		local is_passing = predicate(key, observed)
		if was_passing and is_passing then
			Transformation.notify_update(self, key, observed)
		elseif was_passing and not is_passing then
			self:remove(key)
		elseif not was_passing and is_passing then
			Transformation.insert(self, key, observed)
		end
	end

	local function on_removal(key)
		self:remove(key)
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return Filter
