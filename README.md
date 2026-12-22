# TUPPEN

[Download TUPPEN on the App Store](https://apps.apple.com/de/app/tuppen/id6819442657)

TUPPEN is an open-source iOS adaptation of the traditional German card game Tuppen, played particularly in the Rhineland and Lower Rhine region of Germany.

The app focuses on preserving the character of the game in an offline-first implementation for iPhone.

## About Tuppen

Tuppen is a traditional trick-taking card game played with a 32-card deck. Its distinctive rules include a round decided by the fourth trick and the option to increase the stakes by knocking. After a knock, the other players must decide whether to hold or pass.

Like many traditional card games, Tuppen has regional and table-specific variations. This project's first version implements one fixed ruleset, described in the [product specification](PRODUCT_SPEC.md).

## Features

TUPPEN 1.1.0 is available on the App Store. It includes opponent-count selection, difficulty selection, and House Rules.

- Fully offline play for one human player, with a choice of one to three computer opponents for each new match.
- Easy, Medium, or Hard computer difficulty, shared by all opponents in the match. The default is two opponents on Medium.
- Optional House Rules: seven or ten strokes, Poverty, Consecutive Knock Restriction, Four Pictures with bluffing, and Eight-Card-Rule.
- German and English interface, with an optional How to Play guide.
- Automatic local saving and match continuation.
- Local statistics.
- Independently configurable sound and haptics.
- VoiceOver controls and descriptions, Reduce Motion, and support for larger text where practical.
- No proprietary account service, advertising, analytics, tracking, or custom backend.

### Private rooms in development

The unreleased V5 branch adds **Play with Friends**. One person chooses the number of humans and shares a temporary code. Everyone joins at the same time with an internet connection and Game Center. Review the roster and rules before marking yourself ready. Two to four people can play, with optional computer opponents filling spare seats. The host starts the game and can offer another after the result.

Offline play needs neither sign-in nor internet. Continue always opens the saved offline game. Online tables live only for the current connection and have separate local statistics. See [Private multiplayer](Documentation/Multiplayer.md) for recovery, privacy and limitations.

## How Tuppen Works

Each active player receives four cards. Players take turns playing one card into a trick and must follow the led suit whenever possible. If they cannot follow suit, they may play any card. There is no trump suit; the highest card of the led suit wins the trick and normally leads the next one.

Ranks run from weakest to strongest:

**Jack < Queen < King < Ace < Seven < Eight < Nine < Ten**

A normal round has four tricks. Only the fourth determines the round winner; earlier tricks determine who leads next. Losing a round normally costs one stroke (*Strich* in German). A player is eliminated at seven strokes, and the last remaining player wins the match.

The stake starts at one. On their turn, before playing a card, a player may **Knock / Klopfen** to raise it by one. The other players respond in table order:

- **Hold / Halten:** stay in the round and accept the higher stake for a loss.
- **Pass / Passen:** leave the round and receive the stake from before the raise as strokes.

If every opponent passes, the knocking player wins the round immediately. Otherwise, play resumes with that player, who must now play a card.

## Screenshots

<p align="center">
  <img src="Documentation/Screenshots/home.png" width="30%" alt="TUPPEN home screen">
  <img src="Documentation/Screenshots/game.png" width="30%" alt="TUPPEN game table">
  <img src="Documentation/Screenshots/how-to-play.png" width="30%" alt="TUPPEN how to play">
</p>

## Languages

The interface supports German and English. Settings can follow the system language or select either language explicitly.

User-facing text is maintained in Apple's [string catalog](Tuppen/Resources/Localizable.xcstrings). Additional languages can be added through the localization and language-selection setup without changing game rules. See [App presentation](Documentation/AppPresentation.md#language-and-preferences).

## Design Philosophy

The app is intentionally small and offline-first. It has no proprietary accounts, advertisements, analytics, virtual currencies, or reward systems. The goal is to make Tuppen easy to play on an iPhone while keeping the rules and character of the game at the center.

## Architecture

- `Tuppen/Domain` contains the authoritative Swift game engine, independent of SwiftUI. See [Game engine](Documentation/GameEngine.md).
- `Tuppen/AI` receives restricted player views containing only a bot's own hand and public information. `Tuppen/Application` orchestrates sessions and validates every action through the engine.
- `Tuppen/Persistence` saves versioned local checkpoints containing match state, random streams, and statistics. See [AI and persistence](Documentation/AIAndPersistence.md).
- `Tuppen/Multiplayer` binds GameKit participants to seats, runs the authoritative host session and sends private updates to each device.
- `Tuppen/Presentation` renders public state and events, with presentation pacing that keeps turns and responses sequential. See [App presentation](Documentation/AppPresentation.md).

The project uses native Apple frameworks and has no third-party dependencies. Cards are drawn in SwiftUI. The original sound effects have [documented, reproducible synthesis sources](Documentation/Sound.md).

## Requirements

- iPhone running iOS 18 or later; gameplay is portrait-oriented.
- macOS with Xcode and an iOS SDK supporting the deployment target.
- Swift 6 language mode, as configured in the project.

Debug and Release simulator builds and the non-UI test suite have been verified with **Xcode 27.0**. Compatibility with older Xcode versions has not been established; 27.0 is the tested version, not a claimed minimum.

## Building

1. Clone the repository and open `Tuppen.xcodeproj` in Xcode.
2. Select the shared **Tuppen** scheme and an iPhone simulator or device.
3. For device builds, select the **Tuppen** app target and choose your own Apple Development Team under **Signing & Capabilities**, if needed.
4. Change the bundle identifier locally if Xcode requires a unique identifier. Apply corresponding local signing overrides to the test target when testing on a device.
5. Build and run.

No third-party dependencies need to be installed. The checked-in team and bundle identifiers identify the maintainer's signing configuration; they are not credentials or secrets and may need local overrides. Keep personal signing changes out of unrelated contributions.

Real multiplayer requires [Game Center signing and matchmaking setup](Documentation/GameCenterSetup.md). Follow the [device checklist](Documentation/MultiplayerQA.md) and [privacy review](Documentation/MultiplayerPrivacy.md) before release. Local simulations use no Apple account.

To build for the simulator from the command line:

```sh
xcodebuild -project Tuppen.xcodeproj -scheme Tuppen \
  -configuration Debug -destination 'generic/platform=iOS Simulator' build
```

Use `-configuration Release` to check the release configuration.

## Testing

The Swift Testing suite covers game rules, AI legality and hidden information, persistence, statistics, application/session behavior, and presentation sequencing. Room tests use the production protocol and game engine with a deterministic in-memory transport. They cover all six table arrangements and 48 House Rules combinations.

List installed destinations, then run all non-UI tests with an available iPhone simulator ID:

```sh
xcodebuild -project Tuppen.xcodeproj -scheme Tuppen -showdestinations
xcodebuild -project Tuppen.xcodeproj -scheme Tuppen \
  -destination 'platform=iOS Simulator,id=SIMULATOR_ID' \
  -only-testing:TuppenTests test
```

Automated UI tests are intentionally not part of the project at this time. UI, accessibility interaction, sound, and haptic quality are checked manually using the [verification checklist](Documentation/AppPresentation.md#manual-verification).

## Privacy

Playing against computer opponents works offline without an account. Optional private games use Apple Game Center for authentication, matchmaking and gameplay traffic. The host processes all hands. Other participants receive their own cards and public information. See the [privacy policy](docs/privacy.md) for what leaves the device. TUPPEN has no analytics, advertising, tracking, custom backend or app-managed cloud synchronization.

The bundled [privacy manifest](Tuppen/PrivacyInfo.xcprivacy) declares app-only preference storage through `UserDefaults` using reason `CA92.1`, with no tracking or collected data.

## Roadmap

TUPPEN 1.1.0 shipped V2–V4 together. The next milestone is V5, tentatively planned for the App Store as TUPPEN 1.2.0. No separate 1.1.1 release is planned.

### V1

Polished offline Tuppen against computer opponents.

### V2 + V3

Choose one, two, or three computer opponents and Easy, Medium, or Hard difficulty in one New Game sheet. Two opponents and Medium are preselected. Medium retains the V1 approach with reduced speculative Knocks; Continue restores the saved match's configuration.

### V4

Optional [House Rules](PRODUCT_SPEC.md#v4-house-rules): maximum strokes 7 or 10, Poverty, Consecutive Knock Restriction, Four Pictures with optional bluffing, and Eight-Card-Rule. Choose these options in the expandable House Rules section of New Game. Fresh installations start with seven strokes and every optional rule off. Continue preserves the saved configuration, available from Match Information at the table. The tutorial explains the options, and Statistics includes Four Pictures and tiebreak counters. See [App presentation](Documentation/AppPresentation.md#house-rules) for the interface boundary.

### V5

The planned 1.2.0 update combines private room-code multiplayer with two completed fixes for offline play. New Game remembers the House Rules last confirmed by starting an offline match or hosting an online one, and the Consecutive Knock Restriction resets at the start of each hand. On upgrade, a valid saved match can supply the initial selection.

## Contributing

Read the [repository development guidance](AGENTS.md) and [product specification](PRODUCT_SPEC.md) before making changes.

Use English for source-code identifiers, comments, test names, and repository documentation. German and English are the current UI localizations. Keep game rules in the engine rather than SwiftUI, and include non-UI regression tests for rule changes. Useful comments are encouraged around non-obvious rules, state transitions, and architectural decisions.

Build the app and run the non-UI suite before submitting changes. Automated UI tests are intentionally not required; follow the manual verification guidance for presentation changes.

## License

TUPPEN is available under the [MIT License](LICENSE). This includes the original source code and bundled sound effects. The sounds use no external samples; their provenance is documented in [Table sound and haptics](Documentation/Sound.md#asset-origin).
