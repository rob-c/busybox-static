/* netbench - fast loopback source/sink/relay to isolate TCP relay throughput.
 *
 *   netbench sink  PORT              accept 1 conn, read to EOF, print MB/s
 *   netbench source HOST PORT MB     write MB*2^20 bytes of zeros, close
 *   netbench relay LPORT UHOST UPORT accept 1, connect up, splice/pump to EOF
 *
 * The relay is the "best in class" bar: zero-copy splice() on Linux, a tight
 * 256 KiB read/write loop elsewhere. Compare busybox `proxy` against it.
 */
#define _GNU_SOURCE	/* splice(), F_SETPIPE_SZ */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <poll.h>
#ifdef __linux__
#include <fcntl.h>
#endif

#define BUF (256*1024)

static double now(void){ struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec+t.tv_nsec/1e9; }
static void die(const char*m){ perror(m); exit(2); }
static void nodelay(int fd){ int one=1; setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,&one,sizeof one); }

static int listen_on(int port){
    int s=socket(AF_INET,SOCK_STREAM,0); if(s<0) die("socket");
    int one=1; setsockopt(s,SOL_SOCKET,SO_REUSEADDR,&one,sizeof one);
    struct sockaddr_in a; memset(&a,0,sizeof a); a.sin_family=AF_INET;
    a.sin_addr.s_addr=htonl(INADDR_LOOPBACK); a.sin_port=htons(port);
    if(bind(s,(void*)&a,sizeof a)) die("bind");
    if(listen(s,16)) die("listen");
    return s;
}
static int dial(const char*host,int port){
    int s=socket(AF_INET,SOCK_STREAM,0); if(s<0) die("socket");
    nodelay(s);
    struct sockaddr_in a; memset(&a,0,sizeof a); a.sin_family=AF_INET;
    a.sin_addr.s_addr=inet_addr(host); a.sin_port=htons(port);
    if(connect(s,(void*)&a,sizeof a)) die("connect");
    return s;
}

int main(int argc,char**argv){
    if(argc<2) return fprintf(stderr,"need mode\n"),2;
    if(!strcmp(argv[1],"sink")){
        int l=listen_on(atoi(argv[2]));
        int c=accept(l,0,0); if(c<0) die("accept"); nodelay(c);
        char*b=malloc(BUF); long long n=0; double t0=0,t1; ssize_t r;
        while((r=read(c,b,BUF))>0){ if(!t0) t0=now(); n+=r; }
        t1=now();
        if(n&&t1>t0) fprintf(stderr,"%.1f\n",n/(t1-t0)/1e6);
        return 0;
    }
    if(!strcmp(argv[1],"source")){
        int s=dial(argv[2],atoi(argv[3]));
        long long togo=(long long)atoll(argv[4])*1024*1024;
        char*b=calloc(1,BUF);
        while(togo>0){ ssize_t w=write(s,b,togo<BUF?togo:BUF); if(w<=0){ if(errno==EINTR)continue; die("write"); } togo-=w; }
        close(s); return 0;
    }
    if(!strcmp(argv[1],"relay")){
        int l=listen_on(atoi(argv[2]));
        int c=accept(l,0,0); if(c<0) die("accept"); nodelay(c);
        int u=dial(argv[3],atoi(argv[4]));
#ifdef __linux__
        int pfd[2]; if(pipe(pfd)) die("pipe");
        fcntl(pfd[0],F_SETPIPE_SZ,1<<20);
        for(;;){ ssize_t n=splice(c,0,pfd[1],0,1<<20,SPLICE_F_MOVE|SPLICE_F_MORE);
                 if(n<=0) break;
                 while(n>0){ ssize_t m=splice(pfd[0],0,u,0,n,SPLICE_F_MOVE|SPLICE_F_MORE); if(m<=0){n=-1;break;} n-=m; } }
#else
        char*b=malloc(BUF); ssize_t r;
        while((r=read(c,b,BUF))>0){ ssize_t off=0; while(off<r){ ssize_t w=write(u,b+off,r-off); if(w<=0){ if(errno==EINTR)continue; goto done; } off+=w; } }
done:;
#endif
        close(u); close(c); return 0;
    }
    if(!strcmp(argv[1],"http")){
        /* netbench http PORT MB [N]: serve N (default unlimited) GETs, each a
         * Content-Length response of MB MiB of zeros, as fast as the socket
         * takes it - so an HTTP client, not the server, is the bottleneck. */
        int l=listen_on(atoi(argv[2]));
        long long body=(long long)atoll(argv[3])*1024*1024;
        long served=0, limit=argc>4?atol(argv[4]):-1;
        char*b=calloc(1,BUF);
        while(limit<0||served<limit){
            int c=accept(l,0,0); if(c<0){ if(errno==EINTR)continue; die("accept"); }
            nodelay(c);
            char req[8192]; size_t rl=0; ssize_t r;
            while(rl<sizeof req-1&&(r=read(c,req+rl,sizeof req-1-rl))>0){ rl+=r; req[rl]=0; if(strstr(req,"\r\n\r\n"))break; }
            char hdr[256]; int hl=snprintf(hdr,sizeof hdr,
                "HTTP/1.1 200 OK\r\nContent-Length: %lld\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n\r\n",body);
            if(write(c,hdr,hl)!=hl){ close(c); continue; }
            long long togo=body;
            while(togo>0){ ssize_t w=write(c,b,togo<BUF?togo:BUF); if(w<=0){ if(errno==EINTR)continue; break; } togo-=w; }
            close(c); served++;
        }
        return 0;
    }
    return fprintf(stderr,"bad mode %s\n",argv[1]),2;
}
