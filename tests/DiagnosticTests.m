#import "ResonoDiagnostics.h"
#include <assert.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    @autoreleasepool {
        NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                         URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *url = [folder URLByAppendingPathComponent:@"session.log"];
        ResonoDiagnostics *log = [[ResonoDiagnostics alloc] initWithFileURL:url];
        [log writeLine:@"disabled"];
        assert(![NSFileManager.defaultManager fileExistsAtPath:url.path]);
        NSError *error = nil;
        assert([log start:&error]);
        [log writeLine:@"connection test"];
        [log stop];
        struct stat info;
        assert(stat(url.fileSystemRepresentation, &info) == 0 && (info.st_mode & 0777) == 0600);
        assert([[NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error] isEqual:@"connection test\n"]);
        assert([log start:&error]);
        [log writeLine:[@"X" stringByPaddingToLength:2*1024*1024 withString:@"X" startingAtIndex:0]];
        [log stop];
        assert(stat(url.fileSystemRepresentation, &info) == 0 && info.st_size == 0);
        assert([NSFileManager.defaultManager removeItemAtURL:folder error:&error]);
    }
}
