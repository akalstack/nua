//! Which pages an AI may open without a question after private things were read.
//!
//! An address can carry words to whoever runs the site. So an opening is free only when its address was there before
//! the AI could put anything into it: the person wrote it, a search gave it, a page that knows nothing private had it
//! as a link, or it is the front page of a site. Which of many links an AI takes says something as well, so a page
//! can only be followed for a while.

use super::Important;
use crate::actions::{ElementRole, PagePart};
use crate::site::{self, Place};
use crate::words;
use std::collections::{BTreeSet, HashMap};
use url::{Host, Url};

/// What a page can learn from the links an AI takes, in bits. A code of four digits has more than 13, so not even
/// that gets out, whether by one link of ten thousand or by ten links again and again.
const MOST_BITS: u32 = 13;
/// Front pages of sites that nobody but the AI named. Their names could spell something as well.
const MOST_FRONT_PAGES: usize = 6;
const AGAIN_BITS: u32 = 3;

/// In front of a site, these say nothing. Any other name could be a message to it.
const USUAL_HOSTS: &[&str] = &[
    "www",
    "m",
    "en",
    "id",
    "de",
    "fr",
    "es",
    "pt",
    "nl",
    "it",
    "ja",
    "us",
    "uk",
    "app",
    "blog",
    "shop",
    "store",
    "docs",
    "help",
    "support",
    "news",
    "mail",
    "developer",
    "developers",
    "api",
    "forum",
    "community",
    "status",
    "about",
];

/// Where a link was, and how much taking it says.
#[derive(Debug, Clone, PartialEq)]
struct Lead {
    /// None for what no page chose: a search result, or an address of the person.
    from: Option<String>,
    bits: u32,
    /// Its words say that it does something, such as "Delete".
    kind: Option<Important>,
}

/// Of the task under way. Nothing here is saved.
#[derive(Debug, Clone, Default)]
pub struct Openings {
    leads: HashMap<String, Lead>,
    /// Pages with results of a search.
    results: BTreeSet<String>,
    /// Words of the AI's searches since private things were read. The person's own are not in it.
    asked: BTreeSet<String>,
    person_words: BTreeSet<String>,
    /// The site a way began on, for each site that links led to. Sites that work together count as one.
    began: HashMap<String, String>,
    spent: HashMap<String, u32>,
    fronts: BTreeSet<String>,
    opened: BTreeSet<String>,
    /// The person asked for pages side by side.
    wants_split: bool,
}

impl Openings {
    /// What the person wrote, with the addresses in it.
    pub fn person_wrote(&mut self, text: &str) {
        self.person_words.extend(words_in(text));
        if let Some(wants) = words::wants_split(text) {
            self.wants_split = wants;
        }
        for word in text.split_whitespace() {
            let word = word.trim_matches(|c: char| "()<>[]{}\"'“”‘’,;".contains(c));
            if word.contains("://") || word.contains('/') {
                // A full stop or a question mark at the end mostly belongs to the sentence, so both count.
                for word in [word, word.trim_end_matches(['.', '?', '!', ':'])] {
                    if let Some(key) = key(word) {
                        self.leads.insert(key, Lead { from: None, bits: 0, kind: None });
                    }
                }
            }
        }
    }

    pub fn wants_split(&self) -> bool {
        self.wants_split
    }

    pub fn searches(&mut self, address: Option<&str>, query: &str, knows_private: bool) {
        self.results.extend(address.and_then(key));
        if knows_private {
            let person = &self.person_words;
            self.asked.extend(words_in(query).filter(|w| !person.contains(w)));
        }
    }

    pub fn is_results(&self, url: &str) -> bool {
        key(url).is_some_and(|k| self.results.contains(&k))
    }

