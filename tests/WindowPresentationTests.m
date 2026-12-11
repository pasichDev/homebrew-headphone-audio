#import "ResonoSessionWindow.h"
#import "ResonoLiberty5Request.h"
#import <CoreGraphics/CoreGraphics.h>
#include <assert.h>
#include <math.h>
#include <stdio.h>

static id Find(NSView *view, Class kind, SEL action) {
    if ([view isKindOfClass:kind] && (!action || [(NSControl *)view action] == action)) return view;
    for (NSView *child in view.subviews) {
        id match = Find(child, kind, action);
        if (match) return match;
    }
    return nil;
}

static NSMenuItem *Item(NSString *title, BOOL selected) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.state = selected ? NSControlStateValueOn : NSControlStateValueOff;
    return item;
}

// Pass a directory to also write one PNG per section there.
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        uint32_t displays = 0;
        if (CGGetActiveDisplayList(0, NULL, &displays) != kCGErrorSuccess || !displays) {
            puts("AppKit requires a WindowServer session for the offscreen window test.");
            return 77;
        }
        [NSApplication sharedApplication];
        ResonoSessionWindow *window = [[ResonoSessionWindow alloc] initWithTarget:nil action:NULL];
        __block double video = -1, frequency = 0, gain = 0, q = 0, volume = -1;
        window.codecItems = ^{ return @[Item(@"Automatic", YES), Item(@"LDAC", NO), Item(@"AAC", NO)]; };
        window.ldacQualityItems = ^{ return @[Item(@"Adaptive", YES), Item(@"990 kbps", NO)]; };
        window.dspChanged = ^(BOOL v, double hz, double db, double width) { video = v; frequency = hz; gain = db; q = width; };
        window.volumeChanged = ^(double level) { volume = level; };
        NSView *content = window.window.contentView;
        [content layoutSubtreeIfNeeded];

        HABitrateTrace trace = {0};
        for (int second = 0; second <= 30; second++) HAAppendBitrate(&trace, 100 + second, 640 + 25 * sin(second / 2.0));
        [window showDevice:@"Studio headphones" status:@"LDAC · 48 kHz" action:@"Return audio to macOS" enabled:YES
                 streaming:YES paused:NO kbps:649 trace:&trace time:130];
        [window showBattery:nil overall:80 volume:0.4 canChangeVolume:YES];
        [window showDetailsWithCapabilities:@[@"LDAC · 44.1/48/96 kHz · Stereo", @"AAC · 44.1/48 kHz · Stereo"]
                                     health:@[@"No sender errors in this stream", @"Sender queue: 7.4 ms", @"Write failures: 0", @"Dropped PCM frames: 0"]
                                       hint:nil];
        [window showDSPWithVideo:NO frequency:1000 gain:0 q:1 editable:YES];
        [content layoutSubtreeIfNeeded];

        NSTableView *sections = Find(content, NSTableView.class, NULL);
        assert(sections && sections.numberOfRows == 4 && sections.selectedRow == 0);
        NSArray<NSPopUpButton *> *choices = @[Find(content, NSPopUpButton.class, NULL)];
        assert([choices[0].titleOfSelectedItem isEqualToString:@"Automatic"] && choices[0].enabled);
        // Opening a menu fills it with the current choices.
        [NSNotificationCenter.defaultCenter postNotificationName:NSPopUpButtonWillPopUpNotification object:choices[0]];
        assert(choices[0].numberOfItems == 3 && [choices[0].titleOfSelectedItem isEqualToString:@"Automatic"]);

        NSSlider *volumeSlider = Find(content, NSSlider.class, @selector(adjustVolume:));
        assert(volumeSlider && volumeSlider.enabled && fabs(volumeSlider.doubleValue - 0.4) < 1e-9 && !window.trackingVolume);
        volumeSlider.doubleValue = 0.7;
        [volumeSlider sendAction:volumeSlider.action to:volumeSlider.target];
        assert(fabs(volume - 0.7) < 1e-9);

        NSSegmentedControl *mode = Find(content, NSSegmentedControl.class, @selector(editedDSP:));
        assert(mode && mode.enabled && mode.selectedSegment == 0);
        mode.selectedSegment = 1;
        [mode sendAction:mode.action to:mode.target];
        assert(video == 1 && frequency == 1000 && gain == 0 && q == 1);
        NSButton *reset = Find(content, NSButton.class, @selector(resetEQ:));
        assert(reset && !reset.enabled);
        [window showDSPWithVideo:YES frequency:200 gain:3 q:1.5 editable:YES];
        assert(reset.enabled);
        [reset performClick:nil];
        assert(video == 1 && frequency == 1000 && gain == 0 && q == 1 && !reset.enabled);
        [window showDSPWithVideo:NO frequency:1000 gain:0 q:1 editable:NO];
        assert(!mode.enabled && !reset.enabled);

        if (argc == 2) {
            // Show the real window and capture it, so the pictures match what AppKit puts on screen.
            [window showDSPWithVideo:NO frequency:1000 gain:0 q:1 editable:YES];
            [window.window makeKeyAndOrderFront:nil];
            for (NSInteger row = 0; row < sections.numberOfRows; row++) {
                [sections selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.8]];
                NSString *path = [NSString stringWithFormat:@"%s/window-%ld.png", argv[1], (long)row];
                NSTask *capture = [NSTask launchedTaskWithLaunchPath:@"/usr/sbin/screencapture"
                    arguments:@[@"-x", @"-o", [NSString stringWithFormat:@"-l%ld", (long)window.window.windowNumber], path]];
                [capture waitUntilExit];
            }
            [window.window close];
        }
        puts("PASS window sections, choices, volume, playback mode and EQ");
    }
}
