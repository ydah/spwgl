// SPDX-License-Identifier: MIT

import { spawn, spawnSync } from "node:child_process";
import { setTimeout as delay } from "node:timers/promises";
import puppeteer from "puppeteer";

const root = new URL("../..", import.meta.url).pathname;
const port = 3200 + (process.pid % 400);
const baseUrl = `http://127.0.0.1:${port}`;
const fallbackBuildPath = process.env.PATH
  .split(":")
  .filter((entry) => !entry.endsWith("/opt/homebrew/bin"))
  .join(":");

const run = (cmd, args) => {
  const result = spawnSync(cmd, args, {
    cwd: root,
    env: { ...process.env, PATH: fallbackBuildPath },
    stdio: "inherit"
  });
  if (result.status !== 0) process.exit(result.status ?? 1);
};

run("bin/spwgl", ["build", "examples/01_hello_quad/app.rb"]);

const server = spawn("bin/spwgl", ["serve"], {
  cwd: root,
  env: { ...process.env, PORT: String(port) },
  stdio: "ignore"
});

try {
  await waitForServer(baseUrl);
  const browser = await puppeteer.launch({
    headless: true,
    args: ["--no-sandbox"]
  });
  try {
    const page = await browser.newPage();
    await page.evaluateOnNewDocument(() => {
      Object.defineProperty(navigator, "gpu", { value: undefined, configurable: true });
    });
    await page.goto(baseUrl, { waitUntil: "networkidle0" });
    await delay(200);
    const overlay = await page.evaluate(() => {
      const webgpuOverlay = document.getElementById("webgpu-required");
      const runtimeOverlay = document.getElementById("runtime-error");
      return {
        webgpuOverlayHidden: webgpuOverlay ? webgpuOverlay.hidden : true,
        webgpuOverlayText: webgpuOverlay?.textContent || "",
        runtimeOverlayHidden: runtimeOverlay ? runtimeOverlay.hidden : false,
        frames: window.__spwglFrameCount || 0
      };
    });
    if (overlay.webgpuOverlayHidden || !overlay.webgpuOverlayText.includes("WebGPU is required") || !overlay.runtimeOverlayHidden || overlay.frames !== 0) {
      throw new Error(`WebGPU unavailable overlay did not render correctly: ${JSON.stringify(overlay)}`);
    }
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
