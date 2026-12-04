/*
 * What the analyzer page (app.mjs) and the bay page's card
 * (bay-node/web/analyzer-card.mjs) share: the settings kept in this browser,
 * the state line, the channels' events, the sample rate and the share before
 * the trigger, the settings folding away after a capture, a capture's
 * progress, the viewer and its tools, the decoded table, the decoders, saving
 * and opening a capture, the .vcd.  Both pages hold the same element ids (la-*), and a #la-view it fills.
 * What stays theirs: how they reach the analyzer, their channels' chips, names
 * and colours, their trigger.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

import { Capture, RATES, fastestFor, fromFile, slowestOver, timing, toFile } from "./capture.mjs";
import { captureNotes, captureRows, decoderFields, decoderFrom, decoderLabel, decoderShort, decoderTypes, entriesOf, esc, matching,
         rateNeeds } from "./decoding.mjs";
import { toVcd } from "./vcd.mjs";
import { Viewer, fmtTime } from "./viewer.mjs";

const $ = (id) => document.getElementById(id);
/* gusmanb's Pico 2 build, until the analyzer says (Analyzer.identify()) */
const PICO_2 = { maxRate: 100e6, buffer: 393216, channels: 24 };
/* What the Duration list offers, in seconds: 0 is as long as the buffer holds */
const DURATIONS = [100e-6, 200e-6, 500e-6, 1e-3, 2e-3, 5e-3, 10e-3, 20e-3, 50e-3, 100e-3, 200e-3, 500e-3, 1, 2];
const roundTime = (s) => fmtTime(s).replace(/\.0+ /, " ");

