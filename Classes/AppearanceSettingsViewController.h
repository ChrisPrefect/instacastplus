//
//  AppearanceSettingsViewController.h
//  Instacast
//

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, ColorPickerTarget) {
    ColorPickerTargetPlayer,
    ColorPickerTargetInterface,
    ColorPickerTargetWidget,
    ColorPickerTargetUnplayedBadge
};

@interface AppearanceSettingsViewController : UITableViewController<UIColorPickerViewControllerDelegate>
{
    NSArray* appIconsArray;
    NSArray* appIconNamesArray;
    UIColor* selectedThemeColor;
    UIColor* selectedPlayerColor;
    UIColor* selectedWidgetColor;
    ColorPickerTarget colorPickerTarget;
}

+ (AppearanceSettingsViewController*) viewController;

@end
