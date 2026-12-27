import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { chromium } from "playwright-core";
import { createServer } from "node:http";
import { once } from "node:events";

const script = await readFile(new URL("../Extensions/Chrome/media.js", import.meta.url), "utf8");
const server = createServer((_, res) => {
  res.setHeader("Content-Type", "text/html");
  res.end("<audio></audio><video></video>");
}).listen(0, "127.0.0.1");
await once(server, "listening");
const browser = await chromium
  .launch({ executablePath: process.env.CHROME_BIN || chromium.executablePath(), headless: true })
  .catch((error) => {
    server.close();
    throw error;
  });
try {
  const context = await browser.newContext();
  async function fixture() {
    const page = await context.newPage();
    await page.goto("http://127.0.0.1:" + server.address().port);
    await page.evaluate(() => {
      document.querySelector("audio").volume = 0.8;
      globalThis.chrome = globalThis.chrome || {};
      chrome.runtime = {
        connect: () => ({
          onMessage: { addListener: (fn) => (window.send = fn) },
          onDisconnect: { addListener: (fn) => (window.closePort = fn) },
          disconnect() {},
          postMessage: (msg) => (window.reported = msg.status),
        }),
      };
    });
    await page.addScriptTag({ content: script });
    return page;
  }
  const a = await fixture(),
    b = await fixture();
  const levels = (page) =>
    page.evaluate(() => [...document.querySelectorAll("audio,video")].map((p) => p.volume));
  await a.evaluate(() => {
    send({ gain: 0.25 });
    send({ gain: 0.5 });
  });
  assert.deepEqual(await levels(a), [0.4, 0.5]);
  assert.deepEqual(await levels(b), [0.8, 1]);
  await a.evaluate(() => {
    document.querySelector("video").replaceWith(document.createElement("video"));
    document.querySelector("audio").volume = 0.6;
  });
  await a.waitForFunction(() => document.querySelector("audio").volume === 0.3, null, { timeout: 2500 });
  assert.deepEqual(await levels(a), [0.3, 0.5]);
  await b.evaluate(() => {
    send({ gain: 0.5 });
    document.querySelector("audio").volume = 0.7;
    send({ reset: true });
  });
  assert.deepEqual(await levels(b), [0.7, 1]);
  await a.evaluate(() => closePort());
  assert.deepEqual(await levels(a), [0.6, 1]);
  console.log(
    "Passed two same-origin pages, independent gains, replacement, outside edit and disconnect.",
  );
} finally {
  await browser.close();
  server.close();
}
