// Planner: in-place ListModel mirroring — rows keep their delegates (hover, inline edits, scroll position survive refreshes).
.pragma library

function _patch(model, i, row, obj) {
    for (const k in obj) {
        const v = obj[k]
        if (v !== null && typeof v === "object") continue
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
    while (model.count > arr.length) model.remove(model.count - 1)
}

function words(s) { const x = s.trim(); return x === "" ? 0 : x.split(/\s+/).length }
function plain(s) { return (s || "").replace(/\*\*|__|`/g, "").replace(/\[[ xX]\]\s*/g, "") }
