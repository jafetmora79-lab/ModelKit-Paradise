extends RefCounted
## Web only: every kit (and every printed booklet) is a data file of its own next to the game, fetched when it is first needed
## (tools/split_web.py cuts them out of the exported game, unchanged, and leaves the list in res://kitpacks.json). Without that
## list - editor, tests, Windows - everything is already here and all of this does nothing.
##   await fetch([...])  before a scene that shows those kits (behind the loading screen)
##   ahead([...])        start a download in the background
##   need(id)            right before a load(): the safety net, which waits with the game frozen if the kit is still missing

const LIST := "res://kitpacks.json"
const JS := """
window.mkpPacks = {
	store: 'mkp-kits', jobs: {},
	async start(name, url, size) {
		const old = this.jobs[name];
		if (old && !old.err) return;
		const j = this.jobs[name] = { got: 0, err: '', data: null };
		try {
			let store = null, r = null;
			try { store = await caches.open(this.store); r = await store.match(url); } catch (e) {}
			const kept = !!r;
			if (!r) r = await fetch(url);
			if (!r.ok) throw new Error('HTTP ' + r.status);
			const buf = new Uint8Array(size), read = r.body.getReader();
			for (;;) {
				const { done, value } = await read.read();
				if (done) break;
				if (j.got + value.length > size) throw new Error('too long');
				buf.set(value, j.got);
				j.got += value.length;
			}
			if (j.got !== size) {
				if (kept) await store.delete(url);
				throw new Error('cut short');
			}
			j.data = buf;
			if (store && !kept) store.put(url, new Response(buf.slice())).catch(() => {});
		} catch (e) { j.err = String(e); }
	},
	state(names) {
		return JSON.stringify(names.map(n => { const j = this.jobs[n]; return j ? [j.got, j.data ? 1 : 0, j.err] : [0, 0, '']; }));
	},
	take(name) {
		const j = this.jobs[name];
		if (!j || !j.data) return null;
		delete this.jobs[name];
		return j.data.buffer;
	},
	now(url) {
		const x = new XMLHttpRequest();
		x.open('GET', url, false);
		x.overrideMimeType('text/plain; charset=x-user-defined');
		try { x.send(); } catch (e) { return null; }
		if (x.status !== 200) return null;
		const s = x.responseText, b = new Uint8Array(s.length);
		for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i) & 255;
		return b.buffer;
	},
	async tidy(files) {
		try {
			const store = await caches.open(this.store);
			for (const q of await store.keys()) if (!files.some(f => q.url.endsWith('/' + f))) await store.delete(q);
		} catch (e) {}
	}
};
"""

static var _list := {}                  # name -> [file, bytes]
static var _here := {}                  # names already added to the game
static var _ready := false


static func _open() -> void:
	if _ready:
		return
	_ready = true
	if not OS.has_feature("web") or not FileAccess.file_exists(LIST):
		return
	_list = JSON.parse_string(FileAccess.get_file_as_string(LIST))
	JavaScriptBridge.eval(JS, true)
	if OS.has_feature("demo"):                   # the full game lives on the same site: neither tidies away the other's kits
		JavaScriptBridge.eval("window.mkpPacks.store = 'mkp-demo'", true)
	JavaScriptBridge.eval("window.mkpPacks.tidy(%s)" % JSON.stringify(_list.values().map(func(e): return e[0])), true)


static func has(id: String) -> bool:
	_open()
	return not _list.has(id) or _here.has(id)


static func booklet(id: String) -> String:
	return "book_" + id


static func ahead(ids: Array) -> void:
	for id in ids:
		if not has(id):
			JavaScriptBridge.eval("window.mkpPacks.start(%s, %s, %d)" % [JSON.stringify(id), JSON.stringify(_list[id][0]), int(_list[id][1])], true)


## Waits until all of them are here. `report` gets (bytes so far, bytes in all, trouble), trouble being true while a download has
## to be tried again.
static func fetch(ids: Array, report := Callable()) -> void:
	var want := []
	for id in ids:
		if not has(id) and not want.has(id):
			want.append(id)
	if want.is_empty():
		return
	var tree := Engine.get_main_loop() as SceneTree
	var total := 0
	for id in want:
		total += int(_list[id][1])
	ahead(want)
	while true:
		var state: Array = JSON.parse_string(String(JavaScriptBridge.eval("window.mkpPacks.state(%s)" % JSON.stringify(want), true)))
		var got := 0
		var trouble := false
		for i in want.size():
			if _here.has(want[i]):
				got += int(_list[want[i]][1])
				continue
			got += int(state[i][0])
			if int(state[i][1]) == 1:
				_add(want[i], JavaScriptBridge.eval("window.mkpPacks.take(%s)" % JSON.stringify(want[i]), true))
			elif String(state[i][2]) != "":
				trouble = true
		if report.is_valid():
			report.call(got, total, trouble)
		if want.all(func(id): return _here.has(id)):
			return
		if trouble:
			await tree.create_timer(3.0).timeout
			ahead(want)                          # only the failed ones start again
		await tree.process_frame


static func need(id: String) -> void:
	if has(id):
		return
	var data = JavaScriptBridge.eval("window.mkpPacks.take(%s)" % JSON.stringify(id), true)
	if data == null:
		data = JavaScriptBridge.eval("window.mkpPacks.now(%s)" % JSON.stringify(_list[id][0]), true)
	_add(id, data)


static func _add(id: String, data: Variant) -> void:
	if _here.has(id):
		return
	if not (data is PackedByteArray) or (data as PackedByteArray).size() != int(_list[id][1]):
		push_error("Kit file %s could not be downloaded" % id)
		return
	var path := "/tmp/" + String(_list[id][0]).get_file()          # the browser's memory, not the save folder
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	if ProjectSettings.load_resource_pack(path, false):
		_here[id] = true
	else:
		push_error("Kit file %s could not be opened" % id)