/* Material Symbols Rounded (Google, Apache-2.0), 24 px on a 960 grid */
const ICONS = {
  zoom_in: "M340-540h-40q-17 0-28.5-11.5T260-580q0-17 11.5-28.5T300-620h40v-40q0-17 11.5-28.5T380-700q17 0 28.5 11.5T420-660v40h40q17 0 28.5 11.5T500-580q0 17-11.5 28.5T460-540h-40v40q0 17-11.5 28.5T380-460q-17 0-28.5-11.5T340-500v-40Zm40 220q-109 0-184.5-75.5T120-580q0-109 75.5-184.5T380-840q109 0 184.5 75.5T640-580q0 44-14 83t-38 69l224 224q11 11 11 28t-11 28q-11 11-28 11t-28-11L532-372q-30 24-69 38t-83 14Zm0-80q75 0 127.5-52.5T560-580q0-75-52.5-127.5T380-760q-75 0-127.5 52.5T200-580q0 75 52.5 127.5T380-400Z",
  zoom_out: "M320-540q-17 0-28.5-11.5T280-580q0-17 11.5-28.5T320-620h120q17 0 28.5 11.5T480-580q0 17-11.5 28.5T440-540H320Zm60 220q-109 0-184.5-75.5T120-580q0-109 75.5-184.5T380-840q109 0 184.5 75.5T640-580q0 44-14 83t-38 69l224 224q11 11 11 28t-11 28q-11 11-28 11t-28-11L532-372q-30 24-69 38t-83 14Zm0-80q75 0 127.5-52.5T560-580q0-75-52.5-127.5T380-760q-75 0-127.5 52.5T200-580q0 75 52.5 127.5T380-400Z",
  fit_screen: "M800-640v-80h-80q-17 0-28.5-11.5T680-760q0-17 11.5-28.5T720-800h80q33 0 56.5 23.5T880-720v80q0 17-11.5 28.5T840-600q-17 0-28.5-11.5T800-640Zm-720 0v-80q0-33 23.5-56.5T160-800h80q17 0 28.5 11.5T280-760q0 17-11.5 28.5T240-720h-80v80q0 17-11.5 28.5T120-600q-17 0-28.5-11.5T80-640Zm720 480h-80q-17 0-28.5-11.5T680-200q0-17 11.5-28.5T720-240h80v-80q0-17 11.5-28.5T840-360q17 0 28.5 11.5T880-320v80q0 33-23.5 56.5T800-160Zm-640 0q-33 0-56.5-23.5T80-240v-80q0-17 11.5-28.5T120-360q17 0 28.5 11.5T160-320v80h80q17 0 28.5 11.5T280-200q0 17-11.5 28.5T240-160h-80Zm80-240v-160q0-33 23.5-56.5T320-640h320q33 0 56.5 23.5T720-560v160q0 33-23.5 56.5T640-320H320q-33 0-56.5-23.5T240-400Zm80 0h320v-160H320v160Zm0 0v-160 160Z",
  fullscreen: "M200-200h80q17 0 28.5 11.5T320-160q0 17-11.5 28.5T280-120H160q-17 0-28.5-11.5T120-160v-120q0-17 11.5-28.5T160-320q17 0 28.5 11.5T200-280v80Zm560 0v-80q0-17 11.5-28.5T800-320q17 0 28.5 11.5T840-280v120q0 17-11.5 28.5T800-120H680q-17 0-28.5-11.5T640-160q0-17 11.5-28.5T680-200h80ZM200-760v80q0 17-11.5 28.5T160-640q-17 0-28.5-11.5T120-680v-120q0-17 11.5-28.5T160-840h120q17 0 28.5 11.5T320-800q0 17-11.5 28.5T280-760h-80Zm560 0h-80q-17 0-28.5-11.5T640-800q0-17 11.5-28.5T680-840h120q17 0 28.5 11.5T840-800v120q0 17-11.5 28.5T800-640q-17 0-28.5-11.5T760-680v-80Z",
  fullscreen_exit: "M240-240h-80q-17 0-28.5-11.5T120-280q0-17 11.5-28.5T160-320h120q17 0 28.5 11.5T320-280v120q0 17-11.5 28.5T280-120q-17 0-28.5-11.5T240-160v-80Zm480 0v80q0 17-11.5 28.5T680-120q-17 0-28.5-11.5T640-160v-120q0-17 11.5-28.5T680-320h120q17 0 28.5 11.5T840-280q0 17-11.5 28.5T800-240h-80ZM240-720v-80q0-17 11.5-28.5T280-840q17 0 28.5 11.5T320-800v120q0 17-11.5 28.5T280-640H160q-17 0-28.5-11.5T120-680q0-17 11.5-28.5T160-720h80Zm480 0h80q17 0 28.5 11.5T840-680q0 17-11.5 28.5T800-640H680q-17 0-28.5-11.5T640-680v-120q0-17 11.5-28.5T680-840q17 0 28.5 11.5T720-800v80Z",
  download: "M480-337q-8 0-15-2.5t-13-8.5L308-492q-12-12-11.5-28t11.5-28q12-12 28.5-12.5T365-549l75 75v-286q0-17 11.5-28.5T480-800q17 0 28.5 11.5T520-760v286l75-75q12-12 28.5-11.5T652-548q11 12 11.5 28T652-492L508-348q-6 6-13 8.5t-15 2.5ZM240-160q-33 0-56.5-23.5T160-240v-80q0-17 11.5-28.5T200-360q17 0 28.5 11.5T240-320v80h480v-80q0-17 11.5-28.5T760-360q17 0 28.5 11.5T800-320v80q0 33-23.5 56.5T720-160H240Z",
  help: "M478-240q21 0 35.5-14.5T528-290q0-21-14.5-35.5T478-340q-21 0-35.5 14.5T428-290q0 21 14.5 35.5T478-240Zm2 160q-83 0-156-31.5T197-197q-54-54-85.5-127T80-480q0-83 31.5-156T197-763q54-54 127-85.5T480-880q83 0 156 31.5T763-763q54 54 85.5 127T880-480q0 83-31.5 156T763-197q-54 54-127 85.5T480-80Zm0-80q134 0 227-93t93-227q0-134-93-227t-227-93q-134 0-227 93t-93 227q0 134 93 227t227 93Zm0-320Zm4-172q25 0 43.5 16t18.5 40q0 22-13.5 39T502-525q-23 20-40.5 44T444-427q0 14 10.5 23.5T479-394q15 0 25.5-10t13.5-25q4-21 18-37.5t30-31.5q23-22 39.5-48t16.5-58q0-51-41.5-83.5T484-720q-38 0-72.5 16T359-655q-7 12-4.5 25.5T368-609q14 8 29 5t25-17q11-15 27.5-23t34.5-8Z",
  warning: "M109-120q-11 0-20-5.5T75-140q-5-9-5.5-19.5T75-180l370-640q6-10 15.5-15t19.5-5q10 0 19.5 5t15.5 15l370 640q6 10 5.5 20.5T885-140q-5 9-14 14.5t-20 5.5H109Zm69-80h604L480-720 178-200Zm302-40q17 0 28.5-11.5T520-280q0-17-11.5-28.5T480-320q-17 0-28.5 11.5T440-280q0 17 11.5 28.5T480-240Zm0-120q17 0 28.5-11.5T520-400v-120q0-17-11.5-28.5T480-560q-17 0-28.5 11.5T440-520v120q0 17 11.5 28.5T480-360Zm0-100Z",
  close: "M480-424 284-228q-11 11-28 11t-28-11q-11-11-11-28t11-28l196-196-196-196q-11-11-11-28t11-28q11-11 28-11t28 11l196 196 196-196q11-11 28-11t28 11q11 11 11 28t-11 28L536-480l196 196q11 11 11 28t-11 28q-11 11-28 11t-28-11L480-424Z",
  tune: "M480-120q-17 0-28.5-11.5T440-160v-160q0-17 11.5-28.5T480-360q17 0 28.5 11.5T520-320v40h280q17 0 28.5 11.5T840-240q0 17-11.5 28.5T800-200H520v40q0 17-11.5 28.5T480-120Zm-320-80q-17 0-28.5-11.5T120-240q0-17 11.5-28.5T160-280h160q17 0 28.5 11.5T360-240q0 17-11.5 28.5T320-200H160Zm160-160q-17 0-28.5-11.5T280-400v-40H160q-17 0-28.5-11.5T120-480q0-17 11.5-28.5T160-520h120v-40q0-17 11.5-28.5T320-600q17 0 28.5 11.5T360-560v160q0 17-11.5 28.5T320-360Zm160-80q-17 0-28.5-11.5T440-480q0-17 11.5-28.5T480-520h320q17 0 28.5 11.5T840-480q0 17-11.5 28.5T800-440H480Zm160-160q-17 0-28.5-11.5T600-640v-160q0-17 11.5-28.5T640-840q17 0 28.5 11.5T680-800v40h120q17 0 28.5 11.5T840-720q0 17-11.5 28.5T800-680H680v40q0 17-11.5 28.5T640-600Zm-480-80q-17 0-28.5-11.5T120-720q0-17 11.5-28.5T160-760h320q17 0 28.5 11.5T520-720q0 17-11.5 28.5T480-680H160Z",
  expand_more: "M480-362q-8 0-15-2.5t-13-8.5L268-557q-11-11-11-28t11-28q11-11 28-11t28 11l156 156 156-156q11-11 28-11t28 11q11 11 11 28t-11 28L508-373q-6 6-13 8.5t-15 2.5Z",
};
export const icon = (name) =>
  `<svg class="la-i" viewBox="0 -960 960 960" aria-hidden="true"><path fill="currentColor" d="${ICONS[name]}"/></svg>`;

