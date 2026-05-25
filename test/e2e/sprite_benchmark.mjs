// SPDX-License-Identifier: MIT

import { spawn, spawnSync } from "node:child_process";
import { setTimeout as delay } from "node:timers/promises";
import puppeteer from "puppeteer";

const root = new URL("../..", import.meta.url).pathname;
const port = 3300 + (process.pid % 1000);
const baseUrl = `http://127.0.0.1:${port}`;
const run = (cmd, args) => {
  const result = spawnSync(cmd, args, { cwd: root, stdio: "inherit" });
  if (result.status !== 0) process.exit(result.status ?? 1);
};

run("bin/spwgl", ["build", "examples/04_sprite_batch/app.rb"]);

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
    await page.goto(baseUrl, { waitUntil: "networkidle0" });
    const fps = await page.evaluate(async () => {
      const samples = [];
      let previous = performance.now();
      for (let i = 0; i < 90; i += 1) {
        await new Promise((resolve) => requestAnimationFrame(resolve));
        const now = performance.now();
        const delta = now - previous;
        if (delta > 0) samples.push(1000 / delta);
        previous = now;
      }
      samples.shift();
      if (samples.length === 0) return 0;
      return samples.reduce((sum, value) => sum + value, 0) / samples.length;
    });
    if (fps < 50) throw new Error(`sprite benchmark too slow: ${fps.toFixed(1)} fps`);
    console.log(`sprite benchmark: ${fps.toFixed(1)} fps`);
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
