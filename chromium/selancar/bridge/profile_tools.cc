// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/profile_tools.h"

#include <algorithm>
#include <set>
#include <string>

#include "base/strings/string_split.h"
#include "chrome/browser/browser_process.h"
#include "chrome/browser/content_settings/host_content_settings_map_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "chrome/common/pref_names.h"
#include "components/autofill/core/common/autofill_prefs.h"
#include "components/content_settings/core/browser/cookie_settings.h"
#include "components/content_settings/core/browser/host_content_settings_map.h"
#include "components/content_settings/core/common/content_settings_pattern.h"
#include "components/content_settings/core/common/pref_names.h"
#include "components/embedder_support/pref_names.h"
#include "components/performance_manager/public/user_tuning/prefs.h"
#include "components/prefs/pref_service.h"
#include "components/privacy_sandbox/privacy_sandbox_prefs.h"
#include "components/safe_browsing/core/common/safe_browsing_prefs.h"
#include "components/signin/public/base/signin_pref_names.h"
#include "components/spellcheck/browser/pref_names.h"
#include "components/translate/core/browser/translate_pref_names.h"
#include "components/universal_optout/prefs.h"

namespace selancar {

void KeepToItself(Profile* profile) {
  PrefService* settings = profile->GetPrefs();
  for (const char* name : {
           // What people type, in the address line and in pages.
           prefs::kSearchSuggestEnabled,
           spellcheck::prefs::kSpellCheckUseSpellingService,
           // Chrome's account, and pages it would offer in Chrome's own windows.
           ::prefs::kSigninAllowedOnNextStartup,
           translate::prefs::kOfferTranslateEnabled,
           embedder_support::kAlternateErrorPagesEnabled,
           prefs::kEnableMediaRouter,
           // Reports about dangerous pages. The warnings themselves stay.
           prefs::kSafeBrowsingScoutReportingEnabled,
           // The code on the back of a card.
           autofill::prefs::kAutofillPaymentCvcStorage,
           // Advertising.
           prefs::kPrivacySandboxM1TopicsEnabled,
           prefs::kPrivacySandboxM1FledgeEnabled,
           prefs::kPrivacySandboxM1AdMeasurementEnabled,
       }) {
    settings->SetBoolean(name, false);
  }
  // Each time a card is filled in.
  settings->SetBoolean(autofill::prefs::kAutofillPaymentMethodsMandatoryReauth, true);
}

void Choose(Profile* profile, SelancarChoice choice, int value) {
  PrefService* settings = profile->GetPrefs();
  switch (choice) {
    case SELANCAR_CHOICE_SPELLING:
      settings->SetBoolean(spellcheck::prefs::kSpellCheckEnable, value != 0);
      break;
    case SELANCAR_CHOICE_SMALLEST_TEXT:
      settings->SetInteger(prefs::kWebKitMinimumFontSize, std::clamp(value, 0, 24));
      break;
    case SELANCAR_CHOICE_SECURE_FIRST:
      settings->SetBoolean(prefs::kHttpsOnlyModeEnabled, value > 1);
      settings->SetBoolean(prefs::kHttpsFirstBalancedMode, value > 0);
      break;
    case SELANCAR_CHOICE_OTHER_SITES:
      settings->SetInteger(prefs::kCookieControlsMode,
                           static_cast<int>(value ? content_settings::CookieControlsMode::kBlockThirdParty
                                                  : content_settings::CookieControlsMode::kIncognitoOnly));
      break;
    case SELANCAR_CHOICE_DO_NOT_SELL:
      settings->SetBoolean(universal_optout::prefs::kUniversalOptOutEnabled, value != 0);
      break;
  }
}

void SetEnergySaver(SelancarEnergySaver level) {
  // Chromium counts them the same way.
  g_browser_process->local_state()->SetInteger(
      performance_manager::user_tuning::prefs::kBatterySaverModeState, static_cast<int>(level));
}

void AllowOtherSites(Profile* profile, const char* sites) {
  HostContentSettingsMap* map = HostContentSettingsMapFactory::GetForProfile(profile);
  const auto any = ContentSettingsPattern::Wildcard();
  std::set<ContentSettingsPattern> wanted;
  for (const auto& site : base::SplitString(sites, ",", base::TRIM_WHITESPACE, base::SPLIT_WANT_NONEMPTY)) {
    const auto pattern = ContentSettingsPattern::FromString("[*.]" + site);
    if (pattern.IsValid() && !pattern.MatchesAllHosts()) {
      wanted.insert(pattern);
    }
  }
  for (const ContentSettingPatternSource& rule : map->GetSettingsForOneType(ContentSettingsType::COOKIES)) {
    // The rule for all sites is Chromium's own.
    if (rule.primary_pattern == any && !rule.secondary_pattern.MatchesAllHosts() &&
        !wanted.erase(rule.secondary_pattern)) {
      map->SetContentSettingCustomScope(any, rule.secondary_pattern, ContentSettingsType::COOKIES,
                                        CONTENT_SETTING_DEFAULT);
    }
  }
  for (const ContentSettingsPattern& pattern : wanted) {
    map->SetContentSettingCustomScope(any, pattern, ContentSettingsType::COOKIES, CONTENT_SETTING_ALLOW);
  }
}

}  // namespace selancar
