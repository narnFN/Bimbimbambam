%config(generator=internal)

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString * const kUnlocked   = @"bg_unlocked";
static NSString * const kUsername   = @"bg_username";
static NSString * const kNickname   = @"bg_nickname";
static NSString * const kActive     = @"bg_active";
static NSString * const kCustom     = @"bg_custom";      // [{id,name,file}]
static NSString * const kEverywhere = @"bg_everywhere";  // отладка
static NSString * const kMasterCode = @"gsgf-asde-gggg";

static BOOL gApplying = NO;
static BOOL gUnlocked = NO, gEverywhere = NO;
static NSString *gUser = nil, *gNick = nil;
static UIImage *gImage = nil;

@interface BGTextAttachment : NSTextAttachment
@end
@implementation BGTextAttachment
@end

#pragma mark - Данные

static NSUserDefaults *BGDefaults(void) { return NSUserDefaults.standardUserDefaults; }

static NSString *BGNormalize(NSString *s) {
    if (!s) return @"";
    for (NSString *mark in @[@"\u200e", @"\u200f", @"\u2066", @"\u2067", @"\u2068", @"\u2069"]) {
        s = [s stringByReplacingOccurrencesOfString:mark withString:@""];
    }
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([s hasPrefix:@"@"]) s = [s substringFromIndex:1];
    return s.lowercaseString;
}

static NSString *BGDocPath(NSString *file) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:file];
}

static NSArray<NSDictionary *> *BGPresets(void) {
    return @[ @{@"id": @"bagger",  @"name": @"Багер",   @"color": UIColor.systemRedColor},
              @{@"id": @"support", @"name": @"Саппорт", @"color": UIColor.systemBlueColor},
              @{@"id": @"drun",    @"name": @"Друн",    @"color": UIColor.systemPurpleColor} ];
}

static UIImage *BGPill(NSString *text, UIColor *color) {
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont systemFontOfSize:34 weight:UIFontWeightBold],
                            NSForegroundColorAttributeName: UIColor.whiteColor};
    CGSize t = [text sizeWithAttributes:attrs];
    CGSize size = CGSizeMake(ceil(t.width) + 32, 52);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:14] fill];
        [text drawAtPoint:CGPointMake(16, (size.height - t.height) / 2) withAttributes:attrs];
    }];
}

static UIImage *BGImageForID(NSString *bid) {
    if (!bid) return nil;
    for (NSDictionary *p in BGPresets()) {
        if ([p[@"id"] isEqualToString:bid]) return BGPill([p[@"name"] uppercaseString], p[@"color"]);
    }
    for (NSDictionary *c in [BGDefaults() arrayForKey:kCustom]) {
        if ([c[@"id"] isEqualToString:bid]) return [UIImage imageWithContentsOfFile:BGDocPath(c[@"file"])];
    }
    return nil;
}

static void BGReload(void) {
    NSUserDefaults *d = BGDefaults();
    gUnlocked = [d boolForKey:kUnlocked];
    gEverywhere = [d boolForKey:kEverywhere];
    gUser = BGNormalize([d stringForKey:kUsername]);
    gNick = BGNormalize([d stringForKey:kNickname]);
    gImage = BGImageForID([d stringForKey:kActive]);
}

#pragma mark - Отображение

// Профиль или комментарии? Идём по родительским view и контроллерам.
static BOOL BGInAllowedContext(UIView *view) {
    static NSArray *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ keys = @[@"profile", @"comment", @"userdetail", @"userhome", @"userpage"]; });

    for (UIResponder *r = view; r && ![r isKindOfClass:UIWindow.class]; r = r.nextResponder) {
        if ([r isKindOfClass:UITextField.class] || [r isKindOfClass:UITextView.class]) return NO;
        if (gEverywhere) continue;
        NSString *cls = NSStringFromClass(r.class).lowercaseString;
        for (NSString *k in keys) {
            if ([cls containsString:k]) return YES;
        }
    }
    return gEverywhere;
}

// Убирает наш бейджик (и пробел перед ним), чтобы не было дублей
static BOOL BGStrip(NSMutableAttributedString *s) {
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    [s enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, s.length) options:0
               usingBlock:^(id value, NSRange range, BOOL *stop) {
        if ([value isKindOfClass:BGTextAttachment.class]) [ranges addObject:[NSValue valueWithRange:range]];
    }];
    for (NSValue *v in ranges.reverseObjectEnumerator) {
        NSRange r = v.rangeValue;
        if (r.location > 0 && [s.string characterAtIndex:r.location - 1] == 0x00A0) {
            r.location--;
            r.length++;
        }
        [s deleteCharactersInRange:r];
    }
    return ranges.count > 0;
}

