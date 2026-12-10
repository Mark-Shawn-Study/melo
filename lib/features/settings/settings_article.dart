import 'package:flutter/material.dart';

/// 开发者联系邮箱，用于反馈与捐赠入口。
///
/// 开源分支中使用占位地址；自行部署时请替换为实际可用的联系邮箱。
const meloSupportEmail = 'support@example.com';

/// 「关于 Melo」页面的正文：开发者的自述。
const aboutMeloStory = '''
Melo 是取 Melody（旋律）的前四个字母，含义不言自明。不过，Melo 原来不叫这个名字。26年5月我刚开发这个小玩具时，它叫 Zyra。我也说不清为什么叫这个——那时我只是在英语课上随机组合四个字母，看哪些能凑成顺口的双音节词，然后我说，就是你了。

尽管连播放记录都没法保存，Zyra 还是受到了不少同学的关注和喜爱。说实话，在我就读的高中，每天完成学业任务已是不易；这时能有个朋友拿出一个新奇的小东西让大家玩玩，自然很受欢迎。于是 Zyra 的功能慢慢多了一点。

随后就是喜闻乐见（划掉）的高考。我确实不得不把 Zyra 的开发搁置一段时间。但说实话，搁置得有点久，久到6月中旬再打开它时，我几乎忘了这玩意的所有技术细节。不过 AI 真好用。我快速梳理了一遍，发现改造的成本高于重构，于是 Melo 诞生了。这个名字倒是深思熟虑的。至于 Zyra，我对参与测试的朋友说：它是 Melo 的 Alpha 版本。

有 Alpha 就有 Beta。6月末，我把 Melo 第一版拿给我哥用，他当场发现了严重 BUG，而他的操作逻辑正是日常使用会产生的。这让我很尴尬。还有朋友说，软件没有推荐功能，想听歌得手动输入歌名再播放，也没法迁移自己平台的歌单，太麻烦了。这并不是我想给大家用的软件。于是 Beta 系列很快在7月初发布。

新的 Beta 版本带来了热榜、官方推荐歌单和自行导入歌单功能，大家还挺喜欢。我也就这么继续开发下去了。

我很喜欢39。于是一些朋友可能已经发现，我经常修改程序直到 Melo 版本号为 0.3.393 或0.3.396 之类时向测试者推送新版本。

Beta 的主要目的是提升性能和修复 bug。所以在 UI 层面，我用了 Material Design 3 的组件，却没怎么关心如何和谐使用、营造美感。事实证明，Material Design 3 对使用者的美术素养要求很高；用不好这套规范，UI 后果是灾难性的。

很快有朋友说：这个 APP 固然不错，能在上面收听主流音乐平台的歌曲，也能导入我在其中创建的歌单，但配色太丑，按钮、菜单、表格的布局也违反直觉。

我知道他们说得对。很快我去了合肥，和在美术上比较厉害的朋友交流，同时参考了 GitHub 上一些优秀开源项目。于是我说：太棒了，我逐渐理解一切。

7月中旬，我优化了 Melo 的美术设计并发版。朋友们认为：对一个玩具来说，它已经挺精美了。

于是，我带着开心的心情暂时告别 Melo 的开发。正好录取结果快出来了。令人高兴的是，我被第一志愿录取。兴奋之余，美好的未来在脑中铺开，于是 Melo 被抛到了脑后。

8月中旬，我去了趟云南。四季如春，高山密植，风景如画。我在那里感受到了春天的生命力，那是我在准备高考时所忽略的。

我似乎有了些启发，觉得 Melo 可以更好看一些，但灵感仍无法具象化。先放一放吧，我说。

随后的事情大家都知道了：鸽了很长一段时间，期间为了开发正式版，我把测试版直接停掉，放弃维护。最后，我的灵感落地了。Melo 的正式版带来了新的 UI 与交互体验，以及一些功能提升。我称它为“表现力更新”——一如春天万物复苏、正向生长的样子。

当然，这话有点吹牛。在专业设计师看来，Melo 还不够格谈表现力。不过我是个人开发者，这是我的项目，且让我自大地说：这就是表现力更新，你们管不着。

我希望 Melo 不断进步，也能给你带来快乐。因此，如果你有任何建议或意见，欢迎反馈，我会全力改进。从功利角度看，这也能帮我提高技术水平，大家用起来也更顺手，何乐而不为呢。

总之，感谢你使用 Melo。祝你生活愉快！Melo 的日志会不断更新，希望各位不断进步！
''';

