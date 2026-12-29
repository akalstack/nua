//! Several forms of one task, sent with one yes. The card shows what stands in each of them, read from the pages, and the
//! yes is for exactly that: right before a form goes out it is read once more, and one that changed asks by itself.

use super::*;
use crate::chat::{FormRow, FormState, SentForm};
use crate::gate::Important;
use crate::lanes::MOST_PAGES;
use tokio::task::JoinSet;

/// How often a form that is not ready is looked at while the card is open. The person may finish it on its page.
const LOOKS_AGAIN: Duration = Duration::from_millis(1500);

/// How a step ended, for what must not happen twice.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(super) enum End {
    #[default]
    NotDone,
    Done,
    /// It began, and nobody can say how it ended.
    Unclear,
}

/// One form as it is on its page now.
#[derive(Clone)]
struct Form {
    action: BrowserAction,
    row: FormRow,
    needs: Vec<Need>,
    facts: Facts,
    /// No question is needed, because of Full access.
    is_free: bool,
    /// For the AI, when it cannot go.
    why: String,
}

/// Whatever ends the work in between, no line stays at "Sending".
struct Sending<'a> {
    chat: &'a Arc<ChatState>,
    id: String,
}

impl Sending<'_> {
    fn set(&self, tab: &str, state: FormState) {
        self.change(|form| {
            if form.tab == tab {
                form.state = state;
            }
        });
    }

    fn change(&self, body: impl Fn(&mut SentForm)) {
        let mut record = lock(&self.chat.record);
        let found = record.messages.iter_mut().rev().find_map(|m| {
            let part = m.parts.iter_mut().rev().find_map(|p| match p {
                MessagePart::Forms { id, forms } if *id == self.id => Some(forms),
                _ => None,
            })?;
            Some((m.id.clone(), part))
        });
        let Some((message, forms)) = found else { return };
        let before = forms.clone();
        forms.iter_mut().for_each(body);
        if *forms != before {
            self.chat.emit(ChatEvent::FormsChanged { message, id: self.id.clone(), forms: forms.clone() });
        }
    }
}

impl Drop for Sending<'_> {
    fn drop(&mut self) {
        self.change(|form| {
            if form.state == FormState::Sending {
                form.state = FormState::Unclear;
            }
        });
        self.chat.save();
    }
}

impl ChatState {
    pub(super) async fn send_forms(self: &Arc<Self>, places: Vec<(String, u64)>) -> Reply {
        let mut forms: Vec<Form> = Vec::with_capacity(places.len());
        for (tab, element) in places {
            forms.push(self.look_at_form(tab, element).await);
        }
        // They could share a cart or a sign-in.
        for (i, form) in forms.iter().enumerate() {
            if !form.row.site.is_empty() && forms[..i].iter().any(|f| f.row.site == form.row.site) {
                return Reply::mistake(format!(
                    "Two of these forms are on {}. On one site send one form at a time: leave the second out, and fill it in when the first is sent.",
                    form.row.site
                ));
            }
        }
        if let Some(form) = forms.iter().find(|f| f.row.state == FormState::NotSent) {
            return Reply::error(form.why.clone());
        }

        let is_ready = |f: &Form| f.row.state == FormState::Ready;
        let mut one_by_one = false;
        if forms.iter().any(|f| is_ready(f) && !f.is_free) {
            match self.ask_for_forms(&mut forms).await {
                Reaction::Choice(Choice::AllowOnce) => {}
                Reaction::Choice(Choice::OneByOne) => one_by_one = true,
                _ => {
                    let title = forms_title(&forms.iter().map(|f| f.row.clone()).collect::<Vec<_>>());
                    self.add_part(MessagePart::Answered { title, choice: ChoiceMade::NotAllowed });
                    return Reply::error(SAID_NO);
                }
            }
        }
        let going = |f: &Form| matches!(f.row.state, FormState::Ready | FormState::AsksAlone);
        if !forms.iter().any(going) {
            return self.tell_of_forms(&forms);
        }

        let sending = Sending { chat: self, id: random_id(12) };
        let lines = forms.iter().map(|f| SentForm {
            tab: f.row.tab.clone(),
            site: f.row.site.clone(),
            title: f.row.title.clone(),
            state: if going(f) { FormState::Sending } else { f.row.state },
        });
        self.add_part(MessagePart::Forms { id: sending.id.clone(), forms: lines.collect() });

        // Different sites run beside each other. When one fails, the others go on.
        let mut together = JoinSet::new();
        for (i, form) in forms.iter().enumerate().filter(|(_, f)| is_ready(f) && !one_by_one) {
            let (chat, form) = (self.clone(), form.clone());
            together.spawn(async move { (i, chat.send_form(form, true).await) });
        }
        while let Some(done) = together.join_next().await {
            let Ok((i, (state, why))) = done else { continue };
            sending.set(&forms[i].row.tab, state);
            (forms[i].row.state, forms[i].why) = (state, why);
        }
        for form in &mut forms {
            if !going(form) {
                continue;
            }
            let (state, why) = self.send_form(form.clone(), false).await;
            sending.set(&form.row.tab, state);
            (form.row.state, form.why) = (state, why);
        }
        drop(sending);
        // It worked on several pages, so the next step has to name its own.
        lock(&self.numbers).is_unclear = true;
        self.tell_of_forms(&forms)
    }

