#!/usr/bin/python3
"""Stage a local unpacked extension and a single-user Chrome native host."""
import base64, hashlib, json, os, shutil, subprocess
from pathlib import Path
src=Path(__file__).resolve().parent
directory=Path.home()/"Library/Application Support/Agent Island"
bundle=directory/"GeminiBridge"
binfile=directory/"GeminiLink"
hosts=Path.home()/"Library/Application Support/Google/Chrome/NativeMessagingHosts"
host_name="local.clearlove.agentisland.gemini"
manifest=hosts/(host_name+".json")
pub=json.loads((src/"GeminiBridge/manifest.json").read_text())["key"]
extension="".join(chr(97+int(ch,16)) for ch in hashlib.sha256(base64.b64decode(pub)).hexdigest()[:32])
if extension!=(src/"Native/extension-id.txt").read_text().strip():raise SystemExit("Extension ID mismatch")
if directory.is_symlink() or hosts.is_symlink():raise SystemExit("Unexpected path")
os.umask(0o077)
directory.mkdir(exist_ok=True,mode=0o700)
if directory.stat().st_uid!=os.getuid() or directory.stat().st_mode&0o022:raise SystemExit("Unexpected directory permissions")
hosts.mkdir(exist_ok=True,mode=0o700)
if manifest.exists() or binfile.exists() or bundle.exists():raise SystemExit("Files already exist. No changes.")
subprocess.run(['/usr/bin/codesign','--verify','--strict',str(src.parent/'build/GeminiLink')],check=True)
bundle.mkdir(mode=0o700)
for name in ['manifest.json','meter.js','worker.js']:
    shutil.copyfile(src/'GeminiBridge'/name,bundle/name)
shutil.copyfile(src.parent/'build/GeminiLink',binfile)
binfile.chmod(0o700)
host={"name":host_name,"description":"Agent Island Gemini usage relay","path":str(binfile),"type":"stdio",
      "allowed_origins":["chrome-extension://"+extension+"/"]}
with manifest.open("x") as f:json.dump(host,f,indent=2)
print("Local files verified",all((bundle/n).read_bytes()==(src/'GeminiBridge'/n).read_bytes() for n in ['manifest.json','meter.js','worker.js']))
print("Host",manifest,"\nExtension",bundle,"\nID",extension)

