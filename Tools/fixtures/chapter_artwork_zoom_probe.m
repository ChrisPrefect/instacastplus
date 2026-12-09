#import <UIKit/UIKit.h>
#import <CoreData/CoreData.h>
#import <math.h>

@interface NSObject (ChapterArtworkZoomProbeCalls)
+ (id)sharedDatabaseManager;
+ (id)sharedAudioSession;
+ (id)playbackManager;
+ (id)playbackViewControllerWithEpisode:(id)episode;
+ (NSURL*)fileURLToCachedImageForImageURL:(NSURL*)url size:(NSInteger)size grayscale:(BOOL)grayscale;
- (void)presentFromParentViewController:(UIViewController*)parent autostart:(BOOL)autostart completion:(void(^)(void))completion;
- (void)playEpisode:(id)episode queueUpCurrent:(BOOL)queue at:(double)position autostart:(BOOL)autostart;
- (void)seekToTime:(NSTimeInterval)time tolerance:(BOOL)tolerance;
- (void)save;
@end

static void CacheCover(NSURL *url, UIWindow *window) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(430, 430)];
    NSData *image = [renderer JPEGDataWithCompressionQuality:0.8 actions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.systemBlueColor setFill];
        UIRectFill(CGRectMake(0, 0, 430, 430));
        [UIColor.systemYellowColor setFill];
        UIRectFill(CGRectMake(94, 94, 242, 242));
    }];
    for (NSNumber *size in @[@320, @(ceil(window.bounds.size.width))]) {
        NSURL *destination = [NSClassFromString(@"ImageCacheManager") fileURLToCachedImageForImageURL:url size:size.integerValue grayscale:NO];
        [image writeToURL:destination atomically:YES];
    }
}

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
        NSString *start = [directory stringByAppendingPathComponent:@"start"];
        NSString *measure = [directory stringByAppendingPathComponent:@"measure"];
        NSString *seek = [directory stringByAppendingPathComponent:@"seek"];
        __block NSString *activeScenario;
        __block UINavigationController *player;
        __block id originalArtwork;
        __block size_t originalWidth = 0;
        __block size_t originalHeight = 0;
        __block CGFloat peakCoverOffset = 0;
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.06 repeats:YES block:^(NSTimer *timer) {
            UIWindow *window = KeyWindow();
            if (!window || ![(id)UIApplication.sharedApplication.delegate valueForKey:@"mainViewController"]) return;
            id playback = [NSClassFromString(@"PlaybackManager") playbackManager];
            NSString *scenario = [NSString stringWithContentsOfFile:start encoding:NSUTF8StringEncoding error:NULL];
            if (!scenario.length) return;
            BOOL coverOnly = [scenario isEqualToString:@"cover"];
            if (![scenario isEqualToString:activeScenario]) {
                activeScenario = scenario;
                id database = [NSClassFromString(@"DatabaseManager") sharedDatabaseManager];
                NSManagedObjectContext *context = [database valueForKey:@"objectContext"];
                NSManagedObject *feed = [NSEntityDescription insertNewObjectForEntityForName:@"Feed" inManagedObjectContext:context];
                [feed setValue:@"Come Fly With Us" forKey:@"title"];
                [feed setValue:[NSURL URLWithString:@"https://example.invalid/cfwu.xml"] forKey:@"sourceURL"];
                NSManagedObject *episode = [NSEntityDescription insertNewObjectForEntityForName:@"Episode" inManagedObjectContext:context];
                [episode setValue:NSUUID.UUID.UUIDString forKey:@"guid"];
                [episode setValue:NSUUID.UUID.UUIDString forKey:@"objectHash"];
                [episode setValue:coverOnly ? @"Cover ohne Kapitel" : @"CFWU 243 - Tollwut Zahnpasta" forKey:@"title"];
                [episode setValue:NSDate.date forKey:@"pubDate"];
                [episode setValue:coverOnly ? @90 : @6316 forKey:@"duration"];
                [episode setValue:@NO forKey:@"consumed"];
                [episode setValue:feed forKey:@"feed"];
                if (coverOnly) {
                    NSURL *coverURL = [NSURL URLWithString:@"https://example.invalid/cover.jpg"];
                    CacheCover(coverURL, window);
                    [episode setValue:coverURL forKey:@"imageURL"];
                    [feed setValue:coverURL forKey:@"imageURL"];
                }
                NSManagedObject *medium = [NSEntityDescription insertNewObjectForEntityForName:@"Medium" inManagedObjectContext:context];
                [medium setValue:episode forKey:@"episode"];
                NSString *fixture = [directory stringByAppendingPathComponent:coverOnly ? @"Cover.wav" : @"Episode-243.mp3"];
                [medium setValue:[NSURL fileURLWithPath:fixture] forKey:@"fileURL"];
                [medium setValue:coverOnly ? @"audio/wav" : @"audio/mpeg" forKey:@"mimeType"];
                [database save];
                [[NSClassFromString(@"AudioSession") sharedAudioSession] playEpisode:episode queueUpCurrent:NO at:coverOnly ? 10 : 4078 autostart:!coverOnly];
            }
            if (!player && [[playback valueForKey:@"ready"] boolValue]) {
                player = [NSClassFromString(@"PlaybackViewController") playbackViewControllerWithEpisode:nil];
                [(id)player presentFromParentViewController:window.rootViewController autostart:NO completion:nil];
            }
            NSString *seekTime = [NSString stringWithContentsOfFile:seek encoding:NSUTF8StringEncoding error:NULL];
            if (seekTime.length && [[playback valueForKey:@"ready"] boolValue]) {
                [NSFileManager.defaultManager removeItemAtPath:seek error:NULL];
                [playback seekToTime:seekTime.doubleValue tolerance:NO];
            }
            UITableViewController *info = [player.viewControllers.firstObject valueForKey:@"infoViewController"];
            UITableView *table = info.tableView;
            UICollectionView *collection = [info valueForKey:@"chapterImagesCollection"];
            CGPoint center = CGPointMake(CGRectGetMidX(collection.bounds), CGRectGetMidY(collection.bounds));
            NSIndexPath *indexPath = [collection indexPathForItemAtPoint:center];
            UICollectionViewCell *cell = [collection cellForItemAtIndexPath:indexPath];
            UIImageView *thumbnail = [cell valueForKey:@"chapterImageView"];
            NSArray *artworks = [playback valueForKey:@"artworks"];
            NSInteger playingIndex = [[playback valueForKey:@"currentArtwork"] integerValue];
            id playingArtwork = playingIndex >= 0 && (NSUInteger)playingIndex < artworks.count ? artworks[playingIndex] : nil;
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
            UIViewController *modal = player.presentedViewController;
            NSInteger overlays = 0;
            for (UIView *view in cell.contentView.subviews) {
                if (view != thumbnail && !view.hidden && view.alpha > 0) overlays++;
            }
            CGFloat coverOffset = table.contentOffset.y + table.adjustedContentInset.top;
            BOOL measuring = [NSFileManager.defaultManager fileExistsAtPath:measure];
            peakCoverOffset = measuring ? MAX(peakCoverOffset, fabs(coverOffset)) : 0;
            UITableViewCell *bookmark = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
            CGPoint bookmarkCenter = [bookmark convertPoint:CGPointMake(CGRectGetMidX(bookmark.bounds), CGRectGetMidY(bookmark.bounds)) toView:window];
            UIView *bookmarkHit = bookmark ? [window hitTest:bookmarkCenter withEvent:nil] : nil;
            NSDictionary *state = @{
                @"ready": [NSNumber numberWithBool:[[playback valueForKey:@"ready"] boolValue] &&
                           player.view.window != nil && !player.isBeingPresented && thumbnail.image != nil],
                @"episode": [[playback valueForKey:@"playingEpisode"] valueForKey:@"title"] ?: @"",
                @"title": [artwork valueForKey:@"label"] ?: @"",
                @"playingArtwork": [playingArtwork valueForKey:@"label"] ?: @"",
                @"playerOffsetX": @(collection.contentOffset.x),
                @"playerPaging": [NSNumber numberWithBool:collection.isDragging || collection.isDecelerating],
                @"x": @(windowCenter.x / window.bounds.size.width),
                @"y": @(windowCenter.y / window.bounds.size.height),
                @"originalWidth": @(originalWidth), @"originalHeight": @(originalHeight),
                @"detailWidth": @(detail.image.CGImage ? CGImageGetWidth(detail.image.CGImage) : 0),
                @"detailHeight": @(detail.image.CGImage ? CGImageGetHeight(detail.image.CGImage) : 0),
                @"detailTitle": detail.accessibilityLabel ?: @"",
                @"scale": @(viewer.zoomScale), @"offsetX": @(viewer.contentOffset.x),
                @"overlays": @(overlays),
                @"detailNavigationBar": [NSNumber numberWithBool:[modal isKindOfClass:UINavigationController.class] &&
                                         !((UINavigationController *)modal).navigationBar.hidden],
                @"coverOffset": @(coverOffset), @"peakCoverOffset": @(peakCoverOffset),
                @"chapterRows": @([table numberOfRowsInSection:0]),
                @"bookmarkRows": @([table numberOfRowsInSection:1]),
                @"bookmarkHittable": [NSNumber numberWithBool:bookmarkHit && [bookmarkHit isDescendantOfView:bookmark]],
                @"time": [playback valueForKey:@"time"], @"paused": [playback valueForKey:@"paused"],
            };
            [[NSJSONSerialization dataWithJSONObject:state options:0 error:NULL]
                writeToFile:[directory stringByAppendingPathComponent:@"state.json"] atomically:YES];
        }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    });
}
@end
