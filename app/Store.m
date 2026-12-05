#import "Store.h"
#import <spawn.h>
#import <sys/wait.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>

NSString *const WGSource=@"https://raw.githubusercontent.com/ermolajkinv-creator/WinterInstaller/winter-glass/repo/";
extern char **environ;

BOOL WGIsIdentifier(NSString *value) {
    return [value isKindOfClass:NSString.class] && value.length>=2 &&
        [value rangeOfString:@"^[a-z0-9][a-z0-9+.\\-]+$" options:NSRegularExpressionSearch].location!=NSNotFound;
}

// Only fixed absolute executables and argument vectors are used. Run as the calling user.
static NSString *capture(NSString *path,NSArray<NSString *> *parameters,int *exitCode) {
    int fd[2]; if(pipe(fd)!=0) return nil;
    NSUInteger argc=parameters.count+1;
    const char **argv=calloc(argc+1,sizeof(char *));
    if(!argv){close(fd[0]); close(fd[1]); return nil;}
    argv[0]=path.fileSystemRepresentation;
    for(NSUInteger i=0;i<parameters.count;i++)argv[i+1]=[parameters[i] UTF8String];
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions,STDIN_FILENO,"/dev/null",O_RDONLY,0);
    posix_spawn_file_actions_adddup2(&actions,fd[1],STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions,fd[1],STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions,fd[0]); posix_spawn_file_actions_addclose(&actions,fd[1]);
    pid_t pid=0; int rc=posix_spawn(&pid,argv[0],&actions,NULL,(char *const*)argv,environ);
    free(argv); posix_spawn_file_actions_destroy(&actions); close(fd[1]);
    if(rc){close(fd[0]);return nil;}
    NSMutableData *data=[NSMutableData data]; BOOL overflow=NO;
    unsigned char buffer[8192];
    for(;;){
        ssize_t n=read(fd[0],buffer,sizeof(buffer));
        if(n<0 && errno==EINTR) continue;
        if(n<=0) break;
        if(data.length+(NSUInteger)n<=32*1024*1024) [data appendBytes:buffer length:(NSUInteger)n];
        else overflow=YES;
    }
    close(fd[0]); int status=0;
    while(waitpid(pid,&status,0)<0){if(errno!=EINTR)return nil;}
    if(exitCode)*exitCode=WIFEXITED(status)?WEXITSTATUS(status):-1;
    if(overflow)return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSArray *parse(NSString *text,BOOL installed) {
    NSMutableArray *out=[NSMutableArray array];
    for(NSString *paragraph in [text componentsSeparatedByString:@"\n\n"]){
        @autoreleasepool {
            NSMutableDictionary *d=[NSMutableDictionary dictionary];
            for(NSString *line in [paragraph componentsSeparatedByString:@"\n"]){
                if([line hasPrefix:@" "] || [line hasPrefix:@"\t"]) continue;
                NSRange colon=[line rangeOfString:@": "]; if(colon.location==NSNotFound) continue;
                NSString *k=[[line substringToIndex:colon.location] lowercaseString];
                if([@[@"package",@"name",@"version",@"status",@"description",@"depends",@"architecture",@"section"] containsObject:k])
                    d[k]=[line substringFromIndex:NSMaxRange(colon)];
            }
            if(!WGIsIdentifier(d[@"package"]) || (installed && ![d[@"status"] isEqual:@"install ok installed"]))continue;
            if(!d[@"name"]) d[@"name"]=d[@"package"];
            [out addObject:d];
        }
    }
    return out;
}

NSArray *WGReadInstalled(NSError **error) {
    for(NSString *path in @[@"/var/jb/Library/dpkg/status",@"/var/jb/var/lib/dpkg/status"]){
        NSString *s=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        if(s) return parse(s,YES);
    }
    if(error)*error=[NSError errorWithDomain:@"WinterGlass" code:1 userInfo:@{NSLocalizedDescriptionKey:@"База установленных пакетов недоступна. Проверь, активен ли Dopamine."}];
    return @[];
}

NSArray *WGReadAvailable(void) {
    int rc=-1;
    NSString *s=capture(@"/var/jb/usr/bin/apt-cache",@[@"dumpavail"],&rc);
    return s && !rc?parse(s,NO):@[];
}

NSArray *WGConfiguredSources(void) {
    NSMutableOrderedSet *urls=[NSMutableOrderedSet orderedSet];
    NSString *dir=@"/var/jb/etc/apt/sources.list.d";
    NSMutableArray *paths=[NSMutableArray arrayWithObject:@"/var/jb/etc/apt/sources.list"];
    for(NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil]){
        if([@[@"list",@"sources"] containsObject:file.pathExtension]) [paths addObject:[dir stringByAppendingPathComponent:file]];
    }
    for(NSString *path in paths){
        NSString *s=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        for(NSString *block in [s componentsSeparatedByString:@"\n\n"]){
            NSRange disabled=[block rangeOfString:@"(?im)^Enabled:[ \\t]*no[ \\t]*$" options:NSRegularExpressionSearch];
            if(disabled.location!=NSNotFound)continue;
            for(NSString *line in [block componentsSeparatedByString:@"\n"]){
                NSString *l=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if(![l hasPrefix:@"deb "] && ![l.lowercaseString hasPrefix:@"uris:"])continue;
                for(NSString *token in [l componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]){
                    if([token hasPrefix:@"#"])break;
                    NSURL *url=[NSURL URLWithString:token];
                    if(url.host.length && [@[@"http",@"https"] containsObject:url.scheme.lowercaseString]) [urls addObject:token];
                }
            }
        }
    }
    return urls.array;
}

NSString *WGSimulate(NSString *action,NSString *identifier) {
    if(!WGIsIdentifier(identifier) || ![@[@"install",@"remove"] containsObject:action])return @"Некорректный запрос.";
    int rc=-1; NSString *log=capture(@"/var/jb/usr/bin/apt-get",@[@"--simulate",action,identifier],&rc);
    if(!log.length)return @"Не удалось запустить APT. Открой карточку пакета в Sileo.";
    NSString *title=rc==0?@"План APT":@"APT не смог составить план";
    return [NSString stringWithFormat:@"%@\n\n%@",title,log];
}

static NSArray *transactionArguments(NSString *action,NSString *identifier){
    if(!WGIsIdentifier(identifier) || ![@[@"install",@"remove"] containsObject:action])return nil;
    NSMutableArray *args=[@[@"/var/jb/usr/bin/apt-get",@"-y",@"-o",@"Dpkg::Use-Pty=0",@"-o",@"DPkg::Lock::Timeout=0"] mutableCopy];
    if([action isEqual:@"install"])[args addObject:@"--no-remove"];
    [args addObjectsFromArray:@[action,identifier]];
    return args;
}

BOOL WGCanApply(NSString *action,NSString *identifier){
    NSArray *args=transactionArguments(action,identifier);
    if(!args)return NO;
    int status=-1;
    capture(@"/var/jb/usr/bin/sudo",[@[@"-n",@"-l",@"--"] arrayByAddingObjectsFromArray:args],&status);
    return status==0;
}
NSString *WGApply(NSString *action,NSString *identifier,BOOL *success){
    NSArray *args=transactionArguments(action,identifier);
    *success=NO;
    if(!args)return @"Пакет или операция недоступны.";
    int status=-1;
    NSString *log=capture(@"/var/jb/usr/bin/sudo",[@[@"-n",@"--"] arrayByAddingObjectsFromArray:args],&status);
    *success=status==0;
    return log.length?log:@"Не удалось запустить APT с текущими правами. Открой пакет в Sileo.";
}
