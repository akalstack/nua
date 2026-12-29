//! Whether a key allows what our skills use. GitHub tells nobody what a token may do, so a few questions that only read are
//! asked right after the person gave it. They go to the server the token is for, and to no other place.

use crate::say::say;
use serde_json::{Value, json};

use super::client::Said;
use super::{Connector, ConnectorTool, Hub, glance};

/// What GitHub answers when a token does not reach that far.
const REFUSED: &str = "not accessible by personal access token";

impl Hub {
    /// In plain words, for the person. None when nothing is missing, or when nobody can tell.
    pub(crate) async fn lacks(&self, connector: &Connector, tools: &[ConnectorTool]) -> Option<String> {
        if !connector.uses_key() || !glance::is_github(connector) {
            return None;
        }
        // Everybody may read what is public, so only something private shows what the token allows.
        let found = self.probe(connector, tools, "search_repositories", json!({"query": "is:private", "perPage": 1})).await?;
        if found.is_error {
            return None;
        }
        let Some((owner, repo)) = first(&found.text) else {
            return Some(say!("The token reaches none of your private repositories. If AI should see them, choose them on GitHub."));
        };
        let mut answers = vec![];
        for (tool, arguments) in [
            ("get_file_contents", json!({"owner": owner, "repo": repo, "path": "/"})),
            ("list_issues", json!({"owner": owner, "repo": repo, "perPage": 1})),
            ("list_pull_requests", json!({"owner": owner, "repo": repo, "perPage": 1})),
        ] {
            answers.push((tool, self.probe(connector, tools, tool, arguments).await));
        }
        refused(&answers)
    }

    /// Only with a tool that says it reads.
    async fn probe(&self, connector: &Connector, tools: &[ConnectorTool], name: &str, arguments: Value) -> Option<Said> {
        let tool = tools.iter().find(|tool| tool.name == name && tool.says_reading)?;
        self.call(connector, tool, &arguments).await.ok()
    }
}

/// A server that does not answer is no reason to blame the token.
fn refused(answers: &[(&str, Option<Said>)]) -> Option<String> {
    let lacks: Vec<String> = answers
        .iter()
        .filter(|(_, said)| said.as_ref().is_some_and(|said| said.is_error && said.text.contains(REFUSED)))
        .map(|(tool, _)| match *tool {
            "get_file_contents" => say!("The token does not let AI read code."),
            "list_issues" => say!("The token does not let AI read issues."),
            _ => say!("The token does not let AI read pull requests."),
        })
        .collect();
    (!lacks.is_empty()).then(|| lacks.join(" "))
}

fn first(text: &str) -> Option<(String, String)> {
    let answer: Value = serde_json::from_str(text).ok()?;
    let (owner, repo) = answer["items"][0]["full_name"].as_str()?.split_once('/')?;
    Some((owner.to_owned(), repo.to_owned()))
}

/// The answer of a tool that was refused, with what the person can do about it. The AI reads it.
pub(super) fn explained(mut said: Said, connector: &Connector) -> Said {
    if said.is_error && connector.uses_key() && said.text.contains(REFUSED) {
        said.text += "\n\nThe token the person entered does not allow this. Tell them so, and that they can make one that does on the page of ";
        said.text += &connector.name;
        said.text += " in the Gallery.";
    }
    said
}

#[cfg(test)]
mod tests {
    use super::*;

    fn said(text: &str, is_error: bool) -> Option<Said> {
        Some(Said { text: text.into(), is_error, ..Default::default() })
    }

    #[test]
    fn a_token_says_what_it_lacks() {
        let no = || said("403 Resource not accessible by personal access token []", true);
        assert_eq!(refused(&[("get_file_contents", said("[]", false)), ("list_issues", None), ("list_pull_requests", said("500", true))]), None);
        let some = refused(&[("get_file_contents", said("[]", false)), ("list_issues", no()), ("list_pull_requests", no())]).unwrap();
        assert!(some.contains("issues") && some.contains("pull requests") && !some.contains("code"), "{some}");
    }

    #[test]
    fn the_first_private_repository_is_asked_about() {
        let found = r#"{"total_count": 1, "items": [{"full_name": "fern/garden"}]}"#;
        assert_eq!(first(found), Some(("fern".into(), "garden".into())));
        assert_eq!(first(r#"{"total_count": 0, "items": []}"#), None);
    }
}
