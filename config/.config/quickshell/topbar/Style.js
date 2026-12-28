.pragma library

const sans = "Adwaita Sans";
const mono = "JetBrains Mono";
const icons = "Symbols Nerd Font Mono";
const text = "#e9e9ef";
const sub = "#afb0bd";
const dim = "#858796";
const panel = "#1c1d24";
const edge = "#32333e";
const hover = "#2c2d37";
const lavender = "#bfaef1";
const mint = "#9ad9c4";
const amber = "#e3bf8b";
const coral = "#ee9d98";

function numeric(value) {
    return typeof value === "number" && Number.isFinite(value);
}

function percent(value) {
    return numeric(value) ? Math.round(value) + "%" : "—";
}

function rate(value) {
    if (!numeric(value))
        return "—";
    const units = ["B/s", "kB/s", "MB/s", "GB/s", "TB/s"];
    let power = 0;
    while (value >= 999.5 && power < units.length - 1) {
        value /= 1000;
        power++;
    }
    const amount = power > 0 && value < 10 ? Math.round(value * 10) / 10 : Math.round(value);
    return amount + " " + units[power];
}

function memory(value) {
    return numeric(value) ? (value / 1073741824).toFixed(1) + " GiB" : "—";
}
