// The whole contract between Nua's interface and its Chromium engine.
//
// Plain C, and nothing in it belongs to one operating system: a native view is a `void*` (an NSView
// on Mac). The interface loads the engine library and calls NuaMain. After that the engine
// calls the functions in NuaClient, and the interface calls those in NuaEngine.
//
// Everything happens on the main thread, so no call waits for an answer: whatever takes time comes
// back through a callback. Changes to pages are combined and sent at most once per frame.
// Text is UTF-8. Pointers handed to a callback are only valid
// during that call.

#ifndef NUA_PUBLIC_NUA_BRIDGE_H_
#define NUA_PUBLIC_NUA_BRIDGE_H_

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Change it with every change to this file. The engine refuses an interface with another version.
#define NUA_BRIDGE_VERSION 33

// The same number that extensions see as the tab's id. 0 is no page.
typedef int32_t NuaPageID;
// Its own cookies, passwords and extensions. All private windows of a profile share one that is never written to the disk.
typedef int32_t NuaProfileID;
// A window of the interface with its own row of tabs. 0 is none.
typedef int32_t NuaWindowID;

typedef enum NuaFailure {
  NUA_FAILURE_NONE = 0,
  NUA_FAILURE_LOAD = 1,
  NUA_FAILURE_CRASH = 2,
  NUA_FAILURE_WARNING = 3,  // `warning` says which
} NuaFailure;

// Chromium's own Memory Saver. It decides which tabs sleep and when.
typedef enum NuaMemorySaver {
  NUA_MEMORY_SAVER_OFF = 0,
  NUA_MEMORY_SAVER_LIGHT = 1,
  NUA_MEMORY_SAVER_BALANCED = 2,
  NUA_MEMORY_SAVER_MAXIMUM = 3,
} NuaMemorySaver;

// What a page asks before it goes on. The first four only while it is guarded.
typedef enum NuaQuestion {
  NUA_QUESTION_OPEN = 0,      // go to `url`
  NUA_QUESTION_DOWNLOAD = 1,  // download `url` under the name in `text`
  NUA_QUESTION_CONFIRM = 2,   // the page's own question, in `text`
  NUA_QUESTION_ALERT = 3,     // the page says `text`. Yes when nobody has to see it
  // Also of pages that are not guarded: the site in `url` wants what `text` lists, separated by commas, with the names
  // of permissions_list and "embedded", for its cookies inside other sites. Chromium keeps a yes or no for this site.
  NUA_QUESTION_PERMISSION = 4,
  // Also of pages that are not guarded, and only of these: the person clicked a link to `url`. No when the interface
  // opened it somewhere else.
  NUA_QUESTION_LINK = 5,
  // Also of pages that are not guarded: the tab goes to `url` now, also by a redirect. No when the interface opens it in
  // another engine.
  NUA_QUESTION_ENGINE = 6,
} NuaQuestion;

typedef enum NuaAnswer {
  NUA_ANSWER_NO = 0,
  NUA_ANSWER_YES = 1,
  // Go on as if nobody guarded the page. A question is shown to the person.
  NUA_ANSWER_NONE = 2,
} NuaAnswer;

// Who saves and fills in the passwords of a profile.
typedef enum NuaPasswordPlace {
  NUA_PASSWORDS_OFF = 0,
  NUA_PASSWORDS_OWN = 1,    // Chromium's store
  NUA_PASSWORDS_OTHER = 2,  // the interface gets them from another program
} NuaPasswordPlace;

typedef enum NuaPasswordAnswer {
  NUA_PASSWORD_SAVE = 0,
  NUA_PASSWORD_NEVER = 1,  // for this site
  NUA_PASSWORD_LATER = 2,
} NuaPasswordAnswer;

typedef enum NuaExtensionQuestion {
  NUA_EXTENSION_INSTALL = 0,
  // One that is off because a new version wants to do more.
  NUA_EXTENSION_ENABLE = 1,
  // One that is on asks for something it left out before.
  NUA_EXTENSION_ALLOW_MORE = 2,
} NuaExtensionQuestion;

// Settings of a profile that belong to Chromium alone.
typedef enum NuaChoice {
  NUA_CHOICE_SPELLING = 0,       // 1 marks wrong words while typing
  NUA_CHOICE_SMALLEST_TEXT = 1,  // in points, 0 for no limit
  // Before a page without encryption: 0 opens it, 1 asks unless that is usual there, 2 always asks.
  NUA_CHOICE_SECURE_FIRST = 2,
  // 1: what is embedded in a page of another site gets no cookies and no storage. It can ask for them with "embedded".
  NUA_CHOICE_OTHER_SITES = 3,
  // 1 tells every site not to sell or share what it knows (Global Privacy Control), in requests and to scripts.
  NUA_CHOICE_DO_NOT_SELL = 4,
} NuaChoice;

// When pages are drawn less often and their timers come together, to spare the battery.
typedef enum NuaEnergySaver {
  NUA_ENERGY_SAVER_OFF = 0,
  NUA_ENERGY_SAVER_LOW = 1,      // under 20 %, or while macOS saves power
  NUA_ENERGY_SAVER_BATTERY = 2,  // whenever the Mac runs on its battery
  NUA_ENERGY_SAVER_ALWAYS = 3,   // only for checks
} NuaEnergySaver;

typedef enum NuaDownloadState {
  NUA_DOWNLOAD_RUNNING = 0,
  NUA_DOWNLOAD_PAUSED = 1,
  NUA_DOWNLOAD_DONE = 2,
  NUA_DOWNLOAD_CANCELLED = 3,
  NUA_DOWNLOAD_FAILED = 4,
} NuaDownloadState;

// Why a file is held back until download_keep or download_cancel.
typedef enum NuaDownloadDanger {
  NUA_DOWNLOAD_SAFE = 0,
  NUA_DOWNLOAD_UNUSUAL = 1,   // it can change the Mac, or few people have it
  NUA_DOWNLOAD_INSECURE = 2,  // it came without encryption
  NUA_DOWNLOAD_HARMFUL = 3,   // it, or its site, is known to do harm
} NuaDownloadDanger;

