//
//  PlayInfoViewController2.m
//  Instacast
//
//  Created by Martin Hering on 02.08.14.
//
//

#import <objc/runtime.h>
#import <math.h>
#import <AVFoundation/AVFoundation.h>

#import "InstacastPlus-Swift.h"
#import "PlayerInfoViewController_v5.h"
#import "ChaptersTableViewCell.h"
#import "ChapterSkipListViewController.h"
#import "PlayerInfoHeaderFooterView.h"
#import "PlayerBookmarksTableViewCell.h"
#import "UIViewController+ShowNotes.h"
#import "EpisodesTableViewCell.h"
#import "ICEpisodeSwipeActionHandler.h"
#import "PlayerVideoViewController.h"
#import "PlayerView.h"
#import "PlaybackViewController.h"
#import "AudioSession.h"
#import "CacheManager.h"
#import "ChapterImageCell.h"
#import "UIImage+Utils.h"
#import "ICMetadata.h"
#import "InstacastAppDelegate.h"
#import "NSString+ICParser.h"
#import <MediaPlayer/MediaPlayer.h>

static NSString* kChapterCell = @"ChapterCell";
static NSString* kBookmarkCell = @"BookmarkCell";
static NSString* kUpNextCell = @"UpNextCell";
static NSString* kHeaderView = @"HeaderView";
static NSString* kFeedPropertyPreferredTranscriptLanguage = @"preferredTranscriptLanguage";
static NSString* kFeedPropertyPreferredTranscriptURL = @"preferredTranscriptURL";

@interface ICPlayerChapterDisplayItem : NSObject
@property (nonatomic) int32_t index;
@property (nonatomic, copy) NSString* title;
@property (nonatomic) NSTimeInterval duration;
@property (nonatomic) NSTimeInterval timecode;
@property (nonatomic, strong) NSURL* linkURL;
@property (nonatomic, strong) ICMetadataChapter* sourceChapter;
@end

@implementation ICPlayerChapterDisplayItem
@end

@interface ICChapterArtworkZoomViewController : UIViewController <UIScrollViewDelegate, UIGestureRecognizerDelegate>
- (instancetype)initWithArtworks:(NSArray<ICMetadataImage*>*)artworks index:(NSInteger)index image:(UIImage*)image;
@property (nonatomic, copy) void (^didClose)(ICMetadataImage* artwork);
@end

@implementation ICChapterArtworkZoomViewController {
    NSArray<ICMetadataImage*>* _artworks;
    NSInteger _displayedArtworkIndex;
    NSInteger _requestedArtworkIndex;
    UIImageView* _artworkView;
    UIScrollView* _zoomView;
    CGSize _viewportSize;
}

- (instancetype)initWithArtworks:(NSArray<ICMetadataImage*>*)artworks index:(NSInteger)index image:(UIImage*)image
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _artworks = [artworks copy];
        _displayedArtworkIndex = index;
        _requestedArtworkIndex = index;
        _artworkView = [[UIImageView alloc] initWithImage:image];
        _artworkView.contentMode = UIViewContentModeScaleAspectFit;
        _artworkView.isAccessibilityElement = YES;
        _artworkView.accessibilityIdentifier = @"ChapterArtworkZoomImage";
        NSString* label = _artworks[index].label;
        _artworkView.accessibilityLabel = label.length > 0 ? label : @"Chapter Artwork".ls;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.view.accessibilityViewIsModal = YES;
    _artworkView.accessibilityCustomActions = @[
        [[UIAccessibilityCustomAction alloc] initWithName:@"Close".ls target:self selector:@selector(accessibilityPerformEscape)]
    ];
    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_close)]];

    _zoomView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _zoomView.accessibilityIdentifier = @"ChapterArtworkZoom";
    _zoomView.translatesAutoresizingMaskIntoConstraints = NO;
    _zoomView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _zoomView.minimumZoomScale = 1;
    _zoomView.maximumZoomScale = 4;
    _zoomView.showsHorizontalScrollIndicator = NO;
    _zoomView.showsVerticalScrollIndicator = NO;
    _zoomView.delegate = self;
    _zoomView.panGestureRecognizer.enabled = NO;
    [_zoomView addSubview:_artworkView];
    [self.view addSubview:_zoomView];

    UISwipeGestureRecognizer* next = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(_swipe:)];
    next.direction = UISwipeGestureRecognizerDirectionLeft;
    next.delegate = self;
    [self.view addGestureRecognizer:next];
    UISwipeGestureRecognizer* previous = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(_swipe:)];
    previous.direction = UISwipeGestureRecognizerDirectionRight;
    previous.delegate = self;
    [self.view addGestureRecognizer:previous];

    UILayoutGuide* safeArea = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_zoomView.topAnchor constraintEqualToAnchor:safeArea.topAnchor],
        [_zoomView.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor],
        [_zoomView.leadingAnchor constraintEqualToAnchor:safeArea.leadingAnchor],
        [_zoomView.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor],
    ]];
}

- (BOOL)prefersStatusBarHidden
{
    return YES;
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGSize viewport = _zoomView.bounds.size;
    if (viewport.width <= 0 || viewport.height <= 0 || CGSizeEqualToSize(_viewportSize, viewport)) {
        return;
    }
    _viewportSize = viewport;
    [_zoomView setZoomScale:_zoomView.minimumZoomScale animated:NO];
    CGRect fitted = AVMakeRectWithAspectRatioInsideRect(_artworkView.image.size, (CGRect){CGPointZero, viewport});
    _artworkView.frame = (CGRect){CGPointZero, fitted.size};
    _zoomView.contentSize = fitted.size;
    _zoomView.contentOffset = CGPointZero;
    [self scrollViewDidZoom:_zoomView];
}

- (UIView*)viewForZoomingInScrollView:(UIScrollView*)scrollView
{
    return _artworkView;
}

- (void)scrollViewDidZoom:(UIScrollView*)scrollView
{
    scrollView.panGestureRecognizer.enabled = scrollView.zoomScale > scrollView.minimumZoomScale;
    CGSize viewport = scrollView.bounds.size;
    CGSize imageSize = _artworkView.frame.size;
    _artworkView.center = CGPointMake(MAX(viewport.width, imageSize.width) / 2,
                                     MAX(viewport.height, imageSize.height) / 2);
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)gestureRecognizer
{
    return !_zoomView.isZooming && _zoomView.zoomScale <= _zoomView.minimumZoomScale;
}

- (void)_swipe:(UISwipeGestureRecognizer*)gesture
{
    NSInteger index = _requestedArtworkIndex + (gesture.direction == UISwipeGestureRecognizerDirectionLeft ? 1 : -1);
    if (index < 0 || index >= (NSInteger)_artworks.count) {
        return;
    }
    _requestedArtworkIndex = index;
    ICMetadataImage* artwork = _artworks[index];
    __weak typeof(self) weakSelf = self;
    [artwork loadPlatformImageWithCompletion:^(UIImage* image) {
        typeof(self) self = weakSelf;
        if (!self || !image || index != self->_requestedArtworkIndex || index == self->_displayedArtworkIndex || self.isBeingDismissed) {
            return;
        }
        self->_displayedArtworkIndex = index;
        self->_artworkView.image = image;
        self->_artworkView.accessibilityLabel = artwork.label.length > 0 ? artwork.label : @"Chapter Artwork".ls;
        self->_viewportSize = CGSizeZero;
        [self.view setNeedsLayout];
    }];
}

- (void)_close
{
    if (self.isBeingDismissed) {
        return;
    }
    ICMetadataImage* artwork = _artworks[_displayedArtworkIndex];
    void (^didClose)(ICMetadataImage*) = self.didClose;
    [self dismissViewControllerAnimated:YES completion:^{
        if (didClose) didClose(artwork);
    }];
}

- (BOOL)accessibilityPerformEscape
{
    [self _close];
    return YES;
}
@end

static NSDictionary* ICTranscriptCueMake(NSTimeInterval start, NSTimeInterval end, NSString* text)
{
    // Playback converts seconds to a signed 64-bit millisecond CMTime value.
    NSTimeInterval maximumSeekTime = (double)INT64_MAX / 1000.0;
    if (text.length == 0 || !isfinite(start) || !isfinite(end) || start < 0 ||
        start >= maximumSeekTime || end >= maximumSeekTime) {
        return nil;
    }
    return @{ @"start": @(start), @"end": @(end), @"text": text };
}

static NSTimeInterval ICTranscriptParseTimecode(NSString* value)
{
    if (![value isKindOfClass:[NSString class]]) {
        return -1;
    }

    NSString* trimmed = [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if (trimmed.length == 0) {
        return -1;
    }

    if ([trimmed hasSuffix:@"ms"]) {
        return [[trimmed substringToIndex:trimmed.length - 2] doubleValue] / 1000.0;
    }
    if ([trimmed hasSuffix:@"s"] && ![trimmed containsString:@":"]) {
        return [[trimmed substringToIndex:trimmed.length - 1] doubleValue];
    }
    if ([trimmed hasSuffix:@"m"] && ![trimmed containsString:@":"]) {
        return [[trimmed substringToIndex:trimmed.length - 1] doubleValue] * 60.0;
    }
    if ([trimmed hasSuffix:@"h"] && ![trimmed containsString:@":"]) {
        return [[trimmed substringToIndex:trimmed.length - 1] doubleValue] * 3600.0;
    }

    NSString* normalized = [trimmed stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSArray* parts = [normalized componentsSeparatedByString:@":"];
    if (parts.count == 1) {
        return [parts[0] doubleValue];
    }

    double seconds = 0;
    NSInteger factor = 1;
    for (NSInteger idx = (NSInteger)parts.count - 1; idx >= 0; idx--) {
        seconds += [parts[idx] doubleValue] * factor;
        factor *= 60;
    }
    return seconds;
}

static NSString* ICTranscriptDecodedString(NSData* data)
{
    if (data.length == 0) {
        return nil;
    }

    NSString* text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (text.length > 0) {
        return text;
    }
    text = [[NSString alloc] initWithData:data encoding:NSUnicodeStringEncoding];
    if (text.length > 0) {
        return text;
    }
    text = [[NSString alloc] initWithData:data encoding:NSUTF16LittleEndianStringEncoding];
    if (text.length > 0) {
        return text;
    }
    text = [[NSString alloc] initWithData:data encoding:NSUTF16BigEndianStringEncoding];
    if (text.length > 0) {
        return text;
    }
    text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    return text;
}

static NSArray<NSDictionary*>* ICTranscriptNormalizeCues(NSArray<NSDictionary*>* cues)
{
    if (cues.count == 0) {
        return @[];
    }

    NSArray* sorted = [cues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary* cue1, NSDictionary* cue2) {
        double s1 = [cue1[@"start"] doubleValue];
        double s2 = [cue2[@"start"] doubleValue];
        if (s1 < s2) {
            return NSOrderedAscending;
        }
        if (s1 > s2) {
            return NSOrderedDescending;
        }
        return NSOrderedSame;
    }];

    NSMutableArray* normalized = [NSMutableArray arrayWithCapacity:sorted.count];
    for (NSInteger i = 0; i < (NSInteger)sorted.count; i++) {
        NSDictionary* cue = sorted[i];
        double start = [cue[@"start"] doubleValue];
        double end = [cue[@"end"] doubleValue];
        NSString* text = [cue[@"text"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length == 0 || start < 0) {
            continue;
        }

        if (!(end > start)) {
            if (i + 1 < (NSInteger)sorted.count) {
                double nextStart = [sorted[i + 1][@"start"] doubleValue];
                if (nextStart > start) {
                    end = nextStart;
                } else {
                    end = start + 2;
                }
            } else {
                end = start + 2;
            }
        }

        NSDictionary* normalizedCue = ICTranscriptCueMake(start, end, text);
        if (normalizedCue) {
            [normalized addObject:normalizedCue];
        }
    }

    return normalized;
}

static NSArray<NSDictionary*>* ICTranscriptParseArrowTimedText(NSString* text)
{
    if (text.length == 0) {
        return @[];
    }

    NSCharacterSet* ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSArray* rawLines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray* cues = [NSMutableArray array];
    NSInteger idx = 0;

    while (idx < (NSInteger)rawLines.count) {
        NSString* line = [rawLines[idx] stringByTrimmingCharactersInSet:ws];
        if (line.length == 0 || [line hasPrefix:@"WEBVTT"] || [line hasPrefix:@"NOTE"]) {
            idx++;
            continue;
        }

        if ([line rangeOfString:@"-->"].location == NSNotFound) {
            if (idx + 1 < (NSInteger)rawLines.count) {
                NSString* maybeTimeLine = [rawLines[idx + 1] stringByTrimmingCharactersInSet:ws];
                if ([maybeTimeLine rangeOfString:@"-->"].location != NSNotFound) {
                    line = maybeTimeLine;
                    idx++;
                } else {
                    idx++;
                    continue;
                }
            } else {
                break;
            }
        }

        NSArray* components = [line componentsSeparatedByString:@"-->"];
        if (components.count < 2) {
            idx++;
            continue;
        }

        NSString* startString = [components[0] stringByTrimmingCharactersInSet:ws];
        NSString* endSection = [components[1] stringByTrimmingCharactersInSet:ws];
        NSString* endString = [[endSection componentsSeparatedByCharactersInSet:ws] firstObject];

        NSTimeInterval start = ICTranscriptParseTimecode(startString);
        NSTimeInterval end = ICTranscriptParseTimecode(endString);
        idx++;

        NSMutableArray* lineParts = [NSMutableArray array];
        while (idx < (NSInteger)rawLines.count) {
            NSString* cueLine = rawLines[idx];
            NSString* trimmedCueLine = [cueLine stringByTrimmingCharactersInSet:ws];
            if (trimmedCueLine.length == 0) {
                idx++;
                break;
            }
            [lineParts addObject:trimmedCueLine];
            idx++;
        }

        NSString* cueText = [[lineParts componentsJoinedByString:@"\n"] stringByStrippingHTML];
        NSDictionary* cue = ICTranscriptCueMake(start, end, cueText);
        if (cue) {
            [cues addObject:cue];
        }
    }

    return ICTranscriptNormalizeCues(cues);
}

static NSArray<NSDictionary*>* ICTranscriptParseLRC(NSString* text)
{
    if (text.length == 0) {
        return @[];
    }

    NSRegularExpression* timeTagRegex = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,2}:\\d{2}(?:[\\.:]\\d{1,3})?)\\]"
                                                                                   options:0
                                                                                     error:nil];
    NSArray* lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray* cues = [NSMutableArray array];
    NSCharacterSet* ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];

    for (NSString* line in lines) {
        NSArray<NSTextCheckingResult*>* matches = [timeTagRegex matchesInString:line options:0 range:NSMakeRange(0, line.length)];
        if (matches.count == 0) {
            continue;
        }

        NSString* cueText = [timeTagRegex stringByReplacingMatchesInString:line options:0 range:NSMakeRange(0, line.length) withTemplate:@""];
        cueText = [[cueText stringByTrimmingCharactersInSet:ws] stringByStrippingHTML];
        if (cueText.length == 0) {
            continue;
        }

        for (NSTextCheckingResult* match in matches) {
            NSString* timeString = [line substringWithRange:[match rangeAtIndex:1]];
            NSDictionary* cue = ICTranscriptCueMake(ICTranscriptParseTimecode(timeString), 0, cueText);
            if (cue) {
                [cues addObject:cue];
            }
        }
    }

    return ICTranscriptNormalizeCues(cues);
}

static NSString* ICTranscriptXMLAttribute(NSString* attributes, NSString* key)
{
    if (attributes.length == 0 || key.length == 0) {
        return nil;
    }

    NSString* pattern = [NSString stringWithFormat:@"%@\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]", key];
    NSRegularExpression* regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                            options:NSRegularExpressionCaseInsensitive
                                                                              error:nil];
    NSTextCheckingResult* match = [regex firstMatchInString:attributes options:0 range:NSMakeRange(0, attributes.length)];
    if (!match || [match numberOfRanges] < 2) {
        return nil;
    }
    return [attributes substringWithRange:[match rangeAtIndex:1]];
}

static NSArray<NSDictionary*>* ICTranscriptParseTTML(NSString* text)
{
    if (text.length == 0) {
        return @[];
    }

    NSRegularExpression* pTagRegex = [NSRegularExpression regularExpressionWithPattern:@"<p\\b([^>]*)>(.*?)</p>"
                                                                                options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators
                                                                                  error:nil];
    NSMutableArray* cues = [NSMutableArray array];
    NSArray<NSTextCheckingResult*>* matches = [pTagRegex matchesInString:text options:0 range:NSMakeRange(0, text.length)];

    for (NSTextCheckingResult* match in matches) {
        if ([match numberOfRanges] < 3) {
            continue;
        }
        NSString* attrs = [text substringWithRange:[match rangeAtIndex:1]];
        NSString* inner = [text substringWithRange:[match rangeAtIndex:2]];
        NSString* startString = ICTranscriptXMLAttribute(attrs, @"begin");
        NSString* endString = ICTranscriptXMLAttribute(attrs, @"end");
        NSString* durString = ICTranscriptXMLAttribute(attrs, @"dur");
        NSTimeInterval start = ICTranscriptParseTimecode(startString);
        NSTimeInterval end = ICTranscriptParseTimecode(endString);
        if (!(end > start) && durString.length > 0) {
            NSTimeInterval duration = ICTranscriptParseTimecode(durString);
            if (duration > 0) {
                end = start + duration;
            }
        }

        NSString* cueText = [inner stringByReplacingOccurrencesOfString:@"<br/>" withString:@"\n"];
        cueText = [cueText stringByReplacingOccurrencesOfString:@"<br />" withString:@"\n"];
        cueText = [cueText stringByStrippingHTML];
        NSDictionary* cue = ICTranscriptCueMake(start, end, cueText);
        if (cue) {
            [cues addObject:cue];
        }
    }

    return ICTranscriptNormalizeCues(cues);
}

static NSTimeInterval ICTranscriptTimeFromJSONValue(id value)
{
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value doubleValue];
    }
    if ([value isKindOfClass:[NSString class]]) {
        return ICTranscriptParseTimecode((NSString*)value);
    }
    return -1;
}

static NSString* ICTranscriptStringFromJSONDictionary(NSDictionary* dict)
{
    NSArray* keys = @[ @"text", @"value", @"line", @"cue", @"utterance", @"transcript", @"body" ];
    for (NSString* key in keys) {
        id value = dict[key];
        if ([value isKindOfClass:[NSString class]] && [(NSString*)value length] > 0) {
            return (NSString*)value;
        }
    }
    return nil;
}

static void ICTranscriptCollectJSONCues(id object, NSMutableArray<NSDictionary*>* cues)
{
    if ([object isKindOfClass:[NSArray class]]) {
        for (id entry in (NSArray*)object) {
            ICTranscriptCollectJSONCues(entry, cues);
        }
        return;
    }

    if (![object isKindOfClass:[NSDictionary class]]) {
        return;
    }

    NSDictionary* dict = (NSDictionary*)object;
    NSArray* startKeys = @[ @"start", @"startTime", @"start_time", @"begin", @"from", @"t" ];
    NSArray* endKeys = @[ @"end", @"endTime", @"end_time", @"to", @"until" ];
    NSArray* durationKeys = @[ @"duration", @"dur", @"d" ];

    NSTimeInterval start = -1;
    NSTimeInterval end = -1;
    NSTimeInterval duration = -1;

    for (NSString* key in startKeys) {
        start = ICTranscriptTimeFromJSONValue(dict[key]);
        if (start >= 0) {
            break;
        }
    }
    for (NSString* key in endKeys) {
        end = ICTranscriptTimeFromJSONValue(dict[key]);
        if (end >= 0) {
            break;
        }
    }
    for (NSString* key in durationKeys) {
        duration = ICTranscriptTimeFromJSONValue(dict[key]);
        if (duration >= 0) {
            break;
        }
    }

    if (start >= 0 && !(end > start) && duration > 0) {
        end = start + duration;
    }

    NSString* cueText = ICTranscriptStringFromJSONDictionary(dict);
    NSDictionary* cue = ICTranscriptCueMake(start, end, [cueText stringByStrippingHTML]);
    if (cue) {
        [cues addObject:cue];
    }

    for (id value in dict.allValues) {
        ICTranscriptCollectJSONCues(value, cues);
    }
}

static NSArray<NSDictionary*>* ICTranscriptParseJSON(NSData* data)
{
    if (data.length == 0) {
        return @[];
    }

    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!json) {
        return @[];
    }

    NSMutableArray* cues = [NSMutableArray array];
    ICTranscriptCollectJSONCues(json, cues);
    return ICTranscriptNormalizeCues(cues);
}

static NSArray<NSDictionary*>* ICTranscriptParsePlainText(NSString* text)
{
    if (text.length == 0) {
        return @[];
    }

    NSString* normalized = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    normalized = [[normalized stringByStrippingHTML] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (normalized.length == 0) {
        return @[];
    }

    // Static transcript fallback: no timing metadata available.
    NSDictionary* cue = @{ @"start": @0, @"end": @3153600000.0, @"text": normalized, @"untimed": @YES };
    return cue ? @[cue] : @[];
}

static BOOL ICTranscriptTypeContains(NSString* value, NSString* token)
{
    if (value.length == 0 || token.length == 0) {
        return NO;
    }
    return ([[value lowercaseString] rangeOfString:[token lowercaseString]].location != NSNotFound);
}

enum {
    kChaptersSection = 0,
    kBookmarksSection,
    kUpNextSection,
    kNumberOfSections
};



@interface PlayerInfoViewController_v5 () <UICollectionViewDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIScrollViewDelegate, UITextViewDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong, readwrite) UIImageView* imageView;

@property (nonatomic) NSTimeInterval duration;
@property (nonatomic, strong) NSArray* chapters;
@property (nonatomic, copy) NSString* displayedAudioIdentityNotice;
@property (nonatomic) NSUInteger transcriptLoadGeneration;
@property (nonatomic) NSInteger	currentChapterIndex;
@property (nonatomic, strong) NSArray* bookmarks;
@property (nonatomic, strong) NSMutableDictionary<NSValue*, UIColor*>* averageColorCache;
@property (nonatomic, readwrite) BOOL transcriptVisible;
@property (nonatomic) BOOL transcriptAvailable;
@property (nonatomic, strong) UIView* transcriptContainerView;

@property (nonatomic, strong) UITextView* transcriptTextView;
@property (nonatomic, strong) UIButton* transcriptPickerButton;
@property (nonatomic, strong) NSArray<NSValue*>* transcriptCueRanges;
@property (nonatomic, strong) NSArray<NSDictionary*>* transcriptSources;
@property (nonatomic, strong) NSArray<NSDictionary*>* transcriptCues;
@property (nonatomic, strong) NSDictionary* selectedTranscriptDescriptor;
@property (nonatomic) NSInteger activeTranscriptCueIndex;
@property (nonatomic, strong) NSURLSessionDataTask* transcriptTask;
@property (nonatomic, strong) NSMutableDictionary<NSString*, NSURLSessionDataTask*>* transcriptPrefetchTasks;
@property (nonatomic, strong) NSMutableDictionary<NSString*, NSObject*>* transcriptPrefetchCacheCheckTokens;
@property (nonatomic, strong) NSTimer* transcriptFollowResumeTimer;
@property (nonatomic, strong) NSTimer* transcriptSyncTimer;
@property (nonatomic) BOOL transcriptAutoFollowSuspended;

// — Transcript Search —
@property (nonatomic, strong) UIButton* transcriptSearchButton;
@property (nonatomic, strong) UIVisualEffectView* transcriptSearchBarContainer;
@property (nonatomic, strong) UITextField* transcriptSearchField;
@property (nonatomic, strong) UIButton* transcriptSearchUpButton;
@property (nonatomic, strong) UIButton* transcriptSearchDownButton;
@property (nonatomic, strong) UIButton* transcriptSearchCloseButton;
@property (nonatomic, strong) UILabel* transcriptSearchCountLabel;
@property (nonatomic, strong) NSArray<NSValue*>* transcriptSearchMatchRanges;
@property (nonatomic, strong) NSArray<NSValue*>* transcriptAppliedSearchHighlightRanges;
@property (nonatomic) NSInteger transcriptSearchCurrentIndex;
@property (nonatomic) BOOL transcriptSearchActive;
@property (nonatomic) BOOL transcriptWasPaused;
@property (nonatomic) BOOL pendingTranscriptShowAfterScrollToTop;
@property (nonatomic, copy) NSString* transcriptDataEpisodeHash;
@property (nonatomic, copy) NSString* transcriptLoadedEpisodeHash;
@property (nonatomic) BOOL swipeInteractionActive;
@property (nonatomic) BOOL configuredSwipeActionActive;
@property (nonatomic) BOOL pendingPlaylistReloadAfterSwipe;