    /// What its button would send now, and whether that can stand on a card with others.
    async fn look_at_form(self: &Arc<Self>, tab: String, element: u64) -> Form {
        let action = BrowserAction::Click { tab: tab.clone(), element };
        let row = FormRow { tab: tab.clone(), site: String::new(), title: String::new(), state: FormState::Failed, draft: None, missing: vec![] };
        let mut form = Form { action, row, needs: vec![], facts: Facts::default(), is_free: false, why: String::new() };
        let was_filled = lock(&self.filled).contains(&tab);
        // A page can send what was typed into it whenever it likes. Then nobody knows what became of it.
        let gone = |form: &mut Form, why: String| {
            form.row.state = if was_filled { FormState::Unclear } else { FormState::Failed };
            form.why = if was_filled { format!("{why} The page may have sent it by itself.") } else { why };
        };
        match self.browser_call(self.shared.browser.facts(self.id.clone(), form.action.clone())).await {
            Ok(facts) => form.facts = facts,
            Err(e) => {
                let page = self.browser_call(self.shared.browser.facts(self.id.clone(), BrowserAction::ReadPage { tab: tab.clone() })).await;
                if let Some(tab) = page.ok().and_then(|f| f.tab) {
                    form.row.site = site::site_of_text(&tab.url).unwrap_or_default();
                    form.row.title = tools::clip(&tools::visible(&tab.title), 120);
                }
                gone(&mut form, e.to_string());
                if was_filled && !form.row.site.is_empty() {
                    lock(&self.gate).unclear.insert(form.row.site.clone());
                }
                return form;
            }
        }
        if let Some(tab) = &form.facts.tab {
            form.row.site = site::site_of_text(&tab.url).unwrap_or_default();
            form.row.title = tools::clip(&tools::visible(&tab.title), 120);
        }
        if form.facts.elements.is_empty() {
            gone(&mut form, "Its button is gone.".into());
            if was_filled {
                lock(&self.gate).unclear.insert(form.row.site.clone());
            }
            return form;
        }
        let check = self.needs(&form.action, &form.facts);
        draft::keep(&form.action, &mut form.facts, &check.needs);
        form.needs = check.needs.clone();
        let rules = self.rules();
        let (verdict, is_routine) = {
            let gate = lock(&self.gate);
            (gate.check(&check, &rules, &[], now()), gate.is_routine())
        };
        if let Verdict::Deny(why) = verdict {
            (form.row.state, form.why) = (FormState::NotSent, why);
            return form;
        }
        form.is_free = verdict == Verdict::Allow;
        form.row.draft = draft::card(&form.action, &form.facts, &form.needs);
        let fields = form.facts.elements[0].form.iter().flat_map(|f| &f.fields).filter(|f| f.missing);
        form.row.missing = fields.map(|f| tools::clip(&tools::visible(&f.label), 60)).collect();
        form.row.state = match () {
            _ if self.lanes.is_held(&tab) => FormState::InHand,
            _ if !form.row.missing.is_empty() => FormState::Missing,
            _ if is_routine || !can_stand_together(&form) => FormState::AsksAlone,
            _ => FormState::Ready,
        };
        form
    }

