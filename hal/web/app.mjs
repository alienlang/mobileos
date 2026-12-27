// hal/web/app.mjs -- Minimal zero-server Wasm32 host for AlienMobile OS M1a preview.
// Blits compositor RGBA pixels via putImageData unchanged, maps untrusted UI input to
// step_event, and simulates Backend W trusted host channels (display presentation latch,
// system a11y, source-bound heartbeat replies, and service revocation/teardown).
// Backend A (microkernel IPC) and Backend B (Linux kernel/compositor) bind real channels.

const W = 360, H = 800, MODE_EPOCH = 1n, TD = new TextDecoder();
const EV_TOUCH = 1, EV_KEY = 2, EV_LOCK = 7;
const CMD_QUERY_HB = 2, CMD_REVOKE = 3, CMD_FORCE_KILL = 4;
const CMD_PRESENT_LOCK = 5, CMD_PRESENT_NEUTRAL = 6;

const canvas = document.getElementById("screen");
const ctx = canvas.getContext("2d", { alpha: false });
const fbHashEl = document.getElementById("fb-hash");
const stHashEl = document.getElementById("st-hash");
const statusEl = document.getElementById("status");

let wasm = null, digBuf = 0, seq = 0n, t0 = performance.now(), lastAttested = "", neutralKey = "";
let handoffHostGen = 0, rafId1 = 0, rafId2 = 0;
const activePtrs = new Set();
const nowMs = () => BigInt(Math.max(1, Math.floor(performance.now() - t0)));
const nextSeq = () => (seq += 1n);
const hex56 = (v) => "0x" + BigInt(v).toString(16).padStart(14, "0");

// Cancel any in-flight neutral-handoff rAF callbacks and bump monotonic host generation (never reset).
function cancelNeutralHandoff() {
  handoffHostGen += 1;
  if (rafId1) { cancelAnimationFrame(rafId1); rafId1 = 0; }
  if (rafId2) { cancelAnimationFrame(rafId2); rafId2 = 0; }
  neutralKey = "";
}

// Exact IEEE-754 round-half-even conversion from CSS pixels to AMHAL-1 1/256 fixed-point dip.
function toFp256(px) {
  const s = px * 256, neg = s < 0, a = Math.abs(s), fl = Math.floor(a), f = a - fl;
  const r = f < 0.5 ? fl : f > 0.5 ? fl + 1 : (fl & 1) === 0 ? fl : fl + 1;
  return BigInt(neg ? -r : r);
}

// Drain emitted ShellCmd items through dedicated trusted host-channel exports (never step_event).
// Collects any CMD_PRESENT_LOCK / CMD_PRESENT_NEUTRAL to attest strictly AFTER putImageData.
function drainCommands(pendingFrames) {
  const n = wasm.cmd_count();
  if (n <= 0) return false;
  const items = [];
  for (let i = 0; i < n; i++) {
    items.push([wasm.cmd_kind(i), wasm.cmd_arg0(i), wasm.cmd_arg1(i), wasm.cmd_arg2(i), wasm.cmd_arg3(i)]);
  }
  wasm.cmd_clear();
  let acted = false;
  for (const [kind, a0, a1, a2, a3] of items) {
    if (kind === CMD_QUERY_HB) {
      for (let s = 0n; s < 5n; s += 1n) {
        if ((a3 & (1n << s)) !== 0n) wasm.step_heartbeat(s, a0, a1, a2, nowMs());
      }
      acted = true;
    } else if (kind === CMD_REVOKE) {
      for (let s = 1n; s <= 3n; s += 1n) {
        if ((a1 & (1n << (s - 1n))) !== 0n) { const t = nowMs(); wasm.step_revoke_ack(s, a0, t, nextSeq(), t); }
      }
      acted = true;
    } else if (kind === CMD_FORCE_KILL) {
      const t = nowMs();
      wasm.step_service_teardown(a0, a1, t, nextSeq(), t);
      acted = true;
    } else if (kind === CMD_PRESENT_LOCK) {
      pendingFrames.push([1, a0, a1]);
    } else if (kind === CMD_PRESENT_NEUTRAL) {
      pendingFrames.push([2, a0, a1]);
    }
  }
  return acted;
}