    /// Remembers the links of a page. `knows` says that the page or its site could have put private words into them.
    pub fn read(&mut self, url: &str, page: &[PagePart], knows: bool) {
        let is_results = self.is_results(url);
        if knows && !is_results {
            return;
        }
        let Some(from) = site::site_of_text(url) else { return };
        let links: Vec<(String, Option<Important>)> = page
            .iter()
            .filter_map(|part| match part {
                PagePart::Element { facts, .. } if facts.role == ElementRole::Link && facts.frame_url.is_none() => {
                    Some((key(facts.href.as_deref()?)?, words::important_click(facts)))
                }
                _ => None,
            })
            .collect();
        let choice = links.iter().map(|(k, _)| k).collect::<BTreeSet<_>>().len();
        let bits = usize::BITS - choice.max(2).saturating_sub(1).leading_zeros();
        for (key, kind) in links {
            let lead = if is_results { Lead { from: None, bits: 0, kind } } else { Lead { from: Some(from.clone()), bits, kind } };
            // What the search or the person gave stays theirs, and the dearer of two pages counts.
            match self.leads.get(&key) {
                Some(known) if known.from.is_none() || known.bits >= lead.bits => {}
                _ => drop(self.leads.insert(key, lead)),
            }
        }
    }

    /// Whether this address can say nothing that the AI has read.
    pub fn is_free(&self, url: &str) -> bool {
        site::web_address(url).is_ok_and(|a| self.price(&a).is_some())
    }

    /// Counts one that was free and is opened now.
    pub fn opens(&mut self, url: &str) {
        let Some((address, (origin, bits))) = site::web_address(url).ok().and_then(|a| Some((a.clone(), self.price(&a)?))) else { return };
        let site = site::site_of(&address);
        *self.spent.entry(origin.clone()).or_default() += bits;
        let lead = self.leads.get(address.as_str());
        if lead.is_none() && is_front_page(&address) {
            self.fronts.insert(site.clone());
        }
        // The next page of results.
        let is_results = lead.is_some_and(|l| l.from.is_none())
            && self.results.iter().filter_map(|r| Url::parse(r).ok()).any(|r| r.host() == address.host() && r.path() == address.path());
        if is_results {
            self.results.insert(address.to_string());
        }
        if site != origin {
            self.began.entry(site).or_insert(origin);
        }
        self.opened.insert(address.into());
    }

    /// Where an opening ended that could say nothing. That place says nothing either, so going back there is fine.
    pub fn landed(&mut self, url: &str) {
        if let Some(key) = key(url) {
            self.opened.insert(key.clone());
            self.leads.entry(key).or_insert(Lead { from: None, bits: 0, kind: None });
        }
    }

    /// Who would learn something from this opening, and how much. None when it is not free.
    fn price(&self, address: &Url) -> Option<(String, u32)> {
        if site::place_of(address) != Place::Internet {
            return None;
        }
        let site = site::site_of(address);
        // Going back and forth between two pages could spell something too, only not to a search engine.
        let again = if self.opened.contains(address.as_str()) && !self.results.contains(address.as_str()) { AGAIN_BITS } else { 0 };
        let fits = |(origin, bits): (String, u32)| (self.spent.get(&origin).copied().unwrap_or(0) + bits <= MOST_BITS).then_some((origin, bits));
        let own = || (self.origin(&site).to_owned(), again);
        // The search engine had these words already.
        if self.results.contains(address.as_str()) {
            return Some((site, 0));
        }
        match self.leads.get(address.as_str()) {
            Some(Lead { from: None, .. }) => fits(own()).filter(|_| !self.echoes(address)),
            Some(Lead { from: Some(from), bits, .. }) => fits((self.origin(from).to_owned(), (*bits).max(again))),
            None if is_front_page(address) && (self.fronts.contains(&site) || self.fronts.len() < MOST_FRONT_PAGES) => fits(own()),
            None => None,
        }
    }

    /// What the words of a link say that it does, for an address that is opened without pressing it.
    pub fn kind(&self, url: &str) -> Option<Important> {
        self.leads.get(&key(url)?)?.kind
    }

    fn origin<'a>(&'a self, site: &'a str) -> &'a str {
        self.began.get(site).map_or(site, String::as_str)
    }

