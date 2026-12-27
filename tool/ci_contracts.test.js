const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {versionOf, checkTag, metadata, releaseToolchain, inspectAndroid, requireAndroidStage} = require('./release_metadata');
const android = {platform:'android', version:'1.2.8+2', toolchain:{flutter:'3.50.0',node:'24'}};
const badging = "package: name='com.forge.forest' versionCode='2002' versionName='1.2.8'\napplication-debuggable\nnative-code: 'arm64-v8a'\n";
const signature = 'Verifies\nVerified using v2 scheme (APK Signature Scheme v2): true\nNumber of signers: 1\nSigner #1 certificate SHA-256 digest: ' + 'a'.repeat(64) + '\n';
function tools(pkg = badging, stdout = signature, status = 0) {
  return (tool, args) => {
    if (tool === 'aapt') {
      assert.deepEqual(args.slice(0, -1), ['dump','badging']);
      return {status:0, stdout:pkg};
    }
    assert.equal(tool, 'apksigner');
    assert.deepEqual(args.slice(0, -1), ['verify','--verbose','--print-certs']);
    return {status, stdout};
  };
}
const missing = () => ({error:new Error('unavailable'),status:null});
// Only simulate the two Android readers in the fixture process. No test
// switches or overrides are exposed by the production CLI.
function androidFixture(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'forge-tool-output-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  const mock = path.join(dir, 'output.cjs');
  fs.writeFileSync(mock, `
    const child = require('node:child_process');
    const spawn = child.spawnSync;
    child.spawnSync = (tool, ...args) => {
      if (/aapt(?:\\.exe)?$/.test(tool)) return {status:0, stdout:${JSON.stringify(badging)}};
      if (/apksigner(?:\\.bat)?$/.test(tool)) return {status:0, stdout:${JSON.stringify(signature)}};
      return spawn(tool, ...args);
    };
  `);
  return mock;
}
test('release tag must agree with application version', () => {
  assert.equal(versionOf('version: 1.2.8+2\n'), '1.2.8+2');
  checkTag('v1.2.8', '1.2.8+2');
  for (const absent of [undefined, '', ' ', 'v1.2.8+2', 'v1.2.8-rc.1', 'refs/tags/v1.2.8']) {
    assert.throws(() => checkTag(absent, '1.2.8+2'));
  }
  assert.throws(() => checkTag('v1.2.7', '1.2.8+2'), /mismatch/);
  assert.throws(() => versionOf('name: example'), /Missing/);
});
test('artifact verification rejects absent, empty and wrong-format output', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'forge-artifact-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  assert.throws(() => metadata(dir, {platform:'android', toolchain:{flutter:'3.47.2',node:'24'}}), /No release/);
  fs.writeFileSync(path.join(dir, 'test.apk'), '');
  assert.throws(() => metadata(dir, {platform:'android', toolchain:{flutter:'3.47.2',node:'24'}}), /Invalid artifact/);
  fs.writeFileSync(path.join(dir, 'test.apk'), 'bytes');
  assert.throws(() => metadata(dir, {platform:'windows', toolchain:{flutter:'3.47.2',node:'24'}}), /Missing windows/);
  const data = metadata(dir, android, missing);
  assert.equal(data.build_mode, 'debug');
  assert.equal(data.signing_intent, 'Android debug certificate');
  assert.equal(data.signing, 'unknown');
  assert.equal(data.android_verification.package_status, 'unknown');
  assert.throws(() => requireAndroidStage(data), /not verified/);
  assert.equal(data.distribution_profile, 'android-full');
  assert.equal(data.policy_binding, null);
  const binding = {policy_id: 'full-fixture', text_sha256: 'a'.repeat(64)};
  const bound = metadata(dir, {...android, policy_binding: binding}, missing);
  assert.deepEqual(bound.policy_binding, binding);
  assert.equal(data.artifacts[0].size, 5);
  assert.match(data.artifacts[0].sha256, /^[a-f0-9]{64}$/);
});
test('Android verification binds a single APK without trusting the signing identity', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'forge-signature-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  const file = path.join(dir, 'looks-debug.apk');
  fs.writeFileSync(file,'synthetic');
  const data = metadata(dir, android, tools());
  assert.equal(data.schema,'flutter_forge.release_manifest.v1');
  assert.equal(data.android_verification.version_code,2002);
  assert.equal(data.android_verification.certificate_sha256,'a'.repeat(64));
  assert.equal(data.android_verification.signer_trusted,false);
  assert.notEqual(data.signing,data.signing_intent);
  requireAndroidStage(data);
  for (const run of [missing, tools(badging,'DOES NOT VERIFY',1), tools(badging,signature,1),
    tools(badging,'',0), tools(badging,signature.replace('signers: 1','signers: 2')),
    tools(badging,signature.replace('a'.repeat(64),'bad'))]) {
    const item = metadata(dir, {...android, signing:'Android debug certificate'}, run);
    assert.notEqual(item.signing,'Android debug certificate');
    assert.equal(item.android_verification.certificate_sha256,null);
    assert.equal(item.android_verification.signer_trusted,false);
    assert.throws(() => requireAndroidStage(item), /not verified/);
  }
  assert.throws(() => metadata(dir,android,(tool,args) => {
    fs.appendFileSync(file,'changed');
    return tools()(tool,args);
  }), /changed during inspection/);
  fs.writeFileSync(path.join(dir,'second.apk'),'other');
  assert.throws(() => metadata(dir,android,tools()),/exactly one/);
});
test('a valid signature cannot replace Android identity, version, debug or ABI checks', () => {
  for (const pkg of [badging.replace('forest','other'),badging.replace('2002','4002'),
    badging.replace('1.2.8','1.2.9'),badging.replace('application-debuggable',''),
    badging.replace('arm64-v8a','x86_64'),badging.replace('arm64-v8a',"arm64-v8a' 'x86_64"),
    badging.replace('native-code:', 'missing:'), badging+"native-code: 'x86_64'\n"]) {
    const check = inspectAndroid('fixture.apk',android.version,tools(pkg));
    assert.equal(check.signature_status,'verified');
    assert.equal(check.package_status,'mismatch');
    assert.throws(() => requireAndroidStage({android_verification:check}),/not verified/);
  }
});
test('missing Android tools fail independently and a failed verifier cannot attest a signer', () => {
  for (const unavailable of ['aapt','apksigner']) {
    const check = inspectAndroid('fixture.apk', android.version, (name,args) =>
      name === unavailable ? missing() : tools()(name,args));
    assert.equal(check.package_status, unavailable === 'aapt' ? 'unknown' : 'verified');
    assert.equal(check.signature_status, unavailable === 'apksigner' ? 'unknown' : 'verified');
    assert.throws(() => requireAndroidStage({android_verification:check}), /not verified/);
  }
  const verify = (stdout, status) => inspectAndroid('fixture.apk', android.version, tools(badging,stdout,status));
  assert.equal(verify('Java unavailable',1).signature_status,'unknown');
  assert.equal(verify('DOES NOT VERIFY',1).signature_status,'unverified');
  assert.equal(verify(signature+'ERROR: invalid',0).signature_status,'unverified');
  assert.equal(verify(signature.replace(': true',': false'),0).signature_status,'unverified');
  assert.equal(verify(signature.replace('Signer #1','V2 Signer:'),0).signature_status,'verified');
});
test('inspect-android checks the application version and never promotes a signer to trusted', (t) => {
  const mock = androidFixture(t);
  const dir = path.dirname(mock);
  const app = path.join(dir, 'apps/flutter_forge');
  fs.mkdirSync(app, {recursive:true});
  fs.writeFileSync(path.join(dir, 'sample.apk'), 'synthetic');
  for (const [version, status] of [['1.2.8+2',0], ['1.2.8+3',2]]) {
    fs.writeFileSync(path.join(app, 'pubspec.yaml'), 'version: '+version+'\n');
    const result = require('node:child_process').spawnSync(process.execPath,
      ['--require', mock, path.join(__dirname,'release_metadata.js'), 'inspect-android','sample.apk'],
      {cwd:dir,encoding:'utf8'});
    assert.equal(result.status,status,result.stderr);
    const check = JSON.parse(result.stdout);
    assert.equal(check.version_code,2002);
    assert.equal(check.signer_trusted,false);
    assert.equal(check.package_status,status ? 'mismatch' : 'verified');
  }
});

