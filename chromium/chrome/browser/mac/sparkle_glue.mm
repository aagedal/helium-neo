// Copyright 2025 The Helium Authors
// You can use, redistribute, and/or modify this source code under
// the terms of the GPL-3.0 license that can be found in the LICENSE file.

#include "chrome/browser/mac/sparkle_glue.h"

#import <Foundation/Foundation.h>

#include <algorithm>
#include <memory>
#include <optional>
#include <string>
#include <utility>

#include "base/callback_list.h"
#include "base/functional/bind.h"
#include "base/functional/callback.h"
#include "base/logging.h"
#include "base/no_destructor.h"
#include "base/strings/escape.h"
#include "base/strings/sys_string_conversions.h"
#include "chrome/app/chrome_command_ids.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/channel_selection.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_manager.h"
#include "chrome/browser/ui/global_error/global_error.h"
#include "chrome/browser/ui/global_error/global_error_service.h"
#include "chrome/browser/ui/global_error/global_error_service_factory.h"
#include "chrome/browser/ui/webui/help/version_updater.h"
#include "chrome/grit/branded_strings.h"
#include "components/helium_services/helium_services_helpers.h"
#include "content/public/browser/browser_thread.h"
#include "third_party/sparkle/Sparkle/Sparkle.h"
#include "ui/base/l10n/l10n_util.h"
#include "url/gurl.h"

@class HeliumSparkleDelegate;
@class HeliumSparkleUserDriver;

namespace {

// Aborts a check while both download hosts are measured; never shown as a
// failure. The check is then repeated and downloads from the faster host.
NSString* const kNeoSourceProbeErrorDomain = @"NeoUpdateSourceProbe";
// Measure each host by downloading up to this much of the installer...
constexpr int64_t kNeoProbeBytes = 2 * 1024 * 1024;
// ...for at most this long. A host that delivers less than kNeoProbeMinBytes
// in that time counts as failed.
constexpr NSTimeInterval kNeoProbeSeconds = 8;
constexpr int64_t kNeoProbeMinBytes = 64 * 1024;
// GitHub stays the default unless the mirror is clearly faster.
constexpr double kNeoMirrorAdvantage = 1.5;
// Fail a download that receives nothing for this long, instead of the default
// 60 seconds, so the mirror retry starts sooner.
constexpr NSTimeInterval kNeoDownloadIdleTimeout = 30;

const PrefService* GetUpdatePrefs() {
  ProfileManager* profile_manager = g_browser_process->profile_manager();
  if (!profile_manager) {
    return nullptr;
  }

  for (Profile* profile : profile_manager->GetLoadedProfiles()) {
    if (helium::ShouldAccessUpdateService(*profile->GetPrefs())) {
      return profile->GetPrefs();
    }
  }

  return nullptr;
}

// Adds "Update Helium" to the app menu while an update waits for approval.
class UpdateApprovalError : public GlobalError {
 public:
  Severity GetSeverity() override { return SEVERITY_LOW; }
  bool HasMenuItem() override { return true; }
  int MenuItemCommandID() override { return IDC_HELIUM_APPROVE_UPDATE; }
  std::u16string MenuItemLabel() override {
    return l10n_util::GetStringUTF16(IDS_HELIUM_APPROVE_UPDATE_MENU_ITEM);
  }
  void ExecuteMenuItem(BrowserWindowInterface* browser) override;
  bool HasBubbleView() override { return false; }
  bool HasShownBubbleView() override { return false; }
  void ShowBubbleView(BrowserWindowInterface* browser) override {}
  GlobalErrorBubbleViewBase* GetBubbleView() override { return nullptr; }
};

// Owns the SPUUpdater and keeps the latest status for new About pages.
class SparkleUpdater {
 public:
  using StatusCallback =
      base::RepeatingCallback<void(VersionUpdater::Status status,
                                   int progress,
                                   const std::u16string& message)>;

  static SparkleUpdater& Get() {
    static base::NoDestructor<SparkleUpdater> instance;
    return *instance;
  }

  SparkleUpdater() = default;
  SparkleUpdater(const SparkleUpdater&) = delete;
  SparkleUpdater& operator=(const SparkleUpdater&) = delete;

