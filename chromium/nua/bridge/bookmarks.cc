// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/bookmarks.h"

#include <map>
#include <utility>

#include "base/auto_reset.h"
#include "base/functional/bind.h"
#include "base/json/json_reader.h"
#include "base/json/json_writer.h"
#include "base/location.h"
#include "base/strings/utf_string_conversions.h"
#include "base/task/sequenced_task_runner.h"
#include "base/time/time.h"
#include "chrome/browser/bookmarks/bookmark_model_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "components/bookmarks/browser/bookmark_node.h"
#include "components/bookmarks/common/bookmark_metrics.h"
#include "selancar/bridge/engine.h"
#include "url/gurl.h"

namespace selancar {

using bookmarks::BookmarkModel;
using bookmarks::BookmarkNode;
using bookmarks::metrics::BookmarkEditSource;

namespace {

constexpr auto kOurs = BookmarkModel::NodeTypeForUuidLookup::kLocalOrSyncableNodes;

base::DictValue Describe(const BookmarkNode& node) {
  auto about = base::DictValue()
                   .Set("id", node.uuid().AsLowercaseString())
                   .Set("title", base::UTF16ToUTF8(node.GetTitle()))
                   .Set("added", node.date_added().InSecondsFSinceUnixEpoch());
  if (node.is_url()) {
    about.Set("url", node.url().spec());
  }
  return about;
}

base::ListValue DescribeAll(const BookmarkNode& folder) {
  base::ListValue all;
  for (const auto& node : folder.children()) {
    base::DictValue about = Describe(*node);
    if (node->is_folder()) {
      about.Set("children", DescribeAll(*node));
    }
    all.Append(std::move(about));
  }
  return all;
}

int CountPages(const BookmarkNode& node) {
  if (node.is_url()) {
    return 1;
  }
  int count = 0;
  for (const auto& child : node.children()) {
    count += CountPages(*child);
  }
  return count;
}

}  // namespace

Bookmarks::Bookmarks(SelancarProfileID id, Profile* profile)
    : id_(id), model_(BookmarkModelFactory::GetForBrowserContext(profile)) {
  observation_.Observe(model_.get());
}

Bookmarks::~Bookmarks() = default;

void Bookmarks::Read(SelancarTextDone done, void* context) {
  if (!model_) {
    done(context, false, "The profile is closing.");
    return;
  }
  if (!model_->loaded()) {
    waiting_.push_back(base::BindOnce(&Bookmarks::Read, base::Unretained(this), done, context));
    return;
  }
  // They are in it, and must not come a second time as news.
  news_.clear();
  base::ListValue all;
  for (const BookmarkNode* root : {model_->bookmark_bar_node(), model_->other_node(), model_->mobile_node()}) {
    for (base::Value& node : DescribeAll(*root)) {
      all.Append(std::move(node));
    }
  }
  done(context, true, base::WriteJson(all).value_or("[]").c_str());
}

void Bookmarks::Set(const std::string& json) {
  if (!model_) {
    return;
  }
  if (!model_->loaded()) {
    next_ = json;
    return;
  }
  // The interface made this list before it heard of these. It sends another one after the news.
  if (!news_.empty()) {
    SendNews();
    return;
  }
  Apply(json);
}

void Bookmarks::BookmarkModelLoaded(bool) {
  for (base::OnceClosure& body : std::exchange(waiting_, {})) {
    std::move(body).Run();
  }
  if (next_) {
    Set(*std::exchange(next_, std::nullopt));
  }
}

void Bookmarks::BookmarkModelBeingDeleted() {
  observation_.Reset();
  model_ = nullptr;
}

void Bookmarks::Apply(const std::string& json) {
  std::optional<base::Value> items = base::JSONReader::Read(json, base::JSON_PARSE_RFC);
  // What cannot be read must not empty the list.
  if (!items || !items->is_list()) {
    return;
  }
  base::AutoReset<bool> applying(&is_applying_, true);
  model_->BeginExtensiveChanges();
  std::set<base::Uuid> wanted;
  Arrange(items->GetList(), model_->bookmark_bar_node(), wanted);
  // Last, because what stays may have come out of a folder that goes.
  for (const BookmarkNode* root : {model_->bookmark_bar_node(), model_->other_node(), model_->mobile_node()}) {
    RemoveOthers(root, wanted);
  }
  model_->EndExtensiveChanges();
}

void Bookmarks::Arrange(const base::ListValue& items, const BookmarkNode* parent, std::set<base::Uuid>& wanted) {
  const bool is_top = parent == model_->bookmark_bar_node();
  // How many are in their place already, in each folder.
  std::map<const BookmarkNode*, size_t> places;
  for (const base::Value& value : items) {
    const base::DictValue* item = value.GetIfDict();
    const std::string* id = item ? item->FindString("id") : nullptr;
    const base::Uuid uuid = id ? base::Uuid::ParseCaseInsensitive(*id) : base::Uuid();
    if (!uuid.is_valid() || wanted.contains(uuid)) {
      continue;
    }
    const std::string* address = item->FindString("url");
    const GURL url(address ? *address : std::string());
    const std::string* name = item->FindString("title");
    const std::u16string title = name ? base::UTF8ToUTF16(*name) : std::u16string();
    const BookmarkNode* node = model_->GetNodeByUuid(uuid, kOurs);
    if ((address && !url.is_valid()) || (node && node->is_permanent_node())) {
      continue;
    }
    if (node && node->is_url() != (address != nullptr)) {
      model_->Remove(node, BookmarkEditSource::kOther, FROM_HERE);
      node = nullptr;
    }
    const BookmarkNode* folder = parent;
    if (is_top && node && (node->parent() == model_->other_node() || node->parent() == model_->mobile_node())) {
      folder = node->parent();
    }
    const size_t place = places[folder]++;
    if (!node) {
      const base::Time added = base::Time::FromSecondsSinceUnixEpoch(item->FindDouble("added").value_or(0));
      node = address ? model_->AddURL(folder, place, title, url, nullptr, added, uuid)
                     : model_->AddFolder(folder, place, title, nullptr, added, uuid);
    } else {
      if (node->parent() != folder || folder->GetIndexOf(node) != place) {
        model_->Move(node, folder, place);
      }
      if (node->GetTitle() != title) {
        model_->SetTitle(node, title, BookmarkEditSource::kOther);
      }
      if (address && node->url() != url) {
        model_->SetURL(node, url, BookmarkEditSource::kOther);
      }
    }
    wanted.insert(uuid);
    if (const base::ListValue* children = item->FindList("children"); children && node->is_folder()) {
      Arrange(*children, node, wanted);
    }
  }
}

void Bookmarks::RemoveOthers(const BookmarkNode* folder, const std::set<base::Uuid>& wanted) {
  for (size_t i = folder->children().size(); i > 0; --i) {
    const BookmarkNode* node = folder->children()[i - 1].get();
    if (!wanted.contains(node->uuid())) {
      model_->Remove(node, BookmarkEditSource::kOther, FROM_HERE);
    } else if (node->is_folder()) {
      RemoveOthers(node, wanted);
    }
  }
}

void Bookmarks::AddPlace(const BookmarkNode* parent, size_t index, base::DictValue& news) const {
  news.Set("parent", parent->is_permanent_node() ? "" : parent->uuid().AsLowercaseString());
  if (index > 0) {
    news.Set("after", parent->children()[index - 1]->uuid().AsLowercaseString());
  } else if (parent == model_->bookmark_bar_node() || !parent->is_permanent_node()) {
    news.Set("after", "");
  }
  // Without it: at the end, because the other two folders come after the bar.
}

void Bookmarks::BookmarkNodeMoved(const BookmarkNode*, size_t, const BookmarkNode* parent, size_t index) {
  auto news = base::DictValue().Set("kind", "moved").Set("id", parent->children()[index]->uuid().AsLowercaseString());
  AddPlace(parent, index, news);
  Tell(std::move(news));
}

void Bookmarks::BookmarkNodeAdded(const BookmarkNode* parent, size_t index, bool) {
  // Comes once more for everything in a folder.
  base::DictValue news = Describe(*parent->children()[index]);
  news.Set("kind", "added");
  AddPlace(parent, index, news);
  Tell(std::move(news));
}

void Bookmarks::BookmarkNodeRemoved(const BookmarkNode*, size_t, const BookmarkNode* node, const std::set<GURL>&,
                                    const base::Location&) {
  Tell(base::DictValue()
           .Set("kind", "removed")
           .Set("id", node->uuid().AsLowercaseString())
           .Set("count", CountPages(*node)));
}

void Bookmarks::BookmarkNodeChanged(const BookmarkNode* node) {
  base::DictValue news = Describe(*node);
  news.Set("kind", "changed");
  Tell(std::move(news));
}

void Bookmarks::BookmarkNodeChildrenReordered(const BookmarkNode* folder) {
  base::ListValue ids;
  for (const auto& node : folder->children()) {
    ids.Append(node->uuid().AsLowercaseString());
  }
  Tell(base::DictValue()
           .Set("kind", "sorted")
           .Set("parent", folder->is_permanent_node() ? "" : folder->uuid().AsLowercaseString())
           .Set("ids", std::move(ids)));
}

void Bookmarks::BookmarkAllUserNodesRemoved(const std::set<GURL>&, const base::Location&) {
  Tell(base::DictValue().Set("kind", "cleared"));
}

void Bookmarks::Tell(base::DictValue news) {
  if (is_applying_) {
    return;
  }
  // Many come at once when an extension brings a whole list.
  if (news_.empty()) {
    base::SequencedTaskRunner::GetCurrentDefault()->PostTask(
        FROM_HERE, base::BindOnce(&Bookmarks::SendNews, weak_factory_.GetWeakPtr()));
  }
  news_.Append(std::move(news));
}

void Bookmarks::SendNews() {
  if (news_.empty()) {
    return;
  }
  const std::string all = base::WriteJson(std::exchange(news_, {})).value_or("[]");
  const SelancarClient& client = Engine::Get().client();
  client.bookmarks_changed(client.context, id_, all.c_str());
}

}  // namespace selancar
