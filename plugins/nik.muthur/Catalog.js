.pragma library

// The MU/TH/UR launch matrix. This file is the single source of truth for
// what the launcher lists and how each entry starts. Keep entries grouped by
// category so each channel draws as one arc on the wheel.
//
//   launch: "argv"   -> argv is executed directly (no shell re-tokenising)
//   launch: "panel"  -> `omarchy-shell shell toggle <panel> <payload>`
//
// Curated entries cover the base Omarchy applications and the quick-view
// panels bundled with Dynamic Island. Locally published apps are merged in
// from AppDiscovery.js.

var CATEGORIES = [
  { id: "apps",  index: "01", label: "APPLICATIONS", action: "ENGAGE" },
  { id: "views", index: "02", label: "QUICK VIEW",   action: "SUMMON" }
];

var ITEMS = [
  // ── 01 · Applications ────────────────────────────────────────────────
  {
    id: "terminal", name: "Terminal", code: "TRM", category: "apps",
    description: "Open the Omarchy terminal.",
    keywords: "terminal shell console foot command line",
    launch: "argv", argv: ["omarchy-launch-terminal"],
    source: "Omarchy"
  },
  {
    id: "browser", name: "Browser", code: "WEB", category: "apps",
    description: "Open the default Omarchy web browser.",
    keywords: "browser web internet surf",
    launch: "argv", argv: ["omarchy-launch-browser"],
    source: "Omarchy"
  },
  {
    id: "files", name: "Files", code: "FIL", category: "apps",
    description: "Open the file manager.",
    keywords: "files file manager folders home nautilus",
    launch: "argv", argv: ["omarchy-launch-files"],
    source: "Omarchy"
  },
  {
    id: "editor", name: "Editor", code: "EDT", category: "apps",
    description: "Open the default Omarchy text editor.",
    keywords: "editor text code write edit",
    launch: "argv", argv: ["omarchy-launch-editor"],
    source: "Omarchy"
  },

  // ── 02 · Quick-view panels ───────────────────────────────────────────
  {
    id: "timer", name: "Timer", code: "TMR", category: "views",
    description: "Ember-fuse countdown timer with an audible alert when time is up.",
    keywords: "countdown alarm fuse minutes stopwatch",
    launch: "panel", panel: "nik.timer", payload: "{}",
    source: "~/.config/omarchy/plugins/nik.timer"
  },
  {
    id: "theme-picker", name: "Theme Picker", code: "THM", category: "views",
    description: "Swatch-deck wallpaper picker that recolours the whole desktop.",
    keywords: "wallpaper theme colours colors palette background style",
    launch: "panel", panel: "nik.theme-picker", payload: "{}",
    keybind: "SUPER + P", source: "~/.config/omarchy/plugins/nik.theme-picker"
  },
  {
    id: "updates", name: "Available Updates", code: "UPD", category: "views",
    description: "Read-only preview of pending Arch repository and AUR updates.",
    keywords: "pacman aur upgrade packages system update",
    launch: "panel", panel: "nik.updates", payload: "{}",
    keybind: "SUPER + U", source: "~/.config/omarchy/plugins/nik.updates"
  },
  {
    id: "bar-colors", name: "Bar Colour", code: "BAR", category: "views",
    description: "Pick the bar text colour from the active theme's ANSI palette.",
    keywords: "bar color colour palette ansi theme text",
    launch: "panel", panel: "nik.bar-colors", payload: "{}",
    source: "~/.config/omarchy/plugins/nik.bar-colors"
  }
];

// The catalogue is the curated ITEMS above plus dynamically discovered apps
// (published XDG desktop entries, parsed by AppDiscovery.js). Discovered apps
// are merged into the Applications channel after the curated apps so search
// results keep each channel as one contiguous arc. MuthurPanel bumps its
// catalogRevision after setDynamic() to refresh bindings.
var _searchCache = null;
var DYNAMIC_APPS = [];
var _mergedCache = null;
var _catalogRevision = 0;

function _merge() {
  if (_mergedCache) return _mergedCache;
  var apps = [];
  var rest = [];
  for (var i = 0; i < ITEMS.length; i++) {
    if (ITEMS[i].category === "apps") apps.push(ITEMS[i]);
    else rest.push(ITEMS[i]);
  }
  for (var j = 0; j < DYNAMIC_APPS.length; j++) apps.push(DYNAMIC_APPS[j]);
  _mergedCache = apps.concat(rest);
  return _mergedCache;
}

function all() {
  return _merge();
}

// Called by MuthurPanel when the XDG desktop-entry snapshot changes.
function setDynamic(items) {
  DYNAMIC_APPS = Array.isArray(items) ? items.slice() : [];
  _mergedCache = null;
  _searchCache = null;
  _catalogRevision++;
  return _catalogRevision;
}

function dynamicIds() {
  var out = [];
  for (var i = 0; i < DYNAMIC_APPS.length; i++) out.push(DYNAMIC_APPS[i].id);
  return out;
}