    /// Shows the card until somebody answers. A form that was not ready comes in when it is, and what was ready stays as it
    /// is shown: nothing changes under the pointer but by the person's own hand.
    async fn ask_for_forms(self: &Arc<Self>, forms: &mut [Form]) -> Reaction {
        let asked = |f: &Form| f.row.state != FormState::Ready || !f.is_free;
        let rows = |forms: &[Form]| -> Vec<FormRow> { forms.iter().filter(|f| asked(f)).map(|f| f.row.clone()).collect() };
        let choices = vec![Choice::AllowOnce, Choice::OneByOne, Choice::DontAllow];
        let shown = rows(forms);
        let card = Card { title: forms_title(&shown), kind: QuestionKind::Forms { forms: shown }, ..Default::default() };
        let needs: Vec<Need> = forms.iter().filter(|f| asked(f)).flat_map(|f| f.needs.clone()).collect();
        let mut answer = Box::pin(self.open_card(card, &needs, choices));
        loop {
            tokio::select! {
                biased;
                reaction = &mut answer => return reaction,
                () = tokio::time::sleep(LOOKS_AGAIN) => {}
            }
            let mut next = forms.to_vec();
            for form in next.iter_mut().filter(|f| matches!(f.row.state, FormState::Missing | FormState::InHand)) {
                let BrowserAction::Click { tab, element } = form.action.clone() else { continue };
                let now = self.look_at_form(tab, element).await;
                if !matches!(now.row.state, FormState::Failed | FormState::NotSent) {
                    *form = now;
                }
            }
            let shown = rows(&next);
            // Only what somebody could see counts. When the answer came first, it was for the card before.
            if shown != rows(forms) && self.change_forms(shown) {
                forms.clone_from_slice(&next);
            }
        }
    }

    /// The open card shows these from now on, under a new name, so an answer to the old one does not count for them.
    fn change_forms(&self, forms: Vec<FormRow>) -> bool {
        let mut question = lock(&self.question);
        let Some(open) = question.as_mut().filter(|q| matches!(q.question.kind, QuestionKind::Forms { .. })) else { return false };
        open.question.id = random_id(12);
        open.question.title = forms_title(&forms);
        open.question.kind = QuestionKind::Forms { forms };
        *lock(&self.changed_question) = Some(open.question.id.clone());
        self.emit(ChatEvent::Question { question: open.question.clone() });
        true
    }

    /// - `was_seen`: The person allowed it as it was, or does not want to be asked. Otherwise it has a card of its own.
    async fn send_form(self: &Arc<Self>, form: Form, was_seen: bool) -> (FormState, String) {
        if self.lanes.is_held(&form.row.tab) {
            return (FormState::NotSent, "The person is using this page.".into());
        }
        let before = form.facts.clone();
        let seed = was_seen.then(|| (if form.is_free { vec![] } else { form.needs.clone() }, form.facts.clone()));
        let mut end = End::default();
        let reply = self.carry_out(form.action.clone(), Part::FIRST, false, seed, &mut end).await;
        if end == End::Done && self.is_still_there(&form.action, &before).await {
            end = End::Unclear;
        }
        match end {
            End::NotDone => (FormState::NotSent, reply.text),
            End::Done => (FormState::Sent, String::new()),
            End::Unclear => {
                lock(&self.gate).unclear.insert(form.row.site);
                (FormState::Unclear, String::new())
            }
        }
    }

    /// The same button with the same words: the page did not take it, or it does not say so.
    async fn is_still_there(&self, action: &BrowserAction, before: &Facts) -> bool {
        let Ok(mut now) = self.browser_call(self.shared.browser.facts(self.id.clone(), action.clone())).await else { return false };
        let of = |f: &Facts| f.elements.first().and_then(|e| e.draft.clone()).filter(|d| !d.parts.is_empty());
        now.elements.truncate(1);
        of(before).is_some() && of(before) == of(&now)
    }

