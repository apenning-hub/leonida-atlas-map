// Smoke test: open the web app in headless Chrome over CDP, ask questions, print answers, console errors and marker counts.
// node tools/smoke.mjs http://localhost:8765/web/ "question one" "question two"
import {spawn} from "node:child_process";
const [url, ...qs] = process.argv.slice(2);
const PORT = process.env.CDP_PORT || 9333; // set CDP_PORT to run several at once
const CH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const dir = `${process.env.TMPDIR || "/tmp"}/atlas-smoke-${PORT}-${Date.now()}`;
const chrome = spawn(CH, ["--headless=new", `--remote-debugging-port=${PORT}`, `--user-data-dir=${dir}`, "--window-size=" + (process.env.SIZE || "1400,900"), "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist", "about:blank"], {stdio: "ignore"});
const sleep = ms => new Promise(r => setTimeout(r, ms));
let ws; for (let i = 0; i < 40 && !ws; i++) { await sleep(250); try { const t = await (await fetch(`http://127.0.0.1:${PORT}/json`)).json(); const p = t.find(x => x.type === "page"); if (p) ws = new WebSocket(p.webSocketDebuggerUrl); } catch {} }
await new Promise(r => ws.onopen = r);
let id = 0; const pending = new Map();
ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m.result); pending.delete(m.id); }
  if (m.method === "Runtime.consoleAPICalled") console.log("  console." + m.params.type + ":", m.params.args.map(a => a.value ?? a.description).join(" "));
  if (m.method === "Runtime.exceptionThrown") console.log("  EXCEPTION:", m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); };
const cmd = (method, params = {}) => new Promise(r => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({id: i, method, params})); });
const ev = async expr => (await cmd("Runtime.evaluate", {expression: expr, awaitPromise: true, returnByValue: true})).result?.value;
await cmd("Runtime.enable"); await cmd("Page.enable");
await cmd("Page.navigate", {url});
for (let i = 0; i < 60; i++) { await sleep(500); if (await ev(`!!window.atlas && document.getElementById("loading").classList.contains("done")`)) break; }
console.log("loaded:", await ev(`document.getElementById("loading").textContent`), "| ph:", await ev(`document.getElementById("q").placeholder`));
for (const q of qs) {
  await ev(`(()=>{const t=document.getElementById("q");t.value=${JSON.stringify(q)};document.getElementById("form").requestSubmit();})()`);
  for (let i = 0; i < 400; i++) { await sleep(300); if (!(await ev(`document.getElementById("send").disabled`))) break; }
  await sleep(1200);
  const out = await ev(`(()=>{const b=[...document.querySelectorAll(".msg.bot")].pop();return {a:b?.innerText,pill:document.querySelector(".pill")?.innerText,markers:window.atlas?.resultCount,zoom:window.atlas?.map.getZoom().toFixed(2)}})()`);
  console.log(`Q: ${q}\n  A: ${out.a?.replace(/\n+/g, " ")}\n  pill: ${out.pill?.replace(/\n+/g, " ")} | places ${out.markers} | zoom ${out.zoom}`);
  if (process.env.SHOT) { await sleep(2000); await sleep(1500); const s = await cmd("Page.captureScreenshot", {format: "png"}); (await import("node:fs")).writeFileSync(process.env.SHOT.replace(/\.png$/, `-${qs.indexOf(q)}.png`), Buffer.from(s.data, "base64")); }
}
if (process.env.SHOT) { const s = await cmd("Page.captureScreenshot", {format: "png"}); (await import("node:fs")).writeFileSync(process.env.SHOT, Buffer.from(s.data, "base64")); console.log("screenshot:", process.env.SHOT); }
if (process.env.EVAL) { console.log("eval:", JSON.stringify(await ev(process.env.EVAL))); await sleep(+process.env.WAIT || 2500); const s = await cmd("Page.captureScreenshot", {format: "png"}); if (process.env.SHOT) (await import("node:fs")).writeFileSync(process.env.SHOT.replace(/\.png$/, "-eval.png"), Buffer.from(s.data, "base64")); }
ws.close(); chrome.kill(); process.exit(0);
