# SPDX-License-Identifier: MIT
# Copyright (c) 2026 PinyinASCII contributors
#
# Home Manager 模块：Apple 拼音原生半角标点 + 简体拼音 ANSI 键位补充转换。
# 用法：imports = [ ./apple-pinyin-ascii-punctuation.nix ];
#       services.apple-pinyin-ascii-punctuation.enable = true;
# 需要 macOS 的辅助功能授权；仅检查输入源，不读取正文或组词范围。
# 普通 []-= 始终原样通过；按美式物理键位补充原生遗漏的符号。
{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.services.apple-pinyin-ascii-punctuation;
  sourceApp = "${cfg.package}/Applications/PinyinASCII.app";
  signedApp = "${config.home.homeDirectory}/Applications/PinyinASCII.app";
  runtimeApp = if cfg.localSigning then signedApp else sourceApp;
  executable = "${runtimeApp}/Contents/MacOS/pinyin-ascii";
  launcher = pkgs.writeShellScriptBin "pinyin-ascii" ''
    exec ${lib.escapeShellArg executable} "$@"
  '';

  # 仅在登录用户的激活阶段签名；构建沙箱和 Nix store 不接触私钥。
  installSigned = pkgs.writeShellScript "install-pinyin-ascii" ''
    set -euo pipefail
    umask 077
    identity='PinyinASCII Local Signing'
    keychain="$HOME/Library/Keychains/login.keychain-db"
    sourceApp=${lib.escapeShellArg sourceApp}
    target=${lib.escapeShellArg signedApp}
    marker=Contents/Resources/nix-source
    identifier='identifier "org.nixconfig.pinyin-ascii"'

    ensure_signing_identity() {
      # -a 枚举结束时将 errSecItemNotFound 转为成功；查询失败由 set -e 原样终止。
      certificates=$(/usr/bin/security find-certificate -a -c "$identity" "$keychain")
      if [ -z "$certificates" ]; then
        /bin/cat > "$work/openssl.cnf" <<EOF
    [req]
    prompt = no
    distinguished_name = dn
    x509_extensions = signing
    [dn]
    CN = $identity
    [signing]
    basicConstraints = critical,CA:false
    keyUsage = critical,digitalSignature
    extendedKeyUsage = critical,codeSigning
    EOF
        /usr/bin/openssl req -new -x509 -newkey rsa:3072 -nodes -sha256 -days 3650 \
          -config "$work/openssl.cnf" -keyout "$work/key" -out "$work/cert"
        /bin/cat "$work/key" "$work/cert" > "$work/signing.pem"
        /usr/bin/security import "$work/signing.pem" -f pemseq -k "$keychain" \
          -x -T /usr/bin/codesign
        /bin/rm "$work/key" "$work/signing.pem"
      fi

      # 自签名身份不在系统信任链中；按完整名称选取唯一证书和私钥对。
      identities=$(/usr/bin/security find-identity -p codesigning "$keychain")
      fingerprint=$(printf '%s\n' "$identities" |
        /usr/bin/awk -v name="\"$identity\"" '
          index($0, name) {
            if (length($2) != 40 || $2 ~ /[^[:xdigit:]]/) {
              malformed = 1
              next
            }
            fingerprint = toupper($2)
            if (!seen[fingerprint]++) count++
          }
          END {
            if (malformed)
              message = "Malformed fingerprint. Check the login keychain find-identity output for a 40-digit hexadecimal fingerprint."
            else if (!count)
              message = "No matching identity. Unlock the login keychain and check that the certificate has its matching private key."
            else if (count > 1)
              message = "Multiple matching identities. Compare certificate fingerprints in the login keychain and resolve duplicate identities before retrying."
            else {
              print fingerprint
              exit 0
            }
            print "PinyinASCII: " name ": " message > "/dev/stderr"
            exit 1
          }')
      requirement="$identifier and certificate leaf = H\"$fingerprint\""
    }

    sign_application() {
      /usr/bin/ditto "$sourceApp" "$app"
      /bin/chmod -R u+w "$app"
      printf '%s\n' "$sourceApp" > "$app/$marker"
      /usr/bin/codesign --force --timestamp=none --sign "$fingerprint" \
        --keychain "$keychain" "$app"
      /usr/bin/codesign --verify --strict -R="$requirement" "$app"
    }

    cleanup() {
      # 恢复失败时保留整个工作目录，避免清理掉唯一的旧副本。
      if [ -d "$backup" ] && [ "$installed" = no ]; then
        if [ -e "$target" ] || ! /bin/mv "$backup" "$target"; then
          echo "PinyinASCII backup retained at $backup" >&2
          return 1
        fi
      fi
      /bin/rm -rf "$work"
    }

    install_application() {
      if [ -e "$target" ]; then
        if ! /usr/bin/codesign --verify --strict -R="$identifier" "$target"; then
          echo "PinyinASCII: refusing to overwrite $target: signature or identifier verification failed." >&2
          echo "Check its origin and identity, then move it aside as a backup before reactivating." >&2
          exit 1
        fi
        if [ -f "$target/$marker" ] && [ "$(/bin/cat "$target/$marker")" = "$sourceApp" ] &&
          /usr/bin/codesign --verify --strict -R="$requirement" "$target"; then
          return
        fi
      fi

      sign_application
      if [ -e "$target" ]; then
        /bin/mv "$target" "$backup"
      fi
      /bin/mv "$app" "$target"
      installed=yes
    }

    /bin/mkdir -p "$HOME/Applications"
    work=$(/usr/bin/mktemp -d "$HOME/Applications/.pinyin-ascii.XXXXXXXX")
    app="$work/PinyinASCII.app"
    backup="$work/old.app"
    installed=no
    trap cleanup EXIT
    ensure_signing_identity
    install_application
  '';

  # 完整许可随单个模块、生成的 C 源码和 App 一起分发，不改变导入方仓库的许可。
  licenseText = ''
    MIT License

    Copyright (c) 2026 PinyinASCII contributors

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
  '';
  # ANSI 键帽：下标 0 为普通键，1 为 Shift。空格占位，不开放数字选词和候选翻页键。
  keyCaps = {
    "1" = " !";
    "2" = " @";
    "3" = " #";
    "4" = " $";
    "5" = " %";
    "6" = " ^";
    "7" = " &";
    "8" = " *";
    "9" = " (";
    "0" = " )";
    Minus = " _";
    Equal = " +";
    LeftBracket = " {";
    RightBracket = " }";
    Backslash = "\\|";
    Quote = "'\"";
    Comma = ",<";
    Period = ".>";
    Grave = "`~";
    Semicolon = ";:";
    Slash = "/?";
  };
  symbols = lib.remove " " (lib.stringToCharacters (lib.concatStrings (lib.attrValues keyCaps)));
  # 左侧是键位标签，不读取已输入的文本。左右引号和同键异体符号共用一条规则。
  aliases = {
    "！" = "!";
    "＠" = "@";
    "＃" = "#";
    "¥" = "$";
    "￥" = "$";
    "％" = "%";
    "……" = "^";
    "＆" = "&";
    "＊" = "*";
    "（" = "(";
    "）" = ")";
    "——" = "_";
    "＋" = "+";
    "「" = "{";
    "」" = "}";
    "、" = "\\";
    "｜" = "|";
    "‘" = "'";
    "’" = "'";
    "“" = "\"";
    "”" = "\"";
    "，" = ",";
    "。" = ".";
    "《" = "<";
    "》" = ">";
    "·" = "`";
    "～" = "~";
    "；" = ";";
    "：" = ":";
    "／" = "/";
    "？" = "?";
  };
  # 构建时将同一物理键的配置合并，避免遍历顺序决定输出。
  groupKeys = lib.groupBy (name: aliases.${name} or name);
  byKey = groupKeys (builtins.attrNames cfg.punctuation);
  action =
    char:
    if builtins.hasAttr char byKey then
      toString (lib.strings.charToInt cfg.punctuation.${builtins.head byKey.${char}})
    else
      "0";
  keyMap = lib.mapAttrsToList (
    key: caps:
    "[kVK_ANSI_${key}] = { ${lib.concatMapStringsSep ", " action (lib.stringToCharacters caps)} },"
  ) keyCaps;
  source = pkgs.writeText "pinyin-ascii.c" ''
    /*
    ${licenseText}
    */
    #include <ApplicationServices/ApplicationServices.h>
    #include <Carbon/Carbon.h>
    #include <assert.h>
    #include <stdio.h>
    #include <string.h>
    #include <unistd.h>

    /* 表项为目标 ASCII 码，未配置的按键为 0。 */
    enum { KEYCODE_COUNT = 128 };
    static const unsigned char actions[KEYCODE_COUNT][2] = {
      ${lib.concatStringsSep "\n" keyMap}
    };

    static const CGEventFlags shortcuts = kCGEventFlagMaskCommand | kCGEventFlagMaskControl |
                                          kCGEventFlagMaskAlternate | kCGEventFlagMaskSecondaryFn;
    static const bool letterKeys[KEYCODE_COUNT] = {
      ${lib.concatMapStringsSep ", " (letter: "[kVK_ANSI_${letter}] = true") (
        lib.stringToCharacters "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
      )}
    };

    static UniChar keyAction(unsigned key, CGEventFlags flags) {
      if (key >= KEYCODE_COUNT || (flags & shortcuts)) return 0;
      return actions[key][(flags & kCGEventFlagMaskShift) != 0];
    }

    typedef struct {
      CGKeyCode key;
      CGEventFlags flags;
    } OutputLayout;

    static OutputLayout outputLayout(CGKeyCode key, UniChar value) {
      switch (value) {
        case '`': return (OutputLayout){ kVK_ANSI_Grave, kCGEventFlagMaskAlphaShift };
        case '\\': return (OutputLayout){ kVK_ANSI_Backslash, kCGEventFlagMaskAlphaShift };
        case '"': return (OutputLayout){ kVK_ANSI_Quote, kCGEventFlagMaskAlphaShift | kCGEventFlagMaskShift };
        default: return (OutputLayout){ key, 0 };
      }
    }

    /* 空表不监听；英文布局的同键和跨键都需要接收抬键。 */
    static CGEventMask keyboardMask(void) {
      CGEventMask mask = 0;
      for (unsigned key = 0; key < KEYCODE_COUNT; key++) {
        for (unsigned shift = 0; shift < 2; shift++) {
          UniChar value = actions[key][shift];
          if (!value) continue;
          mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventLeftMouseDown);
          if (outputLayout(key, value).flags) return mask | CGEventMaskBit(kCGEventKeyUp);
        }
      }
      return mask;
    }

    #ifdef TEST
    static bool failEventCreation;
    #endif

    /* 使用独立私有事件源，而不是复制原事件的路由及输入法元数据。
       组词中的反引号、反斜杠和双引号可由英文键位直接输出，避免注入字符被吞。
       该路径参考 Tail Input；定向合成输入与实体键盘仍需分别验证。 */
    static CGEventRef eventWithSymbol(CGEventRef original, OutputLayout layout, UniChar value) {
      #ifdef TEST
      if (failEventCreation) return NULL;
      #endif
      CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
      if (!source) return NULL;
      CGEventRef result = CGEventCreateKeyboardEvent(source, layout.key, CGEventGetType(original) == kCGEventKeyDown);
      CFRelease(source);
      if (result) {
        if (layout.flags) {
          CGEventSetFlags(result, layout.flags);
        } else {
          CGEventKeyboardSetUnicodeString(result, 1, &value);
          CGEventSetFlags(result, 0);
        }
        CGEventSetTimestamp(result, CGEventGetTimestamp(original));
        CGEventSetIntegerValueField(result, kCGKeyboardEventAutorepeat,
          CGEventGetIntegerValueField(original, kCGKeyboardEventAutorepeat));
      }
      return result;
    }

    static CFMachPortRef eventTap;
    static CFRunLoopTimerRef retry;
    /* 主动暂停前先标记，避免把系统回送的禁用通知当成异常。 */
    static bool paused;
    static bool interruptionReported;
    /* 输入源通知与按键回调在主运行循环处理，避免逐键查询输入法。 */
    static bool pinyinActive;
    /* 估算连续拼音长度（含分音符），不保存输入内容。 */
    static unsigned spellingLength;
    /* 只记录已成功改键且尚未释放的布局字符，切源不丢弃配对。 */
    static unsigned char held[KEYCODE_COUNT];

    static bool tapNeeded(void) {
      if (pinyinActive) return true;
      for (unsigned i = 0; i < KEYCODE_COUNT; i++)
        if (held[i]) return true;
      return false;
    }

    static void resetKeyboard(void) {
      spellingLength = 0;
      memset(held, 0, sizeof held);
    }

    static void selectInputSource(CFStringRef sourceID) {
      pinyinActive = sourceID && CFEqual(sourceID, CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      if (!pinyinActive) spellingLength = 0;
    }

    /* 新端口独立处理首次中断，复用旧端口时保留连续中断抑制。 */
    static void beginTapLifecycle(void) {
      paused = false;
      interruptionReported = false;
    }

    static void pauseTap(void) {
      paused = true;
      if (eventTap) CGEventTapEnable(eventTap, false);
    }

    /* 只在主循环复核后操作端口。静默停用也可能漏掉抬键。 */
    typedef enum { KeepTap, PauseTap, EnableTap, DropTap } TapAction;

    static TapAction reconcileTap(bool trusted, bool valid, bool enabled) {
      if (!trusted || !valid) {
        resetKeyboard();
        return DropTap;
      }
      if (!enabled && !paused) {
        resetKeyboard();
        if (!interruptionReported) fputs("PinyinASCII tap unexpectedly inactive\n", stderr);
        interruptionReported = true;
      }
      if (!tapNeeded()) {
        paused = true;
        interruptionReported = false;
        return enabled ? PauseTap : KeepTap;
      }
      paused = false;
      return enabled ? KeepTap : EnableTap;
    }

    #ifndef TEST
    static void updateEventTap(CFRunLoopTimerRef timer, void *context);

    static void refreshInputSource(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                   const void *object, CFDictionaryRef info) {
      (void)center;
      (void)observer;
      (void)name;
      (void)object;
      (void)info;
      updateEventTap(NULL, NULL);
    }
    #endif

    /* 首次按下创建失败时放行；已配对的布局事件创建失败时原地修正。 */
    static CGEventRef handleKeyboardEvent(CGEventTapProxy proxy, CGEventType type,
                                          CGEventRef event, void *context) {
      (void)proxy;
      (void)context;
      if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (paused && type == kCGEventTapDisabledByUserInput) return event;
        resetKeyboard();
        /* 连续禁用只提前一次定时检查，收到正常事件后才允许再次提前。 */
        if (!interruptionReported) {
          fputs(type == kCGEventTapDisabledByTimeout ? "PinyinASCII tap timeout\n" :
                "PinyinASCII tap disabled by user input\n", stderr);
          interruptionReported = true;
          if (retry) CFRunLoopTimerSetNextFireDate(retry, CFAbsoluteTimeGetCurrent());
        }
        return event;
      }
      interruptionReported = false;
      if (type == kCGEventLeftMouseDown) {
        spellingLength = 0;
        return event;
      }
      if (type != kCGEventKeyDown && type != kCGEventKeyUp) return event;
      unsigned key = (unsigned)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
      if (key >= KEYCODE_COUNT) return event;
      bool repeat = CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat);
      CGEventFlags flags = CGEventGetFlags(event);
      if (held[key]) {
        UniChar target = held[key];
        OutputLayout layout = outputLayout(key, target);
        bool lockedRepeat = type == kCGEventKeyDown && repeat && layout.key != key;
        if (type == kCGEventKeyUp || !repeat) {
          /* 新按下也结束漏收抬键的旧配对。 */
          held[key] = 0;
          if (!tapNeeded()) pauseTap();
        }
        /* 同键重复继续走实时修饰键和输入源规则，不覆盖首次按下的配对。 */
        if (lockedRepeat || type == kCGEventKeyUp) {
          if (lockedRepeat) {
            if (flags & shortcuts) return NULL;
            spellingLength = 0;
          }
          CGEventRef paired = eventWithSymbol(event, layout, target);
          if (paired) return paired;
          CGEventSetFlags(event, layout.flags);
          CGEventSetIntegerValueField(event, kCGKeyboardEventKeycode, layout.key);
          return event;
        }
      }
      if (type == kCGEventKeyUp || !pinyinActive) return event;
      /* 方向键可自带 Fn 和 NumericPad；真正的组合键仍按快捷键处理。 */
      if ((key == kVK_LeftArrow || key == kVK_RightArrow ||
           key == kVK_UpArrow || key == kVK_DownArrow) &&
          !(flags & ((shortcuts & ~kCGEventFlagMaskSecondaryFn) |
                     kCGEventFlagMaskShift | kCGEventFlagMaskAlphaShift))) return event;
      if (flags & (shortcuts | kCGEventFlagMaskAlphaShift)) {
        spellingLength = 0;
      } else if (!(flags & kCGEventFlagMaskShift)) {
        if (letterKeys[key]) {
          spellingLength++;
          return event;
        }
        if (key == kVK_Delete) {
          if (spellingLength) spellingLength--;
          return event;
        }
        if (key == kVK_ANSI_LeftBracket || key == kVK_ANSI_RightBracket ||
            key == kVK_ANSI_Minus || key == kVK_ANSI_Equal) return event;
        if (spellingLength && key == kVK_ANSI_Quote) {
          spellingLength++;
          return event;
        }
      }
      UniChar value = keyAction(key, flags);
      if (spellingLength && value && strchr("$^_{}<>", value)) value = 0;
      OutputLayout layout = outputLayout(key, value);
      bool crossKey = layout.key != key;
      CGEventRef result = NULL;
      if (value && !(repeat && crossKey)) result = eventWithSymbol(event, layout, value);

      /* 按实际放行的实体键计数，包括创建失败和未配对的跨键重复。 */
      if (spellingLength && !result && key == kVK_ANSI_Minus && (flags & kCGEventFlagMaskShift))
        spellingLength++;
      else
        spellingLength = 0;
      if (result && !repeat && layout.flags) held[key] = value;
      return result ? result : event;
    }

    #ifdef TEST
    /* 独立于生产映射，按下、重复和释放共用同一组预期。 */
    static OutputLayout expectedLayout(CGKeyCode key, UniChar value) {
      if (value == '`') return (OutputLayout){ kVK_ANSI_Grave, kCGEventFlagMaskAlphaShift };
      if (value == '\\') return (OutputLayout){ kVK_ANSI_Backslash, kCGEventFlagMaskAlphaShift };
      if (value == '"') return (OutputLayout){ kVK_ANSI_Quote, kCGEventFlagMaskAlphaShift | kCGEventFlagMaskShift };
      return (OutputLayout){ key, 0 };
    }

    /* 测真实回调的对象身份和字节内容；透传不能悄悄改成内容相同的新事件。 */
    static void checkKeyEvent(CGEventType type, CGKeyCode key, CGEventFlags flags, bool repeat, UniChar expected) {
      CGEventRef original = CGEventCreateKeyboardEvent(NULL, key, type == kCGEventKeyDown);
      assert(original);
      CGEventSetFlags(original, flags);
      CGEventSetTimestamp(original, 123456);
      CGEventSetIntegerValueField(original, kCGKeyboardEventAutorepeat, repeat);
      CGEventSetIntegerValueField(original, kCGEventSourceUserData, 0x50494e59);
      CFDataRef before = CGEventCreateData(NULL, original);
      assert(before);
      CGEventRef result = handleKeyboardEvent(NULL, type, original, NULL);
      if (expected) {
        UniChar value = 0;
        UniCharCount length = 0;
        assert(result && result != original);
        assert(CGEventGetType(result) == type);
        OutputLayout layout = expectedLayout(key, expected);
        assert(CGEventGetFlags(result) == layout.flags);
        if (!layout.flags) {
          CGEventKeyboardGetUnicodeString(result, 1, &length, &value);
          assert(length == 1 && value == expected);
        }
        assert(CGEventGetIntegerValueField(result, kCGKeyboardEventKeycode) == layout.key);
        assert(CGEventGetTimestamp(result) == CGEventGetTimestamp(original));
        assert(CGEventGetIntegerValueField(result, kCGKeyboardEventAutorepeat) == repeat);
        assert(CGEventGetIntegerValueField(result, kCGEventSourceUserData) == 0);
        int64_t state = CGEventGetIntegerValueField(result, kCGEventSourceStateID);
        assert(state != kCGEventSourceStateCombinedSessionState && state != kCGEventSourceStateHIDSystemState);
        CFRelease(result);
      } else assert(result == original);
      CFDataRef after = CGEventCreateData(NULL, original);
      assert(after && CFEqual(before, after));
      CFRelease(after);
      CFRelease(before);
      CFRelease(original);
    }

    static void checkRelease(CGKeyCode key, UniChar value) {
      bool paired = expectedLayout(key, value).flags != 0;
      checkKeyEvent(kCGEventKeyUp, key, 0, false, paired ? value : 0);
      if (paired) checkKeyEvent(kCGEventKeyUp, key, 0, false, 0);
    }

    static void checkStroke(CGKeyCode key, CGEventFlags flags, UniChar expected) {
      checkKeyEvent(kCGEventKeyDown, key, flags, false, expected);
      checkRelease(key, expected);
    }

    int main(void) {
      /* 默认表逐键检查实际回调输出，不从别名或生成表推导预期值。 */
      #ifdef TEST_REPOSITORY_DEFAULTS
      assert(keyboardMask());
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      checkStroke(kVK_ANSI_4, kCGEventFlagMaskShift, '$');
      checkStroke(kVK_ANSI_6, kCGEventFlagMaskShift, '^');
      checkStroke(kVK_ANSI_Minus, kCGEventFlagMaskShift, '_');
      checkStroke(kVK_ANSI_LeftBracket, kCGEventFlagMaskShift, '{');
      checkStroke(kVK_ANSI_RightBracket, kCGEventFlagMaskShift, '}');
      checkStroke(kVK_ANSI_Backslash, 0, '\\');
      checkStroke(kVK_ANSI_Quote, 0, 0x27);
      checkStroke(kVK_ANSI_Quote, kCGEventFlagMaskShift, '"');
      checkStroke(kVK_ANSI_Comma, kCGEventFlagMaskShift, '<');
      checkStroke(kVK_ANSI_Period, kCGEventFlagMaskShift, '>');
      checkStroke(kVK_ANSI_Grave, 0, '`');
      #elif defined(TEST_REPOSITORY_CUSTOM)
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      const struct { CGKeyCode key; UniChar target; } crossKeys[] = {
        { kVK_ANSI_Slash, '`' }, { kVK_ANSI_Minus, '`' }, { kVK_ANSI_1, '\\' }, { kVK_ANSI_Semicolon, '"' }
      };
      for (unsigned i = 0; i < sizeof crossKeys / sizeof *crossKeys; i++) {
        CGKeyCode key = crossKeys[i].key;
        UniChar target = crossKeys[i].target;
        failEventCreation = true;
        checkStroke(key, kCGEventFlagMaskShift, 0);
        failEventCreation = false;
        checkKeyEvent(kCGEventKeyDown, key, kCGEventFlagMaskShift, false, target);
        checkKeyEvent(kCGEventKeyDown, key, 0, true, target);
        checkRelease(key, target);
      }
      /* xi 后首次改键失败，随后的裸重复也按原生下划线处理。 */
      checkStroke(kVK_ANSI_X, 0, 0);
      checkStroke(kVK_ANSI_I, 0, 0);
      failEventCreation = true;
      checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Minus, kCGEventFlagMaskShift, false, 0);
      failEventCreation = false;
      assert(spellingLength == 3 && !held[kVK_ANSI_Minus]);
      checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Minus, kCGEventFlagMaskShift, true, 0);
      checkRelease(kVK_ANSI_Minus, 0);
      assert(spellingLength == 4);
      checkStroke(kVK_Delete, 0, 0);
      checkStroke(kVK_Delete, 0, 0);
      assert(spellingLength == 2);
      checkStroke(kVK_ANSI_Quote, 0, 0);
      assert(spellingLength == 3);
      checkStroke(kVK_Space, 0, 0);
      checkStroke(kVK_ANSI_Quote, 0, 0x27);
      checkStroke(kVK_ANSI_Grave, 0, '!');
      checkStroke(kVK_ANSI_Comma, 0, '$');
      #elif defined(TEST_REPOSITORY_EMPTY)
      assert(!keyboardMask());
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      for (unsigned key = 0; key < KEYCODE_COUNT; key++) {
        checkStroke(key, 0, 0);
        checkStroke(key, kCGEventFlagMaskShift, 0);
      }
      #endif
      const struct { CGKeyCode key; bool shift; UniChar value; } cases[] = {
        { kVK_ANSI_4, true, ${action "$"} }, { kVK_ANSI_6, true, ${action "^"} },
        { kVK_ANSI_Minus, true, ${action "_"} }, { kVK_ANSI_LeftBracket, true, ${action "{"} },
        { kVK_ANSI_RightBracket, true, ${action "}"} }, { kVK_ANSI_Backslash, false, ${action "\\"} },
        { kVK_ANSI_Quote, false, ${action "'"} }, { kVK_ANSI_Quote, true, ${action "\""} },
        { kVK_ANSI_Comma, true, ${action "<"} }, { kVK_ANSI_Period, true, ${action ">"} },
        { kVK_ANSI_Grave, false, ${action "`"} }, { kVK_ANSI_Slash, true, ${action "?"} },
        { kVK_ANSI_LeftBracket, false, 0 }, { kVK_ANSI_RightBracket, false, 0 },
        { kVK_ANSI_Minus, false, 0 }, { kVK_ANSI_Equal, false, 0 }
      };
      for (unsigned i = 0; i < sizeof cases / sizeof *cases; i++)
        assert(actions[cases[i].key][cases[i].shift] == cases[i].value);
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      const CGEventFlags modifiers[] = { kCGEventFlagMaskCommand, kCGEventFlagMaskControl,
                                         kCGEventFlagMaskAlternate, kCGEventFlagMaskSecondaryFn };
      bool needsRelease = false;
      for (unsigned key = 0; key <= KEYCODE_COUNT; key++) {
        for (unsigned shift = 0; shift < 2; shift++) {
          UniChar expected = key < KEYCODE_COUNT ? actions[key][shift] : 0;
          CGEventFlags flags = shift ? kCGEventFlagMaskShift : 0;
          assert(keyAction(key, flags) == expected);
          checkKeyEvent(kCGEventKeyDown, key, flags, false, expected);
          checkKeyEvent(kCGEventKeyDown, key, flags, true, expected);
          OutputLayout layout = expectedLayout(key, expected);
          if (layout.flags) needsRelease = true;
          if (layout.key != key) {
            checkStroke(kVK_ANSI_X, 0, 0);
            assert(spellingLength == 1);
            checkKeyEvent(kCGEventKeyDown, key, flags, true, expected);
            assert(!spellingLength);
            /* 故意使用与目标相反的 Shift 状态，验证创建失败时仍保持英文布局。 */
            CGEventRef repeat = CGEventCreateKeyboardEvent(NULL, key, true);
            assert(repeat);
            CGEventSetFlags(repeat, expected == '"' ? 0 : kCGEventFlagMaskShift);
            CGEventSetIntegerValueField(repeat, kCGKeyboardEventAutorepeat, 1);
            CGEventFlags originalFlags = CGEventGetFlags(repeat);
            for (unsigned i = 0; i < sizeof modifiers / sizeof *modifiers; i++) {
              checkStroke(kVK_ANSI_I, 0, 0);
              CGEventSetFlags(repeat, modifiers[i]);
              assert(!handleKeyboardEvent(NULL, kCGEventKeyDown, repeat, NULL));
              assert(spellingLength == 1 && held[key] == expected);
              checkStroke(kVK_ANSI_A, modifiers[i], 0);
            }
            checkStroke(kVK_ANSI_X, 0, 0);
            assert(spellingLength == 1);
            CGEventSetFlags(repeat, originalFlags);
            failEventCreation = true;
            assert(handleKeyboardEvent(NULL, kCGEventKeyDown, repeat, NULL) == repeat);
            failEventCreation = false;
            assert(!spellingLength);
            assert(CGEventGetFlags(repeat) == layout.flags);
            assert(CGEventGetIntegerValueField(repeat, kCGKeyboardEventKeycode) == layout.key);
            CFRelease(repeat);
          }
          if (layout.flags && layout.key == key) {
            for (unsigned i = 0; i < sizeof modifiers / sizeof *modifiers; i++)
              checkKeyEvent(kCGEventKeyDown, key, flags | modifiers[i], true, 0);
            selectInputSource(CFSTR("com.apple.keylayout.ABC"));
            assert(tapNeeded());
            checkKeyEvent(kCGEventKeyDown, key, flags, true, 0);
            checkStroke(kVK_ANSI_A, 0, 0);
            checkRelease(key, expected);
            assert(!tapNeeded());
            selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
          } else {
            checkRelease(key, expected);
          }
          if (layout.flags) {
            /* 首次失败后重复不能补建配对；抬键失败仍只释放一次。 */
            failEventCreation = true;
            checkKeyEvent(kCGEventKeyDown, key, flags, false, 0);
            failEventCreation = false;
            checkKeyEvent(kCGEventKeyDown, key, flags, true, layout.key == key ? expected : 0);
            checkRelease(key, 0);
            checkKeyEvent(kCGEventKeyDown, key, flags, false, expected);
            CGEventRef up = CGEventCreateKeyboardEvent(NULL, key, false);
            assert(up);
            CGEventSetFlags(up, 0);
            failEventCreation = true;
            assert(handleKeyboardEvent(NULL, kCGEventKeyUp, up, NULL) == up);
            failEventCreation = false;
            assert(CGEventGetFlags(up) == layout.flags);
            assert(CGEventGetIntegerValueField(up, kCGKeyboardEventKeycode) == layout.key);
            CFRelease(up);
            checkRelease(key, 0);
          }
          for (unsigned i = 0; i < sizeof modifiers / sizeof *modifiers; i++) {
            checkKeyEvent(kCGEventKeyDown, key, flags | modifiers[i], false, 0);
            checkKeyEvent(kCGEventKeyUp, key, flags | modifiers[i], false, 0);
          }
        }
      }
      assert(!!(keyboardMask() & CGEventMaskBit(kCGEventKeyUp)) == needsRelease);
      /* 分音依赖原按键；定时刷新同一输入源不能打断，选词或点击后恢复映射。 */
      checkStroke(kVK_ANSI_I, 0, 0);
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      checkStroke(kVK_ANSI_Quote, 0, 0);
      checkStroke(kVK_ANSI_N, 0, 0);
      checkStroke(kVK_Space, 0, 0);
      checkStroke(kVK_ANSI_Quote, 0, ${action "'"});
      checkStroke(kVK_ANSI_N, 0, 0);
      handleKeyboardEvent(NULL, kCGEventLeftMouseDown, NULL, NULL);
      checkStroke(kVK_ANSI_Quote, 0, ${action "'"});
      CGKeyCode pages[] = { kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket, kVK_ANSI_Minus, kVK_ANSI_Equal,
                            kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow };
      for (unsigned i = 0; i < sizeof pages / sizeof *pages; i++) {
        checkStroke(kVK_ANSI_X, 0, 0);
        checkStroke(kVK_ANSI_I, 0, 0);
        checkStroke(kVK_ANSI_A, 0, 0);
        checkStroke(kVK_Delete, 0, 0);
        checkStroke(pages[i], 0, 0);
        assert(spellingLength == 2);
        if (i >= 4) {
          checkStroke(pages[i], kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNumericPad, 0);
          assert(spellingLength == 2);
        }
        checkStroke(kVK_ANSI_Quote, 0, 0);
        for (int n = 0; n < 3; n++)
          checkKeyEvent(kCGEventKeyDown, kVK_Delete, 0, n != 0, 0);
        checkRelease(kVK_Delete, 0);
        checkStroke(kVK_ANSI_Quote, 0, ${action "'"});
      }
      checkStroke(kVK_ANSI_X, 0, 0);
      checkStroke(kVK_LeftArrow, kCGEventFlagMaskCommand | kCGEventFlagMaskSecondaryFn, 0);
      assert(!spellingLength);
      checkStroke(kVK_ANSI_X, 0, 0);
      checkStroke(kVK_ANSI_I, 0, 0);
      UniChar minus = actions[kVK_ANSI_Minus][1];
      if (!minus || strchr("$^_{}<>", minus)) {
        checkStroke(kVK_ANSI_Minus, kCGEventFlagMaskShift, 0);
        assert(spellingLength == 3);
        checkStroke(kVK_ANSI_Minus, kCGEventFlagMaskShift, 0);
        assert(spellingLength == 4);
        checkStroke(kVK_Delete, 0, 0);
        checkStroke(kVK_Delete, 0, 0);
        assert(spellingLength == 2);
        checkStroke(kVK_ANSI_Quote, 0, 0);
        assert(spellingLength == 3);
        checkStroke(kVK_Space, 0, 0);
      } else {
        checkStroke(kVK_ANSI_Minus, kCGEventFlagMaskShift, minus);
        assert(!spellingLength);
      }
      #ifdef TEST_REPOSITORY_DEFAULTS
      CGKeyCode ending[] = { kVK_ANSI_4, kVK_ANSI_6, kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket,
                             kVK_ANSI_Comma, kVK_ANSI_Period };
      for (unsigned i = 0; i < sizeof ending / sizeof *ending; i++) {
        checkStroke(kVK_ANSI_I, 0, 0);
        checkStroke(ending[i], kCGEventFlagMaskShift, 0);
        assert(!spellingLength);
        checkStroke(kVK_ANSI_Quote, 0, 0x27);
      }
      checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Quote, kCGEventFlagMaskShift, false, '"');
      checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Quote, 0, true, 0x27);
      checkRelease(kVK_ANSI_Quote, '"');
      /* Telegram SQL 围栏：仅验证按键事件序列，不发送到应用或验证上屏结果。 */
      CGKeyCode sql[] = { kVK_ANSI_S, kVK_ANSI_Q, kVK_ANSI_L, kVK_Return,
                          kVK_ANSI_S, kVK_ANSI_E, kVK_ANSI_L, kVK_ANSI_E, kVK_ANSI_C, kVK_ANSI_T,
                          kVK_Space, kVK_ANSI_1, kVK_ANSI_Semicolon, kVK_Return };
      for (int n = 0; n < 3; n++) checkStroke(kVK_ANSI_Grave, 0, '`');
      for (unsigned i = 0; i < sizeof sql / sizeof *sql; i++)
        checkStroke(sql[i], sql[i] == kVK_Return ? kCGEventFlagMaskShift : 0, 0);
      for (int n = 0; n < 3; n++) checkStroke(kVK_ANSI_Grave, 0, '`');
      #endif
      if (actions[kVK_ANSI_Comma][0] == '$') {
        checkStroke(kVK_ANSI_I, 0, 0);
        checkStroke(kVK_ANSI_Comma, 0, 0);
        checkStroke(kVK_ANSI_Comma, 0, '$');
      }
      if (actions[kVK_ANSI_Grave][0] == '`') {
        checkStroke(kVK_ANSI_N, 0, 0);
        checkStroke(kVK_ANSI_I, 0, 0);
        for (int n = 0; n < 3; n++)
          checkStroke(kVK_ANSI_Grave, 0, ${action "`"});
      }
      if (actions[kVK_ANSI_Slash][1] == '`') {
        resetKeyboard();
        checkStroke(kVK_ANSI_N, 0, 0);
        checkStroke(kVK_ANSI_I, 0, 0);
        checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Slash, kCGEventFlagMaskShift, false, '`');
        checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Slash, 0, true, '`');
        selectInputSource(CFSTR("com.apple.keylayout.ABC"));
        assert(tapNeeded());
        checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Slash, 0, true, '`');
        checkStroke(kVK_ANSI_Grave, 0, 0);
        checkKeyEvent(kCGEventKeyUp, kVK_ANSI_A, 0, false, 0);
        checkRelease(kVK_ANSI_Slash, '`');
        assert(!tapNeeded());
        selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
        checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Slash, kCGEventFlagMaskShift, false, '`');
        handleKeyboardEvent(NULL, kCGEventTapDisabledByTimeout, NULL, NULL);
        checkKeyEvent(kCGEventKeyUp, kVK_ANSI_Slash, 0, false, 0);
        checkKeyEvent(kCGEventKeyDown, kVK_ANSI_Slash, kCGEventFlagMaskShift, true, 0);
      }
      if (actions[kVK_ANSI_4][1] == '$') {
        checkStroke(kVK_ANSI_I, 0, 0);
        checkStroke(kVK_ANSI_4, kCGEventFlagMaskShift, 0);
      }
      if (actions[kVK_ANSI_Quote][1] == '"') {
        checkStroke(kVK_ANSI_I, 0, 0);
        checkStroke(kVK_ANSI_Quote, kCGEventFlagMaskShift, '"');
      }
      checkStroke(kVK_ANSI_I, kCGEventFlagMaskCommand, 0);
      checkStroke(kVK_ANSI_Quote, 0, ${action "'"});
      /* 切换到 ABC、其他输入法或无法识别时，所有补充键都必须原样放行。 */
      CFStringRef otherSources[] = { CFSTR("com.apple.keylayout.ABC"), CFSTR("other"), NULL };
      for (unsigned i = 0; i < sizeof otherSources / sizeof *otherSources; i++) {
        checkStroke(kVK_ANSI_I, 0, 0);
        selectInputSource(otherSources[i]);
        assert(!spellingLength);
        for (unsigned j = 0; j < sizeof cases / sizeof *cases; j++)
          checkStroke(cases[j].key, cases[j].shift ? kCGEventFlagMaskShift : 0, 0);
        selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
        /* 切回拼音后连续敲三次反引号，每次都是独立按键而非长按。 */
        for (int n = 0; n < 3; n++) {
          checkStroke(kVK_ANSI_Grave, 0, ${action "`"});
        }
        checkStroke(kVK_ANSI_Quote, 0, ${action "'"});
      }
      assert(reconcileTap(true, true, true) == KeepTap);
      assert(handleKeyboardEvent(NULL, kCGEventTapDisabledByTimeout, NULL, NULL) == NULL);
      assert(interruptionReported);
      handleKeyboardEvent(NULL, kCGEventLeftMouseDown, NULL, NULL);
      assert(!interruptionReported);
      held[kVK_ANSI_Slash] = '`';
      spellingLength = 2;
      assert(handleKeyboardEvent(NULL, kCGEventTapDisabledByUserInput, NULL, NULL) == NULL);
      assert(interruptionReported && !spellingLength && !held[kVK_ANSI_Slash]);
      /* 禁用后实际已切到 ABC：不按旧拼音缓存重开；主动暂停通知不触发恢复。 */
      selectInputSource(CFSTR("com.apple.keylayout.ABC"));
      assert(reconcileTap(true, true, false) == KeepTap && paused);
      handleKeyboardEvent(NULL, kCGEventTapDisabledByUserInput, NULL, NULL);
      assert(!interruptionReported);
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      assert(reconcileTap(true, true, false) == EnableTap && !paused);
      assert(reconcileTap(true, true, true) == KeepTap);
      spellingLength = 2;
      held[kVK_ANSI_Slash] = '`';
      assert(reconcileTap(true, true, false) == EnableTap);
      assert(!spellingLength && !held[kVK_ANSI_Slash]);
      held[kVK_ANSI_Slash] = '`';
      selectInputSource(CFSTR("com.apple.keylayout.ABC"));
      assert(reconcileTap(true, true, true) == KeepTap && tapNeeded());
      assert(reconcileTap(true, true, false) == KeepTap && !tapNeeded());
      selectInputSource(CFSTR("com.apple.inputmethod.SCIM.ITABC"));
      /* 失权或端口失效后重建，首个正常事件到达前再次禁用也须触发复核。 */
      for (int lostTrust = 0; lostTrust <= 1; lostTrust++) {
        handleKeyboardEvent(NULL, kCGEventTapDisabledByTimeout, NULL, NULL);
        assert(interruptionReported);
        assert(reconcileTap(!lostTrust, lostTrust, false) == DropTap);
        if (lostTrust) pauseTap();
        beginTapLifecycle();
        assert(!paused && !interruptionReported);
        handleKeyboardEvent(NULL, kCGEventTapDisabledByUserInput, NULL, NULL);
        assert(interruptionReported);
        assert(reconcileTap(true, true, false) == EnableTap && interruptionReported);
        handleKeyboardEvent(NULL, kCGEventLeftMouseDown, NULL, NULL);
      }
      selectInputSource(NULL);
      assert(reconcileTap(true, true, true) == PauseTap);
      puts("PASS: input source switching, configured punctuation, native navigation, native symbols, shortcuts, key-up and private events");
      return 0;
    }
    #endif

    #ifndef TEST
    /* 等待用户授权后启动；失权或端口失效时清理，恢复后重新连接。
       不替用户授予权限，仅记录服务启动状态，不记录按键。 */
    static void updateEventTap(CFRunLoopTimerRef timer, void *context) {
      (void)timer;
      (void)context;
      TISInputSourceRef input = TISCopyCurrentKeyboardInputSource();
      selectInputSource(input ? TISGetInputSourceProperty(input, kTISPropertyInputSourceID) : NULL);
      if (input) CFRelease(input);
      if (!pinyinActive && !eventTap) return;
      bool trusted = AXIsProcessTrusted();
      if (eventTap) {
        bool valid = CFMachPortIsValid(eventTap);
        TapAction action = reconcileTap(trusted, valid, valid && CGEventTapIsEnabled(eventTap));
        switch (action) {
          case KeepTap: return;
          case PauseTap: pauseTap(); return;
          case EnableTap: CGEventTapEnable(eventTap, true); return;
          case DropTap:
            if (valid) pauseTap();
            CFMachPortInvalidate(eventTap);
            CFRelease(eventTap);
            eventTap = NULL;
            break;
        }
      }
      if (!trusted || !pinyinActive) return;
      eventTap = CGEventTapCreate(
        kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
        keyboardMask(), handleKeyboardEvent, NULL);
      if (!eventTap) return;
      CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, eventTap, 0);
      if (!source) {
        CFRelease(eventTap);
        eventTap = NULL;
        return;
      }
      beginTapLifecycle();
      CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
      CFRelease(source);
      fputs("PinyinASCII active; input text is never logged.\n", stderr);
    }

    int main(void) {
      /* 空表保留 launchd KeepAlive 契约，不查询权限或注册监听。 */
      if (!keyboardMask()) {
        for (;;) pause();
      }
      if (!AXIsProcessTrusted()) {
        fputs("Grant Accessibility to PinyinASCII.app to enable punctuation conversion.\n", stderr);
      }
      CFNotificationCenterAddObserver(CFNotificationCenterGetDistributedCenter(), &pinyinActive,
        refreshInputSource, kTISNotifySelectedKeyboardInputSourceChanged, NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately);
      updateEventTap(NULL, NULL);
      // 每两秒校正输入源并检查权限和端口，授予权限后不必重新启动程序。
      retry = CFRunLoopTimerCreate(
        NULL, CFAbsoluteTimeGetCurrent() + 2, 2, 0, 0, updateEventTap, NULL);
      CFRunLoopAddTimer(CFRunLoopGetCurrent(), retry, kCFRunLoopCommonModes);
      CFRelease(retry);
      CFRunLoopRun();
      return 0;
    }
    #endif
  '';
  # 原创矢量图标使用路径和几何，不依赖系统字体或外部素材。
  iconSvg = pkgs.writeText "pinyin-ascii.svg" ''
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <defs>
        <linearGradient id="blue" x1="0" y1="0" x2="0.8" y2="1">
          <stop stop-color="#398FFF"/>
          <stop offset="1" stop-color="#1454CD"/>
        </linearGradient>
        <filter id="shadow" x="-20%" y="-20%" width="140%" height="150%">
          <feDropShadow dx="0" dy="18" stdDeviation="18" flood-color="#092B63" flood-opacity="0.22"/>
        </filter>
      </defs>
      <rect x="64" y="64" width="896" height="896" rx="200" fill="url(#blue)" filter="url(#shadow)"/>
      <rect x="66" y="66" width="892" height="892" rx="198" fill="none" stroke="#FFF" stroke-opacity="0.18" stroke-width="2"/>
      <path fill="#FFF" fill-rule="evenodd" d="M258 744 433 284H533L708 744H601L565 639H400L364 744ZM430 552H535L483 400Z"/>
      <rect x="697" y="284" width="66" height="150" rx="17" fill="#FFF"/>
    </svg>
  '';
  helper = pkgs.stdenv.mkDerivation {
    pname = "pinyin-ascii";
    version = "1.0.0";
    src = source;
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.resvg ];
    buildPhase = ''
      runHook preBuild
      $CC -O2 -Wall -Wextra -Werror -framework ApplicationServices -framework Carbon "$src" -o pinyin-ascii
      $CC -O2 -Wall -Wextra -Werror -DTEST -framework ApplicationServices -framework Carbon "$src" -o policy-test
      runHook postBuild
    '';
    doCheck = true;
    checkPhase = "./policy-test";
    installPhase = ''
      runHook preInstall
      app="$out/Applications/PinyinASCII.app/Contents"
      install -Dm755 pinyin-ascii "$app/MacOS/pinyin-ascii"
      install -Dm644 ${pkgs.writeText "PinyinASCII-LICENSE" licenseText} "$app/Resources/LICENSE"
      # 标准 1x/2x 图标覆盖 16–1024 像素；渲染器只在构建期使用。
      mkdir PinyinASCII.iconset
      for size in 16 32 128 256 512; do
        name="PinyinASCII.iconset/icon_''${size}x$size"
        resvg --width "$size" ${iconSvg} "$name.png"
        resvg --width "$((size * 2))" ${iconSvg} "$name@2x.png"
      done
      /usr/bin/iconutil --convert icns --output "$app/Resources/PinyinASCII.icns" PinyinASCII.iconset
      cp ${
        pkgs.writeText "Info.plist" (
          lib.generators.toPlist { escape = true; } {
            CFBundleIdentifier = "org.nixconfig.pinyin-ascii";
            CFBundleName = "PinyinASCII";
            CFBundleExecutable = "pinyin-ascii";
            CFBundleIconFile = "PinyinASCII.icns";
            CFBundlePackageType = "APPL";
            CFBundleVersion = "1";
            CFBundleShortVersionString = "1.0.0";
            LSUIElement = true;
          }
        )
      } "$app/Info.plist"
      mkdir -p "$out/bin"
      ln -s "$app/MacOS/pinyin-ascii" "$out/bin/pinyin-ascii"
      runHook postInstall
    '';
    # 最后签名 App，确保 fixup/strip 已完成。ad-hoc 身份不保证跨版本保留 TCC 授权。
    postFixup = ''
      /usr/bin/codesign --force --sign - "$out/Applications/PinyinASCII.app"
    '';
    meta = {
      description = "ASCII punctuation supplements for Apple Simplified Pinyin";
      license = lib.licenses.mit;
      platforms = lib.platforms.darwin;
      mainProgram = "pinyin-ascii";
    };
  };
