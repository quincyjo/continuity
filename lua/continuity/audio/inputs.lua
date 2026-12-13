---@class SinkInputState
---@field level  AudioLevel
---@field muted  AudioMuted
---@field name   string?
---@field sink   integer?
---@field corked boolean

---@class SinkInputMeta
---@field app_name  string?
---@field icon_name string?
---@field app_icon  string?
---@field role      string?
---@field binary    string?

---@class SinkInputHandle : Subscribable<SinkInputState>, Controllable<SinkInputState>, Removable
---@field id          string
---@field app_name    string?
---@field icon_name   string?
---@field app_icon    string?
---@field role        string?
---@field binary      string?
---@field state       SinkInputState
---@field move_to     fun(self: SinkInputHandle, target: SinkHandle|integer|string)

---@class SinkInputHandleInternal: ControllableInternal<SinkInputState>, SubscribableInternal<SinkInputState>, SinkInputHandle

---@class InputHandles
---@field add    fun(id: string, state: SinkInputState, meta: SinkInputMeta?)
---@field update fun(id: string, state: SinkInputState)
---@field remove fun(id: string)

---@class InputCollection : Observable<SinkInputHandle>

---@class InputCollectionInternal : InputCollection, ObservableInternal<SinkInputHandleInternal, SinkInputState>

local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Controllable = require("continuity.class.controllable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local inputs = {}

---@return InputCollection, fun(api_sub: SinkInputApi): InputHandles
function inputs.new()
	---@type CombinableClass<SinkInputHandleInternal>
	local SinkInputHandle = class.new("SinkInputHandle"):with(Subscribable):with(Controllable):with(Removable)({
		methods = {
			adjust_perc = function() end,
			set_perc = function() end,
			toggle_mute = function() end,
			move_to = function() end,
		},
	})

	---@type InputCollectionInternal
	local observable = Observable()

	local handles = {}

	function handles.add(id, initial_state, meta)
		local handle = SinkInputHandle({
			id = id,
			app_name = meta and meta.app_name,
			icon_name = meta and meta.icon_name,
			app_icon = meta and meta.app_icon,
			role = meta and meta.role,
			binary = meta and meta.binary,
			state = initial_state or { level = 0, muted = false },
		})
		observable:add(handle)
	end

	function handles.update(id, partial_state)
		local handle = observable:get(id)
		if not handle then
			return
		end
		local changed = false
		for k, v in pairs(partial_state) do
			if v ~= nil and handle.state[k] ~= v then
				handle.state[k] = v
				changed = true
			end
		end
		if changed then
			observable:update(id, handle.state)
		end
	end

	function handles.remove(id)
		local removed = observable:remove(id)
		if removed then
			Controllable.init(removed)
		end
	end

	local function bind(api_sub)
		local function update_level_muted(handle, level, muted)
			local changed = handle.state.level ~= level or handle.state.muted ~= muted
			handle.state.level = level
			handle.state.muted = muted
			if changed then
				observable:update(handle.id, handle.state)
			end
			handle.actions:emit(handle.state)
		end

		---@param self SinkInputHandleInternal
		---@param delta number
		SinkInputHandle._methods.adjust_perc = function(self, delta)
			if delta > 0 and delta + self.state.level > 100 then
				delta = 100 - self.state.level
			elseif delta < 0 and delta + self.state.level < 0 then
				delta = -self.state.level
			end
			if delta == 0 then
				self.actions:emit(self.state)
				return
			end
			api_sub.adjust_perc(self.id, delta, function(level, muted)
				update_level_muted(self, level, muted)
			end)
		end

		---@param self SinkInputHandleInternal
		---@param value number
		SinkInputHandle._methods.set_perc = function(self, value)
			value = math.max(0, math.min(100, math.floor(value + 0.5)))
			api_sub.set_perc(self.id, value, function(level, muted)
				update_level_muted(self, level, muted)
			end)
		end

		---@param self SinkInputHandleInternal
		SinkInputHandle._methods.toggle_mute = function(self)
			api_sub.toggle(self.id, function(level, muted)
				update_level_muted(self, level, muted)
			end)
		end

		---@param self SinkInputHandleInternal
		---@param target SinkHandle|string
		SinkInputHandle._methods.move_to = function(self, target)
			local sink_id
			if type(target) == "table" then
				sink_id = target.id
			else
				sink_id = target
			end
			api_sub.move(self.id, sink_id, function()
				self.actions:emit(self.state)
			end)
		end

		return handles
	end

	return observable, bind
end

return inputs
