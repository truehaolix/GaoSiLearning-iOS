#import <Foundation/Foundation.h>
#import "GSModels.h"

NS_ASSUME_NONNULL_BEGIN

typedef void(^GSLoginCompletion)(GSUser * _Nullable user, NSString * _Nullable error);
typedef void(^GSQuestionsCompletion)(NSArray<GSWrongQuestion *> * _Nullable questions, NSString * _Nullable error);
typedef void(^GSBatchUploadCompletion)(BOOL success, NSInteger uploadedCount, NSString * _Nullable error);
typedef void(^GSSimilarQuestionsCompletion)(NSArray<GSSimilarQuestion *> * _Nullable questions, NSString * _Nullable error);
typedef void(^GSPerimeterResultCompletion)(NSDictionary * _Nullable result, NSString * _Nullable error);
FOUNDATION_EXPORT NSNotificationName const GSAuthenticationExpiredNotification;

@interface GSAPIClient : NSObject

+ (instancetype)sharedClient;

/// 登录认证接口
- (void)loginWithUsername:(NSString *)username
                 password:(NSString *)password
                     role:(NSString *)role
               completion:(GSLoginCompletion)completion;

/// 注销服务端 Cookie 会话并清理本地身份。
- (void)logoutWithCompletion:(void(^)(void))completion;

/// 查询错题列表 (支持学科过滤)
- (void)fetchWrongQuestionsForStudent:(NSString *)studentId
                              subject:(nullable NSString *)subject
                           completion:(GSQuestionsCompletion)completion;

- (void)fetchPerimeterLessonsForQuestion:(NSString *)questionId completion:(GSPerimeterResultCompletion)completion;
- (void)viewPerimeterLesson:(NSString *)lessonId question:(NSString *)questionId completion:(GSPerimeterResultCompletion)completion;
- (void)submitPerimeterRetest:(NSString *)lessonId question:(NSString *)questionId answer:(NSString *)answer
                    reasoning:(NSString *)reasoning completion:(GSPerimeterResultCompletion)completion;

/// 批量提交错题 (自动生成 6 阶段艾宾浩斯复习计划)
- (void)batchSubmitWrongQuestions:(NSArray<GSWrongQuestion *> *)questions
                        studentId:(NSString *)studentId
                       completion:(GSBatchUploadCompletion)completion;

/// 标记单道错题复习完成 (推进艾宾浩斯阶段)
- (void)reviewQuestion:(NSString *)questionId
             studentId:(NSString *)studentId
            isMastered:(BOOL)isMastered
            completion:(void(^)(BOOL success, NSString * _Nullable error))completion;

/// 删除错题
- (void)deleteWrongQuestion:(NSString *)questionId
                 completion:(void(^)(BOOL success, NSString * _Nullable error))completion;

/// 更新错题信息 (学科、考点、错因、题干)
- (void)updateWrongQuestion:(NSString *)questionId
                    subject:(nullable NSString *)subject
             knowledgePoint:(nullable NSString *)knowledgePoint
               mistakeCause:(nullable NSString *)mistakeCause
              questionTitle:(nullable NSString *)questionTitle
                 completion:(void(^)(BOOL success, NSString * _Nullable error))completion;

/// 从当前机构题库检索同学科、相关知识点的已启用练习题。
- (void)fetchSimilarQuestionsForSubject:(NSString *)subject
                         knowledgePoint:(NSString *)knowledgePoint
                              completion:(GSSimilarQuestionsCompletion)completion;

@end

NS_ASSUME_NONNULL_END
