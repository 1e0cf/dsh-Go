# Subagents and agent teams

When a task grows complex, the AI can delegate parts to subagents or coordinate several agents as a team. You can track progress and tasks in the app and tap any conversation to continue it.

## Subagents

A subagent is a child conversation launched from the current chat with its own context and tools. The chat header shows a **Subagents** capsule with the count, and its indicator breathes while any subagent is running.

Tap the capsule to view the lineage tree of tasks and states, and tap a row to open that conversation. If none were sent, it shows **No subagents sent**.

## Finding subagents

- Chat header capsule: shows the team when Agent Teams is on, otherwise the number of subagents sent.
- **Subagents** in All features: opens **Chat details** directly on the subagents tab.

<!-- nav: chatChats,catalogAllFeatures,catalogSubagents -->
`Chats › All features › Subagents`

<!-- nav: chatChats,catalogAllFeatures,catalogChatDetails -->
`Chats › All features › Chat details`

## Moving between a parent and its subagents

A subagent chat takes its title from the assigned task. Tap the back button at the top left to return to the parent chat named there.

On a supported host, open a resumable DSH subagent and tap its title to open Chat details. In Info, tap Model. The change applies to this subagent starting with its next request. It leaves the parent chat's model and the default for new chats unchanged. One-shot subagents are read-only. If an older host cannot switch the model, follow the prompt to return to the parent chat.

## Agent teams

A team lets multiple agents in one lead chat divide work on a shared task board.

<!-- nav: chatChats,catalogAllFeatures,catalogAgentTeam -->
`Chats › All features › Agent team` · [Open](dshgo://open/agent-team)

The page has three tabs — **Members**, **Tasks** and **Messages**:

- **Members**: the lead chat is marked **Owner** and the active chat **Current**. On newer hosts, the list includes the lead and its direct, resumable subagents, not one-shot or external tasks. Tap a member to open their conversation. Long-press or right-click a resumable teammate, choose a provider and model, then tap Save. On hosts that support switching subagent models, the change applies only to that teammate, starting with their next request.
- **Tasks**: grouped by **To do**, **In progress** and **Done**. Tap a task to inspect state (**Ready to start**, **Waiting on dependencies**, **In progress**, **Completed**), **Dependencies** and **Write scopes** (flags **Overlapping write scopes** when two collide).
- **Messages**: messages exchanged between members; tap to read in full, or **Retry** if some couldn't be loaded.

## Turning the team on or off

Agent teams are a host engine capability. On hosts that support per-chat team switching (DSH 0.3.0 and later), tap **Turn on team mode** or **Turn off team mode** right on the team page for the current chat; turning it off keeps earlier teammates and tasks intact so you can turn it back on anytime. On older hosts where the host switch is off, the page says **Agent team is off** and offers **Turn on team**; when unsupported it says **No agent team on this host**; it cannot be turned on in Safe mode. Without an open chat it asks you to **Open a chat first**, and load failures show **Couldn’t load the team** with **Retry**.

Ask the AI in a chat to form a team and assign work on the task board.

## Subagent settings

<!-- nav: commonSettings,engineSettingsTitle,engineSubagentTitle -->
`Settings › Engine parameters › Subagent` · [Open](dshgo://open/subagent-settings)

- **Limits**: set maximum delegation depth and concurrent subagent count.
- **Model selection**: restrict which models subagents may use (**Keep at least one model**; **Add provider** first if none exist).

## Hive rooms and members

Tap a room card in Hive to open its discussion. Return to Hive to pick another room. Work continues while you are away. To pause the room, tap Stop everybody. Send a message to the room to resume work.

Each member has a seat. The same agent can occupy several seats, each with its own chat and settings. Open the member list to check each seat's model and progress. To address one member in the room, tap the reply button on their row and check the recipient before sending. Typing a name in the message leaves the recipient unchanged. If you have a direct connection to the device, tap the member's row to open their own chat.

Expand a member's row and tap the three dots to manage that seat. Available actions depend on the host version.

- Rename changes the member's nickname in the room. Rebind to new session detaches the previous chat and starts a fresh one the next time the member receives a message. Switching to another online agent keeps the seat and room history.
- Removing a member keeps their past room messages and their own chat.

To delete the entire room, choose Delete room from the room card menu and confirm. This stops work in the room and permanently deletes its discussion, task board and room attachments. Members keep their own chats and workspace files.

If you select Use the current DSH chat when creating a room, the seat keeps the chat's context and settings. Other members can read new messages in that chat after it joins.

## Refreshing external agent history and models

Select the host and agent, then pull down on the chat list to refresh its history. You can filter by an existing project folder. ACP history depends on the agent's support for listing sessions. Reading it may start the agent on the host.

In a connected external agent chat, open the model picker and tap Refresh available models. Codex bypasses the model list cache, Claude Code asks its SDK again, and ACP uses the options most recently reported by the session. If the refresh fails or returns no models, the previous list stays available. Refreshing leaves the selected model and any unsent draft unchanged.

With a custom channel, the Codex menu shows models added to that channel. Refreshing the menu leaves the context limit of a running chat unchanged. To apply a new limit, wait for the current task to finish and restart the chat. See [Model settings](02-models.md).

## Things to know

- Team availability depends on the current host's engine and is disabled in Safe mode.
- Subagents belong to their parent chat: deleting the parent deletes its subagent conversations too.
- Data comes from the active host; while offline, the team page shows an offline notice.
