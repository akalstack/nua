// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef NUA_BRIDGE_PASSWORDS_H_
#define NUA_BRIDGE_PASSWORDS_H_

#include <map>
#include <memory>
#include <string>
#include <vector>

#include "base/functional/callback.h"
#include "base/memory/raw_ptr.h"
#include "components/password_manager/core/browser/ui/saved_passwords_presenter.h"
#include "nua/hooks.h"
#include "nua/public/nua_bridge.h"

class Profile;

namespace autofill {
class AutofillClient;
class FormFieldData;
}  // namespace autofill

namespace content {
class WebContents;
}

namespace gfx {
class RectF;
}

namespace password_manager {
class PasswordFormManagerForUI;
}

namespace nua {

// The passwords of one profile. Chromium keeps them, finds the forms and fills them in. This says who may, asks the
// person, and lists them for the interface.
//
// Nothing in here may write a password, a user name or a site to a log.
class Passwords : public password_manager::SavedPasswordsPresenter::Observer {
 public:
  Passwords(NuaProfileID id, Profile* profile);
  ~Passwords() override;

  void SetPlace(NuaPasswordPlace place);
  // What the person chose, unless an extension has taken over.
  PasswordPlace place() const;

  // For nua::Hooks.
  static PasswordPlace PlaceFor(const password_manager::PasswordManagerClient* client);
  static void AskToSave(content::WebContents* contents,
                        std::unique_ptr<password_manager::PasswordFormManagerForUI> form,
                        bool is_update);
  static void ShowOther(password_manager::PasswordManagerClient* client,
                        password_manager::PasswordManagerDriver* driver,
                        const gfx::RectF& field);

  static void ShowCodes(autofill::AutofillClient& client, const autofill::FormFieldData& field);
  static void HideOther(content::WebContents* contents);

  static void Answer(uint64_t question, NuaPasswordAnswer answer, const char* username);
  // The tab is gone, and with it everything that waits for an answer.
  static void Forget(NuaPageID page);
  // Fills in what another program knows, where ShowOther asked for it.
  static void FillOther(uint64_t request, const char* username, const char* password);

  // JSON, without any password.
  void List(NuaTextDone done, void* context);
  void Reveal(const std::string& id, NuaTextDone done, void* context);
  // - id: Empty for a new one.
  void Save(const std::string& id,
            const std::string& url,
            const std::string& username,
            const std::string& password,
            NuaTextDone done,
            void* context);
  void Delete(const std::string& id);
  // Sites that are never asked about.
  void ForgetSite(const std::string& site);
  void Import(const std::string& json, bool replaces, NuaTextDone done, void* context);

 private:
  using Entry = password_manager::CredentialUIEntry;

  // Reads them from the disk first, when nobody has asked yet.
  void WhenReady(base::OnceClosure body);
  void Loaded();
  std::optional<Entry> Find(const std::string& id);

  // password_manager::SavedPasswordsPresenter::Observer:
  void OnSavedPasswordsChanged(const password_manager::PasswordStoreChangeList& changes) override;

  const NuaProfileID id_;
  const raw_ptr<Profile> profile_;
  NuaPasswordPlace place_ = NUA_PASSWORDS_OFF;
  std::unique_ptr<password_manager::SavedPasswordsPresenter> presenter_;
  bool is_loaded_ = false;
  std::vector<base::OnceClosure> waiting_;
};

}  // namespace nua

#endif  // NUA_BRIDGE_PASSWORDS_H_
