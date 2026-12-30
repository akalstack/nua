# Waiting for the owner

What only you can do or decide: it needs your account, your hand, your money or your yes. Gone through completely on 2026-12-28. Everything else goes on around it, with a sensible choice made for now. What is settled stands at the end.

## Before 0.1.0 is out
Sorted on 2026-12-28 from everything below and in [the plan](PLAN.md).

**Only you can do it, and the download waits for it:**
1. Say yes to publishing: the download, the feed and its link on the website. [releasing.md](releasing.md#publish) has the commands. It includes [the counter](releasing.md#the-counter) in front of the downloads, which needs its own yes, and a token that you make if you want to read the numbers.
2. Open the finished dmg on another Mac that never had Selancar, downloaded with a browser. macOS should not warn. No second Mac was here to try it on.
3. Keep a second copy of the key for updates in your password manager.
4. **See one notification.** Allow a site to notify, say Allow when macOS asks, and click what comes: once with Selancar in front, once behind another app, once with every window closed. Messages do arrive on the signed app, but nobody has seen one on the screen or clicked it. [What was seen](stage-4x-notifications.md#seen-working-on-the-signed-app). Until then the website and the changelog call notifications unfinished.
5. Use it for a day with your own sites and one real AI: import, sign in, a call with camera and microphone. A program tried all of that with made-up pages only.
6. Let browsers on this Mac use the microphone again: unlock it and answer the permission questions that macOS shows. If that does not help, plug the webcam in again or restart. On 2026-12-30 no browser on it got a microphone, Google Chrome neither, so the check of calls could not end. See [release-0.1.0.md](release-0.1.0.md).

**Soon after:** decide who watches Chromium's security releases, and on which machine they are built. The first fixes usually come within a week.

**Try once, whenever you like:** play a video of a news site or a podcast, choose **View > AirPlay** and pick your TV or speaker. The list of macOS opens, but no TV was here to send to. Then say whether Google Cast is worth its connections to Google, for YouTube on a TV.

**Everything else below can wait.** It is trying things with your own accounts, matters of taste, or services that let Selancar in only later. What does not work without it is named on the website and in the changelog: Apple Passwords, notifications, and some protected video.

## Try these first
1. Use Selancar as your main browser for a week and note what annoys you.
2. Import once from the browser you really use, and look at your tabs, sign-ins and passwords.
3. Sign in, pay and share a document once on your usual sites, and note where Selancar wrongly stops something.
4. Give a real AI with your plan one small task, and send it a second message while it works.
5. Make a real call with your camera and microphone, and share your screen once.
6. Turn on VoiceOver for ten minutes and listen whether you find your way through tabs, a chat and Settings.
7. Make a passkey with Touch ID on a site of yours, and sign in with it.
8. Let one routine run for two weeks with **Keep routines running after I quit** on.
9. Look at the themes, light and dark, and say which ones should go.
10. Keep a second copy of the key for updates in your password manager, because without it no installed Selancar can be updated.

## Needs approval first
- Publishing a build or a release, or spending money
- Anything sent to other people or services in the owner's name

## VoiceOver
- [ ] **Listen for ten minutes with VoiceOver**, once with Increase Contrast too. Tests check what it is told: names, order, and what it says by itself. How that sounds nobody has heard. Listen to tabs, groups, the tab list and split view; the find bar and the Library; the question of a site and the line that says what was stopped; a chat with a card, the list of permissions, "Sent" and the other words for waiting messages; the task list and the live picture; Settings; the player and the **Solve** window

## Made-up data of tests in the real folder
- [ ] **Look at your profiles in Selancar.** On 2026-12-23 window tests wrote into `~/Library/Application Support/Selancar`, the last time at 21:26, see [the findings](stage-4d-findings.md#tests-reached-the-real-selancar-folder). A profile "Work" or tabs with an address like `127.0.0.1` are from the tests. Tabs and profiles of your own from before may have been replaced there. Nothing in the folder was read, repaired or deleted since. If nothing of yours is in it, move the folder to the Trash while Selancar is closed.

## Stage 0B
- [ ] **The Chromium build for Intel. Deferred by the owner on 2026-12-23: Apple silicon first, all of it complete.** It was begun once with 160.0.8195.45 and got through 42,000 of 120,000 steps without an error. That begun build is gone, so it starts from the beginning: `JOBS=4 scripts/chromium/build.sh x64`, then `make build`, `scripts/chromium/bundle.sh x64`, and `ENGINE_ARCH=x86_64 APP=build/chromium-x64/Selancar.app scripts/check-engine.sh intel` for the check under Rosetta
- [ ] Try the Chromium version by hand for a while, on real sites and with real input methods. So far a program typed and clicked on local test pages, behind a locked screen
- [ ] A Mac or build machine with at least 32 GB of memory, for the last part of optimizing: Chromium as one piece while it is linked. 0.1.0 has everything else of an official build, also the training data for speed. This Mac has too little memory for the rest

## Seen while making the pictures
- [ ] When a site puts a menu of choices inside its label, the card that asks before sending shows all the choices as the name of the field. The value is right. To be fixed after 0.1.0

## Stage 4K
- [ ] Ask a real AI with your plan, and a small local model, to compare two products and to show a list to choose from. Both should come as cards. The checks used a pretend AI

## Stage 4L
- [ ] When the first public build exists: add the website and the link to the signed and notarized download to that request. Apple's form for a pull request requires both, so Apple may wait for them. Any answer in public goes out only with the owner's yes. The names and the extension folder in it must not change any more
- [ ] **Passkeys from Apple Passwords.** Apple has to give its permission for browsers (`com.apple.developer.web-browser.public-key-credential`, a separate form for macOS). The form asks for an organization's developer account, and the current certificate is in a person's name. Decide whether akalstack gets an account as an organization. Others report long waits, so ask early. Passkeys kept by Selancar, on a phone and on security keys do not wait for this
- [ ] **Apple Passwords with Apple's real program.** Built and tested against a pretend one, because macOS ends the real one until Apple has added Selancar. Until then the choice says "Not available yet", and it starts to work by itself. Then try: the six digits, filling in, a one-time code, saving (Apple's own window should ask), and whether `www.` in front of a site matters to it. How codes and saving look was read from open projects and never seen answered
- [ ] **Bitwarden with a real vault**, by hand: install it from the Chrome Web Store, sign in, save, fill in, a passkey, and unlock with Touch ID through its desktop app. In Selancar only loading it was tested, see [the findings](stage-4l-findings.md#bitwarden). Touch ID needs the desktop app with an account, and that app is the owner's. The way it uses, a helper program with the name `com.8bit.bitwarden`, passed with a made-up helper

## Stage 1
- [ ] **Use Selancar as the main browser for one week**, best as the default browser of this Mac (Settings > General, macOS asks you itself). Drag tabs, use split view and the sidebar that slides out, take over while AI works. A program did all of it with a pretend pointer, nobody by hand
- [ ] Let a real site ask for the camera, the microphone and the location, for example a test call. macOS shows its own question first, and nobody was there to answer it. The card and what follows from the answer were tested with a pretend question
- [ ] Drag a tab out of the window, and onto another window. It was tested with a pretend pointer while the Mac was locked, so the moved page was only seen in a picture of its engine, not on the screen
- [ ] Print one page. The print window opens, but nothing was sent to a printer

## Stage 2
- [ ] The icons of the search engines Ecosia (48 pixels) and Startpage (64) come from their own sites, because neither has a page with files for others. If an owner of an icon objects, `EngineIcon` can show a letter instead
- [ ] **Try Quick Links with your own work.** Open one ticket, then type the code of another. Look at **Make a Quick Link…** and at Settings > General > Quick Links. One public ticket was tried on 2026-12-24 and worked, no site that needs a sign-in. Not taken over on import: keyword bookmarks of Firefox and site searches of Chrome, because the readers of the import do not see them
- [ ] **Search once with Brave Search.** On 2026-12-24 it asked an empty profile "Verifying you're not a bot", with one button. The address was right, and the other five showed their results at once. Press the button once and see whether it asks again. If it does so every time, other people will meet it too
- [ ] **Grok Build:** press Get and Sign In in Settings > AI, and try a real task, a message in the middle of it, and Sign Out. The real SDK was only tried against a pretend service, without a sign-in. Look at a plan that has only Auto too, and whether its picture tool gets only the description. Until then pictures from it are not offered
- [ ] **Muse:** install Muse Code, sign in (`muse`) and try a real task. It is built in from its documents and was only played with a pretend program. Its row in Settings then says whether the check of its tools passes. Look at how Muse Code says that nobody is signed in
- [ ] **Antigravity:** press Sign In in Settings > AI, paste the code from Google's page, and try a real task. Look whether a chat finds the login, because Selancar gives the program an empty folder of its own and relies on the login being in the Keychain. Its tools and the start of the sign-in were tried with the real program, a real login was not
- [ ] **Sign in to Codex from setup or Settings** with a real account, once with Selancar as the default browser and once with another. Only tried with pretend programs. Claude and Muse show their command for Terminal instead: Anthropic's terms do not let other products offer its login, and Meta's say that theirs is for Muse Code only
- [ ] A real task with Codex. The plan's limit is used up until 2027-01-05. It passed with a pretend model
- [ ] Decide whether our own small agent loop goes too. It is only used for Ollama and for models with at most 24,000 tokens, where OpenCode 2.6.7 fails. The way out for Ollama would be a copy of the model with more room, made on the person's Mac through `/api/create`. The reasons are in [ai-core.md](ai-core.md#added-models-and-keys-without-an-app)
- [ ] A real task with OpenCode. Its free models were at their limit or did not answer. It passed with a pretend model
- [ ] A real task with a local model. Ollama is installed but has no model, and none was to be downloaded. LM Studio is not installed. Both passed against a pretend server
- [ ] A real task with an API key of OpenAI or Anthropic
- [ ] Try the ready prompts in your real Gmail, Outlook, Google Calendar, GitHub, Notion and Slack. They were only tried on local test pages, because the real sites need your accounts. They end in a draft and never send

## Stage 3
What was built and tried is in [the findings](stage-3-findings.md), and the steps are in [releasing.md](releasing.md).

- [ ] Keep a second copy of the real key for updates in another safe place, such as a password manager. The key was made on 2026-12-24 and lies on the owner's Mac, outside the repository
- [ ] Approve the public download. The website is online since 2026-12-24 at https://selancar.akalstack.com, and its download button says that it is not out yet. The new one is online since 2026-12-28
- [ ] Take the website's pictures again on a Retina screen, with `scripts/site-pictures.sh`. They show the app of 2026-12-27, but this Mac's display is not Retina, so they are a little soft. They are online since 2026-12-28
- [ ] Finish the contributor agreement before code of others is taken in. Its draft needs akalstack's legal name and a contact. Issues and ideas do not wait for it
- [ ] Register "Selancar" as a trademark, if you want to. Nothing waits for it. What was found about the name stands [below](#settled)
- [ ] Two or three people who never saw Selancar, for the first day: install, import, browse, update
- [ ] Decide who watches Chromium's security releases, and a machine that can build them within 72 hours

## Stage 4T
- [ ] Look at the command window (Shift-Command-P) over a light and a dark page: whether the page behind it is dark enough, and whether the first list has what you need
- [ ] Send an address and a question from the command window, and an address from a new tab, and look at the way they take

## Stage 4Q
- [ ] **Send a message while each real AI works**, once with Return and once with a file. The tests do it with pretend ones. Muse Code never says when a message was read, so its line stays until the answer ends
- [ ] Look at the list of waiting messages above the input, and drag one. Hold Send while AI works, and see whether the choice opens where you expect it

## Stage 4O

- [ ] Type a Japanese or Chinese word, dictate, and listen with VoiceOver, in the address bar, a new tab and a chat. Only composing was tested, by a program

## Stage 4: smoothness, accessibility, battery
What was changed and measured is in [the findings](stage-4-findings.md).

- [ ] Look at the movements on an unlocked screen, best on one with 120 Hz. `make bench` plays all of them and prints the table. It takes several minutes. Leave the Mac alone meanwhile. The films of the tests find flashes and gaps, but not whether it feels right
- [ ] Say whether chats should have a text size of their own. macOS has no such setting for apps of other makers. Meanwhile pages can be zoomed, chats cannot
- [ ] `make idle` on a Mac that runs on its battery, and one start right after a restart of the Mac

## Stage 4B
What was built and tried is in [the findings](stage-4b-findings.md).

- [ ] Try one or two connectors you really use, with their sign-in. Only pretend ones were used so far
- [ ] A public page that describes Selancar to sign-in services (a "client ID metadata document"). It needs the website. Until then, a service that does not let new apps sign up by themselves asks for a client ID, which can be entered in Settings
- [ ] Two weeks of routines running, with the Mac asleep at night
- [ ] Say yes to notifications when Selancar asks, and see one arrive from a routine

## Stage 4C
What was built and tried is in [the findings](stage-4c-findings.md).

- [ ] Look at the icon in your own menu bar, in light, dark and tinted, while a routine works and while one waits for an answer
- [ ] Turn on **Open at login** in the installed app and log in once. No window and no Dock icon should appear
- [ ] Log out and shut down once with only the icon there. Nothing should hold it up
- [ ] Two weeks with **Keep routines running after I quit**, with the Mac asleep at night

## Stage 4D
What was built and tried is in [the findings](stage-4d-findings.md).

- [x] A key pair for the Gallery, made on 2026-12-29. The private half lies outside the repository beside the key for updates, and is another one. Its public half is in `SelancarGalleryKey`. **Keep a copy in a second safe place**
- [ ] Put the Gallery's list online together with 0.1.0, see [releasing.md](releasing.md#the-gallerys-list)
- [ ] Say yes to the public repository `akalstack/selancar-gallery`, right after 0.1.0. What it gets stands in the plan under **Honest and safe**
- [ ] Read the 24 skills once, as a person who did not write them
- [ ] Add one or two of the 10 connectors that you really use, and sign in
- [ ] Choose your own notes folder for a week, and look at what AI finds there

## Stage 4H
What was built, decided and measured is in [the findings](stage-4h-findings.md).

- [ ] Swipe on the sidebar with your own trackpad, slowly, quickly, and turning back halfway. So far a program moved the fingers

## Stage 4P
- [ ] **Look at the themes**, light and dark: the ready ones in View > Customize Theme and New Tab, with the slider at both ends, and the six whole ones in Gallery > Themes. Every text in them is measured. Say which ones to change or drop

## Stage 4AC
- [ ] **Look at the app icon in the Dock** with **Match the Theme** and the ready ones: Settings > Appearance > App icon. It changes only while Selancar runs. The icon in Finder stays
- [ ] **Make the first real picture with Codex, and one with Antigravity:** Customize > Make your own, for example "a rainy harbor at night". Both were tried only with made-up sign-ins, so no plan was used. Look whether the picture comes, and whether Antigravity finds its sign-in: it runs shut off from your folders, and only its own files and the Keychain are open to it
- [ ] **Wikimedia Commons** asks every program for its name and a contact. Selancar says its name and its website, nothing about the person. Say if you want an address there. Its search was too busy on 2026-12-24, so the reader follows their documentation and has not been seen with a real answer

## Stage 4X
Checked on the web on 2026-12-23, without legal advice.

- [ ] **Ask castLabs for the price and the steps of a check for Widevine** (3pl@castlabs.com). Google itself answers that browsers go through such partners. After the check, castLabs' service signs each build. The price is not public: people in forums name about 9,000 to 10,000 dollars, which nobody has confirmed. Helium asked Google in October 2025 and had it in December 2026, Zen is still waiting, so ask early. Nothing is sent, signed or paid without the owner. Sources: [castLabs on custom browsers](https://github.com/castlabs/electron-releases/wiki/EVS#3pl), [Helium's request](https://github.com/imputnet/helium/issues/116)
- [ ] **Try your own streaming services with protected playback**, such as Netflix. On 2026-12-23 Spotify and Apple TV played in Selancar, after Apple TV had shown an error once whose reason is open. The rest needs your subscription
- [ ] **Protected playback on Windows, with Stage 6.** Check on a real PC which protection WebView2 offers to other apps, and whether extensions, passkeys and real clicks work in it. Its official pages do not say this clearly
- [x] **Notifications of sites that are closed.** They need no key, unlike this list said until 2026-12-28: Chromium signs up at Google's push service without one. See [notifications](stage-4x-notifications.md)
- [ ] **Try your everyday sites once** and what needs a real thing plugged in. [everyday-sites.md](everyday-sites.md) has the list: Meet, Zoom, WhatsApp, YouTube, Spotify, Netflix, Google Docs, your bank and a shop, and below it passkeys on a phone or a key, USB and Bluetooth devices, a card with Touch ID and a proxy. Among them signing in with Google or Apple in a small window, a payment and a shared document: made-up ones pass, but every service does it a little differently. If something is wrongly stopped, say at which site
- [ ] **Media keys, full screen video and VoiceOver**, with the screen unlocked: play a song, press the keys of the keyboard and of your headphones, make a film full screen, and listen once to the player and the Solve window
- [ ] **The makers' test pages for CAPTCHAs.** Selancar was only tried with made-up copies. Open the demo pages of reCAPTCHA, hCaptcha and Turnstile in a task once, and see that **Solve** comes and AI goes on after you did it
- [ ] **The floating video in real life:** with another app in front, with Selancar hidden, on another desktop and beside an app that fills the screen. A made-up film and YouTube pass while Selancar is in view, the rest needs your screen. A protected video goes on playing in its tab and does not float
- [ ] A real call with your own camera, microphone and headphones, such as Google Meet, and sharing the screen once. macOS asks for permission first

- [ ] **Packages with your own accounts:** set up GitHub (a key), Jira and Confluence, Linear, Notion and Todoist once from their pages in the Gallery, and start one skill of each. The new skills for Jira, Confluence, Linear, Todoist and Outlook, and those of Engineering, Product, Office and Study, were written without a real account, so none of them was tried on a real site

## Tests
How they work is in [testing.md](testing.md).

- [ ] On macOS 27, SwiftUI can ask a text field for its own name without end while it comes in, and the app crashes. Seen once in about 40 test runs, inside Apple's code, so it could also happen to somebody with VoiceOver. The tests now look when nothing moves. It is worth a report to Apple, which needs the owner's account

## Stage 4AA
- [ ] One real task with a real AI and a real plan that compares a few pages, and a look at the icons below the live picture and at **Show all**

## Stage 4E
- [ ] **Turn on Press Skip on YouTube** (Gallery, Macros) and watch something with an ad. Selancar was only tried with made-up players
- [ ] Turn on **Refuse optional cookies** on two or three sites you visit. The words of their buttons differ, and one that is missing can be added under Edit
- [ ] Make a routine of one of your macros (Settings, Macros, ···, Make a Routine…), and look the next day whether it ran. The checks ran it only on made-up pages and with a clock that a test moves
- [ ] Record one macro of your own work, and let AI run it once with a real plan

## Stage 4F
- [ ] Use Selancar in Indonesian for a day (Settings, General, Language) and say which words sound wrong. The least sure ones stand at the end of [languages.md](languages.md)
- [ ] Look at it once: the checks measure that no word is cut in a large and in the smallest window, but not whether a line that wraps looks good
- [ ] The website in Indonesian, when you want it. [languages.md](languages.md) says what it needs

## Stage 4G
- [ ] **Connect your own Claude Code:** Settings, AI, Other AI apps in Selancar, Connect… beside Claude Code. It shows the command first. Then start `claude` again and ask it to read a page in Selancar: a card asks once, with Ask before acting chosen. The same works for Codex, OpenCode, Claude and Cursor. The real Claude Code did a small task this way with a pretend model. With a real model it uses your plan, so that is yours to try
- [ ] Let AI do something on two or three of your own sites and look at its **Replay**: is anything readable that should be covered? The checks used made-up pages
- [ ] For Ramu and other apps, choose Another AI app and paste the text into their MCP settings

## Stage 4J
- [ ] **Let AI sign in once on a site of your own** where you saved the login in Selancar: ask for something behind the sign-in, choose Sign In Once and confirm with Touch ID. The checks used made-up pages and no real Touch ID, because a script has no finger. If a site does not take it, note which one: some want presses that only a person makes
- [ ] Renew Apple's profile for Selancar before its certificate ends in December 2027, see [releasing](releasing.md)
- [ ] Codes and passkeys stay with you, as the plan says. Whether Selancar should fill in codes for AI as well is a later choice of yours

## Stage 4AE
- [ ] **Import once from the browser you really use** (Settings, or **Import from Another Browser** in the command bar). Look at the open tabs, at which sites are signed in, at the passwords of this Mac and of your Google account, and whether signing out in one browser ends it in the other. Then change a password in Chrome and press **Import Again**. Chrome, Safari, Firefox, Arc and Dia were only tried with made-up profiles, and a file from Google Password Manager with a made-up one

## Stage 4AG
- [ ] **Ask DuckDuckGo whether its suggestions may stand beside a Google search.** You wished for it. Its rules forbid to "display any portion of the services within another service" (https://duckduckgo.com/acceptable-use), so it is not built. Google itself could be asked the same for its own suggestions
- [ ] Read Ecosia's terms in a normal browser. Their page turned the look-up away

## Stage 4AH
- [ ] **Open the developer tools on a second screen with another scale** and press something in the page and in the tools: it should land where the pointer is. This Mac had only one screen for the checks
- [ ] Drag the edge between a page and its tools with a real trackpad. The handle should come after a short rest, and the page follows the edge

## Stage 4AJ
Services that let Selancar in only after you registered it or asked them. Until then their button is **Open**, and AI works on the website. Nothing was registered, asked or accepted for you. Read on 2026-12-25; where no price is named, none was found.

- [ ] **Decide about secrets first.** Asana, HubSpot, Canva and the web sign-in of GitHub give the app a secret, and a secret inside a Mac app can be read by everybody. Either a small service of yours keeps it, or these stay on their websites. GitHub also has a sign-in without one, with a code to type in
- [ ] **GitHub:** a form with name, homepage and return address. No review, no fee. Until then it takes a key the person makes
- [ ] **Asana:** a form with name, kind "MCP app", return address and who may use it. For every workspace a review with icon, pictures, descriptions, company details, a support page and a privacy policy. Free
- [ ] **HubSpot:** a free developer account, then name, description, return address and icon. No review is mentioned
- [ ] **Canva:** its Developer Portal, with Canva MCP turned on. It takes no product that competes with Canva
- [ ] **Google** (Gmail, Calendar, Drive, Chat): a project in Google Cloud, a homepage on a domain of yours, a privacy policy, a reason for each right and a video. Mail, files and messages can need a yearly security check by an outside company, which names the price itself. About six weeks. Up to 100 people can use it before that, with a warning
- [ ] **Zoom:** an app for everybody is reviewed: results of security tests, documents and a privacy policy. Three to four working days
- [ ] **Slack:** only through its marketplace: at least ten active workspaces, a website, privacy policy, support, a video and test accounts. Ten working days, then up to ten weeks. Ask Slack first whether an app that only reads for the person counts
- [ ] **Dropbox:** ask its support to be trusted, or register an app, which needs its approval after 50 people. It may say no without a reason
- [ ] **Figma:** a waiting list with a form. It wants apps that can also write back
- [ ] Connect one or two real services with an account of yours, such as Notion or Linear, sign out and in again
- [ ] Read the full terms of Sentry and Todoist before the public beta

## Stage 4AI
- [ ] **Make and use a real passkey** of this Mac with Touch ID on a site of yours that you can also enter in another way. The checks have no finger, so they use a made-up page that does not ask for one
- [ ] **Bring a file with passwords into your real Bitwarden.** The checks use made-up entries, without an account
- [ ] **Extensions with an account of yours (Stage 4AD):** sign in to the extensions of ChatGPT and Claude in Selancar and let each do a small task in a tab. How far they come without an account is in the findings of [Stage 4AD](stage-4ad-findings.md). Anthropic supports only Chrome, so Claude may refuse, and Selancar does not get around that
- [ ] **One more real password extension beside Bitwarden,** such as 1Password or Proton Pass. 1Password's app for the Mac only talks to browsers it knows or that you add in its Settings, Browser, Add Browser, and wants the browser signed ([source](https://support.1password.com/additional-browsers/)). So it needs the signed Selancar in Applications

## Stage 4I
- [ ] Press firmly on a link on a real trackpad: its page should open over the one you read, and letting go should not follow the link. A script cannot press a trackpad
- [ ] Make Selancar the default browser of this Mac and click a link in another app, such as a chat: it should open in a small window. The checks hand Selancar the same event of macOS without changing your default browser
- [ ] Translate a page from a language macOS has not loaded yet, such as Thai: macOS should ask in the window, load it and then translate. Loading a language is a change of your Mac, so it was not tried
- [ ] Try the translation on macOS 15 and on macOS 26 before 26.4, where macOS translates in another way. This Mac has only the newest

## Stage 4AM
- [ ] Pin your calendar, rest the pointer on it and choose **Show Events**: macOS asks for your calendars, and only you can answer. Then look whether the events, a repeating one and **Join** are right, also after you take the permission away in System Settings. All tests use made-up calendars
- [ ] With GitHub connected under Settings, Gallery: rest the pointer on a pinned github.com and compare the numbers with GitHub. This needs your sign-in

## Stage 5
- [ ] The phone app's license
- [ ] An iPhone and an Android phone for testing, and the store accounts
- [ ] The link service's own Cloudflare account and address

## Intel Macs
**Deferred by the owner on 2026-12-23.** Apple silicon first, all of it complete. The points about Intel in the stages above wait for this too. Everyday builds make only the Apple silicon version.

## Stage 6
**Deferred as a whole by the owner on 2026-12-23.** No Windows or Linux builds, interface or build machines until the owner says so. Shared code still stays free of Mac-only parts where that costs nothing extra.

- [ ] Windows and Linux computers for building and testing

## Settled
- [x] **Terms, licences and the name, without a lawyer and without letters to companies.** Decided by the owner on 2026-12-28, after reading the sources. The risks left are small and accepted:
  - **Claude Code** is in 0.1.0: the unmodified program, signed in outside of Selancar, with an API key as an equal choice. Its logo stays beside its name, as in other open apps, though Anthropic does not offer it for that. If Anthropic objects, one line and a new version take it out, see [ai-core.md](ai-core.md#what-the-providers-terms-say)
  - **Codex and Muse Code** the same way: the unmodified program and the person's own sign-in
  - **Grok Build** stays fetched from the maker's package after a click, never bundled, copied or changed
  - **H.264, AAC and HEVC:** only the Mac's own players. Via LA says that makers of products with an encoder or decoder need a licence ([AAC](https://via-la.com/licensing-programs/aac/), [H.264](https://via-la.com/licensing-programs/avc-h-264/)), and does not say how it sees an app that calls those of the system. `scripts/chromium/codecs.sh` proves that ours has none
  - **The name:** the register of Indonesia has 22 entries with the word, for food, matches, cigarettes, cooking oil and the like, and none seen for software (classes 9 and 42). TMview has one, for rice in Thailand, ended. That was a search for the same word, not for similar ones
- [x] **A key for Google's list of dangerous sites and files.** It works since 2026-12-28 and is limited to `safebrowsing.googleapis.com`, which is all that Chromium asks for this. **Its terms allow only what is not commercial.** 0.1.0 is free and sells nothing. Before there is a paid plan, change to Google's Web Risk or agree with Google
- [x] Measure again on a calm Mac. Done on 2026-12-23, see [the findings](stage-4-findings.md#smoothness)
- [x] A real signature for the app with Chromium. Done on 2026-12-23 with `scripts/with-signature.sh`, see [the findings](stage-4l-findings.md)
- [x] **Ask Apple to add Selancar to the browsers that may use Apple Passwords.** Sent on 2026-12-23 with the owner's yes: https://github.com/apple/password-manager-resources/issues/2003. It works only after Apple adds it and a later macOS update brings the change
- [x] Decide on the patent licenses for H.264 and AAC. Decided on 2026-12-24: only the Mac's own players, none of ours in the public version
- [x] Saving and filling passwords, and importing them. Done with [Stage 4L](stage-4l-findings.md)
- [x] Notifications of websites, while Selancar runs. Built with Stage 4S
- [x] Extensions. Done with [Stage 4L](stage-4l-findings.md)
- [x] An address and a host for the feed, the downloads and the website. Decided on 2026-12-24: Cloudflare, with `selancar.akalstack.com` for the website and `selancar-downloads.akalstack.com` for the feed and the files. The store for files is there and empty
- [x] Remove the pretend keychain when the app with Chromium is signed. Done on 2026-12-23. Only tests still use it
- [x] Where the Gallery's list will be on the internet: `https://selancar-downloads.akalstack.com/gallery/`, decided on 2026-12-24. `SelancarGalleryAddress` has it since 2026-12-29. Nothing is there yet, and the app then uses the list it brings along
- [x] The same watcher for errors of a page with Chromium. Built with Stage 4S
- [x] Built with Stage 4S. It waited for Chromium's bridge: muting a page, **Open Link in Work** in the menu of a link, and "Always open this site in" for a clicked link. All three work with WebKit. In the version with Chromium, typed addresses, tabs and links from other apps already follow the rule
- [x] **Where the list of sites for protected playback is fetched from.** From this repository, which is public since 2026-12-24
- [x] Do the folders of other browsers open after Allow Access? Yes, the owner tried it on macOS 27 on 2026-12-25 with `Tools/FolderAccess`
- [x] Chromium's own Memory Saver with Selancar's window. It works, see [Sleeping tabs](stage-0b-findings.md#sleeping-tabs). A race against Chrome says little, because both use the same engine
- [x] Reading and using frames from other sites, and real clicks. Both came with Chromium and are tried by `make test ONLY=engine/hands`
- [x] The full run of tests for Stages 4L, 4O and 4T, and of everything on main. It ran on GitHub's Macs from 2026-12-26 to 28, and runs on this Mac since
- [x] Typing, measured on 2026-12-26 and 27: no letter is late. The search of Settings and of passwords lagged now and then, and does not any more
- [x] `make test ONLY=updates` also passes when an agent starts it, seen on 2026-12-26
- [x] The small settings files of old test runs in `~/Library/Preferences`. All 834 are in the Trash since 2026-12-27
- [x] Two tests of routines that could fail on a very busy Mac have more time now
- [x] The licenses of the AI core's crates come with the app, in `AI-core-LICENSES.txt`. `make check` fails when one is missing
- [x] The live picture of a task in the version with Chromium: `make test ONLY=engine/picture` clicks on it in three places and types on the page
- [x] With Chromium and only the icon in the menu bar: about 185 MB stay, the app and all its processes, and a page without a window is read, typed into, clicked and pictured at full speed. See [the findings](stage-4c-findings.md#what-chromium-needs-for-the-same)