// Why Chromium stopped a page before it was shown.
typedef enum NuaWarning {
  NUA_WARNING_NONE = 0,
  NUA_WARNING_PHISHING = 1,
  NUA_WARNING_HARMFUL = 2,
  NUA_WARNING_BILLING = 3,
  NUA_WARNING_LOOKALIKE = 4,      // its name is almost that of a well-known site
  NUA_WARNING_NOT_PRIVATE = 5,    // the certificate is wrong
  NUA_WARNING_NOT_ENCRYPTED = 6,  // there is none
  NUA_WARNING_CLOCK = 7,          // of this Mac
  NUA_WARNING_SIGN_IN_TO_NETWORK = 8,
} NuaWarning;

typedef enum NuaDevice {
  NUA_DEVICE_CAMERA = 0,
  NUA_DEVICE_MICROPHONE = 1,
  NUA_DEVICE_SPEAKER = 2,
} NuaDevice;

// What a site can be shown.
typedef enum NuaShareKind {
  NUA_SHARE_TAB = 0,
  NUA_SHARE_WINDOW = 1,
  NUA_SHARE_SCREEN = 2,
} NuaShareKind;

typedef enum NuaPermission {
  NUA_PERMISSION_ASK = 0,
  NUA_PERMISSION_ALLOW = 1,
  NUA_PERMISSION_BLOCK = 2,
} NuaPermission;

typedef struct NuaDownload {
  uint64_t id;
  NuaPageID page;  // 0 when it is closed
  const char* url;
  const char* path;  // where it will be. Until it is done it has another name there
  int64_t received;
  int64_t total;  // -1 when the site does not say
  NuaDownloadState state;
  NuaDownloadDanger danger;
  bool can_resume;  // also after a failure
  const char* problem;
} NuaDownload;

// In the page's view, from its top left corner.
typedef struct NuaRect {
  double x;
  double y;
  double width;
  double height;
} NuaRect;

typedef enum NuaSuggestionKind {
  NUA_SUGGESTION_PASSWORD = 0,
  NUA_SUGGESTION_PASSKEY = 1,
  NUA_SUGGESTION_ADDRESS = 2,
  NUA_SUGGESTION_CARD = 3,    // filled in after Touch ID or the password of the Mac, each time
  NUA_SUGGESTION_CHOICE = 4,  // the site offers it
} NuaSuggestionKind;

typedef enum NuaFormKind {
  NUA_FORM_ADDRESS = 0,
  NUA_FORM_CARD = 1,
} NuaFormKind;

typedef enum NuaSheetAction {
  NUA_SHEET_CHOOSE = 0,  // the row at `index`
  NUA_SHEET_ACCEPT = 1,  // with what was typed
  NUA_SHEET_OTHER = 2,   // the other ways, or look again
  NUA_SHEET_CANCEL = 3,
} NuaSheetAction;

typedef struct NuaSuggestion {
  const char* name;    // of the person at this site, or the first line. It can be empty
  const char* detail;  // a second, quieter text, or empty
  NuaSuggestionKind kind;
} NuaSuggestion;

#define NUA_MENU_TAG -1

typedef struct NuaPageState {
  const char* url;
  // The document that is in the page now, while `url` may be one that is still on its way.
  const char* document_url;
  const char* previous_url;  // where Back leads, or empty
  const char* title;
  bool is_loading;
  double progress;  // 0 to 1
  bool can_go_back;
  bool can_go_forward;
  NuaFailure failure;
  const char* failure_reason;
  NuaWarning warning;
  bool can_open_anyway;
  // Unloaded from memory. It loads again when it is activated in the active window, or reloaded.
  bool is_asleep;
  uint64_t memory_saved;  // Chromium's estimate in bytes, while asleep
  double zoom;      // 1 is the usual size
  bool has_ground;  // the page has said which color is behind everything on it
  uint32_t ground;  // 0xAARRGGBB
  // What it does right now.
  bool is_playing;  // with sound that can be heard, or that is muted
  bool is_muted;
  bool uses_camera;
  bool uses_microphone;
  bool shares_screen;  // or a window or tab
  int http_status;     // of the page itself, 0 when it has none
  int retry_after;     // In seconds, when the site said how long to wait. Else 0
  int refused;         // How often the page heard "too many requests" for something it loaded
  bool is_hanging;     // It does not answer. See page_wait and page_end
  // The page wanted to play something protected, which this engine cannot. It may only have looked.
  bool wants_protection;
  // It wanted that right after the person pressed something.
  bool needs_protection;
  int held;  // See page_held
} NuaPageState;

// 32 bits per pixel, blue first, alpha last and premultiplied.
typedef struct NuaImage {
  const uint8_t* pixels;
  int width;
  int height;
  size_t bytes_per_row;
} NuaImage;

// What plays in a page, as the page's own media session tells it.
typedef struct NuaMediaState {
  bool is_there;  // false: nothing any more, and the rest says nothing
  bool is_playing;
  bool has_video;
  bool is_call;
  bool is_floating;
  bool microphone_is_on;
  bool camera_is_on;
  // What the page lets us do.
  bool can_play;
  bool can_go_back;
  bool can_go_on;
  bool can_seek;
  bool can_seek_by;
  bool can_float;
  bool has_microphone;
  bool has_camera;
  bool can_hang_up;
  const char* title;
  const char* artist;
  // In seconds, as it is now. Below 0 when there is none, as with something live.
  double position;
  double duration;
  double rate;  // 0 while it stands still
} NuaMediaState;

typedef enum NuaMediaAction {
  NUA_MEDIA_PLAY = 0,
  NUA_MEDIA_PAUSE = 1,
  NUA_MEDIA_STOP = 2,
  NUA_MEDIA_PREVIOUS = 3,
  NUA_MEDIA_NEXT = 4,
  NUA_MEDIA_SEEK_BY = 5,  // seconds
  NUA_MEDIA_SEEK_TO = 6,  // seconds
  NUA_MEDIA_MICROPHONE = 7,
  NUA_MEDIA_CAMERA = 8,
  NUA_MEDIA_HANG_UP = 9,
  NUA_MEDIA_FLOAT = 10,  // 1 into a floating window, 0 back. 2 only when the video is what the page is about
} NuaMediaAction;

// A video in a window of its own.
typedef struct NuaFloating {
  void* view;  // an NSView with the video and nothing else, as large as it is made. Can be kept until the video is back
  double width;  // of the video itself
  double height;
  NuaRect from;  // where it was in the page, from the upper left
  bool can_skip_ad;
  bool is_drawn;  // until then the view is empty
} NuaFloating;

