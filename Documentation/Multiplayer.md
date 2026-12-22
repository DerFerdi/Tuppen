# Private multiplayer

## From a code to a table

The creator selects a human count including themselves. Everyone enters **Play with Friends** at the same time. Creating or joining starts Game Center authentication. The creator shares a temporary code such as `3-ABCD-EFGH`. Its first digit sets both player limits on every GameKit request. Eight random characters identify the group. Codes have no reservation or late-join service. Anyone with a copy can try to join, so check the names in the lobby.

| Humans | Total seats | Computers |
| --- | --- | --- |
| 2 | 2, 3 or 4 | 0, 1 or 2 |
| 3 | 3 or 4 | 0 or 1 |
| 4 | 4 | 0 |

[Game Center setup](GameCenterSetup.md) describes the dedicated queue and its three strict compatibility rules. `GameCenterTransport` checks the resulting GameKit roster and binds each connection-scoped peer key to its authenticated sender. Each device sorts the same peer keys after the single creator. Computer seats follow human seats. Display names have no authority.

`RoomController` waits for every guest to agree to the roster. Changing the human count requires a new search. The host can still edit total seats, shared difficulty and House Rules. Each edit invalidates readiness. The host starts only after all guests confirm the current configuration. Starting remembers the host's rules. Joining leaves the guest's preference alone.

## A turn over the connection

1. A player submits one intention. A guest waits for the host's reply with input disabled. The host receives the sender from the transport independently of the payload.
2. On the main actor the host checks the session, sequence, revision and expected seat owner. `OnlineTable` applies the move to a candidate copy through the existing `GameEngine`. No rejected move advances the deal stream, strategy stream, game revision or counters.
3. The host commits the candidate and assigns the next revision. Each device, including the host, gets a separate `SeatProjection` built from its restricted `PlayerView`. Only the host holds the engine. A modified host could see hands or alter outcomes.
4. Each device presents its own `SessionUpdate` through the usual table timeline. The local seat is at the bottom. Presentation can trail network reception. A recovery snapshot replaces queued animation and speech without replaying effects. The queue collapses to current state at 24 pending updates.

Only the host schedules automatic play. It waits at human decisions, takes one bot step at a time after about 0.9 seconds, and deals after a six-second round recap. Interruptions pause the remaining interval. Bots use the existing strategies with their own restricted views. The host continues serving after elimination. Eliminated players watch public play and cannot skip ahead. Eligible Eight-Card-Rule participants receive their new hands despite reaching the normal stroke limit.

## Protocol and privacy

`RoomWire` version 1 is independent of the app release and offline save format. A reliable, recipient-addressed JSON envelope carries the normalized code, creator key, match generation, match UUID, revision and typed message. The initial lobby has no match UUID. Votes refer to a settings revision. A per-sender sequence identifies a command within a match or lobby edit. Keeping the highest consumed sequence bounds replay tracking. Peers cannot assign themselves seats, declare results or replace players.

Frames carry public events and one seat's hand and legal choices. A challenge makes the original hand public. Historical revelations, still-held public cards and public discards are separate. Unchallenged discards, private replacement hands, deal order, random streams and replay material stay off other devices. `RoomEvent` requires an explicit mapping for each engine event. Snapshots omit events. Only terminal frames include personal counters. Guest validation checks identities, sizes, player references, scoring bounds and legal-action shape. Only the trusted host has the information to validate the full game.

The transport limits messages to 32 KiB and buffers at most 64 callbacks and 16 early packets. Overflow ends the connection. Missing revisions or five seconds without a response trigger a private snapshot request. A snapshot must cover the most recent known gap. A request can retire one outstanding action or vote in the current revision and edit. The host acknowledges the sequence even if the command never arrived. A delayed copy then has no effect. A terminal snapshot cannot acknowledge a rematch vote. Requests are throttled and recovery expires after about 30 seconds. A new search invalidates old callbacks.

The connection also orders background and foreground notices independently of game actions. Earlier snapshots cannot cancel a later background notice. The host keeps the original seats and actual takeovers for the result, even if a human leaves before another device recovers it. The next lobby has its own surviving roster and requires a new vote. Use the same build on all QA devices while the first wire format is still in development.

## Interruptions and results

- Searches time out after two minutes and handshakes after 15 seconds. A departure before play closes formation. Retry creates a fresh host code or retries the guest's code.
- GameKit link changes, background notices and missed three-second heartbeats pause the table. Nine seconds of silence marks an interruption. Return requires the same authenticated account, live connection and an authoritative snapshot. iOS may suspend or terminate the process.
- A guest has about 30 seconds to recover. After expiry or confirmed departure a bot takes the seat if the session can continue. Cards, strokes and pending responses stay in place. The bot uses the shared difficulty, or Medium at a previously all-human table. The departed seat cannot be reclaimed.
- Permanent loss or confirmed departure of the host ends play without a result. There is no host migration. A fatal transport error can end the room before the grace period expires.
- A rematch needs at least two remaining humans and fresh consent. Departures and edits renew the vote. The host creates a new UUID, engine, random streams, revision sequence and counters. Delayed moves from the previous game are ignored.

Only completed results contribute to the device's separate online totals. See [statistics and privacy](MultiplayerPrivacy.md) for the counting and replay rules. Online play never uses the offline checkpoint. Continue still resumes the offline match, even during a pending Knock response.

`RoomHarness` exercises real message encoding and controllers with a virtual clock. It cannot establish live matchmaking, delivery or reconnection reliability. Follow the [physical-device checklist](MultiplayerQA.md) with signed builds before release.
