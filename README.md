# Chat Check Starter (Luau): who can chat with whom. Free

Roblox players need an age check to chat, chat between age groups is limited, and parents and players can turn
chat off. Text that players write for others (a sign, a pet name) must not become a way around that.

This free module gives your server one reliable answer to "may this player chat?" and "may this player's text
reach that player?", plus a working example for a sign and a pet name with Roblox's one-change-per-minute limit
on the server.

> Built on the public Roblox Creator Docs (TextChatService, "Chat system guidelines") as of December 2026.
> Not made or endorsed by Roblox. It answers who may see what; you still decide what your features do.

## What you get
| Call (server) | What it does |
|---|---|
| `ChatCheck.canChat(player)` | `TextChatService:CanUserChatAsync`. Returns `allowed, reason` |
| `ChatCheck.canChatWith(from, to)` | `TextChatService:CanUsersChatAsync`: may text from `from` reach `to`? The same rule a `TextChannel` uses to deliver chat messages |
| `ChatCheck.filterViewers(author, players)` | Splits players into who may see the author's text and who may not. Checks run in parallel |
| `PlayerText.submit(author, key, text, maxLength)` | Example for a sign or pet name: input checks, the author must be able to chat, **one change per player per minute on the server**, `TextService:FilterStringAsync` + `GetNonChatStringForBroadcastAsync`, then the filtered text goes **only** to players the author may chat with. Everyone else sees your default text |
| `Reasons.describe(reason)` (server or client) | Text for your UI, e.g. "Chat is off for this account..." |

## Why not just call the API
| The raw calls | The module |
|---|---|
| Yield and can fail (network, throttling) | `pcall`, 3 tries with a growing pause. If Roblox can't answer, the answer is "no" |
| A "no" can change during the session, for example after the player completes an age check | Only "yes" is cached (60 s). A "no" is asked again every time, and `PlayerText` re-checks hidden players every 30 s |
| Answers given while a player is still joining can be wrong | Questions about a player who joined less than 5 s ago wait until then |
| Error when a user is not in the server | Checked first: reason `not_in_server`, no call |
| `CanUsersChatAsync` works only in server Scripts | The module lives in ServerScriptService. A LocalScript may only ask `CanUserChatAsync` about its own player (the demo does this to show a notice early) |
| Answer only yes or no, never why | Reason codes say what was checked. The UI texts name the causes Roblox lists (no age check, account settings, parental controls, age groups, blocks) and never claim which one it was |

The two middle rows come from a Roblox staff answer on the DevForum ("CanUsersChatAsync not consistent",
January 2026): cache only `true`, because a cached `false` can be wrong for players who age check during the session,
and don't trust answers taken at the moment a player joins.

## Use it (2 minutes)
1. Open **`ChatCheckStarter.rbxlx`** and press Play. Walk to the sign or the pet and write something.
2. Copy into your game:
   - `ServerScriptService/ChatCheck` (`ChatCheck` and `PlayerText`);
   - `ReplicatedStorage/ChatCheck` (`Reasons`).
   With Rojo, use `default.project.json`.
3. Ask before any chat-like feature:
   ```lua
   -- Script (server)
   local ChatCheck = require(game.ServerScriptService.ChatCheck.ChatCheck)
   local ok, reason = ChatCheck.canChat(player)
   if not ok then
       -- hide the radio / phone / chat button for this player; tell them why:
       -- require(game.ReplicatedStorage.ChatCheck.Reasons).describe(reason)
   end
   ```
4. Text others see, for example a pet name:
   ```lua
   -- Script (server)
   local PlayerText = require(game.ServerScriptService.ChatCheck.PlayerText)
   renamePet.OnServerInvoke = function(player, newName)
       return PlayerText.submit(player, "Pet_" .. player.UserId, newName, 20)
   end
   -- LocalScript: statusLabel.Text = Reasons.describe(result.reason, result.wait)
   -- "One change per minute. Try again in 42 s."
   ```
   On the label that shows the name, add the tag `ChatCheckLabel` and the attributes `ChatCheckKey = "Pet_<UserId>"`
   and `ChatCheckDefault = "Pet"`. Copy "Part 1: labels" of `StarterPlayerScripts/ChatCheckDemo` into a
   LocalScript: it draws the text each player was sent, or the default. The server never writes player text into a
   label itself, because a label in the workspace shows the same text to everyone.
5. Delete `ServerScriptService/ChatCheckDemo` and "Part 2" of the demo LocalScript.

Settings: `ChatCheck.Settings` (`YesCacheSeconds`, `Attempts`, `RetryDelay`, `JoinGraceSeconds`) and
`PlayerText.Settings` (`DefaultMaxLength`, `CooldownSeconds`, `RecheckSeconds`).