// Run the real CLI with synthetic event metadata and a read-only Git model.
// Never make a commit, create a tag, or consult the caller's checkout here.
const sourceSha = 'a'.repeat(40);
const otherSha = 'b'.repeat(40);
const tagEvent = {
  GITHUB_EVENT_NAME: 'push', GITHUB_REF_TYPE: 'tag', GITHUB_REF_NAME: 'v1.2.8',
  GITHUB_REF: 'refs/tags/v1.2.8', GITHUB_SHA: sourceSha, EXPECTED_SHA: sourceSha,
};
const branchEvent = {
  ...tagEvent, GITHUB_EVENT_NAME: 'workflow_dispatch', GITHUB_REF_TYPE: 'branch',
  GITHUB_REF_NAME: 'dev', GITHUB_REF: 'refs/heads/dev',
};
function eventFixture(t) {
  const readers = androidFixture(t);
  const cwd = path.dirname(readers);
  fs.mkdirSync(path.join(cwd, 'apps/flutter_forge'), {recursive:true});
  fs.writeFileSync(path.join(cwd, 'apps/flutter_forge/pubspec.yaml'), 'version: 1.2.8+2\n');
  const preload = path.join(cwd, 'event.cjs');
  fs.writeFileSync(preload, `
    const cp = require('node:child_process');
    const env = process.env;
    const sha = '${sourceSha}';
    const readers = cp.spawnSync;
    cp.spawnSync = (tool, args, options) => {
      if (tool === 'aapt' && env.BAD_PACKAGE) return {status:0, stdout:env.BAD_PACKAGE};
      if (tool === 'apksigner' && env.NO_SIGNER) return {status:1, stdout:'DOES NOT VERIFY'};
      if (tool !== 'aapt' && tool !== 'apksigner') throw Error('Unexpected tool: ' + tool);
      return readers(tool, args, options);
    };
    cp.execFileSync = (tool, args) => {
      const cmd = args.join(' ');
      if (tool === 'flutter' && cmd === '--version --machine') return '{"frameworkVersion":"3.50.0"}';
      if (tool !== 'git') throw Error('Unexpected command: ' + tool);
      if (cmd === 'rev-parse HEAD') return sha;
      if (cmd === 'diff --quiet HEAD') {
        if (env.DIRTY) throw Error('dirty');
        return '';
      }
      if (cmd === 'diff --no-ext-diff --no-color HEAD') return 'fixture diff';
      if (cmd === 'ls-files --others --exclude-standard -z') return env.EXTRA || '';
      if (cmd === 'check-ref-format refs/heads/dev') return '';
      if (cmd === 'show-ref --verify --hash refs/remotes/origin/dev') return env.BRANCH_SHA || sha;
      if (cmd === 'show-ref --verify --hash refs/remotes/origin/master') {
        if (env.NO_MASTER) throw Error('No stable ref');
        return 'd'.repeat(40);
      }
      if (cmd === 'show-ref --verify --hash refs/tags/v1.2.8') {
        if (env.MISSING_TAG) throw Error('No tag ref');
        return env.ANNOTATED ? 'c'.repeat(40) : env.TAG_SHA || sha;
      }
      if (args[0] === 'rev-parse' && args[1] === '--verify' && args[2].endsWith('^{commit}')) {
        const object = args[2].slice(0,40);
        return object === 'c'.repeat(40) ? sha : object;
      }
      if (cmd === 'merge-base --is-ancestor ' + sha + ' ' + 'd'.repeat(40)) {
        if (env.OUTSIDE_MASTER) throw Error('diverged');
        return '';
      }
      throw Error('Unexpected git lookup: ' + cmd);
    };
  `);
  function cli(env, ...args) {
    const result = require('node:child_process').spawnSync(process.execPath,
      ['--require', readers, '--require', preload, path.join(__dirname,'release_metadata.js'), ...args],
      {cwd, env:{...env}, encoding:'utf8', timeout:10000});
    assert.ifError(result.error);
    assert.doesNotMatch(result.stderr, /Unexpected (git lookup|tool|command):/);
    return result;
  }
  return {cwd, cli};
}

