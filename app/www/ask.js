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
  function makeRec() {
    var SR = SRclass(), r = new SR(); r.lang = 'en-IN'; r.continuous = true; r.interimResults = true;
    r.onresult = function (e) {
      var interim = '';
      for (var i = e.resultIndex; i < e.results.length; i++) { var x = e.results[i]; if (x.isFinal) heard += x[0].transcript + ' '; else interim += x[0].transcript; }
      live((heard + interim).trim());
      clearTimeout(timer);
      if (heard.trim()) timer = setTimeout(function () { var q = heard; heard = ''; send(q); }, QUIET_MS);
    };
    r.onerror = function (e) { if (e.error !== 'no-speech' && e.error !== 'aborted') status((mode === 'meet' ? 'Meet' : 'Microphone') + ': ' + e.error); };
    r.onend = function () {
      if (!mode) return;
      setTimeout(function () {
        if (!mode || rec !== r) return;
        try { if (mode === 'meet' && track && track.readyState === 'live') r.start(track); else if (mode === 'mic') r.start(); } catch (err) { }
      }, 250);
    };
    return r;
  }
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
    // the presenter's own voice is not in the Meet tab's sound, so the microphone is mixed in: her requests are heard too
    var meetTrack = track;
    try { mic = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true } }); } catch (err) { mic = null; }
    try {
      actx = new (window.AudioContext || window.webkitAudioContext)(); var dest = actx.createMediaStreamDestination();
      actx.createMediaStreamSource(new MediaStream([meetTrack])).connect(dest);
      if (mic) actx.createMediaStreamSource(mic).connect(dest);
      if (actx.state === 'suspended') { try { await actx.resume(); } catch (err) { } }
      track = dest.stream.getAudioTracks()[0] || meetTrack;
    } catch (err) { track = meetTrack; }
    var own = mic ? ' and your own voice' : ' (the microphone was not allowed, so only the call is heard)';
    mode = 'meet'; rec = makeRec();
    try { rec.start(track); status('Hearing the Google Meet' + own + ': questions are answered, and a request to improve the model starts a run'); }
    catch (err) { stopAll('This Chrome cannot hear a tab (' + err.message + '): use the microphone with the call on speakers'); return; }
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
  window.__canopyAsk = { send: send, meet: startMeet, mic: startMic, stop: stopAll,
    state: function () { return { mode: mode, track: track ? track.readyState : '', sr: !!SRclass(), gdm: !!(navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia), cc: !!window.CaptureController }; } };
})();
