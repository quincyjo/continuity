---@class Subscribable<T> : Emitter<T> A stateful resource which emits events
---when its state changes.
---@field state T
---@field map   fun<S>(self, map: fun(state: T): S): Subscribable<S>

---@class SubscribableInternal<T> : Subscribable<T>, EmitterInternal<T>

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@class SubscribableClass : CombinableClass<SubscribableInternal<any>>
---@field new fun<T>(inst?: { state?: T }): SubscribableInternal<T>
---@overload fun<T>(inst?: { state?: T }): SubscribableInternal<T>
local Subscribable = class.new("Subscribable"):extends(Emitter)({
	methods = {
		emit = function(self, state)
			self.state = state
			---@diagnostic disable-next-line: invisible
			return Emitter._methods.emit(self, state)
		end,
		map = function(self, f)
			---@diagnostic disable-next-line: invisible
			local mapped = Emitter._methods.map(self, f)
			if self.state ~= nil then
				mapped:emit(f(self.state))
			end
			return mapped
		end,
	},
})

return Subscribable