test('formal verification and staging reject missing, forged or unstable tag events', (t) => {
  const {cli, cwd} = eventFixture(t);
  const androidEnv = {RELEASE_PLATFORM:'android'};
  const dir = path.join(cwd,'verified-release');
  fs.mkdirSync(dir);
  fs.writeFileSync(path.join(dir,'FlutterForge-1.2.8-android-arm64-v8a-debug.apk'),'fixture');
  for (const event of [
    branchEvent, {...branchEvent,RELEASE_TAG:'v1.2.8'},
    {...branchEvent,GITHUB_REF_NAME:'v1.2.8',GITHUB_REF:'refs/heads/v1.2.8'},
    {...tagEvent,GITHUB_REF_TYPE:'branch'}, {...tagEvent,GITHUB_REF:'refs/heads/v1.2.8'},
    {...tagEvent,NO_MASTER:'1'}, {...tagEvent,RELEASE_TAG:''},
    {...tagEvent,GITHUB_REF_NAME:''}, {...tagEvent,GITHUB_REF_NAME:'v1.2.9',GITHUB_REF:'refs/tags/v1.2.9'},
    {...tagEvent,GITHUB_REF_NAME:'v1.2.8-rc.1',GITHUB_REF:'refs/tags/v1.2.8-rc.1'},
    {...tagEvent,RELEASE_TAG:'v1.2.7'}, {...tagEvent,GITHUB_EVENT_NAME:'pull_request'},
    {...tagEvent,EXPECTED_SHA:''}, {...tagEvent,EXPECTED_SHA:otherSha},
    {...tagEvent,GITHUB_SHA:''}, {...tagEvent,GITHUB_SHA:otherSha}, {...tagEvent,MISSING_TAG:'1'},
    {...tagEvent,TAG_SHA:otherSha}, {...tagEvent,OUTSIDE_MASTER:'1'},
    {...tagEvent,DIRTY:'1'}, {...tagEvent,EXTRA:'unrelated.txt'},
  ]) {
    for (const args of [['verify'], ['stage','verified-release']]) {
      const result=cli({...event,...androidEnv}, ...args);
      assert.notEqual(result.status,0,JSON.stringify({event,args}));
      assert.doesNotMatch(result.stdout, /identity:PASS/);
      assert.equal(fs.existsSync(path.join(dir,'RELEASE_MANIFEST-android.json')), false);
    }
  }
  for (const event of [tagEvent, {...tagEvent,ANNOTATED:'1'}, {...tagEvent,GITHUB_EVENT_NAME:'workflow_dispatch',RELEASE_TAG:'v1.2.8'}]) {
    assert.match(cli(event,'verify').stdout,/release_identity:PASS/);
  }
});

