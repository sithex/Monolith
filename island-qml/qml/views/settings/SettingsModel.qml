import QtQuick

QtObject {
    id: root

    readonly property var sections: [
        { id: "general", name: "General" },
        { id: "appearance", name: "Appearance" },
        { id: "notch", name: "Notch" },
        { id: "companion", name: "Companion" },
        { id: "notifications", name: "Notifications" },
        { id: "apps", name: "Apps" },
        { id: "terminal", name: "Terminal" },
        { id: "advanced", name: "Advanced" }
    ]

    readonly property var ranges: ({
        hoverDelay: [0, 1200, 10, "ms"],
        toastTtlMs: [1500, 20000, 500, "ms"],
        glassStrength: [0, 100, 1, "%"],
        animationSpeed: [50, 200, 5, "%"],
        pageTransitionSpeed: [10, 200, 5, "%"],
        terminalFontSize: [8, 24, 1, "px"],
        terminalScrollback: [500, 100000, 500, " lines"],
        clipboardHistorySize: [10, 500, 1, " entries"],
        batteryLowPercent: [5, 50, 1, "%"],
        batteryCriticalPercent: [1, 30, 1, "%"],
        equalizerBands: [8, 32, 1, " bands"],
        offsetX: [-400, 400, 1, "px"],
        offsetY: [-200, 200, 1, "px"],
        notchWidth: [110, 320, 2, "px"],
        notchBorderOpacity: [0, 100, 1, "%"],
        notchBorderWidth: [0, 4, 0.1, "px"],
        shelfMaxItems: [1, 50, 1, ""]
    })

    readonly property var cards: [
        {
            id: "behavior", title: "Behavior", tab: "general", reset: true, resetsAppearance: false,
            rows: [
                { id: "swipeNavigation", label: "Swipe between views", hint: "Horizontal drag or two-finger swipe changes app", keys: ["swipeNavigation"] },
                { id: "stealth", label: "Auto-hide when idle", hint: "Dims the closed notch to 15% while idle; hover or focus restores it", keys: ["stealth"] },
                { id: "hoverDelay", label: "Hover delay", hint: "Preview delay in milliseconds; 0 disables hover preview", keys: ["hoverDelay"] }
            ]
        },
        {
            id: "startup", title: "Startup", tab: "general", reset: true, resetsAppearance: false,
            rows: [
                { id: "autostart", label: "Start at login", synonyms: "startup login boot", keys: ["autostart"] },
                { id: "showInTaskbar", label: "Show in taskbar", hint: "Window/taskbar preference", keys: ["showInTaskbar"] }
            ]
        },
        {
            id: "clock", title: "Clock", tab: "general", reset: true, resetsAppearance: false,
            rows: [
                { id: "showDate", label: "Show date under time", keys: ["showDate"] },
                { id: "hourFormat", label: "Time format", synonyms: "time 24h 12h am pm clock", keys: ["hourFormat"] }
            ]
        },
        {
            id: "shortcuts", title: "Shortcuts", tab: "general", reset: true, resetsAppearance: false,
            rows: [
                { id: "openShortcut", label: "Open shortcut", hint: "KDE global shortcut that opens the island; not set = none", keys: ["openShortcut"] },
                { id: "paletteShortcut", label: "Command palette shortcut", hint: "KDE global shortcut that opens the command palette; not set = none", keys: ["paletteShortcut"] }
            ]
        },
        {
            id: "scheme", title: "Colour scheme", tab: "appearance", reset: true, resetsAppearance: true,
            rows: [
                { id: "scheme", label: "Colour scheme", hint: "Hermes skin, presets, album artwork or custom colours", keys: ["customAccent", "customBackground", "customText"] },
                { id: "hermesThemeSync", label: "Use for Hermes too", hint: "Applies this scheme as your Hermes skin; off restores your previous skin", keys: ["hermesThemeSync"] },
                { id: "overrides", label: "Colour overrides", hint: "Accent and background come from the scheme unless overridden", keys: ["accent", "background", "borderColor"] }
            ]
        },
        {
            id: "surface", title: "Surface", tab: "appearance", reset: true, resetsAppearance: false,
            rows: [
                { id: "translucent", label: "Translucent background", hint: "Frosted glass over the desktop (KWin blur)", synonyms: "blur glass transparency frosted", keys: ["translucent"] },
                { id: "glassStrength", label: "Glass strength", hint: "How much of the desktop shows through", synonyms: "blur glass transparency opacity", keys: ["glassStrength"] },
                { id: "borderEnabled", label: "Island outline", keys: ["borderEnabled"] }
            ]
        },
        {
            id: "motion", title: "Motion", tab: "appearance", reset: true, resetsAppearance: false,
            rows: [
                { id: "reduceMotion", label: "Reduce motion", hint: "Short fades instead of springs and morphs (also follows the system setting)", keys: ["reduceMotion"] },
                { id: "animationSpeed", label: "Animation speed", hint: "Faster or slower island animations", keys: ["animationSpeed"] },
                { id: "pageTransition", label: "Page transition", hint: "How pages appear when you press a side button", keys: ["pageTransition"] },
                { id: "pageTransitionSpeed", label: "Page transition speed", hint: "Faster or slower page transitions and colour-scheme wipe", keys: ["pageTransitionSpeed"] }
            ]
        },
        {
            id: "text", title: "UI font", tab: "appearance", reset: true, resetsAppearance: false,
            rows: [
                { id: "uiFont", label: "UI font", synonyms: "system openrunde typeface", keys: ["uiFont"] }
            ]
        },
        {
            id: "layoutEditor", title: "Island layout", tab: "appearance", reset: false, resetsAppearance: false,
            rows: [
                { id: "sideButtons", label: "Side buttons", hint: "Buttons around the open island", keys: [] },
                { id: "islandSize", label: "Island size", hint: "Width and maximum height", keys: [] }
            ]
        },
        {
            id: "notch", title: "Notch", tab: "notch", reset: true, resetsAppearance: false,
            rows: [
                { id: "everyMonitor", label: "Show notch on every monitor", hint: "Adds notches to existing top panels, without creating panels", keys: ["showNotchOnEveryMonitor"] },
                { id: "notchMonitors", label: "Notch monitors", hint: "Choose displays with existing top panels; empty selection means all", keys: ["notchMonitors"] },
                { id: "waitingPulse", label: "Pulse while waiting", hint: "The notch breathes while Hermes waits for you", keys: ["notchWaitingPulse"] },
                { id: "hoverPeek", label: "Hover peek", hint: "Hovering the notch previews the island", keys: ["notchHoverPeek"] },
                { id: "copyProgress", label: "File-copy progress", hint: "Shows KDE copy and move progress in the notch and on the Downloads page", synonyms: "transfer copy move dolphin files percent kio jobs", keys: ["notchCopyProgress"] },
                { id: "shelfEnabled", label: "Drop shelf", hint: "Drag files onto the notch to park them on the Shelf page (paths only)", synonyms: "drag drop park files tray stash", keys: ["shelfEnabled"] },
                { id: "shelfMaxItems", label: "Shelf size", hint: "Most files kept on the shelf; the oldest go first", synonyms: "drop shelf limit items", keys: ["shelfMaxItems"] },
                { id: "shelfRemoveAfterDrag", label: "Remove after dragging out", hint: "A file dragged from the shelf into another app leaves the shelf", synonyms: "drop shelf drag out", keys: ["shelfRemoveAfterDrag"] },
                { id: "notchColor", label: "Notch colour", keys: ["panelClockColor"] },
                { id: "notchWidth", label: "Notch width", keys: ["notchWidth"] },
                { id: "notchBorder", label: "Notch border", keys: ["notchBorderEnabled"] },
                { id: "notchBorderColor", label: "Notch border colour", keys: ["notchBorderColor"] },
                { id: "notchBorderOpacity", label: "Border opacity", keys: ["notchBorderOpacity"] },
                { id: "notchBorderWidth", label: "Border thickness", keys: ["notchBorderWidth"] }
            ]
        },
        {
            id: "companion", title: "Companion", tab: "companion", reset: true, resetsAppearance: false,
            rows: [
                { id: "companion", label: "Companion", hint: "A small face in the notch whose eyes follow your pointer", keys: ["companionEnabled"] },
                { id: "companionCharacter", label: "Companion character", synonyms: "face pet mascot character", keys: ["companionCharacter"] },
                { id: "companionReactive", label: "Reactive companion", hint: "The companion reacts to Hermes working, waiting and finishing", keys: ["companionReactive"] },
                { id: "companionMonitor", label: "Companion monitor", hint: "Which notch shows the companion", keys: ["companionMonitor"] }
            ]
        },
        {
            id: "notifications", title: "Notifications", tab: "notifications", reset: true, resetsAppearance: false,
            rows: [
                { id: "notificationsEnabled", label: "Hermes notifications", hint: "Agent and system alerts on the island", keys: ["notificationsEnabled"] },
                { id: "systemNotificationMirror", label: "Mirror desktop notifications", hint: "Show other apps' notifications too", keys: ["systemNotificationMirror"] },
                { id: "silenceKdePopups", label: "Silence KDE popups", hint: "Monolith shows them; KDE keeps history", keys: ["silenceKdePopups"] },
                { id: "approvalsInNotch", label: "Approvals in the notch", hint: "Approve or deny Hermes requests from the notch hover", keys: ["approvalsInNotch"] },
                { id: "redactBodies", label: "Hide message text", hint: "Only titles are kept", keys: ["redactBodies"] },
                { id: "deniedApps", label: "Blocked apps", hint: "Apps that never notify", keys: ["notificationDeniedApps"] },
                { id: "appRules", label: "Per-app rules", hint: "Popup, sound and urgency for each app", keys: ["notificationAppRules"] },
                { id: "mutedApps", label: "Muted apps", hint: "History only, no popups or sound · Unmute", keys: [] }
            ]
        },
        {
            id: "gameMode", title: "Focus", tab: "notifications", reset: true, resetsAppearance: false,
            rows: [
                { id: "dnd", label: "Do Not Disturb", hint: "Keep arrivals quietly, no toast", synonyms: "mute quiet silence dnd focus", keys: ["dnd"] },
                { id: "gameModeAuto", label: "Game mode automatically", hint: "Automatically quiets the island while a fullscreen window has focus", keys: ["gameModeAuto"] },
                { id: "gameMode", label: "Game mode now", hint: "Manual override: quiet the island now, until you turn this switch off", keys: ["gameMode"] },
                { id: "gameModeDnd", label: "Do Not Disturb while gaming", hint: "Notifications wait quietly in history during game mode", keys: ["gameModeDnd"] },
                { id: "gameModeFreezeCompanion", label: "Freeze the companion", hint: "The notch companion stops animating during game mode", keys: ["gameModeFreezeCompanion"] },
                { id: "gameModePausePollers", label: "Pause background updates", hint: "Weather, calendar, stats and update checks wait until game mode ends", keys: ["gameModePausePollers"] },
                { id: "fullscreenEdgeOpen", label: "Open from the top edge in fullscreen", hint: "Push the mouse against the top of the screen to open the island over a fullscreen game", keys: ["fullscreenEdgeOpen"] }
            ]
        },
        {
            id: "sounds", title: "Sounds", tab: "notifications", reset: true, resetsAppearance: false,
            rows: [
                { id: "notificationSound", label: "Notification sound", hint: "Play a sound for new notifications (per-app rules can mute)", keys: ["notificationSound"] },
                { id: "notificationSoundId", label: "Notification sound choice", hint: "Which sound plays; per-app rules can pick their own", keys: ["notificationSoundId"] },
                { id: "clickSounds", label: "Click sounds", keys: ["clickSounds"] }
            ]
        },
        {
            id: "popups", title: "Popups", tab: "notifications", reset: true, resetsAppearance: false,
            rows: [
                { id: "toastTtlMs", label: "Popup duration", hint: "How long notification popups stay visible", synonyms: "toast timeout duration", keys: ["toastTtlMs"] }
            ]
        },
        {
            id: "apps", title: "Apps", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "hardwareMonitor", label: "Hardware monitor", keys: ["hardwareMonitor"] },
                { id: "arrangeApps", label: "Arrange or hide apps", hint: "Hold any app in Apps, then drag it", keys: ["moduleRegistry"], resetKeys: [] }
            ]
        },
        {
            id: "clipboard", title: "Clipboard", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "clipboardHistory", label: "Clipboard history", hint: "Opt in to collecting copied text and images", keys: ["clipboardHistory"] },
                { id: "clipboardHistorySize", label: "Clipboard history size", hint: "Maximum entries kept", keys: ["clipboardHistorySize"] },
                { id: "clipboardPersist", label: "Keep pinned clips after restart", hint: "Only pinned items are saved to disk", keys: ["clipboardPersist"] },
                { id: "clipboardDenyPatterns", label: "Clipboard exclusion patterns", hint: "One Rust regular expression per line; matching clips are not collected", synonyms: "regex privacy passwords deny", keys: ["clipboardDenyPatterns"] }
            ]
        },
        {
            id: "weather", title: "Weather", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "weatherEnabled", label: "Weather", hint: "Enable weather updates for the selected location", keys: ["weatherEnabled"] },
                { id: "weatherLocation", label: "Weather location", hint: "Choose a city; clear to remove the saved location", keys: ["weatherLocation"] },
                { id: "weatherUnit", label: "Temperature unit", synonyms: "fahrenheit celsius", keys: ["weatherUnit"] }
            ]
        },
        {
            id: "calendar", title: "Calendar", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "calendarConnection", label: "Calendar subscription", hint: "Optional read-only iCal (ICS) link from Google, Outlook or iCloud", synonyms: "calendar google outlook icloud ics subscription connect account sync", keys: [] },
                { id: "calendarSetupSkipped", label: "Hide setup prompt in Calendar", hint: "Skip the connection banner on the Calendar page; you can still connect here", synonyms: "calendar skip prompt setup banner hide", keys: ["calendarSetupSkipped"] }
            ]
        },
        {
            id: "battery", title: "Battery", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "batteryAlerts", label: "Battery alerts", keys: ["batteryAlerts"] },
                { id: "batteryLowPercent", label: "Low battery threshold", keys: ["batteryLowPercent"] },
                { id: "batteryCriticalPercent", label: "Critical battery threshold", keys: ["batteryCriticalPercent"] }
            ]
        },
        {
            id: "music", title: "Music", tab: "apps", reset: true, resetsAppearance: false,
            rows: [
                { id: "lyricsEnabled", label: "Synced lyrics", hint: "Opt in to LRCLIB lookups that send track title, artist, album and duration", keys: ["lyricsEnabled"] },
                { id: "equalizerEnabled", label: "Live equalizer", hint: "Opt in to capturing the playing output stream, never the microphone", keys: ["equalizerEnabled"] },
                { id: "equalizerBands", label: "Equalizer bands", hint: "Whole bands, from 8 to 32", keys: ["equalizerBands"] }
            ]
        },
        {
            id: "terminal", title: "Terminal", tab: "terminal", reset: true, resetsAppearance: false,
            rows: [
                { id: "terminalCommand", label: "Hermes launch command", hint: "Command the terminal runs (hermes --cli, --tui)", synonyms: "xterm console shell executable launch", keys: ["terminalCommand"], resetKeys: [] },
                { id: "terminalFontFamily", label: "Terminal font", hint: "Installed fonts; Default = DejaVu Sans Mono", keys: ["terminalFontFamily"] },
                { id: "terminalFontSize", label: "Terminal font size", keys: ["terminalFontSize"] },
                { id: "terminalScrollback", label: "Terminal scrollback", hint: "Lines kept above the screen", keys: ["terminalScrollback"] },
                { id: "terminalCursorStyle", label: "Terminal cursor", synonyms: "block bar underline caret", keys: ["terminalCursorStyle"] },
                { id: "terminalCursorBlink", label: "Blinking cursor", keys: ["terminalCursorBlink"] }
            ]
        },
        {
            id: "display", title: "Display", tab: "advanced", reset: true, resetsAppearance: false,
            rows: [
                { id: "displayId", label: "Island display", hint: "Blank follows the default display; saved output names are retained", keys: ["displayId"] }
            ]
        },
        {
            id: "position", title: "Position", tab: "advanced", reset: true, resetsAppearance: false,
            rows: [
                { id: "offsetX", label: "Horizontal offset", keys: ["offsetX"] },
                { id: "offsetY", label: "Vertical offset", keys: ["offsetY"] }
            ]
        },
        {
            id: "backup", title: "Backup", tab: "advanced", reset: false, resetsAppearance: false,
            rows: [
                { id: "exportSettings", label: "Export settings", hint: "Copies your settings as JSON to the clipboard", keys: [] },
                { id: "importSettings", label: "Import settings", hint: "Paste exported JSON; applied all at once or not at all", keys: [] }
            ]
        }
    ]

    readonly property var groups: [
        { id: "shelf", label: "Drop shelf", parents: ["shelfEnabled"], children: ["shelfMaxItems", "shelfRemoveAfterDrag"] },
        { id: "notchBorder", label: "Notch border", parents: ["notchBorder"], children: ["notchBorderColor", "notchBorderOpacity", "notchBorderWidth"] },
        { id: "gameMode", label: "Game mode", parents: ["gameModeAuto", "gameMode"], children: ["gameModeDnd", "gameModeFreezeCompanion", "gameModePausePollers"] },
        { id: "clipboard", label: "Clipboard history", parents: ["clipboardHistory"], children: ["clipboardHistorySize", "clipboardPersist", "clipboardDenyPatterns"] },
        { id: "battery", label: "Battery alerts", parents: ["batteryAlerts"], children: ["batteryLowPercent", "batteryCriticalPercent"] }
    ]

    function normalizeText(text) {
        return String(text || "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").trim();
    }

    function sectionName(tabId) {
        for (let i = 0; i < sections.length; ++i) {
            if (sections[i].id === tabId) return sections[i].name;
        }
        return "General";
    }

    function titleRepeats(card) {
        return normalizeText(card.title) === normalizeText(sectionName(card.tab));
    }

    function settingLocation(rowId) {
        for (let i = 0; i < cards.length; ++i) {
            let card = cards[i];
            for (let j = 0; j < card.rows.length; ++j) {
                if (card.rows[j].id === rowId) {
                    return { card: card, row: card.rows[j] };
                }
            }
        }
        return null;
    }

    function cardResetKeys(card) {
        let seen = {};
        let out = [];
        for (let i = 0; i < card.rows.length; ++i) {
            let r = card.rows[i];
            let ks = r.resetKeys !== undefined ? r.resetKeys : r.keys;
            for (let j = 0; j < ks.length; ++j) {
                let k = ks[j];
                if (!seen[k]) {
                    seen[k] = true;
                    out.push(k);
                }
            }
        }
        return out;
    }

    function sectionKeys(tabId) {
        let seen = {};
        let out = [];
        for (let i = 0; i < cards.length; ++i) {
            let c = cards[i];
            if (c.tab !== tabId || c.reset === false) continue;
            let ks = cardResetKeys(c);
            for (let j = 0; j < ks.length; ++j) {
                if (!seen[ks[j]]) {
                    seen[ks[j]] = true;
                    out.push(ks[j]);
                }
            }
        }
        return out;
    }

    function sectionResetPatch(tabId, defaults) {
        let patch = {};
        let ks = sectionKeys(tabId);
        for (let i = 0; i < ks.length; ++i) {
            let k = ks[i];
            if (defaults && defaults[k] !== undefined) {
                patch[k] = defaults[k];
            }
        }
        return patch;
    }

    function sectionResetsAppearance(tabId) {
        for (let i = 0; i < cards.length; ++i) {
            let c = cards[i];
            if (c.tab === tabId && c.reset !== false && c.resetsAppearance === true) {
                return true;
            }
        }
        return false;
    }

    function groupEnabled(groupId, settings) {
        let s = settings || {};
        if (groupId === "shelf") return s.shelfEnabled !== false;
        if (groupId === "notchBorder") return s.notchBorderEnabled !== false;
        if (groupId === "gameMode") return s.gameModeAuto === true || s.gameMode === true;
        if (groupId === "clipboard") return s.clipboardHistory === true;
        if (groupId === "battery") return s.batteryAlerts === true;
        return true;
    }

    function cardSegments(card) {
        let out = [];
        for (let i = 0; i < card.rows.length; ++i) {
            let row = card.rows[i];
            let foundGroup = null;
            for (let g = 0; g < groups.length; ++g) {
                let grp = groups[g];
                if (grp.parents.indexOf(row.id) >= 0 || grp.children.indexOf(row.id) >= 0) {
                    foundGroup = grp;
                    break;
                }
            }
            if (!foundGroup) {
                out.push({ isGroup: false, row: row });
            } else if (row.id === foundGroup.parents[0]) {
                let parents = [];
                let children = [];
                for (let r = 0; r < card.rows.length; ++r) {
                    let cr = card.rows[r];
                    if (foundGroup.parents.indexOf(cr.id) >= 0) parents.push(cr);
                    else if (foundGroup.children.indexOf(cr.id) >= 0) children.push(cr);
                }
                out.push({ isGroup: true, group: foundGroup, parents: parents, children: children });
            }
        }
        return out;
    }

    function searchRows(query) {
        let normQ = normalizeText(query);
        if (!normQ) return [];
        let words = normQ.split(/\s+/).filter(function(w) { return w.length > 0; });
        if (!words.length) return [];
        let out = [];
        for (let i = 0; i < cards.length; ++i) {
            let card = cards[i];
            let matched = [];
            for (let j = 0; j < card.rows.length; ++j) {
                let row = card.rows[j];
                let hay = normalizeText(
                    row.label + " " +
                    (row.hint || "") + " " +
                    (row.synonyms || "") + " " +
                    card.title + " " +
                    sectionName(card.tab) + " " +
                    (row.keys || []).join(" ")
                );
                let ok = true;
                for (let w = 0; w < words.length; ++w) {
                    if (hay.indexOf(words[w]) < 0) {
                        ok = false;
                        break;
                    }
                }
                if (ok) matched.push(row);
            }
            if (matched.length > 0) out.push({ card: card, rows: matched });
        }
        return out;
    }

    function isShortcutKey(key) {
        let named = ["esc", "escape", "tab", "backspace", "return", "enter", "ins", "insert",
                     "del", "delete", "pause", "print", "home", "end", "left", "up", "right",
                     "down", "pgup", "pageup", "pgdown", "pagedown", "space", "menu"];
        let lk = String(key || "").toLowerCase();
        if (named.indexOf(lk) >= 0) return true;
        if (/^f([1-9]|[12]\d|3[0-5])$/i.test(key)) return true;
        return /^[\x21-\x7e]$/.test(key);
    }

    function shortcutError(value) {
        let text = String(value || "").trim();
        if (!text) return "";
        if (text.length > 64) return "At most 64 characters";
        if (/[\x00-\x1f\x7f,]/.test(text) || !/^[\x20-\x7e]*$/.test(text)) {
            return "No commas, control or non-ASCII characters";
        }
        let parts = text.slice(-2) === "++"
            ? text.slice(0, -2).split("+").concat(["+"])
            : text.split("+");
        for (let i = 0; i < parts.length; ++i) {
            if (parts[i].trim() === "") return "Use Modifier+Key, e.g. Meta+` or Ctrl+Alt+Space";
        }
        let modsAllow = ["meta", "super", "win", "ctrl", "control", "alt", "shift"];
        let key = parts[parts.length - 1].trim();
        let mods = [];
        let seen = {};
        for (let m = 0; m < parts.length - 1; ++m) {
            let lm = parts[m].trim().toLowerCase();
            if (modsAllow.indexOf(lm) < 0) {
                return "Unknown modifier \"" + lm + "\" (use Meta, Ctrl, Alt or Shift)";
            }
            let normMod = (lm === "super" || lm === "win") ? "meta" : (lm === "control" ? "ctrl" : lm);
            if (seen[normMod]) return "A modifier is repeated";
            seen[normMod] = true;
            mods.push(lm);
        }
        if (modsAllow.indexOf(key.toLowerCase()) >= 0) return "End with a key, not a modifier";
        if (!isShortcutKey(key)) return "Unknown key \"" + key + "\"";
        if (!mods.length && key.length === 1) return "Add a modifier, e.g. Meta+" + key;
        return "";
    }

    function fontFamilyError(value) {
        let v = String(value || "");
        if (v.length > 128) return "At most 128 characters";
        if (/["';{}<>\\\x00-\x1f\x7f]/.test(v)) return "Quotes and ; { } < > \\ are not allowed";
        return "";
    }

    function toggleMonitor(current, outputs, name, checked) {
        let cur = Array.isArray(current) ? current : [];
        let outs = Array.isArray(outputs) ? outputs : [];
        let base = cur.length > 0 ? cur.slice() : outs.slice();
        let idx = base.indexOf(name);
        if (checked && idx < 0) base.push(name);
        if (!checked && idx >= 0) base.splice(idx, 1);
        if (outs.length > 0 && base.length === outs.length) {
            let allPresent = true;
            for (let i = 0; i < outs.length; ++i) {
                if (base.indexOf(outs[i]) < 0) { allPresent = false; break; }
            }
            if (allPresent) return [];
        }
        return base;
    }

    function monitorChoices(current, outputs) {
        let cur = Array.isArray(current) ? current : [];
        let outs = Array.isArray(outputs) ? outputs : [];
        let names = outs.slice();
        for (let i = 0; i < cur.length; ++i) {
            if (outs.indexOf(cur[i]) < 0) names.push(cur[i]);
        }
        let out = [];
        for (let j = 0; j < names.length; ++j) {
            let n = names[j];
            out.push({
                name: n,
                checked: cur.length === 0 || cur.indexOf(n) >= 0,
                connected: outs.indexOf(n) >= 0
            });
        }
        return out;
    }

    function exportSettingsJson(settings, appearance) {
        let copy = {};
        let keys = Object.keys(settings || {});
        for (let i = 0; i < keys.length; ++i) {
            let k = keys[i];
            if (k !== "moduleRegistry") copy[k] = settings[k];
        }
        return JSON.stringify({
            format: "monolith-settings",
            version: 1,
            appearance: appearance,
            settings: copy
        }, null, 2);
    }

    function parseImportJson(text, appearanceIds) {
        let value;
        try {
            value = JSON.parse(text);
        } catch (e) {
            throw new Error("Not valid JSON");
        }
        if (typeof value !== "object" || value === null || Array.isArray(value)) {
            throw new Error("Expected a JSON object");
        }
        let wrapped = value.format === "monolith-settings" || value.settings !== undefined;
        let raw = wrapped ? value.settings : value;
        if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
            throw new Error('"settings" must be an object');
        }
        let patch = {};
        let rawKeys = Object.keys(raw);
        for (let i = 0; i < rawKeys.length; ++i) {
            let k = rawKeys[i];
            if (k !== "moduleRegistry") patch[k] = raw[k];
        }
        if (Object.keys(patch).length === 0) throw new Error("No settings to import");
        let scheme = null;
        if (wrapped && value.appearance !== undefined) {
            if (typeof value.appearance !== "string" || appearanceIds.indexOf(value.appearance) < 0) {
                throw new Error("Unknown colour scheme " + JSON.stringify(value.appearance));
            }
            scheme = value.appearance;
        }
        return { patch: patch, appearance: scheme };
    }
}