- (NSInteger)_transcriptUtilityRankForDescriptor:(NSDictionary*)descriptor;
- (void)_updateTranscriptSyncTimerState;
- (void)_invalidateTranscriptStateForCacheNotification:(NSNotification*)notification;
- (void)_invalidateTranscriptMemoryCacheForEpisodeHash:(NSString*)episodeHash;
- (void)_readCachedTranscriptDataForEpisodeHash:(NSString*)episodeHash
                                    resolvedURL:(NSString*)resolvedURL
                                     completion:(void (^)(NSData* data))completion;
- (void)_checkCachedTranscriptDataForEpisodeHash:(NSString*)episodeHash
                                     resolvedURL:(NSString*)resolvedURL
                                      completion:(void (^)(BOOL cachedDataExists))completion;
- (void)_startTranscriptPrefetchDescriptor:(NSDictionary*)descriptor
                                    episode:(CDEpisode*)episode
                                   attempts:(NSArray<NSString*>*)attempts
                                   urlIndex:(NSInteger)urlIndex;
- (void)_prefetchTranscriptSourcesForEpisode:(CDEpisode*)episode startingAtIndex:(NSUInteger)startIndex;
- (void)_appendTranscriptURLAttemptForRawValue:(NSString*)rawValue
                                       episode:(CDEpisode*)episode
                                      attempts:(NSMutableOrderedSet<NSString*>*)attempts;
- (void) _syncChapterImageCollectionToCurrentArtwork;
- (void)_scrollToChapterArtworkAtIndex:(NSUInteger)index;
- (void)_setEpisodeArtworkForCell:(ChapterImageCell*)cell collectionView:(UICollectionView*)collectionView indexPath:(NSIndexPath*)indexPath imageURL:(NSURL*)imageURL;
@end


// Static in-memory cache for parsed transcript cues — survives across player open/close cycles
static NSString* s_transcriptCachedEpisodeHash;
static NSArray<NSDictionary*>* s_transcriptCachedCues;
static NSDictionary* s_transcriptCachedDescriptor;
static NSArray<NSDictionary*>* s_transcriptCachedSources;
static NSAttributedString* s_transcriptCachedAttrString;
static NSArray<NSValue*>* s_transcriptCachedRanges;

@implementation PlayerInfoViewController_v5 {
    BOOL _observing;
    CGPoint _oldContentOffset;
    CGPoint _oldScrollVelocity;
    BOOL _dismissEnded;
    CGFloat _startY;
    BOOL _didWillAppear;
    BOOL _hasAppeared;
    BOOL _scrollingToChapterList;
    BOOL _chapterListAnchorActive;
    BOOL _chapterListTransitionActive;
    CGFloat _chapterListTargetY;
    NSString* _transcriptLoadingURL;
    NSInteger _previousTranscriptCueIndex;
    CGSize _lastTranscriptBoundsSize;
    NSString* _transcriptSearchTerm;
    NSString* _transcriptTaskEpisodeHash;
    NSInteger _transcriptSearchGeneration;
    UIVisualEffect* _transcriptSearchBarEffect; // saved glass effect for materialize/dematerialize
    BOOL _suppressChapterReload;
    BOOL _browsingChapterArtwork;
    NSTimer* _chapterArtworkReturnTimer;
}

+ (instancetype) viewController {
    return [[self alloc] initWithStyle:UITableViewStylePlain];
}

- (void) dealloc
{
    [_chapterArtworkReturnTimer invalidate];
    [self.transcriptTask cancel];
    for (NSURLSessionDataTask* task in self.transcriptPrefetchTasks.allValues) {
        [task cancel];
    }
    [self.transcriptPrefetchTasks removeAllObjects];
    [self.transcriptPrefetchCacheCheckTokens removeAllObjects];
    [self.transcriptFollowResumeTimer invalidate];
    [self.transcriptSyncTimer invalidate];
    [self _setObserving:NO];
}

- (void) _setObserving:(BOOL)observing
{
    AudioSession* audioSession = [AudioSession sharedAudioSession];
    PlaybackManager* pman = [PlaybackManager playbackManager];
    NSNotificationCenter* nc = [NSNotificationCenter defaultCenter];
    
    if (observing && !_observing)
    {
        __weak PlayerInfoViewController_v5* weakSelf = self;
        
        [pman addTaskObserver:self forKeyPath:@"playingEpisode.duration" task:^(id obj, NSDictionary *change) {
            PlaybackManager* pman = [PlaybackManager playbackManager];
            weakSelf.duration = pman.playingEpisode.duration;
        }];
        
        [pman addTaskObserver:self forKeyPath:@"chapters" task:^(id obj, NSDictionary *change) {
            PlaybackManager* pman = [PlaybackManager playbackManager];
            weakSelf.chapters = [weakSelf _displayChaptersForEpisode:pman.playingEpisode playbackManager:pman];
            weakSelf.duration = pman.duration;
        }];
        [pman addTaskObserver:self forKeyPath:@"generatedChapterTimelineUnverified" task:^(id obj, NSDictionary *change) {
            [weakSelf _updateAudioIdentityNotice];
        }];
        [pman addTaskObserver:self forKeyPath:@"generatedAudioVerificationCompleted" task:^(id obj, NSDictionary *change) {
            [weakSelf _updateAudioIdentityNotice];
        }];
        [pman addTaskObserver:self forKeyPath:@"transcriptAudioVerified" task:^(id obj, NSDictionary *change) {
            [weakSelf _refreshTranscriptState];
            [weakSelf _updateTranscriptSyncTimerState];
            [weakSelf _updateAudioIdentityNotice];
        }];

        [pman addTaskObserver:self forKeyPath:@"artworks" task:^(id obj, NSDictionary *change) {
            PlaybackManager* pman = [PlaybackManager playbackManager];
            if ([pman.artworks count] > 0) {
                PlayerInfoViewController_v5* controller = weakSelf;
                if (!controller) return;
                controller->chapterImagesArray = pman.artworks;
                if (controller->_browsingChapterArtwork) {
                    [controller.chapterImagesCollection reloadData];
                }
                [weakSelf _syncChapterImageCollectionToCurrentArtwork];
            }
        }];

        [pman addTaskObserver:self forKeyPath:@"currentArtwork" task:^(id obj, NSDictionary *change) {
            [weakSelf _syncChapterImageCollectionToCurrentArtwork];
        }];
        
        [pman addTaskObserver:self forKeyPath:@"time" task:^(id obj, NSDictionary *change) {
            [weakSelf _updateVisibleCells];
        }];
        
        [pman addTaskObserver:self forKeyPath:@"currentChapter" task:^(id obj, NSDictionary *change) {
            PlaybackManager* pman = [PlaybackManager playbackManager];
            weakSelf.currentChapterIndex = pman.currentChapter;
            [weakSelf _updateVisibleCells];
        }];

        [pman addTaskObserver:self forKeyPath:@"playingEpisode.consumed" task:^(id obj, NSDictionary *change) {
            (void)obj;
            (void)change;
            PlaybackManager* pman = [PlaybackManager playbackManager];
            CDEpisode* episode = pman.playingEpisode ?: [AudioSession sharedAudioSession].episode;
            if (episode.consumed) {
                [weakSelf _invalidateTranscriptMemoryCacheForEpisodeHash:episode.objectHash];
            }
        }];

        [audioSession addTaskObserver:self forKeyPath:@"playlist" task:^(id obj, NSDictionary *change) {
            (void)obj;
            (void)change;
            PlayerInfoViewController_v5* strongSelf = weakSelf;
            if (!strongSelf || !strongSelf.isViewLoaded || strongSelf.view.window == nil) {
                return;
            }
            if (strongSelf.swipeInteractionActive || strongSelf.configuredSwipeActionActive) {
                strongSelf.pendingPlaylistReloadAfterSwipe = YES;
                return;
            }
            [strongSelf layoutHeaderView];
            [strongSelf.tableView reloadData];
        }];
        
        [nc addObserver:self selector:@selector(databaseManagerDidAddBookmarkNotification:) name:DatabaseManagerDidAddBookmarkNotification object:nil];
        [nc addObserver:self selector:@selector(playbackManagerDidChangeEpisodeNotification:) name:PlaybackManagerDidChangeEpisodeNotification object:nil];
        [nc addObserver:self selector:@selector(audioSessionDidRestorePlaybackNotification:) name:AudioSessionDidRestorePlaybackNotification object:nil];
        [nc addObserver:self selector:@selector(cacheManagerWillDeleteCacheFilesNotification:) name:CacheManagerWillDeleteCacheFilesNotification object:nil];
        [nc addObserver:self selector:@selector(cacheManagerDidClearCacheNotification:) name:CacheManagerDidClearCacheNotification object:nil];
        [nc addObserver:self selector:@selector(_playbackDidUpdateForTranscriptFollow:) name:PlaybackManagerDidUpdateNotification object:nil];
        [nc addObserver:self selector:@selector(_transcriptDidChange:) name:@"ICTranscriptionDidChangeNotification" object:nil];
        [nc addObserver:self selector:@selector(_transcriptDidChange:) name:@"ICTranscriptArtifactsDidChangeNotification" object:nil];

        _observing = YES;
    }
    else if (!observing && _observing)
    {
        [pman removeTaskObserver:self forKeyPath:@"playingEpisode.duration"];
        [pman removeTaskObserver:self forKeyPath:@"chapters"];
        [pman removeTaskObserver:self forKeyPath:@"generatedChapterTimelineUnverified"];
        [pman removeTaskObserver:self forKeyPath:@"generatedAudioVerificationCompleted"];
        [pman removeTaskObserver:self forKeyPath:@"transcriptAudioVerified"];
        [pman removeTaskObserver:self forKeyPath:@"artworks"];
        [pman removeTaskObserver:self forKeyPath:@"currentArtwork"];
        [pman removeTaskObserver:self forKeyPath:@"time"];
        [pman removeTaskObserver:self forKeyPath:@"currentChapter"];
        [pman removeTaskObserver:self forKeyPath:@"playingEpisode.consumed"];
        [audioSession removeTaskObserver:self forKeyPath:@"playlist"];

        [nc removeObserver:self];

        _observing = NO;
    }
}

- (void) databaseManagerDidAddBookmarkNotification:(NSNotification*)notification
{
    (void)notification;
    [self reloadBookmarks];
    if (!self.isViewLoaded || self.view.window == nil) {
        return;
    }
    [self layoutHeaderView];
    [self.tableView reloadData];
}

- (void) playbackManagerDidChangeEpisodeNotification:(NSNotification*)notification
{
    (void)notification;
    [self _resumeFollowingChapterArtwork];
    PlaybackManager* pman = [PlaybackManager playbackManager];
    chapterImagesArray = pman.artworks ?: @[];
    [self reloadData];
    if (!self.isViewLoaded || self.view.window == nil) {
        return;
    }
    [self layoutHeaderView];
    [self.tableView reloadData];
}

- (void) audioSessionDidRestorePlaybackNotification:(NSNotification*)notification
{
    (void)notification;
    if (!self.isViewLoaded || self.view.window == nil) {
        return;
    }

    PlaybackManager* pman = [PlaybackManager playbackManager];
    CDEpisode* episode = pman.playingEpisode ?: [AudioSession sharedAudioSession].episode;
    NSString* currentEpisodeHash = episode.objectHash;
    BOOL episodeChanged = (currentEpisodeHash.length > 0 && ![currentEpisodeHash isEqualToString:self.transcriptDataEpisodeHash]);
    if (episodeChanged) {
        [self reloadData];
    } else if (self.transcriptAvailable) {
        [self _updateTranscriptCueForPlaybackTime:pman.time animated:NO];
    }
    [self layoutHeaderView];
    [self.tableView reloadData];
}

- (void)cacheManagerWillDeleteCacheFilesNotification:(NSNotification*)notification
{
    [self _invalidateTranscriptStateForCacheNotification:notification];
    ICCacheDeletionPreparation* deletionPreparation = notification.userInfo[@"cacheDeletionPreparation"];
    if (deletionPreparation) {
        [deletionPreparation beginPreparation];
        [CDEpisode performAfterPendingTranscriptCacheIO:^{
            [deletionPreparation finishPreparationWithError:nil];
        }];
    }
}

- (void)cacheManagerDidClearCacheNotification:(NSNotification*)notification
{
    [self _invalidateTranscriptStateForCacheNotification:notification];
}

- (void)_invalidateTranscriptStateForCacheNotification:(NSNotification*)notification
{
    NSArray<NSString*>* episodeHashes = [notification.userInfo[@"episodeHashes"] isKindOfClass:[NSArray class]] ? notification.userInfo[@"episodeHashes"] : @[];
    BOOL clearsAll = [notification.userInfo[@"all"] boolValue];
    if (clearsAll || (_transcriptTaskEpisodeHash.length > 0 && [episodeHashes containsObject:_transcriptTaskEpisodeHash])) {
        [self.transcriptTask cancel];
        self.transcriptTask = nil;
        _transcriptTaskEpisodeHash = nil;
        _transcriptLoadingURL = nil;
    }
    for (NSString* taskKey in [self.transcriptPrefetchTasks.allKeys copy]) {
        NSRange separator = [taskKey rangeOfString:@"|"];
        NSString* episodeHash = separator.location == NSNotFound ? taskKey : [taskKey substringToIndex:separator.location];
        if (clearsAll || [episodeHashes containsObject:episodeHash]) {
            [self.transcriptPrefetchTasks[taskKey] cancel];
            [self.transcriptPrefetchTasks removeObjectForKey:taskKey];
        }
    }
    for (NSString* taskKey in [self.transcriptPrefetchCacheCheckTokens.allKeys copy]) {
        NSRange separator = [taskKey rangeOfString:@"|"];
        NSString* episodeHash = separator.location == NSNotFound ? taskKey : [taskKey substringToIndex:separator.location];
        if (clearsAll || [episodeHashes containsObject:episodeHash]) {
            [self.transcriptPrefetchCacheCheckTokens removeObjectForKey:taskKey];
        }
    }
    if (clearsAll || (s_transcriptCachedEpisodeHash.length > 0 && [episodeHashes containsObject:s_transcriptCachedEpisodeHash])) {
        [self _invalidateTranscriptMemoryCacheForEpisodeHash:s_transcriptCachedEpisodeHash];
    }
}

- (void)_transcriptDidChange:(NSNotification*)notification
{
    NSString* hash = notification.userInfo[@"episodeHash"];
    if (!hash) return;

    // Invalidate the static cache unconditionally — the cache is instance-less and must
    // never outlive a deletion, otherwise the next time the player is opened it re-shows
    // a transcript that was removed while the player wasn't visible.
    [self _invalidateTranscriptMemoryCacheForEpisodeHash:hash];

    if (!self.isViewLoaded) return;

    CDEpisode* currentEpisode = [PlaybackManager playbackManager].playingEpisode;
    if (!currentEpisode || ![hash isEqualToString:currentEpisode.objectHash]) return;
    self.transcriptLoadGeneration += 1;
    self.transcriptLoadedEpisodeHash = nil;
    [self.transcriptTask cancel];
    self.transcriptTask = nil;
    _transcriptLoadingURL = nil;
    [self _cancelTranscriptPrefetchTasks];

    // Reload transcript sources even when the window isn't visible, so a later
    // presentation doesn't render stale cues that no longer have a backing file.
    self.transcriptSources = [self _normalizedTranscriptSourcesForEpisode:currentEpisode];
    if (self.transcriptSources.count == 0) {
        self.transcriptCues = @[];
        [self _clearTranscriptLines];
        [self _setTranscriptAvailableState:NO];
        [self _applyTranscriptVisibility];
    }
    [self _updateTranscriptPickerButton];

    NSDictionary *preferred = [self _preferredTranscriptDescriptorFromSources:self.transcriptSources];
    NSArray *candidates = [self _orderedTranscriptCandidatesFromSources:self.transcriptSources preferred:preferred];
    if (candidates.count > 0) [self _loadTranscriptCandidates:candidates index:0];
    [self _updateTranscriptSyncTimerState];
    [self _updateAudioIdentityNotice];

    // PlaybackManager owns the effective chapter source order and reloads its chapters
    // from this notification. Keep showing that timeline until its chapters KVO delivers
    // the newly loaded overlay.
    PlaybackManager* pman = [PlaybackManager playbackManager];
    self.chapters = [self _displayChaptersForEpisode:pman.playingEpisode playbackManager:pman];
    self.duration = pman.duration;
    [self.tableView reloadData];
}

- (void) viewDidLoad
{
    [super viewDidLoad];
    
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    
    self.bottomScrollInset = self.navigationController.toolbarHidden?0:44;
    
    self.tableView.separatorInset = UIEdgeInsetsZero;
    self.tableView.allowsSelectionDuringEditing = YES;
    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.tableView registerClass:[ChaptersTableViewCell class] forCellReuseIdentifier:kChapterCell];
    [self.tableView registerClass:[PlayerBookmarksTableViewCell class] forCellReuseIdentifier:kBookmarkCell];
    [self.tableView registerClass:[EpisodesTableViewCell class] forCellReuseIdentifier:kUpNextCell];
    [self.tableView registerClass:[PlayerInfoHeaderFooterView class] forHeaderFooterViewReuseIdentifier:kHeaderView];

    UILongPressGestureRecognizer *chapterPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleChapterLongPress:)];
    chapterPress.delegate = self;
    [self.tableView addGestureRecognizer:chapterPress];
    
    UIImage* placeholder = ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) ? [UIImage imageNamed:@"Podcast Placeholder 580"] : [UIImage imageNamed:@"Podcast Placeholder 320"];
    self.imageView = [[UIImageView alloc] initWithImage:(self.image) ? self.image : placeholder];
    self.chapterView = [[UIView alloc] init];
    self.chapterView.backgroundColor = [UIColor clearColor];
    
    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.sectionInset = UIEdgeInsetsMake(0, 0, 0, 0);
    layout.itemSize = CGSizeMake(MAX(self.view.bounds.size.width, 1), MAX(self.view.bounds.size.width, 1));
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    [layout setMinimumInteritemSpacing:0.0f];
    [layout setMinimumLineSpacing:0.0f];
    self.chapterImagesCollection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.chapterImagesCollection.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.chapterImagesCollection registerClass:[ChapterImageCell class] forCellWithReuseIdentifier: @"chapter_cell"];
    [self.chapterImagesCollection registerNib:[UINib nibWithNibName:@"ChapterImageCell" bundle:nil]  forCellWithReuseIdentifier:@"chapter_cell"];
    self.chapterImagesCollection.backgroundColor = [UIColor clearColor];
    self.chapterImagesCollection.showsHorizontalScrollIndicator = NO;
    self.chapterImagesCollection.showsVerticalScrollIndicator = NO;
    [self.chapterImagesCollection setPagingEnabled:YES];

    self.transcriptContainerView = [[UIView alloc] initWithFrame:CGRectZero];
    self.transcriptContainerView.backgroundColor = [UIColor clearColor];
    self.transcriptContainerView.hidden = YES;

    self.transcriptTextView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.transcriptTextView.editable = NO;
    self.transcriptTextView.selectable = NO;
    self.transcriptTextView.scrollEnabled = YES; // lazy text layout — only visible text is rendered
    self.transcriptTextView.backgroundColor = [UIColor clearColor];
    self.transcriptTextView.textContainerInset = UIEdgeInsetsMake(16, 16, 16, 16);
    self.transcriptTextView.textContainer.lineFragmentPadding = 0;
    self.transcriptTextView.alwaysBounceVertical = YES;
    self.transcriptTextView.showsVerticalScrollIndicator = YES;
    self.transcriptTextView.delegate = self;
    self.transcriptTextView.translatesAutoresizingMaskIntoConstraints = NO;
    UITapGestureRecognizer* transcriptTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_transcriptTextViewTapped:)];
    [self.transcriptTextView addGestureRecognizer:transcriptTap];
    [self.transcriptContainerView addSubview:self.transcriptTextView];

    [NSLayoutConstraint activateConstraints:@[
        [self.transcriptTextView.topAnchor constraintEqualToAnchor:self.transcriptContainerView.topAnchor],
        [self.transcriptTextView.leadingAnchor constraintEqualToAnchor:self.transcriptContainerView.leadingAnchor],
        [self.transcriptTextView.trailingAnchor constraintEqualToAnchor:self.transcriptContainerView.trailingAnchor],
        [self.transcriptTextView.bottomAnchor constraintEqualToAnchor:self.transcriptContainerView.bottomAnchor]
    ]];

    UIButton* pickerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    pickerButton.backgroundColor = [UIColor clearColor];
    pickerButton.layer.cornerRadius = 0;
    pickerButton.layer.masksToBounds = NO;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    pickerButton.contentEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 0);
