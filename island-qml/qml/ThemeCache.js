.pragma library

var _glyphs = {};
var _schemesJson = null;
var _schemes = [];
var _viewLabelsJson = null;
var _viewLabels = ({});

function glyphPaths(name, active, themeObj) {
    var n = name || "spark";
    var key = (active ? "1:" : "0:") + n;
    var cached = _glyphs[key];
    if (cached !== undefined) {
        return cached;
    }
    var raw = themeObj ? themeObj.glyph_paths_json(n, !!active) : "[]";
    var parsed = [];
    try {
        parsed = JSON.parse(raw || "[]");
    } catch (e) {
        parsed = [];
    }
    _glyphs[key] = parsed;
    return parsed;
}

function schemes(themeObj) {
    var raw = themeObj ? (themeObj.schemes_json || "[]") : "[]";
    if (raw === _schemesJson) {
        return _schemes;
    }
    _schemesJson = raw;
    try {
        var parsed = JSON.parse(raw);
        _schemes = Array.isArray(parsed) ? parsed : [];
    } catch (e) {
        _schemes = [];
    }
    return _schemes;
}

function viewLabels(shellObj) {
    var raw = shellObj ? (shellObj.view_labels_json || "{}") : "{}";
    if (raw === _viewLabelsJson) {
        return _viewLabels;
    }
    _viewLabelsJson = raw;
    try {
        var parsed = JSON.parse(raw);
        _viewLabels = parsed && typeof parsed === "object" ? parsed : ({});
    } catch (e) {
        _viewLabels = ({});
    }
    return _viewLabels;
}
