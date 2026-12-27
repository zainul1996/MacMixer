import { chromium } from "playwright-core";
import { createServer } from "node:http";
import { once } from "node:events";
import { spawn } from "node:child_process";
import { readFile, writeFile, mkdir, mkdtemp, cp, rm, appendFile, stat } from "node:fs/promises";
import { tmpdir } from "node:os";
import { resolve, join } from "node:path";
import assert from "node:assert/strict";
import { setTimeout as delay } from "node:timers/promises";

const sandbox = await mkdtemp(join(tmpdir(), "mix-test-"));
const profile = join(sandbox, "Profile");
const hosts = join(profile, "NativeMessagingHosts");
const folder = join(sandbox, "Chrome");
const app = resolve("build/Build/Products/Debug/MacMixer.app/Contents");
const icon = await readFile(join(app, "Resources/Chrome/icon32.png"));
const server = createServer((request, res) => {
  if (request.url === "/icon.png") {
    res.setHeader("Content-Type", "image/png");
    res.end(icon);
    return;
  }
  res.setHeader("Content-Type", "text/html");
  res.end('<link rel="icon" href="/icon.png"><title>Local media</title><video></video>');
}).listen(0, "127.0.0.1");
await once(server, "listening");
const external = process.env.MACMIXER_MDN === "1";
const url = external
  ? "https://developer.mozilla.org/shared-assets/videos/flower.mp4"
  : "http://127.0.0.1:" + server.address().port;
const suffixes = external ? ["?a", "?b"] : ["/a", "/b"];
const id = "cabgahpdldodelonopbfkmjdnmijjecg";
let context, child;

async function until(fn, label) {
  for (let n = 0; n < 60; ++n) {
    if (await fn()) return;
    await delay(100);
  }
  throw Error("Timed out waiting for " + label);
}

