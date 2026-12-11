#import "ResonoDiagnostics.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <errno.h>

@implementation ResonoDiagnostics {
    dispatch_queue_t _queue;
    dispatch_semaphore_t _slots;
    FILE *_file;
    NSUInteger _bytes;
}
@synthesize fileURL = _fileURL;
- (instancetype)init {
    NSURL *library = [NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    return [self initWithFileURL:[library URLByAppendingPathComponent:@"Logs/HeadphoneAudio/session.log"]];
}
- (instancetype)initWithFileURL:(NSURL *)url {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("app.headphoneaudio.diagnostics", DISPATCH_QUEUE_SERIAL);
        _slots = dispatch_semaphore_create(64);
        _fileURL = [url copy];
    }
    return self;
}
- (BOOL)enabled { @synchronized (self) { return _file != NULL; } }
- (BOOL)start:(NSError **)error {
    if (self.enabled) return YES;
    if (![NSFileManager.defaultManager createDirectoryAtURL:_fileURL.URLByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:error]) return NO;
    int fd = open(_fileURL.fileSystemRepresentation, O_CREAT | O_TRUNC | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }
    FILE *file = fdopen(fd, "w");
    if (!file) {
        int code = errno;
        close(fd);
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil];
        return NO;
    }
    dispatch_sync(_queue, ^{
        self->_bytes = 0;
        setvbuf(file, NULL, _IOLBF, 0);
        @synchronized (self) { self->_file = file; }
    });
    return YES;
}
- (void)closeOnQueue {
    @synchronized (self) {
        if (_file) fclose(_file);
        _file = NULL;
    }
}
- (void)stop { dispatch_sync(_queue, ^{ [self closeOnQueue]; }); }
- (void)writeLine:(NSString *)line {
    // The engine can log from its streaming thread. Bound queued work and keep disk writes off that thread.
    @synchronized (self) {
        if (!_file || dispatch_semaphore_wait(_slots, DISPATCH_TIME_NOW) != 0) return;
        dispatch_async(_queue, ^{
            if (self->_file) {
                NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
                if (self->_bytes + data.length + 1 > 2 * 1024 * 1024 ||
                    fwrite(data.bytes, 1, data.length, self->_file) != data.length || fputc('\n', self->_file) == EOF)
                    [self closeOnQueue];
                else self->_bytes += data.length + 1;
            }
            dispatch_semaphore_signal(self->_slots);
        });
    }
}
@end
