#!/usr/bin/env python3
"""Cut the exported web game into a small base and one data file per kit, per printed booklet and for the photo scenery.

  python3 tools/split_web.py build/web

Every file is moved byte for byte; nothing is re-encoded. The base keeps what the shop, the shelves and the menus show of a kit
(box pictures). scripts/kit_packs.gd fetches the rest from kits/, using the list written into the base as kitpacks.json.
index.html also learns to keep the engine and the base in the browser's own store, so a second visit downloads nothing.
"""
import hashlib, json, os, re, shutil, struct, sys

HEAD = 112
ALIGN = 16


def read_pack(path):
    f = open(path, "rb")
    magic, fmt, major, minor, patch, flags, base, directory = struct.unpack("<4sIIIIIQQ", f.read(40))
    if magic != b"GDPC" or fmt != 3 or flags & 1:
        sys.exit("split_web: not a plain Godot 4.5 pack (format %s, flags %s)" % (fmt, flags))
    f.seek(directory)
    files = {}
    for _ in range(struct.unpack("<I", f.read(4))[0]):
        name = f.read(struct.unpack("<I", f.read(4))[0]).rstrip(b"\0").decode()
        offset, size = struct.unpack("<QQ", f.read(16))
        files[name] = (base + offset, size, f.read(16), struct.unpack("<I", f.read(4))[0])
    return f, files, (major, minor, patch)


def write_pack(out, source, files, names, version, extra=None):
    """`extra`: {name: bytes} written as well."""
    entries = []
    with open(out, "wb") as o:
        o.write(b"\0" * HEAD)
        for name in names:
            offset, size, md5, flags = files[name]
            source.seek(offset)
            entries.append((name, o.tell() - HEAD, size, md5, flags))
            while size:
                part = source.read(min(size, 1 << 20))
                o.write(part)
                size -= len(part)
            o.write(b"\0" * (-o.tell() % ALIGN))
        for name, data in (extra or {}).items():
            entries.append((name, o.tell() - HEAD, len(data), hashlib.md5(data).digest(), 0))
            o.write(data + b"\0" * (-(o.tell() + len(data)) % ALIGN))
        directory = o.tell()
        o.write(struct.pack("<I", len(entries)))
        for name, offset, size, md5, flags in entries:
            raw = name.encode()
            raw += b"\0" * (-len(raw) % 4)
            o.write(struct.pack("<I", len(raw)) + raw + struct.pack("<QQ", offset, size) + md5 + struct.pack("<I", flags))
        o.seek(0)
        o.write(struct.pack("<4sIIIIIQQ", b"GDPC", 3, *version, 2, HEAD, directory))


def pack_of(name):
    if re.match(r"assets/(kits|paint)/wolf/|assets/bags/wolf\.res", name):
        return None                                       # the starter kit: on the title screen and in every new game
    m = re.match(r"assets/kits/([^/]+)/(.+)$", name)
    if m:
        kept = m[2].startswith("retail/") or re.search(r"_(cover|side)\.jpg(\.import)?$", m[2])
        return None if kept else m[1]
    m = re.match(r"assets/bags/([^/.]+)\.res", name) or re.match(r"assets/paint/([^/]+)/", name)
    if m:
        return m[1]
    if name.startswith("assets/photo_env/"):
        return "photo"
    m = re.match(r"booklet/([^/]+)/", name)
    return "book_" + m[1] if m else None


def digest(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for part in iter(lambda: f.read(1 << 20), b""):
            h.update(part)
    return h.hexdigest()[:12]


SHIM = """<script>
// Keep the engine and the game data between visits: the browser's own cache drops files this big.
(function () {
	const VERSION = %s;
	const real = window.fetch.bind(window);
	window.fetch = async function (input, init) {
		const url = new URL(input instanceof Request ? input.url : String(input), location.href);
		const name = url.pathname.split('/').pop();
		if (!VERSION[name] || !window.caches) return real(input, init);
		const key = url.origin + url.pathname + '?v=' + VERSION[name];
		let store = null;
		try {
			store = await caches.open('mkp-game');
			const kept = await store.match(key);
			if (kept) return kept;
		} catch (e) { store = null; }
		const r = await real(input, init);
		if (store && r.ok) {
			store.put(key, r.clone()).then(async function () {
				for (const q of await store.keys()) if (q.url.split('?')[0] === key.split('?')[0] && q.url !== key) await store.delete(q);
			}).catch(function () {});
		}
		return r;
	};
}());
</script>
"""


def main(web):
    pack = os.path.join(web, "index.pck")
    source, files, version = read_pack(pack)
    groups, base = {}, set(files)
    for name in files:
        kit = pack_of(name)
        if kit is None:
            continue
        groups.setdefault(kit, set()).add(name)
        if name.endswith(".import"):                      # the imported copy goes with its source file
            offset, size = files[name][:2]
            source.seek(offset)
            for p in re.findall(r'"res://(\.godot/imported/[^"]+)"', source.read(size).decode()):
                if p in files:
                    groups[kit].add(p)
    os.makedirs(os.path.join(web, "kits"), exist_ok=True)
    listing = {}
    for kit, names in sorted(groups.items()):
        if names - base:
            sys.exit("split_web: %s shares files with another kit: %s" % (kit, sorted(names - base)[:5]))
        base -= names
        tmp = os.path.join(web, "kits", kit + ".tmp")
        write_pack(tmp, source, files, sorted(names), version)
        final = "kits/%s-%s.pck" % (kit, digest(tmp))
        os.replace(tmp, os.path.join(web, final))
        listing[kit] = [final, os.path.getsize(os.path.join(web, final))]
    write_pack(pack + ".tmp", source, files, sorted(base), version, {"kitpacks.json": json.dumps(listing).encode()})
    source.close()
    os.replace(pack + ".tmp", pack)

    page = os.path.join(web, "index.html")
    html = open(page, encoding="utf-8").read()
    html, n = re.subn(r'("index\.pck":)\d+', lambda m: m[1] + str(os.path.getsize(pack)), html)
    tag = '<script src="index.js"></script>'
    if n != 1 or html.count(tag) != 1:
        sys.exit("split_web: index.html looks different than expected")
    here = os.path.dirname(os.path.abspath(__file__))     # what tools/web/shell.html, the loading screen, shows
    shutil.copy(os.path.join(here, "web/title.webp"), web)
    shutil.copy(os.path.join(here, "../assets/ui/fonts/Rajdhani-Bold.ttf"), os.path.join(web, "rajdhani.ttf"))
    icon = os.path.join(web, "index.icon.png")            # browsers keep a tab icon for long unless its address changes
    html = html.replace('"index.icon.png"', '"index.icon.png?v=%s"' % digest(icon))
    versions = {f: digest(os.path.join(web, f)) for f in ("index.pck", "index.wasm")}
    open(page, "w", encoding="utf-8").write(html.replace(tag, SHIM % json.dumps(versions) + tag))
    print("base %.1f MB, %d files of %.1f MB in all, largest %.1f MB" % (os.path.getsize(pack) / 1e6, len(listing),
        sum(e[1] for e in listing.values()) / 1e6, max(e[1] for e in listing.values()) / 1e6))


main(sys.argv[1])
