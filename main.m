#import <Cocoa/Cocoa.h>

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];

        if (@available(macOS 14.0, *)) {
            [app activate];
        } else {
            #pragma clang diagnostic push
            #pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [app activateIgnoringOtherApps:YES];
            #pragma clang diagnostic pop
        }

        NSAlert *alert = [[NSAlert alloc] init];
        [alert setMessageText:@"BRAW Thumbnailer Setup"];
        [alert setInformativeText:
            @"To enable native Finder thumbnails for .braw video files:\n\n"
            @"1. Make sure BRAWThumbnailer.app is inside /Applications.\n"
            @"2. Open System Settings -> General -> Login Items & Extensions.\n"
            @"3. Under Extensions, click (i) next to Quick Look and turn ON \"BRAW Thumbnailer\".\n\n"
            @"After enabling it, Finder will automatically render middle-frame stills for .braw clips."];
        [alert addButtonWithTitle:@"Open Extension Settings"];
        [alert addButtonWithTitle:@"Done"];
        [alert setAlertStyle:NSAlertStyleInformational];

        NSModalResponse response = [alert runModal];
        if (response == NSAlertFirstButtonReturn) {
            NSURL *prefsURL = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.LoginItems-Settings.extension"];
            if (prefsURL != nil) {
                [[NSWorkspace sharedWorkspace] openURL:prefsURL];
            }
        }
    }
    return 0;
}
