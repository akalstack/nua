// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_FORMS_H_
#define NUA_BRIDGE_FORMS_H_

#include <stdint.h>

#include <optional>

#include "base/functional/callback.h"
#include "base/memory/weak_ptr.h"
#include "nua/public/nua_bridge.h"

class Profile;

namespace autofill {
class AutofillProfile;
class CreditCard;
}

namespace content {
class WebContents;
}

namespace nua {

// The addresses and cards that Chromium fills into forms. Chromium keeps them, encrypted for the numbers of cards. The
// interface asks before one is saved, and only ever hears the last four digits.
class Forms {
 public:
  using Decided = base::OnceCallback<void(std::optional<bool>)>;  // Nothing when nobody answered

  // For nua::Hooks.
  static void AskToSaveAddress(content::WebContents* contents,
                               const autofill::AutofillProfile& address,
                               bool is_update,
                               Decided decided);
  static void AskToSaveCard(content::WebContents* contents,
                            const autofill::CreditCard& card,
                            Decided decided);

  static void Answer(uint64_t question, bool yes);
  // The page went on or is gone.
  static void Forget(NuaPageID page);

  static void List(Profile* profile, NuaTextDone done, void* context);
  static void Save(Profile* profile, const char* json, NuaTextDone done, void* context);
  static void Delete(Profile* profile, const char* id);

 private:
  static void ListWhenSettled(base::WeakPtr<Profile> profile, int tries, NuaTextDone done, void* context);
};

}  // namespace nua

#endif  // NUA_BRIDGE_FORMS_H_
