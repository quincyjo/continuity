---@class Emitter<T>
---@field subscribe      fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field weak_subscribe fun(self, cb: fun(state: T), opts?: SubscriptionOpts): fun()
---@field map            fun(self, map: fun(state: T): `S`): Emitter<`S`>

---@class EmitterInternal<T> : Emitter<T>
---@field emit fun(self, ...: T)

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
