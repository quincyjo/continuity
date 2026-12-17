require("spec.support.awesome_mocks")

local class = require("continuity.class")

describe("class", function()
	local ClassA, ClassB

	before_each(function()
		ClassA = class.new("TestClassA")({
			methods = {
				foo = function(self)
					return self._a
				end,
			},
			init = function(inst)
				inst._a = "a"
			end,
		})

		ClassB = class.new("TestClassB")({
			methods = {
				bar = function(self)
					return self._b
				end,
			},
			init = function(inst)
				inst._b = "b"
			end,
		})
	end)

	describe("class.union", function()
		it("merges methods from all classes", function()
			local Combined = class.union("Combined", ClassA, ClassB)
			local inst = Combined.new()
			assert.equals("a", inst:foo())
			assert.equals("b", inst:bar())
		end)

		it("chains all inits", function()
			local Combined = class.union("Combined", ClassA, ClassB)
			local inst = Combined.init({})
			assert.equals("a", inst._a)
			assert.equals("b", inst._b)
		end)

		it("init works with no argument", function()
			local Combined = class.union("Combined", ClassA, ClassB)
			local inst = Combined.init()
			assert.equals("a", inst._a)
			assert.equals("b", inst._b)
		end)

		it("instances are callable via __call", function()
			local Combined = class.union("Combined", ClassA, ClassB)
			local inst = Combined()
			assert.equals("a", inst:foo())
			assert.equals("b", inst:bar())
		end)

		it("asserts on key conflict", function()
			local ClassC = class.new("TestClassC")({
				methods = { foo = function() end },
			})
			assert.has_error(function()
				class.union("FailedUnion", ClassA, ClassC)
			end, "class extension conflict: foo")
		end)

		it("init resets fields when called on existing instance", function()
			local Combined = class.union("Combined", ClassA, ClassB)
			local inst = Combined.init({})
			inst._a = "modified"
			Combined.init(inst)
			assert.equals("a", inst._a)
		end)
	end)

	describe("class.new builder", function()
		it(":extends copies base methods for missing keys", function()
			local Extended = class.new("Extended"):extends(ClassA)({
				methods = {
					baz = function()
						return "baz"
					end,
				},
				init = function(inst)
					inst._extra = "extra"
				end,
			})
			local inst = Extended.new()
			assert.equals("a", inst:foo())
			assert.equals("baz", inst:baz())
			assert.equals("a", inst._a)
			assert.equals("extra", inst._extra)
		end)

		it(":extends allows subclass to override super method", function()
			local Override = class.new("Override"):extends(ClassA)({
				methods = {
					foo = function()
						return "overridden"
					end,
				},
			})
			local inst = Override.new()
			assert.equals("overridden", inst:foo())
		end)

		it(":extends chains inits — base runs first", function()
			local order = {}
			local Base = class.new("Base")({
				init = function()
					order[#order + 1] = "base"
				end,
			})
			local Sub = class.new("Sub"):extends(Base)({
				init = function()
					order[#order + 1] = "sub"
				end,
			})
			Sub.new()
			assert.same({ "base", "sub" }, order)
		end)

		it(":with asserts on key conflict", function()
			assert.has_error(function()
				class.new("TestClassA"):with(ClassA)({
					methods = { foo = function() end },
				})
			end, "class extension conflict: foo")
		end)

		it(":with chains inits", function()
			local Combined = class.new("Combined"):with(ClassA):with(ClassB)({})
			local inst = Combined.init()
			assert.equals("a", inst._a)
			assert.equals("b", inst._b)
		end)

		it("getters are dispatched via __index", function()
			local G = class.new("G")({
				getters = {
					double = function(self)
						return self._val * 2
					end,
				},
				init = function(inst)
					inst._val = 5
				end,
			})
			local inst = G.new()
			assert.equals(10, inst.double)
		end)

		it("finalized with no own spec uses base init chain only", function()
			local Combined = class.new("Combined"):with(ClassA)({})
			local inst = Combined.new()
			assert.equals("a", inst._a)
		end)
	end)

	describe("teardown", function()
		it("chains in reverse of init order: own teardown runs before base's", function()
			local order = {}
			local Base = class.new("Base")({
				init = function()
					order[#order + 1] = "base init"
				end,
				teardown = function()
					order[#order + 1] = "base teardown"
				end,
			})
			local Sub = class.new("Sub"):extends(Base)({
				init = function()
					order[#order + 1] = "sub init"
				end,
				teardown = function()
					order[#order + 1] = "sub teardown"
				end,
			})
			local inst = Sub.new()
			Sub.teardown(inst)
			assert.same({ "base init", "sub init", "sub teardown", "base teardown" }, order)
		end)

		it("is a safe no-op when nothing in the chain defines teardown", function()
			local Combined = class.new("Combined"):with(ClassA)({})
			local inst = Combined.new()
			assert.has_no.errors(function()
				Combined.teardown(inst)
			end)
		end)

		it(":with chains teardown across multiple mixins", function()
			local order = {}
			local MixinA = class.new("MixinA")({
				teardown = function()
					order[#order + 1] = "mixin_a"
				end,
			})
			local MixinB = class.new("MixinB")({
				teardown = function()
					order[#order + 1] = "mixin_b"
				end,
			})
			local Combined = class.new("Combined"):with(MixinA):with(MixinB)({
				teardown = function()
					order[#order + 1] = "own"
				end,
			})
			Combined.teardown(Combined.new())
			assert.same({ "own", "mixin_a", "mixin_b" }, order)
		end)
	end)

	describe("super", function()
		it("resolves a direct base's implementation of an overridden method", function()
			local Child = class.new("SuperChild"):extends(ClassA)(function(super)
				return {
					methods = {
						foo = function(self)
							return "child+" .. super(ClassA).foo(self)
						end,
					},
				}
			end)
			assert.equals("child+a", Child.new():foo())
		end)

		it("resolves an ancestor beyond the direct base", function()
			local Middle = class.new("SuperMiddle"):extends(ClassA)({
				methods = {
					foo = function()
						return "middle"
					end,
				},
			})
			local Leaf = class.new("SuperLeaf"):extends(Middle)(function(super)
				return {
					methods = {
						foo = function(self)
							return super(Middle).foo(self) .. "+" .. super(ClassA).foo(self)
						end,
					},
				}
			end)
			assert.equals("middle+a", Leaf.new():foo())
		end)

		it("asserts when the class is not an ancestor", function()
			assert.has_error(function()
				class.new("SuperUnrelated"):extends(ClassA)(function(super)
					super(ClassB)
					return {}
				end)
			end)
		end)

		it("asserts when used to read a getter", function()
			local WithGetter = class.new("SuperGetterBase")({
				getters = {
					value = function()
						return 1
					end,
				},
			})
			assert.has_error(function()
				class.new("SuperGetterChild"):extends(WithGetter)(function(super)
					local _ = super(WithGetter).value
					return {}
				end)
			end)
		end)

		it("still accepts a plain spec table", function()
			local Plain = class.new("SuperPlain"):extends(ClassA)({})
			assert.equals("a", Plain.new():foo())
		end)
	end)

	describe("class.of", function()
		it("resolves the finalized class table for an instance built via .new()", function()
			local inst = ClassA.new()
			assert.equals(ClassA, class.of(inst))
		end)

		it("lets generic code invoke the full composed teardown chain without knowing the concrete type", function()
			local torn = {}
			local Base = class.new("Base")({
				teardown = function()
					torn[#torn + 1] = "base"
				end,
			})
			local Sub = class.new("Sub"):extends(Base)({
				teardown = function()
					torn[#torn + 1] = "sub"
				end,
			})
			local inst = Sub.new()
			class.of(inst).teardown(inst)
			assert.same({ "sub", "base" }, torn)
		end)
	end)

	describe("class.teardown", function()
		it("runs the full composed teardown chain of the instance's class", function()
			local torn = {}
			local Base = class.new("Base")({
				teardown = function()
					torn[#torn + 1] = "base"
				end,
			})
			local Sub = class.new("Sub"):extends(Base)({
				teardown = function()
					torn[#torn + 1] = "sub"
				end,
			})
			class.teardown(Sub.new())
			assert.same({ "sub", "base" }, torn)
		end)

		it("does nothing for a value that was not built by the class system", function()
			assert.has_no.errors(function()
				class.teardown({ id = "plain" })
			end)
		end)

		it("does nothing for nil or a non-table value", function()
			assert.has_no.errors(function()
				class.teardown(nil)
				class.teardown(5)
				class.teardown("x")
				class.teardown(true)
			end)
		end)
	end)

	describe("class.of", function()
		it("returns nil for nil or a non-table value", function()
			assert.is_nil(class.of(nil))
			assert.is_nil(class.of(5))
			assert.is_nil(class.of("x"))
		end)
	end)

	describe("class.instance_of", function()
		it("is true for the instance's own class", function()
			assert.is_true(class.instance_of(ClassA.new(), ClassA))
		end)

		it("returns the instance as its second value when true, and nil when false", function()
			local a = ClassA.new()
			local ok, typed = class.instance_of(a, ClassA)
			assert.is_true(ok)
			assert.equals(a, typed)
			local not_ok, none = class.instance_of(a, ClassB)
			assert.is_false(not_ok)
			assert.is_nil(none)
		end)

		it("is true for an :extends base and that base's own ancestors", function()
			local Mid = class.new("Mid"):extends(ClassA)()
			local Leaf = class.new("Leaf"):extends(Mid)()
			local leaf = Leaf.new()
			assert.is_true(class.instance_of(leaf, Mid))
			assert.is_true(class.instance_of(leaf, ClassA))
		end)

		it("is true for a :with mixin and a class.union member", function()
			local Mixed = class.new("Mixed"):extends(ClassA):with(ClassB)()
			local Union = class.union("Union", ClassA, ClassB)
			assert.is_true(class.instance_of(Mixed.new(), ClassB))
			assert.is_true(class.instance_of(Union.new(), ClassA))
			assert.is_true(class.instance_of(Union.new(), ClassB))
		end)

		it("is false for an unrelated class", function()
			assert.is_false(class.instance_of(ClassA.new(), ClassB))
		end)

		it("is false for nil, a primitive, or a table not built by the class system", function()
			assert.is_false(class.instance_of(nil, ClassA))
			assert.is_false(class.instance_of(5, ClassA))
			assert.is_false(class.instance_of("x", ClassA))
			assert.is_false(class.instance_of({}, ClassA))
		end)
	end)
end)
