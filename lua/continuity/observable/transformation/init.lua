local Scope = require("continuity.util.scope")

local ObservableTransformation = {}

---@generic T, S
---@param origin Observable<T>
---@param transformation Observable<S>
---@param binding { on_addition: fun(observed: T), on_update: fun(observed: T), on_removal: fun(id: string) }
---@return Observable<S>
function ObservableTransformation.new(origin, transformation, binding)
	for _, observed in pairs(origin:all()) do
		binding.on_addition(observed)
	end

	local scope = Scope()

	scope(origin.additions:weak_subscribe(function(event)
		binding.on_addition(event.value)
	end))
	scope(origin.updates:weak_subscribe(function(event)
		binding.on_update(event.value)
	end))
	scope(origin.removals:weak_subscribe(function(event)
		binding.on_removal(event.id)
	end))

	-- Anchors the weak subscriptions to the transformation's lifetime.
	---@diagnostic disable-next-line: inject-field
	transformation._scope = scope

	return transformation
end

return setmetatable(ObservableTransformation, {
	__call = function(self, ...)
		return self.new(...)
	end,
})
