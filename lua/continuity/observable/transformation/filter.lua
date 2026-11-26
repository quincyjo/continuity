local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")

local Filter = {}

---@generic T
---@param observable Observable<T>
---@param predicate fun(observed: T): boolean
---@return Observable<T>
function Filter.new(observable, predicate)
	local self = Observable({})

	local function on_added(observed)
		if predicate(observed) then
			self:add(observed)
		end
	end

	local function on_updated(observed)
		local was_passing = self.items[observed.id] ~= nil
		local is_passing = predicate(observed)
		if was_passing and is_passing then
			---@diagnostic disable-next-line: undefined-field
			self.updates:emit(observed.id, observed)
		elseif was_passing and not is_passing then
			self.items[observed.id] = nil
			---@diagnostic disable-next-line: undefined-field
			self.removals:emit(observed.id)
		elseif not was_passing and is_passing then
			self:add(observed)
		end
	end

	local function on_removed(id)
		if self.items[id] then
			self.items[id] = nil
			---@diagnostic disable-next-line: undefined-field
			self.removals:emit(id)
		end
	end

	return Transformation.new(observable, self, {
		on_added = on_added,
		on_updated = on_updated,
		on_removed = on_removed,
	})
end

return Filter
