// Small shared helpers for the screens.

export function esc(value) {
  return String(value ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

const rtf = new Intl.RelativeTimeFormat("en", { numeric: "auto" });

export function relTime(iso) {
  const seconds = (new Date(iso).getTime() - Date.now()) / 1000;
  const steps = [[60, "second"], [3600, "minute"], [86400, "hour"], [604800, "day"], [2629800, "week"], [31557600, "month"], [Infinity, "year"]];
  let unit = 1;
  for (const [limit, name] of steps) {
    if (Math.abs(seconds) < limit) {
      if (name === "second") return "just now";
      return rtf.format(Math.round(seconds / unit), name);
    }
    unit = limit;
  }
  return "";
}

let toastTimer;
export function toast(message) {
  const el = document.querySelector("[data-toast]");
  el.textContent = message;
  el.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.hidden = true; }, 2600);
}

// One status per video, from its latest version's notes and approval. Four
// states, each with its own colour so a grid reads without being read.
export function videoStatus(fileId, { comments, approvals }) {
  // `short` rides on the frame, `text` explains it on hover.
  if (approvals.some((a) => a.file_id === fileId)) return { kind: "approved", short: "Approved", text: "Approved", icon: "check" };
  const open = comments.filter((c) => c.file_id === fileId && !c.parent_id && !c.done);
  // Open notes from the client are work for the studio: blue.
  const theirs = open.filter((c) => !c.author_is_admin).length;
  if (theirs) return { kind: "notes", short: String(theirs), text: `${theirs} open ${theirs === 1 ? "note" : "notes"}`, icon: "message" };
  // Notes only from the studio are a briefing left before the client watches:
  // orange, because the next move is the client's.
  if (open.length) return { kind: "brief", short: String(open.length), text: `${open.length} ${open.length === 1 ? "note" : "notes"} from RippleEdit · ready for review`, icon: "message" };
  const any = comments.some((c) => c.file_id === fileId && !c.parent_id);
  return any
    ? { kind: "done", short: "Done", text: "All notes done", icon: "check" }
    : { kind: "new", short: "Review", text: "Ready for review", icon: null };
}

// Links, in one place: the sidebar, the lists and the review screen agree.
export const href = {
  space: (folder) => `#/c/${encodeURIComponent(folder)}`,
  project: (folder, name) => `#/c/${encodeURIComponent(folder)}/p/${encodeURIComponent(name)}`,
  video: (folder, id) => `#/c/${encodeURIComponent(folder)}/v/${encodeURIComponent(id)}`,
};

// A spinning ring. `label` is read out and shown next to it when given.
export function spinner(label = "") {
  return `<span class="loading" role="status">
    <svg class="spin" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="M12 3a9 9 0 0 1 9 9"/></svg>
    ${label ? `<span>${esc(label)}</span>` : ""}
  </span>`;
}

// Grey placeholders shaped like the cards that are on their way.
export function skeletons(count) {
  return Array.from({ length: count }, () => `
    <div class="video-card is-skeleton" aria-hidden="true">
      <div class="video-thumb skel"></div>
      <div class="video-meta"><span class="skel skel-line"></span><span class="skel skel-line skel-line--short"></span></div>
    </div>`).join("");
}