static void BGApply(UILabel *label) {
    if (gApplying || !NSThread.isMainThread || label.attributedText.length == 0) return;

    NSMutableAttributedString *s = [label.attributedText mutableCopy];
    BOOL had = BGStrip(s);

    BOOL should = NO;
    if (gUnlocked && gImage && s.length > 0) {
        NSString *t = BGNormalize(s.string);
        BOOL match = (gUser.length && [t isEqualToString:gUser]) ||
                     (gNick.length && [t isEqualToString:gNick]);
        should = match && BGInAllowedContext(label);
    }
    if (!should && !had) return;

    if (should) {
        NSMutableDictionary *attrs = [[s attributesAtIndex:s.length - 1 effectiveRange:NULL] mutableCopy];
        [attrs removeObjectForKey:NSAttachmentAttributeName];
        [attrs removeObjectForKey:NSLinkAttributeName];
        UIFont *font = attrs[NSFontAttributeName] ?: label.font;

        CGFloat h = round(font.lineHeight * 0.85);
        CGFloat w = h * gImage.size.width / MAX(gImage.size.height, 1);
        BGTextAttachment *att = [BGTextAttachment new];
        att.image = gImage;
        att.bounds = CGRectMake(0, (font.capHeight - h) / 2, w, h);

        [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u00A0" attributes:attrs]];
        NSMutableAttributedString *a = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
        [a addAttributes:attrs range:NSMakeRange(0, a.length)];
        [s appendAttributedString:a];

        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.75;
    }

    gApplying = YES;
    label.attributedText = s;
    gApplying = NO;
}

static NSArray<UIWindow *> *BGWindows(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) [all addObjectsFromArray:((UIWindowScene *)scene).windows];
    }
    if (!all.count) [all addObjectsFromArray:UIApplication.sharedApplication.windows];
    return all;
}

static void BGRefreshView(UIView *v) {
    if ([v isKindOfClass:UILabel.class]) BGApply((UILabel *)v);
    for (UIView *sub in v.subviews) BGRefreshView(sub);
}

static void BGRefreshAll(void) {
    BGReload();
    for (UIWindow *w in BGWindows()) BGRefreshView(w);
}

%hook UILabel

- (void)setText:(NSString *)text {
    %orig;
    BGApply(self);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig;
    BGApply(self);
}

// setText часто вызывается до того, как label попал в иерархию
- (void)didMoveToWindow {
    %orig;
    if ([self isKindOfClass:UILabel.class] && self.window) BGApply(self);
}

%end

#pragma mark - Меню

@interface BGMenuController : UITableViewController <UITextFieldDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UITextField *codeField;
@property (nonatomic, strong) UITextField *userField;
@property (nonatomic, strong) UITextField *nickField;
@property (nonatomic, copy) NSString *pendingName;
@end

@implementation BGMenuController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder text:(NSString *)text {
    UITextField *f = [UITextField new];
    f.placeholder = placeholder;
    f.text = text;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.returnKeyType = UIReturnKeyDone;
    f.delegate = self;
    return f;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Бейджики";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    self.codeField = [self fieldWithPlaceholder:@"XXXX-XXXX-XXXX" text:nil];
    self.userField = [self fieldWithPlaceholder:@"@username" text:[BGDefaults() stringForKey:kUsername]];
    self.nickField = [self fieldWithPlaceholder:@"Никнейм (необязательно)" text:[BGDefaults() stringForKey:kNickname]];
    [self.userField addTarget:self action:@selector(namesChanged) forControlEvents:UIControlEventEditingChanged];
    [self.nickField addTarget:self action:@selector(namesChanged) forControlEvents:UIControlEventEditingChanged];
}

- (void)namesChanged {
    [BGDefaults() setObject:self.userField.text ?: @"" forKey:kUsername];
    [BGDefaults() setObject:self.nickField.text ?: @"" forKey:kNickname];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field {
    [field resignFirstResponder];
    return YES;
}

- (void)close {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:^{ BGRefreshAll(); }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.navigationController.isBeingDismissed) BGRefreshAll();
}

- (void)alert:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSArray<NSDictionary *> *)badges {
    NSMutableArray *list = [NSMutableArray arrayWithObject:@{@"name": @"Без бейджика"}];
    [list addObjectsFromArray:BGPresets()];
    [list addObjectsFromArray:[BGDefaults() arrayForKey:kCustom] ?: @[]];
    return list;
}

