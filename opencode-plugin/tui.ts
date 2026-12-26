import { Plugin } from "@opencode/plugin/tui"
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

const SUPPORT = join(homedir(), "Library/Application Support/Toolpad")
const AGENTS = join(SUPPORT, "agents")
const STATE = join(AGENTS, `state-${process.pid}.json`)
const FOCUS = join(AGENTS, `focus-${process.pid}.json`)

const TERMINALS: Record<string, string> = {
  "iTerm.app": "com.googlecode.iterm2",
  Apple_Terminal: "com.apple.Terminal",
  ghostty: "com.mitchellh.ghostty",
  WezTerm: "com.github.wez.wezterm",
}

// Tells Toolpad which tabs are busy, finished or waiting, and switches tabs when
// Toolpad asks. It never reads messages and never answers a permission.
export default Plugin.define({
  id: "toolpad.agents",
  setup(context) {
    if (process.platform !== "darwin" || !existsSync(SUPPORT)) return
    const bundleID = TERMINALS[process.env.TERM_PROGRAM ?? ""] ?? process.env.__CFBundleIdentifier
    let written = ""

    const report = () => {
      const tabs = context.ui.tabs.enabled() ? context.ui.tabs.list() : []
      const next = JSON.stringify({
        pid: process.pid,
        bundleID,
        tabs: tabs.map((tab) => ({
          sessionID: tab.sessionID,
          title: tab.title ?? context.data.session.get(tab.sessionID)?.title ?? "",
          active: tab.active,
          // A session waiting on its helpers is idle itself but not finished.
          busy: tab.busy || context.data.session.family(tab.sessionID).some((id) => context.data.session.status(id) === "running"),
          attention: tab.attention,
          unread: tab.unread,
          outcome: context.data.session.get(tab.sessionID)?.outcome,
        })),
      })
      if (next === written && existsSync(STATE)) return
      mkdirSync(AGENTS, { recursive: true, mode: 0o700 })
      writeFileSync(`${STATE}.tmp`, next, { mode: 0o600 })
      renameSync(`${STATE}.tmp`, STATE)
      written = next
    }

    const focus = () => {
      if (!existsSync(FOCUS)) return
      const request = readFileSync(FOCUS, "utf8")
      rmSync(FOCUS, { force: true })
      const sessionID = JSON.parse(request)?.sessionID
      if (context.ui.tabs.list().some((tab) => tab.sessionID === sessionID)) context.ui.tabs.focus(sessionID)
    }

    const timer = setInterval(() => {
      try {
        focus()
        report()
      } catch {
        // Toolpad is optional; a failed write must not disturb the terminal.
      }
    }, 200)

    timer.unref?.()

    return () => {
      clearInterval(timer)
      rmSync(STATE, { force: true })
      rmSync(FOCUS, { force: true })
    }
  },
})