  void Start();
  void CheckForUpdates();
  base::CallbackListSubscription AddStatusCallback(StatusCallback callback);

  void SetStatus(VersionUpdater::Status status,
                 int progress = 0,
                 const std::u16string& message = {});
  void ReportError(NSError* error);
  void SetPendingUpdate(NSString* version, void (^install_handler)(void));

  // Sparkle couldn't install an update silently, so the user installs it from
  // the app menu. macOS asks for an administrator password if needed.
  void AwaitApproval(NSString* version, void (^reply)(SPUUserUpdateChoice));
  void ApproveUpdate();
  void CancelApproval();

  std::optional<std::string> pending_version() const {
    if (!pending_version_) {
      return std::nullopt;
    }

    return base::SysNSStringToUTF8(pending_version_);
  }

  bool InstallPendingUpdate();

 private:
  void SetApprovalErrorShown(bool shown);

  SPUUpdater* __strong updater_;
  HeliumSparkleDelegate* __strong delegate_;
  HeliumSparkleUserDriver* __strong user_driver_;

  VersionUpdater::Status status_ = VersionUpdater::CHECKING;
  int progress_ = 0;
  std::u16string message_;
  base::RepeatingCallbackList<
      void(VersionUpdater::Status, int, const std::u16string&)>
      status_callbacks_;

  NSString* __strong pending_version_;
  void (^install_handler_)(void);

  UpdateApprovalError approval_error_;
  void (^approval_reply_)(SPUUserUpdateChoice);
};

void UpdateApprovalError::ExecuteMenuItem(BrowserWindowInterface* browser) {
  SparkleUpdater::Get().ApproveUpdate();
}

class VersionUpdaterSparkle : public VersionUpdater {
 public:
  VersionUpdaterSparkle() = default;
  VersionUpdaterSparkle(const VersionUpdaterSparkle&) = delete;
  VersionUpdaterSparkle& operator=(const VersionUpdaterSparkle&) = delete;
  ~VersionUpdaterSparkle() override = default;

  void CheckForUpdate(StatusCallback status_callback,
                      PromoteCallback promote_callback) override {
    status_callback_ = std::move(status_callback);
    subscription_ = SparkleUpdater::Get().AddStatusCallback(base::BindRepeating(
        &VersionUpdaterSparkle::OnStatus, base::Unretained(this)));
    SparkleUpdater::Get().CheckForUpdates();
  }

  void PromoteUpdater() override {}

 private:
  void OnStatus(Status status, int progress, const std::u16string& message) {
    status_callback_.Run(status, progress, false, false, std::string(), 0,
                         message);
  }

  StatusCallback status_callback_;
  base::CallbackListSubscription subscription_;
};

}  // namespace

// Measures download speed from several URLs in parallel. Each result is in
// bytes per second, or 0 if the host failed.
@interface NeoDownloadProbe : NSObject <NSURLSessionDataDelegate>
- (instancetype)initWithURLs:(NSArray<NSURL*>*)urls
                  completion:(void (^)(NSArray<NSNumber*>*))completion;
@end

@implementation NeoDownloadProbe {
  NSURLSession* session_;
  NSArray<NSURLSessionTask*>* tasks_;
  NSMutableArray<NSNumber*>* bytes_;
  NSMutableArray<NSNumber*>* rates_;
  NSDate* start_;
  NSUInteger remaining_;
  void (^completion_)(NSArray<NSNumber*>*);
}

