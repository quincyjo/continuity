---@class Emitter<T>
---@field subscribe      fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field weak_subscribe fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field map            fun(self, map: fun(state: T): `S`): Emitter<`S`>

---@class EmitterInternal<T> : Emitter<T>
---@field emit  fun(self, ...: T)
---@field flush fun(self, cb?: fun()) Wait for any in-flight debounced subscription to resolve naturally, then
---tears itself down and calls `cb` if one was given or does so immediately if nothing is pending. KNOWN GAP:
---calling `flush` on a `map()`-derived Emitter always resolves immediately regardless of upstream pending state.

local class = require("continuity.class")
local Subscriptions = require("continuity.util.subscriptions")

---@type CombinableClass<EmitterInternal>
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
		map = function(self, map_fn)
			return Emitter({
				subscribe = function(_, cb, opts)
					return self:subscribe(function(...)
						cb(map_fn(...))
					end, opts)
				end,
				weak_subscribe = function(_, cb, opts)
					return self:weak_subscribe(function(...)
						cb(map_fn(...))
					end, opts)
				end,
			})
		end,
	},
})

return Emitter
