//
//  ChapterImageCell.m
//  Instacast
//
//  Created by Devendra Kamal on 04/08/24.
//  Copyright © 2024 Vemedio. All rights reserved.
//

#import "ChapterImageCell.h"

@implementation ChapterImageCell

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
    self.isAccessibilityElement = available;
    self.accessibilityTraits = available ? UIAccessibilityTraitButton : UIAccessibilityTraitNone;
    self.accessibilityLabel = available ? @"Enlarge Chapter Artwork".ls : nil;
}

@end