#pragma clang diagnostic pop
    pickerButton.titleLabel.font = [UIFont systemFontOfSize:ICFontSize(12) weight:UIFontWeightSemibold];
    [pickerButton setTitleColor:ICMutedTextColor forState:UIControlStateNormal];
    UIImageSymbolConfiguration* chevronConfig = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold];
    UIImage* pickerChevronImage = [[UIImage systemImageNamed:@"chevron.down" withConfiguration:chevronConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [pickerButton setImage:pickerChevronImage forState:UIControlStateNormal];
    pickerButton.tintColor = ICMutedTextColor;
    pickerButton.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    pickerButton.imageEdgeInsets = UIEdgeInsetsMake(0, 6, 0, -6);
#pragma clang diagnostic pop
    pickerButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
    [pickerButton setTitle:@"Transcript".ls forState:UIControlStateNormal];
    [pickerButton addTarget:self action:@selector(showTranscriptPicker:) forControlEvents:UIControlEventTouchUpInside];
    pickerButton.hidden = YES;
    [self.transcriptContainerView addSubview:pickerButton];
    self.transcriptPickerButton = pickerButton;

    // — Transcript Search Button (glass on iOS 26) —
    WEAK_SELF;
    if (@available(iOS 26.0, *)) {
        UIButtonConfiguration* searchConfig = [UIButtonConfiguration glassButtonConfiguration];
        searchConfig.image = [UIImage systemImageNamed:@"magnifyingglass"];
        searchConfig.buttonSize = UIButtonConfigurationSizeSmall;
        UIButton* searchBtn = [UIButton buttonWithConfiguration:searchConfig
                                                  primaryAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
            STRONG_SELF;
            [self _openTranscriptSearch];
        }]];
        UIUserInterfaceStyle style = [ICAppearanceManager sharedManager].nightSettingMode
            ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        searchBtn.overrideUserInterfaceStyle = style;
        [self.transcriptContainerView addSubview:searchBtn];
        self.transcriptSearchButton = searchBtn;
    } else {
        UIButton* searchBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [searchBtn setImage:[UIImage systemImageNamed:@"magnifyingglass"] forState:UIControlStateNormal];
        searchBtn.tintColor = ICMutedTextColor;
        [searchBtn addTarget:self action:@selector(_openTranscriptSearch) forControlEvents:UIControlEventTouchUpInside];
        [self.transcriptContainerView addSubview:searchBtn];
        self.transcriptSearchButton = searchBtn;
    }
    self.transcriptSearchButton.hidden = YES;
    self.transcriptSearchButton.accessibilityLabel = @"Search Transcript".ls;

    // — Transcript Search Bar —
    // Glass search field pill + glass navigation buttons, all inside a UIGlassContainerEffect
    // so they automatically merge into one visual unit
    if (@available(iOS 26.0, *)) {
        UIGlassContainerEffect* containerEffect = [[UIGlassContainerEffect alloc] init];
        containerEffect.spacing = 4.0;
        _transcriptSearchBarEffect = containerEffect;
        UIVisualEffectView* searchBarContainer = [[UIVisualEffectView alloc] initWithEffect:nil];
        searchBarContainer.hidden = YES;
        [self.transcriptContainerView addSubview:searchBarContainer];
        self.transcriptSearchBarContainer = searchBarContainer;

        UIView* containerContent = searchBarContainer.contentView;

        // Text field inside its own glass pill
        UIGlassEffect* fieldGlass = [[UIGlassEffect alloc] init];
        UIVisualEffectView* fieldPill = [[UIVisualEffectView alloc] initWithEffect:fieldGlass];
        [containerContent addSubview:fieldPill];
        // Tag for layout lookup
        fieldPill.tag = 100;

        UITextField* searchField = [[UITextField alloc] initWithFrame:CGRectZero];
        searchField.placeholder = @"Search Transcript".ls;
        searchField.font = [UIFont systemFontOfSize:ICFontSize(14)];
        searchField.textColor = ICTextColor;
        searchField.tintColor = ICTintColor;
        searchField.returnKeyType = UIReturnKeyDone;
        searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
        searchField.autocorrectionType = UITextAutocorrectionTypeNo;
        searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        searchField.delegate = self;
        [searchField addTarget:self action:@selector(_transcriptSearchTextChanged:) forControlEvents:UIControlEventEditingChanged];
        [fieldPill.contentView addSubview:searchField];
        self.transcriptSearchField = searchField;

        // Count label inside the field pill
        UILabel* countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        countLabel.font = [UIFont monospacedDigitSystemFontOfSize:ICFontSize(12) weight:UIFontWeightRegular];
        countLabel.textColor = ICMutedTextColor;
        countLabel.textAlignment = NSTextAlignmentCenter;
        [fieldPill.contentView addSubview:countLabel];
        self.transcriptSearchCountLabel = countLabel;

        UIUserInterfaceStyle btnStyle = [ICAppearanceManager sharedManager].nightSettingMode
            ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;

        // Glass navigation buttons — siblings of the field pill, will merge via container
        UIButtonConfiguration* upConfig = [UIButtonConfiguration glassButtonConfiguration];
        upConfig.image = [UIImage systemImageNamed:@"chevron.up"];
        upConfig.buttonSize = UIButtonConfigurationSizeSmall;
        UIButton* upBtn = [UIButton buttonWithConfiguration:upConfig
                                              primaryAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
            STRONG_SELF;
            [self _transcriptSearchPrevious];
        }]];
        upBtn.enabled = NO;
        upBtn.overrideUserInterfaceStyle = btnStyle;
        [containerContent addSubview:upBtn];
        self.transcriptSearchUpButton = upBtn;

        UIButtonConfiguration* downConfig = [UIButtonConfiguration glassButtonConfiguration];
        downConfig.image = [UIImage systemImageNamed:@"chevron.down"];
        downConfig.buttonSize = UIButtonConfigurationSizeSmall;
        UIButton* downBtn = [UIButton buttonWithConfiguration:downConfig
                                               primaryAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
            STRONG_SELF;
            [self _transcriptSearchNext];
        }]];
        downBtn.enabled = NO;
        downBtn.overrideUserInterfaceStyle = btnStyle;
        [containerContent addSubview:downBtn];
        self.transcriptSearchDownButton = downBtn;

        UIButtonConfiguration* closeConfig = [UIButtonConfiguration glassButtonConfiguration];
        closeConfig.image = [UIImage systemImageNamed:@"xmark"];
        closeConfig.buttonSize = UIButtonConfigurationSizeSmall;
        UIButton* closeBtn = [UIButton buttonWithConfiguration:closeConfig
                                                 primaryAction:[UIAction actionWithHandler:^(__unused UIAction* action) {
            STRONG_SELF;
            [self _closeTranscriptSearch];
        }]];
        closeBtn.overrideUserInterfaceStyle = btnStyle;
        [containerContent addSubview:closeBtn];
        self.transcriptSearchCloseButton = closeBtn;

    } else {
        // iOS ≤25 fallback: blur bar with system buttons
        UIBlurEffect* blurEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
        _transcriptSearchBarEffect = blurEffect;
        UIVisualEffectView* searchBarContainer = [[UIVisualEffectView alloc] initWithEffect:nil];
        searchBarContainer.layer.cornerRadius = 12;
        searchBarContainer.layer.masksToBounds = YES;
        searchBarContainer.hidden = YES;
        [self.transcriptContainerView addSubview:searchBarContainer];
        self.transcriptSearchBarContainer = searchBarContainer;

        UIView* contentView = searchBarContainer.contentView;

        UITextField* searchField = [[UITextField alloc] initWithFrame:CGRectZero];
        searchField.placeholder = @"Search Transcript".ls;
        searchField.font = [UIFont systemFontOfSize:ICFontSize(14)];
        searchField.textColor = ICTextColor;
        searchField.tintColor = ICTintColor;
        searchField.returnKeyType = UIReturnKeyDone;
        searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
        searchField.autocorrectionType = UITextAutocorrectionTypeNo;
        searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        searchField.delegate = self;
        [searchField addTarget:self action:@selector(_transcriptSearchTextChanged:) forControlEvents:UIControlEventEditingChanged];
        [contentView addSubview:searchField];
        self.transcriptSearchField = searchField;

        UILabel* countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        countLabel.font = [UIFont monospacedDigitSystemFontOfSize:ICFontSize(12) weight:UIFontWeightRegular];
        countLabel.textColor = ICMutedTextColor;
        countLabel.textAlignment = NSTextAlignmentCenter;
        [contentView addSubview:countLabel];
        self.transcriptSearchCountLabel = countLabel;

        UIImageSymbolConfiguration* arrowConfig = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];

        UIButton* upBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [upBtn setImage:[[UIImage systemImageNamed:@"chevron.up" withConfiguration:arrowConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
        upBtn.tintColor = ICTintColor;
        upBtn.enabled = NO;
        [upBtn addTarget:self action:@selector(_transcriptSearchPrevious) forControlEvents:UIControlEventTouchUpInside];
        [contentView addSubview:upBtn];
        self.transcriptSearchUpButton = upBtn;

        UIButton* downBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [downBtn setImage:[[UIImage systemImageNamed:@"chevron.down" withConfiguration:arrowConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
        downBtn.tintColor = ICTintColor;
        downBtn.enabled = NO;
        [downBtn addTarget:self action:@selector(_transcriptSearchNext) forControlEvents:UIControlEventTouchUpInside];
        [contentView addSubview:downBtn];
        self.transcriptSearchDownButton = downBtn;

        UIButton* closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [closeBtn setImage:[[UIImage systemImageNamed:@"xmark" withConfiguration:arrowConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
        closeBtn.tintColor = ICMutedTextColor;
        [closeBtn addTarget:self action:@selector(_closeTranscriptSearch) forControlEvents:UIControlEventTouchUpInside];
        [contentView addSubview:closeBtn];
        self.transcriptSearchCloseButton = closeBtn;
    }

    self.transcriptSearchUpButton.accessibilityLabel = @"Previous Result".ls;
    self.transcriptSearchDownButton.accessibilityLabel = @"Next Result".ls;
    self.transcriptSearchCloseButton.accessibilityLabel = @"Close".ls;

    self.transcriptSearchMatchRanges = @[];
    self.transcriptSearchCurrentIndex = NSNotFound;
    self.transcriptSearchActive = NO;

    self.transcriptCueRanges = @[];
    self.transcriptCues = @[];
    self.transcriptSources = @[];
    self.transcriptPrefetchTasks = [NSMutableDictionary dictionary];
    self.transcriptPrefetchCacheCheckTokens = [NSMutableDictionary dictionary];
    self.activeTranscriptCueIndex = NSNotFound;
    _previousTranscriptCueIndex = NSNotFound;
    self.transcriptVisible = NO;

    // Chevron indicator below chapter image
    CGFloat chevronWidth = 22.0f;
    CGFloat chevronHeight = 8.0f;
    CGFloat strokeWidth = 2.0f;
    CGFloat padding = ceilf(strokeWidth / 2.0f);
    CGSize imageSize = CGSizeMake(chevronWidth + padding * 2, chevronHeight + padding * 2);
    UIGraphicsBeginImageContextWithOptions(imageSize, NO, 0);
    UIBezierPath* chevronPath = [UIBezierPath bezierPath];
    [chevronPath moveToPoint:CGPointMake(padding, padding)];
    [chevronPath addLineToPoint:CGPointMake(padding + chevronWidth / 2.0f, padding + chevronHeight)];
    [chevronPath addLineToPoint:CGPointMake(padding + chevronWidth, padding)];
    chevronPath.lineWidth = strokeWidth;
    chevronPath.lineCapStyle = kCGLineCapRound;
    chevronPath.lineJoinStyle = kCGLineJoinRound;
    [[UIColor whiteColor] setStroke];
    [chevronPath stroke];
    UIImage* chevronImage = [UIGraphicsGetImageFromCurrentImageContext() imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    UIGraphicsEndImageContext();

    chevronIndicatorView = [UIButton buttonWithType:UIButtonTypeCustom];
    [chevronIndicatorView setImage:chevronImage forState:UIControlStateNormal];
    chevronIndicatorView.tintColor = ICMutedTextColor;
    chevronIndicatorView.imageView.contentMode = UIViewContentModeCenter;
    chevronIndicatorView.accessibilityLabel = @"Chapters".ls;
    chevronIndicatorView.accessibilityIdentifier = @"player.chapterList";
    [chevronIndicatorView addTarget:self action:@selector(showChapterList:) forControlEvents:UIControlEventTouchUpInside];
    [self.chapterView addSubview:chevronIndicatorView];

    [self reloadData];

    [self _setObserving:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(orientationDidChange) name:UIDeviceOrientationDidChangeNotification object:nil];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    _chapterListTransitionActive = _chapterListAnchorActive &&
        (_scrollingToChapterList || ABS(self.tableView.contentOffset.y - _chapterListTargetY) < 0.5);
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];

    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [self layoutHeaderView];
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (self->_chapterListTransitionActive && self->_chapterListAnchorActive) {
            [self.tableView layoutIfNeeded];
            self->_chapterListTargetY = [self _listContentOriginY] - self.tableView.adjustedContentInset.top;
            [self.tableView setContentOffset:CGPointMake(0, self->_chapterListTargetY) animated:NO];
        }
        self->_chapterListTransitionActive = NO;
    }];
}

- (void)_setTranscriptAvailableState:(BOOL)available
{
    if (_transcriptAvailable == available) {
        return;
    }

    _transcriptAvailable = available;
    if (!available) {
        self.pendingTranscriptShowAfterScrollToTop = NO;
        self.transcriptVisible = NO;
        [self _applyTranscriptVisibility];
        [self _updateTranscriptSyncTimerState];
    }
    if (self.transcriptAvailabilityDidChange) {
        self.transcriptAvailabilityDidChange(available);
    }
}

- (void)_applyTranscriptVisibility
{
    self.transcriptContainerView.hidden = !self.transcriptVisible;
    self.chapterImagesCollection.hidden = self.transcriptVisible;
    chevronIndicatorView.hidden = ![self _hasContentBelowImage];
    [self _updateTranscriptSyncTimerState];
}

- (NSArray<NSDictionary*>*)_normalizedTranscriptSourcesForEpisode:(CDEpisode*)episode
{
    NSMutableArray* sources = [NSMutableArray array];
    NSArray* rawSources = [episode.transcripts isKindOfClass:[NSArray class]] ? episode.transcripts : @[];
    for (id item in rawSources) {
        if (![item isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        NSDictionary* source = (NSDictionary*)item;
        NSString* url = [source[@"url"] isKindOfClass:[NSString class]] ? source[@"url"] : nil;
        if (url.length == 0) {
            continue;
        }
        NSMutableDictionary* normalized = [NSMutableDictionary dictionaryWithObject:url forKey:@"url"];
        NSString* type = [source[@"type"] isKindOfClass:[NSString class]] ? [source[@"type"] lowercaseString] : nil;
        NSString* language = [source[@"language"] isKindOfClass:[NSString class]] ? [source[@"language"] lowercaseString] : nil;
        NSString* rel = [source[@"rel"] isKindOfClass:[NSString class]] ? [source[@"rel"] lowercaseString] : nil;
        NSString* title = [source[@"title"] isKindOfClass:[NSString class]] ? source[@"title"] : nil;
        NSString* fallbackURL = [source[@"fallbackURL"] isKindOfClass:[NSString class]] ? source[@"fallbackURL"] : nil;
        NSString* href = [source[@"href"] isKindOfClass:[NSString class]] ? source[@"href"] : nil;
        if (type.length > 0) normalized[@"type"] = type;
        if (language.length > 0) normalized[@"language"] = language;
        if (rel.length > 0) normalized[@"rel"] = rel;
        if (title.length > 0) normalized[@"title"] = title;
        if (fallbackURL.length > 0) normalized[@"fallbackURL"] = fallbackURL;
        if (href.length > 0) normalized[@"href"] = href;
        [sources addObject:normalized];
    }
    // Add locally generated SRT transcript if available
    NSString* episodeHash = episode.objectHash;
    if (episodeHash.length > 0 && [[TranscriptionEngine shared] hasSRTFor:episodeHash]) {
        NSURL* srtURL = [ICTranscriptionPaths srtURLFor:episodeHash];
        NSMutableDictionary* generatedSource = [NSMutableDictionary dictionary];
        generatedSource[@"url"] = [srtURL absoluteString];
        generatedSource[@"type"] = @"application/x-subrip";
        generatedSource[@"title"] = NSLocalizedString(@"Generiert", nil);
        generatedSource[@"isGenerated"] = @YES;
        [sources addObject:generatedSource];
    }

    [sources sortUsingComparator:^NSComparisonResult(NSDictionary* source1, NSDictionary* source2) {
        NSInteger rank1 = [self _transcriptUtilityRankForDescriptor:source1];
        NSInteger rank2 = [self _transcriptUtilityRankForDescriptor:source2];
        if (rank1 < rank2) return NSOrderedAscending;
        if (rank1 > rank2) return NSOrderedDescending;

        NSString* language1 = [source1[@"language"] isKindOfClass:[NSString class]] ? source1[@"language"] : @"";
        NSString* language2 = [source2[@"language"] isKindOfClass:[NSString class]] ? source2[@"language"] : @"";
        NSComparisonResult languageResult = [language1 localizedCaseInsensitiveCompare:language2];
        if (languageResult != NSOrderedSame) {
            return languageResult;
        }

        NSString* title1 = [source1[@"title"] isKindOfClass:[NSString class]] ? source1[@"title"] : @"";
        NSString* title2 = [source2[@"title"] isKindOfClass:[NSString class]] ? source2[@"title"] : @"";
        return [title1 localizedCaseInsensitiveCompare:title2];
    }];
    return sources;
}

- (NSInteger)_languageMatchScoreForPreferredLanguage:(NSString*)preferred candidate:(NSString*)candidate
{
    if (preferred.length == 0 || candidate.length == 0) {
        return 0;
    }

    NSString* preferredLower = [preferred lowercaseString];
    NSString* candidateLower = [candidate lowercaseString];
    if ([preferredLower isEqualToString:candidateLower]) {
        return 3;
    }

    NSArray* preferredParts = [preferredLower componentsSeparatedByString:@"-"];
    NSString* preferredBase = preferredParts.firstObject;
    NSArray* candidateParts = [candidateLower componentsSeparatedByString:@"-"];
    NSString* candidateBase = candidateParts.firstObject;
    if (preferredBase.length > 0 && [preferredBase isEqualToString:candidateBase]) {
        return 2;
    }

    if ([preferredLower hasPrefix:candidateLower] || [candidateLower hasPrefix:preferredLower]) {
        return 1;
    }
    return 0;
}

- (NSDictionary*)_preferredTranscriptDescriptorFromSources:(NSArray<NSDictionary*>*)sources
{
    if (sources.count == 0) {
        return nil;
    }

    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    CDFeed* feed = episode.feed;

    NSString* preferredURL = [feed stringForKey:kFeedPropertyPreferredTranscriptURL];
    if (preferredURL.length > 0) {
        for (NSDictionary* source in sources) {
            if ([source[@"url"] isEqualToString:preferredURL]) {
                return source;
            }
        }
    }

    NSString* preferredLanguage = [feed stringForKey:kFeedPropertyPreferredTranscriptLanguage];
    if (preferredLanguage.length > 0) {
        NSInteger bestScore = 0;
        NSDictionary* bestSource = nil;
        for (NSDictionary* source in sources) {
            NSInteger score = [self _languageMatchScoreForPreferredLanguage:preferredLanguage candidate:source[@"language"]];
            if (score > bestScore) {
                bestScore = score;
                bestSource = source;
            }
        }
        if (bestSource) {
            return bestSource;
        }
    }

    for (NSString* preferredDeviceLanguage in [NSLocale preferredLanguages]) {
        NSInteger bestScore = 0;
        NSDictionary* bestSource = nil;
        for (NSDictionary* source in sources) {
            NSInteger score = [self _languageMatchScoreForPreferredLanguage:preferredDeviceLanguage candidate:source[@"language"]];
            if (score > bestScore) {
                bestScore = score;
                bestSource = source;
            }
        }
        if (bestSource) {
            return bestSource;
        }
    }

    return sources.firstObject;
}

- (NSArray<NSDictionary*>*)_orderedTranscriptCandidatesFromSources:(NSArray<NSDictionary*>*)sources preferred:(NSDictionary*)preferred
{
    if (sources.count == 0) {
        return @[];
    }
    if (!preferred) {
        return sources;
    }

    NSMutableArray* ordered = [NSMutableArray arrayWithObject:preferred];
    for (NSDictionary* source in sources) {
        if (![source[@"url"] isEqualToString:preferred[@"url"]]) {
            [ordered addObject:source];
        }
    }
    return ordered;
}

- (NSString*)_transcriptFormatNameForDescriptor:(NSDictionary*)descriptor
{
    NSString* type = [descriptor[@"type"] lowercaseString];
    NSString* urlString = descriptor[@"url"];
    NSString* ext = [[NSURL URLWithString:urlString].pathExtension lowercaseString];
    NSString* token = (type.length > 0) ? type : ext;

    if (ICTranscriptTypeContains(token, @"vtt")) return @"VTT";
    if (ICTranscriptTypeContains(token, @"subrip") || [ext isEqualToString:@"srt"]) return @"SRT";
    if ([ext isEqualToString:@"lrc"]) return @"LRC";
    if (ICTranscriptTypeContains(token, @"ttml") || [ext isEqualToString:@"ttml"] || [ext isEqualToString:@"dfxp"] || ICTranscriptTypeContains(token, @"xml")) return @"TTML";
    if (ICTranscriptTypeContains(token, @"json") || [ext isEqualToString:@"json"]) return @"JSON";
    if (ICTranscriptTypeContains(token, @"plain") || [ext isEqualToString:@"txt"]) return @"TXT";
    return @"";
}

- (NSInteger)_transcriptUtilityRankForDescriptor:(NSDictionary*)descriptor
{
    NSString* format = [self _transcriptFormatNameForDescriptor:descriptor];
    if ([format isEqualToString:@"SRT"]) return 0;
    if ([format isEqualToString:@"VTT"]) return 1;
    if ([format isEqualToString:@"JSON"]) return 2;
    if ([format isEqualToString:@"TXT"]) return 3;
    return 4;
}

- (NSString*)_transcriptDisplayNameForDescriptor:(NSDictionary*)descriptor
{
    NSString* title = descriptor[@"title"];
    NSString* language = descriptor[@"language"];
    NSString* format = [self _transcriptFormatNameForDescriptor:descriptor];

    NSString* name = nil;
    if (title.length > 0) {
        name = title;
    } else if (language.length > 0) {
        NSString* localizedLanguage = [[NSLocale currentLocale] displayNameForKey:NSLocaleIdentifier value:language];
        name = localizedLanguage.length > 0 ? localizedLanguage : language.uppercaseString;
    } else {
        name = @"Transcript".ls;
    }

    if (format.length > 0) {
        return [NSString stringWithFormat:@"%@ (%@)", name, format];
    }
    return name;
}

- (void)_updateTranscriptPickerButton
{
    NSString* title = (self.selectedTranscriptDescriptor != nil) ? [self _transcriptDisplayNameForDescriptor:self.selectedTranscriptDescriptor] : @"Transcript".ls;
    [self.transcriptPickerButton setTitle:title forState:UIControlStateNormal];
    self.transcriptPickerButton.hidden = YES;
}

- (NSURL*)_transcriptCacheDirectoryURLCreate:(BOOL)create
{
    (void)create;
    return [ICTranscriptionPaths transcriptCacheDirectory];
}

- (NSURL*)_transcriptCacheFileURLForEpisodeHash:(NSString*)episodeHash resolvedURL:(NSString*)resolvedURL createDirectory:(BOOL)createDirectory
{
    if (episodeHash.length == 0 || resolvedURL.length == 0) {
        return nil;
    }

    NSURL* directoryURL = [self _transcriptCacheDirectoryURLCreate:createDirectory];
    if (!directoryURL) {
        return nil;
    }

    NSString* fileName = [NSString stringWithFormat:@"%@_%@.trcache", episodeHash, [resolvedURL MD5Hash]];
    return [directoryURL URLByAppendingPathComponent:fileName];
}

- (NSData*)_cachedTranscriptDataForEpisodeHash:(NSString*)episodeHash resolvedURL:(NSString*)resolvedURL
{
    NSURL *sourceURL = [NSURL URLWithString:resolvedURL];
    if (sourceURL.isFileURL && [sourceURL isEqual:[ICTranscriptionPaths srtURLFor:episodeHash]]) {
        return [NSData dataWithContentsOfURL:sourceURL];
    }
    NSURL* cacheFileURL = [self _transcriptCacheFileURLForEpisodeHash:episodeHash resolvedURL:resolvedURL createDirectory:NO];
    if (!cacheFileURL) {
        return nil;
    }
    NSData* data = [NSData dataWithContentsOfURL:cacheFileURL];
    BOOL fileExists = [[NSFileManager defaultManager] fileExistsAtPath:cacheFileURL.path];
    [[ICDiagnosticLogger shared] logFileEvent:@"file-read"
                                      message:(data.length > 0 ? @"Transcript-Cache geladen" : (fileExists ? @"Transcript-Cache ist leer" : @"Transcript-Cache fehlt"))
                                         path:cacheFileURL.path
                                     metadata:@{
                                         @"episodeHash": episodeHash ?: @"",
                                         @"resolvedURL": resolvedURL ?: @"",
                                         @"dataBytes": @(data.length),
                                     }];
    return data;
}

- (void)_readCachedTranscriptDataForEpisodeHash:(NSString*)episodeHash
                                    resolvedURL:(NSString*)resolvedURL
                                     completion:(void (^)(NSData* data))completion
{
    __weak typeof(self) weakSelf = self;
    [CDEpisode performTranscriptCacheIO:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        NSData* data = [strongSelf _cachedTranscriptDataForEpisodeHash:episodeHash resolvedURL:resolvedURL];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(data);
        });
    }];
}

- (void)_checkCachedTranscriptDataForEpisodeHash:(NSString*)episodeHash
                                     resolvedURL:(NSString*)resolvedURL
                                      completion:(void (^)(BOOL cachedDataExists))completion
{
    __weak typeof(self) weakSelf = self;
    [CDEpisode performTranscriptCacheIO:^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        NSURL* cacheFileURL = [strongSelf _transcriptCacheFileURLForEpisodeHash:episodeHash resolvedURL:resolvedURL createDirectory:NO];
        NSNumber* fileSize = [[[NSFileManager defaultManager] attributesOfItemAtPath:cacheFileURL.path error:nil] objectForKey:NSFileSize];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(fileSize.unsignedLongLongValue > 0);
        });
    }];
}

- (void)_storeTranscriptData:(NSData*)data forEpisodeHash:(NSString*)episodeHash resolvedURL:(NSString*)resolvedURL
{
    if (data.length == 0 || episodeHash.length == 0 || resolvedURL.length == 0) {
        return;
    }

    NSURL* cacheFileURL = [self _transcriptCacheFileURLForEpisodeHash:episodeHash resolvedURL:resolvedURL createDirectory:YES];
    if (!cacheFileURL) {
        return;
    }

    BOOL success = [data writeToURL:cacheFileURL atomically:YES];
    [[ICDiagnosticLogger shared] logFileEvent:@"file-write"
                                      message:(success ? @"Transcript-Cache gespeichert" : @"Transcript-Cache konnte nicht gespeichert werden")
                                         path:cacheFileURL.path
                                     metadata:@{
                                         @"episodeHash": episodeHash,
                                         @"resolvedURL": resolvedURL,
                                         @"dataBytes": @(data.length),
                                     }];
}

- (void)_removeTranscriptCacheForEpisodeHash:(NSString*)episodeHash resolvedURL:(NSString*)resolvedURL
{
    NSURL* cacheFileURL = [self _transcriptCacheFileURLForEpisodeHash:episodeHash resolvedURL:resolvedURL createDirectory:NO];
    if (!cacheFileURL) {
        return;
    }
    BOOL fileExists = [[NSFileManager defaultManager] fileExistsAtPath:cacheFileURL.path];
    NSError* error = nil;
    BOOL removed = fileExists ? [[NSFileManager defaultManager] removeItemAtURL:cacheFileURL error:&error] : NO;
    [[ICDiagnosticLogger shared] logFileEvent:@"file-delete"
                                      message:(removed ? @"Transcript-Cache entfernt" : (fileExists ? @"Transcript-Cache konnte nicht entfernt werden" : @"Transcript-Cache fehlte beim Entfernen"))
                                         path:cacheFileURL.path
                                     metadata:@{
                                         @"episodeHash": episodeHash ?: @"",
                                         @"resolvedURL": resolvedURL ?: @"",
                                         @"error": error.localizedDescription ?: @"",
                                     }];
}

- (void)_invalidateTranscriptMemoryCacheForEpisodeHash:(NSString*)episodeHash
{
    if (episodeHash.length == 0) {
        return;
    }

    // Clear static in-memory cache if it matches
    if ([episodeHash isEqualToString:s_transcriptCachedEpisodeHash]) {
        s_transcriptCachedEpisodeHash = nil;
        s_transcriptCachedCues = nil;
        s_transcriptCachedDescriptor = nil;
        s_transcriptCachedSources = nil;
        s_transcriptCachedAttrString = nil;
        s_transcriptCachedRanges = nil;
    }
}

- (void)_clearTranscriptCacheIfNeededForEpisode:(CDEpisode*)episode
{
    if (episode.consumed) {
        [self _invalidateTranscriptMemoryCacheForEpisodeHash:episode.objectHash];
        [CDEpisode scheduleTranscriptCacheRemovalForEpisodeHash:episode.objectHash];
    }
}

- (NSString*)_transcriptPrefetchTaskKeyForEpisodeHash:(NSString*)episodeHash resolvedURL:(NSString*)resolvedURL
{
    if (episodeHash.length == 0 || resolvedURL.length == 0) {
        return nil;
    }
    return [NSString stringWithFormat:@"%@|%@", episodeHash, resolvedURL];
}

- (void)_cancelTranscriptPrefetchTasks
{
    for (NSURLSessionDataTask* task in self.transcriptPrefetchTasks.allValues) {
        [task cancel];
    }
    [self.transcriptPrefetchTasks removeAllObjects];
    [self.transcriptPrefetchCacheCheckTokens removeAllObjects];
}

- (void)_prefetchTranscriptDescriptor:(NSDictionary*)descriptor
                              episode:(CDEpisode*)episode
                             attempts:(NSArray<NSString*>*)attempts
                             urlIndex:(NSInteger)urlIndex
{
    if ([descriptor[@"isGenerated"] boolValue] && ![self _generatedTranscriptMayLoadForEpisodeHash:episode.objectHash]) return;
    if (!episode || episode.consumed) {
        return;
    }
    if (urlIndex >= (NSInteger)attempts.count) {
        NSUInteger descriptorIndex = [self.transcriptSources indexOfObjectIdenticalTo:descriptor];
        if (descriptorIndex != NSNotFound) {
            [self _prefetchTranscriptSourcesForEpisode:episode startingAtIndex:descriptorIndex + 1];
        }
        return;
    }

    NSString* episodeHash = episode.objectHash;
    NSString* urlString = attempts[urlIndex];
    if (episodeHash.length == 0 || urlString.length == 0) {
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        return;
    }
    if ([_transcriptLoadingURL isEqualToString:urlString]) {
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        return;
    }
    NSString* selectedResolvedURL = [self.selectedTranscriptDescriptor[@"resolvedURL"] isKindOfClass:[NSString class]] ? self.selectedTranscriptDescriptor[@"resolvedURL"] : nil;
    if ([selectedResolvedURL isEqualToString:urlString]) {
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        return;
    }

    NSString* taskKey = [self _transcriptPrefetchTaskKeyForEpisodeHash:episodeHash resolvedURL:urlString];
    if (taskKey.length == 0) {
        return;
    }
    if (self.transcriptPrefetchTasks[taskKey] != nil ||
        self.transcriptPrefetchCacheCheckTokens[taskKey] != nil) {
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        return;
    }

    NSObject* cacheCheckToken = [[NSObject alloc] init];
    self.transcriptPrefetchCacheCheckTokens[taskKey] = cacheCheckToken;
    __weak typeof(self) weakSelf = self;
    [self _checkCachedTranscriptDataForEpisodeHash:episodeHash resolvedURL:urlString completion:^(BOOL cachedDataExists) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.transcriptPrefetchCacheCheckTokens[taskKey] != cacheCheckToken) {
            return;
        }
        [self.transcriptPrefetchCacheCheckTokens removeObjectForKey:taskKey];
        if (episode.consumed || ![episode.objectHash isEqualToString:episodeHash]) {
            return;
        }
        if (cachedDataExists ||
            [self->_transcriptLoadingURL isEqualToString:urlString] ||
            [self.selectedTranscriptDescriptor[@"resolvedURL"] isEqualToString:urlString]) {
            [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
            return;
        }
        [self _startTranscriptPrefetchDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex];
    }];
}

