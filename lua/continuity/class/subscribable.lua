---@class Subscribable<T> : Emitter<T> A stateful resource which emits events
---when its state changes.
---@field state T
---@field map   fun<S>(self, map: fun(state: T): S): Subscribable<S>

---@class SubscribableInternal<T> : Subscribable<T>, EmitterInternal<T>

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@class SubscribableClass : CombinableClass<SubscribableInternal<any>>
---@field new fun<T>(inst: { state: T }): SubscribableInternal<T>
---@overload fun<T>(inst: { state: T }): SubscribableInternal<T>
local Subscribable = class.new("Subscribable"):extends(Emitter)(function(super)
	return {
		methods = {
			emit = function(self, state)
				self.state = state
				super(Emitter).emit(self, state)
			end,
			map = function(self, f)
				local mapped = super(Emitter).map(self, f)
				mapped.state = f(self.state)
				return mapped
			end,
		},
	}
end)

return Subscribable
