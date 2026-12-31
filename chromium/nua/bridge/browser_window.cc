// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "nua/bridge/browser_window.h"

#include <utility>

#include "base/functional/bind.h"
#include "base/task/single_thread_task_runner.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/sharing_hub/sharing_hub_features.h"
#include "chrome/browser/themes/theme_service.h"
#include "chrome/browser/ui/autofill/autofill_bubble_handler.h"
#include "chrome/browser/ui/browser_active_state_manager/browser_active_state_manager.h"
#include "chrome/browser/ui/browser_window/public/browser_window_features.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/exclusive_access/exclusive_access_manager.h"
#include "chrome/browser/ui/find_bar/find_bar.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/unload_controller.h"
#include "components/input/native_web_keyboard_event.h"
#include "content/public/browser/eye_dropper.h"
#include "content/public/browser/keyboard_event_processing_result.h"
#include "content/public/browser/visibility.h"
#include "content/public/browser/web_contents.h"
#include "nua/bridge/docked_tools.h"
#include "nua/bridge/engine.h"
#include "nua/bridge/extension_buttons.h"
#include "nua/bridge/extension_keys.h"
#include "nua/bridge/native.h"
#include "nua/bridge/stub_location_bar.h"
#include "nua/bridge/side_panel.h"
#include "ui/base/mojom/window_show_state.mojom.h"
#include "ui/native_theme/native_theme.h"
#include "ui/views/widget/widget_delegate.h"

namespace nua {

NuaWindow::NuaWindow(BrowserWindowInterface* browser,
                               NuaWindowID id,
                               void* native_window,
                               bool is_active)
    : browser_(browser), id_(id), native_window_(native_window), is_active_(is_active) {
  anchor_ = std::make_unique<views::Widget>();
  views::Widget::InitParams params(views::Widget::InitParams::CLIENT_OWNS_WIDGET,
                                   views::Widget::InitParams::TYPE_WINDOW_FRAMELESS);
  params.name = "NuaAnchor";
  params.opacity = views::Widget::InitParams::WindowOpacity::kTranslucent;
  params.activatable = views::Widget::InitParams::Activatable::kNo;
  params.accept_events = false;
  params.shadow_type = views::Widget::InitParams::ShadowType::kNone;
  params.bounds = GetBounds();
  anchor_->Init(std::move(params));
  native::AttachAnchor(anchor_->GetNativeWindow(), native_window_);
  anchor_->ShowInactive();

  location_bar_ = std::make_unique<StubLocationBar>(browser_);
  tools_ = std::make_unique<DockedTools>(browser_);
  side_panel_ = std::make_unique<SidePanel>(browser_, id_);
  extensions_ = std::make_unique<ExtensionButtons>(browser_, id_);
  keys_ = std::make_unique<ExtensionKeys>(browser_, extensions_.get());
}

NuaWindow::~NuaWindow() {
  side_panel_->TearDownPreBrowserWindowDestruction();
  Engine::Get().WindowGone(id_, this);
  browser_->GetTabStripModel()->RemoveObserver(&Engine::Get());
  browser_->GetFeatures().TearDownPreBrowserWindowDestruction();
  dialog_observers_.Notify(&web_modal::ModalDialogHostObserver::OnHostDestroying);
  keys_.reset();
  extensions_.reset();
  native::DetachAnchor(anchor_->GetNativeWindow());
  anchor_.reset();
}

void NuaWindow::DeleteBrowserWindow() {
  delete this;
}

content::WebContents* NuaWindow::ActiveContents() const {
  return browser_->GetTabStripModel()->GetActiveWebContents();
}

void NuaWindow::Leave() {
  extensions_->HideActivePopup();
  native::DetachAnchor(anchor_->GetNativeWindow());
  anchor_->Hide();
  native_window_ = nullptr;
}

void NuaWindow::SetActive(bool active) {
  is_active_ = active;
  auto* state = BrowserActiveStateManager::From(browser_);
  if (active) {
    state->DidBecomeActive();
  } else {
    state->DidBecomeInactive();
  }
}

// ui::BaseWindow

bool NuaWindow::IsActive() const { return is_active_; }
bool NuaWindow::IsMaximized() const { return false; }
bool NuaWindow::IsMinimized() const { return false; }
bool NuaWindow::IsFullscreen() const { return is_page_fullscreen_; }

void NuaWindow::SetPageFullscreen(bool on) {
  if (std::exchange(is_page_fullscreen_, on) != on) {
    const NuaClient& client = Engine::Get().client();
    client.fullscreen_changed(client.context, id_, on);
  }
}
gfx::NativeWindow NuaWindow::GetNativeWindow() const {
  return anchor_ ? anchor_->GetNativeWindow() : gfx::NativeWindow();
}
gfx::Rect NuaWindow::GetRestoredBounds() const { return GetBounds(); }
ui::mojom::WindowShowState NuaWindow::GetRestoredState() const {
  return ui::mojom::WindowShowState::kNormal;
}
gfx::Rect NuaWindow::GetBounds() const {
  return native::BoundsInScreen(native_window_);
}
void NuaWindow::Show() { Activate(); }
void NuaWindow::Hide() {}
bool NuaWindow::IsVisible() const { return true; }
void NuaWindow::ShowInactive() {}

void NuaWindow::Close() {
  // The caller may be in the middle of changing the tabs.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(&NuaWindow::FinishClose, weak_factory_.GetWeakPtr(),
                                browser_->GetTabStripModel()->empty()));
}

