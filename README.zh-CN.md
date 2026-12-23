<p align="center">
  <img src="assets/pinyin-ascii.png" alt="PinyinASCII 应用图标" width="128" height="128">
</p>

[English](README.md) | [简体中文](README.zh-CN.md)

# apple-pinyin-ascii-punctuation

PinyinASCII 的 Home Manager 模块，App 名为 `PinyinASCII.app`，命令为 `pinyin-ascii`。

在 macOS 上结合系统半角标点和 ANSI 美式键位补充转换。程序和构建测试位于 [Home Manager 模块](apple-pinyin-ascii-punctuation.nix)，默认映射位于 [punctuation.nix](punctuation.nix)。

Nix 使用锁定的 nixpkgs 工具链及其 SDK 编译 C 程序，无需个人 SDK 路径。PinyinASCII 通过 macOS 事件监听端口常驻运行，默认没有菜单栏图标。

App 图标为蓝色圆角方形，包含白色直引号和 A。SVG 源码内嵌在模块中，构建时通过 resvg 和 macOS `iconutil` 生成 `.icns`，不增加运行时依赖。

## 转换规则与前提

- 模块启用时，通过 Home Manager 的 `targets.darwin.defaults` 声明 Apple 拼音“使用半角标点”（`usesHalfwidthPunctuation = true`）。原生输入法负责其余标点和拼音组词。
- 默认仅 Apple 简体拼音（`com.apple.inputmethod.SCIM.ITABC`）补充转换 11 个标点。程序在启动和输入源切换时更新状态，并每两秒校正一次，不读取组词范围或输入正文。切离简体拼音后，新按键原样通过。
- 反引号、反斜杠、双引号使用目标英文键位输出，不切换实际大写锁定。其他目标保留原键码并写入 Unicode。
- 无 Shift 的 `[`、`]`、`-`、`=` 始终保留原事件，保护 Apple 拼音候选翻页，需要作为文本输入时沿用原生处理。带 Shift 的 `{`、`}`、`_` 由程序补充，`+` 沿用原生处理。
- Command、Option、Control、Fn 组合键和无 Shift 数字键原样通过。替换事件保留时间戳和重复值。鼠标左键按下清除拼音长度估计，不读取坐标。
- 映射包含反引号、反斜杠或双引号时监听抬键。首次按下成功转换后，抬起也使用私有事件，键码和布局标志与首次按下一致。首次转换失败则原样放行，不补建配对；抬键创建失败时直接修正原事件的键码和标志。
- 同键长按按当前输入源和修饰键处理重复。例如按住双引号后松开 Shift，重复可变为单引号，最终抬键仍匹配首次按下。跨键长按则保持目标键码，加入 Command、Option、Control 或 Fn 时只抑制该跨键的重复。
- 切离简体拼音后，新按键原样通过，最后一个配对键释放后暂停监听。监听中断或失权可能漏收抬键，程序会清空配对，未配对的抬键原样通过。
- 需要字面 ASCII 输出时，请关闭目标应用的智能引号及其他标点替换；这些功能可能在输入处理之后再次修改文本。

