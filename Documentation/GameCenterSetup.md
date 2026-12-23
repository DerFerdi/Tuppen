# Game Center setup for private rooms

TUPPEN uses [GameKit party codes](https://developer.apple.com/documentation/gamekit/letting-players-join-matches-using-party-codes) and real-time peer-to-peer matches. The queue lives in the developer team's App Store Connect account. Building the app or running its tests does not create that queue.

For TUPPEN 1.2.0, a read-only check after setup confirmed the private queue, its rule set and all three equality rules below. Game Center is enabled for iOS 1.2.0 and its only compatible version is TUPPEN iOS 1.2.0. [Device-to-device testing](MultiplayerQA.md) remains pending. A fork needs its own App Store record and team resources. The tool checks the original TUPPEN record.

## Signing and version compatibility

1. Use the existing iOS app `com.DerFerdi.Tuppen` and its current team. If Xcode reports a pending Program License Agreement, the Account Holder must review and accept it before provisioning can proceed. Check that the App ID allows Game Center. Both app configurations request the [Game Center entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.game-center) through `Tuppen/Tuppen.entitlements`. Keep automatic signing and confirm the device build has a matching provisioning profile and a signed `com.apple.developer.game-center` value of `true`.
2. In App Store Connect, open TUPPEN and select the upcoming iOS version. [Enable Game Center for that version](https://developer.apple.com/help/app-store-connect/configure-game-center/manage-an-app-version-for-game-center/).
3. Under [Multiplayer Compatibility](https://developer.apple.com/help/app-store-connect/configure-game-center/add-multiplayer-compatibility), select TUPPEN itself and set the earliest compatible iOS version to 1.2.0. Exclude earlier offline versions and other apps. Keep future versions compatible only while they share the wire protocol.

Confirm the signed QA build's version is compatible with the selected Game Center version. An older offline version number in the project may fall outside that range. [Prerelease games use the production Game Center environment](https://developer.apple.com/help/app-store-connect/configure-game-center/overview-of-testing-game-center), so use dedicated test accounts and private codes.

## Team-scoped setup

The [setup tool](../Tools/check_game_center.py) uses the App Store Connect API. Run it from a trusted development or CI environment with Python 3.9 or later. Give the authorized operator a short-lived JWT through the secure `ASC_BEARER_TOKEN` environment variable. Keep credentials out of the app, repository, logs and chat. The token must have access to TUPPEN’s existing App Store record and the team's matchmaking resources. The tool checks the bundle ID of app `6819442657` before proceeding.

| Mode of `Tools/check_game_center.py` | Behavior |
| --- | --- |
| No arguments | Run the offline regression tests. No API access. |
| `--inspect` | Verify existing resources with GET requests only. Fail if incomplete. |
| `--preview` | Read the same resources and list proposed creations without writing. |
| `--apply com.DerFerdi.Tuppen.PrivateRoom` | After explicit approval of the preview, create missing resources and verify the resulting configuration. |

Review the preview for the intended team before authorizing any writes. Use one operator at a time. The tool uses POST only for missing resources. It checks the resulting configuration after every creation and links the queue last. If a request times out or the new resource is not yet visible, stop, wait for the service to converge and repeat the preview. Creation is not a single transaction. An interrupted setup can resume from a partially populated, unattached rule set.

The tool rejects divergent settings, shared sets, team assignments, classic or experimental matchmaking on this queue, and missing rules on an already connected queue. Investigate these cases before changing anything live. It never updates or deletes existing resources. A successful inspection verifies configuration only. Signing, version compatibility and live connectivity require separate checks.

## App Store Connect request details

The following requests use the base URL `https://api.appstoreconnect.apple.com`. See Apple's [rule and queue creation guide](https://developer.apple.com/documentation/gamekit/finding-players-using-matchmaking-rules) and the [App Store Connect OpenAPI specification](https://developer.apple.com/documentation/appstoreconnectapi) for the current schema.

First inspect `GET /v1/gameCenterMatchmakingRuleSets` and `GET /v1/gameCenterMatchmakingQueues?include=ruleSet,experimentRuleSet`. Check all pages. Reuse matching resources. If either reference name already points to different settings, stop and review the existing associations. Only create missing resources in the dedicated TUPPEN configuration.

1. Create the rule set with `POST /v1/gameCenterMatchmakingRuleSets`. Keep the returned `data.id` for the following requests.

   ```json
   {
     "data": {
       "type": "gameCenterMatchmakingRuleSets",
       "attributes": {
         "referenceName": "com.DerFerdi.Tuppen.PrivateRoomRules",
         "ruleLanguageVersion": 1,
         "minPlayers": 2,
         "maxPlayers": 4
       }
     }
   }
   ```

2. Create three rules using `POST /v1/gameCenterMatchmakingRules`. Substitute the rule set ID, then use the corresponding name, description and expression for each request.

   ```json
   {
     "data": {
       "type": "gameCenterMatchmakingRules",
       "attributes": {
         "type": "COMPATIBLE",
         "referenceName": "SamePartyCode",
         "description": "Require identical TUPPEN party codes.",
         "expression": "requests[0].properties.partyCode == requests[1].properties.partyCode"
       },
       "relationships": {
         "ruleSet": {"data": {"type": "gameCenterMatchmakingRuleSets", "id": "RULE_SET_ID"}}
       }
     }
   }
   ```

   | Rule | Expression |
   | --- | --- |
   | `SamePartyCode` | `requests[0].properties.partyCode == requests[1].properties.partyCode` |
   | `SameHumanCount` | `requests[0].properties.humanCount == requests[1].properties.humanCount` |
   | `SameProtocolVersion` | `requests[0].properties.protocolVersion == requests[1].properties.protocolVersion` |

   [Game Center applies every compatible rule to pairs of requests](https://developer.apple.com/documentation/gamekit/matchmaking-rules). The two indices refer to each pair being evaluated, even for a four-player room. All three comparisons must pass. Equality is transitive, so a group of three or four compatible requests shares all three values. None of these expressions depends on time. Never relax them with age. Inspect [the rule set's rules](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-gamecentermatchmakingrulesets-_id_-rules) before associating the queue.

3. Create the queue with `POST /v1/gameCenterMatchmakingQueues`, using the same rule set ID. Omit classic matchmaking bundle IDs and experimental rule sets. The [queue name](https://developer.apple.com/documentation/gamekit/gkmatchrequest/queuename) is case-sensitive, unique within the team and written in reverse-DNS form with ASCII letters, digits, hyphens or periods.

   ```json
   {
     "data": {
       "type": "gameCenterMatchmakingQueues",
       "attributes": {"referenceName": "com.DerFerdi.Tuppen.PrivateRoom"},
       "relationships": {
         "ruleSet": {"data": {"type": "gameCenterMatchmakingRuleSets", "id": "RULE_SET_ID"}}
       }
     }
   }
   ```

## Request contract

Each device requests exactly two, three or four humans by setting both player limits to the first digit of the code, within the [rule set's allowed range](https://developer.apple.com/documentation/appstoreconnectapi/gamecentermatchmakingrulesetcreaterequest/data-data.dictionary/attributes-data.dictionary). Bots occupy no network slots. For the example code `3-ABCD-EFGH`, all five request properties are strings.

| Key | Value |
| --- | --- |
| `partyCode` | `3ABCDEFGH` |
| `humanCount` | `3` |
| `protocolVersion` | `1` |
| `peer` | Fresh UUID string per participant and attempt |
| `role` | `creator` or `guest` |

The last two fields vary between devices. The app binds each returned peer key to its [GameKit player](https://developer.apple.com/documentation/gamekit/gkmatch/playerproperties) on that device. This avoids comparing [scoped player identifiers](https://developer.apple.com/documentation/gamekit/gkplayer/gameplayerid) across devices. Each device checks the returned properties, exact roster size, distinct peer keys and single creator before the room handshake. A missing queue or invalid result ends the attempt. There is no unfiltered retry.

Eight random characters from a 31-symbol alphabet give over 850 billion possible suffixes per room size. A search neither reserves a code nor proves anyone's identity. An accidental collision or a forwarded code could still admit an unintended guest. Share privately, check the lobby and recreate a room if the roster looks wrong.

## Verification

Use Apple's [rule set test endpoint](https://developer.apple.com/documentation/gamekit/testing-matchmaking-rules) with synthetic requests for each size. Equal properties for the three compatibility checks should produce a group. Vary each of the three properties on one participant at a time, including the third and fourth, and verify separation even with long queue times. Test too few requests for each exact size. The setup tool does not submit test traffic.

Finally test signed builds on two to four iPhones with separate eligible Game Center accounts, including players who are not friends. Verify sign-in, cancellation, retry, roster agreement, isolation of simultaneous rooms with different codes and failure without enough humans. Inspect returned properties on devices without logging codes, personal identifiers or card data. A simulator build alone cannot verify these services.