// Icons, drawn in the Lucide style (lucide.dev, ISC licence): a handful of
// paths inlined, rather than a megabyte of library for ten glyphs.
export const icon = {
  users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
  folder: '<path d="M4 20a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h4l2 3h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2z"/>',
  settings: '<path d="M12.2 2h-.4a2 2 0 0 0-2 2v.2a2 2 0 0 1-1 1.7l-.4.3a2 2 0 0 1-2 0l-.1-.1a2 2 0 0 0-2.7.8l-.3.5a2 2 0 0 0 .7 2.7l.2.1a2 2 0 0 1 1 1.7v.4a2 2 0 0 1-1 1.7l-.2.1a2 2 0 0 0-.7 2.7l.3.5a2 2 0 0 0 2.7.8l.1-.1a2 2 0 0 1 2 0l.4.3a2 2 0 0 1 1 1.7v.2a2 2 0 0 0 2 2h.4a2 2 0 0 0 2-2v-.2a2 2 0 0 1 1-1.7l.4-.3a2 2 0 0 1 2 0l.1.1a2 2 0 0 0 2.7-.8l.3-.5a2 2 0 0 0-.7-2.7l-.2-.1a2 2 0 0 1-1-1.7v-.4a2 2 0 0 1 1-1.7l.2-.1a2 2 0 0 0 .7-2.7l-.3-.5a2 2 0 0 0-2.7-.8l-.1.1a2 2 0 0 1-2 0l-.4-.3a2 2 0 0 1-1-1.7V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
  copy: '<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
  key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 8.3-8.3M17 6l3 3M15 8l2 2"/>',
  trash: '<path d="M3 6h18M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  send: '<path d="M22 2 11 13M22 2l-7 20-4-9-9-4z"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  close: '<path d="M18 6 6 18M6 6l12 12"/>',
  draw: '<path d="M12 19l7-7a2.8 2.8 0 0 0-4-4l-7 7-1 5z"/><path d="M5 21h14"/>',
  edit: '<path d="M12 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/><path d="M18.4 2.6a2.1 2.1 0 1 1 3 3L12 15l-4 1 1-4z"/>',
  download: '<path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/>',
  userPlus: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M19 8v6M22 11h-6"/>',
  undo: '<path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 5.5 5.5 5.5 5.5 0 0 1-5.5 5.5H11"/>',
  image: '<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="1.6"/><path d="m21 15-4.5-4.5L6 21"/>',
  logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5M21 12H9"/>',
  message: '<path d="M21 15a2 2 0 0 1-2 2H8l-4 4V6a2 2 0 0 1 2-2h13a2 2 0 0 1 2 2z"/>',
  reply: '<path d="M9 17l-5-5 5-5"/><path d="M4 12h9a7 7 0 0 1 7 7v1"/>',
  check: '<path d="M20 6 9 17l-5-5"/>',
  layers: '<path d="m12 3 9 5-9 5-9-5z"/><path d="m3 13 9 5 9-5"/>',
  home: '<path d="M3 10.5 12 3l9 7.5"/><path d="M5 9.5V21h14V9.5"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  chevron: '<path d="m6 9 6 6 6-6"/>',
  film: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M7 4v16M17 4v16M3 9h4M3 15h4M17 9h4M17 15h4"/>',
  alert: '<path d="M12 9v4M12 17h.01"/><path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/>',
};

// Reactions on notes, drawn with Apple's emoji artwork (emoji-datasource-apple)
// so they look the same on every device. The key is what the database stores.
const EMOJI = "https://cdn.jsdelivr.net/npm/emoji-datasource-apple@16.0.0/img/apple/64/";
export const REACTIONS = [
  { key: "heart", char: "❤️", code: "2764-fe0f", label: "Love" },
  { key: "thumbs", char: "👍", code: "1f44d", label: "Thumbs up" },
  { key: "fire", char: "🔥", code: "1f525", label: "Fire" },
  { key: "laugh", char: "😂", code: "1f602", label: "Laughing" },
  { key: "wow", char: "😮", code: "1f62e", label: "Wow" },
  { key: "pray", char: "🙏", code: "1f64f", label: "Thank you" },
];

export function emojiImg(reaction) {
  return `<img class="emoji" src="${EMOJI}${reaction.code}.png" alt="${reaction.char}" width="64" height="64" draggable="false">`;
}

// The Dropbox glyph (Simple Icons, CC0), filled rather than outlined, in the
// text colour of whatever it sits in.
export const dropboxLogo = '<svg class="icon icon--brand" viewBox="0 0 24 24" aria-label="Dropbox" role="img"><path d="M6 1.807 0 5.629l6 3.822 6.001-3.822L6 1.807zM18 1.807l-6 3.822 6 3.822 6-3.822-6-3.822zM0 13.274l6 3.822 6.001-3.822L6 9.452l-6 3.822zM18 9.452l-6 3.822 6 3.822 6-3.822-6-3.822zM6 18.371l6.001 3.822 6-3.822-6-3.822L6 18.371z"/></svg>';

export function svg(name, className = "") {
  return `<svg class="icon ${className}" viewBox="0 0 24 24" aria-hidden="true">${icon[name]}</svg>`;
}

// People: a colour each, so a client (and a commenter) is recognisable at a
// glance. The studio owns the signal orange; everyone else gets one of these.
const COLOURS = ["#4bb3fd", "#3ecfa6", "#b58cf6", "#f2c14e", "#ef6f9c", "#6ee7b7", "#9ab6ff", "#f59e6b"];

export function colourFor(name = "") {
  let hash = 0;
  for (const char of String(name)) hash = (hash * 31 + char.codePointAt(0)) >>> 0;
  return COLOURS[hash % COLOURS.length];
}

