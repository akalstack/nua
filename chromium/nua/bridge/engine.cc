// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "base/strings/string_util.h"
#include "chrome/grit/branded_strings.h"
#include "chrome/grit/generated_resources.h"
#include "components/strings/grit/components_branded_strings.h"
#include "nua/bridge/bookmarks.h"
#include "nua/bridge/link_places.h"
#include "nua/bridge/engine.h"

#include <algorithm>
#include <string>
#include <utility>
#include <vector>

#include "base/auto_reset.h"
#include "base/check.h"
#include "base/files/file_path.h"
#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/single_thread_task_runner.h"
#include "base/token.h"
#include "base/values.h"
#include "chrome/browser/content_settings/host_content_settings_map_factory.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/chrome_browser_main_extra_parts.h"
#include "chrome/browser/devtools/chrome_devtools_manager_delegate.h"
#include "chrome/browser/lifetime/application_lifetime.h"
#include "chrome/browser/profiles/keep_alive/profile_keep_alive_types.h"
#include "chrome/browser/profiles/keep_alive/scoped_profile_keep_alive.h"
#include "chrome/browser/printing/print_view_manager_common.h"
#include "chrome/browser/profiles/delete_profile_helper.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/profiles/profile_destroyer.h"
#include "chrome/browser/profiles/profile_manager.h"
#include "chrome/browser/profiles/profile_metrics.h"
#include "chrome/browser/ui/browser_window/public/browser_window_interface.h"
#include "chrome/browser/ui/browser_window/public/create_browser_window.h"
#include "chrome/browser/ui/exclusive_access/exclusive_access_manager.h"
#include "chrome/browser/ui/navigator/browser_navigator.h"
#include "chrome/browser/ui/navigator/browser_navigator_params.h"
#include "chrome/browser/ui/tabs/tab_enums.h"
#include "chrome/browser/ui/tabs/tab_model.h"
#include "chrome/browser/ui/tabs/tab_strip_model.h"
#include "chrome/browser/ui/unload_controller.h"
#include "chrome/common/pref_names.h"
#include "components/content_settings/core/common/content_settings.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "components/sessions/content/session_tab_helper.h"
#include "components/tabs/public/tab_interface.h"
#include "content/public/browser/page_navigator.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/render_process_host.h"
#include "components/tab_groups/tab_group_color.h"
#include "components/tab_groups/tab_group_visual_data.h"
#include "content/public/browser/web_contents.h"
#include "components/tabs/public/tab_group.h"
#include "nua/bridge/floating.h"
#include "chrome/browser/ui/tabs/tab_group_model.h"
#include "extensions/browser/unpacked_installer.h"
#include "extensions/common/extension.h"
#include "nua/bridge/browser_window.h"
#include "nua/bridge/devices.h"
#include "nua/bridge/docked_tools.h"
#include "nua/bridge/downloads.h"
#include "nua/bridge/drivers.h"
#include "nua/bridge/extension_buttons.h"
#include "nua/bridge/extension_center.h"
#include "nua/bridge/extension_keys.h"
#include "nua/bridge/native.h"
#include "nua/bridge/offers.h"
#include "nua/bridge/page.h"
#include "nua/bridge/page_control.h"
#include "nua/bridge/page_menu.h"
#include "nua/bridge/page_tools.h"
#include "nua/bridge/paper.h"
#include "nua/bridge/passkeys.h"
#include "nua/bridge/passwords.h"
#include "nua/bridge/profile_tools.h"
#include "nua/bridge/proxy.h"
#include "nua/bridge/share.h"
#include "nua/bridge/side_panel.h"
#include "nua/bridge/site_apps.h"
#include "nua/bridge/site_data.h"
#include "nua/bridge/site_permissions.h"
#include "nua/bridge/forms.h"
#include "nua/bridge/cast.h"
#include "nua/bridge/sheets.h"
#include "nua/bridge/suggestion_list.h"
#include "nua/bridge/whole_picture.h"
#include "ui/base/page_transition_types.h"
#include "ui/base/resource/resource_bundle.h"
#include "url/gurl.h"

