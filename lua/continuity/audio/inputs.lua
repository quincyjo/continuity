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

---@class SinkInputHandle : AudioControls, Subscribable<SinkInputState>, Controllable<SinkInputState>, Removable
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

local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Controllable = require("continuity.class.controllable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local inputs = {}

---@return Observable<SinkInputHandle>, fun(api_sub: SinkInputApi): InputHandles
function inputs.new()
	---@type ObservableInternal<SinkInputHandleInternal, SinkInputState>
	local observable = Observable()

	---@type SinkInputApi|nil
	local api_sub

	local handles = {}

	---@param handle SinkInputHandleInternal
	---@param level AudioLevel
	---@param muted boolean
	local function update_level_muted(handle, level, muted)
		local changed = handle.state.level ~= level or handle.state.muted ~= muted
		handle.state.level = level
		handle.state.muted = muted
		if changed then
			observable:update(handle.id, handle.state)
		end
		-- emmylua_ls 0.25.1 ignores subclass overrides, ignored until fixed upstream (fixed in main).
		---@diagnostic disable-next-line: undefined-field
		handle.actions:emit(handle.state)
	end

	---@type CombinableClass<SinkInputHandleInternal>
	local SinkInputHandle = class.new("SinkInputHandle"):with(Subscribable):with(Controllable):with(Removable)({
		methods = {
			---@param self SinkInputHandleInternal
			---@param delta integer
			adjust_perc = function(self, delta)
				if not api_sub then
					return
				end
				if delta > 0 and delta + self.state.level > 100 then
					delta = 100 - self.state.level
				elseif delta < 0 and delta + self.state.level < 0 then
					delta = 0 - self.state.level
				end
				if delta == 0 then
					---@diagnostic disable-next-line: undefined-field
					self.actions:emit(self.state)
					return
				end
				api_sub.adjust_perc(self.id, delta, function(level, muted)
					update_level_muted(self, level, muted)
				end)
			end,
			---@param self SinkInputHandleInternal
			---@param value integer
			set_perc = function(self, value)
				if not api_sub then
					return
				end
				value = math.max(0, math.min(100, math.floor(value + 0.5)))
				api_sub.set_perc(self.id, value, function(level, muted)
					update_level_muted(self, level, muted)
				end)
			end,
			---@param self SinkInputHandleInternal
			toggle_mute = function(self)
				if not api_sub then
					return
				end
				api_sub.toggle(self.id, function(level, muted)
					update_level_muted(self, level, muted)
				end)
			end,
			---@param self SinkInputHandleInternal
			---@param target SinkHandle|string|integer
			move_to = function(self, target)
				if not api_sub then
					return
				end
				local sink_id
				if type(target) == "string" or type(target) == "number" then
					sink_id = target
				else
					sink_id = target.id
				end
				api_sub.move(self.id, sink_id, function()
					---@diagnostic disable-next-line: undefined-field
					self.actions:emit(self.state)
				end)
			end,
		},
	})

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

	local function bind(api)
		api_sub = api
		return handles
	end

	return observable, bind
end

return inputs
