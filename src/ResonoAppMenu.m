#import "ResonoAppMenu.h"
#import <ServiceManagement/ServiceManagement.h>

#define MenuText(key) NSLocalizedStringFromTable(key, @"AppMenu", nil)
static NSString *const ReleasePage = @"https://github.com/pasichDev/homebrew-resono/releases/latest";
static NSString *const UpdatePreference = @"CheckReleaseAutomatically";

@implementation ResonoAppMenu {
    NSBackgroundActivityScheduler *_scheduler;
    NSURLSessionDataTask *_task;
    BOOL _showResult;
    NSBackgroundActivityCompletionHandler _backgroundCompletion;
}

- (instancetype)init {
    if ((self = [super init]) && [NSUserDefaults.standardUserDefaults boolForKey:UpdatePreference])
        [self scheduleUpdates];
    return self;
}
- (NSMenuItem *)item:(NSString *)title action:(SEL)selector {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:selector keyEquivalent:@""];
    item.target = self;
    return item;
}
- (NSArray<NSMenuItem *> *)items {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    NSMenuItem *login = [self item:status == SMAppServiceStatusRequiresApproval ? MenuText(@"Review login permission…") :
                         MenuText(@"Launch at login") action:@selector(toggleLogin:)];
    login.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    NSMenuItem *automatic = [self item:MenuText(@"Check for updates automatically") action:@selector(toggleUpdates:)];
    automatic.state = [NSUserDefaults.standardUserDefaults boolForKey:UpdatePreference] ? NSControlStateValueOn : NSControlStateValueOff;
    return @[login,
             [self item:MenuText(@"Check for updates…") action:@selector(checkNow:)], automatic];
}
- (void)toggleLogin:(id)sender {
    SMAppService *service = SMAppService.mainAppService;
    if (service.status == SMAppServiceStatusRequiresApproval) { [SMAppService openSystemSettingsLoginItems]; return; }
    NSError *error = nil;
    BOOL success = service.status == SMAppServiceStatusEnabled ? [service unregisterAndReturnError:&error] : [service registerAndReturnError:&error];
    if (!success && error) [NSApp presentError:error];
    else if (service.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
}
- (void)scheduleUpdates {
    if (_scheduler) return;
    _scheduler = [[NSBackgroundActivityScheduler alloc] initWithIdentifier:@"app.headphoneaudio.mac.release-check"];
    _scheduler.interval = 86400;
    _scheduler.repeats = YES;
    __weak ResonoAppMenu *weakSelf = self;
    [_scheduler scheduleWithBlock:^(NSBackgroundActivityCompletionHandler done) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ResonoAppMenu *menu = weakSelf;
            if (!menu || ![NSUserDefaults.standardUserDefaults boolForKey:UpdatePreference]) {
                done(NSBackgroundActivityResultFinished);
                return;
            }
            menu->_backgroundCompletion = [done copy];
            [menu checkRelease:NO];
        });
    }];
    NSDate *last = [NSUserDefaults.standardUserDefaults objectForKey:@"LastReleaseCheck"];
    if (!last || [last timeIntervalSinceNow] <= -86400) [self checkRelease:NO];
}
- (void)toggleUpdates:(id)sender {
    BOOL on = ![NSUserDefaults.standardUserDefaults boolForKey:UpdatePreference];
    [NSUserDefaults.standardUserDefaults setBool:on forKey:UpdatePreference];
    if (on) [self scheduleUpdates];
    else { [_scheduler invalidate]; _scheduler = nil; }
}
- (void)checkNow:(id)sender { [self checkRelease:YES]; }
- (void)checkRelease:(BOOL)manual {
    _showResult |= manual;
    if (_task) return;
    NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/pasichDev/homebrew-resono/releases/latest"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"HeadphoneAudio-macOS" forHTTPHeaderField:@"User-Agent"];
    request.HTTPShouldHandleCookies = NO;
    _task = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
        NSString *version = nil;
        if (!error && [(NSHTTPURLResponse *)response statusCode] == 200 && body.length > 0 && body.length < 1024*1024) {
            id release = [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
            NSString *tag = [release isKindOfClass:NSDictionary.class] ? release[@"tag_name"] : nil;
            if ([tag isKindOfClass:NSString.class] && [tag rangeOfString:@"^v[0-9]+([.][0-9]+){1,2}$" options:NSRegularExpressionSearch].location == 0)
                version = [tag substringFromIndex:1];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [self finishCheck:version]; });
    }];
    [_task resume];
}
- (void)finishCheck:(NSString *)version {
    if (_backgroundCompletion) {
        _backgroundCompletion(version ? NSBackgroundActivityResultFinished : NSBackgroundActivityResultDeferred);
        _backgroundCompletion = nil;
    }
    BOOL manual = _showResult;
    _task = nil;
    _showResult = NO;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    if (version) [prefs setObject:NSDate.date forKey:@"LastReleaseCheck"];
    NSString *installed = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0";
    BOOL newer = version && [version compare:installed options:NSNumericSearch] == NSOrderedDescending;
    if (!manual && (![prefs boolForKey:UpdatePreference] || !newer || [version isEqual:[prefs stringForKey:@"AnnouncedRelease"]])) return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = newer ? [NSString stringWithFormat:MenuText(@"Version %@ is available"),version] :
                        (version ? MenuText(@"You are up to date") : MenuText(@"Could not check for updates"));
    alert.informativeText = newer ? MenuText(@"Open the release notes for installation details. For Homebrew installations, run brew update and then brew upgrade headphone-audio.") :
                            (version ? [NSString stringWithFormat:MenuText(@"Installed %@ · latest stable %@"),installed,version] : MenuText(@"Check your internet connection or open the releases page."));
    if (newer || !version) [alert addButtonWithTitle:MenuText(@"Open releases")];
    [alert addButtonWithTitle:MenuText(@"Close")];
    if (newer) [prefs setObject:version forKey:@"AnnouncedRelease"];
    [NSApp activate];
    if ([alert runModal] == NSAlertFirstButtonReturn && (newer || !version))
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:ReleasePage]];
}
@end