namespace nua {

namespace {

NuaPageID IdOf(content::WebContents* contents) {
  return sessions::SessionTabHelper::IdForTab(contents).id();
}

class MainParts : public ChromeBrowserMainExtraParts {
 public:
  void PostBrowserStart() override {
    Engine::Get().Start();
  }
  void PostMainMessageLoopRun() override { Engine::Get().Stop(); }
};

// Runs `body` when the page still exists. The interface may hold an id a little longer than we do.
template <typename Body>
void WithPage(NuaPageID id, Body body) {
  if (Page* page = Engine::Get().Find(id)) {
    body(*page);
  }
}

template <typename Body>
void WithCenter(NuaProfileID id, Body body) {
  if (ExtensionCenter* center = Engine::Get().CenterOf(id)) {
    body(*center);
  }
}

// There are none before the start and after the end.
template <typename Body>
void WithDownloads(Body body) {
  if (Downloads* downloads = Engine::Get().downloads()) {
    body(*downloads);
  }
}

// Answers with a failure when there are none.
template <typename Body>
void WithPasswords(NuaProfileID id, NuaTextDone done, void* context, Body body) {
  if (Passwords* passwords = Engine::Get().PasswordsOf(id)) {
    body(*passwords);
  } else {
    done(context, false, "The profile is not ready.");
  }
}

// Answers with a failure when there is none.
page_control::Control* ControlOf(NuaPageID id, NuaTextDone done, void* context) {
  Page* page = Engine::Get().Find(id);
  if (page && page->HasWarning()) {
    done(context, false, "Only the person can go past this warning.");
    return nullptr;
  }
  if (page && page->control()) {
    return page->control();
  }
  done(context, false, page ? "The page is not controlled." : "The page is closed.");
  return nullptr;
}

void LoadExtension(NuaProfileID id, const char* path, NuaTextDone done, void* context) {
  Profile* profile = Engine::Get().ProfileOf(id);
  if (!profile) {
    return done(context, false, "The profile is not ready.");
  }
  // Chromium turns extensions from a folder off without it.
  profile->GetPrefs()->SetBoolean(prefs::kExtensionsUIDeveloperMode, true);
  auto installer = extensions::UnpackedInstaller::Create(profile);
  installer->set_be_noisy_on_failure(false);
  installer->set_completion_callback(base::BindOnce(
      [](NuaTextDone done, void* context, const extensions::Extension* extension,
         const base::FilePath&, const std::u16string& error) {
        const std::string text = extension ? extension->id() : base::UTF16ToUTF8(error);
        done(context, extension != nullptr, text.c_str());
      },
      done, context));
  installer->Load(base::FilePath::FromUTF8Unsafe(path));
}

void SetMemorySaver(NuaMemorySaver level) {
  namespace prefs = performance_manager::user_tuning::prefs;
  PrefService* settings = g_browser_process->local_state();
  if (level != NUA_MEMORY_SAVER_OFF) {
    // Chromium counts the same three levels from 0.
    settings->SetInteger(prefs::kMemorySaverModeAggressiveness,
                         static_cast<int>(level) - NUA_MEMORY_SAVER_LIGHT);
  }
  settings->SetInteger(prefs::kMemorySaverModeState,
                       static_cast<int>(level == NUA_MEMORY_SAVER_OFF
                                            ? prefs::MemorySaverModeState::kDisabled
                                            : prefs::MemorySaverModeState::kEnabled));
}

const NuaEngine kTable = {
    .version = NUA_BRIDGE_VERSION,
    .profile_open = [](const char* folder) { return Engine::Get().OpenProfile(folder); },
    .profile_open_private = [](NuaProfileID id) { return Engine::Get().OpenPrivate(id); },
    .profile_close = [](NuaProfileID id) { Engine::Get().CloseProfile(id, false); },
    .profile_delete = [](NuaProfileID id) { Engine::Get().CloseProfile(id, true); },
    .window_open = [](NuaProfileID profile,
                      void* window) { return Engine::Get().OpenWindow(profile, window); },
    .window_set_active = [](NuaWindowID id,
                            bool active) { Engine::Get().SetActive(id, active); },
    .window_close = [](NuaWindowID id) { Engine::Get().CloseWindow(id); },
    .page_open = [](NuaWindowID window, const char* url,
                    bool active) { return Engine::Get().Open(window, url, active); },
    .page_give = [](int request, NuaPageID id) { Engine::Get().GivePage(request, id); },
    .page_close = [](NuaPageID id) { Engine::Get().Close(id); },
    .page_activate = [](NuaPageID id) { Engine::Get().Activate(id); },
    .page_move = [](NuaPageID id, NuaWindowID window, int index,
                    bool pinned) { Engine::Get().Move(id, window, index, pinned); },
    .window_group = [](NuaWindowID window, const char* json) { Engine::Get().Group(window, json); },
    .page_view = [](NuaPageID id) -> void* {
      Page* page = Engine::Get().Find(id);
      return page ? page->NativeView() : nullptr;
    },
    .page_focus = [](NuaPageID id) { WithPage(id, [](Page& page) { page.Focus(); }); },
    .page_takes_text =
        [](NuaPageID id) {
          bool takes = false;
          WithPage(id, [&](Page& page) { takes = page.contents()->IsFocusedElementEditable(); });
          return takes;
        },
    .page_load = [](NuaPageID id,
                    const char* url) { WithPage(id, [&](Page& page) { page.Load(GURL(url)); }); },
    .page_show = [](NuaPageID id, const char* html,
                    const char* url) { WithPage(id, [&](Page& page) { page.Show(html, GURL(url)); }); },
    .page_open_anyway = [](NuaPageID id) { WithPage(id, [](Page& page) { page.OpenAnyway(); }); },
    .page_back = [](NuaPageID id) { WithPage(id, [](Page& page) { page.GoBack(); }); },
    .page_forward = [](NuaPageID id) { WithPage(id, [](Page& page) { page.GoForward(); }); },
    .page_reload = [](NuaPageID id) { WithPage(id, [](Page& page) { page.Reload(); }); },
    .page_stop = [](NuaPageID id) { WithPage(id, [](Page& page) { page.Stop(); }); },
    .page_restore = [](NuaWindowID window, const uint8_t* data, size_t length,
                       bool active) { return Engine::Get().Restore(window, data, length, active); },
    .page_state =
        [](NuaPageID id, NuaDataVisitor visitor, void* context) {
          WithPage(id, [&](Page& page) { VisitState(page.contents(), visitor, context); });
        },
    .page_find =
        [](NuaPageID id, const char* text, bool forward, NuaFindDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->finder().Find(text, forward, done, context);
          } else {
            done(context, 0, 0);
          }
        },
    .page_find_stop =
        [](NuaPageID id) { WithPage(id, [](Page& page) { page.finder().Stop(); }); },
    .page_zoom = [](NuaPageID id,
                    double factor) { WithPage(id, [&](Page& page) { SetZoom(page.contents(), factor); }); },
    .site_zoom =
        [](NuaProfileID id, const char* host, double factor) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetSiteZoom(profile, host, factor);
          }
        },
    .page_print =
        [](NuaPageID id) {
          WithPage(id, [](Page& page) { printing::StartBasicPrint(page.contents()); });
        },
    .page_mute = [](NuaPageID id,
                    bool on) { WithPage(id, [&](Page& page) { page.contents()->SetAudioMuted(on); }); },
    .page_media =
        [](NuaPageID id, NuaMediaAction action, double value) {
          WithPage(id, [&](Page& page) {
            if (page.media()) {
              page.media()->Do(action, value);
            }
          });
        },
    .page_listen = [](NuaPageID id, bool on) { WithPage(id, [&](Page& page) { page.Listen(on); }); },
    .page_menu_picture =
        [](NuaPageID id, NuaImageDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          TakeMenuPicture(page ? content::RenderFrameHost::FromID(page->menu_frame()) : nullptr,
                          page ? page->menu_picture() : GURL(), done, context);
        },
    .page_media_watch =
        [](NuaPageID id, bool on) {
          WithPage(id, [&](Page& page) {
            if (page.media()) {
              page.media()->Watch(on);
            }
          });
        },
    .page_captions =
        [](NuaPageID id, bool on) {
          WithPage(id, [&](Page& page) {
            if (page.media()) {
              page.media()->TurnCaptions(on);
            }
          });
        },
    .floating_do = &floating::Do,
    .floating_moves = &floating::Moves,
    .fullscreen_end =
        [](NuaWindowID id) {
          if (NuaWindow* window = Engine::Get().WindowFor(id)) {
            ExclusiveAccessManager::From(window->browser())->ExitExclusiveAccess();
          }
        },
    .page_wait = [](NuaPageID id) { WithPage(id, [](Page& page) { page.Wait(); }); },
    .page_end = [](NuaPageID id) { WithPage(id, [](Page& page) { page.End(); }); },
    .page_inspect =
        [](NuaPageID id, const char* at) {
          WithPage(id, [&](Page& page) { OpenTools(page.contents(), at); });
        },
    .page_tools_place =
        [](NuaPageID id, const char* place, const char* remembered) {
          WithPage(id, [&](Page& page) { PlaceTools(page.contents(), place, remembered); });
        },
    .page_source =
        [](NuaPageID id) {
          WithPage(id, [](Page& page) { page.contents()->GetPrimaryMainFrame()->ViewSource(); });
        },
    .page_memory = [](NuaPageID id) -> int64_t {
      Page* page = Engine::Get().Find(id);
      return page ? MemoryUse(page->contents()) : 0;
    },
    .page_process = [](NuaPageID id) -> int {
      Page* page = Engine::Get().Find(id);
      const base::Process* process =
          page && page->contents()->GetPrimaryMainFrame()->GetProcess()->IsReady()
              ? &page->contents()->GetPrimaryMainFrame()->GetProcess()->GetProcess()
              : nullptr;
      return process && process->IsValid() ? process->Pid() : 0;
    },
    .page_whole_picture =
        [](NuaPageID id, NuaTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && !page->HasWarning()) {
            TakeWholePicture(page->contents(), done, context);
          } else {
            done(context, false, "The page cannot be drawn.");
          }
        },
    .page_pdf =
        [](NuaPageID id, NuaTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && !page->HasWarning()) {
            MakePDF(page->contents(), done, context);
          } else {
            done(context, false, "The page cannot be drawn.");
          }
        },
    .permissions_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          if (SitePermissions* permissions = Engine::Get().PermissionsOf(id)) {
            done(context, true, permissions->List().c_str());
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .permission_set =
        [](NuaProfileID id, const char* site, const char* name, NuaPermission answer) {
          if (SitePermissions* permissions = Engine::Get().PermissionsOf(id)) {
            permissions->Set(site, name, answer);
          }
        },
    .profile_choose =
        [](NuaProfileID id, NuaChoice choice, int value) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Choose(profile, choice, value);
          }
        },
    .profile_set_proxy =
        [](NuaProfileID id, const char* server, const char* name, const char* password, NuaDone done,
           void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetProxy(profile, server, name, password, base::BindOnce(done, context));
          } else {
            done(context);
          }
        },
    .text_of =
        [](NuaProfileID id, const char* url, size_t limit, NuaTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            LoadText(profile, GURL(url), limit, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .set_secure_names = [](const char* mode, const char* server) { return SetSecureNames(mode, server); },
    .devices_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Devices::List(profile, base::BindOnce(
                                       [](NuaTextDone done, void* context, std::string found) {
                                         done(context, true, found.c_str());
                                       },
                                       done, context));
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .device_choose =
        [](NuaProfileID id, const char* device) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            Devices::ChooseForAll(profile, device);
          }
        },
    .site_device_choose =
        [](NuaProfileID id, const char* site, NuaDevice kind, const char* device) {
          Profile* profile = Engine::Get().ProfileOf(id);
          if (Devices* devices = Engine::Get().devices(); devices && profile) {
            devices->ChooseForSite(profile, site, kind, device);
          }
        },
    .page_devices =
        [](NuaPageID id, NuaTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            Devices::InUse(page->contents(), base::BindOnce(
                                                 [](NuaTextDone done, void* context, std::string found) {
                                                   done(context, true, found.c_str());
                                                 },
                                                 done, context));
          } else {
            done(context, false, "The page is gone.");
          }
        },
    .page_device_choose =
        [](NuaPageID id, NuaDevice kind, const char* device) {
          WithPage(id, [&](Page& page) { Devices::Change(page.contents(), kind, device); });
        },
    .share_list = &ListForShare,
    .share_answer = &AnswerShare,
    .share_stop = &StopShare,
    .downloads_set_place =
        [](const char* folder, bool asks) {
          WithDownloads([&](Downloads& all) { all.SetPlace(base::FilePath::FromUTF8Unsafe(folder), asks); });
        },
    .download_pause = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Pause(id); }); },
    .download_resume = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Resume(id); }); },
    .download_cancel = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Cancel(id); }); },
    .download_keep = [](uint64_t id) { WithDownloads([&](Downloads& all) { all.Keep(id); }); },
    .downloads_forget =
        [](NuaProfileID id, const char* urls, double since) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            WithDownloads([&](Downloads& all) { all.Forget(profile, urls, since); });
          }
        },
    .page_sleep =
        [](NuaPageID id, NuaTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Sleep(done, context);
          } else {
            done(context, false, "There is no such page.");
          }
        },
    .set_memory_saver = &SetMemorySaver,
    .set_awake_sites =
        [](NuaProfileID id, const char* sites) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetAwakeSites(profile, sites);
          }
        },
    .history_delete =
        [](NuaProfileID id, const char* urls) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            DeleteFromHistory(profile, urls);
          }
        },
    .history_put_back =
        [](NuaProfileID id, const char* pages) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            PutBackIntoHistory(profile, pages);
          }
        },
    .history_delete_since =
        [](NuaProfileID id, double since) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            DeleteHistorySince(profile, since);
          }
        },
    .history_delete_site =
        [](NuaProfileID id, const char* site) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            DeleteHistoryOfSite(profile, site);
          }
        },
    .bookmarks_read =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          if (Bookmarks* bookmarks = Engine::Get().BookmarksOf(id)) {
            bookmarks->Read(done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .bookmarks_set =
        [](NuaProfileID id, const char* json) {
          if (Bookmarks* bookmarks = Engine::Get().BookmarksOf(id)) {
            bookmarks->Set(json);
          }
        },
    .page_app_install =
        [](NuaPageID id, NuaTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && !page->HasWarning()) {
            InstallApp(page->contents(), done, context);
          } else {
            done(context, false, "The page is not there.");
          }
        },
    .apps_list = [](NuaProfileID id, NuaTextDone done,
                    void* context) { ListApps(Engine::Get().ProfileOf(id), done, context); },
    .app_open = [](NuaProfileID id, const char* app) { OpenApp(Engine::Get().ProfileOf(id), app); },
    .app_remove = [](NuaProfileID id, const char* app, NuaTextDone done,
                     void* context) { RemoveApp(Engine::Get().ProfileOf(id), app, done, context); },
    .link_places_set =
        [](NuaProfileID id, const char* json) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            SetLinkPlaces(profile, json);
          }
        },
    .cookies_allow_sites =
        [](NuaProfileID id, const char* sites) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            AllowOtherSites(profile, sites);
          }
        },
    .energy_saver_set = &SetEnergySaver,
    .data_clear =
        [](NuaProfileID id, double since, const char* site, NuaTextDone done,
           void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ClearData(profile, since, site, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .data_reach =
        [](const char* site, NuaTextDone done, void* context) {
          done(context, true, ReachOf(site).c_str());
        },
    .cookies_list =
        [](NuaProfileID id, const char* host, NuaTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ListCookies(profile, host, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .cookies_import =
        [](NuaProfileID id, const char* json, const void* values, size_t size,
           NuaTextDone done, void* context) {
          if (Profile* profile = Engine::Get().ProfileOf(id)) {
            ImportCookies(profile, json, values, size, done, context);
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .page_snapshot =
        [](NuaPageID id, NuaImageDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Snapshot(done, context);
          } else {
            done(context, nullptr);
          }
        },
    .page_did_render =
        [](NuaPageID id, NuaDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->DidRender(done, context);
          } else {
            done(context);
          }
        },
    .page_activity =
        [](NuaPageID id, bool* is_playing, bool* is_capturing, bool* is_edited) {
          WithPage(id, [&](Page& page) { page.Activity(is_playing, is_capturing, is_edited); });
        },
    .page_control = [](NuaPageID id,
                       bool on) { WithPage(id, [&](Page& page) { page.SetControlled(on); }); },
    .page_read =
        [](NuaPageID id, NuaTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page_control::Read(page->contents(), done, context);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_scroll =
        [](NuaPageID id, double dx, double dy, NuaTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Scroll(dx, dy, done, context);
          }
        },
    .page_type =
        [](NuaPageID id, const char* text, NuaTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Type(text, done, context);
          }
        },
    .page_press =
        [](NuaPageID id, double x, double y, NuaTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Press(x, y, done, context);
          }
        },
    .page_key =
        [](NuaPageID id, const char* name, NuaTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Key(name, done, context);
          }
        },
    .page_choose =
        [](NuaPageID id, double x, double y, const char* words, int number, NuaTextDone done,
           void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Choose(x, y, base::UTF8ToUTF16(words), number, done, context);
          }
        },
    .page_click =
        [](NuaPageID id, int element, NuaTextDone done, void* context) {
          if (auto* control = ControlOf(id, done, context)) {
            control->Click(element, done, context);
          }
        },
    .page_run =
        [](NuaPageID id, const char* script, NuaTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            page->Run(script, done, context);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_frames =
        [](NuaPageID id, NuaTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          done(context, page != nullptr, page ? page->Frames().c_str() : "The page is closed.");
        },
    .page_run_in =
        [](NuaPageID id, int frame, const char* script, NuaTextDone done, void* context) {
          Page* page = Engine::Get().Find(id);
          if (page && frame) {
            page->Run(script, done, context, frame);
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_offers =
        [](NuaPageID id, NuaTextDone done, void* context) {
          if (ControlOf(id, done, context)) {
            Engine::Get().Find(id)->offers()->List(done, context);
          }
        },
    .page_use_offer =
        [](NuaPageID id, const char* offer, const char* input, NuaTextDone done, void* context) {
          if (ControlOf(id, done, context)) {
            Engine::Get().Find(id)->offers()->Use(offer, input, done, context);
          }
        },
    .page_stop_offer = [](NuaPageID id, bool tells_page) {
          WithPage(id, [&](Page& page) { page.StopOffer(tells_page); });
        },
    .page_paper =
        [](NuaPageID id, bool with_text, NuaTextDone done, void* context) {
          if (Page* page = Engine::Get().Find(id)) {
            paper::Read(page->contents(), with_text,
                        base::BindOnce([](NuaTextDone done, void* context,
                                          std::string said) { done(context, true, said.c_str()); },
                                       done, context));
          } else {
            done(context, false, "The page is closed.");
          }
        },
    .page_paper_show = [](NuaPageID id, int number) {
      WithPage(id, [&](Page& page) { paper::Show(page.contents(), number); });
    },
    .page_guard = [](NuaPageID id,
                     bool on) { WithPage(id, [&](Page& page) { page.SetGuarded(on); }); },
    .page_answer = &Page::Answer,
    .blocking_rules = [](const char* path, const char* version) { Blocking::Use(path, version); },
    .blocking_version = [](NuaTextDone done, void* context) { done(context, true, Blocking::Version().c_str()); },
    .blocking_set = [](NuaProfileID id, bool on, const char* off, const char* opens) {
      Engine::Get().SetBlocking(id, Blocking::Read(on, off ? off : "", opens ? opens : ""));
    },
    .page_blocked = [](NuaPageID id) -> int {
      Page* page = Engine::Get().Find(id);
      return page ? Blocking::Count(page->contents()) : 0;
    },
    .passwords_set_place = [](NuaProfileID id, NuaPasswordPlace place) {
      Engine::Get().SetPasswordPlace(id, place);
    },
    .suggestion_select = &SuggestionList::Select,
    .suggestion_accept = &SuggestionList::Accept,
    .suggestions_close = &SuggestionList::Close,
    .password_answer = &Passwords::Answer,
    .password_fill = &Passwords::FillOther,
    .form_answer = &Forms::Answer,
    .sheet_act = &Sheet::Act,
    .cast_open = [](NuaPageID id) { WithPage(id, [](Page& page) { Cast::Open(page.contents()); }); },
    .cast_stop = [](NuaProfileID id, const char* route) { Cast::Stop(Engine::Get().ProfileOf(id), route); },
    .passkeys_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          Passkeys::List(Engine::Get().ProfileOf(id), done, context);
        },
    .passkey_rename =
        [](NuaProfileID id, const char* passkey, const char* name, NuaTextDone done, void* context) {
          Passkeys::Rename(Engine::Get().ProfileOf(id), passkey, name, done, context);
        },
    .passkey_delete =
        [](NuaProfileID id, const char* passkey, NuaTextDone done, void* context) {
          Passkeys::Delete(Engine::Get().ProfileOf(id), passkey, done, context);
        },
    .passkeys_delete_all =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          Passkeys::DeleteAll(Engine::Get().ProfileOf(id), done, context);
        },
    .forms_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          Forms::List(Engine::Get().ProfileOf(id), done, context);
        },
    .form_save =
        [](NuaProfileID id, const char* json, NuaTextDone done, void* context) {
          Forms::Save(Engine::Get().ProfileOf(id), json, done, context);
        },
    .form_delete = [](NuaProfileID id,
                      const char* entry) { Forms::Delete(Engine::Get().ProfileOf(id), entry); },
    .passwords_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          WithPasswords(id, done, context, [&](Passwords& all) { all.List(done, context); });
        },
    .password_reveal =
        [](NuaProfileID id, const char* entry, NuaTextDone done, void* context) {
          WithPasswords(id, done, context,
                        [&](Passwords& all) { all.Reveal(entry, done, context); });
        },
    .password_save =
        [](NuaProfileID id, const char* entry, const char* url, const char* username,
           const char* password, NuaTextDone done, void* context) {
          WithPasswords(id, done, context, [&](Passwords& all) {
            all.Save(entry, url, username, password, done, context);
          });
        },
    .password_delete =
        [](NuaProfileID id, const char* entry) {
          if (Passwords* all = Engine::Get().PasswordsOf(id)) {
            all->Delete(entry);
          }
        },
    .password_forget_site =
        [](NuaProfileID id, const char* site) {
          if (Passwords* all = Engine::Get().PasswordsOf(id)) {
            all->ForgetSite(site);
          }
        },
    .passwords_import =
        [](NuaProfileID id, const char* json, bool replaces, NuaTextDone done,
           void* context) {
          WithPasswords(id, done, context,
                        [&](Passwords& all) { all.Import(json, replaces, done, context); });
        },
    .extensions_visit =
        [](NuaWindowID window, NuaExtensionVisitor visitor, void* context) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->Visit(visitor, context);
          }
        },
    .extension_press =
        [](NuaWindowID window, const char* id) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->Press(id);
          }
        },
    .extension_load = &LoadExtension,
    .popup_close =
        [](NuaWindowID window) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->HideActivePopup();
          }
        },
    .side_panel_close =
        [](NuaWindowID id) {
          if (NuaWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->Close();
          }
        },
    .side_panel_open =
        [](NuaWindowID id, const char* extension) {
          if (NuaWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->Open(extension);
          }
        },
    .side_panel_cover =
        [](NuaWindowID id, bool covered) {
          if (NuaWindow* window = Engine::Get().WindowFor(id)) {
            window->side_panel()->set_covered(covered);
          }
        },
    .extension_set_access =
        [](NuaWindowID window, const char* id, NuaSiteAccess access) {
          if (ExtensionButtons* buttons = Engine::Get().ExtensionsOf(window)) {
            buttons->SetAccess(id, access);
          }
        },
    .extension_stop_driving = &Drivers::Stop,
    .extension_allow_driving = &Drivers::Allow,
    .extensions_key =
        [](NuaWindowID id, void* event) {
          NuaWindow* window = Engine::Get().WindowFor(id);
          return window && window->keys()->Press(native::KeyOf(event));
        },
    .extension_answer = &ExtensionCenter::Answer,
    .extensions_list =
        [](NuaProfileID id, NuaTextDone done, void* context) {
          if (ExtensionCenter* center = Engine::Get().CenterOf(id)) {
            done(context, true, center->List().c_str());
          } else {
            done(context, false, "The profile is not ready.");
          }
        },
    .extension_set_enabled =
        [](NuaProfileID id, const char* extension, bool on) {
          WithCenter(id, [&](ExtensionCenter& center) { center.SetEnabled(extension, on); });
        },
    .extension_set_private =
        [](NuaProfileID id, const char* extension, bool allowed) {
          WithCenter(id, [&](ExtensionCenter& center) { center.SetPrivate(extension, allowed); });
        },
    .extension_set_shortcut =
        [](NuaProfileID id, const char* extension, const char* command, const char* keys) {
          WithCenter(id, [&](ExtensionCenter& center) {
            center.SetShortcut(extension, command, keys);
          });
        },
    .extension_remove =
        [](NuaProfileID id, const char* extension) {
          WithCenter(id, [&](ExtensionCenter& center) { center.Remove(extension); });
        },
    .tasks_record = [](bool on) { Engine::Get().task_clock().Record(on); },
    .tasks_visit = [](NuaTaskVisitor visitor,
                      void* context) { Engine::Get().task_clock().Visit(visitor, context); },
    .quit = [] { Engine::Get().Quit(); },
};

}  // namespace

