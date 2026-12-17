---@class CombinableClass<T>
---@overload fun(inst?: table): T
---@field name     string
---@field init     fun(inst?: table): table
---@field teardown fun(inst: table)
---@field new      fun(inst?: table): T
---@field package _methods table<string, function>
---@field package _getters table<string, function>
---@field package _MT      metatable
---@field package _super_classes table<string, any?>

---@class ClassSpec<T>
---@field methods?  table<string, fun(self: T, ...): any>
---@field getters?  table<string, fun(self: T, ...): any>
---@field init?     fun(inst: table)
---@field teardown? fun(inst: table)

-- A generic function can't be defined in-line below, but emmylua_ls resolves via the alias.
---@alias Super fun<B>(super_class: CombinableClass<B>): B

---@class ClassBuilder
---@field extends fun(self: ClassBuilder, base: CombinableClass<any>): ClassBuilder
---@field with    fun(self: ClassBuilder, mixin: CombinableClass<any>): ClassBuilder
---@overload      fun<T>(spec?: ClassSpec<T>| fun(super: Super): ClassSpec<T>): CombinableClass<T>

---@class Class
---@field controllable  ControllableClass
---@field emitter       EmitterClass
---@field keyed_emitter KeyedEmitterClass
---@field monitor       MonitorClass
---@field readyaware    ReadyAwareClass
---@field removable     RemovableClass
---@field subscribable  SubscribableClass
---@field of            fun(inst: any): CombinableClass<any>?
---@field instance_of   fun<T>(inst: any, cls: CombinableClass<T>): boolean, T
---@field teardown      fun(inst: any)
local Class = setmetatable({}, {
	__index = function(self, k)
		local mod = require("continuity.class." .. k)
		rawset(self, k, mod)
		return mod
	end,
})

---@generic T
---@param super_classes table<string, any?>
---@param super_class CombinableClass<T>
---@param base_name string
---@return T
local function super_of(super_classes, super_class, base_name)
	local super = super_classes[super_class.name]
	assert(super ~= nil, super_class.name .. " is not a super class of " .. base_name)
	return super
end

---@param cls CombinableClass<any>
local function make_super(cls)
	return setmetatable({}, {
		-- TODO: This super construction does not allow for getters to be called
		__index = function(_, k)
			assert(not cls._getters[k], "super cannot be used for getters")
			return cls._methods[k]
		end,
	})
end

