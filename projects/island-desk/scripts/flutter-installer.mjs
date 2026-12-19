// Builds the Flutter Windows app and wraps it in an NSIS installer: release/Island-Desk-Setup-<version>.exe
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { join, resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..'), app = join(root, 'flutter_app');
const run = (command, args, options = {}) => {
  const result = spawnSync(command, args, { stdio: 'inherit', windowsHide: true, ...options });
  if (result.status !== 0) process.exit(result.status || 1);
};

/** makensis from MAKENSIS, PATH, a normal NSIS install, or the copy electron-builder downloads. */
function findMakensis() {
  if (process.env.MAKENSIS && existsSync(process.env.MAKENSIS)) return process.env.MAKENSIS;
  const which = spawnSync('where', ['makensis'], { encoding: 'utf8', windowsHide: true });
  if (which.status === 0) return which.stdout.split(/\r?\n/)[0].trim();
  for (const dir of [process.env['ProgramFiles(x86)'], process.env.ProgramFiles].filter(Boolean)) {
    const candidate = join(dir, 'NSIS', 'makensis.exe');
    if (existsSync(candidate)) return candidate;
  }
  const cache = join(process.env.LOCALAPPDATA || '', 'electron-builder', 'Cache');
  if (existsSync(cache)) {
    for (const version of readdirSync(cache).filter(name => name.startsWith('nsis-') && !name.includes('resources'))) {
      for (const inner of readdirSync(join(cache, version))) {
        const candidate = join(cache, version, inner, 'makensis.exe');
        if (existsSync(candidate)) return candidate;
      }
    }
  }
  throw Error('NSIS was not found. Install it (winget install NSIS.NSIS) or set MAKENSIS to makensis.exe.');
}

const version = readFileSync(join(app, 'pubspec.yaml'), 'utf8').match(/^version:\s*(\d+\.\d+\.\d+)/m)?.[1];
if (!version) throw Error('Unexpected Flutter version in pubspec.yaml.');
if (!process.argv.includes('--no-build')) run(process.execPath, [join(root, 'scripts', 'flutter.mjs'), 'windows']);
const source = join(app, 'build', 'windows', 'x64', 'runner', 'Release');
if (!existsSync(join(source, 'island_desk_flutter.exe'))) throw Error('Build the Windows app first: npm run flutter:windows');

const outfile = join(root, 'release', `Island-Desk-Setup-${version}.exe`);
run(findMakensis(), ['/V2', `/DVERSION=${version}`, `/DSOURCE=${source}`, `/DOUTFILE=${outfile}`, join(app, 'installer', 'island-desk.nsi')]);
const sha256 = createHash('sha256').update(readFileSync(outfile)).digest('hex');
writeFileSync(outfile + '.sha256', `${sha256}  Island-Desk-Setup-${version}.exe\n`);
console.log(`Built ${outfile} (${(statSync(outfile).size / 1048576).toFixed(1)} MB)\nSHA-256 ${sha256}`);
