"""COBRA's head: the model that decides the next step of a task.

The loop lives in code (brain._head_loop). Each step the head gets a short state (goal, plan, steps so far, latest result)
and only fills strict JSON, so even a 4B local model can't pick a tool that doesn't exist or leave the loop.

  Local head (any Ollama model):  one call per step with an enforced JSON schema at temperature 0: plan (first step),
      progress, a one-line thought, the action (an enum of the real tools) and its arguments.
  Claude head ("claude:haiku|sonnet|opus"):  one call per step through the signed-in `claude` CLI, no tools of its own,
      same JSON shape. Cloud: the goal and whatever she reads are sent to Anthropic.
"""
import json, os, re, shutil, subprocess

CLAUDE = [("claude:haiku", "Claude Haiku · cloud", "fast"), ("claude:sonnet", "Claude Sonnet · cloud", "best value"),
          ("claude:opus", "Claude Opus · cloud", "smartest")]


def is_cloud(head):
    return (head or "").startswith("claude:")


def pretty(head):
    for k, n, _ in CLAUDE:
        if k == head:
            return n
    return (head or "").replace(":latest", "").replace("huihui_ai/", "").replace("-abliterated", " uncensored")


def catalog(tools):
    return "\n".join(f"- {n}: {d}  args: " + (", ".join(f"{k} ({v})" for k, v in p.items()) or "none") for n, d, p in tools) + \
        "\n- finish: end the task. args: answer (your reply to the user, 1-3 sentences)"


def _strip(s):
    s = (s or "").strip()
    s = re.sub(r"^```(?:json)?\s*|\s*```$", "", s)
    return s


class Head:
    def __init__(self, ai):
        self.ai = ai                      # LocalAI (Ollama)
        self.proc = None
        self.stopped = False

    def cancel(self):
        self.stopped = True
        self.ai.cancel()
        if self.proc and self.proc.poll() is None:
            self.proc.kill()

    # ── public ───────────────────────────────────────────────────────────
    def decide(self, head, system, state, tools, plan_len, need_plan, images=None):
        """tools: [(name, desc, {arg: desc})]. Returns ({plan, progress, thought, action, args}, error_or_None)."""
        self.stopped = False
        if is_cloud(head):
            return self._claude(head.split(":", 1)[1], system, state, tools, plan_len, need_plan)
        return self._local(head, system, state, tools, plan_len, need_plan, images)

    # ── local: two enforced-JSON calls ───────────────────────────────────
    def _local(self, model, system, state, tools, plan_len, need_plan, images):
        """One enforced-JSON call per step (Qwen3.5 can't reuse Ollama's prompt cache, so every call re-reads the prompt)."""
        names = [t[0] for t in tools] + ["finish"]
        allargs = {}
        for _, _, p in tools:
            for k in p:
                allargs.setdefault(k, {"type": "string"})
        allargs["answer"] = {"type": "string"}
        props = {}
        if need_plan:
            props["plan"] = {"type": "array", "items": {"type": "string"}, "minItems": 1, "maxItems": 6}
        elif plan_len:
            props["progress"] = {"type": "integer", "enum": list(range(plan_len + 1))}
        props["thought"] = {"type": "string"}
        props["action"] = {"type": "string", "enum": names}
        props["args"] = {"type": "object", "properties": allargs, "additionalProperties": False}
        schema = {"type": "object", "properties": props, "required": list(props), "additionalProperties": False}
        ask = state + "\n\nReply with JSON: " + (
            '"plan": 1-6 steps of at most 8 words (one is fine for a simple task), ' if need_plan else
            f'"progress": plan steps fully done now (0-{plan_len}), ' if plan_len else "") + \
            '"thought": at most 15 words, "action": the single next tool or "finish", "args": only that tool\'s ' \
            'arguments (for finish: "answer").'
        user = {"role": "user", "content": ask}
        if images:
            user["images"] = images
        msgs = [{"role": "system", "content": system + "\n\nTOOLS:\n" + catalog(tools)}, user]
        raw = self.ai.chat(msgs, fmt=schema, max_tokens=1200, temperature=0, model=model)
        if self.stopped:
            return None, "cancelled"
        if raw.startswith("!  "):
            return None, raw[3:]
        try:
            a = json.loads(_strip(raw))
        except Exception:
            return None, "the head model returned broken JSON"
        return self._shape(a, tools, names)

    @staticmethod
    def _shape(a, tools, names):
        act = a.get("action")
        if act not in names:
            return None, f"the head picked an unknown action '{act}'"
        args = a.get("args") or {}
        if not isinstance(args, dict):
            args = {}
        answer = str(args.get("answer", "")) if act == "finish" else ""
        if act != "finish":
            want = next(t[2] for t in tools if t[0] == act)
            args = {k: str(v) for k, v in args.items() if k in want}
        return {"plan": a.get("plan"), "progress": a.get("progress"), "thought": a.get("thought", ""), "action": act,
                "args": args if act != "finish" else {}, "answer": answer}, None

    # ── Claude: one call through the claude CLI ──────────────────────────
    def _claude(self, model, system, state, tools, plan_len, need_plan):
        names = [t[0] for t in tools] + ["finish"]
        allargs = {}
        for _, _, p in tools:
            for k, v in p.items():
                allargs.setdefault(k, v)
        allargs["answer"] = "for finish: your reply to the user"
        props = {}
        if need_plan:
            props["plan"] = {"type": "array", "items": {"type": "string"}, "minItems": 1, "maxItems": 8}
        elif plan_len:
            props["progress"] = {"type": "integer", "minimum": 0, "maximum": plan_len}
        props["thought"] = {"type": "string"}
        props["action"] = {"type": "string", "enum": names}
        props["args"] = {"type": "object", "properties": {k: {"type": "string", "description": v} for k, v in allargs.items()},
                         "additionalProperties": False}
        schema = {"type": "object", "properties": props, "required": list(props), "additionalProperties": False}
        sysmsg = system + "\n\nTOOLS (put the chosen tool's arguments in \"args\"):\n" + catalog(tools)
        ask = state + "\n\nGive " + ("a plan (1-8 short steps), " if need_plan else
                                     f"progress (plan steps fully done, 0-{plan_len}), " if plan_len else "") + \
            "a one-sentence thought, the next action and its args."
        exe = shutil.which("claude") or os.path.expanduser("~/.local/bin/claude")
        cmd = [exe, "-p", "--model", model, "--tools", "", "--strict-mcp-config", "--setting-sources", "",
               "--no-session-persistence", "--disable-slash-commands", "--system-prompt", sysmsg,
               "--output-format", "json", "--json-schema", json.dumps(schema)]
        try:
            self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                         text=True, cwd=os.path.expanduser("~/.cache"))
            out, err = self.proc.communicate(ask, timeout=240)
        except FileNotFoundError:
            return None, "the claude command isn't installed"
        except subprocess.TimeoutExpired:
            self.proc.kill()
            return None, "Claude took too long to answer"
        if self.stopped:
            return None, "cancelled"
        try:
            d = json.loads(out)
        except Exception:
            return None, "Claude didn't answer" + (f": {err.strip()[:200]}" if err.strip() else " — is `claude` signed in?")
        if d.get("is_error"):
            return None, "Claude: " + str(d.get("result") or d.get("subtype"))[:300]
        a = d.get("structured_output")
        if not isinstance(a, dict):
            try:
                a = json.loads(_strip(d.get("result", "")))
            except Exception:
                return None, "Claude's answer wasn't valid JSON"
        r, err = self._shape(a, tools, names)
        if r:
            r["cost"] = d.get("total_cost_usd", 0) or 0
        return r, err