in
{
  # 仅导入模块没有运行副作用；调用方显式 enable。package 可单独构建或 overrideAttrs。
  options.services.apple-pinyin-ascii-punctuation = {
    enable = lib.mkEnableOption "Apple 拼音原生半角标点与简体拼音 ASCII 补充转换";
    localSigning = lib.mkEnableOption "使用登录钥匙串中的专用身份签名并运行 PinyinASCII";
    punctuation = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.enum (
          symbols
          ++ [
            "["
            "]"
            "-"
            "="
          ]
        )
      );
      default = import ./punctuation.nix;
      apply =
        mapping:
        let
          names = builtins.attrNames mapping;
          unknown = lib.subtractLists (symbols ++ builtins.attrNames aliases) names;
          groups = groupKeys names;
          conflicts = lib.filter (keys: lib.length (lib.unique (map (key: mapping.${key}) keys)) > 1) (
            lib.attrValues groups
          );
        in
        if unknown != [ ] then
          throw "PinyinASCII: 不支持或保留的键位：${lib.concatStringsSep " " unknown}"
        else if conflicts != [ ] then
          throw "PinyinASCII: 同一键位的目标必须一致：${lib.concatStringsSep " " (lib.flatten conflicts)}"
        else
          mapping;
      description = "拼音标点键位到单个 ASCII 标点的映射，完整替换默认表。未列出的键透传。";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = helper;
      defaultText = "本模块内嵌源码构建的 PinyinASCII";
      description = ''
        后台原生程序包；替换时须保留
        Applications/PinyinASCII.app/Contents/MacOS/pinyin-ascii 路径。
        默认包仅在 Apple 简体拼音下转换，不查询组词状态，只补 ANSI 美式键位的原生半角缺漏。
        构建时测试补充字符、原事件透传与私有事件；真实输入法仍需交互验证。
      '';
    };
  };
  config = lib.mkIf cfg.enable {
    assertions = [
      (lib.hm.assertions.assertPlatform "services.apple-pinyin-ascii-punctuation" pkgs
        lib.platforms.darwin
      )
    ];
    home.packages = [ (if cfg.localSigning then launcher else cfg.package) ];
    home.activation.signPinyinASCII = lib.mkIf cfg.localSigning (
      lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
        run ${installSigned}
      ''
    );
    # 使用当前 Home Manager 的原生选项，只合并这一项，不接管其他拼音偏好。
    targets.darwin.defaults."com.apple.inputmethod.CoreChineseEngineFramework".usesHalfwidthPunctuation =
      true;
    # 固定运行身份独立于模块文件名；不接管调用方其他 App 的 copyApps 配置。
    launchd.agents.pinyin-ascii = {
      enable = true;
      config = {
        # 固定运行路径后，仍让构建变化触发 plist 更新和服务重载（兼容 HM 26.05）。
        EnvironmentVariables = lib.mkIf cfg.localSigning {
          PINYIN_ASCII_BUILD = toString cfg.package;
        };
        ProgramArguments = [ executable ];
        RunAtLoad = true;
        KeepAlive = true;
        ThrottleInterval = 10;
        StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/pinyin-ascii.log";
      };
    };
  };
}
