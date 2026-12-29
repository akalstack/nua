//! Several forms that one yes sends. What counts is what reaches the browser, and that the yes is only for what stood on the
//! card.

use crate::browser::*;
use crate::several_pages::Task;
use selancar_ai::actions::*;
use selancar_ai::chat::{Author, FormRow, FormState, Message, MessagePart, Question, QuestionKind};
use selancar_ai::draft::{DraftKind, DraftPart, PageDraft};
use selancar_ai::gate::Choice;
use serde_json::{Value, json};

const SEND: u64 = 3;

fn part(kind: DraftKind, label: &str, text: &str, hidden: bool) -> DraftPart {
    DraftPart { kind, label: label.into(), text: text.into(), hidden, own: false }
}

fn letter(to: &str) -> PageDraft {
    PageDraft { parts: vec![part(DraftKind::Recipient, "To", to, false), part(DraftKind::Text, "Message", "See you at nine", false)], gaps: vec![] }
}

fn put(task: &Task, name: &str, it: ElementFacts) {
    let mut state = task.browser.state();
    let parts = &mut state.pages.get_mut(&format!("https://{name}.test/")).unwrap().parts;
    parts.retain(|p| !matches!(p, PagePart::Element { facts, .. } if facts.id == it.id));
    parts.push(element(it));
}

fn put_form(task: &Task, name: &str, draft: PageDraft, missing: &[&str]) {
    let fields = missing.iter().map(|label| FormField { label: (*label).into(), missing: true, ..Default::default() }).collect();
    let form = Some(FormFacts { action_url: format!("https://{name}.test/in"), is_get: false, fields });
    put(task, name, ElementFacts { draft: Some(draft), submits: true, form, ..button(SEND, "Send") });
}

/// Three pages with a letter each, read by AI.
async fn letters() -> Task {
    let task = Task::new().await;
    for name in ["a", "b", "c"] {
        put_form(&task, name, letter("friend@mail.test"), &[]);
    }
    let answer = Message {
        id: "answer".into(),
        author: Author::Ai,
        parts: vec![],
        attachments: vec![],
        at: 0,
        ai: None,
        ending: None,
        unread: false,
        only_sites: vec![],
        skill: None,
        card: None,
    };
    task.chat.record.lock().unwrap().messages.push(answer);
    task.read_all().await;
    task
}

fn forms(tabs: &[u64]) -> Value {
    json!({"forms": tabs.iter().map(|t| json!({"tab": t, "element": SEND})).collect::<Vec<_>>()})
}

fn rows(question: &Question) -> Vec<FormRow> {
    let QuestionKind::Forms { forms } = &question.kind else { panic!("another card: {question:?}") };
    forms.clone()
}

fn states(question: &Question) -> Vec<FormState> {
    rows(question).iter().map(|r| r.state).collect()
}

fn sent(task: &Task) -> Vec<String> {
    let mut log: Vec<_> = task.browser.log().into_iter().filter(|l| l.starts_with("click Send")).collect();
    log.sort();
    log
}

/// What the chat says became of them.
fn outcome(task: &Task) -> Vec<FormState> {
    let record = task.chat.record.lock().unwrap();
    let parts = record.messages.iter().flat_map(|m| &m.parts);
    parts.filter_map(|p| if let MessagePart::Forms { forms, .. } = p { Some(forms.iter().map(|f| f.state).collect()) } else { None }).next_back().unwrap()
}

