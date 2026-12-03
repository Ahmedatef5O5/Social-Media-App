import { promises as fs } from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';

export const targets = ['1.0.0+5', '1.0.0+6', '1.0.0+7'];
const appId = '337f789e-e440-4464-bb70-5ce02b76ad7c';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const storage = path.join(root, '.shorebird-patches');
const inputs = ['lib', 'assets', 'android', 'pubspec.yaml', 'pubspec.lock', 'shorebird.yaml', 'analysis_options.yaml', 'l10n.yaml', '.env'];
const excluded = new Set(['build', '.gradle', '.cxx', '.dart_tool', '.kotlin', '.idea']);

export function parseResponse(output) {
  const result = output.split(/\r?\n/).reverse().map(line => {
    try { return JSON.parse(line); } catch { return null; }
  }).find(value => value?.status);
  if (result?.status !== 'success') throw new Error('Shorebird did not return a successful JSON response. Check the log.');
  return result.data;
}

export function stablePatch(patches) {
  return patches.filter(p => p.channel === 'stable' && !p.is_rolled_back &&
    p.artifacts.some(a => a.platform === 'android')).sort((a, b) => b.number - a.number)[0] ?? null;
}

async function sourceFiles(base) {
  const files = [];
  async function walk(relative) {
    const full = path.join(base, relative);
    let stat;
    try { stat = await fs.lstat(full); } catch (error) { if (error.code === 'ENOENT') return; throw error; }
    if (stat.isSymbolicLink()) throw new Error(`Source symlinks require manual review: ${relative}`);
    if (stat.isDirectory()) {
      for (const name of (await fs.readdir(full)).sort()) {
        if (!excluded.has(name) && !(relative.startsWith('android') && /\.(log|iml)$/.test(name))) await walk(path.join(relative, name));
      }
    } else files.push(relative);
  }
  for (const input of inputs) await walk(input);
  return files.sort();
}

async function fingerprint(base) {
  const hash = createHash('sha256');
  for (const relative of await sourceFiles(base)) {
    hash.update(relative.replaceAll('\\', '/')).update('\0');
    hash.update(createHash('sha256').update(await fs.readFile(path.join(base, relative))).digest());
  }
  return hash.digest('hex');
}

// All releases pass a build-only check before any upload. Stop on first failure.
export async function runBatch(versions, dryRun, publish, onState, checkOnly = false) {
  for (const version of versions) {
    await onState(version, 'checking');
    await dryRun(version);
    await onState(version, 'validated');
  }
  if (checkOnly) return;
  for (const version of versions) {
    await onState(version, 'publishing');
    await publish(version);
    await onState(version, 'verified');
  }
}

