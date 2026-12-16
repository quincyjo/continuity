---@class MonitorBackend<T>
---@field start fun(self, cb: fun(state: T))
---@field stop  fun(self)

---@class MonitorOptions<T>
---@field backend? MonitorBackend<T>

---@class Monitor<T, O> : Subscribable<T> Monitors some state periodically. Differs from Subscribable in `state` may be `nil` and `subscribe` fire immediately if the state is known.
---@field name  string
---@field setup fun(opts?: O)
---@field state T|nil
---@field stop  fun()
---@field protected backend?   MonitorBackend<T>
---@field protected configure  fun(self, opts: O): MonitorBackend<T> Resolve configuration to a backend.
---@field protected on_update? fun(self, state: T): T Hook to modify state before it is emitted.
---@field protected cleanup?   fun(self) Cleanup after stop.

local gears = require("gears")

local class = require("continuity.class")
local Emitter = require("continuity.class.emitter")
local Subscribable = require("continuity.class.subscribable")

---@class MonitorClass : CombinableClass<Monitor<any, any>>
---@field new fun<T, O>(inst: table): Monitor<T, O>
---@overload fun<T, O>(inst: table): Monitor<T, O>
local Monitor
Monitor = class.new("Monitor"):extends(Subscribable)(function(super)
	return {
		init = function(inst)
			inst.state = nil
			---@type boolean
			inst._started = false
			inst._ready = false
			-- We inject onto the monitor to maintain the dot notation from the singleton definition.
			if not inst.setup then
				inst.setup = function(opts)
					if inst._started then
						gears.debug.print_warning(
							(inst.name or "Unnamed") .. " monitor: setup() called more than once; ignoring"
						)
						return
					end
					inst._started = true
					inst.backend = inst:configure(opts)
					inst.backend:start(function(state)
						if inst.on_update then
							state = inst:on_update(state)
						end
						inst:emit(state)
					end)
				end
			end
			if not inst.stop then
				inst.stop = function()
					inst._started = false
					if inst.backend then
						inst.backend:stop()
						inst.backend = nil
					end
					Monitor.init(inst)
					if inst.cleanup then
						inst:cleanup()
					end
				end
			end
		end,
		methods = {
			subscribe = function(self, cb, opts)
				if self._ready then
					cb(self.state)
				end
				return self._subs:add(cb, opts)
			end,
			weak_subscribe = function(self, cb, opts)
				if self._ready then
					cb(self.state)
				end
				return self._subs:weak_add(cb, opts)
			end,
			emit = function(self, state)
				self._ready = true
				super(Subscribable).emit(self, state)
			end,
			-- Subscribable.map would seed via f(nil) before the first state. The binding alone suffices:
			-- weak_subscribe replays a known state, and the first state reaches subscribers.
			map = function(self, f)
				return super(Emitter).map(self, f)
			end,
		},
	}
end)

---@cast Monitor MonitorClass
return Monitor
