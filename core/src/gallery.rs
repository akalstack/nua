//! The Gallery: a reviewed list of skills, macros, connectors and themes. There is no server behind it, only one file and its
//! signature. The app brings one along, so it works without a connection.
//!
//! The file holds the whole text of every entry. So what the person reads before adding something is what they get, and
//! there is never half of a list. Only a theme and its small picture are files beside it, because of their pictures, and
//! the list says what they have to be. `scripts/gallery.py` makes it from the folder `gallery/`.
//!
//! Old apps read the lists of later years. So a kind, a field or a part that is not known here is left out without a word,
//! and an entry can say which version of Selancar it needs.

use crate::broker::lock;
use crate::language::said;
use crate::say::say;
use crate::site;
use crate::skills::{self, SkillText};
use crate::store::{private_dir, write_file};
use crate::tools::{clip, visible};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

const LARGEST: usize = 5_000_000;
const MOST: usize = 5_000;
/// As large as the app takes a theme from a file.
const LARGEST_THEME: u64 = 60_000_000;
const LARGEST_PREVIEW: u64 = 1_000_000;

#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct Gallery {
    /// It only ever goes up. An older list, signed or not, never replaces a newer one.
    pub number: u32,
    pub items: Vec<GalleryItem>,
    pub discover: Discover,
}

/// What the first page shows, chosen by hand and the same for everybody.
#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct Discover {
    /// Good to start with.
    pub start: Vec<String>,
    pub services: Vec<GalleryService>,
    pub roles: Vec<GalleryRole>,
    pub packages: Vec<GalleryPackage>,
    pub lists: Vec<GalleryList>,
    /// Themes that come with Selancar, by their ids.
    pub themes: Vec<String>,
}

/// A service people use, and the ways to it: its website, its connector or both.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryService {
    /// Also the name of its icon.
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub sites: Vec<String>,
    /// Where its website begins. Empty is the front page of its first site.
    #[serde(default)]
    pub start: String,
    /// The id of its connector, or nothing.
    #[serde(default)]
    pub connector: String,
}

/// What a tool is for, such as tickets. The person says once which service that is.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryRole {
    pub id: String,
    pub title: String,
    /// "Where are your tickets?"
    pub question: String,
    pub services: Vec<String>,
}

/// Skills and connectors that are set up in one go. Only a list: it holds nothing that its parts do not have.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryPackage {
    pub id: String,
    pub title: String,
    /// What it is good for, in one sentence.
    pub line: String,
    /// For a kind of work. Otherwise for one app.
    #[serde(default)]
    pub is_work: bool,
    #[serde(default)]
    pub services: Vec<String>,
    #[serde(default)]
    pub roles: Vec<String>,
    pub skills: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryList {
    pub title: String,
    #[serde(default)]
    pub note: String,
    pub items: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GalleryItem {
    pub id: String,
    pub version: u32,
    pub title: String,
    pub description: String,
    pub maker: String,
    /// One of a few plain words, such as "Writing".
    pub category: String,
    pub sites: Vec<String>,
    /// It is added by itself the first time.
    pub starter: bool,
    /// What a person could write to try it.
    pub example: String,
    pub what: GalleryThing,
    /// How a person comes by the key of a connector.
    #[uniffi(default = None)]
    pub key: Option<KeyHelp>,
}

/// What a service calls its key, and where a person makes one.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct KeyHelp {
    pub word: KeyWord,
    /// What to press on the page.
    pub next: String,
    /// The first is what most people need.
    pub ways: Vec<KeyWay>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum KeyWord {
    Key,
    Token,
}

/// A page of the service that is filled in already.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct KeyWay {
    pub title: String,
    /// What AI can do with it, and when it ends.
    pub may: String,
    pub address: String,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum GalleryThing {
    Skill {
        skill: SkillText,
    },
    Connector {
        address: String,
        sign_in: ConnectorSignIn,
        /// The maker's own page about it, where its rules stand.
        about: String,
        /// Something to know before, such as an administrator who has to allow it.
        note: String,
        /// Nobody has signed in and done something real with it yet.
        is_beta: bool,
    },
    /// The steps as they are in the list. The part that runs macros reads them.
    Macro {
        json: String,
        needs_ai: bool,
    },
    /// The app checks what is in it again, as with a theme from any file.
    Theme {
        file: GalleryFile,
        /// A small picture of both sides.
        preview: GalleryFile,
        license: String,
        credits: Vec<ThemeCredit>,
    },
}

/// A file beside the list. The list is signed, and says what the file has to be.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct GalleryFile {
    /// Below the folder of the list.
    pub path: String,
    pub size: u64,
    /// In small hex letters.
    pub sha256: String,
}

