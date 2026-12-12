---@class Controllable<T> Mixin that exposes an emitter for actions taken on the instance via `actions`.
---@field actions         Emitter<T>
---@field on_control      fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.actions:subscribe`.
---@field weak_on_control fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun() Deprecated; use `self.actions:weak_subscribe`.

---@class ControllableInternal<T> : Controllable<T>
---@field actions       EmitterInternal<T>
---@field control_event fun(self, state: T) Deprecated; use `self.actions:emit`.

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@class ControllableClass : CombinableClass<ControllableInternal<any>>
---@field new fun<T>(inst?: table): ControllableInternal<T>
---@overload fun<T>(inst?: table): ControllableInternal<T>
local Controllable = class.new("Controllable")({
	init = function(inst)
		inst.actions = Emitter()
	end,
	teardown = function(inst)
		class.teardown(inst.actions)
	end,
	methods = {
		on_control = function(self, cb, opts)
			return self.actions:subscribe(cb, opts)
		end,
		weak_on_control = function(self, cb, opts)
			return self.actions:weak_subscribe(cb, opts)
		end,
		control_event = function(self, state)
			self.actions:emit(state)
		end,
	},
})

return Controllable
