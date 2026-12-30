# COBRA Command

**A private, local command centre for the Linux desktop.** One window (Meta+Space) that replaces a dozen apps: launcher,
dashboard, local AI agent with voice, work cockpit, planner, client and payment tracker, system care and an encrypted
document locker. Everything runs on your own machine. The AI uses local models through [Ollama](https://ollama.com),
and cloud models only when you choose them.

Built with Python + PySide6 (Qt 6 / QML) for KDE Plasma 6 on Wayland.

![Assistant](docs/screenshots/assistant.png)

| Teams of agents | Settings |
|---|---|
| ![Teams](docs/screenshots/teams.png) | ![Settings](docs/screenshots/settings.png) |

---

## What it does

**Launcher & search**
- One search box for apps, windows, files, projects, clients, jobs, payments, notes, snippets, clipboard and settings.
- Typed commands: `t call Ali friday` (task), `r 5pm call mom` (reminder), `n …` (note), `focus 50`, `vol 40`,
  `timer 10m tea`, `ws name` (open a workspace) and many more.
- Plain-English desktop actions are mapped instantly by rules, with no model needed.

**AI assistant (local-first, agentic)**
- Chats with a local model (any Ollama model) and can act on the computer: run commands, read, write and edit files
  (with automatic backups), search the web, use COBRA's own features, and change and restart its own code.
- **Head model:** pick which model plans and runs tasks: any local model, or Claude Haiku / Sonnet / Opus through
  the `claude` CLI (opt-in, cloud).
- **Strict step loop:** for every task the head writes a plan and then picks one action at a time as enforced JSON.
  Code checks the arguments before anything runs (no invented paths or buttons), repeats are blocked, and risky
  actions ask first.
- **Browser tool:** its own Chromium (via [agent-browser](https://www.npmjs.com/package/agent-browser)) to open
  sites, read pages, click and fill forms. It never touches your own browser profile.
- **Desktop tool:** reads app windows through the accessibility tree (AT-SPI), presses buttons and types into fields.
- **Teams:** build teams of agents in the UI. Each member has its own name, job, model and tools (for example
  Planner, Architect, Coder, Tester and Assurance), and a head hands out the jobs, reads the reports and sends work
  back until it passes. They share a workspace folder.
- Memory, custom instructions, skills (saved step lists), learned files (local retrieval), image input.
- Voice: dictation (faster-whisper) and spoken replies (Kokoro), fully offline.

**Work**
- Clients: client pages with jobs, steps, due dates, files per job, logins (encrypted), password health, call notes
  and weekly client reports.
- Payments: money in and out, recurring payments, a months view, CSV export, and PDF invoices and hand-over notes.
- Projects (git repos found automatically), workspaces (open a set of apps/sites), time tracking and site checks.
- Places: when you join a known Wi-Fi network (for example the office), apps and browser profiles open on the right
  virtual desktops and screens.

**Planner**
- Tasks, reminders, notes, journal, habits, snippets, focus sessions and a "wrap up today" summary built from your
  data.

**System**
- Overview, storage, cleanup, startup apps, updates (pacman/AUR/flatpak), downloads and backups.
- Apps page: open windows, keep a window on top.
- Convert: a local file converter (images, documents, audio, video, data, ebooks).
- Clipboard history and screenshots, including screenshot-to-client-job.

**Me**
- Encrypted locker for personal documents (CV, portfolio, certificates…), keeping only the latest version of each.

**Phone & link (optional)**
- KDE Connect: battery, ring phone, send files, links and SMS.
- `cobra-link`: a small local MCP server that lets Claude (as a custom connector) read and change tasks, reminders,
  notes, payments and client jobs. It's off by default and reached through an ngrok tunnel with a random secret in
  the URL.

## Privacy

- Data lives in your home folder (`~/.local/share/cobra-ai`, `~/.local/share/hud-pim`, `~/.config/hud-command`, …).
- Chats, the AI's memory, clients, payments and the document locker are **encrypted at rest** (`vault.py`), and the
  assistant's settings drawer can be PIN-locked.
- Nothing is sent anywhere unless you choose a cloud model or turn on `cobra-link`.
- COBRA idles at ~0% CPU while hidden: no background polling. Heavy jobs run only when you ask.

## Requirements

- Linux with **KDE Plasma 6 on Wayland** (tested on Arch Linux, Plasma 6.8).
- Python 3.11+ and **PySide6 6.8+**.
- [Ollama](https://ollama.com) for local AI, with at least one model, e.g. `ollama pull qwen3.5:2b`.

Python packages:

```bash
pip install -r requirements.txt          # or your distro's packages (python-pyside6, python-aiohttp, …)
```

Optional extras:

| Feature | Needs |
|---|---|
| Claude as head model | the `claude` CLI, signed in |
| Browser tool | `npm i -g agent-browser && agent-browser install` |
| Desktop tool | `at-spi2-core` and `python-gobject` (usually already installed with Plasma) |
| Dictation / spoken replies | `faster-whisper`, `kokoro-onnx`, `onnxruntime`, PipeWire (`pw-record`) |
| Phone | KDE Connect |
| cobra-link | `ngrok` (signed in) |

## Install

```bash
git clone https://github.com/mzrox/cobra-command.git
cd cobra-command
./install.sh                 # links the app to ~/.local/share/hud-command and adds `cobra` to ~/.local/bin
```

Then bind **Meta+Space** to `cobra` in *System Settings → Keyboard → Shortcuts → Add New → Command*, and add
`cobra --hidden` to autostart so the first open is instant. Running `cobra` again toggles the window.

`./install.sh --with-link` also installs the `cobra-link` systemd user services (they stay off until you run
`cobra-link on`).

## Usage

| Keys | Does |
|---|---|
| Meta+Space | open / hide COBRA |
| Ctrl+K | search or run anything |
| Ctrl+1 … Ctrl+0 | Home, Planner, Clipboard, System, Assistant, Work, Settings, Me, Clients, Apps |
| Ctrl+E / Ctrl+M | Convert / Payments |
| Ctrl+B | assistant brain (PIN) |
| Ctrl+Q | quit |

Talk to the assistant like a person: "what's eating my disk space?", "tidy Downloads by file type", "open example.com
and fill the contact form". To use a team, click the people icon in the chat box, pick a team (or **Manage teams…**),
and give it a goal.

## Project layout

```
app.py              entry point: window, socket (second launch toggles), offscreen render for tests
extras.py           launcher backend, config, local planner, AI glue      search.py   unified search
brain.py            assistant: chats, memory, skills, head loop, teams   agent.py    the assistant's tools
head.py             head model: strict-JSON decisions (Ollama or claude CLI)
teams.py            team storage, templates, head/member rules           desktop_ax.py  AT-SPI desktop tool
localai.py          Ollama client + instant rule planner                 voice*.py   dictation and speech
clients.py payments.py calls.py pdfdoc.py        work: clients, jobs, payments, invoices, call notes
pim.py journal.py focus.py timetrack.py briefing.py   planner, journal, focus, time, home briefing
projects.py workspaces.py sites.py places.py     projects, workspaces, site checks, Wi-Fi places
syscare.py backup.py system.py openapps.py convert.py shots.py phone.py   system and tools
vault.py docs.py mystuff.py                       encryption, document locker, "ask my stuff" search
link.py             cobra-link MCP server
cmds/               launcher commands per area
qml-v2/             the current UI ("Signal")       qml/   the previous UI (switch in Settings → Appearance)
bin/                cobra-voice, cobra-shot-job, cobra-link, cobra-intro
systemd/ desktop/   user services and desktop entries
```

Self-check (compiles everything and renders the UI offscreen):

```bash
python3 -c "import agent; print(agent.check_app() or 'ok')"
```

## License

MIT, see [LICENSE](LICENSE).