typedef enum NuaFloatingAction {
  NUA_FLOATING_CLOSE = 0,  // the video stands still then, as in Chrome and Safari. Back is NUA_MEDIA_FLOAT with 0
  NUA_FLOATING_SKIP_AD = 1,
  NUA_FLOATING_TOGGLE = 2,  // plays or pauses it, also when the page says nothing about its video
} NuaFloatingAction;

typedef enum NuaSiteAccess {
  NUA_SITE_NONE = 0,  // it never asked for this site, or no extension may read this page
  NUA_SITE_ON_CLICK = 1,
  NUA_SITE_READS = 2,
  NUA_SITE_READS_ALL = 3,  // this one and all others
  NUA_SITE_OFF = 4,  // the person keeps it away from here, also after a click
} NuaSiteAccess;

typedef struct NuaExtension {
  const char* id;
  const char* name;
  const char* tooltip;
  bool enabled;  // on the page that is shown
  NuaImage icon;  // with its badge drawn in. No image when the extension brings none
  const char* badge;  // what stands on the icon, or empty
  bool has_panel;  // can show its page beside this tab
  NuaSiteAccess access;  // to the site that is shown
  bool can_change_access;
} NuaExtension;

// An extension that controls a page.
typedef enum NuaDriving {
  NUA_DRIVING_ENDED = 0,
  NUA_DRIVING_BEGAN = 1,
  // The person has stopped it before, and it tries again. Nothing happens without extension_allow_driving.
  NUA_DRIVING_WANTED = 2,
} NuaDriving;