test('only an exact manual branch event can verify a preview', (t) => {
  const {cli} = eventFixture(t);
  assert.match(cli(branchEvent,'verify-preview').stdout,/preview_identity:PASS/);
  for (const env of [tagEvent, {...branchEvent,RELEASE_TAG:'v1.2.8'}, {...branchEvent,GITHUB_EVENT_NAME:'push'},
    {...branchEvent,GITHUB_REF:'refs/heads/master'}, {...branchEvent,BRANCH_SHA:otherSha},
    {...branchEvent,EXPECTED_SHA:''}, {...branchEvent,GITHUB_SHA:otherSha},
    {...branchEvent,DIRTY:'1'}, {...branchEvent,EXTRA:'untracked.dart'}]) {
    assert.notEqual(cli(env,'verify-preview').status,0);
  }
});

const extensions = {
  macos:'macos-arm64.dmg', windows:'windows-x64.exe', android:'android-arm64-v8a-debug.apk', web:'web.zip',
};
for (const preview of [false, true]) {
  const channel = preview ? 'preview' : 'release';
  const directory = preview ? 'preview-artifacts' : 'verified-release';
  const opposite = preview ? 'verified-release' : 'preview-artifacts';
  const stage = preview ? 'stage-preview' : 'stage';
  const event = preview ? branchEvent : tagEvent;
  const prefix = preview ? 'FlutterForge-preview-' : 'FlutterForge-';
  test(channel + ' stages only the matching product and two channel-specific receipts', (t) => {
    const {cwd, cli} = eventFixture(t);
    const dir = path.join(cwd,directory);
    for (const [platform, suffix] of Object.entries(extensions)) {
      fs.mkdirSync(dir);
      const product = prefix + '1.2.8-' + suffix;
      const manifest = (preview ? 'PREVIEW' : 'RELEASE') + '_MANIFEST-' + platform + '.json';
      const checks = (preview ? 'PREVIEW_' : '') + 'SHA256SUMS-' + platform;
      const env = {...event, RELEASE_PLATFORM:platform, EXTRA:directory + '/' + product};
      fs.writeFileSync(path.join(dir,product),'fixture');
      for (let pass=0; pass<2; pass++) {
        const result = cli(env, stage, directory);
        assert.equal(result.status,0,result.stderr);
        assert.match(result.stdout,new RegExp('^'+channel+'_identity:PASS:'));
      }
      assert.deepEqual(fs.readdirSync(dir).sort(), [product,manifest,checks].sort());
      const data = JSON.parse(fs.readFileSync(path.join(dir,manifest),'utf8'));
      assert.equal(data.tag,preview ? null : 'v1.2.8');
      assert.equal(data.artifact_kind,preview ? 'preview' : 'release_candidate');
      assert.equal(data.release_approved,false);
      assert.equal(data.schema,'flutter_forge.'+channel+'_manifest.v1');
      assert.equal(data.distribution_profile,platform + (preview ? '-preview' : '-full'));
      assert.equal(data.source_sha,sourceSha);
      assert.equal(data.source_ref,event.GITHUB_REF);
      assert.equal(data.build_mode,platform === 'android' ? 'debug' : 'release');
      assert.equal(data.version,'1.2.8+2');
      if (platform === 'android') {
        assert.equal(data.android_verification.signature_status,'verified');
        assert.equal(data.android_verification.signer_trusted,false);
        assert.equal(data.android_verification.version_code,2002);
        assert.equal(data.android_verification.debuggable,true);
        assert.deepEqual(data.android_verification.abis,['arm64-v8a']);
      }
      const sha = require('node:crypto').createHash('sha256').update('fixture').digest('hex');
      assert.deepEqual(data.artifacts,[{name:product,size:7,sha256:sha}]);
      assert.equal(fs.readFileSync(path.join(dir,checks),'utf8'),sha+'  '+product+'\n');
      assert.match(cli(env,stage,opposite).stderr,/must use/);
      assert.equal(fs.existsSync(path.join(cwd,opposite)),false);
      fs.rmSync(dir,{recursive:true});
    }
  });
  test(channel + ' rejects wrong names, mixed outputs, broken APK evidence and changed identity', (t) => {
    const {cwd, cli} = eventFixture(t);
    const dir = path.join(cwd, directory);
    fs.mkdirSync(dir);
    const env = {...event, RELEASE_PLATFORM:'android'};
    const fail = (changes, pattern) => {
      const result = cli({...env,...changes},stage,directory);
      assert.notEqual(result.status,0);
      assert.match(result.stderr,pattern);
      assert.ok(!fs.readdirSync(dir).some(n=>n.endsWith('.json')));
    };
    const wrong = (preview ? 'FlutterForge-' : 'FlutterForge-preview-') + '1.2.8-' + extensions.android;
    const product = prefix + '1.2.8-' + extensions.android;
    fs.writeFileSync(path.join(dir, wrong),'fixture');
    fail({}, /Invalid release output|Missing artifact/);
    fs.renameSync(path.join(dir,wrong),path.join(dir,product));
    for (const extra of ['tracked.txt', 'SHA256SUMS-old', 'PREVIEW_SHA256SUMS-old',wrong]) {
      fs.writeFileSync(path.join(dir,extra),'leftover');
      fail({},/Invalid release output/);
      fs.unlinkSync(path.join(dir,extra));
    }
    fail({EXTRA:'stray.dat'},/Untracked source/);
    fail({EXTRA:opposite+'/'+wrong},/Untracked source/);
    fail({EXPECTED_SHA:otherSha},/quality-gate SHA/);
    fail({GITHUB_SHA:otherSha},/event SHA/);
    fail(preview ? {BRANCH_SHA:otherSha} : {TAG_SHA:otherSha},/differs from checkout/);
    fail(preview ? {RELEASE_TAG:'v1.2.8'} : {OUTSIDE_MASTER:'1'},/manual branch|stable master/);
    for (const invalid of [{NO_SIGNER:'1'}, ...['forest','2002','1.2.8','arm64-v8a','application-debuggable']
      .map(s=>({BAD_PACKAGE:badging.replace(s,'wrong')}))]) {
      fail(invalid,/Android APK not verified/);
    }
    // The directory can be tracked or ignored and absent from ls-files --others.
    const elsewhere = path.join(cwd, 'elsewhere');
    fs.renameSync(dir, elsewhere);
    fs.symlinkSync(elsewhere, dir, 'junction');
    fail({}, /symlink/);
    assert.deepEqual(fs.readdirSync(elsewhere), [product]);
  });
}

