local gears = require("gears")

---@alias BacklightKind "display"|"keyboard"

---@class BacklightState
---@field brightness number
---@field raw        integer|nil

---@class BacklightHandle : ReadyAware<BacklightState>, Controllable<BacklightState>, Removable
---@field id          string|nil
---@field kind        BacklightKind
---@field state       BacklightState
---@field steps       integer|nil
---@field set_perc    fun(self: BacklightHandle, value: number)
---@field adjust_perc fun(self: BacklightHandle, delta: integer)
---@field set         fun(self: BacklightHandle, step: integer)
---@field adjust      fun(self: BacklightHandle, delta: integer)

---@class BacklightHandleInternal: ControllableInternal<BacklightState>, ReadyAwareInternal<BacklightState>, BacklightHandle

---@class BacklightDeviceInfo
---@field id         string
---@field kind       BacklightKind
---@field brightness number
---@field raw?       integer
---@field steps?     integer

---@class BacklightBackendCallbacks
---@field on_device_added   fun(device: BacklightDeviceInfo)
---@field on_device_removed fun(id: string)
---@field on_change         fun(id: string, brightness: number, raw?: integer)

---@class BacklightBackend
---@field start       fun(self, callbacks: BacklightBackendCallbacks)
---@field stop        fun(self)
---@field set_perc    fun(self, id: string, value: number, cb?: fun(brightness: number, raw: integer|nil))
---@field adjust_perc fun(self, id: string, delta: integer, cb?: fun(brightness: number, raw: integer|nil))
---@field set?        fun(self, id: string, step: integer, cb?: fun(brightness: number, raw: integer|nil))
---@field adjust?     fun(self, id: string, delta: integer, cb?: fun(brightness: number, raw: integer|nil))

---@class BacklightOpts
---@field backend? BacklightBackend

---@class BacklightDevices : Observable<string, BacklightHandle>

---@class BacklightDevicesInternal : BacklightDevices, ObservableInternal<string, BacklightHandleInternal, BacklightState>

local Observable = require("continuity.observable")
local ReadyAware = require("continuity.class.readyaware")
local Controllable = require("continuity.class.controllable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local _backend = nil ---@type BacklightBackend|nil
local _setup_called = false
---@type BacklightDevicesInternal
local observable = Observable()

---@param handle BacklightHandleInternal
---@param brightness number
---@param raw? integer
local function _on_control(handle, brightness, raw)
	local changed = handle.state.brightness ~= brightness
	handle.state.brightness = brightness
	handle.state.raw = raw
	if changed then
		handle:emit(handle.state)
	end
	handle.actions:emit(handle.state)
end

local BacklightHandle = class.new("BacklightHandle"):with(ReadyAware):with(Controllable):with(Removable)({
	methods = {
		set_perc = function(self, value)
			if not self.id or not _backend then
				return
			end
			_backend:set_perc(self.id, math.max(0, math.min(100, value)), function(brightness, raw)
				_on_control(self, brightness, raw)
			end)
		end,
		adjust_perc = function(self, delta)
			if not self.id or not _backend then
				return
			end
			_backend:adjust_perc(self.id, delta, function(brightness, raw)
				_on_control(self, brightness, raw)
			end)
		end,
		set = function(self, step)
			if not self.id or not _backend or not _backend.set then
				return
			end
			_backend:set(self.id, step, function(brightness, raw)
				_on_control(self, brightness, raw)
			end)
		end,
		adjust = function(self, delta)
			if not self.id or not _backend or not _backend.adjust then
				return
			end
			_backend:adjust(self.id, delta, function(brightness, raw)
				_on_control(self, brightness, raw)
			end)
		end,
	},
})

---@return BacklightHandleInternal
local function make_handle(kind)
	return BacklightHandle.new({
		id = nil,
		kind = kind,
		state = { brightness = 0, raw = nil },
		steps = nil,
	})
end

---@class continuity.backlight
local backlight = {}

---@type BacklightHandleInternal
local primary_display = make_handle("display")
---@type BacklightHandle
backlight.primary_display = primary_display

---@param info BacklightDeviceInfo
local function _on_device_added(info)
	local handle
	if info.kind == "display" and not primary_display.id then
		handle = primary_display
	else
		handle = make_handle(info.kind)
	end
	handle.id = info.id
	handle.steps = info.steps
	handle:emit({ brightness = info.brightness, raw = info.raw })
	observable:add(info.id, handle)
end

local function _on_device_removed(id)
	local handle = observable:get(id)
	if handle then
		-- Tearing the handle down removes it from `observable` via its `removal`. The full class
		-- init then gives it fresh emitters (including `removal`, which teardown closed), since
		-- the primary display handle stays referenced as `backlight.primary_display`.
		class.teardown(handle)
		class.of(handle).init(handle)
	end
end

local function _on_change(id, brightness, raw)
	local handle = observable:get(id)
	if handle then
		if handle.state.brightness == brightness then
			return
		end
		handle.state.brightness = brightness
		handle.state.raw = raw
		handle:emit(handle.state)
	end
end

---@param opts BacklightOpts
function backlight.setup(opts)
	if _setup_called then
		gears.debug.print_warning("backlight: setup() called more than once; ignoring")
		return
	end
	_setup_called = true
	opts = opts or {}
	_backend = opts.backend or require("continuity.backlight.backends.sysfs")()
	_backend:start({
		on_device_added = _on_device_added,
		on_device_removed = _on_device_removed,
		on_change = _on_change,
	})
end

---@type BacklightDevices
backlight.devices = observable

function backlight.stop()
	if _backend then
		_backend:stop()
		_backend = nil
	end
	for _, handle in observable:iter() do
		BacklightHandle.teardown(handle)
	end
	_setup_called = false
	primary_display = make_handle("display")
	backlight.primary_display = primary_display
end

return backlight
