# Notifications of websites
They are to work as Chrome's do on a Mac.

## What was wrong
Until 2026-12-28 a website's notification showed **nothing** in Selancar, and nobody was told. macOS has an old and a new way for notifications, and an app may use only one. Selancar's own news use the new one, Chromium on the Mac the old one. macOS wrote into its log: "You can't mix modern clients with legacy clients", and refused Chromium's. A test build could not show it, because test runs send none.

The notes also said that closed sites need a key from Google. They do not. Tried in our Chromium, without any key and with a made-up site: signing up works, Google's service took an encrypted message (201), and it arrived in the site's service worker.

## How it works now
- **One way.** Chromium's part for the new way was only for installed web apps. A patch uses it for all, `mac_notification_provider_impl.mm`.
- **One receiver.** macOS tells one object about all clicks. That is `News.Clicks`. It keeps Selancar's own and passes on what belongs to websites.
- **One name.** Chromium shows notifications that stay until they are closed with a second app of its own name. Here all come from Selancar. How long they stay is a choice in System Settings.
- **The yes of macOS.** After the first site is allowed, macOS asks once for all of Selancar. If it says no, a line in the window says so and opens System Settings, and Settings says it beside the sites.
- **A click** brings the tab forward. When the tab, its window or all windows are gone, the site opens in a window of the same profile (`page_wanted` in the bridge). The settings button of a notification opens Selancar's Settings.
- **Private windows** never notify. Chromium says no to the site after a moment, so that it cannot tell.
- **Without a window** Selancar stays in the Dock, and messages still arrive. After Command-Q nothing arrives until the next start. There is no helper in the background.

## In front and behind
- **A website's** notification is the one of macOS, also while Selancar is in front, as in Chrome. There is no copy inside the window.
- **Selancar's own news** show in the window while it is in front, and only then as a notification when no window can be seen:

| News | In front |
| --- | --- |
| AI is done, or needs an answer | The dot or "Needs you" on the AI button. When the window in front has another profile, a line that names it |
| A routine is done, waits, failed or was turned off | A line with a button |
| Another app wants to work in Selancar | Its card, in a window of its own |

- **A click on own news** opens the chat it is about, also when every window is closed. Until 2026-12-28 a click on "AI is done" only brought Selancar forward.
- **A private chat** never gives its title to Notification Center.

## Google's push service
- **When:** only once a site that may notify signs up. Without one, Chromium does not connect.
- **What Google learns** is on the privacy page.
- **Terms**, looked at on 2026-12-28 without legal advice: neither [Chromium's page on keys](https://www.chromium.org/developers/how-tos/api-keys/) nor the [terms for Google's APIs](https://developers.google.com/terms) or [Firebase](https://firebase.google.com/terms) name this use by another browser, neither as allowed nor as forbidden. Brave offers the same service behind a switch. A small risk that is accepted. If Google ever refuses it, sites that are open can still notify.

## Seen working on the signed app
Not tried yet. It needs the build of Chromium with these patches.

To see in one run, with a made-up site and a throwaway folder:
- [ ] A website's notification with Selancar in front, and with it behind
- [ ] A click on it: its tab open, the tab closed, all windows closed, Selancar quit
- [ ] News of Selancar itself, and a click on it that opens the chat
- [ ] A message to a closed site, also without a window, and none after Command-Q
- [ ] Two profiles, and a private window
- [ ] macOS says no: the line in the window and in Settings
- [ ] No connection to Google before a site signs up