/// 「团队招新」页面的正文：马斯组织的介绍。
const aboutMarsStory = '''
马斯是由 Melo 开发者新近创立的创新组织。团队秉持自由开放的理念，致力于为每位成员创造实现自我价值的机会。

成员可自由提出想法与创意，经简单评估后即可立项。团队成员可自由加入他人项目，或发起自己的项目，与志同道合的人协作，共同成长。

我们赋予每个项目组充分的自治权，使其能够灵活、高效地开展工作。团队本身不对项目组设定产出要求或考核指标。在符合法律法规的前提下，项目组可自由发展与探索。

目前，Melo 创始人正在考虑将Melo项目移交至创始人在团队中成立的项目组。

了解更多，请电邮至$meloSupportEmail，并附明确的邮件主题。
''';

/// 鸣谢名单中的一位贡献者：头像、名称与贡献描述。
class SettingsContributor {
  const SettingsContributor(this.name, this.role, this.avatarAssetPath);

  final String name;
  final String role;
  final String avatarAssetPath;
}

/// 关于类静态内容的一段：小标题 + 正文。
class SettingsArticleSection {
  const SettingsArticleSection(
    this.title,
    this.body, {
    this.avatarAssetPath,
    this.contributors = const [],
  });

  final String title;
  final String body;

  /// 可选的头像资源；设置后会在标题左侧显示圆形头像。
  final String? avatarAssetPath;

  /// 鸣谢名单；非空时以头像 + 标题 + 副标题的形式呈现，忽略 [body]。
  final List<SettingsContributor> contributors;
}

