// One controller per isolated frame. Closing its port releases every owned write.
(() => {
  if (globalThis.macMixerAttached) return;
  globalThis.macMixerAttached = true;
  const port = chrome.runtime.connect({ name: "media" });
  const players = new Map();
  let gain = 1;
  let failed = false;
  let lastStatus;
  let disposed = false;
  const playbackEvents = ["playing", "pause", "ended", "emptied", "loadeddata"];
  const close = (a, b) => Math.abs(a - b) < 0.00001;

  function write(player, state) {
    // A page write can precede its queued volumechange event.
    if (!close(player.volume, state.owned)) state.base = player.volume;
    const value = state.base * gain;
    state.owned = value;
    player.volume = value;
    if (!close(player.volume, value)) fail();
  }

  function restore(player, state) {
    player.removeEventListener("volumechange", state.changed);
    for (const event of playbackEvents) player.removeEventListener(event, report);
    if (close(player.volume, state.owned)) player.volume = state.base;
    players.delete(player);
  }

  function fail() {
    if (failed) return;
    failed = true;
    players.forEach((state, player) => restore(player, state));
    report();
  }

  function report() {
    const playing = [...players.keys()].some(
      (player) => !player.paused && !player.ended && !player.muted && player.readyState >= 2,
    );
    const status = failed ? "conflict" : playing ? "ready" : "empty";
    if (status !== lastStatus && !disposed) {
      lastStatus = status;
      port.postMessage({ status });
    }
  }

  function attach(player) {
    if (players.has(player) || failed) return;
    const state = { base: player.volume, owned: player.volume, changes: [] };
    state.changed = () => {
      report();
      if (close(player.volume, state.owned)) return;
      // Treat outside writes as a new baseline. Stop fighting a persistent player.
      state.base = player.volume;
      const now = performance.now();
      state.changes = state.changes.filter((time) => now - time < 1000);
      if (gain !== 1 && state.changes.push(now) > 4) return fail();
      write(player, state);
    };
    players.set(player, state);
    player.addEventListener("volumechange", state.changed);
    for (const event of playbackEvents) player.addEventListener(event, report);
    write(player, state);
  }

  const observer = new MutationObserver((records) => {
    if (failed) return;
    for (const record of records) {
      for (const node of record.addedNodes) {
        if (node.nodeType !== 1) continue;
        if (node.matches("audio,video")) attach(node);
        node.querySelectorAll("audio,video").forEach(attach);
      }
    }
    players.forEach((state, player) => {
      if (!player.isConnected) restore(player, state);
    });
    report();
  });

  function teardown() {
    if (disposed) return;
    disposed = true;
    globalThis.macMixerAttached = false;
    observer.disconnect();
    players.forEach((state, player) => restore(player, state));
    window.removeEventListener("pagehide", teardown);
    port.disconnect();
  }

  port.onDisconnect.addListener(teardown);
  window.addEventListener("pagehide", teardown);
  port.onMessage.addListener((message) => {
    if (message.reset) {
      gain = 1;
      failed = false;
      document.querySelectorAll("audio,video").forEach(attach);
    } else if (!failed && Number.isFinite(message.gain) && message.gain >= 0 && message.gain <= 1) {
      gain = message.gain;
    } else return;
    players.forEach((state, player) => write(player, state));
    report();
  });
  observer.observe(document, { childList: true, subtree: true });
  document.querySelectorAll("audio,video").forEach(attach);
  report();
})();