impl GalleryFile {
    fn is_right(&self, largest: u64) -> bool {
        let part = |p: &str| !p.is_empty() && !p.starts_with('.') && p.bytes().all(|b| b.is_ascii_alphanumeric() || b"-_.".contains(&b));
        let hash = self.sha256.len() == 64 && self.sha256.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'));
        hash && (1..=largest).contains(&self.size) && self.path.len() <= 200 && self.path.split('/').all(part)
    }

    fn is(&self, data: &[u8]) -> bool {
        data.len() as u64 == self.size && Sha256::digest(data).iter().map(|b| format!("{b:02x}")).collect::<String>() == self.sha256
    }
}

/// Who made a picture of a theme.
#[derive(Debug, Clone, PartialEq, Deserialize, uniffi::Record)]
pub struct ThemeCredit {
    pub title: String,
    pub maker: String,
    pub license: String,
    #[serde(default)]
    pub address: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, uniffi::Enum)]
#[serde(rename_all = "lowercase")]
pub enum ConnectorSignIn {
    None,
    /// In a tab of the browser.
    Browser,
    /// The person makes a name for Selancar at the service first.
    App,
    Key,
    /// Not at all: the service lets in no app like this one yet. The address is its website, which works with AI as any
    /// page does.
    Website,
}

#[derive(Deserialize)]
struct List {
    number: u32,
    items: Vec<serde_json::Value>,
    #[serde(default)]
    discover: serde_json::Value,
}

#[derive(Deserialize)]
struct Entry {
    id: String,
    kind: String,
    version: u32,
    title: String,
    description: String,
    maker: String,
    #[serde(default)]
    category: String,
    #[serde(default)]
    sites: Vec<String>,
    #[serde(default)]
    starts: Vec<String>,
    #[serde(default)]
    opens_all: bool,
    #[serde(default)]
    at_once: bool,
    #[serde(default)]
    connectors: Vec<String>,
    #[serde(default)]
    roles: Vec<String>,
    #[serde(default)]
    needs: Vec<String>,
    #[serde(default)]
    starter: bool,
    #[serde(default)]
    example: String,
    #[serde(default)]
    text: String,
    #[serde(default)]
    license: String,
    #[serde(default)]
    files: Vec<skills::SkillFile>,
    #[serde(default)]
    address: String,
    #[serde(default)]
    sign_in: Option<ConnectorSignIn>,
    #[serde(default)]
    about: String,
    #[serde(default)]
    note: String,
    #[serde(default)]
    beta: bool,
    #[serde(default)]
    key: Option<KeyHelp>,
    #[serde(default, rename = "macro")]
    steps: Option<serde_json::Value>,
    #[serde(default)]
    needs_ai: bool,
    /// The lowest version of Selancar that can use it, such as "0.3".
    #[serde(default)]
    needs_app: String,
    #[serde(default)]
    file: Option<GalleryFile>,
    #[serde(default)]
    preview: Option<GalleryFile>,
    #[serde(default)]
    credits: Vec<ThemeCredit>,
}

