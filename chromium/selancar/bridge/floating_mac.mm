// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#import <AppKit/AppKit.h>

#include <map>
#include <optional>
#include <set>
#include <utility>

#include "base/functional/bind.h"
#include "base/functional/callback.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "cc/layers/deadline_policy.h"
#include "components/viz/common/surfaces/surface_id.h"
#include "content/public/browser/context_factory.h"
#include "content/public/browser/render_widget_host_view.h"
#include "content/public/browser/video_picture_in_picture_window_controller.h"
#include "content/public/browser/web_contents.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/floating.h"
#include "ui/accelerated_widget_mac/accelerated_widget_mac.h"
#include "ui/accelerated_widget_mac/display_ca_layer_tree.h"
#include "ui/base/cocoa/animation_utils.h"
#include "ui/compositor/layer.h"
#include "ui/compositor/layer_surface.h"
#include "ui/compositor/recyclable_compositor_mac.h"
#include "ui/display/display.h"
#include "ui/display/screen.h"
#include "ui/gfx/geometry/dip_util.h"
#include "ui/gfx/geometry/size_conversions.h"
#import "ui/gfx/mac/coordinate_conversion.h"

namespace selancar::floating {
class Picture;
}

@interface SelancarVideoView : NSView
- (instancetype)initWithResized:(base::RepeatingClosure)resized drawn:(base::RepeatingClosure)drawn;
- (void)showSurface:(const viz::SurfaceId&)surface;
// While it moves, the picture it has is scaled. Afterwards the video is drawn in the size it is seen in.
- (void)setMoves:(BOOL)moves;
- (BOOL)isDrawn;
- (void)stop;
- (void)leave;
@end

namespace selancar::floating {

// Draws one surface, the video, into the layers of a view. That view counts from below: Chromium turns its layers around by
// itself, and in a flipped view they would lie outside of it.
class Picture : public ui::AcceleratedWidgetMacNSView {
 public:
  Picture(NSView* view, base::RepeatingClosure drawn)
      : view_(view),
        first_(std::move(drawn)),
        root_(ui::Layer::Create(ui::LAYER_NOT_DRAWN)),
        host_(content::GetContextFactory()) {
    layer_ = [CALayer layer];
    layer_.anchorPoint = CGPointZero;
    [view.layer addSublayer:layer_];
    tree_ = std::make_unique<ui::DisplayCALayerTree>(layer_);
    video_.SetFallbackBackgroundColor(SkColors::kTransparent);
    root_->Add(&video_);
    host_.widget()->SetNSView(this);
    host_.compositor()->SetBackgroundColor(SK_ColorTRANSPARENT);
    host_.compositor()->SetRootLayer(root_.get());
  }

  Picture(const Picture&) = delete;
  Picture& operator=(const Picture&) = delete;

  ~Picture() {
    Leave();
    host_.widget()->ResetNSView();
    host_.compositor()->SetRootLayer(nullptr);
    [layer_ removeFromSuperlayer];
  }

  void Show(const viz::SurfaceId& surface) {
    Leave();
    host_.compositor()->AddChildFrameSink(surface.frame_sink_id());
    surface_ = surface;
    Fit();
  }

  bool is_drawn() const { return !drawn_.IsEmpty(); }

  // The view has another size, or is on another display.
  void Fit() {
    const gfx::Size size = gfx::ToRoundedSize(gfx::SizeF(view_.bounds.size));
    if (size.IsEmpty() || !surface_) {
      return;
    }
    const display::Display display = display::Screen::Get()->GetDisplayNearestView(gfx::NativeView(view_));
    const float scale = view_.window ? view_.window.backingScaleFactor : display.device_scale_factor();
    root_->SetBounds(gfx::Rect(size));
    video_.SetBounds(gfx::Rect(size));
    video_.SetShowSurface(*surface_, size, cc::DeadlinePolicy::UseDefaultDeadline(),
                          /*stretch_content_to_fill_bounds=*/true);
    host_.UpdateSurface(gfx::ToRoundedSize(gfx::ConvertSizeToPixels(size, scale)), scale, display.GetColorSpaces(),
                        display.id(), display.display_frequency());
    host_.Unsuspend();
    Place();
  }

  // A picture comes a moment after the size it was asked for. Until then the last one fills the view, so nothing is ever
  // cut off or empty while the window grows.
  void Place() {
    if (drawn_.IsEmpty()) {
      return;
    }
    ScopedCAActionDisabler quiet;
    const NSSize room = view_.bounds.size;
    layer_.affineTransform =
        CGAffineTransformMakeScale(room.width / drawn_.width(), room.height / drawn_.height());
  }

 private:
  void Leave() {
    if (surface_) {
      host_.compositor()->RemoveChildFrameSink(surface_->frame_sink_id());
      surface_.reset();
    }
  }

