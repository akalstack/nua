// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/site_apps.h"

#include <memory>
#include <optional>
#include <string>
#include <utility>

#include "base/functional/bind.h"
#include "base/functional/callback_helpers.h"
#include "base/json/json_writer.h"
#include "base/location.h"
#include "base/memory/weak_ptr.h"
#include "base/one_shot_event.h"
#include "base/strings/string_number_conversions.h"
#include "base/values.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/browser/web_applications/mojom/user_display_mode.mojom.h"
#include "chrome/browser/web_applications/web_app_command_scheduler.h"
#include "chrome/browser/web_applications/web_app_filter.h"
#include "chrome/browser/web_applications/web_app_install_info.h"
#include "chrome/browser/web_applications/web_app_install_params.h"
#include "chrome/browser/web_applications/web_app_provider.h"
#include "chrome/browser/web_applications/web_app_registrar.h"
#include "chrome/browser/web_applications/web_app_screenshot_fetcher.h"
#include "components/webapps/browser/install_result_code.h"
#include "components/webapps/browser/installable/installable_metrics.h"
#include "components/webapps/browser/uninstall_result_code.h"
#include "components/webapps/common/web_app_id.h"
#include "content/public/browser/web_contents.h"
#include "url/gurl.h"

namespace selancar {

namespace {

using web_app::WebAppProvider;

// A private window has no apps.
WebAppProvider* ProviderOf(Profile* profile) {
  return profile && !profile->IsOffTheRecord() ? WebAppProvider::GetForWebApps(profile) : nullptr;
}

base::DictValue Described(const web_app::WebAppRegistrar& apps, const webapps::AppId& id) {
  return base::DictValue()
      .Set("id", id)
      .Set("name", apps.GetAppShortName(id))
      .Set("url", apps.GetAppStartUrl(id).spec());
}

void Installed(base::WeakPtr<WebAppProvider> provider,
               SelancarTextDone done,
               void* context,
               const webapps::AppId& id,
               webapps::InstallResultCode code) {
  if (!provider || !webapps::IsSuccess(code)) {
    done(context, false, base::NumberToString(static_cast<int>(code)).c_str());
    return;
  }
  base::DictValue app = Described(provider->registrar_unsafe(), id);
  app.Set("isNew", code != webapps::InstallResultCode::kSuccessAlreadyInstalled);
  done(context, true, base::WriteJson(app).value_or("{}").c_str());
}

}  // namespace

void InstallApp(content::WebContents* contents, SelancarTextDone done, void* context) {
  WebAppProvider* provider = ProviderOf(Profile::FromBrowserContext(contents->GetBrowserContext()));
  if (!provider) {
    done(context, false, "This window has no apps.");
    return;
  }
  provider->scheduler().FetchManifestAndInstall(
      webapps::WebappInstallSource::MENU_BROWSER_TAB, contents->GetWeakPtr(),
      // The interface has asked already, or offers to take it back.
      base::BindOnce([](base::WeakPtr<web_app::WebAppScreenshotFetcher>, content::WebContents*,
                        std::unique_ptr<web_app::WebAppInstallInfo> info,
                        web_app::WebAppInstallationAcceptanceCallback accept) {
        info->user_display_mode = web_app::mojom::UserDisplayMode::kStandalone;
        // The page stays in its tab.
        std::move(accept).Run(true, std::move(info), base::DoNothing());
      }),
      base::BindOnce(&Installed, provider->AsWeakPtr(), done, context),
      web_app::FallbackBehavior::kUseFallbackInfoWhenNotInstallable);
}

void ListApps(Profile* profile, SelancarTextDone done, void* context) {
  WebAppProvider* provider = ProviderOf(profile);
  if (!provider) {
    done(context, true, "[]");
    return;
  }
  provider->on_registry_ready().Post(
      FROM_HERE, base::BindOnce(
                     [](base::WeakPtr<WebAppProvider> provider, SelancarTextDone done, void* context) {
                       base::ListValue all;
                       if (provider) {
                         const web_app::WebAppRegistrar& apps = provider->registrar_unsafe();
                         for (const webapps::AppId& id : apps.GetAppIds(web_app::WebAppFilter::InstalledByUser())) {
                           all.Append(Described(apps, id));
                         }
                       }
                       done(context, true, base::WriteJson(all).value_or("[]").c_str());
                     },
                     provider->AsWeakPtr(), done, context));
}

void OpenApp(Profile* profile, const char* app) {
  if (WebAppProvider* provider = ProviderOf(profile)) {
    provider->scheduler().LaunchApp(app, std::nullopt, base::DoNothing());
  }
}

void RemoveApp(Profile* profile, const char* app, SelancarTextDone done, void* context) {
  WebAppProvider* provider = ProviderOf(profile);
  if (!provider) {
    done(context, false, "The profile is not ready.");
    return;
  }
  provider->scheduler().RemoveUserUninstallableManagements(
      app, webapps::WebappUninstallSource::kAppMenu,
      base::BindOnce(
          [](SelancarTextDone done, void* context, webapps::UninstallResultCode code) {
            done(context, webapps::UninstallSucceeded(code), base::NumberToString(static_cast<int>(code)).c_str());
          },
          done, context));
}

}  // namespace selancar
