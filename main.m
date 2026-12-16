#import <Cocoa/Cocoa.h>

static BOOL IsTrustedGitHubURL(NSURL *url) {
    if (!url || ![[url.scheme lowercaseString] isEqualToString:@"https"]) {
        return NO;
    }
    NSString *host = [url.host lowercaseString];
    if (!host) {
        return NO;
    }
    return [host isEqualToString:@"github.com"] ||
           [host isEqualToString:@"api.github.com"] ||
           [host hasSuffix:@".githubusercontent.com"];
}

static NSDictionary *CheckGitHubForUpdates(NSString *currentVersion) {
    NSURL *apiURL = [NSURL URLWithString:@"https://api.github.com/repos/Matts2145/braw-thumbnailer/releases/latest"];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:apiURL
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:5.0];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:[NSString stringWithFormat:@"BRAWThumbnailer/%@", currentVersion] forHTTPHeaderField:@"User-Agent"];

    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 5.0;
    config.timeoutIntervalForResource = 5.0;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];

    __block BOOL success = NO;
    __block BOOL updateAvailable = NO;
    __block NSString *latestVersion = nil;
    __block NSString *downloadURLString = @"https://github.com/Matts2145/braw-thumbnailer/releases";

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                            completionHandler:^(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error) {
        if (!error && [response isKindOfClass:[NSHTTPURLResponse class]] && ((NSHTTPURLResponse *)response).statusCode == 200 && data) {
            NSError *jsonError = nil;
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (!jsonError && [obj isKindOfClass:[NSDictionary class]]) {
                NSDictionary *json = (NSDictionary *)obj;
                NSString *tagName = [json[@"tag_name"] isKindOfClass:[NSString class]] ? json[@"tag_name"] : nil;
                if (tagName.length > 0) {
                    NSString *stripped = tagName;
                    if ([stripped hasPrefix:@"v"] || [stripped hasPrefix:@"V"]) {
                        stripped = [stripped substringFromIndex:1];
                    }
                    latestVersion = stripped;
                    success = YES;
                    updateAvailable = ([latestVersion compare:currentVersion options:NSNumericSearch] == NSOrderedDescending);

                    NSString *htmlURL = [json[@"html_url"] isKindOfClass:[NSString class]] ? json[@"html_url"] : nil;
                    if (htmlURL && IsTrustedGitHubURL([NSURL URLWithString:htmlURL])) {
                        downloadURLString = htmlURL;
                    }

                    NSArray *assets = [json[@"assets"] isKindOfClass:[NSArray class]] ? json[@"assets"] : nil;
                    for (id item in assets) {
                        if ([item isKindOfClass:[NSDictionary class]]) {
                            NSString *name = [item[@"name"] isKindOfClass:[NSString class]] ? item[@"name"] : @"";
                            NSString *assetURL = [item[@"browser_download_url"] isKindOfClass:[NSString class]] ? item[@"browser_download_url"] : @"";
                            if ([[name lowercaseString] hasSuffix:@".dmg"] && IsTrustedGitHubURL([NSURL URLWithString:assetURL])) {
                                downloadURLString = assetURL;
                                break;
                            }
                        }
                    }
                }
            }
        }
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.5 * NSEC_PER_SEC)));
    [session invalidateAndCancel];

    return @{
        @"success": @(success),
        @"updateAvailable": @(updateAvailable),
        @"latestVersion": latestVersion ?: @"",
        @"url": downloadURLString ?: @"https://github.com/Matts2145/braw-thumbnailer/releases"
    };
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        NSString *bundleVersion = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        if (![bundleVersion isKindOfClass:[NSString class]] || bundleVersion.length == 0) {
            bundleVersion = @"1.1.2";
        }

        // Optional headless check mode: BRAWThumbnailer --check-update [overrideCurrentVersion]
        if (argc >= 2 && strcmp(argv[1], "--check-update") == 0) {
            NSString *checkVersion = bundleVersion;
            if (argc >= 3 && strlen(argv[2]) > 0) {
                checkVersion = [NSString stringWithUTF8String:argv[2]];
            }
            NSDictionary *result = CheckGitHubForUpdates(checkVersion);
            BOOL ok = [result[@"success"] boolValue];
            BOOL avail = [result[@"updateAvailable"] boolValue];
            printf("UPDATE_CHECK: current=%s latest=%s updateAvailable=%s url=%s\n",
                   [checkVersion UTF8String],
                   [result[@"latestVersion"] UTF8String],
                   avail ? "YES" : "NO",
                   [result[@"url"] UTF8String]);
            return ok ? 0 : 1;
        }

        NSDictionary *updateInfo = CheckGitHubForUpdates(bundleVersion);
        BOOL checkOK = [updateInfo[@"success"] boolValue];
        BOOL updateAvailable = [updateInfo[@"updateAvailable"] boolValue];
        NSString *latestVersion = updateInfo[@"latestVersion"];
        NSString *targetURLString = updateInfo[@"url"];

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
        [alert setAlertStyle:NSAlertStyleInformational];

        if (updateAvailable) {
            [alert setMessageText:[NSString stringWithFormat:@"Update Available: BRAW Thumbnailer v%@", latestVersion]];
            [alert setInformativeText:[NSString stringWithFormat:
                @"You are running v%@ and v%@ is now available on GitHub.\n\n"
                @"To update:\n"
                @"1. Click \"Download Update\" to get the latest .dmg.\n"
                @"2. Drag BRAWThumbnailer.app into /Applications.\n"
                @"3. Run: xattr -cr /Applications/BRAWThumbnailer.app\n"
                @"4. Open BRAWThumbnailer.app once to finish registering.",
                bundleVersion, latestVersion]];
            [alert addButtonWithTitle:@"Download Update"];
            [alert addButtonWithTitle:@"Open Extension Settings"];
            [alert addButtonWithTitle:@"Later"];

            NSModalResponse response = [alert runModal];
            if (response == NSAlertFirstButtonReturn) {
                NSURL *dlURL = [NSURL URLWithString:targetURLString];
                if (IsTrustedGitHubURL(dlURL)) {
                    [[NSWorkspace sharedWorkspace] openURL:dlURL];
                }
            } else if (response == NSAlertSecondButtonReturn) {
                NSURL *prefsURL = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.LoginItems-Settings.extension"];
                if (prefsURL != nil) {
                    [[NSWorkspace sharedWorkspace] openURL:prefsURL];
                }
            }
        } else {
            NSString *updateStatus = checkOK
                ? [NSString stringWithFormat:@"Update check: Up to date (latest on GitHub: v%@).", latestVersion]
                : @"Update check: Could not reach GitHub (offline or rate-limited).";

            [alert setMessageText:[NSString stringWithFormat:@"BRAW Thumbnailer v%@", bundleVersion]];
            [alert setInformativeText:[NSString stringWithFormat:
                @"To enable Finder thumbnails and Spacebar Quick Look for .braw files:\n\n"
                @"1. Make sure BRAWThumbnailer.app is inside /Applications.\n"
                @"2. Enable BOTH \"BRAW Thumbnailer\" AND \"BRAW Quick Look Preview\" in System Settings:\n"
                @"   • macOS 15+ / 26+: General -> Login Items & Extensions -> Quick Look (i)\n"
                @"   • macOS 14 Sonoma: Privacy & Security -> Extensions -> Quick Look\n\n"
                @"After enabling both, relaunch Finder (or duplicate a .braw file) to refresh cached icons.\n\n"
                @"%@", updateStatus]];
            [alert addButtonWithTitle:@"Open Extension Settings"];
            [alert addButtonWithTitle:@"View on GitHub"];
            [alert addButtonWithTitle:@"Done"];

            NSModalResponse response = [alert runModal];
            if (response == NSAlertFirstButtonReturn) {
                NSURL *prefsURL = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.LoginItems-Settings.extension"];
                if (prefsURL != nil) {
                    [[NSWorkspace sharedWorkspace] openURL:prefsURL];
                }
            } else if (response == NSAlertSecondButtonReturn) {
                NSURL *releasesURL = [NSURL URLWithString:@"https://github.com/Matts2145/braw-thumbnailer/releases"];
                if (releasesURL != nil) {
                    [[NSWorkspace sharedWorkspace] openURL:releasesURL];
                }
            }
        }
    }
    return 0;
}
