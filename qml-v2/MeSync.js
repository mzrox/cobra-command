// (copy of qml/ModelSync.js for the v2 Me page — logic only)
// In-place ListModel updates: rows keep their delegates (and the view keeps its
// scroll position) — only changed fields are written, new rows inserted, gone rows removed.
.pragma library

function _patch(model, i, row, obj) {
    for (const k in obj) {
        const v = obj[k]
        if (v !== null && typeof v === "object") continue          // flat rows only
        if (row[k] !== v) model.setProperty(i, k, v)
    }
}

// Make `model` mirror `arr` (same order). `key` names the stable identity field.
function sync(model, arr, key) {
    const want = {}
    for (let i = 0; i < arr.length; i++) want[arr[i][key]] = true
    const keys = []
    for (let i = model.count - 1; i >= 0; i--) {
        const k = model.get(i)[key]
        if (!want[k]) model.remove(i)
        else keys.unshift(k)
    }
    for (let i = 0; i < arr.length; i++) {
        const k = arr[i][key]
        let j = -1
        for (let m = i; m < keys.length; m++) if (keys[m] === k) { j = m; break }
        if (j < 0) {
            model.insert(i, arr[i]); keys.splice(i, 0, k)
        } else {
            if (j !== i) { model.move(j, i, 1); keys.splice(i, 0, keys.splice(j, 1)[0]) }
            _patch(model, i, model.get(i), arr[i])
        }
    }
    while (model.count > arr.length) model.remove(model.count - 1)   // duplicate keys
}

// Update values of rows already shown, drop rows that are gone, append new rows at
// the end — but never reorder. Used while the user is pointing at / scrolling a list.
function patch(model, arr, key) {
    const byKey = {}
    for (let i = 0; i < arr.length; i++) byKey[arr[i][key]] = arr[i]
    const seen = {}
    for (let i = model.count - 1; i >= 0; i--) {
        const row = model.get(i), o = byKey[row[key]]
        if (o === undefined) { model.remove(i); continue }
        seen[row[key]] = true
        _patch(model, i, row, o)
    }
    for (let i = 0; i < arr.length; i++) if (!seen[arr[i][key]]) model.append(arr[i])
}

// Positional update for live-sorted lists: row i takes arr[i]'s values in place.
// Nothing is moved, inserted or removed in the middle, so the view geometry — and the
// user's scroll offset — stays exactly where it was. Only the tail grows or shrinks.
function fill(model, arr) {
    const n = Math.min(model.count, arr.length)
    for (let i = 0; i < n; i++) _patch(model, i, model.get(i), arr[i])
    for (let i = n; i < arr.length; i++) model.append(arr[i])
    if (model.count > arr.length) model.remove(arr.length, model.count - arr.length)
}