- (void)_startTranscriptPrefetchDescriptor:(NSDictionary*)descriptor
                                    episode:(CDEpisode*)episode
                                   attempts:(NSArray<NSString*>*)attempts
                                   urlIndex:(NSInteger)urlIndex
{
    if ([descriptor[@"isGenerated"] boolValue] && ![self _generatedTranscriptMayLoadForEpisodeHash:episode.objectHash]) return;
    if (!episode || episode.consumed || urlIndex >= (NSInteger)attempts.count) {
        return;
    }
    NSString* episodeHash = episode.objectHash;
    NSString* urlString = attempts[urlIndex];
    NSString* taskKey = [self _transcriptPrefetchTaskKeyForEpisodeHash:episodeHash resolvedURL:urlString];
    if (taskKey.length == 0 || self.transcriptPrefetchTasks[taskKey] != nil) {
        return;
    }

    NSURL* url = [NSURL URLWithInsecureString:urlString];
    if (!url) {
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        return;
    }

    NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30.0];
    [request setValue:@"text/vtt,application/x-subrip,text/plain,application/json,application/ttml+xml,text/xml;q=0.9,*/*;q=0.8" forHTTPHeaderField:@"Accept"];

    NSString* username = episode.feed.username;
    NSString* password = episode.feed.password;
    if (username.length > 0 && password.length > 0) {
        NSString* credentials = [NSString stringWithFormat:@"%@:%@", username, password];
        NSData* credentialsData = [credentials dataUsingEncoding:NSUTF8StringEncoding];
        NSString* authHeader = [NSString stringWithFormat:@"Basic %@", [credentialsData base64EncodedStringWithOptions:0]];
        [request setValue:authHeader forHTTPHeaderField:@"Authorization"];
    }

    __weak typeof(self) weakSelf = self;
    __block NSURLSessionDataTask* task = nil;
    task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            return;
        }

        NSHTTPURLResponse* httpResponse = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse*)response : nil;
        NSInteger statusCode = httpResponse.statusCode;
        BOOL statusIsSuccess = (httpResponse == nil || (statusCode >= 200 && statusCode < 300));

        NSMutableDictionary* descriptorForParsing = [descriptor mutableCopy];
        descriptorForParsing[@"resolvedURL"] = urlString;
        NSArray<NSDictionary*>* cues = @[];
        if (!error && statusIsSuccess && data.length > 0) {
            cues = [self _parseTranscriptData:data descriptor:descriptorForParsing response:response];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.transcriptPrefetchTasks[taskKey] != task) return;
            [self.transcriptPrefetchTasks removeObjectForKey:taskKey];

            if (cues.count > 0) {
                if (episode.consumed) {
                    return;
                }
                __weak typeof(self) storeWeakSelf = self;
                [CDEpisode performTranscriptCacheIO:^{
                    __strong typeof(storeWeakSelf) storeSelf = storeWeakSelf;
                    if (!storeSelf) return;
                    [storeSelf _storeTranscriptData:data forEpisodeHash:episodeHash resolvedURL:urlString];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [storeSelf _prefetchTranscriptSourcesForEpisode:episode];
                    });
                }];
                return;
            }

            [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:urlIndex + 1];
        });
    }];

    self.transcriptPrefetchTasks[taskKey] = task;
    [task resume];
}

- (void)_prefetchTranscriptSourcesForEpisode:(CDEpisode*)episode
{
    [self _prefetchTranscriptSourcesForEpisode:episode startingAtIndex:0];
}

- (void)_prefetchTranscriptSourcesForEpisode:(CDEpisode*)episode startingAtIndex:(NSUInteger)startIndex
{
    if (!episode || episode.consumed || self.transcriptSources.count == 0) {
        return;
    }
    if (self.transcriptPrefetchTasks.count > 0 || self.transcriptPrefetchCacheCheckTokens.count > 0) {
        return;
    }

    for (NSUInteger descriptorIndex = startIndex; descriptorIndex < self.transcriptSources.count; descriptorIndex++) {
        NSDictionary* descriptor = self.transcriptSources[descriptorIndex];
        NSArray<NSString*>* attempts = [self _transcriptURLAttemptsForDescriptor:descriptor episode:episode];
        if (attempts.count == 0) {
            continue;
        }
        [self _prefetchTranscriptDescriptor:descriptor episode:episode attempts:attempts urlIndex:0];
        return;
    }
}

- (void)_applyLoadedTranscriptCues:(NSArray<NSDictionary*>*)cues descriptor:(NSDictionary*)descriptor resolvedURL:(NSString*)resolvedURL
{
    if (cues.count == 0 || resolvedURL.length == 0) {
        return;
    }

    CDEpisode* loadedEpisode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    if (![self _transcriptDescriptorIsCurrent:descriptor episodeHash:loadedEpisode.objectHash]) return;
    self.transcriptLoadedEpisodeHash = loadedEpisode.objectHash;

    NSMutableDictionary* resolvedDescriptor = [descriptor mutableCopy];
    resolvedDescriptor[@"resolvedURL"] = resolvedURL;
    self.selectedTranscriptDescriptor = resolvedDescriptor;
    self.transcriptCues = cues;
    [self _updateAudioIdentityNotice];

    // Save to static in-memory cache for instant restore on player reopen
    s_transcriptCachedEpisodeHash = loadedEpisode.objectHash;
    s_transcriptCachedCues = cues;
    s_transcriptCachedDescriptor = [resolvedDescriptor copy];
    s_transcriptCachedSources = [self.transcriptSources copy];

    [self _rebuildTranscriptLines];
    [self _updateTranscriptPickerButton];

    // Restore transcript visibility if user had it visible before (BEFORE availability callback)
    BOOL shouldRestoreVisible = [USER_DEFAULTS boolForKey:@"TranscriptVisiblePreference"];
    if (shouldRestoreVisible && !self.transcriptVisible) {
        self.transcriptVisible = YES;
    }

    // Fire availability callback AFTER visibility is restored so controls pick up correct state
    [self _setTranscriptAvailableState:YES];

    PlaybackManager* pman = [PlaybackManager playbackManager];
    [self _updateTranscriptCueForPlaybackTime:pman.time animated:NO];
    [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
    [self _applyTranscriptVisibility];
    [self _updateTranscriptSyncTimerState];

    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    [self _prefetchTranscriptSourcesForEpisode:episode];
}

- (void)_updateTranscriptSyncTimerState
{
    BOOL shouldRun = (self.isViewLoaded && self.view.window != nil && self.transcriptVisible && self.transcriptCues.count > 0 && [self _transcriptTimingVerified]);
    if (![self _transcriptTimingVerified] && self.activeTranscriptCueIndex != NSNotFound) {
        self.activeTranscriptCueIndex = NSNotFound;
        [self _updateTranscriptLabelAppearance];
    }
    if (shouldRun && !self.transcriptSyncTimer) {
        self.transcriptSyncTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                                     target:self
                                                                   selector:@selector(_transcriptSyncTimerFired:)
                                                                   userInfo:nil
                                                                    repeats:YES];
    } else if (!shouldRun && self.transcriptSyncTimer) {
        [self.transcriptSyncTimer invalidate];
        self.transcriptSyncTimer = nil;
    }
}

- (void)_transcriptSyncTimerFired:(NSTimer*)timer
{
    if (timer != self.transcriptSyncTimer || self.transcriptCues.count == 0) {
        return;
    }

    PlaybackManager* pman = [PlaybackManager playbackManager];
    NSTimeInterval currentTime = pman.time;
    NSInteger cueIndex = [self _activeTranscriptCueIndexForPlaybackTime:currentTime];
    if (cueIndex == NSNotFound) {
        return;
    }

    BOOL cueChanged = (cueIndex != self.activeTranscriptCueIndex);
    if (cueChanged) {
        // Detect seek: cue jumped by more than 1 position
        BOOL seekDetected = (self.activeTranscriptCueIndex != NSNotFound &&
                             labs(cueIndex - self.activeTranscriptCueIndex) > 1);

        self.activeTranscriptCueIndex = cueIndex;
        [self _updateTranscriptLabelAppearance];

        // Seek overrides manual scroll suspension
        if (seekDetected && self.transcriptAutoFollowSuspended) {
            self.transcriptAutoFollowSuspended = NO;
            [self.transcriptFollowResumeTimer invalidate];
            self.transcriptFollowResumeTimer = nil;
        }

    }

    if (self.transcriptVisible && !self.transcriptAutoFollowSuspended && !self.transcriptSearchActive && cueChanged) {
        [self _focusTranscriptCueAtIndex:cueIndex animated:YES];
    }
}

- (void)_clearTranscriptLines
{
    self.transcriptTextView.attributedText = nil;
    self.transcriptCueRanges = @[];
    self.activeTranscriptCueIndex = NSNotFound;
    self.transcriptSearchMatchRanges = @[];
    self.transcriptAppliedSearchHighlightRanges = @[];
    self.transcriptSearchCurrentIndex = NSNotFound;
    self.transcriptSearchButton.hidden = YES;
}

- (void)_updateTranscriptLabelAppearance
{
    NSTextStorage* textStorage = self.transcriptTextView.textStorage;
    if (!textStorage || self.transcriptCueRanges.count == 0) return;

    NSInteger highlightStyle = [USER_DEFAULTS integerForKey:kDefaultTranscriptHighlightStyle];
    BOOL useBold = (highlightStyle == ICTranscriptHighlightBold);

    UIColor* normalColor = ICMutedTextColor;
    UIFont* normalFont = [UIFont systemFontOfSize:ICFontSize(17) weight:UIFontWeightRegular];
    UIColor* activeColor = self.view.tintColor ?: ICTintColor;
    UIFont* activeFont = useBold
        ? [UIFont systemFontOfSize:ICFontSize(17) weight:UIFontWeightSemibold]
        : normalFont;
    UIColor* activeBgColor = useBold
        ? [UIColor clearColor]
        : [activeColor colorWithAlphaComponent:0.15];

    [textStorage beginEditing];

    // Un-highlight previous active cue (tracked via _previousTranscriptCueIndex)
    if (_previousTranscriptCueIndex != NSNotFound &&
        _previousTranscriptCueIndex >= 0 &&
        _previousTranscriptCueIndex < (NSInteger)self.transcriptCueRanges.count) {
        NSRange oldRange = [self.transcriptCueRanges[_previousTranscriptCueIndex] rangeValue];
        [textStorage addAttribute:NSForegroundColorAttributeName value:normalColor range:oldRange];
        [textStorage addAttribute:NSFontAttributeName value:normalFont range:oldRange];
        [textStorage addAttribute:NSBackgroundColorAttributeName value:[UIColor clearColor] range:oldRange];
    }

    // Highlight new active cue
    if (self.activeTranscriptCueIndex != NSNotFound &&
        self.activeTranscriptCueIndex >= 0 &&
        self.activeTranscriptCueIndex < (NSInteger)self.transcriptCueRanges.count) {
        NSRange newRange = [self.transcriptCueRanges[self.activeTranscriptCueIndex] rangeValue];
        [textStorage addAttribute:NSForegroundColorAttributeName value:activeColor range:newRange];
        [textStorage addAttribute:NSFontAttributeName value:activeFont range:newRange];
        [textStorage addAttribute:NSBackgroundColorAttributeName value:activeBgColor range:newRange];
    }

    [textStorage endEditing];
    _previousTranscriptCueIndex = self.activeTranscriptCueIndex;

    // Re-apply search highlights on top of cue highlighting
    if (self.transcriptSearchActive && self.transcriptSearchMatchRanges.count > 0) {
        [self _applyTranscriptSearchHighlights];
    }
}

- (void)_rebuildTranscriptLines
{
    [self _clearTranscriptLines];
    _previousTranscriptCueIndex = NSNotFound;
    if (self.transcriptCues.count == 0) {
        return;
    }

    NSDictionary* normalAttrs = @{
        NSForegroundColorAttributeName: ICMutedTextColor,
        NSFontAttributeName: [UIFont systemFontOfSize:ICFontSize(17) weight:UIFontWeightRegular]
    };
    NSAttributedString* separator = [[NSAttributedString alloc] initWithString:@"\n\n" attributes:normalAttrs];

    NSMutableAttributedString* attrString = [[NSMutableAttributedString alloc] init];
    NSMutableArray<NSValue*>* ranges = [NSMutableArray arrayWithCapacity:self.transcriptCues.count];

    for (NSInteger i = 0; i < (NSInteger)self.transcriptCues.count; i++) {
        NSString* text = self.transcriptCues[i][@"text"] ?: @"";
        NSUInteger rangeStart = attrString.length;
        [attrString appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:normalAttrs]];
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(rangeStart, text.length)]];
        if (i < (NSInteger)self.transcriptCues.count - 1) {
            [attrString appendAttributedString:separator];
        }
    }

    self.transcriptTextView.attributedText = attrString;
    self.transcriptCueRanges = ranges;

    // Cache the built attributed string + ranges for instant restore
    s_transcriptCachedAttrString = [attrString copy];
    s_transcriptCachedRanges = [ranges copy];

    // Re-run search if active
    self.transcriptSearchButton.hidden = (self.transcriptCueRanges.count == 0 || self.transcriptSearchActive);
    if (self.transcriptSearchActive && _transcriptSearchTerm.length > 0) {
        [self _performTranscriptSearch:_transcriptSearchTerm];
    }
}

- (NSInteger)_activeTranscriptCueIndexForPlaybackTime:(NSTimeInterval)time
{
    if (self.transcriptCues.count == 0) {
        return NSNotFound;
    }

    NSInteger low = 0;
    NSInteger high = (NSInteger)self.transcriptCues.count - 1;
    NSInteger bestIndex = NSNotFound;
    while (low <= high) {
        NSInteger mid = low + ((high - low) / 2);
        NSDictionary* cue = self.transcriptCues[mid];
        double start = [cue[@"start"] doubleValue];
        double end = [cue[@"end"] doubleValue];
        if (time >= start && time < end) {
            return mid;
        }
        if (time < start) {
            high = mid - 1;
        } else {
            bestIndex = mid;
            low = mid + 1;
        }
    }
    return (bestIndex == NSNotFound) ? 0 : bestIndex;
}

- (void)_focusTranscriptCueAtIndex:(NSInteger)index animated:(BOOL)animated
{
    if (index == NSNotFound || index < 0 || index >= (NSInteger)self.transcriptCueRanges.count) {
        return;
    }

    NSRange cueRange = [self.transcriptCueRanges[index] rangeValue];
    NSLayoutManager* layoutManager = self.transcriptTextView.layoutManager;
    NSTextContainer* textContainer = self.transcriptTextView.textContainer;

    [layoutManager ensureLayoutForCharacterRange:cueRange];
    NSRange glyphRange = [layoutManager glyphRangeForCharacterRange:cueRange actualCharacterRange:NULL];
    CGRect glyphRect = [layoutManager boundingRectForGlyphRange:glyphRange inTextContainer:textContainer];

    // Adjust for text container inset
    glyphRect.origin.y += self.transcriptTextView.textContainerInset.top;

    CGFloat viewHeight = CGRectGetHeight(self.transcriptTextView.bounds);
    CGFloat targetOffsetY = CGRectGetMidY(glyphRect) - viewHeight * 0.5f;
    CGFloat minOffsetY = -self.transcriptTextView.contentInset.top;
    CGFloat maxOffsetY = self.transcriptTextView.contentSize.height - viewHeight + self.transcriptTextView.contentInset.bottom;
    if (maxOffsetY < minOffsetY) {
        maxOffsetY = minOffsetY;
    }
    targetOffsetY = MAX(minOffsetY, MIN(targetOffsetY, maxOffsetY));

    [self.transcriptTextView setContentOffset:CGPointMake(0, targetOffsetY) animated:animated];
}

- (void)_resumeTranscriptAutoFollow
{
    self.transcriptAutoFollowSuspended = NO;
    [self.transcriptFollowResumeTimer invalidate];
    self.transcriptFollowResumeTimer = nil;
    if (self.transcriptVisible) {
        [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:YES];
    }
}

#pragma mark — Transcript Search

- (void)_layoutTranscriptSearchBarInternalWithWidth:(CGFloat)totalW
{
    // Layout: [glass pill: textfield + count] [▲] [▼] [X]
    // All children sit inside the UIGlassContainerEffect's contentView.
    // Glass buttons are self-sizing, position them from the right edge.
    CGFloat barH = 44;
    CGFloat btnSize = 36; // glass buttons are self-sizing but we position them
    CGFloat gap = 4;
    CGFloat rightX = totalW;

    // X button — rightmost
    rightX -= btnSize;
    self.transcriptSearchCloseButton.frame = CGRectMake(rightX, (barH - btnSize) / 2, btnSize, btnSize);

    // Down button
    rightX -= (btnSize + gap);
    self.transcriptSearchDownButton.frame = CGRectMake(rightX, (barH - btnSize) / 2, btnSize, btnSize);

    // Up button
    rightX -= (btnSize + gap);
    self.transcriptSearchUpButton.frame = CGRectMake(rightX, (barH - btnSize) / 2, btnSize, btnSize);

    // Glass field pill — takes remaining width
    CGFloat pillX = 0;
    CGFloat pillW = rightX - gap;
    UIView* fieldPill = [self.transcriptSearchBarContainer.contentView viewWithTag:100];
    if (fieldPill) {
        fieldPill.frame = CGRectMake(pillX, 0, pillW, barH);
        // TextField + count inside the pill
        CGFloat countW = 44;
        self.transcriptSearchCountLabel.frame = CGRectMake(pillW - countW - 8, (barH - 36) / 2, countW, 36);
        CGFloat fieldX = 12;
        CGFloat fieldW = pillW - countW - fieldX - 12;
        self.transcriptSearchField.frame = CGRectMake(fieldX, (barH - 32) / 2, MAX(fieldW, 40), 32);
    } else {
        // iOS ≤25 fallback — all elements in flat container
        CGFloat countW = 44;
        CGFloat countX = rightX - gap - countW;
        self.transcriptSearchCountLabel.frame = CGRectMake(countX, (barH - 36) / 2, countW, 36);
        CGFloat fieldX = 12;
        CGFloat fieldW = countX - fieldX - 4;
        self.transcriptSearchField.frame = CGRectMake(fieldX, (barH - 32) / 2, MAX(fieldW, 40), 32);
    }
}

- (CGRect)_transcriptSearchBarFullFrame
{
    CGRect containerBounds = self.transcriptContainerView.bounds;
    CGFloat barW = CGRectGetWidth(containerBounds) - 32;
    return CGRectMake(16, 8, barW, 44);
}

- (void)_openTranscriptSearch
{
    if (self.transcriptSearchActive) return;
    self.transcriptSearchActive = YES;
    self.transcriptSearchMatchRanges = @[];
    self.transcriptSearchCurrentIndex = NSNotFound;
    _transcriptSearchTerm = nil;

    // Suspend auto-follow
    self.transcriptAutoFollowSuspended = YES;
    [self.transcriptFollowResumeTimer invalidate];
    self.transcriptFollowResumeTimer = nil;

    self.transcriptSearchButton.hidden = YES;
    self.transcriptSearchBarContainer.frame = [self _transcriptSearchBarFullFrame];
    [self _layoutTranscriptSearchBarInternalWithWidth:CGRectGetWidth(self.transcriptSearchBarContainer.frame)];
    self.transcriptSearchBarContainer.hidden = NO;
    self.transcriptSearchBarContainer.effect = _transcriptSearchBarEffect;

    [self.transcriptSearchField becomeFirstResponder];
    [self _updateTranscriptSearchUI];
}