私有事件源的构造参考 [Tail Input](https://github.com/framecy/Tail-Input/blob/0a690ef8c88b79e7e49b745bdad37566e4dc0c80/Sources/TailInput/PunctuationService.swift#L150)。

默认补充转换的字符为：

```text
$ ^ _ { } \ ' " < > `
```

以下完整 ASCII 标点集用于逐键验证；程序不会重写其中每个字符：

```text
!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~
```

## Home Manager 接入

将模块和同目录的 [punctuation.nix](punctuation.nix) 一起复制到 Home Manager 配置旁：

```nix
{
  imports = [ ./apple-pinyin-ascii-punctuation.nix ];
  services.apple-pinyin-ascii-punctuation.enable = true;
}
```

如需自定义，将默认标点表复制到自己的配置目录，设置 `services.apple-pinyin-ascii-punctuation.punctuation = import ./punctuation.nix;`。文件示例：

```nix
{
  "，" = ",";
  "。" = ".";
  "“" = "\"";
  "”" = "\"";
  "·" = "`";
}
```

左侧是美式键盘上对应的拼音标点键位，不是对输入正文做查找替换。右侧为单个 ASCII 标点。例如 `"，" = ";";` 把逗号键改为英文分号。左右引号共用按键，目标必须一致；`¥` 和 `￥` 也是同一键。普通 `[]-=` 保留给候选翻页。

程序估算连续拼音长度，不读取正文或候选窗口。估计仍在组词时，单引号原样通过，以支持 `xi'an`、`chang'an`。退格每次减一，计数归零后恢复标点映射，普通 `[]-=` 翻页和四个方向键（可带 Fn、NumericPad 标志）保留计数。空格、数字选词、左键点击或切离拼音会清零。应用自行提交或一次删除多个字符时，估计可能与实际组词不同。

实测输入 `xi` 后，按一次左方向键就会按音节跳到组词起点。此时连续退格不会删除字符，但程序不读取正文，仅凭按键无法判断音节光标位置，计数仍会减到零。再按右方向键回到末尾时，单引号可能无法分音。要输入 `xi'an`，可在 `xi` 后直接输入 `'an`；若光标已在起点，先移回末尾，避免在起点退格。

实测输入 `xi` 后按普通 `-` 可能追加连字符，但先按 `=` 翻页再按 `-` 则未追加。程序不推测候选页码，普通 `[]-=` 始终原样通过并保留计数。若实际追加了连字符，退格时估算值可能在组词尚未删空前就归零。

估计组词期间，映射目标为 `$ ^ _ { } < >` 的按键交给系统处理，避免注入字符被吞。此规则也适用于普通键，如 `"，" = "$";`。需要指定的英文标点时，请先确认拼音。组词时，原生放行的 Shift+Minus 每次追加一个下划线，退格可逐个撤销。若该键映射到反引号等可直接转换的目标，仍按配置转换。其余六个默认保护键放行后清零。

自定义表整体替换默认表，未列出的键由系统处理，`{ }` 关闭全部补充转换。修改后重新构建并激活 Home Manager。空表生成的程序保持休眠，不检查辅助功能权限或创建监听；系统半角设置仍生效。自定义 package 的启动方式不变。

也可将本仓库作为本地 flake 输入，将示例路径替换为实际项目路径：

```nix
inputs.apple-pinyin-ascii-punctuation.url = "path:/absolute/path/to/apple-pinyin-ascii-punctuation";
```

在 flake outputs 参数中可访问 `apple-pinyin-ascii-punctuation` 的位置，将模块加入 Home Manager 的 `modules` 列表：

```nix
modules = [
  apple-pinyin-ascii-punctuation.homeManagerModules.default
  { services.apple-pinyin-ascii-punctuation.enable = true; }
];
```

`enable` 默认为 `false`，仅导入模块不会安装或启动 PinyinASCII。应用 Home Manager 配置后才启用服务并声明原生半角设置；所用 Home Manager 版本须支持 `targets.darwin.defaults`。

## 构建与检查

在支持的 Darwin 系统上执行：

```sh
nix build --no-write-lock-file
# App: ./result/Applications/PinyinASCII.app

nix flake check --no-write-lock-file
nix flake check --all-systems --no-build --no-write-lock-file
```

第一条 `nix flake check` 命令在本机运行三项检查：

- `package`：主程序构建时验证当前映射、快捷键与候选翻页键透传、抬键处理及替换事件属性。
- `module`：仓库测试独立核对默认的 11 个按键组合各自的输出，并分别构建和测试自定义映射与空表。自定义映射用例验证跨键位的按下与抬起是否配对。
- `tools`：编译工具并测试帮助参数，不打开输入探针界面或启动键盘监听。

第二条 `nix flake check` 命令仅对声明的全部 Darwin 平台求值，不执行构建。两条检查命令都不会安装或激活 Home Manager 配置。

这些检查不能证明真实应用接受替换事件、原生半角设置已生效，也不能代替候选导航和权限生命周期的交互验证。

## 权限与服务

使用非空标点表时，在“系统设置 → 隐私与安全性 → 辅助功能”，或 macOS 27 对应的“设备控制和数据访问”页面中，为 PinyinASCII 授权。授权后程序自动重新连接。

如需在重新构建后沿用签名身份，在 Home Manager 中启用服务的同时添加：

```nix
services.apple-pinyin-ascii-punctuation.localSigning = true;
```

- **开启时**：选择 `~/Applications/PinyinASCII.app`。后台服务和命令行均使用此副本。从临时签名切换后需重新授权一次。首次激活会在每台 Mac 的登录钥匙串创建有效期十年的专用自签名身份 `PinyinASCII Local Signing`。若弹出提示，确认请求方为 `codesign` 后允许。私钥导入后不可导出，不进入 Nix store，无需修改系统信任。
- **关闭时（默认）**：从 Home Manager 应用目录或构建输出中选择 App。临时签名可能随构建变化。单独执行 `nix build` 不访问钥匙串。

启用本地签名后，仅当应用标识、签名证书和构建来源均匹配时才复用现有副本。新版通过签名验证后才会替换旧版。若替换失败，脚本会尝试恢复旧版；若恢复也失败，原副本保留在日志提示的 `old.app` 路径。运行 `codesign -dr - ~/Applications/PinyinASCII.app` 应看到应用标识和 `certificate leaf`，而不只是 `cdhash`。更换证书可能需要重新授权。关闭选项不会自动删除独立副本和钥匙串身份。

若现有 `~/Applications/PinyinASCII.app` 的签名完整性或应用标识验证失败，激活会停止并保留旧副本。请先人工核对来源、路径和应用标识，确认可以替换后，将旧副本移到其他位置备份，再重新激活 Home Manager。

若本地签名身份检查失败，在“钥匙串访问”中打开“登录”钥匙串，搜索 `PinyinASCII Local Signing`。脚本不会自动删除或更换身份。仅在证书查询成功且无匹配时创建身份。查询失败会终止激活并保留原始错误。同一指纹重复出现或仅大小写不同均计为一个身份；任一匹配行的指纹格式异常都会终止激活。

- **无匹配**：解锁登录钥匙串，在“我的证书”中展开证书，确认有配套私钥。只有证书不能签名。
- **多个匹配**：比对同名身份的证书指纹，确认原来使用的身份，手动处理重复项后再激活。不要仅凭名称删除证书或私钥。
- **指纹格式异常**：用下方只读命令检查同名记录的第二列是否为 40 位十六进制指纹。若输出格式不同，先核对解析规则，不要更换证书。

```sh
/usr/bin/security find-identity -p codesigning "$HOME/Library/Keychains/login.keychain-db"
```

Home Manager 的 launchd label 为 `org.nix-community.home.pinyin-ascii`。日志位于 `~/Library/Logs/pinyin-ascii.log`，仅包含生命周期消息，不记录输入正文。

```sh
launchctl print "gui/$(id -u)/org.nix-community.home.pinyin-ascii"
tail -n 10 ~/Library/Logs/pinyin-ascii.log
```

若只更换签名证书而构建未变，launchd 配置可能不变。用上面的 `launchctl print` 对比激活前后的 `pid`。若激活成功后仍是旧进程，执行下方命令，再用 `launchctl print` 确认服务正在运行且 PID 已更换。

```sh
launchctl kickstart -k "gui/$(id -u)/org.nix-community.home.pinyin-ascii"
```

使用非空标点表时，先切到 Apple 简体拼音，再核对当前服务 PID 对应的事件监听端口是否已启用。`PinyinASCII active` 仅在创建监听端口时记录。切回简体拼音时若复用已有端口，不会新增这条日志。

切离简体拼音且没有待配对的抬键时，程序主动暂停监听。暂停期间的 user input 禁用通知不报错。意外禁用会清除组词估计和按键配对，并提前触发主循环检查，重新核对当前输入源、辅助功能权限和端口状态。同一端口连续中断时只提前检查一次。端口重建后，即使还未收到正常按键，首次中断也会重新记录并提前检查。两秒一次的检查也会处理没有通知的停用（`tap unexpectedly inactive`）。

若权限开关已打开但端口仍未启用，先检查 macOS TCC 日志。只有其中针对 `org.nixconfig.pinyin-ascii` 报告 `Failed to match existing code requirement` 时，才使用下方恢复步骤：保存的授权可能仍绑定旧版 ad-hoc 签名。Apple 的 [TN2206](https://developer.apple.com/library/archive/technotes/tn2206/_index.html) 说明了代码要求如何识别应用身份。

```sh
tccutil reset Accessibility org.nixconfig.pinyin-ascii
```

确认重置成功后，在权限页重新添加并允许**当前安装版本**的 `PinyinASCII.app`。此命令只重置该 App 的辅助功能授权决定，不会授予权限。服务会自动重试；继续测试前，先切到 Apple 简体拼音，再确认当前服务 PID 对应的事件监听端口已启用。此流程仅用于已确认的签名失配，不是每次更新的例行步骤。

停用时设置 `services.apple-pinyin-ascii-punctuation.enable = false;`，再应用 Home Manager 配置。

## 诊断工具

```sh
nix build .#tools --no-write-lock-file
# 不记录日志启动：
open ./result/Applications/PinyinASCIIInputProbe.app
# 或显式记录本地测试日志：
./result/bin/pinyin-ascii-input-probe --log ./probe.jsonl
./result/bin/pinyin-ascii-ax-range PID
./result/bin/pinyin-ascii-event-tap-info
```

- **input-probe** 提供原生输入框，供交互验证。默认不写事件日志；显式传入 `--log ./probe.jsonl` 才启用 JSONL 记录。App 路径为 `./result/Applications/PinyinASCIIInputProbe.app`，命令行为 `bin/pinyin-ascii-input-probe`。
- **ax-range** 根据进程 ID 查询焦点元素的组词范围属性，是独立的只读范围诊断工具，不读取正文；转换程序不调用它。
- **event-tap-info** 通过 `CGGetEventTapList` 枚举事件监听端口元数据，不创建监听端口，也不读取按键。

仓库收录源码和文档图片；App 构建输出、本地探针日志及其他生成产物不应进入 Git。

## 手动验证与局限

安装后的版本仍需实体按键验证；下列清单不代表已经通过的结果。

1. 开启原生半角标点、关闭应用智能引号。分别选择 ABC 和 Apple 简体拼音，在没有组词时使用实体 ANSI 键逐个输入上述完整符号集，同时核对 Command/Option/Control/Fn 组合键、无 Shift 数字选词、按键重复及先松开 Shift 再抬键。粘贴符号不能验证输入处理。再切回 ABC，确认恢复原生输入。
2. 分别组词 `xi'an` 和 `chang'an`，确认单引号能正常分音，并产生正常拼音候选；另在没有组词时检查字面单引号和双引号。
3. 展开候选窗口，分别单独检查 `]`、`[`、`-`、`=`。每次核对翻页前后同一编号位置的候选字是否变化；只看到发送日志或一组前进／返回，不能证明每个单键都翻页。使用实体 ANSI `=`（虚拟键码 24），不使用数字小键盘 `=`（键码 81）或意外附带 Shift 的自动化按键。
4. 逐个检查带 Shift 的 `{`、`}`、`_`、`+`，并核对两种引号及其余补充符号。
5. 输入 `ni`，候选未选时连按三次反引号，核对拼音原文后紧跟三个 U+0060。再输入 `ni` 并选词，确认可继续输入中文且大写锁定未变。
6. 输入 `xia`，退格后输入 `'an`，检查分音；另在翻页后检查分音、删空后检查字面单引号。将问号映射到反引号，输入 `ni` 后不选词，按 Shift+Slash，确认上屏 `ni` 加 U+0060、组词结束。再核对长按、先松 Shift 和切到 ABC 再松键时，按下与抬起均为 Grave。开启探针日志后，对比 `keyDown` 和 `keyUp` 的 `keyCode`（Grave 为 50）。
7. 在 `xi` 后分别检查四个方向键再分音，以及连续两次 Shift+Minus、退格两次再分音。另在 Telegram 草稿中逐键检查三反引号、`sql`、换行、`select 1;`、换行和三反引号，使用不会发送消息的换行方式，核对实际字符。

程序监听的是会话事件（`kCGSessionEventTap`）。向指定进程定向模拟按键，不能证明事件经过了该监听点。请将定向模拟、全局会话事件和实体键分开验证。定向输入出现中点、¥ 或顿号，不能单凭这些字符判定监听失效。

应用可能忽略事件中的 Unicode、按物理键码重新翻译字符，或继续应用自己的文字替换。定向合成按键与实体键的行为也可能不同；各目标应用中的分音、引号和候选导航仍应使用实体键验证，尤其是 Electron 应用。

转换采用 ANSI 美式物理键位。无 Shift 的 `[`、`]`、`-`、`=` 在任何输入源下都保持原生行为，其输出取决于输入源和应用。原生半角设置与补充转换分别承担不同部分，构建检查不能代替应用层验证。

## 许可与参考

[MIT](LICENSE)。模块同时内嵌完整许可，便于独立复制和分发。

参考：[Apple 标点设置](https://support.apple.com/en-mo/guide/chinese-input-method/cim21aa5fa50/mac)、[Apple 候选窗口按键](https://support.apple.com/zh-hans/guide/chinese-input-method/cim12992/104/mac/27)、[CGEvent Unicode 行为](https://developer.apple.com/documentation/coregraphics/cgevent/keyboardsetunicodestring(stringlength:unicodestring:))、[Nix 官方手册](https://nix.dev/manual/nix/latest/)。