/// "0.10" is newer than "0.9.1". Nil for what is no version.
fn version(text: &str) -> Option<Vec<u32>> {
    // "0.2.0-beta" can do what 0.2.0 can.
    let mut parts: Vec<u32> = text.split('-').next()?.split('.').map(|p| p.parse().ok()).collect::<Option<_>>()?;
    while parts.last() == Some(&0) {
        parts.pop();
    }
    Some(parts)
}

/// Without a version of the app, such as in a test, it is taken for the newest.
fn is_for(app: &str, needs: &str) -> bool {
    needs.is_empty() || version(needs).is_some_and(|needs| version(app).is_none_or(|app| app >= needs))
}

/// An entry this version does not understand is left out, and the others stay.
fn read(data: &[u8], app: &str) -> Result<Gallery, String> {
    let list: List = serde_json::from_slice(data).map_err(|_| say!("The Gallery's list cannot be read."))?;
    let mut items: Vec<GalleryItem> = vec![];
    for value in list.items.into_iter().take(MOST) {
        let Some(item) = serde_json::from_value::<Entry>(value).ok().filter(|e| is_for(app, &e.needs_app)).and_then(item) else { continue };
        if items.iter().all(|i| i.id != item.id) {
            items.push(item);
        }
    }
    let discover = known(first_page(&list.discover), &items);
    Ok(Gallery { number: list.number, items, discover })
}

/// Each part by itself: one that is not understood is left out, and the others stay.
fn first_page(page: &serde_json::Value) -> Discover {
    fn part<T: serde::de::DeserializeOwned>(page: &serde_json::Value, name: &str) -> Vec<T> {
        page[name].as_array().map(|all| all.iter().filter_map(|one| T::deserialize(one).ok()).collect()).unwrap_or_default()
    }
    Discover {
        start: part(page, "start"),
        services: part(page, "services"),
        roles: part(page, "roles"),
        packages: part(page, "packages"),
        lists: part(page, "lists"),
        themes: part(page, "themes"),
    }
}

/// Only what is really there. An older app may not know every entry.
fn known(mut discover: Discover, items: &[GalleryItem]) -> Discover {
    let shown = discover.services.iter_mut().map(|s| &mut s.title);
    let shown = shown.chain(discover.roles.iter_mut().flat_map(|r| [&mut r.title, &mut r.question]));
    let shown = shown.chain(discover.packages.iter_mut().flat_map(|p| [&mut p.title, &mut p.line]));
    shown.chain(discover.lists.iter_mut().flat_map(|l| [&mut l.title, &mut l.note])).for_each(|text| *text = said(text));
    let is_there = |id: &String| items.iter().any(|i| i.id == *id);
    // The website of a service is not a way to connect to it.
    let connects = |id: &String| items.iter().any(|i| i.id == *id && !matches!(i.what, GalleryThing::Connector { sign_in: ConnectorSignIn::Website, .. }));
    discover.start.retain(is_there);
    for service in &mut discover.services {
        if !connects(&service.connector) {
            service.connector.clear();
        }
        service.sites.retain(|s| crate::routines::site_name(s).as_deref() == Some(s));
        if !site::is_on(&service.start, &service.sites) || !service.start.starts_with("https://") {
            service.start.clear();
        }
    }
    discover.services.retain(|s| visible(&s.title) == s.title && (!s.sites.is_empty() || !s.connector.is_empty()));
    let services: Vec<_> = discover.services.iter().map(|s| s.id.clone()).collect();
    for role in &mut discover.roles {
        role.services.retain(|s| services.contains(s));
    }
    discover.roles.retain(|r| !r.services.is_empty() && visible(&r.title) == r.title && visible(&r.question) == r.question);
    let roles: Vec<_> = discover.roles.iter().map(|r| r.id.clone()).collect();
    for package in &mut discover.packages {
        package.services.retain(|s| services.contains(s));
        package.roles.retain(|r| roles.contains(r));
        package.skills.retain(is_there);
    }
    discover.packages.retain(|p| visible(&p.title) == p.title && visible(&p.line) == p.line && !(p.skills.is_empty() && p.services.is_empty()));
    for list in &mut discover.lists {
        list.items.retain(is_there);
    }
    discover.lists.retain(|l| !l.items.is_empty() && visible(&l.title) == l.title && visible(&l.note) == l.note);
    discover
}