---@generic T
---@param chain { op: string, cls: CombinableClass<any> }[]
---@param name  string
---@param spec  ClassSpec<T> | fun(super: Super): ClassSpec<T>
---@return CombinableClass<T>
local function finalize(chain, name, spec)
	---@type table<string, any?>
	local super_classes = {}

	for _, entry in ipairs(chain) do
		local cls = entry.cls
		super_classes[cls.name] = super_classes[cls.name] or make_super(cls)
		for ancestor_name, ancestor_super in pairs(cls._super_classes) do
			super_classes[ancestor_name] = super_classes[ancestor_name] or ancestor_super
		end
	end

	if type(spec) == "function" then
		spec = spec(function(super_class)
			return super_of(super_classes, super_class, name)
		end)
	end

	local own_methods = spec and spec.methods or {}
	local own_getters = spec and spec.getters or {}
	local own_init = spec and spec.init
	local own_teardown = spec and spec.teardown

	local methods = {}
	local getters = {}

	for k, v in pairs(own_methods) do
		methods[k] = v
	end
	for k, v in pairs(own_getters) do
		getters[k] = v
	end

	local base_inits = {}
	for i = #chain, 1, -1 do
		local entry = chain[i]
		local cls = entry.cls
		if entry.op == "extends" then
			for k, v in pairs(cls._methods) do
				if methods[k] == nil then
					methods[k] = v
				end
			end
			for k, v in pairs(cls._getters) do
				if getters[k] == nil then
					getters[k] = v
				end
			end
		elseif entry.op == "with" then
			for k, v in pairs(cls._methods) do
				assert(methods[k] == nil, "class extension conflict: " .. tostring(k))
				methods[k] = v
			end
			for k, v in pairs(cls._getters) do
				assert(getters[k] == nil, "class extension getter conflict: " .. tostring(k))
				getters[k] = v
			end
		end
		base_inits[#base_inits + 1] = cls.init
	end

	-- Walked forward (opposite of base_inits' reverse-push order) so that, combined with
	-- own_teardown running first, teardown unwinds in the exact reverse of init's order.
	local base_teardowns = {}
	for i = 1, #chain do
		base_teardowns[#base_teardowns + 1] = chain[i].cls.teardown
	end

	local full_init
	if #base_inits > 0 or own_init then
		full_init = function(inst)
			inst = inst or {}
			for _, init_fn in ipairs(base_inits) do
				init_fn(inst)
			end
			if own_init then
				own_init(inst)
			end
			return inst
		end
	else
		full_init = function(inst)
			return inst or {}
		end
	end

	local full_teardown = function(inst)
		if own_teardown then
			own_teardown(inst)
		end
		for _, teardown_fn in ipairs(base_teardowns) do
			teardown_fn(inst)
		end
	end

	local _MT = {
		__index = function(inst, k)
			return methods[k] or (getters[k] and getters[k](inst))
		end,
	}
	local result = {
		name = name,
		init = full_init,
		teardown = full_teardown,
		_methods = methods,
		_getters = getters,
		_MT = _MT,
		_super_classes = super_classes,
	}
	result.new = function(inst)
		inst = result.init(inst)
		inst._class = result
		return setmetatable(inst, _MT)
	end
	return setmetatable(result, {
		__call = function(_, inst)
			return result.new(inst)
		end,
	})
end

local BuilderMT = {
	__call = function(self, spec)
		return finalize(self._chain, self.name, spec)
	end,
	__index = {
		extends = function(self, base)
			self._chain[#self._chain + 1] = { op = "extends", cls = base }
			return self
		end,
		with = function(self, mixin)
			self._chain[#self._chain + 1] = { op = "with", cls = mixin }
			return self
		end,
	},
}

---@param name string
---@return ClassBuilder
function Class.new(name)
	return setmetatable({
		name = name,
		_chain = {},
	}, BuilderMT)
end

--- Resolves the finalized class table for an instance, if it has one. Returns nil for nil or a non-table value.
---@param inst any
---@return CombinableClass<any>?
function Class.of(inst)
	if type(inst) ~= "table" then
		return nil
	end
	return inst._class
end

--- Whether `inst` was built by `cls` or by a class that has `cls` as an ancestor (via `:extends`, `:with` or
--- `class.union`). Classes are matched by name. False for nil, a non-table value, or a table not built by the class
--- system. The second value is `inst`, typed as `cls`'s instance type, when the first is true, and nil otherwise.
---@generic T
---@param inst any
---@param cls CombinableClass<T>
---@return boolean, T?
---@return_overload true, T
---@return_overload false, nil
function Class.instance_of(inst, cls)
	local inst_cls = Class.of(inst)
	if inst_cls and (inst_cls.name == cls.name or inst_cls._super_classes[cls.name] ~= nil) then
		return true, inst
	end
	return false, nil
end

--- Tears an instance down through its class's full teardown chain. Does nothing for nil, a non-table value, or a
--- table that was not built by the class system.
---@param inst any
function Class.teardown(inst)
	local cls = Class.of(inst)
	if cls then
		cls.teardown(inst)
	end
end

--- Pure composition from existing classes. All args are treated as mixins (no conflicts allowed).
---@param name string
---@param ... CombinableClass<any>
---@return CombinableClass<any>
function Class.union(name, ...)
	local args = { ... }
	local builder = Class.new(name)
	for _, cls in ipairs(args) do
		builder:with(cls)
	end
	return builder()
end

return Class