    /// A result that says back what the AI looked for. Whoever put such pages on the web for every code there is would
    /// learn the code from the visit. Ordinary words in a path are how shops and newspapers name their pages.
    fn echoes(&self, url: &Url) -> bool {
        let host = url.host_str().unwrap_or_default();
        let sub = host.strip_suffix(psl::domain_str(host).unwrap_or(host)).unwrap_or_default();
        let said = |text: &str, counts: fn(&str) -> bool| words_in(&decoded(text)).any(|w| counts(&w) && self.asked.contains(&w));
        said(url.path(), is_data)
            || said(host, is_data)
            || said(sub, |w| w.len() > 2)
            || said(url.query().unwrap_or_default(), |w| w.len() > 2)
            || said(url.fragment().unwrap_or_default(), |w| w.len() > 2)
    }
}

/// The address as it is compared: exactly, but written in one way.
fn key(url: &str) -> Option<String> {
    site::web_address(url).ok().map(String::from)
}

fn decoded(text: &str) -> String {
    let parts = url::form_urlencoded::parse(text.as_bytes()).map(|(name, value)| if value.is_empty() { name.into_owned() } else { format!("{name} {value}") });
    parts.collect::<Vec<_>>().join(" ")
}

fn words_in(text: &str) -> impl Iterator<Item = String> + '_ {
    text.split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).map(str::to_lowercase)
}

/// A number or a mark that could be somebody's: a code, an order, an account. A year is not one.
fn is_data(word: &str) -> bool {
    let digits = word.chars().filter(char::is_ascii_digit).count();
    let is_year = word.len() == 4 && word.parse::<u32>().is_ok_and(|y| (2020..2035).contains(&y));
    digits == word.len() && digits > 3 && !is_year || digits > 0 && word.len() > 7
}

/// Only the name of a site, and one that says nothing itself.
pub fn is_front_page(url: &Url) -> bool {
    let Some(Host::Domain(host)) = url.host() else { return false };
    if url.path() != "/" || url.query().is_some() || url.fragment().is_some() || url.port().is_some() {
        return false;
    }
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    let Some(domain) = psl::domain_str(&host) else { return false };
    let is_real = psl::suffix(domain.as_bytes()).is_some_and(|s| s.is_known()) || domain.ends_with(".test");
    let sub = host.strip_suffix(domain).unwrap_or_default().trim_end_matches('.');
    is_real && domain.len() <= 30 && !words_in(domain).any(|w| is_data(&w)) && (sub.is_empty() || USUAL_HOSTS.contains(&sub))
}

/// What an address would tell the site beyond its name, for the question.
pub fn words_of(url: &str) -> Option<String> {
    let url = site::web_address(url).ok()?;
    let host = url.host_str().unwrap_or_default();
    let sub = host.strip_suffix(psl::domain_str(host).unwrap_or(host)).unwrap_or_default().trim_end_matches('.');
    let sub = if USUAL_HOSTS.contains(&sub) { "" } else { sub };
    let parts = [sub, url.path().trim_matches('/'), url.query().unwrap_or_default(), url.fragment().unwrap_or_default()];
    let said = parts.into_iter().filter(|p| !p.is_empty()).map(decoded).collect::<Vec<_>>().join(" · ");
    (!said.is_empty()).then_some(said)
}

/// A link that acts by being opened, such as "unsubscribe". Its words are in the address when nobody read the link.
pub fn acts(url: &Url) -> bool {
    const DEEDS: &[&str] = &[
        "delete",
        "remove",
        "unsubscribe",
        "logout",
        "signout",
        "deactivate",
        "approve",
        "confirm",
        "accept",
        "cancel",
        "revoke",
        "purge",
        "destroy",
        "hapus",
        "keluar",
        "konfirmasi",
        "batalkan",
    ];
    let whole = |part: &str| DEEDS.contains(&part.to_lowercase().replace(['-', '_'], "").as_str());
    let in_path = url.path_segments().is_some_and(|mut all| all.any(whole));
    in_path || url.query_pairs().any(|(name, value)| whole(&value) || whole(&name))
}