    /// The site a step sends something to, and what tells it from other messages. Nil when it sends nothing.
    pub(super) fn sent_mark(&self, action: &BrowserAction, facts: &Facts, needs: &[Need]) -> Option<(String, Option<u64>)> {
        let Some(Need::Important(Important::Send | Important::Post | Important::SubmitPersonalData, site)) = gate::main_need(needs) else { return None };
        let sends = matches!(action, BrowserAction::Click { .. } | BrowserAction::TypeText { submit: true, .. });
        sends.then(|| (site.clone(), draft::mark(site, action, facts)))
    }

    /// Remembers what went out, or may have, so that it never goes a second time without a yes.
    pub(super) fn note_sending(&self, action: &BrowserAction, sends: Option<(String, Option<u64>)>, end: End) {
        if end == End::NotDone {
            return;
        }
        match action {
            BrowserAction::TypeText { tab, submit: false, .. } | BrowserAction::FillIn { tab, .. } | BrowserAction::Choose { tab, .. } => {
                lock(&self.filled).insert(tab.clone());
            }
            BrowserAction::OpenAddress { tab: Some(tab), .. } | BrowserAction::GoBack { tab } => drop(lock(&self.filled).remove(tab)),
            BrowserAction::Click { tab, .. } | BrowserAction::TypeText { tab, .. } if sends.is_some() => drop(lock(&self.filled).remove(tab)),
            _ => {}
        }
        let Some((site, mark)) = sends else { return };
        let mut gate = lock(&self.gate);
        gate.sent.extend(mark);
        if end == End::Unclear {
            gate.unclear.insert(site);
        } else {
            gate.unclear.remove(&site);
        }
    }

    fn tell_of_forms(&self, forms: &[Form]) -> Reply {
        let mut text = String::from("How it went:\n");
        for form in forms {
            let number = lock(&self.numbers).tabs.iter().position(|t| *t == form.row.tab).map_or(0, |i| i + 1);
            let words = match &form.row.state {
                FormState::Sent => "sent. Read the page if you need its answer.".into(),
                FormState::Unclear => {
                    "nobody can say whether it was sent. Read the page and tell the person what it shows. Never send it again unless they say so.".into()
                }
                FormState::Missing => format!(
                    "not sent, because something is missing: {}. Ask the person for what you do not know, fill it in, and then click its button.",
                    untrusted_list(&form.row.missing)
                ),
                FormState::InHand => "not sent. The person is using this page.".into(),
                _ => format!("not sent. {}", form.why),
            };
            text += &format!("Tab {number}, {}: {words}\n", form.row.site);
        }
        let none = forms.iter().all(|f| !matches!(f.row.state, FormState::Sent | FormState::Unclear));
        Reply { text, is_error: none, ..Default::default() }
    }
}

/// For the AI, in what is told of an older message.
pub fn form_words(state: FormState) -> &'static str {
    match state {
        FormState::Sent => "sent",
        FormState::Unclear | FormState::Sending => "nobody can say whether it was sent",
        _ => "not sent",
    }
}

/// Labels are words of the page.
fn untrusted_list(labels: &[String]) -> String {
    tools::untrusted("the page", &labels.join(", "))
}

fn forms_title(forms: &[FormRow]) -> String {
    let ready = forms.iter().filter(|f| f.state == FormState::Ready).count();
    count!(ready, "1 form is ready", "{n} forms are ready")
}

/// Only sending and posting, on the site that the line names. Buying, signing in, giving access, deleting an account and
/// a last step that nobody understood never go with others.
fn can_stand_together(form: &Form) -> bool {
    let site = &form.row.site;
    let Some(act) = draft::act_of(&form.action, &form.facts, &form.needs) else { return false };
    let goes = |kind| matches!(kind, Important::Send | Important::Post | Important::SubmitPersonalData);
    form.row.draft.is_some()
        && goes(act)
        && form.needs.iter().all(|need| match need {
            Need::Important(kind, s) => goes(*kind) && s == site,
            Need::Act(s) | Need::Leave(s) | Need::Open(s) | Need::SignedIn(s) => s == site,
            _ => false,
        })
}

const _: () = assert!(MOST_PAGES == 4, "the card has room for four lines");
