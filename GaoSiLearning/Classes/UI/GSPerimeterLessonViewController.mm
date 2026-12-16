#import "GSPerimeterLessonViewController.h"
#import "GSAPIClient.h"
#include <cmath>

static NSString *GSText(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static NSDictionary *GSDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSArray<NSDictionary *> *GSRows(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    return [value filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id row, NSDictionary *bindings) {
        return [row isKindOfClass:NSDictionary.class];
    }]];
}

static CGFloat GSNumber(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    double number = [value doubleValue];
    return std::isfinite(number) ? number : 0;
}

static UIColor *GSDrawingColor(NSString *text) {
    unsigned int hex = 0;
    NSScanner *scanner = [NSScanner scannerWithString:text.length == 7 ? [text substringFromIndex:1] : @""];
    if (![text hasPrefix:@"#"] || ![scanner scanHexInt:&hex] || !scanner.isAtEnd) return UIColor.systemBlueColor;
    return [UIColor colorWithRed:((hex >> 16) & 255) / 255.0 green:((hex >> 8) & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:1];
}

@interface GSPerimeterDiagram : UIView
@property (nonatomic) CGSize logicalSize;
@property (nonatomic, copy) NSArray<NSDictionary *> *shapes;
@end

@implementation GSPerimeterDiagram
- (void)drawRect:(CGRect)rect {
    CGSize size = self.logicalSize;
    if (size.width <= 0 || size.height <= 0) return;
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context) return;
    CGFloat ratio = MIN(CGRectGetWidth(self.bounds) / size.width, CGRectGetHeight(self.bounds) / size.height);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, (CGRectGetWidth(self.bounds) - size.width * ratio) / 2, (CGRectGetHeight(self.bounds) - size.height * ratio) / 2);
    CGContextScaleCTM(context, ratio, ratio);
    for (NSDictionary *shape in self.shapes) {
        NSString *kind = GSText(shape[@"kind"]);
        UIBezierPath *path;
        if ([kind isEqualToString:@"line"]) {
            path = [UIBezierPath bezierPath];
            [path moveToPoint:CGPointMake(GSNumber(shape[@"x1"]), GSNumber(shape[@"y1"]))];
            [path addLineToPoint:CGPointMake(GSNumber(shape[@"x2"]), GSNumber(shape[@"y2"]))];
        } else if ([kind isEqualToString:@"rect"]) {
            path = [UIBezierPath bezierPathWithRect:CGRectMake(GSNumber(shape[@"x"]), GSNumber(shape[@"y"]),
                MAX(0, GSNumber(shape[@"width"])), MAX(0, GSNumber(shape[@"height"])))];
        } else if ([kind isEqualToString:@"circle"]) {
            CGFloat radius = MAX(0, GSNumber(shape[@"r"]));
            path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(GSNumber(shape[@"cx"]) - radius,
                GSNumber(shape[@"cy"]) - radius, radius * 2, radius * 2)];
        } else continue;
        NSString *fill = GSText(shape[@"fill"]);
        if (fill.length > 0) {
            [GSDrawingColor(fill) setFill];
            [path fill];
        }
        [GSDrawingColor(GSText(shape[@"stroke"])) setStroke];
        path.lineWidth = MAX(1, MIN(12, GSNumber(shape[@"strokeWidth"])));
        [path stroke];
    }
    CGContextRestoreGState(context);
}
@end

@interface GSPerimeterLessonViewController ()
@property (nonatomic, copy) NSString *questionId;
@property (nonatomic, copy) NSArray<NSDictionary *> *lessons;
@property (nonatomic, copy) NSDictionary *lesson;
@property (nonatomic, strong) UIStackView *bodyStack;
@property (nonatomic, strong) UIStackView *retestStack;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UILabel *caption;
@property (nonatomic, strong) UILabel *progress;
@property (nonatomic, strong) UILabel *feedback;
@property (nonatomic, strong) UITextView *answer;
@property (nonatomic, strong) UITextView *reason;
@property (nonatomic, strong) GSPerimeterDiagram *diagram;
@property (nonatomic, strong) UIButton *previousButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic) NSInteger step;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL submitting;
@end

@implementation GSPerimeterLessonViewController

- (instancetype)initWithQuestionId:(NSString *)questionId {
    if ((self = [super initWithNibName:nil bundle:nil])) _questionId = [questionId copy];
    return self;
}

