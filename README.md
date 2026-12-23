# PMS · Local memory for AI assistants

English · [简体中文](README.zh-CN.md)　|　[v1.0.0](CHANGELOG.md) · Windows x64 · Apple Silicon Mac

**Pick up where you left off, even in a different AI client.**

Persistent Memory System (PMS) is a local plugin that lets Codex and DeepSeek Harness share your preferences, project context, and decisions on the same computer. You choose what each client can access. Once connected, you work in your usual chat without opening a separate app.

## One decision, two conversations

Imagine you're organizing a flower arranging class. On Friday, you settle the details in **Codex**.

> **You**　Rain is in the forecast for Sunday, so we're moving the class to the greenhouse. People can pay by card when they arrive. Remember this for the Garden project.

On Saturday, you start a fresh chat in **DeepSeek Harness** with read access to that project.

> **You**　Write a quick reminder for tomorrow's class. Mention where to go and how to pay.
>
> **AI**　Hi everyone! With rain on the way, we're moving tomorrow's class to the greenhouse. Please bring a card to pay when you arrive. See you there!

You supplied the task. The assistant retrieved the venue, the reason for the move, and the payment details from PMS.

## Get started

Send this to an AI assistant that can run programs on your computer.

```text
Connect PMS to this client using the guide in this repository.
https://github.com/ew-wlee/Persistent-Memory-System
Ask me about read scope, write access, and expiration before granting access.
```

Your assistant follows the [connection guide](docs/connect.md) to set up the right local components. You can say “Give Codex read and write access to the Garden project for seven days.” To continue in a second client, repeat setup there and grant read-only access if that's all it needs.

**Try it with one decision.** Ask your assistant to remember it, then start a new chat and put it to work. If the assistant misses the context, try “Check the Garden project in PMS first.”

## Everyday use

| What you say | What happens |
| --- | --- |
| “Organize what you know about me in PMS.” | Review the sources the assistant has permission to use, categories, and counts. Add files or exclude categories, then confirm the batch once. |
| “Always put the time and place first in class reminders.” | An assistant with write access can save the preference. It asks before creating a project or resolving a significant conflict it detects. |
| “Correction, we're taking payments online now.” | The assistant updates the original record so future searches reflect the change. |
| “Forget the payment arrangements for the class.” | Review affected projects, records, and the number of revisions before confirming deletion. |
| “Open my Garden memories.” | A temporary local page lets you search, select all filtered results, edit, delete in bulk, and revoke access. |

## What each client can access

Set an expiration time and scope for each client. Access applies across that client's conversations.

| Read scope | What stays in scope | Write access |
| --- | --- | --- |
| All memories | Shareable memories across current and future projects, including updates | Optional, library-wide |
| Selected projects | Shareable memories added or updated within those projects only | Optional, within those projects |
| Selected memories | Only the revisions you pick. Editing a record ends access to that item. | Read-only |

Write access includes adding, correcting, and deleting memories. Grant it only to clients you trust. Closing the management page keeps permissions active. You can [revoke access locally](docs/start.md#整理和撤权) to stop future requests even if the client is unavailable.

## Where does the data go?

- **Local storage.** PMS stores and searches memories in a plaintext SQLite database on your computer. Programs with direct file access can read it. There is no cross-device sync.
- **Conversations.** PMS doesn't monitor chats. The client and model decide when to use tools and how to interpret your confirmation. Cloud providers may receive prompts and retrieved content.
- **Deletion.** Forgetting a memory leaves source files, backups, and copies already sent to a provider untouched.

## Compatibility

- **Codex** may need a restart to discover the tools. **DeepSeek Harness** uses a separate local web profile and may need a model configured on first use.
- **Windows x64** requires the Microsoft Visual C++ x64 runtime.
- **macOS 15 or later** requires Apple Silicon. The v1.0.0 build is ad hoc signed. Testing on Apple Silicon hardware, Developer ID signing, and notarization are pending.

[User guide (中文)](docs/start.md) · [Connection guide for AI assistants](docs/connect.md) · [Privacy](docs/privacy.md) · [Developer guide](docs/development.md) · [MIT license](LICENSE)
