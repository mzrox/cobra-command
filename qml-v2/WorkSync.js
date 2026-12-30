// In-place ListModel updates for the Work + Clipboard pages: delegates (and scroll position) survive refreshes —
// only changed fields are written, new rows inserted, gone rows removed. Flat rows only.
.pragma library

function _patch(model, i, row, obj) {
    for (const k in obj) {
        const v = obj[k]
        if (v !== null && typeof v === "object") continue
        if (row[k] !== v) model.setProperty(i, k, v)
    }
}

// mirror `arr` in `model` (same order); `key` = stable identity field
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
        if (j < 0) { model.insert(i, arr[i]); keys.splice(i, 0, k) }
        else {
            if (j !== i) { model.move(j, i, 1); keys.splice(i, 0, keys.splice(j, 1)[0]) }
            _patch(model, i, model.get(i), arr[i])
        }
    }
    while (model.count > arr.length) model.remove(model.count - 1)
}

// update rows already shown + drop gone rows + append new rows, never reorder (used while the pointer is over the list)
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

// positional update: row i takes arr[i]'s values; only the tail grows/shrinks
function fill(model, arr) {
    const n = Math.min(model.count, arr.length)
    for (let i = 0; i < n; i++) _patch(model, i, model.get(i), arr[i])
    for (let i = n; i < arr.length; i++) model.append(arr[i])
    if (model.count > arr.length) model.remove(arr.length, model.count - arr.length)
}
