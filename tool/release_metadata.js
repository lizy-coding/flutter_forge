const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { execFileSync, spawnSync } = require('node:child_process');
function versionOf(text) {
  const match = text.match(/^version:\s*['"]?(\d+\.\d+\.\d+(?:\+\d+)?)['"]?\s*$/m);
  if (!match) throw new Error('Missing application version');
  return match[1];
}
function checkTag(tag, version) {
  if (!tag || tag !== `v${version.split('+')[0]}`) throw new Error(`Tag/version mismatch: ${tag} / ${version}`);
}
function refCommit(git, ref) {
  // Require that exact ref before peeling annotated tags. Do not resolve a
  // missing tag via Git's fallback to a similarly named branch.
  const object = git('show-ref', '--verify', '--hash', ref);
  if (!/^[0-9a-f]{40}$/.test(object)) throw new Error('Missing exact Git reference');
  return git('rev-parse', '--verify', `${object}^{commit}`);
}
function verifySource(git, env, version, preview) {
  const source = git('rev-parse', 'HEAD');
  if (!/^[0-9a-f]{40}$/.test(source) || source !== env.EXPECTED_SHA) {
    throw new Error('Checkout differs from or lacks quality-gate SHA');
  }
  if (source !== env.GITHUB_SHA) throw new Error('Checkout differs from event SHA');
  const name = env.GITHUB_REF_NAME;
  if (preview) {
    if (env.GITHUB_EVENT_NAME !== 'workflow_dispatch' || env.GITHUB_REF_TYPE !== 'branch' ||
        !name || env.GITHUB_REF !== `refs/heads/${name}` || env.RELEASE_TAG) {
      throw new Error('Preview requires a manual branch event without a release tag');
    }
    git('check-ref-format', env.GITHUB_REF);
    if (refCommit(git, `refs/remotes/origin/${name}`) !== source) {
      throw new Error('Preview branch differs from checkout');
    }
    return {source_sha: source, source_ref: env.GITHUB_REF, tag: null};
  }
  // An input can confirm the trigger, never turn a branch into a tag.
  checkTag(name, version);
  if (!['push', 'workflow_dispatch'].includes(env.GITHUB_EVENT_NAME) ||
      env.GITHUB_REF_TYPE !== 'tag' || env.GITHUB_REF !== `refs/tags/${name}` ||
      (env.RELEASE_TAG !== undefined && env.RELEASE_TAG !== name)) {
    throw new Error('Release requires the matching tag event');
  }
  if (refCommit(git, env.GITHUB_REF) !== source) {
    throw new Error('Tag differs from checkout');
  }
  const master = refCommit(git, 'refs/remotes/origin/master');
  try { git('merge-base', '--is-ancestor', source, master); }
  catch { throw new Error('Release tag is outside stable master'); }
  return {source_sha: source, source_ref: env.GITHUB_REF, tag: name};
}
function stageLayout(platform, version, preview) {
  const suffix = {macos:'macos-arm64.dmg', windows:'windows-x64.exe', android:'android-arm64-v8a-debug.apk', web:'web.zip'};
  if (!Object.hasOwn(suffix, platform)) throw new Error('Unknown release platform');
  return {
    directory: preview ? 'preview-artifacts' : 'verified-release',
    artifact: `FlutterForge-${preview ? 'preview-' : ''}${version.split('+')[0]}-${suffix[platform]}`,
    manifest: `${preview ? 'PREVIEW' : 'RELEASE'}_MANIFEST-${platform}.json`,
    checksums: `${preview ? 'PREVIEW_' : ''}SHA256SUMS-${platform}`,
  };
}
function verifyUntrackedInputs(git, layout, platform, version) {
  const allowed = new Set();
  if (layout) {
    for (const name of [layout.artifact, layout.manifest, layout.checksums]) {
      allowed.add(`${layout.directory}/${name}`);
    }
    if (platform === 'macos') allowed.add(`release-assets/FlutterForge-${version.split('+')[0]}-macos-arm64.dmg`);
    if (platform === 'windows') allowed.add('flutter_forge-setup-x64.exe');
    if (platform === 'android') allowed.add('apps/flutter_forge/release-assets/flutter_forge-android-arm64-debug.apk');
  }
  const untracked = git('ls-files', '--others', '--exclude-standard', '-z')
    .split('\0').filter(Boolean);
  const extra = untracked.filter((file) => !allowed.has(file));
  if (extra.length) throw new Error(`Untracked source/input files: ${extra.join(', ')}`);
  for (const file of untracked) {
    if (!fs.lstatSync(file).isFile()) throw new Error(`Invalid release output: ${file}`);
  }
}
// Tracked or ignored files do not appear in git ls-files --others. Never
// include one as an extra upload, or write a receipt through a link.
function checkContents({directory, artifact, manifest, checksums}) {
  if (!fs.lstatSync(directory).isDirectory()) throw new Error('Staging must be a directory, not a symlink');
  const allowed = new Set([artifact, manifest, checksums]);
  const names = fs.readdirSync(directory);
  for (const name of names) {
    if (!allowed.has(name) || !fs.lstatSync(path.join(directory, name)).isFile()) {
      throw new Error(`Invalid release output: ${name}`);
    }
  }
  if (!names.includes(artifact)) throw new Error(`Missing artifact: ${artifact}`);
}
function releaseToolchain(value) {
  if (!value || !/^\d+\.\d+\.\d+(?:[-+].*)?$/.test(String(value.flutter)) || !/^\d+(?:\.\d+){0,2}$/.test(String(value.node))) {
    throw new Error('Missing or invalid release toolchain evidence');
  }
  return {flutter: String(value.flutter), node: String(value.node).split('.')[0]};
}
function installedBuildInfo() {
  const flutter = JSON.parse(execFileSync('flutter', ['--version', '--machine'], {encoding: 'utf8', shell: process.platform === 'win32'}));
  return {
    toolchain: releaseToolchain({flutter: flutter.frameworkVersion, node: process.versions.node}),
    engineRevision: flutter.engineRevision || null,
  };
}
function androidTool(name, args) {
  const sdk = process.env.ANDROID_SDK_ROOT || process.env.ANDROID_HOME;
  let executable = name;
  if (sdk) {
    const root = path.join(sdk, 'build-tools');
    let versions;
    try {
      versions = fs.readdirSync(root).filter(v => /^\d+\.\d+\.\d+$/.test(v))
        .sort((a, b) => b.localeCompare(a, 'en', {numeric: true}));
    } catch (error) {
      if (error.code !== 'ENOENT') return {error};
      versions = [];
    }
    const file = process.platform === 'win32' ? (name === 'aapt' ? 'aapt.exe' : 'apksigner.bat') : name;
    const installed = versions.map(v => path.join(root, v, file)).find(p => fs.existsSync(p));
    if (installed) executable = installed;
  }
  return spawnSync(executable, args, {encoding:'utf8', timeout:30000, maxBuffer:4 * 1024 * 1024});
}

// The generic Android job targets a single ARM64 split debug APK. Its
// configured signer is an intent, never evidence of the actual signer.
function inspectAndroid(file, version, run = androidTool) {
  const apk = path.resolve(file);
  const badging = run('aapt', ['dump', 'badging', apk]);
  const verify = run('apksigner', ['verify', '--verbose', '--print-certs', apk]);
  const available = r => !r.error && Number.isInteger(r.status);
  const text = available(badging) && badging.status === 0 ? badging.stdout : '';
  const pkg = /^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'/m.exec(text);
  const abi = /^native-code:[ \t]*(.*)$/m.exec(text);
  const expected = /^(\d+\.\d+\.\d+)\+(\d+)$/.exec(version);
  const expectedCode = expected ? Number(expected[2]) + 2000 : null;
  const debug = /^application-debuggable\s*$/m.test(text);
  const matches = pkg && expected && text.match(/^package:/gm)?.length === 1 &&
    text.match(/^native-code:/gm)?.length === 1 && pkg[1] === 'com.forge.forest' &&
    pkg[3] === expected[1] && Number(pkg[2]) === expectedCode &&
    expectedCode <= 2100000000 && abi?.[1].trim() === "'arm64-v8a'" && debug;
  const apkStatus = !available(badging) || !text ? 'unknown' : matches ? 'verified' : 'mismatch';
  const output = verify.stdout || '';
  const digests = [...output.matchAll(/^(?:Signer #1|V\d+(?:\.\d+)? Signer:) certificate SHA-256 digest: ([a-f0-9]{64})\s*$/gim)];
  const rejected = /DOES NOT VERIFY|^ERROR:/m.test(output + '\n' + (verify.stderr || ''));
  const valid = !rejected && verify.status === 0 && /^Verifies\s*$/m.test(output) &&
    /^Verified using .+: true\s*$/m.test(output) &&
    /^Number of signers: 1\s*$/m.test(output) && digests.length === 1;
  const signature = !available(verify) || (verify.status !== 0 && !rejected)
    ? 'unknown' : valid ? 'verified' : 'unverified';
  return {
    package_status: apkStatus, application_id: pkg?.[1] ?? null,
    version_name: pkg?.[3] ?? null, version_code: pkg ? Number(pkg[2]) : null,
    expected_version_code: expectedCode,
    abis: abi ? [...abi[1].matchAll(/'([^']+)'/g)].map(m => m[1]) : [],
    debuggable: pkg ? debug : null, signature_status: signature,
    certificate_sha256: signature === 'verified' ? digests[0][1].toLowerCase() : null,
    signer_trusted: false,
  };
}

function metadata(directory, context, run = androidTool) {
  if (fs.lstatSync(directory).isSymbolicLink()) throw new Error('Release artifact directory must not be a symlink');
  const preview = context.artifact_kind === 'preview';
  const receipts = stageLayout(context.platform, context.version || '', preview);
  const names = fs.readdirSync(directory).filter((name) => name !== receipts.manifest && name !== receipts.checksums).sort();
  if (!names.length) throw new Error('No release artifacts');
  const artifacts = names.map((name) => {
    const file = path.join(directory, name);
    const stat = fs.lstatSync(file);
    if (!stat.isFile() || stat.isSymbolicLink() || !stat.size) throw new Error(`Invalid artifact: ${name}`);
    return { name, size: stat.size, sha256: crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex') };
  });
  const platform = context.platform;
  const expected = {macos: '.dmg', windows: '.exe', android: '.apk', web: '.zip'}[platform];
  if (!expected || !artifacts.some((a) => a.name.endsWith(expected))) throw new Error(`Missing ${platform} artifact`);
  const architecture = {macos: 'arm64', windows: 'x64', android: 'arm64-v8a', web: 'not applicable'}[platform];
  const toolchain = releaseToolchain(context.toolchain);
  const result = {...context, distribution_profile: `${platform}-${preview ? 'preview' : 'full'}`, policy_binding: context.policy_binding || null,
    architecture, toolchain, schema: preview ? 'flutter_forge.preview_manifest.v1' : 'flutter_forge.release_manifest.v1',
    artifact_kind: preview ? 'preview' : 'release_candidate', release_approved: false,
    build_mode: platform === 'android' ? 'debug' : 'release',
    signing: platform === 'web' ? 'not applicable' : 'unsigned', artifacts};
  if (platform === 'android') {
    if (artifacts.length !== 1) throw new Error('Expected exactly one Android APK');
    const file = path.join(directory, artifacts[0].name);
    const evidence = inspectAndroid(file, context.version, run);
    if (crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex') !== artifacts[0].sha256) {
      throw new Error('APK changed during inspection');
    }
    result.signing_intent = 'Android debug certificate';
    result.signing = evidence.signature_status === 'verified'
      ? 'signature verified (identity untrusted)' : evidence.signature_status;
    result.android_verification = evidence;
  }
  return result;
}
function requireAndroidStage(data) {
  const check = data.android_verification;
  if (check?.package_status !== 'verified' || check.signature_status !== 'verified') {
    throw new Error(`Android APK not verified: package=${check?.package_status}, signature=${check?.signature_status}`);
  }
}
if (require.main === module) {
  const mode = process.argv[2];
  const version = versionOf(fs.readFileSync('apps/flutter_forge/pubspec.yaml', 'utf8'));
  if (mode === 'version') { console.log(version.split('+')[0]); process.exit(0); }
  if (mode === 'inspect-android') {
    const check = inspectAndroid(process.argv[3], version);
    console.log(JSON.stringify(check));
    process.exit(check.package_status === 'verified' && check.signature_status === 'verified' ? 0 : 2);
  }
  if (!['verify', 'verify-preview', 'stage', 'stage-preview'].includes(mode)) {
    throw new Error('Expected verify, verify-preview, stage verified-release or stage-preview preview-artifacts');
  }
  const preview = mode.endsWith('-preview');
  const platform = process.env.RELEASE_PLATFORM;
  const layout = mode.startsWith('stage') ? stageLayout(platform, version, preview) : null;
  if (layout && process.argv[3] !== layout.directory) throw new Error(`Staging must use ${layout.directory}`);
  const git = (...args) => {
    const output = execFileSync('git', args, {encoding: 'utf8'});
    return args.includes('-z') ? output : output.trim();
  };
  const identity = verifySource(git, process.env, version, preview);
  try { git('diff', '--quiet', 'HEAD'); } catch {
    const diff = git('diff', '--no-ext-diff', '--no-color', 'HEAD');
    throw new Error(`Source changed after checkout; refusing release artifacts\n${diff}`);
  }
  verifyUntrackedInputs(git, layout, platform, version);
  if (layout) {
    checkContents(layout);
    const {directory, manifest, checksums} = layout;
    const policyIndex = 'docs/privacy/index.json';
    const policy_binding = fs.existsSync(policyIndex) ? JSON.parse(fs.readFileSync(policyIndex, 'utf8')).current.full : null;
    const data = metadata(directory, {policy_binding, version, ...identity, platform,
      artifact_kind: preview ? 'preview' : 'release_candidate',
      run_id: process.env.GITHUB_RUN_ID || null, run_attempt: process.env.GITHUB_RUN_ATTEMPT || null, ...installedBuildInfo()});
    if (data.platform === 'android') requireAndroidStage(data);
    fs.writeFileSync(path.join(directory, manifest), JSON.stringify(data, null, 2) + '\n');
    fs.writeFileSync(path.join(directory, checksums), data.artifacts.map((a) => `${a.sha256}  ${a.name}`).join('\n') + '\n');
  }
  console.log(`${preview ? 'preview' : 'release'}_identity:PASS:${identity.source_sha}:${version}`);
}
module.exports = {versionOf, checkTag, metadata, releaseToolchain, inspectAndroid, requireAndroidStage};
