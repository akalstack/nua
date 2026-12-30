// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/cast.h"

#include <algorithm>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "base/functional/bind.h"
#include "base/json/json_writer.h"
#include "base/memory/weak_ptr.h"
#include "base/no_destructor.h"
#include "base/scoped_observation.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/sequenced_task_runner.h"
#include "base/values.h"
#include "chrome/browser/media/router/media_router_feature.h"
#include "chrome/browser/media/router/providers/cast/dual_media_sink_service.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_observer.h"
#include "chrome/browser/ui/media_router/cast_dialog_controller.h"
#include "chrome/browser/ui/media_router/cast_dialog_model.h"
#include "chrome/browser/ui/media_router/media_router_ui.h"
#include "components/media_router/browser/media_router.h"
#include "components/media_router/browser/media_router_factory.h"
#include "components/media_router/browser/media_routes_observer.h"
#include "components/media_router/browser/presentation/start_presentation_context.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_contents_observer.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "selancar/bridge/sheets.h"

namespace selancar {
namespace {

using media_router::MediaCastMode;
using media_router::UIMediaSink;
using media_router::UIMediaSinkState;

class CastSheet;

std::map<content::WebContents*, CastSheet*>& Lists() {
  static base::NoDestructor<std::map<content::WebContents*, CastSheet*>> lists;
  return *lists;
}

// Not inside of a call of Chromium's list, which may still be busy with it.
void EndSearchSoon();

// Tells the interface what is cast from a profile, for as long as the profile is there.
class Watch : public media_router::MediaRoutesObserver, public ProfileObserver {
 public:
  explicit Watch(Profile* profile)
      : MediaRoutesObserver(media_router::MediaRouterFactory::GetApiForBrowserContext(profile)), profile_(profile) {
    observation_.Observe(profile);
  }
  ~Watch() override = default;

  static std::map<Profile*, std::unique_ptr<Watch>>& All() {
    static base::NoDestructor<std::map<Profile*, std::unique_ptr<Watch>>> all;
    return *all;
  }
  static void Begin(Profile* profile) {
    if (!All().contains(profile)) {
      All()[profile] = std::make_unique<Watch>(profile);
    }
  }

  bool is_casting() const { return is_casting_; }

  // media_router::MediaRoutesObserver:
  void OnRoutesUpdated(const std::vector<media_router::MediaRoute>& routes) override {
    base::ListValue list;
    for (const media_router::MediaRoute& route : routes) {
      if (route.is_local() && !route.is_connecting()) {
        list.Append(base::DictValue().Set("id", route.media_route_id()).Set("device", route.media_sink_name()));
      }
    }
    const bool was_casting = is_casting_;
    is_casting_ = std::ranges::any_of(routes, &media_router::MediaRoute::is_local);
    const SelancarClient& client = Engine::Get().client();
    client.casting_changed(client.context, Engine::Get().ProfileIDOf(profile_),
                           base::WriteJson(list).value_or("[]").c_str());
    if (was_casting && !is_casting_) {
      EndSearchSoon();
    }
  }

  // ProfileObserver:
  void OnProfileWillBeDestroyed(Profile* profile) override {
    All().erase(profile);  // Deletes this.
    EndSearchSoon();
  }

 private:
  const raw_ptr<Profile> profile_;
  bool is_casting_ = false;
  base::ScopedObservation<Profile, ProfileObserver> observation_{this};
};

void EndSearch() {
  const bool is_casting = std::ranges::any_of(Watch::All(), [](const auto& entry) { return entry.second->is_casting(); });
  if (Lists().empty() && !is_casting && media_router::DualMediaSinkService::HasInstance()) {
    media_router::DualMediaSinkService::GetInstance()->StopDiscovery();
  }
}

void EndSearchSoon() {
  base::SequencedTaskRunner::GetCurrentDefault()->PostTask(FROM_HERE, base::BindOnce(&EndSearch));
}

const char* StateOf(const UIMediaSink& sink) {
  switch (sink.state) {
    case UIMediaSinkState::CONNECTING:
      return "connecting";
    case UIMediaSinkState::CONNECTED:
      return "casting";
    case UIMediaSinkState::DISCONNECTING:
      return "stopping";
    default:
      return sink.issue ? "failed" : "ready";
  }
}

class CastSheet : public Sheet, public media_router::CastDialogController::Observer, public content::WebContentsObserver {
 public:
  CastSheet(content::WebContents* contents, std::unique_ptr<media_router::StartPresentationContext> context)
      : Sheet(contents), content::WebContentsObserver(contents), is_from_page_(context != nullptr) {
    Lists()[contents] = this;
    Watch::Begin(Profile::FromBrowserContext(contents->GetBrowserContext()));
    // This begins the search.
    list_ = context ? media_router::MediaRouterUI::CreateWithStartPresentationContextAndMirroring(contents, std::move(context))
                    : media_router::MediaRouterUI::CreateWithDefaultMediaSourceAndMirroring(contents);
    // Tells at once what there is.
    list_->AddObserver(this);
    Tell();
  }
  ~CastSheet() override {
    list_->RemoveObserver(this);
    list_.reset();
    Lists().erase(web_contents());
    EndSearchSoon();
  }

