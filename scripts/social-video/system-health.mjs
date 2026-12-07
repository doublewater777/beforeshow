import { execFile } from "node:child_process";
import os from "node:os";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const HEAVY_PROCESS_RE = /^(xcodebuild|swift-frontend|swiftc|clang|ld|ffmpeg|VideoToolbox|ArchiveService)$/i;

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

export function parseMemoryFreePercent(output) {
  const m = String(output || "").match(/System-wide memory free percentage:\s*(\d+)%/i);
  return m ? Number(m[1]) : null;
}

export function parseTopCpuSample(output) {
  const lines = String(output || "")
    .split(/\r?\n/)
    .filter(line => /CPU usage:/i.test(line));
  // Use the last sample (2nd sample of `top -l 2`) which measures live delta rather than boot average.
  const latest = lines.at(-1) || "";
  const m = latest.match(/([\d.]+)%\s*user,\s*([\d.]+)%\s*sys,\s*([\d.]+)%\s*idle/i);
  if (!m) return null;
  return {
    userPct: Number(m[1]),
    sysPct: Number(m[2]),
    idlePct: Number(m[3]),
  };
}

export function parseTopProcesses(psOutput) {
  return String(psOutput || "")
    .split(/\r?\n/)
    .slice(1)
    .map(line => line.trim())
    .filter(Boolean)
    .map(line => {
      const m = line.match(/^(\d+)\s+([\d.]+)\s+([\d.]+)\s+(.+)$/);
      if (!m) return null;
      return {
        pid: Number(m[1]),
        cpuPct: Number(m[2]),
        memPct: Number(m[3]),
        comm: m[4].trim(),
      };
    })
    .filter(Boolean);
}

export function evaluateSystemHealth(snapshot, thresholds = {}) {
  const maxLoadPerCore = thresholds.maxLoadPerCore ?? 0.75;
  const minCpuIdlePct = thresholds.minCpuIdlePct ?? 35;
  const minMemFreePct = thresholds.minMemFreePct ?? 18;

  const reasons = [];
  if (snapshot.loadPerCore != null && snapshot.loadPerCore > maxLoadPerCore) {
    reasons.push(`high_load (${snapshot.load1m.toFixed(2)} across ${snapshot.cpuCount} cores, ${snapshot.loadPerCore.toFixed(2)}/core > ${maxLoadPerCore})`);
  }
  if (snapshot.cpu?.idlePct != null && snapshot.cpu.idlePct < minCpuIdlePct) {
    reasons.push(`low_cpu_idle (${snapshot.cpu.idlePct.toFixed(1)}% < ${minCpuIdlePct}%)`);
  }
  if (snapshot.memFreePct != null && snapshot.memFreePct < minMemFreePct) {
    reasons.push(`high_memory_pressure (free ${snapshot.memFreePct}% < ${minMemFreePct}%)`);
  }
  if (snapshot.heavyProcesses.length > 0) {
    const names = snapshot.heavyProcesses.map(p => `${p.comm}(${p.cpuPct}%)`).join(", ");
    reasons.push(`heavy_processes_active (${names})`);
  }

  return {
    ok: reasons.length === 0,
    reasons,
  };
}

export async function sampleSystemHealth({ dedicatedSimulatorName = "BeforeShow Social Video" } = {}) {
  const cpuCount = os.cpus().length || 1;
  const load1m = os.loadavg()[0] || 0;

  const [memOut, topOut, psOut, simOut] = await Promise.all([
    execFileAsync("memory_pressure", ["-Q"]).then(r => r.stdout).catch(() => ""),
    execFileAsync("top", ["-l", "2", "-n", "0", "-s", "1"]).then(r => r.stdout).catch(() => ""),
    execFileAsync("ps", ["-arcwwwxo", "pid,pcpu,pmem,comm"]).then(r => r.stdout).catch(() => ""),
    execFileAsync("xcrun", ["simctl", "list", "devices", "available", "--json"]).then(r => r.stdout).catch(() => "{}"),
  ]);

  const memFreePct = parseMemoryFreePercent(memOut);
  const cpu = parseTopCpuSample(topOut);
  const topProcs = parseTopProcesses(psOut);
  const heavyProcesses = topProcs.filter(p => p.cpuPct >= 20 && HEAVY_PROCESS_RE.test(p.comm));

  let bootedSimulators = [];
  try {
    const parsed = JSON.parse(simOut);
    bootedSimulators = Object.values(parsed.devices || {})
      .flat()
      .filter(d => d.state === "Booted")
      .map(d => ({ name: d.name, udid: d.udid }));
  } catch {
    bootedSimulators = [];
  }

  const otherBootedSimulators = bootedSimulators.filter(d => d.name !== dedicatedSimulatorName);

  return {
    sampledAt: new Date().toISOString(),
    cpuCount,
    load1m: Number(load1m.toFixed(2)),
    loadPerCore: Number((load1m / cpuCount).toFixed(2)),
    cpu,
    memFreePct,
    heavyProcesses,
    topCpuProcesses: topProcs.slice(0, 6),
    bootedSimulators,
    otherBootedSimulators,
  };
}

/**
 * Checks macOS CPU, memory pressure, and active heavy processes before recording.
 * Waits up to `maxWaitSec` for transient spikes to calm down; throws if still overloaded unless `force` is set.
 */
export async function waitForHealthyRecordingEnvironment({
  maxWaitSec = 90,
  pollIntervalSec = 6,
  force = false,
  dedicatedSimulatorName = "BeforeShow Social Video",
  thresholds = {},
} = {}) {
  const deadline = Date.now() + maxWaitSec * 1000;
  let lastSnapshot = null;
  let lastEval = null;

  while (true) {
    lastSnapshot = await sampleSystemHealth({ dedicatedSimulatorName });
    lastEval = evaluateSystemHealth(lastSnapshot, thresholds);
    if (lastEval.ok) {
      return { ok: true, waited: false, snapshot: lastSnapshot, reasons: [] };
    }
    if (Date.now() >= deadline) {
      break;
    }
    await sleep(pollIntervalSec * 1000);
  }

  if (force) {
    return { ok: false, forced: true, snapshot: lastSnapshot, reasons: lastEval.reasons };
  }

  const extraSims = lastSnapshot.otherBootedSimulators.map(s => s.name).join(", ");
  const simHint = extraSims ? ` Other booted simulators: ${extraSims}.` : "";
  const topHint = lastSnapshot.topCpuProcesses
    .slice(0, 4)
    .map(p => `${p.comm} ${p.cpuPct}%`)
    .join(", ");
  const err = new Error(
    `SYSTEM_OVERLOADED: Refusing to record choppy video after waiting ${maxWaitSec}s. Reasons: ${lastEval.reasons.join("; ")}. Top CPU: ${topHint}.${simHint}`
  );
  err.code = "SYSTEM_OVERLOADED";
  err.health = lastSnapshot;
  throw err;
}