- (instancetype)initWithURLs:(NSArray<NSURL*>*)urls
                  completion:(void (^)(NSArray<NSNumber*>*))completion {
  if ((self = [super init])) {
    completion_ = [completion copy];
    NSURLSessionConfiguration* config =
        [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = kNeoProbeSeconds;
    config.timeoutIntervalForResource = kNeoProbeSeconds + 2;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    // The session retains this delegate until it is invalidated in -finish.
    session_ = [NSURLSession sessionWithConfiguration:config
                                             delegate:self
                                        delegateQueue:NSOperationQueue.mainQueue];
    bytes_ = [NSMutableArray array];
    rates_ = [NSMutableArray array];
    NSMutableArray<NSURLSessionDataTask*>* tasks = [NSMutableArray array];
    for (NSURL* url in urls) {
      NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:url];
      [request setValue:[NSString stringWithFormat:@"bytes=0-%lld",
                                                   kNeoProbeBytes - 1]
          forHTTPHeaderField:@"Range"];
      [tasks addObject:[session_ dataTaskWithRequest:request]];
      [bytes_ addObject:@0];
      [rates_ addObject:@-1];
    }
    tasks_ = tasks;
    remaining_ = tasks.count;
    start_ = [NSDate date];
    for (NSURLSessionDataTask* task in tasks_) {
      [task resume];
    }
    __weak NeoDownloadProbe* weakSelf = self;
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(kNeoProbeSeconds * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
          NeoDownloadProbe* probe = weakSelf;
          for (NSUInteger i = 0; probe && i < probe->tasks_.count; ++i) {
            [probe recordTaskAtIndex:i failed:NO];
          }
        });
  }
  return self;
}

// Records the rate for one host once, and cancels its transfer.
- (void)recordTaskAtIndex:(NSUInteger)index failed:(BOOL)failed {
  if (rates_[index].doubleValue >= 0) {
    return;
  }
  const int64_t bytes = bytes_[index].longLongValue;
  const double seconds = MAX(-start_.timeIntervalSinceNow, 0.001);
  rates_[index] = @(failed || bytes < kNeoProbeMinBytes ? 0 : bytes / seconds);
  [tasks_[index] cancel];
  if (--remaining_ == 0) {
    [self finish];
  }
}

- (void)finish {
  [session_ invalidateAndCancel];
  auto completion = completion_;
  completion_ = nil;
  if (completion) {
    completion([rates_ copy]);
  }
}

- (void)URLSession:(NSURLSession*)session
              dataTask:(NSURLSessionDataTask*)task
    didReceiveResponse:(NSURLResponse*)response
     completionHandler:
         (void (^)(NSURLSessionResponseDisposition))completionHandler {
  NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class]
                         ? ((NSHTTPURLResponse*)response).statusCode
                         : 0;
  const BOOL ok = status == 200 || status == 206;
  completionHandler(ok ? NSURLSessionResponseAllow
                       : NSURLSessionResponseCancel);
  if (!ok) {
    NSUInteger index = [tasks_ indexOfObject:task];
    if (index != NSNotFound) {
      [self recordTaskAtIndex:index failed:YES];
    }
  }
}

- (void)URLSession:(NSURLSession*)session
          dataTask:(NSURLSessionDataTask*)task
    didReceiveData:(NSData*)data {
  NSUInteger index = [tasks_ indexOfObject:task];
  if (index == NSNotFound) {
    return;
  }
  const int64_t bytes = bytes_[index].longLongValue + data.length;
  bytes_[index] = @(bytes);
  // A server that ignores Range sends the whole installer; stop at the limit.
  if (bytes >= kNeoProbeBytes) {
    [self recordTaskAtIndex:index failed:NO];
  }
}

- (void)URLSession:(NSURLSession*)session
                    task:(NSURLSessionTask*)task
    didCompleteWithError:(NSError*)error {
  NSUInteger index = [tasks_ indexOfObject:task];
  if (index != NSNotFound) {
    [self recordTaskAtIndex:index failed:error != nil];
  }
}
@end

@interface HeliumSparkleDelegate : NSObject <SPUUpdaterDelegate>
- (BOOL)isProbing;
@end

@implementation HeliumSparkleDelegate {
  BOOL usingMirror_;
  // The GitHub installer URL whose hosts were measured, and the result.
  NSURL* probedURL_;
  BOOL preferMirror_;
  NeoDownloadProbe* probe_;
  __weak SPUUpdater* probeUpdater_;
  BOOL probeCycleFinished_;
  // Set while the check repeated after a measurement (or after a failed
  // mirror download) runs, so it does not measure again.
  BOOL skipProbe_;
  BOOL downloadingFromMirror_;
  BOOL retriedPrimary_;
}

- (BOOL)isProbing {
  return probe_ != nil || probeUpdater_ != nil;
}

- (BOOL)updater:(SPUUpdater*)updater
    mayPerformUpdateCheck:(SPUUpdateCheck)updateCheck
                    error:(NSError* __autoreleasing*)error {
  return GetUpdatePrefs() != nullptr;
}

