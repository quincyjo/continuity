---@class Subscribable<T> : Emitter<T>
---@field state T
---@field map   fun(self, map: fun(state: T): `S`): Subscribable<`S`>

---@class SubscribableInternal<T> : Subscribable<T>, EmitterInternal<T>

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")

---@type CombinableClass<SubscribableInternal>
local Subscribable
Subscribable = class.new("Subscribable"):extends(Emitter)({
	methods = {
		emit = function(self, state)
			self.state = state
			---@diagnostic disable-next-line: invisible
			return Emitter._methods.emit(self, state)
		end,
		map = function(self, map_fn)
			local init_state
			if self.state ~= nil then
				init_state = map_fn(self.state)
			end
			local mapped = Subscribable({
				state = init_state,
				-- We forward subscriptions rather than handling them ourselves.
				-- There are two reasons for this:
				-- 1. If the original Subscribable is destroyed, all
				--    subscriptions will be removed rather than being preserved
				--    in the mapped instance.
				-- 2. This preserves the subscription behavior of the original
				--    Subscribable; EG, maps of Monitors will playback on
				--    subscribe to a mapped Monitor.
				subscribe = function(_, cb)
					return self:subscribe(function(state)
						cb(map_fn(state))
					end)
				end,
				weak_subscribe = function(_, cb)
					return self:weak_subscribe(function(state)
						cb(map_fn(state))
					end)
				end,
			})
			mapped._unsub = self:weak_subscribe(function(state)
				mapped.state = map_fn(state)
			end)
			return mapped
		end,
	},
})

return Subscribable