export function initials(name = "") {
  const words = String(name).replace(/[^\p{L}\p{N} ]/gu, " ").trim().split(/\s+/).filter(Boolean);
  if (!words.length) return "?";
  return (words.length === 1 ? words[0].slice(0, 2) : words[0][0] + words[1][0]).toUpperCase();
}

// size: "sm" in note lists, "md" in the clients list.
export function avatar(name, { studio = false, size = "sm", src = null } = {}) {
  const colour = studio ? "var(--signal)" : colourFor(name);
  const inside = src ? `<img src="${esc(src)}" alt="">` : esc(initials(name));
  return `<span class="avatar avatar--${size} ${src ? "avatar--photo" : ""}" style="--tint:${colour}" aria-hidden="true">${inside}</span>`;
}

// Dialogs: ours, not the browser's. Resolve to true (confirmed) or false.
export function dialog({ title, body = "", confirmLabel = "OK", cancelLabel = "Cancel", danger = false, onOpen }) {
  const el = document.createElement("dialog");
  el.className = "sheet";
  el.innerHTML = `
    <form method="dialog" class="sheet-inner">
      <div class="sheet-head">
        <h2>${esc(title)}</h2>
        <button class="icon-button" value="cancel" aria-label="Close">${svg("close")}</button>
      </div>
      <div class="sheet-body">${body}</div>
      <div class="sheet-foot">
        ${cancelLabel ? `<button class="button button--compact" value="cancel" type="submit">${esc(cancelLabel)}</button>` : ""}
        ${confirmLabel ? `<button class="button button--solid button--compact ${danger ? "button--danger" : ""}" value="confirm" type="submit">${esc(confirmLabel)}</button>` : ""}
      </div>
    </form>`;
  document.body.append(el);
  el.showModal();
  onOpen?.(el);
  return new Promise((resolve) => {
    el.addEventListener("close", () => {
      resolve(el.returnValue === "confirm");
      el.remove();
    }, { once: true });
  });
}

// A read-only value with a copy button, for logins and invites.
export function copyField(label, value, { block = false } = {}) {
  return `
    <div class="copy-field ${block ? "copy-field--block" : ""}">
      <span class="copy-label">${esc(label)}</span>
      <div class="copy-row">
        <${block ? "pre" : "span"} class="copy-value" data-copy-value>${esc(value)}</${block ? "pre" : "span"}>
        <button class="icon-button" type="button" data-copy aria-label="Copy ${esc(label)}" title="Copy">${svg("copy")}</button>
      </div>
    </div>`;
}

// Wire every copy button inside a container.
export function wireCopy(root) {
  root.querySelectorAll("[data-copy]").forEach((button) => {
    button.addEventListener("click", async () => {
      const value = button.closest(".copy-row").querySelector("[data-copy-value]").textContent;
      try {
        await navigator.clipboard.writeText(value);
        toast("Copied");
      } catch {
        toast("Couldn't copy — select the text instead");
      }
    });
  });
}

// File names follow the studio's convention:
//   _PREVIEW_NIL-11_Webinar-Funnel-Breakdown_v2
//   ^ prefix  ^ job  ^ title, dashes for spaces  ^ version (handled in the listing)
// Anything that doesn't follow it is left alone, so odd names still read fine.
// Names arrive underscored (_PREVIEW_NIL-11_Webinar-Funnel) or spaced
// (NIL-11 Webinar Funnel). Both split into the same pieces.
const pieces = (raw) => String(raw).split(/[_\s]+/).map((part) => part.trim()).filter(Boolean);
const JOB = /^([A-Za-z]{2,4})[-_ ]?(\d{1,3})$/;

export function parseTitle(raw = "") {
  let preview = false;
  let code = null;
  const rest = [];
  for (const part of pieces(raw)) {
    if (/^preview$/i.test(part) && !preview) { preview = true; continue; }
    const job = !code && JOB.exec(part);
    if (job) { code = `${job[1].toUpperCase()}-${job[2]}`; continue; }
    rest.push(part);
  }
  const title = rest.join(" ").replace(/[-–]+/g, " ").replace(/\s+/g, " ").trim();
  return { title: title || String(raw), code, preview, raw: String(raw) };
}

