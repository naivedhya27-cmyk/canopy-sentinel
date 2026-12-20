// pick.js - the Browse button opens straight on the demo files (her word, 20 Dec 2026: "whenever I click browse, it should
// automatically land on the file that I want to browse").
// Chrome's own file picker (File System Access API) remembers its folder per id; the first time it starts in the Music folder,
// where the demo recordings are staged. The chosen file goes into Shiny's own file box, so the upload, its bar and its name run
// exactly as with the old dialog. A browser without that picker keeps the old dialog.
(function () {
  var TYPES = [{ description: 'Recordings and photos',
    accept: { 'audio/*': ['.mp3', '.wav', '.m4a', '.flac', '.ogg'], 'image/*': ['.jpg', '.jpeg', '.png'] } }];
  var passing = false;
  function put(inp, file) {
    var dt = new DataTransfer(); dt.items.add(file);
    inp.files = dt.files;
    inp.dispatchEvent(new Event('change', { bubbles: true }));
  }
  window.__canopyPick = { put: put };
  document.addEventListener('click', function (e) {
    if (passing || typeof window.showOpenFilePicker !== 'function' || !e.target.closest) return;
    var inp = document.getElementById('up');
    var hit = e.target.closest('.btn-file, label.input-group-btn, label[for="up"]');
    if (!inp || !hit || (!hit.contains(inp) && hit.getAttribute('for') !== 'up')) return;
    e.preventDefault(); e.stopPropagation();
    window.showOpenFilePicker({ id: 'canopy-demo', startIn: 'music', types: TYPES, multiple: false })
      .then(function (hs) { return hs[0].getFile(); })
      .then(function (f) { put(inp, f); })
      .catch(function (err) {
        if (err && err.name === 'AbortError') return;
        passing = true; try { inp.click(); } catch (x) {} passing = false;
      });
  }, true);
})();
