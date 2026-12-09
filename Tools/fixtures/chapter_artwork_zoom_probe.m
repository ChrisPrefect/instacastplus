#import <UIKit/UIKit.h>
#import <CoreData/CoreData.h>

@interface NSObject (ChapterArtworkZoomProbeCalls)
+ (id)sharedDatabaseManager;
+ (id)sharedAudioSession;
+ (id)playbackManager;
+ (id)playbackViewControllerWithEpisode:(id)episode;
- (void)presentFromParentViewController:(UIViewController*)parent autostart:(BOOL)autostart completion:(void(^)(void))completion;
- (void)playEpisode:(id)episode queueUpCurrent:(BOOL)queue at:(double)position autostart:(BOOL)autostart;
- (void)save;
@end

static UIWindow *KeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) return window;
        }
    }
    return nil;
}

static UIView *FindView(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *child in root.subviews) {
        UIView *result = FindView(child, identifier);
        if (result) return result;
    }
    return nil;
}

@interface ChapterArtworkZoomProbe : NSObject @end
@implementation ChapterArtworkZoomProbe
+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *directory = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/ChapterArtworkZoom"];
        NSString *fixture = [directory stringByAppendingPathComponent:@"Episode-243.mp3"];
        NSString *start = [directory stringByAppendingPathComponent:@"start"];
        __block NSManagedObject *episode;
        __block UINavigationController *player;
        __block id originalArtwork;
        __block size_t originalWidth;
        __block size_t originalHeight;
        [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
            UIWindow *window = KeyWindow();
            if (!window || ![(id)UIApplication.sharedApplication.delegate valueForKey:@"mainViewController"]) return;
            id playback = [NSClassFromString(@"PlaybackManager") playbackManager];
            if (!episode) {
                if (![NSFileManager.defaultManager fileExistsAtPath:start]) return;
                id database = [NSClassFromString(@"DatabaseManager") sharedDatabaseManager];
                NSManagedObjectContext *context = [database valueForKey:@"objectContext"];
                NSManagedObject *feed = [NSEntityDescription insertNewObjectForEntityForName:@"Feed" inManagedObjectContext:context];
                [feed setValue:@"Come Fly With Us" forKey:@"title"];
                [feed setValue:[NSURL URLWithString:@"https://example.invalid/cfwu.xml"] forKey:@"sourceURL"];
                episode = [NSEntityDescription insertNewObjectForEntityForName:@"Episode" inManagedObjectContext:context];
                [episode setValue:NSUUID.UUID.UUIDString forKey:@"guid"];
                [episode setValue:NSUUID.UUID.UUIDString forKey:@"objectHash"];
                [episode setValue:@"CFWU 243 - Tollwut Zahnpasta" forKey:@"title"];
                [episode setValue:NSDate.date forKey:@"pubDate"];
                [episode setValue:@6316 forKey:@"duration"];
                [episode setValue:@NO forKey:@"consumed"];
                [episode setValue:feed forKey:@"feed"];
                NSManagedObject *medium = [NSEntityDescription insertNewObjectForEntityForName:@"Medium" inManagedObjectContext:context];
                [medium setValue:episode forKey:@"episode"];
                [medium setValue:[NSURL fileURLWithPath:fixture] forKey:@"fileURL"];
                [medium setValue:@"audio/mpeg" forKey:@"mimeType"];
                [database save];
                [[NSClassFromString(@"AudioSession") sharedAudioSession] playEpisode:episode queueUpCurrent:NO at:4078 autostart:YES];
            }
            if (!player && [[playback valueForKey:@"ready"] boolValue]) {
                player = [NSClassFromString(@"PlaybackViewController") playbackViewControllerWithEpisode:nil];
                [(id)player presentFromParentViewController:window.rootViewController autostart:NO completion:nil];
            }
            UICollectionView *collection = [[player.viewControllers.firstObject valueForKey:@"infoViewController"] valueForKey:@"chapterImagesCollection"];
            CGPoint center = CGPointMake(CGRectGetMidX(collection.bounds), CGRectGetMidY(collection.bounds));
            NSIndexPath *indexPath = [collection indexPathForItemAtPoint:center];
            UICollectionViewCell *cell = [collection cellForItemAtIndexPath:indexPath];
            UIImageView *thumbnail = [cell valueForKey:@"chapterImageView"];
            NSArray *artworks = [playback valueForKey:@"artworks"];
            id artwork = indexPath.item > 0 && indexPath.item <= artworks.count ? artworks[indexPath.item - 1] : nil;
            if (artwork != originalArtwork) {
                originalArtwork = artwork;
                NSData *data = [artwork valueForKey:@"data"];
                UIImage *image = data ? [UIImage imageWithData:data] : nil;
                originalWidth = image ? CGImageGetWidth(image.CGImage) : 0;
                originalHeight = image ? CGImageGetHeight(image.CGImage) : 0;
            }
            CGPoint windowCenter = [collection convertPoint:center toView:window];
            UIScrollView *viewer = (UIScrollView *)FindView(window, @"ChapterArtworkZoom");
            UIImageView *detail = (UIImageView *)FindView(viewer, @"ChapterArtworkZoomImage");
            NSDictionary *state = @{
                @"ready": [NSNumber numberWithBool:player.view.window != nil && !player.isBeingPresented && thumbnail.image != nil],
                @"title": [artwork valueForKey:@"label"] ?: @"",
                @"x": @(windowCenter.x / window.bounds.size.width),
                @"y": @(windowCenter.y / window.bounds.size.height),
                @"originalWidth": @(originalWidth), @"originalHeight": @(originalHeight),
                @"detailWidth": @(detail.image.CGImage ? CGImageGetWidth(detail.image.CGImage) : 0),
                @"detailHeight": @(detail.image.CGImage ? CGImageGetHeight(detail.image.CGImage) : 0),
                @"detailTitle": detail.accessibilityLabel ?: @"",
                @"scale": @(viewer.zoomScale), @"offsetX": @(viewer.contentOffset.x),
                @"time": [playback valueForKey:@"time"], @"paused": [playback valueForKey:@"paused"],
            };
            [[NSJSONSerialization dataWithJSONObject:state options:0 error:NULL]
                writeToFile:[directory stringByAppendingPathComponent:@"state.json"] atomically:YES];
        }];
    });
}
@end