- (void)_closeTranscriptSearch
{
    if (!self.transcriptSearchActive) return;
    self.transcriptSearchActive = NO;
    [self.transcriptSearchField resignFirstResponder];
    self.transcriptSearchField.text = @"";
    _transcriptSearchTerm = nil;
    _transcriptSearchGeneration++;

    // Clear highlights
    [self _clearTranscriptSearchHighlights];
    self.transcriptSearchMatchRanges = @[];
    self.transcriptSearchCurrentIndex = NSNotFound;

    self.transcriptSearchBarContainer.effect = nil;
    self.transcriptSearchBarContainer.hidden = YES;
    self.transcriptSearchButton.hidden = (self.transcriptCueRanges.count == 0);

    // Resume auto-follow and scroll to current playback position
    [self _resumeTranscriptAutoFollow];
}

- (void)_transcriptSearchTextChanged:(UITextField*)textField
{
    NSString* term = textField.text;
    _transcriptSearchTerm = term;
    [self _performTranscriptSearch:term];
}

- (void)_performTranscriptSearch:(NSString*)term
{
    NSInteger generation = ++_transcriptSearchGeneration;

    // Clear previous highlights
    [self _clearTranscriptSearchHighlights];

    if (term.length < 3) {
        self.transcriptSearchMatchRanges = @[];
        self.transcriptSearchCurrentIndex = NSNotFound;
        [self _updateTranscriptSearchUI];
        return;
    }

    NSString* fullText = self.transcriptTextView.textStorage.string;
    if (fullText.length == 0) {
        self.transcriptSearchMatchRanges = @[];
        self.transcriptSearchCurrentIndex = NSNotFound;
        [self _updateTranscriptSearchUI];
        return;
    }

    NSString* searchTerm = [term copy];
    NSString* transcriptText = [fullText copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray<NSValue*>* matches = [NSMutableArray array];
        NSRange searchRange = NSMakeRange(0, transcriptText.length);
        while (searchRange.location < transcriptText.length) {
            NSRange found = [transcriptText rangeOfString:searchTerm options:NSCaseInsensitiveSearch range:searchRange];
            if (found.location == NSNotFound) break;
            [matches addObject:[NSValue valueWithRange:found]];
            searchRange.location = found.location + found.length;
            searchRange.length = transcriptText.length - searchRange.location;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_transcriptSearchGeneration || ![self->_transcriptSearchTerm isEqualToString:searchTerm]) {
                return;
            }

            self.transcriptSearchMatchRanges = matches;

            if (matches.count > 0) {
                self.transcriptSearchCurrentIndex = 0;
                [self _applyTranscriptSearchHighlights];
                [self _scrollToTranscriptSearchMatch:0 animated:YES];
            } else {
                self.transcriptSearchCurrentIndex = NSNotFound;
            }

            [self _updateTranscriptSearchUI];
        });
    });
}

- (void)_applyTranscriptSearchHighlights
{
    NSTextStorage* textStorage = self.transcriptTextView.textStorage;
    if (!textStorage || self.transcriptSearchMatchRanges.count == 0) return;

    UIColor* matchBg = [ICTintColor colorWithAlphaComponent:0.25];
    UIColor* currentMatchBg = [ICTintColor colorWithAlphaComponent:0.5];

    [textStorage beginEditing];
    for (NSInteger i = 0; i < (NSInteger)self.transcriptSearchMatchRanges.count; i++) {
        NSRange range = [self.transcriptSearchMatchRanges[i] rangeValue];
        UIColor* bg = (i == self.transcriptSearchCurrentIndex) ? currentMatchBg : matchBg;
        [textStorage addAttribute:NSBackgroundColorAttributeName value:bg range:range];
    }
    [textStorage endEditing];
    self.transcriptAppliedSearchHighlightRanges = self.transcriptSearchMatchRanges;
}

- (void)_clearTranscriptSearchHighlights
{
    NSTextStorage* textStorage = self.transcriptTextView.textStorage;
    if (!textStorage || textStorage.length == 0) return;

    NSArray<NSValue*>* highlightedRanges = self.transcriptAppliedSearchHighlightRanges ?: @[];
    [textStorage beginEditing];
    for (NSValue* rangeValue in highlightedRanges) {
        NSRange range = [rangeValue rangeValue];
        if (NSMaxRange(range) <= textStorage.length) {
            [textStorage removeAttribute:NSBackgroundColorAttributeName range:range];
        }
    }
    [textStorage endEditing];
    self.transcriptAppliedSearchHighlightRanges = @[];

    // Re-apply active cue highlight since we cleared its background too
    [self _updateTranscriptLabelAppearance];
}

- (void)_scrollToTranscriptSearchMatch:(NSInteger)index animated:(BOOL)animated
{
    if (index < 0 || index >= (NSInteger)self.transcriptSearchMatchRanges.count) return;

    NSRange matchRange = [self.transcriptSearchMatchRanges[index] rangeValue];
    NSLayoutManager* layoutManager = self.transcriptTextView.layoutManager;
    NSTextContainer* textContainer = self.transcriptTextView.textContainer;

    [layoutManager ensureLayoutForCharacterRange:matchRange];
    NSRange glyphRange = [layoutManager glyphRangeForCharacterRange:matchRange actualCharacterRange:NULL];
    CGRect glyphRect = [layoutManager boundingRectForGlyphRange:glyphRange inTextContainer:textContainer];
    glyphRect.origin.y += self.transcriptTextView.textContainerInset.top;

    CGFloat viewHeight = CGRectGetHeight(self.transcriptTextView.bounds);
    CGFloat targetOffsetY = CGRectGetMidY(glyphRect) - viewHeight * 0.5f;
    CGFloat minOffsetY = -self.transcriptTextView.contentInset.top;
    CGFloat maxOffsetY = self.transcriptTextView.contentSize.height - viewHeight + self.transcriptTextView.contentInset.bottom;
    if (maxOffsetY < minOffsetY) maxOffsetY = minOffsetY;
    targetOffsetY = MAX(minOffsetY, MIN(targetOffsetY, maxOffsetY));

    [self.transcriptTextView setContentOffset:CGPointMake(0, targetOffsetY) animated:animated];
}

- (void)_transcriptSearchNext
{
    if (self.transcriptSearchMatchRanges.count == 0) return;
    NSInteger newIndex = self.transcriptSearchCurrentIndex + 1;
    if (newIndex >= (NSInteger)self.transcriptSearchMatchRanges.count) return;
    self.transcriptSearchCurrentIndex = newIndex;
    [self _applyTranscriptSearchHighlights];
    [self _scrollToTranscriptSearchMatch:newIndex animated:YES];
    [self _updateTranscriptSearchUI];
}

- (void)_transcriptSearchPrevious
{
    if (self.transcriptSearchMatchRanges.count == 0) return;
    NSInteger newIndex = self.transcriptSearchCurrentIndex - 1;
    if (newIndex < 0) return;
    self.transcriptSearchCurrentIndex = newIndex;
    [self _applyTranscriptSearchHighlights];
    [self _scrollToTranscriptSearchMatch:newIndex animated:YES];
    [self _updateTranscriptSearchUI];
}

- (void)_updateTranscriptSearchUI
{
    NSInteger count = (NSInteger)self.transcriptSearchMatchRanges.count;
    if (count == 0) {
        self.transcriptSearchCountLabel.text = (_transcriptSearchTerm.length >= 3) ? @"0" : @"";
        self.transcriptSearchUpButton.enabled = NO;
        self.transcriptSearchDownButton.enabled = NO;
    } else {
        self.transcriptSearchCountLabel.text = [NSString stringWithFormat:@"%ld/%ld",
            (long)(self.transcriptSearchCurrentIndex + 1), (long)count];
        self.transcriptSearchUpButton.enabled = (self.transcriptSearchCurrentIndex > 0);
        self.transcriptSearchDownButton.enabled = (self.transcriptSearchCurrentIndex < count - 1);
    }
}

- (BOOL)textFieldShouldReturn:(UITextField*)textField
{
    if (textField == self.transcriptSearchField) {
        [textField resignFirstResponder];
        return YES;
    }
    return YES;
}

- (void)_transcriptTextViewTapped:(UITapGestureRecognizer*)gesture
{
    if (![self _transcriptTimingVerified]) return;
    if (gesture.state != UIGestureRecognizerStateEnded || self.transcriptCueRanges.count == 0) {
        return;
    }

    CGPoint point = [gesture locationInView:self.transcriptTextView];
    point.x -= self.transcriptTextView.textContainerInset.left;
    point.y -= self.transcriptTextView.textContainerInset.top;

    NSLayoutManager* layoutManager = self.transcriptTextView.layoutManager;
    NSTextContainer* textContainer = self.transcriptTextView.textContainer;
    NSUInteger charIndex = [layoutManager characterIndexForPoint:point
                                                inTextContainer:textContainer
                       fractionOfDistanceBetweenInsertionPoints:NULL];
    if (charIndex == NSNotFound) {
        return;
    }

    // Find which cue contains this character index
    for (NSInteger i = 0; i < (NSInteger)self.transcriptCueRanges.count; i++) {
        NSRange cueRange = [self.transcriptCueRanges[i] rangeValue];
        if (charIndex >= cueRange.location && charIndex < NSMaxRange(cueRange)) {
            NSDictionary* cue = self.transcriptCues[i];
            NSTimeInterval startTime = [cue[@"start"] doubleValue];

            PlaybackManager* pman = [PlaybackManager playbackManager];
            [pman seekToTime:startTime];
            if (!pman.isPodcastPlaying) {
                [pman play];
            }

            // Reset auto-follow and update immediately
            self.transcriptAutoFollowSuspended = NO;
            [self.transcriptFollowResumeTimer invalidate];
            self.transcriptFollowResumeTimer = nil;
            self.activeTranscriptCueIndex = i;
            [self _updateTranscriptLabelAppearance];
            [self _focusTranscriptCueAtIndex:i animated:YES];
            return;
        }
    }
}

- (void)_playbackDidUpdateForTranscriptFollow:(NSNotification*)notification
{
    (void)notification;
    PlaybackManager* pman = [PlaybackManager playbackManager];
    BOOL isPlaying = pman.isPodcastPlaying;
    if (self.transcriptWasPaused && isPlaying && self.transcriptAutoFollowSuspended && self.transcriptVisible) {
        [self _resumeTranscriptAutoFollow];
    }
    self.transcriptWasPaused = !isPlaying;
}

- (void)_scheduleTranscriptAutoFollowResume
{
    [self.transcriptFollowResumeTimer invalidate];
    self.transcriptFollowResumeTimer = [NSTimer scheduledTimerWithTimeInterval:6.0
                                                                         target:self
                                                                       selector:@selector(_resumeTranscriptAutoFollow)
                                                                       userInfo:nil
                                                                        repeats:NO];
}

- (void)_updateTranscriptCueForPlaybackTime:(NSTimeInterval)time animated:(BOOL)animated
{
    if (![self _transcriptTimingVerified]) return;
    if (self.transcriptCues.count == 0) {
        return;
    }

    NSInteger cueIndex = [self _activeTranscriptCueIndexForPlaybackTime:time];
    if (cueIndex == NSNotFound) {
        return;
    }

    BOOL cueChanged = (cueIndex != self.activeTranscriptCueIndex);
    if (cueChanged) {
        self.activeTranscriptCueIndex = cueIndex;
        [self _updateTranscriptLabelAppearance];
    }

    if (self.transcriptVisible && !self.transcriptAutoFollowSuspended && !self.transcriptSearchActive && cueChanged) {
        [self _focusTranscriptCueAtIndex:cueIndex animated:animated];
    }
}

- (NSArray<NSDictionary*>*)_parseTranscriptData:(NSData*)data descriptor:(NSDictionary*)descriptor response:(NSURLResponse*)response
{
    NSString* descriptorType = [descriptor[@"type"] lowercaseString];
    NSString* mimeType = [[response MIMEType] lowercaseString];
    NSString* extensionURLString = [descriptor[@"resolvedURL"] isKindOfClass:[NSString class]] ? descriptor[@"resolvedURL"] : descriptor[@"url"];
    NSString* urlExtension = [[NSURL URLWithString:extensionURLString].pathExtension lowercaseString];

    BOOL maybeJSON = ICTranscriptTypeContains(descriptorType, @"json") || ICTranscriptTypeContains(mimeType, @"json") || [urlExtension isEqualToString:@"json"];
    if (maybeJSON) {
        NSArray* jsonCues = ICTranscriptParseJSON(data);
        if (jsonCues.count > 0) {
            return jsonCues;
        }
    }

    NSString* text = ICTranscriptDecodedString(data);
    if (text.length == 0) {
        return @[];
    }

    BOOL maybeTTML = ICTranscriptTypeContains(descriptorType, @"ttml") || ICTranscriptTypeContains(mimeType, @"ttml") || [urlExtension isEqualToString:@"ttml"] || [urlExtension isEqualToString:@"dfxp"] || ICTranscriptTypeContains(descriptorType, @"xml");
    if (maybeTTML || [text rangeOfString:@"<tt" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        NSArray* ttmlCues = ICTranscriptParseTTML(text);
        if (ttmlCues.count > 0) {
            return ttmlCues;
        }
    }

    BOOL maybeLRC = [urlExtension isEqualToString:@"lrc"];
    if (maybeLRC) {
        NSArray* lrcCues = ICTranscriptParseLRC(text);
        if (lrcCues.count > 0) {
            return lrcCues;
        }
    }

    NSArray* timedTextCues = ICTranscriptParseArrowTimedText(text);
    if (timedTextCues.count > 0) {
        return timedTextCues;
    }

    NSArray* lrcCues = ICTranscriptParseLRC(text);
    if (lrcCues.count > 0) {
        return lrcCues;
    }

    NSArray* jsonCues = ICTranscriptParseJSON(data);
    if (jsonCues.count > 0) {
        return jsonCues;
    }

    BOOL maybePlain = ICTranscriptTypeContains(descriptorType, @"plain") ||
                      ICTranscriptTypeContains(mimeType, @"plain") ||
                      [urlExtension isEqualToString:@"txt"];
    NSArray* plainTextCues = ICTranscriptParsePlainText(text);
    if (maybePlain && plainTextCues.count > 0) {
        return plainTextCues;
    }

    if (plainTextCues.count > 0) {
        return plainTextCues;
    }

    return @[];
}

- (void)_appendTranscriptURLAttemptForRawValue:(NSString*)rawValue
                                       episode:(CDEpisode*)episode
                                      attempts:(NSMutableOrderedSet<NSString*>*)attempts
{
    if (rawValue.length == 0 || attempts == nil) {
        return;
    }

    NSString* trimmed = [rawValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return;
    }

    if ([trimmed hasPrefix:@"//"]) {
        NSMutableOrderedSet<NSString*>* schemes = [NSMutableOrderedSet orderedSet];
        NSString* sourceScheme = episode.feed.sourceURL.scheme;
        NSString* linkScheme = episode.feed.linkURL.scheme;
        if (sourceScheme.length > 0) {
            [schemes addObject:sourceScheme];
        }
        if (linkScheme.length > 0) {
            [schemes addObject:linkScheme];
        }
        if (schemes.count == 0) {
            [schemes addObject:@"https"];
        }
        if (![schemes containsObject:@"https"]) {
            [schemes addObject:@"https"];
        }
        if (![schemes containsObject:@"http"]) {
            [schemes addObject:@"http"];
        }

        for (NSString* scheme in schemes) {
            NSString* candidate = [NSString stringWithFormat:@"%@:%@", scheme, trimmed];
            [attempts addObject:candidate];
        }
        return;
    }

    NSURL* directURL = [NSURL URLWithInsecureString:trimmed];
    if (directURL.scheme.length > 0) {
        NSString* absolute = directURL.absoluteString ?: trimmed;
        if (absolute.length > 0) {
            [attempts addObject:absolute];
        }
        return;
    }

    BOOL addedResolvedURL = NO;
    NSURL* sourceURL = episode.feed.sourceURL;
    if (sourceURL) {
        NSURL* resolved = [NSURL URLWithInsecureString:trimmed relativeToURL:sourceURL];
        if (resolved.absoluteString.length > 0) {
            [attempts addObject:resolved.absoluteString];
            addedResolvedURL = YES;
        }
    }

    NSURL* linkURL = episode.feed.linkURL;
    if (linkURL) {
        NSURL* resolved = [NSURL URLWithInsecureString:trimmed relativeToURL:linkURL];
        if (resolved.absoluteString.length > 0) {
            [attempts addObject:resolved.absoluteString];
            addedResolvedURL = YES;
        }
    }

    if (!addedResolvedURL) {
        [attempts addObject:trimmed];
    }
}

- (NSArray<NSString*>*)_transcriptURLAttemptsForDescriptor:(NSDictionary*)descriptor episode:(CDEpisode*)episode
{
    NSMutableOrderedSet<NSString*>* attempts = [NSMutableOrderedSet orderedSet];

    NSString* primaryURL = [descriptor[@"url"] isKindOfClass:[NSString class]] ? descriptor[@"url"] : nil;
    NSString* fallbackURL = [descriptor[@"fallbackURL"] isKindOfClass:[NSString class]] ? descriptor[@"fallbackURL"] : nil;
    NSString* href = [descriptor[@"href"] isKindOfClass:[NSString class]] ? descriptor[@"href"] : nil;

    [self _appendTranscriptURLAttemptForRawValue:primaryURL episode:episode attempts:attempts];
    [self _appendTranscriptURLAttemptForRawValue:fallbackURL episode:episode attempts:attempts];
    [self _appendTranscriptURLAttemptForRawValue:href episode:episode attempts:attempts];

    return attempts.array;
}

- (void)_loadTranscriptDescriptor:(NSDictionary*)descriptor
                        candidates:(NSArray<NSDictionary*>*)candidates
                    candidateIndex:(NSInteger)candidateIndex
                          attempts:(NSArray<NSString*>*)attempts
                          urlIndex:(NSInteger)urlIndex
{
    NSUInteger loadGeneration = ++self.transcriptLoadGeneration;
    if (urlIndex >= (NSInteger)attempts.count) {
        [self _loadTranscriptCandidates:candidates index:candidateIndex + 1];
        return;
    }

    NSString* urlString = attempts[urlIndex];
    NSURL* url = [NSURL URLWithInsecureString:urlString];
    if (!url) {
        [[ICDiagnosticLogger shared] logEvent:@"transcript-load"
                                      message:@"Transcript-URL ungültig"
                                     metadata:@{
                                         @"urlString": urlString ?: @"",
                                         @"candidateIndex": @(candidateIndex),
                                         @"urlIndex": @(urlIndex),
                                     }];
        [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex + 1];
        return;
    }

    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    NSString* episodeHash = episode.objectHash;
    if ([descriptor[@"isGenerated"] boolValue] && ![self _generatedTranscriptMayLoadForEpisodeHash:episodeHash]) return;
    _transcriptTaskEpisodeHash = episodeHash;
    [[ICDiagnosticLogger shared] logEvent:@"transcript-load"
                                  message:@"Transcript-Ladeversuch gestartet"
                                 metadata:@{
                                     @"episodeHash": episodeHash ?: @"",
                                     @"resolvedURL": urlString ?: @"",
                                     @"candidateIndex": @(candidateIndex),
                                     @"urlIndex": @(urlIndex),
                                     @"attemptCount": @(attempts.count),
                                 }];

    _transcriptLoadingURL = urlString;
    NSMutableDictionary* descriptorForParsing = [descriptor mutableCopy];
    descriptorForParsing[@"resolvedURL"] = urlString;
    if (episodeHash.length > 0) {
        descriptorForParsing[@"episodeHash"] = episodeHash;
    }
    NSString *transcriptSnapshot = [[TranscriptionEngine shared] transcriptSnapshotIdentifierFor:episodeHash];
    if ([descriptor[@"isGenerated"] boolValue] && transcriptSnapshot) {
        descriptorForParsing[@"transcriptSnapshot"] = transcriptSnapshot;
    }
    __weak typeof(self) weakSelf = self;
    [self _readCachedTranscriptDataForEpisodeHash:episodeHash resolvedURL:urlString completion:^(NSData* cachedData) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || loadGeneration != self.transcriptLoadGeneration || ![self->_transcriptLoadingURL isEqualToString:urlString]) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            NSArray<NSDictionary*>* cachedCues = nil;
            if (cachedData.length > 0) {
                cachedCues = [strongSelf _parseTranscriptData:cachedData descriptor:descriptorForParsing response:nil];
                [[ICDiagnosticLogger shared] logEvent:@"transcript-parse"
                                              message:(cachedCues.count > 0 ? @"Transcript-Cache erfolgreich geparst" : @"Transcript-Cache konnte nicht geparst werden")
                                             metadata:@{
                                                 @"episodeHash": episodeHash ?: @"",
                                                 @"resolvedURL": urlString ?: @"",
                                                 @"cueCount": @(cachedCues.count),
                                                 @"dataBytes": @(cachedData.length),
                                             }];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || loadGeneration != self.transcriptLoadGeneration || ![self->_transcriptLoadingURL isEqualToString:urlString]) return;

                if (cachedCues.count > 0) {
                    [self _applyLoadedTranscriptCues:cachedCues descriptor:descriptorForParsing resolvedURL:urlString];
                    return;
                }

                if (cachedData.length > 0) {
                    __weak typeof(self) deleteWeakSelf = self;
                    [CDEpisode performTranscriptCacheIO:^{
                        [deleteWeakSelf _removeTranscriptCacheForEpisodeHash:episodeHash resolvedURL:urlString];
                    }];
                }

                [self _loadTranscriptDescriptorFromNetwork:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex episodeHash:episodeHash];
            });
        });
    }];
}

- (void)_loadTranscriptDescriptorFromNetwork:(NSDictionary*)descriptor
                                   candidates:(NSArray<NSDictionary*>*)candidates
                               candidateIndex:(NSInteger)candidateIndex
                                     attempts:(NSArray<NSString*>*)attempts
                                     urlIndex:(NSInteger)urlIndex
                                  episodeHash:(NSString*)episodeHash
{
    if ([descriptor[@"isGenerated"] boolValue] && ![self _generatedTranscriptMayLoadForEpisodeHash:episodeHash]) return;
    NSUInteger loadGeneration = self.transcriptLoadGeneration;
    NSString* urlString = attempts[urlIndex];
    NSURL* url = [NSURL URLWithInsecureString:urlString];
    if (!url) {
        [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex + 1];
        return;
    }

    [self.transcriptTask cancel];
    _transcriptLoadingURL = urlString;

    NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30.0];
    [request setValue:@"text/vtt,application/x-subrip,text/plain,application/json,application/ttml+xml,text/xml;q=0.9,*/*;q=0.8" forHTTPHeaderField:@"Accept"];
    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    CDFeed* feed = episode.feed;
    if (feed.username.length > 0 && feed.password.length > 0) {
        NSString* credentials = [NSString stringWithFormat:@"%@:%@", feed.username, feed.password];
        NSData* credentialsData = [credentials dataUsingEncoding:NSUTF8StringEncoding];
        NSString* authHeader = [NSString stringWithFormat:@"Basic %@", [credentialsData base64EncodedStringWithOptions:0]];
        [request setValue:authHeader forHTTPHeaderField:@"Authorization"];
    }

    __weak typeof(self) weakSelf = self;
    [[ICDiagnosticLogger shared] logEvent:@"transcript-load"
                                  message:@"Transcript-HTTP-Request gestartet"
                                 metadata:@{
                                     @"episodeHash": episodeHash ?: @"",
                                     @"resolvedURL": urlString ?: @"",
                                 }];
    __block NSURLSessionDataTask* task = nil;
    task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        // Completion handler runs on background thread — do parsing here, not on main thread
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }

        NSHTTPURLResponse* httpResponse = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse*)response : nil;
        NSInteger statusCode = httpResponse.statusCode;
        BOOL statusFailed = (httpResponse && (statusCode < 200 || statusCode >= 300));
        BOOL hasError = (error != nil || data.length == 0);
        [[ICDiagnosticLogger shared] logEvent:@"transcript-load"
                                      message:@"Transcript-HTTP-Antwort erhalten"
                                     metadata:@{
                                         @"episodeHash": episodeHash ?: @"",
                                         @"resolvedURL": urlString ?: @"",
                                         @"statusCode": @(statusCode),
                                         @"dataBytes": @(data.length),
                                         @"error": error.localizedDescription ?: @"",
                                     }];

        // Parse on background thread
        NSArray<NSDictionary*>* cues = nil;
        if (!statusFailed && !hasError && data.length > 0) {
            NSMutableDictionary* descriptorForParsing = [descriptor mutableCopy];
            descriptorForParsing[@"resolvedURL"] = urlString;
            if (episodeHash.length > 0) {
                descriptorForParsing[@"episodeHash"] = episodeHash;
            }
            cues = [strongSelf _parseTranscriptData:data descriptor:descriptorForParsing response:response];
            [[ICDiagnosticLogger shared] logEvent:@"transcript-parse"
                                          message:(cues.count > 0 ? @"Transcript-HTTP-Antwort erfolgreich geparst" : @"Transcript-HTTP-Antwort konnte nicht geparst werden")
                                         metadata:@{
                                             @"episodeHash": episodeHash ?: @"",
                                             @"resolvedURL": urlString ?: @"",
                                             @"cueCount": @(cues.count),
                                             @"dataBytes": @(data.length),
                                         }];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (loadGeneration != self.transcriptLoadGeneration) return;
            if (self.transcriptTask != task) return;
            if (![self->_transcriptLoadingURL isEqualToString:urlString]) return;

            if (statusFailed) {
                [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex + 1];
                return;
            }

            if (hasError) {
                [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex + 1];
                return;
            }

            if (cues.count == 0) {
                [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:candidateIndex attempts:attempts urlIndex:urlIndex + 1];
                return;
            }

            CDEpisode* currentEpisode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
            if (!currentEpisode.consumed && [currentEpisode.objectHash isEqualToString:episodeHash]) {
                __weak typeof(self) storeWeakSelf = self;
                [CDEpisode performTranscriptCacheIO:^{
                    [storeWeakSelf _storeTranscriptData:data forEpisodeHash:episodeHash resolvedURL:urlString];
                }];
            }
            [self _applyLoadedTranscriptCues:cues descriptor:descriptor resolvedURL:urlString];
        });
    }];
    self.transcriptTask = task;
    [task resume];
}

