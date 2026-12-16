---@class DeviceHandles
---@field add    fun(id: string, state: AudioState, meta: { name: string?, description: string? }?)
---@field update fun(id: string, state: AudioState)
---@field remove fun(id: string)
---@field patch  fun(id: string, partial: table): AudioState?, AudioDeviceMeta?

local devices = {}

local Observable = require("continuity.observable")
local Controllable = require("continuity.class.controllable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

--- Create an pre instantiated Observable and returns it along with a bind
--- function to pair it with a specific runtime backend, returning the device
--- handles.
---@generic T : DeviceHandle
---@return Observable<string, T>, fun(api_sub: SinkApi|SourceApi): DeviceHandles
function devices.new()
	---@type ObservableInternal<string, AudioHandleInternal, AudioState>
	local observable = Observable()

	---@type SinkApi|SourceApi|nil
	local api_sub

	---@param handle AudioHandleInternal
	---@param level AudioLevel
	---@param muted AudioMuted
	local function update_level_muted(handle, level, muted)
		local changed = handle.state.level ~= level or handle.state.muted ~= muted
		handle.state.level = level
		handle.state.muted = muted
		if changed then
			handle:emit(handle.state)
		end
		-- emmylua_ls 0.25.1 ignores subclass overrides, ignored until fixed upstream (fixed in main).
		---@diagnostic disable-next-line: undefined-field
		handle.actions:emit(handle.state)
	end

	local AudioDevice = class.new("AudioDevice"):with(Subscribable):with(Controllable):with(Removable)({
		methods = {
			---@param self AudioHandleInternal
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
			---@param self AudioHandleInternal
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
			---@param self AudioHandleInternal
			toggle_mute = function(self)
				if not api_sub then
					return
				end
				api_sub.toggle(self.id, function(level, muted)
					update_level_muted(self, level, muted)
				end)
			end,
			---@param self AudioHandleInternal
			set_default = function(self)
				if not api_sub then
					return
				end
				api_sub.set_default(self.id, function()
					---@diagnostic disable-next-line: undefined-field
					self.actions:emit(self.state)
				end)
			end,
			---@param self AudioHandleInternal
			---@param port string
			set_port = function(self, port)
				if not api_sub then
					return
				end
				local port_name = type(port) == "table" and port.name or port
				api_sub.set_port(self.id, port_name, function()
					---@diagnostic disable-next-line: undefined-field
					self.actions:emit(self.state)
				end)
			end,
		},
	})

	local function ports_changed(old_ports, new_ports)
		if old_ports == nil and new_ports == nil then
			return false
		end
		if old_ports == nil or new_ports == nil then
			return true
		end
		if #old_ports ~= #new_ports then
			return true
		end
		for i, p in ipairs(old_ports) do
			local np = new_ports[i]
			if p.name ~= np.name or p.availability ~= np.availability then
				return true
			end
		end
		return false
	end

	local function full_state_changed(old, new)
		return old.level ~= new.level
			or old.muted ~= new.muted
			or old.port ~= new.port
			or old.port_type ~= new.port_type
			or old.connection ~= new.connection
			or old.is_default ~= new.is_default
			or ports_changed(old.ports, new.ports)
	end

	local device_handles = {}

	function device_handles.add(id, initial_state, meta)
		local handle = observable:get(id)
		if handle then
			if meta then
				handle.name = meta.name
				handle.description = meta.description
			end
			device_handles.update(id, initial_state or {})
		else
			observable:add(
				id,
				AudioDevice({
					id = id,
					name = meta and meta.name,
					description = meta and meta.description,
					state = initial_state or { level = 0, muted = false },
				})
			)
		end
	end

	function device_handles.update(id, new_state)
		local handle = observable:get(id)
		if not handle then
			return
		end
		if full_state_changed(handle.state, new_state) then
			handle:emit(new_state)
		end
	end

	function device_handles.remove(id)
		class.teardown(observable:get(id))
	end

	function device_handles.patch(id, partial)
		local handle = observable:get(id)
		if not handle then
			return nil, nil
		end
		local changed = false
		for k, v in pairs(partial) do
			if handle.state[k] ~= v then
				changed = true
			end
		end
		if changed then
			for k, v in pairs(partial) do
				handle.state[k] = v
			end
			handle:emit(handle.state)
		end
		return handle.state, { name = handle.name, description = handle.description }
	end

	local function bind(api)
		api_sub = api
		return device_handles
	end

	return observable, bind
end

return devices
