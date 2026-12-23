# Multiplayer privacy and submission review

## What crosses the device boundary

Creating or joining a room starts Game Center authentication. GameKit receives the temporary party code, human count, protocol version, role and a random peer key for matchmaking. The transport maps that key to the authenticated sender. It keeps GameKit's scoped `gamePlayerID` in memory and shows display names from the local roster. There is no friends-list request, team-wide identifier or custom server. See [Apple's scoped identifier guidance](https://developer.apple.com/documentation/gamekit/protecting-the-player-s-privacy-using-scoped-identifiers).

Other participants can see public play, including challenge revelations. The creator's device necessarily processes every hand. Guests receive only their seat's private information. Copy and Share export the code at the player's request. Anyone with it may try to join. Apple separately processes account and activity information under [Game Center & Privacy](https://www.apple.com/legal/privacy/data/en/game-center/).

## Results on this device

The host accumulates the same per-human counters used offline in memory. Poverty responses count as Hold or Pass. Only a successful exchange of a non-picture hand counts as a bluff, and only its owner receives that classification in their totals. A tiebreak counts once on completion for participants, without adding a normal round. A draw counts as a completed match. Losses exclude both wins and draws. An eliminated player who stays can still receive a result. An abandoned game or a seat handed to a bot contributes no partial result.

The host is trusted. Bounds and consistency checks cannot establish whether a modified host reported a truthful result. A terminal update delivers only the recipient's counters. `OnlineStatisticsStore` atomically replaces `Application Support/Tuppen/online-statistics.json` with the updated totals, draw count and latest 64 match UUIDs in schema version 1. This file contains no player identities, cards or room codes. The replay guard survives resets and process restarts. Earlier games outside that window are rejected by the live protocol's match identity. A failed write consumes no ID. A rematch has a new ID.

Online totals belong to this installation, so switching Game Center accounts does not switch the counters. Offline reset affects only the offline checkpoint. A separate online reset clears online totals and allows explicit recovery from an unreadable statistics file. A failed result save leaves Retry available on the result screen before rematch consent. Leaving the room or terminating the app discards an unsaved result. Online play has no saved Continue.

## App Store Connect checklist for 1.2.0

Apple's [App Privacy definitions](https://developer.apple.com/app-store/app-privacy-details/) explicitly call for Gameplay Content for multiplayer matching. For other categories, distinguish information available to the developer or a partner beyond a real-time request from device-only processing and Apple's own collection. The developer and partners do not keep individual Game Center, usage or diagnostic records from play.

| Field | Answer for this build |
| --- | --- |
| Data collection | **Yes** |
| User Content → Gameplay Content | **Select** for matching and live play |
| Gameplay Content → Purpose | **App Functionality** only |
| Gameplay Content → Linked to the user's identity | **Yes**, based on authenticated play |
| Gameplay Content → Used for tracking | **No** |
| Other purposes | Leave Third-Party Advertising, Developer’s Advertising or Marketing, Analytics, Product Personalization and Other Purposes unchecked |
| Identifiers → User ID, Device ID | Leave both unchecked. GameKit handles and scoped identifiers are used during the session. Peer and match UUIDs identify connections and games. |
| Contact Info, Contacts, other User Content | Leave unchecked, including Name, Email Address, Customer Support and messages. Support email and public GitHub issues are initiated outside the app. There is no chat, in-app support form or friends-list access. |
| Usage Data, Diagnostics | Leave unchecked, including Product Interaction, Crash Data and Performance Data. The app has no reporting SDK or developer telemetry endpoint. |
| Remaining data types | Leave unchecked. No other collection identified. |
| Privacy Policy URL | [https://derferdi.github.io/Tuppen/privacy/](https://derferdi.github.io/Tuppen/privacy/) |
| Privacy Choices URL | Optional. Leave blank. |
| Support URL in version metadata | [https://derferdi.github.io/Tuppen/support/](https://derferdi.github.io/Tuppen/support/) |

**Linkage is a judgment about this implementation.** During a match each device can associate a move with an authenticated Game Center player. A temporary peer key preserves that association. Apple gives no specific linkage ruling for this design. Treat gameplay as linked even though the saved counters omit names. There is no use of data across companies for advertising or measurement and no sharing with a data broker.

Reassess User ID if the developer or a partner starts keeping handles or player identifiers, and Name if they keep real names. Revisit usage and diagnostic categories if anyone obtains reports beyond Apple's own processing. Evaluate each new data type for its actual purposes, linkage and tracking. Support correspondence is deleted when the request is resolved.

The [privacy manifest](../Tuppen/PrivacyInfo.xcprivacy) declares app-only preferences under `CA92.1`, no tracking or tracking domains and no collected data types. The App Store questionnaire separately asks about multiplayer. Compare the archive privacy report with the answers above. [Manage App Privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/) explains that publishing answers updates the live product page. Keep them accurate for the version on sale when coordinating the update.

## App Review notes

Offline play needs no account. To try online play, use two iPhones with separate Game Center accounts that allow multiplayer. Both players choose **Play with Friends**. On the first phone, choose **Create Room**, set **Human players** and **Total seats** to two and confirm. While the host waits, choose **Join Room** on the second phone and enter the temporary code shown on the first. Check the names and rules. The guest taps **Ready** and the host taps **Start Game**. Game Center friendship is optional.

## Before submitting

- [ ] Check the product page preview, Settings link, policy and support URLs against [App Review Guidelines §5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy). Keep room codes, player identities and private cards out of review materials and logs.
- [ ] Follow the [physical-device checklist](MultiplayerQA.md), including sign-in restrictions, account changes, interrupted connections, offline Continue and separate resets. The [verified service configuration](GameCenterSetup.md) cannot establish that two phones can play together.
- [ ] Check for unexpected prompts on shared Wi-Fi and review [local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) if any appear. TUPPEN adds no Bonjour browser, local server or custom socket.