- (NSString*)feedURLStringForUpdater:(SPUUpdater*)updater {
  const PrefService* prefs = GetUpdatePrefs();
  return prefs ? base::SysUTF8ToNSString(
                     helium::GetBrowserUpdateURL(*prefs, usingMirror_).spec())
               : nil;
}

- (NSSet<NSString*>*)allowedChannelsForUpdater:(SPUUpdater*)updater {
  return [NSSet
      setWithObject:base::SysUTF8ToNSString(helium::GetSelectedChannel())];
}

- (void)updater:(SPUUpdater*)updater didFindValidUpdate:(SUAppcastItem*)item {
  SparkleUpdater::Get().SetStatus(VersionUpdater::UPDATING);
}

- (void)updaterDidNotFindUpdate:(SPUUpdater*)updater error:(NSError*)error {
  SparkleUpdater::Get().SetStatus(VersionUpdater::UPDATED);
}

// The mirror copy of the installer that |item| downloads from GitHub, or nil.
- (NSURL*)mirrorURLForItem:(SUAppcastItem*)item {
  const PrefService* prefs = GetUpdatePrefs();
  if (!prefs || !item.fileURL.lastPathComponent.length) {
    return nil;
  }
  GURL feed = helium::GetBrowserUpdateURL(*prefs, true);
  if (feed == helium::GetDummyURL() || !feed.is_valid()) {
    return nil;
  }
  GURL mirror =
      feed.Resolve(base::SysNSStringToUTF8(item.fileURL.lastPathComponent));
  return mirror.is_valid()
             ? [NSURL URLWithString:base::SysUTF8ToNSString(mirror.spec())]
             : nil;
}

// Before downloading from GitHub, measure GitHub and the mirror once and
// repeat the check, so the download comes from the faster host. Both hosts
// serve the same file; Sparkle verifies its signature either way.
- (BOOL)updater:(SPUUpdater*)updater
    shouldProceedWithUpdate:(SUAppcastItem*)item
                updateCheck:(SPUUpdateCheck)updateCheck
                      error:(NSError* __autoreleasing*)error {
  if (usingMirror_ || skipProbe_ || [probedURL_ isEqual:item.fileURL]) {
    return YES;
  }
  NSURL* mirror = [self mirrorURLForItem:item];
  if (!mirror || !item.fileURL) {
    return YES;
  }

  probedURL_ = nil;
  preferMirror_ = NO;
  probeUpdater_ = updater;
  probeCycleFinished_ = NO;
  NSURL* primary = item.fileURL;
  __weak HeliumSparkleDelegate* weakSelf = self;
  probe_ = [[NeoDownloadProbe alloc]
      initWithURLs:@[ primary, mirror ]
        completion:^(NSArray<NSNumber*>* rates) {
          HeliumSparkleDelegate* strongSelf = weakSelf;
          if (strongSelf) {
            [strongSelf probeFinishedForURL:primary rates:rates];
          }
        }];
  if (error) {
    *error = [NSError
        errorWithDomain:kNeoSourceProbeErrorDomain
                   code:1
               userInfo:@{
                 NSLocalizedDescriptionKey : @"Choosing the fastest download"
               }];
  }
  return NO;
}

- (void)probeFinishedForURL:(NSURL*)primary rates:(NSArray<NSNumber*>*)rates {
  probe_ = nil;
  const double github = rates[0].doubleValue;
  const double mirror = rates[1].doubleValue;
  probedURL_ = primary;
  preferMirror_ = mirror > 0 && mirror > github * kNeoMirrorAdvantage;
  VLOG(1) << "Update download speed, GitHub: " << github
          << " B/s, mirror: " << mirror << " B/s";
  [self restartAfterProbeIfReady];
}

// Repeat the check once both the measurement and Sparkle's aborted cycle are
// done, so Sparkle is idle and accepts it.
- (void)restartAfterProbeIfReady {
  SPUUpdater* updater = probeUpdater_;
  if (probe_ || !probeCycleFinished_ || !updater) {
    return;
  }
  probeUpdater_ = nil;
  skipProbe_ = YES;
  SparkleUpdater::Get().SetStatus(VersionUpdater::CHECKING);
  [updater checkForUpdatesInBackground];
}

