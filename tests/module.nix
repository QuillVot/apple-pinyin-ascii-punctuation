# SPDX-License-Identifier: MIT
{
  pkgs,
  homeManagerConfiguration,
  module,
}:
let
  evaluate =
    modules:
    homeManagerConfiguration {
      inherit pkgs;
      modules = [
        {
          home.username = "fixture";
          home.homeDirectory = "/Users/fixture";
          home.stateVersion = "26.05";
        }
      ]
      ++ modules;
    };
  baseline = evaluate [ ];
  disabled = evaluate [ module ];
  enabled = evaluate [
    module
    { services.apple-pinyin-ascii-punctuation.enable = true; }
  ];
  signed = evaluate [
    module
    {
      services.apple-pinyin-ascii-punctuation = {
        enable = true;
        localSigning = true;
      };
    }
  ];
  signedAgent = signed.config.launchd.agents.pinyin-ascii;
  agent = enabled.config.launchd.agents.pinyin-ascii;
  package = enabled.config.services.apple-pinyin-ascii-punctuation.package;
in
# Importing the module alone must not install or start the converter.
assert !disabled.config.services.apple-pinyin-ascii-punctuation.enable;
assert map toString disabled.config.home.packages == map toString baseline.config.home.packages;
assert disabled.config.launchd.agents == baseline.config.launchd.agents;
assert disabled.config.targets.darwin.defaults == baseline.config.targets.darwin.defaults;

# Default mode runs the original package without accessing the keychain.
assert
  enabled.config.targets.darwin.defaults."com.apple.inputmethod.CoreChineseEngineFramework".usesHalfwidthPunctuation;
assert !enabled.config.services.apple-pinyin-ascii-punctuation.localSigning;
assert !(enabled.config.home.activation ? signPinyinASCII);
assert agent.enable;
assert builtins.elem package enabled.config.home.packages;
assert agent.config.Label == "org.nix-community.home.pinyin-ascii";
assert
  agent.config.ProgramArguments == [
    "${package}/Applications/PinyinASCII.app/Contents/MacOS/pinyin-ascii"
  ];
assert agent.config.StandardErrorPath == "/Users/fixture/Library/Logs/pinyin-ascii.log";
assert agent.config.RunAtLoad && agent.config.KeepAlive;
assert agent.config.ThrottleInterval == 10;

# Local signing deploys a separate app and reloads launchd on build changes.
assert signedAgent.enable;
assert signedAgent.config.Label == agent.config.Label;
assert signed.config.home.activation ? signPinyinASCII;
assert
  signedAgent.config.ProgramArguments == [
    "/Users/fixture/Applications/PinyinASCII.app/Contents/MacOS/pinyin-ascii"
  ];
assert signedAgent.config.EnvironmentVariables.PINYIN_ASCII_BUILD == toString package;
assert !(builtins.elem package signed.config.home.packages);

pkgs.runCommand "pinyin-ascii-module-check" { } ''
  touch "$out"
''
