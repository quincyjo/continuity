---@class Emitter<T>     A generic stream of events that can be subscribed to.
---@field subscribe      fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field weak_subscribe fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field map            fun<S>(self, map: fun(state: T): S): Emitter<S>

---@class EmitterInternal<T> : Emitter<T>
---@field emit  fun(self, ...: T)
---@field flush fun(self, cb?: fun()) Wait for any in-flight debounced subscription
---to resolve naturally, then tears itself down and calls `cb` if one was given or
---does so immediately if nothing is pending.

local class = require("continuity.class")
local Subscriptions = require("continuity.util.subscriptions")

---@class EmitterClass : CombinableClass<EmitterInternal<any>>
---@field new fun<T>(inst?: table): EmitterInternal<T>
---@overload fun<T>(inst?: table): EmitterInternal<T>
local Emitter

Emitter = class.new("Emitter")({
	init = function(inst)
		inst._subs = Subscriptions()
	end,
	teardown = function(inst)
		Subscriptions.teardown(inst._subs)
	end,
	methods = {
		subscribe = function(self, cb, opts)
			return self._subs:add(cb, opts)
		end,
		weak_subscribe = function(self, cb, opts)
			return self._subs:weak_add(cb, opts)
		end,
		emit = function(self, ...)
			self._subs:fire(...)
		end,
		flush = function(self, cb)
			self._subs:flush(cb)
		end,
		map = function(self, f)
			local mapped = (class.of(self) or Emitter).new({})
			mapped._binding = self:weak_subscribe(function(event)
				mapped:emit(f(event))
			end)
			return mapped
		end,
	},
})

---@cast Emitter EmitterClass
return Emitter