- (void)updater:(SPUUpdater*)updater
    willDownloadUpdate:(SUAppcastItem*)item
           withRequest:(NSMutableURLRequest*)request {
  request.timeoutInterval = kNeoDownloadIdleTimeout;
  downloadingFromMirror_ = NO;
  if (usingMirror_ || !preferMirror_ || ![probedURL_ isEqual:item.fileURL]) {
    return;
  }
  if (NSURL* mirror = [self mirrorURLForItem:item]) {
    request.URL = mirror;
    downloadingFromMirror_ = YES;
  }
}

// After a failed download from the mirror chosen for speed, try GitHub once.
- (BOOL)canRetryOnPrimary:(NSError*)error {
  return downloadingFromMirror_ && !retriedPrimary_ &&
         [error.domain isEqualToString:SUSparkleErrorDomain] &&
         error.code == SUDownloadError && GetUpdatePrefs() != nullptr;
}

// Retry availability failures once through the independently hosted mirror.
// Validation, signature, extraction and installation failures must remain errors.
- (BOOL)canRetryOnMirror:(NSError*)error {
  const PrefService* prefs = GetUpdatePrefs();
  return !usingMirror_ &&
         [error.domain isEqualToString:SUSparkleErrorDomain] &&
         (error.code == SUAppcastError || error.code == SUAppcastParseError ||
          error.code == SUDownloadError) &&
         prefs != nullptr &&
         helium::GetBrowserUpdateURL(*prefs, true) != helium::GetDummyURL();
}

- (void)updater:(SPUUpdater*)updater
    failedToDownloadUpdate:(SUAppcastItem*)item
                     error:(NSError*)error {
  if ([self canRetryOnPrimary:error] || [self canRetryOnMirror:error]) {
    return;
  }
  SparkleUpdater::Get().ReportError(error);
}

- (void)updater:(SPUUpdater*)updater didAbortWithError:(NSError*)error {
  if ([error.domain isEqualToString:SUSparkleErrorDomain] &&
      error.code == SUInstallationCanceledError) {
    // The password prompt was canceled, so offer the update again.
    SparkleUpdater::Get().CheckForUpdates();
  } else if ([error.domain isEqualToString:SUSparkleErrorDomain] &&
             error.code == SUNoUpdateError) {
    return;
  } else if ([error.domain isEqualToString:kNeoSourceProbeErrorDomain] ||
             [self canRetryOnPrimary:error] || [self canRetryOnMirror:error]) {
    return;
  } else {
    SparkleUpdater::Get().ReportError(error);
  }
}

- (void)updater:(SPUUpdater*)updater
    didFinishUpdateCycleForUpdateCheck:(SPUUpdateCheck)updateCheck
                                 error:(NSError*)error {
  if ([error.domain isEqualToString:kNeoSourceProbeErrorDomain]) {
    probeCycleFinished_ = YES;
    [self restartAfterProbeIfReady];
    return;
  }
  skipProbe_ = NO;
  if (error && [self canRetryOnPrimary:error]) {
    retriedPrimary_ = YES;
    preferMirror_ = NO;
    downloadingFromMirror_ = NO;
    skipProbe_ = YES;
    SparkleUpdater::Get().SetStatus(VersionUpdater::CHECKING);
    [updater checkForUpdatesInBackground];
  } else if (error && [self canRetryOnMirror:error]) {
    usingMirror_ = YES;
    downloadingFromMirror_ = NO;
    SparkleUpdater::Get().SetStatus(VersionUpdater::CHECKING);
    // Start here while Sparkle is idle. Queuing this lets its scheduler reserve
    // another session first, causing checkForUpdatesInBackground to be ignored.
    [updater checkForUpdatesInBackground];
  } else {
    // The next independent check always tries GitHub first and measures the
    // hosts again.
    usingMirror_ = NO;
    retriedPrimary_ = NO;
    downloadingFromMirror_ = NO;
    probedURL_ = nil;
    preferMirror_ = NO;
  }
}