- (void)_loadTranscriptCandidates:(NSArray<NSDictionary*>*)candidates index:(NSInteger)index
{
    if (index >= (NSInteger)candidates.count) {
        self.transcriptCues = @[];
        [self _clearTranscriptLines];
        [self _setTranscriptAvailableState:NO];
        [self _updateTranscriptPickerButton];
        [self _applyTranscriptVisibility];
        [self _updateTranscriptSyncTimerState];
        return;
    }

    NSDictionary* descriptor = candidates[index];
    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    NSArray<NSString*>* attempts = [self _transcriptURLAttemptsForDescriptor:descriptor episode:episode];
    if (attempts.count == 0) {
        [self _loadTranscriptCandidates:candidates index:index + 1];
        return;
    }
    [self _loadTranscriptDescriptor:descriptor candidates:candidates candidateIndex:index attempts:attempts urlIndex:0];
}

- (void)_refreshTranscriptState
{
    if (self.transcriptSearchActive) {
        [self _closeTranscriptSearch];
    }

    CDEpisode* currentEpisode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;

    // 1) Same VC instance already has cues for this episode
    if (self.transcriptCues.count > 0 &&
        self.transcriptLoadedEpisodeHash.length > 0 &&
        [currentEpisode.objectHash isEqualToString:self.transcriptLoadedEpisodeHash] &&
        [self _transcriptDescriptorIsCurrent:self.selectedTranscriptDescriptor episodeHash:currentEpisode.objectHash]) {
        [self _updateTranscriptSyncTimerState];
        return;
    }

    // 2) Static in-memory cache has cues for this episode — set state flags only, defer all UITextView work
    if (s_transcriptCachedCues.count > 0 &&
        s_transcriptCachedEpisodeHash.length > 0 &&
        [currentEpisode.objectHash isEqualToString:s_transcriptCachedEpisodeHash] &&
        [self _transcriptDescriptorIsCurrent:s_transcriptCachedDescriptor episodeHash:currentEpisode.objectHash]) {

        // Restore everything synchronously — with scrollEnabled=YES, attributedText is instant (lazy layout)
        self.transcriptLoadedEpisodeHash = s_transcriptCachedEpisodeHash;
        self.transcriptSources = s_transcriptCachedSources ?: @[];
        self.selectedTranscriptDescriptor = s_transcriptCachedDescriptor;
        self.transcriptCues = s_transcriptCachedCues;
        _previousTranscriptCueIndex = NSNotFound;

        if (s_transcriptCachedAttrString && s_transcriptCachedRanges.count > 0) {
            self.transcriptTextView.attributedText = s_transcriptCachedAttrString;
            self.transcriptCueRanges = s_transcriptCachedRanges;
        } else {
            [self _rebuildTranscriptLines];
        }
        [self _updateTranscriptPickerButton];

        BOOL shouldRestoreVisible = [USER_DEFAULTS boolForKey:@"TranscriptVisiblePreference"];
        if (shouldRestoreVisible) {
            self.transcriptVisible = YES;
        }
        [self _setTranscriptAvailableState:YES];

        PlaybackManager* pman = [PlaybackManager playbackManager];
        [self _updateTranscriptCueForPlaybackTime:pman.time animated:NO];
        [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
        [self _applyTranscriptVisibility];
        [self _updateTranscriptSyncTimerState];
        return;
    }

    // 3) Full reset + async load
    self.transcriptLoadGeneration += 1;
    [self.transcriptTask cancel];
    [self _cancelTranscriptPrefetchTasks];
    _transcriptTaskEpisodeHash = nil;
    _transcriptLoadingURL = nil;
    [self.transcriptFollowResumeTimer invalidate];
    self.transcriptFollowResumeTimer = nil;
    [self.transcriptSyncTimer invalidate];
    self.transcriptSyncTimer = nil;
    self.transcriptAutoFollowSuspended = NO;
    self.pendingTranscriptShowAfterScrollToTop = NO;
    self.transcriptVisible = NO;
    self.transcriptLoadedEpisodeHash = nil;

    CDEpisode* episode = currentEpisode;
    [self _clearTranscriptCacheIfNeededForEpisode:episode];
    self.transcriptSources = [self _normalizedTranscriptSourcesForEpisode:episode];
    self.selectedTranscriptDescriptor = nil;
    self.transcriptCues = @[];
    [self _clearTranscriptLines];
    [self _setTranscriptAvailableState:NO];
    [self _updateTranscriptPickerButton];
    [self _applyTranscriptVisibility];
    [self _updateTranscriptSyncTimerState];

    NSDictionary* preferred = [self _preferredTranscriptDescriptorFromSources:self.transcriptSources];
    NSArray* candidates = [self _orderedTranscriptCandidatesFromSources:self.transcriptSources preferred:preferred];
    if (candidates.count > 0) {
        [self _loadTranscriptCandidates:candidates index:0];
    }
}

- (void)_rememberTranscriptPreference:(NSDictionary*)descriptor
{
    if (!descriptor) {
        return;
    }
    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    CDFeed* feed = episode.feed;
    if (!feed) {
        return;
    }

    NSString* language = descriptor[@"language"];
    NSString* url = descriptor[@"url"];
    if (language.length > 0) {
        [feed setString:language forKey:kFeedPropertyPreferredTranscriptLanguage];
    }
    if (url.length > 0) {
        [feed setString:url forKey:kFeedPropertyPreferredTranscriptURL];
    }
    [DMANAGER save];
}

- (void)showTranscriptPicker:(UIButton*)sender
{
    if (self.transcriptSources.count <= 1) {
        return;
    }

    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Transcript".ls
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary* descriptor in self.transcriptSources) {
        BOOL selected = [descriptor[@"url"] isEqualToString:self.selectedTranscriptDescriptor[@"url"]];
        NSString* title = [self _transcriptDisplayNameForDescriptor:descriptor];
        if (selected) {
            title = [NSString stringWithFormat:@"✓ %@", title];
        }

        [alert addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
            [self _rememberTranscriptPreference:descriptor];
            NSArray* candidates = [self _orderedTranscriptCandidatesFromSources:self.transcriptSources preferred:descriptor];
            [self _loadTranscriptCandidates:candidates index:0];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel".ls style:UIAlertActionStyleCancel handler:nil]];
    alert.modalPresentationStyle = UIModalPresentationPopover;
    UIPopoverPresentationController* popover = [alert popoverPresentationController];
    popover.sourceView = sender;
    popover.sourceRect = sender.bounds;
    popover.permittedArrowDirections = UIPopoverArrowDirectionDown;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setTranscriptVisibleFromControl:(BOOL)visible
{
    if (visible && !self.transcriptAvailable) {
        return;
    }

    if (!visible) {
        self.pendingTranscriptShowAfterScrollToTop = NO;
        self.transcriptVisible = NO;
        [self _applyTranscriptVisibility];
        [USER_DEFAULTS setBool:NO forKey:@"TranscriptVisiblePreference"];
        return;
    }

    _scrollingToChapterList = NO;
    _chapterListAnchorActive = NO;
    CGFloat topOffsetY = -self.tableView.contentInset.top;
    if (self.tableView.contentOffset.y > topOffsetY + 1.0) {
        self.pendingTranscriptShowAfterScrollToTop = YES;
        [self.tableView setContentOffset:CGPointMake(0, topOffsetY) animated:YES];
        return;
    }

    self.pendingTranscriptShowAfterScrollToTop = NO;
    self.transcriptVisible = YES;
    [self _applyTranscriptVisibility];
    [USER_DEFAULTS setBool:YES forKey:@"TranscriptVisiblePreference"];
    PlaybackManager* pman = [PlaybackManager playbackManager];
    [self _updateTranscriptCueForPlaybackTime:pman.time animated:NO];
    [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
}


- (void) viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];

    _didWillAppear = !_hasAppeared;

    self.tableView.backgroundColor = ICBackgroundColor;
    self.tableView.separatorColor = ICTableSeparatorColor;
    [self.transcriptPickerButton setTitleColor:ICMutedTextColor forState:UIControlStateNormal];
    self.transcriptPickerButton.tintColor = ICMutedTextColor;

    // Refresh chapter images from PlaybackManager before layout
    PlaybackManager* pman = [PlaybackManager playbackManager];
    if ([pman.artworks count] > 0) {
        self->chapterImagesArray = pman.artworks;
    }

    [self layoutHeaderView];
    if (self.view.window != nil) {
        [self.tableView reloadData];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.view.window != nil) {
                [self.tableView reloadData];
            }
        });
    }
    [self _applyTranscriptVisibility];
    [self _updateTranscriptLabelAppearance];

    // Scroll to current artwork after layout settles
    dispatch_async(dispatch_get_main_queue(), ^{
        [self _syncChapterImageCollectionToCurrentArtwork];
    });
}

- (void) viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];

    _didWillAppear = NO;
    _hasAppeared = YES;
    [self _updateTranscriptSyncTimerState];
}

- (void)setBottomScrollInset:(CGFloat)bottomScrollInset
{
    if (_bottomScrollInset == bottomScrollInset) {
        return;
    }
    _bottomScrollInset = bottomScrollInset;
    [self.viewIfLoaded setNeedsLayout];
}

- (CGFloat)_listContentOriginY
{
    NSInteger section = [self _hasChapters] ? [self _chaptersSection] :
        ([self _hasBookmarks] ? [self _bookmarksSection] : [self _upNextSection]);
    if ([self _hasChapters] || [self _hasBookmarks] || [self _hasUpNext]) {
        return CGRectGetMinY([self.tableView rectForHeaderInSection:section]);
    }
    return CGRectGetMinY([self.tableView rectForFooterInSection:[self _chaptersSection]]);
}

- (void)showChapterList:(UIButton*)sender
{
    [self.tableView layoutIfNeeded];
    self.pendingTranscriptShowAfterScrollToTop = NO;
    _scrollingToChapterList = YES;
    _chapterListAnchorActive = YES;
    _chapterListTargetY = [self _listContentOriginY] - self.tableView.adjustedContentInset.top;
    [self.tableView setContentOffset:CGPointMake(0, _chapterListTargetY) animated:YES];
}

- (void) viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    BOOL showsList = !self.videoViewController && [self _hasContentBelowImage];
    BOOL allowsScrolling = self.videoViewController != nil || showsList;
    if (self.tableView.scrollEnabled != allowsScrolling) {
        self.tableView.scrollEnabled = allowsScrolling;
    }
    if (!allowsScrolling) {
        _scrollingToChapterList = NO;
        _chapterListAnchorActive = NO;
    }

    if (!self.videoViewController && self.chapterImagesCollection &&
        (!CGSizeEqualToSize(self.chapterImagesCollection.bounds.size, [self _artworkSize]) ||
         !CGRectEqualToRect(self.transcriptContainerView.frame, [self _contentFrameForArtworkSize:[self _artworkSize]]))) {
        [self layoutHeaderView];
    }

    // The controls can resize after appearance; keep their covered area scrollable.
    UIEdgeInsets safeAreaInsets = self.view.safeAreaInsets;
    CGFloat bottomInset = self.bottomScrollInset;
    if (showsList) {
        CGFloat contentBelowImage = self.tableView.contentSize.height - [self _listContentOriginY];
        bottomInset = MAX(bottomInset, CGRectGetHeight(self.tableView.bounds) - safeAreaInsets.top - contentBelowImage);
    }
    UIEdgeInsets edgeInsets = UIEdgeInsetsMake(safeAreaInsets.top, 0, bottomInset, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(self.tableView.contentInset, edgeInsets)) {
        self.tableView.contentInset = edgeInsets;
    }
    UIEdgeInsets indicatorInsets = UIEdgeInsetsMake(safeAreaInsets.top, 0, self.bottomScrollInset, 0);
    // The deprecated scrollIndicatorInsets setter wrote both axes; keep doing that.
    if (!UIEdgeInsetsEqualToEdgeInsets(self.tableView.verticalScrollIndicatorInsets, indicatorInsets) ||
        !UIEdgeInsetsEqualToEdgeInsets(self.tableView.horizontalScrollIndicatorInsets, indicatorInsets)) {
        self.tableView.verticalScrollIndicatorInsets = indicatorInsets;
        self.tableView.horizontalScrollIndicatorInsets = indicatorInsets;
    }
    CGFloat topOffset = -self.tableView.adjustedContentInset.top;
    if ((_didWillAppear || !allowsScrolling) && self.tableView.contentOffset.y != topOffset) {
        self.tableView.contentOffset = CGPointMake(0, topOffset);
    }
    BOOL wasAtChapterList = ABS(self.tableView.contentOffset.y - _chapterListTargetY) < 0.5;
    if (_chapterListAnchorActive && (_scrollingToChapterList || wasAtChapterList || _chapterListTransitionActive)) {
        CGFloat y = [self _listContentOriginY] - self.tableView.adjustedContentInset.top;
        if (ABS(y - _chapterListTargetY) > 0.5) {
            _chapterListTargetY = y;
            [self.tableView setContentOffset:CGPointMake(0, y) animated:!_chapterListTransitionActive];
        }
    }

    if (self.transcriptVisible) {
        CGSize currentSize = self.transcriptTextView.bounds.size;
        if (!CGSizeEqualToSize(currentSize, _lastTranscriptBoundsSize)) {
            _lastTranscriptBoundsSize = currentSize;
            [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
        }
    }
}

- (CGSize)_artworkSize
{
    CGRect bounds = self.view.bounds;
    CGFloat width = MAX(CGRectGetWidth(bounds) - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right, 1);
    CGFloat chevronHeight = [self _hasContentBelowImage] ? 44 : 0;
    CGFloat availableHeight = CGRectGetHeight(bounds) - self.view.safeAreaInsets.top - self.bottomScrollInset - chevronHeight;
    return CGSizeMake(width, MAX(1, MIN(width, availableHeight)));
}

- (CGRect)_contentFrameForArtworkSize:(CGSize)size
{
    UIEdgeInsets safeArea = self.view.safeAreaInsets;
    return CGRectMake(safeArea.left, 0, size.width, size.height);
}

- (void)_layoutChapterArtworkCollectionInFrame:(CGRect)frame
{
    UICollectionView* collection = self.chapterImagesCollection;
    CGFloat previousWidth = CGRectGetWidth(collection.bounds);
    BOOL restorePage = _browsingChapterArtwork && previousWidth > 0 && previousWidth != CGRectGetWidth(frame);
    NSUInteger page = restorePage ? (NSUInteger)MAX(0, lround(collection.contentOffset.x / previousWidth)) : 0;
    UICollectionViewFlowLayout* layout = (UICollectionViewFlowLayout*)collection.collectionViewLayout;
    if (!CGSizeEqualToSize(layout.itemSize, frame.size)) {
        layout.itemSize = frame.size;
    }
    collection.frame = frame;
    if (restorePage) {
        [self _scrollToChapterArtworkAtIndex:page];
    }
}

- (void) layoutHeaderView
{
    CGRect b = self.view.bounds;
    self.rectCollection = b;
    
    if (self.videoViewController)
    {
        UIView* playerView = self.videoViewController.view;
        CGSize videoSize = self.videoViewController.videoSize;

        CGFloat aspectRatio = videoSize.width / videoSize.height;
        CGFloat viewAspectRatio = CGRectGetWidth(b) / CGRectGetHeight(b);

        // Extra height for top margin (30px) and fullscreen button (44px)
        CGFloat topMargin = 30.0;
        CGFloat buttonHeight = 44.0;
        CGFloat extraHeight = topMargin + buttonHeight;

        // xxx: landscape hack for iOS 8
        if (viewAspectRatio > 1) {
            CGFloat videoHeight = floorf(CGRectGetHeight(b)/aspectRatio);
            playerView.frame = CGRectMake(0, 0, CGRectGetHeight(b), videoHeight + extraHeight);
        } else {
            CGFloat videoHeight = floorf(CGRectGetWidth(b)/aspectRatio);
            playerView.frame = CGRectMake(0, 0, CGRectGetWidth(b), videoHeight + extraHeight);
        }

        self.tableView.tableHeaderView = playerView;
    } else {
        
        CGRect newFrameTemp = (CGRect){CGPointZero, [self _artworkSize]};
        
        CGRect contentFrame = [self _contentFrameForArtworkSize:newFrameTemp.size];
        self.imageView.frame = contentFrame;
        [self _layoutChapterArtworkCollectionInFrame:contentFrame];
        self.transcriptContainerView.frame = contentFrame;
        [self.transcriptContainerView layoutIfNeeded];
        CGRect transcriptBounds = self.transcriptContainerView.bounds;
        CGFloat pickerMaxWidth = MIN(280.0, MAX(CGRectGetWidth(transcriptBounds) - 12.0, 80.0));
        CGSize pickerSize = [self.transcriptPickerButton sizeThatFits:CGSizeMake(pickerMaxWidth, 24.0)];
        pickerSize.width = MIN(MAX(pickerSize.width + 4.0, 56.0), pickerMaxWidth);
        pickerSize.height = 22.0;
        self.transcriptPickerButton.frame = CGRectMake(CGRectGetMaxX(transcriptBounds) - pickerSize.width - 6.0,
                                                       CGRectGetMaxY(transcriptBounds) - pickerSize.height - 1.0,
                                                       pickerSize.width,
                                                       pickerSize.height);
        // Search button: top-right, aligned with picker button's trailing edge
        CGFloat searchBtnSize = 36;
        self.transcriptSearchButton.frame = CGRectMake(CGRectGetMaxX(transcriptBounds) - searchBtnSize - 16,
                                                        8, searchBtnSize, searchBtnSize);
        // Search bar: full width, only layout internal elements (frame set by open/close animation)
        [self _layoutTranscriptSearchBarInternalWithWidth:CGRectGetWidth(transcriptBounds) - 32];
        CGFloat verticalInset = MAX((CGRectGetHeight(self.transcriptTextView.bounds) * 0.5f) - 36.0f, 0);
        self.transcriptTextView.contentInset = UIEdgeInsetsMake(verticalInset, 0, verticalInset, 0);

        BOOL hasContent = [self _hasContentBelowImage];
        CGFloat chevronAreaHeight = hasContent ? 44.0f : 0.0f;
        CGRect chapterViewFrame = newFrameTemp;
        chapterViewFrame.size.width = CGRectGetWidth(b);
        chapterViewFrame.size.height += chevronAreaHeight;
        self.chapterView.frame = chapterViewFrame;

        chevronIndicatorView.hidden = !hasContent;
        chevronIndicatorView.frame = CGRectMake(CGRectGetMinX(contentFrame), CGRectGetHeight(newFrameTemp), CGRectGetWidth(contentFrame), chevronAreaHeight);
        chevronIndicatorView.tintColor = ICMutedTextColor;

        if (self.chapterImagesCollection.superview != self.chapterView) {
            [self.chapterView addSubview:self.chapterImagesCollection];
        }
        if (self.transcriptContainerView.superview != self.chapterView) {
            [self.chapterView addSubview:self.transcriptContainerView];
        }
        self.chapterImagesCollection.delegate = self;
        self.chapterImagesCollection.dataSource = self;
        [self.chapterImagesCollection reloadData];
        [self _syncChapterImageCollectionToCurrentArtwork];
        [self _applyTranscriptVisibility];
        [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];

        self.tableView.tableHeaderView = self.chapterView;
    }
}

- (void)orientationDidChange
{
    CGRect newFrameTemp = (CGRect){CGPointZero, [self _artworkSize]};
    CGRect contentFrame = [self _contentFrameForArtworkSize:newFrameTemp.size];
    self.imageView.frame = contentFrame;
    [self _layoutChapterArtworkCollectionInFrame:contentFrame];
    self.transcriptContainerView.frame = contentFrame;
    [self.transcriptContainerView layoutIfNeeded];
    CGRect transcriptBounds = self.transcriptContainerView.bounds;
    CGFloat pickerMaxWidth = MIN(280.0, MAX(CGRectGetWidth(transcriptBounds) - 12.0, 80.0));
    CGSize pickerSize = [self.transcriptPickerButton sizeThatFits:CGSizeMake(pickerMaxWidth, 24.0)];
    pickerSize.width = MIN(MAX(pickerSize.width + 4.0, 56.0), pickerMaxWidth);
    pickerSize.height = 22.0;
    self.transcriptPickerButton.frame = CGRectMake(CGRectGetMaxX(transcriptBounds) - pickerSize.width - 6.0,
                                                   CGRectGetMaxY(transcriptBounds) - pickerSize.height - 1.0,
                                                   pickerSize.width,
                                                   pickerSize.height);
    // Search button: top-right, aligned with picker button's trailing edge
    {
        CGFloat searchBtnSize = 36;
        self.transcriptSearchButton.frame = CGRectMake(CGRectGetMaxX(transcriptBounds) - searchBtnSize - 16,
                                                        8, searchBtnSize, searchBtnSize);
    }
    [self _layoutTranscriptSearchBarInternalWithWidth:CGRectGetWidth(transcriptBounds) - 32];
    CGFloat verticalInset = MAX((CGRectGetHeight(self.transcriptTextView.bounds) * 0.5f) - 36.0f, 0);
    self.transcriptTextView.contentInset = UIEdgeInsetsMake(verticalInset, 0, verticalInset, 0);

    BOOL hasContent = [self _hasContentBelowImage];
    CGFloat chevronAreaHeight = hasContent ? 44.0f : 0.0f;
    CGRect chapterViewFrame = newFrameTemp;
    chapterViewFrame.size.width = CGRectGetWidth(self.view.bounds);
    chapterViewFrame.size.height += chevronAreaHeight;
    self.chapterView.frame = chapterViewFrame;

    chevronIndicatorView.hidden = !hasContent;
    chevronIndicatorView.frame = CGRectMake(CGRectGetMinX(contentFrame), CGRectGetHeight(newFrameTemp), CGRectGetWidth(contentFrame), chevronAreaHeight);

    [self.chapterImagesCollection reloadData];
    [self _syncChapterImageCollectionToCurrentArtwork];
    [self _applyTranscriptVisibility];
    [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
}

-(UIInterfaceOrientation)getDeviceOrientation
{
    UIWindowScene* windowScene = [self _activeWindowScene];
    if (windowScene) {
        return windowScene.interfaceOrientation;
    }
    return UIInterfaceOrientationPortrait;
}

-(UIWindow *)getKeyWindow {
    // Use the scene-aware helper from Application class
    return App.ic_keyWindow;
}

- (CGRect)getStatusBarFrame {
    UIWindowScene* windowScene = [self _activeWindowScene];
    if (windowScene.statusBarManager) {
        return windowScene.statusBarManager.statusBarFrame;
    }
    return CGRectZero;
}

- (UIWindowScene*)_activeWindowScene
{
    UIWindow* keyWindow = [self getKeyWindow];
    if ([keyWindow.windowScene isKindOfClass:[UIWindowScene class]]) {
        return keyWindow.windowScene;
    }

    for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene* windowScene = (UIWindowScene*)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive ||
            windowScene.activationState == UISceneActivationStateForegroundInactive) {
            return windowScene;
        }
    }
    return nil;
}

