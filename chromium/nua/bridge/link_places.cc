// Copyright 2026 akalstack
// SPDX-License-Identifier: GPL-3.0-only

#include "selancar/bridge/link_places.h"

#include <algorithm>
#include <optional>

#include "base/json/json_reader.h"
#include "base/values.h"
#include "chrome/browser/custom_handlers/protocol_handler_registry_factory.h"
#include "chrome/browser/profiles/profile.h"
#include "components/custom_handlers/protocol_handler.h"
#include "components/custom_handlers/protocol_handler_registry.h"
#include "content/public/browser/render_frame_host.h"
#include "content/public/browser/web_contents.h"
#include "net/base/url_util.h"
#include "selancar/bridge/engine.h"
#include "selancar/bridge/page.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace selancar {

namespace {

using custom_handlers::ProtocolHandler;
using custom_handlers::ProtocolHandlerRegistry;

// The interface has words for these.
constexpr const char* kSchemes[] = {"mailto", "webcal"};

ProtocolHandlerRegistry* RegistryOf(content::BrowserContext* context) {
  return ProtocolHandlerRegistryFactory::GetForBrowserContext(context);
}

}  // namespace

bool OffersLinks(content::RenderFrameHost* frame, const std::string& scheme, const GURL& url) {
  content::WebContents* contents = content::WebContents::FromRenderFrameHost(frame);
  Page* page = contents ? Engine::Get().Find(contents) : nullptr;
  // Not for a frame of somebody else, which the person does not see as a site of its own, and never while AI has the page.
  if (!page || page->is_used_by_ai() || !frame->IsInPrimaryMainFrame() || !std::ranges::contains(kSchemes, scheme) ||
      !(url.SchemeIs("https") || net::IsLocalhost(url)) || !frame->GetLastCommittedOrigin().IsSameOriginWith(url)) {
    return true;
  }
  if (!RegistryOf(contents->GetBrowserContext())->IsRegistered(ProtocolHandler::CreateProtocolHandler(scheme, url))) {
    const SelancarClient& client = Engine::Get().client();
    client.page_offers_links(client.context, page->id(), scheme.c_str(), url.spec().c_str());
  }
  return true;
}

void SetLinkPlaces(Profile* profile, const std::string& json) {
  const std::optional<base::DictValue> places = base::JSONReader::ReadDict(json, base::JSON_PARSE_RFC);
  if (!places) {
    return;
  }
  ProtocolHandlerRegistry* registry = RegistryOf(profile);
  for (const char* scheme : kSchemes) {
    const std::string* address = places->FindString(scheme);
    const std::optional<ProtocolHandler> wanted =
        address ? std::make_optional(ProtocolHandler::CreateProtocolHandler(scheme, GURL(*address))) : std::nullopt;
    for (const ProtocolHandler& handler : registry->GetHandlersFor(scheme)) {
      // Those of an extension belong to it.
      if (!handler.extension_id() && !(wanted && handler.IsEquivalent(*wanted))) {
        registry->RemoveHandler(handler);
      }
    }
    if (wanted && wanted->IsValid()) {
      registry->RemoveIgnoredHandler(*wanted);
      registry->OnAcceptRegisterProtocolHandler(*wanted);
    }
  }
}

}  // namespace selancar
