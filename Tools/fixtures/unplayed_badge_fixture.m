// Only used on the disposable simulator. Exercise the real store and backup pipeline.
#import <UIKit/UIKit.h>
#import <CoreData/CoreData.h>
#import "InstacastBackupImporter.h"
#import "InstacastBackupParser.h"

@interface NSObject (BadgeFixture)
+ (id)sharedDatabaseManager;
- (void)save;
+ (id)viewController;
- (NSManagedObjectContext *)newExportBackgroundContext;
- (NSURL *)createEverythingBackupWithContext:(NSManagedObjectContext *)context cachedEpisodeHashes:(NSSet *)hashes
    upNextSnapshots:(NSArray *)upNext nowPlayingSnapshot:(NSDictionary *)nowPlaying credentialValues:(NSDictionary *)credentials
    alternateIconName:(NSString *)icon deviceName:(NSString *)device error:(NSError **)error;
@end

static void seed(id database, NSManagedObjectContext *context) {
    for (NSNumber *count in @[@1, @123, @0]) {
        NSString *title = [@"Podcast " stringByAppendingString:count.stringValue];
        NSManagedObject *feed = [NSEntityDescription insertNewObjectForEntityForName:@"Feed" inManagedObjectContext:context];
        [feed setValue:title forKey:@"title"];
        [feed setValue:@"InstacastPlus" forKey:@"author"];
        [feed setValue:[NSURL URLWithString:[NSString stringWithFormat:@"https://example.invalid/%@.xml", count]] forKey:@"sourceURL"];
        [feed setValue:@YES forKey:@"subscribed"];
        for (NSInteger i = 0; i <= count.integerValue; ++i) {
            NSManagedObject *episode = [NSEntityDescription insertNewObjectForEntityForName:@"Episode" inManagedObjectContext:context];
            NSString *guid = [NSString stringWithFormat:@"badge-%@-%ld", count, (long)i];
            [episode setValue:guid forKey:@"guid"];
            [episode setValue:guid forKey:@"objectHash"];
            [episode setValue:guid forKey:@"title"];
            [episode setValue:NSDate.date forKey:@"pubDate"];
            [episode setValue:@(i == 0) forKey:@"consumed"];
            [episode setValue:feed forKey:@"feed"];
        }
    }
    [database save];
}

static void runFixture(NSString *action, id database, NSManagedObjectContext *context) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *xml = [documents URLByAppendingPathComponent:@"badge.xml"];
    if ([action isEqual:@"seed"]) {
        seed(database, context);
    } else if ([action isEqual:@"export"]) {
        id exporter = [NSClassFromString(@"ImportExportSettingsViewController") viewController];
        NSManagedObjectContext *reader = [database newExportBackgroundContext];
        [reader performBlock:^{
            NSURL *file = [exporter createEverythingBackupWithContext:reader cachedEpisodeHashes:[NSSet set]
                upNextSnapshots:@[] nowPlayingSnapshot:nil credentialValues:@{} alternateIconName:nil deviceName:@"Badge E2E" error:NULL];
            [NSFileManager.defaultManager copyItemAtURL:file toURL:xml error:NULL];
        }];
    } else if ([action isEqual:@"restore"]) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults removeObjectForKey:@"UnplayedBadgeColorHex"];
        [(Class)NSClassFromString(@"InstacastBackupParser") parseData:[NSData dataWithContentsOfURL:xml]
            completion:^(InstacastBackupData *backup, NSError *error) {
                if (!backup || error) return;
                [(Class)NSClassFromString(@"InstacastBackupImporter") importBackup:backup categories:ICBackupImportSettings
                    callbacks:(ICBackupImportCallbacks){0} completion:^(NSInteger imported, NSInteger queued, NSError *failure) {
                        if (failure) return;
                        NSDictionary *values = [defaults dictionaryWithValuesForKeys:@[
                            @"UnplayedCountBadge", @"UnplayedBadgeUsesInterfaceColor", @"UnplayedBadgeColorHex", @"DarkenPlayedPortion"
                        ]];
                        [[NSJSONSerialization dataWithJSONObject:values options:0 error:NULL]
                            writeToURL:[documents URLByAppendingPathComponent:@"restored.json"] atomically:YES];
                    }];
            }];
    }
}

__attribute__((constructor)) static void installBadgeFixture(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
            id database = [NSClassFromString(@"DatabaseManager") sharedDatabaseManager];
            NSManagedObjectContext *context = [database valueForKey:@"objectContext"];
            if (!context.persistentStoreCoordinator.persistentStores.count) return;
            [timer invalidate];
            runFixture(NSProcessInfo.processInfo.environment[@"BADGE_FIXTURE"], database, context);
        }];
    });
}