- (void) viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    
    _oldContentOffset = self.tableView.contentOffset;
    [self.transcriptFollowResumeTimer invalidate];
    self.transcriptFollowResumeTimer = nil;
    self.transcriptAutoFollowSuspended = NO;
    [self.transcriptSyncTimer invalidate];
    self.transcriptSyncTimer = nil;
}

- (void) reloadData
{
    PlaybackManager* pman = [PlaybackManager playbackManager];
    CDEpisode* episode = pman.playingEpisode ?: [AudioSession sharedAudioSession].episode;
    self.transcriptDataEpisodeHash = episode.objectHash;
    [ICAudioViewAnnotationBridge annotateEpisodeView:self.viewIfLoaded identifier:episode.objectHash];
    _suppressChapterReload = YES;
    self.chapters = [self _displayChaptersForEpisode:episode playbackManager:pman];
    _suppressChapterReload = NO;
    self.currentChapterIndex = pman.currentChapter;
    self.duration = episode.duration;
    
    [self reloadBookmarks];
    [self _refreshTranscriptState];
}

- (NSArray*)_displayChaptersForEpisode:(CDEpisode*)episode playbackManager:(PlaybackManager*)pman
{
    if (!episode) {
        return @[];
    }

    BOOL sameEpisodeLoaded = (pman.playingEpisode.objectHash.length > 0 &&
                              [pman.playingEpisode.objectHash isEqualToString:episode.objectHash]);
    NSArray<ICMetadataChapter*>* playbackChapters = sameEpisodeLoaded ? pman.chapters : nil;
    if (playbackChapters.count == 0) {
        return [episode sortedChapters] ?: @[];
    }

    NSMutableArray<ICPlayerChapterDisplayItem*>* displayChapters = [NSMutableArray arrayWithCapacity:playbackChapters.count];
    [playbackChapters enumerateObjectsUsingBlock:^(ICMetadataChapter* chapter, NSUInteger idx, BOOL* stop) {
        ICPlayerChapterDisplayItem* item = [[ICPlayerChapterDisplayItem alloc] init];
        item.index = (int32_t)idx;
        item.title = chapter.title ?: chapter.label ?: @"";
        item.timecode = CMTimeGetSeconds(chapter.start);
        item.duration = [chapter durationWithTrackDuration:pman.duration];
        item.linkURL = chapter.link;
        item.sourceChapter = chapter;
        [displayChapters addObject:item];
    }];
    return displayChapters;
}

- (void) reload
{
    [self reloadData];
    [self.tableView reloadData];
    
    PlaybackManager* pman = [PlaybackManager playbackManager];
    BOOL movingVideo = pman.movingVideo;
    
    PlayerView* playerView = pman.playerView;
    
    if (playerView && movingVideo)
    {
        playerView.transform = CGAffineTransformIdentity;
        
        PlayerVideoViewController* videoViewController = self.videoViewController;
        
        if (!videoViewController) {
            videoViewController = [PlayerVideoViewController viewController];
        }
        
        videoViewController.playerView = playerView;
        videoViewController.videoSize = pman.viewImageSize;
        
        if (!self.videoViewController) {
            self.videoViewController = videoViewController;
        }
    }
    else if (self.videoViewController)
    {
        self.videoViewController = nil;
    }
    [self _syncChapterImageCollectionToCurrentArtwork];
    if (self.isViewLoaded && self.view.window != nil) {
        [self.tableView scrollRectToVisible:CGRectMake(0, 0, 10, 10) animated:YES];
    }
}

- (void) tintColorDidChange
{
    if (self.view.window != nil) {
        [self.tableView reloadData];
    }
    [self _updateTranscriptLabelAppearance];
    [self.transcriptPickerButton setTitleColor:ICMutedTextColor forState:UIControlStateNormal];
    self.transcriptPickerButton.tintColor = ICMutedTextColor;

    // Update search UI colors
    self.transcriptSearchField.textColor = ICTextColor;
    self.transcriptSearchField.tintColor = ICTintColor;
    self.transcriptSearchCountLabel.textColor = ICMutedTextColor;
    if (@available(iOS 26.0, *)) {
        UIUserInterfaceStyle style = [ICAppearanceManager sharedManager].nightSettingMode
            ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        self.transcriptSearchButton.overrideUserInterfaceStyle = style;
        self.transcriptSearchUpButton.overrideUserInterfaceStyle = style;
        self.transcriptSearchDownButton.overrideUserInterfaceStyle = style;
        self.transcriptSearchCloseButton.overrideUserInterfaceStyle = style;
    }
    [self _updateTranscriptSearchUI];
}

- (void) reloadBookmarks
{
    CDEpisode* episode = [PlaybackManager playbackManager].playingEpisode ?: [AudioSession sharedAudioSession].episode;
    if (!episode.objectHash) {
        self.bookmarks = @[];
        return;
    }
    
    NSFetchRequest* fetchRequest = [[NSFetchRequest alloc] init];
    fetchRequest.entity = [NSEntityDescription entityForName:@"Bookmark" inManagedObjectContext:DMANAGER.objectContext];
    fetchRequest.predicate = [NSPredicate predicateWithFormat:@"episodeHash == %@", episode.objectHash];
    fetchRequest.sortDescriptors = @[ [[NSSortDescriptor alloc] initWithKey:@"position" ascending:YES] ];
    
    self.bookmarks = [DMANAGER.objectContext executeFetchRequest:fetchRequest error:nil];
}


- (void) setChapters:(NSArray *)chapters
{
    if (_chapters != chapters) {
        _chapters = chapters ?: @[];
        if (!_suppressChapterReload && self.isViewLoaded && self.view.window != nil) {
            [self layoutHeaderView];
            [self.tableView reloadData];
        }
    }
}

- (void) setVideoViewController:(PlayerVideoViewController *)videoViewController
{
    if (_videoViewController != videoViewController)
    {
        PlayerVideoViewController* oldController = _videoViewController;
        
        _videoViewController = videoViewController;
        
        if (videoViewController) {
            [self addChildViewController:videoViewController];
            [self layoutHeaderView];
            [videoViewController didMoveToParentViewController:self];
        }
        else
        {
            [oldController willMoveToParentViewController:nil];
            [self layoutHeaderView];
            [oldController removeFromParentViewController];
        }
    }
}


#pragma mark -

- (void) setImage:(UIImage *)image {
    if (_image != image) {
        _image = image;
        self.imageView.image = image;
        [self _syncChapterImageCollectionToCurrentArtwork];
    }
}

#pragma mark -

- (void) _updateVisibleCells
{
    PlaybackManager* pman = [PlaybackManager playbackManager];
    NSInteger currentChapter = [self _effectiveChapterIndexForPlaybackManager:pman];
    
    for(UITableViewCell* tableCell in self.tableView.visibleCells)
    {
        if (![tableCell isKindOfClass:[ChaptersTableViewCell class]]) {
            continue;
        }
        NSIndexPath* indexPath = [self.tableView indexPathForCell:tableCell];
        if (indexPath == nil || ![self _hasChapters] || indexPath.section != [self _chaptersSection]) {
            continue;
        }

        ChaptersTableViewCell* cell = (ChaptersTableViewCell*)tableCell;
        if (indexPath.row == currentChapter) {
            cell.textLabel.textColor = self.view.tintColor;
            cell.numLabel.textColor = self.view.tintColor;
            cell.timeLabel.textColor = self.view.tintColor;
        }
        else
        {
            cell.textLabel.textColor = (indexPath.row <= currentChapter) ? ICMutedTextColor : ICTextColor;
            cell.numLabel.textColor = ICMutedTextColor;
            cell.timeLabel.textColor = ICMutedTextColor;
        }

        BOOL hidden = (currentChapter != indexPath.row);
        BOOL changed = (cell.progressView.hidden != hidden);
        cell.progressView.hidden = hidden;
        float progress = 0;
        if (cell.objectValue.duration > 0) {
            progress = MAX(0, MIN(1, (pman.time - cell.objectValue.timecode) / cell.objectValue.duration));
        }
        [cell.progressView setProgress:progress animated:(!hidden && !changed)];
    }

}

- (NSInteger)_chapterIndexForPlaybackTime:(NSTimeInterval)time
{
    NSInteger current = -1;
    for (NSInteger idx = 0; idx < (NSInteger)self.chapters.count; idx++) {
        CDChapter* chapter = [self.chapters objectAtIndex:idx];
        if (chapter.timecode <= time) {
            current = idx;
        } else {
            break;
        }
    }
    return current;
}

- (NSInteger)_effectiveChapterIndexForPlaybackManager:(PlaybackManager*)pman
{
    if (pman.currentChapter >= 0 && pman.currentChapter < (NSInteger)self.chapters.count) {
        return pman.currentChapter;
    }
    return [self _chapterIndexForPlaybackTime:pman.time];
}

- (BOOL) _hasChapters {
    return ([self.chapters count] > 0);
}

- (BOOL) _hasBookmarks {
    return ([self.bookmarks count] > 0);
}

- (BOOL) _hasUpNext {
    return ([[AudioSession sharedAudioSession].playlist count] > 0);
}

- (BOOL) _hasContentBelowImage {
    return [self _hasChapters] || [self _hasBookmarks] || [self _hasUpNext] || [self _audioIdentityNotice].length > 0;
}

- (NSInteger) _chaptersSection {
    return 0;
}

- (NSInteger) _bookmarksSection {
    return 1;
}

- (NSInteger) _upNextSection {
    return 2;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return 3;
}

#pragma mark -

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if ([self _hasChapters] && section == [self _chaptersSection]) {
        return [self.chapters count];
    }
    else if ([self _hasBookmarks] && section == [self _bookmarksSection]) {
        return [self.bookmarks count];
    }
    else if ([self _hasUpNext] && section == [self _upNextSection]) {
        return [[AudioSession sharedAudioSession].playlist count];
    }
    return 0;
}


// The up-next playlist (and on an episode switch also chapters/bookmarks) mutates
// outside this controller; UIKit can still request rows that just vanished before the
// reload notification lands (TestFlight crash: NSSingleObjectArray objectAtIndex: in
// heightForRowAtIndexPath after "Ende überspringen" + restart). Out-of-range requests
// get a disposable blank cell / dummy height; the pending reload removes the row.
- (UITableViewCell*) _placeholderCellForOutOfRangeRow
{
    UITableViewCell* cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor = self.tableView.backgroundColor;
    return cell;
}

// Customize the appearance of table view cells.
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    PlaybackManager* pman = [PlaybackManager playbackManager];

    if ([self _hasChapters] && indexPath.section == [self _chaptersSection])
    {
        if (indexPath.row >= [self.chapters count]) {
            return [self _placeholderCellForOutOfRangeRow];
        }
        ChaptersTableViewCell* cell = (ChaptersTableViewCell*)[tableView dequeueReusableCellWithIdentifier:kChapterCell forIndexPath:indexPath];
        cell.backgroundColor = self.tableView.backgroundColor;

        ICPlayerChapterDisplayItem* chapter = [self.chapters objectAtIndex:indexPath.row];
        cell.objectValue = (CDChapter*)chapter;
        
        
        NSInteger currentChapter = [self _effectiveChapterIndexForPlaybackManager:pman];
        if (indexPath.row == currentChapter) {
            cell.textLabel.textColor = self.view.tintColor;
            cell.numLabel.textColor = self.view.tintColor;
            cell.timeLabel.textColor = self.view.tintColor;
        }
        else {
            cell.textLabel.textColor = (indexPath.row <= currentChapter) ? ICMutedTextColor : ICTextColor;
            cell.numLabel.textColor = ICMutedTextColor;
            cell.timeLabel.textColor = ICMutedTextColor;
        }
        
        // Strikethrough for auto-skipped chapters
        CDEpisode *episode = pman.playingEpisode;
        BOOL shouldStrike = [pman autoSkipsChapterTitle:chapter.title atTime:chapter.timecode inEpisode:episode];
        NSDictionary *attrs;
        if (shouldStrike) {
            attrs = @{
                NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle),
                NSForegroundColorAttributeName: cell.textLabel.textColor,
                NSFontAttributeName: cell.textLabel.font
            };
        } else {
            attrs = @{
                NSStrikethroughStyleAttributeName: @(NSUnderlineStyleNone),
                NSForegroundColorAttributeName: cell.textLabel.textColor,
                NSFontAttributeName: cell.textLabel.font
            };
        }
        cell.textLabel.attributedText = [[NSAttributedString alloc] initWithString:chapter.title attributes:attrs];
        cell.textLabel.accessibilityValue = shouldStrike ? @"Chapter Skipped".ls : nil;

        cell.progressView.hidden = (currentChapter != indexPath.row);
        cell.progressView.progress = 0;
        cell.progressView.tintColor = self.view.tintColor;
        if (chapter.duration > 0) {
            cell.progressView.progress = MAX(0, MIN(1, (pman.time - chapter.timecode) / chapter.duration));
        }
        
//        CGFloat progressY = CGRectGetHeight(cell.bounds) - 2; // Ensures 1pt height
//        cell.progressView.frame = CGRectMake(-1, progressY, CGRectGetWidth(cell.bounds) + 2, 2);
//        cell.progressView.layer.masksToBounds = YES;
        
        NSArray* actions = [cell.linkButton actionsForTarget:self forControlEvent:UIControlEventValueChanged];
        for(NSString* action in actions) {
            [cell.linkButton removeTarget:self action:NSSelectorFromString(action) forControlEvents:UIControlEventTouchUpInside];
        }
        
        [cell.linkButton setAssociatedObject:chapter forKey:@"__chapter"];
        [cell.linkButton addTarget:self action:@selector(handleChapterLinkButton:) forControlEvents:UIControlEventTouchUpInside];
        return cell;
    }
    else if ([self _hasBookmarks] && indexPath.section == [self _bookmarksSection])
    {
        if (indexPath.row >= [self.bookmarks count]) {
            return [self _placeholderCellForOutOfRangeRow];
        }
        PlayerBookmarksTableViewCell* cell = (PlayerBookmarksTableViewCell*)[tableView dequeueReusableCellWithIdentifier:kBookmarkCell forIndexPath:indexPath];
        cell.backgroundColor = self.tableView.backgroundColor;

        CDBookmark* bookmark = [self.bookmarks objectAtIndex:indexPath.row];
        
        cell.textLabel.text = bookmark.title;
        
        NSInteger time = bookmark.position;
        cell.timeLabel.text = [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(time/3600)%60, (long)(time/60%60), (long)time%60];
        
        return cell;
    }
    
    if ([self _hasUpNext] && indexPath.section == [self _upNextSection])
    {
        if (indexPath.row >= [[AudioSession sharedAudioSession].playlist count]) {
            return [self _placeholderCellForOutOfRangeRow];
        }
        EpisodesTableViewCell* cell = (EpisodesTableViewCell*)[tableView dequeueReusableCellWithIdentifier:kUpNextCell forIndexPath:indexPath];

        CDEpisode* episode = [AudioSession sharedAudioSession].playlist[indexPath.row];

        // Highlight currently playing episode
        BOOL isPlaying = [episode isEqual:[AudioSession sharedAudioSession].episode];
        cell.backgroundColor = isPlaying ? ICTableSelectedBackgroundColor : self.tableView.backgroundColor;

        cell.embedded = YES;
        cell.upNextStyle = YES;
        cell.usesNativeSwipeActions = YES;

        // Set podcast image
        cell.iconView.image = [UIImage imageNamed:@"Podcast Placeholder 56"];
        cell.objectValue = episode;
        NSURL* imageURL = (episode.imageURL) ? episode.imageURL : episode.feed.imageURL;
        ImageCacheManager* iman = [ImageCacheManager sharedImageCacheManager];
        __weak EpisodesTableViewCell* weakCell = cell;
        [iman imageForURL:imageURL size:56 grayscale:NO sender:cell completion:^(UIImage *image) {
            EpisodesTableViewCell* strongCell = weakCell;
            if (!strongCell || !image) return;
            if (strongCell.objectValue != episode) return;
            strongCell.iconView.image = image;
        }];

        return cell;
    }
    
    return nil;
}

