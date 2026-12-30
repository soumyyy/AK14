// Publishes a theme file to every installed app: checks it with the app's own rules, then stores it in KV.
// Usage: npm run publish-themes [-- path/to/themes.json]
import { execFileSync } from "node:child_process";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const worker = resolve(dirname(fileURLToPath(import.meta.url)), ".."), root = resolve(worker, "../..");
const file = resolve(process.argv[2] ?? resolve(root, "Sources/Core/Resources/themes.json"));
const run = (command, args, cwd) => execFileSync(command, args, { cwd, stdio: "inherit" });
try {
  run("swift", ["run", "-c", "release", "ak14", "themes", "check", file], root);
  run("npx", ["wrangler", "kv", "key", "put", "--remote", "--binding", "AK14_ASSETS", "themes:v1", "--path", file], worker);
  console.log("Published. Apps pick it up the next time they open, within about five minutes.");
} catch { console.error("Not published."); process.exitCode = 1; }
