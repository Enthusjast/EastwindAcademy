"""Package tested source, a production-only server workspace, and the native player.
Run after pnpm verify, native export, and NSIS. Never copies .env or user data.
"""
import hashlib
import json
from pathlib import Path
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'artifacts'
VERSION = json.loads((ROOT / 'package.json').read_text())['version']
OUT.mkdir(exist_ok=True)
prefix = 'EastwindAcademy-' + VERSION

def write_zip(name, files, replacements=None):
    replacements = replacements or {}
    with zipfile.ZipFile(OUT / name, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for relative, path in files:
            if relative.endswith('/.env') or relative == '.env':
                raise RuntimeError('Refusing to package environment secrets')
            if relative in replacements:
                archive.writestr(relative, replacements[relative])
            else:
                archive.write(path, relative)

# Runtime scripts use emitted JavaScript. Dependency declarations remain identical
# to the lockfile; pnpm install --prod --frozen-lockfile needs no TypeScript build.
root_package = json.loads((ROOT / 'package.json').read_text())
root_package['scripts'] = {name: 'pnpm --filter @eastwind/server ' + name for name in ['start', 'migrate', 'backup']}
server_package = json.loads((ROOT / 'server/package.json').read_text())
server_package['scripts'] = {
    'start': 'node --env-file-if-exists=.env dist/server.js',
    'migrate': 'node --env-file-if-exists=.env dist/db/migrate.js',
    'backup': 'node --env-file-if-exists=.env dist/db/backup.js',
}
files = [(name, ROOT / name) for name in ['package.json', 'pnpm-lock.yaml', 'pnpm-workspace.yaml', 'shared/package.json', 'server/package.json', 'server/.env.example']]
for folder in ['server/dist', 'shared/dist', 'content', 'deploy', 'docs']:
    files += [(path.relative_to(ROOT).as_posix(), path) for path in sorted((ROOT / folder).rglob('*')) if path.is_file()]
readme = 'Server runtime: Node24 + pnpm12.3.4 + ffmpeg/ffprobe. Run pnpm install --prod --frozen-lockfile, copy server/.env.example to server/.env, configure production variables, then pnpm migrate and pnpm start. See docs/DEPLOYMENT.md. Development, tests, and asset CLI use the separate complete source archive. No credentials or user data are included.\n'
files.append(('README-server.txt', ROOT / 'README.md'))
write_zip(prefix + '-server.zip', files, {'package.json': json.dumps(root_package, ensure_ascii=False, indent=2) + '\n', 'server/package.json': json.dumps(server_package, ensure_ascii=False, indent=2) + '\n', 'README-server.txt': readme})
subprocess.run(['node', str(ROOT / 'tools/stage-audio-tools.ts'), str(OUT / 'windows/audio-tools'), str(OUT / 'windows/audio-tools')], cwd=ROOT, check=True)
write_zip(prefix + '-windows.zip', [(path.relative_to(OUT / 'windows').as_posix(), path) for path in sorted((OUT / 'windows').rglob('*')) if path.is_file()])
tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
write_zip(prefix + '-source.zip', [(name, ROOT / name) for name in tracked if name and (ROOT / name).is_file()])
commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT).decode().strip()
artifacts = {}
for suffix in ['-setup.exe', '-windows.zip', '-server.zip', '-source.zip']:
    path = OUT / (prefix + suffix)
    if not path.is_file():
        raise RuntimeError('Missing artifact: ' + path.name)
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(chunk)
    artifacts[path.name] = {'sha256': digest.hexdigest(), 'bytes': path.stat().st_size}
(OUT / 'SHA256SUMS.txt').write_text(''.join(value['sha256'] + '  ' + name + '\n' for name, value in artifacts.items()))
(OUT / 'BUILD-METADATA.json').write_text(json.dumps({'version': VERSION, 'gitCommit': commit, 'platform': 'windows-x86_64', 'signed': False, 'sourceDirty': bool(subprocess.check_output(['git','status','--porcelain'], cwd=ROOT).strip()), 'formalAcceptance': 'pending', 'realModelAcceptance': 'deferred by project owner', 'artifacts': artifacts}, ensure_ascii=False, indent=2) + '\n')
print(json.dumps({'version': VERSION, 'gitCommit': commit, 'artifacts': artifacts}, ensure_ascii=False))
