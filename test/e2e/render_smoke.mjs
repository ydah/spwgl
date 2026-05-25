// SPDX-License-Identifier: MIT

import { spawn, spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { PNG } from "pngjs";
import puppeteer from "puppeteer";

const root = new URL("../..", import.meta.url).pathname;
const example = process.argv[2] ?? "examples/01_hello_quad/app.rb";
const updateGolden = process.env.SPWGL_UPDATE_GOLDEN === "1";
const port = 3200 + (process.pid % 1000);
const baseUrl = `http://127.0.0.1:${port}`;

const run = (cmd, args) => {
  const result = spawnSync(cmd, args, { cwd: root, stdio: "inherit" });
  if (result.status !== 0) process.exit(result.status ?? 1);
};

run("bin/spwgl", ["build", example]);

const server = spawn("bin/spwgl", ["serve"], {
  cwd: root,
  env: { ...process.env, PORT: String(port) },
  stdio: "ignore"
});
try {
  await waitForServer(baseUrl);
  const browser = await puppeteer.launch({
    headless: true,
    args: ["--enable-unsafe-webgpu", "--no-sandbox"]
  });
  try {
    const page = await browser.newPage();
    await page.setViewport({ width: 800, height: 600, deviceScaleFactor: 1 });
    await page.goto(baseUrl, { waitUntil: "networkidle0" });
    await delay(1000);
    const rendered = await page.evaluate(() => {
      const overlay = document.getElementById("webgpu-required");
      return {
        gpu: Boolean(navigator.gpu),
        frames: window.__spwglFrameCount || 0,
        draws: window.__spwglLastDrawCount || 0,
        overlayHidden: overlay ? overlay.hidden : false,
        overlayPresent: Boolean(overlay)
      };
    });
    if (!rendered.gpu || !rendered.overlayPresent || !rendered.overlayHidden || rendered.frames < 5 || rendered.draws < 1) {
      throw new Error(`render loop did not produce draw calls: ${JSON.stringify(rendered)}`);
    }
    const screenshot = await page.screenshot({ type: "png" });
    const goldenPath = join(root, "test/golden/01_hello_quad.png");
    mkdirSync(dirname(goldenPath), { recursive: true });
    if (updateGolden || !existsSync(goldenPath)) writeFileSync(goldenPath, screenshot);
    const diff = meanColorDifference(screenshot, readFileSync(goldenPath));
    if (diff > 2.0) throw new Error(`screenshot differs from golden: ${diff.toFixed(2)}`);
  } finally {
    await browser.close();
  }
} finally {
  server.kill("SIGTERM");
}

async function waitForServer(url) {
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    try {
      const response = await fetch(url, { cache: "no-store" });
      if (response.ok) return;
    } catch (_error) {
      // Server process is still starting.
    }
    await delay(100);
  }
  throw new Error(`server did not start: ${url}`);
}

function meanColorDifference(actualBuffer, expectedBuffer) {
  const actual = PNG.sync.read(actualBuffer);
  const expected = PNG.sync.read(expectedBuffer);
  if (actual.width !== expected.width || actual.height !== expected.height) return Number.POSITIVE_INFINITY;

  let total = 0;
  const pixels = actual.width * actual.height;
  for (let i = 0; i < actual.data.length; i += 4) {
    total += Math.abs(actual.data[i] - expected.data[i]);
    total += Math.abs(actual.data[i + 1] - expected.data[i + 1]);
    total += Math.abs(actual.data[i + 2] - expected.data[i + 2]);
  }
  return total / (pixels * 3);
}
