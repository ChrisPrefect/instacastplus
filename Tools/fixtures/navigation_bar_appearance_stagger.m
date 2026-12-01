#import <UIKit/UIKit.h>

@interface ICNavigationBarAppearanceStagger : NSObject
@end

@implementation ICNavigationBarAppearanceStagger

+ (void)load
{
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        __block UIWindowScene *backgroundScene;
        [center addObserverForName:UISceneDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.object isKindOfClass:UIWindowScene.class]) {
                backgroundScene = note.object;
            }
        }];
        [center addObserverForName:UISceneWillEnterForegroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (note.object != backgroundScene) {
                return;
            }

            // Hold the stagger seen on resume: UIKit delivers Dark to the app scene
            // while the global screen still reports Light. The app handles real traits.
            backgroundScene.traitOverrides.userInterfaceStyle = UIUserInterfaceStyleDark;
            NSDictionary *traits = @{
                @"scene": @(backgroundScene.traitCollection.userInterfaceStyle),
                @"screen": @(UIScreen.mainScreen.traitCollection.userInterfaceStyle),
            };
            NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
            NSURL *evidence = [documents URLByAppendingPathComponent:@"NavigationBarAppearanceTraits.json"];
            [[NSJSONSerialization dataWithJSONObject:traits options:0 error:NULL] writeToURL:evidence atomically:YES];
            backgroundScene = nil;
        }];
    });
}

@end
