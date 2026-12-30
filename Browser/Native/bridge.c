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
#ifndef EXTENSION_ID
#error EXTENSION_ID is required
#endif
static char endpoint[sizeof(((struct sockaddr_un *)0)->sun_path)];
static bool transfer(int fd,void *ptr,size_t len,bool sendData,int timeout) {
    unsigned char *p=ptr;
    while(len) {
        struct pollfd f={.fd=fd,.events=sendData?POLLOUT:POLLIN};
        int n=poll(&f,1,timeout);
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
static void cleanup(void){unlink(endpoint);}
int main(int argc,char **argv){
    if(argc<2 || strcmp(argv[1],"chrome-extension://" EXTENSION_ID "/")!=0) return 1;
    const char *home=getenv("HOME");
    if(!home || home[0]!='/') return 2;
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
    // The host transmits exactly one fixed command and an opaque sequence number.
    // No application text, task names, account names or URLs enter the browser.
    struct pollfd events[2]={{.fd=0,.events=POLLIN},{.fd=server,.events=POLLIN}};
    time_t last=0;
    for(;;) {
        if(poll(events,2,-1)<0) {if(errno==EINTR)continue;break;}
        if(events[0].revents) break; // EOF or an unsolicited frame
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
        } else if(input[0]=='Q') {
            uint32_t seq=0;
            memcpy(&seq,input+1,4);
            time_t now=time(NULL);
            if(last && now>=last && now-last<2) {
                char msg[100];
                int size=snprintf(msg,sizeof(msg),"{\"id\":%u,\"error\":\"busy\",\"retry\":3}",seq);
                transfer(local,msg,(size_t)size,true,500);close(local);continue;
            }
            last=now;
            char frame[1024];
            uint32_t len=(uint32_t)snprintf(frame,sizeof(frame),"{\"op\":\"usage\",\"id\":%u}",seq);
            if(!transfer(1,&len,4,true,500) || !transfer(1,frame,len,true,500) ||
               !transfer(0,&len,4,false,20000) || !len || len>sizeof(frame) ||
               !transfer(0,frame,len,false,500)) {
                close(local);break;
            }
            transfer(local,frame,len,true,500);
        }
        close(local);
    }
    close(server);
    return 0;
}