fn item(entry: Entry) -> Option<GalleryItem> {
    let words = SkillText {
        title: said(&entry.title),
        description: said(&entry.description),
        text: if entry.kind == "skill" { entry.text } else { "-".into() },
        sites: entry.sites,
        starts: entry.starts,
        opens_all: entry.opens_all,
        at_once: entry.at_once,
        connectors: entry.connectors,
        roles: entry.roles,
        needs: entry.needs,
        maker: entry.maker,
        license: entry.license.clone(),
        files: entry.files,
    };
    let (skill, hidden) = skills::checked(words).ok()?;
    if hidden || entry.id.is_empty() {
        return None;
    }
    let key = entry.key.filter(|_| entry.sign_in == Some(ConnectorSignIn::Key)).and_then(|key| key_help(key, &skill.sites));
    let (title, description, maker, sites) = (skill.title.clone(), skill.description.clone(), skill.maker.clone(), skill.sites.clone());
    let what = match entry.kind.as_str() {
        "skill" => GalleryThing::Skill { skill },
        "connector" => {
            let url = url::Url::parse(&entry.address).ok().filter(|u| u.scheme() == "https" && u.host_str().is_some())?;
            GalleryThing::Connector {
                address: url.into(),
                sign_in: entry.sign_in?,
                about: entry.about,
                note: clip(&visible(&said(&entry.note)), 300),
                is_beta: entry.beta,
            }
        }
        "macro" => GalleryThing::Macro { json: entry.steps?.to_string(), needs_ai: entry.needs_ai },
        "theme" => {
            let line = |text: &str| clip(&visible(text), 200);
            let credit = |c: &ThemeCredit| ThemeCredit { title: line(&c.title), maker: line(&c.maker), license: line(&c.license), address: line(&c.address) };
            GalleryThing::Theme {
                file: entry.file.filter(|f| f.is_right(LARGEST_THEME))?,
                preview: entry.preview.filter(|f| f.is_right(LARGEST_PREVIEW))?,
                license: line(&entry.license),
                credits: entry.credits.iter().take(12).map(credit).collect(),
            }
        }
        _ => return None,
    };
    Some(GalleryItem {
        id: entry.id,
        version: entry.version,
        title,
        description,
        maker,
        category: entry.category,
        sites,
        starter: entry.starter,
        example: clip(&visible(&said(&entry.example)), 90),
        what,
        key,
    })
}

/// Only pages of the service itself. Nobody is sent elsewhere for a key.
fn key_help(mut key: KeyHelp, sites: &[String]) -> Option<KeyHelp> {
    key.ways.retain(|way| way.address.starts_with("https://") && site::is_on(&way.address, sites));
    let shown = key.ways.iter_mut().flat_map(|way| [&mut way.title, &mut way.may]).chain([&mut key.next]);
    shown.for_each(|text| *text = clip(&visible(&said(text)), 300));
    (!key.ways.is_empty()).then_some(key)
}

/// - `key` and `signature` are base64, as for updates.
fn is_signed(data: &[u8], signature: &[u8], key: &str) -> bool {
    let decode = |text: &[u8]| base64::Engine::decode(&base64::engine::general_purpose::STANDARD, text.trim_ascii()).ok();
    let key = decode(key.as_bytes()).and_then(|k| k.try_into().ok()).and_then(|k| VerifyingKey::from_bytes(&k).ok());
    let signature = decode(signature).and_then(|s| Signature::from_slice(&s).ok());
    matches!((key, signature), (Some(key), Some(signature)) if key.verify_strict(data, &signature).is_ok())
}