  // ui::AcceleratedWidgetMacNSView:
  void AcceleratedWidgetCALayerParamsUpdated(gfx::CALayerParams params) override {
    ScopedCAActionDisabler quiet;
    const bool is_first = drawn_.IsEmpty();
    drawn_ = gfx::ConvertSizeToDips(params.pixel_size, params.scale_factor);
    layer_.bounds = CGRectMake(0, 0, drawn_.width(), drawn_.height());
    tree_->UpdateCALayerTree(std::move(params));
    Place();
    if (is_first && !drawn_.IsEmpty()) {
      first_.Run();
    }
  }

  NSView* __weak view_;
  // The first picture is there. Until then nobody has to see an empty window.
  const base::RepeatingClosure first_;
  CALayer* __strong layer_;
  std::unique_ptr<ui::DisplayCALayerTree> tree_;
  std::unique_ptr<ui::Layer> root_;
  ui::LayerSurface video_;
  ui::RecyclableCompositorMac host_;
  std::optional<viz::SurfaceId> surface_;
  gfx::SizeF drawn_;
};

namespace {

std::set<SelancarVideoView * __unsafe_unretained>& Views() {
  static base::NoDestructor<std::set<SelancarVideoView * __unsafe_unretained>> views;
  return *views;
}

class Window;
std::map<SelancarPageID, raw_ptr<Window>>& Windows() {
  static base::NoDestructor<std::map<SelancarPageID, raw_ptr<Window>>> windows;
  return *windows;
}

class Window : public content::VideoOverlayWindow {
 public:
  Window(SelancarPageID page, content::VideoPictureInPictureWindowController* controller)
      : page_(page), controller_(controller) {
    Windows()[page] = this;
  }

  ~Window() override {
    Hide();
    Windows().erase(page_);
  }

  void Do(SelancarFloatingAction action) {
    switch (action) {
      // As in Chrome and Safari: what was closed does not go on being heard from nowhere.
      case SELANCAR_FLOATING_CLOSE:
        return controller_->Close(/*should_pause_video=*/true);
      case SELANCAR_FLOATING_SKIP_AD:
        return controller_->SkipAd();
      // For a page that says nothing about its video.
      case SELANCAR_FLOATING_TOGGLE:
        controller_->TogglePlayPause();
    }
  }

  void Moves(bool moves) { [view_ setMoves:moves]; }

  // content::VideoOverlayWindow:
  bool IsActive() const override { return false; }
  // The page is being closed.
  void Close() override { Hide(); }
  void ShowInactive() override {
    is_shown_ = true;
    Tell();
  }
  void Hide() override {
    if (std::exchange(is_shown_, false)) {
      const SelancarClient& client = Engine::Get().client();
      client.floating_changed(client.context, page_, nullptr);
    }
    // The interface may hold it a moment longer, until it has glided back into the page.
    [view_ leave];
    view_ = nil;
  }
  bool IsVisible() const override { return is_shown_; }
  gfx::Rect GetBounds() override {
    return view_.window ? gfx::ScreenRectFromNSRect(
                              [view_.window convertRectToScreen:[view_ convertRect:view_.bounds toView:nil]])
                        : gfx::Rect(natural_);
  }
  void UpdateNaturalSize(const gfx::Size& natural_size) override {
    natural_ = natural_size;
    Tell();
  }
  void SetSkipAdButtonVisibility(bool is_visible) override {
    can_skip_ad_ = is_visible;
    Tell();
  }
  void SetSurfaceId(const viz::SurfaceId& surface_id) override {
    if (!view_) {
      view_ = [[SelancarVideoView alloc]
          initWithResized:base::BindRepeating(&content::VideoPictureInPictureWindowController::UpdateLayerBounds,
                                              base::Unretained(controller_))
                    drawn:base::BindRepeating(&Window::Tell, weak_factory_.GetWeakPtr())];
    }
    [view_ showSurface:surface_id];
  }
  // The interface knows all of this from the media session of the page.
  void SetPlaybackState(PlaybackState playback_state) override {}
  void SetPlayPauseButtonVisibility(bool is_visible) override {}
  void SetNextTrackButtonVisibility(bool is_visible) override {}
  void SetPreviousTrackButtonVisibility(bool is_visible) override {}
  void SetHidePictureInPictureButtonVisibility(bool is_visible) override {}
  void SetMicrophoneMuted(bool muted) override {}
  void SetCameraState(bool turned_on) override {}
  void SetMediaMuted(bool muted) override {}
  void SetToggleMicrophoneButtonVisibility(bool is_visible) override {}
  void SetToggleCameraButtonVisibility(bool is_visible) override {}
  void SetHangUpButtonVisibility(bool is_visible) override {}
  void SetNextSlideButtonVisibility(bool is_visible) override {}
  void SetPreviousSlideButtonVisibility(bool is_visible) override {}
  void SetMediaPosition(const media_session::MediaPosition& position) override {}
  void SetSourceTitle(const std::u16string& source_title) override {}
  void SetFaviconImages(const std::vector<media_session::MediaImage>& images) override {}
  void SetPlaybackControlsVisibility(bool is_visible) override {}
  void SetImmersiveVideoOptions(const content::ImmersiveOptions& options) override {}

