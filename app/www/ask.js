// ask.js - the Ask tab's ears (20 Dec 2026). "Hear the Google Meet" takes the Meet tab's own sound (the other people in the call, never
// the presenter's microphone) through Chrome's tab sharing; "Use the microphone" hears the room. Chrome's speech recognition turns the
// sound into text, and a finished sentence goes to the server as input ask_voice, which answers a question or starts an improvement run.
// Typing in the box and pressing Send works without either.
(function () {
  var rec = null, mode = '', track = null, stream = null, mic = null, actx = null, heard = '', timer = null, QUIET_MS = 1600;
  function el(id) { return document.getElementById(id); }
  function status(t) { var s = el('ask_status'); if (s) s.textContent = t; }
  function live(t) { var l = el('ask_live'); if (l) l.textContent = t; }
  function buttons() {
    var m = el('ask_meet'), l = el('ask_listen');
    if (m) { m.textContent = mode === 'meet' ? 'Stop hearing the Meet' : 'Hear the Google Meet'; m.className = mode === 'meet' ? 'btn btn-danger' : 'btn btn-primary'; }
    if (l) { l.textContent = mode === 'mic' ? 'Stop the microphone' : 'Use the microphone'; l.className = mode === 'mic' ? 'btn btn-danger' : 'btn btn-outline-secondary'; }
  }
  function send(text) {
    text = (text || '').trim(); if (!text || !window.Shiny) return;
    Shiny.setInputValue('ask_voice', { q: text, t: Date.now(), via: mode || 'mic' }, { priority: 'event' });
  }
  function SRclass() { return window.SpeechRecognition || window.webkitSpeechRecognition; }
  var running = false, firstFinal = 0, MAX_HOLD = 6000, meetAn = null, micAn = null, useMix = false, lastErr = '', nres = 0;
  // what the ears get, every 3 s while listening, to the server (ask/diag.csv): the call's sound level, the microphone's, the mixer and the recogniser
  function level(an) { if (!an) return -1; try { var a = new Float32Array(an.fftSize); an.getFloatTimeDomainData(a); var s = 0; for (var i = 0; i < a.length; i++) s += a[i] * a[i]; return Math.round(Math.sqrt(s / a.length) * 10000) / 10000; } catch (err) { return -2; } }
  setInterval(function () {
    if (!mode || !window.Shiny || !Shiny.setInputValue) return;
    Shiny.setInputValue('ask_diag', { mode: mode, mix: useMix, actx: actx ? actx.state : '', track: track ? track.readyState : '', meet: level(meetAn), mic: level(micAn), running: running,
      results: nres, err: lastErr, hidden: document.hidden, chrome: ((navigator.userAgent.match(/Chrome\/(\d+)/) || [])[1] || ''), t: Date.now() }, { priority: 'event' });
  }, 3000);
  function flush() { clearTimeout(timer); var q = heard; heard = ''; firstFinal = 0; if (q.trim()) send(q); }
  function makeRec() {
    var SR = SRclass(), r = new SR(); r.lang = 'en-IN'; r.continuous = true; r.interimResults = true;
    r.onstart = function () { running = true; };
    r.onresult = function (e) {
      var interim = '', fin = false;
      for (var i = e.resultIndex; i < e.results.length; i++) { var x = e.results[i]; if (x.isFinal) { heard += x[0].transcript + ' '; fin = true; } else interim += x[0].transcript; }
      live((heard + interim).trim());
      // a finished sentence goes after a short quiet; a room that never goes quiet (two voices, the call on speakers) still sends it within six seconds
      if (fin) { nres++; if (!firstFinal) firstFinal = Date.now(); clearTimeout(timer); if (Date.now() - firstFinal > MAX_HOLD) flush(); else timer = setTimeout(flush, QUIET_MS); }
    };
    r.onerror = function (e) { lastErr = e.error + (e.message ? ': ' + e.message : ''); if (e.error !== 'no-speech' && e.error !== 'aborted') status((mode === 'meet' ? 'Meet' : 'Microphone') + ': ' + e.error + ', starting again'); };
    r.onend = function () {
      running = false; if (heard.trim()) flush(); if (!mode) return;
      if (document.hidden) status('Paused: Chrome stops hearing in a tab that is off screen. It starts again by itself when Canopy Sentinel is in front (the Meet can stay behind it)');
      setTimeout(function () { restart(r); }, 250);
    };
    return r;
  }
  function restart(r) {
    if (!mode || rec !== r || running || document.hidden) return;
    try { if (mode === 'meet' && track && track.readyState === 'live') r.start(track); else if (mode === 'mic') r.start(); } catch (err) { }
  }
  // a recogniser that stopped (an error, the tab hidden, Chrome's own time limit) is started again within two seconds
  setInterval(function () { if (mode && rec && !running && !document.hidden) restart(rec); }, 2000);
  document.addEventListener('visibilitychange', function () {
    if (!mode || document.hidden) return;
    status(mode === 'meet' ? 'Hearing the Google Meet: questions are answered, orders are carried out' : 'Hearing the room through the microphone: questions are answered, orders are carried out');
    if (rec && !running) restart(rec); });
  function stopAll(msg) {
    mode = ''; clearTimeout(timer); heard = '';
    if (rec) { try { rec.abort(); } catch (err) { } rec = null; }
    if (stream) { stream.getTracks().forEach(function (t) { try { t.stop(); } catch (err) { } }); stream = null; }
    if (mic) { mic.getTracks().forEach(function (t) { try { t.stop(); } catch (err) { } }); mic = null; }
    if (actx) { try { actx.close(); } catch (err) { } actx = null; }
    track = null; status(msg || 'Not listening'); buttons();
  }
  async function startMeet() {
    if (!SRclass()) { status('This browser has no speech recognition: type the question'); return; }
    if (!navigator.mediaDevices || !navigator.mediaDevices.getDisplayMedia) { status('This browser cannot share a tab: use the microphone'); return; }
    stopAll('Choose the Google Meet tab and keep Also share tab audio on');
    // the sound mixer is made at the press itself, so Chrome lets it run (made after the share box closes, it can stay silent: 20 Dec rehearsal)
    try { actx = new (window.AudioContext || window.webkitAudioContext)(); } catch (err) { actx = null; }
    var cc = window.CaptureController ? new CaptureController() : null;
    var opts = { video: { displaySurface: 'browser', frameRate: 1 },
      audio: { suppressLocalAudioPlayback: false, echoCancellation: false, noiseSuppression: false, autoGainControl: false },
      preferCurrentTab: false, selfBrowserSurface: 'exclude', surfaceSwitching: 'exclude', systemAudio: 'include' };
    if (cc) opts.controller = cc;
    try { stream = await navigator.mediaDevices.getDisplayMedia(opts); }
    catch (err) { stopAll('Meet not connected: ' + (err && err.name === 'NotAllowedError' ? 'the share was cancelled' : ((err && err.message) || err))); return; }
    if (cc && cc.setFocusBehavior) { try { cc.setFocusBehavior('no-focus-change'); } catch (err) { } }
    track = stream.getAudioTracks()[0];
    if (!track) { stopAll('No sound came with that share: press again, pick the Meet tab and turn on Also share tab audio'); return; }
    var ended = function () { if (mode === 'meet') stopAll('The Meet share ended'); };
    track.onended = ended; stream.getVideoTracks().forEach(function (v) { v.onended = ended; });
    // the presenter's own voice is not in the Meet tab's sound, so the microphone is mixed in: his requests are heard too
    var meetTrack = track;
    try { mic = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } }); } catch (err) { mic = null; }
    useMix = false; meetAn = null; micAn = null;
    if (actx) {
      try {
        if (actx.state !== 'running') { try { await actx.resume(); } catch (err) { } }
        var dest = actx.createMediaStreamDestination(), ms = actx.createMediaStreamSource(new MediaStream([meetTrack]));
        meetAn = actx.createAnalyser(); meetAn.fftSize = 2048; ms.connect(meetAn); ms.connect(dest);
        if (mic) { var mm = actx.createMediaStreamSource(mic); micAn = actx.createAnalyser(); micAn.fftSize = 2048; mm.connect(micAn); mm.connect(dest); }
        if (actx.state === 'running') { track = dest.stream.getAudioTracks()[0] || meetTrack; useMix = track !== meetTrack; }
      } catch (err) { lastErr = 'mixer: ' + err.message; }
    }
    if (!useMix) track = meetTrack;
    var own = useMix ? (mic ? ' and your own voice' : ' (the microphone was not allowed, so only the call is heard)') : ' (the call alone: the sound mixer did not start)';
    mode = 'meet'; rec = makeRec();
    try { rec.start(track); status('Hearing the Google Meet' + own + ': questions are answered, orders are carried out'); }
    catch (err) {
      lastErr = 'start: ' + err.message;
      // a Chrome that cannot hear a tab directly hears the room instead: the call on the speakers reaches the microphone
      try { mode = 'mic'; rec = makeRec(); rec.start(); status('This Chrome cannot hear the tab directly (' + err.message + '): hearing the room instead, keep the call on the speakers'); }
      catch (e2) { stopAll('Microphone: ' + e2.message); return; }
    }
    buttons();
  }
  function startMic() {
    if (!SRclass()) { status('This browser has no speech recognition: type the question'); return; }
    stopAll(); mode = 'mic'; rec = makeRec();
    try { rec.start(); status('Hearing the room through the microphone'); } catch (err) { stopAll('Microphone: ' + err.message); return; }
    buttons();
  }
  document.addEventListener('click', function (ev) {
    var t = ev.target && ev.target.closest ? ev.target.closest('#ask_meet, #ask_listen') : null; if (!t) return;
    ev.preventDefault();
    if (t.id === 'ask_meet') { if (mode === 'meet') stopAll(); else startMeet(); }
    else { if (mode === 'mic') stopAll(); else startMic(); }
  }, true);
  // the hands: the server sends steps (open a tab, show a line, press a button, scroll), played in order; a new order replaces the steps still waiting
  var steps = [], busy = false, sayT = null;
  function float(show) { var f = el('ask_float'); if (f) f.style.display = show ? 'block' : 'none'; }
  function say(t, hold) { var s = el('ask_float_say'); if (!s) return; clearTimeout(sayT); s.textContent = t || ''; s.style.display = t ? 'block' : 'none';
    if (t) { float(true); sayT = setTimeout(function () { s.style.display = 'none'; }, hold || 15000); } }
  function openTab(name) {
    var a = null; document.querySelectorAll('.navbar a.nav-link, .navbar a[data-value]').forEach(function (x) { if (!a && ((x.getAttribute('data-value') || '') === name || x.textContent.trim() === name)) a = x; });
    if (!a || a.classList.contains('active')) return;
    var show = function () { try { if (window.bootstrap && bootstrap.Tab) bootstrap.Tab.getOrCreateInstance(a).show(); else a.click(); } catch (err) { a.click(); } };
    show(); window.scrollTo({ top: 0, behavior: 'smooth' });
    setTimeout(function () { if (!a.classList.contains('active')) { a.click(); show(); } }, 400); }
  function scrollDo(d) { var h = window.innerHeight * 0.7, max = document.documentElement.scrollHeight - window.innerHeight;
    if (d === 'top') window.scrollTo({ top: 0, behavior: 'smooth' }); else if (d === 'bottom') window.scrollTo({ top: max, behavior: 'smooth' });
    else if (d === 'up') window.scrollBy({ top: -h, behavior: 'smooth' }); else if (d === 'down') window.scrollBy({ top: h, behavior: 'smooth' });
    else if (d === 'slow' && max > 60) { setTimeout(function () { window.scrollTo({ top: max, behavior: 'smooth' }); }, 3000); setTimeout(function () { window.scrollTo({ top: 0, behavior: 'smooth' }); }, 6800); } }
  function glow() { var p = document.querySelector('.tab-content > .tab-pane.active'); if (!p) return; p.style.outline = '3px solid #E69F00'; p.style.outlineOffset = '4px'; setTimeout(function () { p.style.outline = ''; }, 2500); }
  function play() {
    if (busy || !steps.length) return; busy = true; var s = steps.shift();
    try {
      if (s.tab) openTab(s.tab);
      if (s.say !== undefined && s.say !== null) say(s.say, s.wait ? s.wait + 3000 : 15000);
      if (s.click) { var b = el(s.click); if (b) b.click(); }
      if (s.scroll) setTimeout(function () { scrollDo(s.scroll); }, 350);
      if (s.scrollto) setTimeout(function () { var e = el(s.scrollto); if (e) e.scrollIntoView({ behavior: 'smooth', block: 'start' }); }, 350);
      if (s.glow) glow();
      if (s.guide) { var g = s.guide; setTimeout(function () { guideSend(g); }, s.delay || 1600); }
    } catch (err) { }
    playT = setTimeout(function () { busy = false; play(); }, s.wait || 700);
  }
  var playT = null;
  // the tab guides: the guide of a tab gets the tab's own screen text (its own box left out) with the question's id, and answers from it on the server
  function paneOf(tab) { var p = null; document.querySelectorAll('.tab-content > .tab-pane').forEach(function (x) { if (!p && x.getAttribute('data-value') === tab) p = x; }); return p; }
  function guideSend(g) {
    if (!window.Shiny || !Shiny.setInputValue) return; var p = paneOf(g.tab), t = '';
    if (p) { t = p.innerText || ''; var gb = p.querySelector('.ask-guide'); if (gb && gb.innerText) t = t.replace(gb.innerText, ''); }
    t = t.replace(/[ \t]+/g, ' ').replace(/\n\s*\n+/g, '\n').trim().slice(0, 4000);
    Shiny.setInputValue('ask_guide', { tab: g.tab, id: g.id, text: t, t: Date.now() }, { priority: 'event' });
  }
  function guideTyped(box) {
    var i = box ? box.querySelector('input') : null, q = i ? i.value.trim() : ''; if (!q || !window.Shiny) return; i.value = '';
    Shiny.setInputValue('guide_typed', { tab: box.getAttribute('data-tab'), q: q, t: Date.now() }, { priority: 'event' });
  }
  document.addEventListener('click', function (ev) { var b = ev.target && ev.target.closest ? ev.target.closest('.ask-guide-go') : null; if (!b) return; ev.preventDefault(); guideTyped(b.closest('.ask-guide')); }, true);
  document.addEventListener('keydown', function (ev) {
    if (ev.key !== 'Enter' || !ev.target || !ev.target.closest || ev.target.tagName !== 'INPUT') return; var box = ev.target.closest('.ask-guide'); if (!box) return;
    ev.preventDefault(); guideTyped(box); }, true);
  function hands() {
    if (!window.Shiny || !Shiny.addCustomMessageHandler) return false;
    Shiny.addCustomMessageHandler('ask_do', function (m) { steps = (m && m.steps) ? m.steps.slice() : []; clearTimeout(playT); busy = false; play(); });
    if (window.jQuery) jQuery(document).on('shiny:value', function (e) { if (e.name === 'ask_float_body' && e.value && e.value.html && e.value.html.trim()) setTimeout(function () { if (!steps.length && !busy) say(''); float(true); }, 0); });
    return true;
  }
  if (!hands()) document.addEventListener('DOMContentLoaded', hands);
  window.__canopyAsk = { send: send, meet: startMeet, mic: startMic, stop: stopAll, steps: function () { return steps.length; },
    state: function () { return { mode: mode, track: track ? track.readyState : '', sr: !!SRclass(), gdm: !!(navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia), cc: !!window.CaptureController }; } };
})();
