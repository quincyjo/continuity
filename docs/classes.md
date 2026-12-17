# Classes

Continuity provides a number of high level classes that provide event driven
APIs. All subscription functions return unsub functions that can be called to
stop receiving updates. Weak subscriptions are also available.

## Emitter

```lua
---@class SubscriptionOpts
---@field debounce? number
```

Emitter is the base primitive behind every subscription API in this library. It
describes a generic pub/sub pattern as a class that emits events that can be
subscribed to. Most other classes extend this by either adjusting its behaviour
(`Subscribable` adding state) or use it to expose multiple different event
streams (`Observable.updates`, `Controllable.actions`, etc).

| Method                                                       | Description                                                                  |
| ------------------------------------------------------------ | ---------------------------------------------------------------------------- |
| `subscribe(cb: fun(event: T), opts?: SubscriptionOpts)`      | Register a callback; returns an unsub function.                              |
| `weak_subscribe(cb: fun(event: T), opts?: SubscriptionOpts)` | Same as `subscribe`, but the callback is held weakly and may be collected.   |
| `map[S](fn: fun(event: T): S)`                               | Return a new `Emitter` that emits `fn` applied to each value this one emits. |

```lua
local audio = require("continuity.audio")

-- `actions` is a plain Emitter: a stream of events, with no `state` of its own.
audio.Volume.actions:subscribe(function(state)
    print("Volume changed by a control action:", state.level)
end)
```

### map

`map` returns a new `Subscribable` whose state is the result of applying a
function to each update from the original.

```lua
local audio = require("continuity.audio")

-- Derive a subscribable that tracks only the volume level.
local level = audio.Volume:map(function(state)
    return state.level
end)

level:subscribe(function(lvl)
    print("Volume:", lvl)
end)
```

## KeyedEmitter

```lua
---@class KeyedEvent<K, V>
---@field id    K
---@field value V

---@class KeyedEmitter<K, V> : Emitter<KeyedEvent<K, V>>
```

KeyedEmitter is an `Emitter` which represents many individually identifiable
event streams. Each key gets its own independent debounce window and lifecycle,
but subscribers register once and receive events for every key. Events are a
tuple of the event's id and its value. `Observable`'s
`additions`/`updates`/`removals` (below) are each a `KeyedEmitter`, keyed by the
item's key in the collection.

```lua
some_keyed_emitter:subscribe(function(event)
    print(event.id, event.value)
end)
```

`opts.debounce` (seconds) coalesces rapid events per key: timers for different
keys are independent.

## Subscribable

```lua
---@class Subscribable<T> : Emitter<T>
```

Subscribable is the base class for stateful, observable values. It tracks the
current state and notifies registered callbacks whenever the state changes.

| Method     | Description                                                                                                                |
| ---------- | -------------------------------------------------------------------------------------------------------------------------- |
| `state: T` | The current state value. Always non-nil on a plain `Subscribable`; only `Monitor` and `ReadyAware` may have a `nil` state. |

`opts.debounce` (seconds) coalesces rapid state changes: the callback fires once
after the handle stops changing for the given duration.

```lua
local handle = require("continuity.audio").Volume

-- Subscribe to changes.
local unsub = handle:subscribe(function(state)
    print(state.level, state.muted)
end)

-- Read the current state at any time.
print(handle.state.level)

-- Stop receiving updates.
unsub()
```

### Monitor

```lua
---@class Monitor<T, O> : Subscribable<T>
```

Monitor is a subclass of `Subscribable` that handles continuous data. Rather
than representing stateful data that may or may not change, it represents
periodic data which is updated on a regular interval. Its behaviour differs from
`Subscribable` in two ways; `state` may be `nil` (events are still always the
defined type), and `subscribe` emits once immediately with the current state if
it is already available, so callers never miss an initial value.

| Method            | Description                               |
| ----------------- | ----------------------------------------- |
| `setup(opts?: O)` | Start the backend. Call once in `rc.lua`. |
| `stop()`          | Stop the backend and reset state.         |

