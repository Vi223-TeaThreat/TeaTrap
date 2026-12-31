const fs = require("node:fs");
const path = require("node:path");
const zlib = require("node:zlib");

const source = path.resolve(process.argv[2] || "docs");
const output = path.resolve(process.argv[3] || "build/PilotGarden-Chrome.html");
const read = name => fs.readFileSync(path.join(source, name));
const once = (text, find, replacement) => {
    if (!text.includes(find) || text.indexOf(find) !== text.lastIndexOf(find)) {
        throw Error("Изменился шаблон Godot. Проверьте строку " + find);
    }
    return text.replace(find, () => replacement);
};

function pilotRead(name) {
    const data = document.getElementById(name);
    if (!data) throw Error("В сборке нет файла " + name);
    const binary = atob(data.textContent);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
    const body = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
    const type = name.endsWith(".wasm") ? "application/wasm" : "application/octet-stream";
    return Promise.resolve(new Response(body, {headers: {"Content-Type": type}}));
}

function pilotTest(config) {
    const canvas = document.getElementById("canvas");
    let lost = 0, errors = 0, panel, last = 0, frames = 0, animation;
    canvas.addEventListener("webglcontextlost", () => lost++);
    document.addEventListener("visibilitychange", () => { last = 0; });
    config.onPrintError = (...args) => {
        if (args.some(s => /ERROR:|^Uncaught/.test(String(s)))) errors++;
        console.error(...args);
    };
    function tick(now) {
        if (!panel) return;
        if (!last || document.hidden) { last = now; frames = 0; }
        else frames++;
        if (now - last >= 2000) {
            const fps = Math.round(frames * 10000 / (now - last)) / 10;
            panel.textContent = [
                "Pilot Garden   ·   " + fps + " кадров/с в браузере",
                "Страница " + canvas.clientWidth + " × " + canvas.clientHeight + "   ·   плотность " + devicePixelRatio.toFixed(2),
                "Ошибок игры " + errors + "   ·   потерь связи с видеокартой " + lost,
                "⌥ P  /  Alt + P    Скрыть"
            ].join("\n");
            frames = 0;
            last = now;
        }
        animation = requestAnimationFrame(tick);
    }
    addEventListener("keydown", event => {
        if (!event.altKey || event.code !== "KeyP" || event.repeat) return;
        event.preventDefault();
        event.stopPropagation();
        if (panel) {
            cancelAnimationFrame(animation);
            panel.remove();
            panel = null;
            return;
        }
        panel = document.createElement("div");
        panel.id = "pilot-check";
        panel.style.cssText = "position:fixed;top:10px;left:50%;transform:translateX(-50%);z-index:10000;pointer-events:none;white-space:pre-line;background:#142721f2;color:#fff4d6;font:15px/1.5 system-ui,sans-serif;padding:10px 16px;border:1px solid #dfe9c955;border-radius:10px";
        panel.textContent = "Считаю кадры за две секунды…";
        document.body.appendChild(panel);
        last = 0;
        animation = requestAnimationFrame(tick);
    }, true);
}

let html = read("index.html").toString("utf8");
let engine = read("index.js").toString("utf8");
for (const name of ["index.png", "index.icon.png", "index.apple-touch-icon.png"]) {
    html = once(html, '"' + name + '"', '"data:image/png;base64,' + read(name).toString("base64") + '"');
}
for (const suffix of [".audio.worklet.js", ".audio.position.worklet.js"]) {
    const code = read("index" + suffix).toString("base64");
    engine = once(engine, "return `${loadPath}" + suffix + "`;",
        'return "data:text/javascript;base64,' + code + '";');
}
engine = once(engine, 'if("serviceWorker"in navigator){', 'if(location.protocol !== "file:" && "serviceWorker"in navigator){');
engine = once(engine, "return fetch(file).then(", "return pilotRead(file).then(");
if (/<\/script/i.test(engine)) throw Error("Нельзя вставить этот код движка в страницу.");
let data = "";
for (const name of ["index.wasm", "index.pck"]) {
    const bytes = read(name);
    if (!html.includes('"' + name + '":' + bytes.length)) throw Error("Размер " + name + " отличается от указанного в index.html");
    data += '<script id="' + name + '" type="application/gzip">' + zlib.gzipSync(bytes).toString("base64") + "</script>\n";
}
html = once(html, '<script src="index.js"></script>', data + "<script>\n" + pilotRead + "\n" + engine + "\n</script>");
const start = "const engine = new Engine(GODOT_CONFIG);";
html = once(html, start, "(" + pilotTest + ")(GODOT_CONFIG);\n" + start);
fs.mkdirSync(path.dirname(output), {recursive: true});
fs.writeFileSync(output, html, {flag: "wx"});
console.log("Сборка для Chrome", output, fs.statSync(output).size);