// A master's specs the way people say them: "4K, 24fps, 50Mbps". The proxy
// maker measures them when it files the master (tools/proxy.mjs).
export function masterLabel(specs) {
  if (!specs) return "";
  const long = Math.max(specs.width ?? 0, specs.height ?? 0);
  const resolution = long >= 7680 ? "8K" : long >= 5760 ? "6K" : long >= 3840 ? "4K" : long >= 2560 ? "1440p"
    : long >= 1920 ? "1080p" : long >= 1280 ? "720p" : long ? `${Math.min(specs.width, specs.height)}p` : "";
  const fps = specs.fps ? `${Math.round(specs.fps * 1000) / 1000}fps` : "";
  const mbps = specs.bitrate / 1e6;
  const bitrate = specs.bitrate ? `${mbps >= 10 ? Math.round(mbps) : Math.round(mbps * 10) / 10}Mbps` : "";
  return [resolution, fps, bitrate].filter(Boolean).join(", ");
}

export function fileSize(bytes) {
  if (!bytes) return "";
  return bytes >= 1e9 ? `${(bytes / 1e9).toFixed(1)} GB` : `${Math.max(1, Math.round(bytes / 1e6))} MB`;
}

// Versions show with two digits, v01, v02 ... v10, whether the file says v1 or v01.
export function versionLabel(n) {
  return `v${String(n).padStart(2, "0")}`;
}

export function titleTag({ code, preview }) {
  return (code ? `<span class="tag tag--code">${esc(code)}</span>` : "")
    + (preview ? `<span class="tag tag--preview">Preview</span>` : "");
}

// Logins are usernames, not addresses. Supabase needs an email-shaped
// identifier, so "Nile Waves" becomes nile-waves@clients.ripple-edit.com
// behind the scenes; nobody ever types or sees the domain part.
export const CLIENT_DOMAIN = "clients.ripple-edit.com";

export function slug(name) {
  return String(name).toLowerCase().normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 40);
}

// What the person typed → what Supabase signs in. A real address still works.
export function loginId(input) {
  const value = String(input).trim();
  return value.includes("@") ? value.toLowerCase() : `${slug(value)}@${CLIENT_DOMAIN}`;
}

// The other way, for showing a login back to the studio.
export function loginName(email) {
  const value = String(email ?? "");
  return value.endsWith(`@${CLIENT_DOMAIN}`) ? value.slice(0, -CLIENT_DOMAIN.length - 1) : value;
}

// Which cut is this? The file name carries a format marker - LF for the long
// form, SF-01 for the first short, TR for a trailer - and sometimes a platform
// (YT, IG). Those are what tell two files in one project apart, so they, not
// the repeated project name, are what a card shows.
const FORMATS = {
  lf: { label: "Long form", rank: 0 },
  film: { label: "Long form", rank: 0 },
  tr: { label: "Trailer", rank: 1 },
  trailer: { label: "Trailer", rank: 1 },
  teaser: { label: "Teaser", rank: 2 },
  sf: { label: "Short", rank: 3 },
  short: { label: "Short", rank: 3 },
  reel: { label: "Reel", rank: 3 },
  promo: { label: "Promo", rank: 4 },
  bts: { label: "Behind the scenes", rank: 5 },
};
const PLATFORMS = { yt: "YouTube", ig: "Instagram", tt: "TikTok", fb: "Facebook", li: "LinkedIn", x: "X" };

// VSL projects: _PREVIEW_ANT-23_VSL_Main-VSL_ROUGH_v1. The VSL group marks the
// whole project type; what follows names the piece (Main VSL, Thank You Page,
// Breakout 01), and ROUGH flags a polished rough cut without motion graphics,
// music or sound design. Pieces sort main film first.
function parseVsl(raw, base) {
  const groups = pieces(raw).filter((part) => !/^preview$/i.test(part));
  if (!groups.some((part) => /^vsl$/i.test(part))) return null;

  let rough = false;
  const words = [];
  for (const part of groups) {
    const job = JOB.exec(part);
    if (job && `${job[1].toUpperCase()}-${job[2]}` === base.code) continue;
    if (/^vsl$/i.test(part)) continue;
    if (/^rough$/i.test(part)) { rough = true; continue; }
    words.push(...part.split(/[-–]/).filter(Boolean));
  }

  const label = words.join(" ").replace(/\s+/g, " ").trim() || "VSL";
  const lower = label.toLowerCase();
  const number = Number(/(\d{1,3})\s*$/.exec(label)?.[1] ?? 0);
  const rank = lower.includes("main") ? 0 : lower.includes("thank") ? 1 : lower.includes("breakout") ? 2 : 3;
  return { ...base, format: null, platform: null, platforms: [], label, extra: "", vsl: true, rough, rank, number };
}