const TABLE_ROW = 27; /* px, for the rows it draws: only those in sight */

const VIEW_HTML = `
  <div class="la-viewer">
    <div class="la-vtools">
      <span class="la-zoom">
        <button data-la-zoom="out" aria-label="Zoom out" title="Zoom out">${icon("zoom_out")}</button>
        <button data-la-zoom="fit" aria-label="Fit the capture" title="Fit the capture">${icon("fit_screen")}</button>
        <button data-la-zoom="in" aria-label="Zoom in" title="Zoom in">${icon("zoom_in")}</button>
      </span>
      <output id="la-readout"></output>
      <button class="la-ico" id="la-clear" hidden aria-label="Clear the cursors" title="Clear the cursors">${icon("close")}</button>
      <span class="la-grow"></span>
      <span class="la-cap-meta" id="la-cap-meta"></span>
      <button class="la-ico" id="la-files" popovertarget="la-files-menu" aria-label="Save or download the capture"
              title="Save or download the capture">${icon("download")}</button>
      <button class="la-ico" id="la-full" aria-label="Full screen" title="Full screen">${icon("fullscreen")}</button>
      <button class="la-ico" popovertarget="la-help" aria-label="Mouse and keys" title="Mouse and keys">${icon("help")}</button>
    </div>
    <canvas id="la-wave" aria-label="Captured signals, one lane per channel"></canvas>
  </div>
  <div class="la-table" id="la-table" hidden>
    <div class="la-ttools">
      <input type="search" id="la-search" placeholder="Search the decoded data" aria-label="Search the decoded data">
      <span id="la-tcount"></span>
    </div>
    <div class="la-tscroll" id="la-tscroll" tabindex="0" aria-label="Decoded data: the arrows walk through it">
      <div class="la-trows" id="la-trows"></div>
    </div>
  </div>
  <div class="la-menu" id="la-files-menu" popover>
    <button id="la-save" disabled>Save capture<small>to open here again, with its names and decoders</small></button>
    <button id="la-vcd" disabled>Download .vcd<small>for PulseView, GTKWave or sigrok</small></button>
  </div>
  <div class="la-menu la-help" id="la-help" popover>
    <dl>
      <dt>Pan</dt><dd>drag, or ← →</dd>
      <dt>Zoom</dt><dd>Ctrl + wheel, pinch, or + −; 0 fits</dd>
      <dt>Cursors</dt><dd>click once, then again for the time between; Esc clears</dd>
      <dt>Values</dt><dd>hover a box; a row of the table jumps there</dd>
    </dl>
    <p>A trigger fires at once if its line already rests at the level its edge leads to.</p>
  </div>`;

