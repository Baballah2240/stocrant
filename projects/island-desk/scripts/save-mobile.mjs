import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { resolve, join } from "node:path";

const root = resolve(import.meta.dirname, "..");
const target = process.argv[2] ?? "flutter";
let source, version, name, applicationId, manifest, channel;
if (target === "launcher") {
  const output = join(root, "android", "app", "build", "outputs", "apk", "debug");
  const metadata = join(output, "output-metadata.json");
  if (!existsSync(metadata)) throw Error("Build the Android launcher first: npm run launcher:apk");
  const { applicationId: packageName, elements } = JSON.parse(readFileSync(metadata, "utf8"));
  const apk = elements.find(element => element.type === "SINGLE");
  if (!apk) throw Error("The launcher debug build has no standalone APK.");
  source = join(output, apk.outputFile);
  version = `${apk.versionName}+${apk.versionCode}`;
  name = `Island-Launcher-${apk.versionName}-${apk.versionCode}-debug.apk`;
  applicationId = packageName;
  manifest = "launcher-latest.json";
  channel = "debug";
} else if (target === "flutter") {
  source = join(root, "flutter_app", "build", "app", "outputs", "flutter-apk", "app-debug.apk");
  if (!existsSync(source)) throw Error("Build the Flutter Android preview first: npm run flutter:android");
  version = readFileSync(join(root, "flutter_app", "pubspec.yaml"), "utf8").match(/^version:\s*([^\r\n]+)/m)?.[1]?.trim();
  if (!version || !/^\d+\.\d+\.\d+\+\d+$/.test(version)) throw Error("Unexpected Flutter version.");
  name = `Island-Desk-Flutter-${version.replace("+", "-")}-debug.apk`;
  applicationId = "studio.islanddesk.island_desk_flutter";
  manifest = "flutter-latest.json";
  channel = "debug-preview";
} else {
  throw Error("Choose launcher or flutter.");
}

const bytes = readFileSync(source);
const sha256 = createHash("sha256").update(bytes).digest("hex");
const dir = join(root, "mobile", "releases");
mkdirSync(dir, { recursive: true });
copyFileSync(source, join(dir, name));
writeFileSync(join(dir, name + ".sha256"), sha256 + "  " + name + "\n");
writeFileSync(join(dir, manifest), JSON.stringify({
  version, file: name, sha256, bytes: bytes.length, package: applicationId, channel, builtAt: new Date().toISOString(),
}, null, 2) + "\n");
console.log("Saved " + name + " with checksum and build manifest.");