Engine::Home::Home() = default;
Engine::Home::~Home() = default;

Engine::Engine() = default;
Engine::~Engine() = default;

// static
Engine& Engine::Get() {
  static base::NoDestructor<Engine> engine;
  return *engine;
}

// static
const NuaEngine* Engine::Table() {
  return &kTable;
}

// static
BrowserWindow* Engine::CreateWindow(BrowserWindowInterface* browser) {
  Engine& engine = Get();
  // Chromium makes its own window for what the interface did not ask for: pop-ups, DevTools, and windows that an
  // extension opens.
  if (!engine.making_ || browser->GetType() != BrowserWindowInterface::Type::TYPE_NORMAL) {
    return nullptr;
  }
  Shell& shell = engine.shells_.at(engine.making_);
  auto* window = new NuaWindow(browser, engine.making_, shell.native_window, shell.is_active);
  shell.window = window;
  browser->GetTabStripModel()->AddObserver(&engine);
  return window;
}

// static
std::unique_ptr<ChromeBrowserMainExtraParts> Engine::CreateMainParts() {
  return std::make_unique<MainParts>();
}

// What the windows of site apps say comes from Chromium, also its name.
void SayOurName() {
  auto& texts = ui::ResourceBundle::GetSharedInstance();
  for (int id : {IDS_PRODUCT_NAME, IDS_SHORT_PRODUCT_NAME, IDS_APP_MENU_PRODUCT_NAME, IDS_OPEN_IN_CHROME,
                 IDS_APP_ALSO_DELETE_APPS_DATA, IDS_PAGE_INFO_INTERNAL_PAGE, IDS_ACCESSIBLE_BROWSER_WINDOW_TITLE_FORMAT,
                 IDS_APP_SHORTCUTS_SUBDIR_NAME}) {
    std::u16string text = texts.GetLocalizedString(id);
    base::ReplaceSubstringsAfterOffset(&text, 0, u"Chromium", u"Nua");
    texts.OverrideLocaleStringResource(id, text);
  }
}