try {
  await mkdir(hosts, { recursive: true });
  await cp(join(app, "Resources/Chrome"), folder, { recursive: true });
  // Limit the disposable extension to the test origin. Never open an existing profile.
  const path = join(folder, "manifest.json");
  const manifest = JSON.parse(await readFile(path));
  manifest.host_permissions = [external ? "https://developer.mozilla.org/*" : "http://127.0.0.1/*"];
  await writeFile(path, JSON.stringify(manifest));
  await appendFile(
    join(folder, "worker.js"),
    `
    globalThis.testBridge = {
      connected: () => !!native,
      token: id => pages.get(id)?.token,
      iconReady: () => [...pages.values()].some(p => p.icon && atob(p.icon).length === 4096),
      ready: () => [...pages.values()].filter(p => capability(p) === "volume").length,
      command: async (id, action, options) => command({session, id, token: pages.get(id).token, action, ...options})
    };
  `,
  );
  await writeFile(
    join(hosts, "org.macmixer.bridge.json"),
    JSON.stringify({
      name: "org.macmixer.bridge",
      description: "MacMixer test",
      type: "stdio",
      path: join(app, "MacOS/MacMixerHost"),
      allowed_origins: ["chrome-extension://" + id + "/"],
    }),
  );
  child = spawn(join(app, "MacOS/MacMixer"), ["-mixing", "NO"], { stdio: "ignore" });
  const socketPath = join(tmpdir(), "org.macmixer.sock");
  await until(async () => {
    if (child.exitCode !== null) throw Error("MacMixer exited during startup");
    return (await stat(socketPath).catch(() => null))?.isSocket();
  }, "native bridge socket");
  context = await chromium.launchPersistentContext(profile, {
    executablePath: process.env.CHROME_BIN || chromium.executablePath(),
    headless: true,
    args: [
      "--autoplay-policy=no-user-gesture-required",
      "--disable-extensions-except=" + folder,
      "--load-extension=" + folder,
    ],
  });
  const worker =
    context.serviceWorkers()[0] || (await context.waitForEvent("serviceworker", { timeout: 10000 }));
  assert.equal(new URL(worker.url()).hostname, id);
  const a = await context.newPage(),
    b = await context.newPage();
  await a.goto(url + suffixes[0]);
  await b.goto(url + suffixes[1]);
  if (external) {
    for (const page of [a, b]) await page.locator("video").evaluate((v) => v.pause());
  }
  await delay(600);
  assert.equal(await worker.evaluate(() => testBridge.connected()), true, "native host disconnected");
  const [first, second] = await worker.evaluate(
    async ([base, suffixes]) => {
      const tabs = await chrome.tabs.query({});
      const ids = suffixes.map((path) => tabs.find((t) => t.url === base + path).id);
      for (const id of ids) await chrome.tabs.update(id, { muted: true });
      return ids;
    },
    [url, suffixes],
  );
  assert.equal(
    await worker.evaluate(() => testBridge.ready()),
    0,
    "paused elements must not enable sliders",
  );
  for (const page of [a, b]) {
    await page.locator("video").evaluate(async (v, external) => {
      if (!external) {
        const canvas = document.createElement("canvas");
        const ctx = canvas.getContext("2d");
        v.srcObject = canvas.captureStream(10);
        setInterval(() => ctx.fillRect(0, 0, 1, 1), 100);
      }
      v.loop = true;
      await v.play();
    }, external);
  }
  await until(() => worker.evaluate(() => testBridge.ready() === 2), "two permitted tabs");
  if (!external) {
    await until(() => worker.evaluate(() => testBridge.iconReady()), "local favicon");
    console.log("Passed Chrome favicon retrieval and 32-pixel conversion.");
  }
  const command = (id, action, options) =>
    worker.evaluate((args) => testBridge.command(...args), [id, action, options]);
  const volume = (page) => page.locator("video").evaluate((v) => v.volume);
  if (!external) {
    const popup = await context.newPage();
    await popup.setViewportSize({ width: 336, height: 430 });
    const open = async (tabId) => {
      const token = await worker.evaluate((id) => testBridge.token(id), tabId);
      await popup.goto("chrome-extension://" + id + "/popup.html?tab=" + tabId + "&token=" + token);
      await popup.locator("main:visible, #notice:visible").first().waitFor({ timeout: 12000 });
      if (await popup.locator("#notice").isVisible()) {
        const connected = await worker.evaluate(() => testBridge.connected());
        throw Error(
          "Unexpected popup state: " +
            (await popup.locator("#heading").textContent()) +
            ", native connection: " +
            connected,
        );
      }
    };
    const capture = async (name) => {
      if (!process.env.MACMIXER_PREVIEWS) return;
      await popup
        .locator("body")
        .screenshot({ path: join(process.env.MACMIXER_PREVIEWS, name + ".png") });
    };
    await open(first);
    await popup.locator("#gain").waitFor({ timeout: 5000 });
    await popup.locator("#gain").press("ArrowLeft");
    await until(async () => (await volume(a)) === 0.99, "popup slider");
    assert.equal(await volume(b), 1);
    await popup.locator("#reset").click();
    await until(async () => (await volume(a)) === 1, "popup reset");
    await popup.locator("#mute").click();
    await until(
      () => worker.evaluate(async (id) => !(await chrome.tabs.get(id)).mutedInfo.muted, first),
      "popup unmute",
    );
    await capture("Slider");
    await popup.locator("#mute").click();
    await popup.locator("#manage").click();
    await popup.emulateMedia({ colorScheme: "dark" });
    await capture("Manage");
    const denied = await context.newPage();
    await denied.goto(url.replace("127.0.0.1", "localhost") + "/no-access");
    const third = await worker.evaluate(async () => {
      const tab = (await chrome.tabs.query({})).find((t) => t.url.includes("/no-access"));
      await chrome.tabs.update(tab.id, { muted: true });
      return tab.id;
    });
    await until(() => worker.evaluate((id) => !!testBridge.token(id), third), "mute-only tab");
    await open(third);
    assert.equal(await popup.locator("#grant").isVisible(), true);
    assert.equal(await popup.locator("#gain").isVisible(), false);
    await capture("Permission");
    await popup.locator("#mute").click();
    await until(
      () => worker.evaluate(async (id) => !(await chrome.tabs.get(id)).mutedInfo.muted, third),
      "mute without site permission",
    );
    await denied.close();
    await popup.locator("#notice").waitFor({ timeout: 4000 });
    await popup.close();
    console.log("Passed popup slider, reset, mute, missing site access and closed tab handling.");
  }
  await command(first, "gain", { gain: 0.35 });
  await until(async () => (await volume(a)) === 0.35, "volume");
  assert.equal(await volume(b), 1);
  await command(first, "gain", { gain: 0.9, token: "stale" });
  assert.equal(await volume(a), 0.35);
  await command(second, "mute", { muted: false });
  assert.equal(
    await worker.evaluate(async (id) => (await chrome.tabs.get(id)).mutedInfo.muted, second),
    false,
  );
  await command(first, "focus", {});
  assert.equal(await worker.evaluate(async (id) => (await chrome.tabs.get(id)).active, first), true);
  child.kill("SIGTERM");
  await until(async () => (await volume(a)) === 1, "restoration after app termination");
  console.log(
    "Passed isolated native connection, two tabs, volume, stale command, unmute, focus and app termination.",
  );
} finally {
  if (child && !child.killed) child.kill();
  await context?.close();
  server.close();
  await rm(sandbox, { recursive: true, force: true });
}