function readPromptDigest() {
  const n = wasm.prompt_digest_copy(digBuf, 64);
  if (n !== 64) return "";
  return TD.decode(new Uint8Array(wasm.memory.buffer, digBuf >>> 0, 64));
}

function blitCanvas() {
  const len = wasm.render_frame();
  if (len !== W * H * 4) return false;
  const ptr = wasm.fb_ptr() >>> 0;
  ctx.putImageData(new ImageData(new Uint8ClampedArray(wasm.memory.buffer, ptr, len), W, H), 0, 0);
  fbHashEl.textContent = hex56(wasm.fb_hash());
  stHashEl.textContent = hex56(wasm.state_hash());
  return true;
}

// Blit RGBA pixels via Canvas 2D putImageData; in Backend W browser preview, post-blit
// step_presented / step_presented_frame simulate trusted display scanout attestation.
// Neutral handoff frames (fkind=2) blit now and defer attestation + Home render across two nested
// requestAnimationFrame ticks so the browser gets a real paint opportunity displaying neutral first.
function blitAndAttest() {
  const pendingFrames = [];
  if (drainCommands(pendingFrames)) drainCommands(pendingFrames);
  if (!blitCanvas()) return;
  let reblit = false;
  for (const [fkind, arg0, arg1] of pendingFrames) {
    if (fkind === 2) {
      const nk = `${arg0}:${arg1}`;
      if (nk !== neutralKey) {
        cancelNeutralHandoff();
        neutralKey = nk;
        const gen = handoffHostGen;
        rafId1 = requestAnimationFrame(() => {
          rafId1 = 0;
          if (!wasm || gen !== handoffHostGen || neutralKey !== nk) return;
          rafId2 = requestAnimationFrame(() => {
            rafId2 = 0;
            if (!wasm || gen !== handoffHostGen || neutralKey !== nk) return;
            neutralKey = "";
            const t = nowMs();
            wasm.step_presented_frame(2, arg0, arg1, t, nextSeq(), t);
            blitAndAttest();
          });
        });
      }
    } else {
      const t = nowMs();
      wasm.step_presented_frame(fkind, arg0, arg1, t, nextSeq(), t);
      reblit = true;
    }
  }
  const pgen = wasm.prompt_gen(), pdig = pgen > 0n ? readPromptDigest() : "";
  const key = `${pgen}:${pdig}`;
  if (pgen > 0n && pdig.length === 64 && key !== lastAttested) {
    lastAttested = key;
    const t = nowMs();
    wasm.step_presented(pgen, digBuf, 64, t, nextSeq(), t);
    setTimeout(() => { if (wasm) { wasm.step_host_tick(nowMs(), nextSeq()); blitAndAttest(); } }, 510);
    reblit = true;
  } else if (pgen === 0n) {
    lastAttested = "";
  }
  if (reblit) {
    const more = [];
    drainCommands(more);
    blitCanvas();
  }
}

function pointerPos(e) {
  const r = canvas.getBoundingClientRect();
  if (!r.width || !r.height) return [0n, 0n];
  return [toFp256(((e.clientX - r.left) * W) / r.width), toFp256(((e.clientY - r.top) * H) / r.height)];
}

function sendTouch(id, xfp, yfp, phase) {
  if (!wasm) return;
  const t = nowMs();
  wasm.step_host_tick(t, nextSeq());
  wasm.step_event(EV_TOUCH, BigInt(id & 65535), xfp, yfp, phase, t, nextSeq(), MODE_EPOCH);
  blitAndAttest();
}