// Секции: 0 промокод, 1 имя, 2 бейджики, 3 действия
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    return [BGDefaults() boolForKey:kUnlocked] ? 4 : 1;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    if (section == 2) return self.badges.count;
    if (section == 3) return 3;
    return 2;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    return @[@"Промокод", @"Мой аккаунт TikTok", @"Активный бейджик", @"Настройки"][section];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];

    UITextField *field = nil;
    if (ip.section == 0 && ip.row == 0) field = self.codeField;
    if (ip.section == 1) field = ip.row == 0 ? self.userField : self.nickField;
    if (field) {
        field.frame = CGRectInset(cell.contentView.bounds, 16, 0);
        field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [cell.contentView addSubview:field];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    if (ip.section == 0) {
        cell.textLabel.text = @"Активировать";
        cell.textLabel.textColor = UIColor.systemBlueColor;
    } else if (ip.section == 2) {
        NSDictionary *b = self.badges[ip.row];
        cell.textLabel.text = b[@"name"];
        UIImage *img = BGImageForID(b[@"id"]);
        if (img) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.frame = CGRectMake(0, 0, 90, 26);
            cell.accessoryView = iv;
        }
        NSString *active = [BGDefaults() stringForKey:kActive];
        BOOL selected = (!active && !b[@"id"]) || [active isEqualToString:b[@"id"]];
        cell.imageView.image = [UIImage systemImageNamed:selected ? @"checkmark.circle.fill" : @"circle"];
    } else if (ip.row == 0) {
        cell.textLabel.text = @"Создать свой бейджик";
        cell.textLabel.textColor = UIColor.systemBlueColor;
    } else if (ip.row == 1) {
        cell.textLabel.text = @"Показывать на всех экранах";
        UISwitch *sw = [UISwitch new];
        sw.on = [BGDefaults() boolForKey:kEverywhere];
        [sw addTarget:self action:@selector(everywhereChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"Заблокировать доступ";
        cell.textLabel.textColor = UIColor.systemRedColor;
    }
    return cell;
}

- (void)everywhereChanged:(UISwitch *)sw {
    [BGDefaults() setBool:sw.on forKey:kEverywhere];
    BGRefreshAll();
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];

    if (ip.section == 0 && ip.row == 1) {
        [self activate];
    } else if (ip.section == 2) {
        NSString *bid = self.badges[ip.row][@"id"];
        if (bid) [BGDefaults() setObject:bid forKey:kActive];
        else [BGDefaults() removeObjectForKey:kActive];
        BGRefreshAll();
        [tv reloadData];
    } else if (ip.section == 3 && ip.row == 0) {
        [self createBadge];
    } else if (ip.section == 3 && ip.row == 2) {
        [BGDefaults() setBool:NO forKey:kUnlocked];
        BGRefreshAll();
        [tv reloadData];
    }
}

- (void)activate {
    NSString *code = [[self.codeField.text ?: @"" stringByTrimmingCharactersInSet:
                       NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    NSPredicate *format = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[a-z0-9]{4}-[a-z0-9]{4}-[a-z0-9]{4}"];
    if (![format evaluateWithObject:code]) { [self alert:@"Формат: XXXX-XXXX-XXXX"]; return; }
    if (![code isEqualToString:kMasterCode]) { [self alert:@"Неверный промокод"]; return; }

    [BGDefaults() setBool:YES forKey:kUnlocked];
    self.codeField.text = nil;
    [self.view endEditing:YES];
    BGRefreshAll();
    [self.tableView reloadData];
    [self alert:@"Доступ открыт"];
}

- (void)createBadge {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Новый бейджик" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"Название"; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Выбрать картинку" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *name = weakAlert.textFields.firstObject.text;
        self.pendingName = name.length ? name : @"Мой бейджик";
        UIImagePickerController *picker = [UIImagePickerController new];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info {
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!img || img.size.width <= 0 || img.size.height <= 0) return;

        CGFloat scale = MIN(1.0, 160.0 / MAX(img.size.width, img.size.height));
        CGSize size = CGSizeMake(img.size.width * scale, img.size.height * scale);
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat new];
        fmt.scale = 1;
        fmt.opaque = NO;
        UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
        NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [img drawInRect:(CGRect){CGPointZero, size}];
        }];

        NSString *bid = NSUUID.UUID.UUIDString;
        NSString *file = [NSString stringWithFormat:@"badge_%@.png", bid];
        if (![png writeToFile:BGDocPath(file) atomically:YES]) { [self alert:@"Не удалось сохранить"]; return; }

        NSMutableArray *list = [[BGDefaults() arrayForKey:kCustom] mutableCopy] ?: [NSMutableArray array];
        [list addObject:@{@"id": bid, @"name": self.pendingName, @"file": file}];
        [BGDefaults() setObject:list forKey:kCustom];
        [BGDefaults() setObject:bid forKey:kActive];
        BGRefreshAll();
        [self.tableView reloadData];
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