// Install right away, but hold the relaunch until the user restarts.
- (BOOL)updater:(SPUUpdater*)updater
       willInstallUpdateOnQuit:(SUAppcastItem*)item
    immediateInstallationBlock:(void (^)(void))immediateInstallHandler {
  immediateInstallHandler();
  return YES;
}

- (BOOL)updater:(SPUUpdater*)updater
    shouldPostponeRelaunchForUpdate:(SUAppcastItem*)item
                 untilInvokingBlock:(void (^)(void))installHandler {
  SparkleUpdater::Get().SetPendingUpdate(item.versionString, installHandler);
  return YES;
}

@end

// No Sparkle UI. Always reply at once: Sparkle ignores new checks until then.
@interface HeliumSparkleUserDriver : NSObject <SPUUserDriver>
@end

@implementation HeliumSparkleUserDriver {
  uint64_t _expectedLength;
  uint64_t _receivedLength;
}

- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest*)request
                              reply:
                                  (void (^)(SUUpdatePermissionResponse*))reply {
  reply([[SUUpdatePermissionResponse alloc] initWithAutomaticUpdateChecks:YES
                                                        sendSystemProfile:NO]);
}

- (void)showUserInitiatedUpdateCheckWithCancellation:
    (void (^)(void))cancellation {
}

// Only reached when an update can't be installed silently, e.g. because the
// user can't write to the app bundle.
- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem*)item
                                 state:(SPUUserUpdateState*)state
                                 reply:(void (^)(SPUUserUpdateChoice))reply {
  // Already approved; the relaunch is still held until the user restarts.
  if (state.stage == SPUUserUpdateStageInstalling) {
    reply(SPUUserUpdateChoiceInstall);
    return;
  }

  SparkleUpdater::Get().AwaitApproval(item.displayVersionString, reply);
}

- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData*)downloadData {
}

- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError*)error {
}

- (void)showUpdateNotFoundWithError:(NSError*)error
                    acknowledgement:(void (^)(void))acknowledgement {
  acknowledgement();
}

- (void)showUpdaterError:(NSError*)error
         acknowledgement:(void (^)(void))acknowledgement {
  acknowledgement();
}

- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancellation {
}

// Download fills the first half of the progress bar, extraction the second.
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {
  _expectedLength = length;
  _receivedLength = 0;
}

- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {
  _receivedLength += length;
  if (_expectedLength > 0) {
    SparkleUpdater::Get().SetStatus(
        VersionUpdater::UPDATING,
        static_cast<int>(_receivedLength * 50 / _expectedLength));
  }
}

- (void)showDownloadDidStartExtractingUpdate {
  SparkleUpdater::Get().SetStatus(VersionUpdater::UPDATING, 50);
}

- (void)showExtractionReceivedProgress:(double)progress {
  SparkleUpdater::Get().SetStatus(VersionUpdater::UPDATING,
                                  50 + static_cast<int>(progress * 50));
}

// Only reached after the user approved the update.
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply {
  reply(SPUUserUpdateChoiceInstall);
}

- (void)showInstallingUpdateWithApplicationTerminated:
            (BOOL)applicationTerminated
                          retryTerminatingApplication:
                              (void (^)(void))retryTerminatingApplication {
}

- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched
                         acknowledgement:(void (^)(void))acknowledgement {
  acknowledgement();
}

- (void)dismissUpdateInstallation {
  SparkleUpdater::Get().CancelApproval();
}

@end