```lua
local bat = require("continuity.sysinfo.bat")
bat.setup()

-- Emits immediately with the current battery state, then on every update.
bat:subscribe(function(state)
    print(state.percentage, state.status)
end)
```

### ReadyAware

```lua
---@class ReadyAware<T> : Subscribable<T>
```

ReadyAware is a subclass of Subscribable for handles that are instantiated
before their data is available such as `audio.Volume`, a utility handle created
before the backend has reported the device's state. Like `Subscribable`,
ReadyAware instances are change-oriented: `subscribe` only emits when state
changes after the handle is ready, not on the initial population. Use `on_ready`
to distinguish between initialization and changes.

| Method         | Description                                                                            |
| -------------- | -------------------------------------------------------------------------------------- |
| `on_ready(cb)` | Emits at most once when the handle becomes ready. If already ready, emits immediately. |

```lua
local audio = require("continuity.audio")

-- The device handle exists but may not have state yet.
audio.Volume:on_ready(function(state)
    print("Device ready:", state.name)
end)

-- Only emits on subsequent changes, not on the initial state.
audio.Volume:subscribe(function(state)
    print("Device updated:", state.name)
end)
```

### History

```lua
---@class History<T> : Subscribable<T>
```

History is a subclass of Subscribable that collects the history of another
Subscribable in a fixed-capacity ring buffer. The newest entry is always
`history.state`; iterating with `iter()` yields entries oldest-to-newest.

| Method                      | Description                                                     |
| --------------------------- | --------------------------------------------------------------- |
| `History(source, capacity)` | Create a new History watching `source` with the given capacity. |
| `iter()`                    | Return an iterator over buffered entries, oldest first.         |
| `count`                     | Number of entries currently buffered.                           |
| `capacity`                  | Maximum number of entries to retain.                            |
| `reset()`                   | Clear the buffer.                                               |
| `stop()`                    | Detach from the source.                                         |
| `start()`                   | Reattach to the source (no-op if already attached).             |

```lua
local History = require("continuity.history")
local bat     = require("continuity.sysinfo.bat")
bat.setup()

-- Keep the last 10 battery readings.
local history = History(bat, 10)

-- Subscribable: emits on each new entry.
history:subscribe(function(entry)
    print("New entry:", entry.percentage)
end)

-- Iterate over all buffered entries oldest to newest.
for entry in history:iter() do
    print(entry.percentage, entry.status)
end
```

## Observable

```lua
---@class Observable<K, V>
```

An Observable represents a mutable, keyed collection of individually
subscribable items: a map from keys of type `K` to items of type `V`. It emits
events when items are added or removed from the collection as well as when they
are updated. Event ids are the items' keys.

The Observable listens to its items. When an item emits new state (its own
`emit`, for example after a backend reports a change), `updates` fires for that
item's key. When an item is torn down, wherever that happens, the Observable
drops it and `removals` fires. Removing an item from an Observable does not tear
the item down: the Observable is a view of the items, not their owner.

| Method      | Description                                                                             |
| ----------- | --------------------------------------------------------------------------------------- |
| `additions` | A `KeyedEmitter` that emits a `KeyedEvent` (`.value` the item) when an item is added.   |
| `updates`   | A `KeyedEmitter` that emits a `KeyedEvent` (`.value` the item) when an item is updated. |
| `removals`  | A `KeyedEmitter` that emits a `KeyedEvent` (`.value` nil) when an item is removed.      |
| `all()`     | Return a snapshot array of all current items.                                           |
| `get(key)`  | Return the item under the given key, or `nil`.                                          |
| `iter()`    | Iterator over key value pairs.                                                          |

`additions:subscribe`/`updates:subscribe` accept `opts.debounce` (seconds), the
same option `KeyedEmitter` describes above. Debounce is per-item: timers for
different items are independent. For `additions`, any update to the item before
the window expires resets the timer, the callback fires only after the item
stops changing.

