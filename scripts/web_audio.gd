extends RefCounted
## Plays sound effects and room sounds with the browser's own audio (web build only).
## The web build has no threads, so the engine mixes sound on the drawing thread and every frame that comes a little late
## leaves a hole in it. Here each sound is handed to the browser once, as plain samples, and the browser plays it on its
## audio thread: nothing the game does can interrupt it. Used through AudioManager.play / stop / playing.

const JS := """window.mkSound = window.mkSound || (function () {
  var C = window.AudioContext || window.webkitAudioContext;
  if (!C) return {add: function () {}, play: function () {}, stop: function () {}, bus: function () {}};
  var c = new C({latencyHint: 'interactive'}), buf = {}, live = {}, buses = {};
  var out = c.createGain(); out.connect(c.destination); buses.Master = out;
  function bus(n) {
    if (!buses[n]) { buses[n] = c.createGain(); buses[n].connect(out); }
    return buses[n];
  }
  function wake() { if (c.state !== 'running' && !document.hidden) c.resume().catch(function () {}); }
  ['pointerdown', 'pointerup', 'keydown', 'touchend'].forEach(function (e) { window.addEventListener(e, wake, true); });
  document.addEventListener('visibilitychange', function () { if (document.hidden) c.suspend().catch(function () {}); else wake(); });
  return {ctx: c, out: out,
    add: function (id, b64, wide, channels, rate) {
      var s = atob(b64), raw = new Uint8Array(s.length);
      for (var i = 0; i < s.length; i++) raw[i] = s.charCodeAt(i);
      var v = wide ? new Float32Array(raw.buffer) : new Int16Array(raw.buffer), k = wide ? 1 : 1 / 32768;
      var n = Math.floor(v.length / channels), b = c.createBuffer(channels, Math.max(n, 1), rate);
      for (var ch = 0; ch < channels; ch++) {
        var d = b.getChannelData(ch);
        for (var j = 0; j < n; j++) d[j] = v[j * channels + ch] * k;
      }
      buf[id] = b;
    },
    play: function (id, who, to, gain, pitch, pan, from, till) {
      this.stop(who);
      var loop = till > 0;
      if (!buf[id] || (c.state !== 'running' && !loop)) return;
      var s = c.createBufferSource(), g = c.createGain(), end = g;
      s.buffer = buf[id]; s.playbackRate.value = pitch; g.gain.value = gain;
      if (loop) { s.loop = true; s.loopStart = from; s.loopEnd = till; }
      s.connect(g);
      if (pan && c.createStereoPanner) { end = c.createStereoPanner(); end.pan.value = pan; g.connect(end); }
      end.connect(bus(to));
      var me = {s: s, g: g}; live[who] = me;
      s.onended = function () { end.disconnect(); if (live[who] === me) delete live[who]; };
      s.start();
    },
    stop: function (who) {
      var l = live[who]; if (!l) return;
      delete live[who];
      l.g.gain.setTargetAtTime(0, c.currentTime, 0.008); l.s.stop(c.currentTime + 0.05);
    },
    bus: function (n, v) { bus(n).gain.setTargetAtTime(v, c.currentTime, 0.015); }
  };
})();"""

static var _js: JavaScriptObject
static var _ids := 0


static func _sound() -> JavaScriptObject:
	if _js == null:
		JavaScriptBridge.eval(JS, true)
		_js = JavaScriptBridge.get_interface("mkSound")
	return _js


static func bus_volume(bus: String, lin: float) -> void:
	_sound().bus(bus, lin)


## Hands the sound to the browser if it does not have it yet; returns its number there.
static func ready(s: AudioStream) -> int:
	if s.has_meta("web_id"):
		return s.get_meta("web_id")
	_ids += 1
	s.set_meta("web_id", _ids)
	var wav := s as AudioStreamWAV
	if wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS:
		_sound().add(_ids, Marshalls.raw_to_base64(wav.data), false, 2 if wav.stereo else 1, wav.mix_rate)
	else:
		var rate := int(AudioServer.get_mix_rate())
		var pb := s.instantiate_playback()
		pb.start(0.0)
		var frames := pb.mix_audio(1.0, maxi(1, int(ceil(s.get_length() * rate))))
		pb.stop()
		_sound().add(_ids, Marshalls.raw_to_base64(frames.to_byte_array()), true, 2, rate)
	return _ids


## p: AudioStreamPlayer or AudioStreamPlayer3D, with its stream, bus, volume and pitch set as usual.
static func play(p: Node) -> void:
	var s: AudioStream = p.stream
	var r := s as AudioStreamRandomizer
	if r != null:                                     # one take, not the same one twice in a row
		var last := int(r.get_meta("web_last", -1))
		var i := randi() % r.streams_count
		if i == last:
			i = (i + 1) % r.streams_count
		r.set_meta("web_last", i)
		s = r.get_stream(i)
	if s == null:
		return
	var id := ready(s)
	var gain := db_to_linear(p.volume_db)
	var pan := 0.0
	if p is AudioStreamPlayer3D:
		var cam := p.get_viewport().get_camera_3d() as Camera3D
		if cam != null:
			var at: Vector3 = cam.global_transform.orthonormalized().affine_inverse() * p.global_position
			if p.attenuation_model != AudioStreamPlayer3D.ATTENUATION_DISABLED:
				gain *= minf(p.unit_size / maxf(at.length(), 0.001), db_to_linear(p.max_db))
				if p.max_distance > 0.0:
					gain *= clampf(1.0 - at.length() / p.max_distance, 0.0, 1.0)
			pan = clampf(at.normalized().x * 0.5 * p.panning_strength, -1.0, 1.0)
	var from := 0.0
	var till := 0.0
	var wav := s as AudioStreamWAV
	if wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD:
		from = float(wav.loop_begin) / wav.mix_rate
		till = float(wav.loop_end) / wav.mix_rate
	_sound().play(id, str(p.get_instance_id()), String(p.bus), gain, p.pitch_scale, pan, from, till)
	var secs: float = s.get_length() / maxf(p.pitch_scale, 0.01)
	var until := Time.get_ticks_msec() + int(secs * 1000.0)
	p.set_meta("web_until", 1 << 50 if till > 0.0 else until)
	if till <= 0.0 and p.is_inside_tree():
		p.get_tree().create_timer(secs + 0.05).timeout.connect(_ended.bind(weakref(p), until))


static func _ended(ref: WeakRef, until: int) -> void:
	var p = ref.get_ref()
	if p != null and int(p.get_meta("web_until", 0)) == until:
		p.emit_signal("finished")


static func stop(p: Node) -> void:
	_sound().stop(str(p.get_instance_id()))
	p.set_meta("web_until", 0)


static func playing(p: Node) -> bool:
	return Time.get_ticks_msec() < int(p.get_meta("web_until", 0))