async function main() {
  const mode = process.argv[2] ?? 'status';
  if (!['status', 'check', 'publish'].includes(mode)) throw new Error('Use status, check, or publish.');
  await fs.mkdir(storage, { recursive: true });
  let lock;
  try { lock = await fs.open(path.join(storage, 'run.lock'), 'wx'); }
  catch { throw new Error('Another run is active. If a previous process crashed, remove .shorebird-patches/run.lock after checking it has stopped.'); }
  let state = { appId, mode, updatedAt: '', rows: targets.map(version => ({ version, status: 'pending' })) };
  const runId = new Date().toISOString().replaceAll(/[:.]/g, '-');
  const logPath = path.join(storage, `${runId}.log`);
  let activeVersion;
  async function save() {
    state.updatedAt = new Date().toISOString();
    const json = JSON.stringify(state, null, 2);
    await fs.writeFile(path.join(storage, 'status.json.tmp'), json);
    await fs.rename(path.join(storage, 'status.json.tmp'), path.join(storage, 'status.json'));
    const escape = value => String(value ?? '').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');
    await fs.writeFile(path.join(storage, 'status.html'), `<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta http-equiv="refresh" content="5"><title>Shorebird stable</title><style>body{background:#0c1422;color:#e9eef5;font:18px system-ui;max-width:1100px;margin:60px auto;padding:24px}table{width:100%;border-collapse:collapse}td,th{padding:20px;border-bottom:1px solid #354258;text-align:right}small{color:#a9bed5}h1{color:#73d9bd}</style><h1>SocialMate · stable</h1><p>حالة آخر فحص محلي — ${escape(mode)}</p><small>${escape(state.updatedAt)} · تتحدث الصفحة أثناء تشغيل الأداة</small><table><tr><th>الإصدار</th><th>آخر stable</th><th>المعمارية</th><th>التعديلات المحلية</th><th>حالة العملية</th></tr>${state.rows.map(row => `<tr><td dir="ltr">${row.version}</td><td>${escape(row.patch)}</td><td>${escape(row.arch)}</td><td>${escape(row.changes)}</td><td>${escape(row.status)}</td></tr>`).join('')}</table><p>${escape(state.error ?? '')}</p><p>النشر: شغّل Publish-Stable-Patches.cmd — فحص الحالة: Check-Stable-Patches.cmd</p><small>نجاح الرفع لا يعني أن كل الأجهزة ثبّتت الترقيعة. السجل: ${escape(logPath)}</small></html>`);
  }
  const cli = process.env.SHOREBIRD_CLI ?? path.join(os.homedir(), '.shorebird', 'bin', 'shorebird.ps1');
  async function command(args, cwd = root) {
    await fs.appendFile(logPath, `\nshorebird ${args.join(' ')}\n`);
    return new Promise((resolve, reject) => {
      const child = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', cli, ...args], {
        cwd, windowsHide: true, env: { ...process.env, CI: 'true' }, stdio: ['ignore', 'pipe', 'pipe'],
      });
      let output = '';
      for (const stream of [child.stdout, child.stderr]) stream.on('data', data => { output += data; process.stdout.write(data); });
      child.on('error', reject);
      child.on('close', async code => {
        try {
          await fs.appendFile(logPath, output);
          if (code !== 0) {
            const assetDiff = output.includes('Your app contains asset changes') && output.includes('MaterialIcons-Regular.otf');
            reject(new Error(assetDiff
              ? `Shorebird stopped: Material icons changed. New glyphs cannot be delivered in a patch. Reuse icons present in the original release or ship a new APK release. No patch was uploaded. Log: ${logPath}`
              : `Shorebird exited ${code}. See ${logPath}`));
          }
          else resolve(output);
        } catch (error) { reject(error); }
      });
    });
  }
  const patches = async version => (parseResponse(await command(['patches', 'list', '--app-id', appId, '--release-version', version, '--json']))).patches;
  try {
    await fs.access(cli);
    if (mode !== 'status') {
      // Check before Shorebird starts: even its logs need user-profile space.
      for (const directory of [os.homedir(), root, os.tmpdir(), process.env.ANDROID_HOME, process.env.ANDROID_SDK_ROOT, process.env.GRADLE_USER_HOME].filter(Boolean)) {
        const disk = await fs.statfs(directory);
        const freeGiB = disk.bavail * disk.bsize / 1024 ** 3;
        if (freeGiB < 5) throw new Error(`Insufficient disk space at ${directory}: ${freeGiB.toFixed(1)} GiB free. Free at least 5 GiB before building (more may be needed).`);
      }
    }
    const config = await fs.readFile(path.join(root, 'shorebird.yaml'), 'utf8');
    if (!new RegExp(`^app_id:\\s*${appId}\\s*$`, 'm').test(config)) throw new Error('Unexpected Shorebird app ID.');
    const sourceHash = await fingerprint(root);
    let baseline = {};
    try { baseline = JSON.parse(await fs.readFile(path.join(storage, 'baseline.json'), 'utf8')); }
    catch (error) { if (error.code !== 'ENOENT') throw error; }
    const releases = parseResponse(await command(['releases', 'list', '--app-id', appId, '--platform', 'android', '--json'])).releases;
    for (const row of state.rows) {
      if (!releases.some(r => r.version === row.version && r.platform_statuses.android === 'active')) throw new Error(`Active release missing: ${row.version}`);
      const patch = stablePatch(await patches(row.version));
      row.patch = patch?.number ?? 0;
      row.arch = patch?.artifacts.filter(a => a.platform === 'android').map(a => a.arch).join(', ') ?? 'unknown';
      row.changes = !baseline[row.version] ? 'غير معروف — لا توجد بصمة سابقة' :
        baseline[row.version].hash === sourceHash && baseline[row.version].patch === row.patch ? 'لا توجد تغييرات' : 'تحتاج فحصًا';
      row.status = 'ready';
    }
    await save();
    if (process.argv.includes('--open')) spawn('explorer.exe', [path.join(storage, 'status.html')], { detached: true, stdio: 'ignore' }).unref();
    if (mode === 'status') return;
    const pending = targets.filter(v => baseline[v]?.hash !== sourceHash || baseline[v]?.patch !== state.rows.find(r => r.version === v).patch);
    if (!pending.length) { console.log('All three releases match the last verified publication.'); return; }
    const snapshot = path.join(storage, runId, 'source');
    for (const relative of await sourceFiles(root)) {
      const destination = path.join(snapshot, relative);
      await fs.mkdir(path.dirname(destination), { recursive: true });
      await fs.copyFile(path.join(root, relative), destination);
    }
    if (await fingerprint(snapshot) !== sourceHash || await fingerprint(root) !== sourceHash) throw new Error('Source changed while copying. Retry after saving your edits.');
    await fs.access(path.join(snapshot, '.env'));
    const args = version => ['patch', 'android', '--release-version', version, '--track', 'stable', '--dart-define-from-file=.env', '--dart-define=APP_ENV=production'];
    await runBatch(pending,
      version => command([...args(version), '--dry-run'], snapshot),
      async version => {
        const before = stablePatch(await patches(version));
        await command(args(version), snapshot);
        const after = stablePatch(await patches(version));
        if (!after || after.number <= (before?.number ?? 0) || after.rollout_percentage !== 100) {
          throw new Error(`Upload not verified for ${version}; inspect Shorebird before retrying.`);
        }
        baseline[version] = { hash: sourceHash, patch: after.number, verifiedAt: new Date().toISOString() };
        await fs.writeFile(path.join(storage, 'baseline.json.tmp'), JSON.stringify(baseline, null, 2));
        await fs.rename(path.join(storage, 'baseline.json.tmp'), path.join(storage, 'baseline.json'));
        Object.assign(state.rows.find(r => r.version === version), { patch: after.number, changes: 'لا توجد تغييرات في النسخة المرسلة' });
      },
      async (version, status) => { activeVersion = version; state.rows.find(r => r.version === version).status = status; await save(); },
      mode === 'check');
  } catch (error) {
    state.error = error.message;
    if (activeVersion) state.rows.find(r => r.version === activeVersion).status = 'failed — inspect log';
    for (const row of state.rows) if (['pending', 'ready', 'validated'].includes(row.status)) row.status = 'not published';
    await save();
    throw error;
  } finally { await lock.close(); await fs.unlink(path.join(storage, 'run.lock')); }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(error => { console.error(error.message); process.exitCode = 1; });
}
