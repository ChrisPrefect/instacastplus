//
//  ChapterImageCell.h
//  Instacast
//
//  Created by Devendra Kamal on 04/08/24.
//  Copyright © 2024 Vemedio. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class ICMetadataImage;

@interface ChapterImageCell : UICollectionViewCell

@property (nonatomic, weak) IBOutlet UIImageView* chapterImageView;
@property (nonatomic, strong, nullable) ICMetadataImage* chapterArtwork;
@property (nonatomic, getter=isChapterArtworkZoomAvailable) BOOL chapterArtworkZoomAvailable;

@end

NS_ASSUME_NONNULL_END