// What the interface provides. `context` is handed back with every call.
typedef struct NuaClient {
  int version;
  void* context;
  // Google's key for its lists of dangerous sites. Without one, or with an empty one, nothing is asked and
  // nothing is warned of. The addresses of pages are never sent.
  const char* safe_browsing_key;
  // Whether nothing of the app was changed since it was signed. Without that there are no passkeys of this Mac.
  bool (*app_is_whole)(void* context);

  // The engine runs. The interface can make its window now.
  void (*ready)(void* context);
  // The engine is about to stop. No call may follow.
  void (*will_quit)(void* context);
  // The Dock, macOS or the menu ends the app. The interface saves what it has and calls `quit`. `to_start_again` when
  // "Relaunch" on a page of Chromium asks: the interface opens itself again afterwards.
  void (*quit_asked)(void* context, bool to_start_again);

  // Windows can be opened for it now. Not `ok`: its folder could not be read or made.
  void (*profile_ready)(void* context, NuaProfileID profile, bool ok);

  // A page, script or extension opened a page. `opener` is 0 when there is none. `peek`: the person wants to look at it
  // over the page that opened it.
  void (*page_opened)(void* context,
                      NuaWindowID window,
                      NuaPageID page,
                      NuaPageID opener,
                      int index,
                      bool active,
                      bool peek);
  // The person wants this new page, just reported with page_opened, side by side with the one that opened it.
  void (*page_beside)(void* context, NuaPageID id, NuaPageID opener);
  // A right click in a page. `menu` is the NSMenu, not shown yet. The interface may put items of its own into it: after
  // `link_item` for the link to `link`, and after `copy_item` for the selected text. Both are NSMenuItems or null.
  // Its items need the tag NUA_MENU_TAG, because Chromium counts its own.
  // The developer tools stand beside this page. `view` fills the whole place, an NSView that is borrowed until this comes
  // again, and the page lies on it at `page`, from the upper left. Null when they are gone. With `hides` the page is
  // not to be seen. `place` is the one the tools have, as in `page_tools_place`.
  void (*page_tools_changed)(void* context, NuaPageID id, void* view, NuaRect page, bool hides,
                             const char* place);
  // `has_picture`: it was opened on a picture, see `page_menu_picture`.
  void (*menu_opens)(void* context, NuaPageID id, void* menu, const char* link, void* link_item, void* copy_item,
                     bool has_picture);
  // The engine closed a page. Its view is gone after this call.
  void (*page_closed)(void* context, NuaPageID page);
  // An extension or script chose, moved or pinned a page.
  void (*page_activated)(void* context, NuaPageID page);
  // It wants to be in front of everything, with its window. The person clicked on its notification or its floating video.
  void (*page_comes_forward)(void* context, NuaPageID page);
  // A notification of a site without a page was clicked, or its settings were asked for with selancar:settings/permissions.
  // The interface opens `url` in a window of this profile and answers with page_give, once.
  void (*page_wanted)(void* context, NuaProfileID profile, const char* url, int request);
  void (*page_moved)(void* context, NuaPageID page, int index, bool pinned);
  // The same tab goes on under another id and with another view, for example when it falls asleep.
  void (*page_replaced)(void* context, NuaPageID old_page, NuaPageID new_page);
  // An extension made, filled, named, folded or emptied a group of tabs. All groups of the window as they are now:
  // [{"id": 32 hexadecimal digits, "name", "color": 0 to 8 as in tab_group_color.h, "folded", "pages": [page]}].
  void (*groups_changed)(void* context, NuaWindowID window, const char* json);

  void (*page_changed)(void* context, NuaPageID page, const NuaPageState* state);
  // The page waits. Every question needs one page_answer, now or later.
  void (*page_asks)(void* context,
                    NuaPageID page,
                    uint64_t id,
                    NuaQuestion question,
                    const char* url,
                    const char* text);
  // The page went on without the answer, for example to another address. Nobody waits for it any more.
  void (*page_question_ended)(void* context, NuaPageID page, uint64_t id);
  void (*page_icon_changed)(void* context,
                            NuaPageID page,
                            const char* url,
                            const NuaImage* icon);
  void (*page_media_changed)(void* context, NuaPageID page, const NuaMediaState* state);
  // A device the page was using is gone, and it goes on with another one. `now` is empty for the speaker of the system.
  void (*page_device_replaced)(void* context, NuaPageID page, const char* gone, const char* now);
  // A site wants to see something. Needs one share_answer. `about`: {"site", "kinds": [NuaShareKind], "sound": the
  // site can take the sound of a tab, "screenSound": and the one of a window or a screen}.
  void (*share_asks)(void* context, NuaPageID page, uint64_t question, const char* about);
  // After share_list, and when something changed: [{"id", "name", "number": of a window, as macOS counts them}].
  void (*share_sources)(void* context, uint64_t question, NuaShareKind kind, const char* sources);
  // How it looks now. Comes again and again.
  void (*share_picture)(void* context, uint64_t question, const char* source, const NuaImage* picture);
  // Nobody waits for the answer any more.
  void (*share_question_ended)(void* context, uint64_t question);
  // The site sees it from now on. `tab` is the page that is shared, or 0.
  void (*share_began)(void* context, uint64_t share, NuaPageID page, NuaShareKind kind, NuaPageID tab);
  void (*share_ended)(void* context, uint64_t share);
  // Null when it is over.
  void (*floating_changed)(void* context, NuaPageID page, const NuaFloating* now);
  // The subtitles of the page for its floating video. `text` is what is said right now, and empty between two sentences.
  void (*page_captions_changed)(void* context, NuaPageID page, bool can_have, bool is_on, const char* text);
  // The cover, or NULL when there is none. With is_video it is the video itself, for page_media_watch.
  void (*page_media_picture)(void* context, NuaPageID page, bool is_video, const NuaImage* picture);

  // What the page plays, after `page_listen`: one channel, about ten times a second. Null when it cannot be heard.
  void (*page_sound)(void* context, NuaPageID page, const float* samples, size_t count, int rate);

  // Passwords. None of these comes for a page that is guarded or controlled.
  // A list belongs under `field`. Again for the same page: the list has changed.
  void (*suggestions_shown)(void* context,
                            NuaPageID page,
                            NuaRect field,
                            const NuaSuggestion* suggestions,
                            int count);
  void (*suggestion_selected)(void* context, NuaPageID page, int index);  // -1 for none
  void (*suggestions_closed)(void* context, NuaPageID page);
  // The person signed in at `site` with a new or another password. Needs one password_answer.
  void (*password_asks)(void* context,
                        NuaPageID page,
                        uint64_t id,
                        bool is_update,
                        const char* site,
                        const char* username);
  // Nobody has to answer any more.
  void (*password_question_ended)(void* context, uint64_t id);
  // The person sent a form with an address or a card that is not saved yet. `text` has a line for each part, and of a
  // card only its kind, the last digits and the date. Needs one form_answer.
  void (*form_asks)(void* context,
                    NuaPageID page,
                    uint64_t id,
                    NuaFormKind kind,
                    bool is_update,
                    const char* text);
  void (*form_question_ended)(void* context, uint64_t id);
  // A question with steps, for a passkey or a device. Again with the same id when it changes. As JSON: "kind" is
  // "passkey", "device" or "cast"; "title", "detail", "problem"; "accept", "cancel" and "other" are names of buttons that are
  // there; "canAccept", "isBusy"; "field" is "pin" or "newPin"; "code" is for a QR code; "isElsewhere" when macOS asks by
  // itself; "staysHere" when the new passkey stays on this Mac; "rows": [{"title", "detail", "kind", "isConnected",
  // "isOfThisMac", "state"}]. For "cast", "state" is "ready", "connecting", "casting", "stopping" or "failed", and "casts" is
  // "site" or "tab" where the site offers a video of its own and "other" changes between them. Its words are the interface's.
  void (*sheet_shown)(void* context, NuaPageID page, uint64_t id, const char* json);
  void (*sheet_closed)(void* context, uint64_t id);
  // What is cast from a profile with Google Cast: [{"id", "device": its name}]. Empty when it ended.
  void (*casting_changed)(void* context, NuaProfileID profile, const char* json);
  // What is saved, or never saved, has changed.
  void (*passwords_changed)(void* context, NuaProfileID profile);
  // With NUA_PASSWORDS_OTHER only. The person is in a field for signing in to `site`. `request` is for
  // password_fill, and valid until the next one of this page.
  void (*password_field_focused)(void* context,
                                 NuaPageID page,
                                 uint64_t request,
                                 const char* site,
                                 NuaRect field,
                                 // It wants a one-time code: `password` of password_fill, without a name.
                                 bool is_code);
  // With NUA_PASSWORDS_OTHER only. The person left the field, or it moved. Also comes without need.
  void (*password_field_left)(void* context, NuaPageID page);
  // With NUA_PASSWORDS_OTHER only. The person signed in with something that Chromium does not know.
  void (*password_sent)(void* context,
                        NuaPageID page,
                        const char* site,
                        const char* username,
                        const char* password);

  // A page wants the whole screen, or is done with it. The page changes at once: its view has to fill the screen soon.
  void (*fullscreen_changed)(void* context, NuaWindowID window, bool on);
  // See permissions_list. Several can come at once.
  void (*permissions_changed)(void* context, NuaProfileID profile);
  // An extension changed the bookmarks. As JSON, one after the other: [{"kind": "added", "id", "title", "added", "url"
  // unless it is a folder, "parent", "after"}, {"kind": "moved", "id", "parent", "after"}, {"kind": "changed", "id",
  // "title", "url"}, {"kind": "removed", "id"}, {"kind": "sorted", "parent", "ids"}, {"kind": "cleared"}]. "parent" is
  // empty for the top. "after" is the one before it, empty for none, and missing for the end of the list. The interface
  // answers with bookmarks_set, also when nothing is different then.
  void (*bookmarks_changed)(void* context, NuaProfileID profile, const char* json);
  // The site of this page offers to open links of a kind: "mailto" or "webcal". `url` has "%s" where the link goes in.
  // Nothing happens until the interface says so with link_places_set. Can come again and again.
  void (*page_offers_links)(void* context, NuaPageID page, const char* kind, const char* url);

  // A file is on its way, or something about it changed. The first news come once its place is chosen.
  void (*download_changed)(void* context, NuaProfileID profile, const NuaDownload* download);

  // The set of extension buttons, or how one looks, has changed.
  void (*extensions_changed)(void* context, NuaWindowID window);
  // An extension shows its popup. The interface places the view and sizes it as asked.
  void (*popup_opened)(void* context,
                       NuaWindowID window,
                       const char* extension,
                       void* native_view,
                       int width,
                       int height);
  void (*popup_resized)(void* context, NuaWindowID window, int width, int height);
  void (*popup_closed)(void* context, NuaWindowID window);
  // An extension's page beside the tabs. Also sent when another one takes its place, or when it is asked for while
  // something lies over it. `by_tab`: nobody asked, the tab that comes into view had it.
  void (*side_panel_opened)(void* context,
                            NuaWindowID window,
                            const char* extension,
                            const char* name,
                            void* native_view,
                            bool by_tab);
  void (*side_panel_closed)(void* context, NuaWindowID window);

  // Needs one extension_answer. `about`: {"id", "name", "drives": it can control pages,
  // "permissions": [{"text", "details": [text]}]}. `page` is 0 when
  // no page asks. `icon` can be NULL.
  void (*extension_asks)(void* context,
                         NuaProfileID profile,
                         NuaPageID page,
                         uint64_t id,
                         NuaExtensionQuestion question,
                         const char* about,
                         const NuaImage* icon);
  // The page went away, so the answer is no.
  void (*extension_question_ended)(void* context, uint64_t id);
  void (*extension_installed)(void* context, NuaProfileID profile, const char* extension, const char* name);
  void (*extension_failed)(void* context, NuaProfileID profile, const char* message);
  // `name` is empty when it ended.
  void (*page_driven)(void* context,
                      NuaPageID page,
                      const char* extension,
                      const char* name,
                      NuaDriving state);
  // See extensions_list.
  void (*extensions_list_changed)(void* context, NuaProfileID profile);
  // A page wanted to open another one on top of what the person clicked, and that was held back. `url` is empty for a
  // window without an address. Not `window`: the page itself wanted to go there. They count in `held` until it is left.
  void (*page_held)(void* context, NuaPageID page, const char* url, bool window);
} NuaClient;

