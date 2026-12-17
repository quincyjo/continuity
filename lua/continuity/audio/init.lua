---@class continuity.audio
local Audio = {}

---@alias AudioLevel    integer   Volume level 0–100.
---@alias AudioMuted    boolean   True when the channel is muted.
---@alias AudioPortType "headset-mic"|"headset"|"headphones"|"speaker"|"hdmi"|"mic"

---@alias AudioCallback fun(state: AudioState)

---@class AudioControls
---@field adjust_perc fun(self, delta: integer)
---@field set_perc    fun(self, value: AudioLevel)
---@field toggle_mute fun(self)

---@class AudioPort
---@field name         string
---@field description  string
---@field type         AudioPortType?
---@field priority     integer
---@field availability "available"|"not available"|"unknown"

---@class AudioState
---@field level       AudioLevel
---@field muted       AudioMuted
---@field port        string?  Raw active port name e.g. "analog-input-internal-mic"
---@field port_type   AudioPortType?
---@field ports       AudioPort[]?
---@field connection? "analog"|"bluetooth"|"hdmi"|"usb"
---@field is_default? boolean

---@class AudioHandle : AudioControls, Controllable<AudioState>, Subscribable<AudioState>
---@field id          string
---@field name        string?
---@field description string?
---@field set_default fun(self: AudioHandle)
---@field set_port    fun(self: AudioHandle, port: AudioPort|string)
---@field unsubscribe fun(self: AudioHandle, cb: AudioCallback)

---@class AudioHandleInternal : ControllableInternal<AudioState>, SubscribableInternal<AudioState>, AudioHandle

---@class AudioHandleProxy : AudioHandle, ReadyAware<AudioState> An AudioHandle which represents
---an abstraction to a dynamic AudioHandle, such as the default sink and source. It can release
---and rebind to new concrete handles.

---@class AudioHandleProxyInternal: AudioHandleProxy, ReadyAwareInternal<AudioState>
---@field rebind       fun (self, id: string, new_state: AudioState, meta?: AudioDeviceMeta, collection_inst: Observable<string, DeviceHandle>, collection_device_handles: DeviceHandles)

---@class DeviceHandle: AudioHandle, Removable A source or sink which represents a specific device,
---and thus is inherently transient.

---@class SinkHandle: DeviceHandle   A sink device, such as a speaker.
---@class SourceHandle: DeviceHandle A source device, such as a microphone.

