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

	scope(origin.additions:weak_subscribe(function(_, item)
		binding.on_addition(item)
	end))
	scope(origin.updates:weak_subscribe(function(_, item)
		binding.on_update(item)
	end))
	scope(origin.removals:weak_subscribe(binding.on_removal))

	transformation._scope = scope

	return transformation
end

return setmetatable(ObservableTransformation, {
	__call = function(self, ...)
		return self.new(...)
	end,
})