  // media_router::CastDialogController::Observer:
  void OnModelUpdated(const media_router::CastDialogModel& model) override {
    sinks_ = model.media_sinks();
    is_forbidden_ = model.is_permission_rejected();
    Tell();
    // What was chosen plays there now, so the list has done its work.
    if (!chosen_.empty() && std::ranges::any_of(sinks_, [&](const UIMediaSink& sink) {
          return sink.id == chosen_ && sink.state == UIMediaSinkState::CONNECTED;
        })) {
      chosen_.clear();
      base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
          FROM_HERE, base::BindOnce(&CastSheet::End, weak_factory_.GetWeakPtr()));
    }
  }

  // content::WebContentsObserver:
  void WebContentsDestroyed() override { delete this; }

 private:
  void End() { delete this; }

  bool HasSite() const {
    return is_from_page_ || std::ranges::any_of(sinks_, [](const UIMediaSink& sink) {
             return sink.cast_modes.contains(MediaCastMode::PRESENTATION);
           });
  }
  MediaCastMode Mode() const {
    return HasSite() && !wants_tab_ ? MediaCastMode::PRESENTATION : MediaCastMode::TAB_MIRROR;
  }
  // Those that can show it, and those that are busy, so that they can be stopped.
  std::vector<const UIMediaSink*> Shown() const {
    std::vector<const UIMediaSink*> shown;
    for (const UIMediaSink& sink : sinks_) {
      if (sink.cast_modes.contains(Mode()) || (sink.route && sink.route->is_local())) {
        shown.push_back(&sink);
      }
    }
    return shown;
  }

  void Tell() {
    base::ListValue rows;
    shown_.clear();
    for (const UIMediaSink* sink : Shown()) {
      shown_.push_back(sink->id);
      rows.Append(base::DictValue()
                      .Set("title", sink->friendly_name)
                      .Set("detail", "")
                      .Set("kind", sink->cast_modes.contains(MediaCastMode::TAB_MIRROR) ? "screen" : "speaker")
                      .Set("state", StateOf(*sink)));
    }
    base::DictValue all;
    all.Set("kind", "cast");
    all.Set("title", "");
    all.Set("isBusy", rows.empty() && !is_forbidden_);
    if (is_forbidden_) {
      all.Set("problem", "networkForbidden");
    }
    if (HasSite()) {
      all.Set("casts", Mode() == MediaCastMode::PRESENTATION ? "site" : "tab");
    }
    all.Set("rows", std::move(rows));
    Send(std::move(all));
  }

  void Cancel() override { delete this; }

  void Do(SelancarSheetAction action, int index, const std::u16string& text) override {
    switch (action) {
      case SELANCAR_SHEET_CHOOSE: {
        // By what was in the list when the person saw it.
        if (index < 0 || index >= static_cast<int>(shown_.size())) {
          return;
        }
        const auto sink = std::ranges::find(sinks_, shown_[index], &UIMediaSink::id);
        if (sink == sinks_.end() || sink->state == UIMediaSinkState::CONNECTING ||
            sink->state == UIMediaSinkState::DISCONNECTING) {
          return;
        }
        if (sink->route && sink->route->is_local()) {
          list_->StopCasting(std::string(sink->route->media_route_id()));
          return;
        }
        // Both can tell at once, and then the list of devices is another one.
        const std::string id = sink->id;
        if (sink->issue) {
          list_->ClearIssue(sink->issue->id());
        }
        chosen_ = id;
        list_->StartCasting(id, Mode());
        return;
      }
      case SELANCAR_SHEET_OTHER:
        wants_tab_ = !wants_tab_;
        Tell();
        return;
      case SELANCAR_SHEET_ACCEPT:
        return;
      case SELANCAR_SHEET_CANCEL:
        delete this;
        return;
    }
  }

  const bool is_from_page_;
  bool wants_tab_ = false;
  bool is_forbidden_ = false;
  std::string chosen_;
  std::vector<UIMediaSink> sinks_;
  std::vector<std::string> shown_;
  std::unique_ptr<media_router::MediaRouterUI> list_;
  base::WeakPtrFactory<CastSheet> weak_factory_{this};
};

bool May(content::WebContents* contents) {
  return contents && Engine::Get().Find(contents) && !Lists().contains(contents) &&
         media_router::MediaRouterEnabled(contents->GetBrowserContext());
}

}  // namespace

// static
void Cast::Open(content::WebContents* contents) {
  if (May(contents)) {
    new CastSheet(contents, nullptr);
  }
}

// static
void Cast::FromPage(content::WebContents* contents, std::unique_ptr<media_router::StartPresentationContext> context) {
  if (May(contents)) {
    new CastSheet(contents, std::move(context));
  } else {
    context->InvokeErrorCallback(blink::mojom::PresentationError(
        blink::mojom::PresentationErrorType::PRESENTATION_REQUEST_CANCELLED, "There is no place for a list."));
  }
}

// static
void Cast::Stop(Profile* profile, const char* route) {
  if (profile && media_router::MediaRouterEnabled(profile)) {
    media_router::MediaRouterFactory::GetApiForBrowserContext(profile)->TerminateRoute(route);
  }
}

}  // namespace selancar
