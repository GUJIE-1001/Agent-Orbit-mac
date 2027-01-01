// Chrome owns this process. No TCP listener, files containing account data,
// system daemon or interval timers. One pipe for Chrome and one local socket.
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <sys/un.h>
#include <sys/time.h>
#include <poll.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <stdbool.h>
#include <errno.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <time.h>
#include <pwd.h>
#include <uuid/uuid.h>
#include <CoreFoundation/CoreFoundation.h>
#ifndef EXTENSION_ID
#error EXTENSION_ID is required
#endif
static char endpoint[sizeof(((struct sockaddr_un *)0)->sun_path)];
static int64_t millis(void) {return (int64_t)(clock_gettime_nsec_np(CLOCK_MONOTONIC)/1000000);}
static bool transfer(int fd,void *ptr,size_t len,bool sendData,int timeout) {
    unsigned char *p=ptr;
    const int64_t deadline=millis()+timeout;
    while(len) {
        int64_t remaining=deadline-millis();
        if(remaining<=0) return false;
        struct pollfd f={.fd=fd,.events=sendData?POLLOUT:POLLIN};
        int n=poll(&f,1,(int)remaining);
        if(n<0 && errno==EINTR) continue;
        if(n<=0 || !(f.revents&f.events)) return false;
        ssize_t part=sendData?write(fd,p,len):read(fd,p,len);
        if(part<0 && errno==EINTR) continue;
        if(part<=0) return false;
        p+=part;
        len-=(size_t)part;
    }
    return true;
}
// Task announcements are intentionally a tiny subset of JSON: a flat
// object, distinct known fields, unescaped ASCII identifiers and optional
// unsigned decimal counts. Never relay arbitrary JSON to the application.
static const char *spaces(const char *p) {return p+strspn(p," \t\r\n");}
static bool consume(const char **cursor,char expected) {
    const char *p=spaces(*cursor);
    if(*p!=expected) return false;
    *cursor=p+1;
    return true;
}
static bool word(const char **cursor,char *dest,size_t cap) {
    if(!consume(cursor,'"')) return false;
    const char *p=*cursor;
    size_t n=strspn(p,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-");
    if(!n || n>=cap || p[n]!='"') return false;
    memcpy(dest,p,n);dest[n]=0;
    *cursor=p+n+1;
    return true;
}
static bool decimal(const char **cursor,uint64_t *number) {
    const char *p=spaces(*cursor);
    size_t n=strspn(p,"0123456789");
    if(!n || n>13 || (n>1 && *p=='0')) return false;
    *number=strtoull(p,NULL,10);
    *cursor=p+n;
    return *number<=1000000000000ULL;
}
static bool identifier(const char *p) {
    uuid_t id;
    return strlen(p)==36 && uuid_parse(p,id)==0 && !uuid_is_null(id);
}
static bool turnPacket(const char *p,char out[256]) {
    static const char *const fields[]={"op","provider","key","state","tokens","request"};
    static const char *const providers[]={"grok","deepseek","kimi","minimax","glm","qwen","doubao","tencent","baidu",NULL};
    static const char *const states[]={"running","permission","question","done","failed","cancelled","cleared",NULL};
    if(!consume(&p,'{')) return false;
    char values[6][37]={{0}};
    uint64_t tokens=0;
    unsigned seen=0;
    do {
        char key[16];
        if(!word(&p,key,sizeof(key)) || !consume(&p,':')) return false;
        size_t k=0;
        while(k<6 && strcmp(key,fields[k])) ++k;
        if(k==6 || (seen & (1u<<k))) return false;
        seen|=1u<<k;
        if(k==4) {
            if(!decimal(&p,&tokens)) return false;
            snprintf(values[k],sizeof(values[k]),"%llu",(unsigned long long)tokens);
        } else if(!word(&p,values[k],sizeof(values[k]))) return false;
    } while(consume(&p,','));
    if(!consume(&p,'}') || *spaces(p) || (seen&15)!=15 || strcmp(values[0],"turn")
       || !identifier(values[2])) return false;
    size_t provider=0,state=0;
    while(providers[provider] && strcmp(values[1],providers[provider])) ++provider;
    while(states[state] && strcmp(values[3],states[state])) ++state;
    if(!providers[provider] || !states[state]) return false;
    bool waiting=state==1 || state==2;
    if((values[4][0] && waiting) || (values[5][0] && (!waiting || !identifier(values[5])))) return false;
    const char *extra=values[waiting?5:4];
    int n=snprintf(out,256,"%s\t%s\t%s%s%s",values[1],values[2],values[3],*extra?"\t":"",extra);
    return n>0 && n<256;
}
static void announce(const char *body) {
    CFStringRef name=CFStringCreateWithFormat(NULL,NULL,CFSTR("local.clearlove.AgentIsland.task.v1.%u"),(unsigned)getuid());
    if(!name) return;
    CFMessagePortRef port=CFMessagePortCreateRemote(NULL,name);
    CFRelease(name);
    if(!port) return;
    CFDataRef payload=CFDataCreate(NULL,(const UInt8 *)body,(CFIndex)strlen(body));
    if(payload) {
        // One-way and best effort. A closed or busy app cannot stall Chrome.
        CFMessagePortSendRequest(port,2,payload,0.02,0,NULL,NULL);
        CFRelease(payload);
    }
    CFRelease(port);
}
static bool response(const char *p,uint32_t expected,bool reveal) {
    char name[16];
    uint64_t id;
    // Usage replies start with the request id and have no op field.
    if(!consume(&p,'{') || !word(&p,name,sizeof(name)) || strcmp(name,"id") ||
       !consume(&p,':') || !decimal(&p,&id) || id!=expected || !consume(&p,',')) return false;
    if(!reveal) return !strstr(p,"\"op\"");
    if(!word(&p,name,sizeof(name)) || strcmp(name,"visible") || !consume(&p,':')) return false;
    p=spaces(p);
    if(!strncmp(p,"true",4)) p+=4;
    else if(!strncmp(p,"false",5)) p+=5;
    else return false;
    return consume(&p,'}') && !*spaces(p);
}
// A task update can arrive while a browser request is outstanding. It does
// not satisfy that request or extend its original deadline.
enum { FRAME_LIMIT=1024 };
static bool receiveChrome(char frame[FRAME_LIMIT+1],uint32_t *len,const uint32_t *seq,uint8_t command,bool deliver) {
    bool reveal=command=='R';
    int64_t deadline=millis()+(!seq?1000:reveal?2000:20000);
    for(;;) {
        int remaining=(int)(deadline-millis());
        if(remaining<=0 || !transfer(0,len,4,false,remaining) || !*len || *len>FRAME_LIMIT) return false;
        remaining=(int)(deadline-millis());
        if(!transfer(0,frame,*len,false,remaining<500?remaining:500) || memchr(frame,0,*len)) return false;
        frame[*len]=0;
        if(seq && response(frame,*seq,reveal)) return true;
        char body[256];
        if(!turnPacket(frame,body)) return false;
        if(deliver) announce(body);
        if(!seq) return true;
    }
}
static void cleanup(void){unlink(endpoint);}
int main(int argc,char **argv){
    if(argc<2 || strcmp(argv[1],"chrome-extension://" EXTENSION_ID "/")!=0) return 1;
    const char *home=getenv("HOME");
    if(!home || home[0]!='/') return 2;
    // An isolated test HOME must never post events to a live user session.
    const struct passwd *owner=getpwuid(getuid());
    const bool deliver=owner && owner->pw_dir && !strcmp(owner->pw_dir,home);
    struct sockaddr_un address={0};
    address.sun_family=AF_UNIX;
    int n=snprintf(endpoint,sizeof(endpoint),"%s/Library/Application Support/Agent Island/usage.sock",home);
    if(n<=0 || (size_t)n>=sizeof(endpoint)) return 3;
    memcpy(address.sun_path,endpoint,(size_t)n+1);
    address.sun_len=SUN_LEN(&address);
    char parent[sizeof(endpoint)];
    memcpy(parent,endpoint,(size_t)n+1);
    *strrchr(parent,'/')=0;
    umask(0077);
    struct stat s;
    if(lstat(parent,&s)!=0 || s.st_uid!=getuid() || !S_ISDIR(s.st_mode) || (s.st_mode&0022)!=0) return 4;
    char lockName[sizeof(endpoint)+8];
    snprintf(lockName,sizeof(lockName),"%s.lock",endpoint);
    int lk=open(lockName,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
    if(lk<0 || flock(lk,LOCK_EX|LOCK_NB)!=0) return 5;
    signal(SIGPIPE,SIG_IGN);
    if(lstat(endpoint,&s)==0) {
        if(!S_ISSOCK(s.st_mode) || s.st_uid!=getuid()) return 6;
        if(unlink(endpoint)!=0) return 7;
    }
    int server=socket(AF_UNIX,SOCK_STREAM,0);
    if(server<0 || bind(server,(struct sockaddr *)&address,address.sun_len)!=0) return 8;
    atexit(cleanup);
    if(listen(server,3)<0) return 9;
    // Only the reveal UUID can follow a command.
    // No application text, task names, account names or URLs enter the browser.
    struct pollfd events[2]={{.fd=0,.events=POLLIN},{.fd=server,.events=POLLIN}};
    char frame[FRAME_LIMIT+1];
    uint32_t len;
    time_t last=0;
    for(;;) {
        if(poll(events,2,-1)<0) {if(errno==EINTR)continue;break;}
        if(events[0].revents && !receiveChrome(frame,&len,NULL,0,deliver)) break;
        if(!events[1].revents) continue;
        if(!(events[1].revents&POLLIN)) break;
        int local=accept(server,NULL,NULL);
        if(local<0) continue;
        uid_t peer;gid_t group;
        uint8_t input[5];
        if(getpeereid(local,&peer,&group) || peer!=getuid() ||
           !transfer(local,input,sizeof(input),false,650)) {close(local);continue;}
        if(input[0]=='P') {
            char ack[]="{\"ready\":true}";
            transfer(local,ack,sizeof(ack)-1,true,500);
        } else if(input[0]=='Q' || input[0]=='R' || input[0]==1 || (input[0]>=3 && input[0]<=9)) {
            const char *names[]={"","grok",NULL,"kimi","minimax","glm","qwen","doubao","tencent","baidu"};
            uint32_t seq=0;
            memcpy(&seq,input+1,4);
            time_t now=time(NULL);
            if(input[0]=='Q' && last && now>=last && now-last<2) {
                char msg[100];
                int size=snprintf(msg,sizeof(msg),"{\"id\":%u,\"error\":\"busy\",\"retry\":3}",seq);
                transfer(local,msg,(size_t)size,true,500);close(local);continue;
            }
            if(input[0]=='R') {
                char key[37]={0},trailing;
                if(!transfer(local,key,36,false,650) || !identifier(key) ||
                   recv(local,&trailing,1,MSG_DONTWAIT|MSG_PEEK)>0) {close(local);continue;}
                len=(uint32_t)snprintf(frame,sizeof(frame),"{\"op\":\"reveal\",\"id\":%u,\"key\":\"%s\"}",seq,key);
            } else if(input[0]=='Q') {
                last=now;
                len=(uint32_t)snprintf(frame,sizeof(frame),"{\"op\":\"usage\",\"id\":%u}",seq);
            } else {
                len=(uint32_t)snprintf(frame,sizeof(frame),"{\"op\":\"plan\",\"provider\":\"%s\",\"id\":%u}",names[input[0]],seq);
            }
            if(!transfer(1,&len,4,true,500) || !transfer(1,frame,len,true,500) ||
               !receiveChrome(frame,&len,&seq,input[0],deliver)) {
                close(local);break;
            }
            transfer(local,frame,len,true,500);
        }
        close(local);
    }
    close(server);
    return 0;
}