void Engine::Start() {
  is_running_ = true;
  SayOurName();
  downloads_ = std::make_unique<Downloads>();
  devices_ = std::make_unique<Devices>();
  client_->ready(client_->context);
}

void Engine::Stop() {
  is_running_ = false;
  downloads_ = nullptr;
  devices_ = nullptr;
  task_clock_.Record(false);
  weak_factory_.InvalidateWeakPtrs();
  client_->will_quit(client_->context);
  floating::Stop();
  pages_.clear();
  homes_.clear();
}

void Engine::EachPage(base::RepeatingCallback<void(Page&)> body) {
  for (const auto& [id, page] : pages_) {
    body.Run(*page);
  }
}

Passwords* Engine::PasswordsOf(NuaProfileID id) {
  auto found = homes_.find(id);
  return found == homes_.end() ? nullptr : found->second.passwords.get();
}

Bookmarks* Engine::BookmarksOf(NuaProfileID id) {
  auto found = homes_.find(id);
  return found == homes_.end() ? nullptr : found->second.bookmarks.get();
}

Passwords* Engine::PasswordsOf(Profile* profile) {
  for (const auto& [id, home] : homes_) {
    if (home.profile && home.profile == profile->GetOriginalProfile()) {
      return home.passwords.get();
    }
  }
  return nullptr;
}

