--!strict

local is_roblox = typeof(game) == "Instance"

local run_service: RunService? = nil
local http_service: HttpService? = nil
local collection_service: CollectionService? = nil
local data_store_service: DataStoreService? = nil

if is_roblox then
	run_service = game:GetService("RunService")
	http_service = game:GetService("HttpService")
	collection_service = game:GetService("CollectionService")
	data_store_service = game:GetService("DataStoreService")
end

local MODULE_NAME = if is_roblox then script.Name else "PromiseMe"

local DEFAULT_DEBUG_MODE = false 

local DEFAULT_MICROTASK_BURST_LIMIT = 10_000
local DEFAULT_MICROTASK_QUEUE_LIMIT: number? = nil

local DEFAULT_MAP_CONCURRENCY = 16
local DEFAULT_MAP_MAX_CONCURRENCY = 64

local DEFAULT_SINGLEFLIGHT_MAX_ENTRIES = 1024

local DEFAULT_HTTP_MAX_URL_LEN = 2048
local DEFAULT_HTTP_MAX_BODY_BYTES = 1_000_000
local DEFAULT_HTTP_MAX_HEADER_BYTES = 64_000

local DEFAULT_REMOTE_MAX_DEPTH = 4
local DEFAULT_REMOTE_MAX_ITEMS = 256
local DEFAULT_REMOTE_MAX_STRING_LEN = 4096
local DEFAULT_REMOTE_MAX_REQUEST_ID_LEN = 64
local DEFAULT_REMOTE_MAX_ACTION_LEN = 64
local DEFAULT_REMOTE_MAX_IN_FLIGHT_PER_PLAYER = 8
local DEFAULT_REMOTE_MAX_IN_FLIGHT_PER_REMOTE = 256

local DEFAULT_WATCHDOG_SECONDS: number? = nil

export type Callback = (...any) -> ()
export type ProgressHandler = (any) -> ()
export type PromiseStatus = "pending" | "fulfilled" | "rejected" | "cancelled"

export type Packed = {
	n: number,
	[number]: any,
}

export type PromiseLike<T> = {
	and_then: (self: any, on_fulfilled: ((T) -> any)?, on_rejected: ((any) -> any)?) -> any,
}

export type ErrorKind =
	"ExecutionError"
	| "AlreadyCancelled"
	| "NotResolvedInTime"
	| "TimedOut"
	| "DeadlineExceeded"
	| "CancellationError"
	| "TypeError"
	| "AggregateError"
	| "Overloaded"
	| "RateLimited"
	| "HTTPError"
	| "DataStoreError"
	| "RemoteError"
	| "ValidationError"

export type ErrorObject = {
	_isError: true,
	kind: ErrorKind,
	code: string?,
	is_transient: boolean?,
	tags: { [string]: string }?,
	error: string,
	trace: string?,
	context: any?,
	parent: ErrorObject?,
	created_tick: number,
}

export type PromiseOptions = {
	on_cancel: ((any?) -> ())?,
	disable_unhandled_rejection: boolean?,
	parent: any?,
	context: any?,
	deadline_at: number?,
	token: any?,
}

export type SettledResult<T> =
	{ status: "fulfilled", value: T }
	| { status: "rejected", reason: any }
	| { status: "cancelled", reason: any }

export type RetryOptions = {
	attempts: number?,
	delay_seconds: number?,
	backoff: number?,
	max_delay_seconds: number?,
	should_retry: ((any, number) -> boolean)?,
}

export type DataStoreWrapper = {
	get: (key: string) -> PromiseMe<any>,
	set: (key: string, value: any) -> PromiseMe<any>,
	update: (key: string, transform: (any?) -> any) -> PromiseMe<any>,
}

export type Scheduler = {
	now: () -> number,
	defer: (Callback, ...any) -> (),
	spawn: (Callback, ...any) -> (),
	delay: (number, Callback, ...any) -> thread,
	cancel: (thread) -> (),
}

export type LifecycleHooks = {
	on_create: ((any, any?) -> ())?,
	on_settle: ((any, PromiseStatus, any?, any?) -> ())?,
	on_unhandled_rejection: ((any, any?) -> ())?,
	on_microtask_flush: (({ processed: number, remaining: number, depth: number }, any?) -> ())?,
}

export type ConfigureOptions = {
	debug_mode: boolean?,
	microtask_burst_limit: number?,
	microtask_queue_limit: number?,
	map_default_concurrency: number?,
	map_max_concurrency: number?,
	singleflight_max_entries: number?,
	watchdog_seconds: number?,

	allow_datastore: boolean?,
	unhandled_rejection_handler: ((any, any) -> ())?,

	retry_impl: ((fn: () -> any, options: RetryOptions?) -> any)?,

	scheduler: Scheduler?,
	hooks: LifecycleHooks?,

	http_domain_allowlist: { [string]: true }?,
	http_max_url_len: number?,
	http_max_body_bytes: number?,
	http_max_header_bytes: number?,

	remote_max_depth: number?,
	remote_max_items: number?,
	remote_max_string_len: number?,
	remote_max_in_flight_per_player: number?,
	remote_max_in_flight_per_remote: number?,
	remote_rate_limiter: ((action: string, player_user_id: number) -> boolean)?,
}

export type Result<T> = { ok: boolean, value: T?, reason: any? }

export type RemoteResponse = {
	success: boolean,
	code: string,
	request_id: string,
	server_time: number?,
	data: any?,
	message: string?,
}

export type RemoteRequest = {
	request_id: string,
	action: string,
	data: any?,
}

export type CancelToken = {
	cancel: (self: CancelToken, reason: any?) -> (),
	is_cancelled: (self: CancelToken) -> boolean,
	reason: (self: CancelToken) -> any?,
	on_cancel: (self: CancelToken, fn: (any?) -> ()) -> (() -> ()),

	__tostring: (self: CancelToken) -> string,
}

export type Scope = {
	add_cleanup: (self: Scope, fn: () -> ()) -> (),
	add_connection: (self: Scope, conn: RBXScriptConnection) -> (),
	add_promise: (self: Scope, p: any) -> (),
	close: (self: Scope, reason: any?) -> (),
}

export type PromiseMe<T> = {
	_state: PromiseStatus,
	_value: T?,
	_reason: any,

	and_then: <U>(
		self: PromiseMe<T>,
		on_fulfilled: ((T) -> U | PromiseLike<U>)?,
		on_rejected: ((any) -> any)?,
		on_progress: ProgressHandler?
	) -> PromiseMe<U>,

	catch: <U>(self: PromiseMe<T>, on_rejected: (any) -> U | PromiseLike<U>) -> PromiseMe<U>,
	finally: (self: PromiseMe<T>, on_finally: () -> ()) -> PromiseMe<T>,

	await: (self: PromiseMe<T>, timeout: number?) -> T,
	await_result: (self: PromiseMe<T>, timeout: number?) -> (boolean, T?, any),

	cancel: (self: PromiseMe<T>, reason: any?) -> (),
	report_progress: (self: PromiseMe<T>, progress: any) -> (),

	tap: (self: PromiseMe<T>, on_fulfilled: (T) -> ()) -> PromiseMe<T>,
	tap_error: (self: PromiseMe<T>, on_rejected: ((any) -> ()) | ((any) -> any)) -> PromiseMe<T>,
	timeout: (self: PromiseMe<T>, seconds: number) -> PromiseMe<T>,
	deadline: (self: PromiseMe<T>, seconds: number) -> PromiseMe<T>,

	status: (self: PromiseMe<T>) -> PromiseStatus,
	context: (self: PromiseMe<T>) -> any?,
	with_context: (self: PromiseMe<T>, ctx: any?) -> PromiseMe<T>,

	__tostring: (self: PromiseMe<T>) -> string,
}

local function pack_tuple(...: any): Packed
	return table.pack(...)
end

local function pack_tail(packed: Packed): Packed
	local n = packed.n - 1
	local out: any = table.create(math.max(0, n))
	out.n = math.max(0, n)
	for i = 1, out.n do
		out[i] = packed[i + 1]
	end
	return out :: Packed
end

local function safe_tostring(obj: any): string
	local t = type(obj)
	if t == "string" then
		return obj
	end
	if t == "number" or t == "boolean" or t == "nil" then
		return tostring(obj)
	end
	if t == "table" then
		local mt = getmetatable(obj)
		if mt and mt.__tostring then
			return tostring(obj)
		end
		return "table:" .. tostring(obj):sub(8)
	end
	return tostring(obj)
end

local function set_weak_key_table(): { [any]: true }
	return setmetatable({}, { __mode = "k" })
end

local function set_weak_value_table<T>(): { [any]: T }
	return setmetatable({}, { __mode = "v" })
end

local function parse_url_host(url: string): string?
	local host = string.match(url, "^https?://([^/%?#]+)")
	return host
end

local function approx_string_bytes(s: string): number
	return #s
end

local function clamp_int(n: number, min_v: number, max_v: number): number
	if n ~= n then
		return min_v
	end
	n = math.floor(n)
	if n < min_v then
		return min_v
	end
	if n > max_v then
		return max_v
	end
	return n
end

local function make_default_scheduler(): Scheduler
	if not is_roblox then
		error("[" .. MODULE_NAME .. "] scheduler requires Roblox task library")
	end

	local function now(): number
		return os.clock()
	end

	local function defer(fn: Callback, ...: any)
		task.defer(fn, ...)
	end

	local function spawn(fn: Callback, ...: any)
		task.spawn(fn, ...)
	end

	local function delay(seconds: number, fn: Callback, ...: any): thread
		return task.delay(seconds, fn, ...)
	end

	local function cancel(th: thread)
		task.cancel(th)
	end

	return {
		now = now,
		defer = defer,
		spawn = spawn,
		delay = delay,
		cancel = cancel,
	}
end

