# Private multiplayer on physical iPhones

These are pending manual checks. Simulator tests cannot verify Game Center provisioning, sign-in or peer connectivity. Record build, iOS versions, device sizes, network conditions and observed outcome for each run. Keep room codes, player IDs, display names and private cards out of reports.

## Preparation and room formation

- [ ] Complete [Game Center setup](GameCenterSetup.md). Install the same signed build on two to four iPhones with separate eligible Game Center accounts, including two people who are not friends. Include a small phone, iOS 18, one German and one English interface. Test both shared Wi-Fi and separate networks.
- [ ] Before going online, leave an offline hand mid-trick with a pending decision. Note the deal, turn, stake, strokes, settings and both statistics totals privately. Start offline with airplane mode on and Game Center signed out. Confirm no sign-in prompt or loss of Continue.
- [ ] Create or join while signed out. Cancel sign-in, retry successfully, then test restricted multiplayer and unavailable internet. Check actionable errors, safe navigation and continuing offline play. Repeat after changing accounts mid-session. The previous seat must become unusable.
- [ ] Create a two-person room. Share privately through Copy and the share sheet. Join by typing, then repeat by pasting lowercase text with spaces or hyphens. Check rejection of mistyped length, ambiguous characters and invalid human counts. Confirm both participants see the same host and seats.
- [ ] Leave a three-person search at two humans. It must wait. Cancel, retry, let a search time out and start a fresh room. Earlier requests must stay inactive. Run two two-person searches in parallel with different codes. Verify isolation even after waiting, then join each room with its own code.
- [ ] Verify all six tables, expressed as humans plus bots, with each participant seeing the same roster. Cover **2+0, 2+1, 2+2, 3+0, 3+1 and 4+0**. Cycle Easy, Medium and Hard where applicable. A room with bots must form as soon as the required humans connect and complete the handshake.
- [ ] Confirm only the host can edit the lobby. Change seats, bot difficulty and rules after guests are ready. Each change must require renewed readiness. Start only after every guest agrees. Check that rapid taps start just one match.

## Table and results

- [ ] Try both seven and ten maximum strokes. Exercise Poverty with more than one eligible player. Check the per-hand Consecutive Knock Restriction across tricks, release by a different knocker and reset after an ordinary or early finish.
- [ ] Knock before playing. Compare the increased stake, response order, Hold and Pass penalties on all phones. Check play returns to the knocker, suit following is enforced, all opponents passing ends the hand and only trick four decides an ordinary showdown.
- [ ] Enable Four Pictures. Check repeated exchanges, ordered challenges, truthful and false reveals, and an unchallenged bluff. Disabling Four Pictures must clear Bluffing. Compare screens privately. No guest should see another hand, hidden replacement cards or an unrevealed claim's truth.
- [ ] With the Eight-Card-Rule enabled, play a tiebreak through trick eight. Verify final scoring and that only participating humans count the tiebreak once at completion, separately from ordinary rounds. Check a draw with the rule disabled. Keep rare unobserved scenarios marked pending.
- [ ] Let the host be eliminated while two others continue. Verify spectating, continued host authority and no hidden hands. Compare winners, draws and local counters. Reopening results must not count twice.
- [ ] Accept a rematch, change settings and renew consent. Check a fresh deal, empty history and reset match totals. Decline or leave in a later rematch. Fewer than two humans must never start another online game.

## Interruptions and recovery

- [ ] Background a guest during a turn or pending response, then return promptly. Repeat with a short network interruption. Verify play pauses, input stays locked, and only the returning participant's current view resumes after synchronization. No duplicate command, presentation or scoring.
- [ ] Keep a guest disconnected past the roughly 30-second grace period. Where GameKit keeps the connection usable, let the host replace the guest with a bot. Check unchanged cards, strokes, pending duties, takeover notice and loss of the old seat's authority. Also test confirmed voluntary departure. No partial statistics for the departing player.
- [ ] Briefly interrupt the host. Verify guests stop sending actions and resume only after the same authenticated host recovers and resynchronizes. Where transport recovery fails, require a clear interruption and safe exit. Repeat with a terminated host and with confirmed host departure. No host migration, invented winner, recorded defeat or online Continue.

## Accessibility and release checks

- [ ] In both languages, use VoiceOver, large Dynamic Type, Reduce Motion and muted audio. Check code dictation and entry, Copy, Share, host and guest roles, readiness changes, legal cards, ordered challenges, eight-card hands, errors, takeover, rematch and statistics. Announce state changes once. Retain full accessible names when long names truncate in portrait.
- [ ] Relaunch and resume the original offline decision with the same cards, state and counters. Check that only a host who started play could have updated future House Rules. A guest keeps their own preferences. Finally, on test installations, reset each statistics category separately and verify the other remains intact.
- [ ] Complete the [privacy and submission review](MultiplayerPrivacy.md) and check the published policy and support links before release. Record remaining device or account gaps explicitly.
