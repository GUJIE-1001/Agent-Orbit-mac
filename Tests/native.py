"""Local native messaging protocol test. No browser, login or network required."""
import json,os,socket,struct,subprocess,tempfile,time,sys,selectors,secrets,shutil,pwd,uuid
from pathlib import Path
from contextlib import contextmanager
binary=os.environ.get('ORBIT_NATIVE_TEST_BINARY','build/GeminiLink')
link_check=os.environ.get('ORBIT_CLIENT_TEST_BINARY','build/link-check')
origin="chrome-extension://"+Path("Browser/Native/extension-id.txt").read_text().strip()+"/"
@contextmanager
def temporary_home():
    # Keep fixtures under build/ and fit the 104-byte macOS Unix socket path.
    parent = Path.cwd() / 'build'
    if len(os.fsencode(parent / '.1234/Library/Application Support/Agent Island/usage.sock')) >= 104:
        with tempfile.TemporaryDirectory(prefix='.t-',dir='/private/tmp') as root:
            yield root
        return
    root = parent / ('.' + secrets.token_hex(2))
    root.mkdir(mode=0o700)
    try:
        yield str(root)
    finally:
        shutil.rmtree(root)

@contextmanager
def fakechrome():
    with temporary_home() as home:
        # bridge.c disables CFMessagePort delivery for a synthetic HOME.
        assert Path(home).resolve()!=Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()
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
def post(proc,msg):
    buf=msg if isinstance(msg,bytes) else json.dumps(msg).encode()
    proc.stdin.write(struct.pack('<I',len(buf))+buf);proc.stdin.flush()
def request_frame(proc,timeout=3):
    with selectors.DefaultSelector() as selector:
        selector.register(proc.stdout,selectors.EVENT_READ)
        if not selector.select(timeout):raise RuntimeError('frame not received')
    header=proc.stdout.read(4)
    return json.loads(proc.stdout.read(struct.unpack('<I',header)[0]))
def respond(proc,timeout=3,provider=None,turns=()):
    request=request_frame(proc,timeout)
    if provider:
        assert request=={'op':'plan','id':11,'provider':provider}
        msg=dict(id=11,provider=provider,windows=[dict(minutes=300,usedPercent=8.5,reset=(int(time.time())+3600)*1000)])
    else:
        assert set(request)=={'op','id'} and request['op']=='usage'
        msg=dict(id=request['id'],session=78,week=96,sessionReset=int(time.time())+2200,weekReset=int(time.time())+500000)
    for turn in turns:post(proc,turn)
    post(proc,msg)
    return msg
def client(path,command,extra=b''):
    sock=socket.socket(socket.AF_UNIX)
    sock.settimeout(4)
    sock.connect(path)
    sock.sendall(command+struct.pack('<I',11)+extra)
    return sock
if __name__=='__main__':
    key=str(uuid.uuid4())
    task=dict(op='turn',provider='doubao',key=key,state='running')
    waiting=dict(task,state='permission',request=str(uuid.uuid4()))
    done=dict(task,state='done',tokens=10**12)
    ready=b'{"op":"deepReady"}'
    with fakechrome() as (proc,path,home):
        for provider in ('grok','deepseek','kimi','minimax','glm','qwen','doubao','tencent','baidu'):
            post(proc,dict(task,provider=provider))
        post(proc,dict(reversed(list(waiting.items()))))
        with client(path,b'P') as s:assert json.loads(s.recv(1024))=={'ready':True}
        with client(path,b'Q') as s:
            msg=respond(proc,turns=[dict(waiting,state='question'),dict(task,tokens=0),done])
            assert json.loads(s.recv(1024))==msg
        with client(path,b'Q') as s:assert json.loads(s.recv(1024))['error']=='busy'
        with client(path,b'X') as s:assert s.recv(1024)==b''
        with client(path,b'\x02') as s:assert s.recv(1024)==b''
        for tag,name in {1:'grok',3:'kimi',4:'minimax',5:'glm',6:'qwen',7:'doubao',8:'tencent',9:'baidu'}.items():
            with client(path,bytes([tag])) as s:
                msg=respond(proc,provider=name,turns=[dict(task,state='failed'),dict(task,state='cancelled')])
                assert json.loads(s.recv(1024))==msg
        print("PASS eight explicit plan-page commands, reserved DeepSeek tag refused")
        for bad in (b'',struct.pack('<IIi',1672531200,1672617600,0)):
            with client(path,b'D',bad) as s:
                try:assert s.recv(1024)==b''
                except ConnectionResetError:pass
        print("PASS retired platform command refused by native host")
        for bad in (b'short',b'x'*36,str(uuid.UUID(int=0)).encode(),key.encode()+b'/url'):
            with client(path,b'R',bad) as s:
                s.shutdown(socket.SHUT_WR)
                try:assert s.recv(1024)==b''
                except ConnectionResetError:pass
        for visible in (True,False):
            with client(path,b'R',key.encode()) as s:
                assert request_frame(proc)==dict(op='reveal',id=11,key=key)
                post(proc,dict(task,state='cleared'))
                post(proc,dict(id=11,visible=visible))
                assert json.loads(s.recv(1024))==dict(id=11,visible=visible)
        print("PASS isolated task announcements during usage, plan, and UUID-only tab reveal")
    print('PASS extension origin, local-only socket permissions, Chrome frames, double refresh, EOF cleanup')

    raw=json.dumps(task).encode()
    for invalid in (
        ready,dict(op='deepReady',account='x'),dict(op='deepReady',id=11),dict(op='deepready'),
        ready+b'{}',ready[:-1]+b',"op":"deepReady"}',ready+b'\x00',
        dict(task,op='reveal'),dict(task,provider='other'),dict(task,state='unknown'),
        dict(task,key='x'*36),dict(task,key=str(uuid.UUID(int=0))),dict(task,url='https://invalid'),
        dict(task,id=11),dict(task,tokens=-1),dict(task,tokens=True),dict(task,tokens=0.1),
        dict(task,tokens=10**12+1),dict(task,request=key),dict(waiting,tokens=1),
        dict(waiting,request='invalid'),raw[:-1]+b',"state":"done"}',raw+b'\x00',raw+b'{}',
        raw.replace(b'turn',br't\u0075rn'),b'',b' '*1025):
        with fakechrome() as (proc,path,home):
            post(proc,invalid)
            assert proc.wait(2)==0 and proc.stdout.read()==b''
    for invalid in (dict(id=12,visible=True),dict(id=11,visible='yes'),dict(id=11,visible=True,url='x')):
        with fakechrome() as (proc,path,home):
            with client(path,b'R',key.encode()) as s:
                assert request_frame(proc)==dict(op='reveal',id=11,key=key)
                post(proc,invalid)
                assert s.recv(1024)==b''
            assert proc.wait(2)==0
    print("PASS malformed frames, task field restrictions, and reveal response validation")
    for invalid in (b'{"id":11,"session":80}'.ljust(1025),raw.ljust(1025),dict(id=12,session=96)):
        with fakechrome() as (proc,path,home):
            with client(path,b'Q') as s:
                assert request_frame(proc)['id']==11
                post(proc,invalid)
                assert s.recv(1024)==b''
            assert proc.wait(2)==0
    print("PASS reject oversized replies, oversized turns and mismatched nonce")

    if '--client' in sys.argv:
        with fakechrome() as (proc,path,home):
            cli=subprocess.Popen([link_check,'--socket',path,'--read'],stdout=subprocess.PIPE,text=True)
            respond(proc)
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
