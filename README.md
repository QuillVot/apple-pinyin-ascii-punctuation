<p align="center">
  <img src="assets/pinyin-ascii.png" alt="PinyinASCII app icon" width="128" height="128">
</p>

[English](README.md) | [简体中文](README.zh-CN.md)

# apple-pinyin-ascii-punctuation

Home Manager module for PinyinASCII (`PinyinASCII.app`, command `pinyin-ascii`).

On macOS, this combines native halfwidth punctuation with ANSI US key mappings. See the [Home Manager module](apple-pinyin-ascii-punctuation.nix) and [default mappings](punctuation.nix).

Nix compiles the C program with the SDK supplied by the pinned nixpkgs toolchain; no personal SDK path is needed. PinyinASCII runs as a native background program with a macOS event tap and no menu bar item by default.

The app icon pairs a white A and straight quote on a blue rounded square. Its SVG source is embedded in the module and converted to an `.icns` file at build time with resvg and macOS `iconutil`; neither adds a runtime dependency.

## Behavior and requirements

- When enabled, the module declares Apple Pinyin's **Use Halfwidth Punctuation** setting (`usesHalfwidthPunctuation = true`) through Home Manager's `targets.darwin.defaults`. Native handling remains responsible for the other punctuation and for Pinyin composition.
- By default, only Apple Simplified Pinyin (`com.apple.inputmethod.SCIM.ITABC`) receives the eleven supplemental characters. The app checks the input source at startup, on source changes and every two seconds, without reading composition or text. New key presses pass through after leaving Simplified Pinyin.
- Backtick, backslash and double quote use the target English key position without toggling Caps Lock. Other targets retain the original key code and supply Unicode.
- Unshifted `[`, `]`, `-` and `=` always keep their original events, preserving Apple Pinyin's candidate navigation. Native input handling supplies their text when appropriate. Shifted `{`, `}` and `_` are supplemented; `+` uses native handling.
- Command, Option, Control and Fn combinations and unshifted number keys pass through. Replacements preserve timestamps and repeat values. A left click clears the spelling length estimate without reading coordinates.
- Mappings to backtick, backslash or double quote enable key-up monitoring. A successful initial conversion pairs the press with a private release using the same key code and layout flags. A failed initial conversion passes through without pairing, even if a later repeat succeeds. If release creation fails, the original release is corrected in place.
- Same-key repeats follow the current input source and modifiers. Releasing Shift while holding double quote can produce apostrophes on repeat; the final release still matches the initial press. Cross-key repeats retain the target key code. Adding Command, Option, Control or Fn suppresses only those cross-key repeats.
- After leaving Simplified Pinyin, new presses pass through and the tap pauses once the last paired key is released. Interruptions or permission loss can hide releases, so the app clears pairings and passes unmatched releases through.
- Disable the target application's smart quotes and other punctuation replacements when literal ASCII output is required; they can change text after input processing.