// Development only: a piece of Chromium's work on the main thread.
typedef struct NuaTask {
  double start;  // seconds on the system's steady clock
  double seconds;
  const char* origin;  // the function and file that asked for it
} NuaTask;

typedef void (*NuaDone)(void* context);
typedef void (*NuaImageDone)(void* context, const NuaImage* image);  // NULL when it failed
typedef void (*NuaTextDone)(void* context, bool ok, const char* text);
// Which place is marked, from 1, and how many there are. Both 0 when there is none.
typedef void (*NuaFindDone)(void* context, int current, int count);
typedef void (*NuaDataVisitor)(void* context, const uint8_t* data, size_t length);
typedef void (*NuaTaskVisitor)(void* context, const NuaTask* task);
typedef void (*NuaExtensionVisitor)(void* context, const NuaExtension* extension);

// What the engine provides.
typedef struct NuaEngine {
  int version;

  // `folder` is its name beside the other profiles. The same one gives the same id. profile_ready follows, also when it
  // is loaded already.
  NuaProfileID (*profile_open)(const char* folder);
  // Can be used at once when its profile is ready, and until profile_close.
  NuaProfileID (*profile_open_private)(NuaProfileID profile);
  // Closes its windows. What a private one knew is gone.
  void (*profile_close)(NuaProfileID profile);
  // Also deletes everything it kept. The last files go at the next start.
  void (*profile_delete)(NuaProfileID profile);

  // `native_window` holds the pages, and Chromium's own dialogs attach to it. It has to live until window_close.
  NuaWindowID (*window_open)(NuaProfileID profile, void* native_window);
  void (*window_set_active)(NuaWindowID window, bool active);
  // With all pages in it.
  void (*window_close)(NuaWindowID window);

  // Pages. A page opened here is not reported with page_opened.
  NuaPageID (*page_open)(NuaWindowID window, const char* url, bool active);
  // The answer to page_wanted. 0 when none opened.
  void (*page_give)(int request, NuaPageID page);
  void (*page_close)(NuaPageID page);
  void (*page_activate)(NuaPageID page);
  // Also from one window to another of the same profile. The page goes on without loading again.
  void (*page_move)(NuaPageID page, NuaWindowID window, int index, bool pinned);
  // After the pages were moved. {"order": [page], "groups": as in groups_changed}. Pages of a group follow each other.
  void (*window_group)(NuaWindowID window, const char* json);
  void* (*page_view)(NuaPageID page);
  void (*page_focus)(NuaPageID page);
  // The keyboard is in a field of the page now, so what is typed and undone belongs there.
  bool (*page_takes_text)(NuaPageID page);
  void (*page_load)(NuaPageID page, const char* url);
  // Shows this document of the interface, as the page at `url`: relative addresses, cookies of pictures and what the page
  // believes to be its address are from there. At most 1 MB.
  void (*page_show)(NuaPageID page, const char* html, const char* url);
  // Past the warning, when `can_open_anyway`. Only for a press of the person: scripts and page control get
  // no answer while a warning is shown.
  void (*page_open_anyway)(NuaPageID page);
  void (*page_back)(NuaPageID page);
  void (*page_forward)(NuaPageID page);
  void (*page_reload)(NuaPageID page);
  void (*page_stop)(NuaPageID page);
  // Loads a page with the history that page_state gave, in place of page_open. 0 when the data cannot be read.
  NuaPageID (*page_restore)(NuaWindowID window, const uint8_t* data, size_t length, bool active);
  // Its history, where it was scrolled and what was typed, without passwords. Calls back at once, or not at all
  // when there is nothing to keep.
  void (*page_state)(NuaPageID page, NuaDataVisitor visitor, void* context);
  // Marks the next place with this text and scrolls there. An older question is answered with 0 and 0.
  void (*page_find)(NuaPageID page, const char* text, bool forward, NuaFindDone done, void* context);
  void (*page_find_stop)(NuaPageID page);
  // Chromium keeps the size for each site, and changes all its pages.
  void (*page_zoom)(NuaPageID page, double factor);
  void (*site_zoom)(NuaProfileID profile, const char* host, double factor);
  // Opens the print window of the system.
  void (*page_print)(NuaPageID page);
  void (*page_mute)(NuaPageID page, bool on);
  void (*page_media)(NuaPageID page, NuaMediaAction action, double value);
  // What the page plays comes to `page_sound` until this is off again. The person goes on hearing it.
  void (*page_listen)(NuaPageID page, bool on);
  // The picture the last menu of the page was opened on.
  void (*page_menu_picture)(NuaPageID page, NuaImageDone done, void* context);
  // Turns the subtitles of its floating video on or off, in the page itself.
  void (*page_captions)(NuaPageID page, bool on);
  void (*floating_do)(NuaPageID page, NuaFloatingAction action);
  // While its window moves or grows, the video is only scaled. Afterwards it is drawn as large as it is seen.
  void (*floating_moves)(NuaPageID page, bool moves);
  // Sends pictures of the video of a page that is not shown, until it is turned off.
  void (*page_media_watch)(NuaPageID page, bool on);
  // Ends what the page shows over the whole screen.
  void (*fullscreen_end)(NuaWindowID window);
  // For one that hangs: gives it more time, or ends its process, which then counts as a crash.
  void (*page_wait)(NuaPageID page);
  void (*page_end)(NuaPageID page);
  // Chromium's developer tools, and the text a page is made of in a new tab.
  // Opens and closes them, or opens them at "console" or to choose an "element". Empty for neither. Nothing happens on
  // pages of the browser itself.
  void (*page_inspect)(NuaPageID page, const char* at);
  // Opens them when they are not. Where they stand from now on in this profile: "right", "bottom", "left" or "undocked" for a window of their own.
  // `remembered` is what the next ones begin with, when this place is only for as long as there is no room.
  void (*page_tools_place)(NuaPageID page, const char* place, const char* remembered);
  void (*page_source)(NuaPageID page);
  // In bytes. 0 while nobody knows: Chromium measures every few minutes.
  int64_t (*page_memory)(NuaPageID page);
  // The number of the process that draws it. Pages of one site can share it. 0 while it sleeps.
  int (*page_process)(NuaPageID page);
  // The page from its top to its end as a PNG in base64, for the person alone.
  void (*page_whole_picture)(NuaPageID page, NuaTextDone done, void* context);
  // The page as it would be printed, as a PDF in base64.
  void (*page_pdf)(NuaPageID page, NuaTextDone done, void* context);

  // What sites may use: {"https://meet.example": {"camera": true}}. What was never answered is not in it. The names:
  // camera, cameraMovement, microphone, location, notifications, clipboard, downloads, localNetwork, thisMac, screens,
  // music, fonts, presence, pointer, keyboard.
  void (*permissions_list)(NuaProfileID profile, NuaTextDone done, void* context);
  void (*permission_set)(NuaProfileID profile, const char* site, const char* name, NuaPermission answer);

  void (*profile_choose)(NuaProfileID profile, NuaChoice choice, int value);
  // Everything of the profile and its private windows goes through `server`, such as "socks5://proxy.example:1080", or
  // stops. Empty for no proxy. `done` comes when nothing is left on the old way. The password is not kept.
  void (*profile_set_proxy)(NuaProfileID profile, const char* server, const char* name, const char* password,
                            NuaDone done, void* context);
  // What stands at an address that is safe on the way, at most `limit` bytes. For the suggestions of a search engine: the
  // same way as the pages of the profile, without cookies or sign-ins, nothing is kept, and no other address is followed.
  void (*text_of)(NuaProfileID profile, const char* url, size_t limit, NuaTextDone done, void* context);
  // Who looks up the names of sites, for all profiles: "off", "automatic", or "secure" with a server such as
  // "https://dns.example/dns-query". False when that is none.
  bool (*set_secure_names)(const char* mode, const char* server);
  // {"cameras": [{"id", "name"}], "microphones": [{"id", "name"}], "speakers": [{"id", "name"}]}. Pages get the first
  // one, unless they ask for another. The first speaker is the one of the system.
  void (*devices_list)(NuaProfileID profile, NuaTextDone done, void* context);
  // Makes it the first from now on. It stays that also when it was gone for a while.
  void (*device_choose)(NuaProfileID profile, const char* id);
  // The same for one site, such as "https://meet.example". It comes before the choice for all. Kept until the app quits.
  void (*site_device_choose)(NuaProfileID profile, const char* site, NuaDevice kind, const char* id);
  // What the page uses now: {"cameras": [id], "microphones": [id], "speaker": id}. The speaker is empty for the one of the
  // system.
  void (*page_devices)(NuaPageID page, NuaTextDone done, void* context);
  // Moves the page to another one while it goes on. Nothing happens when it uses none of this kind.
  void (*page_device_choose)(NuaPageID page, NuaDevice kind, const char* id);

  // Begins to list windows or screens for a question. macOS may ask the person for this once.
  void (*share_list)(uint64_t question, NuaShareKind kind);
  // One from share_sources, "tab:" and the id of a page, or NULL for no.
  void (*share_answer)(uint64_t question, const char* source, bool with_sound);
  void (*share_stop)(uint64_t share);

  // Where files go, for all profiles, and whether to ask for each one.
  void (*downloads_set_place)(const char* folder, bool asks);
  void (*download_pause)(uint64_t id);
  void (*download_resume)(uint64_t id);
  // Deletes what has arrived. A complete file stays.
  void (*download_cancel)(uint64_t id);
  // The person wants a file that is held back. Never call it for anybody else.
  void (*download_keep)(uint64_t id);
  // Takes files out of Chromium's own list. They stay on the disk. urls: separated by new lines, or NULL for all since
  // then, in seconds since 1970.
  void (*downloads_forget)(NuaProfileID profile, const char* urls, double since);

  // Unloads a page that is not shown. Chromium refuses when something would be lost, such as typed
  // text or a call. Then `done` gets false and Chromium's reasons.
  void (*page_sleep)(NuaPageID page, NuaTextDone done, void* context);

  void (*set_memory_saver)(NuaMemorySaver level);
  // Sites that never sleep, such as "example.com", separated by commas. In place of all from before.
  void (*set_awake_sites)(NuaProfileID profile, const char* sites);
  // Takes addresses, separated by new lines, out of Chromium's own list of visited pages.
  void (*history_delete)(NuaProfileID profile, const char* urls);
  // Undo: pages that were just taken out are back, as [{"url", "title", "visits", "last"}] with seconds since 1970.
  void (*history_put_back)(NuaProfileID profile, const char* pages);
  // Every visit since then, in seconds since 1970. 0 for all.
  void (*history_delete_since)(NuaProfileID profile, double since);
  // All pages of a site such as "example.com", also with "www." before it. "mail.example.com" is another one, and so is
  // "example.com:8080".
  void (*history_delete_site)(NuaProfileID profile, const char* site);
  // The bookmarks that Chromium has, as [{"id", "title", "added", "url" or "children"}]. Only needed once, before the
  // first bookmarks_set, for what an extension may have put there.
  void (*bookmarks_read)(NuaProfileID profile, NuaTextDone done, void* context);
  // All bookmarks of the profile in the same form. Extensions see exactly these.
  void (*bookmarks_set)(NuaProfileID profile, const char* json);
  // Sites as apps, with a window and an icon in the Dock of their own and the sign-ins of the profile. A private window has
  // none. page_app_install answers with {"id", "name", "url", "isNew"}, and apps_list with a list of these.
  void (*page_app_install)(NuaPageID page, NuaTextDone done, void* context);
  void (*apps_list)(NuaProfileID profile, NuaTextDone done, void* context);
  void (*app_open)(NuaProfileID profile, const char* app);
  void (*app_remove)(NuaProfileID profile, const char* app, NuaTextDone done, void* context);
  // Which sites open links that are no web pages: {"mailto": "https://mail.example/new?to=%s"}. A kind that is missing
  // goes to macOS again.
  void (*link_places_set)(NuaProfileID profile, const char* json);
  // Sites on which everything embedded keeps its cookies, with NUA_CHOICE_OTHER_SITES. Separated by commas.
  void (*cookies_allow_sites)(NuaProfileID profile, const char* sites);
  void (*energy_saver_set)(NuaEnergySaver level);
  // Deletes what sites keep, and Chromium's own list of visited pages. since: seconds since 1970, or
  // 0 for everything. site: such as "example.com", or NULL for all of them.
  void (*data_clear)(NuaProfileID profile,
                     double since,
                     const char* site,
                     NuaTextDone done,
                     void* context);
  // Answers with the site that `data_clear` really clears: "example.com" for "mail.example.com".
  void (*data_reach)(const char* site, NuaTextDone done, void* context);

  // The cookies that a host would get, as JSON: [{"name": "...", "httpOnly": true}].
  void (*cookies_list)(NuaProfileID profile, const char* host, NuaTextDone done, void* context);
  // Cookies of another browser, as JSON without what is in them: [{"name", "domain", "path", "top", "hasAncestor",
  // "created", "expires", "used", "updated", "isSecure", "isHTTPOnly", "sameSite", "priority", "scheme", "port",
  // "source", "size", "isSignIn"}]. `values` has that, one behind the other, each `size` bytes long. A site that has
  // cookies here is left alone. Answers with {"added": 1, "failed": 0, "sites": ["example.com"], "kept": [],
  // "left": 0}, where "left" counts sites that found no room.
  void (*cookies_import)(NuaProfileID profile,
                         const char* json,
                         const void* values,
                         size_t size,
                         NuaTextDone done,
                         void* context);

  void (*page_snapshot)(NuaPageID page, NuaImageDone done, void* context);
  // Calls back once a frame with the view's present size has been handed to the screen, and after a
  // second at the latest: a page in a covered window does not draw.
  void (*page_did_render)(NuaPageID page, NuaDone done, void* context);

  // Why a page should be left alone, asked before the interface puts its tab away.
  void (*page_activity)(NuaPageID page, bool* is_playing, bool* is_capturing, bool* is_edited);

  // Page control. The base for the AI tools, without any AI. The answers are JSON.
  // While controlled, a page that is not shown runs at full speed and believes it has the keyboard. The
  // window, the real keyboard focus and the pointer are not touched. scroll, type and click need it.
  void (*page_control)(NuaPageID page, bool on);
  // read: address, title, scroll position, text, and the things that can be used, each with an id.
  void (*page_read)(NuaPageID page, NuaTextDone done, void* context);
  void (*page_scroll)(NuaPageID page, double dx, double dy, NuaTextDone done, void* context);
  // Types into the element that has the focus inside the page.
  void (*page_type)(NuaPageID page, const char* text, NuaTextDone done, void* context);
  // What is at this place of the page, in its own points, gets a press as from a mouse. The real pointer stays.
  void (*page_press)(NuaPageID page, double x, double y, NuaTextDone done, void* context);
  void (*page_key)(NuaPageID page, const char* name, NuaTextDone done, void* context);  // "Enter", "Backspace"
  // The same place is a list. Takes the entry with these words, the `number`th of several, from 0.
  void (*page_choose)(NuaPageID page,
                      double x,
                      double y,
                      const char* words,
                      int number,
                      NuaTextDone done,
                      void* context);
  // Scrolls an element from the last read into view and clicks it as a person would.
  void (*page_click)(NuaPageID page, int element, NuaTextDone done, void* context);

  // Runs a script that gives text or a promise of it, in a world that the page cannot see. `done` gets
  // false when the page went away before the end.
  void (*page_run)(NuaPageID page, const char* script, NuaTextDone done, void* context);
  // The frames of the page that another site or another part of the same one is in: [{"id", "parent", "url"}]. The parent of
  // one on the page itself is 0.
  void (*page_frames)(NuaPageID page, NuaTextDone done, void* context);
  // The same as page_run, in one of them. An id of another page is refused.
  void (*page_run_in)(NuaPageID page, int frame, const char* script, NuaTextDone done, void* context);
  // The actions that the page itself offers to AI at this moment, as Chromium describes them. The page has to be
  // controlled for all three.
  void (*page_offers)(NuaPageID page, NuaTextDone done, void* context);
  // Runs one of them. An id counts until the page takes the action back, changes it or is loaded again. One at a time.
  // {"status": "Completed", "Canceled" or "Error", "output", "error"}
  void (*page_use_offer)(NuaPageID page, const char* id, const char* input, NuaTextDone done, void* context);
  // Ends the wait for it. `tells_page`: the page is told, and clears a form that the action has filled in.
  void (*page_stop_offer)(NuaPageID page, bool tells_page);
  // What a tab with a PDF says: {"isReady", "now": the page in view, from 1, "marked": text, "pages": [text]}, without
  // the texts when only the number of pages matters. `isReady` is false while it loads or waits for its password.
  // Empty for every other page.
  void (*page_paper)(NuaPageID page, bool with_text, NuaTextDone done, void* context);
  void (*page_paper_show)(NuaPageID page, int number);  // From 1
  // A guarded page asks with page_asks before it leaves, downloads or shows a question.
  void (*page_guard)(NuaPageID page, bool on);
  void (*page_answer)(uint64_t id, NuaAnswer answer);

  // Ads and trackers. The rules are for all profiles: a file as Chromium reads it, and a name for this version of it.
  // It takes some seconds in the background, and the version from before counts until then, also after a restart.
  void (*blocking_rules)(const char* path, const char* version);
  // The version that is ready, or "".
  void (*blocking_version)(NuaTextDone done, void* context);
  // For pages that open from now on. `off` are hosts with commas between them, each with everything below it. `opens` are
  // the same, and count at once: sites that may open pages the person did not click. See page_held.
  void (*blocking_set)(NuaProfileID profile, bool on, const char* off, const char* opens);
  // How many requests of the page that is open were blocked.
  int (*page_blocked)(NuaPageID page);

  // Passwords. Sites are such as "https://example.com".
  void (*passwords_set_place)(NuaProfileID profile, NuaPasswordPlace place);
  void (*suggestion_select)(NuaPageID page, int index);  // -1 for none
  void (*suggestion_accept)(NuaPageID page, int index);
  void (*suggestions_close)(NuaPageID page);
  void (*password_answer)(uint64_t id, NuaPasswordAnswer answer, const char* username);
  void (*password_fill)(uint64_t request, const char* username, const char* password);
  void (*form_answer)(uint64_t id, bool yes);
  // Only for a press of the person.
  void (*sheet_act)(uint64_t id, NuaSheetAction action, int index, const char* text);
  // Opens the list of Google Cast for this tab, a sheet of the kind "cast". Devices are looked for until it is closed and
  // nothing is cast.
  void (*cast_open)(NuaPageID page);
  void (*cast_stop)(NuaProfileID profile, const char* id);
  // The passkeys of this Mac: {"hasPlace": whether this build can keep any, "count": all of them, "passkeys": [{"id", "site",
  // "name", "display"}]}, without those that a site wanted to be found only by their number. Never a key.
  void (*passkeys_list)(NuaProfileID profile, NuaTextDone done, void* context);
  void (*passkey_rename)(NuaProfileID profile, const char* id, const char* name, NuaTextDone done, void* context);
  void (*passkey_delete)(NuaProfileID profile, const char* id, NuaTextDone done, void* context);
  // Before the profile goes: nobody finds them again without it.
  void (*passkeys_delete_all)(NuaProfileID profile, NuaTextDone done, void* context);
  // {"addresses": [{"id", "name", "company", "street", "postal", "city", "state", "country", "phone", "email"}],
  //  "cards": [{"id", "title", "holder", "month", "year"}]}. No numbers of cards.
  void (*forms_list)(NuaProfileID profile, NuaTextDone done, void* context);
  // One of the above, without "id" for a new one. A card has "isCard", and "number" when it is new.
  void (*form_save)(NuaProfileID profile, const char* json, NuaTextDone done, void* context);
  void (*form_delete)(NuaProfileID profile, const char* id);
  // {"saved": [{"id", "site", "username"}], "never": [site], "takenBy": name of an extension}. No passwords.
  void (*passwords_list)(NuaProfileID profile, NuaTextDone done, void* context);
  // The interface asks for Touch ID first.
  void (*password_reveal)(NuaProfileID profile, const char* id, NuaTextDone done, void* context);
  // `id` is empty for a new one.
  void (*password_save)(NuaProfileID profile,
                        const char* id,
                        const char* url,
                        const char* username,
                        const char* password,
                        NuaTextDone done,
                        void* context);
  void (*password_delete)(NuaProfileID profile, const char* id);
  // Nua may ask there again.
  void (*password_forget_site)(NuaProfileID profile, const char* site);
  // `json`: [{"url", "username", "password", "note"}]. Adds what is new, and gives {"added": 1, "same": 1,
  // "unusable": 1, "changed": [index in the list], "changedAt": [seconds since 1970, one for each changed],
  // "missing": [index]}. The changed ones stay as they are unless `replaces`. With "adds": false in a row it is
  // not added when it is missing.
  void (*passwords_import)(NuaProfileID profile,
                           const char* json,
                           bool replaces,
                           NuaTextDone done,
                           void* context);

  void (*extensions_visit)(NuaWindowID window, NuaExtensionVisitor visitor, void* context);
  // As if the person pressed the extension's button.
  void (*extension_press)(NuaWindowID window, const char* extension);
  // Loads an unpacked extension from a folder.
  void (*extension_load)(NuaProfileID profile, const char* path, NuaTextDone done, void* context);
  void (*popup_close)(NuaWindowID window);
  void (*side_panel_close)(NuaWindowID window);
  // As if its button was pressed, and never closes it.
  void (*side_panel_open)(NuaWindowID window, const char* extension);
  // Something else lies over the panel. It stays as it is, and its own button brings it back instead of closing it.
  void (*side_panel_cover)(NuaWindowID window, bool covered);
  // For the site in view. NUA_SITE_READS_ALL counts as NUA_SITE_READS.
  void (*extension_set_access)(NuaWindowID window, const char* extension, NuaSiteAccess access);
  // See page_driven. Stopping ends it in all tabs of the profile.
  void (*extension_stop_driving)(NuaPageID page, const char* extension);
  void (*extension_allow_driving)(NuaPageID page, const char* extension);
  // `native_event`: a key press that the interface has no use for. Whether an extension took it.
  bool (*extensions_key)(NuaWindowID window, void* native_event);

  void (*extension_answer)(uint64_t id, bool yes);
  // [{"id", "name", "version", "about", "icon": path, "isOn", "canChange", "isPrivateAllowed", "isFromStore",
  // "options": URL, "permissions": [{"text", "details": [text]}], "shortcuts": [{"command", "title", "keys"}]}]
  void (*extensions_list)(NuaProfileID profile, NuaTextDone done, void* context);
  // Turning one on can ask first, see extension_asks.
  void (*extension_set_enabled)(NuaProfileID profile, const char* extension, bool on);
  void (*extension_set_private)(NuaProfileID profile, const char* extension, bool allowed);
  // `keys` as in a manifest: "Command+Shift+Y". Empty takes them away. What another extension had goes to this one.
  void (*extension_set_shortcut)(NuaProfileID profile,
                                 const char* extension,
                                 const char* command,
                                 const char* keys);
  void (*extension_remove)(NuaProfileID profile, const char* extension);

  // Measures how long Chromium keeps the main thread. Off unless asked. A visit empties the list.
  void (*tasks_record)(bool on);
  void (*tasks_visit)(NuaTaskVisitor visitor, void* context);

  void (*quit)(void);
} NuaEngine;

#if defined(_WIN32)
#define NUA_EXPORT __declspec(dllexport)
#else
#define NUA_EXPORT __attribute__((visibility("default")))
#endif

// Runs the browser and returns its exit code when it ends. `client` must stay valid until then.
NUA_EXPORT int NuaMain(int argc, const char** argv, const NuaClient* client);
// Valid from `ready` on.
NUA_EXPORT const NuaEngine* NuaGetEngine(void);

#ifdef __cplusplus
}
#endif

#endif  // NUA_PUBLIC_NUA_BRIDGE_H_