/* The viewer's block, its menus, the warnings and the decoders: the same on both pages */
const VIEW_CSS = `
#la-fold > summary { cursor: pointer; font-size: 0.88rem; color: var(--muted); font-variant-numeric: tabular-nums; }
#la-fold[open] > summary { margin-bottom: 12px; }
#la-fold > div { display: flex; flex-direction: column; gap: 14px; }
.la-i { width: 18px; height: 18px; display: block; flex: none; }
#la-open-btn { font-size: 0.85rem; font-weight: 550; padding: 7px 12px; border-radius: 10px; cursor: pointer;
  border: 1px solid var(--line); background: var(--soft); color: var(--text); }
#la-open-btn:has(:focus-visible) { outline: 2px solid var(--accent); outline-offset: 2px; }
#la-open { position: absolute; opacity: 0; width: 1px; height: 1px; }
#la-warn { display: grid; gap: 4px; }
#la-warn > div { display: flex; gap: 8px; align-items: center; font-size: 0.85rem;
  color: color-mix(in srgb, var(--trigger) 75%, var(--text)); }
#la-warn > div > span { flex: 0 1 auto; min-width: 0; }
#la-warn > div > button { flex: none; }
#la-warn .la-i { color: var(--trigger); }
#la-warn button { padding: 2px 9px; font-size: 0.8rem; border-radius: 8px; }
#la-decs { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
#la-decs .dec-chip { display: inline-flex; align-items: center; gap: 6px; padding: 2px 2px 2px 10px; border-radius: 999px;
  font-size: 0.82rem; border: 1px solid var(--line); background: var(--soft); }
#la-decs .dec-chip b { font-weight: 650; }
#la-decs .dec-chip .lanes { display: inline-flex; gap: 3px; }
#la-decs .dec-chip button { border: 0; background: none; padding: 3px; border-radius: 999px; color: var(--muted); }
#la-decs .dec-chip button:hover { color: var(--text); background: var(--line); }
#la-decs .dec-chip .la-i { width: 15px; height: 15px; }
#la-decs #la-add-dec { font-size: 0.82rem; padding: 3px 11px; border-radius: 999px; border-style: dashed;
  background: none; color: var(--muted); font-weight: 550; }
.la-tag { display: inline-grid; place-items: center; min-width: 17px; height: 17px; padding: 0 3px; border-radius: 5px;
  font: 700 0.66rem/1 var(--mono); color: #fff; background: var(--c); }
#la-view { display: flex; flex-direction: column; gap: 10px; scroll-margin-top: 12px; min-width: 0; }
#la-view[hidden] { display: none; }
#la-view:fullscreen { background: var(--card); padding: 10px; overflow: auto; }
#la-view .la-viewer { border: 1px solid var(--line); border-radius: 12px; overflow: hidden; background: var(--card); }
#la-view .la-vtools { display: flex; gap: 6px; align-items: center; padding: 6px 8px;
  border-bottom: 1px solid var(--line); background: var(--soft); min-width: 0; }
#la-view .la-vtools button { padding: 4px; border-radius: 8px; background: var(--card); color: var(--text); }
#la-view .la-zoom { display: inline-flex; flex: none; }
#la-view .la-zoom button { border-radius: 0; }
#la-view .la-zoom button:first-child { border-radius: 8px 0 0 8px; }
#la-view .la-zoom button:last-child { border-radius: 0 8px 8px 0; }
#la-view .la-zoom button + button { border-left: 0; }
#la-view .la-grow { flex: 1; }
#la-view .la-cap-meta { font-size: 0.78rem; color: var(--muted); white-space: nowrap; }
#la-view output { font: 0.78rem var(--mono); color: var(--muted); font-variant-numeric: tabular-nums; margin-left: 6px;
  min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
#la-view canvas { display: block; width: 100%; touch-action: pan-y; cursor: crosshair; }
#la-view .la-table { border: 1px solid var(--line); border-radius: 12px; overflow: hidden; background: var(--card); }
#la-view .la-ttools { display: flex; flex-wrap: wrap; gap: 6px 10px; align-items: center; padding: 8px 10px;
  border-bottom: 1px solid var(--line); background: var(--soft); font-size: 0.78rem; color: var(--muted); }
#la-view .la-ttools input { font: inherit; font-size: 0.85rem; padding: 4px 8px; border-radius: 8px; color: var(--text);
  border: 1px solid var(--line); background: var(--card); flex: 1 1 200px; min-width: 0; max-width: 360px; }
#la-view .la-trow { display: grid; align-items: center; gap: 10px; padding-inline: 10px;
  grid-template-columns: 92px auto minmax(0, 1fr) 84px; }
#la-view .la-tscroll { height: 216px; overflow-y: auto; position: relative; }
#la-view:fullscreen .la-table { flex: 1 1 26vh; display: flex; flex-direction: column; min-height: 0; }
#la-view:fullscreen .la-tscroll { flex: 1 1 0; height: auto; min-height: 0; }
#la-view .la-trows { position: relative; }
#la-view .la-trow { position: absolute; inset-inline: 0; height: ${TABLE_ROW}px; font-size: 0.82rem; cursor: pointer;
  border-bottom: 1px solid color-mix(in srgb, var(--line) 50%, transparent); }
#la-view .la-trow:hover { background: var(--soft); }
#la-view .la-trow[aria-selected=true] { background: color-mix(in srgb, var(--cursor) 16%, transparent); }
#la-view .la-trow.err b { color: var(--fault); }
#la-view .la-trow span, #la-view .la-trow b { overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
  font-weight: 400; }
#la-view .la-trow .t, #la-view .la-trow .x { font-family: var(--mono); font-size: 0.76rem; color: var(--muted);
  font-variant-numeric: tabular-nums; }
#la-view .la-trow .d { font-size: 0.7rem; font-weight: 600; padding: 1px 7px; border-radius: 6px; color: var(--muted);
  border: 1px solid var(--line); background: var(--soft); justify-self: start; max-width: 120px; }
#la-view .la-trow b { font-family: var(--mono); font-size: 0.78rem; }
.la-menu { border: 1px solid var(--line); border-radius: 12px; background: var(--card); color: var(--text);
  padding: 6px; box-shadow: 0 12px 32px #0006; width: min(300px, calc(100vw - 24px)); }
.la-menu > button { display: block; width: 100%; text-align: left; border: 0; background: none; padding: 7px 10px;
  border-radius: 8px; font-size: 0.88rem; font-weight: 550; color: var(--text); }
.la-menu > button:hover:not(:disabled) { background: var(--soft); }
.la-menu > button small { display: block; font-weight: 400; font-size: 0.76rem; color: var(--muted); }
.la-help { padding: 12px 14px; width: min(360px, calc(100vw - 24px)); font-size: 0.84rem; }
.la-help dl { display: grid; grid-template-columns: auto 1fr; gap: 4px 12px; margin: 0; }
.la-help dt { color: var(--muted); }
.la-help dd { margin: 0; text-align: left; }
.la-help p { margin: 10px 0 0; color: var(--muted); font-size: 0.8rem; }
@supports (position-area: bottom) {
  .la-menu { inset: auto; margin: 4px 0; position-area: bottom span-left; position-try-fallbacks: flip-block, flip-inline; }
}
@media (max-width: 560px) {
  #la-view .la-cap-meta, #la-view output { display: none; }
  #la-view .la-trow { grid-template-columns: 76px minmax(0, 1fr) 64px; }
  #la-view .la-trow .d { display: none; }
}`;