SitePermissions* Engine::PermissionsOf(NuaProfileID id) {
  auto found = homes_.find(id);
  Profile* profile = ProfileOf(id);
  if (found == homes_.end() || !profile) {
    return nullptr;
  }
  std::unique_ptr<SitePermissions>& permissions = found->second.permissions;
  if (!permissions || !permissions->IsOf(profile)) {
    permissions = std::make_unique<SitePermissions>(id, profile);
  }
  return permissions.get();
}

ExtensionCenter* Engine::CenterOf(NuaProfileID id) {
  auto found = homes_.find(id);
  return found == homes_.end() ? nullptr : found->second.extensions.get();
}

NuaProfileID Engine::ProfileIDOf(Profile* profile) const {
  for (const auto& [id, home] : homes_) {
    if (home.profile && home.profile == profile) {
      return id;
    }
  }
  return 0;
}

void Engine::SetPasswordPlace(NuaProfileID id, NuaPasswordPlace place) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  found->second.password_place = place;
  if (found->second.passwords) {
    found->second.passwords->SetPlace(place);
  }
}

void Engine::SetBlocking(NuaProfileID id, Blocking::Choice choice) {
  if (auto found = homes_.find(id); found != homes_.end()) {
    found->second.blocking = std::move(choice);
  }
}

Blocking::Choice Engine::BlockingOf(Profile* profile) {
  const NuaProfileID owner = profile ? ProfileIDOf(profile->GetOriginalProfile()) : 0;
  for (const auto& [id, home] : homes_) {
    if (owner && (profile->IsOffTheRecord() ? home.parent == owner : id == owner)) {
      return home.blocking;
    }
  }
  return {};
}

NuaWindow* Engine::WindowFor(NuaWindowID id) {
  auto found = shells_.find(id);
  return found == shells_.end() ? nullptr : found->second.window.get();
}

ExtensionButtons* Engine::ExtensionsOf(NuaWindowID id) {
  NuaWindow* window = WindowFor(id);
  return window ? window->extensions() : nullptr;
}

Profile* Engine::ProfileOf(NuaProfileID id) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return nullptr;
  }
  if (!found->second.parent) {
    return found->second.profile;
  }
  Profile* parent = ProfileOf(found->second.parent);
  return parent ? parent->GetPrimaryOTRProfile(/*create_if_needed=*/true) : nullptr;
}

NuaProfileID Engine::OpenProfile(const std::string& folder) {
  ProfileManager* manager = g_browser_process->profile_manager();
  // Only a name. Nothing may lead out of Chromium's folder.
  const base::FilePath name = base::FilePath::FromUTF8Unsafe(folder);
  CHECK(!name.empty() && name.BaseName() == name && !name.ReferencesParent());
  const base::FilePath path = manager->user_data_dir().Append(name);
  NuaProfileID id = 0;
  for (const auto& [known, home] : homes_) {
    if (home.folder == path) {
      id = known;
    }
  }
  if (!id) {
    id = ++last_id_;
    homes_[id].folder = path;
  }
  // The interface gets the id before the news about it.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(
                     [](base::WeakPtr<Engine> engine, const base::FilePath& path, NuaProfileID id) {
                       if (engine) {
                         g_browser_process->profile_manager()->CreateProfileAsync(
                             path, base::BindOnce(&Engine::ProfileLoaded, engine, id));
                       }
                     },
                     weak_factory_.GetWeakPtr(), path, id));
  return id;
}

void Engine::ProfileLoaded(NuaProfileID id, Profile* profile) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  if (profile && !found->second.profile) {
    found->second.profile = profile;
    KeepToItself(profile);
    // Chromium's preview is a page in a dialog of Chrome's own window. Also for a page that prints by itself.
    profile->GetPrefs()->SetBoolean(prefs::kPrintPreviewDisabled, true);
    // The interface decides when a video floats, by its own switch. Two would answer each other.
    HostContentSettingsMapFactory::GetForProfile(profile)->SetDefaultContentSetting(
        ContentSettingsType::AUTO_PICTURE_IN_PICTURE, CONTENT_SETTING_BLOCK);
    // The interface may close its last page and go on. Without this Chromium would let go of the profile.
    found->second.keep_alive =
        std::make_unique<ScopedProfileKeepAlive>(profile, ProfileKeepAliveOrigin::kBackgroundMode);
    found->second.passwords = std::make_unique<Passwords>(id, profile);
    found->second.passwords->SetPlace(found->second.password_place);
    found->second.extensions = std::make_unique<ExtensionCenter>(id, profile);
    found->second.bookmarks = std::make_unique<Bookmarks>(id, profile);
  }
  client_->profile_ready(client_->context, id, profile != nullptr);
}

