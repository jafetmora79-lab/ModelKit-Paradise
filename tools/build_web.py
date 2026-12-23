#!/usr/bin/env python3
"""Export the game for the web and prepare it for hosts that only serve a few file types.

  python3 tools/build_web.py /path/to/godot  /output/dir

Needs Godot 4.5 + its web export templates. The engine (.wasm, gzip) and the game data (.pck) are written as
base64 .txt files and index.html gets a small fetch() shim that decodes them.
"""
import base64, gzip, os, re, shutil, subprocess, sys, tempfile

godot, out = sys.argv[1], os.path.abspath(sys.argv[2])
project = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.makedirs(out, exist_ok=True)
tmp = tempfile.mkdtemp()
subprocess.run([godot, "--headless", "--path", project, "--export-release", "Web", os.path.join(tmp, "index.html")], check=True)

for name in ("index.wasm", "index.pck"):
    data = open(os.path.join(tmp, name), "rb").read()
    if name.endswith(".wasm"):
        data = gzip.compress(data, 9)
        name = "index.wasm.gz"
    enc = base64.b64encode(data).decode()
    # the host limits one file to 32 MiB: store as chunks of at most 12 MiB of base64 (a multiple of 4 chars each)
    CH = 12 * 1024 * 1024
    for old in [f for f in os.listdir(out) if f.startswith(name + ".b64")]:
        os.remove(os.path.join(out, old))
    chunks = [enc[i:i + CH] for i in range(0, len(enc), CH)]
    for i, c in enumerate(chunks):
        open(os.path.join(out, "%s.b64.%d.txt" % (name, i)), "w").write(c)
    open(os.path.join(out, name + ".b64.count.txt"), "w").write(str(len(chunks)))

for name in ("index.js", "index.audio.worklet.js", "index.audio.position.worklet.js", "index.png", "index.icon.png", "index.apple-touch-icon.png"):
    shutil.copy(os.path.join(tmp, name), out)

shutil.copy(os.path.join(project, "tools/web/title.webp"), out)
shutil.copy(os.path.join(project, "assets/ui/fonts/Rajdhani-Bold.ttf"), os.path.join(out, "rajdhani.ttf"))

html = open(os.path.join(tmp, "index.html")).read()
shim = """<script>
// The host only serves a few file types: the engine (gzip) and the game data (.pck) are stored as base64 text
// files and decoded here before Godot's loader asks for them.
(function () {
	const realFetch = window.fetch.bind(window);
	async function b64bytes(base) {
		const n = parseInt(await (await realFetch(base + '.count.txt')).text());
		let txt = '';
		for (let i = 0; i < n; i++) {
			const r = await realFetch(base + '.' + i + '.txt');
			if (!r.ok) throw new Error('failed to load ' + base + '.' + i);
			txt += await r.text();
		}
		const bin = atob(txt);
		const out = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
		return out;
	}
	window.fetch = async function (input, init) {
		const url = ((input instanceof Request) ? input.url : String(input)).split('?')[0];
		try {
			if (url.endsWith('index.wasm')) {
				const gz = await b64bytes(url.replace(/index\\.wasm$/, 'index.wasm.gz.b64'));
				const stream = new Blob([gz]).stream().pipeThrough(new DecompressionStream('gzip'));
				return new Response(stream, { status: 200, headers: { 'Content-Type': 'application/wasm' } });
			}
			if (url.endsWith('index.pck')) {
				const bytes = await b64bytes(url.replace(/index\\.pck$/, 'index.pck.b64'));
				return new Response(bytes, { status: 200, headers: { 'Content-Type': 'application/octet-stream' } });
			}
		} catch (e) { console.error(e); }
		return realFetch(input, init);
	};
})();
</script>"""
assert '<script src="index.js"></script>' in html
html = html.replace('<script src="index.js"></script>', shim + '\n<script src="index.js"></script>', 1)
html = re.sub(r"<title>.*?</title>", '<title>Kit Builder - Wolf Mech</title>\n\t\t<meta name="claude:search" content="A 3D plastic model-kit hobby simulator in the browser: unbox mechanical-animal kits, tear open the bags, cut parts off the runners with nippers and plug them together anywhere on the workbench, then paint and photograph the model.">', html, count=1)
open(os.path.join(out, "index.html"), "w").write(html)
shutil.rmtree(tmp)
print("built", out)