- (UILabel *)label:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"错题分步图解";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.scroll = [[UIScrollView alloc] init];
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:self.scroll];
    self.bodyStack = [[UIStackView alloc] init];
    self.bodyStack.axis = UILayoutConstraintAxisVertical;
    self.bodyStack.spacing = 12;
    self.bodyStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:self.bodyStack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [self.scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [self.scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [self.scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.bodyStack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:18],
        [self.bodyStack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-20],
        [self.bodyStack.leadingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.leadingAnchor constant:18],
        [self.bodyStack.trailingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.trailingAnchor constant:-18],
        [self.bodyStack.widthAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.widthAnchor constant:-36],
    ]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [self reloadLessons];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)keyboardChanged:(NSNotification *)notice {
    CGRect keyboard = [notice.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect scrollFrame = [self.scroll convertRect:self.scroll.bounds toView:nil];
    CGRect intersection = CGRectIntersection(keyboard, scrollFrame);
    CGFloat inset = CGRectIsNull(intersection) ? 0 : CGRectGetHeight(intersection);
    self.scroll.contentInset = UIEdgeInsetsMake(0, 0, inset, 0);
    self.scroll.verticalScrollIndicatorInsets = self.scroll.contentInset;
}

- (void)clearStack:(UIStackView *)stack {
    for (UIView *view in stack.arrangedSubviews) {
        [stack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
}

- (void)showStatus:(NSString *)text retry:(BOOL)retry {
    [self clearStack:self.bodyStack];
    [self.bodyStack addArrangedSubview:[self label:text]];
    if (retry) [self.bodyStack addArrangedSubview:[self button:@"重新加载" action:@selector(reloadLessons)]];
}

- (void)reloadLessons {
    if (self.loading) return;
    self.loading = YES;
    [self showStatus:@"正在读取老师发布的图解…" retry:NO];
    __weak GSPerimeterLessonViewController *weakSelf = self;
    [[GSAPIClient sharedClient] fetchPerimeterLessonsForQuestion:self.questionId completion:^(NSDictionary *result, NSString *error) {
        GSPerimeterLessonViewController *controller = weakSelf;
        if (!controller) return;
        controller.loading = NO;
        controller.lessons = GSRows(result[@"lessons"]);
        if (controller.lessons.count) [controller openLesson:controller.lessons.lastObject];
        else [controller showStatus:error ?: @"本题暂无已审核的分步图解。" retry:YES];
    }];
}

- (void)openLesson:(NSDictionary *)lesson {
    if (self.loading || self.submitting) return;
    if (GSRows(lesson[@"frames"]).count == 0) {
        [self showStatus:@"讲解步骤无法读取。" retry:YES];
        return;
    }
    self.loading = YES;
    [self showStatus:@"正在打开图解…" retry:NO];
    __weak GSPerimeterLessonViewController *weakSelf = self;
    [[GSAPIClient sharedClient] viewPerimeterLesson:GSText(lesson[@"id"]) question:self.questionId completion:^(NSDictionary *result, NSString *error) {
        GSPerimeterLessonViewController *controller = weakSelf;
        if (!controller) return;
        controller.loading = NO;
        if (error) [controller showStatus:error retry:YES];
        else {
            controller.lesson = lesson;
            controller.step = 0;
            [controller buildLesson];
        }
    }];
}

- (void)chooseLesson {
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:@"选择分步图解" message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSDictionary *lesson in self.lessons) {
        [picker addAction:[UIAlertAction actionWithTitle:GSText(lesson[@"title"]) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self openLesson:lesson];
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)buildLesson {
    [self clearStack:self.bodyStack];
    [self.bodyStack addArrangedSubview:[self label:GSText(self.lesson[@"title"])]];
    if (self.lessons.count > 1) [self.bodyStack addArrangedSubview:[self button:@"选择其他讲解" action:@selector(chooseLesson)]];
    self.progress = [self label:@""];
    self.caption = [self label:@""];
    self.diagram = [[GSPerimeterDiagram alloc] init];
    self.diagram.backgroundColor = UIColor.systemBackgroundColor;
    NSDictionary *canvas = GSDictionary(self.lesson[@"canvas"]);
    self.diagram.logicalSize = CGSizeMake(GSNumber(canvas[@"width"]), GSNumber(canvas[@"height"]));
    [self.diagram.heightAnchor constraintEqualToConstant:185].active = YES;
    self.previousButton = [self button:@"上一步" action:@selector(previousStep)];
    self.nextButton = [self button:@"下一步" action:@selector(nextStep)];
    UIStackView *navigation = [[UIStackView alloc] initWithArrangedSubviews:@[self.previousButton, self.nextButton]];
    navigation.distribution = UIStackViewDistributionFillEqually;
    for (UIView *view in @[self.progress, self.diagram, self.caption, navigation]) [self.bodyStack addArrangedSubview:view];
    NSString *hint = GSText(self.lesson[@"lessonHint"]);
    if (hint.length) [self.bodyStack addArrangedSubview:[self label:[@"老师提示：" stringByAppendingString:hint]]];
    self.retestStack = [[UIStackView alloc] init];
    self.retestStack.axis = UILayoutConstraintAxisVertical;
    self.retestStack.spacing = 8;
    [self.bodyStack addArrangedSubview:self.retestStack];
    NSDictionary *retest = GSDictionary(self.lesson[@"retest"]);
    [self showRetest:GSDictionary(retest[@"attempt"])];
    [self showStep];
}

- (void)previousStep { self.step -= 1; [self showStep]; }
- (void)nextStep { self.step += 1; [self showStep]; }

- (void)showStep {
    NSArray<NSDictionary *> *frames = GSRows(self.lesson[@"frames"]);
    if (frames.count == 0) return;
    self.step = MAX(0, MIN(self.step, (NSInteger)frames.count - 1));
    NSDictionary *frame = frames[(NSUInteger)self.step];
    self.progress.text = [NSString stringWithFormat:@"第 %ld / %lu 步", (long)self.step + 1, (unsigned long)frames.count];
    self.caption.text = GSText(frame[@"caption"]);
    self.diagram.shapes = GSRows(frame[@"shapes"]);
    [self.diagram setNeedsDisplay];
    self.previousButton.enabled = self.step > 0;
    self.nextButton.enabled = self.step + 1 < (NSInteger)frames.count;
}

- (UITextView *)answerField:(NSString *)label {
    [self.retestStack addArrangedSubview:[self label:label]];
    UITextView *field = [[UITextView alloc] init];
    field.accessibilityLabel = label;
    field.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    field.adjustsFontForContentSizeCategory = YES;
    field.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [field.heightAnchor constraintEqualToConstant:84].active = YES;
    [self.retestStack addArrangedSubview:field];
    return field;
}

- (void)showRetest:(NSDictionary *)attempt {
    [self clearStack:self.retestStack];
    [self.retestStack addArrangedSubview:[self label:@"独立复测"]];
    if (attempt.count) {
        [self.retestStack addArrangedSubview:[self label:[NSString stringWithFormat:@"首次答案：%@\n理由：%@", GSText(attempt[@"answerText"]), GSText(attempt[@"reasoning"])]]];
        NSDictionary *review = GSDictionary(attempt[@"review"]);
        NSString *result = review.count ? [NSString stringWithFormat:@"老师复核：%@\n%@", GSText(review[@"result"]), GSText(review[@"note"])] : @"已提交，等待老师复核。";
        [self.retestStack addArrangedSubview:[self label:result]];
        return;
    }
    NSDictionary *retest = GSDictionary(self.lesson[@"retest"]);
    NSString *stem = GSText(retest[@"stem"]);
    if (!stem.length) {
        [self.retestStack addArrangedSubview:[self label:[NSString stringWithFormat:@"复测将于 %@ 开放。", GSText(retest[@"availableOn"])]]];
        return;
    }
    [self.retestStack addArrangedSubview:[self label:stem]];
    self.answer = [self answerField:@"我的答案"];
    self.reason = [self answerField:@"我的理由"];
    self.feedback = [self label:@""];
    [self.retestStack addArrangedSubview:self.feedback];
    [self.retestStack addArrangedSubview:[self button:@"提交首次复测" action:@selector(submitRetest:)]];
}

- (void)submitRetest:(UIButton *)button {
    if (self.submitting) return;
    NSCharacterSet *spaces = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *answer = [self.answer.text stringByTrimmingCharactersInSet:spaces];
    NSString *reason = [self.reason.text stringByTrimmingCharactersInSet:spaces];
    if (answer.length == 0 || reason.length == 0 || answer.length > 2000 || reason.length > 2000) {
        self.feedback.text = @"请填写答案和理由，每项最多 2000 字。";
        return;
    }
    self.submitting = YES;
    button.enabled = NO;
    self.feedback.text = @"正在提交…";
    [self.view endEditing:YES];
    __weak GSPerimeterLessonViewController *weakSelf = self;
    [[GSAPIClient sharedClient] submitPerimeterRetest:GSText(self.lesson[@"id"]) question:self.questionId answer:answer reasoning:reason completion:^(NSDictionary *result, NSString *error) {
        GSPerimeterLessonViewController *controller = weakSelf;
        if (!controller) return;
        controller.submitting = NO;
        NSDictionary *attempt = GSDictionary(result[@"attempt"]);
        if (attempt.count) [controller showRetest:attempt];
        else {
            button.enabled = YES;
            controller.feedback.text = error ?: @"暂时无法确认提交结果，请稍后重试。";
        }
    }];
}
@end