void NuaWindow::FinishClose(bool because_empty) {
  // The interface goes on after its last page, and may have opened the next one by now.
  if (because_empty && !browser_->GetTabStripModel()->empty()) {
    return;
  }
  auto* unload = UnloadController::From(browser_);
  if (unload->HandleBeforeClose()) {
    unload->OnWindowClosing();
  }
  // Chromium deletes it a moment later, with every page that is in it by then. The next page gets a new one.
  if (unload->is_delete_scheduled()) {
    Engine::Get().WindowGone(id_, this);
  }
}

void NuaWindow::Activate() { native::Activate(native_window_); }
void NuaWindow::Deactivate() {}
void NuaWindow::Maximize() {}
void NuaWindow::Minimize() {}
void NuaWindow::Restore() {}
void NuaWindow::SetBounds(const gfx::Rect& bounds) {}
void NuaWindow::FlashFrame(bool flash) {}
ui::ZOrderLevel NuaWindow::GetZOrderLevel() const { return ui::ZOrderLevel::kNormal; }
void NuaWindow::SetZOrderLevel(ui::ZOrderLevel order) {}

// BrowserWindow. Most of it is about Chromium's own toolbar and bubbles, which are not here.

bool NuaWindow::IsOnCurrentWorkspace() const { return true; }
bool NuaWindow::IsVisibleOnScreen() const { return true; }
void NuaWindow::SetTopControlsShownRatio(content::WebContents*, float) {}
bool NuaWindow::DoBrowserControlsShrinkRendererSize(const content::WebContents*) const {
  return false;
}
ui::NativeTheme* NuaWindow::GetNativeTheme() {
  return ui::NativeTheme::GetInstanceForNativeUi();
}
const ui::ThemeProvider* NuaWindow::GetThemeProvider() const {
  return &ThemeService::GetThemeProviderForProfile(browser_->GetProfile());
}
const ui::ColorProvider* NuaWindow::GetColorProvider() const {
  return anchor_->GetColorProvider();
}
int NuaWindow::GetTopControlsHeight() const { return 0; }
void NuaWindow::SetTopControlsGestureScrollInProgress(bool) {}
std::vector<StatusBubble*> NuaWindow::GetStatusBubbles() { return {}; }
void NuaWindow::UpdateTitleBar() {}
void NuaWindow::UpdateLoadingAnimations(bool) {}
void NuaWindow::OnActiveTabChanged(content::WebContents* old_contents,
                                        content::WebContents* new_contents,
                                        int,
                                        int) {
  // Chromium ignores a page being hidden until it has been visible once. In a
  // covered window or behind a locked screen that first time comes a second
  // late, so a new tab left within that second would count as visible for good:
  // it would never sleep and always run at full speed.
  if (new_contents) {
    new_contents->UpdateWebContentsVisibility(content::Visibility::VISIBLE);
  }
  side_panel_->OnActiveTabChanged(old_contents, new_contents, /*tab_removed_for_deletion=*/false);
}
void NuaWindow::OnTabDetached(content::WebContents*, bool) {}
gfx::Size NuaWindow::GetContentsSize() const {
  content::WebContents* contents = ActiveContents();
  return contents ? contents->GetContainerBounds().size() : GetBounds().size();
}
void NuaWindow::SetContentsSize(const gfx::Size&) {}
autofill::AutofillBubbleHandler* NuaWindow::GetAutofillBubbleHandler() { return nullptr; }
LocationBar* NuaWindow::GetLocationBar() const { return location_bar_.get(); }
ui::AcceleratorProvider* NuaWindow::GetAcceleratorProvider() { return this; }
PinnedToolbarActions* NuaWindow::GetPinnedToolbarActions() { return nullptr; }
void NuaWindow::SetFocusToLocationBar(bool) {}
void NuaWindow::UpdateReloadStopState(bool, bool) {}
void NuaWindow::UpdateToolbar(content::WebContents*) {}
bool NuaWindow::UpdateToolbarSecurityState() { return false; }
void NuaWindow::UpdateCustomTabBarVisibility(bool, bool) {}
void NuaWindow::ResetToolbarTabState(content::WebContents*) {}
void NuaWindow::FocusToolbar() {}
void NuaWindow::ToolbarSizeChanged(bool) {}
void NuaWindow::TabDraggingStatusChanged(bool) {}
void NuaWindow::LinkOpeningFromGesture(ui::mojom::WindowOpenDisposition) {}
void NuaWindow::FocusAppMenu() {}
bool NuaWindow::IsTabStripEditable() const { return true; }
void NuaWindow::DisableTabStripEditingForTesting() {}
bool NuaWindow::IsToolbarVisible() const { return false; }
bool NuaWindow::IsToolbarShowing() const { return false; }
bool NuaWindow::IsLocationBarVisible() const { return false; }
void NuaWindow::ShowUpdateChromeDialog() {}
void NuaWindow::ShowIntentPickerBubble(std::vector<apps::IntentPickerAppInfo>,
                                            bool,
                                            bool,
                                            apps::IntentPickerBubbleType,
                                            const std::optional<url::Origin>&,
                                            IntentPickerResponse) {}