```lua
local audio = require("continuity.audio")

-- Enumerate existing inputs, then track additions and removals.
for _, input in ipairs(audio.inputs:all()) do
    print("Input:", input.state.name)
end

audio.inputs.additions:subscribe(function(event)
    print("Added:", event.value.state.name)
end)

audio.inputs.removals:subscribe(function(event)
    print("Removed:", event.id)
end)
```

**Legacy API:** `on_added(cb, opts?)`, `on_updated(cb, opts?)`,
`on_removed(cb)`, `weak_on_added(cb, opts?)`, `weak_on_updated(cb, opts?)`, and
`weak_on_removed(cb)` are deprecated equivalents of
`additions:subscribe`/`updates:subscribe`/`removals:subscribe` and their
`weak_subscribe` forms, with the leading `id` argument dropped from the
callback. They still work in **v0.4.0**, but are scheduled for removal in the
first release **>= v0.5.0**.

### Transformations

Observables support functional transformations that return a new Observable
derived from the original. The derived observable stays in sync automatically.
Every function you pass receives the item's key and value, `fn(key, value)`.

| Method                  | Description                                                                                                                              |
| ----------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `map(fn)`               | Map each item to `fn(key, value)`, under the same key. Returning `nil` leaves the key out.                                               |
| `flatmap(fn)`           | Map each item to a table of entries, `fn(key, value) -> { [new_key] = new_value }`, flattened into one Observable.                       |
| `filter(predicate)`     | Keep the items for which `predicate(key, value)` returns true.                                                                           |
| `group_by(fn)`          | Return an Observable of `Group` handles keyed by `fn(key, value)`. A group emits when its membership changes, not when a member updates. |
| `unique(fn, strategy?)` | Show one item per value of `fn(key, value)`; `strategy` controls which item is shown (`"first"`, `"last"`, `"recent"`).                  |

**Keys.** An item keeps its key from the moment it is added until it is removed;
a change of key is always a removal followed by an addition.

- `map` keeps each item's key.
- `flatmap` takes keys from the table its function returns. It calls the
  function again on every update, adding and removing keys as the table changes,
  so it can also re-key items from their state. Two items producing the same key
  is an error. Consider using `group_by` or `unique` when items can legitimately
  share one.

**Plain values.** When the function returns a table that is neither
`Subscribable` nor `Removable`, such as `{ state = ... }`, the table is wrapped
with the `Subscribable + Removable` mixin. Results must be tables (or `nil`);
numbers, strings and booleans are not supported. The transformation owns that
wrapper: it calls the function again on each update, emits the new `state` onto
the wrapper, and tears the wrapper down when its key leaves.

**Mapped Subscribables.** A map function that returns a `Subscribable` is only
run once, on addition, for the life of the key. The mapped `Subscribable` is
watched for updates independently of upstream updates, so the transformation
reports its changes as they happen. If it is `Removable` and torn down
elsewhere, its key is removed, and comes back on the item's next update.
`flatmap` still calls its function on every update to learn which keys exist,
but for a key that already holds a `Subscribable` it keeps that one and discards
the new value.

```lua
-- Built once per input; `levels` updates whenever an input's level does.
local levels = audio.inputs:map(function(_, input)
    return input:map(function(state)
        return state.level
    end)
end)
```

The transformation never emits onto or tears down a `Subscribable` it did not
create. Whatever the function builds belongs to the function, including cleaning
it up.

**`unique` strategies:** when several items share the same value of `fn`, the
strategy controls which one is shown. The shown item keeps its own key, so the
view's keys are the original keys.

| Strategy            | Description                                                                                                                      |
| ------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| `"first"` (default) | The first item added for a value is shown. Later items are tracked but stay hidden until the shown item is removed.              |
| `"last"`            | The most recently added item for a value is shown. Adding a new item with the same value immediately shows the newcomer instead. |
| `"recent"`          | Like `"last"`, but an update to any item in the group also shows that item.                                                      |

