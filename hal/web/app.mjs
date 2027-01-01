// hal/web/app.mjs -- Minimal zero-server Wasm32 host for AlienMobile OS M1a preview.
// Blits compositor RGBA pixels via putImageData unchanged, maps untrusted UI input to
// step_event, and simulates Backend W trusted host channels (display presentation latch,
// system a11y, source-bound heartbeat replies, and service revocation/teardown).
// Backend A (microkernel IPC) and Backend B (Linux kernel/compositor) bind real channels.

const W = 360, H = 800, MODE_EPOCH = 1n, TD = new TextDecoder();
const EV_TOUCH = 1, EV_KEY = 2, EV_LOCK = 7, CMD_QUERY_HB = 2, CMD_REVOKE = 3, CMD_FORCE_KILL = 4;
const CMD_PRESENT_LOCK = 5, CMD_PRESENT_NEUTRAL = 6;
// More commands than the module can queue: 52, and one slot for each reserved kind and service.
const MAX_CMDS = 256;
// Furthest pointer position, in preview pixels, that the page sends. This is a choice of the page, far inside the
// module's own limit: its signed 32-bit 1/256 dip fields reach about 8.38 million pixels.
const MAX_PX = 32767;

const canvas = document.getElementById("screen");
const ctx = canvas.getContext("2d", { alpha: false });
const fbHashEl = document.getElementById("fb-hash"), stHashEl = document.getElementById("st-hash");
const statusEl = document.getElementById("status"), gameBtn = document.getElementById("btn-game");

let wasm = null, game = null, gameMode = false, gameLoadingGen = -1, digBuf = 0, seq = 0n, t0 = performance.now(), lastAttested = "", neutralKey = "";
let handoffHostGen = 0, rafId1 = 0, rafId2 = 0, animRafId = 0, promptTimer = 0, stopped = false, pendingNeutral = null, sessionGen = 0;
const activePtrs = new Set();
const nowMs = () => BigInt(Math.max(1, Math.floor(performance.now() - t0)));
const nextSeq = () => (seq += 1n);
const hex56 = (v) => "0x" + BigInt(v).toString(16).padStart(14, "0");

// One trusted wall clock reading for the monotonic time t. Date reports the epoch and the offset that
// applies right now, daylight saving included, so the module never has to guess a time zone. Date counts it the other way round.
function sendWallClock(t) {
  const d = new Date();
  wasm.step_wall_clock(BigInt(d.getTime()), BigInt(-Math.round(d.getTimezoneOffset())), t);
}

// Cancel any in-flight neutral-handoff rAF callbacks and bump monotonic host generation (never reset).
function cancelNeutralHandoff(keep = false) {
  handoffHostGen += 1;
  if (rafId1) { cancelAnimationFrame(rafId1); rafId1 = 0; }
  if (rafId2) { cancelAnimationFrame(rafId2); rafId2 = 0; }
  if (!keep) { neutralKey = ""; pendingNeutral = null; }
}

// Confirm a drawn neutral frame after two fresh paint opportunities.
function scheduleNeutral() {
  if (!pendingNeutral || gameMode || rafId1 || rafId2) return;
  const [nk, arg0, arg1] = pendingNeutral, gen = handoffHostGen;
  rafId1 = requestAnimationFrame(() => {
    rafId1 = 0;
    if (!wasm || gameMode || gen !== handoffHostGen || neutralKey !== nk) return;
    rafId2 = requestAnimationFrame(guarded(() => {
      rafId2 = 0;
      if (gameMode || gen !== handoffHostGen || neutralKey !== nk) return;
      neutralKey = ""; pendingNeutral = null;
      const t = nowMs();
      wasm.step_presented_frame(2, arg0, arg1, t, nextSeq(), t);
      blitAndAttest();
    }));
  });
}

// Drop what belongs to the current session: frames and the prompt timer still to run, and fingers still down.
function endSession(keepNeutral = false) {
  cancelNeutralHandoff(keepNeutral);
  if (animRafId) { cancelAnimationFrame(animRafId); animRafId = 0; }
  clearTimeout(promptTimer); promptTimer = 0; activePtrs.clear();
}

