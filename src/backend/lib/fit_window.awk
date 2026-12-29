function number(v) { return v ~ /^-?[0-9]+(\.[0-9]+)?$/ }
function px(v, s) { v *= s; return v < 0 ? -int(-v + 0.5) : int(v + 0.5) }

function read_insets(file,    line, section, active, key, i, v, count, data) {
    section = "[software\\\\wine\\\\mac driver\\\\nativefullscreennotchinsets]"
    while ((getline line < file) > 0) {
        if (line ~ /^\[/ && active) break
        if (!active && line !~ /^\[/) continue
        sub(/\r$/, "", line)
        line = tolower(line)
        if (line ~ /^\[/) active = (line == section || index(line, section " ") == 1)
        if (!active || line !~ /^"inset[^"]+"=dword:[0-9a-f]+$/) continue
        key = substr(line, 2, index(line, "\"=") - 2)
        sub(/^.*:0*/, "", line)
        v = 0
        for (i = 1; i <= length(line); i++)
            v = v * 16 + index("0123456789abcdef", substr(line, i, 1)) - 1
        data[key] = v
    }
    close(file)
    count = data["insetcount"]
    for (i = 0; i < count && i < 16; i++)
        inset[data["insetw" i], data["inseth" i]] = data["insettophalf" i] / 2
}

function trim_top(w, h, safe, visible,    top) {
    if (kind != "dx9" || !native || safe <= 0) return 0
    if (registry != "") {
        read_insets(registry)
        registry = ""
    }
    top = inset[px(w, 1), px(h, 1)]
    if (top < safe - 0.5 || top > safe + 8)
        top = (visible >= safe && visible <= safe + 8) ? visible : safe
    return top > 0 && top < h ? top : 0
}

function add_screen(entry,    f, fields, j, backing, cut) {
    fields = split(entry, f, ",")
    if (fields != 8 && fields != 10 && fields != 11) return
    for (j = 1; j <= fields; j++) if (!number(f[j])) return
    backing = fields == 11 ? f[11] + 0 : 2
    if (backing <= 0 || f[3] <= 0 || f[4] <= 0 || f[7] <= 0 || f[8] <= 0) return
    n++
    scale[n] = retina ? backing : 1
    opposite[n] = retina ? 1 : backing
    x[n] = f[1] + 0; y[n] = f[2] + 0; w[n] = f[3] + 0; h[n] = f[4] + 0
    low[n] = h[n]
    if (f[9] > 0) {
        low[n] -= f[9] + 8
        if (w[n] * 0.625 < low[n]) low[n] = w[n] * 0.625
    }
    cut = trim_top(w[n], h[n], f[9], f[10])
    if (n == 1) main_cut = cut
    left[n] = kind == "dx12" ? f[5] : x[n]
    top[n] = kind == "dx12" ? f[6] : y[n] - main_cut + cut
    width[n] = kind == "dx12" ? f[7] : w[n]
    height[n] = kind == "dx12" ? f[8] : h[n] - cut
}

function matches(a, b, c, d, s) {
    return old["windowx"] == px(a, s) && old["windowy"] == px(b, s) &&
           old["width"] == px(c, s) && old["height"] == px(d, s)
}

function pick_screen(    i, pass, s, cx, cy) {
    if (!("windowx" in old && "windowy" in old && "width" in old && "height" in old)) return 1
    cx = old["windowx"] + old["width"] / 2
    cy = old["windowy"] + old["height"] / 2
    for (pass = 0; pass <= 1; pass++)
        for (i = 1; i <= n; i++) {
            s = pass ? opposite[i] : scale[i]
            if (matches(left[i], top[i], width[i], height[i], s) ||
                matches(x[i], y[i], w[i], h[i], s)) return i
        }
    for (pass = 0; pass <= 1; pass++)
        for (i = 1; i <= n; i++) {
            s = pass ? opposite[i] : scale[i]
            if (cx >= px(x[i], s) && cx < px(x[i] + w[i], s) &&
                cy >= px(y[i] - main_cut, s) && cy < px(y[i] - main_cut + h[i], s)) return i
        }
    return 1
}

function custom(rw, rh,    i, pass, s) {
    if (rw <= 0 || rh <= 0 || rw > target["width"] || rh > target["height"]) return 0
    if (rw == last[1] && rh >= last[2] && rh <= last[3]) return 0
    for (i = 1; i <= n; i++)
        for (pass = 0; pass <= 1; pass++) {
            s = pass ? opposite[i] : scale[i]
            if (rw == px(w[i], s) && rh >= px(low[i], s) && rh <= px(h[i], s)) return 0
            if (kind == "dx12" && rw == px(width[i], s) && rh == px(height[i], s)) return 0
        }
    return 1
}

BEGIN {
    registry = ENVIRON["FIT_REG"]
    saved = ENVIRON["FIT_STATE"]
    if (saved ~ /^[0-9]+ [0-9]+ [0-9]+$/) split(saved, last, " ")
    count = split(ENVIRON["FIT_SCREENS"], screens, /[[:space:]]+/)
    for (i = 1; i <= count; i++) add_screen(screens[i])
    split("WindowX WindowY Width Height", required, " ")
}

{
    lines[NR] = $0
    sub(/\r$/, "")
    if (/^[ \t]*\[/) {
        renderer = tolower($0) ~ /^[ \t]*\[renderer\][ \t]*$/
        if (renderer) eol = lines[NR] ~ /\r$/ ? "\r\n" : "\n"
    }
    if (!renderer) next
    end_section = NR
    if (!index($0, "=")) next
    key = tolower($0)
    sub(/^[ \t]+/, "", key)
    sub(/[ \t]*=.*/, "", key)
    sub(/^[^=]*=[ \t]*/, "")
    sub(/[ \t]+$/, "")
    if (key == "fullscreen") fs = tolower($0)
    if (key == "d3dfullscreen") exclusive = tolower($0)
    if (key !~ /^(windowx|windowy|width|height|nativewidth|nativeheight|dx12_renderwidth|dx12_renderheight)$/) next
    at[NR] = key
    seen[key] = 1
    value[NR] = $0
    if (number($0)) old[key] = $0 + 0
    else delete old[key]
}

END {
    if (!n || !end_section || (kind == "dx9" && (fs != "true" || exclusive != "false"))) exit
    p = pick_screen()
    s = scale[p]
    target["windowx"] = px(left[p], s)
    target["windowy"] = px(top[p], s)
    target["width"] = px(width[p], s)
    target["height"] = px(height[p], s)
    target["nativewidth"] = px(w[p], s)
    target["nativeheight"] = px(h[p], s)
    if (kind == "dx9") {
        if (custom(old["width"], old["height"])) exit
        lo = px(low[p], s); hi = target["nativeheight"]
    } else {
        rw = old["dx12_renderwidth"]; rh = old["dx12_renderheight"]
        if ((rw == old["width"] && rh == old["height"]) || !custom(rw, rh)) {
            target["dx12_renderwidth"] = target["width"]
            target["dx12_renderheight"] = target["height"]
        }
        lo = hi = target["height"]
    }
    print target["width"], lo, hi > ENVIRON["FIT_OUTPUT"]
    for (i = 1; i <= NR; i++) {
        line = lines[i]
        ending = (i == NR && nonl) ? "" : "\n"
        if (i in at && at[i] in target && value[i] != target[at[i]] "") {
            sub(/=.*/, "= ", line)
            line = line target[at[i]] (lines[i] ~ /\r$/ ? "\r" : "")
        }
        printf "%s", line
        if (i == end_section)
            for (j = 1; j <= 4; j++) {
                key = tolower(required[j])
                if (!(key in seen)) {
                    printf "%s%s = %d", (ending == "" ? eol : ending), required[j], target[key]
                    if (ending != "") ending = eol
                }
            }
        printf "%s", ending
    }
}