 private:
  void Tell() {
    if (!is_shown_ || !view_) {
      return;
    }
    // The page counts in the pixels of its display.
    content::RenderWidgetHostView* const page = controller_->GetWebContents()->GetRenderWidgetHostView();
    const gfx::RectF from =
        gfx::ConvertRectToDips(controller_->GetSourceBounds(), page ? page->GetDeviceScaleFactor() : 1.0f);
    const SelancarFloating now = {.view = (__bridge void*)view_,
                                  .width = static_cast<double>(natural_.width()),
                                  .height = static_cast<double>(natural_.height()),
                                  .from = {static_cast<double>(from.x()), static_cast<double>(from.y()),
                                           static_cast<double>(from.width()), static_cast<double>(from.height())},
                                  .can_skip_ad = can_skip_ad_,
                                  .is_drawn = static_cast<bool>([view_ isDrawn])};
    const SelancarClient& client = Engine::Get().client();
    client.floating_changed(client.context, page_, &now);
  }

  const SelancarPageID page_;
  // Owns this.
  const raw_ptr<content::VideoPictureInPictureWindowController> controller_;
  SelancarVideoView* __strong view_;
  gfx::Size natural_;
  bool is_shown_ = false;
  bool can_skip_ad_ = false;
  base::WeakPtrFactory<Window> weak_factory_{this};
};

}  // namespace

std::unique_ptr<content::VideoOverlayWindow> Create(content::VideoPictureInPictureWindowController* controller) {
  const SelancarPageID page = Engine::Get().PageOf(controller->GetWebContents());
  return page ? std::make_unique<Window>(page, controller) : nullptr;
}

void Do(SelancarPageID page, SelancarFloatingAction action) {
  if (const auto found = Windows().find(page); found != Windows().end()) {
    found->second->Do(action);
  }
}

void Moves(SelancarPageID page, bool moves) {
  if (const auto found = Windows().find(page); found != Windows().end()) {
    found->second->Moves(moves);
  }
}

void Stop() {
  for (SelancarVideoView* view : std::exchange(Views(), {})) {
    [view stop];
  }
}

}  // namespace selancar::floating

@implementation SelancarVideoView {
  std::unique_ptr<selancar::floating::Picture> _picture;
  base::RepeatingClosure _resized;
  BOOL _moves;
}

- (instancetype)initWithResized:(base::RepeatingClosure)resized drawn:(base::RepeatingClosure)drawn {
  if ((self = [super initWithFrame:NSMakeRect(0, 0, 320, 180)])) {
    // Its layer is its own, or AppKit would change what is in it.
    self.layer = [CALayer layer];
    self.layer.masksToBounds = YES;
    self.wantsLayer = YES;
    _resized = std::move(resized);
    _picture = std::make_unique<selancar::floating::Picture>(self, std::move(drawn));
    selancar::floating::Views().insert(self);
  }
  return self;
}

- (void)dealloc {
  selancar::floating::Views().erase(self);
}

- (void)showSurface:(const viz::SurfaceId&)surface {
  if (_picture) {
    _picture->Show(surface);
  }
}

- (void)stop {
  _picture.reset();
  _resized.Reset();
}

// Its page is gone from it, but the picture stays for as long as somebody holds this.
- (void)leave {
  _resized.Reset();
  _moves = YES;
}

- (BOOL)isDrawn {
  return _picture && _picture->is_drawn();
}

- (void)setMoves:(BOOL)moves {
  if (_moves == moves) {
    return;
  }
  _moves = moves;
  if (!moves) {
    [self fit];
    // The page may want a smaller or larger video.
    if (_resized) {
      _resized.Run();
    }
  }
}

- (void)fit {
  if (_picture) {
    _moves ? _picture->Place() : _picture->Fit();
  }
}

- (void)setFrameSize:(NSSize)size {
  const BOOL isNew = !NSEqualSizes(size, self.frame.size);
  [super setFrameSize:size];
  if (isNew) {
    [self fit];
  }
}

- (void)viewDidChangeBackingProperties {
  [super viewDidChangeBackingProperties];
  [self fit];
}

- (void)viewDidMoveToWindow {
  [super viewDidMoveToWindow];
  [self fit];
}

// Clicks are for the window around it.
- (NSView*)hitTest:(NSPoint)point {
  return nil;
}

@end