// Свайп для удаления своих бейджиков
- (BOOL)tableView:(UITableView *)tv canEditRowAtIndexPath:(NSIndexPath *)ip {
    return ip.section == 2 && self.badges[ip.row][@"file"] != nil;
}

- (void)tableView:(UITableView *)tv commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSDictionary *b = self.badges[ip.row];
    NSMutableArray *list = [[BGDefaults() arrayForKey:kCustom] mutableCopy];
    [list removeObject:b];
    [BGDefaults() setObject:list forKey:kCustom];
    [NSFileManager.defaultManager removeItemAtPath:BGDocPath(b[@"file"]) error:nil];
    if ([[BGDefaults() stringForKey:kActive] isEqualToString:b[@"id"]]) [BGDefaults() removeObjectForKey:kActive];
    BGRefreshAll();
    [tv reloadData];
}

@end

#pragma mark - Открытие меню

// Самый верхний контроллер среди всех окон (окна клавиатуры пропускаем)
static UIViewController *BGTopController(void) {
    UIWindow *best = nil;
    for (UIWindow *w in BGWindows()) {
        NSString *cls = NSStringFromClass(w.class);
        if (w.hidden || w.alpha < 0.01 || !w.rootViewController ||
            [cls containsString:@"Keyboard"] || [cls containsString:@"TextEffects"]) continue;
        if (!best || w.windowLevel > best.windowLevel ||
            (w.windowLevel == best.windowLevel && w.isKeyWindow)) best = w;
    }
    UIViewController *top = best.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    return top;
}

static void BGOpenMenu(void) {
    UIViewController *top = BGTopController();
    if (!top || [top isKindOfClass:UIAlertController.class] ||
        [top isKindOfClass:UIImagePickerController.class]) return;
    if ([top isKindOfClass:UINavigationController.class] &&
        [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:BGMenuController.class]) return;

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[BGMenuController new]];
    [top presentViewController:nav animated:YES completion:nil];
}

@interface BGEntry : NSObject
+ (instancetype)shared;
- (void)open;
@end

@implementation BGEntry
+ (instancetype)shared {
    static BGEntry *e;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ e = [BGEntry new]; });
    return e;
}
- (void)open { BGOpenMenu(); }
@end

#pragma mark - Пункт в настройках TikTok

static const CGFloat kRowHeight = 52, kRowSpace = 64;
static char kRowKey, kInsetKey;

