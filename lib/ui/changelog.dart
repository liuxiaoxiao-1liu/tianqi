// 应用内更新日志（P2-10）：与仓库根 CHANGELOG.md 同步，给用户看的简短版本。
class ChangelogEntry {
  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.items,
  });

  final String version;
  final String date;
  final List<String> items;
}

const List<ChangelogEntry> kChangelog = <ChangelogEntry>[
  ChangelogEntry(
    version: '1.2.0',
    date: '2026-11-20',
    items: <String>[
      '新增首启隐私同意与独立隐私政策页，未同意前不申请定位',
      '应用更名为「晴岚天气」，换用自有图标（含单色主题图标）',
      '未来天气从 7 天扩到 15 天',
      '月度数据预算与实时 AQI 口径开关真正生效（不再是空开关）',
      '定位成功后显示「省份·城市」，不再是「当前位置」',
      '城市列表进页自动补全温度；删除操作更稳（幂等 + 写前备份）',
      '新增生活指数卡片（运动/洗车/穿衣/紫外线等）',
      '搜索页支持「附近城市」与「最近搜索」',
      '支持把当天天气做成卡片分享给朋友（不含坐标）',
      '空气质量卡片新增未来 24 小时趋势与最好/最差时段',
      '新增每日天气通知（可选，纯本机定时）',
      '新增桌面小组件（4×2 / 2×2，显示当前城市天气，点击直达 App）',
      '新增深色模式，跟随系统深浅色',
      '平板与横屏改为双列排版，宽屏不再把卡片拉成一条长条',
      '城市可以分组了：长按城市卡片归到「家」「公司」等分组，顶部按组筛选',
      '预警条可点开查看全文、发布机构与有效期',
      '关于页新增开源许可清单、更新日志、反馈渠道与诊断包导出',
    ],
  ),
  ChangelogEntry(
    version: '1.1.0',
    date: '2026-11-15',
    items: <String>[
      '新增 6 类写实场景背景（昼夜 + 雨/雪/雾/雷叠加），关闭即退回渐变',
      '数据源全量切换和风天气（实况/逐小时/7 天/官方 AQI/预警/分钟级/城市搜索）',
      '弱网与离线：SWR + 分级缓存 + 降级角标',
    ],
  ),
  ChangelogEntry(
    version: '1.0.0',
    date: '2026-11-14',
    items: <String>['首个可用版本：主屏、城市管理、搜索、设置、AQI 与建议'],
  ),
];