void NuaWindow::ShowBookmarkBubble(const GURL&, bool) {}
ShowTranslateBubbleResult NuaWindow::ShowTranslateBubble(content::WebContents*,
                                                              translate::TranslateStep,
                                                              const std::string&,
                                                              const std::string&,
                                                              translate::TranslateErrors,
                                                              bool) {
  return ShowTranslateBubbleResult::kBrowserWindowNotValid;
}
DownloadBubbleUIController* NuaWindow::GetDownloadBubbleUIController() { return nullptr; }
void NuaWindow::ConfirmBrowserCloseWithPendingDownloads(
    int,
    DownloadCloseType,
    base::OnceCallback<void(bool)> callback) {
  std::move(callback).Run(true);
}
void NuaWindow::ShowAppMenu() {}
void NuaWindow::PreHandleDragUpdate(const content::DropData&, const gfx::PointF&) {}
void NuaWindow::PreHandleDragExit() {}
void NuaWindow::HandleDragEnded() {}

content::KeyboardEventProcessingResult NuaWindow::PreHandleKeyboardEvent(
    const input::NativeWebKeyboardEvent& event) {
  // Escape always leads out of what fills the screen. The page is not asked, or it could keep somebody there.
  if (ExclusiveAccessManager::From(browser())->HandleUserKeyEvent(event)) {
    return content::KeyboardEventProcessingResult::HANDLED;
  }
  // The interface has already taken its own shortcuts before the page's view sees a key.
  if (event.GetType() == blink::WebInputEvent::Type::kRawKeyDown && keys_->Press(event)) {
    return content::KeyboardEventProcessingResult::HANDLED;
  }
  return content::KeyboardEventProcessingResult::NOT_HANDLED;
}

bool NuaWindow::HandleKeyboardEvent(const input::NativeWebKeyboardEvent& event) {
  return native::SendUnusedKey(event);
}

