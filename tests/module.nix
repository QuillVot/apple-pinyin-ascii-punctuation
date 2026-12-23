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
  withMapping =
    punctuation:
    (evaluate [
      module
      {
        services.apple-pinyin-ascii-punctuation = {
          enable = true;
          inherit punctuation;
        };
      }
    ]).config.services.apple-pinyin-ascii-punctuation;
  custom = withMapping {
    "？" = "`";
    "！" = "\\";
    "：" = "\"";
    "·" = "!";
    "，" = "$";
    "——" = "`";
    "‘" = "'";
  };
  empty = withMapping { };
  validMapping =
    value: (builtins.tryEval (builtins.deepSeq (withMapping value).punctuation true)).success;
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

# Independent fixture: a missing or changed default must fail before C generation.
assert
  enabled.config.services.apple-pinyin-ascii-punctuation.punctuation == {
    "¥" = "$";
    "……" = "^";
    "——" = "_";
    "「" = "{";
    "」" = "}";
    "、" = "\\";
    "‘" = "'";
    "’" = "'";
    "“" = "\"";
    "”" = "\"";
    "《" = "<";
    "》" = ">";
    "·" = "`";
  };

# User mappings replace the default table; aliases must share one target.
assert
  custom.punctuation == {
    "？" = "`";
    "！" = "\\";
    "：" = "\"";
    "·" = "!";
    "，" = "$";
    "——" = "`";
    "‘" = "'";
  };
assert empty.punctuation == { };
assert validMapping {
  "‘" = "'";
  "’" = "'";
};
assert
  !(validMapping {
    "“" = "'";
    "”" = "\"";
  });
assert !(validMapping { "【" = "["; });
assert !(validMapping { "[" = "["; });
assert !(validMapping { "。" = ".."; });
assert custom.package != package && empty.package != custom.package;
pkgs.runCommandCC "pinyin-ascii-module-check"
  {
    mappingPackages = [
      custom.package
      empty.package
    ];
  }
  ''
    checkFixture() {
      $CC -O2 -Wall -Wextra -Werror -DTEST "-DTEST_REPOSITORY_$1" \
        -framework ApplicationServices -framework Carbon "$2" -o policy-test
      ./policy-test
    }
    checkFixture DEFAULTS ${package.src}
    checkFixture CUSTOM ${custom.package.src}
    checkFixture EMPTY ${empty.package.src}
    touch "$out"
  ''