/// 设置页「关于」中的静态内容页。
enum SettingsArticle {
  privacy(
    title: '隐私政策',
    description: 'Melo 的隐私政策',
    icon: Icons.privacy_tip_outlined,
    sections: [
      SettingsArticleSection(
        '适用范围',
        'Melo 是一款由 Mark Shawn 独立开发的聚合音乐客户端。本政策说明 Melo 客户端及其配套的 Melo 服务端'
            '如何处理你的信息，以及你可以如何管理这些信息。生效日期：2026 年 11 月 29 日。',
      ),
      SettingsArticleSection(
        '本机数据',
        '搜索历史、收藏、歌单、播放记录、听歌统计、播放与主题设置保存在本机；音频、封面与歌词缓存'
            '保存在应用缓存目录。这些数据用于在本机展示与播放，除下文「共享推荐」外不会上传到 Melo 服务端。'
            '你可以在对应页面清除搜索历史，在「设置 → 储存」清除缓存；卸载应用会删除本机数据。',
      ),
      SettingsArticleSection(
        'Melo 账号',
        '注册和登录 Melo 账号需要提供邮箱与密码，可自愿填写昵称、签名与头像。邮箱用于登录与接收注册验证码；'
            '密码仅以哈希形式保存在 Melo 服务端；昵称、签名与头像保存在服务端，并可能展示给其他登录用户。'
            '登录令牌保存在本机安全存储，服务端只保存令牌哈希、登录设备名称（如 Melo android）与登录时间。'
            '退出登录会清除本机登录态并使当前会话失效。',
      ),
      SettingsArticleSection(
        '共享推荐',
        '当你主动使用「随机推荐」推荐歌曲时，平台、歌曲标识、标题、歌手、专辑、封面、时长、推荐语'
            '及客户端换取直链所需的歌曲附加信息会随推荐保存到 Melo 服务端，并在其他登录用户随机取歌时随歌曲下发。'
            '你的昵称、头像与账号标识会随推荐展示，邮箱不会公开。推荐内容会一直保留，'
            '直至你联系我们删除或注销账号。',
      ),
      SettingsArticleSection(
        '平台账号',
        '网易云音乐、QQ 音乐与酷狗音乐的登录凭据、Cookie 与设备标识仅保存在本机安全存储，'
            '用于向对应平台发起请求，不会上传到 Melo 服务端。为完成平台登录与风控，Melo 会生成'
            '随机的设备标识（如网易云 deviceId、酷狗 guid/mid/dfid、QQ 匿名 QIMEI）并随请求发送给对应平台，'
            '不读取真实设备号。平台账号的处理同时受对应平台隐私政策约束。',
      ),
      SettingsArticleSection(
        '网络请求与第三方服务',
        '搜索、播放、歌词、封面与在线歌单需要访问网易云、QQ 音乐、酷狗及其内容分发网络；'
            '播放直链由客户端使用你登录的对应平台账号向平台换取，QQ 音乐逐字歌词会访问腾讯音乐接口。'
            '上述请求会向对应服务暴露你的 IP 地址、请求时间与必要的歌曲标识。'
            'Melo 不接入广告、统计分析或崩溃上报 SDK。',
      ),
      SettingsArticleSection(
        'Melo 服务端',
        'Melo 账号、首页轮播、播客、推荐、远程配置与版本更新由 Melo 服务端提供，'
            '客户端通过构建时配置的服务端地址以 HTTPS 访问。'
            '客户端只按功能需要发送账号数据与请求标识。'
            '服务端可能记录必要的请求日志（如 IP、时间与请求信息）用于安全防护与故障排查。',
      ),
      SettingsArticleSection(
        '设备信息',
        '「设置 → 设备」会读取设备型号、系统版本、音频输出能力与内存信息，仅用于在本机展示，'
            '不会上传到 Melo 服务端。',
      ),
      SettingsArticleSection(
        '保存期限与安全',
        '本机数据保存在应用私有目录，敏感凭据使用系统安全存储；服务端密码与登录令牌均以哈希形式保存，'
            '注册验证码默认 10 分钟内有效。账号资料保存至你申请注销，推荐内容保存至你申请删除或注销。'
            '互联网传输无法保证绝对安全，请妥善保管账号与密码。',
      ),
      SettingsArticleSection(
        '共享、转让与公开披露',
        '我们不会出售你的个人信息。仅在以下情形处理或共享必要信息：你主动提交推荐；'
            '你选择登录平台账号时向对应平台发送请求；为发送注册验证码使用邮件服务；'
            '应法律法规或主管部门的强制要求。除上述情形外，不会向第三方共享你的个人信息。',
      ),
      SettingsArticleSection(
        '你的权利',
        '你可以在应用内查看和修改昵称、签名与头像，清除搜索历史与缓存，退出登录，'
            '并在系统设置中撤回通知、悬浮窗等授权。如需访问、更正、删除其他信息或注销账号，'
            '请发送邮件至 $meloSupportEmail，我们会在核实身份后处理。',
      ),
      SettingsArticleSection(
        '未成年人',
        'Melo 面向一般用户。未满 14 周岁的未成年人应在监护人同意和指导下使用；'
            '如监护人发现未成年人未经同意使用 Melo，可联系我们删除相关信息。',
      ),
      SettingsArticleSection(
        '政策更新与联系我们',
        '本政策可能随功能调整而更新，重大变更会在应用内提示。继续使用即表示接受更新后的政策。'
            '如对本政策有疑问，请联系：$meloSupportEmail。',
      ),
    ],
  ),
  terms(
    title: '用户协议',
    description: 'Melo 的用户协议',
    icon: Icons.gavel_rounded,
    sections: [
      SettingsArticleSection(
        '协议范围',
        '本协议是你与 Melo 开发者之间关于下载、安装和使用 Melo 的约定。'
            '使用 Melo 即表示你已阅读并同意本协议与《隐私政策》；如不同意，请停止使用。'
            '本协议生效日期：2026 年 11 月 29 日。',
      ),
      SettingsArticleSection(
        '服务说明',
        'Melo 是聚合多个音乐平台内容的播放客户端，不提供音乐内容本身，也不保证内容始终可用。'
            '搜索、播放、歌词与在线歌单依赖网易云音乐、QQ 音乐、酷狗等第三方接口。'
            '播放地址由客户端使用你登录的对应平台账号向平台请求；Melo 服务端提供账号、推荐与播客等功能。',
      ),
      SettingsArticleSection(
        '账号与安全',
        'Melo 账号使用有效邮箱注册，密码长度需为 8-128 位。你应妥善保管 Melo 账号与各平台账号凭据，'
            '并对账号下的行为负责；因保管不善造成的损失由你自行承担。'
            '平台账号的注册、使用、封禁与注销受对应平台规则约束。',
      ),
      SettingsArticleSection(
        '使用规范',
        '你承诺不利用 Melo 从事违法或侵权活动；不批量抓取、下载、转售或再分发音乐内容；'
            '不绕过平台的版权保护、付费或地域限制；不干扰平台正常服务或对 Melo 进行恶意攻击；'
            '不将 Melo 用于商业用途。',
      ),
      SettingsArticleSection(
        '内容与知识产权',
        '歌曲、封面、歌词等内容的权利归各音乐平台及权利人所有，Melo 仅按平台接口展示。'
            'Melo 的界面与品牌归开发者所有，代码以项目仓库中的开源许可证为准；'
            '使用的开源组件遵循各自许可证，详见「关于 → 开源许可」。',
      ),
      SettingsArticleSection(
        '你的推荐',
        '你提交到共享歌曲池的歌曲信息与推荐语会向其他登录用户展示。你应确保内容合法、真实且不侵犯他人权利，'
            '并授予开发者在本服务范围内存储、展示与处理该内容的非独占许可。'
            '开发者可删除违规内容或限制相关账号。',
      ),
      SettingsArticleSection(
        '第三方服务',
        'Melo 依赖第三方平台接口与内容分发网络，接口调整、限制或中断可能导致部分功能失效。'
            '第三方服务受其各自用户协议与隐私政策约束，Melo 不对第三方内容与服务承担责任。',
      ),
      SettingsArticleSection(
        '免责声明',
        'Melo 按「现状」提供。开发者不对第三方内容的可用性、播放质量、账号状态或数据不丢失作出保证；'
            '因第三方接口、网络、设备、系统限制或不可抗力造成的中断、数据丢失或其他损失，'
            '开发者不承担责任，法律另有规定的除外。',
      ),
      SettingsArticleSection(
        '服务变更与终止',
        '开发者可基于维护、合规或运营需要变更、中止或终止部分功能。'
            '对违反本协议或法律法规的账号，开发者可限制或终止服务；你也可随时停止使用并退出登录。',
      ),
      SettingsArticleSection(
        '协议更新与争议解决',
        '本协议可能随功能调整而更新，更新后会在应用内公布，继续使用即视为接受。'
            '本协议适用中华人民共和国法律；发生争议时双方应友好协商，协商不成的，'
            '可向开发者所在地有管辖权的人民法院提起诉讼。',
      ),
      SettingsArticleSection('联系我们', '如对本协议有疑问，请发送邮件至 $meloSupportEmail。'),
    ],
  ),
  permissions(
    title: '权限公示',
    description: 'Melo 在运行过程中所可能使用到的权限',
    icon: Icons.admin_panel_settings_outlined,
    sections: [
      SettingsArticleSection(
        '网络访问',
        '用于搜索、获取播放地址、歌词、封面与在线歌单，以及访问 Melo 服务端；'
            '同时读取网络连接状态，以区分 Wi-Fi 与移动网络并应用相应的默认音质。'
            '该权限在安装时授予，不会弹窗。',
      ),
      SettingsArticleSection(
        '后台播放与前台服务',
        '用于切到后台、锁屏或使用其他应用时继续播放音乐，并显示锁屏与通知栏控制。'
            '播放期间会持有唤醒锁，避免系统休眠中断音频；暂停或停止播放后退出前台状态。',
      ),
      SettingsArticleSection(
        '通知',
        'Android 13 及以上将通知列为运行时权限。Melo 使用播放通知展示当前歌曲与播放控制；'
            '拒绝通知权限不会影响播放，你也可以在系统设置中随时关闭。',
      ),
      SettingsArticleSection(
        '悬浮窗',
        '仅在你开启「桌面歌词」时使用，用于在其他应用上方显示当前歌词。'
            '该权限需要你手动在系统设置中授予；关闭桌面歌词或在系统设置中收回后，浮窗会立即消失。'
            '仅 Android 提供此功能。',
      ),
      SettingsArticleSection(
        '图片选择',
        '仅在你主动更换头像或歌单封面时打开系统图片选择器，并读取你选中的那一张图片。'
            'Melo 不申请读取整个相册或外部存储的权限，也不会扫描你的照片；'
            'iOS 上的相册访问由系统选择器处理。',
      ),
      SettingsArticleSection(
        '网页登录 Cookie',
        '使用网页登录网易云音乐时，Melo 读取该登录页（music.163.com）的 Cookie 以完成账号绑定，'
            '不会读取其他网站的 Cookie。Cookie 保存在本机安全存储，退出登录后会清除。',
      ),
      SettingsArticleSection(
        '媒体按键',
        '用于接收耳机线控与蓝牙设备的播放、暂停、上一首、下一首按键。'
            '该能力不需要系统权限，也不会读取按键以外的内容。',
      ),
      SettingsArticleSection(
        '设备信息',
        '「设置 → 设备」会读取设备型号、系统版本、音频输出能力与内存信息，用于在本机展示播放能力。'
            '这些信息不会上传到 Melo 服务端。',
      ),
      SettingsArticleSection(
        '未申请的权限',
        'Melo 不申请相机、麦克风、通讯录、短信、通话记录、位置、日历、身体传感器等权限，'
            '也不接入广告、统计或崩溃上报 SDK。AndroidX 会自动添加一个签名级内部权限，'
            '仅用于保护应用内部广播，不涉及你的数据。',
      ),
      SettingsArticleSection(
        '权限的撤回',
        '以上权限只在对应功能被使用时生效，可在系统设置中随时撤回。'
            '撤回后相关功能可能不可用，但不影响其他功能。',
      ),
    ],
  ),
  help(
    title: '帮助',
    description: '一些常见问题在此',
    icon: Icons.help_outline_rounded,
    sections: [
      SettingsArticleSection(
        '如何关联平台账号？',
        '进入「设置 → 平台」，选择网易云音乐、QQ 音乐或酷狗音乐完成登录。'
            '登录信息仅保存在本机。',
      ),
      SettingsArticleSection(
        '为什么有些歌曲无法播放？',
        '可能是版权限制、平台账号状态或服务端暂时不可用。'
            '可以尝试切换平台搜索，或稍后重试。',
      ),
      SettingsArticleSection(
        '如何在播放页将歌曲加入歌单？',
        '在播放页长按收藏按钮，即可打开歌单选择页面。点击歌单即可将歌曲加入；'
            '已在歌单中的歌单会显示「已在歌单」，再次点击即可将该歌曲移出。',
      ),
      SettingsArticleSection('如何更换歌单封面？', '打开歌单详情页，进入编辑，点击封面即可从相册选择图片。'),
      SettingsArticleSection('如何管理缓存？', '在「设置 → 储存」查看缓存占用、设置音频缓存上限，或一键清除缓存。'),
      SettingsArticleSection('听歌统计从哪里来？', '统计只基于本机的播放记录，不会上传。清理播放记录后统计会相应变化。'),
      SettingsArticleSection(
        '如何反馈问题？',
        '在「设置 → 关于 → 反馈与建议」中发送邮件，'
            '请附上系统版本、Melo 版本与复现步骤。',
      ),
    ],
  ),
  feedback(
    title: '反馈与建议',
    description: '向开发者说说你的建议或者问题，尽管我并不希望后者的出现',
    icon: Icons.feedback_outlined,
    sections: [
      SettingsArticleSection('联系邮箱', '如果遇到问题或有功能建议，欢迎发送邮件至 $meloSupportEmail。'),
      SettingsArticleSection(
        '让反馈更有帮助',
        '请尽量说明：手机型号与系统版本、Melo 版本、出现问题的平台、'
            '复现步骤，以及能说明问题的截图。',
      ),
    ],
  ),
  aboutMelo(
    title: '关于 Melo',
    description: '和 Melo 有关的几乎一切都在这里了',
    icon: Icons.music_note_rounded,
    sections: [SettingsArticleSection('', aboutMeloStory)],
  ),
  aboutDeveloper(
    title: '关于开发者',
    description: '我想它并不值得你阅读。不过总之，我得写一些东西',
    icon: Icons.person_outline_rounded,
    sections: [
      SettingsArticleSection(
        'Mark Shawn',
        '这里是 Mark Shawn，Melo 背后的那个人。\n'
            '一名软件工程专业的学生。\n'
            '喜欢跑步、骑行、vibe  coding、摄影和睡觉。'
            '不怎么玩游戏，原因是太菜导致自己无法在游戏中获得正反馈。\n'
            '完美主义与拖延症并存，导致做任何事都很慢。'
            '每当意识到这一点时，我就会发呆。\n'
            '喜欢独处，但有朋友也可以很开心。',
        avatarAssetPath: 'assets/images/mark_shawn.jpg',
      ),
      SettingsArticleSection(
        '联系',
        '欢迎通过项目仓库的 Issue 交流，或发送邮件至 $meloSupportEmail。',
      ),
    ],
  ),
  thanks(
    title: '鸣谢',
    description: '了解开发者背后的那些人',
    icon: Icons.favorite_outline_rounded,
    sections: [
      SettingsArticleSection(
        '特别鸣谢',
        '',
        contributors: [
          SettingsContributor(
            '祁杰',
            '提供了网易云音乐的音频资源',
            'assets/images/contributors/qijie.jpg',
          ),
          SettingsContributor(
            'James Lidy',
            '给出色彩算法，并优化了主题系统',
            'assets/images/contributors/james_lidy.jpg',
          ),
          SettingsContributor(
            'L-1124',
            '提供了 QQ 音乐逐字歌词的解密算法',
            'assets/images/contributors/l1124.jpg',
          ),
          SettingsContributor(
            '夏满',
            '提供有趣的建议，丰富了应用的实用功能',
            'assets/images/contributors/xiaman.jpg',
          ),
          SettingsContributor(
            '黄元元',
            '给出了增加歌曲推荐功能的建议',
            'assets/images/contributors/huang_yuanyuan.jpg',
          ),
          SettingsContributor(
            'Zeban Dofit',
            '启发了类 Apple Music 歌词效果的灵感',
            'assets/images/contributors/zeban_dofit.png',
          ),
          SettingsContributor(
            '听寒N',
            '给出了定时关闭功能的建议',
            'assets/images/contributors/tinghan_n.jpg',
          ),
          SettingsContributor(
            'DeepSeek',
            '协助编写了大部分单元测试',
            'assets/images/contributors/deepseek.jpg',
          ),
        ],
      ),
      SettingsArticleSection('还有你', '感谢所有使用、反馈和支持 Melo 的朋友。'),
    ],
  ),
  teamRecruit(
    title: '团队招新',
    description: '想了解一个有趣的组织吗？',
    icon: Icons.groups_outlined,
    sections: [SettingsArticleSection('', aboutMarsStory)],
  );

  const SettingsArticle({
    required this.title,
    required this.description,
    required this.icon,
    required this.sections,
  });

  final String title;
  final String description;
  final IconData icon;
  final List<SettingsArticleSection> sections;

  static SettingsArticle? fromName(String? name) {
    for (final article in values) {
      if (article.name == name) {
        return article;
      }
    }
    return null;
  }
}