---@class SinkApi
---@field adjust_perc fun(idx: string, delta: integer, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field set_perc    fun(idx: string, value: number, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field toggle      fun(idx: string, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field mute        fun(idx: string, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field unmute      fun(idx: string, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field set_default fun(idx: string, cb: fun())
---@field set_port    fun(idx: string, port_name: string, cb: fun())

---@alias SourceApi SinkApi

---@class SinkInputApi
---@field adjust_perc fun(id: string, delta: integer, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field set_perc    fun(id: string, value: number, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field toggle      fun(id: string, cb: fun(level: AudioLevel, muted: AudioMuted))
---@field move        fun(input_id: string, sink_id: string|integer, cb: fun())

---@class BackendApi
---@field sink       SinkApi
---@field source     SourceApi
---@field sink_input SinkInputApi

---@class AudioDeviceMeta
---@field name        string?
---@field description string?

---@class AudioBackendOpts
---@field on_sink?   fun(id: string, state: AudioState, meta: AudioDeviceMeta)
---@field on_source? fun(id: string, state: AudioState, meta: AudioDeviceMeta)
---@field inputs    InputHandles?
---@field sinks     DeviceHandles?
---@field sources   DeviceHandles?

---@class AudioBackend
---@field start fun(self, opts: AudioBackendOpts)
---@field stop  fun(self)?
---@field api   BackendApi

---@class AudioOpts
---@field backend? AudioBackend

local inputs_mod = require("continuity.audio.inputs")
local devices_mod = require("continuity.audio.devices")
local ReadyAware = require("continuity.class.readyaware")
local Controllable = require("continuity.class.controllable")
local class = require("continuity.class")

---@type CombinableClass<AudioHandleProxyInternal>
local AudioProxyHandle = class.new("AudioHandleProxy"):with(ReadyAware):with(Controllable)({
	init = function(inst)
		inst.name = nil
		inst.description = nil
		inst.state = {
			muted = false,
			level = 0,
		}
		inst._bound_handle = nil
		inst._bound_unsub = nil
		inst._bound_control_unsub = nil
	end,
	methods = {
		adjust_perc = function(self, delta)
			if self._bound_handle then
				self._bound_handle:adjust_perc(delta)
			end
		end,
		set_perc = function(self, value)
			if self._bound_handle then
				self._bound_handle:set_perc(value)
			end
		end,
		toggle_mute = function(self)
			if self._bound_handle then
				self._bound_handle:toggle_mute()
			end
		end,
		set_default = function(self)
			if self._bound_handle then
				self._bound_handle:set_default()
			end
		end,
		set_port = function(self, port_name)
			if self._bound_handle then
				self._bound_handle:set_port(port_name)
			end
		end,

		---Bind a pre-made handle to the collection handle for the given device id.
		---Creates the collection handle via self-heal if not yet present.
		---On device switch: tears down old binding, sets up new one, notifies subscribers.
		---On same-device update: only notifies subscribers if metadata changed (state
		---changes propagate through the collection forwarder).
		---@param id string
		---@param new_state AudioState
		---@param meta AudioDeviceMeta?
		---@param collection_inst Observable<string, DeviceHandle>
		---@param collection_device_handles DeviceHandles
		rebind = function(self, id, new_state, meta, collection_inst, collection_device_handles)
			-- Always sync to the collection: creates handle if absent, updates state/meta if present.
			collection_device_handles.add(id, new_state, meta)
			local collection_handle = collection_inst:get(id)
			if not collection_handle then
				return
			end

			local new_name = meta and meta.name or nil
			local new_desc = meta and meta.description or nil
			local is_device_switch = self._bound_handle ~= collection_handle

			if is_device_switch then
				if self._bound_unsub then
					self._bound_unsub()
				end
				if self._bound_control_unsub then
					self._bound_control_unsub()
				end

				self._bound_handle = collection_handle
				self.id = id
				self.name = new_name
				self.description = new_desc
				self.state = collection_handle.state

				self._bound_unsub = collection_handle:subscribe(function(s)
					self:emit(s)
				end)

				self._bound_control_unsub = collection_handle.actions:subscribe(function(s)
					self.actions:emit(s)
				end)

				self:emit(self.state)
			else
				-- Same device. State changes propagate via the collection forwarder.
				-- Only explicitly notify if metadata changed.
				self.id = id
				if self.name ~= new_name or self.description ~= new_desc then
					self.name = new_name
					self.description = new_desc
					self:emit(self.state)
				end
			end
		end,
	},
})

local volume = AudioProxyHandle({ id = "Master" })
---@type AudioHandleProxy Audio handle for the default sink.
Audio.Volume = volume

local capture = AudioProxyHandle({ id = "Capture" })
---@type AudioHandleProxy Audio handle for the default source.
Audio.Capture = capture

local bind_inputs, bind_sinks, bind_sources
---@type Observable<string, SinkInputHandle>
Audio.inputs, bind_inputs = inputs_mod.new()
---@type Observable<string, SinkHandle>
Audio.sinks, bind_sinks = devices_mod.new()
---@type Observable<string, SourceHandle>
Audio.sources, bind_sources = devices_mod.new()

---@param opts? AudioOpts
function Audio.setup(opts)
	opts = opts or {}
	local backend = opts.backend or require("continuity.audio.backends.pulse")()

	local input_handles = bind_inputs(backend.api.sink_input)
	local sink_handles = bind_sinks(backend.api.sink)
	local source_handles = bind_sources(backend.api.source)

	backend:start({
		on_sink = function(id, state, meta)
			volume:rebind(id, state, meta, Audio.sinks, sink_handles)
		end,
		on_source = function(id, state, meta)
			capture:rebind(id, state, meta, Audio.sources, source_handles)
		end,
		inputs = input_handles,
		sinks = sink_handles,
		sources = source_handles,
	})
end

return Audio
