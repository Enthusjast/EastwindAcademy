"""Prepare a read-only WSB payload; never launch or modify the host installation."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import uuid
import xml.etree.ElementTree as ET

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--directory',type=Path,required=True)
parser.add_argument('--windows-directory',required=True)
parser.add_argument('--baseline-setup',type=Path,required=True)
parser.add_argument('--node-zip',type=Path,required=True)
parser.add_argument('--pnpm-package',type=Path,required=True)
parser.add_argument('--store',type=Path,required=True)
parser.add_argument('--ffmpeg',type=Path,required=True)
args=parser.parse_args()
root=Path(__file__).resolve().parents[2]
job=args.directory.resolve()
job.mkdir(parents=True,exist_ok=False)
inputs=job/'inputs'; outputs=job/'outputs'; inputs.mkdir();outputs.mkdir()
identity=str(uuid.uuid4())
files={
 'baseline-setup.exe':args.baseline_setup,
 'latest-setup.exe':root/'artifacts/EastwindAcademy-0.1.0-setup.exe',
 'player.zip':root/'artifacts/EastwindAcademy-0.1.0-windows.zip',
 'source.zip':root/'artifacts/EastwindAcademy-0.1.0-source.zip',
 'node.zip':args.node_zip,
 'verify-sandbox.ps1':Path(__file__).with_name('verify-sandbox.ps1'),
 'backup-restore.cjs':Path(__file__).with_name('backup-restore.cjs'),
}
for name,path in files.items():shutil.copy2(path,inputs/name)
shutil.copytree(args.pnpm_package,inputs/'pnpm')
shutil.copytree(args.store,inputs/'store')
(inputs/'ffmpeg').mkdir()
for name in ['ffmpeg.exe','ffprobe.exe']:shutil.copy2(args.ffmpeg/name,inputs/'ffmpeg'/name)
def digest(path):
 with path.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
# Windows PowerShell 5.1 needs a BOM for the Chinese installation paths.
script=inputs/'verify-sandbox.ps1';script.write_text(script.read_text(encoding='utf-8'),encoding='utf-8-sig')
metadata=json.loads((root/'artifacts/BUILD-METADATA.json').read_text())
manifest={'jobId':identity,'buildCommit':metadata['gitCommit'],'playerSha256':digest(root/'artifacts/windows/EastwindAcademy.exe'),'payloadSha256':{name:digest(inputs/name) for name in files}}
if manifest['payloadSha256']['baseline-setup.exe']==manifest['payloadSha256']['latest-setup.exe']:raise SystemExit('A distinct baseline installer is required')
(inputs/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
(inputs/'SANDBOX-ONLY.marker').write_text(identity+'\n')
config=ET.Element('Configuration')
for key,value in [('VGpu','Disable'),('Networking','Disable'),('AudioInput','Disable'),('VideoInput','Disable'),('ClipboardRedirection','Disable'),('PrinterRedirection','Disable'),('MemoryInMB','4096')]:ET.SubElement(config,key).text=value
folders=ET.SubElement(config,'MappedFolders')
for name,target,readonly in [('inputs','C:\\EastwindInput','true'),('outputs','C:\\EastwindOutput','false')]:
 folder=ET.SubElement(folders,'MappedFolder');ET.SubElement(folder,'HostFolder').text=args.windows_directory+'\\'+name;ET.SubElement(folder,'SandboxFolder').text=target;ET.SubElement(folder,'ReadOnly').text=readonly
ET.SubElement(ET.SubElement(config,'LogonCommand'),'Command').text='powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\\EastwindInput\\verify-sandbox.ps1'
ET.indent(config)
ET.ElementTree(config).write(job/'acceptance.wsb',encoding='utf-8',xml_declaration=True)
print(json.dumps({'jobId':identity,'directory':str(job),'buildCommit':metadata['gitCommit'],'networking':False}))