// Schedule a 60 fps animation tick ONLY while the module reports an active transition, gesture, dwell bar, or game.
function scheduleAnim() {
  if (!wasm || animRafId || wasm.anim_active() === 0) return;
  animRafId = requestAnimationFrame(guarded(() => {
    animRafId = 0;
    if (!wasm) return;
    const t = nowMs();
    wasm.step_host_tick(t, nextSeq());
    blitAndAttest();
  }));
}

// Stop after an error. A module that trapped or gave an impossible answer may be half updated, so drop it, clear the
// screen (setting the width does that) and both hashes so no old frame looks live, and say so. Reset loads a new copy.
function halt(err) {
  console.error(err);
  wasm = null; game = null; gameMode = false; stopped = true; sessionGen += 1;
  gameBtn.textContent = "Play Open Flood (Android APK)";
  endSession();
  canvas.width = W;
  fbHashEl.textContent = stHashEl.textContent = "--";
  statusEl.textContent = `Stopped: ${err}. Press Reset to reload.`;
}

// Wrap an event or timer callback: it does nothing without a running module, and any error in it stops the preview.
const guarded = (fn) => (e) => {
  if (!wasm) return;
  try { fn(e); } catch (err) { halt(err); }
};

// View len bytes of module memory at ptr. Null, or a range that is not wholly inside the memory, is an error.
function memView(View, ptr, len, mod = wasm) {
  const { buffer } = mod.memory, at = ptr >>> 0;
  if (at === 0 || len > buffer.byteLength - at) throw new RangeError(`bad module memory range ${at}+${len}`);
  return new View(buffer, at, len);
}