// Validate executable lines in their own step, not mentions in comments.
function androidWorkflow(text) {
  const yaml = text.replace(/\r/g, '').replace(/^\s*#.*$/gm, '');
  const [jobs, ...steps] = yaml.split(/^      - /m);
  assert.match(jobs, /^on:\n  workflow_dispatch:\n    inputs:\n      release_tag:\n        description: .+\n        required: true$/m);
  assert.match(jobs, /^permissions:\n  contents: read\n\n/m);
  assert.match(jobs, /^  quality:\n    uses: \.\/\.github\/workflows\/quality\.yml\n    with:\n      ref: \$\{\{ github\.sha \}\}\n  android:\n    needs: quality$/m);
  assert.doesNotMatch(yaml, /release-assets|continue-on-error|^\s*(?:- )?if:|\|\||set \+|contents: write|gh release|action-gh-release/m);
  assert.equal(yaml.match(/^\s*permissions:/gm)?.length, 1);
  const parts = steps.map(step => step.trim().split('\n').map(line => line.trim()).filter(Boolean));
  const command = line => parts.findIndex(lines => lines.includes(line));
  const sha = '${{ needs.quality.outputs.source-sha }}';
  assert.match(parts[0][0], /^uses: actions\/checkout@/);
  assert.equal(parts.filter(lines => lines[0].startsWith('uses: actions/upload-artifact@')).length, 1);
  assert.ok(parts[0].includes('ref: ' + sha) && parts[0].includes('fetch-depth: 0'));
  assert.deepEqual(parts[1].slice(1), [
    'shell: bash', 'env:', 'RELEASE_TAG: ${{ inputs.release_tag }}', 'EXPECTED_SHA: ' + sha, 'run: |',
    'test "$GITHUB_REF_TYPE" = tag', 'test "$GITHUB_REF" = "refs/tags/$RELEASE_TAG"',
    'test "$GITHUB_SHA" = "$EXPECTED_SHA"',
  ]);
  const verify = command('run: node tool/release_metadata.js verify');
  const build = command('run: flutter build apk --debug --target-platform android-arm64 --split-per-abi');
  const copy = command('id: package');
  const stage = command('run: node tool/release_metadata.js stage verified-release');
  const check = command('sha256sum --strict --check SHA256SUMS-android');
  const upload = command('uses: actions/upload-artifact@v4');
  assert.ok(0 < verify && verify < build && build < copy && copy < stage &&
    stage < check && check < upload && upload === parts.length - 1, 'verify → build → copy → stage → check → upload');
  assert.deepEqual(parts[check].slice(1), [
    'shell: bash', 'working-directory: verified-release', 'run: |',
    'test -s RELEASE_MANIFEST-android.json', 'sha256sum --strict --check SHA256SUMS-android',
  ]);
  for (const index of [verify, stage]) {
    assert.ok(parts[index].includes('EXPECTED_SHA: ' + sha));
    assert.ok(parts[index].includes('RELEASE_TAG: ${{ inputs.release_tag }}'));
  }
  assert.ok(parts[stage].includes('RELEASE_PLATFORM: android'));
  assert.ok(parts[build].includes('working-directory: apps/flutter_forge'));
  const raw = 'apps/flutter_forge/build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk';
  const name = 'FlutterForge-${APP_VERSION}-android-arm64-v8a-debug.apk';
  assert.deepEqual(parts[copy].slice(1), [
    'id: package', 'shell: bash', 'run: |', 'mkdir verified-release',
    'APP_VERSION="$(node tool/release_metadata.js version)"',
    `unzip -Z1 ${raw} | grep -Fx 'lib/arm64-v8a/libflutter.so' > /dev/null`,
    `cp ${raw} "verified-release/${name}"`,
    'echo "version=$APP_VERSION" >> "$GITHUB_OUTPUT"',
  ]);
  const version = '${{ steps.package.outputs.version }}';
  assert.deepEqual(parts[upload].slice(1), [
    'with:', 'name: flutter_forge-android-arm64-${{ inputs.release_tag }}', 'path: |',
    'verified-release/' + name.replace('${APP_VERSION}', version),
    'verified-release/RELEASE_MANIFEST-android.json',
    'verified-release/SHA256SUMS-android', 'if-no-files-found: error',
  ]);
}

const androidYaml = () => fs.readFileSync(path.join(__dirname, '../.github/workflows/android-release.yml'), 'utf8');
test('Android workflow stages only the verified ARM64 debug artifact and its two receipts', () => {
  androidWorkflow(androidYaml());
  const generic = fs.readFileSync(path.join(__dirname, '../.github/workflows/release.yml'), 'utf8');
  assert.ok(generic.includes("android) unzip -Z1 apps/flutter_forge/release-assets/*.apk | grep -Fx 'lib/arm64-v8a/libflutter.so' > /dev/null;"));
});

test('Android workflow rejects stale directories, renamed artifacts and bypasses', () => {
  const yaml = androidYaml();
  androidWorkflow(yaml);
  for (const [from, to] of [
    ['mkdir verified-release', 'mkdir release-assets'],
    ['stage verified-release', 'stage release-assets'],
    ['verified-release/FlutterForge-', 'verified-release/wrong-'],
    ['verified-release/SHA256SUMS-android', 'release-assets/*'],
    ['verified-release/RELEASE_MANIFEST-android.json', 'verified-release/*'],
    ['run: node tool/release_metadata.js verify', '# run: node tool/release_metadata.js verify'],
    ['run: node tool/release_metadata.js stage', 'run: echo stage'],
    ['sha256sum --strict --check', 'echo skip'],
    ['test -s RELEASE_MANIFEST-android.json', 'true'],
    ['RELEASE_PLATFORM: android', 'RELEASE_PLATFORM: web'],
    ['--target-platform android-arm64', '--target-platform android-x64'],
    ['verified-release/FlutterForge-${{ steps.package.outputs.version }}', 'verified-release/incorrect'],
    ['needs: quality', 'needs: []'],
    ['required: true', 'required: false'],
    ['ref: ${{ github.sha }}', 'ref: ${{ inputs.release_tag }}'],
    ['test "$GITHUB_REF_TYPE" = tag', 'true'],
    ['test "$GITHUB_REF" = "refs/tags/$RELEASE_TAG"', 'true'],
    ['ref: ${{ needs.quality.outputs.source-sha }}', 'ref: dev'],
    ['EXPECTED_SHA:', 'OTHER_SHA:'],
    ['RELEASE_TAG:', 'OTHER_TAG:'],
    ['grep -Fx', 'grep -q'],
    ['--split-per-abi', '--split-per-abi || true'],
    ['id: package', 'if: false\n        id: package'],
    ['- uses: actions/upload-artifact@v4', '- if: always()\n        uses: actions/upload-artifact@v4'],
    ['contents: read', 'contents: write'],
    ['if-no-files-found: error', 'if-no-files-found: ignore'],
  ]) {
    assert.ok(yaml.includes(from), from);
    assert.throws(() => androidWorkflow(yaml.replace(from, to)), assert.AssertionError, from);
  }
});
function genericWorkflow(text) {
  const yaml = text.replace(/\r/g, '').replace(/^\s*#.*$/gm, '');
  const [jobs,...steps] = yaml.split(/^      - /m);
  assert.match(jobs,/^on:\n  push:\n    tags: \["v\*"\]\n  workflow_dispatch:\s*\npermissions:\n  contents: read$/m);
  assert.match(jobs,/^  quality:\n    uses: \.\/\.github\/workflows\/quality\.yml\n  build:\n    needs: quality$/m);
  assert.doesNotMatch(yaml,/contents: write|continue-on-error|always\(\)|\bset\s+\+|gh release|action-gh-release|RELEASE_TAG:|\|\| true/);
  assert.equal((yaml.match(/actions\/upload-artifact@/g)||[]).length,2);
  const sha = '${{ needs.quality.outputs.source-sha }}';
  assert.ok(steps[0].includes('ref: '+sha+'\n          fetch-depth: 0'));
  const verify = steps.findIndex(s=>s.includes('node tool/release_metadata.js verify'));
  const build = steps.findIndex(s=>s.includes('flutter build '));
  const pack = steps.findIndex(s=>s.includes('id: package'));
  assert.ok(verify > 0 && build > verify && pack > build && pack === steps.length-3);
  for (const i of [verify,pack]) {
    assert.ok(steps[i].includes('EXPECTED_SHA: '+sha));
    assert.ok(steps[i].includes('shell: bash'));
    assert.doesNotMatch(steps[i],/^\s*if:|exit 0|GITHUB_REF_TYPE:|GITHUB_SHA:/m);
  }
  assert.match(steps[verify],/case "\$GITHUB_REF_TYPE" in\s+tag\) node tool\/release_metadata.js verify ;;\s+branch\) node tool\/release_metadata.js verify-preview ;;\s+\*\) exit 1 ;;\s+esac/);
  const script = steps[pack].split('run: |')[1];
  assert.ok(steps[pack].includes('RELEASE_PLATFORM: ${{ matrix.platform }}'));
  assert.match(script,/tag\) output=verified-release; prefix=FlutterForge ;;\s+branch\) output=preview-artifacts; prefix=FlutterForge-preview ;;\s+\*\) exit 1 ;;\s+esac\s+mkdir "\$output"/);
  assert.ok(script.includes('APP_VERSION="$(node tool/release_metadata.js version)"'));
  assert.ok(script.includes('base="$prefix-$APP_VERSION"'));
  for (const [platform,suffix] of Object.entries(extensions)) {
    assert.ok(script.includes(platform+')') && script.includes('file="$base-'+suffix+'"'));
  }
  assert.match(script,/if \[\[ "\$GITHUB_REF_TYPE" == tag \]\]; then\s+node tool\/release_metadata.js stage verified-release\s+else\s+node tool\/release_metadata.js stage-preview preview-artifacts\s+fi\s+echo "file=\$file" >> "\$GITHUB_OUTPUT"\s*$/);
  for (const [index,condition,dir,prefix,name,checks] of [
    [pack+1,"github.ref_type == 'tag'",'verified-release','','RELEASE_MANIFEST','SHA256SUMS'],
    [pack+2,"github.event_name == 'workflow_dispatch' && github.ref_type == 'branch'",'preview-artifacts','preview-','PREVIEW_MANIFEST','PREVIEW_SHA256SUMS'],
  ]) {
    const platform = '${{ matrix.platform }}';
    assert.deepEqual(steps[index].trim().split('\n').slice(1).map(s=>s.trim()),[
      'if: '+condition,'uses: actions/upload-artifact@v4','with:',
      'name: flutter_forge-'+prefix+platform+'-${{ github.sha }}','path: |',
      dir+'/${{ steps.package.outputs.file }}',dir+'/'+name+'-'+platform+'.json',dir+'/'+checks+'-'+platform,
      'if-no-files-found: error','retention-days: 14',
    ]);
  }
}