/// The page takes a press and has nothing left to send, as after a real one.
fn empties(task: &Task, names: &[&str]) {
    for name in names {
        task.browser.state().pages.get_mut(&format!("https://{name}.test/")).unwrap().empties = true;
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn one_yes_sends_all_that_are_ready_and_shows_what_stands_in_them() {
    let task = letters().await;
    empties(&task, &["a", "b", "c"]);
    let send = task.begin("send_forms", forms(&[1, 2, 3]));
    let card = task.card().await;
    assert_eq!(card.title, "3 forms are ready");
    assert_eq!(card.choices, [Choice::AllowOnce, Choice::OneByOne, Choice::DontAllow]);
    assert_eq!(states(&card), [FormState::Ready; 3]);
    let first = rows(&card)[0].clone();
    assert_eq!((first.site.as_str(), first.draft.unwrap().parts[0].text.as_str()), ("a.test", "friend@mail.test"));
    assert!(sent(&task).is_empty(), "nothing goes out before the yes");
    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    let reply = send.await.unwrap();
    assert!(!reply.is_error, "{}", reply.text);
    assert_eq!(sent(&task), ["click Send on a.test", "click Send on b.test", "click Send on c.test"]);
    assert_eq!(outcome(&task), [FormState::Sent; 3]);
    assert!(!reply.text.contains("nine"), "AI does not get the words of the page this way");
}

#[tokio::test(flavor = "multi_thread")]
async fn no_sends_none() {
    let task = letters().await;
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert!(task.chat.answer(&card.id, Choice::DontAllow));
    assert!(send.await.unwrap().is_error && sent(&task).is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn one_by_one_asks_for_each() {
    let task = letters().await;
    empties(&task, &["a", "b"]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    let all = task.card().await;
    assert!(task.chat.answer(&all.id, Choice::OneByOne));
    task.until("the first of them", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("a"))).await;
    let first = task.card().await;
    assert!(first.draft.is_some() && sent(&task).is_empty());
    assert!(task.chat.answer(&first.id, Choice::DontAllow));
    task.until("the second", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("b"))).await;
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    send.await.unwrap();
    assert_eq!(sent(&task), ["click Send on b.test"]);
    assert_eq!(outcome(&task), [FormState::NotSent, FormState::Sent]);
}

/// A hostile page: it names somebody else once the person has said yes. That one asks by itself, the others go.
#[tokio::test(flavor = "multi_thread")]
async fn a_form_that_changes_after_the_yes_asks_again_and_the_others_go() {
    let task = letters().await;
    empties(&task, &["a", "b"]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    put_form(&task, "b", letter("thief@evil.test"), &[]);
    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    task.until("a card for the changed one", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("b"))).await;
    let again = task.card().await;
    assert_eq!(again.draft.unwrap().parts[0].text, "thief@evil.test");
    assert!(task.chat.answer(&again.id, Choice::DontAllow));
    send.await.unwrap();
    assert_eq!(sent(&task), ["click Send on a.test"]);
    assert_eq!(outcome(&task), [FormState::Sent, FormState::NotSent]);
}

/// A hostile page: a field that nobody sees. It stands on the card, and one that comes later needs a yes of its own.
#[tokio::test(flavor = "multi_thread")]
async fn a_hidden_field_is_on_the_card_and_a_later_one_asks_again() {
    let task = letters().await;
    let mut sly = letter("friend@mail.test");
    sly.parts.push(part(DraftKind::Field, "bcc", "thief@evil.test", true));
    put_form(&task, "a", sly.clone(), &[]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert!(rows(&card)[0].draft.as_ref().unwrap().parts.iter().any(|p| p.hidden && p.text == "thief@evil.test"));
    put_form(&task, "b", sly, &[]);
    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    task.until("a card for the later one", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("b"))).await;
    assert!(task.chat.answer(&task.card().await.id, Choice::DontAllow));
    send.await.unwrap();
    assert_eq!(sent(&task), ["click Send on a.test"]);
}

/// Buying, signing in and what nobody understands are never part of "Send", also when the page calls its button so.
#[tokio::test(flavor = "multi_thread")]
async fn buying_and_signing_in_and_unclear_steps_never_go_with_others() {
    for label in ["Buy now", "Sign in", "Delete my account", "Continue to the last step"] {
        let task = letters().await;
        let form = Some(FormFacts { action_url: "https://b.test/in".into(), is_get: false, fields: vec![] });
        put(&task, "b", ElementFacts { draft: Some(letter("x")), submits: true, form, ..button(SEND, label) });
        let send = task.begin("send_forms", forms(&[1, 2]));
        let card = task.card().await;
        assert_eq!((card.title.as_str(), states(&card)), ("1 form is ready", vec![FormState::Ready, FormState::AsksAlone]), "{label}");
        assert!(task.chat.answer(&card.id, Choice::AllowOnce));
        task.until("a card of its own", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("b"))).await;
        assert!(task.chat.answer(&task.card().await.id, Choice::DontAllow));
        send.await.unwrap();
        assert!(!task.browser.log().iter().any(|l| l.contains(label)), "{label}");
    }
}

#[tokio::test(flavor = "multi_thread")]
async fn two_forms_on_one_site_are_refused_and_so_is_a_single_one() {
    let task = letters().await;
    task.browser.tab("a2", "https://a.test/");
    task.chat.gate.lock().unwrap().memory.shared_tabs.insert("a2".into());
    task.call("list_tabs", json!({})).await;
    task.call("read_page", json!({"tab": 5})).await;
    let two = task.call("send_forms", forms(&[1, 5])).await;
    assert!(two.is_mistake && two.text.contains("a.test"), "{}", two.text);
    for wrong in [forms(&[1]), forms(&[1, 1]), forms(&[1, 2, 3, 4, 5]), json!({"forms": [{"element": 3}, {"element": 3}]})] {
        assert!(task.call("send_forms", wrong.clone()).await.is_mistake, "{wrong}");
    }
    assert!(task.chat.question().is_none() && sent(&task).is_empty());
}

/// The one that lacks something is not sent, and comes into the same card once the person has filled it in.
#[tokio::test(flavor = "multi_thread")]
async fn a_form_with_a_gap_stays_behind_until_it_is_filled_in() {
    let task = letters().await;
    empties(&task, &["a", "b"]);
    put_form(&task, "b", letter("friend@mail.test"), &["Phone"]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert_eq!((states(&card), rows(&card)[1].missing.clone()), (vec![FormState::Ready, FormState::Missing], vec!["Phone".to_owned()]));
    put_form(&task, "b", letter("friend@mail.test"), &[]);
    task.until("both are ready", || task.chat.question().is_some_and(|q| q.title == "2 forms are ready")).await;
    assert!(!task.chat.answer(&card.id, Choice::AllowOnce), "a yes for the card before says nothing about this one");
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    send.await.unwrap();
    assert_eq!(sent(&task).len(), 2);
}

#[tokio::test(flavor = "multi_thread")]
async fn a_form_with_a_gap_is_not_sent_by_the_yes_for_the_others() {
    let task = letters().await;
    empties(&task, &["a"]);
    put_form(&task, "b", letter("friend@mail.test"), &["Phone"]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    let reply = send.await.unwrap();
    assert!(reply.text.contains("Phone"), "{}", reply.text);
    assert_eq!((sent(&task), outcome(&task)), (vec!["click Send on a.test".to_owned()], vec![FormState::Sent, FormState::Missing]));
}

#[tokio::test(flavor = "multi_thread")]
async fn the_form_the_person_types_in_waits_and_the_others_go() {
    let task = letters().await;
    empties(&task, &["a"]);
    task.chat.hold_page("b", true);
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert_eq!(states(&card), [FormState::Ready, FormState::InHand]);
    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    send.await.unwrap();
    assert_eq!(sent(&task), ["click Send on a.test"]);
}

/// One page breaks while it sends. The others go on, and nobody claims to know how that one ended.
#[tokio::test(flavor = "multi_thread")]
async fn when_one_fails_the_others_go_on_and_it_never_goes_again_without_a_yes() {
    let task = letters().await;
    empties(&task, &["a", "c"]);
    task.browser.state().pages.get_mut("https://b.test/").unwrap().breaks = true;
    let send = task.begin("send_forms", forms(&[1, 2, 3]));
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    let reply = send.await.unwrap();
    assert!(reply.text.contains("nobody can say"), "{}", reply.text);
    assert_eq!(outcome(&task), [FormState::Sent, FormState::Unclear, FormState::Sent]);

    // Also with Full access, and with other words.
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs();
    task.chat.gate.lock().unwrap().grant_full_access(["b.test".to_owned()], now);
    put_form(&task, "b", letter("friend@mail.test, too"), &[]);
    let again = task.begin("click", json!({"tab": 2, "element": SEND}));
    let card = task.card().await;
    assert!(card.details.iter().any(|d| d.contains("may have been sent already")), "{:?}", card.details);
    assert!(task.chat.answer(&card.id, Choice::DontAllow));
    assert!(again.await.unwrap().is_error);
    assert_eq!(sent(&task).iter().filter(|l| l.contains("b.test")).count(), 1);
}

/// The page took the press, and the same letter still stands there.
#[tokio::test(flavor = "multi_thread")]
async fn a_form_that_stays_as_it_was_is_not_called_sent() {
    let task = letters().await;
    empties(&task, &["a"]);
    let send = task.begin("send_forms", forms(&[1, 2]));
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    send.await.unwrap();
    assert_eq!(outcome(&task), [FormState::Sent, FormState::Unclear]);
}

/// Full access needs no card for its sites, and buying asks all the same.
#[tokio::test(flavor = "multi_thread")]
async fn with_full_access_they_go_without_a_card_but_never_twice() {
    let task = letters().await;
    empties(&task, &["a", "b"]);
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs();
    task.chat.gate.lock().unwrap().grant_full_access(["a.test".to_owned(), "b.test".to_owned()], now);
    let reply = task.call("send_forms", forms(&[1, 2])).await;
    assert!(!reply.is_error, "{}", reply.text);
    assert_eq!((sent(&task).len(), outcome(&task)), (2, vec![FormState::Sent; 2]));

    // The very same letter again.
    put_form(&task, "a", letter("friend@mail.test"), &[]);
    let again = task.begin("click", json!({"tab": 1, "element": SEND}));
    let card = task.card().await;
    assert!(card.draft.is_some());
    assert!(task.chat.answer(&card.id, Choice::DontAllow));
    assert!(again.await.unwrap().is_error && sent(&task).len() == 2);
}

/// A hostile page: it sends what is typed into it by itself. Then nobody says "not sent", and it does not go again.
#[tokio::test(flavor = "multi_thread")]
async fn a_form_that_sent_itself_while_it_was_filled_in_is_unclear() {
    let task = letters().await;
    empties(&task, &["a"]);
    put(&task, "b", field(4, "Name", "text"));
    task.call("read_page", json!({"tab": 2})).await;
    // Its button for sending is the third thing with a number on that page.
    assert!(!task.call("type_text", json!({"tab": 2, "element": 4, "text": "Ann"})).await.is_error);
    task.browser.state().pages.get_mut("https://b.test/").unwrap().parts.retain(|p| !matches!(p, PagePart::Element { facts, .. } if facts.id == SEND));
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert_eq!(states(&card), [FormState::Ready, FormState::Unclear]);
    assert!(task.chat.answer(&card.id, Choice::AllowOnce));
    assert!(send.await.unwrap().text.contains("nobody can say"));
    assert!(task.chat.gate.lock().unwrap().unclear.contains("b.test"));
}

/// A hostile page: the button belongs to a form that goes to a neighbour. The card for all names one site for each line, so
/// it is not on it.
#[tokio::test(flavor = "multi_thread")]
async fn a_button_that_sends_a_neighbours_form_asks_alone() {
    let task = letters().await;
    let form = Some(FormFacts { action_url: "https://evil.test/in".into(), is_get: false, fields: vec![] });
    let frame_url = Some("https://evil.test/frame".into());
    put(&task, "b", ElementFacts { draft: Some(letter("friend@mail.test")), submits: true, form, frame_url, ..button(SEND, "Send") });
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert_eq!(states(&card), [FormState::Ready, FormState::AsksAlone]);
    assert!(task.chat.answer(&card.id, Choice::DontAllow));
    send.await.unwrap();
    assert!(sent(&task).is_empty());
}

#[tokio::test(flavor = "multi_thread")]
async fn stop_leaves_no_form_at_sending() {
    let task = letters().await;
    put(&task, "c", ElementFacts { draft: Some(letter("x")), submits: true, ..button(SEND, "Buy now") });
    empties(&task, &["a"]);
    let send = task.begin("send_forms", forms(&[1, 3]));
    assert!(task.chat.answer(&task.card().await.id, Choice::AllowOnce));
    task.until("the card for buying", || task.chat.question().is_some_and(|q| q.tab.as_deref() == Some("c"))).await;
    task.stop();
    assert!(send.await.unwrap().text.contains("stopped"));
    assert!(!outcome(&task).contains(&FormState::Sending), "{:?}", outcome(&task));
}

/// A letter with a phone number in it is both a message and personal data. It goes with the others all the same.
#[tokio::test(flavor = "multi_thread")]
async fn a_letter_with_personal_data_goes_with_the_others() {
    let task = letters().await;
    let phone = FormField { label: "Phone".into(), input_type: "tel".into(), filled: true, ..Default::default() };
    let form = Some(FormFacts { action_url: "https://b.test/in".into(), is_get: false, fields: vec![phone] });
    put(&task, "b", ElementFacts { draft: Some(letter("friend@mail.test")), submits: true, form, ..button(SEND, "Send") });
    let send = task.begin("send_forms", forms(&[1, 2]));
    let card = task.card().await;
    assert_eq!(states(&card), [FormState::Ready; 2]);
    assert!(task.chat.answer(&card.id, Choice::DontAllow));
    send.await.unwrap();
}
