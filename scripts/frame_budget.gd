class_name FrameBudget
extends RefCounted
## Keeps the window alive while the game loads. Loading work is cut at safe boundaries: `await FrameBudget.breathe()` hands
## control back to the engine (one drawn frame) once the current slice has used its time budget, so the delivery screen keeps
## animating. It never waits otherwise: a fast load pays nothing, and outside loading (`active` false) it returns at once, so
## every function that uses it still works when called normally. Scene-tree edits always stay on the main thread; only pure
## number crunching goes through `offload` (worker thread), with a plain synchronous fallback where threads are unavailable.

const SLICE_US := 12000                    # the time one slice may use before a frame is drawn

static var active := false                 # true only between begin() and finish(), i.e. while a kit loads
static var loading := false                # gameplay input is held back while true
static var span_from := 0.0                # the share of the load bar the stage running now may report within
static var span_to := 0.0
static var _tree: SceneTree
## Test scripts (godot -s ...) boot the game and expect it to be ready after a fixed short wait, so they load in one go as
## before. The loading test and measurements set this to true to run the loader exactly as a player gets it.
static var spread := not ("-s" in OS.get_cmdline_args() or "--script" in OS.get_cmdline_args())
static var _mark := 0
static var _report := Callable()
static var _best := 0.0


static func begin(tree: SceneTree, report: Callable) -> void:
	_tree = tree
	_report = report
	_best = 0.0
	active = spread
	loading = true
	_mark = Time.get_ticks_usec()


static func finish() -> void:
	active = false
	loading = false
	_report = Callable()


## A frame was just drawn by someone else (an existing await): restart the slice.
static func mark() -> void:
	_mark = Time.get_ticks_usec()


static var long_slices: Array = []          # debug builds: [ms, "file:line"] of every stretch that ran 40 ms or more without yielding


static func breathe() -> void:
	if not active:
		return
	var used := Time.get_ticks_usec() - _mark
	if used < SLICE_US:
		return
	if used >= 40000 and OS.is_debug_build():
		var st := get_stack()
		if st.size() > 1:
			long_slices.append([used / 1000, "%s:%d" % [String(st[1]["source"]).get_file(), int(st[1]["line"])]])
	await _tree.process_frame
	_mark = Time.get_ticks_usec()


## One drawn frame between two stages (with or without spreading).
static func wait_frame() -> void:
	await _tree.process_frame
	_mark = Time.get_ticks_usec()


## Real progress from inside a stage (0..1 of the whole load).
static func progress(v: float) -> void:
	if active and _report.is_valid() and v > _best:
		_best = v                          # the bar only ever moves forward
		_report.call(v)


## load() that keeps the frames coming while the file is read on the engine's own threads.
static func load_async(path: String) -> Resource:
	if not active:
		return load(path)
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_request(path)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await _tree.process_frame
	_mark = Time.get_ticks_usec()
	return ResourceLoader.load_threaded_get(path)


## Ask the engine to read resources on its own threads now, so the later load() calls find them ready.
static func prefetch(paths: Array) -> void:
	for p in paths:
		if p is String and ResourceLoader.exists(p) and ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(p)


## Run pure computation (no nodes, no RenderingServer) on a worker thread while frames keep being drawn.
static func offload(work: Callable) -> Variant:
	if not active or (OS.has_feature("web") and not OS.has_feature("threads")):
		return work.call()
	var box := {}
	var id := WorkerThreadPool.add_task(func(): box["r"] = work.call())
	while not WorkerThreadPool.is_task_completed(id):
		await _tree.process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	_mark = Time.get_ticks_usec()
	return box.get("r")