test('generic workflow verifies before building, and keeps preview and tagged uploads disjoint', () => {
  const text = fs.readFileSync(path.join(__dirname,'../.github/workflows/release.yml'),'utf8');
  genericWorkflow(text);
  for (const [from,to] of [
    ['needs: quality','needs: []'], ['EXPECTED_SHA:','OTHER:'], ['fetch-depth: 0','fetch-depth: 1'],
    ['branch) node tool/release_metadata.js verify-preview','branch) true'],
    ['branch) output=preview-artifacts','branch) output=verified-release'],
    ['stage-preview preview-artifacts','stage verified-release'],
    ['stage verified-release','stage-preview preview-artifacts'],
    ['mkdir "$output"','mkdir -p "$output"'], ['prefix=FlutterForge-preview','prefix=FlutterForge'],
    ['case "$GITHUB_REF_TYPE"', 'set +e; case "$GITHUB_REF_TYPE"'],
    ['flutter_forge-preview-', 'flutter_forge-'], ['if: github.ref_type', 'if: github.event_name'],
    ['preview-artifacts/PREVIEW_MANIFEST-', 'verified-release/RELEASE_MANIFEST-'],
    ['verified-release/${{ steps.package.outputs.file }}','verified-release/*'],
    ['if-no-files-found: error','if-no-files-found: ignore'], ['contents: read','contents: write'],
  ]) {
    assert.ok(text.includes(from),from);
    assert.throws(()=>genericWorkflow(text.replace(from,to)),assert.AssertionError,from);
  }
});