/// Where the list is, and who has to have signed it. Without an address nothing is ever fetched.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct GalleryPlace {
    pub address: String,
    pub key: String,
}

#[derive(Default)]
pub struct Shelf {
    root: PathBuf,
    /// The version of the app, for entries that need a newer one.
    app: Mutex<String>,
    now: Mutex<Gallery>,
}

impl Shelf {
    pub fn new(root: &Path) -> Self {
        Self { root: root.to_owned(), ..Self::default() }
    }

    fn put(&self, gallery: Gallery) -> bool {
        let mut now = lock(&self.now);
        let newer = gallery.number > now.number;
        if newer {
            *now = gallery;
        }
        newer
    }

    pub fn gallery(&self) -> Gallery {
        lock(&self.now).clone()
    }

    /// The list of the app, and the last one that was fetched when that is newer. The second is checked again, because
    /// other programs can write there.
    pub fn open(&self, brought: &Path, place: Option<&GalleryPlace>, app: &str) -> Result<Gallery, String> {
        app.clone_into(&mut lock(&self.app));
        self.put(read(&fs::read(brought).map_err(|_| say!("The Gallery's list is missing."))?, app)?);
        if let Some(place) = place
            && let (Ok(data), Ok(signature)) = (fs::read(self.root.join("gallery.json")), fs::read(self.root.join("gallery.json.sig")))
            && is_signed(&data, &signature, &place.key)
            && let Ok(kept) = read(&data, app)
        {
            self.put(kept);
        }
        Ok(self.gallery())
    }

    /// Looks for a newer list. Nothing the person added changes because of it.
    pub async fn fetch(&self, place: &GalleryPlace) -> Result<Gallery, String> {
        if place.address.is_empty() || place.key.is_empty() {
            return Err(say!("There is no address for the Gallery yet."));
        }
        let data = skills::import::fetch(&place.address, LARGEST).await?;
        let signature = skills::import::fetch(&format!("{}.sig", place.address), 1_000).await?;
        if !is_signed(&data, &signature, &place.key) {
            return Err(say!("The new list is not signed by Selancar, so it was not used."));
        }
        let app = lock(&self.app).clone();
        if self.put(read(&data, &app)?) {
            // Without them it is fetched again next time.
            let _ = private_dir(&self.root)
                .and_then(|()| write_file(&self.root.join("gallery.json"), &data))
                .and_then(|()| write_file(&self.root.join("gallery.json.sig"), &signature));
        }
        Ok(self.gallery())
    }

    /// A theme of the list, or its small picture, which stays here for the next time. Nil when the list has another
    /// version by now.
    pub async fn file(&self, place: &GalleryPlace, item: &str, version: u32, is_preview: bool) -> Result<Vec<u8>, String> {
        let changed = || say!("The Gallery has changed. Look at it again.");
        let found = self.gallery().items.into_iter().find(|i| i.id == item && i.version == version).ok_or_else(changed)?;
        let GalleryThing::Theme { file, preview, .. } = found.what else { return Err(changed()) };
        let file = if is_preview { preview } else { file };
        let kept = self.root.join("previews").join(&file.sha256);
        if is_preview
            && let Ok(data) = fs::read(&kept)
            && file.is(&data)
        {
            return Ok(data);
        }
        let address = url::Url::parse(&place.address).and_then(|list| list.join(&file.path)).map_err(|_| changed())?;
        let data = skills::import::fetch_large(address.as_str(), file.size as usize).await?;
        if !file.is(&data) {
            return Err(say!("This file is not the one of the Gallery, so it was not used."));
        }
        if is_preview {
            let _ = private_dir(&self.root.join("previews")).and_then(|()| write_file(&kept, &data));
            self.sweep();
        }
        Ok(data)
    }

