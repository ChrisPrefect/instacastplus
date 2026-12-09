//
//  ChapterImageCell.m
//  Instacast
//
//  Created by Devendra Kamal on 04/08/24.
//  Copyright © 2024 Vemedio. All rights reserved.
//

#import "ChapterImageCell.h"

@interface ChapterImageCell ()
@property (nonatomic, strong) UIImageView* zoomIndicator;
@end

@implementation ChapterImageCell

- (void)awakeFromNib
{
    [super awakeFromNib];

    UIImageSymbolConfiguration* configuration = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIImage* icon = [UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right" withConfiguration:configuration];
    self.zoomIndicator = [[UIImageView alloc] initWithImage:icon];
    self.zoomIndicator.translatesAutoresizingMaskIntoConstraints = NO;
    self.zoomIndicator.contentMode = UIViewContentModeCenter;
    self.zoomIndicator.tintColor = UIColor.whiteColor;
    self.zoomIndicator.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    self.zoomIndicator.layer.cornerRadius = 18;
    self.zoomIndicator.hidden = YES;
    [self.contentView addSubview:self.zoomIndicator];
    [NSLayoutConstraint activateConstraints:@[
        [self.zoomIndicator.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
        [self.zoomIndicator.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12],
        [self.zoomIndicator.widthAnchor constraintEqualToConstant:36],
        [self.zoomIndicator.heightAnchor constraintEqualToConstant:36],
    ]];
}

- (void)prepareForReuse
{
    [super prepareForReuse];
    self.chapterArtwork = nil;
}

- (void)setChapterArtwork:(ICMetadataImage*)chapterArtwork
{
    _chapterArtwork = chapterArtwork;
    self.chapterArtworkZoomAvailable = NO;
}

- (void)setChapterArtworkZoomAvailable:(BOOL)available
{
    _chapterArtworkZoomAvailable = available;
    self.zoomIndicator.hidden = !available;
    self.isAccessibilityElement = available;
    self.accessibilityTraits = available ? UIAccessibilityTraitButton : UIAccessibilityTraitNone;
    self.accessibilityLabel = available ? @"Enlarge Chapter Artwork".ls : nil;
}

@end
