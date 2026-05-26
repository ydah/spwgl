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
    const metrics = await page.evaluate(async () => {
      const frameTimes = [];
      const drawCounts = [];
      const startBufferAllocations = window.__spwglBufferAllocationCount || 0;
      let previous = performance.now();
      for (let i = 0; i < 90; i += 1) {
        await new Promise((resolve) => requestAnimationFrame(resolve));
        const now = performance.now();
        const delta = now - previous;
        if (delta > 0) {
          frameTimes.push(delta);
          drawCounts.push(window.__spwglLastDrawCount || 0);
        }
        previous = now;
      }
      frameTimes.shift();
      drawCounts.shift();
      if (frameTimes.length === 0) {
        return {
          averageFps: 0,
          p50FrameMs: 0,
          p95FrameMs: 0,
          maxFrameMs: 0,
          minDrawCount: 0,
          averageDrawCount: 0,
          maxDrawCount: 0,
          sampleBufferAllocations: 0,
          totalBufferAllocations: window.__spwglBufferAllocationCount || 0
        };
      }

      const sortedFrameTimes = [...frameTimes].sort((a, b) => a - b);
      const percentile = (sortedValues, percentileValue) => {
        const index = Math.min(sortedValues.length - 1, Math.max(0, Math.ceil(sortedValues.length * percentileValue) - 1));
        return sortedValues[index];
      };
      const averageFrameMs = frameTimes.reduce((sum, value) => sum + value, 0) / frameTimes.length;
      const averageDrawCount = drawCounts.reduce((sum, value) => sum + value, 0) / drawCounts.length;
      return {
        averageFps: 1000 / averageFrameMs,
        p50FrameMs: percentile(sortedFrameTimes, 0.5),
        p95FrameMs: percentile(sortedFrameTimes, 0.95),
        maxFrameMs: sortedFrameTimes[sortedFrameTimes.length - 1],
        minDrawCount: Math.min(...drawCounts),
        averageDrawCount,
        maxDrawCount: Math.max(...drawCounts),
        sampleBufferAllocations: (window.__spwglBufferAllocationCount || 0) - startBufferAllocations,
        totalBufferAllocations: window.__spwglBufferAllocationCount || 0
      };
    });
    if (metrics.averageFps < 50) throw new Error(`sprite benchmark too slow: ${metrics.averageFps.toFixed(1)} fps`);
    if (metrics.maxDrawCount < 1000) throw new Error(`sprite benchmark draw count too low: ${metrics.maxDrawCount}`);
    console.log(
      `sprite benchmark: ${metrics.averageFps.toFixed(1)} fps, ` +
      `frame p50=${metrics.p50FrameMs.toFixed(2)}ms p95=${metrics.p95FrameMs.toFixed(2)}ms max=${metrics.maxFrameMs.toFixed(2)}ms, ` +
      `draws avg=${metrics.averageDrawCount.toFixed(0)} min=${metrics.minDrawCount} max=${metrics.maxDrawCount}, ` +
      `buffer_allocations sample=${metrics.sampleBufferAllocations} total=${metrics.totalBufferAllocations}`
    );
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
