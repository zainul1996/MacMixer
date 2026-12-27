const $ = (id) => document.querySelector(id);
const params = new URLSearchParams(location.search);
const allSites = { origins: ["https://*/*", "http://*/*"] };
let tab, scope, state, all, site, interval;
let token = params.get("token");
let pending = Promise.resolve();
let dragging = false;

function feedback(text) {
  $("#feedback").textContent = text;
  $("#feedback").hidden = !text;
}

function notice(heading, detail, retry = false) {
  clearInterval(interval);
  $("main").hidden = true;
  $("#notice").hidden = false;
  $("#heading").textContent = heading;
  $("#detail").textContent = detail;
  $("#retry").hidden = !retry;
}

function volume(percent) {
  const slider = $("#gain");
  slider.value = percent;
  slider.style.setProperty("--gain", percent + "%");
  slider.setAttribute("aria-valuetext", percent + "%");
  $("#reset").textContent = percent + "%";
}

function render(value) {
  if (!value || value.offline) {
    $("#status").textContent = "Offline";
    $("#status").classList.remove("online");
    return notice(
      "Open MacMixer on your Mac",
      "Choose Set up Chrome in the menu bar if this is your first connection.",
      true,
    );
  }
  if (value.expired)
    return notice("This tab changed", "Open MacMixer again from the tab you want to control.");
  if (value.requiresClick)
    return feedback(
      "For temporary access, click MacMixer in Chrome’s toolbar on this tab and choose Just this tab.",
    );
  state = value;
  token = value.token;
  $("#notice").hidden = true;
  $("main").hidden = false;
  $("#title").textContent = value.title || $("#site").textContent;
  $("#title").title = $("#title").textContent;
  $("#mute").title = value.muted ? "Unmute tab" : "Mute tab";
  $("#mute").setAttribute("aria-pressed", value.muted);
  $("#waves").style.display = value.muted ? "none" : "";
  $("#cross").style.display = value.muted ? "" : "none";
  $(".slider").hidden = value.capability !== "volume";
  if (!dragging) volume(Math.round(value.gain * 100));
  $("#permission").hidden = value.capability !== "permission";
  const reason = $("#reason");
  reason.hidden = !["unsupported", "conflict"].includes(value.capability);
  reason.textContent =
    value.capability === "conflict"
      ? "This player overrides volume changes. Mute is still available."
      : value.audible
        ? "No compatible player found. You can still mute this tab."
        : "Play audio or video to show the volume slider.";
  $("#scope").textContent = all
    ? "All sites"
    : site
      ? "This site"
      : value.temporary
        ? "This tab only"
        : "Mute only";
  $("#automatic").textContent = all ? "Remove all site access" : "Allow all sites";
  $("#remove").hidden = all || !(site || value.temporary);
  $("#remove").textContent = site ? "Remove site access" : "End temporary access";
}

function send(action, options = {}) {
  const request = { action, id: tab.id, url: tab.url, token, ...options };
  pending = pending
    .then(async () => {
      const result = await chrome.runtime.sendMessage(request);
      if (!dragging || action !== "gain") render(result);
    })
    .catch(() => render(null));
  return pending;
}

async function access() {
  [all, site] = await Promise.all([allSites, scope].map((rule) => chrome.permissions.contains(rule)));
}

async function permission(rule, remove) {
  feedback("");
  try {
    const changed = await (remove ? chrome.permissions.remove(rule) : chrome.permissions.request(rule));
    if (!changed) feedback("Access unchanged. You can still mute the tab.");
    await access();
    if (changed && state.temporary) await send("release");
    await send("refresh");
    if (changed) toggleAccess(false);
  } catch {
    feedback("Chrome couldn’t change access. Check the extension’s site settings.");
  }
}
function toggleAccess(show) {
  $("#access").hidden = !show;
  $("#manage").setAttribute("aria-expanded", show);
  $("#manage").textContent = show ? "Done" : "Manage access";
}
$("#retry").onclick = () => location.reload();
$("#manage").onclick = () => toggleAccess($("#access").hidden);
$("#grant").onclick = () => permission(scope, false);
$("#automatic").onclick = () => permission(allSites, all);
$("#remove").onclick = () => (site ? permission(scope, true) : send("release"));
$("#temporary").onclick = () => send("temporary");
$("#mute").onclick = () => send("mute", { muted: !state.muted });
$("#gain").oninput = (event) => {
  dragging = true;
  const percent = event.target.valueAsNumber;
  volume(percent);
  send("gain", { gain: percent / 100 });
};
$("#gain").onchange = async () => {
  await pending;
  dragging = false;
  send("state");
};
$("#reset").onclick = () => send("gain", { gain: 1 });

async function start() {
  if (!(await chrome.runtime.sendMessage("connect"))) return render(null);
  $("#status").textContent = "Connected";
  $("#status").classList.add("online");
  tab = token
    ? await chrome.tabs.get(Number(params.get("tab")))
    : (await chrome.tabs.query({ active: true, currentWindow: true }))[0];
  const url = new URL(tab.url);
  if (
    tab.incognito ||
    !/^https?:$/.test(url.protocol) ||
    ["chromewebstore.google.com", "chrome.google.com"].includes(url.hostname)
  ) {
    return notice(
      "Open a media tab",
      "Choose a regular website with audio or video. Chrome restricts extensions on this page.",
    );
  }
  scope = { origins: [url.protocol + "//" + url.hostname + "/*"] };
  $("#site").textContent = url.hostname;
  const icon = new URL(chrome.runtime.getURL("/_favicon/"));
  icon.searchParams.set("pageUrl", url.href);
  icon.searchParams.set("size", "32");
  $("#favicon").onerror = () => ($("#favicon").hidden = true);
  $("#favicon").src = icon.href;
  await access();
  await send("refresh");
  if (state)
    interval = setInterval(() => {
      if (!dragging) send("state");
    }, 800);
}
start().catch(() => notice("Tab unavailable", "Reopen MacMixer on the tab you want to control."));
