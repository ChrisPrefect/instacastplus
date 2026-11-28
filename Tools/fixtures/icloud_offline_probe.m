// Test driver for the real settings screen. Only the OS reachability input is simulated.
// No production method, CloudKit response, account state or UI result is replaced.
#import <UIKit/UIKit.h>

@interface NSObject (ICCloudOfflineProbeAPI)
+ (id)sharedManager;
+ (id)viewController;
- (void)toggleSyncOption:(UISwitch *)sender;
@end

static UITableViewController *screen;
static NSString *directory;

static NSDictionary *snapshot(void) {
    id manager = [NSClassFromString(@"InstacastPlus.ICiCloudSyncManager") sharedManager];
    NSCAssert(manager != nil, @"Production sync manager must be present");
    UITableViewCell *status = [screen.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    UITableViewCell *syncNow = [screen.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    return @{@"status": [manager valueForKey:@"statusText"] ?: @"",
        @"visibleStatus": status.accessibilityValue ?: @"",
        @"syncInProgress": [manager valueForKey:@"syncInProgress"] ?: @NO,
        @"spinner": @([syncNow.accessoryView isKindOfClass:UIActivityIndicatorView.class]),
        @"syncNowEnabled": @(syncNow.userInteractionEnabled),
        @"enabled": [manager valueForKey:@"episodesSyncEnabled"] ?: @NO,
        @"subscriptionsEnabled": [manager valueForKey:@"subscriptionsSyncEnabled"] ?: @NO,
        @"settingsEnabled": [manager valueForKey:@"settingsSyncEnabled"] ?: @NO,
        @"network": [UIApplication.sharedApplication valueForKey:@"networkAccessTechnology"],
        @"screenVisible": @(screen.view.window != nil)};
}

@interface ICCloudOfflineProbe : NSObject @end
@implementation ICCloudOfflineProbe
+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{
        directory = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"CloudOfflineProbe"];
        [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
        [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            NSString *path = [directory stringByAppendingPathComponent:@"command.json"];
            NSData *data = [NSData dataWithContentsOfFile:path];
            UIWindow *window = UIApplication.sharedApplication.delegate.window;
            if (!data || !window.rootViewController) return;
            NSDictionary *request = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            [NSFileManager.defaultManager removeItemAtPath:path error:nil];
            NSMutableDictionary *reply = [NSMutableDictionary dictionary];
            @try {
                NSString *action = request[@"action"];
                if ([action isEqual:@"open"]) {
                    screen = [NSClassFromString(@"ICiCloudSyncSettingsViewController") viewController];
                    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:screen];
                    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
                    UIViewController *root = window.rootViewController;
                    [root dismissViewControllerAnimated:NO completion:^{ [root presentViewController:navigation animated:NO completion:nil]; }];
                } else if ([action isEqual:@"network"]) {
                    // This is the app's existing public OS reachability input (None=1, WiFi=6).
                    [UIApplication.sharedApplication setValue:request[@"value"] forKey:@"networkAccessTechnology"];
                } else if ([action isEqual:@"toggle"]) {
                    UISwitch *toggle = [[UISwitch alloc] init];
                    toggle.tag = [request[@"row"] integerValue];
                    toggle.on = [request[@"enabled"] boolValue];
                    [(id)screen toggleSyncOption:toggle];
                } else if ([action isEqual:@"capture"]) {
                    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size];
                    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
                    }];
                    [UIImagePNGRepresentation(image) writeToFile:[directory stringByAppendingPathComponent:@"screen.png"] atomically:YES];
                }
                [reply addEntriesFromDictionary:snapshot()];
            } @catch (NSException *exception) { reply[@"error"] = exception.description; }
            reply[@"id"] = request[@"id"];
            [[NSJSONSerialization dataWithJSONObject:reply options:NSJSONWritingPrettyPrinted error:nil]
                writeToFile:[directory stringByAppendingPathComponent:@"reply.json"] atomically:YES];
        }];
    });
}
@end
