// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#ifndef SELANCAR_BRIDGE_BOOKMARKS_H_
#define SELANCAR_BRIDGE_BOOKMARKS_H_

#include <optional>
#include <set>
#include <string>
#include <vector>

#include "base/functional/callback.h"
#include "base/memory/raw_ptr.h"
#include "base/memory/weak_ptr.h"
#include "base/scoped_observation.h"
#include "base/uuid.h"
#include "base/values.h"
#include "components/bookmarks/browser/bookmark_model.h"
#include "components/bookmarks/browser/bookmark_model_observer.h"
#include "selancar/public/selancar_bridge.h"

class Profile;

namespace selancar {

// The bookmarks as extensions see them. The interface has the main list, and Chromium follows it. What an extension changes
// is told to the interface, one change after the other, so that nothing else in its list moves.
//
// Each bookmark has the same id on both sides. The interface has one list where Chromium has three folders: what is new goes
// into the bar, and what an extension put into another one stays there.
class Bookmarks : public bookmarks::BookmarkModelObserver {
 public:
  Bookmarks(SelancarProfileID id, Profile* profile);
  ~Bookmarks() override;

  // Everything that is there, once it is loaded. See bookmarks_read in selancar_bridge.h.
  void Read(SelancarTextDone done, void* context);
  void Set(const std::string& json);

  // bookmarks::BookmarkModelObserver:
  void BookmarkModelLoaded(bool ids_reassigned) override;
  void BookmarkModelBeingDeleted() override;
  void BookmarkNodeMoved(const bookmarks::BookmarkNode* old_parent, size_t old_index,
                         const bookmarks::BookmarkNode* new_parent, size_t new_index) override;
  void BookmarkNodeAdded(const bookmarks::BookmarkNode* parent, size_t index, bool added_by_user) override;
  void BookmarkNodeRemoved(const bookmarks::BookmarkNode* parent, size_t old_index, const bookmarks::BookmarkNode* node,
                           const std::set<GURL>& no_longer_bookmarked, const base::Location& location) override;
  void BookmarkNodeChanged(const bookmarks::BookmarkNode* node) override;
  void BookmarkNodeFaviconChanged(const bookmarks::BookmarkNode* node) override {}
  void BookmarkNodeChildrenReordered(const bookmarks::BookmarkNode* node) override;
  void BookmarkAllUserNodesRemoved(const std::set<GURL>& removed_urls, const base::Location& location) override;

 private:
  void Apply(const std::string& json);
  void Arrange(const base::ListValue& items, const bookmarks::BookmarkNode* parent, std::set<base::Uuid>& wanted);
  void RemoveOthers(const bookmarks::BookmarkNode* folder, const std::set<base::Uuid>& wanted);
  // Where a bookmark is, for the list of the interface.
  void AddPlace(const bookmarks::BookmarkNode* parent, size_t index, base::DictValue& news) const;
  void Tell(base::DictValue news);
  void SendNews();

  const SelancarProfileID id_;
  raw_ptr<bookmarks::BookmarkModel> model_;
  // Set while the interface changes the list. It must not hear its own changes back.
  bool is_applying_ = false;
  std::optional<std::string> next_;
  std::vector<base::OnceClosure> waiting_;
  base::ListValue news_;
  base::ScopedObservation<bookmarks::BookmarkModel, bookmarks::BookmarkModelObserver> observation_{this};
  base::WeakPtrFactory<Bookmarks> weak_factory_{this};
};

}  // namespace selancar

#endif  // SELANCAR_BRIDGE_BOOKMARKS_H_