## One change per minute
Roblox asks for at least one minute between submissions of text other players see, and says filtering alone is
not enough. `PlayerText.submit` enforces it on the server:
- one change per player every `PlayerText.Settings.CooldownSeconds` (60); an early one returns
  `{ ok = false, reason = "cooldown", wait = 42 }`, and `Reasons.describe(reason, wait)` gives the UI text;
- one timer for every key of a player, so a pet name right after a sign waits too (otherwise players could talk by
  switching between surfaces);
- the server never trusts a client timer: 20 calls in 1 second from a client that skips your UI give 1 change;
- refused input (wrong type, empty, too long) and accounts that can't chat don't start the timer; a failed filter
  does, so failures can't be retried instantly;
- leaving and rejoining doesn't reset it; `PlayerText.waitFor(player)` tells your UI how long is left.

## What this starter does NOT do
- No radios, team or party channels, private messages (`CanUsersDirectChatAsync` + `SetDirectChatRequester`), admin
  commands, announcements or an audit of your game.
- Showing text only to players the author may chat with is the careful choice, not a quoted rule: the docs require
  filtering and the rate limit for such text, and they don't spell out a per-player check for signs. We use
  `CanUsersChatAsync` so a sign can't carry text between players that chat would keep apart. If you show one text
  to everyone, keep `canChat`, the filter and the one-change-per-minute limit.
- The Roblox filter is strict and may return `####` for ordinary names. That is the filter's answer, not a bug.

## Studio vs live servers
- In Play Solo there is one player, so the pair check can only be asked about yourself. In our run (Roblox Studio
  0.751, December 2026) `CanUserChatAsync` and `CanUsersChatAsync(you, you)` both answered `true`. Studio does not
  show what players with other settings, ages or age groups get. That's why the self-test checks every "no" path
  with a stand-in for the API, and the real API only for the account you are signed in with.
- What we did confirm in Studio, as documented: asking about a user who isn't in the server errors ("must be
  connected to the current server"); `CanUsersChatAsync` from a LocalScript errors ("must only be called from
  server scripts"); `CanUserChatAsync` from a LocalScript works for your own UserId.
- The join delay and "no turns into yes" can't be reproduced in Studio. Real answers for real players come only from
  live servers: before you rely on it, try a private server with two accounts, one of them with chat turned off
  in its Roblox settings.

## Self-test
Open **`ChatCheckStarter-Tests.rbxlx`** and press Play (server script `ChatCheckTest` + LocalScript `ChatCheckTest`).
The Output ends with `[ChatCheckTest] done: 0 failure(s)`. Two "Roblox did not answer ... (test error, expected)"
warnings are part of the test.

| What is checked | Result in Studio 0.751 |
|---|---|
| "Yes" cached (1 call for 2 questions), "no" never cached, "no" turns into "yes", cached "yes" expires | PASS |
| 2 errors then an answer: 3 tries. Errors only: "no" with reason `error`, and that is not cached | PASS |
| Player not in the server: `not_in_server` without a call; bad input: `bad_player` | PASS |
| Pair direction (A to B allowed, B to A refused) | PASS |
| `filterViewers`: author + allowed players only; 20 players in under 1.5 s when one call takes 0.2 s (one by one: 4 s) | PASS |
| `filterViewers` inside a RemoteFunction call | PASS |
| Questions right after a join wait out the 0.5 s | PASS |
| Sign example: wrong type, empty, too long, 200 000 characters, no key: refused | PASS |
| Author who can't chat: refused before the filter, UI text "Chat is off..." | PASS |
| Filtered text reaches 2 allowed players, 2 others get the default; re-check delivers to a player allowed later; a new text replaces the old one; author leaves: cleared for all | PASS |
| One change per minute: two players talk through a sign, 20 messages in 57 s | 2 of 20 shown |
| A client that skips the UI timer: 20 calls in 1 s | 1 of 20 accepted |
| A second change after 30 s: `cooldown`, `wait = 30`, "Try again in 30 s."; a pet name right after the sign waits too; another player is not limited; leaving and rejoining doesn't reset it; allowed again after 60 s | PASS |
| Refused input and an account that can't chat don't start the timer; a failed filter does | PASS |
| Real API with the Studio account, real filter, the client draws the sign; through the demo remote a pet name right after the sign is refused (`cooldown 60`), an unknown key is refused, and the pet is renamed once the minute is over | PASS |

49 checks, 0 failures.

## Changelog
- **v1.0 (December 2026):** first release.

## License
MIT (see `LICENSE.txt`): use it in any game, paid ones included, change it and share it. Keep the copyright notice.

---

Need radios, team and private channels, admin commands, announcements and an audit of your whole game done for you? Roblox Chat Compliance Kit — https://3d-room.exz.info/p/chat-compliance-kit (crypto) or https://www.getly.store/product/roblox-chat-compliance-kit-luau-textchatservice-rules-for-2027 (card)