std::unique_ptr<FindBar> NuaWindow::CreateFindBar() { return nullptr; }
web_modal::WebContentsModalDialogHost* NuaWindow::GetWebContentsModalDialogHost() {
  return this;
}
web_modal::WebContentsModalDialogHost* NuaWindow::GetWebContentsModalDialogHostFor(
    content::WebContents*) {
  return this;
}
void NuaWindow::ShowAvatarBubbleFromAvatarButton(bool) {}
void NuaWindow::ShowHatsDialog(const std::string&,
                                    const std::optional<std::string>&,
                                    const std::optional<uint64_t>,
                                    base::OnceClosure,
                                    base::OnceClosure failure_callback,
                                    const SurveyBitsData&,
                                    const SurveyStringData&) {
  std::move(failure_callback).Run();
}
std::string NuaWindow::GetWorkspace() const { return std::string(); }
bool NuaWindow::IsVisibleOnAllWorkspaces() const { return false; }
void NuaWindow::ShowEmojiPanel() {}
std::unique_ptr<content::EyeDropper> NuaWindow::OpenEyeDropper(content::RenderFrameHost*,
                                                                    content::EyeDropperListener*) {
  return nullptr;
}
void NuaWindow::ShowCaretBrowsingDialog() {}
void NuaWindow::CreateTabSearchBubble() {}
void NuaWindow::CloseTabSearchBubble() {}
void NuaWindow::ShowIncognitoClearBrowsingDataDialog() {}
void NuaWindow::ShowIncognitoHistoryDisclaimerDialog() {}
bool NuaWindow::IsUnframedModeEnabled() const { return false; }
bool NuaWindow::GetCanResize() { return true; }
ui::mojom::WindowShowState NuaWindow::GetWindowShowState() const {
  return ui::mojom::WindowShowState::kNormal;
}
void NuaWindow::ShowChromeLabs() {}
BrowserView* NuaWindow::AsBrowserView() { return nullptr; }

// PageFullscreen

PageFullscreen::PageFullscreen(NuaWindow* window) : window_(window) {}
PageFullscreen::~PageFullscreen() = default;

Profile* PageFullscreen::GetProfile() { return window_->browser()->GetProfile(); }
bool PageFullscreen::IsFullscreen() const { return window_->IsFullscreen(); }
void PageFullscreen::EnterFullscreen(const url::Origin&,
                                     ExclusiveAccessBubbleType,
                                     FullscreenTabParams) {
  window_->SetPageFullscreen(true);
}
void PageFullscreen::ExitFullscreen() { window_->SetPageFullscreen(false); }
void PageFullscreen::UpdateExclusiveAccessBubble(const ExclusiveAccessBubbleParams&,
                                                 ExclusiveAccessBubbleHideCallback callback) {
  if (callback) {
    std::move(callback).Run(ExclusiveAccessBubbleHideReason::kNotShown);
  }
}
bool PageFullscreen::IsExclusiveAccessBubbleDisplayed() const { return false; }
void PageFullscreen::OnExclusiveAccessUserInput() {}
content::WebContents* PageFullscreen::GetWebContentsForExclusiveAccess() {
  return window_->ActiveContents();
}
bool PageFullscreen::CanUserEnterFullscreen() const { return true; }
bool PageFullscreen::CanUserExitFullscreen() const { return true; }

bool NuaWindow::GetAcceleratorForCommandId(int, ui::Accelerator*) const { return false; }

// web_modal::WebContentsModalDialogHost

gfx::NativeView NuaWindow::GetHostView() const { return anchor_->GetNativeView(); }

gfx::Point NuaWindow::GetDialogPosition(const gfx::Size& size) {
  content::WebContents* contents = ActiveContents();
  gfx::Rect page = contents ? contents->GetContainerBounds() : GetBounds();
  page -= GetBounds().OffsetFromOrigin();
  return gfx::Point(page.x() + (page.width() - size.width()) / 2, page.y() + 12);
}

bool NuaWindow::ShouldActivateDialog() const { return IsActive(); }
gfx::Size NuaWindow::GetMaximumDialogSize() { return GetContentsSize(); }
void NuaWindow::AddObserver(web_modal::ModalDialogHostObserver* observer) {
  dialog_observers_.AddObserver(observer);
}
void NuaWindow::RemoveObserver(web_modal::ModalDialogHostObserver* observer) {
  dialog_observers_.RemoveObserver(observer);
}

}  // namespace nua