When the shown item changes, the view fires `removals` for the previous item's
key, then `additions` for the new one. `updates` fires only when the shown item
itself updates.

```lua
local media = require("continuity.media")

-- Only sources that are actively playing.
local playing = media.sources:filter(function(_, source)
    return source.state.status == "playing"
end)

playing.additions:subscribe(function(event)
	local id, source = event.id, event.value
    print("Now playing:", source.state.title)
end)
```

### Removable

Removable is a mixin that describes an entity that is transient. It allows
subscribing to the event that fires at the end of its lifecycle, when it is torn
down (for example, when the device an audio input represents disappears),
without needing to filter `Observable.removals` by key. Every `Observable`
holding the item drops it at the same moment.

| Method    | Description                                                                      |
| --------- | -------------------------------------------------------------------------------- |
| `removal` | An `Emitter` firing at most once, with no argument, when this item is torn down. |

```lua
audio.inputs.additions:subscribe(function(event)
	local id, input = event.id, event.value
    print("Input added")
    -- Fires once when this specific input disappears.
    input.removal:subscribe(function()
        print("Input removed")
    end)
end)
```

**Legacy API:** `on_removed(cb)` and `weak_on_removed(cb)` are deprecated
equivalents of `removal:subscribe` and `removal:weak_subscribe`. They still work
in **v0.4.0**, but are scheduled for removal in the first release **>= v0.5.0**.

## Controllable

Controllable is a mixin that describes an entity that is actionable, that is,
that a user can act on it. Where `Subscribable` emits whenever state changes for
any reason, `actions` emit only when a control action was taken, such as after
`set_perc`, `toggle_mute`, or `set_port` on an audio handle, even if that action
did not result in a change of state (EG volume increase while at max volume). A
volume OSD that should appear only when the user actively changes the volume can
subscribe to `actions` instead of `subscribe`.

| Method    | Description                                                    |
| --------- | -------------------------------------------------------------- |
| `actions` | An `Emitter` firing the handle's state after a control action. |

`actions:subscribe` accepts `opts.debounce` (seconds), the same option
`Emitter`/`Subscribable` describe above: it coalesces rapid control actions so
the callback fires once after the given duration with no further actions. Useful
for rate-limiting OSD redraws when controls are invoked in quick succession.

```lua
local naughty = require("naughty")
local audio = require("continuity.audio")

-- Show an OSD whenever the user adjusts the volume, not on every state change.
audio.Volume.actions:subscribe(function(state)
    naughty.notification({
        message = string.format("Volume: %d%%", state.level),
    })
end)
```

**Legacy API:** `on_control(cb, opts?)`, `weak_on_control(cb, opts?)`, and
`control_event(state)` are deprecated equivalents of `actions:subscribe`,
`actions:weak_subscribe`, and `actions:emit`. They still work in **v0.4.0**, but
are scheduled for removal in the first release **>= v0.5.0** — new code should
use `actions` directly.

## Scope

Scope is a utility class for grouping subscriptions and AwesomeWM signal
connections so they can be disposed together. A Scope is callable: calling it
with an unsub function registers that function for cleanup. Scope holds strong
references to all registered unsub functions, but auto-disposes via `__gc` (or
`newproxy`) when the Scope itself is garbage collected.

| Method                                    | Description                                                             |
| ----------------------------------------- | ----------------------------------------------------------------------- |
| `Scope()`                                 | Create a new Scope.                                                     |
| `scope(unsub)`                            | Register an unsub function for cleanup on dispose.                      |
| `connect_signal(source, signal, cb)`      | Connect an AwesomeWM signal and register the disconnection for cleanup. |
| `weak_connect_signal(source, signal, cb)` | Same as `connect_signal` using a weak signal connection.                |
| `dispose()`                               | Fire all registered unsub functions and clear the scope.                |

