import { test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import vm from "node:vm";

const root = new URL("../Extensions/Chrome/", import.meta.url);
const read = (name) => readFile(new URL(name, root), "utf8");

test("unpacked ID matches the single allowed origin", async () => {
  const spec = JSON.parse(await read("manifest.json"));
  const encoded = createHash("sha256").update(Buffer.from(spec.key, "base64")).digest("hex");
  const id = encoded.slice(0, 32).replace(/./g, (c) => String.fromCharCode(97 + parseInt(c, 16)));
  const bridge = await readFile(
    new URL("../Packages/MixerKit/Sources/MixerKit/Bridge.swift", import.meta.url),
    "utf8",
  );
  assert.ok(bridge.includes("chrome-extension://" + id + "/"));
  assert.equal(spec.incognito, "not_allowed");
  assert.equal(spec.host_permissions, undefined);
  for (const name of ["popup.js", "media.js", "worker.js"]) new vm.Script(await read(name));
});

test("permission denial preserves mute, excludes private pages and rejects stale identities", async () => {
  const noOp = { addListener() {} };
  const updates = [],
    messages = [];
  const page = { id: 4, audible: true, title: "example", url: "https://example.org/" };
  const port = { onMessage: noOp, onDisconnect: noOp, postMessage: (message) => messages.push(message) };
  const chrome = {
    runtime: {
      getManifest: () => ({ version: "0.2.0" }),
      connectNative: () => port,
      onMessage: noOp,
      onConnect: noOp,
    },
    tabs: {
      query: async () => [
        page,
        { ...page, id: 5, incognito: true },
        { ...page, id: 6, url: "chrome://settings" },
      ],
      onRemoved: noOp,
      onReplaced: noOp,
      onUpdated: noOp,
      update: async (id, change) => {
        updates.push({ id, change });
        return page;
      },
    },
    scripting: { executeScript: () => assert.fail("No permission") },
    permissions: { contains: async () => false, onAdded: noOp, onRemoved: noOp },
    webNavigation: {
      getFrame: async () => ({ url: page.url, documentId: "current" }),
      onCommitted: noOp,
      onHistoryStateUpdated: noOp,
    },
    alarms: { onAlarm: noOp },
  };
  const context = vm.createContext({ chrome, crypto, setTimeout, URL });
  vm.runInContext(await read("worker.js"), context);
  await new Promise((resolve) => setTimeout(resolve, 80));
  const { session, tabs } = messages.at(-1);
  assert.equal(tabs.length, 1);
  assert.equal(tabs[0].capability, "permission");
  assert.equal("url" in tabs[0], false);
  const mute = { id: 4, session, token: tabs[0].token, action: "mute", muted: true };
  await context.command({ ...mute, session: "other" });
  await context.command({ ...mute, token: "other" });
  assert.equal(updates.length, 0);
  await context.command(mute);
  assert.equal(updates[0].id, 4);
  assert.equal(updates[0].change.muted, true);
  chrome.webNavigation.getFrame = async () => ({ documentId: "other" });
  await context.command(mute);
  assert.equal(updates.length, 1);
});

test("revoking one site leaves other sites at their adjusted levels", async () => {
  const noOp = { addListener() {} };
  const chrome = {
    runtime: {
      getManifest: () => ({ version: "0.2.0" }),
      connectNative: () => ({ onMessage: noOp, onDisconnect: noOp, postMessage() {} }),
      onMessage: noOp,
      onConnect: noOp,
    },
    tabs: { query: async () => [], onRemoved: noOp, onReplaced: noOp, onUpdated: noOp },
    webNavigation: { onCommitted: noOp, onHistoryStateUpdated: noOp },
    permissions: {
      contains: async ({ origins }) => origins[0] === "https://kept.example/*",
      onAdded: noOp,
      onRemoved: noOp,
    },
    alarms: { onAlarm: noOp },
  };
  const context = vm.createContext({ chrome, crypto, setTimeout, URL });
  vm.runInContext((await read("worker.js")) + "\nglobalThis.openPages = pages;", context);
  const makePage = (id, host) => ({
    tab: { id, url: "https://" + host + ".example/" },
    gain: 0.25,
    frames: new Map(),
    permitted: true,
  });
  const first = makePage(1, "removed"),
    second = makePage(2, "kept");
  context.openPages.set(1, first);
  context.openPages.set(2, second);
  await Promise.all([context.recheckAccess(first), context.recheckAccess(second)]);
  assert.equal(first.gain, 1);
  assert.equal(first.permitted, false);
  assert.equal(second.gain, 0.25);
  assert.equal(second.permitted, true);
});

test("enable focuses the selected tab and temporary access stays with its document", async () => {
  const event = { addListener() {} };
  const tab = { id: 12, windowId: 5, url: "https://example.org/watch", audible: true };
  const calls = [];
  let active = false;
  const chrome = {
    runtime: {
      getManifest: () => ({ version: "0.2.0" }),
      connectNative: () => ({ onMessage: event, onDisconnect: event, postMessage() {} }),
      onMessage: event,
      onConnect: event,
    },
    tabs: {
      query: async () => [],
      get: async () => tab,
      update: async (id, options) => {
        calls.push([id, options.active]);
        return tab;
      },
      onRemoved: event,
      onReplaced: event,
      onUpdated: event,
    },
    windows: { update: async (id, options) => calls.push([id, options.focused]) },
    action: { openPopup: async ({ windowId }) => calls.push(["popup", windowId]) },
    scripting: {
      executeScript: async ({ target }) => {
        if (!active) throw Error("Gesture required");
        calls.push([target.tabId, target.documentIds[0]]);
      },
    },
    webNavigation: {
      getFrame: async () => ({ documentId: "doc", url: tab.url }),
      onCommitted: event,
      onHistoryStateUpdated: event,
    },
    permissions: { contains: async () => false, onAdded: event, onRemoved: event },
    alarms: { onAlarm: event },
  };
  const context = vm.createContext({ chrome, crypto, setTimeout, URL });
  vm.runInContext((await read("worker.js")) + "\nglobalThis.current=session;", context);
  const info = await context.popup({ ...tab, action: "refresh" });
  assert.equal(info.capability, "permission");
  const message = { id: tab.id, url: tab.url, session: context.current, token: info.token };
  await context.command({ ...message, action: "enable" });
  assert.deepEqual(calls, [
    [12, true],
    [5, true],
    ["popup", 5],
  ]);
  assert.equal((await context.popup({ ...message, action: "temporary" })).requiresClick, true);
  active = true;
  assert.equal((await context.popup({ ...message, action: "temporary" })).temporary, true);
  assert.deepEqual(calls.at(-1), [12, "doc"]);
  assert.equal((await context.popup({ ...message, action: "release" })).capability, "permission");
  assert.equal(
    (await context.popup({ ...message, token: "expired", action: "temporary" })).expired,
    true,
  );
});