// Limit a pointer position to MAX_PX either way. A value that is not a number counts as far off the canvas.
const boundPx = (px) => (px >= -MAX_PX ? Math.min(px, MAX_PX) : -MAX_PX);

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
  if (!(n >= 0 && n <= MAX_CMDS)) throw new RangeError(`module queued ${n} commands`);
  if (n === 0) return false;
  const items = [];
  for (let i = 0; i < n; i++) {
    items.push([wasm.cmd_kind(i), wasm.cmd_arg0(i), wasm.cmd_arg1(i), wasm.cmd_arg2(i), wasm.cmd_arg3(i)]);
  }
  wasm.cmd_clear();
  // The authority refuses an ack from a service it wants killed for the same barrier, so send only the teardown.
  const killed = new Set(items.filter(([kind]) => kind === CMD_FORCE_KILL).map(([, svc, gen]) => `${svc}:${gen}`));
  let acted = false;
  for (const [kind, a0, a1, a2, a3] of items) {
    if (kind === CMD_QUERY_HB) {
      for (let s = 0n; s < 5n; s += 1n) {
        if ((a3 & (1n << s)) !== 0n) wasm.step_heartbeat(s, a0, a1, a2, nowMs());
      }
      acted = true;
    } else if (kind === CMD_REVOKE) {
      for (let s = 1n; s <= 3n; s += 1n) {
        if ((a1 & (1n << (s - 1n))) === 0n || killed.has(`${s}:${a0}`)) continue;
        const t = nowMs();
        wasm.step_revoke_ack(s, a0, t, nextSeq(), t);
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

// Text that identifies the open prompt, or "" when the module has none. Any other answer, such as -2 for a buffer
// that it refuses, is an error: a prompt could be open that the page would never confirm.
function readPromptDigest() {
  const n = wasm.prompt_digest_copy(digBuf, 64);
  if (n === 0) return "";
  if (n !== 64) throw new RangeError(`module prompt text has ${n} bytes`);
  return TD.decode(memView(Uint8Array, digBuf, 64));
}

// Draw the current frame. The module gives a whole frame or -1, so every other size, 0 too, is an error: the frame
// on the screen would be out of date.
function blitCanvas() {
  const len = wasm.render_frame();
  if (len !== W * H * 4) throw new RangeError(`module frame has ${len} bytes`);
  ctx.putImageData(new ImageData(memView(Uint8ClampedArray, wasm.fb_ptr(), len), W, H), 0, 0);
  fbHashEl.textContent = hex56(wasm.fb_hash());
  stHashEl.textContent = hex56(wasm.state_hash());
}

// Blit RGBA pixels via Canvas 2D putImageData; in Backend W browser preview, post-blit step_presented /
// step_presented_frame simulate trusted display scanout attestation. Neutral handoff frames (fkind=2) blit now and
// defer attestation + Home render across two nested requestAnimationFrame ticks, so neutral really paints first.
function blitAndAttest() {
  const pendingFrames = [];
  if (drainCommands(pendingFrames)) drainCommands(pendingFrames);
  blitCanvas();
  let reblit = false;
  for (const [fkind, arg0, arg1] of pendingFrames) {
    if (fkind === 2) {
      const nk = `${arg0}:${arg1}`;
      if (nk !== neutralKey) {
        cancelNeutralHandoff();
        neutralKey = nk;
        pendingNeutral = [nk, arg0, arg1];
        scheduleNeutral();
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
    clearTimeout(promptTimer);
    promptTimer = setTimeout(tick, 510);
    reblit = true;
  } else if (pgen > 0n && !promptTimer) {
    promptTimer = setTimeout(tick, 510);
  } else if (pgen === 0n) {
    lastAttested = "";
  }
  if (reblit) {
    const more = [];
    drainCommands(more);
    blitCanvas();
  }
  scheduleAnim();
}

// Advance the module clock and draw. The wall reading rides on this tick, so a clock the person sets,
// a daylight-saving change and a sleep all reach the shell within a second. The return from the game
// calls this same step, so it can't draw a clock extrapolated across covered time.
function advanceShell() {
  const t = nowMs(); wasm.step_host_tick(t, nextSeq()); sendWallClock(t); blitAndAttest();
}

// Error text from the game module, or "" when it has none.
function gameError() {
  const n = game.apk_error_len();
  if (!(n >= 0 && n <= 128)) throw new RangeError(`game error has ${n} bytes`);
  return n ? TD.decode(memView(Uint8Array, game.apk_error_ptr(), n, game)) : "";
}

// Draw Open Flood. Its module owns placement and refuses letterbox taps.
function blitGame() {
  const len = game.apk_render();
  if (len !== W * H * 4) throw new Error(gameError() || `game frame has ${len} bytes`);
  ctx.putImageData(new ImageData(memView(Uint8ClampedArray, game.apk_fb_ptr(), len, game), W, H), 0, 0);
  fbHashEl.textContent = hex56(game.apk_fb_hash());
  stHashEl.textContent = `frame ${game.apk_seq()}`;
  statusEl.textContent = gameError() || "Open Flood (signed Android APK, 0 imports)";
}

// Return to the shell as a live session: redraw it and resume a neutral handoff. A waiting prompt
// earns its fresh presentation from that redraw, so its dwell starts here.
function restoreShell(status) {
  gameMode = false;
  gameBtn.textContent = "Play Open Flood (Android APK)";
  if (!wasm) return;
  advanceShell();
  scheduleNeutral();
  statusEl.textContent = status;
}

// A game trap belongs to the game, so drop only its instance and restore the shell. Restoring can trap too,
// though, and that shell trap must stop the preview wherever the game failed. Handling it here keeps callers honest.
function gameFailed(err) {
  console.error(err);
  game = null;
  if (wasm && !stopped) {
    try { restoreShell(`Open Flood failed: ${err}`); } catch (shellErr) { halt(shellErr); }
  } else { gameMode = false; gameBtn.textContent = "Play Open Flood (Android APK)"; }
}

// Load the game lazily, or bring the shell back. This listener is async, so shell work gets its own
// halt below. A load owns Play only for its session, so Reset frees it while a fetch is still held.
async function toggleGame() {
  if (!wasm || gameLoadingGen === sessionGen) return;
  if (gameMode) {
    try { restoreShell("Ready (Wasm32 0 imports)"); canvas.focus({ preventScroll: true }); }
    catch (err) { halt(err); }
    return;
  }
  const shell = wasm, gen = sessionGen;
  gameLoadingGen = gen;
  try {
    if (!game) {
      statusEl.textContent = "Loading apk.wasm...";
      const res = await fetch("apk.wasm");
      if (res.ok === false) throw new Error(`apk.wasm: HTTP ${res.status}`);
      const { instance } = await WebAssembly.instantiate(await res.arrayBuffer(), {});
      if (wasm !== shell || gen !== sessionGen || stopped) return;
      game = instance.exports;
      if (game.apk_init(BigInt(Date.now())) !== 0) throw new Error(gameError() || "game init failed");
    }
    if (wasm !== shell || gen !== sessionGen || stopped) return;
    // A trap in this shell work isn't the game's. Covering comes last, since the redraw that ends
    // input would otherwise attest the fresh prompt generation before the game covers it.
    try { stopInput(); const t = nowMs(); wasm.step_display_covered(t, nextSeq(), t); }
    catch (err) { halt(err); return; }
    endSession(true);
    gameMode = true;
    gameBtn.textContent = "Back to MobileOS";
    blitGame();
    canvas.focus({ preventScroll: true });
  } catch (err) {
    // A load that fails after Reset or a halt must not overwrite the new shell's status.
    if (wasm === shell && gen === sessionGen && !stopped) gameFailed(err);
  } finally { if (gameLoadingGen === gen) gameLoadingGen = -1; }
}
gameBtn.addEventListener("click", toggleGame);

// The interval and prompt timer do nothing while the game covers the canvas.
const tick = guarded(() => { if (!gameMode) advanceShell(); });

function pointerPos(e) {
  const r = canvas.getBoundingClientRect();
  return [toFp256(boundPx(((e.clientX - r.left) * W) / r.width)), toFp256(boundPx(((e.clientY - r.top) * H) / r.height))];
}

function sendTouch(id, xfp, yfp, phase) {
  const t = nowMs();
  const tickFirst = wasm.prompt_gen() !== 0n || wasm.anim_active() !== 2;
  if (tickFirst) wasm.step_host_tick(t, nextSeq());
  wasm.step_event(EV_TOUCH, BigInt(id & 65535), xfp, yfp, phase, t, nextSeq(), MODE_EPOCH);
  if (!tickFirst) wasm.step_host_tick(t, nextSeq());
  blitAndAttest();
}

const cancelPointer = guarded((e) => {
  if (gameMode || !activePtrs.delete(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 4n);
});

canvas.addEventListener("pointerdown", guarded((e) => {
  if (gameMode) {
    try {
      canvas.focus({ preventScroll: true });
      const [x, y] = pointerPos(e);
      if (game.apk_tap(Math.floor(Number(x) / 256), Math.floor(Number(y) / 256), BigInt(Date.now())) === 0) blitGame();
    } catch (err) { gameFailed(err); }
    return;
  }
  activePtrs.add(e.pointerId);
  try { canvas.setPointerCapture(e.pointerId); } catch {}
  canvas.focus({ preventScroll: true });
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 1n);
}));
canvas.addEventListener("pointermove", guarded((e) => {
  if (gameMode || !activePtrs.has(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 2n);
}));
canvas.addEventListener("pointerup", guarded((e) => {
  if (gameMode || !activePtrs.delete(e.pointerId)) return;
  const [x, y] = pointerPos(e);
  sendTouch(e.pointerId, x, y, 3n);
}));
canvas.addEventListener("pointercancel", cancelPointer);
canvas.addEventListener("lostpointercapture", cancelPointer);
function blurTextSession() { if (!gameMode) { wasm.step_text_blur(); blitAndAttest(); } }

// Release every pointer and end text input when the page can no longer see them finish.
function stopInput() {
  for (const id of Array.from(activePtrs)) {
    activePtrs.delete(id);
    sendTouch(id, 0n, 0n, 4n);
  }
  blurTextSession();
}

canvas.addEventListener("blur", guarded(blurTextSession));
window.addEventListener("blur", guarded(stopInput));
document.addEventListener("visibilitychange", guarded(() => { if (document.hidden) stopInput(); }));

// Keys reach the shell only while the canvas has focus, for PIN entry and every app alike. Composed text is not
// supported, so composition keys are ignored (229 marks them in browsers that do not set isComposing yet).
canvas.addEventListener("keydown", guarded((e) => {
  if (gameMode || typeof e.key !== "string" || e.ctrlKey || e.metaKey || e.altKey || e.isComposing || e.keyCode === 229) return;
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
}));

// Simulated Backend W preview trigger for system accessible-activate (apps cannot call step_a11y).
document.getElementById("btn-a11y").addEventListener("click", guarded(() => {
  if (gameMode) { statusEl.textContent = "Back to MobileOS for preview A11y"; return; }
  const reqId = wasm.prompt_req_id(), pgen = wasm.prompt_gen(), pdig = readPromptDigest();
  if (reqId <= 0n || pdig.length !== 64) { statusEl.textContent = "No open prompt for preview A11y"; return; }
  const t = nowMs();
  const rc = wasm.step_a11y(reqId, 2n, pgen, digBuf, 64, t, nextSeq(), t);
  blitAndAttest();
  statusEl.textContent = rc === 0 || rc === 10 ? "Preview A11y ALLOW processed" : `Preview A11y code ${rc}`;
}));

document.getElementById("btn-lock").addEventListener("click", guarded(() => {
  if (gameMode) restoreShell("Ready (Wasm32 0 imports)");
  cancelNeutralHandoff();
  const t = nowMs();
  wasm.step_host_tick(t, nextSeq());
  wasm.step_event(EV_LOCK, 0n, 0n, 0n, 0n, t, nextSeq(), MODE_EPOCH);
  blitAndAttest();
  canvas.focus({ preventScroll: true });
}));

// Start the shell from its initial state, with every host counter back at its first value.
function startSession() {
  sessionGen += 1;
  endSession();
  seq = 0n; t0 = performance.now(); lastAttested = "";
  if (wasm.init(W, H) !== 0) throw new Error("wasm init failed");
  sendWallClock(nowMs());
  digBuf = wasm.dig_buf_ptr() >>> 0;
  memView(Uint8Array, digBuf, 64); // All 64 bytes must be in the module memory before any prompt opens.
  blitAndAttest();
}

const reset = guarded(() => {
  if (gameMode) {
    try {
      if (game.apk_init(BigInt(Date.now())) !== 0) throw new Error(gameError() || "game init failed");
      blitGame();
      canvas.focus({ preventScroll: true });
    } catch (err) { gameFailed(err); }
    return;
  }
  startSession();
  statusEl.textContent = "Reset OK";
  canvas.focus({ preventScroll: true });
});
const resetBtn = document.getElementById("btn-reset");
resetBtn.addEventListener("click", () => (stopped ? boot(true) : reset()));

// Load the module and start. After an error this runs again on Reset, never while a load is still under way.
async function boot(fromReset = false) {
  stopped = false;
  statusEl.textContent = "Loading mobileos.wasm...";
  try {
    const res = await fetch("mobileos.wasm");
    if (res.ok === false) throw new Error(`mobileos.wasm: HTTP ${res.status}`);
    const { instance } = await WebAssembly.instantiate(await res.arrayBuffer(), {});
    wasm = instance.exports;
    startSession();
    statusEl.textContent = "Ready (Wasm32 0 imports)";
    // Let the PIN be typed right after load, without taking focus from another control. A click on Reset leaves
    // focus on that button, and asks for the preview, so then the button gives it up.
    const at = document.activeElement;
    if (!at || at === document.body || (fromReset && at === resetBtn)) canvas.focus({ preventScroll: true });
  } catch (err) { halt(err); }
}

setInterval(tick, 1000);
boot();