```lua
local Scope = require("continuity.util.scope")
local audio = require("continuity.audio")

local scope = Scope()

-- Register subscriptions through the scope.
scope(audio.Volume:subscribe(function(state)
    print("Volume:", state.level)
end))

scope(audio.inputs.additions:subscribe(function(event)
	local id, input = event.id, event.value
    print("Input added:", input.state.name)
end))

-- Clean up all subscriptions at once.
scope:dispose()
```

Because Scope auto-disposes when collected, subscriptions can be tied to the
lifetime of an AwesomeWM object by storing the Scope on that object. When the
object is collected the Scope is collected with it, cleaning up all
subscriptions automatically with no explicit `dispose` call required.

```lua
local function make_volume_popup()
    local widget = wibox.widget.textbox()
    local scope  = Scope()
    local popup  = awful.popup { widget = widget, ... }

    scope(audio.Volume:subscribe(function(state)
        popup.widget:set_markup(tostring(state.level))
    end))

    -- Anchor the scope to the popup so it lives exactly as long as the popup.
    -- Without this, scope would be eligible for collection immediately after
    -- make_volume_popup returns, disposing the subscriptions too early.
    popup._scope = scope

    return popup
end
```

## Weak Subscriptions

Every `weak_subscribe`, be it on `Emitter`, `Subscribable`, `KeyedEmitter`, or
any attribute built on them (`removal`, `actions`, `additions`, `updates`,
`removals`) — works the same way: the callback is stored as a key in a weak
table (`__mode = "k"`), so it can be collected if nothing else holds a reference
to it. The returned unsub function captures the callback in its closure,
creating its own strong reference. The deprecated
`weak_on_added`/`weak_on_updated`/`weak_on_removed`/`weak_on_control` shims (see
each class's "Legacy API" note above) delegate to the same mechanism.

This means a weak subscription stays alive as long as **either** the unsub
function or the callback itself is strongly held. Only when both are released
can the callback be collected and the subscription silently dropped.

```lua
local cb = function(state) print(state.level) end

-- Both of these keep the subscription alive:
local unsub = audio.Volume:weak_subscribe(cb)  -- unsub holds cb via closure
cb = nil        -- dropping cb; unsub still holds it
unsub = nil     -- now both are gone; subscription is eligible for collection
```

This differs from AwesomeWM's `weak_connect_signal`, which also auto-disconnects
when the callback is collected but does not return an unsub function, explicit
cleanup requires calling `disconnect_signal` by name. Continuity always returns
an unsub, so explicit and automatic cleanup coexist naturally.

The idiomatic pattern is to store the unsub on the owning object. Because the
unsub holds the callback strongly, the subscription stays alive as long as the
object does. When the object is collected the unsub is released, the callback
becomes unreachable, and the weak subscription is silently dropped, no explicit
teardown required. Storing the unsub also enables an idempotent `stop`/`start`
lifecycle when needed:

```lua
function MyInstance.new()
    return {
        start = function(self)
            if self._unsub then return end
            -- self._unsub holds the callback strongly via closure,
            -- keeping the subscription alive as long as self is alive.
            -- Use Scope to bundle multiple subscriptions the same way.
            self._unsub = audio.Volume:weak_subscribe(function(state) ... end)
        end,
        stop = function(self)
            if not self._unsub then return end
            self._unsub()
            self._unsub = nil
        end,
    }
end
```

When no explicit start/stop is needed, storing the unsub directly allows
anonymous callbacks, something `weak_connect_signal` cannot do since it requires
a strong reference to the callback to be kept alive.

```lua
-- Continuity: anonymous callback, subscription lifetime tied to the object.
local instance = {
    _unsub = audio.Volume:weak_subscribe(function(state) ... end)
}
```

The equivalent AwesomeWM pattern requires keeping a strong reference to the
callback to prevent it from being garbage collected:

```lua
-- Also works in Continuity:
local cb = function(state) ... end
audio.Volume:weak_subscribe("property::state", cb)
local instance = {
    _cb = cb
}
```
