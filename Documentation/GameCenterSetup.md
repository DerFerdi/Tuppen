# Game Center setup for private rooms

TUPPEN uses [GameKit party codes](https://developer.apple.com/documentation/gamekit/letting-players-join-matches-using-party-codes) and real-time peer-to-peer matches. The queue lives in the developer team's App Store Connect account. Building the app or running its tests does not create that queue.

## Signing and version compatibility

1. Use the existing iOS app `com.DerFerdi.Tuppen` and its current team. Check that the App ID allows Game Center. Both app configurations request the [Game Center entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.game-center) through `Tuppen/Tuppen.entitlements`. Keep automatic signing and confirm the device build has a matching provisioning profile and a signed `com.apple.developer.game-center` value of `true`.
2. In App Store Connect, open TUPPEN and select the upcoming iOS version. [Enable Game Center for that version](https://developer.apple.com/help/app-store-connect/configure-game-center/manage-an-app-version-for-game-center/).
3. Before device testing, add TUPPEN itself under [Multiplayer Compatibility](https://developer.apple.com/help/app-store-connect/configure-game-center/add-multiplayer-compatibility). Select the first multiplayer-enabled iOS version as the earliest compatible release, planned for 1.2.0. Exclude earlier offline versions and other apps. Keep future versions compatible only while they share the wire protocol.

## One-time queue configuration

An authorized maintainer can use an authenticated App Store Connect API client with the base URL `https://api.appstoreconnect.apple.com`. Keep credentials outside the repository and app. Follow Apple's [rule and queue creation guide](https://developer.apple.com/documentation/gamekit/finding-players-using-matchmaking-rules).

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
       },
       "relationships": {}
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

   All three rules must remain pairwise `COMPATIBLE` checks for the entire search. Never relax them with age. Inspect [the rule set's rules](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-gamecentermatchmakingrulesets-_id_-rules) before associating the queue.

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

The optional [read-only verifier](../Tools/check_game_center.py) runs an offline self-check by default with `python3 Tools/check_game_center.py`. For an authorized inspection, supply a short-lived App Store Connect JWT as `ASC_BEARER_TOKEN` through a secure environment and pass `--inspect`. It only issues GET requests to Apple, verifies the queue, associated rule set and exact expressions, and stops on incomplete pages. It cannot verify signing, app version compatibility or live connectivity.

Use Apple's [rule set test endpoint](https://developer.apple.com/documentation/gamekit/testing-matchmaking-rules) with synthetic requests for each size. Equal properties for the three compatibility checks should produce a group. Vary one check at a time and verify separation even with long queue times. Test too few requests for each exact size.

Finally test signed builds on two to four iPhones with separate eligible Game Center accounts, including players who are not friends. Verify sign-in, cancellation, retry, roster agreement, isolation of simultaneous rooms with different codes and failure without enough humans. Inspect returned properties on devices without logging codes, personal identifiers or card data. A simulator build alone cannot verify these services.