NuaProfileID Engine::OpenPrivate(NuaProfileID parent) {
  for (const auto& [known, home] : homes_) {
    if (home.parent == parent) {
      return known;
    }
  }
  const NuaProfileID id = ++last_id_;
  homes_[id].parent = parent;
  return id;
}

void Engine::CloseProfile(NuaProfileID id, bool deletes) {
  auto found = homes_.find(id);
  if (found == homes_.end()) {
    return;
  }
  std::vector<NuaProfileID> privates;
  for (const auto& [known, home] : homes_) {
    if (home.parent == id) {
      privates.push_back(known);
    }
  }
  for (NuaProfileID known : privates) {
    CloseProfile(known, false);
  }
  std::vector<NuaWindowID> windows;
  for (const auto& [known, shell] : shells_) {
    if (shell.profile == id) {
      windows.push_back(known);
    }
  }
  for (NuaWindowID window : windows) {
    CloseWindow(window);
  }
  const base::FilePath folder = found->second.folder;
  if (found->second.parent) {
    // With a window, Chromium ends it when that window is gone. Asking about its cookies can have made one without.
    Profile* parent = ProfileOf(found->second.parent);
    homes_.erase(found);
    if (parent && parent->HasPrimaryOTRProfile() && windows.empty()) {
      ProfileDestroyer::DestroyOTRProfileWhenAppropriate(parent->GetPrimaryOTRProfile(false));
    }
    return;
  }
  homes_.erase(found);
  if (deletes) {
    g_browser_process->profile_manager()->GetDeleteProfileHelper().MaybeScheduleProfileForDeletion(
        folder, base::DoNothing(), ProfileMetrics::DELETE_PROFILE_SETTINGS);
  }
}

NuaWindowID Engine::OpenWindow(NuaProfileID profile, void* native_window) {
  const NuaWindowID id = ++last_id_;
  shells_[id] = {.profile = profile, .native_window = native_window};
  return id;
}

void Engine::CloseWindow(NuaWindowID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return;
  }
  if (NuaWindow* window = found->second.window) {
    // The native window may be gone right after this call, and Chromium's own only a moment later.
    window->Leave();
    if (TabStripModel* tabs = window->browser()->GetTabStripModel(); !tabs->empty()) {
      tabs->CloseAllTabs();
    } else {
      window->Close();
    }
  }
  shells_.erase(id);
}

Page* Engine::Find(NuaPageID id) {
  auto found = pages_.find(id);
  return found == pages_.end() ? nullptr : found->second.get();
}

Page* Engine::Find(content::WebContents* contents) {
  return Find(IdOf(contents));
}

NuaPageID Engine::PageOf(content::WebContents* contents) {
  return contents && Find(contents) ? IdOf(contents) : 0;
}

NuaWindowID Engine::WindowOf(TabStripModel* model) {
  for (const auto& [id, shell] : shells_) {
    if (shell.window && shell.window->browser()->GetTabStripModel() == model) {
      return id;
    }
  }
  return 0;
}

TabStripModel* Engine::TabsOf(NuaWindowID id) {
  NuaWindow* window = WindowFor(id);
  return window ? window->browser()->GetTabStripModel() : nullptr;
}

TabStripModel* Engine::Find(NuaPageID id, int* index) {
  Page* page = Find(id);
  if (!page) {
    return nullptr;
  }
  for (const auto& [window, shell] : shells_) {
    if (TabStripModel* tabs = TabsOf(window)) {
      *index = tabs->GetIndexOfWebContents(page->contents());
      if (*index != TabStripModel::kNoTab) {
        return tabs;
      }
    }
  }
  return nullptr;
}

void Engine::Quit() {
  is_quitting_ = true;
  // The person knows what is lost. Chromium would ask again, and leave half files behind.
  if (downloads_) {
    downloads_->CancelAll();
  }
  // With a port for Chromium's own tools, which only a check opens, it would stay without a window until they say so.
  ChromeDevToolsManagerDelegate::AllowBrowserToClose();
  chrome::AttemptUserExit();
}

// static
bool Engine::MayQuit() {
  Engine& engine = Get();
  // Before the start and after the end there is nobody to ask.
  if (engine.is_quitting_ || !engine.is_running_) {
    return true;
  }
  // Chromium would start the app again itself, but Nua's end forgets that, and could stay behind in the menu bar instead.
  // Its own way of starting again does neither.
  PrefService* local = g_browser_process->local_state();
  const bool to_start_again = local->GetBoolean(prefs::kRestartLastSessionOnShutdown);
  local->ClearPref(prefs::kRestartLastSessionOnShutdown);
  engine.client_->quit_asked(engine.client_->context, to_start_again);
  return false;
}

void Engine::SetActive(NuaWindowID id, bool active) {
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return;
  }
  found->second.is_active = active;
  if (found->second.window) {
    found->second.window->SetActive(active);
  }
}

void Engine::PlanUpdate() {
  if (is_update_planned_) {
    return;
  }
  is_update_planned_ = true;
  // One frame at 60 Hz. The first change after a pause goes out at once, so nothing feels late.
  constexpr base::TimeDelta kFrame = base::Hertz(60);
  const base::TimeDelta wait =
      std::max(base::TimeDelta(), last_update_ + kFrame - base::TimeTicks::Now());
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostDelayedTask(
      FROM_HERE, base::BindOnce(&Engine::SendUpdate, weak_factory_.GetWeakPtr()), wait);
}

void Engine::ExtensionsChanged(NuaWindowID window) {
  changed_extensions_.insert(window);
  PlanUpdate();
}

void Engine::SendUpdate() {
  is_update_planned_ = false;
  last_update_ = base::TimeTicks::Now();
  // The interface may close a page while it hears about it.
  std::vector<NuaPageID> ids;
  for (const auto& [id, page] : pages_) {
    ids.push_back(id);
  }
  for (NuaPageID id : ids) {
    if (Page* page = Find(id)) {
      page->SendIfChanged();
    }
  }
  for (NuaWindowID window : std::exchange(changed_extensions_, {})) {
    client_->extensions_changed(client_->context, window);
  }
}

NuaWindow* Engine::MakeWindow(NuaWindowID id) {
  auto found = shells_.find(id);
  if (found == shells_.end()) {
    return nullptr;
  }
  if (!found->second.window) {
    Profile* profile = ProfileOf(found->second.profile);
    if (!profile) {
      return nullptr;
    }
    downloads_->Watch(profile, found->second.profile);
    // Watches from now on.
    PermissionsOf(found->second.profile);
    base::AutoReset<NuaWindowID> making(&making_, id);
    CreateBrowserWindow(BrowserWindowCreateParams(*profile, /*from_user_gesture=*/true));
  }
  // Its last page closed a moment ago, and with it Chromium began to close the window. The next one is coming, so it stays.
  // Without this, closing any tab of it later would close all of them.
  if (NuaWindow* window = found->second.window; window && TabsOf(id)->empty()) {
    if (auto* unload = UnloadController::From(window->browser()); unload->is_attempting_to_close_browser()) {
      unload->CancelWindowClose();
    }
  }
  return found->second.window;
}

void Engine::WindowGone(NuaWindowID id, const NuaWindow* window) {
  // It may have another one by now.
  if (auto found = shells_.find(id); found != shells_.end() && found->second.window == window) {
    found->second.window = nullptr;
  }
}