export function parseVideo(raw = "", projectTitle = "") {
  const base = parseTitle(raw);
  const vsl = parseVsl(raw, base);
  if (vsl) return vsl;

  const rest = [];
  let format = null;
  let platform = null;

  // Markers can share a segment ("YT-LF") or stand alone ("SF-01"), so each
  // underscore group is read piece by piece.
  for (const part of pieces(raw)) {
    if (/^preview$/i.test(part)) continue;
    const job = JOB.exec(part);
    if (job && `${job[1].toUpperCase()}-${job[2]}` === base.code) continue;

    const words = part.split(/[-–]/).filter(Boolean);
    for (let i = 0; i < words.length; i++) {
      const key = words[i].toLowerCase();
      if (FORMATS[key] && !format) {
        const next = words[i + 1];
        const number = /^\d{1,3}$/.test(next ?? "") ? Number(next) : null;
        if (number !== null) i++;
        format = { ...FORMATS[key], number };
      } else if (PLATFORMS[key] && !platform) {
        platform = PLATFORMS[key];
      } else {
        rest.push(words[i]);
      }
    }
  }

  const leftover = rest.join(" ").replace(/\s+/g, " ").trim();
  // The project's own name repeated in the file name adds nothing.
  const extra = leftover && !projectTitle.toLowerCase().includes(leftover.toLowerCase()) ? leftover : "";
  const label = format
    ? `${format.label}${format.number ? ` ${String(format.number).padStart(2, "0")}` : ""}`
    : (leftover || base.title);

  // Where a cut ends up follows from what it is: long form goes to YouTube,
  // vertical cuts go to all three short-form feeds. A platform written into
  // the name still wins, for the odd one-off.
  let platforms = platform ? [platform] : [];
  if (!platforms.length && format) {
    if (format.rank === 0) platforms = ["YouTube"];
    else if (["Short", "Reel"].includes(format.label)) platforms = ["Reels", "Shorts", "TikTok"];
  }

  return { ...base, format, platform, platforms, label, extra, vsl: false, rough: false, rank: format?.rank ?? 6, number: format?.number ?? 0 };
}

// What's new since you last looked. Kept in this browser: the studio and the
// client each get their own sense of "new", with nothing to store server-side.
export function lastSeen(key) {
  try { return localStorage.getItem(`rr-seen:${key.toLowerCase()}`) ?? ""; } catch { return ""; }
}

export function markSeen(key) {
  try { localStorage.setItem(`rr-seen:${key.toLowerCase()}`, new Date().toISOString()); } catch {}
}

// Vertical cuts are shot 9:16. Knowing that from the name means the grid is
// laid out correctly before a single thumbnail has loaded. Every card is the
// same height, so the width is what tells a short from a long form.
export function guessRatio(cut) {
  const vertical = cut.format && ["Short", "Reel"].includes(cut.format.label);
  return vertical ? 9 / 16 : 16 / 9;
}

// Projects run newest job number first: NIL-11 above NIL-09.
export function byJobNumber(a, b) {
  const number = (name) => {
    const code = parseTitle(name).code;
    return code ? Number(code.split("-").pop()) : -1;
  };
  return number(b.name) - number(a.name) || b.modified.localeCompare(a.modified);
}

// A project's stage, read from the latest version of each cut in it. Notes
// open anywhere wins; then "every cut approved"; anything else is out for review.
export function projectStage(latestIds, { comments, approvals }) {
  if (!latestIds.length) return "empty";
  // An approved cut is settled, whatever notes were left on it - the same rule
  // its own card follows, so the project badge and the cards always agree.
  const approved = new Set(approvals.map((a) => a.file_id));
  const live = new Set(latestIds.filter((id) => !approved.has(id)));
  // Only the client's open notes make it the studio's turn; the studio's own briefing notes don't.
  if (comments.some((c) => live.has(c.file_id) && !c.parent_id && !c.done && !c.author_is_admin)) return "notes";
  return live.size === 0 ? "approved" : "review";
}

// The job code carries the stage: orange with a dot while it's out for review,
// blue with "Notes" while there's work to do, muted green with a tick once done.
export function stageBadge(code, stage, { mini = false } = {}) {
  if (!code) return "";
  const size = mini ? " tag--mini" : "";
  if (stage === "approved") return `<span class="tag tag--stage tag--stage-approved${size}" title="Every cut approved">${svg("check")}${esc(code)}</span>`;
  if (stage === "notes") return `<span class="tag tag--stage tag--stage-notes${size}" title="Open notes to work through">${esc(code)}<b>Notes</b></span>`;
  if (stage === "review") return `<span class="tag tag--stage tag--stage-review${size}" title="Out for review"><i></i>${esc(code)}</span>`;
  return `<span class="tag tag--quiet${size}">${esc(code)}</span>`;
}
