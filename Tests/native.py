"""Local native messaging protocol test. No browser, login or network required."""
import json,os,socket,struct,subprocess,tempfile,time,sys,selectors
from pathlib import Path
from contextlib import contextmanager
binary='build/GeminiLink'
origin="chrome-extension://"+Path("Browser/Native/extension-id.txt").read_text().strip()+"/"
@contextmanager
def fakechrome():
    # Keep fixtures in the checkout when the 104-byte macOS socket path fits.
    parent = Path.cwd()
    if len(os.fsencode(parent / '.t-12345678/Library/Application Support/Agent Island/usage.sock')) >= 104:
        parent = Path('/private/tmp')
    with tempfile.TemporaryDirectory(dir=parent,prefix='.t-') as home:
        path=Path(home)/'Library/Application Support/Agent Island'
        path.mkdir(mode=0o700,parents=True)
        env=dict(os.environ,HOME=home)
        assert subprocess.call([binary,'chrome-extension://other/'],env=env)!=0
        proc=subprocess.Popen([binary,origin],env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE)
        try:
            sock=str(path/'usage.sock')
            for _ in range(50):
                if os.path.exists(sock):break
                if proc.poll()!=None:raise RuntimeError('bridge failed: '+str(proc.returncode))
                time.sleep(.02)
            assert os.stat(sock).st_mode&0o077==0
            yield proc,sock,home
        finally:
            proc.stdin.close()
            proc.wait(3)
            assert not os.path.exists(sock)
def respond(proc,timeout=3):
    with selectors.DefaultSelector() as selector:
        selector.register(proc.stdout,selectors.EVENT_READ)
        if not selector.select(timeout):raise RuntimeError('frame not received')
    header=proc.stdout.read(4)
    request=json.loads(proc.stdout.read(struct.unpack('<I',header)[0]))
    assert set(request)=={'op','id'} and request['op']=='usage'
    msg=dict(id=request['id'],session=78,week=96,sessionReset=int(time.time())+2200,weekReset=int(time.time())+500000)
    buf=json.dumps(msg).encode()
    proc.stdin.write(struct.pack('<I',len(buf))+buf);proc.stdin.flush()
    return msg
def client(path,command):
    sock=socket.socket(socket.AF_UNIX)
    sock.settimeout(4)
    sock.connect(path)
    sock.sendall(command+struct.pack('<I',11))
    return sock
if __name__=='__main__':
    with fakechrome() as (proc,path,home):
        with client(path,b'P') as s:assert json.loads(s.recv(1024))=={'ready':True}
        with client(path,b'Q') as s:
            msg=respond(proc)
            assert json.loads(s.recv(1024))==msg
        with client(path,b'Q') as s:assert json.loads(s.recv(1024))['error']=='busy'
        with client(path,b'X') as s:assert s.recv(1024)==b''
    print('PASS extension origin, local-only socket permissions, Chrome frames, double refresh, EOF cleanup')

    if '--client' in sys.argv:
        with fakechrome() as (proc,path,home):
            cli=subprocess.Popen(['build/link-check','--socket',path,'--read'],stdout=subprocess.PIPE,text=True)
            record=respond(proc)
            out=cli.communicate(timeout=6)[0]
            print(out)
            assert cli.returncode==0 and 'left 78 96' in out
        print("PASS Swift to native host to Chrome fixture and back")
    if '--timing' in sys.argv:
        with fakechrome() as (proc,path,home):
            with subprocess.Popen(['build/live-task','--socket',path]) as cli:
                for n in range(3):respond(proc,12)
                assert cli.wait(13)==0
                assert proc.poll() is None
        print("PASS real timer and isolated relay")
