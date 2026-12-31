//! Nua was called Selancar until 0.1.2. These names are saved on people's computers or known to others, so they stay.
//! Everything else is called Nua, and `scripts/old_name.py` fails when the old name stands anywhere it does not know.
//! `docs/name.md` says for each what would be lost.

/// What our tools, our agent and we ourselves are called inside another AI app. Its saved chats and what the person
/// allowed there name them.
pub const FOR_AIS: &str = "selancar";
/// The service of a model the person added, inside OpenCode. See `FOR_AIS`.
pub const PROVIDER: &str = "selancar-model";
/// Homes for one start of an AI app. Those that a sudden end left behind are removed by this name, also older ones.
pub const HOME: &str = "selancar-opencode-";
/// The first word at the door for other AI apps. A helper from before an update may still knock there.
pub const DOOR: &str = "selancar";
/// Where the door lies when our own folder is too deep for one. The passes that apps were given before name this place.
pub const DOOR_FOLDER: &str = "selancar-";
/// The name of the parts for cards, which AI programs know. It is never loaded.
pub const CATALOG: &str = "https://selancar.akalstack.com/a2ui/v1/catalog.json";
/// What a card may not claim to speak for, as somebody may still know us by it.
pub const SPOKEN: &str = "selancar";