local function build_impl(initial: ConfigureOptions?)
	local PromiseMeImpl = {}

	PromiseMeImpl.__index = PromiseMeImpl
	PromiseMeImpl.className = "PromiseMeModule"

	local debug_mode = DEFAULT_DEBUG_MODE

	local microtask_burst_limit = DEFAULT_MICROTASK_BURST_LIMIT
	local microtask_queue_limit = DEFAULT_MICROTASK_QUEUE_LIMIT

	local map_default_concurrency = DEFAULT_MAP_CONCURRENCY
	local map_max_concurrency = DEFAULT_MAP_MAX_CONCURRENCY

	local singleflight_max_entries = DEFAULT_SINGLEFLIGHT_MAX_ENTRIES

	local allow_datastore = false
	local unhandled_rejection_handler: ((any, any) -> ())? = nil
	local retry_impl: ((fn: () -> any, options: RetryOptions?) -> any)? = nil

	local scheduler: Scheduler = if is_roblox then make_default_scheduler() else error("scheduler unavailable")
	local hooks: LifecycleHooks = {}

	local http_domain_allowlist: { [string]: true }? = nil
	local http_max_url_len = DEFAULT_HTTP_MAX_URL_LEN
	local http_max_body_bytes = DEFAULT_HTTP_MAX_BODY_BYTES
	local http_max_header_bytes = DEFAULT_HTTP_MAX_HEADER_BYTES

	local remote_max_depth = DEFAULT_REMOTE_MAX_DEPTH
	local remote_max_items = DEFAULT_REMOTE_MAX_ITEMS
	local remote_max_string_len = DEFAULT_REMOTE_MAX_STRING_LEN
	local remote_max_in_flight_per_player = DEFAULT_REMOTE_MAX_IN_FLIGHT_PER_PLAYER
	local remote_max_in_flight_per_remote = DEFAULT_REMOTE_MAX_IN_FLIGHT_PER_REMOTE
	local remote_rate_limiter: ((action: string, player_user_id: number) -> boolean)? = nil

	local watchdog_seconds = DEFAULT_WATCHDOG_SECONDS

	local function capture_stack(label: string, level: number): string?
		if not debug_mode then
			return nil
		end
		return debug.traceback(label, level)
	end

	local function safe_warn(msg: string)
		if debug_mode then
			warn(msg)
		end
	end

	local function safe_hook(fn: any, ...: any)
		if type(fn) ~= "function" then
			return
		end
		local ok, err = pcall(fn, ...)
		if not ok then
			safe_warn("[" .. MODULE_NAME .. "] hook error: " .. tostring(err))
		end
	end

	local function make_request_id(): string
		if is_roblox and http_service ~= nil then
			local ok, guid = pcall(function()
				return (http_service :: any):GenerateGUID(false)
			end)
			if ok and type(guid) == "string" then
				return guid
			end
		end
		return tostring({}):sub(8)
	end

	local function format_value(value: any, depth: number?): string
		local d = depth or 0
		if d >= 2 then
			return safe_tostring(value)
		end

		if type(value) == "table" then
			local mt = getmetatable(value)
			if mt and (mt :: any).className == "PromiseMe" then
				local p = value :: any
				return string.format("PromiseMe(%s)", tostring(p._state))
			end

			local parts = table.create(6)
			local n = 0
			for k, v in pairs(value) do
				if type(k) == "string" and k:sub(1, 1) ~= "_" then
					n += 1
					if n > 6 then
						break
					end
					table.insert(parts, string.format("%s=%s", k, format_value(v, d + 1)))
				end
			end
			return "{" .. table.concat(parts, ", ") .. (n > 6 and ", …" or "") .. "}"
		end

		return safe_tostring(value)
	end

	local Error = {}
	Error.__index = Error

	function Error.new(
		options: {
			error: any,
			kind: ErrorKind,
			code: string?,
			is_transient: boolean?,
			tags: { [string]: string }?,
			trace: string?,
			context: any?,
		}?,
		parent: ErrorObject?
	): ErrorObject
		local opt = options
			or {
				error = "Unknown error",
				kind = "ExecutionError" :: ErrorKind,
				code = "unknown",
				is_transient = false,
				tags = nil,
				trace = nil,
				context = nil,
			}

		local err_obj: ErrorObject = setmetatable({
			_isError = true,
			error = tostring(opt.error),
			trace = opt.trace,
			context = opt.context,
			kind = opt.kind,
			code = opt.code,
			is_transient = opt.is_transient,
			tags = opt.tags,
			parent = parent,
			created_tick = scheduler.now(),
		}, Error) :: any

		return err_obj
	end

	function Error.is(anything: any): boolean
		return type(anything) == "table" and (anything :: any)._isError == true
	end

	function Error.is_kind(anything: any, kind: ErrorKind): boolean
		return Error.is(anything) and (anything :: any).kind == kind
	end

	function Error:extend(options: { error: any, kind: ErrorKind, code: string?, is_transient: boolean?, tags: { [string]: string }?, trace: string?, context: any? }?): ErrorObject
		local self_any = self :: any
		local opt = options
			or {
				error = self_any.error,
				kind = self_any.kind,
				code = self_any.code,
				is_transient = self_any.is_transient,
				tags = self_any.tags,
				trace = self_any.trace,
				context = self_any.context,
			}
		opt.kind = opt.kind or self_any.kind
		return Error.new(opt, self_any :: ErrorObject)
	end

	function Error:__tostring(): string
		local lines = { string.format("-- Error(%s/%s) --", tostring((self :: any).kind), tostring((self :: any).code)) }
		local cur: any = self
		local i = 0
		while cur and i < 8 do
			i += 1
			local header = cur.trace or cur.error
			if cur.context ~= nil then
				table.insert(lines, tostring(header) .. "\n" .. tostring(cur.context))
			else
				table.insert(lines, tostring(header))
			end
			cur = cur.parent
		end
		return table.concat(lines, "\n")
	end

	local function make_error(kind: ErrorKind, code: string, err: any, is_transient: boolean?, context: any?): ErrorObject
		return Error.new({
			kind = kind,
			code = code,
			is_transient = is_transient or false,
			error = err,
			trace = capture_stack("", 5),
			context = context,
			tags = nil,
		})
	end

	local function make_cancellation_error(): ErrorObject
		return make_error("CancellationError", "promise_cancelled", "Promise was cancelled", false, nil)
	end

	local function make_timeout_error(): ErrorObject
		return make_error("TimedOut", "timed_out", "Operation timed out", true, nil)
	end

	local function make_deadline_error(): ErrorObject
		return make_error("DeadlineExceeded", "deadline_exceeded", "Deadline exceeded", true, nil)
	end

	local function make_type_error(message: string): ErrorObject
		return make_error("TypeError", "type_error", message, false, nil)
	end

	local function make_execution_error(err: any): ErrorObject
		return make_error("ExecutionError", "execution_error", err, false, nil)
	end

	local function make_overloaded_error(message: string): ErrorObject
		return make_error("Overloaded", "overloaded", message, true, nil)
	end

	local function make_rate_limited_error(message: string): ErrorObject
		return make_error("RateLimited", "rate_limited", message, true, nil)
	end

	local function make_validation_error(message: string, context: any?): ErrorObject
		return make_error("ValidationError", "validation_error", message, false, context)
	end

	local function make_aggregate_error(context: any, message: string?): ErrorObject
		return Error.new({
			kind = "AggregateError",
			code = "aggregate_error",
			is_transient = false,
			tags = nil,
			error = message or "Multiple errors occurred",
			trace = capture_stack("", 5),
			context = context,
		})
	end

	local CancelTokenImpl = {}
	CancelTokenImpl.__index = CancelTokenImpl
	CancelTokenImpl.className = "CancelToken"

	function CancelTokenImpl.new(): CancelToken
		local self: any = setmetatable({}, CancelTokenImpl)
		self._cancelled = false
		self._reason = nil
		self._handlers = table.create(0)
		return self :: CancelToken
	end

	function CancelTokenImpl:is_cancelled(): boolean
		return (self :: any)._cancelled == true
	end

	function CancelTokenImpl:reason(): any?
		return (self :: any)._reason
	end

	function CancelTokenImpl:on_cancel(fn: (any?) -> ()): (() -> ())
		if type(fn) ~= "function" then
			return function() end
		end
		local self_any = self :: any
		if self_any._cancelled then
			pcall(fn, self_any._reason)
			return function() end
		end
		table.insert(self_any._handlers, fn)
		local active = true
		return function()
			if not active then
				return
			end
			active = false
			for i = #self_any._handlers, 1, -1 do
				if self_any._handlers[i] == fn then
					table.remove(self_any._handlers, i)
					break
				end
			end
		end
	end

	function CancelTokenImpl:cancel(reason: any?)
		local self_any = self :: any
		if self_any._cancelled then
			return
		end
		self_any._cancelled = true
		self_any._reason = reason or make_cancellation_error()
		local handlers = self_any._handlers
		self_any._handlers = table.create(0)
		for i = 1, #handlers do
			pcall(handlers[i], self_any._reason)
		end
	end

	function CancelTokenImpl:__tostring(): string
		return "CancelToken(" .. tostring((self :: any)._cancelled) .. ")"
	end

	local ScopeImpl = {}
	ScopeImpl.__index = ScopeImpl
	ScopeImpl.className = "Scope"

	function ScopeImpl.new(): Scope
		local self: any = setmetatable({}, ScopeImpl)
		self._cleanups = table.create(0)
		self._connections = table.create(0)
		self._promises = table.create(0)
		self._closed = false
		return self :: Scope
	end

	function ScopeImpl:add_cleanup(fn: () -> ())
		local self_any = self :: any
		if self_any._closed then
			pcall(fn)
			return
		end
		table.insert(self_any._cleanups, fn)
	end

	function ScopeImpl:add_connection(conn: RBXScriptConnection)
		local self_any = self :: any
		if self_any._closed then
			if conn.Connected then
				conn:Disconnect()
			end
			return
		end
		table.insert(self_any._connections, conn)
	end

	function ScopeImpl:add_promise(p: any)
		local self_any = self :: any
		if self_any._closed then
			if type(p) == "table" and type((p :: any).cancel) == "function" then
				(p :: any):cancel(make_cancellation_error())
			end
			return
		end
		table.insert(self_any._promises, p)
	end

	function ScopeImpl:close(reason: any?)
		local self_any = self :: any
		if self_any._closed then
			return
		end
		self_any._closed = true

		local conns = self_any._connections
		self_any._connections = table.create(0)
		for i = 1, #conns do
			local conn = conns[i]
			if conn and conn.Connected then
				conn:Disconnect()
			end
		end

		local promises = self_any._promises
		self_any._promises = table.create(0)
		for i = 1, #promises do
			local p = promises[i]
			if type(p) == "table" and type((p :: any).cancel) == "function" then
				(p :: any):cancel(reason or make_cancellation_error())
			end
		end

		local cleanups = self_any._cleanups
		self_any._cleanups = table.create(0)
		for i = #cleanups, 1, -1 do
			pcall(cleanups[i])
		end
	end

	type Microtask = { fn: Callback, args: Packed }

	local micro_queue: { [number]: Microtask } = table.create(64)
	local micro_head = 1
	local micro_tail = 0
	local micro_scheduled = false
	local micro_overflow_warned = false

	local function micro_depth(): number
		if micro_tail < micro_head then
			return 0
		end
		return micro_tail - micro_head + 1
	end

	local function flush_microtasks()
		micro_scheduled = false

		local processed = 0
		while micro_head <= micro_tail do
			processed += 1
			local item = micro_queue[micro_head]
			micro_queue[micro_head] = nil
			micro_head += 1

			if item ~= nil then
				local ok, err = pcall(item.fn, table.unpack(item.args, 1, item.args.n))
				if not ok then
					safe_warn("[" .. MODULE_NAME .. "] microtask error: " .. tostring(err))
				end
			end

			if processed >= microtask_burst_limit then
				break
			end
		end

		if micro_head > micro_tail then
			micro_head = 1
			micro_tail = 0
		end

		safe_hook(hooks.on_microtask_flush, { processed = processed, remaining = math.max(0, micro_tail - micro_head + 1), depth = micro_depth() }, nil)

		if micro_head <= micro_tail and not micro_scheduled then
			micro_scheduled = true
			scheduler.defer(flush_microtasks)
		end
	end

	local function defer_micro(fn: Callback, ...: any)
		micro_tail += 1
		micro_queue[micro_tail] = { fn = fn, args = table.pack(...) }

		if microtask_queue_limit ~= nil and micro_depth() > microtask_queue_limit then
			flush_microtasks()
			if microtask_queue_limit ~= nil and micro_depth() > microtask_queue_limit then
				if not micro_overflow_warned then
					micro_overflow_warned = true
					safe_warn("[" .. MODULE_NAME .. "] microtask queue overflow; dropping microtasks")
				end
				micro_queue[micro_tail] = nil
				micro_tail -= 1
				return
			end
		end

		if not micro_scheduled then
			micro_scheduled = true
			scheduler.defer(flush_microtasks)
		end
	end

	local active_promises: { [any]: any } = setmetatable({}, { __mode = "k" })
	local promise_metrics = {
		created = 0,
		resolved = 0,
		rejected = 0,
		cancelled = 0,
	}

	local function count_weak_keys(t: { [any]: any }): number
		local c = 0
		for _ in pairs(t) do
			c += 1
		end
		return c
	end

	local function track_created(p: any)
		promise_metrics.created += 1
		if debug_mode then
			active_promises[p] = {
				created = scheduler.now(),
				stack = capture_stack("Promise created", 7),
			}
		end
		safe_hook(hooks.on_create, p, (p :: any)._context)
	end

	local function track_settled(p: any, status: PromiseStatus)
		if status == "fulfilled" then
			promise_metrics.resolved += 1
		elseif status == "rejected" then
			promise_metrics.rejected += 1
		elseif status == "cancelled" then
			promise_metrics.cancelled += 1
		end

		if debug_mode then
			active_promises[p] = nil
		end

		local payload: any = nil
		if status == "fulfilled" then
			payload = (p :: any)._value
		else
			payload = (p :: any)._reason
		end
		safe_hook(hooks.on_settle, p, status, payload, (p :: any)._context)
	end

	local function is_promise(value: any, promise_mt: any): boolean
		return type(value) == "table" and getmetatable(value) == promise_mt
	end

	local function is_promise_like(value: any): boolean
		return type(value) == "table" and type((value :: any).and_then) == "function"
	end

	local function validate_payload(value: any, depth: number, visited: { [table]: true }): (boolean, string)
		if depth > remote_max_depth then
			return false, "payload_depth_exceeded"
		end

		local tv = typeof(value)
		if tv == "Instance" then
			return false, "instances_not_allowed"
		end

		if type(value) == "string" then
			if #value > remote_max_string_len then
				return false, "string_too_large"
			end
			return true, ""
		end

		if type(value) ~= "table" then
			return true, ""
		end

		if visited[value] then
			return false, "cyclic_table_not_allowed"
		end
		visited[value] = true

		local n = 0
		for k, v in pairs(value :: any) do
			n += 1
			if n > remote_max_items then
				return false, "table_too_large"
			end

			local ok_k, why_k = validate_payload(k, depth + 1, visited)
			if not ok_k then
				return false, why_k
			end

			local ok_v, why_v = validate_payload(v, depth + 1, visited)
			if not ok_v then
				return false, why_v
			end
		end

		visited[value] = nil
		return true, ""
	end

	type CallbackRecord = {
		next_promise: any,
		on_fulfilled: ((any) -> ())?,
		on_rejected: ((any) -> ())?,
	}

	local PromiseMePromise = {}
	PromiseMePromise.__index = PromiseMePromise
	PromiseMePromise.className = "PromiseMe"

	PromiseMeImpl.Status = {
		Pending = "pending" :: PromiseStatus,
		Fulfilled = "fulfilled" :: PromiseStatus,
		Rejected = "rejected" :: PromiseStatus,
		Cancelled = "cancelled" :: PromiseStatus,
	}

	local function apply_deadline(self_any: any)
		if self_any._state ~= "pending" then
			return
		end
		local deadline_at: number? = self_any._deadline_at
		if deadline_at == nil then
			return
		end
		if self_any._deadline_thread ~= nil then
			return
		end

		local now_t = scheduler.now()
		local delay_s = deadline_at - now_t
		if delay_s <= 0 then
			PromiseMePromise._reject(self_any, make_deadline_error())
			return
		end

		self_any._deadline_thread = scheduler.delay(delay_s, function()
			if self_any._state ~= "pending" then
				return
			end
			PromiseMePromise._reject(self_any, make_deadline_error())
		end)
	end

	local function clear_timers(self_any: any)
		local th = self_any._deadline_thread
		if th ~= nil then
			self_any._deadline_thread = nil
			scheduler.cancel(th)
		end
		local wd = self_any._watchdog_thread
		if wd ~= nil then
			self_any._watchdog_thread = nil
			scheduler.cancel(wd)
		end
	end

	local function install_watchdog(self_any: any)
		if not debug_mode then
			return
		end
		if watchdog_seconds == nil or watchdog_seconds <= 0 then
			return
		end
		if self_any._watchdog_thread ~= nil then
			return
		end

		local created = scheduler.now()
		self_any._watchdog_thread = scheduler.delay(watchdog_seconds, function()
			if self_any._state ~= "pending" then
				return
			end
			local age = scheduler.now() - created
			safe_warn(string.format("[%s] watchdog: promise pending %.2fs (%s)", MODULE_NAME, age, tostring(self_any._creation_stack)))
		end)
	end

	local function create_promise<T>(options: PromiseOptions?): PromiseMe<T>
		local opt = options or {}

		local self: any = setmetatable({}, PromiseMePromise)
		self._state = "pending"
		self._value = nil
		self._reason = nil

		self._callbacks = table.create(0)
		self._progress_handlers = table.create(0)
		self._cancellation_callbacks = table.create(0)

		self._on_cancel = opt.on_cancel
		self._cancel_hook = nil

		self._unhandled_rejection = not opt.disable_unhandled_rejection
		self._consumed = false

		self._creation_stack = capture_stack("Promise created", 7)
		self._async_stack = nil

		self._parent = opt.parent
		self._consumers = set_weak_key_table()

		self._context = opt.context
		if self._context == nil and opt.parent ~= nil and type((opt.parent :: any)._context) ~= "nil" then
			self._context = (opt.parent :: any)._context
		end

		local parent_deadline: number? = nil
		if opt.parent ~= nil then
			parent_deadline = (opt.parent :: any)._deadline_at
		end

		self._deadline_at = opt.deadline_at
		if self._deadline_at == nil then
			self._deadline_at = parent_deadline
		elseif parent_deadline ~= nil and self._deadline_at > parent_deadline then
			self._deadline_at = parent_deadline
		end

		self._deadline_thread = nil
		self._watchdog_thread = nil

		self._token = opt.token

		track_created(self)
		apply_deadline(self)
		install_watchdog(self)

		return (self :: any) :: PromiseMe<T>
	end

	local function safe_run_progress(handler: ProgressHandler, progress: any)
		local ok, err = pcall(handler, progress)
		if not ok then
			safe_warn("[" .. MODULE_NAME .. "] progress handler error: " .. tostring(err))
		end
	end

	local function subscribe_cancel(p: any, on_cancel: (any?) -> ())
		if type(p) ~= "table" or getmetatable(p) ~= PromiseMePromise then
			return
		end
		if p._state == "cancelled" then
			on_cancel(p._reason)
			return
		end
		if p._state == "pending" then
			table.insert(p._cancellation_callbacks, on_cancel)
		end
	end

	local function attach_token(self_any: any)
		local token = self_any._token
		if token == nil then
			return
		end
		if type(token) ~= "table" or type((token :: any).on_cancel) ~= "function" then
			return
		end
		local unsubscribe = (token :: any):on_cancel(function(reason: any?)
			if self_any._state ~= "pending" then
				return
			end
			(self_any :: any):cancel(reason or make_cancellation_error())
		end)
		table.insert(self_any._cancellation_callbacks, function()
			pcall(unsubscribe)
		end)
	end

	local function run_executor<T>(
		self: PromiseMe<T>,
		executor: (
			resolve: (T | PromiseLike<T>) -> (),
			reject: (any) -> (),
			on_cancel_or_progress: (any) -> boolean?
		) -> (() -> ())?
	)
		local self_any = self :: any

		attach_token(self_any)

		local function resolve(value: any)
			PromiseMePromise._resolve(self_any, value)
		end

		local function reject(reason: any)
			PromiseMePromise._reject(self_any, reason)
		end

		local function on_cancel_or_progress(arg: any): boolean?
			if type(arg) == "function" then
				local cb = arg :: any
				if self_any._state == "cancelled" then
					pcall(cb, self_any._reason)
					return true
				end
				if self_any._state == "pending" then
					table.insert(self_any._cancellation_callbacks, cb)
				end
				return false
			end

			if self_any._state ~= "pending" then
				return false
			end

			for i = 1, #self_any._progress_handlers do
				local handler = self_any._progress_handlers[i]
				defer_micro(safe_run_progress, handler, arg)
			end
			return false
		end

		local ok, err = pcall(function()
			self_any._cancel_hook = executor(resolve, reject, on_cancel_or_progress)
			if debug_mode then
				self_any._async_stack = capture_stack("Async operation", 7)
			end
		end)

		if not ok then
			reject(make_execution_error(err))
		end
	end

	function PromiseMePromise._process_callbacks(self_any: any)
		local callbacks: { CallbackRecord } = self_any._callbacks
		self_any._callbacks = table.create(0)
		self_any._progress_handlers = table.create(0)
		self_any._cancellation_callbacks = table.create(0)
		self_any._consumers = set_weak_key_table()

		for i = 1, #callbacks do
			local cb = callbacks[i]
			local next_promise = cb.next_promise

			if self_any._state == "fulfilled" then
				if cb.on_fulfilled ~= nil then
					defer_micro(cb.on_fulfilled, self_any._value)
				else
					PromiseMePromise._resolve(next_promise, self_any._value)
				end
			elseif self_any._state == "rejected" then
				if cb.on_rejected ~= nil then
					defer_micro(cb.on_rejected, self_any._reason)
				else
					PromiseMePromise._reject(next_promise, self_any._reason)
				end
			elseif self_any._state == "cancelled" then
				(next_promise :: any):cancel(self_any._reason)
			end
		end
	end

	function PromiseMePromise._resolve(self_any: any, value: any)
		if self_any._state ~= "pending" then
			return
		end

		if value == self_any then
			PromiseMePromise._reject(self_any, make_type_error("Cannot resolve a promise with itself"))
			return
		end

		if is_promise(value, PromiseMePromise) then
			local p = value :: any

			if p._state == "fulfilled" then
				PromiseMePromise._resolve(self_any, p._value)
				return
			end
			if p._state == "rejected" then
				PromiseMePromise._reject(self_any, p._reason)
				return
			end
			if p._state == "cancelled" then
				(self_any :: any):cancel(p._reason)
				return
			end

			p._consumers[self_any] = true
			self_any._parent = p

			self_any._deadline_at = self_any._deadline_at or p._deadline_at
			if self_any._deadline_at ~= nil and p._deadline_at ~= nil and self_any._deadline_at > p._deadline_at then
				self_any._deadline_at = p._deadline_at
			end
			apply_deadline(self_any)

			p:and_then(function(v: any)
				PromiseMePromise._resolve(self_any, v)
			end, function(r: any)
				PromiseMePromise._reject(self_any, r)
			end)

			return
		end

		if is_promise_like(value) then
			local thenable = value :: any
			local called = false

			local function once_resolve(v: any)
				if called then
					return
				end
				called = true
				PromiseMePromise._resolve(self_any, v)
			end

			local function once_reject(r: any)
				if called then
					return
				end
				called = true
				PromiseMePromise._reject(self_any, r)
			end

			local ok, err = pcall(function()
				thenable:and_then(once_resolve, once_reject)
			end)

			if not ok then
				once_reject(make_execution_error(err))
			end
			return
		end

		self_any._state = "fulfilled"
		self_any._value = value
		clear_timers(self_any)
		PromiseMePromise._process_callbacks(self_any)
		track_settled(self_any, self_any._state)
	end

	function PromiseMePromise._reject(self_any: any, reason: any)
		if self_any._state ~= "pending" then
			return
		end

		self_any._state = "rejected"
		self_any._reason = reason

		if debug_mode and self_any._async_stack and Error.is(reason) then
			self_any._reason = (reason :: any):extend({ context = "Rejected at:\n" .. tostring(self_any._async_stack) })
		end

		clear_timers(self_any)
		PromiseMePromise._process_callbacks(self_any)
		track_settled(self_any, self_any._state)

		if self_any._unhandled_rejection and not self_any._consumed then
			scheduler.defer(function()
				if self_any._unhandled_rejection and not self_any._consumed then
					if unhandled_rejection_handler ~= nil then
						pcall(unhandled_rejection_handler :: any, self_any._reason, self_any)
						return
					end

					safe_hook(hooks.on_unhandled_rejection, self_any._reason, self_any._context)

					local msg = "[" .. MODULE_NAME .. "] Unhandled rejection: " .. format_value(self_any._reason)
					if debug_mode and self_any._creation_stack then
						msg ..= "\nCreated at:\n" .. self_any._creation_stack
					  warn(msg)
					end
				end
			end)
		end
	end

	function PromiseMeImpl.configure(opts: ConfigureOptions?)
		local o = opts or {}

		if type(o.debug_mode) == "boolean" then
			debug_mode = o.debug_mode
		end

		if type(o.microtask_burst_limit) == "number" then
			microtask_burst_limit = math.max(1, math.floor(o.microtask_burst_limit))
		end

		if type(o.microtask_queue_limit) == "number" then
			microtask_queue_limit = math.max(1, math.floor(o.microtask_queue_limit))
		elseif o.microtask_queue_limit == nil then
			microtask_queue_limit = microtask_queue_limit
		end

		if type(o.map_default_concurrency) == "number" then
			map_default_concurrency = math.max(1, math.floor(o.map_default_concurrency))
		end

		if type(o.map_max_concurrency) == "number" then
			map_max_concurrency = math.max(1, math.floor(o.map_max_concurrency))
		end

		if map_default_concurrency > map_max_concurrency then
			map_default_concurrency = map_max_concurrency
		end

		if type(o.singleflight_max_entries) == "number" then
			singleflight_max_entries = math.max(1, math.floor(o.singleflight_max_entries))
		end

		if type(o.watchdog_seconds) == "number" then
			watchdog_seconds = o.watchdog_seconds
		elseif o.watchdog_seconds == nil then
			watchdog_seconds = watchdog_seconds
		end

		if type(o.allow_datastore) == "boolean" then
			allow_datastore = o.allow_datastore
		end

		if type(o.unhandled_rejection_handler) == "function" then
			unhandled_rejection_handler = o.unhandled_rejection_handler
		end

		if type(o.retry_impl) == "function" then
			retry_impl = o.retry_impl
		end

		if type(o.scheduler) == "table" then
			local s = o.scheduler :: any
			if type(s.now) == "function" and type(s.defer) == "function" and type(s.spawn) == "function" and type(s.delay) == "function" and type(s.cancel) == "function" then
				scheduler = s :: Scheduler
			end
		end

		if type(o.hooks) == "table" then
			hooks = o.hooks :: LifecycleHooks
		end

		if type(o.http_domain_allowlist) == "table" then
			http_domain_allowlist = o.http_domain_allowlist
		end
		if type(o.http_max_url_len) == "number" then
			http_max_url_len = math.max(64, math.floor(o.http_max_url_len))
		end
		if type(o.http_max_body_bytes) == "number" then
			http_max_body_bytes = math.max(1_024, math.floor(o.http_max_body_bytes))
		end
		if type(o.http_max_header_bytes) == "number" then
			http_max_header_bytes = math.max(1_024, math.floor(o.http_max_header_bytes))
		end

		if type(o.remote_max_depth) == "number" then
			remote_max_depth = clamp_int(o.remote_max_depth, 1, 16)
		end
		if type(o.remote_max_items) == "number" then
			remote_max_items = clamp_int(o.remote_max_items, 16, 4096)
		end
		if type(o.remote_max_string_len) == "number" then
			remote_max_string_len = clamp_int(o.remote_max_string_len, 64, 65535)
		end
		if type(o.remote_max_in_flight_per_player) == "number" then
			remote_max_in_flight_per_player = clamp_int(o.remote_max_in_flight_per_player, 1, 256)
		end
		if type(o.remote_max_in_flight_per_remote) == "number" then
			remote_max_in_flight_per_remote = clamp_int(o.remote_max_in_flight_per_remote, 1, 4096)
		end
		if type(o.remote_rate_limiter) == "function" then
			remote_rate_limiter = o.remote_rate_limiter
		end
	end

	if initial ~= nil then
		PromiseMeImpl.configure(initial)
	end

	function PromiseMeImpl.create(opts: ConfigureOptions?): any
		return build_impl(opts)
	end

	function PromiseMeImpl.is(value: any): boolean
		return is_promise(value, PromiseMePromise)
	end

	function PromiseMeImpl.is_promise_like(value: any): boolean
		return is_promise_like(value)
	end

	function PromiseMeImpl.pack(...: any): Packed
		return pack_tuple(...)
	end

	function PromiseMeImpl.unpack(packed: Packed): ...any
		return table.unpack(packed, 1, packed.n)
	end

	function PromiseMeImpl.cancel_token(): CancelToken
		return CancelTokenImpl.new()
	end

	function PromiseMeImpl.scope(): Scope
		return ScopeImpl.new()
	end

	function PromiseMeImpl.with_resolvers<T>(options: PromiseOptions?): { promise: PromiseMe<T>, resolve: (any) -> (), reject: (any) -> (), cancel: (any?) -> () }
		local p = create_promise(options)
		local p_any = p :: any
		local function resolve(v: any)
			PromiseMePromise._resolve(p_any, v)
		end
		local function reject(r: any)
			PromiseMePromise._reject(p_any, r)
		end
		local function cancel(reason: any?)
			(p_any :: any):cancel(reason)
		end
		return { promise = p, resolve = resolve, reject = reject, cancel = cancel }
	end

	function PromiseMeImpl.deadline_in(seconds: number): number
		if type(seconds) ~= "number" or seconds ~= seconds then
			return scheduler.now()
		end
		return scheduler.now() + math.max(0, seconds)
	end

	function PromiseMeImpl.resolve<T>(value: T | PromiseLike<T>): PromiseMe<T>
		if is_promise(value, PromiseMePromise) then
			return value :: any
		end
		local p = create_promise(nil)
		run_executor(p, function(resolve)
			resolve(value)
			return nil
		end)
		return p
	end

	function PromiseMeImpl.reject<T>(reason: any): PromiseMe<T>
		local p = create_promise(nil)
		run_executor(p, function(_resolve, reject)
			reject(reason)
			return nil
		end)
		return p
	end

	function PromiseMeImpl.new<T>(
		executor: (
			resolve: (T | PromiseLike<T>) -> (),
			reject: (any) -> (),
			on_cancel_or_progress: (any) -> boolean?
		) -> (() -> ())?,
		options: PromiseOptions?
	): PromiseMe<T>
		local p = create_promise(options)
		run_executor(p, executor)
		return p
	end

	function PromiseMeImpl.try<T>(fn: () -> T | PromiseLike<T>, options: PromiseOptions?): PromiseMe<T>
		return PromiseMeImpl.new(function(resolve, reject)
			local ok, result = pcall(fn)
			if ok then
				resolve(result)
			else
				reject(make_execution_error(result))
			end
			return nil
		end, options)
	end

	function PromiseMeImpl.defer<T>(fn: (...any) -> T | PromiseLike<T>, ...: any): PromiseMe<T>
		local args = table.pack(...)
		local p = create_promise(nil)
		run_executor(p, function(resolve, reject)
			defer_micro(function()
				local ok, result = pcall(fn, table.unpack(args, 1, args.n))
				if ok then
					resolve(result)
				else
					reject(make_execution_error(result))
				end
			end)
			return nil
		end)
		return p
	end

	function PromiseMeImpl.wrap<T>(fn: (...any) -> T | PromiseLike<T>): (...any) -> PromiseMe<T>
		return function(...: any)
			local args = table.pack(...)
			return PromiseMeImpl.try(function()
				return fn(table.unpack(args, 1, args.n))
			end)
		end
	end

	function PromiseMeImpl.from_callback<T>(
		register: (cb: (boolean, any?) -> ()) -> (() -> ())?,
		options: PromiseOptions?
	): PromiseMe<T>
		return PromiseMeImpl.new(function(resolve, reject)
			local cleanup = register(function(ok: boolean, payload: any?)
				if ok then
					resolve(payload)
				else
					reject(payload)
				end
			end)
			return cleanup
		end, options)
	end

	function PromiseMeImpl.result<T>(p: PromiseMe<T>): PromiseMe<Result<T>>
		return PromiseMeImpl.resolve(p):and_then(function(v: any)
			return { ok = true, value = v, reason = nil }
		end, function(r: any)
			return { ok = false, value = nil, reason = r }
		end)
	end

	function PromiseMeImpl.from_result<T>(res: Result<T>): PromiseMe<T>
		if type(res) ~= "table" or type(res.ok) ~= "boolean" then
			return PromiseMeImpl.reject(make_type_error("from_result expects { ok, value?, reason? }"))
		end
		if res.ok then
			return PromiseMeImpl.resolve(res.value :: any)
		end
		return PromiseMeImpl.reject(res.reason)
	end

	function PromiseMePromise:status(): PromiseStatus
		return (self :: any)._state
	end

	function PromiseMePromise:context(): any?
		return (self :: any)._context
	end

	function PromiseMePromise:with_context(ctx: any?): PromiseMe<any>
		local parent: any = self
		local next_promise = create_promise({ parent = parent, context = ctx })
		return parent:and_then(function(v: any)
			PromiseMePromise._resolve(next_promise, v)
		end, function(r: any)
			PromiseMePromise._reject(next_promise, r)
		end)
	end

	function PromiseMePromise:cancel(reason: any?)
		local self_any = self :: any
		if self_any._state ~= "pending" then
			return
		end

		local final_reason = reason
		if final_reason == nil then
			final_reason = make_cancellation_error()
		end

		self_any._state = "cancelled"
		self_any._reason = final_reason

		clear_timers(self_any)

		local cancel_hook = self_any._cancel_hook
		self_any._cancel_hook = nil
		if type(cancel_hook) == "function" then
			pcall(cancel_hook, final_reason)
		end

		local on_cancel = self_any._on_cancel
		if type(on_cancel) == "function" then
			pcall(on_cancel, final_reason)
		end

		local cancellation_callbacks = self_any._cancellation_callbacks
		self_any._cancellation_callbacks = table.create(0)
		for i = 1, #cancellation_callbacks do
			pcall(cancellation_callbacks[i], final_reason)
		end

		local consumers = self_any._consumers
		self_any._consumers = set_weak_key_table()
		for consumer in pairs(consumers) do
			(consumer :: any):cancel(final_reason)
		end

		PromiseMePromise._process_callbacks(self_any)
		track_settled(self_any, "cancelled")
	end

	function PromiseMePromise:report_progress(progress: any)
		local self_any = self :: any
		if self_any._state ~= "pending" then
			return
		end
		for i = 1, #self_any._progress_handlers do
			local handler = self_any._progress_handlers[i]
			defer_micro(safe_run_progress, handler, progress)
		end
	end

	function PromiseMePromise:and_then(on_fulfilled: any, on_rejected: any, on_progress: any)
		local parent: any = self
		local next_promise = create_promise({ parent = parent })

		local function wrap_handler(handler: any, is_fulfilled: boolean)
			if type(handler) ~= "function" then
				return nil
			end

			return function(arg: any)
				local ok, result = pcall(handler, arg)
				if ok then
					PromiseMePromise._resolve(next_promise, result)
				else
					PromiseMePromise._reject(next_promise, make_execution_error(result))
				end
			end
		end

		local cb: CallbackRecord = {
			next_promise = next_promise,
			on_fulfilled = wrap_handler(on_fulfilled, true),
			on_rejected = wrap_handler(on_rejected, false),
		}

		if type(on_progress) == "function" then
			table.insert(parent._progress_handlers, function(progress: any)
				local ok, err = pcall(on_progress :: any, progress)
				if not ok then
					safe_warn("[" .. MODULE_NAME .. "] progress handler error: " .. tostring(err))
				end
				(next_promise :: any):report_progress(progress)
			end)
		end

		parent._consumed = true
		parent._unhandled_rejection = false
		parent._consumers[next_promise] = true

		if parent._state == "pending" then
			table.insert(parent._callbacks, cb)
		else
			defer_micro(function()
				if parent._state == "fulfilled" then
					if cb.on_fulfilled ~= nil then
						cb.on_fulfilled(parent._value)
					else
						PromiseMePromise._resolve(next_promise, parent._value)
					end
				elseif parent._state == "rejected" then
					if cb.on_rejected ~= nil then
						cb.on_rejected(parent._reason)
					else
						PromiseMePromise._reject(next_promise, parent._reason)
					end
				elseif parent._state == "cancelled" then
					(next_promise :: any):cancel(parent._reason)
				end
			end)
		end

		return next_promise
	end

	function PromiseMePromise:catch(on_rejected: any)
		return self:and_then(nil, on_rejected, nil)
	end

	function PromiseMePromise:finally(on_finally: () -> ())
		local parent: any = self
		local next_promise = create_promise({ parent = parent })

		local function run_finally_or_reject(): boolean
			local ok, err = pcall(on_finally)
			if ok then
				return true
			end
			PromiseMePromise._reject(next_promise, make_execution_error(err))
			return false
		end

		local function settle_from_parent()
			if parent._state == "fulfilled" then
				if run_finally_or_reject() then
					PromiseMePromise._resolve(next_promise, parent._value)
				end
			elseif parent._state == "rejected" then
				if run_finally_or_reject() then
					PromiseMePromise._reject(next_promise, parent._reason)
				end
			elseif parent._state == "cancelled" then
				if run_finally_or_reject() then
					(next_promise :: any):cancel(parent._reason)
				end
			end
		end

		parent._consumed = true
		parent._unhandled_rejection = false
		parent._consumers[next_promise] = true

		if parent._state == "pending" then
			table.insert(parent._callbacks, {
				next_promise = next_promise,
				on_fulfilled = function(_v: any)
					settle_from_parent()
				end,
				on_rejected = function(_r: any)
					settle_from_parent()
				end,
			})

			table.insert(parent._cancellation_callbacks, function()
				settle_from_parent()
			end)
		else
			defer_micro(settle_from_parent)
		end

		return next_promise
	end

	function PromiseMePromise:tap(on_fulfilled: (any) -> ())
		return self:and_then(function(v: any)
			on_fulfilled(v)
			return v
		end, nil, nil)
	end

	function PromiseMePromise:tap_error(on_rejected: ((any) -> ()) | ((any) -> any))
		return self:and_then(nil, function(r: any)
			(on_rejected :: any)(r)
			return PromiseMeImpl.reject(r)
		end, nil)
	end

	function PromiseMePromise:timeout(seconds: number)
		return PromiseMeImpl.race({
			self,
			PromiseMeImpl.delay(seconds):and_then(function()
				return PromiseMeImpl.reject(make_timeout_error())
			end),
		})
	end

	function PromiseMePromise:deadline(seconds: number)
		local parent: any = self
		local next_deadline = PromiseMeImpl.deadline_in(seconds)
		local next_promise = create_promise({ parent = parent, deadline_at = next_deadline })
		return parent:and_then(function(v: any)
			PromiseMePromise._resolve(next_promise, v)
		end, function(r: any)
			PromiseMePromise._reject(next_promise, r)
		end)
	end

	function PromiseMePromise:await(timeout: number?)
		local ok, value, reason = self:await_result(timeout)
		if not ok then
			error(reason)
		end
		return value :: any
	end

	function PromiseMePromise:await_result(timeout: number?): (boolean, any?, any)
		local p: any = self

		if p._state == "fulfilled" then
			return true, p._value, nil
		end
		if p._state == "rejected" then
			return false, nil, p._reason
		end
		if p._state == "cancelled" then
			return false, nil, p._reason or make_cancellation_error()
		end

		if not coroutine.isyieldable() then
			return false, nil, make_type_error("await_result() must be called from a yielding thread")
		end

		local co = coroutine.running()
		local done = false
		local timeout_thread: thread? = nil

		if timeout and timeout > 0 then
			timeout_thread = scheduler.delay(timeout, function()
				if done then
					return
				end
				done = true
				coroutine.resume(co, false, nil, make_timeout_error())
			end)
		end

		local function cleanup()
			if timeout_thread ~= nil then
				scheduler.cancel(timeout_thread)
				timeout_thread = nil
			end
		end

		table.insert(p._cancellation_callbacks, function(reason: any?)
			if done then
				return
			end
			done = true
			cleanup()
			coroutine.resume(co, false, nil, reason or p._reason or make_cancellation_error())
		end)

		p:and_then(function(v: any)
			if done then
				return
			end
			done = true
			cleanup()
			coroutine.resume(co, true, v, nil)
		end, function(r: any)
			if done then
				return
			end
			done = true
			cleanup()
			coroutine.resume(co, false, nil, r)
		end)

		local ok2, v2, r2 = coroutine.yield()
		return ok2, v2, r2
	end

	PromiseMeImpl.awaitResult = PromiseMePromise.await_result

	function PromiseMeImpl.all<T>(promises: { any }): PromiseMe<{ T }>
		local out = create_promise(nil)

		run_executor(out, function(resolve, reject)
			local count = #promises
			if count == 0 then
				resolve({})
				return nil
			end

			local results = table.create(count)
			local remaining = count
			local settled = false

			for i = 1, count do
				local p = PromiseMeImpl.resolve(promises[i])

				subscribe_cancel(p :: any, function(reason: any?)
					if settled then
						return
					end
					settled = true
					(out :: any):cancel(reason or (p :: any)._reason or make_cancellation_error())
				end)

				p:and_then(function(v: any)
					if settled then
						return
					end
					results[i] = v
					remaining -= 1
					if remaining == 0 then
						settled = true
						resolve(results)
					end
				end, function(r: any)
					if settled then
						return
					end
					settled = true
					reject(r)
				end)
			end

			return nil
		end)

		return out
	end

	function PromiseMeImpl.all_settled<T>(promises: { any }): PromiseMe<{ SettledResult<T> }>
		local out = create_promise(nil)

		run_executor(out, function(resolve)
			local count = #promises
			if count == 0 then
				resolve({})
				return nil
			end

			local results = table.create(count)
			local remaining = count

			local function finish_one()
				remaining -= 1
				if remaining == 0 then
					resolve(results)
				end
			end

			for i = 1, count do
				local p = PromiseMeImpl.resolve(promises[i])

				subscribe_cancel(p :: any, function(reason: any?)
					results[i] = { status = "cancelled", reason = reason or (p :: any)._reason or make_cancellation_error() }
					finish_one()
				end)

				p:and_then(function(v: any)
					results[i] = { status = "fulfilled", value = v }
					finish_one()
				end, function(r: any)
					results[i] = { status = "rejected", reason = r }
					finish_one()
				end)
			end

			return nil
		end)

		return out
	end

	function PromiseMeImpl.race<T>(promises: { any }): PromiseMe<T>
		local out = create_promise(nil)

		run_executor(out, function(resolve, reject)
			local done = false
			for i = 1, #promises do
				local p = PromiseMeImpl.resolve(promises[i])

				subscribe_cancel(p :: any, function(reason: any?)
					if done then
						return
					end
					done = true
					(out :: any):cancel(reason or (p :: any)._reason or make_cancellation_error())
				end)

				p:and_then(function(v: any)
					if done then
						return
					end
					done = true
					resolve(v)
				end, function(r: any)
					if done then
						return
					end
					done = true
					reject(r)
				end)
			end
			return nil
		end)

		return out
	end

	function PromiseMeImpl.any<T>(promises: { any }): PromiseMe<T>
		local out = create_promise(nil)

		run_executor(out, function(resolve, reject)
			local count = #promises
			if count == 0 then
				reject(make_type_error("No promises provided"))
				return nil
			end

			local errors = table.create(count)
			local rejected = 0
			local resolved = false

			for i = 1, count do
				local p = PromiseMeImpl.resolve(promises[i])

				subscribe_cancel(p :: any, function(reason: any?)
					if resolved then
						return
					end
					errors[i] = reason or (p :: any)._reason or make_cancellation_error()
					rejected += 1
					if rejected == count then
						reject(make_aggregate_error(errors, "All promises rejected/cancelled"))
					end
				end)

				p:and_then(function(v: any)
					if resolved then
						return
					end
					resolved = true
					resolve(v)
				end, function(r: any)
					if resolved then
						return
					end
					errors[i] = r
					rejected += 1
					if rejected == count then
						reject(make_aggregate_error(errors, "All promises rejected/cancelled"))
					end
				end)
			end

			return nil
		end)

		return out
	end

	function PromiseMeImpl.delay(seconds: number): PromiseMe<nil>
		return PromiseMeImpl.new(function(resolve, _reject, hook)
			if seconds <= 0 then
				resolve(nil)
				return nil
			end

			local cancelled = false
			local start_t = scheduler.now()
			local interval = 0.1
			local timeout_thread: thread? = nil

			local function tick()
				if cancelled then
					return
				end
				local elapsed = scheduler.now() - start_t
				hook(math.clamp(elapsed / seconds, 0, 1))
				if elapsed < seconds then
					scheduler.delay(math.min(interval, seconds - elapsed), tick)
				end
			end

			scheduler.defer(tick)

			timeout_thread = scheduler.delay(seconds, function()
				if cancelled then
					return
				end
				resolve(nil)
			end)

			return function()
				cancelled = true
				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end
			end
		end)
	end

	function PromiseMeImpl.retry<T>(fn: () -> T | PromiseLike<T>, options: RetryOptions?): PromiseMe<T>
		if retry_impl == nil then
			return PromiseMeImpl.reject(make_type_error("PromiseMe.retry requires configure({ retry_impl = ... })"))
		end
		return PromiseMeImpl.resolve((retry_impl :: any)(fn, options)) :: any
	end

	local function pool_execute<T, U>(
		out_promise: any,
		values: { T },
		worker: (T, number) -> U | PromiseLike<U>,
		concurrency: number?,
		on_progress: ((number) -> ())?,
		collect_results: boolean
	): PromiseMe<{ U } | nil>
		local out = out_promise

		return PromiseMeImpl.new(function(resolve, reject, hook)
			local total = #values
			if total == 0 then
				if collect_results then
					resolve({})
				else
					resolve(nil)
				end
				return nil
			end

			local limit = concurrency
			if type(limit) ~= "number" then
				limit = map_default_concurrency
			end
			limit = math.max(1, math.floor(limit :: number))
			limit = math.min(limit, map_max_concurrency, total)

			local results: { any } = if collect_results then table.create(total) else table.create(0)
			local index = 1
			local running = 0
			local completed = 0
			local stopped = false

			local function report(p: number)
				if type(on_progress) == "function" then
					local ok, err = pcall(on_progress, p)
					if not ok then
						safe_warn("[" .. MODULE_NAME .. "] progress handler error: " .. tostring(err))
					end
				end
				(hook :: any)(p)
			end

			local function launch_next()
				if stopped then
					return
				end

				while running < limit and index <= total do
					local current = index
					index += 1
					running += 1

					local ok, mapped = pcall(worker, values[current], current)
					if not ok then
						stopped = true
						reject(make_execution_error(mapped))
						return
					end

					local p = PromiseMeImpl.resolve(mapped)

					subscribe_cancel(p :: any, function(reason: any?)
						if stopped then
							return
						end
						stopped = true
						(out :: any):cancel(reason or (p :: any)._reason or make_cancellation_error())
					end)

					p:and_then(function(v: any)
						if stopped then
							return
						end

						if collect_results then
							results[current] = v
						end

						running -= 1
						completed += 1

						report(completed / total)

						if completed == total then
							resolve(if collect_results then results else nil)
						else
							launch_next()
						end
					end, function(r: any)
						if stopped then
							return
						end
						stopped = true
						reject(r)
					end)
				end
			end

			launch_next()
			return nil
		end)
	end

	function PromiseMeImpl.map<T, U>(
		values: { T },
		mapper: (T, number) -> U | PromiseLike<U>,
		concurrency: number?,
		progress_handler: ((number) -> ())?
	): PromiseMe<{ U }>
		local out = create_promise(nil)
		run_executor(out, function(resolve, reject, hook)
			local p = pool_execute(out, values, mapper, concurrency, progress_handler, true)
			p:and_then(function(res: any)
				resolve(res)
			end, function(err: any)
				reject(err)
			end, function(progress: any)
				(hook :: any)(progress)
			end)
			return nil
		end)
		return out
	end

	function PromiseMeImpl.each<T>(
		values: { T },
		fn: (T, number) -> any,
		concurrency: number?,
		progress_handler: ((number) -> ())?
	): PromiseMe<nil>
		local out = create_promise(nil)
		run_executor(out, function(resolve, reject, hook)
			local p = pool_execute(out, values, fn, concurrency, progress_handler, false)
			p:and_then(function()
				resolve(nil)
			end, function(err: any)
				reject(err)
			end, function(progress: any)
				(hook :: any)(progress)
			end)
			return nil
		end)
		return out
	end

	function PromiseMeImpl.props<T>(
		values: { [any]: any },
		concurrency: number?,
		progress_handler: ((number) -> ())?
	): PromiseMe<{ [any]: any }>
		local keys: { any } = {}
		for k in pairs(values) do
			table.insert(keys, k)
		end

		local out = create_promise(nil)
		run_executor(out, function(resolve, reject)
			if #keys == 0 then
				resolve({})
				return nil
			end

			PromiseMeImpl.map(keys, function(key: any)
				return PromiseMeImpl.resolve((values :: any)[key]):and_then(function(v: any)
					return { key = key, value = v }
				end)
			end, concurrency, progress_handler):and_then(function(pairs_out: any)
				local result_tbl: { [any]: any } = {}
				for i = 1, #pairs_out do
					local kv = pairs_out[i]
					result_tbl[kv.key] = kv.value
				end
				resolve(result_tbl)
			end, function(err: any)
				reject(err)
			end)

			return nil
		end)

		return out
	end

	function PromiseMeImpl.all_limit<T>(promises: { any }, concurrency: number?, progress_handler: ((number) -> ())?): PromiseMe<{ T }>
		return PromiseMeImpl.map(promises, function(v: any)
			return v
		end, concurrency, progress_handler) :: any
	end

	function PromiseMeImpl.debounce(fn: (...any) -> any, delay_seconds: number)
		assert(type(delay_seconds) == "number" and delay_seconds >= 0, "delay_seconds must be >= 0")

		local pending: any = nil

		return function(...: any)
			local args = table.pack(...)
			if pending and is_promise(pending, PromiseMePromise) then
				(pending :: any):cancel(make_cancellation_error())
			end

			pending = PromiseMeImpl.delay(delay_seconds):and_then(function()
				return fn(table.unpack(args, 1, args.n))
			end)

			return pending
		end
	end

	local singleflight_map: { [any]: any } = {}
	local singleflight_order: { any } = table.create(0)

	local function singleflight_cleanup_key(key: any)
		singleflight_map[key] = nil
		for i = #singleflight_order, 1, -1 do
			if singleflight_order[i] == key then
				table.remove(singleflight_order, i)
				break
			end
		end
	end

	function PromiseMeImpl.singleflight<T>(key: any, fn: () -> T | PromiseLike<T>, options: PromiseOptions?): PromiseMe<T>
		if key == nil then
			return PromiseMeImpl.try(fn, options)
		end

		local entry = singleflight_map[key]
		if entry ~= nil and is_promise(entry, PromiseMePromise) and (entry :: any)._state == "pending" then
			return entry :: any
		end

		local p = PromiseMeImpl.try(fn, options)
		singleflight_map[key] = p
		table.insert(singleflight_order, key)

		p:finally(function()
			singleflight_cleanup_key(key)
		end)

		if #singleflight_order > singleflight_max_entries then
			for i = 1, #singleflight_order do
				local k = singleflight_order[i]
				local e = singleflight_map[k]
				if e == nil or not is_promise(e, PromiseMePromise) or (e :: any)._state ~= "pending" then
					singleflight_cleanup_key(k)
				end
				if #singleflight_order <= singleflight_max_entries then
					break
				end
			end
			if #singleflight_order > singleflight_max_entries then
				singleflight_cleanup_key(singleflight_order[1])
			end
		end

		return p
	end

	function PromiseMeImpl.from_event(event: RBXScriptSignal, predicate: ((...any) -> boolean)?, timeout_seconds: number?, options: PromiseOptions?)
		return PromiseMeImpl.new(function(resolve, reject, hook)
			if not is_roblox then
				reject(make_type_error("from_event only supported in Roblox"))
				return nil
			end
			if typeof(event) ~= "RBXScriptSignal" then
				reject(make_type_error("event must be an RBXScriptSignal"))
				return nil
			end

			local conn: RBXScriptConnection? = nil
			local timeout_thread: thread? = nil
			local cancelled = false

			local function cleanup()
				if conn ~= nil then
					conn:Disconnect()
					conn = nil
				end
				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end
			end

			conn = event:Connect(function(...: any)
				if cancelled then
					return
				end

				local args = table.pack(...)
				if predicate ~= nil then
					local ok, pass = pcall(predicate, table.unpack(args, 1, args.n))
					if not ok then
						cleanup()
						reject(make_execution_error(pass))
						return
					end
					if not pass then
						(hook :: any)("event_predicate_failed")
						return
					end
				end

				cleanup()
				resolve(args)
			end)

			if timeout_seconds and timeout_seconds > 0 then
				timeout_thread = scheduler.delay(timeout_seconds, function()
					if cancelled then
						return
					end
					cleanup()
					reject(make_timeout_error())
				end)
			end

			return function()
				cancelled = true
				cleanup()
			end
		end, options)
	end

	function PromiseMeImpl.wait_for_child(parent: Instance, name: string, timeout_seconds: number?, options: PromiseOptions?): PromiseMe<Instance>
		return PromiseMeImpl.new(function(resolve, reject)
			if not is_roblox then
				reject(make_type_error("wait_for_child only supported in Roblox"))
				return nil
			end
			if typeof(parent) ~= "Instance" then
				reject(make_type_error("parent must be an Instance"))
				return nil
			end
			if type(name) ~= "string" or name == "" then
				reject(make_type_error("name must be a non-empty string"))
				return nil
			end

			local existing = parent:FindFirstChild(name)
			if existing ~= nil then
				resolve(existing)
				return nil
			end

			local scope = ScopeImpl.new()

			local function finish_timeout()
				scope:close()
				reject(make_timeout_error())
			end

			if timeout_seconds ~= nil and timeout_seconds > 0 then
				local th = scheduler.delay(timeout_seconds, finish_timeout)
				scope:add_cleanup(function()
					scheduler.cancel(th)
				end)
			end

			scope:add_connection(parent.ChildAdded:Connect(function(child: Instance)
				if child.Name == name then
					scope:close()
					resolve(child)
				end
			end))

			scope:add_connection(parent.AncestryChanged:Connect(function(_c: Instance, new_parent: Instance?)
				if new_parent == nil then
					scope:close()
					reject(make_cancellation_error())
				end
			end))

			return function()
				scope:close()
			end
		end, options)
	end

	function PromiseMeImpl.observe_tag(tag: string, on_added: (Instance) -> (), on_removed: ((Instance) -> ())?): Scope
		local scope = ScopeImpl.new()

		if not is_roblox or collection_service == nil then
			return scope
		end

		if type(tag) ~= "string" or tag == "" then
			return scope
		end

		local cs = collection_service :: any

		local function safe_call(fn: any, inst: Instance)
			if type(fn) ~= "function" then
				return
			end
			local ok, err = pcall(fn, inst)
			if not ok then
				safe_warn("[" .. MODULE_NAME .. "] observe_tag callback error: " .. tostring(err))
			end
		end

		local existing = cs:GetTagged(tag)
		for i = 1, #existing do
			safe_call(on_added, existing[i])
		end

		scope:add_connection(cs:GetInstanceAddedSignal(tag):Connect(function(inst: Instance)
			safe_call(on_added, inst)
		end))

		if type(on_removed) == "function" then
			scope:add_connection(cs:GetInstanceRemovedSignal(tag):Connect(function(inst: Instance)
				safe_call(on_removed, inst)
			end))
		end

		return scope
	end

	function PromiseMeImpl.http_request(url: string, options: { [string]: any }?, promise_options: PromiseOptions?)
		return PromiseMeImpl.new(function(resolve, reject, hook)
			if not is_roblox or http_service == nil then
				reject(make_error("HTTPError", "http_unavailable", "HTTP requests only supported in Roblox", false, nil))
				return nil
			end
			if type(url) ~= "string" or url == "" then
				reject(make_type_error("url must be a non-empty string"))
				return nil
			end
			if #url > http_max_url_len then
				reject(make_validation_error("url too long", { max = http_max_url_len, got = #url }))
				return nil
			end

			local host = parse_url_host(url)
			if host == nil then
				reject(make_validation_error("invalid url", url))
				return nil
			end
			if http_domain_allowlist ~= nil and not http_domain_allowlist[host] then
				reject(make_validation_error("domain not allowed", host))
				return nil
			end

			local opt = options or {}
			local method = opt.method or "GET"
			local headers = opt.headers or {}
			local body = opt.body
			local timeout_seconds = opt.timeout_seconds

			if type(headers) ~= "table" then
				reject(make_type_error("headers must be a table"))
				return nil
			end
			local header_bytes = 0
			for k, v in pairs(headers) do
				if type(k) ~= "string" or type(v) ~= "string" then
					reject(make_validation_error("headers must be string->string", nil))
					return nil
				end
				header_bytes += approx_string_bytes(k) + approx_string_bytes(v)
				if header_bytes > http_max_header_bytes then
					reject(make_validation_error("headers too large", { max = http_max_header_bytes, got = header_bytes }))
					return nil
				end
			end

			if body ~= nil and type(body) == "string" then
				if #body > http_max_body_bytes then
					reject(make_validation_error("body too large", { max = http_max_body_bytes, got = #body }))
					return nil
				end
			end

			(hook :: any)({ type = "started" })

			local done = false
			local timeout_thread: thread? = nil

			if type(timeout_seconds) == "number" and timeout_seconds > 0 then
				timeout_thread = scheduler.delay(timeout_seconds, function()
					if done then
						return
					end
					done = true
					reject(make_timeout_error())
				end)
			end

			scheduler.spawn(function()
				local req: any = {
					Url = url,
					Method = method,
					Headers = headers,
					Body = body,
				}
				if type(timeout_seconds) == "number" and timeout_seconds > 0 then
					req.Timeout = timeout_seconds
				end

				local ok, result = pcall(function()
					return (http_service :: any):RequestAsync(req)
				end)

				if done then
					return
				end
				done = true

				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end

				if not ok then
					reject(make_error("HTTPError", "http_request_failed", result, true, nil))
					return
				end

				(hook :: any)({ type = "completed", status = result.StatusCode })

				local resp_body = result.Body
				if type(resp_body) == "string" and #resp_body > http_max_body_bytes then
					reject(make_error("HTTPError", "http_response_too_large", "response body too large", true, { status = result.StatusCode }))
					return
				end

				if result.Success then
					resolve({
						status = result.StatusCode,
						headers = result.Headers,
						body = result.Body,
					})
				else
					reject(make_error(
						"HTTPError",
						"http_error_status",
						string.format("HTTP %d: %s", result.StatusCode, result.StatusMessage),
						true,
						result
					))
				end
			end)

			return function()
				done = true
				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end
			end
		end, promise_options)
	end

	function PromiseMeImpl.datastore(datastore_name: string, scope: string?): DataStoreWrapper
		return {
			get = function(key: string)
				return PromiseMeImpl.new(function(resolve, reject)
					if not allow_datastore then
						reject(make_error("DataStoreError", "datastore_disabled", "Direct DataStore access disabled; use GetData", false, nil))
						return nil
					end
					if not is_roblox or run_service == nil or data_store_service == nil then
						reject(make_error("DataStoreError", "datastore_unavailable", "DataStore only supported in Roblox", false, nil))
						return nil
					end
					if not (run_service :: any):IsServer() then
						reject(make_error("DataStoreError", "datastore_server_only", "DataStore can only be used on the server", false, nil))
						return nil
					end

					local ds = (data_store_service :: any):GetDataStore(datastore_name, scope)
					scheduler.spawn(function()
						local ok, value = pcall(function()
							return ds:GetAsync(key)
						end)
						if ok then
							resolve(value)
						else
							reject(make_error("DataStoreError", "datastore_get_failed", value, true, nil))
						end
					end)

					return nil
				end)
			end,

			set = function(key: string, value: any)
				return PromiseMeImpl.new(function(resolve, reject)
					if not allow_datastore then
						reject(make_error("DataStoreError", "datastore_disabled", "Direct DataStore access disabled; use GetData", false, nil))
						return nil
					end
					if not is_roblox or run_service == nil or data_store_service == nil then
						reject(make_error("DataStoreError", "datastore_unavailable", "DataStore only supported in Roblox", false, nil))
						return nil
					end
					if not (run_service :: any):IsServer() then
						reject(make_error("DataStoreError", "datastore_server_only", "DataStore can only be used on the server", false, nil))
						return nil
					end

					local ds = (data_store_service :: any):GetDataStore(datastore_name, scope)
					scheduler.spawn(function()
						local ok, res = pcall(function()
							return ds:SetAsync(key, value)
						end)
						if ok then
							resolve(res)
						else
							reject(make_error("DataStoreError", "datastore_set_failed", res, true, nil))
						end
					end)

					return nil
				end)
			end,

			update = function(key: string, transform: (any?) -> any)
				return PromiseMeImpl.new(function(resolve, reject)
					if not allow_datastore then
						reject(make_error("DataStoreError", "datastore_disabled", "Direct DataStore access disabled; use GetData", false, nil))
						return nil
					end
					if type(transform) ~= "function" then
						reject(make_type_error("transform must be a function"))
						return nil
					end
					if not is_roblox or run_service == nil or data_store_service == nil then
						reject(make_error("DataStoreError", "datastore_unavailable", "DataStore only supported in Roblox", false, nil))
						return nil
					end
					if not (run_service :: any):IsServer() then
						reject(make_error("DataStoreError", "datastore_server_only", "DataStore can only be used on the server", false, nil))
						return nil
					end

					local ds = (data_store_service :: any):GetDataStore(datastore_name, scope)
					scheduler.spawn(function()
						local ok, res = pcall(function()
							return ds:UpdateAsync(key, function(old: any?)
								return transform(old)
							end)
						end)
						if ok then
							resolve(res)
						else
							reject(make_error("DataStoreError", "datastore_update_failed", res, true, nil))
						end
					end)

					return nil
				end)
			end,
		}
	end

	function PromiseMeImpl.invoke_server(remote_function: RemoteFunction, timeout_seconds: number?, ...: any)
		local args = table.pack(...)
		return PromiseMeImpl.new(function(resolve, reject)
			if not is_roblox then
				reject(make_error("RemoteError", "remote_unavailable", "Remotes only supported in Roblox", false, nil))
				return nil
			end
			if typeof(remote_function) ~= "Instance" or not remote_function:IsA("RemoteFunction") then
				reject(make_type_error("remote_function must be a RemoteFunction"))
				return nil
			end

			local cancelled = false
			local done = false
			local timeout_thread: thread? = nil

			if type(timeout_seconds) == "number" and timeout_seconds > 0 then
				timeout_thread = scheduler.delay(timeout_seconds, function()
					if done then
						return
					end
					done = true
					reject(make_timeout_error())
				end)
			end

			scheduler.spawn(function()
				local packed = table.pack(pcall(function()
					return remote_function:InvokeServer(table.unpack(args, 1, args.n))
				end))

				if cancelled or done then
					return
				end
				done = true

				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end

				local ok = packed[1] == true
				if ok then
					resolve(pack_tail(packed))
				else
					reject(make_error("RemoteError", "invoke_server_failed", packed[2], true, nil))
				end
			end)

			return function()
				cancelled = true
				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end
			end
		end)
	end

	PromiseMeImpl.invokeServer = PromiseMeImpl.invoke_server

	local client_remote_state = setmetatable({}, { __mode = "k" })
	local server_remote_in_flight_per_player: { [number]: number } = {}
	local server_remote_in_flight_total = 0

	local Remotes = {}

	function Remotes.bind_request_event(remote_event: RemoteEvent, handler: (Player, string, any?, any?) -> any, opts: { [string]: any }?): RBXScriptConnection
		if not is_roblox or run_service == nil then
			error("bind_request_event requires Roblox")
		end
		if not (run_service :: any):IsServer() then
			error("bind_request_event must be called on the server")
		end
		if typeof(remote_event) ~= "Instance" or not remote_event:IsA("RemoteEvent") then
			error("remote_event must be a RemoteEvent")
		end
		if type(handler) ~= "function" then
			error("handler must be a function")
		end

		local o = opts or {}
		local max_in_flight_per_player = if type(o.max_in_flight_per_player) == "number"
			then clamp_int(o.max_in_flight_per_player, 1, 256)
			else remote_max_in_flight_per_player
		local max_in_flight_per_remote = if type(o.max_in_flight_per_remote) == "number"
			then clamp_int(o.max_in_flight_per_remote, 1, 4096)
			else remote_max_in_flight_per_remote

		local function send_response(player: Player, resp: RemoteResponse)
			(remote_event :: any):FireClient(player, resp)
		end

		local function reject_fast(player: Player, request_id: string, code: string, message: string)
			send_response(player, {
				success = false,
				code = code,
				request_id = request_id,
				server_time = os.time(),
				data = nil,
				message = message,
			})
		end

		return remote_event.OnServerEvent:Connect(function(player: Player, req: any)
			local request_id = ""
			local action = ""

			if type(req) ~= "table" then
				reject_fast(player, request_id, "bad_request", "request must be a table")
				return
			end

			request_id = tostring(req.request_id or "")
			action = tostring(req.action or "")

			if request_id == "" or #request_id > DEFAULT_REMOTE_MAX_REQUEST_ID_LEN then
				reject_fast(player, request_id, "bad_request_id", "invalid request_id")
				return
			end
			if action == "" or #action > DEFAULT_REMOTE_MAX_ACTION_LEN then
				reject_fast(player, request_id, "bad_action", "invalid action")
				return
			end

			if remote_rate_limiter == nil then
				reject_fast(player, request_id, "rate_limiter_unavailable", "rate limiter not configured")
				return
			end

			local user_id = player.UserId
			if not (remote_rate_limiter :: any)(action, user_id) then
				reject_fast(player, request_id, "rate_limited", "rate limited")
				return
			end

			local per_player = server_remote_in_flight_per_player[user_id] or 0
			if per_player >= max_in_flight_per_player or server_remote_in_flight_total >= max_in_flight_per_remote then
				reject_fast(player, request_id, "overloaded", "server overloaded")
				return
			end

			local data = req.data
			local ok_payload, why = validate_payload(data, 0, {})
			if not ok_payload then
				reject_fast(player, request_id, "invalid_payload", why)
				return
			end

			server_remote_in_flight_total += 1
			server_remote_in_flight_per_player[user_id] = per_player + 1

			local ctx = {
				request_id = request_id,
				action = action,
				player_user_id = user_id,
			}

			PromiseMeImpl.try(function()
				return handler(player, action, data, ctx)
			end, { context = ctx }):and_then(function(result: any)
				send_response(player, {
					success = true,
					code = "ok",
					request_id = request_id,
					server_time = os.time(),
					data = result,
					message = "",
				})
			end, function(err: any)
				send_response(player, {
					success = false,
					code = "error",
					request_id = request_id,
					server_time = os.time(),
					data = nil,
					message = format_value(err),
				})
			end):finally(function()
				server_remote_in_flight_total = math.max(0, server_remote_in_flight_total - 1)
				local cur = server_remote_in_flight_per_player[user_id] or 1
				server_remote_in_flight_per_player[user_id] = math.max(0, cur - 1)
			end)
		end)
	end

	function Remotes.request(remote_event: RemoteEvent, action: string, data: any?, opts: { [string]: any }?, promise_options: PromiseOptions?): PromiseMe<any>
		return PromiseMeImpl.new(function(resolve, reject)
			if not is_roblox or run_service == nil then
				reject(make_error("RemoteError", "remote_unavailable", "Remotes only supported in Roblox", false, nil))
				return nil
			end
			if not (run_service :: any):IsClient() then
				reject(make_error("RemoteError", "client_only", "Remotes.request is client-only", false, nil))
				return nil
			end
			if typeof(remote_event) ~= "Instance" or not remote_event:IsA("RemoteEvent") then
				reject(make_type_error("remote_event must be a RemoteEvent"))
				return nil
			end
			if type(action) ~= "string" or action == "" then
				reject(make_type_error("action must be a non-empty string"))
				return nil
			end

			local o = opts or {}
			local timeout_s = if type(o.timeout_seconds) == "number" then o.timeout_seconds else 10
			local max_in_flight = if type(o.max_in_flight) == "number" then clamp_int(o.max_in_flight, 1, 64) else 8
			local raw = o.raw_response == true
			local request_id = make_request_id()

			local state = client_remote_state[remote_event]
			if state == nil then
				state = {
					pending = {},
					in_flight = 0,
					conn = nil,
				}
				client_remote_state[remote_event] = state
			end

			if state.in_flight >= max_in_flight then
				reject(make_overloaded_error("client backpressure"))
				return nil
			end

			if state.conn == nil then
				state.conn = remote_event.OnClientEvent:Connect(function(resp: any)
					if type(resp) ~= "table" then
						return
					end
					local rid = resp.request_id
					if type(rid) ~= "string" then
						return
					end
					local pending = state.pending[rid]
					if pending == nil then
						return
					end
					state.pending[rid] = nil
					state.in_flight = math.max(0, state.in_flight - 1)

					if resp.success == true then
						pending.resolve(raw and resp or resp.data)
					else
						pending.reject(make_error("RemoteError", tostring(resp.code or "remote_error"), tostring(resp.message or "remote error"), true, resp))
					end
				end)
			end

			state.in_flight += 1

			local timeout_thread: thread? = nil
			if timeout_s ~= nil and timeout_s > 0 then
				timeout_thread = scheduler.delay(timeout_s, function()
					local pending = state.pending[request_id]
					if pending == nil then
						return
					end
					state.pending[request_id] = nil
					state.in_flight = math.max(0, state.in_flight - 1)
					pending.reject(make_timeout_error())
				end)
			end

			state.pending[request_id] = {
				resolve = function(v: any)
					if timeout_thread ~= nil then
						scheduler.cancel(timeout_thread)
						timeout_thread = nil
					end
					resolve(v)
				end,
				reject = function(r: any)
					if timeout_thread ~= nil then
						scheduler.cancel(timeout_thread)
						timeout_thread = nil
					end
					reject(r)
				end,
			}

			(remote_event :: any):FireServer({
				request_id = request_id,
				action = action,
				data = data,
			})

			return function()
				local pending = state.pending[request_id]
				if pending ~= nil then
					state.pending[request_id] = nil
					state.in_flight = math.max(0, state.in_flight - 1)
					pending.reject(make_cancellation_error())
				end
				if timeout_thread ~= nil then
					scheduler.cancel(timeout_thread)
					timeout_thread = nil
				end
			end
		end, promise_options)
	end

	PromiseMeImpl.remotes = Remotes

	function PromiseMeImpl.get_metrics()
		return {
			created = promise_metrics.created,
			resolved = promise_metrics.resolved,
			rejected = promise_metrics.rejected,
			cancelled = promise_metrics.cancelled,
			active = if debug_mode then count_weak_keys(active_promises) else nil,
			microtask_depth = micro_depth(),
		}
	end

	function PromiseMeImpl.enable_debug_mode()
		debug_mode = true
	end

	function PromiseMeImpl.disable_debug_mode()
		debug_mode = false
	end

	function PromiseMeImpl.get_active_promises()
		local out = {}
		for p, info in pairs(active_promises) do
			table.insert(out, {
				promise = p,
				age = scheduler.now() - info.created,
				stack = info.stack,
			})
		end
		return out
	end

	function PromiseMeImpl.dump_active_promises(max_items: number?)
		if not debug_mode then
			warn("[" .. MODULE_NAME .. "] Debug mode is not enabled")
			return
		end
		local limit = max_items or 10
		local list = PromiseMeImpl.get_active_promises()
		warn(string.format("[%s] Active promises: %d", MODULE_NAME, #list))
		for i = 1, math.min(limit, #list) do
			local info = list[i]
			warn(string.format("Promise %d: %.2fs old\n%s", i, info.age, tostring(info.stack)))
		end
	end

	function PromiseMePromise:__tostring()
		local self_any = self :: any
		local s = self_any._state
		if s == "fulfilled" then
			return string.format("PromiseMe(%s, value=%s)", s, format_value(self_any._value))
		end
		if s == "rejected" then
			return string.format("PromiseMe(%s, reason=%s)", s, format_value(self_any._reason))
		end
		return string.format("PromiseMe(%s)", s)
	end

	setmetatable(PromiseMeImpl, {
		__tostring = function()
			return "PromiseMe module"
		end,
	})

	PromiseMeImpl.Error = Error
	PromiseMeImpl.CancellationError = make_cancellation_error()
	PromiseMeImpl.TimeoutError = make_timeout_error()
	PromiseMeImpl.TypeError = make_type_error("Type error")
	PromiseMeImpl.AggregateError = make_aggregate_error(nil, "Multiple errors occurred")

	return PromiseMeImpl
end

return build_impl(nil)