    /// Small pictures that no entry has any more.
    fn sweep(&self) {
        let used: Vec<_> = self
            .gallery()
            .items
            .into_iter()
            .filter_map(|i| if let GalleryThing::Theme { preview, .. } = i.what { Some(preview.sha256) } else { None })
            .collect();
        for old in fs::read_dir(self.root.join("previews")).into_iter().flatten().flatten() {
            if !used.iter().any(|hash| old.file_name() == hash.as_str()) {
                let _ = fs::remove_file(old.path());
            }
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};
    use serde_json::json;

    pub fn base64(data: &[u8]) -> String {
        base64::Engine::encode(&base64::engine::general_purpose::STANDARD, data)
    }

    fn list(number: u32, more: serde_json::Value) -> Vec<u8> {
        let skill =
            json!({"id": "s", "kind": "skill", "version": 1, "title": "S", "description": "d", "maker": "akalstack", "category": "Writing", "text": "Do."});
        serde_json::to_vec(&json!({"number": number, "items": [skill, more]})).unwrap()
    }

    /// One that the core cannot use would be missing without a word.
    #[test]
    fn every_entry_that_comes_with_the_app_can_be_used() {
        let data = fs::read(concat!(env!("CARGO_MANIFEST_DIR"), "/../gallery/gallery.json")).unwrap();
        let written: serde_json::Value = serde_json::from_slice(&data).unwrap();
        let ids: Vec<&str> = written["items"].as_array().unwrap().iter().filter_map(|e| e["id"].as_str()).collect();
        assert_eq!(read(&data, "").unwrap().items.iter().map(|i| i.id.as_str()).collect::<Vec<_>>(), ids);
    }

    #[test]
    fn an_entry_that_is_not_right_is_left_out() {
        let entry = |change: serde_json::Value| {
            let mut entry = json!({"id": "x", "kind": "connector", "version": 1, "title": "X", "description": "d", "maker": "m", "category": "Work",
                "address": "https://x.example/mcp", "sign_in": "browser"});
            change.as_object().unwrap().iter().for_each(|(k, v)| entry[k] = v.clone());
            read(&list(1, entry), "").unwrap().items.len()
        };
        assert_eq!(entry(json!({})), 2);
        assert_eq!(entry(json!({"kind": "macro", "macro": {"steps": []}})), 2);
        for bad in [
            json!({"address": "http://x.example/mcp"}),
            json!({"address": "file:///etc/passwd"}),
            json!({"kind": "program"}),
            json!({"id": "s"}),
            json!({"title": "X\u{202e}"}),
            json!({"sites": ["com"]}),
            json!({"sign_in": null}),
            json!({"kind": "macro"}),
        ] {
            assert_eq!(entry(bad.clone()), 1, "{bad}");
        }
        assert!(read(b"{", "").is_err());
    }

    /// A list that was changed could otherwise send people to a page that takes their key.
    #[test]
    fn a_key_is_made_only_on_pages_of_the_service() {
        let way = |address: &str| json!({"title": "Read only", "may": "AI can read.", "address": address});
        let ways = |sign_in: &str, addresses: &[&str]| {
            let entry = json!({"id": "x", "kind": "connector", "version": 1, "title": "X", "description": "d", "maker": "m", "category": "Work",
                "sites": ["x.example"], "address": "https://x.example/mcp", "sign_in": sign_in,
                "key": {"word": "token", "next": "Press Make.", "ways": addresses.iter().map(|a| way(a)).collect::<Vec<_>>()}});
            read(&list(1, entry), "").unwrap().items[1].key.as_ref().map(|k| k.ways.iter().map(|w| w.address.clone()).collect::<Vec<_>>())
        };
        let good = "https://settings.x.example/new?read=1";
        assert_eq!(ways("key", &["https://evil.example/x.example", good, "http://x.example/new"]), Some(vec![good.to_owned()]));
        assert_eq!(ways("key", &["https://evil.example/"]), None);
        assert_eq!(ways("browser", &[good]), None);
    }

    /// It is there to be opened, and nobody takes its website for a way in.
    #[test]
    fn a_website_is_no_connector_of_a_service() {
        let mut value: serde_json::Value = serde_json::from_slice(&list(
            1,
            json!({"id": "x", "kind": "connector", "version": 1, "title": "X", "description": "d", "maker": "m", "category": "Work", "sites": ["x.example"],
                "address": "https://x.example/", "sign_in": "website", "note": "Only\u{202e} apps it knows.", "beta": true}),
        ))
        .unwrap();
        value["discover"] = json!({"services": [{"id": "x", "title": "X", "sites": ["x.example"], "connector": "x"}]});
        let gallery = read(&serde_json::to_vec(&value).unwrap(), "").unwrap();
        assert!(matches!(&gallery.items[1].what, GalleryThing::Connector { sign_in: ConnectorSignIn::Website, note, .. } if note == "Only apps it knows."));
        assert_eq!(gallery.discover.services[0].connector, "");
    }

    #[test]
    fn the_first_page_names_only_what_is_there() {
        let mut value: serde_json::Value = serde_json::from_slice(&list(1, json!({}))).unwrap();
        value["discover"] = json!({
            "start": ["s", "gone"],
            "services": [
                {"id": "a", "title": "A", "sites": ["a.example"], "start": "https://evil.example/", "connector": "gone"},
                {"id": "b", "title": "B", "connector": "gone"}
            ],
            "roles": [{"id": "docs", "title": "Docs", "question": "Where?", "services": ["a", "b"]}, {"id": "x", "title": "X", "question": "?", "services": ["b"]}],
            "packages": [{"id": "p", "title": "P", "line": "For all.", "services": ["a", "b"], "roles": ["docs", "x"], "skills": ["s", "gone"]}],
            "lists": [{"title": "One", "items": ["gone"]}, {"title": "Two", "note": "n", "items": ["gone", "s"]}],
        });
        let discover = read(&serde_json::to_vec(&value).unwrap(), "").unwrap().discover;
        assert_eq!(discover.start, ["s"]);
        assert_eq!((discover.services.len(), discover.services[0].connector.as_str(), discover.services[0].start.as_str()), (1, "", ""));
        assert_eq!((discover.roles.len(), &discover.roles[0].services), (1, &vec!["a".to_owned()]));
        let package = &discover.packages[0];
        assert_eq!((package.services.len(), package.roles.as_slice(), package.skills.as_slice()), (1, &["docs".to_owned()][..], &["s".to_owned()][..]));
        assert_eq!(discover.lists, vec![GalleryList { title: "Two".into(), note: "n".into(), items: vec!["s".into()] }]);
        // A part of a later version does not take the others along.
        value["discover"]["lists"][1]["note"] = json!({"text": "n"});
        value["discover"]["start"] = json!({"morning": ["s"]});
        value["discover"]["films"] = json!([1]);
        let later = read(&serde_json::to_vec(&value).unwrap(), "").unwrap().discover;
        assert_eq!((later.start.len(), later.lists.len(), later.services.len(), later.packages.len()), (0, 0, 1, 1));
        value["discover"] = json!("later");
        let gallery = read(&serde_json::to_vec(&value).unwrap(), "").unwrap();
        assert_eq!((gallery.items.len(), gallery.discover), (1, Discover::default()));
    }

    fn theme(change: serde_json::Value) -> serde_json::Value {
        let file = |name: &str, size: u32| json!({"path": format!("themes/tide/{name}"), "size": size, "sha256": "ab".repeat(32)});
        let mut entry = json!({"id": "tide", "kind": "theme", "version": 1, "title": "Tide", "description": "Slow water", "maker": "Harbor club", "license": "CC0",
            "file": file("1.selancartheme", 9_000), "preview": file("1.jpg", 900), "credits": [{"title": "Water", "maker": "A", "license": "CC0"}]});
        change.as_object().unwrap().iter().for_each(|(k, v)| entry[k] = v.clone());
        entry
    }

    #[test]
    fn a_theme_is_one_file_and_one_small_picture() {
        let count = |change: serde_json::Value| read(&list(1, theme(change)), "").unwrap().items.len();
        assert_eq!(count(json!({})), 2);
        for bad in [
            json!({"file": null}),
            json!({"file": {"path": "../../a", "size": 9, "sha256": "ab".repeat(32)}}),
            json!({"file": {"path": "https://evil.example/a", "size": 9, "sha256": "ab".repeat(32)}}),
            json!({"file": {"path": "/a", "size": 9, "sha256": "ab".repeat(32)}}),
            json!({"file": {"path": "a", "size": 9, "sha256": "short"}}),
            json!({"file": {"path": "a", "size": 60_000_001, "sha256": "ab".repeat(32)}}),
            json!({"preview": {"path": "a", "size": 1_000_001, "sha256": "ab".repeat(32)}}),
        ] {
            assert_eq!(count(bad.clone()), 1, "{bad}");
        }
    }

    /// The first version has to read what comes years after it.
    #[test]
    fn a_list_of_a_later_version_works_here() {
        let mut value: serde_json::Value = serde_json::from_slice(&list(70, theme(json!({"moves": {"speed": 2}, "maker_since": 2031})))).unwrap();
        value["format"] = json!(4);
        value["seasons"] = json!([{"id": "spring"}]);
        let later = [
            json!({"id": "film", "kind": "film", "version": 1, "title": "A film", "frames": []}),
            json!({"id": 7}),
            json!("only a word"),
            theme(json!({"id": "new", "needs_app": "0.2"})),
            theme(json!({"id": "same", "needs_app": "0.1.0"})),
            theme(json!({"id": "odd", "needs_app": "spring 2031"})),
        ];
        value["items"].as_array_mut().unwrap().extend(later);
        let ids = |app: &str| read(&serde_json::to_vec(&value).unwrap(), app).unwrap().items.into_iter().map(|i| i.id).collect::<Vec<_>>();
        assert_eq!(ids("0.1.0"), ["s", "tide", "same"]);
        assert_eq!(ids("0.10.1"), ["s", "tide", "new", "same"]);
        assert_eq!(ids("0.2.0-beta.1"), ["s", "tide", "new", "same"]);
    }

    #[test]
    fn a_kept_list_is_checked_again_and_an_older_one_never_wins() {
        let dir = tempfile::tempdir().unwrap();
        let key = SigningKey::from_bytes(&[7; 32]);
        let place = GalleryPlace { address: "https://g.example/gallery.json".into(), key: base64(key.verifying_key().as_bytes()) };
        let brought = dir.path().join("brought.json");
        fs::write(&brought, list(5, json!({}))).unwrap();
        let keep = |data: &[u8], signature: &[u8]| {
            fs::write(dir.path().join("gallery.json"), data).unwrap();
            fs::write(dir.path().join("gallery.json.sig"), signature).unwrap();
            Shelf::new(dir.path()).open(&brought, Some(&place), "").unwrap().number
        };
        let sign = |data: &[u8]| base64(&key.sign(data).to_bytes());
        let newer = list(6, json!({}));
        assert_eq!(keep(&newer, sign(&newer).as_bytes()), 6);
        assert_eq!(keep(&list(9, json!({})), sign(&newer).as_bytes()), 5, "another list with the same signature");
        assert_eq!(keep(&newer, b""), 5);
        assert_eq!(keep(&list(4, json!({})), sign(&list(4, json!({}))).as_bytes()), 5);
        let other = SigningKey::from_bytes(&[8; 32]);
        assert_eq!(keep(&newer, base64(&other.sign(&newer).to_bytes()).as_bytes()), 5);
    }
}
