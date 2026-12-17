local Flatmap = require("continuity.observable.transformation.flatmap")

local Map = {}

---@generic K, V, V2
---@param observable Observable<K, V>
---@param mapper fun(key: K, value: V): V2
---@return Observable<K, V2>
function Map.new(observable, mapper)
	return Flatmap.core(observable, function(key, value)
		return { [key] = mapper(key, value) }
	end, true)
end

return Map