export const sorted = (on) => [...on].sort((a, b) => a - b);

export class Panel {
  /*
   * store: the settings' localStorage key, defaults: the settings it does not hold;
   * chName(c): a channel's name; laneName(k): the capture's k-th lane's; laneColor(c): its custom property;
   * moreRows(cap, rows): the page's own rows; onShow(): a capture is on screen; onSettings(): a setting changed;
   * fileStem(): the start of a file's name; readColor: the state line's while a capture is read;
   * onOpened(text, color): a file was opened, or not, and what to say; chTag(c): a channel in a letter or two
   */
  constructor({ store, defaults, chName, laneName, laneColor, moreRows, onShow, onSettings, fileStem, readColor, onOpened,
                chTag = (c) => String(c + 1) }) {
    Object.assign(this, { store, chName, laneColor, moreRows, onShow, onSettings, fileStem, readColor, onOpened, chTag });
    /* What a file calls its channels comes first */
    this.laneName = (k) => this.cap.names?.[k] ?? laneName(k);
    this.chNameNow = (c) => {
      const k = this.cap?.names ? this.cap.channels.indexOf(c) : -1;
      return k >= 0 ? this.cap.names[k] : chName(c);
    };
    this.settings = { duration: 0, ...defaults, ...this.#load() };
    this.info = PICO_2;
    this.cap = null;
    this.busy = null;
    /* The demo brings its own decoders, the user's stay as they are */
    this.ownDecoders = null;
    this.entries = [];
    this.found = [];
    this.picked = null;
    const sheet = new CSSStyleSheet();
    sheet.replaceSync(VIEW_CSS);
    document.adoptedStyleSheets.push(sheet);
    $("la-view").innerHTML = VIEW_HTML;
    /* A page may place the warnings and the file picker itself: #la-warn, #la-open-at */
    if (!$("la-warn")) {
      $("la-fold").insertAdjacentHTML("afterend", `<div id="la-warn" hidden></div>`);
    }
    const open = `<label id="la-open-btn">Open a capture…<input type="file" id="la-open" accept=".json,application/json"></label>`;
    if ($("la-open-at")) {
      $("la-open-at").innerHTML = open;
    } else {
      $("la-cancel").insertAdjacentHTML("afterend", open);
    }
    this.viewer = new Viewer($("la-wave"), {
      onReadout: (t) => {
        $("la-readout").textContent = t;
        $("la-clear").hidden = !this.viewer?.cursors.length;
      },
    });
    this.#listen();
  }

  #load() {
    try {
      return JSON.parse(localStorage.getItem(this.store) ?? "{}");
    } catch {
      return {};
    }
  }

