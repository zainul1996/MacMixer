const host = "org.macmixer.bridge";
const pages = new Map();
let native;
let session;
let revision = 0;
let timer;

function disconnect(page) {
  for (const frame of page.frames.values()) frame.port.disconnect();
  page.frames.clear();
}

function drop(id) {
  const page = pages.get(id);
  if (page) disconnect(page);
  pages.delete(id);
  schedule();
}

function allowed(tab) {
  return Number.isInteger(tab.id) && !tab.incognito && /^https?:/.test(tab.url);
}

async function register(tab, inject = true) {
  if (!native || !allowed(tab)) return;
  const connection = native;
  const top = await chrome.webNavigation.getFrame({ tabId: tab.id, frameId: 0 }).catch(() => null);
  if (connection !== native || !top || top.url !== tab.url) return;
  let page = pages.get(tab.id);
  if (page && page.document !== top.documentId) drop(tab.id);
  if (!pages.has(tab.id)) {
    pages.set(tab.id, {
      document: top.documentId,
      url: top.url,
      token: crypto.randomUUID().toUpperCase(),
      frames: new Map(),
      gain: 1,
      tab,
      permitted: false,
    });
  }
  page = pages.get(tab.id);
  page.tab = tab;
  if (tab.favIconUrl && page.iconKey !== tab.favIconUrl) {
    page.iconKey = tab.favIconUrl;
    page.icon = undefined;
    loadIcon(page, tab);
  }
  schedule();
  if (!inject) return;
  page.permitted = page.temporary || (await hasAccess(tab.url));
  if (!page.permitted || page !== pages.get(tab.id)) {
    schedule();
    return;
  }
  await chrome.scripting
    .executeScript({
      target: page.temporary
        ? { tabId: tab.id, documentIds: [page.document] }
        : { tabId: tab.id, allFrames: true },
      files: ["media.js"],
    })
    .catch(() => {});
  schedule();
}

// Only ask the browser's internal cache. Never fetch a site's favicon URL.
async function loadIcon(page, tab) {
  try {
    const local = new URL(chrome.runtime.getURL("/_favicon/"));
    local.searchParams.set("pageUrl", tab.url);
    local.searchParams.set("size", "32");
    const response = await fetch(local.href, { redirect: "error" });
    if (!response.ok) return;
    const bitmap = await createImageBitmap(await response.blob());
    const ctx = new OffscreenCanvas(32, 32).getContext("2d");
    ctx.drawImage(bitmap, 0, 0, 32, 32);
    bitmap.close();
    if (page !== pages.get(tab.id) || page.iconKey !== tab.favIconUrl) return;
    const pixels = ctx.getImageData(0, 0, 32, 32).data;
    page.icon = btoa(String.fromCharCode(...pixels));
    schedule();
  } catch {
    // No cached image. The native panel provides a generic fallback.
  }
}

function capability(page) {
  const frames = [...page.frames.values()];
  if (frames.some((f) => f.status === "conflict")) return "conflict";
  if (frames.some((f) => f.status === "ready")) return "volume";
  return page.permitted ? "unsupported" : "permission";
}

function schedule() {
  if (!native || timer) return;
  timer = setTimeout(() => {
    timer = null;
    if (!native) return;
    const tabs = [];
    for (const page of pages.values()) {
      const { tab, token, gain } = page;
      if (!tab.audible && !tab.mutedInfo?.muted && gain === 1) continue;
      tabs.push({
        id: tab.id,
        token,
        // Reserve room for all titles and control state in the 256 KiB frame.
        ...(page.icon && tabs.length < 20 ? { icon: page.icon } : {}),
        title: (tab.title || "Chrome tab").slice(0, 140).toWellFormed(),
        muted: !!tab.mutedInfo?.muted,
        audible: !!tab.audible,
        capability: capability(page),
        gain,
      });
      if (tabs.length >= 128) break;
    }
    native.postMessage({
      session,
      version: chrome.runtime.getManifest().version,
      revision: ++revision,
      tabs,
    });
  }, 35);
}

chrome.runtime.onConnect.addListener((port) => {
  const sender = port.sender;
  const page = pages.get(sender.tab?.id);
  if (
    port.name !== "media" ||
    !native ||
    !page ||
    sender.tab.incognito ||
    (sender.frameId === 0 && sender.documentId !== page.document)
  ) {
    port.disconnect();
    return;
  }
  const frame = { port, status: "empty" };
  page.frames.set(sender.documentId, frame);
  port.onDisconnect.addListener(() => {
    if (page.frames.get(sender.documentId) === frame) page.frames.delete(sender.documentId);
    schedule();
  });
  port.onMessage.addListener(({ status }) => {
    frame.status = status;
    if (status === "conflict") {
      page.gain = 1;
      for (const other of page.frames.values()) other.port.postMessage({ gain: 1 });
    }
    schedule();
  });
  port.postMessage({ gain: page.gain });
});

