// Publish only the signed APK, never signing keys. Uses the existing Git login.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const {spawnSync} = require('node:child_process');
const root = path.resolve(__dirname, '..');
const repo = 'Oneul-Economy/Oneul-Economy';
function git(args, options = {}) {
  const result = spawnSync('git', ['-c', `safe.directory=${path.resolve(root, '..').replaceAll('\\', '/')}`, ...args], {
    cwd: root, encoding: 'utf8', windowsHide: true,
    env: {...process.env, GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never'}, ...options
  });
  if (result.status !== 0) throw new Error('Git authentication or command failed. Sign in to GitHub for this repository first.');
  return result.stdout.trim();
}
async function main() {
  const metadata = JSON.parse(fs.readFileSync(path.join(root, 'hosting/downloads/release.json'), 'utf8'));
  const apk = fs.readFileSync(path.join(root, 'hosting/downloads/oneul-economy.apk'));
  const hash = crypto.createHash('sha256').update(apk).digest('hex');
  if (hash !== metadata.sha256) throw new Error('APK hash differs from release metadata. Rebuild before publishing.');
  const credential = process.env.GITHUB_TOKEN ? null : git(['credential', 'fill'], {
    input: `protocol=https\nhost=github.com\npath=${repo}.git\n\n`
  });
  // Credential helper output stays in memory and is never printed.
  const token = process.env.GITHUB_TOKEN || credential.split(/\r?\n/).find(line => line.startsWith('password='))?.slice(9);
  if (!token) throw new Error('No GitHub credential is available.');
  const headers = {Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'User-Agent': 'oneul-economy-release'};
  async function api(route, options = {}) {
    const response = await fetch(`https://api.github.com/repos/${repo}${route}`, {headers, ...options});
    if (!response.ok) {
      if (response.status === 404 && options.allowMissing) return null;
      throw new Error(`GitHub API ${response.status}: ${route}`);
    }
    return response.json();
  }
  const repository = await api('');
  if (repository.private || !repository.permissions?.push) throw new Error('A public repository with write permission is required.');
  const tag = `v${metadata.version}-android.${metadata.build}`;
  let release = await api(`/releases/tags/${tag}`, {allowMissing: true});
  if (!release) {
    release = await api('/releases', {
      method: 'POST', headers: {...headers, 'Content-Type': 'application/json'},
      body: JSON.stringify({tag_name: tag, target_commitish: git(['rev-parse', 'HEAD']),
        name: `오늘의 경제 Android ${metadata.version} (${metadata.build})`, draft: true,
        body: `Android 7.0 이상에서 설치할 수 있는 서명된 APK입니다.\n\n다운로드한 oneul-economy.apk를 열어 설치하세요.\n\nSHA-256: ${hash}\n\n시세 연결 확인은 추후 진행 예정입니다.`})
    });
  }
  const existing = release.assets.find(asset => asset.name === 'oneul-economy.apk');
  let asset = existing;
  if (existing && existing.digest !== `sha256:${hash}`) throw new Error('An APK with this release name already exists. Increase the build number instead of overwriting it.');
  if (!existing) {
    const upload = new URL(release.upload_url.split('{')[0]);
    if (upload.hostname !== 'uploads.github.com') throw new Error('Unexpected upload host.');
    upload.searchParams.set('name', 'oneul-economy.apk');
    const response = await fetch(upload, {method: 'POST', headers: {...headers, 'Content-Type': 'application/vnd.android.package-archive'}, body: apk});
    if (!response.ok) throw new Error(`APK upload failed: ${response.status}`);
    asset = await response.json();
  }
  if (release.draft) release = await api(`/releases/${release.id}`, {
    method: 'PATCH', headers: {...headers, 'Content-Type': 'application/json'}, body: JSON.stringify({draft: false})
  });
  const configPath = path.join(root, 'firebase.json');
  const config = JSON.parse(fs.readFileSync(configPath, 'utf8'));
  config.hosting.ignore = [...new Set([...config.hosting.ignore, '**/*.apk'])];
  config.hosting.redirects = [{source: '/downloads/oneul-economy.apk', destination: asset.browser_download_url, type: 302}];
  fs.writeFileSync(configPath, JSON.stringify(config, null, 2) + '\n');
  console.log(`Published release: ${release.html_url}`);
  console.log(`APK: ${asset.browser_download_url}`);
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
