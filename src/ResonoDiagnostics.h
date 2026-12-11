#import <Foundation/Foundation.h>

@interface ResonoDiagnostics : NSObject
@property (atomic, readonly) BOOL enabled;
@property (nonatomic, readonly) NSURL *fileURL;
- (instancetype)initWithFileURL:(NSURL *)url;
- (BOOL)start:(NSError **)error;
- (void)stop;
- (void)writeLine:(NSString *)line;
@end
