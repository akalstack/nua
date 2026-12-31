// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include <string>
#include <string_view>
#include <vector>

#include "base/compiler_specific.h"
#include "base/containers/span.h"
#include "base/no_destructor.h"
#include "nua/bridge/blocking.h"
#include "nua/bridge/browser_window.h"
#include "nua/bridge/drivers.h"
#include "nua/bridge/engine.h"
#include "nua/bridge/extension_center.h"
#include "nua/bridge/floating.h"
#include "nua/bridge/forms.h"
#include "nua/bridge/guard.h"
#include "nua/bridge/one_click.h"
#include "nua/bridge/page.h"
#include "nua/bridge/page_control.h"
#include "nua/bridge/page_menu.h"
#include "nua/bridge/passkeys.h"
#include "nua/bridge/passwords.h"
#include "nua/bridge/cast.h"
#include "nua/bridge/link_places.h"
#include "nua/bridge/permission_prompt.h"
#include "nua/bridge/share.h"
#include "nua/bridge/proxy.h"
#include "nua/bridge/sheets.h"
#include "nua/bridge/suggestion_list.h"
#include "nua/hooks.h"
#include "nua/permission_hook.h"
#include <algorithm>

#include "nua/public/nua_bridge.h"

namespace {

// Passwords are only filled in after a choice. Written as Chromium's own list of features.
constexpr std::string_view kOn =
    "fill-on-account-select,"
    // Pages can offer actions to AI, with or without a sign of Google's trial. Turns the kind in forms on too.
    "WebMCP,"
    // Lets scripts read whether the person asked sites not to sell what they know. The answer is no without the switch.
    "GlobalPrivacyControlApi";
// Parts that only work with Google's servers and that Nua has no place for.
constexpr std::string_view kOff =
    "AimEnabled,Glic,LensOverlay,OptimizationHints,OptimizationTargetPrediction,AutofillServerCommunication,"
    // A link stays in the browser, also when its site is an app here.
    "PwaNavigationCapturing,"
    // The window of macOS for sharing cannot leave out private windows, and knows no tabs.
    "UseSCContentSharingPicker,"
    // A window of Chromium's own over the tab, which has no place here, instead of the page that says it is not encrypted.
    "HttpsFirstDialogUi,"
    // The line at the foot of Chromium's new tab page. Only Chrome's own windows have what it takes, and the page ended the
    // app where that was not there, such as after "Back to safety" on a warning with no page before it.
    "NtpFooter";

// Chromium only reads the last switch of a name, so what a developer gives has to go into ours.
std::string TakeSwitch(std::string_view name, std::string_view ours, std::vector<const char*>& arguments) {
  std::string all = std::string(name).append(ours);
  // The first is the name of the program, whatever it says.
  auto [begin, end] = std::ranges::remove_if(arguments.begin() + (arguments.empty() ? 0 : 1), arguments.end(), [&](const char* argument) {
    const std::string_view text(argument);
    if (!text.starts_with(name)) {
      return false;
    }
    all.append(",").append(text.substr(name.size()));
    return true;
  });
  arguments.erase(begin, end);
  return all;
}

std::string& SafeBrowsingKey() {
  static base::NoDestructor<std::string> key;
  return *key;
}

}  // namespace

extern "C" int ChromeMain(int argc, const char** argv);

int NuaMain(int argc, const char** argv, const NuaClient* client) {
  if (!client || client->version != NUA_BRIDGE_VERSION) {
    return -1;
  }
  nua::Engine::Get().SetClient(client);
  SafeBrowsingKey() = client->safe_browsing_key ? client->safe_browsing_key : "";
  nua::GetHooks() = {.create_window = &nua::Engine::CreateWindow,
                          .create_fullscreen =
                              [](BrowserWindow* window) -> std::unique_ptr<ExclusiveAccessContext> {
                            return std::make_unique<nua::PageFullscreen>(
                                static_cast<nua::NuaWindow*>(window));
                          },
                          .create_main_parts = &nua::Engine::CreateMainParts,
                          .may_quit = &nua::Engine::MayQuit,
                          .add_throttles = &nua::Guard::AddThrottles,
                          .blocks_ads = &nua::Blocking::IsOn,
                          .ad_blocked = &nua::Blocking::Blocked,
                          .check_download = &nua::Guard::CheckDownload,
                          .menu_opens = &nua::MenuOpens,
                          .peeks_link = &nua::Engine::PeeksLink,
                          .holds_window = &nua::OneClick::HoldsWindow,
                          .comes_forward = &nua::Engine::ComesForward,
                          .open_page = &nua::Engine::WantsPage,
                          .offers_links = &nua::OffersLinks,
                          .page_hangs = &nua::Page::Hangs,
                          .dialog_manager = &nua::Guard::DialogManager,
                          .password_place = &nua::Passwords::PlaceFor,
                          .ask_to_save_password = &nua::Passwords::AskToSave,
                          .show_other_passwords = &nua::Passwords::ShowOther,
                          .show_one_time_codes = &nua::Passwords::ShowCodes,
                          .hide_other_passwords = &nua::Passwords::HideOther,
                          .create_suggestions = &nua::SuggestionList::Create,
                          .safe_browsing_key = [] { return SafeBrowsingKey().c_str(); },
                          .ask_to_save_address = &nua::Forms::AskToSaveAddress,
                          .ask_to_save_card = &nua::Forms::AskToSaveCard,
                          .create_passkey_sheet = &nua::CreatePasskeySheet,
                          .may_use_passkeys_of_mac = &nua::Passkeys::MayUse,
                          .app_is_whole =
                              [] {
                                const NuaClient& app = nua::Engine::Get().client();
                                return app.app_is_whole && app.app_is_whole(app.context);
                              },
                          .show_device_sheet = &nua::ShowDeviceSheet,
                          .cast_from_page = &nua::Cast::FromPage,
                          .ask_about_extension = &nua::ExtensionCenter::Ask,
                          .may_debug = &nua::Drivers::May,
                          .debugger_began = &nua::Drivers::Began,
                          .extension_failed = &nua::ExtensionCenter::Failed,
                          .create_share_picker = &nua::CreateSharePicker,
                          .create_share_mark = &nua::CreateShareMark,
                          .answer_proxy = &nua::AnswerProxy,
                          .create_floating_window = &nua::floating::Create,
                          .choose_in_list = &nua::page_control::Control::InList};

  nua::create_permission_prompt = &nua::CreatePermissionPrompt;

  // SAFETY: the main function of a program gets this array with this length.
  const auto given = UNSAFE_BUFFERS(base::span(argv, static_cast<size_t>(argc)));
  std::vector<const char*> arguments(given.begin(), given.end());
  const std::string on = TakeSwitch("--enable-features=", kOn, arguments);
  const std::string off = TakeSwitch("--disable-features=", kOff, arguments);
  // The interface opens its own window, and has its own welcome.
  arguments.insert(arguments.begin() + (argc > 0 ? 1 : 0),
                   {on.c_str(), off.c_str(), "--no-startup-window", "--no-first-run", "--no-default-browser-check"});
  arguments.push_back(nullptr);
  return ChromeMain(static_cast<int>(arguments.size()) - 1, arguments.data());
}

const NuaEngine* NuaGetEngine() {
  return nua::Engine::Table();
}
