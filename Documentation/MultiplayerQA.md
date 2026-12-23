# Private multiplayer on physical iPhones

**1.2.0 (3) is pending physical verification.** The signed archive, Game Center configuration and version compatibility have been checked. Sign-in, matchmaking and play between iPhones remain untested.

Use the same signed build on every phone. Record pass, failure or pending for each check with the build, iOS versions, device sizes, roles and networks. Record where a failure occurred and whether it repeated. Keep room codes, player IDs, display names and private cards out of reports.

## A. Establish the first two-phone connection

- [ ] Complete [Game Center setup](GameCenterSetup.md). Verify the signed entitlement, embedded profile, enabled app version, multiplayer compatibility and three strict queue rules before testing. Start with two iPhones and separate eligible Game Center accounts that are not friends. Prefer Wi-Fi on one and cellular on the other. Repeat on shared Wi-Fi. Include a small phone, iOS 18, one German and one English interface.
- [ ] Before going online, leave an offline hand mid-trick with a pending decision. Note the deal, turn, stake, strokes, settings and both statistics totals privately. Start offline with airplane mode on and Game Center signed out. Confirm no sign-in prompt or loss of Continue.
- [ ] Restore internet. On phone A choose **Play with Friends → Create Room** with two people and two seats. Copy the code privately. On B choose **Join Room**, paste it and confirm two people. Both must reach one lobby with A as host and identical settings. Verify A cannot start until B taps **Ready**. Start once. Compare the first turn and visible seats. Each phone shows only its owner's cards and controls.
- [ ] Stop if this connection fails. Record whether failure occurred at sign-in, search, roster verification, readiness or first deal. Check service configuration before continuing to larger groups.
- [ ] Create or join while signed out. Cancel sign-in, retry successfully, then test restricted multiplayer and unavailable internet. Check actionable errors, safe navigation and continuing offline play. Repeat after changing accounts mid-session. The previous seat must become unusable.
- [ ] Create a two-person room. Share privately through Copy and the share sheet. Join by typing, then repeat by pasting lowercase text with spaces or hyphens. Check rejection of mistyped length, ambiguous characters and invalid human counts. Confirm both participants see the same host and seats.
- [ ] Leave a three-person search at two humans. It must wait. Cancel, retry, let a search time out and start a fresh room. Earlier requests must stay inactive. Run two two-person searches in parallel with different codes. Verify isolation even after waiting, then join each room with its own code.
- [ ] In a group of three and then four, have the last person wait with a different code. Neither group may form early or admit someone from another room as the queue ages. Cancel the incorrect search and join the intended group.
- [ ] Confirm only the host can edit the lobby. Change seats, bot difficulty and rules after guests are ready. Each change must require renewed readiness. Start only after every guest agrees. Check that rapid taps start just one match.

## B. Complete matches and rematches

Finish a game at every table below. Rotate the host. Computer seats never require a Game Center participant. Record a separate result for each row.

| Humans | Bots | Additional acceptance check | Status |
| --- | --- | --- | --- |
| 2 | 0 | Finish a match and start a rematch | Pending |
| 2 | 1 | Easy waits during a human decision | Pending |
| 2 | 2 | Medium plays through an early finish | Pending |
| 3 | 0 | Guests answer in seat order | Pending |
| 3 | 1 | Hard waits for all required responses | Pending |
| 4 | 0 | Compare all four relative seating orders | Pending |

- [ ] Try both seven and ten maximum strokes. Exercise Poverty with more than one eligible player. Check the per-hand Consecutive Knock Restriction across tricks, release by a different knocker and reset after an ordinary or early finish.
- [ ] Knock before playing. Compare the increased stake, response order, Hold and Pass penalties on all phones. Check play returns to the knocker, suit following is enforced, all opponents passing ends the hand and only trick four decides an ordinary showdown.
- [ ] Enable Four Pictures. Check repeated exchanges, ordered challenges, truthful and false reveals, and an unchallenged bluff. Disabling Four Pictures must clear Bluffing. Compare screens privately. No guest should see another hand, hidden replacement cards or an unrevealed claim's truth.
- [ ] With the Eight-Card-Rule enabled, play a tiebreak through trick eight. Verify final scoring and that only participating humans count the tiebreak once at completion, separately from ordinary rounds. Check a draw with the rule disabled. Keep rare unobserved scenarios marked pending.
- [ ] Let the host be eliminated while two others continue. Verify spectating, continued host authority and no hidden hands. Compare winners, draws and local counters. Reopening results must not count twice.
- [ ] Use slow VoiceOver speech on one phone as others play. Confirm ordered reveals and replacement cards, a readable recap before the next deal, accurate legal controls and no duplicate sounds or haptics. Input must wait for the local presentation. Skip to Result must be absent online.
- [ ] Accept a rematch, change settings and renew consent. Check a fresh deal, empty history and reset match totals. Decline or leave in a later rematch. Fewer than two humans must never start another online game.

## C. Interruptions and recovery

- [ ] Background a guest during a turn or pending response, then return promptly. Repeat with a short network interruption. Verify play pauses, input stays locked, and only the returning participant's current view resumes after synchronization. No duplicate command, presentation or scoring.
- [ ] Keep a guest disconnected past the roughly 30-second grace period. Where GameKit keeps the connection usable, let the host replace the guest with a bot. Check unchanged cards, strokes, pending duties, takeover notice and loss of the old seat's authority. Also test confirmed voluntary departure. No partial statistics for the departing player.
- [ ] Interrupt two guests together. Restore one and let the other time out. Verify the table stays paused until both seats are resolved. Rematch with the remaining humans. Confirm the result still names the actual winner if they leave the lobby.
- [ ] Briefly interrupt the host. Verify guests stop sending actions and resume only after the same authenticated host recovers and resynchronizes. Where transport recovery fails, require a clear interruption and safe exit. Repeat with a terminated host and with confirmed host departure. No host migration, invented winner, recorded defeat or online Continue.
- [ ] Repeat during the six-second recap, the first deal and a rematch vote. Verify an interrupted recap retains reading time. Check that late replies cannot reopen the previous match or acknowledge a different vote. Record whether GameKit kept the connection, disconnected one peer or ended the entire session. A safe exit does not demonstrate a successful reconnect.

## D. Offline regression and accessibility

- [ ] In both languages, use VoiceOver, large Dynamic Type, Reduce Motion and muted audio. Check code dictation and entry, Copy, Share, host and guest roles, readiness changes, legal cards, ordered challenges, eight-card hands, errors, takeover, rematch and statistics. Announce state changes once. Retain full accessible names when long names truncate in portrait.
- [ ] Relaunch and resume the original offline decision with the same cards, state and counters. Check that only a host who started play could have updated future House Rules. A guest keeps their own preferences. Finally, on test installations, reset each statistics category separately and verify the other remains intact.
- [ ] Complete the [privacy and submission review](MultiplayerPrivacy.md) and check the published policy and support links before release. Record remaining device or account gaps explicitly.

Do not sign off on multiplayer while required rows are pending. Block release on cross-room traffic, private information disclosure, divergent results, unresponsive input, incorrect statistics or any damage to offline Continue.