NuaPageID Engine::Open(NuaWindowID window, const char* url, bool active) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  NuaWindow* place = MakeWindow(window);
  if (!place) {
    return 0;
  }
  NavigateParams params(place->browser(), GURL(url), ui::PAGE_TRANSITION_TYPED);
  params.disposition = active || TabsOf(window)->empty() ? WindowOpenDisposition::kNewForegroundTab
                                                         : WindowOpenDisposition::kNewBackgroundTab;
  params.window_action = NavigateParams::WindowAction::kNoAction;
  Navigate(&params);
  return params.navigated_or_inserted_contents ? IdOf(params.navigated_or_inserted_contents) : 0;
}

NuaPageID Engine::Restore(NuaWindowID window,
                               const uint8_t* data,
                               size_t length,
                               bool active) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  NuaWindow* place = MakeWindow(window);
  if (!place) {
    return 0;
  }
  content::WebContents* contents =
      OpenState(place->browser(), data, length, active || TabsOf(window)->empty());
  return contents ? IdOf(contents) : 0;
}

void Engine::Close(NuaPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int index = 0;
  if (TabStripModel* tabs = Find(id, &index)) {
    tabs->CloseWebContentsAt(
        index, TabCloseTypes::CLOSE_USER_GESTURE | TabCloseTypes::CLOSE_CREATE_HISTORICAL_TAB);
  }
}

void Engine::Activate(NuaPageID id) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int index = 0;
  if (TabStripModel* tabs = Find(id, &index); tabs && index != tabs->active_index()) {
    tabs->ActivateTabAt(index);
  }
}

void Engine::ComesForward(content::WebContents* contents) {
  const Engine& engine = Get();
  if (!engine.interface_acts_) {
    engine.client_->page_comes_forward(engine.client_->context, IdOf(contents));
  }
}

// static
bool Engine::WantsPage(Profile* profile, const GURL& url,
                       base::OnceCallback<void(content::WebContents*)> opened) {
  Engine& engine = Get();
  const NuaProfileID id = engine.ProfileIDOf(profile);
  if (!id || engine.is_quitting_ || !engine.is_running_) {
    return false;
  }
  const int request = ++engine.last_id_;
  engine.wanted_[request] = std::move(opened);
  engine.client_->page_wanted(engine.client_->context, id, url.spec().c_str(), request);
  return true;
}

void Engine::GivePage(int request, NuaPageID id) {
  auto waits = wanted_.extract(request);
  if (!waits.empty()) {
    int index = 0;
    TabStripModel* tabs = id ? Find(id, &index) : nullptr;
    std::move(waits.mapped()).Run(tabs ? tabs->GetWebContentsAt(index) : nullptr);
  }
}

void Engine::Move(NuaPageID id, NuaWindowID window, int index, bool pinned) {
  base::AutoReset<bool> acting(&interface_acts_, true);
  int from = 0;
  TabStripModel* tabs = Find(id, &from);
  if (!tabs) {
    return;
  }
  if (WindowOf(tabs) != window) {
    auto target = shells_.find(window);
    // Another profile has other cookies, so a page can never go there.
    if (target == shells_.end() || shells_.at(WindowOf(tabs)).profile != target->second.profile ||
        !MakeWindow(window)) {
      return;
    }
    base::AutoReset<bool> moving(&is_moving_, true);
    std::unique_ptr<tabs::TabModel> tab = tabs->DetachTabAtForInsertion(from);
    tabs = TabsOf(window);
    from = tabs->InsertDetachedTabAt(std::clamp(index, 0, tabs->count()), std::move(tab),
                                     pinned ? AddTabTypes::ADD_PINNED : AddTabTypes::ADD_NONE);
  }
  if (tabs->IsTabPinned(from) != pinned) {
    from = tabs->SetTabPinned(from, pinned);
  }
  if (from != index && tabs->ContainsIndex(index)) {
    tabs->MoveWebContentsAt(from, index, /*select_after_move=*/false);
  }
}

// Only for a link the person clicked. What a menu, a form or a script wants keeps its own window, and so does a page
// where AI works.
bool Engine::PeeksLink(content::WebContents* source, const content::OpenURLParams& params) {
  Engine& engine = Get();
  engine.peeks_from_ = 0;
  Page* page = source ? engine.Find(source) : nullptr;
  if (!page || page->guard() || !params.is_renderer_initiated || !params.user_gesture ||
      params.started_from_context_menu || params.post_data || !params.url.SchemeIsHTTPOrHTTPS()) {
    return false;
  }
  engine.peeks_from_ = IdOf(source);
  return true;
}

void Engine::OnTabStripModelChanged(TabStripModel* model,
                                    const TabStripModelChange& change,
                                    const TabStripSelectionChange& selection) {
  void* context = client_->context;
  const NuaWindowID window = WindowOf(model);
  switch (change.type()) {
    case TabStripModelChange::kInserted:
      if (is_moving_) {
        break;
      }
      for (const auto& added : change.GetInsert()->contents) {
        const NuaPageID id = IdOf(added.contents);
        pages_[id] = std::make_unique<Page>(id, added.contents);
        if (!interface_acts_) {
          tabs::TabInterface* opener = model->GetOpenerOfTabAt(added.index);
          const NuaPageID from = opener ? IdOf(opener->GetContents()) : 0;
          client_->page_opened(context, window, id, from, added.index, added.contents == selection.new_contents,
                               from && from == peeks_from_);
          peeks_from_ = 0;
        }
      }
      break;
    case TabStripModelChange::kRemoved:
      if (is_moving_) {
        break;
      }
      for (const auto& removed : change.GetRemove()->contents) {
        const NuaPageID id = IdOf(removed.contents);
        Passwords::Forget(id);
        Forms::Forget(id);
        ExtensionCenter::Forget(id);
        Drivers::Forget(id);
        pages_.erase(id);
        if (!interface_acts_) {
          client_->page_closed(context, id);
        }
      }
      break;
    case TabStripModelChange::kMoved:
      if (!interface_acts_) {
        const auto* move = change.GetMove();
        client_->page_moved(context, IdOf(move->contents), move->to_index,
                            model->IsTabPinned(move->to_index));
      }
      break;
    case TabStripModelChange::kReplaced: {
      // The same tab goes on with other contents. This is how Chromium unloads a tab.
      const auto* replace = change.GetReplace();
      const NuaPageID old_id = IdOf(replace->old_contents);
      const NuaPageID id = IdOf(replace->new_contents);
      Passwords::Forget(old_id);
      Forms::Forget(old_id);
      ExtensionCenter::Forget(old_id);
      Drivers::Forget(old_id);
      pages_.erase(old_id);
      pages_[id] = std::make_unique<Page>(id, replace->new_contents);
      client_->page_replaced(context, old_id, id);
      break;
    }
    case TabStripModelChange::kSelectionOnly:
      break;
  }
  if (selection.active_tab_changed() && selection.new_contents) {
    // Only when somebody chose it. Closing the page that is shown makes Chromium take the next one, often a moment after
    // the interface asked for it, and the interface has made its own choice by then. It may be a tab Chromium does not know.
    if (!interface_acts_ && change.type() == TabStripModelChange::kSelectionOnly) {
      client_->page_activated(context, IdOf(selection.new_contents));
    }
    ExtensionsChanged(window);
  }
}

void Engine::OnTabChangedAt(tabs::TabInterface* tab, TabChangeType type) {
  // Falling asleep has no event of its own on the page.
  if (Page* page = Find(tab->GetContents())) {
    page->Changed();
  }
}

