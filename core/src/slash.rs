//! The chat composer's slash commands: "/catat 25rb bakso" sends Sora straight to Keuangan. One table for every
//! device; the app shows its own list of the same names (app/lib/features/chat/view/slash_commands.dart).

/// A feature command: its name (without "/"), the tool it forces on Sora's first step (None = a hint only), and the
/// hint the model reads with the message.
pub struct Command {
    pub name: &'static str,
    pub tool: Option<&'static str>,
    pub hint: &'static str,
}

pub const COMMANDS: &[Command] = &[
    Command { name: "catat", tool: Some("keuangan"), hint: "catat ke Keuangan (pemasukan/pengeluaran)" },
    Command { name: "todo", tool: Some("daftar"), hint: "tambahkan ke To-do (daftar) saja, jangan panggil kalender" },
    Command { name: "catatan", tool: Some("catatan"), hint: "simpan ke Catatan" },
    Command { name: "jadwal", tool: Some("kalender"), hint: "atur di Agenda (kalender) saja, jangan panggil daftar" },
    Command { name: "alarm", tool: Some("pasang_alarm"), hint: "pasang alarm di HP" },
    Command { name: "cari", tool: Some("cari_web"), hint: "cari di web" },
    Command { name: "tempat", tool: Some("cari_tempat"), hint: "cari tempat di sekitar" },
    Command { name: "ringkas", tool: None, hint: "ringkas halaman, lampiran, atau teks yang diberikan" },
    Command { name: "pesan", tool: Some("balas_pesan"), hint: "balas pesan lewat HP" },
    Command { name: "telepon", tool: Some("telepon"), hint: "telepon lewat HP" },
    Command { name: "putar", tool: Some("putar_musik"), hint: "putar musik di HP" },
    Command { name: "arah", tool: Some("navigasi"), hint: "buka navigasi" },
];

/// A message that starts with a known command: the command and the rest of the words.
pub fn parse(text: &str) -> Option<(&'static Command, &str)> {
    let rest = text.trim_start().strip_prefix('/')?;
    let (name, words) = rest.split_once(char::is_whitespace).unwrap_or((rest, ""));
    let c = COMMANDS.iter().find(|c| c.name.eq_ignore_ascii_case(name))?;
    Some((c, words.trim()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_leading_command_names_its_tool() {
        let (c, rest) = parse("/catat 25rb bakso").unwrap();
        assert_eq!((c.name, c.tool, rest), ("catat", Some("keuangan"), "25rb bakso"));
        assert_eq!(parse("  /TODO beli susu").unwrap().0.tool, Some("daftar"), "case and leading spaces don't matter");
        assert_eq!(parse("/cari").unwrap().1, "", "a command alone");
        assert!(parse("/ringkas artikel ini").unwrap().0.tool.is_none(), "a hint only");
        assert!(parse("/x halo").is_none(), "unknown");
        assert!(parse("dan/atau").is_none(), "not at the start");
        assert!(parse("/catatanku").is_none(), "a whole name only");
    }
}