async function command(message) {
  const page = pages.get(message.id);
  if (!page || session !== message.session || page.token !== message.token) return;
  const target = { tabId: message.id, frameId: 0 };
  const top = await chrome.webNavigation.getFrame(target);
  if (page !== pages.get(message.id) || page.document !== top?.documentId || page.token !== message.token)
    return;
  switch (message.action) {
    case "enable":
    case "focus": {
      const tab = await chrome.tabs.update(message.id, { active: true });
      await chrome.windows.update(tab.windowId, { focused: true });
      if (message.action === "enable" && pages.get(tab.id) === page) {
        try {
          await chrome.action.openPopup({ windowId: tab.windowId });
        } catch {
          // Older versions and managed browsers may disallow programmatic toolbar popups.
          const url = new URL(chrome.runtime.getURL("popup.html"));
          url.searchParams.set("tab", tab.id);
          url.searchParams.set("token", page.token);
          await chrome.windows.create({ type: "popup", width: 360, height: 425, url: url.href });
        }
      }
      break;
    }
    case "mute":
      if (typeof message.muted !== "boolean") return;
      page.tab = await chrome.tabs.update(message.id, { muted: message.muted });
      break;
    case "gain":
      if (
        (capability(page) !== "volume" && message.gain !== 1) ||
        !Number.isFinite(message.gain) ||
        message.gain < 0 ||
        message.gain > 1
      )
        return;
      page.gain = message.gain;
      for (const frame of page.frames.values()) frame.port.postMessage({ gain: page.gain });
      break;
    default:
      return;
  }
  schedule();
}

async function scan() {
  for (const tab of await chrome.tabs.query({})) {
    if (tab.audible || tab.mutedInfo?.muted || pages.has(tab.id)) register(tab);
  }
  schedule();
}

function connect() {
  if (native) return;
  const port = chrome.runtime.connectNative(host);
  native = port;
  session = crypto.randomUUID().toUpperCase();
  let pending = Promise.resolve();
  port.onMessage.addListener((message) => {
    pending = pending.then(() => command(message)).catch(schedule);
  });
  port.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    if (native !== port) return;
    native = null;
    for (const page of pages.values()) disconnect(page);
    pages.clear();
    chrome.alarms.create("reconnect", { delayInMinutes: 0.5 });
  });
  scan();
}

chrome.tabs.onUpdated.addListener((id, change, tab) => {
  if (!allowed(tab)) return drop(id);
  if (!pages.has(id) && !tab.audible && !tab.mutedInfo?.muted) return;
  register(tab, !pages.has(id) || change.status === "complete");
});
chrome.tabs.onRemoved.addListener(drop);
chrome.tabs.onReplaced.addListener((_, old) => {
  drop(old);
  scan();
});
chrome.webNavigation.onCommitted.addListener(({ tabId, frameId }) => {
  if (frameId === 0) {
    drop(tabId);
    chrome.tabs
      .get(tabId)
      .then((tab) => {
        if (tab.audible || tab.mutedInfo?.muted) register(tab);
      })
      .catch(schedule);
  } else if (pages.has(tabId))
    chrome.tabs
      .get(tabId)
      .then((tab) => register(tab))
      .catch(schedule);
});
chrome.webNavigation.onHistoryStateUpdated.addListener(({ tabId, frameId, url }) => {
  const page = pages.get(tabId);
  if (!page || frameId !== 0 || page.url === url) return;
  page.url = url;
  page.token = crypto.randomUUID().toUpperCase();
  page.gain = 1;
  for (const frame of page.frames.values()) frame.port.postMessage({ reset: true });
  schedule();
});
async function hasAccess(address) {
  const url = new URL(address);
  if (!/^https?:$/.test(url.protocol)) return false;
  return chrome.permissions.contains({ origins: [url.protocol + "//" + url.hostname + "/*"] });
}

async function recheckAccess(page) {
  const permitted = page.temporary || (await hasAccess(page.tab.url));
  if (pages.get(page.tab.id) !== page) return;
  page.permitted = permitted;
  if (!permitted) {
    disconnect(page);
    page.gain = 1;
  } else {
    for (const [key, frame] of page.frames) {
      if (frame.port.sender.frameId !== 0 && !(await hasAccess(frame.port.sender.url))) {
        frame.port.disconnect();
        page.frames.delete(key);
      }
    }
  }
  schedule();
}

chrome.permissions.onAdded.addListener(scan);
chrome.permissions.onRemoved.addListener(() => {
  for (const page of pages.values()) {
    recheckAccess(page).catch(() => {});
  }
});
chrome.alarms.onAlarm.addListener(connect);
// Only the extension popup may request control. Bind every subsequent action to
// the original document, including when the popup lives in a separate window.
async function popup(message) {
  if (!native) return { offline: true };
  const { id, token, action } = message;
  const tab = await chrome.tabs.get(id);
  if (!allowed(tab) || tab.url !== message.url) return { expired: true };
  if (!pages.has(id) || action === "refresh") await register(tab);
  const page = pages.get(id);
  if (!page || (token && token !== page.token)) return { expired: true };
  if (action === "temporary" && token) {
    try {
      await chrome.scripting.executeScript({
        target: { tabId: id, documentIds: [page.document] },
        files: ["media.js"],
      });
      page.temporary = page.permitted = true;
    } catch {
      return { requiresClick: true };
    }
    schedule();
  } else if (action === "release" && token) {
    page.temporary = false;
    await recheckAccess(page);
  } else if (action === "mute" || action === "gain") {
    await command({ ...message, session });
  }
  if (page !== pages.get(id) || (token && token !== page.token)) return { expired: true };
  return {
    token: page.token,
    title: page.tab.title,
    muted: !!page.tab.mutedInfo?.muted,
    gain: page.gain,
    temporary: !!page.temporary,
    capability: capability(page),
    audible: !!page.tab.audible,
  };
}
chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (
    sender.id !== chrome.runtime.id ||
    sender.url?.split("?")[0] !== chrome.runtime.getURL("popup.html")
  )
    return;
  if (message === "connect") {
    connect();
    setTimeout(() => respond(!!native), 250);
  } else popup(message).then(respond, () => respond({ expired: true }));
  return true;
});
connect();