// Chromium opens a link side by side in a split view of its own. The interface has another, so only the wish counts.
void Engine::OnSplitTabChanged(const SplitTabChange& change) {
  if (change.type != SplitTabChange::Type::kAdded) {
    return;
  }
  NuaPageID opener = 0;
  NuaPageID opened = 0;
  for (const auto& [tab, index] : change.GetAddedChange()->tabs()) {
    // The higher number is the newer page.
    const NuaPageID id = IdOf(tab->GetContents());
    opener = opened ? std::min(opened, id) : 0;
    opened = std::max(opened, id);
  }
  // Nobody may change the row while it tells about a change.
  base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(
      FROM_HERE, base::BindOnce(
                     [](NuaPageID opened, NuaPageID opener, split_tabs::SplitTabId split) {
                       Engine& engine = Engine::Get();
                       int index = 0;
                       TabStripModel* tabs = engine.Find(opened, &index);
                       if (!tabs) {
                         return;
                       }
                       if (tabs->ContainsSplit(split)) {
                         tabs->RemoveSplit(split);
                       }
                       engine.client_->page_beside(engine.client_->context, opened, opener);
                     },
                     opened, opener, change.split_id));
}

void Engine::OnTabPinnedStateChanged(tabs::TabHandle handle) {
  const tabs::TabInterface* tab = handle.Get();
  if (!interface_acts_ && tab) {
    int index = 0;
    const NuaPageID id = IdOf(tab->GetContents());
    if (TabStripModel* tabs = Find(id, &index)) {
      client_->page_moved(client_->context, id, index, tabs->IsTabPinned(index));
    }
  }
}

void Engine::TabGroupedStateChanged(TabStripModel* model,
                                    std::optional<tab_groups::TabGroupId>,
                                    std::optional<tab_groups::TabGroupId>,
                                    tabs::TabHandle) {
  TellGroups(model);
}

void Engine::OnTabGroupChanged(const TabGroupChange& change) {
  if (change.type == TabGroupChange::kVisualsChanged) {
    TellGroups(change.model);
  }
}

void Engine::TellGroups(TabStripModel* model) {
  if (interface_acts_ || is_moving_ || !model->SupportsTabGroups()) {
    return;
  }
  base::ListValue all;
  std::map<tab_groups::TabGroupId, base::ListValue> pages;
  std::vector<tab_groups::TabGroupId> order;
  for (int index = 0; index < model->count(); ++index) {
    const std::optional<tab_groups::TabGroupId> group = model->GetTabGroupForTab(index);
    // A page that is just being made has no number yet, and comes with its own message.
    if (group && model->group_model()->ContainsTabGroup(*group)) {
      if (!pages.contains(*group)) {
        order.push_back(*group);
      }
      pages[*group].Append(IdOf(model->GetWebContentsAt(index)));
    }
  }
  for (const tab_groups::TabGroupId& group : order) {
    const tab_groups::TabGroupVisualData* look = model->group_model()->GetTabGroup(group)->visual_data();
    all.Append(base::DictValue()
                   .Set("id", group.token().ToString())
                   .Set("name", look ? base::UTF16ToUTF8(look->title()) : std::string())
                   .Set("color", look ? static_cast<int>(look->color()) : 0)
                   .Set("folded", look && look->is_collapsed())
                   .Set("pages", std::move(pages[group])));
  }
  client_->groups_changed(client_->context, WindowOf(model), base::WriteJson(all).value_or("[]").c_str());
}

// The interface has the groups of the person. Chromium gets the same ones, so that extensions see them. Tabs only change
// their group when it is another one, because each change is an event for the extensions.
void Engine::Group(NuaWindowID window, const std::string& json) {
  TabStripModel* tabs = TabsOf(window);
  std::optional<base::DictValue> wish = base::JSONReader::ReadDict(json, base::JSON_PARSE_RFC);
  if (!tabs || !tabs->SupportsTabGroups() || !wish) {
    return;
  }
  base::AutoReset<bool> acting(&interface_acts_, true);
  struct Wanted {
    tab_groups::TabGroupId id;
    tab_groups::TabGroupVisualData look;
  };
  std::map<NuaPageID, tab_groups::TabGroupId> groups;
  std::vector<Wanted> looks;
  if (const base::ListValue* list = wish->FindList("groups")) {
    for (const base::Value& value : *list) {
      const base::DictValue& one = value.GetDict();
      const std::string* id = one.FindString("id");
      const std::string* name = one.FindString("name");
      const std::optional<base::Token> token = id ? base::Token::FromString(*id) : std::nullopt;
      const base::ListValue* pages = one.FindList("pages");
      const int color = one.FindInt("color").value_or(0);
      if (!token || token->is_zero() || !pages || color < 0 ||
          color >= static_cast<int>(tab_groups::TabGroupColorId::kNumEntries)) {
        continue;
      }
      const auto group = tab_groups::TabGroupId::FromRawToken(*token);
      looks.push_back({group, tab_groups::TabGroupVisualData(base::UTF8ToUTF16(name ? *name : std::string()),
                                                             static_cast<tab_groups::TabGroupColorId>(color),
                                                             one.FindBool("folded").value_or(false))});
      for (const base::Value& page : *pages) {
        groups.emplace(page.GetInt(), group);
      }
    }
  }
  std::vector<NuaPageID> order;
  if (const base::ListValue* list = wish->FindList("order")) {
    for (const base::Value& page : *list) {
      // Some may be in no window of Chromium any more.
      if (int index = 0; Find(page.GetInt(), &index) == tabs) {
        order.push_back(page.GetInt());
      }
    }
  }
  const auto wanted = [&](NuaPageID page) -> std::optional<tab_groups::TabGroupId> {
    auto found = groups.find(page);
    return found == groups.end() ? std::nullopt : std::optional(found->second);
  };
  const auto is_right = [&] {
    for (size_t index = 0; index < order.size(); ++index) {
      const int place = static_cast<int>(index);
      if (!tabs->ContainsIndex(place) || IdOf(tabs->GetWebContentsAt(place)) != order[index] ||
          tabs->GetTabGroupForTab(place) != wanted(order[index])) {
        return false;
      }
    }
    return true;
  };
  const auto regroup = [&] {
    for (const NuaPageID page : order) {
      int index = 0;
      Find(page, &index);
      const std::optional<tab_groups::TabGroupId> now = tabs->GetTabGroupForTab(index), next = wanted(page);
      if (now == next || tabs->IsTabPinned(index)) {
        continue;
      }
      if (next) {
        tabs->AddToGroupForRestore({index}, *next);
      } else {
        tabs->RemoveFromGroup(std::vector<int>{index});
      }
    }
  };
  if (!is_right()) {
    regroup();
    // Chromium keeps the tabs of a group together, and can have moved some for that. Then once more, without groups in the way.
    if (!is_right()) {
      std::vector<int> grouped;
      for (int index = 0; index < tabs->count(); ++index) {
        if (tabs->GetTabGroupForTab(index)) {
          grouped.push_back(index);
        }
      }
      if (!grouped.empty()) {
        tabs->RemoveFromGroup(grouped);
      }
      for (size_t index = 0; index < order.size(); ++index) {
        int from = 0;
        Find(order[index], &from);
        if (from != static_cast<int>(index)) {
          tabs->MoveWebContentsAt(from, static_cast<int>(index), /*select_after_move=*/false);
        }
      }
      regroup();
    }
  }
  for (const Wanted& one : looks) {
    if (tabs->group_model()->ContainsTabGroup(one.id)) {
      const tab_groups::TabGroupVisualData* now = tabs->group_model()->GetTabGroup(one.id)->visual_data();
      if (!now || *now != one.look) {
        tabs->ChangeTabGroupVisuals(one.id, one.look);
      }
    }
  }
}

}  // namespace nua