  save() {
    try {
      localStorage.setItem(this.store, JSON.stringify(this.settings));
    } catch {
      /* private window: settings last as long as the page */
    }
  }

  setState(text, color = "var(--muted)") {
    $("la-state").style.setProperty("--c", color);
    $("la-state").querySelector("span").textContent = text;
  }

  /* What the analyzer says it is, or back to the Pico 2's until one answers */
  setInfo(info) {
    this.info = info ?? PICO_2;
  }

  /* The capture these channels get with the settings; the fields that show it, and what to mind */
  renderTiming(on) {
    const s = this.settings;
    $("la-rate").innerHTML = RATES.filter((r) => r <= this.info.maxRate).map((r) =>
      `<option value="${r}" ${r === s.rate ? "selected" : ""}>${r / 1e6} MS/s</option>`).join("");
    $("la-pre").value = String(s.pre);
    const t = timing(this.info, on, s.rate, s.duration);
    $("la-dur").innerHTML = `<option value="0" ${s.duration ? "" : "selected"}>All it holds (${fmtTime(t.held)})</option>` +
      DURATIONS.map((d) => `<option value="${d}" ${d === s.duration ? "selected" : ""}>${roundTime(d)}</option>`).join("");
    $("la-depth").textContent = on.length
      ? `${t.samples.toLocaleString("en-US")} samples (${t.bits}-bit) · ${fmtTime(t.seconds)}` : "pick at least one channel";
    this.#renderWarnings(on, t);
    return t;
  }

  /* What a capture asks of the analyzer, but its trigger */
  request(on) {
    const s = this.settings, { samples } = timing(this.info, on, s.rate, s.duration);
    const pre = Math.round(samples * s.pre);
    return { channels: on, rate: s.rate, pre, post: samples - pre };
  }