const cancelPointer = (e) => {
  if (!activePtrs.delete(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 4n);
};

canvas.addEventListener("pointerdown", (e) => {
  activePtrs.add(e.pointerId);
  try { canvas.setPointerCapture(e.pointerId); } catch {}
  canvas.focus({ preventScroll: true });
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 1n);
});
canvas.addEventListener("pointermove", (e) => {
  if (!activePtrs.has(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 2n);
});
canvas.addEventListener("pointerup", (e) => {
  if (!activePtrs.delete(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 3n);
});
canvas.addEventListener("pointercancel", cancelPointer);
canvas.addEventListener("lostpointercapture", cancelPointer);
function blurTextSession() {
  if (!wasm) return;
  wasm.step_text_blur();
  blitAndAttest();
}

// Release every pointer and end text input when the page can no longer see them finish.
function stopInput() {
  for (const id of Array.from(activePtrs)) {
    activePtrs.delete(id);
    sendTouch(id, 0n, 0n, 4n);
  }
  blurTextSession();
}

canvas.addEventListener("blur", blurTextSession);
window.addEventListener("blur", stopInput);
document.addEventListener("visibilitychange", () => { if (document.hidden) stopInput(); });

// Keys reach the shell only while the canvas has focus, for PIN entry and every app alike. Composed text is
// not supported, so the keys of a composition are ignored (229 marks them in browsers that do not set
// isComposing yet).
canvas.addEventListener("keydown", (e) => {
  if (!wasm || e.ctrlKey || e.metaKey || e.altKey || e.isComposing || e.keyCode === 229) return;
  const code = e.key === "Backspace" ? 8 : e.key === "Enter" ? 13 : e.key === "Escape" ? 27
    : e.key.length === 1 ? e.key.charCodeAt(0) : 0;
  if (!code || code > 126 || (e.key.length === 1 && code < 32)) return;
  e.preventDefault();
  // A held key types once, so a PIN digit cannot run on into an app or use up the PIN attempts.
  if (e.repeat && code !== 8) return;
  const t = nowMs();
  wasm.step_host_tick(t, nextSeq());
  wasm.step_event(EV_KEY, BigInt(code), 0n, 0n, 0n, t, nextSeq(), MODE_EPOCH);
  blitAndAttest();
});

// Simulated Backend W preview trigger for system accessible-activate (apps cannot call step_a11y).
document.getElementById("btn-a11y").addEventListener("click", () => {
  if (!wasm) return;
  const reqId = wasm.prompt_req_id(), pgen = wasm.prompt_gen(), pdig = readPromptDigest();
  if (reqId <= 0n || pdig.length !== 64) { statusEl.textContent = "No open prompt for preview A11y"; return; }
  const t = nowMs();
  const rc = wasm.step_a11y(reqId, 2n, pgen, digBuf, 64, t, nextSeq(), t);
  blitAndAttest();
  statusEl.textContent = rc === 0 || rc === 10 ? "Preview A11y ALLOW processed" : `Preview A11y code ${rc}`;
});

document.getElementById("btn-lock").addEventListener("click", () => {
  if (!wasm) return;
  cancelNeutralHandoff();
  const t = nowMs();
  wasm.step_host_tick(t, nextSeq());
  wasm.step_event(EV_LOCK, 0n, 0n, 0n, 0n, t, nextSeq(), MODE_EPOCH);
  blitAndAttest();
  canvas.focus({ preventScroll: true });
});

document.getElementById("btn-reset").addEventListener("click", () => {
  if (!wasm) return;
  cancelNeutralHandoff();
  activePtrs.clear(); seq = 0n; t0 = performance.now(); lastAttested = "";
  wasm.init(W, H);
  blitAndAttest();
  statusEl.textContent = "Reset OK";
  canvas.focus({ preventScroll: true });
});

async function boot() {
  const res = await fetch("mobileos.wasm");
  const { instance } = await WebAssembly.instantiate(await res.arrayBuffer(), {});
  wasm = instance.exports;
  if (wasm.init(W, H) !== 0) throw new Error("wasm init failed");
  digBuf = wasm.dig_buf_ptr() >>> 0;
  if (!digBuf) throw new Error("wasm dig_buf_ptr failed");
  blitAndAttest();
  statusEl.textContent = "Ready (Wasm32 0 imports)";
  // Let the PIN be typed right after load, without taking focus from another control.
  if (!document.activeElement || document.activeElement === document.body) canvas.focus({ preventScroll: true });
  setInterval(() => {
    wasm.step_host_tick(nowMs(), nextSeq());
    blitAndAttest();
  }, 1000);
}

boot().catch((err) => { statusEl.textContent = String(err); });
