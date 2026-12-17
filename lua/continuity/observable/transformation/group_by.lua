---@class Group<K, T> : Subscribable<T[]>, Removable
---@field id K
---@field state T[]

local Transformation = require("continuity.observable.transformation")
local Observable = require("continuity.observable")
local Subscribable = require("continuity.class.subscribable")
local Removable = require("continuity.class.removable")
local class = require("continuity.class")

local Group = class.union("Group", Subscribable, Removable)

local GroupBy = {}

---@generic K, V, G
---@param observable Observable<K, V>
---@param group_by fun(key: K, value: V): G
---@return Observable<G, Group<G, V>>
function GroupBy.new(observable, group_by)
	---@type ObservableInternal<any, Group<any, any>, any[]>
	local self = Observable({})
	-- Upstream key -> its group key, and the member value it was grouped as.
	---@type table<any, any>
	local group_for = {}
	---@type table<any, any>
	local member_for = {}

	---@param key any
	---@param group_key any
	local function remove_from_group(key, group_key)
		local member = member_for[key]
		group_for[key] = nil
		member_for[key] = nil
		local group = self.items[group_key]
		if group then
			for i, entry in ipairs(group.state) do
				if entry == member then
					table.remove(group.state, i)
					break
				end
			end
			if #group.state == 0 then
				class.teardown(group)
			else
				group:emit(group.state)
			end
		end
	end

	local function add_to_group(key, observed, group_key)
		group_for[key] = group_key
		member_for[key] = observed
		local group = self.items[group_key]
		if not group then
			self:add(group_key, Group({ id = group_key, state = { observed } }))
		else
			table.insert(group.state, observed)
			group:emit(group.state)
		end
	end

	local function on_addition(key, observed)
		add_to_group(key, observed, group_by(key, observed))
	end

	local function on_update(key, observed)
		local new_group_key = group_by(key, observed)
		local old_group_key = group_for[key]
		if new_group_key ~= old_group_key then
			remove_from_group(key, old_group_key)
			add_to_group(key, observed, new_group_key)
		end
	end

	local function on_removal(key)
		remove_from_group(key, group_for[key])
	end

	return Transformation.new(observable, self, {
		on_addition = on_addition,
		on_update = on_update,
		on_removal = on_removal,
	})
end

return GroupBy