// Ids, codes and names already claimed by the curated catalogue, so
// AppDiscovery.js never duplicates a curated entry or reuses its microcode.
function curatedIndex() {
  var ids = {};
  var codes = {};
  var names = {};
  for (var i = 0; i < ITEMS.length; i++) {
    ids[ITEMS[i].id] = true;
    if (ITEMS[i].code) codes[ITEMS[i].code] = true;
    if (ITEMS[i].name) names[ITEMS[i].name.toLowerCase()] = true;
  }
  return { ids: ids, codes: codes, names: names };
}

function categories() {
  return CATEGORIES;
}

function categoryById(id) {
  for (var i = 0; i < CATEGORIES.length; i++) {
    if (CATEGORIES[i].id === id) return CATEGORIES[i];
  }
  return null;
}

function slotOfId(id) {
  var list = _merge();
  var wanted = String(id || "");
  for (var i = 0; i < list.length; i++) {
    if (list[i].id === wanted) return i;
  }
  return -1;
}

function _buildSearchCache() {
  var list = _merge();
  var cache = [];
  for (var i = 0; i < list.length; i++) {
    var item = list[i];
    var cat = categoryById(item.category);
    var kindWords = item.launch === "panel"
      ? "quick view panel overlay hotkey"
      : "app application desktop";
    cache.push([
      item.name, item.code, cat ? cat.label : "", item.description,
      item.keywords || "", item.keybind || "", kindWords
    ].join(" ").toLowerCase());
  }
  return cache;
}

// Indices into all() that match every whitespace-separated token in the query.
// Empty query returns every entry in wheel order. With a query, direct name
// and microcode matches sort ahead of keybind, keyword and description hits,
// so "pow" lands on UK Power before CPU Monitor's power-profile keyword.
function filter(query) {
  var list = _merge();
  var allSlots = [];
  for (var a = 0; a < list.length; a++) allSlots.push(a);
  var raw = String(query || "").replace(/^\s+|\s+$/g, "").toLowerCase();
  if (!raw) return allSlots;

  if (!_searchCache) _searchCache = _buildSearchCache();
  var tokens = raw.split(/\s+/);
  var ranked = [];
  for (var i = 0; i < list.length; i++) {
    var hay = _searchCache[i];
    var name = list[i].name.toLowerCase();
    var code = list[i].code.toLowerCase();
    var keybind = String(list[i].keybind || "").toLowerCase();
    var ok = true;
    var score = 0;
    for (var t = 0; t < tokens.length; t++) {
      var token = tokens[t];
      if (!token) continue;
      if (hay.indexOf(token) === -1) {
        ok = false;
        break;
      }
      if (name === token || code === token) score += 0;
      else if (name.indexOf(token) === 0) score += 1;
      else if (name.indexOf(token) !== -1) score += 2;
      else if (code.indexOf(token) === 0) score += 3;
      else if (keybind.indexOf(token) !== -1) score += 5;
      else score += 10;
    }
    if (!ok) continue;
    if (name === raw || code === raw) score -= 5;
    ranked.push({ slot: i, score: score, order: i });
  }
  ranked.sort(function(left, right) {
    return left.score !== right.score ? left.score - right.score : left.order - right.order;
  });
  var out = [];
  for (var r = 0; r < ranked.length; r++) out.push(ranked[r].slot);
  return out;
}

function slotsForCategory(catId) {
  var list = _merge();
  var out = [];
  for (var i = 0; i < list.length; i++) {
    if (list[i].category === catId) out.push(i);
  }
  return out;
}

function firstSlotOfCategory(catId) {
  var list = _merge();
  for (var i = 0; i < list.length; i++) {
    if (list[i].category === catId) return i;
  }
  return -1;
}

// One arc per contiguous run of a channel inside the visible slot list. The
// indices are positions in `slots` (what the wheel draws), not catalogue slots.
// Channel views pass one channel's slots, so they get one arc around the full
// dial; a cross-channel search passes its matches in catalogue order, so each
// channel that has hits draws its own arc.
function sectorsFor(slots) {
  var list = _merge();
  var visible = Array.isArray(slots) ? slots : [];
  var out = [];
  var pos = 0;
  while (pos < visible.length) {
    var firstSlot = visible[pos];
    var item = list[firstSlot];
    if (!item) { pos++; continue; }
    var catId = item.category;
    var cat = categoryById(catId);
    var start = pos;
    var end = pos;
    while (end + 1 < visible.length) {
      var nextItem = list[visible[end + 1]];
      if (!nextItem || nextItem.category !== catId) break;
      end++;
    }
    out.push({
      id: catId,
      index: cat ? cat.index : "",
      label: cat ? cat.label : catId,
      action: cat ? cat.action : "ENGAGE",
      start: start,
      end: end,
      count: end - start + 1
    });
    pos = end + 1;
  }
  return out;
}

if (typeof module !== "undefined") {
  module.exports = {
    all: all, setDynamic: setDynamic, dynamicIds: dynamicIds,
    curatedIndex: curatedIndex, categories: categories, categoryById: categoryById,
    slotOfId: slotOfId, filter: filter, slotsForCategory: slotsForCategory,
    firstSlotOfCategory: firstSlotOfCategory, sectorsFor: sectorsFor
  };
}