- (void) handleChapterLinkButton:(UIButton*)sender
{
    CDChapter* chapter = [sender associatedObjectForKey:@"__chapter"];
    [self handleShowNotesURL:chapter.linkURL];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath
{
    if ([self _hasBookmarks] && indexPath.section == [self _bookmarksSection]) {
        return YES;
    }
    
    if ([self _hasUpNext] && indexPath.section == [self _upNextSection]) {
        return YES;
    }
    
    return NO;
}

- (void)tableView:(UITableView*)tableView willBeginEditingRowAtIndexPath:(NSIndexPath*)indexPath
{
    self.swipeInteractionActive = YES;
}

- (void)tableView:(UITableView*)tableView didEndEditingRowAtIndexPath:(NSIndexPath*)indexPath
{
    [self _endSwipeInteractionAndFlushDeferredUpdate];
}

- (void)_endSwipeInteractionAndFlushDeferredUpdate
{
    self.swipeInteractionActive = NO;
    if (self.configuredSwipeActionActive || !self.pendingPlaylistReloadAfterSwipe) return;
    self.pendingPlaylistReloadAfterSwipe = NO;
    [self layoutHeaderView];
    [self.tableView reloadData];
}

- (void)_finishConfiguredSwipeForEpisode:(CDEpisode*)episode
{
    self.configuredSwipeActionActive = NO;
    if (self.pendingPlaylistReloadAfterSwipe) {
        [self _endSwipeInteractionAndFlushDeferredUpdate];
        return;
    }

    NSUInteger row = [[AudioSession sharedAudioSession].playlist indexOfObject:episode];
    if (row != NSNotFound && [self _hasUpNext]) {
        NSIndexPath* currentIndexPath = [NSIndexPath indexPathForRow:row inSection:[self _upNextSection]];
        [self.tableView reloadRowsAtIndexPaths:@[currentIndexPath] withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (UISwipeActionsConfiguration*)tableView:(UITableView*)tableView leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath*)indexPath
{
    if (![self _hasUpNext] || indexPath.section != [self _upNextSection] || indexPath.row >= [[AudioSession sharedAudioSession].playlist count]) {
        return nil;
    }

    CDEpisode* episode = [AudioSession sharedAudioSession].playlist[indexPath.row];
    __weak PlayerInfoViewController_v5* weakSelf = self;
    UIContextualAction* action = [ICEpisodeSwipeActionHandler configuredRightSwipeActionForEpisode:episode
                                                                         presentingViewController:self
                                                                                      willPerform:^{
        PlayerInfoViewController_v5* strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.configuredSwipeActionActive = YES;
        [strongSelf _endSwipeInteractionAndFlushDeferredUpdate];
    }
                                                                                        didPerform:^{
        [weakSelf _finishConfiguredSwipeForEpisode:episode];
    }];
    if (!action) return nil;
    UISwipeActionsConfiguration* configuration = [UISwipeActionsConfiguration configurationWithActions:@[action]];
    configuration.performsFirstActionWithFullSwipe = YES;
    return configuration;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (editingStyle == UITableViewCellEditingStyleDelete)
    {
        if ([self _hasBookmarks] && indexPath.section == [self _bookmarksSection])
        {
            CDBookmark* bookmark = [self.bookmarks objectAtIndex:indexPath.row];
            
            NSMutableArray* newBookmarks = [self.bookmarks mutableCopy];
            [newBookmarks removeObject:bookmark];
            self.bookmarks = newBookmarks;
            
            [DMANAGER removeBookmark:bookmark];
            
            [self.tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationRight];
        }
        
        else if ([self _hasUpNext] && indexPath.section == [self _upNextSection])
        {
            CDEpisode* episode = [AudioSession sharedAudioSession].playlist[indexPath.row];
            
            [[AudioSession sharedAudioSession] eraseEpisodesFromUpNext:@[episode]];
        }
    }
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath
{
    if ([self _hasUpNext] && indexPath.section == [self _upNextSection])
    {
        return YES;
    }
    
    return NO;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)fromIndexPath toIndexPath:(NSIndexPath *)toIndexPath
{
    [[AudioSession sharedAudioSession] reorderUpNextEpisodeFromIndex:fromIndexPath.row toIndex:toIndexPath.row];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    CGRect contentBounds = UIEdgeInsetsInsetRect(tableView.bounds, tableView.safeAreaInsets);
    if ([self _hasChapters] && indexPath.section == [self _chaptersSection])
    {
        if (indexPath.row >= [self.chapters count]) {
            return 44;
        }
        CDChapter* chapter = [self.chapters objectAtIndex:indexPath.row];
        return [ChaptersTableViewCell proposedHeightWithTitle:chapter.title tableBounds:contentBounds];
    }
    else if ([self _hasBookmarks] && indexPath.section == [self _bookmarksSection])
    {
        if (indexPath.row >= [self.bookmarks count]) {
            return 44;
        }
        CDBookmark* bookmark = [self.bookmarks objectAtIndex:indexPath.row];
        return [PlayerBookmarksTableViewCell proposedHeightWithTitle:bookmark.title tableBounds:contentBounds];
    }
    else if ([self _hasUpNext] && indexPath.section == [self _upNextSection])
    {
        if (indexPath.row >= [[AudioSession sharedAudioSession].playlist count]) {
            return 44;
        }
        CDEpisode* episode = [AudioSession sharedAudioSession].playlist[indexPath.row];
        return [EpisodesTableViewCell proposedHeightWithObjectValue:episode tableSize:contentBounds.size imageSize:CGSizeMake(56, 56) embedded:YES editing:self.editing upNextStyle:YES];
    }
    return 0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section
{
    PlayerInfoHeaderFooterView* headerView = [tableView dequeueReusableHeaderFooterViewWithIdentifier:kHeaderView];
    
    headerView.editButton.tintColor = self.view.tintColor;
    headerView.doneButton.tintColor = self.view.tintColor;
    
    NSArray* actions = [headerView.editButton actionsForTarget:self forControlEvent:UIControlEventValueChanged];
    for(NSString* action in actions) {
        [headerView.editButton removeTarget:self action:NSSelectorFromString(action) forControlEvents:UIControlEventTouchUpInside];
    }
    
    actions = [headerView.doneButton actionsForTarget:self forControlEvent:UIControlEventValueChanged];
    for(NSString* action in actions) {
        [headerView.doneButton removeTarget:self action:NSSelectorFromString(action) forControlEvents:UIControlEventTouchUpInside];
    }
    
    if ([self _hasChapters] && section == [self _chaptersSection])
    {
        headerView.textLabel.text = @"Chapters".ls;
        headerView.canEdit = NO;
    }
    else if ([self _hasBookmarks] && section == [self _bookmarksSection])
    {
        headerView.textLabel.text = @"Bookmarks".ls;
        headerView.canEdit = YES;
    }
    else if ([self _hasUpNext] && section == [self _upNextSection])
    {
        headerView.textLabel.text = @"Up Next".ls;
        headerView.canEdit = YES;
    }
    
    if (headerView.canEdit)
    {
        [headerView.editButton setAssociatedObject:headerView forKey:@"__headerView"];
        [headerView.editButton addTarget:self action:@selector(handleHeaderViewEditButton:) forControlEvents:UIControlEventTouchUpInside];
        
        [headerView.doneButton setAssociatedObject:headerView forKey:@"__headerView"];
        [headerView.doneButton addTarget:self action:@selector(handleHeaderViewDoneButton:) forControlEvents:UIControlEventTouchUpInside];
    }
    
    return headerView;
}

- (void) handleHeaderViewEditButton:(UIButton*)button
{
    PlayerInfoHeaderFooterView* headerView = [button associatedObjectForKey:@"__headerView"];
    [headerView setEditing:YES animated:YES];
    [self setEditing:YES animated:YES];
}

- (void) handleHeaderViewDoneButton:(UIButton*)button
{
    PlayerInfoHeaderFooterView* headerView = [button associatedObjectForKey:@"__headerView"];
    [headerView setEditing:NO animated:YES];
    [self setEditing:NO animated:YES];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    return section == [self _chaptersSection] ? [self _audioIdentityNotice] : nil;
}

- (void)_configureAudioIdentityFooter:(UITableViewHeaderFooterView *)footer
{
    UIListContentConfiguration *configuration = [UIListContentConfiguration plainFooterConfiguration];
    configuration.text = [self _audioIdentityNotice];
    configuration.textProperties.numberOfLines = 0;
    configuration.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    configuration.textProperties.color = ICMutedTextColor;
    configuration.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 16);
    footer.contentConfiguration = configuration;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section
{
    if (section != [self _chaptersSection] || [self _audioIdentityNotice].length == 0) return nil;
    UITableViewHeaderFooterView *footer = [[UITableViewHeaderFooterView alloc] initWithReuseIdentifier:nil];
    [self _configureAudioIdentityFooter:footer];
    return footer;
}

- (BOOL)_transcriptDescriptorIsCurrent:(NSDictionary*)descriptor episodeHash:(NSString*)episodeHash
{
    if (![descriptor[@"isGenerated"] boolValue]) return YES;
    NSString *snapshot = descriptor[@"transcriptSnapshot"];
    return [self _generatedTranscriptMayLoadForEpisodeHash:episodeHash] &&
        [snapshot isEqualToString:[[TranscriptionEngine shared] transcriptSnapshotIdentifierFor:episodeHash]];
}

- (BOOL)_generatedTranscriptMayLoadForEpisodeHash:(NSString*)episodeHash
{
    PlaybackManager *pman = [PlaybackManager playbackManager];
    return episodeHash.length > 0 && [episodeHash isEqualToString:pman.playingEpisode.objectHash] &&
        [[TranscriptionEngine shared] transcriptSnapshotIdentifierFor:episodeHash].length > 0;
}

- (BOOL)_transcriptTimingVerified
{
    PlaybackManager *pman = [PlaybackManager playbackManager];
    if (!pman.ready || !self.selectedTranscriptDescriptor || self.transcriptCues.count == 0 ||
        self.transcriptLoadedEpisodeHash.length == 0 ||
        ![self.transcriptLoadedEpisodeHash isEqualToString:pman.playingEpisode.objectHash]) return NO;

    // Publisher transcripts carry their own timeline. Only generated transcripts
    // need the local audio/snapshot proof; plain text has no seekable timeline.
    if (![self.selectedTranscriptDescriptor[@"isGenerated"] boolValue]) {
        return ![self.transcriptCues.firstObject[@"untimed"] boolValue];
    }
    return [pman generatedArtifactTimingIsCurrent] && pman.transcriptAudioVerified &&
        pman.verifiedTranscriptSnapshot.length > 0 &&
        [self.selectedTranscriptDescriptor[@"transcriptSnapshot"] isEqualToString:pman.verifiedTranscriptSnapshot] &&
        [self _transcriptDescriptorIsCurrent:self.selectedTranscriptDescriptor episodeHash:self.transcriptLoadedEpisodeHash];
}

- (NSString*)_audioIdentityNotice
{
    PlaybackManager *pman = [PlaybackManager playbackManager];
    if (pman.generatedAudioVerificationCompleted && pman.generatedChapterTimelineUnverified) {
        return NSLocalizedString(@"Chapters could not be loaded.", nil);
    }
    if ([self.selectedTranscriptDescriptor[@"isGenerated"] boolValue] &&
        self.transcriptCues.count > 0 && ![self _transcriptTimingVerified]) {
        return NSLocalizedString(@"You can read the transcript. Jumping to passages is unavailable until its timing is verified for this audio.", nil);
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return [self tableView:tableView titleForFooterInSection:section] ? UITableViewAutomaticDimension : 0.01;
}

- (void)_updateAudioIdentityNotice
{
    if (!self.isViewLoaded || !self.view.window) return;
    NSString *notice = [self _audioIdentityNotice];
    if (self.displayedAudioIdentityNotice == notice || [self.displayedAudioIdentityNotice isEqualToString:notice]) return;
    if (self.tableView.numberOfSections != [self numberOfSectionsInTableView:self.tableView]) return;
    for (NSInteger section = 0; section < self.tableView.numberOfSections; section++) {
        if ([self.tableView numberOfRowsInSection:section] != [self tableView:self.tableView numberOfRowsInSection:section]) return;
    }
    NSInteger section = [self _chaptersSection];
    self.displayedAudioIdentityNotice = notice;
    [self _configureAudioIdentityFooter:[self.tableView footerViewForSection:section]];
    [self _updateVisibleChapterSkipStates];
    [self.tableView beginUpdates];
    [self.tableView endUpdates];
}

- (void)_updateVisibleChapterSkipStates
{
    PlaybackManager *pman = [PlaybackManager playbackManager];
    for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
        if (indexPath.section != [self _chaptersSection] || indexPath.row >= self.chapters.count) continue;
        UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        if (!cell.textLabel.attributedText) continue;
        ICPlayerChapterDisplayItem *chapter = self.chapters[indexPath.row];
        NSMutableAttributedString *title = [cell.textLabel.attributedText mutableCopy];
        BOOL skip = [pman autoSkipsChapterTitle:chapter.title atTime:chapter.timecode inEpisode:pman.playingEpisode];
        [title addAttribute:NSStrikethroughStyleAttributeName value:@(skip ? NSUnderlineStyleSingle : NSUnderlineStyleNone) range:NSMakeRange(0, title.length)];
        cell.textLabel.attributedText = title;
        cell.textLabel.accessibilityValue = skip ? @"Chapter Skipped".ls : nil;
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer*)recognizer
{
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[recognizer locationInView:self.tableView]];
    return !self.editing && !self.presentedViewController && path &&
        path.section == [self _chaptersSection] && path.row < self.chapters.count;
}

- (void)handleChapterLongPress:(UILongPressGestureRecognizer*)recognizer
{
    if (recognizer.state != UIGestureRecognizerStateBegan) return;
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[recognizer locationInView:self.tableView]];
    if (!path || path.section != [self _chaptersSection] || path.row >= self.chapters.count) return;
    ICPlayerChapterDisplayItem *chapter = self.chapters[path.row];
    PlaybackManager *pman = [PlaybackManager playbackManager];
    CDEpisode *episode = pman.playingEpisode ?: [AudioSession sharedAudioSession].episode;
    if (!episode) return;
    PlayHapticFeedback(ICHapticFeedbackLight);
    if ([pman autoSkipsChapterTitle:chapter.title atTime:chapter.timecode inEpisode:episode]) {
        [pman setChapterSkipped:NO title:chapter.title atTime:chapter.timecode inEpisode:episode];
        [self _updateVisibleChapterSkipStates];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil
        message:nil
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Skip Chapter".ls style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [pman setChapterSkipped:YES title:chapter.title atTime:chapter.timecode inEpisode:episode];
        [weakSelf _updateVisibleChapterSkipStates];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Create Skip Chapter Rule".ls style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        ChapterSkipListViewController *controller = [ChapterSkipListViewController controllerWithFeed:episode.feed];
        controller.initialKeyword = chapter.title;
        controller.keywordAdded = ^(NSString *keyword) {
            [pman addSkipRule:keyword forChapterTitle:chapter.title atTime:chapter.timecode inEpisode:episode];
            [weakSelf _updateVisibleChapterSkipStates];
        };
        [weakSelf.navigationController pushViewController:controller animated:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel".ls style:UIAlertActionStyleCancel handler:nil]];
    sheet.overrideUserInterfaceStyle = [ICAppearanceManager sharedManager].nightSettingMode ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:path];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    if ([self _hasChapters] && section == [self _chaptersSection]) {
        return 44;
    }
    else if ([self _hasBookmarks] && section == [self _bookmarksSection]) {
        return 44;
    }
    else if ([self _hasUpNext] && section == [self _upNextSection]) {
        return 44;
    }
    
    return 0;
}


- (void) tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    PlaybackManager* pman = [PlaybackManager playbackManager];
    
    if ([self _hasChapters] && indexPath.section == [self _chaptersSection])
    {
        if (indexPath.row >= self.chapters.count) return;
        CDChapter* chapter = [self.chapters objectAtIndex:indexPath.row];
        CDEpisode* episodeToPlay = pman.playingEpisode ?: [AudioSession sharedAudioSession].episode;
        NSString* loadedEpisodeHash = pman.playingEpisode.objectHash;
        NSString* targetEpisodeHash = episodeToPlay.objectHash;
        BOOL sameEpisodeLoaded = (loadedEpisodeHash.length > 0 && targetEpisodeHash.length > 0 && [loadedEpisodeHash isEqualToString:targetEpisodeHash]);
        if ([chapter isKindOfClass:[ICPlayerChapterDisplayItem class]]) {
            ICMetadataChapter *sourceChapter = [(ICPlayerChapterDisplayItem*)chapter sourceChapter];
            if (!sameEpisodeLoaded || ![pman.chapters containsObject:sourceChapter]) return;
        }
        
        pman.currentChapter = indexPath.row;
        [self _updateVisibleCells];
        if (sameEpisodeLoaded) {
            NSArray* playbackChapters = pman.chapters;
            if ([chapter isKindOfClass:[ICPlayerChapterDisplayItem class]]) {
                ICMetadataChapter *sourceChapter = [(ICPlayerChapterDisplayItem*)chapter sourceChapter];
                if (![playbackChapters containsObject:sourceChapter]) return;
                [pman seekToChapter:sourceChapter];
            }
            else {
                NSArray<NSNumber*>* chapterTimes = [self.chapters valueForKey:@"timecode"];
                NSTimeInterval time = [pman timeForChapterSelectionAtIndex:indexPath.row chapterTimes:chapterTimes episode:episodeToPlay];
                [pman seekToTime:time tolerance:NO];
            }
            [pman play];
        }
        else if (episodeToPlay) {
            NSArray<NSNumber*>* chapterTimes = [self.chapters valueForKey:@"timecode"];
            NSTimeInterval time = [pman timeForChapterSelectionAtIndex:indexPath.row chapterTimes:chapterTimes episode:episodeToPlay];
            [[AudioSession sharedAudioSession] playEpisode:episodeToPlay queueUpCurrent:NO at:MAX(0.0, time) autostart:YES preservingPlaybackSource:YES];
        }
        
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
    }
    else if ([self _hasBookmarks] && indexPath.section == [self _bookmarksSection])
    {
        CDBookmark* bookmark = [self.bookmarks objectAtIndex:indexPath.row];
        
        if (self.editing)
        {
            WEAK_SELF
            UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"Edit Bookmark".ls
                                                                           message:bookmark.title
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            
            [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
                textField.placeholder = @"Bookmark title".ls;
                textField.text = bookmark.title;
            }];
            
            [alert addAction:[UIAlertAction actionWithTitle:@"Save".ls
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction * action) {
                STRONG_SELF
                
                NSString* text = self.alertController.textFields.firstObject.text;
                
                [self perform:^(id sender) {
                    
                    bookmark.title = text;
                    [DMANAGER save];
                    
                    [self.tableView reloadRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:UITableViewRowAnimationFade];
                    
                } afterDelay:0.3];
                self.alertController = nil;
            }]];
            
            [alert addAction:[UIAlertAction actionWithTitle:@"Cancel".ls
                                                      style:UIAlertActionStyleCancel
                                                    handler:^(UIAlertAction * action) {
                STRONG_SELF
                self.alertController = nil;
            }]];
            [alert setModalPresentationStyle:UIModalPresentationPopover];
            UIPopoverPresentationController *popPresenter = [alert popoverPresentationController];
            UIViewController* rootViewController = [(InstacastAppDelegate*)[[UIApplication sharedApplication]delegate] getRootViewControllerDev];
            popPresenter.sourceView = [rootViewController view];
            popPresenter.sourceRect = CGRectMake([rootViewController view].center.x, [rootViewController view].center.y, 0, 0);
            popPresenter.permittedArrowDirections = 0;
            if ([ICAppearanceManager sharedManager].nightSettingMode)
            {
                alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            }
            else
            {
                alert.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            }
            self.alertController = alert;
            [self presentAlertControllerAnimated:YES completion:NULL];
        }
        else
        {
            NSTimeInterval time = bookmark.position;
            [pman seekToTime:time];
            [pman play];
            
            [tableView deselectRowAtIndexPath:indexPath animated:YES];
        }
    }
    
    else if ([self _hasUpNext] && indexPath.section == [self _upNextSection])
    {
        CDEpisode* episode = [AudioSession sharedAudioSession].playlist[indexPath.row];
        
        AudioSession* audioSession = [AudioSession sharedAudioSession];
        [audioSession playEpisode:episode];
        if ([audioSession.episode isEqual:episode]) {
            [PlaybackViewController donateUserInitiatedPlaybackOfEpisode:episode];
        }
    }
}

#pragma mark -

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
    if (scrollView != self.tableView) {
        return;
    }

    // Dismissal handling is in PlaybackViewController (iOS 11+)
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView
{
    return 1;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section
{
    if (self->chapterImagesArray.count <= 0)
    {
        return 1;
    }
    // Episode artwork at index 0, chapter images at indices 1...N
    return self->chapterImagesArray.count + 1;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath
{
    return [self _artworkSize];
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath
{
    ChapterImageCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"chapter_cell" forIndexPath:indexPath];
    cell.chapterArtwork = nil;
    cell.chapterImageView.contentMode = UIViewContentModeScaleAspectFit;

    // Index 0 is always episode/feed artwork, indices 1...N are chapter images
    if (self->chapterImagesArray.count <= 0 || indexPath.item == 0)
    {
        CDEpisode* episode = [AudioSession sharedAudioSession].episode;
        CDFeed* feed = episode.feed;
        NSURL* imageURL = (episode.imageURL) ? episode.imageURL : feed.imageURL;
        [self _setEpisodeArtworkForCell:cell collectionView:collectionView indexPath:indexPath imageURL:imageURL];
    }
    else
    {
        // Chapter images are at indices 1...N, so subtract 1 to get array index
        NSInteger chapterIndex = indexPath.item - 1;
        if (chapterIndex < self->chapterImagesArray.count && [self->chapterImagesArray objectAtIndex:chapterIndex] != nil)
        {
            ICMetadataImage* artwork = self->chapterImagesArray[chapterIndex];
            cell.chapterArtwork = artwork;
            [artwork loadPlatformImageScaleToWidth:CGRectGetWidth(self.view.bounds)*[ImageCacheManager scalingFactor] completion:^(id platformImage) {
                if (cell.chapterArtwork != artwork) {
                    return;
                }
                if (platformImage) {
                    cell.chapterImageView.image = platformImage;
                    cell.chapterArtworkZoomAvailable = YES;
                    UIColor *averageColor = [self averageColorFromImage:platformImage];
                    cell.contentView.backgroundColor = averageColor;
                } else {
                    CDEpisode* episode = [AudioSession sharedAudioSession].episode;
                    CDFeed* feed = episode.feed;
                    NSURL* imageURL = (episode.imageURL) ? episode.imageURL : feed.imageURL;
                    [self _setEpisodeArtworkForCell:cell collectionView:collectionView indexPath:indexPath imageURL:imageURL];
                }
            }];
        }
    }
    return cell;
}

- (BOOL)collectionView:(UICollectionView*)collectionView shouldSelectItemAtIndexPath:(NSIndexPath*)indexPath
{
    ChapterImageCell* cell = (ChapterImageCell*)[collectionView cellForItemAtIndexPath:indexPath];
    return cell.isChapterArtworkZoomAvailable;
}

- (void)collectionView:(UICollectionView*)collectionView didSelectItemAtIndexPath:(NSIndexPath*)indexPath
{
    [collectionView deselectItemAtIndexPath:indexPath animated:NO];
    ChapterImageCell* cell = (ChapterImageCell*)[collectionView cellForItemAtIndexPath:indexPath];
    ICMetadataImage* artwork = cell.chapterArtwork;
    UIViewController* presenter = self.navigationController;
    NSArray<ICMetadataImage*>* artworks = chapterImagesArray;
    NSInteger index = indexPath.item - 1;
    if (!cell.isChapterArtworkZoomAvailable || presenter.presentedViewController ||
        index < 0 || index >= (NSInteger)artworks.count || artworks[index] != artwork) {
        return;
    }

    NSString* episodeHash = [PlaybackManager playbackManager].playingEpisode.objectHash;
    __weak typeof(self) weakSelf = self;
    [artwork loadPlatformImageWithCompletion:^(UIImage* image) {
        PlayerInfoViewController_v5* controller = weakSelf;
        if (!controller || !image || presenter.presentedViewController || !presenter.viewIfLoaded.window ||
            ![episodeHash isEqualToString:[PlaybackManager playbackManager].playingEpisode.objectHash]) {
            return;
        }
        [controller _holdChapterArtworkPosition];
        ICChapterArtworkZoomViewController* detail = [[ICChapterArtworkZoomViewController alloc] initWithArtworks:artworks index:index image:image];
        detail.didClose = ^(ICMetadataImage* selectedArtwork) {
            PlayerInfoViewController_v5* controller = weakSelf;
            if (!controller || ![episodeHash isEqualToString:[PlaybackManager playbackManager].playingEpisode.objectHash]) {
                return;
            }
            NSUInteger selectedIndex = [controller->chapterImagesArray indexOfObjectIdenticalTo:selectedArtwork];
            if (selectedIndex != NSNotFound) {
                [controller _scrollToChapterArtworkAtIndex:selectedIndex + 1];
            }
            [controller _scheduleChapterArtworkReturn];
        };
        // Keep the player visible to UIKit so covering it doesn't reset the carousel.
        detail.modalPresentationStyle = UIModalPresentationOverFullScreen;
        detail.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        detail.modalPresentationCapturesStatusBarAppearance = YES;
        [presenter presentViewController:detail animated:YES completion:nil];
    }];
}

- (UIColor *)averageColorFromImage:(UIImage *)image {
    if (!image) return [UIColor clearColor];

    // Cache lookup by image pointer identity
    NSValue *key = [NSValue valueWithNonretainedObject:image];
    if (!self.averageColorCache) {
        self.averageColorCache = [NSMutableDictionary dictionary];
    }
    UIColor *cached = self.averageColorCache[key];
    if (cached) return cached;

    // Resize the image to a 1x1 pixel to get the average color
    unsigned char pixel[4] = {0};
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(colorSpace);
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(context);

    UIColor *color = [UIColor colorWithRed:pixel[0] / 255.0
                                     green:pixel[1] / 255.0
                                      blue:pixel[2] / 255.0
                                     alpha:1.0];
    self.averageColorCache[key] = color;
    return color;
}

- (NSInteger)_episodeArtworkCacheSizeForCollectionView:(UICollectionView*)collectionView
{
    CGFloat width = CGRectGetWidth(collectionView.bounds);
    if (width <= 0) {
        width = CGRectGetWidth(self.view.bounds);
    }
    if (width <= 0) {
        width = ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) ? 580.f : 320.f;
    }
    return (NSInteger)ceil(width);
}

- (void)_setEpisodeArtworkForCell:(ChapterImageCell*)cell collectionView:(UICollectionView*)collectionView indexPath:(NSIndexPath*)indexPath imageURL:(NSURL*)imageURL
{
    NSInteger artworkSize = [self _episodeArtworkCacheSizeForCollectionView:collectionView];
    UIImage* cachedImage = [[ImageCacheManager sharedImageCacheManager] localImageForImageURL:imageURL size:artworkSize grayscale:NO];
    if (cachedImage) {
        cell.chapterImageView.image = cachedImage;
        UIColor *averageColor = [self averageColorFromImage:cachedImage];
        cell.contentView.backgroundColor = averageColor;
        return;
    }

    UIImage* existingImage = self.image ?: self.imageView.image ?: cell.chapterImageView.image;
    if (existingImage) {
        cell.chapterImageView.image = existingImage;
        UIColor *averageColor = [self averageColorFromImage:existingImage];
        cell.contentView.backgroundColor = averageColor;
    }

    if (!imageURL) {
        return;
    }

    [[ImageCacheManager sharedImageCacheManager] imageForURL:imageURL size:artworkSize grayscale:NO sender:cell completion:^(UIImage *image) {
        if (!image) {
            return;
        }
        ChapterImageCell* currentCell = (ChapterImageCell*)[collectionView cellForItemAtIndexPath:indexPath];
        if (currentCell != cell) {
            return;
        }
        cell.chapterImageView.image = image;
        UIColor *averageColor = [self averageColorFromImage:image];
        cell.contentView.backgroundColor = averageColor;
    }];
}


- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView
{
    if (scrollView == self.chapterImagesCollection) {
        [self _holdChapterArtworkPosition];
    }
    if (scrollView == self.tableView) {
        _scrollingToChapterList = NO;
        _chapterListAnchorActive = NO;
    }
    if (scrollView == self.transcriptTextView) {
        self.transcriptAutoFollowSuspended = YES;
        if (!self.transcriptSearchActive) {
            [self _scheduleTranscriptAutoFollowResume];
        }
    }
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate
{
    if (scrollView == self.chapterImagesCollection && !decelerate) {
        [self _scheduleChapterArtworkReturn];
    }
    if (scrollView == self.transcriptTextView) {
        self.transcriptAutoFollowSuspended = YES;
        if (!decelerate && !self.transcriptSearchActive) {
            [self _scheduleTranscriptAutoFollowResume];
        }
    }
}

-(void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView
{
    if (scrollView == self.transcriptTextView) {
        self.transcriptAutoFollowSuspended = YES;
        [self _scheduleTranscriptAutoFollowResume];
        return;
    }

    if (scrollView == self.chapterImagesCollection) {
        [self _scheduleChapterArtworkReturn];
    }
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView
{
    if (scrollView == self.tableView) {
        _scrollingToChapterList = NO;
    }
    if (scrollView == self.tableView && self.pendingTranscriptShowAfterScrollToTop) {
        self.pendingTranscriptShowAfterScrollToTop = NO;
        self.transcriptVisible = YES;
        [self _applyTranscriptVisibility];
        [USER_DEFAULTS setBool:YES forKey:@"TranscriptVisiblePreference"];
        PlaybackManager* pman = [PlaybackManager playbackManager];
        [self _updateTranscriptCueForPlaybackTime:pman.time animated:NO];
        [self _focusTranscriptCueAtIndex:self.activeTranscriptCueIndex animated:NO];
    }
}

- (void)_holdChapterArtworkPosition
{
    _browsingChapterArtwork = YES;
    [_chapterArtworkReturnTimer invalidate];
    _chapterArtworkReturnTimer = nil;
}

- (void)_scheduleChapterArtworkReturn
{
    if (!_browsingChapterArtwork) {
        return;
    }
    [_chapterArtworkReturnTimer invalidate];
    __weak typeof(self) weakSelf = self;
    _chapterArtworkReturnTimer = [NSTimer scheduledTimerWithTimeInterval:30 repeats:NO block:^(NSTimer* timer) {
        [weakSelf _resumeFollowingChapterArtwork];
        [weakSelf _syncChapterImageCollectionToCurrentArtwork];
    }];
}

- (void)_resumeFollowingChapterArtwork
{
    _browsingChapterArtwork = NO;
    [_chapterArtworkReturnTimer invalidate];
    _chapterArtworkReturnTimer = nil;
}

- (void)_syncChapterImageCollectionToCurrentArtwork
{
    PlaybackManager* pman = [PlaybackManager playbackManager];
    if (!pman.movingVideo && [pman.artworks count] > 0)
    {
        self->chapterImagesArray = pman.artworks;
    }

    NSInteger collectionIndex = (pman.currentArtwork >= 0) ? pman.currentArtwork + 1 : 0;
    [self changeChapterImageIndex:collectionIndex];
}

- (void)changeChapterImageIndex:(NSUInteger)indexNumber
{
    if (_browsingChapterArtwork) {
        return;
    }
    if (self->chapterImagesArray.count <= 0)
    {
        PlaybackManager* pman = [PlaybackManager playbackManager];
        if (!pman.movingVideo && [pman.artworks count] > 0)
        {
            self->chapterImagesArray = pman.artworks;
        }
    }
    [self.chapterImagesCollection reloadData];
    [self _scrollToChapterArtworkAtIndex:indexNumber];
}

- (void)_scrollToChapterArtworkAtIndex:(NSUInteger)index
{
    // Total items = chapterImagesArray.count + 1 (episode artwork at index 0)
    if (index <= chapterImagesArray.count && self.chapterImagesCollection.dataSource &&
        CGRectGetWidth(self.chapterImagesCollection.bounds) > 0) {
        [self.chapterImagesCollection scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:index inSection:0]
                                            atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
    }
}

@end