The private-source event construction follows the approach in [Tail Input](https://github.com/framecy/Tail-Input/blob/0a690ef8c88b79e7e49b745bdad37566e4dc0c80/Sources/TailInput/PunctuationService.swift#L150).

The default supplemental characters are:

```text
$ ^ _ { } \ ' " < > `
```

Use this full ASCII punctuation set as an interactive checklist. The converter does not rewrite every character:

```text
!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~
```

## Home Manager

Copy the module and [punctuation.nix](punctuation.nix) together next to your Home Manager configuration:

```nix
{
  imports = [ ./apple-pinyin-ascii-punctuation.nix ];
  services.apple-pinyin-ascii-punctuation.enable = true;
}
```

To customize, copy the default mapping into your configuration directory and set `services.apple-pinyin-ascii-punctuation.punctuation = import ./punctuation.nix;`. Example file:

```nix
{
  "，" = ",";
  "。" = ".";
  "“" = "\"";
  "”" = "\"";
  "·" = "`";
}
```

The source names a US ANSI key by its Pinyin punctuation, not text to search and replace. The target is one ASCII punctuation character. For example, `"，" = ";";` maps the comma key to a semicolon. Opening and closing quotes share a key and must agree, as must `¥` and `￥`. Unshifted `[]-=` are reserved for paging.

The app estimates spelling length without reading text or candidates. While this count is positive, the apostrophe passes through for `xi'an` and `chang'an`. Backspace subtracts one; zero restores punctuation mapping. Unshifted `[]-=` and plain arrow keys (including Fn and NumericPad flags) preserve the count. Space, number selection, a left click or leaving Pinyin resets it. Automatic commits or multi-character deletions can make the estimate inaccurate.

In testing, pressing Left Arrow once after `xi` moved the cursor back one syllable to the start of the composition. Repeated backspaces there deleted nothing but still reduced the count to zero. The app does not read text and cannot infer the syllable cursor position from keystrokes alone. After pressing Right Arrow to return to the end, the apostrophe may no longer separate syllables. To type `xi'an`, enter `'an` directly after `xi`. If the cursor is at the start, move it back to the end before using Backspace.

In testing, pressing `-` after `xi` could append a hyphen, but pressing `-` after paging with `=` did not. The app always passes unshifted `[]-=` through without changing the count or guessing the candidate page. If a hyphen was appended, Backspace can therefore bring the estimate to zero while spelling is still active.

While composing, keys mapped to `$ ^ _ { } < >` pass through because Apple Pinyin can swallow injected characters. This includes unshifted mappings such as `"，" = "$";`. Commit the spelling first for mapped output. During composition, each native Shift+Minus adds one underscore to the count; Backspace removes one. A custom target such as backtick still converts directly. The other six default protected combinations reset the count after passthrough.

A custom table replaces the default. Unlisted keys pass through; `{ }` disables supplemental conversions. Rebuild and activate Home Manager after edits. With an empty table the generated program sleeps without checking Accessibility or creating a tap. Native halfwidth settings still apply. Custom packages launch as before.

Alternatively, add your checkout as a local flake input, replacing the example path:

```nix
inputs.apple-pinyin-ascii-punctuation.url = "path:/absolute/path/to/apple-pinyin-ascii-punctuation";
```

Where `apple-pinyin-ascii-punctuation` is available in your flake outputs arguments, add its module to the Home Manager `modules` list:

```nix
modules = [
  apple-pinyin-ascii-punctuation.homeManagerModules.default
  { services.apple-pinyin-ascii-punctuation.enable = true; }
];
```

`enable` defaults to `false`; importing the module alone does not install or start PinyinASCII. Apply your Home Manager configuration to enable the service and declare native halfwidth punctuation. Your Home Manager version must provide `targets.darwin.defaults`.

## Build and checks

On a supported Darwin system:

```sh
nix build --no-write-lock-file
# App: ./result/Applications/PinyinASCII.app

nix flake check --no-write-lock-file
nix flake check --all-systems --no-build --no-write-lock-file
```

The first `nix flake check` command runs three checks on the current system:

- `package`: The app build tests the current mapping, shortcut and navigation-key passthrough, key-up handling and replacement-event properties.
- `module`: The repository independently checks the expected output of all 11 default key combinations and builds and tests both a custom mapping with cross-key press/release pairs and an empty mapping.
- `tools`: Builds the tools and tests their help arguments without opening the probe UI or starting keyboard monitoring.

The second `nix flake check` command evaluates all declared Darwin systems without building them. Neither check command installs or activates a Home Manager configuration.

These checks do not establish that real applications accept the replacement events, that native halfwidth punctuation is effective, or that candidate navigation and permissions work interactively.

## Permissions and service

For a nonempty mapping table, grant PinyinASCII permission in System Settings → Privacy & Security → Accessibility, or the corresponding **Device Control and Data Access** page on macOS 27. The service reconnects automatically after permission is granted.

For a stable signing identity across rebuilds, add this alongside `enable = true` in your Home Manager configuration:

```nix
services.apple-pinyin-ascii-punctuation.localSigning = true;
```

- **Enabled:** Select `~/Applications/PinyinASCII.app`. Both launchd and the CLI use this copy. Authorize it once when switching from the ad-hoc build. First activation creates a ten-year, self-signed code signing identity named `PinyinASCII Local Signing` in the login keychain on each Mac. Allow `codesign` to use it if prompted. The imported key is non-exportable and never enters the Nix store. No system trust change is needed.
- **Disabled (default):** Select the app in your Home Manager applications directory or build output. The ad-hoc signature can change on rebuild. Standalone `nix build` does not access your keychain.

Activation reuses the existing app only if its identifier, signing certificate and build source match. It verifies the replacement before installing it. If installation fails, it attempts to restore the previous app. If restoration fails, the log reports the retained `old.app` path. Check `codesign -dr - ~/Applications/PinyinASCII.app` for an identifier and `certificate leaf` instead of a bare `cdhash`. Replacing the certificate may require fresh authorization. Disabling the option leaves the local app and keychain identity in place.

If the existing `~/Applications/PinyinASCII.app` fails signature integrity or identifier verification, activation stops and leaves it in place. Check its origin, path and identifier. Once you confirm it is safe to replace, move it aside as a backup and reactivate Home Manager.

If the signing identity check fails, open the **login** keychain in Keychain Access and search for `PinyinASCII Local Signing`. The script does not automatically delete or replace identities. A new identity is created only if the certificate search succeeds with no matches. A failed search stops activation and preserves the original error. Repeated fingerprints count once regardless of case. Any malformed matching fingerprint stops activation.

- **No match:** Unlock the login keychain. Under **My Certificates**, expand the certificate and check for its matching private key. A certificate alone cannot sign.
- **Multiple matches:** Compare certificate fingerprints to identify the original signing identity. Resolve duplicates manually before activating again. Do not delete certificates or keys based on the name alone.
- **Malformed fingerprint:** Use the read-only command below to check for a 40-digit hexadecimal fingerprint in the second field of the matching row. If the output format differs, review the parser before changing any certificate.

```sh
/usr/bin/security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db"
```

The Home Manager launchd label is `org.nix-community.home.pinyin-ascii`. Its log is `~/Library/Logs/pinyin-ascii.log` and contains lifecycle messages, not typed text.

```sh
launchctl print "gui/$(id -u)/org.nix-community.home.pinyin-ascii"
tail -n 10 ~/Library/Logs/pinyin-ascii.log
```

If only the signing certificate changes, the same build may leave the launchd configuration unchanged. Compare the `pid` from `launchctl print` above before and after activation. If the old process is still running after successful activation, run the command below, then use `launchctl print` again to confirm the service is running with a new PID.

```sh
launchctl kickstart -k "gui/$(id -u)/org.nix-community.home.pinyin-ascii"
```

With a nonempty mapping table, switch to Apple Simplified Pinyin first, then check whether the event tap for the current service PID is enabled. The service logs `PinyinASCII active` only when it creates a tap. Switching back to Simplified Pinyin and reusing an existing tap produces no new entry.

Leaving Simplified Pinyin intentionally pauses the tap once no mapped releases are pending. User-input disable notifications during this pause are ignored. An unexpected disable clears the spelling estimate and key pairs and advances the next main-loop check of the current input source, Accessibility trust and port state. Consecutive interruptions on the same tap advance the check only once. A newly created tap logs its first interruption and advances the check even before receiving a normal key event. The two-second check also handles silent stops (`tap unexpectedly inactive`).

If permission is on but the tap is still not enabled, check the macOS TCC logs. Use the recovery below only if they report `Failed to match existing code requirement` for `org.nixconfig.pinyin-ascii`: the saved grant may still refer to an older ad-hoc signature. Apple explains how code requirements identify an app in [TN2206](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).

```sh
tccutil reset Accessibility org.nixconfig.pinyin-ascii
```

Confirm that the reset succeeds, then add and allow the **current installed** `PinyinASCII.app` again on the permission page. This resets only this app's Accessibility decision; it does not grant access. The service retries automatically. Before resuming tests, switch to Apple Simplified Pinyin and confirm that the event tap for the current service PID is enabled. This recovery is for a confirmed signature mismatch, not a routine update step.

Set `services.apple-pinyin-ascii-punctuation.enable = false;` and apply Home Manager to disable it.

## Diagnostic tools

```sh
nix build .#tools --no-write-lock-file
# Start without logging:
open ./result/Applications/PinyinASCIIInputProbe.app
# Or start with an explicit local test log:
./result/bin/pinyin-ascii-input-probe --log ./probe.jsonl
./result/bin/pinyin-ascii-ax-range PID
./result/bin/pinyin-ascii-event-tap-info
```

- **input-probe** provides a native input field for interactive checks. It writes no event log by default; `--log ./probe.jsonl` explicitly enables JSONL logging. The App is `./result/Applications/PinyinASCIIInputProbe.app`; its CLI is `bin/pinyin-ascii-input-probe`.
- **ax-range** queries the focused element's composition-range attributes for the supplied process ID. It is a separate read-only range diagnostic, not a text-content reader; the converter does not use it.
- **event-tap-info** enumerates tap metadata through `CGGetEventTapList`. It does not create event taps or read keystrokes.

The repository contains source and documentation images. App build outputs, local probe logs and other generated artifacts do not belong in Git.

## Interactive verification and limits

Physical validation of the installed revision is required; the checklist below is not a record of passing results.

1. Enable native halfwidth punctuation and disable application smart quotes. In both ABC and Apple Simplified Pinyin, type the full symbol set above with physical ANSI keys while no composition is active. Also check Command/Option/Control/Fn combinations, unshifted number selection, repeats and releasing Shift before key up. Pasting the symbols does not test input processing. Switch back to ABC and verify native typing again.
2. Compose `xi'an` and `chang'an`. Confirm that the apostrophe separates syllables and both words still produce normal Pinyin candidates. Also check literal single and double quotes outside composition.
3. Expand a candidate window and test each of `]`, `[`, `-` and `=` individually. For each key, compare the candidate at the same numbered position before and after; a dispatch log or a forward/back round trip alone does not prove that each key paged. Use the physical ANSI `=` key (virtual key 24), not keypad `=` (key 81) or automation that adds Shift.
4. Check shifted `{`, `}`, `_` and `+` individually, together with both quotes and the remaining supplemental symbols.
5. With `ni` pending, press grave three times. Expect literal `ni` followed by three U+0060 characters. Type `ni` again and select a Chinese candidate. Verify Caps Lock is unchanged.
6. Type `xia`, backspace and enter `'an`. Check separation after paging and a literal apostrophe after deleting all letters. Map question mark to backtick. With `ni` pending, press Shift+Slash and verify that `ni` and U+0060 commit with no marked text left. Verify Grave on both press and release during repeat, when releasing Shift first and when switching to ABC before release. With probe logging enabled, compare the `keyCode` fields of `keyDown` and `keyUp` (Grave: 50).
7. After `xi`, test each arrow followed by a separator. Repeat with two Shift+Minus presses and two backspaces before the separator. In a Telegram draft, type three backticks, `sql`, a newline, `select 1;`, another newline and three closing backticks. Use a non-sending newline shortcut and inspect the actual characters.

The converter monitors session events (`kCGSessionEventTap`). Sending a synthetic event directly to a process does not establish that it passed through this tap. Test targeted input, global session events and physical keys separately. A middle dot, ¥ or 、 from targeted input alone does not establish tap failure.

Applications may ignore event Unicode text, translate from the physical key code, or apply their own text replacements. Directed synthetic events can also behave differently from physical input. Verify separators, quotes and candidate navigation in each target application, especially Electron applications.

The converter assumes ANSI US physical key positions. Unshifted `[`, `]`, `-` and `=` remain native in every input source; their output depends on that input source and application. Native halfwidth punctuation and the supplement are separate parts of the behavior, and build checks cannot replace application-level checks.

## License and references

[MIT](LICENSE). The module also embeds the full license for copying and redistribution.

References: [Apple punctuation settings](https://support.apple.com/en-mo/guide/chinese-input-method/cim21aa5fa50/mac), [Apple candidate-window keys](https://support.apple.com/zh-hans/guide/chinese-input-method/cim12992/104/mac/27), [CGEvent Unicode behavior](https://developer.apple.com/documentation/coregraphics/cgevent/keyboardsetunicodestring(stringlength:unicodestring:)), [Nix manual](https://nix.dev/manual/nix/latest/).