test('deployment and packaging cannot bypass quality dependencies', () => {
  for (const name of ['deploy-pages.yml', 'deploy-cloudflare-pages.yml', 'release.yml', 'android-release.yml']) {
    const text = fs.readFileSync(path.join(__dirname, '../.github/workflows', name), 'utf8');
    assert.match(text, /uses: \.\/\.github\/workflows\/quality.yml/);
    assert.match(text, /needs: quality/);
    assert.doesNotMatch(text, /gh release (create|upload)|continue-on-error/);
  }
});

test('release CLI verifies exact clean source and rejects dirty or unrelated tag commits', (t) => {
  const {execFileSync} = require('node:child_process');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'forge-release-source-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  fs.mkdirSync(path.join(dir, 'apps/flutter_forge'), {recursive:true});
  const pubspec = path.join(dir, 'apps/flutter_forge/pubspec.yaml');
  fs.writeFileSync(pubspec, 'version: 1.2.8+2\n');
  const gitExe = process.platform === 'darwin' && fs.existsSync('/Library/Developer/CommandLineTools/usr/bin/git')
    ? '/Library/Developer/CommandLineTools/usr/bin/git' : 'git';
  const git = (...args) => execFileSync(gitExe, args, {cwd:dir, encoding:'utf8', stdio:'pipe'}).trim();
  git('init', '-q');
  git('symbolic-ref', 'HEAD', 'refs/heads/master');
  git('config', 'user.name', 'Release fixture');
  git('config', 'user.email', 'fixture@example.invalid');
  git('add', '.');
  git('commit', '-qm', 'fixture');
  const sha = git('rev-parse', 'HEAD');
  git('update-ref', 'refs/remotes/origin/master', sha);
  git('tag', 'v1.2.8');
  const env = {...process.env, ...tagEvent, RELEASE_TAG:'v1.2.8', EXPECTED_SHA:sha, GITHUB_SHA:sha};
  if (gitExe !== 'git') env.PATH = `${path.dirname(gitExe)}:${env.PATH}`;
  const verify = (extra = {}) => execFileSync(process.execPath, [path.join(__dirname, 'release_metadata.js'), 'verify'], {cwd:dir, env:{...env, ...extra}, encoding:'utf8', stdio:'pipe'});
  assert.match(verify(), /release_identity:PASS/);
  assert.throws(() => verify({EXPECTED_SHA:'wrong'}), /Checkout differs/);
  const untracked = path.join(dir, 'apps/flutter_forge/lib/extra.dart');
  fs.mkdirSync(path.dirname(untracked), {recursive:true});
  fs.writeFileSync(untracked, 'const extra = true;');
  assert.throws(() => verify(), /Untracked source\/input/);
  fs.rmSync(untracked);
  const staging = path.join(dir, 'verified-release');
  const sdk = JSON.parse(execFileSync('flutter', ['--version','--machine'], {encoding:'utf8', shell:process.platform === 'win32'}));
  // The CLI fixture uses plain text artifacts. Supply only synthetic Android tool output.
  const mock = androidFixture(t);
  const stage = (platform, directory = 'verified-release') => execFileSync(process.execPath,
    [...(platform === 'android' ? ['--require',mock] : []),path.join(__dirname, 'release_metadata.js'), 'stage', directory],
    {cwd:dir, env:{...env, RELEASE_PLATFORM:platform}, encoding:'utf8', stdio:'pipe'});
  for (const [platform, suffix, raw] of [
    ['macos', 'macos-arm64.dmg', 'release-assets/FlutterForge-1.2.8-macos-arm64.dmg'],
    ['windows', 'windows-x64.exe', 'flutter_forge-setup-x64.exe'],
    ['android', 'android-arm64-v8a-debug.apk', 'apps/flutter_forge/release-assets/flutter_forge-android-arm64-debug.apk'],
    ['web', 'web.zip', null],
  ]) {
    fs.mkdirSync(staging);
    const artifact = `FlutterForge-1.2.8-${suffix}`;
    fs.writeFileSync(path.join(staging, artifact), 'artifact fixture');
    if (raw) {
      fs.mkdirSync(path.dirname(path.join(dir, raw)), {recursive:true});
      fs.writeFileSync(path.join(dir, raw), 'raw artifact fixture');
    }
    assert.match(stage(platform), /release_identity:PASS/);
    assert.match(stage(platform), /release_identity:PASS/);
    assert.throws(() => verify(), /Untracked source\/input/);
    assert.throws(() => stage(platform, 'other-output'), /must use verified-release/);
    assert.throws(() => stage(platform === 'web' ? 'macos' : 'web'), /Untracked source\/input/);
    const extra = path.join(staging, 'extra.dart');
    fs.writeFileSync(extra, 'untracked source');
    assert.throws(() => stage(platform), /Untracked source\/input/);
    fs.rmSync(extra);
    const manifest = path.join(staging, `RELEASE_MANIFEST-${platform}.json`);
    assert.equal(JSON.parse(fs.readFileSync(manifest, 'utf8')).engineRevision, sdk.engineRevision || null);
    fs.rmSync(manifest);
    fs.symlinkSync(pubspec, manifest);
    assert.throws(() => stage(platform), /Invalid release output/);
    fs.rmSync(staging, {recursive:true});
    if (raw) fs.rmSync(path.join(dir, raw));
  }
  fs.symlinkSync(path.join(dir, 'apps'), staging, 'junction');
  assert.throws(() => stage('web'), /Untracked source\/input|symlink/);
  fs.unlinkSync(staging);
  fs.appendFileSync(pubspec, '# dirty\n');
  assert.throws(() => verify(), /Source changed/);
  git('add', '.');
  git('commit', '-qm', 'candidate outside stable ref');
  git('tag', '-f', 'v1.2.8');
  const unrelated = git('rev-parse', 'HEAD');
  assert.throws(() => verify({EXPECTED_SHA:unrelated, GITHUB_SHA:unrelated}), /outside stable master/);
});

test('producer metadata binds architecture and normalized measured toolchain', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'forge-provenance-'));
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}));
  for (const [platform, extension, architecture] of [['macos','dmg','arm64'],['windows','exe','x64'],['android','apk','arm64-v8a'],['web','zip','not applicable']]) {
    const artifact = path.join(dir, `fixture.${extension}`);
    fs.writeFileSync(artifact, 'artifact fixture');
    const data = metadata(dir, {platform, toolchain:{flutter:'3.47.2',node:'24.3.0'}}, missing);
    assert.equal(data.architecture, architecture);
    assert.deepEqual(data.toolchain, {flutter:'3.47.2',node:'24'});
    assert.throws(() => metadata(dir, {platform}), /toolchain evidence/);
    fs.rmSync(artifact);
  }
  assert.throws(() => releaseToolchain({flutter:'unknown',node:'24'}), /toolchain evidence/);
});
