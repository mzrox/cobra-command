"""Teams: several copies of a model, each with its own name, role, model and tools, run by a head that hands out the work.

A team lives in ~/.local/share/cobra-ai/teams.json:
  {id, name, head, workspace, rounds, members: [{id, name, model, role, tools, steps}]}
  head / model "" = use the Head model from Settings › Assistant (a member's "" = the team's head model).
The head (manager) only delegates and checks: its tools are ask_<member> (+ read_file). Each member runs its own
step loop with only its tools and returns a report. Everyone shares one workspace folder.
"""
import json, os, re, time, uuid

ALL_TOOLS = ["run_command", "read_file", "write_file", "edit_file", "web_search", "fetch_url", "browser", "desktop",
             "computer", "my_stuff", "cobra", "remember"]

TEMPLATES = {
    "software": {
        "name": "Software team", "rounds": 24,
        "members": [
            ("Planner", "Turn the goal into a clear spec: what it does, features, who uses it, acceptance criteria (a checklist "
                        "someone can test), and an ordered build list. Write it to PLAN.md in the workspace.",
             ["read_file", "write_file", "web_search", "fetch_url"], 10),
            ("Architect", "Design how it is built from PLAN.md: language and libraries, folder and file layout, modules and "
                          "what each does, data model, interfaces between parts. Keep it simple and buildable on this laptop. "
                          "Write it to ARCHITECTURE.md.",
             ["read_file", "write_file", "run_command", "web_search", "fetch_url"], 10),
            ("Coder", "Write the real code in the workspace, following PLAN.md and ARCHITECTURE.md exactly. Create every file, "
                      "install what is needed, run it, and fix errors until it runs. When fixing, change only what the "
                      "report asks for.",
             ["read_file", "write_file", "edit_file", "run_command", "web_search", "fetch_url"], 24),
            ("Tester", "Write and run tests for the code (unit tests and trying the program). Report exactly what passed and "
                       "what failed, with the error output and the file/line. Write TEST_REPORT.md. Never fix the code yourself.",
             ["read_file", "write_file", "run_command"], 16),
            ("Assurance", "Final quality gate. Check the result against every acceptance criterion in PLAN.md, plus code "
                          "quality, security, error handling and edge cases. Answer PASS, or FAIL with a numbered list of "
                          "exact problems and where they are.",
             ["read_file", "run_command"], 10),
        ],
    },
    "blank": {"name": "New team", "rounds": 12,
              "members": [("Helper", "Do the job the head gives you and report back clearly.",
                           ["read_file", "write_file", "run_command", "web_search", "fetch_url"], 10)]},
}


def slug(s):
    return re.sub(r"[^a-z0-9]+", "_", (s or "").lower()).strip("_")[:24] or "member"


def new_member(name="Helper", role="", tools=None, steps=10, model=""):
    return {"id": uuid.uuid4().hex[:8], "name": name, "model": model, "role": role,
            "tools": list(tools or ["read_file", "write_file", "run_command"]), "steps": steps}


def from_template(key):
    t = TEMPLATES.get(key) or TEMPLATES["blank"]
    return {"id": uuid.uuid4().hex[:8], "name": t["name"], "head": "", "rounds": t["rounds"],
            "workspace": f"~/Documents/COBRA Teams/{t['name']}",
            "members": [new_member(n, r, tl, st) for n, r, tl, st in t["members"]], "created": time.time()}


def clean(team):
    """Accept edits from the UI but keep the shape valid."""
    t = {"id": team.get("id") or uuid.uuid4().hex[:8], "name": (team.get("name") or "Team").strip()[:60],
         "head": team.get("head") or "", "workspace": (team.get("workspace") or "").strip(),
         "rounds": max(2, min(60, int(team.get("rounds") or 16))), "created": team.get("created") or time.time()}
    if not t["workspace"]:
        t["workspace"] = f"~/Documents/COBRA Teams/{t['name']}"
    seen, ms = set(), []
    for m in team.get("members") or []:
        name = (m.get("name") or "Member").strip()[:40]
        base, k = slug(name), 2
        while slug(name) in seen:
            name = f"{base} {k}"; k += 1
        seen.add(slug(name))
        ms.append({"id": m.get("id") or uuid.uuid4().hex[:8], "name": name, "model": m.get("model") or "",
                   "role": (m.get("role") or "").strip()[:2000],
                   "tools": [x for x in (m.get("tools") or []) if x in ALL_TOOLS],
                   "steps": max(1, min(40, int(m.get("steps") or 10)))})
    t["members"] = ms
    return t


MANAGER_RULES = """HOW YOU RUN THE TEAM: you are the head of this team. You don't do the work yourself: you hand jobs to \
team members (ask_<name>), read their reports and the files in the workspace, and decide what happens next.
- Give one member one clear job at a time, with everything they need: the goal, file names, what "done" means, and what \
earlier members found.
- Use the members in a sensible order. Send work back with exact fixes when a report shows problems (for example \
the tester's failures go back to the coder, then to the tester again).
- Check results yourself with read_file when it matters. Never claim something a report doesn't show.
- finish when the goal is met (for a software team: tests pass and the quality check says PASS), or when only the \
user can decide something. answer: what was made, where it is, and its state, in 2-4 plain sentences."""

MEMBER_RULES = """HOW YOU WORK: the team head gave you one job. Do it with your tools, step by step: look first, act, check.
- Use only what results show: never invent paths, file contents or outcomes.
- A step failed? Read the error and try another way; never repeat a failed action.
- Work inside the team workspace unless told otherwise.
- finish with a clear report for the head: what you did, files you made or changed, and any problems left \
(answer: up to 8 short lines)."""