  #renderWarnings(on, t) {
    const s = this.settings, lines = [];
    const offer = (text, rate) => {
      const line = `<div>${icon("warning")}<span>${esc(text)}</span>${rate && rate !== s.rate
        ? `<button class="small" data-rate="${rate}">Use ${rate / 1e6} MS/s</button>` : ""}</div>`;
      /* Two decoders at one speed say it once */
      if (!lines.includes(line)) {
        lines.push(line);
      }
    };
    if (on.length && !t.fits) {
      const rate = fastestFor(this.info, on, s.duration);
      offer(`At ${s.rate / 1e6} MS/s the buffer holds ${fmtTime(t.held)} of the ${roundTime(s.duration)} asked` +
            (rate ? "." : ", and no rate holds it all."), rate);
    }
    for (const n of rateNeeds(this.decoders, s.rate)) {
      offer(n.text, slowestOver(this.info, n.need));
    }
    if (this.cap && this.cap.rate === s.rate) {
      for (const n of captureNotes(this.cap, this.decoders, this.chNameNow)) {
        offer(n.text, slowestOver(this.info, n.need));
      }
    }
    $("la-warn").innerHTML = lines.join("");
    $("la-warn").hidden = !lines.length;
  }

  /* The settings in one line, on the fold */
  summary(parts) {
    $("la-sum").textContent = parts.join(" · ");
  }

  get decoders() {
    return this.ownDecoders ?? this.settings.decoders;
  }

  /* --- A capture ------------------------------------------------------------------- */

  begin() {
    this.busy = new AbortController();
  }

  /* The capture, its progress on the state line; throws as Analyzer.capture() does */
  async read(analyzer, request, onStarted) {
    return new Capture(await analyzer.capture(request, {
      signal: this.busy.signal,
      onStarted,
      onData: (got, total) => {
        $("la-prog").hidden = false;
        $("la-prog").value = got / total;
        this.setState(`Reading ${Math.round(got / 1024)} of ${Math.round(total / 1024)} KB`, this.readColor);
      },
    }));
  }

  end() {
    this.busy = null;
    $("la-prog").hidden = true;
  }

  show(cap = this.cap) {
    this.cap = cap;
    const rows = captureRows(cap, this.decoders, this.laneName, this.laneColor);
    this.moreRows?.(cap, rows);
    $("la-cap-meta").textContent = `${cap.count.toLocaleString("en-US")} samples at ${cap.rate / 1e6} MS/s, ` +
                                   `${fmtTime(cap.count / cap.rate)}`;
    $("la-vcd").disabled = false;
    $("la-save").disabled = false;
    this.onShow?.();
    this.viewer.show(cap, rows);
    this.renderDecoders();
    this.entries = entriesOf(rows);
    this.picked = null;
    this.#renderTable();
    this.onSettings();
  }

  /* The settings fold away, where a page folds them */
  #fold() {
    if ($("la-fold")) {
      $("la-fold").open = false;
    }
  }

  /* A capture to read: the settings fold away, the viewer comes up */
  captured(cap) {
    this.ownDecoders = null;
    this.show(cap);
    this.#fold();
    $("la-view").scrollIntoView({ block: "start" });
  }

  async #open(file) {
    try {
      const { cap, decoders, saved } = fromFile(await file.text());
      this.ownDecoders = decoders;
      this.viewer.cap = null;
      this.show(cap);
      this.#fold();
      $("la-view").scrollIntoView({ block: "start" });
      this.onOpened(`Opened ${file.name}${saved ? `, saved ${String(saved).slice(0, 16).replace("T", " ")}` : ""}`, "var(--muted)");
    } catch (e) {
      this.onOpened(`${file.name}: ${e.message}`, "var(--fault)");
    }
  }

  #download(text, type, extension) {
    const url = URL.createObjectURL(new Blob([text], { type }));
    const a = Object.assign(document.createElement("a"), {
      href: url, download: `${this.fileStem()}-${new Date().toISOString().slice(0, 19).replace(/[:T]/g, "-")}${extension}`,
    });
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  /* After a change a capture on screen shows */
  refresh() {
    if (this.cap) {
      this.show();
    } else {
      this.renderDecoders();
    }
  }

  /* --- The decoded table ----------------------------------------------------------- */

  #renderTable() {
    this.found = matching(this.entries, $("la-search").value);
    $("la-table").hidden = !this.entries.length;
    const all = this.entries.length, n = this.found.length;
    $("la-tcount").textContent = n === all ? `${all.toLocaleString("en-US")} decoded`
                                           : `${n.toLocaleString("en-US")} of ${all.toLocaleString("en-US")}`;
    $("la-trows").style.height = `${n * TABLE_ROW}px`;
    this.#drawTable();
  }

  #drawTable() {
    const box = $("la-tscroll"), first = Math.floor(box.scrollTop / TABLE_ROW);
    const last = Math.min(this.found.length, first + Math.ceil(box.clientHeight / TABLE_ROW) + 1);
    let html = "";
    for (let i = first; i < last; i++) {
      const e = this.found[i];
      html += `<div class="la-trow${e.it.kind === "err" ? " err" : ""}" style="top: ${i * TABLE_ROW}px" data-i="${i}"
        aria-selected="${e === this.picked}"><span class="t">${fmtTime(e.it.t0)}</span>
        <span class="d" title="${esc(e.lane ? `${e.label} · ${e.lane}` : e.label)}">${esc(e.label.replace(/ [\d.]+ ?[kM]?(Bd|kbit\/s)$/, ""))}</span>
        <b title="${esc(e.it.text ?? "")}">${esc(e.it.text ?? "")}</b><span class="x" title="${e.hex}">${e.hex}</span></div>`;
    }
    $("la-trows").innerHTML = html;
  }

  #pick(i) {
    const e = this.found[i];
    if (!e) {
      return;
    }
    this.picked = e;
    const box = $("la-tscroll"), y = i * TABLE_ROW;
    if (y < box.scrollTop) {
      box.scrollTop = y;
    } else if (y + TABLE_ROW > box.scrollTop + box.clientHeight) {
      box.scrollTop = y + TABLE_ROW - box.clientHeight;
    }
    this.#drawTable();
    this.viewer.reveal(e.it, e.items);
  }

  /* --- Decoders ------------------------------------------------------------------- */

  /* A chip per decoder: its protocol, its speed or mode, its channels' tags; the rest on hover */
  renderDecoders() {
    $("la-decs").innerHTML = this.decoders.map((d, i) => {
      const tags = Object.entries(d.lines).filter(([, c]) => c !== null && c !== undefined).map(([role, c]) =>
        `<span class="la-tag" style="--c: var(${this.laneColor(c)})" title="${role.toUpperCase()} ${esc(this.chNameNow(c))}">${
          esc(this.chTag(c))}</span>`).join("");
      return `<span class="dec-chip" title="${decoderLabel(d, this.chNameNow).replace(/<[^>]+>/g, "")}">${decoderShort(d)}
        <span class="lanes">${tags}</span>
        <button data-remove="${i}" aria-label="Remove this decoder" title="Remove">${icon("close")}</button></span>`;
    }).join("") + `<button id="la-add-dec">+ Decoder</button>`;
  }

  /* The channels a decoder can read: the capture's, else the ones picked for the next */
  #renderDecoderForm() {
    $("la-dec-lines").innerHTML = decoderFields($("la-dec-type").value,
                                                this.cap ? [...this.cap.channels] : sorted(this.settings.on), this.chNameNow);
  }

  /* --- Events ---------------------------------------------------------------------- */

  #listen() {
    const s = this.settings;
    $("la-chans").addEventListener("change", (e) => {
      const c = Number(e.target.dataset.ch);
      if (Number.isInteger(c)) {
        s.on = e.target.checked ? [...new Set([...s.on, c])] : s.on.filter((x) => x !== c);
        this.onSettings();
      }
    });
    $("la-chans").addEventListener("input", (e) => {
      const c = Number(e.target.dataset.name);
      if (Number.isInteger(c)) {
        s.names[c] = e.target.value.trim();
        this.onSettings();
        if (this.cap) {
          this.show();
        }
      }
    });
    for (const id of ["la-rate", "la-dur", "la-pre"]) {
      $(id).addEventListener("change", () => {
        s.rate = Number($("la-rate").value);
        s.duration = Number($("la-dur").value);
        s.pre = Number($("la-pre").value);
        this.onSettings();
      });
    }
    $("la-warn").addEventListener("click", (e) => {
      const b = e.target.closest("[data-rate]");
      if (b) {
        s.rate = Number(b.dataset.rate);
        this.onSettings();
      }
    });
    $("la-cancel").addEventListener("click", () => this.busy?.abort());

    $("la-decs").addEventListener("click", (e) => {
      const rm = e.target.closest("[data-remove]");
      if (rm) {
        this.decoders.splice(Number(rm.dataset.remove), 1);
        this.save();
        this.refresh();
      } else if (e.target.closest("#la-add-dec")) {
        $("la-dec-type").innerHTML = decoderTypes();
        this.#renderDecoderForm();
        $("la-dec-dlg").showModal();
      }
    });
    $("la-dec-type").addEventListener("change", () => this.#renderDecoderForm());
    $("la-dec-form").addEventListener("submit", (e) => {
      e.preventDefault();
      if (e.submitter?.value === "cancel") {
        $("la-dec-dlg").close();
        return;
      }
      this.decoders.push(decoderFrom($("la-dec-type").value, $("la-dec-lines")));
      this.save();
      $("la-dec-dlg").close();
      this.refresh();
    });

    for (const b of document.querySelectorAll("[data-la-zoom]")) {
      b.addEventListener("click", () => (b.dataset.laZoom === "fit" ? this.viewer.fit()
                                                                    : this.viewer.zoom(b.dataset.laZoom === "in" ? 0.5 : 2)));
    }
    $("la-clear").addEventListener("click", () => this.viewer.clearCursors());
    $("la-files-menu").addEventListener("click", (e) => e.target.closest("button") && $("la-files-menu").hidePopover());
    $("la-full").addEventListener("click", () => (document.fullscreenElement ? document.exitFullscreen()
                                                                             : $("la-view").requestFullscreen()));
    document.addEventListener("fullscreenchange", () => {
      const full = !!document.fullscreenElement;
      $("la-full").innerHTML = icon(full ? "fullscreen_exit" : "fullscreen");
      $("la-full").title = $("la-full").ariaLabel = full ? "Leave full screen" : "Full screen";
      /* The window less the tools, the table and their margins */
      this.viewer.height = full ? innerHeight * 0.74 - 170 : null;
      this.viewer.draw();
      this.#drawTable();
    });
    $("la-search").addEventListener("input", () => {
      $("la-tscroll").scrollTop = 0;
      this.#renderTable();
    });
    $("la-tscroll").addEventListener("scroll", () => this.#drawTable());
    $("la-trows").addEventListener("click", (e) => {
      const row = e.target.closest("[data-i]");
      if (row) {
        this.#pick(Number(row.dataset.i));
      }
    });
    $("la-tscroll").addEventListener("keydown", (e) => {
      const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
      if (step) {
        e.preventDefault();
        const at = this.found.indexOf(this.picked);
        this.#pick(at < 0 ? 0 : Math.min(this.found.length - 1, Math.max(0, at + step)));
      }
    });
    const names = () => this.cap.channels.map((_, k) => this.laneName(k));
    $("la-vcd").addEventListener("click", () => this.#download(toVcd(this.cap, names()), "text/plain", ".vcd"));
    $("la-save").addEventListener("click", () => this.#download(
      toFile(this.cap, names(), this.decoders, { source: this.fileStem(), saved: new Date().toISOString() }),
      "application/json", ".capture.json"));
    $("la-open").addEventListener("change", async () => {
      const f = $("la-open").files[0];
      if (f) {
        await this.#open(f);
      }
      $("la-open").value = "";
    });
  }
}