static BOOL BGIsSettingsTitle(NSString *text) {
    NSString *t = [[text ?: @"" stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    return [@[@"настройки и конфиденциальность", @"настройки и приватность",
              @"settings and privacy", @"settings & privacy"] containsObject:t];
}

// У TikTok своя шапка: ищем заголовок по центру в верхней части экрана.
// Проверка позиции нужна, чтобы не спутать с пунктом бокового меню профиля.
static BOOL BGHasHeaderLabel(UIView *view) {
    if (view.hidden) return NO;
    if ([view isKindOfClass:UILabel.class] && view.window && BGIsSettingsTitle(((UILabel *)view).text)) {
        CGRect r = [view convertRect:view.bounds toView:nil];
        if (CGRectGetMidY(r) < 130 && fabs(CGRectGetMidX(r) - CGRectGetMidX(view.window.bounds)) < 40) return YES;
    }
    if ([view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class]) return NO;
    for (UIView *sub in view.subviews) {
        if (BGHasHeaderLabel(sub)) return YES;
    }
    return NO;
}

static BOOL BGIsSettingsClass(UIViewController *vc) {
    for (NSString *name in @[@"TTKSettingsViewController", @"AWESettingsViewController", @"AWESettingBaseViewController"]) {
        Class c = NSClassFromString(name);
        if (c && [vc isKindOfClass:c]) return YES;
    }
    return NO;
}

static BOOL BGIsSettingsScreen(UIViewController *vc) {
    if ([vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class] ||
        [vc isKindOfClass:UIPageViewController.class] || [vc isKindOfClass:BGMenuController.class]) return NO;

    if (BGIsSettingsTitle(vc.title) || BGIsSettingsTitle(vc.navigationItem.title) || BGHasHeaderLabel(vc.view)) return YES;
    if (!BGIsSettingsClass(vc)) return NO;

    // Базовый класс есть и у подразделов: берём только первый экран настроек в стеке
    NSArray *stack = vc.navigationController.viewControllers;
    NSUInteger index = [stack indexOfObject:vc];
    if (index != NSNotFound) {
        for (NSUInteger i = 0; i < index; i++) {
            if (BGIsSettingsClass(stack[i])) return NO;
        }
    }
    return YES;
}

// Самый большой вертикальный список на экране
static void BGFindList(UIView *view, UIScrollView **best) {
    if (view.hidden) return;
    if (([view isKindOfClass:UITableView.class] || [view isKindOfClass:UICollectionView.class]) &&
        ((UIScrollView *)view).contentSize.width <= view.bounds.size.width + 1) {
        CGFloat area = view.bounds.size.width * view.bounds.size.height;
        if (area > (*best).bounds.size.width * (*best).bounds.size.height) *best = (UIScrollView *)view;
    }
    for (UIView *sub in view.subviews) BGFindList(sub, best);
}

static void BGInsertRow(UIViewController *vc) {
    if (!vc.viewIfLoaded.window || !BGIsSettingsScreen(vc)) return;

    UIScrollView *list = nil;
    BGFindList(vc.view, &list);
    if (!list || list.bounds.size.width < 200) return;

    UIButton *row = objc_getAssociatedObject(list, &kRowKey);
    if (!row) {
        row = [UIButton buttonWithType:UIButtonTypeSystem];
        row.frame = CGRectMake(16, -kRowSpace + 6, list.bounds.size.width - 32, kRowHeight);
        row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        row.backgroundColor = UIColor.secondarySystemBackgroundColor;
        row.layer.cornerRadius = 10;
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        row.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 16);
        row.titleEdgeInsets = UIEdgeInsetsMake(0, 12, 0, -12);
        row.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        row.tintColor = UIColor.labelColor;
        [row setImage:[UIImage systemImageNamed:@"rosette"] forState:UIControlStateNormal];
        [row setTitle:@"Настройки бейджиков" forState:UIControlStateNormal];
        [row addTarget:BGEntry.shared action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
        [list addSubview:row];
        objc_setAssociatedObject(list, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(list, &kInsetKey, @(list.contentInset.top + kRowSpace), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // TikTok может сбросить отступ после загрузки списка, тогда возвращаем
    CGFloat target = [objc_getAssociatedObject(list, &kInsetKey) doubleValue];
    if (list.contentInset.top < target) {
        BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
        UIEdgeInsets inset = list.contentInset;
        inset.top = target;
        list.contentInset = inset;
        if (atTop) list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
    }
    [list bringSubviewToFront:row];
}

%hook UIViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    BGInsertRow(self);
    // Список может подгрузиться позже
    __weak UIViewController *weakSelf = self;
    for (NSNumber *delay in @[@0.3, @1.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            UIViewController *vc = weakSelf;
            if (vc) BGInsertRow(vc);
        });
    }
}

%end

#pragma mark - Резерв: встряхивание

%hook UIWindow

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && [self isKindOfClass:UIWindow.class]) BGOpenMenu();
}

%end

#pragma mark - Проверка загрузки

static UIWindow *gTestWindow = nil;

static void BGShowLoadedAlert(void) {
    NSMutableString *info = [NSMutableString stringWithString:@"Сборка: тест 2\n"];
    for (NSString *name in @[@"TTKSettingsViewController", @"AWESettingsViewController", @"AWESettingBaseViewController"]) {
        [info appendFormat:@"%@: %@\n", name, NSClassFromString(name) ? @"есть" : @"нет"];
    }

    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Твик загружен!" message:info
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Открыть меню" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        gTestWindow.hidden = YES;
        gTestWindow = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ BGOpenMenu(); });
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
        gTestWindow.hidden = YES;
        gTestWindow = nil;
    }]];

    [BGTopController() presentViewController:a animated:YES completion:nil];

    // Если TikTok не дал показать алерт, показываем его в своём окне
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (a.viewIfLoaded.window) return;
        [a.presentingViewController dismissViewControllerAnimated:NO completion:nil];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class]) {
                gTestWindow = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
                break;
            }
        }
        if (!gTestWindow) gTestWindow = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        gTestWindow.windowLevel = UIWindowLevelAlert + 100;
        gTestWindow.rootViewController = [UIViewController new];
        [gTestWindow makeKeyAndVisible];
        dispatch_async(dispatch_get_main_queue(), ^{
            [gTestWindow.rootViewController presentViewController:a animated:YES completion:nil];
        });
    });
}

%ctor {
    NSLog(@"[TikTokBadges] dylib loaded");
    %init;
    // UIKit трогаем только на главном потоке, после старта приложения
    dispatch_async(dispatch_get_main_queue(), ^{ BGReload(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ BGShowLoadedAlert(); });
}