namespace {

void SparkleUpdater::Start() {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  if (updater_) {
    // Profiles loaded later need the approval item too.
    if (approval_reply_) {
      SetApprovalErrorShown(true);
    }
    return;
  }

  delegate_ = [[HeliumSparkleDelegate alloc] init];
  user_driver_ = [[HeliumSparkleUserDriver alloc] init];
  updater_ = [[SPUUpdater alloc] initWithHostBundle:NSBundle.mainBundle
                                  applicationBundle:NSBundle.mainBundle
                                         userDriver:user_driver_
                                           delegate:delegate_];

  NSError* error = nil;
  if (![updater_ startUpdater:&error]) {
    ReportError(error);
    updater_ = nil;
    return;
  }
  // Don't wait for the next scheduled check.
  [updater_ checkForUpdatesInBackground];
}

void SparkleUpdater::CheckForUpdates() {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  if (!updater_ || !GetUpdatePrefs()) {
    SetStatus(VersionUpdater::DISABLED);
    return;
  }

  // Don't interrupt a pending update, a speed probe, or a running session.
  if (install_handler_ || updater_.sessionInProgress ||
      [delegate_ isProbing]) {
    status_callbacks_.Notify(status_, progress_, message_);
    return;
  }

  SetStatus(VersionUpdater::CHECKING);
  [updater_ checkForUpdatesInBackground];
}

base::CallbackListSubscription SparkleUpdater::AddStatusCallback(
    StatusCallback callback) {
  return status_callbacks_.Add(std::move(callback));
}

void SparkleUpdater::SetStatus(VersionUpdater::Status status,
                               int progress,
                               const std::u16string& message) {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  // A downloaded update wins until relaunch.
  if (install_handler_ && status != VersionUpdater::NEARLY_UPDATED) {
    return;
  }

  status_ = status;
  progress_ = progress;
  // Rendered as HTML.
  message_ = base::EscapeForHTML(message);
  status_callbacks_.Notify(status_, progress_, message_);
}

void SparkleUpdater::ReportError(NSError* error) {
  LOG(ERROR) << "Browser update failed: "
             << base::SysNSStringToUTF8(error.localizedDescription);
  // The session is over, so a held relaunch can't install anymore.
  pending_version_ = nil;
  install_handler_ = nil;
  SetStatus(VersionUpdater::FAILED, 0,
            base::SysNSStringToUTF16(error.localizedDescription));
}

void SparkleUpdater::SetPendingUpdate(NSString* version,
                                      void (^install_handler)(void)) {
  pending_version_ = version;
  install_handler_ = install_handler;
  SetStatus(VersionUpdater::NEARLY_UPDATED);
}

void SparkleUpdater::AwaitApproval(NSString* version,
                                   void (^reply)(SPUUserUpdateChoice)) {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  approval_reply_ = reply;
  SetApprovalErrorShown(true);
  SetStatus(VersionUpdater::FAILED, 0,
            l10n_util::GetStringFUTF16(IDS_HELIUM_APPROVE_UPDATE_STATUS,
                                       base::SysNSStringToUTF16(version)));
}

void SparkleUpdater::ApproveUpdate() {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  if (!approval_reply_) {
    return;
  }

  auto reply = approval_reply_;
  approval_reply_ = nil;
  SetApprovalErrorShown(false);
  SetStatus(VersionUpdater::UPDATING);
  reply(SPUUserUpdateChoiceInstall);
}

void SparkleUpdater::CancelApproval() {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  approval_reply_ = nil;
  SetApprovalErrorShown(false);
}

void SparkleUpdater::SetApprovalErrorShown(bool shown) {
  ProfileManager* profile_manager = g_browser_process->profile_manager();
  if (!profile_manager) {
    return;
  }

  for (Profile* profile : profile_manager->GetLoadedProfiles()) {
    GlobalErrorService* service =
        GlobalErrorServiceFactory::GetForProfile(profile);
    if (!service) {
      continue;
    }

    const bool added =
        std::ranges::contains(service->errors(), &approval_error_);
    if (shown && !added) {
      service->AddUnownedGlobalError(&approval_error_);
    } else if (!shown && added) {
      service->RemoveUnownedGlobalError(&approval_error_);
    }
  }
}

bool SparkleUpdater::InstallPendingUpdate() {
  DCHECK_CURRENTLY_ON(content::BrowserThread::UI);
  if (!install_handler_) {
    return false;
  }

  install_handler_();
  return true;
}

}  // namespace

std::unique_ptr<VersionUpdater> VersionUpdater::Create(
    content::WebContents* web_contents) {
  return std::make_unique<VersionUpdaterSparkle>();
}

namespace helium {

void StartSparkleUpdater() {
  SparkleUpdater::Get().Start();
}

std::optional<std::string> GetSparklePendingUpdateVersion() {
  return SparkleUpdater::Get().pending_version();
}

bool RelaunchToInstallSparkleUpdate() {
  return SparkleUpdater::Get().InstallPendingUpdate();
}

}  // namespace helium
